//! NVIDIA's DLSS in the place of the engine's upscaler, and the engine's calls to it, which go on to AMD's FSR if that is to do it ([`super::fsr`]).
//!
//! The engine can hand its picture to an upscaler that is not its own ([`super::upscaler`]: which, and how large the engine draws for it). It then
//! calls four functions of a library of AMD's (their descriptions are public: `ffx_api.h`, `ffx_upscale.h`). Those four are here and are answered by
//! DLSS, which is recorded in a list of ours where the engine's call stands ([`Recorder::aside`]). The library with NVIDIA's part of it comes with the
//! driver and is called through its exports (`nvsdk_ngx.h`); nothing of it is in this program. From Darner's `dlss.rs` (GPL-3.0-or-later).
use std::collections::HashMap;
use std::ffi::{CStr, c_void};
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicUsize, Ordering::*};
use std::sync::{Mutex, OnceLock, mpsc};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use crate::d3d::err;

use super::fsr;
use super::passes::{Is, turn};
use super::recorder::Recorder;
use super::rr;
use super::sharpen;
use super::upscaler::{self, Who};

pub(super) type Params = c_void;
type Init = unsafe extern "C" fn(*const u8, i32, *const u8, *const u16, *mut c_void, u32, *const Info) -> u32;
pub(super) type GetParams = unsafe extern "C" fn(*mut *mut Params) -> u32;
type Destroy = unsafe extern "C" fn(*mut Params) -> u32;
type Create = unsafe extern "C" fn(*mut c_void, i32, *mut Params, *mut *mut c_void) -> u32;
type Evaluate = unsafe extern "C" fn(*mut c_void, *const c_void, *const Params, *const c_void) -> u32;
type Release = unsafe extern "C" fn(*mut c_void) -> u32;

/// `NVSDK_NGX_FeatureCommonInfo`.
#[repr(C)]
struct Info {
    paths: *const *const u16,
    count: u32,
    internal: *mut c_void,
    log: usize,
    level: u32,
    alone: bool,
}

/// Places in the table of `NVSDK_NGX_Parameter`: the compiler puts functions of one name in the reverse order.
pub(super) mod slot {
    pub(in super::super) const SET_POINTER: usize = 0;
    pub(super) const SET_RESOURCE: usize = 1;
    pub(super) const SET_I32: usize = 3;
    pub(super) const SET_U32: usize = 4;
    pub(super) const SET_F32: usize = 6;
    pub(in super::super) const GET_I32: usize = 11;
    pub(in super::super) const GET_U32: usize = 12;
}

#[derive(Clone, Copy)]
pub(super) struct Map(pub(super) *mut Params);

impl Map {
    fn at(self, slot: usize) -> usize {
        // SAFETY: a live object of the library's, its table first; the table has 17 places.
        unsafe { (*(self.0 as *const *const usize)).add(slot).read() }
    }

    pub(super) fn u32(self, name: &CStr, value: u32) {
        // SAFETY: the table's function for this kind of value, by the library's header; a text with an end.
        unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*mut Params, *const i8, u32)>(self.at(slot::SET_U32))(self.0, name.as_ptr(), value) }
    }

    pub(super) fn i32(self, name: &CStr, value: i32) {
        // SAFETY: as above.
        unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*mut Params, *const i8, i32)>(self.at(slot::SET_I32))(self.0, name.as_ptr(), value) }
    }

    pub(super) fn f32(self, name: &CStr, value: f32) {
        // SAFETY: as above.
        unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*mut Params, *const i8, f32)>(self.at(slot::SET_F32))(self.0, name.as_ptr(), value) }
    }

    pub(super) fn resource(self, name: &CStr, value: *mut c_void) {
        // SAFETY: as above.
        unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*mut Params, *const i8, *mut c_void)>(self.at(slot::SET_RESOURCE))(self.0, name.as_ptr(), value) }
    }

    /// The library reads what is there when it is called next.
    pub(super) fn pointer(self, name: &CStr, value: *const c_void) {
        // SAFETY: as above.
        unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*mut Params, *const i8, *const c_void)>(self.at(slot::SET_POINTER))(self.0, name.as_ptr(), value) }
    }

    pub(super) fn get(self, slot: usize, name: &CStr) -> Option<u32> {
        let mut out = 0u64;
        // SAFETY: as above; no kind of value has more than eight bytes.
        let said = unsafe { std::mem::transmute::<usize, unsafe extern "C" fn(*const Params, *const i8, *mut u64) -> u32>(self.at(slot))(self.0, name.as_ptr(), &mut out) };
        well(said).then_some(out as u32)
    }
}

/// Failures are 0xBAD0_0000 and on.
pub(super) fn well(said: u32) -> bool {
    said & 0xFFF0_0000 != 0xBAD0_0000
}

#[derive(Clone, Copy)]
pub(super) struct Ngx {
    pub(super) allocate: GetParams,
    pub(super) destroy: Destroy,
    pub(super) create: Create,
    pub(super) evaluate: Evaluate,
    pub(super) release: Release,
}

pub(super) static NGX: OnceLock<Ngx> = OnceLock::new();
/// The library is for one thread at a time.
pub(super) static ONE: Mutex<()> = Mutex::new(());

/// Whether DLSS is to be had.
pub(super) fn there() -> bool {
    NGX.get().is_some()
}

fn wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain([0]).collect()
}

/// A text the driver keeps in the registry.
fn kept_by_the_driver(key: &str, value: &str) -> Option<String> {
    use windows_sys::Win32::System::Registry::{HKEY_LOCAL_MACHINE, RRF_RT_REG_SZ, RegGetValueW};
    let (key, value, mut text, mut bytes) = (wide(key), wide(value), vec![0u16; 1024], 2048u32);
    // SAFETY: texts with an end, and room for so many bytes.
    let said = unsafe { RegGetValueW(HKEY_LOCAL_MACHINE, key.as_ptr(), value.as_ptr(), RRF_RT_REG_SZ, std::ptr::null_mut(), text.as_mut_ptr().cast(), &mut bytes) };
    let end = text.iter().position(|&c| c == 0)?;
    (said == 0).then(|| String::from_utf16_lossy(&text[..end]))
}

/// The folder it keeps newer models in, if it names one.
pub(super) fn newer_models() -> Option<std::path::PathBuf> {
    kept_by_the_driver(r"SOFTWARE\NVIDIA Corporation\Global\NGXCore", "OTACachePath").filter(|path| !path.is_empty()).map(Into::into)
}

/// Where the driver says its part is.
fn cores() -> Vec<String> {
    let keys = [
        (r"SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters\NGXCore", "NGXPath"),
        (r"SYSTEM\CurrentControlSet\Services\nvlddmkm\NGXCore", "NGXPath"),
        (r"SOFTWARE\NVIDIA Corporation\Global\NGXCore", "FullPath"),
    ];
    let read = |(key, value): (&str, &str)| Some(format!(r"{}\_nvngx.dll", kept_by_the_driver(key, value)?.trim_end_matches('\\')));
    keys.into_iter().filter_map(read).collect()
}

