//! NVIDIA's neural rendering (DLSS 5) on the finished picture, before the interface and the panels come over it.
//!
//! The model wants the picture as it is shown (display colours), and the depth and movements of the frame, which the engine names when it has its
//! picture made as large as the screen and may write again before that is shown: they are copied there ([`copied`]) and wait until the list they
//! belong to goes to the card ([`ran`]). At the present ([`over`]) the model's answer goes into a texture of ours, which is shown in the picture's
//! place; the engine's own stays as it is. Where the model works at a part of the size, or the picture is made for a screen in HDR, it sees a
//! smaller one of eight bits, and its change is laid on the picture (`shaders/neural.hlsl`). That is also done where one kind of thing is to have more
//! of the change than another ([`Options::lays`]; from Polka's `dlss/nr.rs`): the engine's stencil says what is a person, a car, a plant or the
//! sky, and [`super::rr`] what a surface is made of.
//!
//! It is called through the driver's part of NGX ([`super::dlss`]), which looks for `nvngx_dlssnr.dll` in the folders it was given at the start and
//! has the say whether file, card and driver will do. Nothing of it is in this program. From Darner's `dlss/neural.rs` (GPL-3.0-or-later). The file
//! of Darner's releases NGX refuses; [`super::neural_direct`] can call it past NGX, if asked to.
use std::any::Any;
use std::ffi::{CStr, c_void};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::*};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use darner_game::settings::{NEURAL_PARTS, Neural, NeuralPart};

use super::decode::typeless;
use super::dlss::{GetParams, Map, Ngx, ONE, held, slot, well};
use super::generate::{self, Copies, Lie, Said, plain, texture, turn};
use super::neural_direct::{self, Direct};
use super::nvidia_files::{NEURAL as LIBRARY, folders};
use super::textures::Tex;
use crate::d3d::err;

const FEATURE: i32 = 18;
const SHADER: &[u8] = include_bytes!("../../shaders/neural.dxil");
/// What the model reads and writes when it does not get the picture itself.
const PROXY: DXGI_FORMAT = DXGI_FORMAT_R8G8B8A8_UNORM;
/// HDR10: the most a pixel's light is raised by the model's change.
const MOST: f32 = 2.0;
/// So long without a frame it can work on, and its memory on the card (some 400 MiB) is let go if the card has little left. Making it anew stops
/// the game for a moment, so it stays through a map or a pause otherwise.
const IDLE: Duration = Duration::from_secs(60);
/// So many pictures in a row the library may refuse before it is not asked any more.
const ENOUGH: u32 = 8;
/// After such a gap the model's own past is of no use.
const GAP: Duration = Duration::from_millis(250);
/// How long a state in which it only waits must last before the log hears of it.
const TOLD_AFTER: Duration = Duration::from_secs(2);

// ---- What is wanted -----------------------------------------------------------------------------------------------------------------------

static ASKED: AtomicBool = AtomicBool::new(false);
/// How much of the picture's width and height the model works at (bits of a float).
static PART: AtomicU32 = AtomicU32::new(1f32.to_bits());
/// Counts how often it was switched: what was refused before is tried again.
static EPOCH: AtomicU64 = AtomicU64::new(0);
/// It takes no frame as things are (refused, or no NGX): nothing is copied for it.
static NO_USE: AtomicBool = AtomicBool::new(false);

/// The player switches it on or off; it counts from the next frame on.
pub(crate) fn ask(on: bool) {
    if ASKED.swap(on, Relaxed) != on {
        EPOCH.fetch_add(1, Relaxed);
        WORKED.store(false, Relaxed);
        NO_USE.store(false, Relaxed);
    }
}

pub(crate) fn ask_part(part: f32) {
    PART.store(part.clamp(0.25, 1.0).to_bits(), Relaxed);
}

/// The model has worked since it was switched on.
static WORKED: AtomicBool = AtomicBool::new(false);

/// The card's device is gone. If the model had a part in this session, the next start is without it.
pub(super) fn lost() {
    if ASKED.load(Relaxed) && WORKED.load(Relaxed) {
        crate::settings::off_after_loss("neural_rendering");
    }
}

/// How the model works, and how much of its change each kind of thing takes.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Options {
    preset: u32,
    style: u32,
    tone: f32,
    structure: f32,
    /// Below nought: as the model likes.
    skin: f32,
    mask: bool,
    ui: bool,
    /// How much of the result is mixed into the picture.
    strength: f32,
    show: bool,
    /// By [`NeuralPart`]: 0 leaves a thing as it was, 1 is the model's own, up to 2 is more of it.
    parts: [f32; NEURAL_PARTS],
}

/// What it is before the settings were read, which say the same.
const DEFAULTS: Options = Options {
    preset: 0,
    style: 0,
    tone: 0.0,
    structure: 1.0,
    skin: 0.0,
    mask: true,
    ui: false,
    strength: 1.0,
    show: false,
    parts: {
        let mut parts = [1.0; NEURAL_PARTS];
        parts[NeuralPart::Skin as usize] = 0.05;
        parts[NeuralPart::Eyes as usize] = 0.05;
        parts[NeuralPart::Clothes as usize] = 0.25;
        parts[NeuralPart::Hair as usize] = 0.25;
        parts[NeuralPart::Glowing as usize] = 1.25;
        parts
    },
};
static OPTIONS: Mutex<Options> = Mutex::new(DEFAULTS);
/// The pixels' surfaces are of use ([`Options::by_kind`]).
static BY_KIND: AtomicBool = AtomicBool::new(true);

impl Options {
    fn set(&mut self, what: Neural, value: f32) {
        match what {
            Neural::Preset => self.preset = value as u32,
            Neural::Style => self.style = value as u32,
            Neural::Strength => self.strength = value.clamp(0.0, 1.0),
            Neural::Detail => self.structure = value,
            Neural::LocalTone => self.tone = value,
            Neural::SkinDetail => self.skin = value,
            Neural::AutoMask => self.mask = value != 0.0,
            Neural::UiCorrection => self.ui = value != 0.0,
            Neural::Show => self.show = value != 0.0,
            Neural::Part(part) => self.parts[part as usize] = value.clamp(0.0, 2.0),
        }
    }

