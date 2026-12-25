//! NVIDIA's Streamline (`sl.interposer.dll` and what belongs to it): DLSS frame generation whose pictures Streamline makes, puts into the window and
//! gives their time itself, on cards that have it with the display's own clock (docs/PC_RENDER.md, "Streamline"). From VODKA's `streamline.rs`, which
//! is after Darner's (GPL-3.0-or-later). The other way is ours ([`super::dlssg`], [`super::screen`]): the same library, and our thread sees to the time.
//!
//! It has to be there before the window has its buffers, for these are its own then ([`factory`]): so it is chosen at the start (`DARNER_FG_BACKEND`,
//! the menu's row). The device and the queues stay as they are ("manual hooking"). Low latency goes through it as well ([`super::reflex`]).
//!
//! Of each frame it is told, by the number Reflex has for it: the camera, and the depth and the movements of its points, where the frame's picture is
//! made ([`camera`], [`tag`]); at the present the picture without the interface, and the interface alone with how much it covers. It makes its pictures
//! of the one and lays the other over them as it is: the map, the subtitles and our panels are in no generated picture's making. What it is given it
//! copies in the list it is given it in, so nothing of ours has to wait for it.
//!
//! The files are in the folder `DARNER_STREAMLINE_DIR` names, else in `streamline` beside the program, else with the player's other files of NVIDIA's.
//! Streamline sets the driver's part (NGX) up with its own folders, and DLSS's models are found only there from then on: so ours go with them.
use std::ffi::{CStr, c_char, c_void};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::*};
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};

use windows::Win32::Graphics::Direct3D12::{ID3D12Device, ID3D12GraphicsCommandList7, ID3D12Resource};
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::IDXGIFactory5;
use windows::core::Interface;

use super::generate::{Said, View, single};

/// 2.14.16, whose structures these are.
const SDK: u64 = (2 << 48) | (14 << 32) | (16 << 16) | 0xfedc;

const REFLEX: u32 = 3;
const PCL: u32 = 4;
const DLSS_G: u32 = 1000;

/// `PreferenceFlags`: no tracking of lists, manual hooking, tags by frame, no text on the screen.
const HOW: u64 = 1 << 0 | 1 << 2 | 1 << 7 | 1 << 8;

/// `sl::Result`: little of the card's memory is left. It works all the same.
const LITTLE_MEMORY: i32 = 39;

/// What a texture is (`sl_core_types.h`).
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
#[repr(u32)]
pub(super) enum Is {
    Depth = 0,
    Movements = 1,
    /// The picture without the interface.
    Scene = 2,
    /// The interface alone; its colours are multiplied by how much they cover.
    Interface = 23,
    /// Where everything went when the picture was turned.
    Field = 50,
}

/// `ResourceLifecycle::eOnlyValidNow`: it is copied in the list it is named with.
const NOW: u32 = 0;
/// `DLSSGFlags::eRetainResourcesWhenOff`.
const KEEPS: u32 = 1 << 3;

const INVALID_FLOAT: f32 = f32::MAX;

#[repr(C)]
#[derive(Clone, Copy)]
struct Guid(u32, u16, u16, [u8; 8]);

/// `sl::BaseStructure`.
#[repr(C)]
struct Base {
    next: *mut c_void,
    kind: Guid,
    version: usize,
}

impl Base {
    const fn new(kind: Guid, version: usize) -> Self {
        Base { next: std::ptr::null_mut(), kind, version }
    }
}

#[repr(C)]
struct Preferences {
    base: Base,
    show_console: bool,
    log_level: u32,
    paths_to_plugins: *const *const u16,
    num_paths_to_plugins: u32,
    path_to_logs_and_data: *const u16,
    allocate_callback: *const c_void,
    release_callback: *const c_void,
    log_message_callback: Option<unsafe extern "C" fn(u32, *const c_char)>,
    flags: u64,
    features_to_load: *const u32,
    num_features_to_load: u32,
    application_id: u32,
    engine: u32,
    engine_version: *const c_char,
    project_id: *const c_char,
    render_api: u32,
}

/// `sl::AdapterInfo`.
#[repr(C)]
struct AdapterInfo {
    base: Base,
    device_luid: *mut u8,
    device_luid_size_in_bytes: u32,
    vk_physical_device: *mut c_void,
}