/// Gets the driver's part ready. `models`: folders with `nvngx_dlss.dll`. An error says why DLSS is not to be had.
pub(super) fn prepare(device: &ID3D12Device, models: &[std::path::PathBuf]) -> Result<String, String> {
    use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LOAD_WITH_ALTERED_SEARCH_PATH, LoadLibraryExW};
    // SAFETY: texts with an end; the driver's own library.
    let found = cores().into_iter().find_map(|path| {
        let library = unsafe { LoadLibraryExW(wide(&path).as_ptr(), std::ptr::null_mut(), LOAD_WITH_ALTERED_SEARCH_PATH) };
        (!library.is_null()).then_some((library, path))
    });
    let (library, path) = found.ok_or("the driver has no part for it")?;
    let export = |name: &CStr| {
        // SAFETY: a library that stays, a text with an end.
        unsafe { GetProcAddress(library, name.as_ptr().cast()) }.map(|f| f as usize).ok_or_else(|| format!("the driver's part has no {}", name.to_string_lossy()))
    };
    // SAFETY: the exports by their header.
    let (init, able, ngx) = unsafe {
        (
            std::mem::transmute::<usize, Init>(export(c"NVSDK_NGX_D3D12_Init_ProjectID")?),
            std::mem::transmute::<usize, GetParams>(export(c"NVSDK_NGX_D3D12_GetCapabilityParameters")?),
            Ngx {
                allocate: std::mem::transmute::<usize, GetParams>(export(c"NVSDK_NGX_D3D12_AllocateParameters")?),
                destroy: std::mem::transmute::<usize, Destroy>(export(c"NVSDK_NGX_D3D12_DestroyParameters")?),
                create: std::mem::transmute::<usize, Create>(export(c"NVSDK_NGX_D3D12_CreateFeature")?),
                evaluate: std::mem::transmute::<usize, Evaluate>(export(c"NVSDK_NGX_D3D12_EvaluateFeature")?),
                release: std::mem::transmute::<usize, Release>(export(c"NVSDK_NGX_D3D12_ReleaseFeature")?),
            },
        )
    };
    // (It may look into these at any time.)
    let folders: Vec<*const u16> = models.iter().map(|m| wide(&m.to_string_lossy()).leak().as_ptr()).collect();
    let folders = folders.leak();
    let info = Box::leak(Box::new(Info { paths: folders.as_ptr(), count: folders.len() as u32, internal: std::ptr::null_mut(), log: 0, level: 0, alone: false }));
    let data = wide(&std::env::temp_dir().to_string_lossy());
    // SAFETY: texts with an end, a live device, and what stays for good.
    let said = unsafe { init(c"6e0c1f52-5b0a-4c1e-9d63-2f1a7c9b4d10".as_ptr().cast(), 0, c"1.0".as_ptr().cast(), data.as_ptr(), device.as_raw(), 0x15, info) };
    if !well(said) {
        return Err(format!("it does not begin ({said:#x})"));
    }
    let mut can = std::ptr::null_mut();
    // SAFETY: a place for the answer.
    let said = unsafe { able(&mut can) };
    if !well(said) || can.is_null() {
        return Err(format!("it does not say what it can do ({said:#x})"));
    }
    let map = Map(can);
    // (Whether its table is the one we think it is.)
    map.u32(c"hustler.try", 0x1234_5678);
    if map.get(slot::GET_U32, c"hustler.try") != Some(0x1234_5678) {
        return Err("its parameters are laid out in a way we do not know".into());
    }
    super::neural::core_is(&ngx, able);
    let there = map.get(slot::GET_I32, c"SuperSampling.Available");
    let why = map.get(slot::GET_I32, c"SuperSampling.FeatureInitResult");
    let rays = [c"SuperSamplingDenoising.Available", c"SuperSamplingDenoising.NeedsUpdatedDriver", c"SuperSamplingDenoising.FeatureInitResult"].map(|n| map.get(slot::GET_I32, n));
    let generates = super::dlssg::able(map);
    // SAFETY: what it made for us.
    unsafe { (ngx.destroy)(can) };
    if there != Some(1) {
        return Err(format!("this card or driver has none ({why:x?})"));
    }
    rr::offered(rays[0] == Some(1), &format!("another driver wanted: {:?}, the library's answer: {:x?}", rays[1], rays[2]));
    let _ = NGX.set(ngx);
    super::generate::offered(generates);
    Ok(path)
}

/// Gets DLSS ready if it is to be had.
pub(super) fn install(device: &ID3D12Device) {
    let models = super::nvidia_files::folders();
    match prepare(device, &models) {
        Ok(path) => tracing::info!("DLSS: ready ({path}; models: {models:?})"),
        Err(why) => tracing::warn!("DLSS: not to be had: {why}"),
    }
}

/// Our function for one of the library's names.
pub(crate) fn function(name: &str) -> Option<usize> {
    let ours = match name {
        "ffxCreateContext" => create as *const () as usize,
        "ffxDestroyContext" => destroy as *const () as usize,
        "ffxQuery" => query as *const () as usize,
        "ffxDispatch" => dispatch as *const () as usize,
        _ => return None,
    };
    upscaler::any().then_some(ours)
}

const DONE: u32 = 0;
const FAILED: u32 = 1;
const UNKNOWN: u32 = 2;
const WRONG: u32 = 6;

// How the engine describes its upscaler.
const HDR: u32 = 1;
const VECTORS_AT_OUTPUT: u32 = 1 << 1;
const VECTORS_JITTERED: u32 = 1 << 2;
const DEPTH_INVERTED: u32 = 1 << 3;
const AUTO_EXPOSURE: u32 = 1 << 5;

struct Feature {
    handle: usize,
    params: usize,
    render: [u32; 2],
    output: [u32; 2],
    auto_exposure: bool,
    model: u32,
}

#[derive(Default)]
struct Asked {
    flags: u32,
    most: [u32; 2],
    feature: Option<Feature>,
    /// The one that takes the noise out of rays too ([`super::rr`]), and how many pictures in a row it made.
    rays: Option<Feature>,
    steady: u32,
    /// AMD's, if that is who does it ([`super::fsr`]).
    fsr: Option<fsr::Context>,
    refused: Option<([u32; 2], [u32; 2], u32)>,
    /// Which made the picture before this one (that with the rays: `true`); none: there is nothing before the next.
    last: Option<bool>,
    /// The camera of the picture before, if that with the rays made it and the camera is known for sure.
    camera: Option<rr::View>,
    stands: Option<Stands>,
    /// That with the rays, on its way from [`ahead`].
    early: Option<mpsc::Receiver<Result<Feature, String>>>,
}

/// The last picture Ray Reconstruction made, which stands in its place until another is written over it.
///
/// Should a frame come without what it needs, DLSS alone has to be made for it, in the middle of the game (a stop of a tenth of a second), and makes
/// it in another way. The last one could be shown again instead (after Polka's `dlss.rs`, `RrPicture`). That nothing of the engine's writes into
/// this texture later in a frame is not shown, though, and then a wrong picture would be on the screen: so it is only counted ([`rr::missed`])
/// how often it would happen, and done with `POLKA_RR_HOLD=1`.
#[derive(Clone, Copy)]
struct Stands {
    /// The texture it lies in, and the frame it was made in.
    place: u32,
    frame: u64,
}

impl Stands {
    /// So many frames it may stand. (While the game loads, hundreds of them can pass between two pictures.)
    const MOST: u64 = 2;

