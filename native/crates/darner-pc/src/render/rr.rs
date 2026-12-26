//! DLSS Ray Reconstruction: what it wants to know besides the picture, found in what the engine draws, and brought into the shape it takes.
//!
//! The model that makes the picture large takes the noise out of traced light as well if it knows the surfaces: their colours, the way they face,
//! how rough they are, how far away what they mirror is, and the camera. The engine has all that, and nothing but its programs says where:
//!
//! * the **surfaces** are the last six targets bound at once with the depth texture the picture has, by their formats ([`SURFACES`]);
//! * the **camera** is in the constants of the draw that writes how everything moved, or of the dispatches that trace what is mirrored ([`View`]);
//! * **what is mirrored** is what the engine's own filter for it reads;
//! * **water** is drawn after the surfaces, which hold the ground below it: what its rays are sent from says how it faces ([`WATER`]).
//!
//! Recorders tell of those ([`targets`], [`Recorder::tell_of_rays`]); [`find`] takes what fits the picture that is to be made. Something missing
//! is said, and DLSS makes this one without it ([`missed`]). From Darner's `dlss/rr.rs`, `rr/hit.rs`,
//! `rr/convert.rs`, `rr/water.rs` and Polka's `rr/convert.rs`, `rr/motion.rs` (GPL-3.0-or-later).
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::*};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, Weak};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::engine::Pipe;
use super::layouts::Bound;
use super::passes::{Is, Pass, Seen, plain, texture, turn};
use super::recorder::{Recorder, Renderer};
use super::records::Says;
use super::textures::Tex;
use crate::title::get;

mod energy;
mod glass;
mod own;

static ASKED: AtomicBool = AtomicBool::new(false);
static THERE: AtomicBool = AtomicBool::new(false);
static GIVEN_UP: AtomicBool = AtomicBool::new(false);

/// The player wants it, or not any more.
pub(crate) fn ask(on: bool) {
    ASKED.store(on, Relaxed);
}

/// The models we choose from, by the library's numbers: F from the first drivers on that have it, and E.
const F: u32 = 6;
const E: u32 = 5;
const HAS_F: u32 = 580_00;
/// No model is chosen.
const OURS: u32 = u32::MAX;
static MODEL: AtomicU32 = AtomicU32::new(OURS);
/// NVIDIA's number for the driver without its dot (621.40 is 62140); 0: it is not known.
static DRIVER: AtomicU32 = AtomicU32::new(0);

/// The model the player wants, by the library's number.
pub(crate) fn ask_model(model: Option<u32>) {
    MODEL.store(model.unwrap_or(OURS), Relaxed);
}

/// What Windows says of NVIDIA's driver, whose own number is in the last five digits.
pub(super) fn driver_is(version: u64) {
    DRIVER.store(own_number(version), Relaxed);
}

fn own_number(version: u64) -> u32 {
    ((version >> 16 & 0xffff) % 10 * 10_000 + (version & 0xffff)) as u32
}

pub(super) fn model() -> u32 {
    chosen(MODEL.load(Relaxed), DRIVER.load(Relaxed))
}

/// The newest model, unless the player wants another; older drivers do not have it.
fn chosen(asked: u32, driver: u32) -> u32 {
    match asked {
        OURS | F if driver != 0 && driver < HAS_F => E,
        OURS => F,
        other => other,
    }
}

/// One of our additions around the library, which its variable takes away again (`0`), or brings where it is for trying only (`1`).
pub(super) struct Addition {
    variable: &'static str,
    usual: bool,
    on: OnceLock<bool>,
}

impl Addition {
    pub(super) const fn new(variable: &'static str) -> Addition {
        Addition { variable, usual: true, on: OnceLock::new() }
    }

    pub(super) const fn for_trying(variable: &'static str) -> Addition {
        Addition { variable, usual: false, on: OnceLock::new() }
    }

    pub(super) fn on(&self) -> bool {
        *self.on.get_or_init(|| {
            let other = std::env::var_os(self.variable).is_some_and(|v| v == if self.usual { "0" } else { "1" });
            if other {
                tracing::info!("DLSS: {}={}", self.variable, u32::from(!self.usual));
            }
            self.usual != other
        })
    }
}

/// The water's surface; the mask of pixels whose past counts less; where mirrored things were; a picture without broken numbers.
static WATER_TOO: Addition = Addition::new("POLKA_RR_WATER");
static MASK: Addition = Addition::new("POLKA_RR_MASK");
// (Not unless `POLKA_RR_SPECULAR_MOTION=1`: it is reckoned before glass gets its own guides, so a pane had the movement of what lies behind it, and on
// metal and paint it changes with each ray's hit: grain while the camera moves. larp-more-better hands none over and is still there.)
static MOTION: Addition = Addition::for_trying("POLKA_RR_SPECULAR_MOTION");
static CLEAN: Addition = Addition::new("POLKA_RR_CLEAN");

/// Whether the library has it for this card (`why`: what it says otherwise).
pub(super) fn offered(there: bool, why: &str) {
    THERE.store(there, Relaxed);
    if there {
        tracing::info!("Ray Reconstruction: to be had");
    } else {
        tracing::info!("Ray Reconstruction: not to be had ({why})");
    }
}

/// Whether it is to make the pictures.
#[inline]
pub(super) fn on() -> bool {
    ASKED.load(Relaxed) && THERE.load(Relaxed) && !GIVEN_UP.load(Relaxed)
}

