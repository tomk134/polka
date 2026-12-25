//! Generated pictures between the engine's frames: how many are wanted and by whom, what of a frame they are made of, and when each is shown.
//!
//! A generator needs three things of each frame: its depth and how its points moved, which the engine names when it has its picture made as large as
//! the screen and may write again before that is shown, so they are copied there ([`copied`]); its camera, read at the same place ([`camera`]); and
//! the picture itself, at the present (`screen_generated.rs`). The engine records the next frame while this one is still to be shown: what was
//! gathered waits until the list it belongs to goes to the card ([`ran`]), which the thread that shows frames does. From Darner's `dlssfg.rs`
//! (GPL-3.0-or-later). The one generator that is here yet is NVIDIA's ([`super::dlssg`]).
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering::*};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use darner_game::hooks::{Hooks, Viewports};
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::textures::Tex;
use crate::d3d::err;

/// The most there are to each of the engine's frames.
pub(super) const MOST: u32 = 3;

fn held<T>(lock: &'static Mutex<T>) -> MutexGuard<'static, T> {
    lock.lock().unwrap_or_else(|e| e.into_inner())
}

// ---- What is wanted -----------------------------------------------------------------------------------------------------------------------

/// Who makes the pictures.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(super) enum Generator {
    Dlss,
    /// The same library, and Streamline shows what it makes ([`super::streamline`]).
    Streamline,
    /// Another one the settings know and that is not here yet.
    Later(&'static str),
}

static ASKED: AtomicU32 = AtomicU32::new(0);
/// As the settings have it: 0 or 1 DLSS, 2 FSR, 3 XeSS.
static WHO: AtomicU32 = AtomicU32::new(0);
/// How many DLSS makes at the most on this card, or why none.
static OFFERED: OnceLock<Result<u32, String>> = OnceLock::new();

/// So many pictures to each of the engine's frames from its next present on (0: none).
pub fn ask(count: u32) {
    let count = count.min(MOST);
    if ASKED.swap(count, Relaxed) != count {
        afresh();
    }
}

pub fn ask_generator(who: Option<u32>) {
    let who = who.unwrap_or(0);
    if WHO.swap(who, Relaxed) != who {
        afresh();
    }
}

fn generator() -> Generator {
    match WHO.load(Relaxed) {
        2 => Generator::Later("FSR"),
        3 => Generator::Later("XeSS"),
        _ if super::streamline::generates() => Generator::Streamline,
        _ => Generator::Dlss,
    }
}

/// What the driver says of DLSS's.
pub(super) fn offered(most: Result<u32, String>) {
    match &most {
        Ok(most) => tracing::info!("frame generation: DLSS makes up to {most} pictures to a frame here"),
        Err(why) => tracing::info!("frame generation: none by DLSS here: {why}"),
    }
    let _ = OFFERED.set(most);
}

/// It failed: none are made for a while, and then it is tried again. (Card memory that is short for a moment is there again soon after. Only what the
/// library or the driver says it cannot do at all, [`offered`], is for good.)
struct Rest {
    why: String,
    /// None: until the player switches it or the window has another size.
    until: Option<Instant>,
    /// So many in a row.
    times: u32,
}

static REST: Mutex<Option<Rest>> = Mutex::new(None);
/// It rests now. (Every frame asks, on more than one thread.)
static RESTS: AtomicBool = AtomicBool::new(false);
/// One that comes so long after the last was over is the first again.
const FORGOTTEN: Duration = Duration::from_secs(60);

impl Rest {
    fn after(last: Option<Rest>, why: String, now: Instant) -> Rest {
        const TRIES: u32 = 10;
        let lately = last.filter(|l| l.until.is_none_or(|until| now.saturating_duration_since(until) < FORGOTTEN));
        let times = lately.map_or(1, |l| l.times + 1);
        let wait = Duration::from_secs(if times == 1 { 5 } else { 30 });
        Rest { why, until: (times <= TRIES).then(|| now + wait), times }
    }
}

/// See [`Rest`].
pub(super) fn give_up(why: String) {
    let mut rest = held(&REST);
    let now = Instant::now();
    let next = Rest::after(rest.take(), why, now);
    match next.until {
        Some(until) => tracing::warn!("frame generation: rests for {} s: {}", until.saturating_duration_since(now).as_secs(), next.why),
        None => tracing::warn!("frame generation: off until it is switched off and on again, after {} failures: {}", next.times, next.why),
    }
    *rest = Some(next);
    RESTS.store(true, Release);
}

/// The player switched something, or the window has another size: it is tried again at once.
pub(super) fn afresh() {
    *held(&REST) = None;
    RESTS.store(false, Release);
}

/// Why it rests, if it does.
fn rests() -> Option<String> {
    if !RESTS.load(Acquire) {
        return None;
    }
    let rest = held(&REST);
    match rest.as_ref() {
        Some(r) if r.until.is_none_or(|until| Instant::now() < until) => Some(r.why.clone()),
        _ => {
            RESTS.store(false, Release);
            None
        }
    }
}

/// None are made while a cutscene plays, if the player wants that.
static NOT_IN_CUTSCENES: AtomicBool = AtomicBool::new(false);

pub(crate) fn rest_in_cutscenes(on: bool) {
    NOT_IN_CUTSCENES.store(on, Relaxed);
}

/// What it does now, for the menu.
pub(crate) fn status() -> String {
    match (asked(), wanted()) {
        ((0, _), _) => "Frame generation is off".into(),
        (_, Ok(0)) => "Frame generation rests while a cutscene plays".into(),
        ((asked, _), Ok(made)) if made < asked => format!("Frame generation: {}x, the most this card does here", made + 1),
        (_, Ok(made)) => format!("Frame generation: {}x", made + 1),
        (_, Err(why)) => format!("No frame generation: {why}"),
    }
}

/// What the player asks for.
pub(super) fn asked() -> (u32, Generator) {
    (ASKED.load(Relaxed), generator())
}

/// How many are made to each frame, or why none.
pub(super) fn wanted() -> Result<u32, String> {
    if let Some(why) = rests() {
        return Err(why);
    }
    if ASKED.load(Relaxed) > 0 && NOT_IN_CUTSCENES.load(Relaxed) && crate::trainer::cutscene_plays() {
        return Ok(0);
    }
    let nobody = Err("DLSS does not make the engine's picture as large as the screen, and what is needed of a frame comes from there".to_owned());
    allowed(asked(), OFFERED.get().unwrap_or(&nobody))
}

fn allowed((count, who): (u32, Generator), offered: &Result<u32, String>) -> Result<u32, String> {
    match who {
        _ if count == 0 => Ok(0),
        Generator::Dlss => offered.clone().map(|most| count.min(most)),
        Generator::Streamline => Ok(count.min(super::streamline::most())),
        Generator::Later(name) => Err(format!("{name}'s is not in this program yet")),
    }
}

// ---- The camera ---------------------------------------------------------------------------------------------------------------------------

/// The engine's camera: its matrix (rows right, up, back and place), how near and far it sees, the angle from top to bottom in degrees, and width by
/// height.
#[derive(Clone, Copy, Debug)]
struct Camera {
    matrix: [[f32; 4]; 4],
    near: f32,
    far: f32,
    degrees: f32,
    aspect: f32,
}

static VIEWPORTS: OnceLock<(Viewports, usize)> = OnceLock::new();

/// Where the camera is found in this build, whose program is at `base`.
pub(super) fn camera_is(base: usize, hooks: &Hooks) {
    if let Some(viewports) = hooks.viewports {
        let _ = VIEWPORTS.set((viewports, base));
    }
}

/// The camera of the frame this thread of the engine's records: the one its upscaler's description is made of, picked as the engine picks it.
fn camera() -> Option<Camera> {
    let (v, base) = VIEWPORTS.get()?;
    let block = crate::engine::thread_block();
    if block == 0 {
        return None;
    }
    // SAFETY: a thread of the engine's with its block; globals of the program, and a record within their table.
    unsafe {
        let flags = ((block + v.thread_flags) as *const u32).read_unaligned();
        let index = ((base + v.index[usize::from(flags & v.thread_mask != 0)]) as *const i32).read_volatile();
        if !(0..16).contains(&index) {
            return None;
        }
        let record = base + v.table + index as usize * v.record;
        let matrix = ((record + v.camera) as *const [[f32; 4]; 4]).read_volatile();
        let [near, far, degrees, aspect] = ((record + v.perspective) as *const [f32; 4]).read_volatile();
        Some(Camera { matrix, near, far, degrees, aspect })
    }
}

pub(super) type M4 = [[f64; 4]; 4];

fn mul(a: &M4, b: &M4) -> M4 {
    std::array::from_fn(|i| std::array::from_fn(|j| (0..4).map(|k| a[i][k] * b[k][j]).sum()))
}

pub(super) fn single(m: &M4) -> [[f32; 4]; 4] {
    m.map(|row| row.map(|v| v as f32))
}

/// A camera as generators want it. Vectors are rows, and a matrix stands to their right.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct View {
    pub(super) to_world: M4,
    pub(super) from_world: M4,
    /// To where it is on the screen (without the picture's movement by parts of a pixel), and back.
    pub(super) to_clip: M4,
    pub(super) from_clip: M4,
    pub(super) near: f32,
    pub(super) far: f32,
    /// Radians.
    pub(super) fov: f32,
    pub(super) aspect: f32,
}