    fn may(self, place: u32, frame: u64) -> bool {
        self.place == place && frame.checked_sub(self.frame).is_some_and(|gap| gap <= Self::MOST)
    }
}

/// What became of a picture.
#[derive(Clone, Copy, PartialEq, Eq)]
enum Did {
    Made,
    /// The last one stands in its place.
    Stood,
}

static HOLD: rr::Addition = rr::Addition::for_trying("POLKA_RR_HOLD");
static EARLY: rr::Addition = rr::Addition::new("POLKA_DLSS_EARLY");

static CONTEXTS: Mutex<Option<HashMap<usize, Asked>>> = Mutex::new(None);
/// Features nobody records with any more, which lists on their way may still use.
static LEFT: Mutex<Vec<(Instant, usize, usize)>> = Mutex::new(Vec::new());
/// The same of AMD's contexts.
static LEFT_FSR: Mutex<Vec<(Instant, fsr::Context)>> = Mutex::new(Vec::new());
static NEXT: AtomicUsize = AtomicUsize::new(1);
static MADE: AtomicU64 = AtomicU64::new(0);

pub(super) fn held<T>(lock: &'static Mutex<T>) -> std::sync::MutexGuard<'static, T> {
    lock.lock().unwrap_or_else(|e| e.into_inner())
}

/// The card is through with everything recorded so long ago.
const GONE: Duration = Duration::from_secs(5);

fn leave(feature: Option<Feature>) {
    if let Some(f) = feature {
        held(&LEFT).push((Instant::now(), f.handle, f.params));
    }
}

/// Lets go of features left long ago. The library is ours meanwhile.
fn sweep(ngx: &Ngx) {
    held(&LEFT).retain(|&(since, handle, params)| {
        let stays = since.elapsed() < GONE;
        if !stays {
            // SAFETY: made by the library for us; the card is long through with what used them.
            unsafe {
                (ngx.release)(handle as *mut c_void);
                (ngx.destroy)(params as *mut Params);
            }
        }
        stays
    });
}

/// # Safety
/// `desc` is one of the engine's descriptions, which has a `T` there.
unsafe fn field<T: Copy>(desc: *const u8, at: usize) -> T {
    // SAFETY: by contract.
    unsafe { desc.add(at).cast::<T>().read_unaligned() }
}

extern "system" fn create(context: *mut usize, desc: *const u8, _memory: usize) -> u32 {
    if context.is_null() || desc.is_null() {
        return WRONG;
    }
    // SAFETY: a description of the engine's, by its kind, and its place for the answer.
    unsafe {
        if field::<u64>(desc, 0) != 0x1_0000 {
            return UNKNOWN;
        }
        let mut asked = Asked { flags: field(desc, 0x10), most: [field(desc, 0x14), field(desc, 0x18)], ..Asked::default() };
        // (The engine begins anew with every reset, which is when another upscaler counts.)
        if upscaler::who() == Who::Fsr {
            held(&LEFT_FSR).retain(|(since, _)| since.elapsed() < GONE);
            let device = super::card::get().map(|card| card.device.clone());
            match device.ok_or("there is no card".to_owned()).and_then(|device| fsr::Context::new(&device, desc)) {
                Ok(context) => asked.fsr = Some(context),
                Err(why) => tracing::warn!("FSR: not made: {why}{}", if there() { "; DLSS does it" } else { "" }),
            }
        }
        tracing::info!("upscaler: the engine begins with it: at most {:?}, to {:?}, marks {:#x}", asked.most, [field::<u32>(desc, 0x1C), field::<u32>(desc, 0x20)], asked.flags);
        if asked.fsr.is_none() && upscaler::who() == Who::Dlss {
            asked.early = ahead(asked.flags, asked.most, [field(desc, 0x1C), field(desc, 0x20)]);
        }
        let name = NEXT.fetch_add(1, Relaxed);
        held(&CONTEXTS).get_or_insert_default().insert(name, asked);
        context.write(name);
    }
    DONE
}

/// The engine begins with its upscaler while the game still loads. What the library needs a tenth of a second or two for is made then, by a thread
/// of its own in a list of its own, and not when the first picture is asked for: Ray Reconstruction, and the model of neural rendering, both if
/// they are wanted. None: the first picture has them made, as ever.
fn ahead(flags: u32, most: [u32; 2], output: [u32; 2]) -> Option<mpsc::Receiver<Result<Feature, String>>> {
    let (&ngx, card) = (NGX.get()?, super::card::get()?);
    if !rr::on() || most.contains(&0) || output.contains(&0) || !EARLY.on() {
        return None;
    }
    let (sends, takes) = mpsc::channel();
    let (device, queue) = (card.device.clone(), card.graphics.clone());
    let begun = std::thread::Builder::new().name("pc-dlss-ahead".into()).spawn(move || {
        let since = Instant::now();
        let mut made = Err("it was not begun".to_owned());
        let mut neural = None;
        let ran = in_a_list(&device, &queue, |list| {
            // (First: the game waits for the other.)
            neural = super::neural::ahead(&device, list, output);
            let _one = held(&ONE);
            made = feature(&ngx, flags, list.as_raw(), most, output, flags & AUTO_EXPOSURE != 0, true);
        });
        let gives = |made: Result<Feature, String>| {
            match &made {
                Ok(_) => tracing::info!("DLSS: made ahead of the first picture, in {} ms", since.elapsed().as_millis()),
                Err(why) => tracing::warn!("DLSS: not made ahead of the first picture, which has it made: {why}"),
            }
            // (Nobody waits for it any more: the engine began anew.)
            if let Err(mpsc::SendError(Ok(f))) = sends.send(made) {
                leave(Some(f));
            }
        };
        match ran {
            Ok(through) => {
                super::neural::is_ahead(neural);
                gives(made);
                if let Err(why) = through.wait() {
                    tracing::warn!("DLSS: the list it was made in: {why}");
                }
            }
            Err(why) => {
                leave(made.ok());
                gives(Err(why));
            }
        }
    });
    begun.inspect_err(|e| tracing::warn!("DLSS: no thread makes it ahead of the first picture: {e}")).ok().map(|_| takes)
}

/// A list of ours that is on its way to the card.
struct Through {
    fence: ID3D12Fence,
    _allocator: ID3D12CommandAllocator,
    _list: ID3D12GraphicsCommandList7,
}

impl Through {
    /// Until the card is through with it, which is when what is here may go.
    fn wait(&self) -> Result<(), String> {
        // SAFETY: a fence of ours. (Without an event the call itself waits.)
        unsafe { self.fence.SetEventOnCompletion(1, Default::default()) }.map_err(err("its end"))
    }
}

/// Records with `f` in a list by itself and gives it to `queue`.
fn in_a_list(device: &ID3D12Device, queue: &ID3D12CommandQueue, f: impl FnOnce(&ID3D12GraphicsCommandList7)) -> Result<Through, String> {
    // SAFETY: plain creations; a list of our own, whose allocator stays with it.
    unsafe {
        let fence: ID3D12Fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE).map_err(err("a fence"))?;
        let allocator: ID3D12CommandAllocator = device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).map_err(err("memory for a list"))?;
        let list: ID3D12GraphicsCommandList = device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &allocator, None).map_err(err("a list"))?;
        let list: ID3D12GraphicsCommandList7 = list.cast().map_err(err("a list"))?;
        f(&list);
        list.Close().map_err(err("the list's end"))?;
        queue.ExecuteCommandLists(&[Some(list.cast().map_err(err("a list"))?)]);
        queue.Signal(&fence, 1).map_err(err("a signal"))?;
        Ok(Through { fence, _allocator: allocator, _list: list })
    }
}