    /// Whether things differ in how much they take, or are to be shown.
    fn by_kind(&self) -> bool {
        // (How much fast movement is held is not one of theirs.)
        self.show || self.parts[..=NeuralPart::Far as usize].iter().enumerate().any(|(i, &p)| i != NeuralPart::Motion as usize && p != 1.0)
    }

    /// Whether the picture is to be anything but the model's own answer.
    fn lays(&self) -> bool {
        self.by_kind() || self.strength != 1.0 || self.parts[NeuralPart::Motion as usize] != 0.0 || self.parts[NeuralPart::Darkening as usize..].iter().any(|&p| p != 1.0)
    }

    /// Whether things other than people differ from the model's own strength.
    fn sorts(&self) -> bool {
        let p = &self.parts;
        p[NeuralPart::CarPaint as usize..=NeuralPart::Cars as usize].iter().chain(&p[NeuralPart::Plants as usize..=NeuralPart::Rough as usize]).any(|&p| p != 1.0)
    }
}

/// The player chooses; it counts from the next frame on. (With another variant the model is made anew.)
pub(crate) fn tune(what: Neural, value: f32) {
    let mut options = held(&OPTIONS);
    let before = *options;
    options.set(what, value);
    BY_KIND.store(options.by_kind(), Relaxed);
    if before.preset != options.preset {
        EPOCH.fetch_add(1, Relaxed);
        NO_USE.store(false, Relaxed);
    }
}

/// Whether a frame's surfaces are of use: [`copied`] takes them then.
pub(super) fn wants_kinds() -> bool {
    ASKED.load(Relaxed) && BY_KIND.load(Relaxed) && !NO_USE.load(Relaxed)
}

/// What it does now, for the menu.
pub(crate) fn status() -> String {
    if !ASKED.load(Relaxed) {
        return "DLSS 5 is off".into();
    }
    match held(&SESSION).told.last.as_str() {
        "" => "DLSS 5: no frame yet".into(),
        state => format!("DLSS 5: {state}"),
    }
}

/// The driver's part of NGX, whether or not that has an upscaler for this card, and its function that says what it can do.
static CORE: OnceLock<(Ngx, GetParams)> = OnceLock::new();

pub(super) fn core_is(ngx: &Ngx, able: GetParams) {
    let _ = CORE.set((*ngx, able));
}

// ---- What a frame gives --------------------------------------------------------------------------------------------------------------------

pub(super) struct Inputs {
    copies: Arc<Copies>,
    said: Said,
    kinds: Option<Kinds>,
}

/// What each pixel's surface is, by `packed` in `shaders/guides.hlsl`. It is written anew with every frame, as the copies are.
#[derive(Clone)]
struct Kinds(ID3D12Resource);

// SAFETY: D3D12's objects are free-threaded.
unsafe impl Send for Kinds {}

/// What was gathered, on its way to a present.
struct Way {
    /// By the number of the list it was recorded in.
    pending: Vec<(u64, Inputs)>,
    /// Its list went to the card, and no present took it yet.
    ran: Option<Inputs>,
}

static WAY: Mutex<Way> = Mutex::new(Way { pending: Vec::new(), ran: None });
/// Something is pending.
static ANY: AtomicBool = AtomicBool::new(false);

impl Way {
    fn recorded(&mut self, list: u64, inputs: Inputs) {
        // (Lists that never go to the card leave theirs here.)
        if self.pending.len() >= 8 {
            self.pending.remove(0);
        }
        self.pending.push((list, inputs));
    }

    fn ran(&mut self, list: u64) {
        let Some(i) = self.pending.iter().position(|&(of, _)| of == list) else { return };
        let mut inputs = self.pending.remove(i).1;
        // (Nobody showed the one before: that the picture has nothing before it still counts.)
        inputs.said.reset |= self.ran.as_ref().is_some_and(|before| before.said.reset);
        self.ran = Some(inputs);
    }

    /// Nobody wants them any more.
    fn let_go(&mut self) {
        self.pending.clear();
        self.ran = None;
        // (Whoever else has them made keeps them.)
        if !matches!(generate::wanted(), Ok(1..)) && !super::warp::wanted() {
            generate::copies_go();
        }
    }
}

/// An upscaler's work is in `list`, which is open: the frame's depth and movements are copied behind it. Nothing, if nobody wants them.
/// `there`: the generator of pictures between the frames had them copied already. `kinds`: the frame's surfaces, if they are known. [`recorded`] has
/// to follow. (Whoever makes the engine's picture as large as the screen calls both.)
pub(super) fn copied(
    list: &ID3D12GraphicsCommandList7,
    depth: &Tex,
    vectors: &Tex,
    said: Said,
    there: Option<&Arc<Copies>>,
    kinds: Option<ID3D12Resource>,
) -> Option<Inputs> {
    if !ASKED.load(Relaxed) || NO_USE.load(Relaxed) {
        return None;
    }
    let copies = match there.map_or_else(|| generate::copy(list, depth, vectors), |there| Ok(there.clone())) {
        Ok(copies) => copies,
        Err(why) => {
            NO_USE.store(true, Relaxed);
            tracing::warn!("neural rendering: not until it is switched off and on: {why}");
            return None;
        }
    };
    Some(Inputs { copies, said, kinds: kinds.map(Kinds) })
}

/// Whether [`over`] has something to work on in the frame that is shown now.
pub(super) fn waits() -> bool {
    ASKED.load(Relaxed) && held(&WAY).ran.is_some()
}

/// The next picture has these.
#[cfg(test)]
pub(super) fn gives(copies: &Arc<Copies>, said: Said, kinds: Option<ID3D12Resource>) {
    held(&WAY).ran = Some(Inputs { copies: copies.clone(), said, kinds: kinds.map(Kinds) });
}