impl View {
    /// None: that is not the camera the upscaler's description (`planes`, `fov` in radians) was made of.
    fn of(camera: &Camera, planes: [f32; 2], fov: f32, inverted: bool) -> Option<View> {
        let [right, up, back, at] = camera.matrix.map(|row| [0, 1, 2].map(|i| f64::from(row[i])));
        let dot = |a: [f64; 3], b: [f64; 3]| a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
        let unit = |a| (dot(a, a) - 1.0).abs() < 0.02;
        let square = |a, b| dot(a, b).abs() < 0.02;
        let axes = unit(right) && unit(up) && unit(back) && square(right, up) && square(up, back) && square(back, right);
        if !axes || !at.iter().all(|v| v.is_finite()) {
            return None;
        }
        let ordered = |a: f32, b: f32| (f64::from(a.min(b)), f64::from(a.max(b)));
        let ((near, far), (least, most)) = (ordered(camera.near, camera.far), ordered(planes[0], planes[1]));
        let (angle, aspect) = (f64::from(camera.degrees).to_radians(), f64::from(camera.aspect));
        let sane = near > 0.0 && far > near && far.is_finite() && angle > 0.01 && angle < 3.1 && aspect > 0.1 && aspect < 10.0;
        let close = |a: f64, b: f64| (a - b).abs() <= 1e-3 * a.abs().max(b.abs());
        if !(sane && close(near, least) && close(far, most) && close(angle, f64::from(fov))) {
            return None;
        }
        let row = |a: [f64; 3], w| [a[0], a[1], a[2], w];
        let to_world = [row(right, 0.0), row(up, 0.0), row(back, 0.0), row(at, 1.0)];
        let column = |i: usize| [right[i], up[i], back[i], 0.0];
        let from_world = [column(0), column(1), column(2), [-dot(at, right), -dot(at, up), -dot(at, back), 1.0]];
        // It looks down its third axis the other way.
        let (sx, sy) = (1.0 / ((angle / 2.0).tan() * aspect), 1.0 / (angle / 2.0).tan());
        let (a, b) = if inverted { (near / (far - near), near * far / (far - near)) } else { (far / (near - far), near * far / (near - far)) };
        let to_clip = [[sx, 0.0, 0.0, 0.0], [0.0, sy, 0.0, 0.0], [0.0, 0.0, a, -1.0], [0.0, 0.0, b, 0.0]];
        let from_clip = [[1.0 / sx, 0.0, 0.0, 0.0], [0.0, 1.0 / sy, 0.0, 0.0], [0.0, 0.0, 0.0, 1.0 / b], [0.0, 0.0, -1.0, a / b]];
        Some(View { to_world, from_world, to_clip, from_clip, near: near as f32, far: far as f32, fov: angle as f32, aspect: aspect as f32 })
    }