extern "system" fn destroy(context: *mut usize, _memory: usize) -> u32 {
    if context.is_null() {
        return WRONG;
    }
    // SAFETY: the engine's place for what `create` gave it.
    let name = unsafe { context.replace(0) };
    match held(&CONTEXTS).get_or_insert_default().remove(&name) {
        Some(asked) => {
            leave(asked.feature);
            leave(asked.rays);
            leave(asked.early.and_then(|early| early.recv().ok()?.ok()));
            held(&LEFT_FSR).extend(asked.fsr.map(|context| (Instant::now(), context)));
        }
        None => return WRONG,
    }
    DONE
}

/// The Halton sequence, by which the picture is moved by parts of a pixel.
fn halton(mut index: i32, base: i32) -> f32 {
    let (mut part, mut sum) = (1.0f32, 0.0f32);
    while index > 0 {
        part /= base as f32;
        sum += part * (index % base) as f32;
        index /= base;
    }
    sum
}

/// How many such places there are for a width drawn and a width shown.
fn phases(render: u32, output: u32) -> i32 {
    (8 * u128::from(output).pow(2)).div_ceil(u128::from(render.max(1)).pow(2)).min(i32::MAX as u128) as i32
}

extern "system" fn query(context: *mut usize, desc: *mut u8) -> u32 {
    if desc.is_null() {
        return WRONG;
    }
    let desc = desc.cast_const();
    if !context.is_null() {
        // SAFETY: the engine's place for what `create` gave it.
        let name = unsafe { context.read() };
        let mut all = held(&CONTEXTS);
        // SAFETY: a description of the engine's.
        let said = all.as_mut().and_then(|all| unsafe { all.get_mut(&name)?.fsr.as_mut()?.query(desc) });
        if let Some(DONE) = said {
            return DONE;
        }
    }
    // SAFETY: a description of the engine's, by its kind, with places for the answers.
    unsafe {
        match field::<u64>(desc, 0) {
            0x1_0004 => {
                let out = field::<*mut i32>(desc, 0x18);
                if out.is_null() {
                    return WRONG;
                }
                out.write(phases(field(desc, 0x10), field(desc, 0x14)));
            }
            0x1_0005 => {
                let (index, count) = (field::<i32>(desc, 0x10), field::<i32>(desc, 0x14));
                let (x, y) = (field::<*mut f32>(desc, 0x18), field::<*mut f32>(desc, 0x20));
                if count <= 0 || x.is_null() || y.is_null() {
                    return WRONG;
                }
                let index = index.rem_euclid(count) + 1;
                x.write(halton(index, 2) - 0.5);
                y.write(halton(index, 3) - 0.5);
            }
            0x1_0008 => {
                let out = field::<*mut [u64; 2]>(desc, 0x10);
                if out.is_null() {
                    return WRONG;
                }
                out.write_unaligned([0; 2]);
            }
            _ => return UNKNOWN,
        }
    }
    DONE
}

/// What the library calls a part of the output's size.
fn quality(part: f32) -> i32 {
    match part {
        p if p >= 0.98 => 5,
        p if p >= 0.65 => 2,
        p if p >= 0.57 => 1,
        p if p >= 0.49 => 0,
        _ => 3,
    }
}

const PRESET_K: u32 = 11;
const PRESET_M: u32 = 13;
/// No model is chosen.
const OURS: u32 = u32::MAX;
static MODEL: AtomicU32 = AtomicU32::new(OURS);

/// The model the player wants, by the library's number.
pub(crate) fn ask_model(model: Option<u32>) {
    MODEL.store(model.unwrap_or(OURS), Relaxed);
}

/// The library is ours, and `list` is open.
fn feature(ngx: &Ngx, flags: u32, list: *mut c_void, render: [u32; 2], output: [u32; 2], auto_exposure: bool, rays: bool) -> Result<Feature, String> {
    let mut params = std::ptr::null_mut();
    // SAFETY: a place for the answer.
    let said = unsafe { (ngx.allocate)(&mut params) };
    if !well(said) || params.is_null() {
        return Err(format!("no parameters ({said:#x})"));
    }
    let map = Map(params);
    let marks = [(flags & HDR != 0, 1), (flags & VECTORS_AT_OUTPUT == 0, 2), (flags & VECTORS_JITTERED != 0, 4), (flags & DEPTH_INVERTED != 0, 8), (auto_exposure, 64)];
    for (name, value) in [(c"CreationNodeMask", 1), (c"VisibilityNodeMask", 1), (c"Width", render[0]), (c"Height", render[1]), (c"OutWidth", output[0]), (c"OutHeight", output[1])] {
        map.u32(name, value);
    }
    map.i32(c"PerfQualityValue", quality(render[0] as f32 / output[0].max(1) as f32));
    map.i32(c"DLSS.Feature.Create.Flags", marks.iter().map(|&(on, bit)| if on { bit } else { 0 }).sum());
    map.i32(c"DLSS.Enable.Output.Subrects", 0);
    map.i32(c"FreeMemOnReleaseFeature", 1);
    let model = if rays { rr::model() } else { MODEL.load(Relaxed) };
    if rays {
        // (One model for all of it, roughness beside the way surfaces face, depth as the engine has it.)
        map.i32(c"DLSS.Denoise.Mode", 1);
        map.u32(c"DLSS.Roughness.Mode", 1);
        map.u32(c"DLSS.Use.HW.Depth", 1);
        for name in [
            c"RayReconstruction.Hint.Render.Preset.DLAA",
            c"RayReconstruction.Hint.Render.Preset.Quality",
            c"RayReconstruction.Hint.Render.Preset.Balanced",
            c"RayReconstruction.Hint.Render.Preset.Performance",
            c"RayReconstruction.Hint.Render.Preset.UltraPerformance",
            c"RayReconstruction.Hint.Render.Preset.UltraQuality",
        ] {
            map.u32(name, model);
        }
    } else {
        map.u32(c"DLSS.Hint.Render.Preset.DLAA", if model == OURS { PRESET_K } else { model });
        for name in [c"DLSS.Hint.Render.Preset.Quality", c"DLSS.Hint.Render.Preset.Balanced", c"DLSS.Hint.Render.Preset.Performance", c"DLSS.Hint.Render.Preset.UltraPerformance"] {
            map.u32(name, if model == OURS { PRESET_M } else { model });
        }
    }
    let mut handle = std::ptr::null_mut();
    // SAFETY: an open list of ours, the parameters just filled, a place for the answer.
    let said = unsafe { (ngx.create)(list, if rays { 13 } else { 1 }, params, &mut handle) };
    if !well(said) || handle.is_null() {
        // SAFETY: made just now.
        unsafe { (ngx.destroy)(params) };
        return Err(format!("{render:?} to {output:?} is refused ({said:#x})"));
    }
    crate::engine::rt_light::rendered(render);
    tracing::info!("{}: made for {render:?} to {output:?}, model {}, number {}", if rays { "Ray Reconstruction" } else { "DLSS" }, letter(model), MADE.fetch_add(1, Relaxed) + 1);
    Ok(Feature { handle: handle as usize, params: params as usize, render, output, auto_exposure, model })
}