/// Has the engine leave its own filters for mirrored light off, which would smooth away what the model is to see. Only at the start.
///
/// # Safety
/// The program of this build is mapped at `base` and nothing of it runs yet.
pub(super) unsafe fn filters_off(base: usize) {
    let Some(build) = darner_game::identify(crate::title::BUILD) else { return };
    let mut all = true;
    for p in build.denoiser_filters {
        // SAFETY: by contract; the bytes are compared.
        match unsafe { darner_loader::patch(base + p.rva, p.expect, p.write) } {
            Ok(()) => tracing::info!("Ray Reconstruction: the engine's {}", p.name),
            Err(e) => {
                all = false;
                tracing::warn!("Ray Reconstruction: the engine's filter stays ({} at +{:#x}): {e}", p.name, p.rva);
            }
        }
    }
    // (What builds on them wants them all, as in Classic.)
    let mut raw = all;
    for p in build.raw_reflections {
        // SAFETY: as above.
        if let Err(e) = unsafe { darner_loader::patch(base + p.rva, p.expect, p.write) } {
            raw = false;
            tracing::warn!("Ray Reconstruction: the engine's stays ({} at +{:#x}): {e}", p.name, p.rva);
        }
    }
    if raw {
        tracing::info!("Ray Reconstruction: the engine's reflections: a ray for each pixel as far as its budget goes, none of screen space, nothing of earlier frames");
    }
    RAW.store(raw, Relaxed);
    BASE.store(base, Relaxed);
}

/// `POLKA_RR_TRIAL=1`: every six seconds another part of what is done for mirrored light is left out, and the log says which, so that a look
/// at the screen (or a recording of it) says which part a fault comes from. 0: all of it; 1: without each point's own ray at glass and
/// water; 2: without the guides of glass; 4: without the brightness of the engine.
pub(super) fn trial() -> u32 {
    static ON: OnceLock<Option<Instant>> = OnceLock::new();
    static NOW: AtomicU32 = AtomicU32::new(0);
    let Some(began) = ON.get_or_init(|| std::env::var("POLKA_RR_TRIAL").is_ok_and(|v| v.trim() == "1").then(Instant::now)) else { return 0 };
    const PARTS: [u32; 6] = [0, 1, 0, 2, 0, 4];
    let part = PARTS[(began.elapsed().as_secs() / 6) as usize % PARTS.len()];
    if NOW.swap(part, Relaxed) != part {
        tracing::info!("Ray Reconstruction: trial: {}", match part {
            1 => "without each point's own ray at glass and water",
            2 => "without the guides of glass",
            4 => "without the engine's brightness of mirrored light",
            _ => "everything",
        });
    }
    part
}

/// How many of every four pixels keep their reflection's ray, for the program that deals them out ([`super::plan::Source::Reflection`]): all four
/// for opaque things, glass and water while reflections are raw. The engine gives fewer where its budget is short, another choice of pixels in
/// each view, and its own filters hid that: raw ones showed it as reflections that come and go. (larp-more-better, LarpSandwich and Tequila keep
/// all of them as well.) Not with `POLKA_KEEP_RAYS=0`.
pub(crate) fn kept_rays() -> u32 {
    static ON: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let on = *ON.get_or_init(|| {
        let on = std::env::var("POLKA_KEEP_RAYS").map_or(true, |v| v.trim() != "0");
        tracing::info!("Ray Reconstruction: {}", if on { "every reflection ray is kept while they are raw" } else { "rays are dealt out as the engine does (POLKA_KEEP_RAYS=0)" });
        on
    });
    if on && is_raw() && crate::engine::full_rays::installed() { 0x444 } else { 0 }
}

/// Whether the engine's reflections are the raw ones.
pub(crate) fn is_raw() -> bool {
    RAW.load(Relaxed)
}

/// The engine's own filters stay for this start; the key can still switch them.
///
/// # Safety
/// The program of this build is mapped at `base`.
pub(super) unsafe fn filters_kept(base: usize) {
    RAW.store(false, Relaxed);
    BASE.store(base, Relaxed);
}

/// Where the program is, once its filters were looked at.
static BASE: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

/// F12: the engine's own filters for mirrored light back on, or off again, while the game runs. What it is now; nothing: there was nothing
/// to switch. (The size the reflections are traced at stays: the engine only reads it when a level is chosen.)
pub(crate) fn switch_raw() -> Option<bool> {
    let base = BASE.load(Relaxed);
    let build = darner_game::identify(crate::title::BUILD)?;
    if base == 0 {
        return None;
    }
    let raw = !RAW.load(Relaxed);
    // (Raw ones at half of each side, with nothing that makes them larger, are broken ones: they need what the start puts in place.)
    // (Nor are they switched off there: a card stopped answering 16 s after that, in a start that had the engine's filters.)
    if !crate::engine::full_rays::installed() {
        tracing::info!("Ray Reconstruction: raw reflections stay as they are: this start did not put full-size tracing in place; the key works after a start with them on");
        return None;
    }
    let pick = crate::engine::full_rays::pick();
    let all = build.denoiser_filters.iter().chain(build.raw_reflections).map(|p| (base + p.rva, p.expect, p.write)).chain([(base + pick.0, &pick.1[..], &pick.2[..])]);
    // Those that are not yet as wanted. (One that was never taken is left as it is.)
    let wanted: Vec<(usize, &[u8], &[u8])> = all
        .map(|(at, stock, ours)| if raw { (at, stock, ours) } else { (at, ours, stock) })
        // SAFETY: the program's own code, mapped for as long as it runs.
        .filter(|&(at, from, _)| unsafe { std::slice::from_raw_parts(at as *const u8, from.len()) } == from)
        .collect();
    if wanted.is_empty() {
        return None;
    }
    // SAFETY: whole instructions of the engine's, each in place of one of the same length.
    match unsafe { darner_loader::patch_while_all_stand(&wanted) } {
        Ok(()) => {
            RAW.store(raw, Relaxed);
            tracing::info!("Ray Reconstruction: raw reflections {} by the key ({} places)", if raw { "on" } else { "off" }, wanted.len());
            Some(raw)
        }
        Err(why) => {
            tracing::warn!("Ray Reconstruction: raw reflections stay as they are: {why}");
            None
        }
    }
}