    /// From this one's screen to `other`'s.
    pub(super) fn to(&self, other: &View) -> M4 {
        mul(&mul(&mul(&self.from_clip, &self.to_world), &other.from_world), &other.to_clip)
    }

    /// Right, up, forward, and where it is.
    pub(super) fn axes(&self) -> [[f32; 3]; 4] {
        let row = |i: usize, sign: f64| [0, 1, 2].map(|j| (self.to_world[i][j] * sign) as f32);
        [row(0, 1.0), row(1, 1.0), row(2, -1.0), row(3, 1.0)]
    }
}

// ---- What a frame gives --------------------------------------------------------------------------------------------------------------------

/// What the engine says to its upscaler of a frame.
#[derive(Clone, Copy)]
pub(super) struct Said {
    pub(super) render: [u32; 2],
    /// The part of the movements' texture that is used.
    pub(super) vectors_size: [u32; 2],
    pub(super) vectors_scale: [f32; 2],
    /// In pixels as drawn.
    pub(super) jitter: [f32; 2],
    pub(super) reset: bool,
    pub(super) planes: [f32; 2],
    /// Radians.
    pub(super) fov: f32,
    pub(super) inverted: bool,
    pub(super) vectors_jittered: bool,
}

/// Ours of a frame's depth and movements. Whoever names them in a list keeps them until it has run.
pub(super) struct Copies {
    pub(super) depth: ID3D12Resource,
    pub(super) vectors: ID3D12Resource,
    pub(super) of: [(u64, u32, i32); 2],
}