#[repr(C)]
struct Viewport {
    base: Base,
    value: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub(super) struct Extent {
    pub(super) top: u32,
    pub(super) left: u32,
    pub(super) width: u32,
    pub(super) height: u32,
}

#[repr(C)]
struct Resource {
    base: Base,
    kind: u8,
    native: *mut c_void,
    memory: *mut c_void,
    view: *mut c_void,
    state: u32,
    width: u32,
    height: u32,
    native_format: u32,
    mip_levels: u32,
    array_layers: u32,
    gpu_virtual_address: u64,
    flags: u32,
    usage: u32,
    internal_flags: u16,
    reserved: u16,
}

#[repr(C)]
struct ResourceTag {
    base: Base,
    resource: *mut Resource,
    kind: u32,
    lifecycle: u32,
    extent: Extent,
}

/// `sl::Constants` (version 2). Matrices are row-major, without jitter.
#[repr(C)]
pub(super) struct Constants {
    base: Base,
    pub(super) view_to_clip: [[f32; 4]; 4],
    pub(super) clip_to_view: [[f32; 4]; 4],
    pub(super) clip_to_lens_clip: [[f32; 4]; 4],
    pub(super) clip_to_prev_clip: [[f32; 4]; 4],
    pub(super) prev_clip_to_clip: [[f32; 4]; 4],
    /// In render pixels.
    pub(super) jitter: [f32; 2],
    pub(super) mvec_scale: [f32; 2],
    pub(super) pinhole_offset: [f32; 2],
    pub(super) position: [f32; 3],
    pub(super) up: [f32; 3],
    pub(super) right: [f32; 3],
    pub(super) forward: [f32; 3],
    pub(super) near: f32,
    pub(super) far: f32,
    /// Vertical, radians.
    pub(super) fov: f32,
    pub(super) aspect: f32,
    motion_vectors_invalid_value: f32,
    pub(super) depth_inverted: u8,
    pub(super) camera_motion_included: u8,
    pub(super) motion_vectors_3d: u8,
    pub(super) reset: u8,
    pub(super) orthographic: u8,
    pub(super) motion_vectors_dilated: u8,
    pub(super) motion_vectors_jittered: u8,
    pub(super) min_relative_linear_depth_object_separation: f32,
}

impl Constants {
    /// Of a frame seen from `view`, the one before from `earlier`.
    pub(super) fn of(view: &View, earlier: &View, said: &Said, reset: bool) -> Constants {
        let or_one = |v: f32| if v == 0.0 { 1.0 } else { v };
        let [right, up, forward, position] = view.axes();
        Constants {
            view_to_clip: single(&view.to_clip),
            clip_to_view: single(&view.from_clip),
            clip_to_prev_clip: single(&view.to(earlier)),
            prev_clip_to_clip: single(&earlier.to(view)),
            jitter: said.jitter,
            // (A movement across the whole picture is one.)
            mvec_scale: [0, 1].map(|i| or_one(said.vectors_scale[i]) / said.vectors_size[i].max(1) as f32),
            position,
            up,
            right,
            forward,
            near: view.near,
            far: view.far,
            fov: view.fov,
            aspect: view.aspect,
            depth_inverted: said.inverted.into(),
            motion_vectors_jittered: said.vectors_jittered.into(),
            reset: reset.into(),
            ..Constants::default()
        }
    }
}

impl Default for Constants {
    fn default() -> Self {
        let identity = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]];
        Constants {
            base: Base::new(Guid(0xdcd35ad7, 0x4e4a, 0x4bad, [0xa9, 0x0c, 0xe0, 0xc4, 0x9e, 0xb2, 0x3a, 0xfe]), 2),
            view_to_clip: identity,
            clip_to_view: identity,
            clip_to_lens_clip: identity,
            clip_to_prev_clip: identity,
            prev_clip_to_clip: identity,
            jitter: [0.0; 2],
            mvec_scale: [1.0; 2],
            pinhole_offset: [0.0; 2],
            position: [0.0; 3],
            up: [0.0, 1.0, 0.0],
            right: [1.0, 0.0, 0.0],
            forward: [0.0, 0.0, 1.0],
            near: INVALID_FLOAT,
            far: INVALID_FLOAT,
            fov: INVALID_FLOAT,
            aspect: INVALID_FLOAT,
            motion_vectors_invalid_value: INVALID_FLOAT,
            depth_inverted: 0,
            camera_motion_included: 1,
            motion_vectors_3d: 0,
            reset: 0,
            orthographic: 0,
            motion_vectors_dilated: 0,
            motion_vectors_jittered: 0,
            min_relative_linear_depth_object_separation: 40.0,
        }
    }
}

/// `sl::DLSSGOptions` (version 5).
#[repr(C)]
struct DlssgOptions {
    base: Base,
    mode: u32,
    num_frames_to_generate: u32,
    flags: u32,
    dynamic_res_width: u32,
    dynamic_res_height: u32,
    num_back_buffers: u32,
    mvec_depth_width: u32,
    mvec_depth_height: u32,
    color_width: u32,
    color_height: u32,
    color_buffer_format: u32,
    mvec_buffer_format: u32,
    depth_buffer_format: u32,
    hudless_buffer_format: u32,
    ui_buffer_format: u32,
    on_error_callback: *const c_void,
    reserved15: u8,
    queue_parallelism_mode: u32,
    enable_user_interface_recomposition: u8,
    dynamic_target_frame_rate: f32,
}