/// The engine's reflections are the raw ones of this frame, of a ray for each pixel.
static RAW: AtomicBool = AtomicBool::new(false);

fn held<T>(lock: &'static Mutex<T>) -> MutexGuard<'static, T> {
    lock.lock().unwrap_or_else(|e| e.into_inner())
}

// ---- The camera ---------------------------------------------------------------------------------------------------------------------------

type Matrix = [[f32; 4]; 4];

/// The engine's camera, as its constants of 480 bytes have it.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct View {
    /// From the world's axes to the camera's, and back.
    turned: Matrix,
    back: Matrix,
    eye: [f32; 3],
    /// By how much the picture is moved.
    jitter: [f32; 2],
    /// From the camera to the picture, which is not moved here.
    pub(super) projection: Matrix,
}

const VIEW: usize = 480;

impl View {
    /// `None`: they are no camera's.
    fn of(bytes: &[u8; VIEW]) -> Option<View> {
        let word = |i: usize| f32::from_le_bytes([bytes[4 * i], bytes[4 * i + 1], bytes[4 * i + 2], bytes[4 * i + 3]]);
        let block = |at: usize| -> Matrix { std::array::from_fn(|r| std::array::from_fn(|c| word(at + 4 * r + c))) };
        let (turned, mut projection, back) = (block(0), block(16), block(32));
        let along = |i: usize, j: usize| (0..3).map(|k| turned[i][k] * turned[j][k]).sum::<f32>();
        let axes = (0..3).all(|i| (0..3).all(|j| (along(i, j) - f32::from(u8::from(i == j))).abs() < 1e-3 && (turned[i][j] - back[j][i]).abs() < 1e-4));
        let last = [0.0, 0.0, 0.0, 1.0];
        let still = [&turned, &back].iter().all(|m| (0..3).all(|i| m[i][3] == 0.0) && m[3] == last);
        let offset = [word(48), word(49), word(50)];
        let numbers = offset.iter().chain(projection.iter().flatten()).all(|v| v.is_finite());
        if !(axes && still && numbers && projection[0][0] > 0.0 && projection[1][1] > 0.0 && projection[2][3] == -1.0 && projection[3][3] == 0.0) {
            return None;
        }
        let jitter = [projection[2][0], projection[2][1]];
        (projection[2][0], projection[2][1]) = (0.0, 0.0);
        Some(View { turned, back, eye: offset.map(|v| -v), jitter, projection })
    }

    /// From the world to the camera, with where it is.
    pub(super) fn of_world(&self) -> Matrix {
        let mut m = self.turned;
        for (axis, to) in m[3][..3].iter_mut().enumerate() {
            *to = -(0..3).map(|i| self.eye[i] * self.turned[i][axis]).sum::<f32>();
        }
        m
    }

    /// Whether a picture drawn with it is moved by so many pixels.
    fn moved(&self, jitter: [f32; 2], render: [u32; 2]) -> bool {
        (0..2).all(|a| (self.jitter[a] * render[a] as f32 * [-0.5, 0.5][a] - jitter[a]).abs() < 0.015)
    }
}

// ---- What recorders tell -------------------------------------------------------------------------------------------------------------------

/// The formats the surfaces' targets are seen in. The first has the colours, the second how smooth they are (red) and the way they face (the other
/// three), the third what they mirror head on, in a way
/// of its own (`shaders/guides.hlsl`).
const SURFACES: [u32; 6] = [29, 28, 28, 28, 28, 28];

struct Surfaces {
    frame: u64,
    depth: u32,
    size: [u32; 2],
    textures: [Weak<Tex>; 3],
}

struct Camera {
    frame: u64,
    depth: u32,
    size: [u32; 2],
    /// It is the one the picture is drawn with for sure, and not one of before.
    drawn: bool,
    view: View,
}

struct Mirrored {
    frame: u64,
    depth: u32,
    size: [u32; 2],
    /// How far the rays went, and whose they are.
    textures: [Weak<Tex>; 2],
}

struct Water {
    frame: u64,
    /// The way it faces with how rough it is, its depth, and how far its rays went.
    textures: [Weak<Tex>; 3],
}

#[derive(Default)]
struct Told {
    surfaces: VecDeque<Surfaces>,
    cameras: VecDeque<Camera>,
    mirrored: VecDeque<Mirrored>,
    water: Option<Water>,
    glass: Option<glass::Glass>,
}

static TOLD: Mutex<Told> = Mutex::new(Told { surfaces: VecDeque::new(), cameras: VecDeque::new(), mirrored: VecDeque::new(), water: None, glass: None });

fn keep<T>(all: &mut VecDeque<T>, one: T) {
    if all.len() >= 32 {
        all.pop_front();
    }
    all.push_back(one);
}

fn size(tex: &Tex) -> [u32; 2] {
    [tex.title.width as u32, tex.title.height]
}

/// These are bound, seen in these formats, the colours first and depth behind them.
pub(super) fn targets(formats: &[u32], bound: &[Bound], frame: u64) {
    if formats != SURFACES || bound.len() <= SURFACES.len() {
        return;
    }
    let (all, depth) = (&bound[..SURFACES.len()], &bound[SURFACES.len()].tex);
    if !depth.depth() || all.iter().any(|b| size(&b.tex) != size(depth)) {
        return;
    }
    let one = Surfaces { frame, depth: depth.id, size: size(depth), textures: [0, 1, 2].map(|i| Arc::downgrade(&all[i].tex)) };
    let mut told = held(&TOLD);
    told.surfaces.retain(|s| s.depth != one.depth);
    keep(&mut told.surfaces, one);
}