#[cfg(test)]
impl Copies {
    pub(super) fn for_tests(depth: ID3D12Resource, vectors: ID3D12Resource) -> Copies {
        Copies { depth, vectors, of: Default::default() }
    }
}

pub(super) struct Inputs {
    pub(super) copies: Arc<Copies>,
    pub(super) said: Said,
    pub(super) view: Option<View>,
    /// What the engine had taken of the mouse and the stick when its camera was read, for [`super::warp`].
    pub(super) consumed: super::warp::ConsumedInput,
}

static COPIES: Mutex<Option<Arc<Copies>>> = Mutex::new(None);
/// Those before the last, the oldest first: with [`super::beside`] the next ones are not made in what it still reads.
static ROUND: Mutex<Vec<Arc<Copies>>> = Mutex::new(Vec::new());
/// Copies nobody makes any more, which lists on their way may still use.
static LEFT: Mutex<Vec<(Instant, Arc<Copies>)>> = Mutex::new(Vec::new());

/// How a texture lies, for a list of ours. All rest [`Lie::Home`].
#[derive(Clone, Copy, PartialEq)]
pub(super) enum Lie {
    Home,
    CopiedInto,
    Read,
    Written,
}

impl Lie {
    fn api(self) -> (D3D12_BARRIER_SYNC, D3D12_BARRIER_ACCESS, D3D12_BARRIER_LAYOUT) {
        match self {
            Lie::Home => (D3D12_BARRIER_SYNC_ALL, D3D12_BARRIER_ACCESS_COMMON, D3D12_BARRIER_LAYOUT_COMMON),
            Lie::CopiedInto => (D3D12_BARRIER_SYNC_COPY, D3D12_BARRIER_ACCESS_COPY_DEST, D3D12_BARRIER_LAYOUT_COPY_DEST),
            Lie::Read => (D3D12_BARRIER_SYNC_COMPUTE_SHADING, D3D12_BARRIER_ACCESS_SHADER_RESOURCE, D3D12_BARRIER_LAYOUT_SHADER_RESOURCE),
            Lie::Written => (D3D12_BARRIER_SYNC_COMPUTE_SHADING, D3D12_BARRIER_ACCESS_UNORDERED_ACCESS, D3D12_BARRIER_LAYOUT_UNORDERED_ACCESS),
        }
    }
}