/// They were recorded in the list of this number.
pub(super) fn recorded(list: u64, inputs: Inputs) {
    let mut way = held(&WAY);
    way.recorded(list, inputs);
    ANY.store(true, Release);
}

/// The list of this number goes to the card.
#[inline]
pub(super) fn ran(list: u64) {
    if ANY.load(Acquire) {
        let mut way = held(&WAY);
        way.ran(list);
        ANY.store(!way.pending.is_empty(), Release);
    }
}

fn written(device: &ID3D12Device, size: [u32; 2], format: DXGI_FORMAT) -> Result<ID3D12Resource, String> {
    texture(device, &plain(size, format, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS))
}

// ---- Our passes around the model -------------------------------------------------------------------------------------------------------------

/// The constants of `shaders/neural.hlsl`.
#[repr(C)]
#[derive(Clone, Copy)]
struct Constants {
    resolve: u32,
    hdr: u32,
    first: u32,
    same_size: u32,
    size: [u32; 2],
    work: [u32; 2],
    white: f32,
    most: f32,
    // From here on for the answer alone.
    /// The part of the stencil and depth the frame uses; noughts where the change is laid on everything alike.
    kinds: [u32; 2],
    show: u32,
    inverted: u32,
    /// The part of the movements the frame uses, and what makes pixels of the picture of them; noughts where movement changes nothing.
    motion: [u32; 2],
    motion_scale: [f32; 2],
    away: [f32; 2],
    /// The size of [`Kinds`]; noughts without it.
    surface: [u32; 2],
    sorts: u32,
    strength: f32,
    parts: [f32; NEURAL_PARTS],
}
const WORDS: u32 = (size_of::<Constants>() / 4) as u32;

/// Seven views a pass reads through and one it writes through.
const VIEWS: u32 = 8;
/// Passes until a view is written again: two a present, and more presents than are ever on their way.
const PASSES: u32 = 64;

struct Bridge {
    device: ID3D12Device,
    signature: ID3D12RootSignature,
    pipeline: ID3D12PipelineState,
    views: ID3D12DescriptorHeap,
    next: AtomicU32,
}

impl Bridge {
    fn new(device: &ID3D12Device) -> Result<Bridge, String> {
        let parameters = [D3D12_ROOT_PARAMETER1 {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
            Anonymous: D3D12_ROOT_PARAMETER1_0 { Constants: D3D12_ROOT_CONSTANTS { Num32BitValues: WORDS, ..Default::default() } },
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        }];
        let stretch = D3D12_STATIC_SAMPLER_DESC {
            Filter: D3D12_FILTER_MIN_MAG_MIP_LINEAR,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            MaxLOD: D3D12_FLOAT32_MAX,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            ..Default::default()
        };
        let desc = D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
            Version: D3D_ROOT_SIGNATURE_VERSION_1_1,
            Anonymous: D3D12_VERSIONED_ROOT_SIGNATURE_DESC_0 {
                Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1 {
                    NumParameters: 1,
                    pParameters: parameters.as_ptr(),
                    NumStaticSamplers: 1,
                    pStaticSamplers: &stretch,
                    Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED,
                },
            },
        };
        // SAFETY: descriptions that live for the calls, with a program of ours.
        unsafe {
            let mut blob = None;
            D3D12SerializeVersionedRootSignature(&desc, &mut blob, None).map_err(err("a root signature"))?;
            let blob: ID3DBlob = blob.ok_or("no root signature")?;
            let bytes = std::slice::from_raw_parts(blob.GetBufferPointer().cast::<u8>(), blob.GetBufferSize());
            let signature: ID3D12RootSignature = device.CreateRootSignature(0, bytes).map_err(err("a root signature"))?;
            let desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
                // (Borrowed for the call.)
                pRootSignature: std::mem::transmute_copy(&signature),
                CS: D3D12_SHADER_BYTECODE { pShaderBytecode: SHADER.as_ptr().cast(), BytecodeLength: SHADER.len() },
                ..Default::default()
            };
            let heap = D3D12_DESCRIPTOR_HEAP_DESC {
                Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV,
                NumDescriptors: VIEWS * PASSES,
                Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE,
                ..Default::default()
            };
            Ok(Bridge {
                device: device.clone(),
                pipeline: device.CreateComputePipelineState(&desc).map_err(err("a pipeline"))?,
                views: device.CreateDescriptorHeap(&heap).map_err(err("room for views"))?,
                signature,
                next: AtomicU32::new(0),
            })
        }
    }

    /// Records one pass over `over` texels of `into`.
    ///
    /// # Safety
    /// An open list; what is read is at home, `into` lies [`Lie::Written`], and all live until it has run.
    unsafe fn pass(&self, list: &ID3D12GraphicsCommandList7, read: &[Option<(&ID3D12Resource, DXGI_FORMAT)>], into: (&ID3D12Resource, DXGI_FORMAT), over: [u32; 2], constants: Constants) {
        let first = self.next.fetch_add(1, Relaxed) % PASSES * VIEWS;
        // SAFETY: the caller's; the views are this pass's alone until the ring comes round.
        unsafe {
            let start = self.views.GetCPUDescriptorHandleForHeapStart().ptr;
            let step = self.device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
            let place = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start + step * (first + i) as usize };
            // (One that is not there reads as nought.)
            for (i, read) in read.iter().enumerate() {
                let format = read.map_or(DXGI_FORMAT_R32_FLOAT, |r| r.1);
                let stencil = matches!(format, DXGI_FORMAT_X32_TYPELESS_G8X24_UINT | DXGI_FORMAT_X24_TYPELESS_G8_UINT);
                let desc = D3D12_SHADER_RESOURCE_VIEW_DESC {
                    Format: format,
                    ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
                    Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
                    Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, PlaneSlice: stencil.into(), ..Default::default() } },
                };
                self.device.CreateShaderResourceView(read.map(|r| r.0), Some(&desc), place(i as u32));
            }
            let desc = D3D12_UNORDERED_ACCESS_VIEW_DESC { Format: into.1, ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D, ..Default::default() };
            self.device.CreateUnorderedAccessView(into.0, None, Some(&desc), place(VIEWS - 1));
            let constants = Constants { first, ..constants };
            list.SetDescriptorHeaps(&[Some(self.views.clone())]);
            list.SetComputeRootSignature(&self.signature);
            list.SetPipelineState(&self.pipeline);
            list.SetComputeRoot32BitConstants(0, WORDS, (&raw const constants).cast(), 0);
            list.Dispatch(over[0].div_ceil(8), over[1].div_ceil(8), 1);
        }
    }
}