/// The draw that writes how everything moved: its programs.
const MOVED: [u64; 2] = [0x4adc_feaa_24ae_6450, 0x9ab9_6b7a_002d_6ac8];
/// Dispatches that trace what is mirrored.
const TRACED: [u64; 2] = [0x7168_dd78_1ca7_efb9, 0xfd83_93c7_f4e0_e3da];
/// What reads the traced light: a draw's program before its pixels, those of its pixels, and a dispatch.
const FILTERED: u64 = 0x66d4_8483_2187_660b;
const FILTERED_PIXELS: [u64; 2] = [0xb0b1_3939_3368_8a5a, 0x791a_92af_b55b_daf6];
const FILTERED_GROUPS: u64 = 0x6338_1c32_50b2_87fa;
/// Where depth is among what every program can read.
const DEPTH: (u8, u32) = (0, 94);
/// Dispatches that send the rays of water, out into the scene or along the picture, and where the three textures of [`Water`] are for both.
const WATER: [u64; 2] = [0x0494_59e0_c78e_0d50, 0x1127_6d0c_8bbe_180a];
const WATER_AT: [(u8, u32); 3] = [(1, 9), (1, 3), (1, 15)];

impl Recorder {
    /// The last draw or dispatch may be one of those that say something of the camera or of traced light.
    ///
    /// # Safety
    /// As [`Recorder::draw`], right behind it.
    pub(super) unsafe fn tell_of_rays(&mut self, pipe: Pipe) {
        // SAFETY: the caller's.
        unsafe {
            self.rays_begin(pipe);
            self.tell_of_glass(pipe);
        }
        let draw = pipe == Pipe::Graphics;
        let [compute, vertex, pixel] = self.hashes();
        if compute.is_some_and(|c| WATER.contains(&c)) {
            // SAFETY: the caller's.
            return unsafe { self.tell_of_water(pipe) };
        }
        // Where the camera's constants are, and where the rays' two textures are.
        let (camera, rays) = match (compute, vertex, pixel) {
            (Some(c), ..) if TRACED.contains(&c) => ((1, 18), None),
            (Some(FILTERED_GROUPS), ..) => ((1, 11), Some([(1, 2), (1, 4)])),
            (None, Some(v), Some(p)) if [v, p] == MOVED || [p, v] == MOVED => ((1, 1), None),
            (None, Some(FILTERED), Some(p)) if FILTERED_PIXELS.contains(&p) => ((1, 12), Some([(1, 1), (1, 4)])),
            _ => return,
        };
        // SAFETY: the caller's, all the way down.
        unsafe {
            let Some(Says::Constant { address, size: bytes }) = self.says(pipe, camera.0, camera.1) else { return };
            let r = self.shared();
            let mut constants = [0u8; VIEW];
            if (bytes as usize) < VIEW || !r.space.read(r.space.title_address(address), constants.as_mut_ptr(), VIEW as u64) {
                return;
            }
            let Some(view) = View::of(&constants) else { return };
            let frame = r.space.frames();
            let mut seen = |(slot, entry): (u8, u32)| match self.says(pipe, slot, entry) {
                Some(Says::Shader { resource, .. }) => r.textures.get(resource.object),
                _ => None,
            };
            let drawn = draw && rays.is_none();
            let mirrored = rays.map(|rays| rays.map(&mut seen));
            let depth = if drawn { self.bound_depth() } else { seen(DEPTH) };
            let Some(depth) = depth else { return };
            let picture = if draw {
                let viewport: [u32; 6] = get(self.ctx() + super::engine::at::VIEWPORT);
                [viewport[2], viewport[3]].map(|v| f32::from_bits(v).round() as u32)
            } else {
                size(&depth)
            };
            let mut told = held(&TOLD);
            keep(&mut told.cameras, Camera { frame, depth: depth.id, size: picture, drawn, view });
            if let Some([Some(far), Some(whose)]) = mirrored {
                told.mirrored.retain(|m| m.depth != depth.id);
                keep(&mut told.mirrored, Mirrored { frame, depth: depth.id, size: picture, textures: [Arc::downgrade(&far), Arc::downgrade(&whose)] });
            }
        }
    }
}

impl Recorder {
    /// The last dispatch sent the rays of water.
    ///
    /// # Safety
    /// As [`Recorder::tell_of_rays`].
    unsafe fn tell_of_water(&mut self, pipe: Pipe) {
        if !WATER_TOO.on() {
            return;
        }
        let r = self.shared();
        let textures = WATER_AT.map(|(slot, entry)| {
            // SAFETY: the caller's.
            match unsafe { self.says(pipe, slot, entry) } {
                Some(Says::Shader { resource, .. } | Says::Unordered { resource, .. }) => r.textures.get(resource.object),
                _ => None,
            }
        });
        if let [Some(surface), Some(depth), Some(far)] = &textures {
            let water = Water { frame: r.space.frames(), textures: [surface, depth, far].map(Arc::downgrade) };
            held(&TOLD).water = Some(water);
        }
    }
}

// ---- What there is for a picture ------------------------------------------------------------------------------------------------------------

/// What was told so many frames ago still counts: lists of a frame are recorded beside each other, and a picture may come before what is told of it.
/// (No more than that: the places a picture is moved to come around after eight, and a camera is told from others by them.)
const FRESH: u64 = 4;
/// The same for water. What its textures hold is of another view if it was not drawn for longer.
const FRESH_WATER: u64 = 2;

/// The picture that is to be made.
#[derive(Clone, Copy)]
pub(super) struct Wanted<'a> {
    pub(super) render: [u32; 2],
    pub(super) jitter: [f32; 2],
    pub(super) depth: &'a Arc<Tex>,
    pub(super) vectors: &'a Arc<Tex>,
    /// It is of light, not of colours from 0 to 1; how things moved is as large as it is shown.
    pub(super) hdr: bool,
    pub(super) vectors_at_output: bool,
}