/// # Safety
/// An open list; the textures lie as `from` says and live until it has run.
pub(super) unsafe fn turn(list: &ID3D12GraphicsCommandList7, textures: &[&ID3D12Resource], from: Lie, to: Lie) {
    let ((sync, access, layout), (next, wants, then)) = (from.api(), to.api());
    let one = |texture: &&ID3D12Resource| D3D12_TEXTURE_BARRIER {
        SyncBefore: sync,
        SyncAfter: next,
        AccessBefore: access,
        AccessAfter: wants,
        LayoutBefore: layout,
        LayoutAfter: then,
        // SAFETY: a borrowed pointer the barrier never releases.
        pResource: unsafe { std::mem::transmute_copy(*texture) },
        Subresources: D3D12_BARRIER_SUBRESOURCE_RANGE { IndexOrFirstMipLevel: u32::MAX, ..Default::default() },
        Flags: D3D12_TEXTURE_BARRIER_FLAG_NONE,
    };
    let all: Vec<_> = textures.iter().map(one).collect();
    if all.is_empty() {
        return;
    }
    let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_TEXTURE, NumBarriers: all.len() as u32, Anonymous: D3D12_BARRIER_GROUP_0 { pTextureBarriers: all.as_ptr() } };
    // SAFETY: the caller's.
    unsafe { list.Barrier(&[group]) };
}

/// A texture of ours, at home.
pub(super) fn texture(device: &ID3D12Device, desc: &D3D12_RESOURCE_DESC1) -> Result<ID3D12Resource, String> {
    let device: ID3D12Device10 = device.cast().map_err(err("a device that knows layouts"))?;
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let mut made = None;
    // SAFETY: a plain creation; the descriptions live for the call.
    unsafe { device.CreateCommittedResource3(&heap, D3D12_HEAP_FLAG_NONE, desc, D3D12_BARRIER_LAYOUT_COMMON, None, None, None, &mut made) }
        .map_err(err("a texture of ours"))?;
    made.ok_or_else(|| "no texture".into())
}

/// What a picture of ours is like.
pub(super) fn plain([width, height]: [u32; 2], format: DXGI_FORMAT, flags: D3D12_RESOURCE_FLAGS) -> D3D12_RESOURCE_DESC1 {
    D3D12_RESOURCE_DESC1 {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: width.into(),
        Height: height,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Flags: flags,
        ..Default::default()
    }
}

fn copies(device: &ID3D12Device, depth: &ID3D12Resource, vectors: &ID3D12Resource) -> Result<Arc<Copies>, String> {
    // SAFETY: plain questions about live textures.
    let descs = [depth, vectors].map(|t| unsafe { t.GetDesc() });
    let of = descs.map(|d| (d.Width, d.Height, d.Format.0));
    let mut now = held(&COPIES);
    if super::beside::may() {
        let mut round = held(&ROUND);
        round.extend(now.take());
        if round.len() >= super::beside::ROUND {
            *now = Some(round.remove(0));
        }
    }
    if let Some(copies) = now.as_ref().filter(|c| c.of == of) {
        return Ok(copies.clone());
    }
    let like = |d: &D3D12_RESOURCE_DESC| D3D12_RESOURCE_DESC1 {
        DepthOrArraySize: d.DepthOrArraySize,
        MipLevels: d.MipLevels,
        ..plain([d.Width as u32, d.Height], d.Format, d.Flags & D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL)
    };
    let made = Arc::new(Copies { depth: texture(device, &like(&descs[0]))?, vectors: texture(device, &like(&descs[1]))?, of });
    tracing::info!("copies of a frame's depth and movement (width, height, format): {of:?}");
    held(&LEFT).extend(now.replace(made.clone()).map(|old| (Instant::now(), old)));
    Ok(made)
}

/// Copies the frame's depth and movements behind what is in `list`, which is open.
pub(super) fn copy(list: &ID3D12GraphicsCommandList7, depth: &Tex, vectors: &Tex) -> Result<Arc<Copies>, String> {
    let mut device: Option<ID3D12Device> = None;
    // SAFETY: a plain question.
    unsafe { depth.resource.GetDevice(&mut device) }.map_err(err("the card of a texture"))?;
    let copies = copies(&device.ok_or("a texture without a card")?, &depth.resource, &vectors.resource)?;
    let ours = [&copies.depth, &copies.vectors];
    // SAFETY: an open list; the engine's two textures are at home, where copies read them, and kept with it; ours are kept long enough ([`LEFT`]).
    unsafe {
        turn(list, &ours, Lie::Home, Lie::CopiedInto);
        list.CopyResource(&copies.depth, &depth.resource);
        list.CopyResource(&copies.vectors, &vectors.resource);
        turn(list, &ours, Lie::CopiedInto, Lie::Home);
    }
    Ok(copies)
}