/// `sl::DLSSGState` (version 4).
#[repr(C)]
struct DlssgState {
    base: Base,
    estimated_vram_usage_in_bytes: u64,
    status: u32,
    min_width_or_height: u32,
    num_frames_actually_presented: u32,
    num_frames_to_generate_max: u32,
    reserved4: u8,
    is_vsync_support_available: u8,
    inputs_processing_completion_fence: *mut c_void,
    last_present_inputs_processing_completion_fence_value: u64,
    is_dynamic_mfg_supported: u8,
}

/// `sl::ReflexOptions`.
#[repr(C)]
struct ReflexOptions {
    base: Base,
    mode: u32,
    frame_limit_us: u32,
    use_markers_to_optimize: bool,
    virtual_key: u16,
    id_thread: u32,
}

const _: () = {
    assert!(size_of::<Base>() == 32);
    assert!(size_of::<Preferences>() == 144);
    assert!(size_of::<Viewport>() == 40);
    assert!(size_of::<AdapterInfo>() == 56);
    assert!(size_of::<Resource>() == 112);
    assert!(size_of::<ResourceTag>() == 64);
    assert!(size_of::<Constants>() == 456);
    assert!(size_of::<DlssgOptions>() == 120);
    assert!(size_of::<DlssgState>() == 88);
    assert!(size_of::<ReflexOptions>() == 48);
};

type Token = *const c_void;

struct Api {
    upgrade: unsafe extern "C" fn(*mut *mut c_void) -> i32,
    token: unsafe extern "C" fn(*mut Token, *const u32) -> i32,
    constants: unsafe extern "C" fn(*const Constants, Token, *const Viewport) -> i32,
    tag: unsafe extern "C" fn(Token, *const Viewport, *const ResourceTag, u32, *mut c_void) -> i32,
    options: unsafe extern "C" fn(*const Viewport, *const DlssgOptions) -> i32,
    state: unsafe extern "C" fn(*const Viewport, *mut DlssgState, *const DlssgOptions) -> i32,
    reflex: unsafe extern "C" fn(*const ReflexOptions) -> i32,
    sleep: unsafe extern "C" fn(Token) -> i32,
    marker: unsafe extern "C" fn(u32, Token) -> i32,
}

static API: OnceLock<Result<Api, String>> = OnceLock::new();
/// It does not generate in this run any more: ours does.
static FAILED: AtomicBool = AtomicBool::new(false);
/// How many it makes to a frame at the most here, as far as it is known.
static MOST: AtomicU32 = AtomicU32::new(super::generate::MOST);
/// (Of its functions these are for one thread at a time: the options and what it says of itself.)
static ONE: Mutex<()> = Mutex::new(());

fn one() -> MutexGuard<'static, ()> {
    ONE.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Whether the player wants it.
fn wanted() -> bool {
    std::env::var("DARNER_FG_BACKEND").is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "streamline" | "sl"))
}

/// The window's buffers and low latency are its own.
pub(super) fn active() -> bool {
    matches!(API.get(), Some(Ok(_)))
}

/// It makes the generated pictures.
pub(crate) fn generates() -> bool {
    active() && !FAILED.load(Relaxed)
}

/// The most pictures to a frame.
pub(super) fn most() -> u32 {
    MOST.load(Relaxed)
}

/// It is of no use here: ours makes the pictures from now on.
pub(super) fn fails(why: &str) {
    if !FAILED.swap(true, Relaxed) {
        tracing::warn!("Streamline: it makes no pictures here, ours does from now on: {why}");
        off();
    }
}

fn api() -> Option<&'static Api> {
    API.get()?.as_ref().ok()
}

/// Gets it ready if it is wanted: behind the device, before DLSS and before the window has its buffers.
pub(super) fn install(device: &ID3D12Device) {
    if !wanted() {
        return;
    }
    match API.get_or_init(|| load(device)) {
        Ok(_) => tracing::info!("Streamline: it is there: the window's buffers, the generated pictures and low latency are its own"),
        Err(why) => tracing::warn!("Streamline: not to be had, ours makes the generated pictures: {why}"),
    }
}

fn wide(text: &std::ffi::OsStr) -> Vec<u16> {
    use std::os::windows::ffi::OsStrExt;
    text.encode_wide().chain([0]).collect()
}

const INTERPOSER: &str = "sl.interposer.dll";

/// The first folder with its files.
fn folder(models: &[PathBuf]) -> Option<PathBuf> {
    let named = std::env::var_os("DARNER_STREAMLINE_DIR").filter(|v| !v.is_empty()).map(PathBuf::from);
    let beside = std::env::current_exe().ok().and_then(|exe| Some(exe.parent()?.join("streamline")));
    named.into_iter().chain(beside).chain(models.iter().cloned()).find(|folder| folder.join(INTERPOSER).is_file())
}