/// What there is for it.
pub(super) struct Found {
    pub(super) view: View,
    /// It is the camera of this picture for sure, not one near it.
    pub(super) sure: bool,
    surfaces: [Arc<Tex>; 3],
    mirrored: Option<[Arc<Tex>; 2]>,
    water: Option<[Arc<Tex>; 3]>,
    /// What stands before the surfaces.
    glass: Option<glass::Pane>,
    depth: Arc<Tex>,
}

impl Found {
    /// All that is read of the engine's.
    pub(super) fn textures(&self) -> impl Iterator<Item = &Arc<Tex>> {
        self.surfaces.iter().chain(self.mirrored.iter().flatten()).chain(self.water.iter().flatten()).chain(self.glass.iter().flat_map(glass::Pane::textures))
    }
}

/// The camera, and whether it is the picture's own for sure.
fn camera(told: &Told, w: &Wanted, now: u64) -> Option<(View, bool)> {
    let fits = |c: &&Camera| c.depth == w.depth.id && c.size == w.render && now.abs_diff(c.frame) <= FRESH;
    let of = |ok: &dyn Fn(&&Camera) -> bool| told.cameras.iter().rev().filter(fits).find(ok).map(|c| c.view);
    let moved = |c: &&Camera| c.view.moved(w.jitter, w.render);
    // (One of the frame before is a frame off, and is better than a picture made another way in between.)
    let own = of(&|c| c.drawn && moved(c)).or_else(|| of(&moved)).map(|view| (view, true));
    own.or_else(|| of(&|c| c.drawn).or_else(|| of(&|_| true)).map(|view| (view, false)))
}

fn mirrored(told: &Told, w: &Wanted, now: u64) -> Option<[Arc<Tex>; 2]> {
    let one = told.mirrored.iter().rev().find(|m| m.depth == w.depth.id && m.size == w.render && now.abs_diff(m.frame) <= FRESH)?;
    let [far, whose] = &one.textures;
    let (far, whose) = (far.upgrade()?, whose.upgrade()?);
    // (One for each pixel, or for each four.)
    let half = w.render.map(|s| s.div_ceil(2));
    let fits = size(&far) == size(&whose) && [w.render, half].contains(&size(&far));
    (fits && far.view_format(34, false, 0) == Some(34) && whose.view_format(42, false, 0) == Some(42)).then_some([far, whose])
}

/// The water in front of the picture's surfaces, if some was drawn just now.
fn water(told: &Told, w: &Wanted, now: u64) -> Option<[Arc<Tex>; 3]> {
    let one = told.water.as_ref().filter(|one| now.abs_diff(one.frame) <= FRESH_WATER)?;
    let [surface, depth, far] = &one.textures;
    let (surface, depth, far) = (surface.upgrade()?, depth.upgrade()?, far.upgrade()?);
    let half = w.render.map(|s| s.div_ceil(2));
    let fits = [&surface, &depth].iter().all(|t| size(t) == w.render) && [w.render, half].contains(&size(&far));
    let read = |t: &Tex, format: u32| t.view_format(format, false, 0) == Some(format);
    let depth_too = matches!(depth.view_format(0, false, 0), Some(21 | 41 | 46 | 56)) || read(&depth, 41);
    (fits && read(&surface, 28) && read(&far, 34) && depth_too).then_some([surface, depth, far])
}

/// What there is for the picture at frame `now`; an error says what is missing. (How far mirrored light went may be: it is told as not known then.
/// Another kind of picture in between would be worse, with the engine's filters off.)
fn look(told: &Told, w: &Wanted, now: u64) -> Result<Found, String> {
    if !w.hdr {
        return Err("the engine's picture is not one of light".into());
    }
    if w.vectors_at_output || size(w.vectors).iter().zip(w.render).any(|(s, r)| *s < r) {
        return Err("what the engine says of movement is of another size".into());
    }
    let surfaces = told.surfaces.iter().find(|s| s.depth == w.depth.id && now.abs_diff(s.frame) <= FRESH).ok_or("the engine's surfaces are not found")?;
    if surfaces.size != w.render {
        return Err(format!("the engine's surfaces are {:?}, the picture is {:?}", surfaces.size, w.render));
    }
    let [a, b, c] = surfaces.textures.each_ref().map(Weak::upgrade);
    let textures = a.zip(b).zip(c).map(|((a, b), c)| [a, b, c]).ok_or("the engine's surfaces are gone")?;
    let (view, sure) = camera(told, w, now).ok_or("the engine's camera is not found")?;
    let mirrored = mirrored(told, w, now);
    // (It costs the picture nothing: it is made as if there was none.)
    let glass = if mirrored.is_some() && trial() & 2 == 0 { glass::look(told, w.render, now).unwrap_or_else(|why| lacks("glass", &why)) } else { None };
    Ok(Found { view, sure, surfaces: textures, mirrored, water: water(told, w, now), glass, depth: w.depth.clone() })
}

/// One of the guides beyond the surfaces is not to be had: said once for each.
fn lacks<T>(what: &'static str, why: &str) -> Option<T> {
    static SAID: Mutex<Vec<&str>> = Mutex::new(Vec::new());
    let mut said = held(&SAID);
    if !said.contains(&what) {
        said.push(what);
        tracing::warn!("Ray Reconstruction: goes without the guides of {what}: {why}");
    }
    None
}

/// The first picture that has one of them.
fn has(what: &'static str) {
    static SAID: Mutex<Vec<&str>> = Mutex::new(Vec::new());
    let mut said = held(&SAID);
    if !said.contains(&what) {
        said.push(what);
        tracing::info!("Ray Reconstruction: knows of {what}");
    }
}

static USED: AtomicU64 = AtomicU64::new(0);
static FAILED: AtomicU32 = AtomicU32::new(0);

/// What there is for a picture; an error says what is missing.
pub(super) fn find(r: &Renderer, wanted: &Wanted) -> Result<Found, String> {
    look(&held(&TOLD), wanted, r.space.frames())
}