/// A model for people.
fn letter(model: u32) -> String {
    match model {
        OURS => "not chosen".into(),
        1..=26 => char::from(b'A' + model as u8 - 1).into(),
        _ => "the library's choice".into(),
    }
}

fn once(why: &str) {
    static SAID: Mutex<Vec<String>> = Mutex::new(Vec::new());
    let mut said = held(&SAID);
    if said.len() < 40 && !said.iter().any(|s| s == why) {
        tracing::warn!("upscaler: a picture without it: {why}");
        said.push(why.to_owned());
    }
}

extern "system" fn dispatch(context: *mut usize, desc: *const u8) -> u32 {
    if context.is_null() || desc.is_null() {
        return WRONG;
    }
    // SAFETY: a description of the engine's.
    if unsafe { field::<u64>(desc, 0) } != 0x1_0001 {
        return UNKNOWN;
    }
    // SAFETY: as above.
    let (name, token) = unsafe { (context.read(), field::<usize>(desc, 0x10)) };
    let mut done = Err("no list of the engine's was found for it".to_owned());
    super::hooks::recording(token, |r| {
        // SAFETY: this thread records into the context; the description is there for the call.
        done = unsafe { evaluate(r, name, desc) };
    });
    match done {
        Ok(()) => DONE,
        Err(why) => {
            once(&why);
            FAILED
        }
    }
}