// ---- The model -----------------------------------------------------------------------------------------------------------------------------

/// The library's names for a texture and the part of it that counts.
macro_rules! names {
    ($name:literal) => {
        names!(@ $name, "", "SubrectBaseX", "SubrectBaseY", "SubrectWidth", "SubrectHeight")
    };
    (@ $name:literal, $($tail:literal),*) => {
        [$(match CStr::from_bytes_with_nul(concat!("DLSSNR.", $name, $tail, "\0").as_bytes()) {
            Ok(name) => name,
            Err(_) => unreachable!(),
        }),*]
    };
}
/// Made by the library for one picture; let go of once no list that names it is on its way (each keeps a share).
struct Feature {
    ngx: Ngx,
    /// The library itself, where it is called past NGX.
    direct: Option<&'static Direct>,
    handle: usize,
    params: usize,
}

impl Drop for Feature {
    fn drop(&mut self) {
        let _one = held(&ONE);
        // SAFETY: made by the library for us; every list that used it has run.
        unsafe {
            match self.direct {
                Some(direct) => direct.release(self.handle as *mut c_void),
                None => _ = (self.ngx.release)(self.handle as *mut c_void),
            }
            (self.ngx.destroy)(self.params as *mut c_void);
        }
    }
}

impl Feature {
    fn new(ngx: Ngx, direct: Option<&'static Direct>, list: &ID3D12GraphicsCommandList7, [width, height]: [u32; 2]) -> Result<Feature, String> {
        let _one = held(&ONE);
        let mut params = std::ptr::null_mut();
        // SAFETY: a place for the answer.
        let said = unsafe { (ngx.allocate)(&mut params) };
        if !well(said) || params.is_null() {
            return Err(format!("no parameters ({said:#x})"));
        }
        let map = Map(params);
        let preset = held(&OPTIONS).preset;
        for name in [c"Width", c"OutWidth", c"DLSSNR.Width", c"DLSSNR.InputWidth", c"DLSSNR.OutputWidth", c"DLSSNR.Output.Width"] {
            map.u32(name, width);
        }
        for name in [c"Height", c"OutHeight", c"DLSSNR.Height", c"DLSSNR.InputHeight", c"DLSSNR.OutputHeight", c"DLSSNR.Output.Height"] {
            map.u32(name, height);
        }
        for (name, value) in [(c"CreationNodeMask", 1), (c"VisibilityNodeMask", 1), (c"DLSSNR.Upscaling", 0), (c"DLSSNR.Hint.Render.Preset", preset)] {
            map.u32(name, value);
        }
        map.f32(c"DLSSNR.Scale", 1.0);
        map.f32(c"DLSSNR.ScalingRatio", 1.0);
        let mut handle = std::ptr::null_mut();
        // SAFETY: an open list of ours, the parameters just filled, a place for the answer.
        let said = unsafe {
            match direct {
                Some(direct) => direct.create(list.as_raw(), FEATURE, params, &mut handle),
                None => (ngx.create)(list.as_raw(), FEATURE, params, &mut handle),
            }
        };
        if !well(said) || handle.is_null() {
            // SAFETY: made just now.
            unsafe { (ngx.destroy)(params) };
            return Err(format!("{said:#x}"));
        }
        Ok(Feature { ngx, direct, handle: handle as usize, params: params as usize })
    }

    /// The model works on `color`, of `size`, into `out`.
    ///
    /// # Safety
    /// An open list; `color` and the frame's copies are at home, `out` lies [`Lie::Written`], and all live until it has run, as does this.
    unsafe fn evaluate(&self, list: &ID3D12GraphicsCommandList7, color: &ID3D12Resource, out: &ID3D12Resource, size: [u32; 2], inputs: &Inputs, how: &Options, reset: bool) -> Result<(), String> {
        let _one = held(&ONE);
        let map = Map(self.params as *mut c_void);
        let said = &inputs.said;
        // (The library's names are those of frame generation: the picture as shown is its back buffer. As its colour it gets the same one.)
        let parts: [(&ID3D12Resource, [u32; 2], [&CStr; 5]); 5] = [
            (color, size, names!("Backbuffer")),
            (color, size, names!("Color")),
            (out, size, names!("Output")),
            (&inputs.copies.depth, said.render, names!("Depth")),
            (&inputs.copies.vectors, said.vectors_size, names!("MVec")),
        ];
        for (texture, [width, height], [name, x, y, w, h]) in parts {
            map.resource(name, texture.as_raw());
            for (name, value) in [(x, 0), (y, 0), (w, width), (h, height)] {
                map.u32(name, value);
            }
        }
        for (name, value) in [
            (c"DLSSNR.MVecScaleX", or_one(said.vectors_scale[0])),
            (c"DLSSNR.MVecScaleY", or_one(said.vectors_scale[1])),
            (c"DLSSNR.ScalingRatio", size[0] as f32 / said.render[0].max(1) as f32),
            // (How much of its answer is taken is up to us.)
            (c"DLSSNR.Intensity", 1.0),
            (c"DLSSNR.LocalToneStrength", how.tone),
            (c"DLSSNR.LocalStructureStrength", how.structure),
            (c"DLSSNR.SkinStructureStrength", how.skin),
        ] {
            map.f32(name, value);
        }
        for (name, value) in [
            (c"DLSSNR.Enabled", 1),
            (c"DLSSNR.Reset", reset.into()),
            (c"DLSSNR.DepthInverted", said.inverted.into()),
            (c"DLSSNR.Style", how.style),
            (c"DLSSNR.UseAutoMask", how.mask.into()),
            (c"DLSSNR.UICorrection", how.ui.into()),
        ] {
            map.u32(name, value);
        }
        // SAFETY: the caller's.
        let said = unsafe {
            match self.direct {
                Some(direct) => direct.evaluate(list.as_raw(), self.handle as *const c_void, map.0),
                None => (self.ngx.evaluate)(list.as_raw(), self.handle as *const c_void, map.0, std::ptr::null()),
            }
        };
        if well(said) { Ok(()) } else { Err(format!("the library refuses a picture ({said:#x})")) }
    }
}