/// The upscaler's work is in `list`, which is open: the frame's depth and movements are copied behind it. Nothing, if nobody wants them.
/// [`recorded`] has to follow.
pub(super) fn copied(list: &ID3D12GraphicsCommandList7, depth: &Tex, vectors: &Tex, said: Said) -> Option<Inputs> {
    if !matches!(wanted(), Ok(1..)) && !super::warp::wanted() {
        return None;
    }
    let copies = match copy(list, depth, vectors) {
        Ok(copies) => copies,
        Err(why) => {
            give_up(why);
            return None;
        }
    };
    let camera = camera();
    let view = camera.as_ref().and_then(|c| View::of(c, said.planes, said.fov, said.inverted));
    static SAID: AtomicBool = AtomicBool::new(false);
    if view.is_none() && !SAID.swap(true, Relaxed) {
        tracing::warn!("frame generation: a frame without: the camera is not the one of the upscaler: {camera:?}, planes {:?}, angle {}", said.planes, said.fov);
    }
    let consumed = super::warp::seen(view.filter(|_| !said.reset));
    Some(Inputs { copies, said, view, consumed })
}

/// What was gathered, on its way to a present.
struct Way {
    /// By the number of the list it was recorded in.
    pending: Vec<(u64, Inputs)>,
    /// Its list went to the card, and no present took it yet.
    ran: Option<Inputs>,
}

static WAY: Mutex<Way> = Mutex::new(Way { pending: Vec::new(), ran: None });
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
}

/// They were recorded in the list of this number.
pub(super) fn recorded(list: u64, inputs: Inputs) {
    held(&WAY).recorded(list, inputs);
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

/// What the frame that is shown now is made of; none: nothing was made as large as the screen for it (a menu, a film, a load).
pub(super) fn take() -> Option<Inputs> {
    held(&WAY).ran.take()
}

/// Copies left long ago go. (Once a frame.)
pub(super) fn sweep() {
    held(&LEFT).retain(|(since, _)| since.elapsed() < Duration::from_secs(5));
}

/// Nobody wants any more pictures.
pub(super) fn let_go() {
    let mut way = held(&WAY);
    way.pending.clear();
    way.ran = None;
    drop(way);
    copies_go();
}

/// Nobody wants the copies; who still does has them made anew.
pub(super) fn copies_go() {
    let last = held(&COPIES).take();
    let round = std::mem::take(&mut *held(&ROUND));
    held(&LEFT).extend(last.into_iter().chain(round).map(|old| (Instant::now(), old)));
}

// ---- When each is shown --------------------------------------------------------------------------------------------------------------------

/// One of a frame's pictures.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(super) enum One {
    Generated(usize),
    /// The engine's own.
    Real,
}

/// How long the card took lately from the end of one frame to the end of the next.
#[derive(Default)]
pub(super) struct Lately {
    took: [Duration; Lately::MOST],
    /// So many there have been.
    n: usize,
}

impl Lately {
    /// (An even number: a card that is fast and slow in turn has as many of the one as of the other.)
    const MOST: usize = 8;
    /// Nobody knows yet.
    const UNKNOWN: Duration = Duration::from_millis(33);
    /// Longer than this many times the one in the middle is a hitch.
    const HITCH: u32 = 5;

    pub(super) fn one(&mut self, took: Duration) {
        self.took[self.n % Self::MOST] = took;
        self.n += 1;
    }

    /// There were enough of them to say.
    pub(super) fn is_known(&self) -> bool {
        self.n >= Self::MOST / 2
    }

    /// How long a frame takes: the mean of the last eight without the shortest, the longest, and hitches. (Their middle one alone would be 17 or 55 ms
    /// where frames of 17 and of 55 take turns, and jump between them; the last one half and half with those before is always wrong there.)
    pub(super) fn usual(&self) -> Duration {
        let mut all = self.took;
        let all = &mut all[..self.n.min(Self::MOST)];
        all.sort_unstable();
        let all = if all.len() >= 4 { &all[1..all.len() - 1] } else { all };
        let Some(&middle) = all.get(all.len() / 2) else { return Self::UNKNOWN };
        let (sum, n) = all.iter().filter(|&&t| t <= middle * Self::HITCH).fold((Duration::ZERO, 0), |(sum, n), &t| (sum + t, n + 1));
        sum / n.max(1)
    }
}