/// `POLKA_STREAMLINE_LOG=1`: all it has to say goes into the log, not only what is wrong.
fn talks() -> bool {
    std::env::var("POLKA_STREAMLINE_LOG").is_ok_and(|v| v.trim() == "1")
}

unsafe extern "C" fn says(kind: u32, message: *const c_char) {
    if message.is_null() {
        return;
    }
    if kind == 0 && !talks() {
        return;
    }
    // SAFETY: its text, with an end, for the call.
    let text = unsafe { CStr::from_ptr(message) }.to_string_lossy();
    match kind {
        2 => tracing::error!("Streamline: {}", text.trim_end()),
        1 => tracing::warn!("Streamline: {}", text.trim_end()),
        _ => tracing::info!("Streamline: {}", text.trim_end()),
    }
}

/// It looks for newer models of its own in this folder of the driver's while it begins, and one that may not be opened brings it down. That there is none
/// is usual: then what counts is the nearest folder above.
fn may_look(path: &Path, open: impl Fn(&Path) -> std::io::Result<PathBuf>) -> Result<(), String> {
    use std::io::ErrorKind;
    for folder in path.ancestors() {
        match open(folder) {
            Err(e) if e.kind() == ErrorKind::NotFound => {}
            Err(e) if e.kind() == ErrorKind::PermissionDenied => return Err(format!("the driver's folder for models may not be opened: {}: {e}", folder.display())),
            _ => break,
        }
    }
    Ok(())
}

/// What a result of the question whether it runs here means to the player.
fn refused(result: i32) -> String {
    let what = match result {
        2 => "the driver is too old",
        3 => "Windows is too old",
        4 => "Windows' setting \"hardware-accelerated GPU scheduling\" is off",
        6 | 7 => "this card has no frame generation",
        _ => "it does not say why",
    };
    format!("{what} (slIsFeatureSupported: {result})")
}