/// Pictures it did not make since the log heard of them last.
struct Misses {
    told: Option<Instant>,
    lines: u32,
    /// Those DLSS made alone, of those the ones for which the last one could have stood, and those for which it did.
    alone: u32,
    could: u32,
    stood: u32,
    why: String,
}

impl Misses {
    /// After so long the log hears of those since, and more rarely if they do not end.
    fn wait(&self) -> Duration {
        Duration::from_secs(if self.lines < 20 { 5 } else { 60 })
    }

    fn line(&mut self, now: Instant) -> Option<String> {
        if self.alone + self.stood == 0 || self.told.is_some_and(|told| now.saturating_duration_since(told) < self.wait()) {
            return None;
        }
        let line = format!("{} pictures made by DLSS alone ({} right behind one of its own), {} for which the last one stood; the last: {}", self.alone, self.could, self.stood, self.why);
        (self.told, self.lines) = (Some(now), self.lines + 1);
        (self.alone, self.could, self.stood) = (0, 0, 0);
        Some(line)
    }
}

static MISSES: Mutex<Misses> = Mutex::new(Misses { told: None, lines: 0, alone: 0, could: 0, stood: 0, why: String::new() });
static MISSED: AtomicBool = AtomicBool::new(false);

/// It did not make a picture, for this reason: the last one stands in its place (`stands`), or DLSS makes it alone. `could`: the last one lay there.
pub(super) fn missed(why: &str, could: bool, stands: bool) {
    let mut misses = held(&MISSES);
    if stands {
        misses.stood += 1;
    } else {
        misses.alone += 1;
        misses.could += u32::from(could);
    }
    if misses.why != why {
        misses.why = why.to_owned();
    }
    MISSED.store(true, Relaxed);
    tell_of_misses(&mut misses);
}

fn tell_of_misses(misses: &mut Misses) {
    if let Some(line) = misses.line(Instant::now()) {
        MISSED.store(false, Relaxed);
        tracing::warn!("Ray Reconstruction: not every picture: {line}");
    }
}

/// It made a picture.
pub(super) fn made() {
    FAILED.store(0, Relaxed);
    if USED.fetch_add(1, Relaxed) == 0 {
        tracing::info!("Ray Reconstruction: makes the pictures now");
    }
    if MISSED.load(Relaxed) {
        tell_of_misses(&mut held(&MISSES));
    }
}

/// It refused one. After thirty in a row it is not asked any more.
pub(super) fn refused() {
    if FAILED.fetch_add(1, Relaxed) + 1 >= 30 && !GIVEN_UP.swap(true, Relaxed) {
        tracing::warn!("Ray Reconstruction: given up until the game ends");
    }
}

// ---- The shape it takes ---------------------------------------------------------------------------------------------------------------------

const PROGRAM: &[u8] = include_bytes!("../../shaders/guides.dxil");
const WORDS: usize = 36;
const READS: u32 = 14;
const WRITES: u32 = 8;

/// Colours; what is mirrored head on; the way surfaces face and how rough they are; how far what they mirror is.
const FORMATS: [DXGI_FORMAT; 4] = [DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R16_FLOAT];
/// Where mirrored things were, the mask, and what neural rendering wants to know of the surfaces ([`super::neural`]): 4, 1 and 4 bytes for a pixel.
const MOVED_FORMAT: DXGI_FORMAT = DXGI_FORMAT_R16G16_FLOAT;
const MASK_FORMAT: DXGI_FORMAT = DXGI_FORMAT_R8_UNORM;
pub(super) const SURFACE_FORMAT: DXGI_FORMAT = DXGI_FORMAT_R32_UINT;

/// What the library is told of a picture besides it.
#[derive(Clone)]
pub(super) struct Guides {
    /// By [`FORMATS`].
    pub(super) surfaces: [ID3D12Resource; 4],
    pub(super) moved: Option<ID3D12Resource>,
    pub(super) mask: Option<ID3D12Resource>,
    pub(super) kinds: Option<ID3D12Resource>,
    /// Those of the frames before, the oldest first: with [`super::beside`] neural rendering may still read them.
    round: Vec<ID3D12Resource>,
}

impl Guides {
    fn new(device: &ID3D12Device, render: [u32; 2]) -> Result<Guides, String> {
        let [a, b, c, d] = FORMATS.map(|f| texture(device, render, f));
        let or_none = |on: bool, format| on.then(|| texture(device, render, format)).transpose();
        Ok(Guides {
            surfaces: [a?, b?, c?, d?],
            moved: or_none(MOTION.on(), MOVED_FORMAT)?,
            mask: or_none(MASK.on(), MASK_FORMAT)?,
            kinds: None,
            round: Vec::new(),
        })
    }

    fn all(&self) -> impl Iterator<Item = &ID3D12Resource> {
        self.surfaces.iter().chain(&self.moved).chain(&self.mask).chain(&self.kinds)
    }

    /// Bytes for a pixel.
    fn each(&self) -> u32 {
        26 + 4 * u32::from(self.moved.is_some()) + u32::from(self.mask.is_some())
    }
}

/// What comes with the picture itself.
pub(super) struct With<'a> {
    pub(super) picture: &'a Arc<Tex>,
    pub(super) vectors: &'a Arc<Tex>,
    /// What a pixel is in the numbers of `vectors`.
    pub(super) scale: [f32; 2],
    /// The engine's own masks: of pixels whose past counts less, and of what is seen through.
    pub(super) masks: [Option<&'a Arc<Tex>>; 2],
    /// The camera of the picture the library made right before this one.
    pub(super) before: Option<View>,
    /// Neural rendering wants to know the surfaces.
    pub(super) kinds: bool,
}

/// Whether the engine's masks count.
pub(super) fn masks_too() -> bool {
    MASK.on()
}