/// The file Darner's releases come with, where Darner looks for it. It has the library's name but another size than NVIDIA's own, and Darner calls
/// it past NGX.
fn beside(program: &Path) -> Option<PathBuf> {
    [program.join(LIBRARY), program.join("dlss5-compat").join(LIBRARY)].into_iter().find(|p| darner_s(p))
}

fn darner_s(file: &Path) -> bool {
    std::fs::metadata(file).is_ok_and(|m| m.is_file() && m.len() == neural_direct::SIZE)
}

/// It, wherever it is found.
fn darners() -> Option<PathBuf> {
    let program = std::env::current_exe().ok().and_then(|exe| exe.parent().map(PathBuf::from));
    // (`darner.exe`, which the player starts, lies in the game's folder; this program in one of its own there.)
    let game = std::env::var_os("DARNER_GAME_DIR").map(PathBuf::from);
    folders().into_iter().map(|folder| folder.join(LIBRARY)).find(|f| darner_s(f)).or_else(|| [game, program].into_iter().flatten().find_map(|at| beside(&at)))
}

/// Why the library made nothing, as NGX and the folders have it; `said`: its answer.
fn why_not(able: GetParams, ngx: Ngx, said: &str) -> String {
    let (mut old, mut there) = (None, None);
    {
        let _one = held(&ONE);
        let mut can = std::ptr::null_mut();
        // SAFETY: a place for the answer, and what it made for us is given back.
        unsafe {
            if well(able(&mut can)) && !can.is_null() {
                let map = Map(can);
                if map.get(slot::GET_I32, c"DLSSNR.NeedsUpdatedDriver").is_some_and(|v| v != 0) {
                    old = Some([c"DLSSNR.MinDriverVersionMajor", c"DLSSNR.MinDriverVersionMinor"].map(|name| map.get(slot::GET_U32, name).unwrap_or(0)));
                }
                there = map.get(slot::GET_I32, c"DLSSNR.Available");
                (ngx.destroy)(can);
            }
        }
    }
    let file = folders().into_iter().map(|folder| folder.join(LIBRARY)).any(|f| f.is_file() && !darner_s(&f));
    reason(said, file, darners(), old, there == Some(0))
}

fn reason(said: &str, file: bool, other: Option<PathBuf>, old: Option<[u32; 2]>, none: bool) -> String {
    match (old, file, other) {
        (Some([major, minor]), ..) if major != 0 => format!("it needs NVIDIA's driver {major}.{minor:02} or a newer one ({said})"),
        (Some(_), ..) => format!("it needs a newer driver of NVIDIA's ({said})"),
        (None, false, Some(other)) => {
            format!("NVIDIA's own {LIBRARY} is not in the dlss folder or beside the program; {} is Darner's, which NGX refuses ({said})", other.display())
        }
        (None, false, None) => format!("{LIBRARY} is not in the dlss folder or beside the program ({said})"),
        (None, true, _) if none => format!("this card or driver does not take it, or not this {LIBRARY} ({said})"),
        (None, true, _) => format!("NGX refuses it ({said})"),
    }
}

// ---- At the present ------------------------------------------------------------------------------------------------------------------------

/// A picture it can work on: the format it is seen in and the answer's. (What lies in the texture is what the screen is given, `screen.rs`.)
fn seen_as(format: u32, hdr: bool) -> Option<DXGI_FORMAT> {
    let plain = match format {
        27..=29 => DXGI_FORMAT_R8G8B8A8_UNORM,
        87 | 90 | 91 => DXGI_FORMAT_B8G8R8A8_UNORM,
        23 | 24 => DXGI_FORMAT_R10G10B10A2_UNORM,
        _ => return None,
    };
    (!hdr || plain == DXGI_FORMAT_R10G10B10A2_UNORM).then_some(plain)
}

/// The size the model works at: even numbers.
fn worked_at(size: [u32; 2], part: f32) -> [u32; 2] {
    if part >= 1.0 { size } else { size.map(|n| ((n as f32 * part / 2.0).round() as u32 * 2).clamp(2, n.max(2))) }
}

/// What it is made for. Anything else, and it is made anew.
#[derive(Clone, Copy, PartialEq, Debug)]
struct Key {
    epoch: u64,
    size: [u32; 2],
    work: [u32; 2],
    format: u32,
    hdr: bool,
}

struct Made {
    key: Key,
    feature: Feature,
    /// What the model is shown and what it gives, where that is not the picture itself.
    between: Option<[ID3D12Resource; 2]>,
    /// What it gives where it is shown the picture itself and its answer is laid on that; made when it first is.
    given: OnceLock<ID3D12Resource>,
    out: ID3D12Resource,
}

struct Session {
    made: Option<Arc<Made>>,
    refused: Option<Key>,
    /// When the model last worked.
    last: Option<Instant>,
    /// Pictures in a row it refused, and when the log heard of one.
    failures: u32,
    complained: Option<Instant>,
    told: Told,
    #[cfg(test)]
    worked: u32,
}