fn load(device: &ID3D12Device) -> Result<Api, String> {
    use windows_sys::Win32::System::LibraryLoader::{GetProcAddress, LoadLibraryW};
    let models = super::nvidia_files::folders();
    let folder = folder(&models).ok_or_else(|| format!("{INTERPOSER} is not in a folder streamline beside the program, nor where DARNER_STREAMLINE_DIR says"))?;
    let file = folder.join(INTERPOSER);
    // (It checks those of the others itself.)
    if !super::nvidia_files::signed(&file) {
        return Err(format!("{} is not signed, or was changed", file.display()));
    }
    let newer = super::dlss::newer_models().or_else(|| Some(PathBuf::from(std::env::var_os("ProgramData")?).join(r"NVIDIA\NGX\models")));
    if let Some(newer) = newer {
        may_look(&newer, |p| p.canonicalize())?;
    }
    // SAFETY: a whole path with an end, to a signed library that stays.
    let library = unsafe { LoadLibraryW(wide(file.as_os_str()).as_ptr()) };
    if library.is_null() {
        return Err(format!("{} is not loaded: {}", file.display(), std::io::Error::last_os_error()));
    }
    let export = |name: &CStr| {
        // SAFETY: a library that stays, a text with an end.
        unsafe { GetProcAddress(library, name.as_ptr().cast()) }.map(|f| f as *mut c_void).ok_or_else(|| format!("{INTERPOSER} has no {}", name.to_string_lossy()))
    };
    type Init = unsafe extern "C" fn(*const Preferences, u64) -> i32;
    type Shutdown = unsafe extern "C" fn() -> i32;
    type Supported = unsafe extern "C" fn(u32, *const AdapterInfo) -> i32;
    type SetDevice = unsafe extern "C" fn(*mut c_void) -> i32;
    type Function = unsafe extern "C" fn(u32, *const c_char, *mut *mut c_void) -> i32;
    // SAFETY: its functions of these names, with their signatures from `sl_core_api.h`.
    let (init, shutdown, supported, set_device, function) = unsafe {
        (
            std::mem::transmute::<*mut c_void, Init>(export(c"slInit")?),
            std::mem::transmute::<*mut c_void, Shutdown>(export(c"slShutdown")?),
            std::mem::transmute::<*mut c_void, Supported>(export(c"slIsFeatureSupported")?),
            std::mem::transmute::<*mut c_void, SetDevice>(export(c"slSetD3DDevice")?),
            std::mem::transmute::<*mut c_void, Function>(export(c"slGetFeatureFunction")?),
        )
    };
    let (upgrade, token, constants, tag) = (export(c"slUpgradeInterface")?, export(c"slGetNewFrameToken")?, export(c"slSetConstants")?, export(c"slSetTagForFrame")?);
    // (It may look into these at any time.)
    let folders: Vec<*const u16> = std::iter::once(&folder).chain(models.iter().filter(|m| **m != folder)).map(|f| wide(f.as_os_str()).leak().as_ptr()).collect();
    let folders = folders.leak();
    static FEATURES: [u32; 3] = [DLSS_G, REFLEX, PCL];
    let preferences = Preferences {
        base: Base::new(Guid(0x1ca10965, 0xbf8e, 0x432b, [0x8d, 0xa1, 0x67, 0x16, 0xd8, 0x79, 0xfb, 0x14]), 1),
        show_console: false,
        log_level: if talks() { 2 } else { 1 },
        paths_to_plugins: folders.as_ptr(),
        num_paths_to_plugins: folders.len() as u32,
        path_to_logs_and_data: std::ptr::null(),
        allocate_callback: std::ptr::null(),
        release_callback: std::ptr::null(),
        log_message_callback: Some(says),
        flags: HOW,
        features_to_load: FEATURES.as_ptr(),
        num_features_to_load: FEATURES.len() as u32,
        application_id: 0,
        engine: 0,
        engine_version: c"1.0".as_ptr(),
        project_id: c"6e0c1f52-5b0a-4c1e-9d63-2f1a7c9b4d10".as_ptr(),
        render_api: 1,
    };
    // SAFETY: laid out as it has them, and what they point to stays.
    let said = unsafe { init(&preferences, SDK) };
    if said != 0 {
        return Err(format!("it does not begin (slInit: {said})"));
    }
    // From here on all of it is there, or it ends again.
    let set_up = || -> Result<Api, String> {
        // SAFETY: a plain question.
        let mut luid = unsafe { device.GetAdapterLuid() };
        let adapter = AdapterInfo {
            base: Base::new(Guid(0x0677315f, 0xa746, 0x4492, [0x9f, 0x42, 0xcb, 0x61, 0x42, 0xc9, 0xc3, 0xd4]), 1),
            device_luid: (&raw mut luid).cast(),
            device_luid_size_in_bytes: size_of_val(&luid) as u32,
            vk_physical_device: std::ptr::null_mut(),
        };
        // SAFETY: laid out as it has it, for the call.
        let said = unsafe { supported(DLSS_G, &adapter) };
        if said != 0 {
            return Err(refused(said));
        }
        // SAFETY: the renderer's device, which stays.
        let said = unsafe { set_device(device.as_raw()) };
        if said != 0 {
            return Err(format!("it does not take the device (slSetD3DDevice: {said})"));
        }
        let of = |feature: u32, name: &CStr| {
            let mut f = std::ptr::null_mut();
            // SAFETY: a text with an end, and a place for the answer.
            let said = unsafe { function(feature, name.as_ptr(), &mut f) };
            if said != 0 || f.is_null() { Err(format!("no {} ({said}): is every file of it in {}?", name.to_string_lossy(), folder.display())) } else { Ok(f) }
        };
        // SAFETY: its functions of these names, with their signatures from `sl_core_api.h`, `sl_dlss_g.h`, `sl_reflex.h` and `sl_pcl.h`.
        unsafe {
            Ok(Api {
                upgrade: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut *mut c_void) -> i32>(upgrade),
                token: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*mut Token, *const u32) -> i32>(token),
                constants: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*const Constants, Token, *const Viewport) -> i32>(constants),
                tag: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(Token, *const Viewport, *const ResourceTag, u32, *mut c_void) -> i32>(tag),
                options: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*const Viewport, *const DlssgOptions) -> i32>(of(DLSS_G, c"slDLSSGSetOptions")?),
                state: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*const Viewport, *mut DlssgState, *const DlssgOptions) -> i32>(of(DLSS_G, c"slDLSSGGetState")?),
                reflex: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(*const ReflexOptions) -> i32>(of(REFLEX, c"slReflexSetOptions")?),
                sleep: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(Token) -> i32>(of(REFLEX, c"slReflexSleep")?),
                marker: std::mem::transmute::<*mut c_void, unsafe extern "C" fn(u32, Token) -> i32>(of(PCL, c"slPCLSetMarker")?),
            })
        }
    };
    let api = set_up();
    if api.is_err() {
        // SAFETY: behind its beginning, and nobody has anything of it.
        unsafe { shutdown() };
    }
    api
}

/// The factory whose window buffers are Streamline's. None: it is not there, or does not want to.
pub(super) fn factory(plain: &IDXGIFactory5) -> Option<IDXGIFactory5> {
    let api = api()?;
    let mut raw = plain.clone().into_raw();
    // SAFETY: a factory with a reference of its own, which goes over to what comes back.
    let said = unsafe { (api.upgrade)(&mut raw) };
    // SAFETY: that reference, of the one or the other.
    let factory = unsafe { IDXGIFactory5::from_raw(raw) };
    if said != 0 {
        fails(&format!("it does not take the window's buffers (slUpgradeInterface: {said})"));
        return None;
    }
    Some(factory)
}