/// How a mask of the engine's is read, if it is one that covers the picture.
pub(super) fn mask_format(mask: &Tex, render: [u32; 2]) -> Option<DXGI_FORMAT> {
    let covers = size(mask).iter().zip(render).all(|(s, r)| *s >= r) && mask.title.samples <= 1;
    let format = plain(DXGI_FORMAT(mask.format as i32));
    let one = matches!(format, DXGI_FORMAT_R8_UNORM | DXGI_FORMAT_R16_UNORM | DXGI_FORMAT_R16_FLOAT | DXGI_FORMAT_R32_FLOAT);
    (covers && one && !mask.depth()).then_some(format)
}

#[derive(Default)]
struct Made {
    pass: Option<Pass>,
    guides: Option<([u32; 2], Guides)>,
    /// The depth the mirrored rays began at, as large as the guides.
    reflector: Option<ID3D12Resource>,
    /// Those that lists on their way may still use.
    left: Vec<(Instant, Vec<ID3D12Resource>)>,
    /// Whether programs may read and write pictures of this format in their place.
    in_place: Option<(DXGI_FORMAT, bool)>,
}

// SAFETY: D3D12's objects are free-threaded.
unsafe impl Send for Made {}

static MADE: Mutex<Option<Made>> = Mutex::new(None);

// What there is besides the surfaces, as the program has it.
const REACTIVE: u32 = 1;
const TRANSPARENCY: u32 = 2;
const IN_PLACE: u32 = 4;
const WITH_WATER: u32 = 8;
const BEFORE: u32 = 16;
const KINDS: u32 = 32;

/// From the camera's axes now to those of `then`, with how far it moved: the eyes are taken from each other first, so that small steps stay.
fn relative(now: &View, then: &View) -> [[f32; 4]; 3] {
    let to = |k: usize, j: usize| if j == 3 { now.eye[k] - then.eye[k] } else { now.back[j][k] };
    std::array::from_fn(|i| std::array::from_fn(|j| (0..3).map(|k| then.back[i][k] * to(k, j)).sum()))
}

/// What the program is told: the size, which way it looks at a surface without a camera, the camera, and that of the picture before.
fn words(render: [u32; 2], view: &View, mirrored: bool, flags: u32, scale: [f32; 2], before: Option<&View>) -> [u32; WORDS] {
    let mut w = [0; WORDS];
    w[..4].copy_from_slice(&[render[0], render[1], 0.5f32.to_bits(), 1]);
    for (row, axis) in view.back.iter().take(3).enumerate() {
        w[4 + 4 * row..7 + 4 * row].copy_from_slice(&[axis[0], axis[1], axis[2]].map(f32::to_bits));
    }
    let p = &view.projection;
    (w[7], w[11], w[15]) = (p[0][0].to_bits(), p[1][1].to_bits(), mirrored.into());
    (w[16], w[17]) = (p[3][2].to_bits(), p[2][2].to_bits());
    let scale = scale.map(|v| if v == 0.0 { 1.0 } else { v });
    w[18..20].copy_from_slice(&scale.map(f32::to_bits));
    w[22] = flags;
    if let Some(before) = before.filter(|_| scale.iter().all(|v| v.is_finite())) {
        w[20..22].copy_from_slice(&[before.projection[0][0], before.projection[1][1]].map(f32::to_bits));
        w[22] |= BEFORE;
        for (row, to) in relative(view, before).iter().zip(w[24..].chunks_exact_mut(4)) {
            to.copy_from_slice(&row.map(f32::to_bits));
        }
    }
    w
}

/// Whether programs may read and write textures of this format.
fn read_and_written(device: &ID3D12Device, format: DXGI_FORMAT) -> bool {
    let mut said = D3D12_FEATURE_DATA_FORMAT_SUPPORT { Format: format, ..Default::default() };
    let both = D3D12_FORMAT_SUPPORT2_UAV_TYPED_LOAD | D3D12_FORMAT_SUPPORT2_UAV_TYPED_STORE;
    // SAFETY: a question into a structure of ours, of its size.
    let asked = unsafe { device.CheckFeatureSupport(D3D12_FEATURE_FORMAT_SUPPORT, (&raw mut said).cast(), size_of_val(&said) as u32) };
    asked.is_ok() && said.Support2 & both == both
}

/// The surfaces of the picture made last, if they were wanted.
pub(super) fn last_kinds() -> Option<ID3D12Resource> {
    held(&MADE).as_ref()?.guides.as_ref()?.1.kinds.clone()
}