static SESSION: Mutex<Session> = Mutex::new(Session {
    made: None,
    refused: None,
    last: None,
    failures: 0,
    complained: None,
    told: Told { last: String::new(), waits: None },
    #[cfg(test)]
    worked: 0,
});

/// What the log has heard: each state once, when it begins.
struct Told {
    last: String,
    waits: Option<(String, Instant)>,
}

impl Told {
    /// Whether to say `state` now. `sure`: it is not one that a single frame without anything makes.
    fn says(&mut self, state: &str, sure: bool, now: Instant) -> bool {
        if self.last == state {
            self.waits = None;
            return false;
        }
        if !sure {
            match &self.waits {
                Some((was, since)) if was == state => {
                    if now.saturating_duration_since(*since) < TOLD_AFTER {
                        return false;
                    }
                }
                _ => {
                    self.waits = Some((state.to_owned(), now));
                    return false;
                }
            }
        }
        self.waits = None;
        state.clone_into(&mut self.last);
        true
    }
}

impl Session {
    fn say(&mut self, state: &str, sure: bool) {
        if self.told.says(state, sure, Instant::now()) {
            tracing::info!("neural rendering: {state}");
        }
    }

    fn refuse(&mut self, key: Key, why: &str) {
        (self.made, self.refused, self.last, self.failures) = (None, Some(key), None, 0);
        NO_USE.store(true, Relaxed);
        self.say(&format!("not used, the picture stays as it is: {why}"), true);
    }

    /// The library refused a picture, which stays as it is. It has to do so a few times in a row before it is not asked any more.
    fn fails(&mut self, key: Key, why: &str) {
        self.failures += 1;
        if self.failures >= ENOUGH {
            return self.refuse(key, &format!("{why}, {ENOUGH} times in a row"));
        }
        self.last = None;
        if self.complained.is_none_or(|at| at.elapsed() > Duration::from_secs(10)) {
            self.complained = Some(Instant::now());
            tracing::warn!("neural rendering: a picture without it ({} in a row): {why}", self.failures);
        }
    }

    fn make(&mut self, device: &ID3D12Device, list: &ID3D12GraphicsCommandList7, key: Key, seen: DXGI_FORMAT) -> Result<Arc<Made>, String> {
        // (NGX has no views in a typeless texture's own format.)
        let between = if key.hdr || key.work != key.size || typeless(key.format) {
            Some([written(device, key.work, PROXY)?, written(device, key.work, PROXY)?])
        } else {
            None
        };
        let out = written(device, key.size, seen)?;
        let feature = match take_ahead(key.epoch, key.work) {
            Some(feature) => feature,
            None => model(device, list, key.work)?,
        };
        WORKED.store(true, Relaxed);
        let made = Arc::new(Made { key, feature, between, given: OnceLock::new(), out });
        self.made = Some(made.clone());
        (self.refused, self.last) = (None, None);
        tracing::info!("neural rendering: made for a picture of {:?} (format {}{}), the model works at {:?}", key.size, key.format, if key.hdr { ", HDR10" } else { "" }, key.work);
        Ok(made)
    }
}

/// The model, made in `list` for pictures of `work`.
fn model(device: &ID3D12Device, list: &ID3D12GraphicsCommandList7, work: [u32; 2]) -> Result<Feature, String> {
    let &(ngx, able) = CORE.get().ok_or("there is no NGX")?;
    Feature::new(ngx, None, list, work).or_else(|said| {
        if !neural_direct::wanted() {
            return Err(why_not(able, ngx, &said));
        }
        let direct = neural_direct::get(device, darners()).and_then(|direct| Feature::new(ngx, Some(direct), list, work));
        direct.map_err(|why| format!("{}; past NGX: {why}", why_not(able, ngx, &said)))
    })
}

/// The model, made while the game still loads ([`super::dlss`]), until a picture wants it.
pub(super) struct Ahead {
    since: Instant,
    epoch: u64,
    work: [u32; 2],
    feature: Feature,
}

static AHEAD: Mutex<Vec<Ahead>> = Mutex::new(Vec::new());

/// Makes the model in `list` for pictures of `size`, as large as the upscaler makes them, if it is wanted. [`is_ahead`] has to follow once the list
/// went to the card.
pub(super) fn ahead(device: &ID3D12Device, list: &ID3D12GraphicsCommandList7, size: [u32; 2]) -> Option<Ahead> {
    if !ASKED.load(Relaxed) || CORE.get().is_none() {
        return None;
    }
    let (epoch, work) = (EPOCH.load(Relaxed), worked_at(size, f32::from_bits(PART.load(Relaxed))));
    // (The engine may begin anew with the model at work.)
    let works = held(&SESSION).made.as_ref().is_some_and(|made| (made.key.epoch, made.key.work) == (epoch, work));
    if works || held(&AHEAD).iter().any(|a| (a.epoch, a.work) == (epoch, work)) {
        return None;
    }
    // (Whether it can be had at all is found out anew, and told, when a picture is there.)
    let feature = model(device, list, work).inspect_err(|why| tracing::info!("neural rendering: not made ahead of the first picture: {why}"));
    Some(Ahead { since: Instant::now(), epoch, work, feature: feature.ok()? })
}

pub(super) fn is_ahead(made: Option<Ahead>) {
    held(&AHEAD).extend(made);
}

/// The one for this, if it was made. Others go, once the card is long through with the list they were made in.
fn take_ahead(epoch: u64, work: [u32; 2]) -> Option<Feature> {
    let mut all = held(&AHEAD);
    let at = all.iter().position(|a| (a.epoch, a.work) == (epoch, work));
    let one = at.map(|at| all.remove(at).feature);
    all.retain(|a| a.since.elapsed() < Duration::from_secs(5));
    one
}

fn bridge(device: &ID3D12Device) -> Result<&'static Bridge, String> {
    static BRIDGE: OnceLock<Result<Bridge, String>> = OnceLock::new();
    BRIDGE.get_or_init(|| Bridge::new(device)).as_ref().map_err(Clone::clone)
}