/// Some call did not go well: the log has each kind once.
fn well(call: &'static str, said: i32) -> Result<(), String> {
    static SAID: Mutex<Vec<(&str, i32)>> = Mutex::new(Vec::new());
    if said == 0 {
        return Ok(());
    }
    let mut seen = SAID.lock().unwrap_or_else(PoisonError::into_inner);
    if !seen.contains(&(call, said)) {
        seen.push((call, said));
        tracing::warn!("Streamline: {call}: {said} (sl_result.h; said once)");
    }
    Err(format!("{call}: {said}"))
}

fn token(api: &Api, frame: u64) -> Result<Token, String> {
    let (number, mut token): (u32, Token) = ((frame as u32).max(1), std::ptr::null());
    // SAFETY: a number, and a place for the answer.
    well("slGetNewFrameToken", unsafe { (api.token)(&mut token, &number) })?;
    if token.is_null() { Err("no token for a frame".into()) } else { Ok(token) }
}

fn viewport() -> Viewport {
    Viewport { base: Base::new(Guid(0x171b6435, 0x9b3c, 0x4fc8, [0x99, 0x94, 0xfb, 0xe5, 0x25, 0x69, 0xaa, 0xa4]), 1), value: 0 }
}

const GONE: &str = "Streamline is not there";

// ---- Low latency ---------------------------------------------------------------------------------------------------------------------------

/// 0 off, 1 on, 2 on with the card at its highest clock.
pub(super) fn reflex_mode(mode: u32, frame_limit_us: u32, use_markers_to_optimize: bool) -> Result<(), String> {
    let api = api().ok_or(GONE)?;
    let options = ReflexOptions {
        base: Base::new(Guid(0xf03af81a, 0x6d0b, 0x4902, [0xa6, 0x51, 0xc4, 0x96, 0x5e, 0x21, 0x54, 0x34]), 1),
        mode,
        frame_limit_us,
        use_markers_to_optimize,
        virtual_key: 0,
        id_thread: 0,
    };
    let _one = one();
    // SAFETY: laid out as it has them, for the call.
    well("slReflexSetOptions", unsafe { (api.reflex)(&options) })
}

/// Until the simulation of `frame` is to begin.
pub(super) fn sleep(frame: u64) -> bool {
    let Some(api) = api() else { return false };
    // SAFETY: a token of its own.
    token(api, frame).and_then(|token| well("slReflexSleep", unsafe { (api.sleep)(token) })).is_ok()
}

/// One of `PCLMarker`, whose first six are Reflex's.
pub(super) fn marker(kind: u32, frame: u64) -> bool {
    let Some(api) = api() else { return false };
    // SAFETY: a token of its own.
    token(api, frame).and_then(|token| well("slPCLSetMarker", unsafe { (api.marker)(kind, token) })).is_ok()
}

// ---- What a frame is made of ---------------------------------------------------------------------------------------------------------------

/// The camera of `frame`, and how its movements are meant.
pub(super) fn camera(frame: u64, constants: &Constants) -> Result<(), String> {
    let api = api().ok_or(GONE)?;
    let token = token(api, frame)?;
    // SAFETY: laid out as it has them, for the call.
    well("slSetConstants", unsafe { (api.constants)(constants, token, &viewport()) })
}

/// A texture of ours, at home, and the part of it that counts, from its upper left corner on.
pub(super) struct Tag<'a> {
    pub(super) is: Is,
    pub(super) texture: &'a ID3D12Resource,
    pub(super) size: [u32; 2],
}

/// These are the textures of `frame`; they are copied in `list`, and are at home behind that.
///
/// # Safety
/// `list` is open, and the textures live until it has run.
pub(super) unsafe fn tag(frame: u64, list: &ID3D12GraphicsCommandList7, tags: &[Tag]) -> Result<(), String> {
    let api = api().ok_or(GONE)?;
    let token = token(api, frame)?;
    let mut textures: Vec<Resource> = tags
        .iter()
        .map(|t| {
            // SAFETY: a plain question about a live texture.
            let desc = unsafe { t.texture.GetDesc() };
            Resource {
                base: Base::new(Guid(0x3a9d70cf, 0x2418, 0x4b72, [0x83, 0x91, 0x13, 0xf8, 0x72, 0x1c, 0x72, 0x61]), 1),
                kind: 0,
                native: t.texture.as_raw(),
                memory: std::ptr::null_mut(),
                view: std::ptr::null_mut(),
                // (`D3D12_RESOURCE_STATE_COMMON`, which is the layout they have at home.)
                state: 0,
                width: desc.Width as u32,
                height: desc.Height,
                native_format: desc.Format.0 as u32,
                mip_levels: desc.MipLevels.into(),
                array_layers: desc.DepthOrArraySize.into(),
                gpu_virtual_address: 0,
                flags: desc.Flags.0 as u32,
                usage: 0,
                internal_flags: 0,
                reserved: 0,
            }
        })
        .collect();
    let all: Vec<ResourceTag> = tags
        .iter()
        .zip(&mut textures)
        .map(|(t, resource)| ResourceTag {
            base: Base::new(Guid(0x4c6a5aad, 0xb445, 0x496c, [0x87, 0xff, 0x1a, 0xf3, 0x84, 0x5b, 0xe6, 0x53]), 1),
            resource,
            kind: t.is as u32,
            lifecycle: NOW,
            extent: Extent { top: 0, left: 0, width: t.size[0], height: t.size[1] },
        })
        .collect();
    // SAFETY: laid out as it has them, for the call; an open list.
    well("slSetTagForFrame", unsafe { (api.tag)(token, &viewport(), all.as_ptr(), all.len() as u32, list.as_raw()) })
}