/// How long the last frames waited for the ones before them to be shown.
#[derive(Default)]
struct Waits {
    last: [Duration; Lately::MOST],
    n: usize,
}

impl Waits {
    /// So little is no wait: room for a frame that comes a little late.
    const SLACK: Duration = Duration::from_millis(1);

    /// The next frame would wait for `wait`, and one takes `every`: by how much the pictures from here on are to come sooner. What every one of the
    /// last frames waited is of no use to anybody, and goes away bit by bit. What some waited makes up for those that came late (a card that is fast and
    /// slow in turn): it stays, unless it is more than `most` in the middle.
    fn pull(&mut self, wait: Duration, every: Duration, most: Duration) -> Duration {
        self.last[self.n % self.last.len()] = wait;
        self.n += 1;
        let n = self.n.min(self.last.len());
        let all = &mut self.last[..n];
        let least = if n >= 4 { all.iter().copied().min().unwrap_or_default() } else { Duration::ZERO };
        let mean = all.iter().sum::<Duration>() / n as u32;
        let pull = (least.saturating_sub(Self::SLACK)).min(every / 8).max(mean.saturating_sub(most).min(every / 2));
        // (With that, they would have waited less.)
        all.iter_mut().for_each(|w| *w = w.saturating_sub(pull));
        pull
    }
}

/// A frame that waits for its pictures' time.
struct Planned<T> {
    of: T,
    /// The card has made them when it has come to this.
    signal: u64,
    /// So many generated ones it has, and in so many steps the time of a frame is cut.
    each: u32,
    parts: u32,
    /// It waits for no time: there is no generation, or somebody is in a hurry.
    at_once: bool,
    /// The first one's time, once the card has made them, and the time from one to the next.
    due: Option<Instant>,
    step: Duration,
    /// The one that is next.
    next: u32,
}

/// What there is to do.
#[derive(PartialEq, Debug)]
pub(super) enum Next<T> {
    /// There is no frame.
    Nothing,
    /// The card has to come to this signal first.
    Made(u64),
    At(Instant),
    /// This one is shown now. `last`: it is the last of its frame.
    Show { of: T, one: One, last: bool },
}

/// When the pictures of the frames that wait are shown: at even steps through the time a frame takes on the card lately, from the moment the card has made
/// them on. A frame that is done early waits until those before it were shown, one that is late is shown at once and those behind it go on from there.
/// Nothing is left out because the engine was fast; what is more than a step late is, but never the engine's own.
pub(super) struct Pace<T> {
    waiting: VecDeque<Planned<T>>,
    lately: Lately,
    waits: Waits,
    /// When the card was through with the frame that was planned last, and when the last picture of that is due.
    made: Option<Instant>,
    due: Option<Instant>,
    /// When the last one was shown.
    shown: Option<Instant>,
    /// How long a frame may wait, in the middle, as a part of the time one takes.
    most: f64,
    left_out: u64,
}

impl<T> Default for Pace<T> {
    fn default() -> Pace<T> {
        Pace { waiting: VecDeque::new(), lately: Lately::default(), waits: Waits::default(), made: None, due: None, shown: None, most: 1.0 / 3.0, left_out: 0 }
    }
}

impl<T: Clone> Pace<T> {
    /// After this long there is no saying how long a frame took: nothing was shown between.
    const STOP: Duration = Duration::from_millis(1000);

    /// `most`: how long a frame may wait for those before it, as a part of the time one takes.
    pub(super) fn with(most: f64) -> Pace<T> {
        Pace { most, ..Default::default() }
    }

    /// Another frame: the card has made its `each` generated pictures, and its own, when it has come to `signal`. `parts`: how many pictures one usually
    /// has.
    pub(super) fn frame(&mut self, of: T, signal: u64, each: u32, parts: u32) {
        self.waiting.push_back(Planned { of, signal, each, parts: parts.max(each + 1), at_once: false, due: None, step: Duration::ZERO, next: 0 });
    }