/// The list [`over`] recorded into does not go to the card: what was made in it never was.
pub(super) fn not_run() {
    held(&SESSION).made = None;
}

/// A frame is shown, by `list`, which is open: the model works on `picture`. `white`: the picture is HDR10, and white is so many nits. What to show in
/// its place, at home when the list has run, and the format to see it in; none: the picture itself. `keeps`: what has to live until then.
///
/// # Safety
/// `picture` is at home and lives until the list has run.
pub(super) unsafe fn over(
    device: &ID3D12Device,
    list: &ID3D12GraphicsCommandList7,
    picture: &ID3D12Resource,
    white: Option<f32>,
    keeps: &mut Vec<Box<dyn Any + Send>>,
) -> Option<(ID3D12Resource, DXGI_FORMAT)> {
    let mut s = held(&SESSION);
    if !ASKED.load(Relaxed) {
        if s.made.take().is_some() || !s.told.last.is_empty() {
            held(&WAY).let_go();
            (s.refused, s.last, s.failures) = (None, None, 0);
            s.told = Told { last: String::new(), waits: None };
            tracing::info!("neural rendering: switched off");
        }
        held(&AHEAD).retain(|a| a.since.elapsed() < Duration::from_secs(5));
        return None;
    }
    let inputs = held(&WAY).ran.take();
    if CORE.get().is_none() {
        NO_USE.store(true, Relaxed);
        s.say("not used, the picture stays as it is: the driver's part of DLSS is not there or was not asked for", true);
        return None;
    }
    // SAFETY: a plain question about a live texture.
    let desc = unsafe { picture.GetDesc() };
    let size = [desc.Width as u32, desc.Height];
    let key = Key {
        epoch: EPOCH.load(Relaxed),
        size,
        work: worked_at(size, f32::from_bits(PART.load(Relaxed))),
        format: desc.Format.0 as u32,
        hdr: white.is_some(),
    };
    if s.refused == Some(key) {
        return None;
    }
    NO_USE.store(false, Relaxed);
    let Some(seen) = seen_as(key.format, key.hdr).filter(|_| desc.SampleDesc.Count == 1) else {
        s.refuse(key, &format!("it does not take a picture of format {}", key.format));
        return None;
    };
    let Some(inputs) = inputs else {
        // (A menu, a film, a load; or the engine's own upscaler, which names neither.)
        if s.last.is_some_and(|last| last.elapsed() > IDLE) && super::card::short() {
            tracing::info!("neural rendering: nothing to work on for a while and little memory left on the card: its own goes until it is needed");
            (s.made, s.last) = (None, None);
        }
        s.say("waits for a frame with depth and movements (they come with DLSS or FSR as the upscaler)", false);
        return None;
    };
    let made = match s.made.clone().filter(|made| made.key == key) {
        Some(made) => Ok(made),
        None => {
            // (Lists on their way keep the old one.)
            s.made = None;
            s.make(device, list, key, seen)
        }
    };
    let made = match made {
        Ok(made) => made,
        Err(why) => {
            s.refuse(key, &why);
            return None;
        }
    };
    let done = {
        keeps.push(Box::new(made.clone()));
        keeps.push(Box::new(inputs.copies.clone()));
        keeps.extend(inputs.kinds.clone().map(|kinds| Box::new(kinds) as Box<dyn Any + Send>));
        let reset = inputs.said.reset || s.last.is_none_or(|last| last.elapsed() > GAP);
        // SAFETY: the caller's; what is ours is kept with the list, and lies at home between presents.
        unsafe { made.work(device, list, picture, seen, white, &inputs, reset) }
    };
    match done {
        Ok(()) => {
            let out = made.out.clone();
            (s.last, s.failures) = (Some(Instant::now()), 0);
            #[cfg(test)]
            {
                s.worked += 1;
            }
            s.say("it works on the picture as shown", true);
            Some((out, seen))
        }
        Err(why) => {
            s.fails(key, &why);
            None
        }
    }
}

impl Made {
    /// # Safety
    /// As for [`over`]; this and the frame's copies live until the list has run.
    #[allow(clippy::too_many_arguments)]
    unsafe fn work(
        &self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList7,
        picture: &ID3D12Resource,
        seen: DXGI_FORMAT,
        white: Option<f32>,
        inputs: &Inputs,
        reset: bool,
    ) -> Result<(), String> {
        let Key { size, work, .. } = self.key;
        let how = *held(&OPTIONS);
        if self.between.is_none() && !how.lays() {
            // SAFETY: the caller's.
            return unsafe {
                turn(list, &[&self.out], Lie::Home, Lie::Written);
                let done = self.feature.evaluate(list, picture, &self.out, size, inputs, &how, reset);
                turn(list, &[&self.out], Lie::Written, Lie::Home);
                done
            };
        }
        // (Where the model can take the picture itself, it is shown that: only its answer needs a place.)
        let (shown, given) = match &self.between {
            Some([shown, given]) => ((shown, PROXY), (given, PROXY)),
            None => ((picture, seen), (self.given(device, seen)?, seen)),
        };
        let bridge = bridge(device)?;
        // SAFETY: the caller's; each is turned before it is written and back before it is read.
        unsafe {
            if self.between.is_some() {
                encode(bridge, list, (picture, seen), shown.0, self.key, white);
            }
            turn(list, &[given.0], Lie::Home, Lie::Written);
            let done = self.feature.evaluate(list, shown.0, given.0, work, inputs, &how, reset);
            turn(list, &[given.0], Lie::Written, Lie::Home);
            done?;
            resolve(bridge, list, (picture, seen), [shown, given], &self.out, self.key, white, Some((inputs, &how)));
        }
        Ok(())
    }