// ---- The pictures between ------------------------------------------------------------------------------------------------------------------

/// The formats of what it is given.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(super) struct Formats {
    pub(super) window: DXGI_FORMAT,
    pub(super) movements: DXGI_FORMAT,
    pub(super) depth: DXGI_FORMAT,
    pub(super) interface: DXGI_FORMAT,
}

/// A format of a texture as the one it is read with.
fn read_as(format: DXGI_FORMAT) -> DXGI_FORMAT {
    match format {
        DXGI_FORMAT_R16G16B16A16_TYPELESS => DXGI_FORMAT_R16G16B16A16_FLOAT,
        DXGI_FORMAT_R32G32B32A32_TYPELESS => DXGI_FORMAT_R32G32B32A32_FLOAT,
        DXGI_FORMAT_R32G32_TYPELESS => DXGI_FORMAT_R32G32_FLOAT,
        DXGI_FORMAT_R16G16_TYPELESS => DXGI_FORMAT_R16G16_FLOAT,
        DXGI_FORMAT_R32_TYPELESS => DXGI_FORMAT_R32_FLOAT,
        DXGI_FORMAT_R32G8X24_TYPELESS | DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS => DXGI_FORMAT_D32_FLOAT_S8X24_UINT,
        DXGI_FORMAT_R24G8_TYPELESS | DXGI_FORMAT_R24_UNORM_X8_TYPELESS => DXGI_FORMAT_D24_UNORM_S8_UINT,
        DXGI_FORMAT_R16_TYPELESS => DXGI_FORMAT_D16_UNORM,
        other => other,
    }
}

/// What it was told last: so many pictures of these formats (none: it is off). None: nothing yet.
type Given = Option<Option<(u32, Formats)>>;
static GIVEN: Mutex<Given> = Mutex::new(None);

fn given() -> MutexGuard<'static, Given> {
    GIVEN.lock().unwrap_or_else(PoisonError::into_inner)
}

fn options(pictures: Option<(u32, Formats)>) -> DlssgOptions {
    let of = |format: fn(&Formats) -> DXGI_FORMAT| pictures.as_ref().map_or(0, |(_, formats)| read_as(format(formats)).0 as u32);
    DlssgOptions {
        base: Base::new(Guid(0xfac5f1cb, 0x2dfd, 0x4f36, [0xa1, 0xe6, 0x3a, 0x9e, 0x86, 0x52, 0x56, 0xc5]), 5),
        mode: pictures.is_some().into(),
        num_frames_to_generate: pictures.map_or(1, |(count, _)| count),
        flags: KEEPS,
        dynamic_res_width: 0,
        dynamic_res_height: 0,
        num_back_buffers: 0,
        mvec_depth_width: 0,
        mvec_depth_height: 0,
        color_width: 0,
        color_height: 0,
        color_buffer_format: of(|f| f.window),
        mvec_buffer_format: of(|f| f.movements),
        depth_buffer_format: of(|f| f.depth),
        hudless_buffer_format: of(|f| f.window),
        ui_buffer_format: of(|f| f.interface),
        on_error_callback: std::ptr::null(),
        reserved15: 2,
        queue_parallelism_mode: 0,
        // (It makes the pictures without the interface and lays that over them.)
        enable_user_interface_recomposition: pictures.is_some().into(),
        dynamic_target_frame_rate: 0.0,
    }
}

fn gives(pictures: Option<(u32, Formats)>) -> Result<(), String> {
    let api = api().ok_or(GONE)?;
    let mut last = given();
    if *last == Some(pictures) {
        return Ok(());
    }
    let _one = one();
    // SAFETY: laid out as it has them, for the call.
    let said = unsafe { (api.options)(&viewport(), &options(pictures)) };
    let done = if said == LITTLE_MEMORY { Ok(()) } else { well("slDLSSGSetOptions", said) };
    // (What it refused it is told again with the next.)
    *last = done.is_ok().then_some(pictures);
    done
}