/// # Safety
/// The recorder's context is this thread's, and `desc` is the engine's description of a picture.
unsafe fn evaluate(r: &mut Recorder, name: usize, desc: *const u8) -> Result<(), String> {
    let renderer = r.renderer();
    // SAFETY: fields of the description, by its header.
    let at = |offset: usize| unsafe { field::<usize>(desc, offset) };
    // SAFETY: as above.
    let pair = |offset: usize| unsafe { field::<[u32; 2]>(desc, offset) };
    // SAFETY: as above.
    let number = |offset: usize| unsafe { field::<f32>(desc, offset) };
    let texture = |offset: usize, what: &str| renderer.texture(at(offset), offset == 0x138).ok_or_else(|| format!("there is no {what} (object {:#x})", at(offset)));
    let (color, depth, vectors, out) = (texture(0x18, "picture")?, texture(0x48, "depth")?, texture(0x78, "movement")?, texture(0x138, "place for it")?);
    let exposure = renderer.textures.get(at(0xA8));
    let (render, output) = (pair(0x178), pair(0x180));
    // SAFETY: as above.
    let reset = unsafe { field::<u8>(desc, 0x198) } != 0;
    let mut all = held(&CONTEXTS);
    let asked = all.as_mut().and_then(|all| all.get_mut(&name)).ok_or("the engine did not begin with it")?;
    // (Nought where the engine has no such mask.)
    let masks = [0xD8, 0x108].map(|offset| renderer.textures.get(at(offset)));
    if let Some(early) = asked.early.take() {
        // (It is waited for if it is not done yet. Why it was not made the log has heard.)
        leave(asked.rays.take());
        asked.rays = early.recv().ok().and_then(Result::ok);
    }
    let auto_exposure = asked.flags & AUTO_EXPOSURE != 0 || exposure.is_none();
    let fits = |f: &Feature, model: u32| f.model == model && f.output == output && render[0] <= f.render[0] && render[1] <= f.render[1] && (f.auto_exposure || !auto_exposure);
    if !asked.feature.as_ref().is_some_and(|f| fits(f, MODEL.load(Relaxed))) {
        leave(asked.feature.take());
        asked.last = asked.last.filter(|rays| *rays);
    }
    if !rr::on() || !asked.rays.as_ref().is_some_and(|f| fits(f, rr::model())) {
        leave(asked.rays.take());
        asked.last = asked.last.filter(|rays| !*rays);
    }
    let jitter = [number(0x168), number(0x16C)];
    let (hdr, vectors_at_output) = (asked.flags & HDR != 0, asked.flags & VECTORS_AT_OUTPUT != 0);
    let with_rays = rr::on() && asked.fsr.is_none();
    let found = with_rays.then(|| rr::find(&renderer, &rr::Wanted { render, jitter, depth: &depth, vectors: &vectors, hdr, vectors_at_output }));
    if !matches!(found, Some(Ok(_))) && asked.feature.is_none() && asked.refused == Some((render, output, MODEL.load(Relaxed))) {
        return Err("it was refused for this size and model".into());
    }
    let frame = renderer.space.frames();
    let of_rays = found.iter().flatten().flat_map(|f| f.textures());
    let used: Vec<_> = [&color, &depth, &vectors, &out].into_iter().chain(&exposure).chain(masks.iter().flatten()).chain(of_rays).cloned().collect();
    let mut done = Err("no list to be had".to_owned());
    let mut neural = None;
    let mut inputs = None;
    let mut kinds = None;
    let said = super::generate::Said {
        render,
        vectors_size: if asked.flags & VECTORS_AT_OUTPUT != 0 { output } else { render },
        vectors_scale: [number(0x170), number(0x174)],
        jitter: [number(0x168), number(0x16C)],
        reset,
        planes: [number(0x19C), number(0x1A0)],
        fov: number(0x1A4),
        inverted: asked.flags & DEPTH_INVERTED != 0,
        vectors_jittered: asked.flags & VECTORS_JITTERED != 0,
    };
    let named = if found.is_some() && asked.fsr.is_none() { (super::clock::RAYS, "DLSS Ray Reconstruction") } else { (super::clock::UPSCALER, "the upscaler") };
    let record = |list: &ID3D12GraphicsCommandList7| {
        turn(list, &out.resource, Is::Home, Is::Written);
        if let Some(context) = &mut asked.fsr {
            let textures = [Some(&color), Some(&depth), Some(&vectors), exposure.as_ref(), masks[0].as_ref(), masks[1].as_ref()];
            let mut read: Vec<_> = textures.into_iter().flatten().collect();
            read.sort_by_key(|t| t.id);
            read.dedup_by_key(|t| t.id);
            read.iter().for_each(|t| turn(list, &t.resource, Is::Home, Is::Read));
            let [a, b, c, d, e, f] = textures.map(|t| t.map(|t| &t.resource));
            // SAFETY: the engine's description; an open list of ours, which keeps the textures.
            done = unsafe { context.record(list, desc, [a, b, c, d, e, f, Some(&out.resource)], sharpen::strength()) }.map(|()| Did::Made);
            read.iter().for_each(|t| turn(list, &t.resource, Is::Read, Is::Home));
            turn(list, &out.resource, Is::Written, Is::Home);
            if done.is_ok() {
                inputs = super::generate::copied(list, &depth, &vectors, said);
            }
            neural = super::neural::copied(list, &depth, &vectors, said, inputs.as_ref().map(|i| &i.copies), None);
            return;
        }
        let Some(ngx) = NGX.get() else {
            done = Err("neither FSR nor DLSS is there".into());
            turn(list, &out.resource, Is::Written, Is::Home);
            return;
        };
        let _one = held(&ONE);
        sweep(ngx);
        // (To be sharpened, the picture goes into a texture of ours first.)
        let between = sharpen::between(&renderer.device, &out, output);
        if let Some(between) = &between {
            turn(list, between, Is::Home, Is::Written);
        }
        let most = [asked.most[0].max(render[0]), asked.most[1].max(render[1])];
        // What both of its kinds are told; the answer of the library.
        let make = |f: &Feature, fresh: bool| {
            let map = Map(f.params as *mut Params);
            map.resource(c"Color", color.resource.as_raw());
            map.resource(c"Output", between.as_ref().unwrap_or(&out.resource).as_raw());
            map.resource(c"Depth", depth.resource.as_raw());
            map.resource(c"MotionVectors", vectors.resource.as_raw());
            map.resource(c"ExposureTexture", exposure.as_ref().map_or(std::ptr::null_mut(), |t| t.resource.as_raw()));
            let or_one = |v: f32| if v == 0.0 { 1.0 } else { v };
            for (name, value) in [
                (c"Jitter.Offset.X", jitter[0]),
                (c"Jitter.Offset.Y", jitter[1]),
                (c"MV.Scale.X", or_one(number(0x170))),
                (c"MV.Scale.Y", or_one(number(0x174))),
                (c"Sharpness", 0.0),
                (c"DLSS.Pre.Exposure", or_one(number(0x194))),
                (c"DLSS.Exposure.Scale", 1.0),
                (c"FrameTimeDeltaInMsec", number(0x190)),
            ] {
                map.f32(name, value);
            }
            map.i32(c"Reset", i32::from(reset || fresh));
            map.u32(c"DLSS.Render.Subrect.Dimensions.Width", render[0]);
            map.u32(c"DLSS.Render.Subrect.Dimensions.Height", render[1]);
            // SAFETY: an open list of ours; the feature and the textures stay for as long as the card needs them.
            let said = unsafe { (ngx.evaluate)(list.as_raw(), f.handle as *const c_void, map.0, std::ptr::null()) };
            if well(said) { Ok(()) } else { Err(format!("the library refuses a picture ({said:#x})")) }
        };
        done = (|| {
            let mut why = None;
            if let Some(found) = &found {
                let made = (|| {
                    let found = found.as_ref().map_err(|why| (false, why.clone()))?;
                    let before = asked.camera.filter(|_| asked.last == Some(true) && !reset);
                    let with = rr::With {
                        picture: &color,
                        vectors: &vectors,
                        scale: [number(0x170), number(0x174)],
                        masks: masks.each_ref().map(Option::as_ref),
                        before,
                        kinds: super::neural::wants_kinds(),
                    };
                    let refused = |why| (true, why);
                    let guides = rr::guides(&renderer.device, list, found, &with, render).map_err(refused)?;
                    if asked.rays.is_none() {
                        asked.rays = Some(feature(ngx, asked.flags, list.as_raw(), most, output, auto_exposure, true).map_err(refused)?);
                    }
                    let f = asked.rays.as_ref().ok_or((true, "it is not made".to_owned()))?;
                    let map = Map(f.params as *mut Params);
                    let names = [c"DLSS.Input.DiffuseAlbedo", c"DLSS.Input.SpecularAlbedo", c"GBuffer.Normals", c"DLSSD.SpecularHitDistance"];
                    names.iter().zip(&guides.surfaces).for_each(|(name, guide)| map.resource(name, guide.as_raw()));
                    map.resource(c"GBuffer.Roughness", std::ptr::null_mut());
                    for (name, guide) in [(c"DLSS.Input.Bias.Current.Color.Mask", &guides.mask), (c"GBuffer.SpecularMvec", &guides.moved)] {
                        map.resource(name, guide.as_ref().map_or(std::ptr::null_mut(), |t| t.as_raw()));
                    }
                    let (of_world, projection) = (found.view.of_world(), found.view.projection);
                    map.pointer(c"WorldToViewMatrix", of_world.as_ptr().cast());
                    map.pointer(c"ViewToClipMatrix", projection.as_ptr().cast());
                    make(f, asked.last != Some(true)).map_err(refused)?;
                    asked.camera = Some(found.view).filter(|_| found.sure);
                    Ok(guides.kinds)
                })();
                match made {
                    Ok(surfaces) => {
                        rr::made();
                        kinds = surfaces;
                        asked.last = Some(true);
                        asked.stands = Some(Stands { place: out.id, frame });
                        asked.steady += 1;
                        // (It has done all of them for a while: the other gives its memory back.)
                        if asked.steady == 300 {
                            leave(asked.feature.take());
                        }
                        return Ok(Did::Made);
                    }
                    Err((refused, said)) => {
                        if refused {
                            rr::refused();
                        }
                        why = Some(said);
                    }
                }
            }
            asked.camera = None;
            if let Some(why) = why {
                let could = rr::on() && asked.feature.is_none() && asked.stands.is_some_and(|s| s.may(out.id, frame));
                let stands = could && HOLD.on();
                rr::missed(&why, could, stands);
                if stands {
                    // (Its past lacks a picture now: it begins anew. What surfaces the picture shows is still there.)
                    asked.last = None;
                    kinds = rr::last_kinds();
                    return Ok(Did::Stood);
                }
            }
            (asked.steady, asked.stands) = (0, None);
            if asked.feature.is_none() {
                match feature(ngx, asked.flags, list.as_raw(), most, output, auto_exposure, false) {
                    Ok(f) => asked.feature = Some(f),
                    Err(why) => {
                        asked.refused = Some((render, output, MODEL.load(Relaxed)));
                        return Err(why);
                    }
                }
            }
            let f = asked.feature.as_ref().ok_or("it is not made")?;
            // (The engine's own mask as it is: this one takes no other.)
            let mask = masks[0].as_ref().filter(|m| rr::mask_format(m, render).is_some() && rr::masks_too());
            Map(f.params as *mut Params).resource(c"DLSS.Input.Bias.Current.Color.Mask", mask.map_or(std::ptr::null_mut(), |t| t.resource.as_raw()));
            let done = make(f, asked.last != Some(false));
            asked.last = done.is_ok().then_some(false);
            done.map(|()| Did::Made)
        })();
        match &between {
            Some(between) if done == Ok(Did::Made) => sharpen::record(&renderer.device, list, between, &out, output, hdr),
            Some(between) => turn(list, between, Is::Written, Is::Home),
            None => {}
        }
        turn(list, &out.resource, Is::Written, Is::Home);
        // (Between a picture and itself there is nothing to be made.)
        if done == Ok(Did::Made) {
            inputs = super::generate::copied(list, &depth, &vectors, said);
        }
        neural = super::neural::copied(list, &depth, &vectors, said, inputs.as_ref().map(|i| &i.copies), kinds.take());
    };
    // SAFETY: the caller's.
    unsafe { r.aside_as(named, &used, record) };
    if let Some(inputs) = inputs {
        super::generate::recorded(r.last(), inputs);
    }
    if let Some(inputs) = neural {
        super::neural::recorded(r.last(), inputs);
    }
    done.map(|_| ())
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use windows::Win32::Graphics::Dxgi::Common::*;

    #[test]
    fn places_within_a_pixel_are_as_many_as_the_guide_says() {
        assert_eq!([phases(2560, 2560), phases(1280, 2560), phases(1707, 2560)], [8, 32, 18]);
        let all: Vec<[f32; 2]> = (1..=8).map(|i| [halton(i, 2) - 0.5, halton(i, 3) - 0.5]).collect();
        assert!(all.iter().flatten().all(|v| (-0.5..0.5).contains(v)));
        assert_eq!(all[0][0], 0.0);
    }

    #[test]
    fn the_last_picture_stands_for_two_frames_in_its_own_place() {
        let last = Stands { place: 7, frame: 100 };
        assert_eq!([100, 101, 102, 103].map(|frame| last.may(7, frame)), [true, true, true, false]);
        // (Another texture, or a frame counted anew.)
        assert!(!last.may(8, 101) && !last.may(7, 3));
    }

    /// NVIDIA's library itself: made ahead in a list of its own, with the model we choose, and a picture with all that it is told besides.
    #[test]
    #[ignore = "needs a card and a driver that have it, and NVIDIA's files (DARNER_DLSS_PATH)"]
    fn the_library_takes_the_mask_and_where_mirrored_things_were() {
        let gpu = super::super::testgpu::Gpu::get().expect("a card");
        println!("{:?}", prepare(&gpu.device, &super::super::nvidia_files::folders()));
        let ngx = NGX.get().expect("the driver's part");
        rr::driver_is(0x0020_0000_0010_0000 + 2140);
        assert_eq!(rr::model(), 6);
        let size = [1280, 720];
        let mut made = Err(String::new());
        let through = in_a_list(&gpu.device, &gpu.queue, |list| made = feature(ngx, HDR | DEPTH_INVERTED, list.as_raw(), size, size, true, true));
        through.expect("a list").wait().expect("its end");
        let f = made.expect("Ray Reconstruction");
        let map = Map(f.params as *mut Params);
        let of = |format| super::super::passes::texture(&gpu.device, size, format).expect("a texture");
        let named = [
            (c"Color", DXGI_FORMAT_R11G11B10_FLOAT),
            (c"Output", DXGI_FORMAT_R11G11B10_FLOAT),
            (c"Depth", DXGI_FORMAT_R32_FLOAT),
            (c"MotionVectors", DXGI_FORMAT_R16G16_FLOAT),
            (c"DLSS.Input.DiffuseAlbedo", DXGI_FORMAT_R16G16B16A16_FLOAT),
            (c"DLSS.Input.SpecularAlbedo", DXGI_FORMAT_R16G16B16A16_FLOAT),
            (c"GBuffer.Normals", DXGI_FORMAT_R16G16B16A16_FLOAT),
            (c"DLSSD.SpecularHitDistance", DXGI_FORMAT_R16_FLOAT),
            (c"DLSS.Input.Bias.Current.Color.Mask", DXGI_FORMAT_R8_UNORM),
            (c"GBuffer.SpecularMvec", DXGI_FORMAT_R16G16_FLOAT),
        ];
        let named = named.map(|(name, format)| (name, of(format)));
        named.iter().for_each(|(name, t)| map.resource(name, t.as_raw()));
        let same: [[f32; 4]; 4] = std::array::from_fn(|r| std::array::from_fn(|c| f32::from(u8::from(r == c))));
        map.pointer(c"WorldToViewMatrix", same.as_ptr().cast());
        map.pointer(c"ViewToClipMatrix", same.as_ptr().cast());
        // (It refuses a picture of which it is not told all it asks for, as [`evaluate`] does.)
        [c"MV.Scale.X", c"MV.Scale.Y", c"DLSS.Pre.Exposure", c"DLSS.Exposure.Scale", c"FrameTimeDeltaInMsec"].iter().for_each(|name| map.f32(name, 1.0));
        [c"Jitter.Offset.X", c"Jitter.Offset.Y"].iter().for_each(|name| map.f32(name, 0.1));
        [c"ExposureTexture", c"GBuffer.Roughness"].iter().for_each(|name| map.resource(name, std::ptr::null_mut()));
        map.u32(c"DLSS.Render.Subrect.Dimensions.Width", size[0]);
        map.u32(c"DLSS.Render.Subrect.Dimensions.Height", size[1]);
        // The picture before is there from the second on.
        for reset in [1, 0, 0] {
            map.i32(c"Reset", reset);
            let mut said = 0;
            gpu.run(|list| {
                turn(list, &named[1].1, Is::Home, Is::Written);
                // SAFETY: an open list; all live until it has run.
                said = unsafe { (ngx.evaluate)(list.as_raw(), f.handle as *const c_void, map.0, std::ptr::null()) };
                turn(list, &named[1].1, Is::Written, Is::Home);
            });
            assert!(well(said), "{said:#x}");
        }
        println!("{:?}", gpu.complaints());
    }

    /// Ray Reconstruction at 2560x1440, native, with all it is told in made-up textures: for the measurements.
    pub(crate) struct RaysAlone {
        named: [(&'static CStr, ID3D12Resource); 10],
        feature: Option<Feature>,
        same: Box<[[f32; 4]; 4]>,
        pub(crate) begun: bool,
    }

    impl RaysAlone {
        pub(crate) fn new(gpu: &super::super::testgpu::Gpu, model: u32) -> RaysAlone {
            let ngx = NGX.get().expect("the driver's part");
            rr::driver_is(0x0020_0000_0010_0000 + 2140);
            rr::ask_model(Some(model));
            let size = [2560, 1440];
            let named = [
                (c"Color", DXGI_FORMAT_R11G11B10_FLOAT),
                (c"Output", DXGI_FORMAT_R11G11B10_FLOAT),
                (c"Depth", DXGI_FORMAT_R32_FLOAT),
                (c"MotionVectors", DXGI_FORMAT_R16G16_FLOAT),
                (c"DLSS.Input.DiffuseAlbedo", DXGI_FORMAT_R16G16B16A16_FLOAT),
                (c"DLSS.Input.SpecularAlbedo", DXGI_FORMAT_R16G16B16A16_FLOAT),
                (c"GBuffer.Normals", DXGI_FORMAT_R16G16B16A16_FLOAT),
                (c"DLSSD.SpecularHitDistance", DXGI_FORMAT_R16_FLOAT),
                (c"DLSS.Input.Bias.Current.Color.Mask", DXGI_FORMAT_R8_UNORM),
                (c"GBuffer.SpecularMvec", DXGI_FORMAT_R16G16_FLOAT),
            ]
            .map(|(name, format)| (name, super::super::passes::texture(&gpu.device, size, format).expect("a texture")));
            let mut made = Err(String::new());
            let through = in_a_list(&gpu.device, &gpu.queue, |list| made = feature(ngx, HDR | DEPTH_INVERTED, list.as_raw(), size, size, true, true));
            through.expect("a list").wait().expect("its end");
            let f = made.expect("Ray Reconstruction");
            let same = Box::new(std::array::from_fn(|r| std::array::from_fn(|c| f32::from(u8::from(r == c)))));
            let map = Map(f.params as *mut Params);
            named.iter().for_each(|(name, t): &(&CStr, ID3D12Resource)| map.resource(name, t.as_raw()));
            let all = RaysAlone { named, feature: Some(f), same, begun: false };
            map.pointer(c"WorldToViewMatrix", all.same.as_ptr().cast());
            map.pointer(c"ViewToClipMatrix", all.same.as_ptr().cast());
            [c"MV.Scale.X", c"MV.Scale.Y", c"DLSS.Pre.Exposure", c"DLSS.Exposure.Scale", c"FrameTimeDeltaInMsec"].iter().for_each(|name| map.f32(name, 1.0));
            [c"Jitter.Offset.X", c"Jitter.Offset.Y"].iter().for_each(|name| map.f32(name, 0.1));
            [c"ExposureTexture", c"GBuffer.Roughness"].iter().for_each(|name| map.resource(name, std::ptr::null_mut()));
            map.u32(c"DLSS.Render.Subrect.Dimensions.Width", size[0]);
            map.u32(c"DLSS.Render.Subrect.Dimensions.Height", size[1]);
            all
        }

        /// One picture, into a list of either kind that is open.
        pub(crate) fn record(&mut self, list: &ID3D12GraphicsCommandList7) {
            let (ngx, f) = (NGX.get().expect("the driver's part"), self.feature.as_ref().expect("made"));
            let map = Map(f.params as *mut Params);
            map.i32(c"Reset", i32::from(!std::mem::replace(&mut self.begun, true)));
            turn(list, &self.named[1].1, Is::Home, Is::Written);
            // SAFETY: an open list; whoever records it keeps this until it has run.
            let said = unsafe { (ngx.evaluate)(list.as_raw(), f.handle as *const c_void, map.0, std::ptr::null()) };
            assert!(well(said), "{said:#x}");
            turn(list, &self.named[1].1, Is::Written, Is::Home);
        }
    }

    impl RaysAlone {
        /// Pictures that no card can keep small, in place of empty ones; `shift` tells one frame's from another's.
        pub(crate) fn noisy(&self, gpu: &super::super::testgpu::Gpu, shift: u32) {
            let [w, h] = [2560u32, 1440];
            let mut seed = 0x9e37_79b9u32 ^ shift.wrapping_mul(0x85eb_ca77);
            let mut next = move || {
                seed ^= seed << 13;
                seed ^= seed >> 17;
                seed ^= seed << 5;
                seed
            };
            for (name, texture) in &self.named {
                // SAFETY: a plain question.
                let format = unsafe { texture.GetDesc() }.Format;
                // (Halves between a half and one: 0x3800 to 0x3bff.)
                let half = |r: u32| (0x3800 | (r & 0x3ff)) as u16;
                let each: u32 = match format {
                    DXGI_FORMAT_R16G16B16A16_FLOAT => 8,
                    DXGI_FORMAT_R16_FLOAT => 2,
                    DXGI_FORMAT_R8_UNORM => 1,
                    _ => 4,
                };
                if *name == c"Output" {
                    continue;
                }
                let pitch = (w * each).next_multiple_of(256);
                let mut bytes = Vec::with_capacity((pitch * h) as usize);
                for _ in 0..h {
                    for _ in 0..w {
                        let r = next();
                        match format {
                            DXGI_FORMAT_R16G16B16A16_FLOAT => [half(r), half(r >> 10), half(r >> 20), half(r >> 5)].iter().for_each(|v| bytes.extend(v.to_le_bytes())),
                            DXGI_FORMAT_R16G16_FLOAT => [half(r), half(r >> 10)].iter().for_each(|v| bytes.extend(v.to_le_bytes())),
                            DXGI_FORMAT_R16_FLOAT => bytes.extend(half(r).to_le_bytes()),
                            DXGI_FORMAT_R8_UNORM => bytes.push(0),
                            DXGI_FORMAT_R32_FLOAT => bytes.extend((0.01 + (r & 0xffff) as f32 * 1e-7).to_le_bytes()),
                            // (Eleven, eleven and ten bits: each of an exponent of 14 and a fraction of its own.)
                            _ => bytes.extend(((14 << 6 | r & 63) | (14 << 6 | r >> 6 & 63) << 11 | (14 << 5 | r >> 12 & 31) << 22).to_le_bytes()),
                        }
                    }
                    bytes.resize(bytes.len().next_multiple_of(256), 0);
                }
                let rows = super::super::testgpu::committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, bytes.len() as u64, D3D12_RESOURCE_FLAG_NONE);
                gpu.write_buffer(&rows, 0, &bytes);
                gpu.copy_rows(texture, &rows, format, [w, h], pitch, true);
            }
        }
    }

    impl Drop for RaysAlone {
        fn drop(&mut self) {
            leave(self.feature.take());
        }
    }

    /// What each model of Ray Reconstruction costs alone on the card at 2560x1440, native, as we ask for it.
    #[test]
    #[ignore = "a measurement, with NVIDIA's files (DARNER_DLSS_PATH)"]
    fn what_each_ray_model_costs() {
        let gpu = super::super::testgpu::Gpu::get().expect("a card");
        println!("{:?}", prepare(&gpu.device, &super::super::nvidia_files::folders()));
        let mut heap: Option<ID3D12QueryHeap> = None;
        let desc = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 };
        // SAFETY: plain creations and questions.
        let ticks = unsafe {
            gpu.device.CreateQueryHeap(&desc, &mut heap).expect("a clock");
            gpu.queue.GetTimestampFrequency().expect("its pace") as f64 / 1000.0
        };
        let heap = heap.expect("a clock");
        let answers = super::super::testgpu::committed(&gpu.device, D3D12_HEAP_TYPE_READBACK, 16, D3D12_RESOURCE_FLAG_NONE);
        for (round, model) in [(0, 4), (0, 5), (0, 6), (1, 4), (1, 5), (1, 6), (2, 5), (2, 6), (3, 6)] {
            let mut rays = RaysAlone::new(&gpu, model);
            // (The first two rounds with empty pictures.)
            if round > 1 {
                rays.noisy(&gpu, round);
            }
            let mut took = Vec::new();
            for _ in 0..120 {
                gpu.run(|list| {
                    // SAFETY: an open list; all live until it has run.
                    unsafe { list.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 0) };
                    rays.record(list);
                    // SAFETY: as above.
                    unsafe {
                        list.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 1);
                        list.ResolveQueryData(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &answers, 0);
                    }
                });
                let mut seen = std::ptr::null_mut();
                // SAFETY: a buffer of ours with both numbers, which the card has written.
                let [from, to] = unsafe {
                    answers.Map(0, None, Some(&mut seen)).expect("mapped");
                    let both = seen.cast::<[u64; 2]>().read();
                    answers.Unmap(0, None);
                    both
                };
                took.push((to - from) as f64 / ticks);
            }
            took.drain(..20);
            took.sort_by(f64::total_cmp);
            println!("Ray Reconstruction, model {}: {:.2} ms, a tenth below {:.2}, a tenth above {:.2} ({round})", letter(model), took[50], took[10], took[89]);
        }
        println!("{:?}", gpu.complaints());
    }

    #[test]
    fn the_engine_s_questions_are_answered() {
        let mut count = 0i32;
        let mut desc = [0u64; 4];
        desc[0] = 0x1_0004;
        desc[2] = 1280 | 2560 << 32;
        desc[3] = &raw mut count as u64;
        assert_eq!((query(std::ptr::null_mut(), desc.as_mut_ptr().cast()), count), (DONE, 32));
        desc[0] = 5;
        assert_eq!(query(std::ptr::null_mut(), desc.as_mut_ptr().cast()), UNKNOWN);
    }
}