    fn given(&self, device: &ID3D12Device, seen: DXGI_FORMAT) -> Result<&ID3D12Resource, String> {
        if let Some(given) = self.given.get() {
            return Ok(given);
        }
        let [width, height] = self.key.size;
        let made = written(device, self.key.size, seen)?;
        tracing::info!("neural rendering: its answer is laid on the picture by kind of thing: one more texture, {} MiB", u64::from(width) * u64::from(height) * 4 >> 20);
        Ok(self.given.get_or_init(|| made))
    }
}

/// A scale, where 0 stands for none.
fn or_one(v: f32) -> f32 {
    if v == 0.0 { 1.0 } else { v }
}

/// The views of the stencil and of the depth in a copy of the engine's depth, if it has both.
fn stencil_and_depth(format: DXGI_FORMAT) -> Option<[DXGI_FORMAT; 2]> {
    match format {
        DXGI_FORMAT_R32G8X24_TYPELESS | DXGI_FORMAT_D32_FLOAT_S8X24_UINT => Some([DXGI_FORMAT_X32_TYPELESS_G8X24_UINT, DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS]),
        DXGI_FORMAT_R24G8_TYPELESS | DXGI_FORMAT_D24_UNORM_S8_UINT => Some([DXGI_FORMAT_X24_TYPELESS_G8_UINT, DXGI_FORMAT_R24_UNORM_X8_TYPELESS]),
        _ => None,
    }
}

/// One over a pixel's distance is its depth by the first, and the second.
fn away(planes: [f32; 2], inverted: bool) -> [f32; 2] {
    let close = 1.0 / planes[0].min(planes[1]).max(1e-4);
    let far = planes[0].max(planes[1]);
    let far = if far.is_finite() && far > 0.0 { 1.0 / far } else { 0.0 };
    if inverted { [close - far, far] } else { [far - close, close] }
}

fn constants(key: Key, white: Option<f32>, resolve: bool) -> Constants {
    Constants {
        resolve: resolve.into(),
        hdr: key.hdr.into(),
        first: 0,
        same_size: (key.size == key.work).into(),
        size: key.size,
        work: key.work,
        white: white.unwrap_or(1.0).max(80.0),
        most: MOST,
        kinds: [0; 2],
        show: 0,
        inverted: 0,
        motion: [0; 2],
        motion_scale: [0.0; 2],
        away: [0.0; 2],
        surface: [0; 2],
        sorts: 0,
        strength: 1.0,
        parts: [1.0; NEURAL_PARTS],
    }
}

/// What the model is shown, made of the picture.
///
/// # Safety
/// An open list; both are at home and live until it has run.
unsafe fn encode(bridge: &Bridge, list: &ID3D12GraphicsCommandList7, picture: (&ID3D12Resource, DXGI_FORMAT), shown: &ID3D12Resource, key: Key, white: Option<f32>) {
    // SAFETY: the caller's.
    unsafe {
        turn(list, &[shown], Lie::Home, Lie::Written);
        bridge.pass(list, &[Some(picture)], (shown, PROXY), key.work, constants(key, white, false));
        turn(list, &[shown], Lie::Written, Lie::Home);
    }
}

/// The model's change, laid on the picture: as much of it as each thing is to take, by what the frame says of its pixels (none: all of it everywhere).
///
/// # Safety
/// As for [`encode`]; the frame's textures as well.
#[allow(clippy::too_many_arguments)]
unsafe fn resolve(
    bridge: &Bridge,
    list: &ID3D12GraphicsCommandList7,
    picture: (&ID3D12Resource, DXGI_FORMAT),
    [shown, given]: [(&ID3D12Resource, DXGI_FORMAT); 2],
    out: &ID3D12Resource,
    key: Key,
    white: Option<f32>,
    by: Option<(&Inputs, &Options)>,
) {
    let mut constants = constants(key, white, true);
    let mut read = [Some(picture), Some(shown), Some(given), None, None, None, None];
    if let Some((inputs, how)) = by {
        let Inputs { copies, said, kinds } = inputs;
        // SAFETY: plain questions about live textures.
        let like = |t: &ID3D12Resource| unsafe { (t.GetDesc().Format, [t.GetDesc().Width as u32, t.GetDesc().Height]) };
        let used = |[w, h]: [u32; 2], [most_w, most_h]: [u32; 2]| if w == 0 || h == 0 { [most_w, most_h] } else { [w.min(most_w), h.min(most_h)] };
        let (depth, depth_size) = like(&copies.depth);
        if let Some([stencil, depth]) = stencil_and_depth(depth) {
            (read[3], read[4]) = (Some((&copies.depth, stencil)), Some((&copies.depth, depth)));
            constants.kinds = used(said.render, depth_size);
            if let Some(Kinds(surface)) = kinds {
                read[6] = Some((surface, super::rr::SURFACE_FORMAT));
                constants.surface = like(surface).1;
            }
        }
        let (vectors, vectors_size) = like(&copies.vectors);
        let vectors = super::passes::plain(vectors);
        if matches!(vectors, DXGI_FORMAT_R16G16_FLOAT | DXGI_FORMAT_R32G32_FLOAT | DXGI_FORMAT_R16G16B16A16_FLOAT) {
            read[5] = Some((&copies.vectors, vectors));
            constants.motion = used(said.vectors_size, vectors_size);
            constants.motion_scale = std::array::from_fn(|i| or_one(said.vectors_scale[i]) * key.size[i] as f32 / constants.motion[i].max(1) as f32);
        }
        constants.inverted = said.inverted.into();
        constants.away = away(said.planes, said.inverted);
        (constants.show, constants.sorts) = (how.show.into(), how.sorts().into());
        (constants.strength, constants.parts) = (how.strength, how.parts);
    }
    // SAFETY: the caller's.
    unsafe {
        turn(list, &[out], Lie::Home, Lie::Written);
        bridge.pass(list, &read, (out, picture.1), key.size, constants);
        turn(list, &[out], Lie::Written, Lie::Home);
    }
}

#[cfg(test)]
#[path = "neural_tests.rs"]
pub(super) mod tests;