/// From the next present on it makes `count` pictures to each frame: how many it takes. The thread that presents.
pub(super) fn on(count: u32, formats: Formats) -> Result<u32, String> {
    let mut count = count.clamp(1, most());
    loop {
        match gives(Some((count, formats))) {
            Ok(()) => return Ok(count),
            Err(_) if count > 1 => {
                count -= 1;
                MOST.store(count, Relaxed);
                tracing::info!("Streamline: it does not make that many pictures to a frame here: {count}");
            }
            Err(why) => return Err(why),
        }
    }
}

/// From the next present on it makes none, and keeps what it has for later.
pub(super) fn off() {
    // (Nothing of it was on yet: then there is nothing to be said.)
    if given().is_some()
        && let Err(why) = gives(None)
    {
        tracing::debug!("Streamline: {why}");
    }
}

/// The window's buffers get another size.
pub(super) fn resizes() {
    off();
    *given() = None;
}

/// What it says of itself.
#[derive(Clone, Copy, Debug)]
pub(super) struct State {
    /// `DLSSGStatus`; 0: all is well.
    pub(super) status: u32,
    /// So many pictures it showed since it was asked last, with the frames' own.
    pub(super) shown: u32,
}

impl State {
    pub(super) fn trouble(&self) -> Option<String> {
        let words = [
            "the window is too small",
            "low latency (Reflex) is not seen",
            "it does not take this format of an HDR screen",
            "the camera is not right",
            "the window's buffer was not asked for",
        ];
        let all: Vec<_> = words.iter().enumerate().filter(|(i, _)| self.status >> i & 1 != 0).map(|(_, word)| *word).collect();
        (self.status != 0).then(|| format!("{} ({:#x})", all.join(", "), self.status))
    }
}

pub(super) fn state() -> Option<State> {
    let api = api()?;
    let mut state = DlssgState {
        base: Base::new(Guid(0xcc8ac8e1, 0xa179, 0x44f5, [0x97, 0xfa, 0xe7, 0x41, 0x12, 0xf9, 0xbc, 0x61]), 4),
        estimated_vram_usage_in_bytes: 0,
        status: 0,
        min_width_or_height: 0,
        num_frames_actually_presented: 0,
        num_frames_to_generate_max: 0,
        reserved4: 0,
        is_vsync_support_available: 0,
        inputs_processing_completion_fence: std::ptr::null_mut(),
        last_present_inputs_processing_completion_fence_value: 0,
        is_dynamic_mfg_supported: 0,
    };
    let _one = one();
    // SAFETY: laid out as it has it, for it to fill.
    let said = unsafe { (api.state)(&viewport(), &mut state, std::ptr::null()) };
    if said != LITTLE_MEMORY && well("slDLSSGGetState", said).is_err() {
        return None;
    }
    if state.num_frames_to_generate_max > 0 {
        MOST.fetch_min(state.num_frames_to_generate_max, Relaxed);
    }
    Some(State { status: state.status, shown: state.num_frames_actually_presented })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_folder_that_may_not_be_opened_is_found_before_it_begins() {
        use std::io::{Error, ErrorKind};
        let path = Path::new(r"C:\a\b\c");
        let open = |closed: &'static str| {
            move |p: &Path| match p.to_str() {
                Some(p) if p == closed => Err(Error::from(ErrorKind::PermissionDenied)),
                Some(r"C:\a") => Ok(PathBuf::from(r"C:\a")),
                _ => Err(Error::from(ErrorKind::NotFound)),
            }
        };
        assert!(may_look(path, open("none")).is_ok());
        assert!(may_look(path, open(r"C:\a\b\c")).is_err() && may_look(path, open(r"C:\a\b")).is_err());
        assert!(may_look(path, open(r"C:\")).is_ok(), "above the first that is there nobody looks");
    }

    #[test]
    fn it_is_told_the_formats_things_are_read_with_and_to_lay_the_interface_over() {
        let formats = Formats { window: DXGI_FORMAT_R10G10B10A2_UNORM, movements: DXGI_FORMAT_R16G16_TYPELESS, depth: DXGI_FORMAT_R32G8X24_TYPELESS, interface: DXGI_FORMAT_R8G8B8A8_UNORM };
        let on = options(Some((3, formats)));
        assert_eq!((on.mode, on.num_frames_to_generate, on.enable_user_interface_recomposition), (1, 3, 1));
        assert_eq!([on.color_buffer_format, on.hudless_buffer_format, on.mvec_buffer_format, on.depth_buffer_format, on.ui_buffer_format], [24, 24, 34, 20, 28]);
        let off = options(None);
        assert_eq!((off.mode, off.flags, off.enable_user_interface_recomposition), (0, KEEPS, 0));
    }

    #[test]
    fn what_it_complains_of_has_words() {
        assert!(State { status: 0, shown: 4 }.trouble().is_none());
        assert!(State { status: 2, shown: 1 }.trouble().unwrap().contains("Reflex"));
    }
}