/// Records what makes the guides of what was found, whose textures are at home. The guides are too, before and after.
pub(super) fn guides(device: &ID3D12Device, list: &ID3D12GraphicsCommandList7, found: &Found, with: &With, render: [u32; 2]) -> Result<Guides, String> {
    let mut all = held(&MADE);
    let all = all.get_or_insert_default();
    all.left.retain(|(since, _)| since.elapsed() < Duration::from_secs(5));
    if all.guides.as_ref().is_some_and(|(of, _)| *of != render) {
        all.left.extend(all.guides.take().map(|(_, g)| (Instant::now(), g.all().chain(&g.round).cloned().collect())));
        all.left.extend(all.reflector.take().map(|r| (Instant::now(), vec![r])));
    }
    let pixels = u64::from(render[0]) * u64::from(render[1]);
    if all.guides.is_none() {
        let guides = Guides::new(device, render)?;
        tracing::info!(
            "Ray Reconstruction: what it is told lies in textures of {} MiB (movement of mirrored things {}, mask {})",
            u64::from(guides.each()) * pixels >> 20,
            guides.moved.is_some(),
            guides.mask.is_some()
        );
        all.guides = Some((render, guides));
    }
    if let Some((_, guides)) = &mut all.guides
        && guides.kinds.is_some() != with.kinds
    {
        let round = std::mem::take(&mut guides.round);
        all.left.extend(guides.kinds.take().map(|t| (Instant::now(), round.into_iter().chain([t]).collect())));
        if with.kinds {
            guides.kinds = Some(texture(device, render, SURFACE_FORMAT)?);
            tracing::info!("Ray Reconstruction: a pixel's surface for neural rendering, a texture of {} MiB", 4 * pixels >> 20);
        }
    }
    if let Some((_, guides)) = &mut all.guides
        && with.kinds
        && super::beside::may()
    {
        let next = if guides.round.len() + 1 >= super::beside::ROUND { guides.round.remove(0) } else { texture(device, render, SURFACE_FORMAT)? };
        guides.round.extend(guides.kinds.replace(next));
    }
    if all.pass.is_none() {
        all.pass = Some(Pass::new(device, PROGRAM, WORDS as u32, READS, WRITES)?);
    }
    let picture_format = plain(DXGI_FORMAT(with.picture.format as i32));
    // (The engine's picture is one that programs write; if it ever is not, it stays as it is.)
    let in_place = CLEAN.on() && with.picture.written() && !with.picture.depth() && {
        let known = all.in_place.filter(|(of, _)| *of == picture_format);
        let (_, can) = *all.in_place.insert(known.unwrap_or_else(|| (picture_format, read_and_written(device, picture_format))));
        can
    };
    static SAID: AtomicBool = AtomicBool::new(false);
    if !SAID.swap(true, Relaxed) {
        tracing::info!(
            "Ray Reconstruction: beside the surfaces: water {}, the engine's masks {:?}, broken numbers taken out of the picture {in_place}",
            found.water.is_some(),
            with.masks.map(|m| m.and_then(|m| mask_format(m, render)).map(|f| f.0))
        );
    }
    if found.glass.is_some() && all.reflector.is_none() {
        all.reflector = Some(texture(device, render, glass::DEPTH)?);
    }
    let (Some(pass), Some((_, guides))) = (&mut all.pass, &all.guides) else { return Err("no guides".into()) };
    let seen = |t: &'_ Arc<Tex>, format: u32| t.view_format(format, false, 0).map(|f| DXGI_FORMAT(f as i32)).unwrap_or_else(|| plain(DXGI_FORMAT(t.format as i32)));
    let [colour, facing, head_on] = &found.surfaces;
    let own = |t: &'static str| format!("{t} cannot be read");
    let depth = found.depth.view_format(0, false, 0).ok_or_else(|| own("depth"))?;
    let far = found.mirrored.as_ref();
    let water = found.water.as_ref();
    let [reactive, see_through] = with.masks.map(|m| m.and_then(|m| Some((&m.resource, mask_format(m, render)?))).filter(|_| guides.mask.is_some()));
    let reads = [
        Some((&colour.resource, seen(colour, SURFACES[0]))),
        Some((&facing.resource, seen(facing, SURFACES[1]))),
        Some((&facing.resource, seen(facing, SURFACES[1]))),
        Some((&head_on.resource, seen(head_on, SURFACES[2]))),
        far.map(|f| (&f[0].resource, DXGI_FORMAT_R16G16_FLOAT)),
        far.map(|f| (&f[1].resource, DXGI_FORMAT_R32_UINT)),
        Some((&found.depth.resource, DXGI_FORMAT(depth as i32))),
        Some((&with.picture.resource, picture_format)).filter(|_| !in_place),
        reactive,
        see_through,
        Some((&with.vectors.resource, seen(with.vectors, 34))),
        water.map(|w| (&w[0].resource, DXGI_FORMAT_R8G8B8A8_UNORM)),
        water.map(|w| (&w[1].resource, seen(&w[1], if w[1].depth() { 0 } else { 41 }))),
        water.map(|w| (&w[2].resource, DXGI_FORMAT_R16G16_FLOAT)),
    ];
    let [a, b, c, d] = [0, 1, 2, 3].map(|i| (Some(&guides.surfaces[i]), FORMATS[i]));
    let writes = [
        a,
        b,
        c,
        d,
        (guides.mask.as_ref(), MASK_FORMAT),
        (guides.moved.as_ref(), MOVED_FORMAT),
        (Some(&with.picture.resource).filter(|_| in_place), picture_format),
        (guides.kinds.as_ref(), SURFACE_FORMAT),
    ];
    let flags = [
        (reactive.is_some(), REACTIVE),
        (see_through.is_some(), TRANSPARENCY),
        (in_place, IN_PLACE),
        (water.is_some(), WITH_WATER),
        (guides.kinds.is_some(), KINDS),
    ];
    let flags = flags.iter().map(|&(on, bit)| if on { bit } else { 0 }).sum();
    let before = with.before.as_ref().filter(|_| found.sure && guides.moved.is_some());
    let words = words(render, &found.view, far.is_some(), flags, with.scale, before);
    let turned = || guides.all().chain(Some(&with.picture.resource).filter(|_| in_place));
    turned().for_each(|g| turn(list, g, Is::Home, Is::Written));
    pass.run_some(device, list, &words, &reads, &writes, render.map(|s| s.div_ceil(8)));
    if let (Some(pane), Some(reflector)) = (&found.glass, &all.reflector) {
        // (They are read again where glass stands.)
        guides.surfaces.iter().for_each(|g| turn(list, g, Is::Written, Is::Written));
        turn(list, reflector, Is::Home, Is::Written);
        let depth = (&found.depth.resource, DXGI_FORMAT(depth as i32));
        match glass::record(device, list, pane, &found.view, depth, &guides.surfaces, reflector, render) {
            Ok(()) => has("glass"),
            Err(why) => _ = lacks::<()>("glass", &why),
        }
        turn(list, reflector, Is::Written, Is::Home);
    }
    turned().for_each(|g| turn(list, g, Is::Written, Is::Home));
    Ok(guides.clone())
}

#[cfg(test)]
#[path = "rr_tests.rs"]
mod tests;