    /// Another frame, that waits for nothing but its turn.
    pub(super) fn plain(&mut self, of: T, signal: u64) {
        self.waiting.push_back(Planned { of, signal, each: 0, parts: 1, at_once: true, due: None, step: Duration::ZERO, next: 0 });
    }

    /// So many frames are not shown to the end.
    pub(super) fn len(&self) -> usize {
        self.waiting.len()
    }

    /// Whether a frame that comes now has to wait before it stands in the line. While pictures have their times so many frames may stand there (`most`). One
    /// that has none waits until nothing is before it (`busy`: somebody has a picture in his hands), for frames that wait there are old when they are
    /// seen; but not for those that have their times (unless `strict`): these are one frame or two that the card may not even have made, and whoever gives
    /// it frames would stand still for as long, with nothing on its way to the card behind them. That was the hitch when a menu came or went.
    pub(super) fn is_full(&self, timed: bool, busy: bool, most: usize, strict: bool) -> bool {
        if timed || !strict && self.waiting.iter().any(|f| !f.at_once) { self.waiting.len() >= most } else { busy || !self.waiting.is_empty() }
    }

    /// The signal of the first frame the card may not have made yet, for whoever wants to know at once when it has.
    pub(super) fn unmade(&self) -> Option<u64> {
        self.waiting.iter().find(|f| f.due.is_none() && !f.at_once).map(|f| f.signal)
    }

    /// The card has come to `done`: the frames it has made have their times.
    pub(super) fn made(&mut self, done: u64, now: Instant) {
        while let Some(i) = self.waiting.iter().position(|f| f.due.is_none() && !f.at_once).filter(|&i| self.waiting[i].signal <= done) {
            self.plan(i, now);
        }
    }

    fn plan(&mut self, i: usize, now: Instant) {
        if let Some(took) = self.made.replace(now).map(|last| now.saturating_duration_since(last)).filter(|&t| t < Self::STOP) {
            self.lately.one(took);
        }
        let every = self.lately.usual();
        let f = &mut self.waiting[i];
        let step = every / f.parts;
        // (Not longer than a frame, whatever was before: those are late then, and left out where they are.)
        let next = self.due.map_or(now, |due| due + step);
        let pull = self.waits.pull(next.saturating_duration_since(now), every, every.mul_f64(self.most));
        f.step = step - pull / f.parts;
        let due = self.due.map_or(now, |due| due + f.step).clamp(now, now + every);
        f.due = Some(due);
        self.due = Some(due + f.step * f.each);
    }

    /// What there is to do now. A picture that is to be shown counts as shown.
    pub(super) fn next(&mut self, now: Instant) -> Next<T> {
        loop {
            let Some(f) = self.waiting.front_mut() else { return Next::Nothing };
            let at = match f.due {
                _ if f.at_once => now,
                Some(due) => due + f.step * f.next,
                None => return Next::Made(f.signal),
            };
            let generated = f.next < f.each;
            if generated && now > at + f.step {
                f.next += 1;
                self.left_out += 1;
                continue;
            }
            // (After a late one the next is not shown on its heels: they come a little faster until they are in step again.)
            let at = if f.at_once { at } else { self.shown.map_or(at, |shown| at.max(shown + f.step * 3 / 4)) };
            if at > now {
                return Next::At(at);
            }
            self.shown = Some(now);
            let (of, one) = (f.of.clone(), if generated { One::Generated(f.next as usize) } else { One::Real });
            f.next += 1;
            if !generated {
                if f.at_once {
                    // (What comes after a menu does not go on from what was before it.)
                    (self.made, self.due) = (None, None);
                }
                self.waiting.pop_front();
            }
            return Next::Show { of, one, last: !generated };
        }
    }

    /// Somebody waits for all to be shown: the frames' own pictures come at once, and nothing else does.
    pub(super) fn hurry(&mut self) {
        for f in &mut self.waiting {
            self.left_out += u64::from(f.each - f.next.min(f.each));
            (f.next, f.at_once) = (f.each, true);
        }
    }

    /// How many generated ones were left out since the last call.
    pub(super) fn left_out(&mut self) -> u64 {
        std::mem::take(&mut self.left_out)
    }
}

#[cfg(test)]
#[path = "generate_tests.rs"]
pub(super) mod tests;
