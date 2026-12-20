//! Experimental NVIDIA Reflex 2 Frame Warp (`nvngx_latewarp.dll`, NGX Feature ID 15).
//!
//! The look latch and pad polls publish coherent watermarks. At presentation,
//! estimate only the motion newer than the rendered view, with a radial angle
//! budget and an orbit inferred from recent camera positions. Keep UI unwarped.

use std::collections::VecDeque;
use std::ffi::c_void;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU8, AtomicU32, AtomicU64, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::Instant;

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use crate::dlssfg::View;
use crate::host::Host;

/// NVIDIA NGX Feature ID 15 (`NVSDK_NGX_Feature_Reserved15` = Reflex 2 Latewarp).
const NGX_FEATURE_LATEWARP: i32 = 15;

/// Selection mode (`settings.ini` `frame_warp`).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub enum Mode {
    /// Disabled (default): zero overhead.
    Off = 0,
    /// Enabled: NVIDIA Reflex 2 Frame Warp (`nvngx_latewarp.dll`, NGX Feature 15).
    On = 1,
}

impl Mode {
    pub fn from_u8(v: u8) -> Self {
        if v == 0 { Self::Off } else { Self::On }
    }

    pub fn parse(s: &str) -> Option<Self> {
        match s.trim().to_ascii_lowercase().as_str() {
            "0" | "off" | "false" | "no" | "disabled" => Some(Self::Off),
            "1" | "on" | "true" | "yes" | "enabled" | "default" | "auto" | "nvidia" | "reflex2" | "reflex 2"
            | "latewarp" | "ngx" => Some(Self::On),
            _ => None,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Self::Off => "Off",
            Self::On => "Reflex 2",
        }
    }
}

/// Active mode (`Off` by default unless `LARP_FRAME_WARP` overrides at launch).
static MODE: AtomicU8 = AtomicU8::new(Mode::Off as u8);
static ENV_INIT: OnceLock<()> = OnceLock::new();

/// Tunables (initialized once from `LARP_FRAME_WARP_*`, live-updatable).
/// On unless `LARP_FRAME_WARP_WITH_FG` says otherwise: a launcher that never receives the
/// variable would leave the warp unrecorded under frame generation, and the status at
/// "calibrating camera..." for good.
static WITH_FG: AtomicBool = AtomicBool::new(true);
/// Default 1.9 deg keeps `nvngx_latewarp.dll` on its clean single-pass gather kernel (<2.0 deg).
static MAX_DEG_BITS: AtomicU32 = AtomicU32::new(1.9f32.to_bits());
static INPUT_DELAY_MS_BITS: AtomicU32 = AtomicU32::new(0.0f32.to_bits());
/// How much of the inferred orbit the warp follows (`LARP_FRAME_WARP_ORBIT`, 0 to 1; 0 unless set).
/// At 1 the eye is moved around the pivot as it turns, which uncovers a strip beside every near
/// thing (the character first of all) that the runtime has no picture for: it leaves the old
/// pixels there behind a dotted fade. At 0 the warp only turns: no pixel depends on its depth,
/// nothing is uncovered inside the picture, and the character leans with the turn by at most
/// the warp's angle until the next frame of the title's.
static ORBIT_BITS: AtomicU32 = AtomicU32::new(0.0f32.to_bits());
/// How much of the up and down turn foretold from the stick the warp makes
/// (`LARP_FRAME_WARP_PITCH`, 0 to 1; 0 unless set; the mouse's is made whole). A stick pushed sideways is rarely level, and a
/// third-person camera that levels itself does not follow what is left of it: the warp then
/// pushes the picture up or down by a turn the title never makes, and a band at the top or the
/// bottom of the screen has no picture. The up and down turn of a newer view of the title's own
/// is not what this scales.
static PITCH_BITS: AtomicU32 = AtomicU32::new(0.0f32.to_bits());
/// Draw ahead (`LARP_FRAME_WARP_AHEAD`, 0 to 2; 0.7 unless set, 0 is off): the title draws each frame
/// with its camera already turned by this part of the turn foretold for the time until the
/// frame's warp, so the warp has less to make up and uncovers a narrower strip. It is the
/// title's shared camera that is turned, the one everything that draws reads; the camera's own
/// state, which the next frame's camera comes from, is not ([`draw_ahead`]).
static AHEAD_BITS: AtomicU32 = AtomicU32::new(0.7f32.to_bits());

/// Sets draw ahead from the settings (`frame_warp_ahead`): a part from 0 (off) to 2, or `None`
/// for the build's own 0.7. `LARP_FRAME_WARP_AHEAD` wins over the file: the settings give its
/// value here in the file's place.
pub fn set_ahead(part: Option<f32>) {
    let part = part.filter(|p| p.is_finite()).unwrap_or(0.7).clamp(0.0, 2.0);
    AHEAD_BITS.store(part.to_bits(), Ordering::Relaxed);
}

/// `frame_warp_pass` in settings.ini and F10 (`LARP_FRAME_WARP_PASS=own`): who makes the warp.
/// Off: NVIDIA's `nvngx_latewarp.dll`. On: this host's own pass (section 6), which only turns
/// the picture, needs no depth and reads its camera on the card's clock.
static OWN_PASS: AtomicBool = AtomicBool::new(false);
/// `LARP_FRAME_WARP_LATE=0`: our own pass keeps the camera its frame was handed over with.
static LATE: AtomicBool = AtomicBool::new(true);
/// How long a warp waits on the card from its recording to its running, smoothed (ns, 0 before
/// the first measure), and the part of it the late read turns the camera on by (ns).
static LATCH_WAIT_NS: AtomicU64 = AtomicU64::new(0);
static LATCH_LEAD_NS: AtomicU64 = AtomicU64::new(0);

/// `frame_warp_stick_start` in settings.ini and F10 (`LARP_FRAME_WARP_PUSH=0` turns it off): at
/// the start of a push of the stick, and of a push the other way, the warp turns the picture by
/// part of what the camera is known to turn at for the stick as it is held, before the title's
/// own camera has begun to. Without it the stick's turn is foretold from the camera's own turn
/// alone, which is none until the title answers: the warp then adds nothing where the wait is
/// felt most.
static PUSH: AtomicBool = AtomicBool::new(true);
/// The part of the camera's known turn for the stick that a push begins with.
const PUSH_PART: f64 = 0.5;
/// How long a push counts as begun in full (seconds), and over how long that then fades: after
/// it the camera's own turn foretells it, as before.
const PUSH_FULL_S: f64 = 0.12;
const PUSH_FADE_S: f64 = 0.18;
/// Frames whose turn was foretold from the start of a push, since the last telemetry line.
static PUSHED: AtomicU32 = AtomicU32::new(0);

pub fn set_stick_start(on: bool) {
    if PUSH.swap(on, Ordering::AcqRel) != on {
        tracing::info!(on, "frame warp: the start of a stick's push is foretold (frame_warp_stick_start)");
    }
}

pub fn set_own_pass(on: bool) {
    if OWN_PASS.swap(on, Ordering::AcqRel) != on {
        GENERATION.fetch_add(1, Ordering::AcqRel);
        tracing::info!(own = on, "frame warp: who makes the warp (frame_warp_pass)");
    }
}

#[inline]
fn own_pass() -> bool {
    OWN_PASS.load(Ordering::Relaxed)
}

/// `frame_warp_reach` in settings.ini and F10: the most the warp turns a frame (degrees, before
/// the camera's and the frame rate's shares). 1.9 unless set.
pub fn set_reach(degrees: Option<f32>) {
    let degrees = degrees.filter(|d| d.is_finite()).unwrap_or(1.9).clamp(0.5, 15.0);
    MAX_DEG_BITS.store(degrees.to_bits(), Ordering::Relaxed);
}

/// The most a frame is drawn ahead by, in warp limits (`LARP_FRAME_WARP_AHEAD_REACH`, 0 to 4;
/// 1 unless set). Up to 1 the warp can always take the whole of it back when the input stops
/// between the camera's turn and the warp, so the picture never runs past the input; above 1
/// it can run past by the rest for a frame.
static AHEAD_REACH_BITS: AtomicU32 = AtomicU32::new(1.0f32.to_bits());
/// How much of the inferred orbit a frame drawn ahead follows (`LARP_FRAME_WARP_AHEAD_ORBIT`,
/// 0 to 1; 1 unless set). Unlike the warp's, this is a drawn picture: nothing is uncovered.
static AHEAD_ORBIT_BITS: AtomicU32 = AtomicU32::new(1.0f32.to_bits());

/// Lock states:
/// - `BLOCK_LOCKED`: set by `mouselook` when `LookInputBlock` locks camera look (cutscenes/minigames).
/// - `MENU_LOCKED`: set by `gameinput` while F10 settings menu or startup pipeline hold is active.
static BLOCK_LOCKED: AtomicBool = AtomicBool::new(false);
static MENU_LOCKED: AtomicBool = AtomicBool::new(false);
static FIRST_PERSON: AtomicBool = AtomicBool::new(false);
static VEHICLE: AtomicBool = AtomicBool::new(false);
static TRACE: AtomicBool = AtomicBool::new(false);
static GENERATION: AtomicU64 = AtomicU64::new(1);

pub fn set_vehicle(on: bool) {
    VEHICLE.store(on, Ordering::Relaxed);
}

/// The kind of seat the player is in (0 on foot, else one more than the title's vehicle type,
/// 63 when it gives none): a car's camera and a bike's turn differently from the same mouse.
/// One of the things a camera is remembered by ([`CameraKey`]).
static VEHICLE_KIND: AtomicU8 = AtomicU8::new(0);

pub fn set_vehicle_kind(kind: u8) {
    VEHICLE_KIND.store(kind, Ordering::Relaxed);
}

#[inline]
fn look_locked() -> bool {
    BLOCK_LOCKED.load(Ordering::Acquire) || MENU_LOCKED.load(Ordering::Acquire)
}

/// Live telemetry counters (lock-free reads for expanded F9 overlay & F10 status).
static LAST_GPU_US: AtomicU32 = AtomicU32::new(0);
static LAST_AGE_MS_X10: AtomicU32 = AtomicU32::new(0);
static LAST_WARP_DEG_X100: AtomicU32 = AtomicU32::new(0);
/// `0` = idle/armed, `1` = NVIDIA Reflex 2 (NGX) active.
static ACTIVE_BACKEND: AtomicU8 = AtomicU8::new(0);
static TRUSTED_NOW: AtomicBool = AtomicBool::new(false);
static WARPED_FRAMES: AtomicU64 = AtomicU64::new(0);
static SKIPPED_FRAMES: AtomicU64 = AtomicU64::new(0);

/// Initializes optional tuning overrides from `LARP_FRAME_WARP*` environment variables once.
pub fn init_from_env() {
    ENV_INIT.get_or_init(|| {
        TRACE.store(std::env::var("LARP_FRAME_WARP_TRACE").as_deref() == Ok("1"), Ordering::Relaxed);
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_WITH_FG") {
            let on = matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true" | "yes");
            WITH_FG.store(on, Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_PASS") {
            OWN_PASS.store(matches!(v.trim().to_ascii_lowercase().as_str(), "own" | "1" | "on"), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_PUSH") {
            PUSH.store(!matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"), Ordering::Relaxed);
        }
        PROBE.store(std::env::var("LARP_FRAME_WARP_PROBE").as_deref() == Ok("1"), Ordering::Relaxed);
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_LATE") {
            LATE.store(!matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_MAX_DEG")
            && let Ok(deg) = v.trim().parse::<f32>()
            && deg.is_finite()
        {
            MAX_DEG_BITS.store(deg.clamp(0.5, 15.0).to_bits(), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_INPUT_DELAY_MS")
            && let Ok(ms) = v.trim().parse::<f32>()
            && ms.is_finite()
        {
            INPUT_DELAY_MS_BITS.store(ms.clamp(0.0, 50.0).to_bits(), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_ORBIT")
            && let Ok(part) = v.trim().parse::<f32>()
            && part.is_finite()
        {
            let part = part.clamp(0.0, 1.0);
            ORBIT_BITS.store(part.to_bits(), Ordering::Relaxed);
            tracing::info!(part, "frame warp: the part of the orbit the warp follows (LARP_FRAME_WARP_ORBIT)");
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_PITCH")
            && let Ok(part) = v.trim().parse::<f32>()
            && part.is_finite()
        {
            let part = part.clamp(0.0, 1.0);
            PITCH_BITS.store(part.to_bits(), Ordering::Relaxed);
            tracing::info!(part, "frame warp: the part of the stick's foretold up and down turn the warp makes (LARP_FRAME_WARP_PITCH)");
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_AHEAD")
            && let Ok(part) = v.trim().parse::<f32>()
            && part.is_finite()
        {
            AHEAD_BITS.store(part.clamp(0.0, 2.0).to_bits(), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_AHEAD_ORBIT")
            && let Ok(part) = v.trim().parse::<f32>()
            && part.is_finite()
        {
            AHEAD_ORBIT_BITS.store(part.clamp(0.0, 1.0).to_bits(), Ordering::Relaxed);
        }
        if let Ok(v) = std::env::var("LARP_FRAME_WARP_AHEAD_REACH")
            && let Ok(reach) = v.trim().parse::<f32>()
            && reach.is_finite()
        {
            AHEAD_REACH_BITS.store(reach.clamp(0.0, 4.0).to_bits(), Ordering::Relaxed);
        }
        tracing::info!(
            with_fg = WITH_FG.load(Ordering::Relaxed),
            orbit = f32::from_bits(ORBIT_BITS.load(Ordering::Relaxed)),
            pitch = f32::from_bits(PITCH_BITS.load(Ordering::Relaxed)),
            ahead = f32::from_bits(AHEAD_BITS.load(Ordering::Relaxed)),
            ahead_orbit = f32::from_bits(AHEAD_ORBIT_BITS.load(Ordering::Relaxed)),
            ahead_reach = f32::from_bits(AHEAD_REACH_BITS.load(Ordering::Relaxed)),
            "frame warp: settings in use"
        );
    });
}

/// Selected only by the manual frame_warp entry in settings.ini.
pub fn set_mode(mode: Mode) {
    init_from_env();
    let prev = MODE.swap(mode as u8, Ordering::AcqRel);
    if prev != mode as u8 {
        GENERATION.fetch_add(1, Ordering::AcqRel);
        tracing::info!(mode = mode.label(), "frame warp: mode changed");
        if mode == Mode::Off {
            ACTIVE_BACKEND.store(0, Ordering::Relaxed);
            TRUSTED_NOW.store(false, Ordering::Relaxed);
        }
    }
}

/// Current Frame Warp mode.
#[inline]
pub fn mode() -> Mode {
    init_from_env();
    Mode::from_u8(MODE.load(Ordering::Relaxed))
}

/// Fast-path check: true when Reflex 2 Frame Warp is enabled.
#[inline]
pub fn active() -> bool {
    MODE.load(Ordering::Relaxed) != Mode::Off as u8
}

/// Whether `dlssfg::dispatched` should capture depth + camera inputs for Frame Warp.
#[inline]
pub(crate) fn wants_inputs() -> bool {
    usable()
}

/// NVIDIA's runtime was asked for and could not be had (no `nvngx_latewarp.dll`, or not a card
/// of theirs). Frame Warp is on unless set off, so where it cannot warp it must cost nothing:
/// no inputs are taken for it and frame generation is left as without it. Our own pass
/// (`frame_warp_pass = own`) needs no runtime.
static NGX_FAILED: AtomicBool = AtomicBool::new(false);

#[inline]
fn usable() -> bool {
    active() && !(NGX_FAILED.load(Ordering::Relaxed) && !own_pass())
}

/// Whether Frame Warp should also warp the HUDless frame when DLSS FG / MFG is on.
#[inline]
pub(crate) fn with_fg_active() -> bool {
    usable() && WITH_FG.load(Ordering::Relaxed)
}

/// Snapshot of live Reflex 2 Frame Warp metrics for the expanded F9 overlay.
#[derive(Clone, Copy, Debug)]
pub(crate) struct OverlayStats {
    /// `0` = armed/idle, `1` = NVIDIA Reflex 2 (NGX).
    pub(crate) backend: u8,
    pub(crate) missing_dll: bool,
    pub(crate) trusted: bool,
    pub(crate) gpu_us: u64,
    pub(crate) age_ms: f32,
    pub(crate) warp_deg: f32,
    pub(crate) warped_frames: u64,
}

/// Lock-free live snapshot for the expanded overlay (`None` when Frame Warp is Off).
#[inline]
pub(crate) fn overlay_stats() -> Option<OverlayStats> {
    if !active() {
        return None;
    }
    let backend = ACTIVE_BACKEND.load(Ordering::Relaxed);
    let missing_dll = backend == 0 && !own_pass() && latewarp_dll_path().is_none();
    Some(OverlayStats {
        backend,
        missing_dll,
        trusted: TRUSTED_NOW.load(Ordering::Relaxed),
        gpu_us: u64::from(LAST_GPU_US.load(Ordering::Relaxed)),
        age_ms: LAST_AGE_MS_X10.load(Ordering::Relaxed) as f32 / 10.0,
        warp_deg: LAST_WARP_DEG_X100.load(Ordering::Relaxed) as f32 / 100.0,
        warped_frames: WARPED_FRAMES.load(Ordering::Relaxed),
    })
}

/// Live status string for the in-game F10 menu.
pub fn status() -> String {
    if !active() {
        return String::new();
    }
    if ACTIVE_BACKEND.load(Ordering::Relaxed) == 0 && !own_pass() && latewarp_dll_path().is_none() {
        return "nvngx_latewarp.dll not found (place in dlss/ or streamline/)".to_owned();
    }
    if !TRUSTED_NOW.load(Ordering::Relaxed) {
        return "NVIDIA Reflex 2 (calibrating camera...)".to_owned();
    }
    let gpu_us = LAST_GPU_US.load(Ordering::Relaxed);
    let age = LAST_AGE_MS_X10.load(Ordering::Relaxed) as f32 / 10.0;
    let deg = LAST_WARP_DEG_X100.load(Ordering::Relaxed) as f32 / 100.0;
    if own_pass() {
        let wait = LATCH_WAIT_NS.load(Ordering::Relaxed) as f32 * 1e-6;
        let late = LATCH_LEAD_NS.load(Ordering::Relaxed) as f32 * 1e-6;
        return format!(
            "Reflex 2 (own pass) | {gpu_us} us GPU | input age {age:.1} ms | waits {wait:.1} ms, late read {late:.1} ms | {deg:.2} deg"
        );
    }
    if gpu_us > 0 {
        format!("NVIDIA Reflex 2 (NGX) | {gpu_us} us GPU | input age {age:.1} ms | {deg:.2} deg")
    } else {
        "NVIDIA Reflex 2 (NGX)".to_owned()
    }
}

// ============================================================================
// 1. Live Raw Mouse + Controller Input Tracker & Online Camera Calibration
// ============================================================================

/// Fixed-point scale for integrated controller stick units (`sx * dt`, 1e-6 precision).
const STICK_SCALE: f64 = 1_000_000.0;

/// Monotonic cumulative shaped right-stick integral (`sx * dt`, `sy * dt` * `STICK_SCALE`).
static LIVE_STICK_X: AtomicI64 = AtomicI64::new(0);
static LIVE_STICK_Y: AtomicI64 = AtomicI64::new(0);

static EPOCH: OnceLock<Instant> = OnceLock::new();

#[inline]
fn now_ns() -> u64 {
    EPOCH.get_or_init(Instant::now).elapsed().as_nanos() as u64
}

/// Snapshot of consumed raw mouse + stick totals captured right beside a frame's
/// camera in `dlssfg::dispatched()`.
#[derive(Clone, Copy, Debug, Default)]
pub(crate) struct ConsumedInput {
    mouse_ts: u64,
    stick_ts: u64,
    scale: [f64; 2],
    generation: u64,
    first: bool,
    vehicle: bool,
    kind: u8,
    frame_ns: u64,
    pub(crate) mouse_x: i64,
    pub(crate) mouse_y: i64,
    pub(crate) stick_x: i64,
    pub(crate) stick_y: i64,
}

/// Snapshot both axes and both devices under one lock at viewport capture.
pub(crate) fn snapshot_consumed() -> ConsumedInput {
    if !active() {
        return ConsumedInput::default();
    }
    let tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    ConsumedInput {
        generation: GENERATION.load(Ordering::Acquire),
        first: FIRST_PERSON.load(Ordering::Relaxed),
        vehicle: VEHICLE.load(Ordering::Relaxed),
        kind: VEHICLE_KIND.load(Ordering::Relaxed),
        frame_ns: now_ns(),
        ..tracker.consumed
    }
}

/// Called from `larp-hle::mouselook`'s dedicated raw-input thread on every `WM_INPUT`
/// mouse motion event while the mouse is captured and look is unlocked.
#[inline]
pub fn record_mouse_counts(dx: i32, dy: i32) {
    if !active() || (dx == 0 && dy == 0) || look_locked() {
        return;
    }
    let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    let (x, y) = tracker.live_mouse;
    tracker.push_mouse(now_ns(), x + i64::from(dx), y + i64::from(dy));
}

pub fn mark_input_consumed(scale: [f32; 2]) {
    if active() {
        let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
        tracker.consumed.scale = scale.map(f64::from);
        tracker.consume_mouse(now_ns());
    }
}

/// As [`mark_input_consumed`] for a look this host does not make itself (a plug-in of the
/// title's turns the camera from the same mouse counts): the counts gathered so far are taken as
/// consumed, if any came since the last mark, and with no scale given, so that the scale is
/// learned from the camera's own turns.
pub fn mark_foreign_look() {
    if active() {
        let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
        if tracker.live_mouse != (tracker.consumed.mouse_x, tracker.consumed.mouse_y) {
            tracker.consumed.scale = [0.0; 2];
            tracker.consume_mouse(now_ns());
        }
    }
}

pub fn discard_mouse() {
    if active() {
        let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
        if tracker.live_mouse != (tracker.consumed.mouse_x, tracker.consumed.mouse_y) {
            tracker.consume_mouse(now_ns());
            GENERATION.fetch_add(1, Ordering::AcqRel);
        }
    }
}

/// Called from `larp-hle::mouselook` when `LookInputBlock` locks or unlocks camera look.
#[inline]
pub fn set_look_locked(locked: bool) {
    if BLOCK_LOCKED.swap(locked, Ordering::AcqRel) != locked {
        GENERATION.fetch_add(1, Ordering::AcqRel);
    }
}

/// Called from `larp-hle::modules::gameinput` while F10 settings menu or startup hold is active.
#[inline]
pub fn set_menu_locked(locked: bool) {
    if MENU_LOCKED.swap(locked, Ordering::AcqRel) != locked {
        GENERATION.fetch_add(1, Ordering::AcqRel);
    }
}

/// Called from `larp-hle::firstperson` when switching between 1st-person and 3rd-person.
#[inline]
pub fn set_first_person(on: bool) {
    FIRST_PERSON.store(on, Ordering::Relaxed);
}

/// Called from `larp-hle::modules::gameinput` whenever a real controller state
/// is polled (`rx`, `ry` in `-1.0..=1.0`, up positive).
pub fn record_stick(rx: f32, ry: f32) {
    if !active() || look_locked() {
        return;
    }
    let ts = now_ns();
    let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    let (sx, sy) = tracker.integrate_stick(ts, rx, ry);
    tracker.consumed.stick_x = sx;
    tracker.consumed.stick_y = sy;
    tracker.consumed.stick_ts = ts;
}

/// Radial deadzone + gentle quadratic curve for analog stick input.
fn stick_curve(rx: f32, ry: f32) -> (f64, f64) {
    const DEADZONE: f64 = 0.12;
    let x = f64::from(rx);
    let y = f64::from(ry);
    let mag = (x * x + y * y).sqrt();
    if mag <= DEADZONE || !mag.is_finite() {
        return (0.0, 0.0);
    }
    let norm = ((mag - DEADZONE) / (1.0 - DEADZONE)).min(1.0);
    let shaped = norm * (0.45 + 0.55 * norm);
    let scale = shaped / mag;
    (x * scale, y * scale)
}

/// Median-window online axis calibrator with trust gate (ported from
/// `chasmlol/reflex2-framewarp-reshade`).
const CAL_WINDOW: usize = 15;
const CAL_MIN_SAMPLES: usize = 8;
const TRUST_MOST: i32 = 24;
const TRUST_ON: i32 = 10;
const TRUST_CUT: i32 = 3;
/// The trust at which a scale is written to the camera memory.
const TRUST_SETTLED: i32 = 20;

#[derive(Clone, Debug)]
pub(crate) struct AxisCalibrator {
    /// Learned radians per input unit (signed: automatically captures axis sign & Y-invert).
    per_unit: f64,
    known: bool,
    window: [f64; CAL_WINDOW],
    count: usize,
    next: usize,
    trust: i32,
    /// The weight its scale is used at (0 to 1): what the trust gives, eased, so that trust won
    /// and lost a frame at a time does not shake what is foretold.
    eased: f64,
    min_delta: f64,
    max_delta: f64,
    min_abs_per_unit: f64,
}

impl AxisCalibrator {
    fn new(min_delta: f64, max_delta: f64, min_abs_per_unit: f64) -> Self {
        Self {
            per_unit: 0.0,
            known: false,
            window: [0.0; CAL_WINDOW],
            count: 0,
            next: 0,
            trust: 0,
            eased: 0.0,
            min_delta,
            max_delta,
            min_abs_per_unit,
        }
    }

    #[inline]
    #[cfg(test)]
    pub(crate) fn is_trusted(&self) -> bool {
        self.known && self.trust >= TRUST_ON
    }

    #[inline]
    #[cfg(test)]
    pub(crate) fn per_unit(&self) -> f64 {
        if self.is_trusted() { self.per_unit } else { 0.0 }
    }

    fn reset(&mut self) {
        *self = Self::new(self.min_delta, self.max_delta, self.min_abs_per_unit);
    }

    fn observe_mouse(&mut self, delta: f64, angle: f64, scale: f64, old: f64) {
        if (delta != 0.0 || self.known) && scale.is_finite() && scale.abs() >= self.min_abs_per_unit
            && (!self.known || (scale - old).abs() > 0.04 * old.abs())
        {
            self.reset();
            self.per_unit = scale;
            self.known = true;
            self.trust = 5;
        }
        self.measure(delta, angle);
    }

    fn weighted_scale(&self) -> f64 {
        if !self.known { return 0.0; }
        self.per_unit * self.eased
    }

    /// Takes a scale this camera was seen to have before ([`CameraMemory`]): known and trusted
    /// at once. It is still judged against every turn, so one that no longer holds (the
    /// sensitivity was changed) loses its trust in a few frames and is learned again.
    fn recall(&mut self, per_unit: f64) {
        self.reset();
        self.per_unit = per_unit;
        self.known = true;
        self.trust = TRUST_ON + 2;
        self.eased = 1.0;
    }

    /// Its scale, once enough turns have agreed with it to be worth remembering.
    fn settled(&self) -> Option<f64> {
        (self.known && self.trust >= TRUST_SETTLED && self.per_unit.is_finite()).then_some(self.per_unit)
    }

    /// Updates calibration from one observed frame transition (`delta` input units
    /// produced `angle` radians of camera rotation).
    pub(crate) fn measure(&mut self, delta: f64, angle: f64) {
        self.judge(delta, angle);
        let weight = (self.trust as f64 / TRUST_ON as f64).clamp(0.0, 1.0);
        let weight = weight * weight * (3.0 - 2.0 * weight);
        self.eased += (weight - self.eased) * if weight < self.eased { 0.5 } else { 0.35 };
    }

    fn judge(&mut self, delta: f64, angle: f64) {
        if delta.abs() < 1e-9 {
            // Camera turned on its own (cutscene, auto-center, vehicle, smoothing tail).
            if angle.abs() > 0.01 {
                self.trust = (self.trust - TRUST_CUT).max(0);
            }
            return;
        }
        if self.known {
            let told = self.per_unit * delta;
            let off = (angle - told).abs();
            // Tolerance: up to 1.5 units + 20% of predicted turn (allows minor frame jitter
            // while rejecting wrong sensitivity, ADS zoom changes, or heavy 3P lag).
            let tol = (1.5 * self.per_unit.abs()).min(0.0025) + 0.20 * told.abs();
            if off <= tol {
                self.trust = (self.trust + 1).min(TRUST_MOST);
            } else {
                self.trust = (self.trust - TRUST_CUT).max(0);
            }
        }
        if delta.abs() < self.min_delta || delta.abs() > self.max_delta {
            return;
        }
        self.window[self.next] = angle / delta;
        self.next = (self.next + 1) % CAL_WINDOW;
        self.count = (self.count + 1).min(CAL_WINDOW);
        if self.count < CAL_MIN_SAMPLES {
            return;
        }
        let mut sorted = [0.0f64; CAL_WINDOW];
        sorted[..self.count].copy_from_slice(&self.window[..self.count]);
        sorted[..self.count].sort_by(f64::total_cmp);
        let middle = sorted[self.count / 2];
        let agree = sorted[..self.count]
            .iter()
            .filter(|&&v| (v - middle).abs() <= 0.15 * middle.abs())
            .count();
        if middle.abs() >= self.min_abs_per_unit && agree * 10 >= self.count * 6 {
            // A smoothed camera can lag input by several frames. Do not let
            // that transient reverse a known mouse axis or amplify it wildly.
            if self.known && self.min_delta >= 1.0 && !(0.15..=3.0).contains(&(middle / self.per_unit)) {
                return;
            }
            self.per_unit = middle;
            self.known = true;
        }
    }
}

#[derive(Clone, Copy, Debug)]
struct MouseSample {
    ts_ns: u64,
    x: i64,
    y: i64,
}

struct PoseTracker {
    consumed: ConsumedInput,
    live_mouse: (i64, i64),
    correction: [f64; 2],
    orbit: Orbit,
    latest: Option<(View, ConsumedInput)>,
    budget: f64,
    mouse_history: VecDeque<MouseSample>,
    stick_last_ts_ns: u64,
    stick_rx: f32,
    stick_ry: f32,
    /// Online calibrators for raw mouse counts (yaw from dx, pitch from dy).
    mouse_yaw: AxisCalibrator,
    mouse_pitch: AxisCalibrator,
    /// The title's own camera's turn a second (radians, right and up), smoothed the more the
    /// slower it turns, and when it was last measured. The stick's turn is foretold from it: the
    /// title eases and speeds up its stick camera in ways no fixed scale of the stick follows.
    cam_rate: [f64; 2],
    cam_rate_ns: u64,
    /// The time between frames, smoothed (seconds, 0 before the first).
    frame_s: f64,
    /// The stick's shaped deflection over the last frame, its mean (right and up).
    stick_mean: [f64; 2],
    /// The camera's turn a second for a stick held full over (right and up; signed, as the
    /// title turns for it), learned while the stick is held steady. 0: not known yet.
    stick_gain: [f64; 2],
    /// Readings in a row that had the camera turn against a known `stick_gain`.
    gain_against: [u8; 2],
    /// Whether the camera was last seen to answer the stick: not after a reset, nor once the
    /// stick was held and the camera stood still (a wheel, a menu, a view that is not its).
    stick_answers: bool,
    /// Each axis' push: which way (0 at rest), since when, and the most the camera has turned
    /// a second during it.
    push_sign: [i8; 2],
    push_ns: [u64; 2],
    push_peak: [f64; 2],
    /// Previous real rendered camera & its consumed input snapshot.
    prev_view: Option<View>,
    prev_consumed: Option<ConsumedInput>,
    /// The cameras handed to the title's renderer turned ahead, the newest last.
    ahead: VecDeque<Ahead>,
    /// Seconds from a camera's hand-over to the warp of its frame, smoothed.
    ahead_lead: f64,
    /// The most the warp may turn a frame now (radians), as [`PoseTracker::predict`] last had it:
    /// what a frame is drawn ahead by is held to a multiple of it (`AHEAD_REACH_BITS`).
    limit: f64,
    /// The last turn drawn ahead: each one eases from it, so that a rough reading of the
    /// input's speed does not shake the picture. With it, when it was made and the title's own
    /// forward axis then.
    ahead_turn: [f64; 2],
    ahead_last: Option<(u64, [f64; 3])>,
    /// With draw ahead on: how far the picture shown leads the title's own camera (what the
    /// frame was drawn ahead by plus the warp's turn), which is what is kept even; and the time
    /// from a frame's input to its warp, smoothed (seconds, 0 before the first).
    lead: [f64; 2],
    span: f64,
    /// Frames whose camera was found among `ahead`, found by its turn alone, and not found,
    /// since the last trace line; and how far the nearest was at the last miss (its back axis,
    /// its position in metres).
    ahead_found: [u32; 3],
    ahead_nearest: [f64; 2],
    /// The cameras seen so far and the mouse's scale in each, and the one in use now.
    memory: CameraMemory,
    cam_key: Option<CameraKey>,
}

/// What a camera is remembered by: first or third person, the kind of seat (on foot, a car, a
/// bike, a boat...) and how far it is zoomed. The mouse turns each of them by its own amount.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, PartialOrd, Ord)]
struct CameraKey {
    first: bool,
    kind: u8,
    /// The field of view in steps of [`CAMERA_FOV_STEP`] radians.
    fov: u8,
}

const CAMERA_FOV_STEP: f32 = 0.06;
/// A field of view stays with its step until it is this far from the step's middle, so that one
/// that sits between two steps (a vehicle's widens with its speed) does not flip between them.
const CAMERA_FOV_HOLD: f32 = 0.045;
/// A remembered scale is written again when the camera's settles this far from it (a part of it).
const CAMERA_CHANGED: f64 = 0.02;
const CAMERA_SAVE_EVERY_NS: u64 = 5_000_000_000;
const CAMERA_FILE: &str = "frame-warp-cameras.txt";

impl CameraKey {
    fn of(c: ConsumedInput, fov: f32, last: Option<CameraKey>) -> Self {
        let step = |fov: f32| (fov / CAMERA_FOV_STEP).round().clamp(0.0, 255.0) as u8;
        let fov = match last {
            Some(k) if k.first == c.first && k.kind == c.kind
                && (fov - f32::from(k.fov) * CAMERA_FOV_STEP).abs() < CAMERA_FOV_HOLD => k.fov,
            _ => step(fov),
        };
        Self { first: c.first, kind: c.kind, fov }
    }
}

/// The mouse's scale (radians a count, right and up; 0 where not learned yet) in every camera
/// seen, kept in `frame-warp-cameras.txt` in the data folder (`LARP_DATA_DIR`) from one run to
/// the next. Without it each change of camera (into a car, onto a bike, into first person,
/// aiming) starts the calibration over; with it a camera met before is known at once.
#[derive(Default)]
struct CameraMemory {
    loaded: bool,
    cameras: std::collections::BTreeMap<CameraKey, [f64; 2]>,
    dirty: bool,
    saved_ns: u64,
}

impl CameraMemory {
    fn file() -> Option<&'static PathBuf> {
        static FILE: OnceLock<Option<PathBuf>> = OnceLock::new();
        FILE.get_or_init(|| {
            let dir = std::env::var_os("LARP_DATA_DIR").map(PathBuf::from);
            if dir.is_none() {
                tracing::warn!("frame warp: no data folder (LARP_DATA_DIR): the cameras learned are not kept after this run");
                println!("frame warp     no data folder (LARP_DATA_DIR): the cameras learned are not kept after this run");
            }
            dir.map(|d| d.join(CAMERA_FILE))
        })
        .as_ref()
    }

    fn load(&mut self) {
        if std::mem::replace(&mut self.loaded, true) {
            return;
        }
        let Some(file) = Self::file() else { return };
        let text = match std::fs::read_to_string(file) {
            Ok(text) => text,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => return,
            Err(e) => {
                tracing::warn!("frame warp: the camera memory {} was not read ({e}); starting without it", file.display());
                println!("frame warp     the camera memory {} was not read ({e}); starting without it", file.display());
                return;
            }
        };
        for line in text.lines() {
            let line = line.trim();
            if line.is_empty() || line.starts_with('#') {
                continue;
            }
            match Self::parse(line) {
                Some((key, scale)) => {
                    self.cameras.insert(key, scale);
                }
                None => tracing::warn!("frame warp: camera memory line not understood, left out: {line:?}"),
            }
        }
        tracing::info!(cameras = self.cameras.len(), file = %file.display(), "frame warp: camera memory read");
    }

    fn parse(line: &str) -> Option<(CameraKey, [f64; 2])> {
        let mut first = None;
        let mut kind = None;
        let mut fov = None;
        let mut scale = [0.0f64; 2];
        for part in line.split_whitespace() {
            let (name, value) = part.split_once('=')?;
            match name {
                "first" => first = Some(value.parse::<u8>().ok()? != 0),
                "seat" => kind = Some(value.parse::<u8>().ok()?),
                "fov" => fov = Some(value.parse::<u8>().ok()?),
                "yaw" => scale[0] = value.parse::<f64>().ok().filter(|v| v.is_finite())?,
                "pitch" => scale[1] = value.parse::<f64>().ok().filter(|v| v.is_finite())?,
                _ => return None,
            }
        }
        Some((CameraKey { first: first?, kind: kind?, fov: fov? }, scale))
    }

    /// Writes the memory, off this thread (the warp's), when it has changed and the last
    /// writing was a while ago.
    fn save(&mut self, now: u64) {
        if !self.dirty || now.saturating_sub(self.saved_ns) < CAMERA_SAVE_EVERY_NS {
            return;
        }
        self.dirty = false;
        self.saved_ns = now;
        let Some(file) = Self::file() else { return };
        let mut text = String::from(
            "# Frame Warp: the mouse's scale (radians a count) in each camera seen. Written by the game; delete to learn again.\n",
        );
        for (k, s) in &self.cameras {
            text.push_str(&format!("first={} seat={} fov={} yaw={:e} pitch={:e}\n", u8::from(k.first), k.kind, k.fov, s[0], s[1]));
        }
        let spawned = std::thread::Builder::new().name("frame warp: camera memory".to_owned()).spawn(move || {
            let tmp = file.with_extension("txt.tmp");
            if let Err(e) = std::fs::write(&tmp, text).and_then(|()| std::fs::rename(&tmp, file)) {
                tracing::warn!("frame warp: the camera memory {} was not written ({e})", file.display());
                println!("frame warp     the camera memory {} was not written ({e})", file.display());
            }
        });
        if let Err(e) = spawned {
            tracing::warn!("frame warp: the camera memory was not written: no thread for it ({e})");
            println!("frame warp     the camera memory was not written: no thread for it ({e})");
        }
    }
}

/// A camera drawn ahead: what the title's renderer was given, and what the title's own was.
#[derive(Clone, Copy)]
struct Ahead {
    ts_ns: u64,
    /// As drawn: the back axis and the position in the world, by which the frame's view is found.
    back: [f32; 3],
    at: [f64; 3],
    /// The title's own camera: its axes right, up and back, and how far the drawn one's
    /// position is from its.
    own: [[f64; 3]; 3],
    shift: [f64; 3],
    /// The turn it was drawn ahead by (radians, right and up).
    turn: [f64; 2],
}

impl PoseTracker {
    fn new() -> Self {
        Self {
            consumed: ConsumedInput::default(),
            live_mouse: (0, 0),
            correction: [0.0; 2],
            orbit: Orbit::default(),
            latest: None,
            budget: 0.7,
            mouse_history: VecDeque::with_capacity(512),
            stick_last_ts_ns: 0,
            stick_rx: 0.0,
            stick_ry: 0.0,
            mouse_yaw: AxisCalibrator::new(6.0, 4000.0, 2e-5),
            mouse_pitch: AxisCalibrator::new(6.0, 4000.0, 2e-5),
            cam_rate: [0.0; 2],
            cam_rate_ns: 0,
            frame_s: 0.0,
            stick_mean: [0.0; 2],
            stick_gain: [0.0; 2],
            gain_against: [0; 2],
            stick_answers: false,
            push_sign: [0; 2],
            push_ns: [0; 2],
            push_peak: [0.0; 2],
            prev_view: None,
            prev_consumed: None,
            ahead: VecDeque::with_capacity(AHEAD_KEPT),
            ahead_lead: 0.03,
            limit: 0.0,
            ahead_turn: [0.0; 2],
            ahead_last: None,
            lead: [0.0; 2],
            span: 0.0,
            ahead_found: [0; 3],
            ahead_nearest: [0.0; 2],
            memory: CameraMemory::default(),
            cam_key: None,
        }
    }

    /// The camera `key` begins (after a reset, or on a change of it): a mouse axis the host
    /// gives no scale for takes the one remembered for this camera, if there is one.
    fn recall_camera(&mut self, key: CameraKey, host_scale: [f64; 2]) {
        self.memory.load();
        if self.cam_key != Some(key) {
            self.stick_gain = [0.0; 2];
            self.gain_against = [0; 2];
        }
        self.stick_answers = false;
        self.push_sign = [0; 2];
        self.push_ns = [0; 2];
        self.push_peak = [0.0; 2];
        self.cam_key = Some(key);
        let Some(&scale) = self.memory.cameras.get(&key) else { return };
        let mut taken = [false; 2];
        for (i, a) in [&mut self.mouse_yaw, &mut self.mouse_pitch].into_iter().enumerate() {
            if host_scale[i] == 0.0 && scale[i].abs() >= a.min_abs_per_unit {
                a.recall(scale[i]);
                taken[i] = true;
            }
        }
        if taken != [false; 2] {
            tracing::debug!(?key, yaw = scale[0], pitch = scale[1], ?taken, "frame warp: camera remembered");
        }
    }

    /// Keeps what the mouse's axes have settled on for the camera in use, and writes the memory
    /// now and then.
    fn remember_camera(&mut self, now: u64) {
        let Some(key) = self.cam_key else { return };
        let settled = [self.mouse_yaw.settled(), self.mouse_pitch.settled()];
        if settled != [None; 2] {
            let kept = self.memory.cameras.entry(key).or_insert([0.0; 2]);
            let mut changed = false;
            for i in 0..2 {
                if let Some(now_scale) = settled[i]
                    && (kept[i] == 0.0 || (now_scale - kept[i]).abs() > CAMERA_CHANGED * kept[i].abs())
                {
                    kept[i] = now_scale;
                    changed = true;
                }
            }
            if changed {
                let kept = *kept;
                self.memory.dirty = true;
                tracing::info!(?key, yaw = kept[0], pitch = kept[1], cameras = self.memory.cameras.len(),
                    "frame warp: camera learned");
            }
        }
        self.memory.save(now);
    }

    /// The turn a second (radians, right and up) the title's camera is making from the mouse
    /// or the stick as they are now. Zero while nothing is known of it.
    fn turn_rate(&self, now: u64) -> [f64; 2] {
        match self.mouse_rate(now) {
            Some(rate) => {
                let part = slow_fade(rate[0].hypot(rate[1]));
                rate.map(|r| r * part)
            }
            None => self.stick_rate(now),
        }
    }

    /// The mouse's turn a second by its last reports: over as many of them as make sixteen
    /// counts, back to 150 ms, so that a slow pan (a count every few milliseconds) reads as
    /// evenly as a fast one. `None` once its reports have stopped.
    fn mouse_rate(&self, now: u64) -> Option<[f64; 2]> {
        let last = self.mouse_history.back()?;
        let gap = now.saturating_sub(last.ts_ns);
        if gap >= 80_000_000 {
            return None;
        }
        let mut first = last;
        let mut reports = 0u64;
        for s in self.mouse_history.iter().rev().skip(1) {
            let span = last.ts_ns.saturating_sub(s.ts_ns);
            if span > 150_000_000 {
                break;
            }
            first = s;
            reports += 1;
            let travel = ((last.x - s.x) as f64).hypot((last.y - s.y) as f64);
            if travel >= 16.0 && span >= 8_000_000 {
                break;
            }
        }
        let span = last.ts_ns.saturating_sub(first.ts_ns);
        if reports == 0 || span < 8_000_000 {
            return None;
        }
        // Stopped: nothing for three of the times between its reports.
        if gap > (3 * span / reports).max(12_000_000) {
            return None;
        }
        let counts = [(last.x - first.x) as f64, (last.y - first.y) as f64];
        if counts == [0.0; 2] {
            return None;
        }
        let seconds = span.max(now.saturating_sub(first.ts_ns).saturating_sub(2_000_000)) as f64 * 1e-9;
        Some([self.mouse_yaw.weighted_scale() * counts[0] / seconds,
              self.mouse_pitch.weighted_scale() * counts[1] / seconds])
    }

    /// The stick's turn a second: the title's own camera's, as it was last seen to turn, by how
    /// the stick is held now against how it was held over that frame (an axis let go or pushed
    /// the other way foretells nothing; one pushed further, a little more).
    fn stick_rate(&self, now: u64) -> [f64; 2] {
        if self.stick_last_ts_ns == 0 || now.saturating_sub(self.stick_last_ts_ns) >= 50_000_000
            || self.cam_rate_ns == 0 || now.saturating_sub(self.cam_rate_ns) >= 150_000_000
        {
            return [0.0; 2];
        }
        let (sx, sy) = stick_curve(self.stick_rx, self.stick_ry);
        let held = |now: f64, mean: f64| {
            if mean.abs() < 0.02 || now * mean <= 0.0 { 0.0 } else { (now / mean).min(1.25) }
        };
        let pitch = f32::from_bits(PITCH_BITS.load(Ordering::Relaxed)) as f64;
        let rate = [self.cam_rate[0] * held(sx, self.stick_mean[0]),
                    self.cam_rate[1] * held(sy, self.stick_mean[1]) * pitch];
        let part = slow_fade(rate[0].hypot(rate[1]));
        rate.map(|r| r * part)
    }

    /// The stick as it is held now (right and up, curved as the title curves it); none once its
    /// reports have stopped.
    fn stick_live(&self, now: u64) -> [f64; 2] {
        if self.stick_last_ts_ns == 0 || now.saturating_sub(self.stick_last_ts_ns) >= 50_000_000 {
            return [0.0; 2];
        }
        let (x, y) = stick_curve(self.stick_rx, self.stick_ry);
        [x, y]
    }

    /// The stick's turn a second for the warp: [`Self::stick_rate`], and where a push has just
    /// begun (or turned round) at least part of what the camera is known to turn at for the
    /// stick as it is held now (`PUSH`).
    fn push_rate(&self, now: u64) -> [f64; 2] {
        let mut rate = self.stick_rate(now);
        if !PUSH.load(Ordering::Relaxed) || !self.stick_answers {
            return rate;
        }
        let live = self.stick_live(now);
        let pitch = f32::from_bits(PITCH_BITS.load(Ordering::Relaxed)) as f64;
        let mut pushed = false;
        for i in 0..2 {
            if self.push_ns[i] == 0 || self.stick_gain[i] == 0.0 {
                continue;
            }
            let since = now.saturating_sub(self.push_ns[i]) as f64 * 1e-9;
            let part = PUSH_PART * (1.0 - ((since - PUSH_FULL_S) / PUSH_FADE_S).clamp(0.0, 1.0));
            let mut model = self.stick_gain[i] * live[i] * part * if i == 1 { pitch } else { 1.0 };
            model *= slow_fade(model.abs());
            if model.abs() > rate[i].abs() {
                rate[i] = model;
                pushed = true;
            }
        }
        if pushed {
            PUSHED.fetch_add(1, Ordering::Relaxed);
        }
        rate
    }

    /// The title's own camera for a frame's view, and the turn the frame was drawn ahead by:
    /// the view itself and no turn if it was not. `now` (the warp's time) also measures the
    /// time from the camera's turn to the warp.
    fn own_view(&mut self, view: &View, now: Option<u64>) -> (View, [f64; 2]) {
        if self.ahead.is_empty() {
            return (*view, [0.0; 2]);
        }
        let back: [f32; 3] = std::array::from_fn(|i| view.to_world[2][i] as f32);
        let at = axis(view, 3);
        // By its turn and its place; failing that by its turn alone, if that is exact (the
        // newest such).
        let (mut exact, mut loose): (Option<(f64, Ahead)>, Option<(f64, Ahead)>) = (None, None);
        // How many are as near as the nearest: a camera at rest is found among several.
        let mut alike = 0u32;
        let mut nearest = [f64::MAX; 2];
        for a in self.ahead.iter().rev() {
            let turned = (0..3).map(|i| f64::from(a.back[i] - back[i]).powi(2)).sum::<f64>().sqrt();
            let moved = (0..3).map(|i| (a.at[i] - at[i]).powi(2)).sum::<f64>().sqrt();
            if turned < nearest[0] || (turned == nearest[0] && moved < nearest[1]) {
                nearest = [turned, moved];
            }
            if turned < 2e-3 && moved < 0.02 {
                match exact {
                    Some((least, _)) if turned + moved > least + 1e-7 => {}
                    Some((least, _)) if turned + moved >= least - 1e-7 => alike += 1,
                    _ => {
                        exact = Some((turned + moved, *a));
                        alike = 1;
                    }
                }
            }
            if turned < 1e-6 && loose.is_none_or(|(least, _)| turned < least) {
                loose = Some((turned, *a));
            }
        }
        let Some((_, a)) = exact.or(loose) else {
            if now.is_some() {
                self.ahead_found[2] += 1;
                self.ahead_nearest = nearest;
            }
            return (*view, [0.0; 2]);
        };
        if let Some(now) = now {
            self.ahead_found[usize::from(exact.is_none())] += 1;
            if exact.is_some() && alike == 1 {
                let lead = (now.saturating_sub(a.ts_ns) as f64 * 1e-9).clamp(0.004, 0.12);
                self.ahead_lead += (lead - self.ahead_lead) * 0.08;
            }
        }
        let [right, up, back] = a.own;
        let at: [f64; 3] = std::array::from_fn(|i| at[i] - a.shift[i]);
        let own = View {
            to_world: [
                [right[0], right[1], right[2], 0.0],
                [up[0], up[1], up[2], 0.0],
                [back[0], back[1], back[2], 0.0],
                [at[0], at[1], at[2], 1.0],
            ],
            from_world: [
                [right[0], up[0], back[0], 0.0],
                [right[1], up[1], back[1], 0.0],
                [right[2], up[2], back[2], 0.0],
                [-dot3(at, right), -dot3(at, up), -dot3(at, back), 1.0],
            ],
            ..*view
        };
        (own, a.turn)
    }

    fn consume_mouse(&mut self, ts: u64) {
        (self.consumed.mouse_x, self.consumed.mouse_y) = self.live_mouse;
        self.consumed.mouse_ts = ts;
    }

    fn push_mouse(&mut self, ts_ns: u64, x: i64, y: i64) {
        self.live_mouse = (x, y);
        if self.mouse_history.len() >= 512 {
            self.mouse_history.pop_front();
        }
        self.mouse_history.push_back(MouseSample { ts_ns, x, y });
    }

    fn live_mouse_at(&self, target: u64, base: ConsumedInput) -> (i64, i64) {
        self.mouse_history.iter().rev()
            .find(|s| s.ts_ns <= target && s.ts_ns > base.mouse_ts)
            .map_or((base.mouse_x, base.mouse_y), |s| (s.x, s.y))
    }

    fn integrate_stick(&mut self, ts_ns: u64, rx: f32, ry: f32) -> (i64, i64) {
        let prev_ts = self.stick_last_ts_ns;
        self.stick_last_ts_ns = ts_ns;
        let prev_rx = self.stick_rx;
        let prev_ry = self.stick_ry;
        self.stick_rx = rx;
        self.stick_ry = ry;
        if prev_ts == 0 || ts_ns <= prev_ts {
            return (
                LIVE_STICK_X.load(Ordering::Acquire),
                LIVE_STICK_Y.load(Ordering::Acquire),
            );
        }
        let dt = ((ts_ns - prev_ts) as f64 * 1e-9).min(0.05);
        let (sx, sy) = stick_curve(prev_rx, prev_ry);
        let dx = (sx * dt * STICK_SCALE).round() as i64;
        let dy = (sy * dt * STICK_SCALE).round() as i64;
        let nx = if dx != 0 {
            LIVE_STICK_X.fetch_add(dx, Ordering::AcqRel) + dx
        } else {
            LIVE_STICK_X.load(Ordering::Acquire)
        };
        let ny = if dy != 0 {
            LIVE_STICK_Y.fetch_add(dy, Ordering::AcqRel) + dy
        } else {
            LIVE_STICK_Y.load(Ordering::Acquire)
        };
        (nx, ny)
    }

    /// The turn a frame is drawn ahead by at `now` (`part` of the turn foretold, held to `reach`
    /// warp limits), with the title's own forward axis `fwd0`. `None`: nothing can be said.
    fn ahead_step(&mut self, now: u64, fwd0: [f64; 3], part: f64, reach: f64) -> Option<[f64; 2]> {
        let rate = self.turn_rate(now);
        let mut turn = rate.map(|r| r * self.ahead_lead * part);
        // No further than the warp can take back (see `AHEAD_REACH_BITS`).
        let most = (self.limit * reach).min(0.06);
        let size = turn[0].hypot(turn[1]);
        if !size.is_finite() {
            return None;
        }
        if size > most {
            turn = turn.map(|t| if most > 0.0 { t * most / size } else { 0.0 });
        }
        // Eased as it grows; taken back no faster than the camera itself still moves its way (as
        // the whole lead is in `predict`).
        let (last, moved) = match self.ahead_last {
            Some((ts, fwd)) if now.saturating_sub(ts) < 120_000_000 => {
                let elevation = |f: [f64; 3]| f[2].atan2(f[0].hypot(f[1]));
                let yaw = (fwd[1] * fwd0[0] - fwd[0] * fwd0[1]).atan2(fwd[0] * fwd0[0] + fwd[1] * fwd0[1]);
                (self.ahead_turn, [yaw, elevation(fwd0) - elevation(fwd)])
            }
            _ => ([0.0; 2], [0.0; 2]),
        };
        for i in 0..2 {
            let target = if turn[i] * last[i] < 0.0 { 0.0 } else { turn[i] };
            let mut step = target - last[i];
            if step * last[i] < 0.0 {
                let most = take_back(last[i], moved[i]);
                step = step.clamp(-most, most);
            } else {
                step *= 0.5;
            }
            turn[i] = last[i] + step;
        }
        if turn[0].hypot(turn[1]) < 1e-5 {
            turn = [0.0; 2];
        }
        self.ahead_turn = turn;
        self.ahead_last = Some((now, fwd0));
        Some(turn)
    }

    /// `view` is the title's own camera of the frame; `ahead` the turn the frame was drawn
    /// ahead of it by, which the warp no longer has to make.
    fn predict(&mut self, view: &View, c: ConsumedInput, now: u64, delay: u64, reset: bool, ahead: [f64; 2]) -> Prediction {
        let prev = self.prev_view.zip(self.prev_consumed);
        self.prev_view = Some(*view);
        self.prev_consumed = Some(c);
        let Some((v, p)) = prev else { return Prediction { reset: true, ..Prediction::default() } };
        let key = CameraKey::of(c, view.fov, self.cam_key);
        let (yaw, pitch, jump) = observed_camera_delta(&v, view);
        let dt = c.frame_ns.saturating_sub(p.frame_ns);
        if reset || !c.compatible(p) || dt == 0 || dt > 120_000_000
            || yaw.hypot(pitch) > 0.61 || jump > 6.0 || (v.fov - view.fov).abs() > 0.12
            || dot3(axis(&v, 1), axis(view, 1)) < 0.9
        {
            self.orbit = Orbit::default();
            self.correction = [0.0; 2];
            self.lead = [0.0; 2];
            self.cam_rate = [0.0; 2];
            self.cam_rate_ns = 0;
            self.stick_mean = [0.0; 2];
            for a in [&mut self.mouse_yaw, &mut self.mouse_pitch] {
                a.reset();
            }
            self.recall_camera(key, c.scale);
            return Prediction { reset: true, ..Prediction::default() };
        }
        if self.cam_key != Some(key) {
            // Another camera without a break in the picture (a zoom): if it is one met before,
            // its scale is taken now; if not, the calibrators follow the change as they did.
            self.recall_camera(key, c.scale);
        }
        let mouse = [(c.mouse_x - p.mouse_x) as f64, (c.mouse_y - p.mouse_y) as f64];
        let stick = [(c.stick_x - p.stick_x) as f64 / STICK_SCALE, (c.stick_y - p.stick_y) as f64 / STICK_SCALE];
        let observed = [yaw, pitch];
        let error = [yaw - self.correction[0], pitch - self.correction[1]];
        if stick == [0.0; 2] {
            self.mouse_yaw.observe_mouse(mouse[0], yaw, c.scale[0], p.scale[0]);
            self.mouse_pitch.observe_mouse(mouse[1], pitch, c.scale[1], p.scale[1]);
        }
        self.remember_camera(now);
        // The title's own turn a second. A slow pan is smoothed over about a quarter of a second
        // and a fast turn over about a frame: foretelling from a rate doubles its unevenness, and
        // a slow pan's is all there is to see while a fast turn's start and stop must be followed.
        let seconds = dt as f64 * 1e-9;
        self.frame_s = if self.frame_s == 0.0 { seconds } else { self.frame_s + (seconds - self.frame_s) * 0.1 };
        let seen = [yaw / self.frame_s, pitch / self.frame_s];
        let fresh = self.cam_rate_ns != 0 && now.saturating_sub(self.cam_rate_ns) < 150_000_000;
        let speed = seen[0].hypot(seen[1]).max(self.cam_rate[0].hypot(self.cam_rate[1])).to_degrees();
        let quick = ((speed - 4.0) / 36.0).clamp(0.0, 1.0);
        let follow = if fresh { 1.0 - (-seconds / (0.27 - 0.233 * quick)).exp() } else { 1.0 };
        for i in 0..2 {
            self.cam_rate[i] += (seen[i] - self.cam_rate[i]) * follow;
        }
        self.cam_rate_ns = now;
        // Over the stick's own time, from the pad's last reading before the one frame to its last
        // before the other: the pad is read every 8 ms or so, two or three times a frame, and
        // over the frame's time the mean came out a quarter too low or too high in turn, which
        // made the foretold turn (and so the picture) step unevenly.
        let stick_s = c.stick_ts.saturating_sub(p.stick_ts) as f64 * 1e-9;
        if stick_s > 0.0 {
            self.stick_mean = [stick[0] / stick_s, stick[1] / stick_s];
        }
        let live = self.stick_live(now);
        for i in 0..2 {
            let sign = if live[i].abs() < 0.08 { 0 } else if live[i] > 0.0 { 1 } else { -1 };
            if sign != self.push_sign[i] {
                self.push_sign[i] = sign;
                self.push_ns[i] = if sign == 0 { 0 } else { now };
                self.push_peak[i] = 0.0;
            }
            if sign == 0 {
                continue;
            }
            self.push_peak[i] = self.push_peak[i].max(self.cam_rate[i].abs());
            let held_s = now.saturating_sub(self.push_ns[i]) as f64 * 1e-9;
            // Held to the side and the camera stands still: it is not the stick's now.
            if i == 0 && held_s > 0.25 && live[i].abs() > 0.3 && self.push_peak[i] < 0.035 {
                self.stick_answers = false;
            }
            let mean = self.stick_mean[i];
            if held_s > 0.35 && mean.abs() > 0.25 && (live[i] - mean).abs() < 0.2 * mean.abs()
                && self.cam_rate[i].abs() > 0.087
            {
                let ratio = self.cam_rate[i] / mean;
                // One reading the other way is the camera turning on its own against the stick (a
                // car's, as it follows the car): only three in a row say the stick turns it so.
                let against = self.stick_gain[i] * ratio < 0.0;
                self.gain_against[i] = if against { self.gain_against[i] + 1 } else { 0 };
                if against && self.gain_against[i] < 3 {
                    continue;
                }
                if self.stick_gain[i] == 0.0 || against {
                    self.gain_against[i] = 0;
                    self.stick_gain[i] = ratio;
                    tracing::info!(axis = i, deg_a_second = format_args!("{:.0}", ratio.to_degrees()),
                        "frame warp: the camera's turn for the stick learned (frame_warp_stick_start)");
                } else {
                    self.stick_gain[i] += (ratio - self.stick_gain[i]) * 0.1;
                }
                self.stick_answers = true;
            }
        }
        let input_turn = mouse != [0.0; 2] || stick != [0.0; 2];
        if !c.first && !c.vehicle {
            self.orbit.observe(&v, view, input_turn);
        }
        // Prefer a newer validated viewport if the render thread has advanced.
        // Its consumed watermark replaces the old one for the residual only.
        let newer = self.latest.filter(|(n, b)| {
            let (x, y, d) = observed_camera_delta(view, n);
            delay == 0 && b.compatible(c) && b.frame_ns > c.frame_ns && b.frame_ns <= now
                && b.frame_ns - c.frame_ns < 55_000_000 && (n.fov - view.fov).abs() < 0.015
                && (b.mouse_x != c.mouse_x || b.mouse_y != c.mouse_y || b.stick_x != c.stick_x || b.stick_y != c.stick_y)
                && x.hypot(y) < 0.15 && d < 0.6 && dot3(axis(n, 1), axis(view, 1)) > 0.99
        });
        let (base, b) = newer.unwrap_or((*view, c));
        let (lx, ly, _) = observed_camera_delta(view, &base);
        let (mx, my) = if delay == 0 { self.live_mouse } else { self.live_mouse_at(now.saturating_sub(delay), b) };
        let remaining = [(mx - b.mouse_x) as f64, (my - b.mouse_y) as f64];
        let mut pad = [(self.consumed.stick_x - b.stick_x) as f64 / STICK_SCALE,
                       (self.consumed.stick_y - b.stick_y) as f64 / STICK_SCALE];
        let elapsed = now.saturating_sub(self.stick_last_ts_ns);
        if self.stick_last_ts_ns != 0 && elapsed < 50_000_000 {
            let (sx, sy) = stick_curve(self.stick_rx, self.stick_ry);
            let seconds = elapsed.min(35_000_000) as f64 * 1e-9;
            pad[0] += sx * seconds;
            pad[1] += sy * seconds;
        }
        let use_mouse = remaining != [0.0; 2] || (pad == [0.0; 2]
            && (mouse != [0.0; 2] || (stick == [0.0; 2] && b.mouse_ts >= b.stick_ts)));
        let ts = if use_mouse { b.mouse_ts } else { b.stick_ts };
        // The warp runs a few milliseconds sooner or later after the frame's input from one
        // frame to the next, while frames are shown at an even pace: the turn foretold is that
        // of an even time, with draw ahead and without.
        let consumed = if use_mouse { c.mouse_ts } else { c.stick_ts };
        let span = now.saturating_sub(consumed) as f64 * 1e-9;
        let mut even = 1.0;
        if consumed > 0 && span > 0.002 && span < 0.1 {
            self.span = if self.span == 0.0 { span } else { self.span + (span - self.span) * 0.08 };
            even = (self.span / span).clamp(0.6, 1.6);
        }
        let mut raw = [lx, ly];
        if ts > 0 && now.saturating_sub(ts) < 100_000_000 {
            // The even time from the input this is foretold from (the frame's, or a newer
            // frame's) to the warp.
            let whole = if self.span > 0.0 { self.span } else { span.min(0.1) };
            let reach = if span > 0.0 {
                whole * (now.saturating_sub(ts) as f64 * 1e-9 / span).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let turn = if use_mouse {
                // Many counts are the turn itself. A few are one count more or less from frame
                // to frame, which on a slow pan is a large part of the camera's own step: there
                // the turn is the mouse's rate over the even time.
                let rate = self.mouse_rate(now).unwrap_or([0.0; 2]);
                let exact = ((remaining[0].hypot(remaining[1]) - 2.0) / 6.0).clamp(0.0, 1.0);
                let scale = [self.mouse_yaw.weighted_scale(), self.mouse_pitch.weighted_scale()];
                let turn: [f64; 2] = std::array::from_fn(|i| {
                    exact * scale[i] * remaining[i] * even + (1.0 - exact) * rate[i] * reach
                });
                let part = if reach > 0.0 { slow_fade(turn[0].hypot(turn[1]) / reach) } else { 1.0 };
                turn.map(|t| t * part)
            } else if pad != [0.0; 2] {
                self.push_rate(now).map(|r| r * reach)
            } else {
                [0.0; 2]
            };
            for i in 0..2 {
                raw[i] += turn[i];
            }
        }
        // Reduce the spatial budget at longer native frame intervals. Smooth
        // changes to the correction, never the underlying rendered camera.
        let response = if c.first { 0.006 } else if c.vehicle { 0.022 } else { 0.013 };
        let alpha = 1.0 - (-seconds / response).exp();
        let time_gain = (0.0167 / seconds).clamp(0.45, 1.0);
        self.budget += (time_gain - self.budget) * 0.2;
        let profile = if c.first { 1.0 } else if c.vehicle { 0.36 } else { 0.68 };
        let zoom = (view.fov as f64 / 0.95).clamp(0.45, 1.0);
        let limit = (f32::from_bits(MAX_DEG_BITS.load(Ordering::Relaxed)) as f64).to_radians()
            * profile * self.budget * zoom;
        let ahead_on = f32::from_bits(AHEAD_BITS.load(Ordering::Relaxed)) > 0.0;
        let goal = radial_clamp([raw[0] - ahead[0], raw[1] - ahead[1]], limit);
        self.limit = limit;
        if ahead_on {
            // What is kept even is the whole lead of the picture over the title's own camera:
            // it grows gently, and it is taken back no faster than the camera itself still
            // moves its way, so the picture never steps backwards.
            let gentle = 1.0 - (-seconds / 0.05).exp();
            for i in 0..2 {
                let old = self.lead[i];
                // A lead the other way is first taken back, then grown from nothing.
                let want = if old * (ahead[i] + goal[i]) < 0.0 { 0.0 } else { ahead[i] + goal[i] };
                let quick = want.abs() < 0.5 * old.abs();
                // Input that has stopped or turned round takes the whole lead back at once, as far
                // as the camera's own step hides it.
                let mut step = (want - old) * if want == 0.0 { 1.0 } else if quick { alpha.max(0.88) } else { gentle };
                if step * old < 0.0 {
                    let most = take_back(old, observed[i]);
                    step = step.clamp(-most, most);
                }
                let mut lead = old + step;
                // A lead too small to see is none: left to halve for ever it would hold back the
                // lead of a turn the other way.
                if lead.abs() < 2e-5 {
                    lead = 0.0;
                }
                // While the lead grows the warp does not turn the frame back: the lead is at
                // least what the frame was drawn ahead by, up to what is wanted.
                if want.abs() > old.abs() && want * old >= 0.0 {
                    let way = want.signum();
                    let drawn = (ahead[i] * way).min(want.abs());
                    if lead * way < drawn {
                        lead = drawn * way;
                    }
                }
                self.correction[i] = lead - ahead[i];
            }
        } else {
            for i in 0..2 {
                let old = self.correction[i];
                let weight = if old * goal[i] < 0.0 || goal[i] == 0.0 { alpha.max(0.88) } else { alpha };
                self.correction[i] += (goal[i] - old) * weight;
            }
        }
        let mag = self.correction[0].hypot(self.correction[1]);
        if mag > limit {
            self.correction = self.correction.map(|x| x * limit / mag);
        }
        self.lead = [ahead[0] + self.correction[0], ahead[1] + self.correction[1]];
        // The stick needs no calibration. The mouse does, until its scale is known and held.
        // Nor does a mouse at rest: with no counts there is no turn of its to foretell, whatever
        // is known of its scale (a pad at rest comes this way too).
        let trusted = newer.is_some() || !use_mouse || (mouse == [0.0; 2] && remaining == [0.0; 2])
            || [&self.mouse_yaw, &self.mouse_pitch].iter().any(|a| a.known && a.eased > 0.05);
        Prediction { turn: self.correction, radius: self.orbit.effective(), trusted, reset: false,
            age_ms: if ts == 0 { 0.0 } else { (now.saturating_sub(ts) as f64 * 1e-6).min(100.0) },
            observed, error, raw, newer: newer.is_some(), ground: 0.0 }
    }
}

impl ConsumedInput {
    fn compatible(self, other: Self) -> bool {
        self.generation == other.generation && self.first == other.first && self.vehicle == other.vehicle
            && self.kind == other.kind
    }
}

pub(crate) fn publish_view(view: Option<View>, c: ConsumedInput) {
    let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    let latest = view.map(|v| (tracker.own_view(&v, None).0, c));
    tracker.latest = latest;
}

/// A submitted miss reached presentation (VODKA 0.7.1, `dlssfg::take_submitted`): the next
/// frame's turn is not measured against the camera from before the miss, and nothing is led.
pub(crate) fn missed_present() {
    let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    tracker.prev_view = None;
    tracker.prev_consumed = None;
    tracker.latest = None;
    tracker.correction = [0.0; 2];
    tracker.lead = [0.0; 2];
}

/// How many cameras drawn ahead are kept for their frames to be found by.
const AHEAD_KEPT: usize = 32;

/// Draw ahead: turns the camera the title is about to draw with (the rows right, forward, up and
/// position, as the title has them) by the turn foretold for the time until the frame's warp.
/// `origin` is what the title adds to the row's position for the one in the world. Called on the
/// title's camera thread.
pub fn draw_ahead(camera: &mut [[f32; 4]; 4], origin: [f64; 3]) {
    let part = f32::from_bits(AHEAD_BITS.load(Ordering::Relaxed)) as f64;
    if !active() || part <= 0.0 || look_locked() {
        return;
    }
    let row = |i: usize| -> [f64; 3] { std::array::from_fn(|c| f64::from(camera[i][c])) };
    let (right0, fwd0, up0, at0) = (row(0), row(1), row(2), row(3));
    if ![right0, fwd0, up0, at0, origin].iter().flatten().all(|v| v.is_finite()) {
        return;
    }
    let vehicle = VEHICLE.load(Ordering::Relaxed);
    let now = now_ns();
    let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
    let reach = f32::from_bits(AHEAD_REACH_BITS.load(Ordering::Relaxed)) as f64;
    let Some(mut turn) = tracker.ahead_step(now, fwd0, part, reach) else { return };
    let size = turn[0].hypot(turn[1]);
    let own = [right0, up0, fwd0.map(|v| -v)];
    let mut shift = [0.0; 3];
    if size >= 1e-5 {
        // As orbit_view turns: around the world's up, then around the camera's right.
        let w_up = [0.0, 0.0, 1.0];
        let right1 = norm3(rotate_axis(right0, w_up, -turn[0]));
        let fwd1 = norm3(rotate_axis(fwd0, w_up, -turn[0]));
        let cur_pitch = dot3(fwd1, w_up).clamp(-1.0, 1.0).asin();
        let bound = 1.48_f64.max(cur_pitch.abs());
        let dp = (cur_pitch + turn[1]).clamp(-bound, bound) - cur_pitch;
        let fwd2 = norm3(rotate_axis(fwd1, right1, dp));
        let up2 = norm3(cross3(right1, fwd2));
        let right2 = norm3(cross3(fwd2, up2));
        // The pivot stays where it is: position = pivot + radius * back.
        let radius = if FIRST_PERSON.load(Ordering::Relaxed) || vehicle {
            0.0
        } else {
            tracker.orbit.effective() * f32::from_bits(AHEAD_ORBIT_BITS.load(Ordering::Relaxed)) as f64
        };
        let moved: [f64; 3] = std::array::from_fn(|i| radius * (fwd0[i] - fwd2[i]));
        let gain = 0.3 / dot3(moved, moved).sqrt().max(0.3);
        for (i, v) in [right2, fwd2, up2].iter().enumerate() {
            for c in 0..3 {
                camera[i][c] = v[c] as f32;
            }
        }
        for c in 0..3 {
            // What the title's own position becomes, as the float it is kept in.
            camera[3][c] = (at0[c] + gain * moved[c]) as f32;
            shift[c] = f64::from(camera[3][c]) - at0[c];
        }
    } else {
        turn = [0.0; 2];
    }
    if tracker.ahead.len() >= AHEAD_KEPT {
        tracker.ahead.pop_front();
    }
    tracker.ahead.push_back(Ahead {
        ts_ns: now,
        back: std::array::from_fn(|i| -camera[1][i]),
        at: std::array::from_fn(|i| f64::from(camera[3][i]) + origin[i]),
        own,
        shift,
        turn,
    });
}

/// The most of a lead `old` (radians) that is taken back in a frame in which the title's own
/// camera turned by `moved`: the camera's whole own step. The title's camera stops within a frame
/// or two of the stick being let go, so a lead taken back slowly is still there when the camera
/// is at rest, and the picture is then seen to slide back; taken back within the camera's last
/// moving frames it only shortens their step, and the picture never steps backwards. What is
/// still left with the camera at rest settles in about three frames.
fn take_back(old: f64, moved: f64) -> f64 {
    let settle = (0.35 * old.abs()).max(0.0008);
    moved.abs().max(settle)
}

/// The part of a foretold turn that is made, by its speed (radians a second): none under a
/// degree a second, all of it from four. A lead that small cannot be seen, and its unevenness can.
fn slow_fade(speed: f64) -> f64 {
    let t = ((speed.to_degrees() - 1.0) / 3.0).clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}

#[derive(Default)]
struct Prediction {
    turn: [f64; 2],
    radius: f64,
    age_ms: f64,
    trusted: bool,
    /// The frame began the tracking over (a change of camera, a hitch, a menu): it says nothing
    /// of whether the camera is known.
    reset: bool,
    observed: [f64; 2],
    error: [f64; 2],
    raw: [f64; 2],
    newer: bool,
    /// The camera's height above the ground (metres), 0 where the ground is not followed.
    ground: f64,
}

fn radial_clamp(turn: [f64; 2], limit: f64) -> [f64; 2] {
    let mag = turn[0].hypot(turn[1]);
    if !mag.is_finite() || mag < 1e-10 { return [0.0; 2]; }
    turn.map(|x| x * soft_clamp(mag, limit) / mag)
}

fn axis(v: &View, row: usize) -> [f64; 3] {
    std::array::from_fn(|i| v.to_world[row][i])
}

// For an orbit around a fixed pivot, position = pivot + radius * camera_back.
// Reject poorly explained translation and inconsistent radius estimates.
#[derive(Default)]
struct Orbit {
    radius: f64,
    confidence: f64,
}

impl Orbit {
    fn observe(&mut self, prev: &View, cur: &View, driven: bool) {
        let back = std::array::from_fn(|i| cur.to_world[2][i] - prev.to_world[2][i]);
        let moved = std::array::from_fn(|i| cur.to_world[3][i] - prev.to_world[3][i]);
        let angle_sq = dot3(back, back);
        if !driven || angle_sq < 0.003_f64.powi(2) {
            if dot3(moved, moved) > 0.0004 { self.confidence *= 0.65; }
            return;
        }
        let r = dot3(moved, back) / angle_sq;
        let residual = std::array::from_fn(|i| moved[i] - r * back[i]);
        if !(0.45..=6.0).contains(&r) || dot3(residual, residual) > 0.12 * dot3(moved, moved) {
            self.confidence *= 0.55;
        } else if self.confidence < 0.05 {
            self.radius = r;
            self.confidence = 0.1;
        } else if (r - self.radius).abs() > 0.35 * self.radius {
            self.confidence *= 0.5;
        } else {
            self.radius += (r - self.radius) * 0.18;
            self.confidence = (self.confidence + 0.14).min(1.0);
        }
    }

    fn effective(&self) -> f64 {
        self.radius * ((self.confidence - 0.25) / 0.75).clamp(0.0, 1.0)
    }
}

static POSE: LazyPose = LazyPose::new();

struct LazyPose(OnceLock<Mutex<PoseTracker>>);
impl LazyPose {
    const fn new() -> Self {
        Self(OnceLock::new())
    }
    fn get(&self) -> &Mutex<PoseTracker> {
        self.0.get_or_init(|| Mutex::new(PoseTracker::new()))
    }
    fn lock(&self) -> std::sync::LockResult<std::sync::MutexGuard<'_, PoseTracker>> {
        self.get().lock()
    }

}

// ============================================================================
// 2. Camera Geometry & Matrix Helpers
// ============================================================================

#[inline]
fn dot3(a: [f64; 3], b: [f64; 3]) -> f64 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}

#[inline]
fn cross3(a: [f64; 3], b: [f64; 3]) -> [f64; 3] {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}

#[inline]
fn norm3(v: [f64; 3]) -> [f64; 3] {
    let l = dot3(v, v).sqrt();
    if l > 1e-12 {
        [v[0] / l, v[1] / l, v[2] / l]
    } else {
        [0.0, 0.0, 0.0]
    }
}

/// Rodrigues rotation of `v` around unit axis `k` by `angle` radians.
fn rotate_axis(v: [f64; 3], k: [f64; 3], angle: f64) -> [f64; 3] {
    let (s, c) = angle.sin_cos();
    let kxv = cross3(k, v);
    let kdv = dot3(k, v);
    [
        v[0] * c + kxv[0] * s + k[0] * kdv * (1.0 - c),
        v[1] * c + kxv[1] * s + k[1] * kdv * (1.0 - c),
        v[2] * c + kxv[2] * s + k[2] * kdv * (1.0 - c),
    ]
}

/// Soft-knee clamp so fast flicks saturate smoothly below `limit`.
#[inline]
pub(crate) fn soft_clamp(x: f64, limit: f64) -> f64 {
    if limit <= 0.0 {
        return 0.0;
    }
    let knee = limit * 0.75;
    let a = x.abs();
    if a <= knee {
        x
    } else {
        let excess = a - knee;
        let span = limit - knee;
        let out = knee + span * (excess / (excess + span));
        out.copysign(x)
    }
}

/// Yaw around world Z and pitch from elevation, matching orbit_view.
pub(crate) fn observed_camera_delta(prev: &View, cur: &View) -> (f64, f64, f64) {
    let f_prev = [-prev.to_world[2][0], -prev.to_world[2][1], -prev.to_world[2][2]];
    let f_cur = axis(cur, 2).map(|x| -x);
    let dyaw = (f_prev[1] * f_cur[0] - f_prev[0] * f_cur[1])
        .atan2(f_prev[0] * f_cur[0] + f_prev[1] * f_cur[1]);
    let elevation = |f: [f64; 3]| f[2].atan2(f[0].hypot(f[1]));
    let dpitch = elevation(f_cur) - elevation(f_prev);
    let dx = cur.to_world[3][0] - prev.to_world[3][0];
    let dy = cur.to_world[3][1] - prev.to_world[3][1];
    let dz = cur.to_world[3][2] - prev.to_world[3][2];
    (dyaw, dpitch, (dx * dx + dy * dy + dz * dz).sqrt())
}

/// Builds a target [`View`] rotated from `rendered` by `(yaw_right_rad, pitch_up_rad)`.
#[cfg(test)]
fn build_target_view(rendered: &View, yaw: f64, pitch: f64) -> View {
    orbit_view(rendered, yaw, pitch, 0.0)
}

/// Whether a turn is shown as a shift of the picture (`LARP_FRAME_WARP_SHIFT`, 0 for no; yes
/// by default). Not once its pass could not be made.
fn shifts() -> bool {
    static SHIFT: OnceLock<bool> = OnceLock::new();
    !SHIFT_FAILED.load(Ordering::Relaxed)
        && *SHIFT.get_or_init(|| {
            let on = std::env::var("LARP_FRAME_WARP_SHIFT")
                .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
                .unwrap_or(true);
            tracing::info!(on, "frame warp: a turn is shown as a shift of the picture, nothing moves at its top and bottom (LARP_FRAME_WARP_SHIFT)");
            on
        })
}
static SHIFT_FAILED: AtomicBool = AtomicBool::new(false);

/// The camera a warp shows: the rendered one turned (and moved, by `radius`), or for a turn
/// alone the same with its picture shifted ([`shifts`]). Our own pass (`own`) turns the picture.
fn warp_target(rendered: &View, yaw: f64, pitch: f64, radius: f64, own: bool) -> View {
    if !own && radius == 0.0 && shifts() { shifted_view(rendered, yaw, pitch) } else { orbit_view(rendered, yaw, pitch, radius) }
}

/// The rendered camera with its picture shifted by as much as the turn moves its middle. A
/// turn also tilts and widens the picture towards its corners, so one to the side uncovers
/// strips at the top and bottom, with nothing to show there (15 pixels at a corner for a
/// degree, at 1440 lines). A shift to the side moves no line up or down. A camera that looks
/// down turns its lower lines less than its upper ones: each line is shifted by its own turn.
fn shifted_view(rendered: &View, yaw: f64, pitch: f64) -> View {
    let shown = |yaw: f64, pitch: f64, y: f64| {
        let m = rendered.clip_to_clip_of(&orbit_view(rendered, yaw, pitch, 0.0));
        let at = |c: usize| y * m[1][c] + 0.5 * m[2][c] + m[3][c];
        [at(0) / at(3), at(1) / at(3)]
    };
    let by = [
        if yaw == 0.0 { 0.0 } else { shown(yaw, 0.0, 0.0)[0] },
        if pitch == 0.0 { 0.0 } else { shown(0.0, pitch, 0.0)[1] },
    ];
    let slant = if yaw == 0.0 || !ground_follows() { 0.0 } else { shown(yaw, 0.0, 0.5)[0] - shown(yaw, 0.0, -0.5)[0] };
    let mut view = *rendered;
    for r in 0..4 {
        view.to_clip[r][0] += by[0] * rendered.to_clip[r][3] + slant * rendered.to_clip[r][1];
        view.to_clip[r][1] += by[1] * rendered.to_clip[r][3];
    }
    for c in 0..4 {
        view.from_clip[1][c] -= slant * rendered.from_clip[0][c];
        view.from_clip[3][c] -= (by[0] - slant * by[1]) * rendered.from_clip[0][c] + by[1] * rendered.from_clip[1][c];
    }
    view
}

/// Whether the ground follows the camera around its pivot in a shifted picture
/// (`LARP_FRAME_WARP_GROUND`, 0 for no; yes by default).
fn ground_follows() -> bool {
    static FOLLOWS: OnceLock<bool> = OnceLock::new();
    *FOLLOWS.get_or_init(|| {
        let on = std::env::var("LARP_FRAME_WARP_GROUND")
            .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
            .unwrap_or(true);
        tracing::info!(on, "frame warp: the ground moves as the camera goes around the player (LARP_FRAME_WARP_GROUND)");
        on
    })
}

/// What the ground below the horizon is shifted by beside the rest of the picture. A camera in
/// third person goes around its pivot as it turns: what is far moves one way, what is at the
/// pivot stays, and the ground nearer than it moves the other way. Ground `h` below the camera
/// is as near as its line is below the horizon, so that this grows evenly from there down; and
/// what stands on it moves by less than it did with the shift alone.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Lean {
    /// Widths of the picture to the right for each height of it below `from`.
    slope: f64,
    /// The horizon's line (0 the picture's top, 1 its bottom; it may be outside).
    from: f64,
    /// The camera's own way to the right (metres) that the ground is seen to move by.
    side: f64,
}

impl Lean {
    fn constants(self) -> [f32; 2] {
        [self.slope as f32, self.from as f32]
    }
}

/// The most the bottom line is taken back by, in shifts: what is right under the camera.
const LEAN_MOST: f64 = 2.5;

/// `rendered`'s turn by `yaw` about a pivot `radius` in front of it, `height` above the ground.
fn ground_lean(rendered: &View, yaw: f64, radius: f64, height: f64) -> Lean {
    let down = rendered.to_world[2][2];
    let level = (1.0 - down * down).max(0.0).sqrt();
    let (across, upright) = (rendered.to_clip[0][0], rendered.to_clip[1][1]);
    if yaw == 0.0 || radius <= 0.0 || height <= 0.0 || level < 0.05 || upright.abs() < 1e-6 || !ground_follows() {
        return Lean::default();
    }
    let turn = yaw * level * across * 0.5;
    let from = 0.5 * (1.0 - upright * down / level);
    let slope = turn * radius * 2.0 * level / (upright * height);
    let bottom = (slope * (1.0 - from)).abs();
    let part = if bottom > LEAN_MOST * turn.abs() { LEAN_MOST * turn.abs() / bottom } else { 1.0 };
    let lean = Lean { slope: slope * part, from, side: -yaw * radius * level * part };
    if [lean.slope, lean.from, lean.side].iter().all(|v| v.is_finite()) { lean } else { Lean::default() }
}

/// `view` moved `side` metres to its right.
fn moved_aside(mut view: View, side: f64) -> View {
    for c in 0..3 {
        view.to_world[3][c] += side * view.to_world[0][c];
    }
    view.from_world[3][0] -= side;
    view
}

/// How high the camera is above the ground (metres, smoothed; 0: not known), from the depth of
/// the picture's lower part some frames ago ([`record_ground`]).
static GROUND_HEIGHT_BITS: AtomicU64 = AtomicU64::new(0);

/// Where that depth is read: eight places across in each of four lines.
const GROUND_PLACES: usize = 32;
const GROUND_SLOTS: usize = 4;
const GROUND_SLOT_BYTES: u64 = 256;
fn ground_line(i: usize) -> f64 {
    0.70 + 0.09 * (i / 8) as f64
}

/// A place's depth each, between two marks that say the frame's are all there.
const GROUND_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    float2 g_size;
    float g_mark;
    float g_unused;
};
Texture2D<float> g_depth : register(t0);
RWBuffer<float> g_out : register(u0);

[numthreads(1, 1, 1)]
void main() {
    g_out[0] = g_mark;
    for (uint i = 0u; i < 32u; i++) {
        float2 uv = float2((float(i & 7u) + 0.5) / 8.0, 0.70 + 0.09 * float(i >> 3));
        g_out[i + 1u] = g_depth.Load(int3(int2(uv * g_size), 0));
    }
    g_out[33] = g_mark;
}
"#;

struct GroundProbe {
    pass: FieldPass,
    out: ID3D12Resource,
    readback: ID3D12Resource,
    ptr: *const f32,
    waiting: [Option<(f32, View)>; GROUND_SLOTS],
    count: u32,
}

// SAFETY: accessed strictly under the `ground_probe` mutex.
unsafe impl Send for GroundProbe {}

/// The probe, or `Err` once it could not be made.
fn ground_probe() -> &'static Mutex<Result<Option<GroundProbe>, ()>> {
    static PROBE: Mutex<Result<Option<GroundProbe>, ()>> = Mutex::new(Ok(None));
    &PROBE
}

impl GroundProbe {
    fn new(device: &ID3D12Device) -> windows::core::Result<Self> {
        let pass = FieldPass::with(device, GROUND_HLSL, 1, 1, 4)?;
        let buffer = |kind: D3D12_HEAP_TYPE, bytes: u64, flags: D3D12_RESOURCE_FLAGS, state: D3D12_RESOURCE_STATES| {
            let heap = D3D12_HEAP_PROPERTIES { Type: kind, ..Default::default() };
            let desc = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                Width: bytes,
                Height: 1,
                DepthOrArraySize: 1,
                MipLevels: 1,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                Flags: flags,
                ..Default::default()
            };
            let mut made: Option<ID3D12Resource> = None;
            // SAFETY: plain buffer creation; out pointer ours.
            unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, state, None, &mut made)? };
            made.ok_or_else(windows::core::Error::empty)
        };
        let out = buffer(D3D12_HEAP_TYPE_DEFAULT, GROUND_SLOT_BYTES, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COMMON)?;
        let readback = buffer(D3D12_HEAP_TYPE_READBACK, GROUND_SLOT_BYTES * GROUND_SLOTS as u64, D3D12_RESOURCE_FLAG_NONE, D3D12_RESOURCE_STATE_COPY_DEST)?;
        let mut ptr: *mut c_void = std::ptr::null_mut();
        // SAFETY: a readback buffer of ours, mapped for as long as it lives.
        unsafe { readback.Map(0, None, Some(&mut ptr))? };
        Ok(Self { pass, out, readback, ptr: ptr.cast::<f32>(), waiting: [None; GROUND_SLOTS], count: 0 })
    }

    /// The heights of the frames whose depth has come back since the last call.
    fn arrived(&mut self) -> Vec<f64> {
        let mut heights = Vec::new();
        for (slot, waiting) in self.waiting.iter_mut().enumerate() {
            let Some((mark, view)) = waiting else { continue };
            // SAFETY: the slot's floats lie in the mapped buffer; the card may be writing them,
            // which the two marks tell.
            let read = |i: usize| unsafe { self.ptr.add(slot * GROUND_SLOT_BYTES as usize / 4 + i).read_volatile() };
            if read(0) != *mark || read(GROUND_PLACES + 1) != *mark {
                continue;
            }
            let depths: [f32; GROUND_PLACES] = std::array::from_fn(|i| read(i + 1));
            heights.extend(height_of(view, &depths));
            *waiting = None;
        }
        heights
    }

    fn record(&mut self, device: &ID3D12Device, list: &ID3D12GraphicsCommandList, depth: &ID3D12Resource, size: [u32; 2], view: &View) {
        self.count = self.count % 1_000_000 + 1;
        let mark = self.count as f32;
        let at = self.count as usize % GROUND_SLOTS;
        self.waiting[at] = Some((mark, *view));
        let pass = &mut self.pass;
        let slot = pass.next_slot % FIELD_SLOTS;
        pass.next_slot = pass.next_slot.wrapping_add(1);
        let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
        let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
        // SAFETY: a live texture.
        let format = field_depth_srv(unsafe { depth.GetDesc() }.Format);
        let srv = D3D12_SHADER_RESOURCE_VIEW_DESC {
            Format: format,
            ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
            Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
            Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
        };
        let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
            Format: DXGI_FORMAT_R32_FLOAT,
            ViewDimension: D3D12_UAV_DIMENSION_BUFFER,
            Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 {
                Buffer: D3D12_BUFFER_UAV { NumElements: GROUND_PLACES as u32 + 2, ..Default::default() },
            },
        };
        let cb = [size[0].max(1) as f32, size[1].max(1) as f32, mark, 0.0];
        // SAFETY: an open list of ours; the depth is in `NON_PIXEL_SHADER_RESOURCE`; descriptors
        // of a ring slot of our own heap; our buffer is left as it was found.
        unsafe {
            device.CreateShaderResourceView(depth, Some(&srv), cpu(0));
            device.CreateUnorderedAccessView(&self.out, None, Some(&uav), cpu(1));
            list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
            list.SetComputeRootSignature(&pass.root);
            list.SetComputeRoot32BitConstants(0, cb.len() as u32, cb.as_ptr().cast(), 0);
            list.SetComputeRootDescriptorTable(1, gpu);
            list.SetPipelineState(&pass.pso);
            list.Dispatch(1, 1, 1);
            list.ResourceBarrier(&[transition(&self.out, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
            list.CopyBufferRegion(&self.readback, at as u64 * GROUND_SLOT_BYTES, &self.out, 0, (GROUND_PLACES as u64 + 2) * 4);
            list.ResourceBarrier(&[transition(&self.out, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
        }
    }
}

/// The camera's height above the ground by the depth at [`GROUND_PLACES`] places: each gives the
/// same for level ground, and the one in the middle is taken, so that the player and other
/// things in the way do not count. `None`: too few of them are below the horizon.
fn height_of(view: &View, depths: &[f32; GROUND_PLACES]) -> Option<f64> {
    let c = &view.to_clip;
    let down = view.to_world[2][2];
    let level = (1.0 - down * down).max(0.0).sqrt();
    if c[1][1].abs() < 1e-6 || c[2][3] == 0.0 || c[3][2] == 0.0 {
        return None;
    }
    let mut heights: Vec<f64> = (0..GROUND_PLACES)
        .filter_map(|i| {
            let below = down - (1.0 - 2.0 * ground_line(i)) / c[1][1] * level;
            let near = (f64::from(depths[i]) - c[2][2] / c[2][3]) / c[3][2];
            (below > 0.04 && near > 1.0 / 60.0).then(|| below / near)
        })
        .filter(|h| h.is_finite())
        .collect();
    if heights.len() < 8 {
        return None;
    }
    heights.sort_by(f64::total_cmp);
    Some(heights[heights.len() / 2].clamp(0.4, 8.0))
}

/// Takes in the ground's depth that has come back, and records the reading of this frame's.
fn record_ground(host: &Host, list: &ID3D12GraphicsCommandList, inputs: &WarpFrameInputs) {
    let mut probe = ground_probe().lock().unwrap_or_else(|e| e.into_inner());
    let Ok(made) = probe.as_mut() else { return };
    if made.is_none() {
        match GroundProbe::new(&host.device) {
            Ok(new) => *made = Some(new),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the ground's depth cannot be read; it moves with the rest of the picture");
                println!("frame warp     the ground's depth cannot be read ({e}); it moves with the rest of the picture");
                *probe = Err(());
                return;
            }
        }
    }
    let Some(made) = made.as_mut() else { return };
    for height in made.arrived() {
        let old = f64::from_bits(GROUND_HEIGHT_BITS.load(Ordering::Relaxed));
        let new = if old > 0.0 { old + (height - old) * 0.15 } else { height };
        GROUND_HEIGHT_BITS.store(new.to_bits(), Ordering::Relaxed);
    }
    made.record(&host.device, list, &inputs.depth, inputs.depth_size, &inputs.view);
}

fn orbit_view(rendered: &View, yaw_right_rad: f64, pitch_up_rad: f64, radius: f64) -> View {
    let right0 = [rendered.to_world[0][0], rendered.to_world[0][1], rendered.to_world[0][2]];
    let back0 = [rendered.to_world[2][0], rendered.to_world[2][1], rendered.to_world[2][2]];
    let fwd0 = [-back0[0], -back0[1], -back0[2]];
    let pos0 = [rendered.to_world[3][0], rendered.to_world[3][1], rendered.to_world[3][2]];

    let w_up = [0.0, 0.0, 1.0]; // Z-up even at steep pitch.
    let yaw_angle = -yaw_right_rad;
    let right1 = norm3(rotate_axis(right0, w_up, yaw_angle));
    let fwd1 = norm3(rotate_axis(fwd0, w_up, yaw_angle));

    let cur_pitch = dot3(fwd1, w_up).clamp(-1.0, 1.0).asin();
    const MAX_PITCH: f64 = 1.48;
    let bound = MAX_PITCH.max(cur_pitch.abs());
    let clamped_dp = (cur_pitch + pitch_up_rad).clamp(-bound, bound) - cur_pitch;

    let fwd2 = norm3(rotate_axis(fwd1, right1, clamped_dp));
    let up2 = norm3(cross3(right1, fwd2));
    let right2 = norm3(cross3(fwd2, up2));
    let back2 = [-fwd2[0], -fwd2[1], -fwd2[2]];

    // Keep the inferred pivot stationary. Bound translation at 5 cm even
    // if a noisy radius estimate coincides with a fast turn.
    let shift = std::array::from_fn(|i| radius * (back2[i] - back0[i]));
    let gain = 0.05 / dot3(shift, shift).sqrt().max(0.05);
    let pos0 = std::array::from_fn(|i| pos0[i] + gain * shift[i]);
    let to_world = [
        [right2[0], right2[1], right2[2], 0.0],
        [up2[0], up2[1], up2[2], 0.0],
        [back2[0], back2[1], back2[2], 0.0],
        [pos0[0], pos0[1], pos0[2], 1.0],
    ];
    let from_world = [
        [right2[0], up2[0], back2[0], 0.0],
        [right2[1], up2[1], back2[1], 0.0],
        [right2[2], up2[2], back2[2], 0.0],
        [-dot3(pos0, right2), -dot3(pos0, up2), -dot3(pos0, back2), 1.0],
    ];
    View {
        to_world,
        from_world,
        to_clip: rendered.to_clip,
        from_clip: rendered.from_clip,
        near: rendered.near,
        far: rendered.far,
        fov: rendered.fov,
        aspect: rendered.aspect,
    }
}

#[inline]
fn to_f32_16(m: &[[f64; 4]; 4]) -> [f32; 16] {
    let mut out = [0.0f32; 16];
    for r in 0..4 {
        for c in 0..4 {
            out[r * 4 + c] = m[r][c] as f32;
        }
    }
    out
}

// ============================================================================
// 3. NVIDIA Reflex 2 (`nvngx_latewarp.dll`) Discovery & Direct NGX Backend
// ============================================================================

/// Searches standard VODKA and NVIDIA NGX folders for `nvngx_latewarp.dll`.
pub fn latewarp_dll_path() -> Option<PathBuf> {
    static FOUND: OnceLock<Option<PathBuf>> = OnceLock::new();
    FOUND
        .get_or_init(|| {
            let mut candidates: Vec<PathBuf> = Vec::new();
            for var in ["LARP_LATEWARP_PATH", "LARP_DLSS_PATH", "LARP_STREAMLINE_DIR"] {
                if let Ok(val) = std::env::var(var) {
                    let trimmed = val.trim();
                    if !trimmed.is_empty() {
                        candidates.push(PathBuf::from(trimmed));
                    }
                }
            }
            if let Ok(exe) = std::env::current_exe()
                && let Some(dir) = exe.parent()
            {
                candidates.push(dir.to_path_buf());
                candidates.push(dir.join("dlss"));
                candidates.push(dir.join("streamline"));
            }
            for dir in &candidates {
                let dll = dir.join("nvngx_latewarp.dll");
                if dll.is_file() {
                    return Some(dll);
                }
            }
            let ota_root = Path::new(r"C:\ProgramData\NVIDIA\NGX\models\latewarp");
            if let Some(found) = find_file_recursive(ota_root, "nvngx_latewarp.dll", 4) {
                return Some(found);
            }
            None
        })
        .clone()
}

fn find_file_recursive(dir: &Path, target: &str, max_depth: usize) -> Option<PathBuf> {
    if max_depth == 0 || !dir.is_dir() {
        return None;
    }
    let entries = std::fs::read_dir(dir).ok()?;
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_file()
            && p.file_name()
                .is_some_and(|n| n.to_string_lossy().eq_ignore_ascii_case(target))
        {
            return Some(p);
        }
        if p.is_dir()
            && let Some(hit) = find_file_recursive(&p, target, max_depth - 1)
        {
            return Some(hit);
        }
    }
    None
}

/// Directory containing `nvngx_latewarp.dll`, used by `dlss::prepare` to add it
/// to NGX's `CommonInfo.PathListInfo`.
pub(crate) fn latewarp_search_dir() -> Option<String> {
    latewarp_dll_path().and_then(|p| p.parent().map(|d| d.to_string_lossy().into_owned()))
}

struct NgxLatewarpState {
    params: *mut crate::dlss::Params,
    handle: *mut c_void,
    width: u32,
    height: u32,
    frame_id: u32,
    /// Stable storage for the 4 camera matrices passed by pointer to NGX Evaluate.
    mats: [[f32; 16]; 4],
    failed: bool,
}

// SAFETY: Accessed strictly under `ENGINE` mutex and `dlss::lock()`.
unsafe impl Send for NgxLatewarpState {}

impl NgxLatewarpState {
    fn new() -> Option<Self> {
        if latewarp_dll_path().is_none() {
            return None;
        }
        let ngx = crate::dlss::ngx()?;
        let _guard = crate::dlss::lock();
        let mut params = std::ptr::null_mut();
        // SAFETY: NGX core export, writes valid parameter block pointer.
        let r = unsafe { (ngx.allocate)(&mut params) };
        if !crate::dlss::succeeded(r) || params.is_null() {
            tracing::warn!(
                result = format_args!("{r:#x}"),
                "frame warp (Reflex 2): AllocateParameters failed"
            );
            return None;
        }
        tracing::info!(
            dll = %latewarp_dll_path().unwrap_or_default().display(),
            "frame warp: NVIDIA Reflex 2 NGX backend initialized (feature 15, 4-matrix gather path)"
        );
        Some(Self {
            params,
            handle: std::ptr::null_mut(),
            width: 0,
            height: 0,
            frame_id: 0,
            mats: [[0.0; 16]; 4],
            failed: false,
        })
    }

    fn release_feature(&mut self) {
        if !self.handle.is_null()
            && let Some(ngx) = crate::dlss::ngx()
        {
            let _guard = crate::dlss::lock();
            // SAFETY: handle created by `ngx.create`.
            unsafe { (ngx.release)(self.handle) };
        }
        self.handle = std::ptr::null_mut();
        self.width = 0;
        self.height = 0;
    }

    #[allow(clippy::too_many_arguments)]
    fn evaluate(
        &mut self,
        list: &ID3D12GraphicsCommandList,
        hudless: &ID3D12Resource,
        depth: &ID3D12Resource,
        output: &ID3D12Resource,
        out_size: [u32; 2],
        depth_size: [u32; 2],
        depth_inverted: bool,
        target: &View,
        rendered: &View,
    ) -> bool {
        if self.failed {
            return false;
        }
        let Some(ngx) = crate::dlss::ngx() else {
            self.failed = true;
            return false;
        };
        let _guard = crate::dlss::lock();
        let map = crate::dlss::Map {
            params: self.params,
            layout: ngx.layout,
        };

        if self.handle.is_null() || self.width != out_size[0] || self.height != out_size[1] {
            if !self.handle.is_null() {
                // SAFETY: caller ensures GPU idle on resize.
                unsafe { (ngx.release)(self.handle) };
                self.handle = std::ptr::null_mut();
            }
            map.set_u32(c"Latewarp.Output.Width", out_size[0]);
            map.set_u32(c"Latewarp.Output.Height", out_size[1]);
            let mut handle = std::ptr::null_mut();
            // SAFETY: valid command list, feature ID 15, live params.
            let r = unsafe {
                (ngx.create)(list.as_raw(), NGX_FEATURE_LATEWARP, self.params, &mut handle)
            };
            if !crate::dlss::succeeded(r) || handle.is_null() {
                tracing::warn!(
                    result = format_args!("{r:#x}"),
                    width = out_size[0],
                    height = out_size[1],
                    "frame warp (Reflex 2): CreateFeature(15) failed"
                );
                self.failed = true;
                return false;
            }
            self.handle = handle;
            self.width = out_size[0];
            self.height = out_size[1];
            tracing::info!(
                width = out_size[0],
                height = out_size[1],
                "frame warp (Reflex 2): NGX feature 15 created"
            );
        }

        // Populate the 4 row-major camera matrices and leave `Latewarp.MatrixBuffer`
        // null so `nvngx_latewarp.dll` selects Kernel D (clean single-pass gather,
        // no scatter holes or blue-noise dither) whenever rotation < 2.0 deg.
        self.mats[0] = to_f32_16(&target.from_world);
        self.mats[1] = to_f32_16(&target.to_clip);
        self.mats[2] = to_f32_16(&rendered.from_world);
        self.mats[3] = to_f32_16(&rendered.to_clip);

        map.set_resource(c"Latewarp.HudlessColor", hudless.as_raw());
        map.set_resource(c"Depth", depth.as_raw());
        map.set_resource(c"Output", output.as_raw());
        map.set_resource(c"Latewarp.Backbuffer", std::ptr::null_mut());
        map.set_resource(c"Latewarp.UIColorAlpha", std::ptr::null_mut());
        map.set_resource(c"MotionVectors", std::ptr::null_mut());
        map.set_resource(c"Latewarp.NoWarpMask", std::ptr::null_mut());
        map.set_resource(c"Latewarp.MatrixBuffer", std::ptr::null_mut());

        map.set_pointer(c"Latewarp.WorldToViewMatrix", self.mats[0].as_ptr().cast());
        map.set_pointer(c"Latewarp.ViewToClipMatrix", self.mats[1].as_ptr().cast());
        map.set_pointer(
            c"Latewarp.PrevRenderedWorldToViewMatrix",
            self.mats[2].as_ptr().cast(),
        );
        map.set_pointer(
            c"Latewarp.PrevRenderedViewToClipMatrix",
            self.mats[3].as_ptr().cast(),
        );

        let set_rect = |bx: &std::ffi::CStr,
                        by: &std::ffi::CStr,
                        bw: &std::ffi::CStr,
                        bh: &std::ffi::CStr,
                        w: u32,
                        h: u32| {
            map.set_u32(bx, 0);
            map.set_u32(by, 0);
            map.set_u32(bw, w);
            map.set_u32(bh, h);
        };
        set_rect(
            c"Latewarp.HudlessColor.Subrect.Base.X",
            c"Latewarp.HudlessColor.Subrect.Base.Y",
            c"Latewarp.HudlessColor.Subrect.Width",
            c"Latewarp.HudlessColor.Subrect.Height",
            out_size[0],
            out_size[1],
        );
        set_rect(
            c"Latewarp.Output.Subrect.Base.X",
            c"Latewarp.Output.Subrect.Base.Y",
            c"Latewarp.Output.Subrect.Width",
            c"Latewarp.Output.Subrect.Height",
            out_size[0],
            out_size[1],
        );
        set_rect(
            c"Latewarp.Depth.Subrect.Base.X",
            c"Latewarp.Depth.Subrect.Base.Y",
            c"Latewarp.Depth.Subrect.Width",
            c"Latewarp.Depth.Subrect.Height",
            depth_size[0],
            depth_size[1],
        );

        map.set_i32(c"Latewarp.DepthInverted", i32::from(depth_inverted));
        map.set_i32(c"Latewarp.IsRenderedFrame", 0);
        map.set_u32(c"Latewarp.EvalFlags", 0);
        map.set_u32(c"Latewarp.UsePremultiplyUIAlpha", 0);
        self.frame_id = self.frame_id.wrapping_add(1);
        map.set_u32(c"Latewarp.FrameID", self.frame_id);

        // SAFETY: inputs in NON_PIXEL_SHADER_RESOURCE, output in UNORDERED_ACCESS,
        // `self.mats` lives throughout the evaluate call.
        let r = unsafe { (ngx.evaluate)(list.as_raw(), self.handle, self.params, std::ptr::null()) };
        if !crate::dlss::succeeded(r) {
            tracing::warn!(
                result = format_args!("{r:#x}"),
                "frame warp (Reflex 2): EvaluateFeature failed"
            );
            self.failed = true;
            return false;
        }
        true
    }
}

impl Drop for NgxLatewarpState {
    fn drop(&mut self) {
        self.release_feature();
        if !self.params.is_null()
            && let Some(ngx) = crate::dlss::ngx()
        {
            let _guard = crate::dlss::lock();
            // SAFETY: params allocated by `ngx.allocate`.
            unsafe { (ngx.destroy)(self.params) };
        }
    }
}

// ============================================================================
// 4. GPU Timestamp Timer & Frame Warp Engine
// ============================================================================

struct GpuTimer {
    heap: ID3D12QueryHeap,
    readback: ID3D12Resource,
    ptr: *const u64,
    freq: u64,
    has_sample: bool,
}

// SAFETY: accessed strictly under `ENGINE` mutex.
unsafe impl Send for GpuTimer {}

impl GpuTimer {
    fn new(host: &Host) -> Option<Self> {
        let freq = host.graphics_timestamp_frequency()?;
        let qdesc = D3D12_QUERY_HEAP_DESC {
            Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP,
            Count: 2,
            NodeMask: 0,
        };
        let mut heap: Option<ID3D12QueryHeap> = None;
        // SAFETY: valid device & query heap desc.
        unsafe { host.device.CreateQueryHeap(&qdesc, &mut heap) }.ok()?;
        let heap = heap?;
        let rheap = D3D12_HEAP_PROPERTIES {
            Type: D3D12_HEAP_TYPE_READBACK,
            ..Default::default()
        };
        let rdesc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: 256,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: DXGI_FORMAT_UNKNOWN,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            ..Default::default()
        };
        let mut readback: Option<ID3D12Resource> = None;
        // SAFETY: plain readback buffer creation & persistent map.
        unsafe {
            host.device.CreateCommittedResource(
                &rheap,
                D3D12_HEAP_FLAG_NONE,
                &rdesc,
                D3D12_RESOURCE_STATE_COPY_DEST,
                None,
                &mut readback,
            )
        }
        .ok()?;
        let readback = readback?;
        let mut ptr: *mut c_void = std::ptr::null_mut();
        let range = D3D12_RANGE { Begin: 0, End: 16 };
        // SAFETY: persistent readback mapping.
        unsafe { readback.Map(0, Some(&range), Some(&mut ptr)) }.ok()?;
        Some(Self {
            heap,
            readback,
            ptr: ptr.cast::<u64>(),
            freq,
            has_sample: false,
        })
    }

    fn read_last_us(&self) -> Option<u32> {
        if !self.has_sample || self.freq == 0 {
            return None;
        }
        // SAFETY: mapped readback buffer holds 2 u64 timestamps.
        let (t0, t1) = unsafe { (*self.ptr, *self.ptr.add(1)) };
        if t1 > t0 {
            let us = ((t1 - t0) as f64 * 1_000_000.0 / self.freq as f64).round() as u32;
            (us <= 50_000).then_some(us)
        } else {
            None
        }
    }

    /// How long the last timed warp waited on the card: from `at`, the card's clock at its
    /// recording, to its start (ns). `None` while it has not run, or when the two do not pair.
    fn waited_ns(&self, at: u64) -> Option<u64> {
        if !self.has_sample || self.freq == 0 {
            return None;
        }
        // SAFETY: mapped readback buffer holds 2 u64 timestamps.
        let began = unsafe { *self.ptr };
        if began <= at {
            return None;
        }
        let ns = ((began - at) as f64 * 1e9 / self.freq as f64) as u64;
        (ns < 200_000_000).then_some(ns)
    }

    unsafe fn begin(&self, list: &ID3D12GraphicsCommandList) {
        unsafe {
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, 0);
        }
    }

    unsafe fn end(&mut self, list: &ID3D12GraphicsCommandList) {
        unsafe {
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, 1);
            list.ResolveQueryData(
                &self.heap,
                D3D12_QUERY_TYPE_TIMESTAMP,
                0,
                2,
                &self.readback,
                0,
            );
        }
        self.has_sample = true;
    }
}

/// Inputs captured from `dlssfg` for a single presenting frame.
pub(crate) struct WarpFrameInputs {
    pub(crate) depth: ID3D12Resource,
    pub(crate) depth_size: [u32; 2],
    pub(crate) depth_inverted: bool,
    pub(crate) reset: bool,
    pub(crate) view: View,
    pub(crate) consumed: ConsumedInput,
}

struct FrameWarpEngine {
    ngx: Option<NgxLatewarpState>,
    ngx_tried: bool,
    output: Option<ID3D12Resource>,
    out_size: [u32; 2],
    out_fmt: DXGI_FORMAT,
    timer: Option<GpuTimer>,
    /// The card's clock when the last timed warp was recorded.
    timed_at: Option<u64>,
    frame_counter: u64,
    last_log: Option<Instant>,
}

// SAFETY: Accessed strictly under `ENGINE` mutex.
unsafe impl Send for FrameWarpEngine {}

impl FrameWarpEngine {
    fn new() -> Self {
        Self {
            ngx: None,
            ngx_tried: false,
            output: None,
            out_size: [0, 0],
            out_fmt: DXGI_FORMAT_UNKNOWN,
            timer: None,
            timed_at: None,
            frame_counter: 0,
            last_log: None,
        }
    }

    fn ensure_output(&mut self, device: &ID3D12Device, size: [u32; 2], fmt: DXGI_FORMAT) -> bool {
        if self.output.is_some() && self.out_size == size && self.out_fmt == fmt {
            return true;
        }
        self.output = None;
        let uav_fmt = uav_compatible_format(fmt);
        let heap = D3D12_HEAP_PROPERTIES {
            Type: D3D12_HEAP_TYPE_DEFAULT,
            ..Default::default()
        };
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Width: u64::from(size[0]),
            Height: size[1],
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: uav_fmt,
            SampleDesc: DXGI_SAMPLE_DESC {
                Count: 1,
                Quality: 0,
            },
            Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
            Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
            ..Default::default()
        };
        let mut out: Option<ID3D12Resource> = None;
        // SAFETY: plain UAV-capable default-heap texture creation.
        if unsafe {
            device.CreateCommittedResource(
                &heap,
                D3D12_HEAP_FLAG_NONE,
                &desc,
                D3D12_RESOURCE_STATE_COPY_SOURCE,
                None,
                &mut out,
            )
        }
        .is_err()
        {
            return false;
        }
        self.output = out;
        self.out_size = size;
        self.out_fmt = fmt;
        true
    }

    fn before_resize(&mut self) {
        if let Some(ref mut ngx) = self.ngx {
            ngx.release_feature();
        }
        self.output = None;
        self.out_size = [0, 0];
    }
}

fn engine() -> &'static Mutex<FrameWarpEngine> {
    static ENG: OnceLock<Mutex<FrameWarpEngine>> = OnceLock::new();
    ENG.get_or_init(|| Mutex::new(FrameWarpEngine::new()))
}

/// Releases resolution-dependent Frame Warp textures before swapchain resize.
pub(crate) fn before_resize() {
    if !active() {
        return;
    }
    if let Ok(mut eng) = engine().lock() {
        eng.before_resize();
    }
}

fn uav_compatible_format(fmt: DXGI_FORMAT) -> DXGI_FORMAT {
    match fmt {
        DXGI_FORMAT_R8G8B8A8_UNORM_SRGB => DXGI_FORMAT_R8G8B8A8_UNORM,
        DXGI_FORMAT_B8G8R8A8_UNORM_SRGB => DXGI_FORMAT_B8G8R8A8_UNORM,
        other => other,
    }
}

fn transition(
    res: &ID3D12Resource,
    before: D3D12_RESOURCE_STATES,
    after: D3D12_RESOURCE_STATES,
) -> D3D12_RESOURCE_BARRIER {
    D3D12_RESOURCE_BARRIER {
        Type: D3D12_RESOURCE_BARRIER_TYPE_TRANSITION,
        Flags: D3D12_RESOURCE_BARRIER_FLAG_NONE,
        Anonymous: D3D12_RESOURCE_BARRIER_0 {
            Transition: std::mem::ManuallyDrop::new(D3D12_RESOURCE_TRANSITION_BARRIER {
                pResource: unsafe { std::mem::transmute_copy(res) },
                Subresource: D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,
                StateBefore: before,
                StateAfter: after,
            }),
        },
    }
}

/// Records NVIDIA Reflex 2 Frame Warp on `list`, warping the HUDless 3D scene
/// (`hudless_tex`, in `hudless_state`, restored on exit) into a UAV output
/// texture left in `COPY_SOURCE` for the caller to copy to the swapchain back
/// buffer before HUD/UI compositing.
#[allow(clippy::too_many_arguments)]
/// The turn `plan_for_fg` foretold of a frame (its `frame_ns`, the time it was foretold at, the
/// turn), for `record_warp` of that same frame.
static PLANNED: Mutex<Option<(u64, u64, Prediction)>> = Mutex::new(None);

/// Foretells the turn of the frame `inputs` are of, as of now: the time and the turn.
fn foretell(inputs: &WarpFrameInputs) -> (u64, Prediction) {
    let now = now_ns();
    let delay_ns =
        (f32::from_bits(INPUT_DELAY_MS_BITS.load(Ordering::Relaxed)) as f64 * 1_000_000.0) as u64;

    let c = inputs.consumed;
    let mut pred = {
        let mut tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
        let reset = inputs.reset || look_locked() || c.generation != GENERATION.load(Ordering::Acquire)
            || c.first != FIRST_PERSON.load(Ordering::Relaxed) || c.vehicle != VEHICLE.load(Ordering::Relaxed);
        let (own, ahead) = tracker.own_view(&inputs.view, Some(now));
        let pred = tracker.predict(&own, c, now, delay_ns, reset, ahead);
        if TRACE.load(Ordering::Relaxed) && f32::from_bits(AHEAD_BITS.load(Ordering::Relaxed)) > 0.0 {
            let [found, by_turn, missed] = std::mem::take(&mut tracker.ahead_found);
            tracing::info!(frame_ns = c.frame_ns, ahead = ?ahead, lead_ms = tracker.ahead_lead * 1e3, found, by_turn, missed,
                nearest = ?tracker.ahead_nearest, "frame warp: drawn ahead (radians)");
        }
        pred
    };
    if !pred.reset {
        TRUSTED_NOW.store(pred.trusted, Ordering::Relaxed);
    }
    // A shift up or down uncovers the top or the bottom of the picture, which is then stretched
    // to the edge: the camera's own nod (a car on a bump, a camera that levels itself) did that
    // all the time. Only the turn to the side is shown.
    let orbit = f32::from_bits(ORBIT_BITS.load(Ordering::Relaxed)) as f64;
    if !own_pass() && pred.radius * orbit == 0.0 && shifts() {
        pred.turn[1] = 0.0;
        if !c.first && !c.vehicle {
            pred.ground = f64::from_bits(GROUND_HEIGHT_BITS.load(Ordering::Relaxed));
        }
    }
    (now, pred)
}

/// Under frame generation, before the frame's constants are set: foretells the frame's turn
/// (kept for `record_warp`) and gives the camera the warped picture will show, or `None` for a
/// frame left as rendered. DLSS-G is told that camera in place of the rendered one.
pub(crate) fn plan_for_fg(inputs: &WarpFrameInputs) -> Option<View> {
    if !fg_align_active() {
        return None;
    }
    let (now, pred) = foretell(inputs);
    let [dyaw, dpitch] = pred.turn;
    let radius = pred.radius * f32::from_bits(ORBIT_BITS.load(Ordering::Relaxed)) as f64;
    let warps = dyaw.hypot(dpitch).to_degrees() >= 0.02;
    // The camera is moved by what the ground is seen to move by: its depth says the rest.
    let side = ground_lean(&inputs.view, dyaw, pred.radius, pred.ground).side;
    *PLANNED.lock().unwrap_or_else(|e| e.into_inner()) = Some((inputs.consumed.frame_ns, now, pred));
    warps.then(|| moved_aside(warp_target(&inputs.view, dyaw, dpitch, radius, own_pass()), side))
}

pub(crate) fn record_warp(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    hudless_tex: &ID3D12Resource,
    hudless_state: D3D12_RESOURCE_STATES,
    out_size: [u32; 2],
    color_fmt: DXGI_FORMAT,
    inputs: &WarpFrameInputs,
    fg_active: bool,
) -> Option<ID3D12Resource> {
    // No target camera stands for this frame until it is warped below.
    *LAST_TARGET.lock().unwrap_or_else(|e| e.into_inner()) = None;
    LAST_LATCH.store(0, Ordering::Release);
    if mode() == Mode::Off {
        return None;
    }
    if fg_active && !WITH_FG.load(Ordering::Relaxed) {
        SKIPPED_FRAMES.fetch_add(1, Ordering::Relaxed);
        return None;
    }

    let c = inputs.consumed;
    // Under frame generation the turn was foretold before the list (`plan_for_fg`).
    let planned = PLANNED.lock().unwrap_or_else(|e| e.into_inner()).take().filter(|p| p.0 == c.frame_ns);
    let (now, pred) = match planned {
        Some((_, now, pred)) => (now, pred),
        None => foretell(inputs),
    };
    let [dyaw, dpitch] = pred.turn;
    let turn_deg = dyaw.hypot(dpitch).to_degrees();
    let age_ms = pred.age_ms;
    LAST_AGE_MS_X10.store((age_ms * 10.0).round() as u32, Ordering::Relaxed);
    LAST_WARP_DEG_X100.store((turn_deg * 100.0).round() as u32, Ordering::Relaxed);
    if TRACE.load(Ordering::Relaxed) {
        tracing::info!(frame_ns = c.frame_ns, mouse_ns = c.mouse_ts, pad_ns = c.stick_ts,
            first = c.first, vehicle = c.vehicle, observed = ?pred.observed, raw = ?pred.raw,
            applied = ?pred.turn, next_frame_residual = ?pred.error, radius = pred.radius,
            newer = pred.newer, age_ms, "frame warp: camera trace (radians)");
    }

    let orbit = f32::from_bits(ORBIT_BITS.load(Ordering::Relaxed)) as f64;
    // Our own pass turns the picture and no more: a warp that moves the camera too is NVIDIA's.
    let own = own_pass() && pred.radius * orbit == 0.0;
    probe_start(&host.device);
    let (moving, limit) = if own {
        let tracker = POSE.lock().unwrap_or_else(|e| e.into_inner());
        (tracker.turn_rate(now) != [0.0; 2], tracker.limit)
    } else {
        (false, 0.0)
    };
    // A frame handed over while the input turns the camera is warped whatever its turn is now:
    // the turn it gets is read again while it waits on the card.
    let late = own && pred.trusted && !pred.reset && moving && LATE.load(Ordering::Relaxed)
        && LATCH_LEAD_NS.load(Ordering::Relaxed) > 0;
    if !own && !c.first && !c.vehicle && pred.radius * orbit == 0.0 && shifts() && ground_follows() {
        record_ground(host, list, inputs);
    }
    if turn_deg < 0.02 && !late {
        return None;
    }

    let mut eng = engine().lock().unwrap_or_else(|e| e.into_inner());
    if !own {
        if !eng.ngx_tried {
            eng.ngx_tried = true;
            eng.ngx = NgxLatewarpState::new();
            if eng.ngx.is_none() {
                NGX_FAILED.store(true, Ordering::Relaxed);
                tracing::warn!("frame warp: NVIDIA's runtime could not be had (nvngx_latewarp.dll in dlss/ or streamline/, an RTX card); no warp this run unless frame_warp_pass is own");
                println!("frame warp     NVIDIA's runtime could not be had; no warp this run unless frame_warp_pass is own");
            }
        }
        if eng.ngx.is_none() {
            return None;
        }
    }
    if !eng.ensure_output(&host.device, out_size, color_fmt) {
        return None;
    }
    let output = eng.output.as_ref()?.clone();

    let orbit = f32::from_bits(ORBIT_BITS.load(Ordering::Relaxed)) as f64;
    // A shift needs neither NVIDIA's warp nor a margin: every line of it is the picture's own.
    let shift = !own && pred.radius * orbit == 0.0 && shifts();
    let target_view = warp_target(&inputs.view, dyaw, dpitch, pred.radius * orbit, own);
    let lean = if shift { ground_lean(&inputs.view, dyaw, pred.radius, pred.ground) } else { Lean::default() };

    eng.frame_counter = eng.frame_counter.wrapping_add(1);
    if eng.timer.is_none() {
        eng.timer = GpuTimer::new(host);
    }
    if let Some(ref timer) = eng.timer
        && let Some(us) = timer.read_last_us()
    {
        LAST_GPU_US.store(us, Ordering::Relaxed);
    }
    let time_this = eng.frame_counter % 8 == 1 && eng.timer.is_some();
    if time_this {
        if let Some(timer) = eng.timer.as_ref()
            && let Some(at) = eng.timed_at
            && let Some(ns) = timer.waited_ns(at)
        {
            note_latch_wait(ns);
        }
        eng.timed_at = host.queue_clock(crate::queues::GRAPHICS).map(|(card, _)| card);
    }

    let src_needs_barrier = hudless_state != D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;
    // SAFETY: valid open graphics command list, live resources, states restored before return.
    unsafe {
        let mut pre = Vec::with_capacity(2);
        if src_needs_barrier {
            pre.push(transition(
                hudless_tex,
                hudless_state,
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
            ));
        }
        pre.push(transition(
            &output,
            D3D12_RESOURCE_STATE_COPY_SOURCE,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
        ));
        list.ResourceBarrier(&pre);

        if time_this && let Some(ref timer) = eng.timer {
            timer.begin(list);
        }
    }

    // With a mirrored margin around the picture and the depth (see section 5), the
    // warp has something other than the repeated edge line to bring in at the edges.
    let mut latch_tag = 0;
    let mut held = false;
    let ok = if own {
        let frame = LatchFrame {
            tag: 0,
            made_ns: now,
            generation: c.generation,
            view: inputs.view,
            turn: [dyaw, dpitch],
            limit,
            before: [0.0; 2],
            before_ns: 0,
            extra: [0.0; 2],
            seq: 0,
            slot: 0,
            late,
        };
        match latch_begin(host, list, frame) {
            Some((tag, latch_va)) => {
                latch_tag = tag;
                let back = to_f32_16(&target_view.clip_to_clip_of(&inputs.view));
                record_turn(host, list, hudless_tex, &output, out_size, color_fmt, &back, tag, latch_va)
            }
            None => false,
        }
    } else if shift {
        let back = to_f32_16(&target_view.clip_to_clip_of(&inputs.view));
        held = record_shift(host, list, hudless_tex, &output, out_size, color_fmt, &back, lean);
        held
    } else {
    let padded =
        record_padded_inputs(host, list, hudless_tex, &inputs.depth, out_size, inputs.depth_size, color_fmt);
    let ok = eng.ngx.as_mut().is_some_and(|ngx| match &padded {
        Some(p) => ngx.evaluate(
            list,
            &p.color,
            &p.depth,
            &p.out,
            p.size,
            p.depth_size,
            inputs.depth_inverted,
            &padded_view(&target_view, p.scale),
            &padded_view(&inputs.view, p.scale),
        ),
        None => ngx.evaluate(
            list,
            hudless_tex,
            &inputs.depth,
            &output,
            out_size,
            inputs.depth_size,
            inputs.depth_inverted,
            &target_view,
            &inputs.view,
        ),
    });
    if ok && let Some(p) = &padded {
        // A warp that moves the camera too is not one mapping of the picture: it is copied as it is.
        let turns = pred.radius * orbit == 0.0;
        held = turns && {
            let back = to_f32_16(&target_view.clip_to_clip_of(&inputs.view));
            record_held_output(host, list, p, &output, out_size, color_fmt, &back)
        };
        if !held {
            record_padded_output(list, p, &output, out_size);
        }
    }
    ok
    };

    // SAFETY: restore states so caller finds `hudless_tex` in `hudless_state` and `output` in `COPY_SOURCE`.
    unsafe {
        if time_this && let Some(ref mut timer) = eng.timer {
            timer.end(list);
        }
        let mut post = Vec::with_capacity(2);
        post.push(transition(
            &output,
            D3D12_RESOURCE_STATE_UNORDERED_ACCESS,
            D3D12_RESOURCE_STATE_COPY_SOURCE,
        ));
        if src_needs_barrier {
            post.push(transition(
                hudless_tex,
                D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE,
                hudless_state,
            ));
        }
        list.ResourceBarrier(&post);
    }

    if !ok {
        SKIPPED_FRAMES.fetch_add(1, Ordering::Relaxed);
        return None;
    }

    ACTIVE_BACKEND.store(1, Ordering::Relaxed);
    let warped = WARPED_FRAMES.fetch_add(1, Ordering::Relaxed) + 1;
    let should_log = eng
        .last_log
        .is_none_or(|t| t.elapsed() >= std::time::Duration::from_secs(5));
    if should_log {
        eng.last_log = Some(Instant::now());
        tracing::info!(
            gpu_us = LAST_GPU_US.load(Ordering::Relaxed),
            age_ms = format_args!("{age_ms:.1}"),
            warp_deg = format_args!("{turn_deg:.2}"),
            warped,
            first_person = FIRST_PERSON.load(Ordering::Relaxed),
            own,
            late,
            push_starts = PUSHED.swap(0, Ordering::Relaxed),
            waits_ms = format_args!("{:.1}", LATCH_WAIT_NS.load(Ordering::Relaxed) as f64 * 1e-6),
            late_read_ms = format_args!("{:.1}", LATCH_LEAD_NS.load(Ordering::Relaxed) as f64 * 1e-6),
            pivot_m = format_args!("{:.2}", pred.radius),
            ground_m = format_args!("{:.2}", pred.ground),
            "frame warp (Reflex 2): telemetry"
        );
    }

    LAST_LATCH.store(latch_tag, Ordering::Release);
    LAST_HELD.store(held, Ordering::Release);
    *LAST_LEAN.lock().unwrap_or_else(|e| e.into_inner()) = lean.constants();
    *LAST_TARGET.lock().unwrap_or_else(|e| e.into_inner()) = Some(target_view);
    Some(output)
}

// ---------------------------------------------------------------------------
// DLSS-G bidirectional distortion field (Frame Warp together with frame generation)
// ---------------------------------------------------------------------------
//
// With `LARP_FRAME_WARP_WITH_FG=1` the HUD-less picture and the back buffer DLSS-G
// gets are warped, while the depth, the motion vectors and the camera constants it
// gets are those of the rendered view. Streamline has an input for that case,
// `kBufferTypeBidirectionalDistortionField`: RG is the displacement from a
// distorted (warped) pixel to its undistorted one, BA the displacement from an
// undistorted pixel to its distorted one, in UV. This pass writes it at half the
// window's size from the frame's depth and the rendered and target cameras.
//
// `LARP_FRAME_WARP_FG_FIELD=0` turns it off (the build then behaves as upstream).
// `LARP_FRAME_WARP_FG_FIELD_UNITS=mvec` writes the displacements in the motion
// vector buffer's own units (UV over `mvecScale`) instead of UV.

/// The warp's target camera of the frame `record_warp` last warped on this thread's
/// list; taken by `record_distortion_field`.
static LAST_TARGET: Mutex<Option<View>> = Mutex::new(None);
/// The tag of that frame's camera on the card when our own pass warped it (0: none).
static LAST_LATCH: AtomicU32 = AtomicU32::new(0);
/// Whether that frame's warp was held at the picture's edges (section 5).
static LAST_HELD: AtomicBool = AtomicBool::new(false);
/// What its ground was shifted by beside the rest ([`Lean::constants`]).
static LAST_LEAN: Mutex<[f32; 2]> = Mutex::new([0.0; 2]);
static FIELD_REFUSED: AtomicBool = AtomicBool::new(false);
static FIELD_TAGGED: AtomicU64 = AtomicU64::new(0);
static FIELD_WARPED: AtomicU64 = AtomicU64::new(0);

/// (on, in motion vector units).
fn fg_field_settings() -> (bool, bool) {
    static SET: OnceLock<(bool, bool)> = OnceLock::new();
    *SET.get_or_init(|| {
        let on = std::env::var("LARP_FRAME_WARP_FG_FIELD")
            .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
            .unwrap_or(true);
        let mvec = std::env::var("LARP_FRAME_WARP_FG_FIELD_UNITS").is_ok_and(|v| v.trim().eq_ignore_ascii_case("mvec"));
        tracing::info!(
            on,
            units = if mvec { "mvec" } else { "uv" },
            "frame warp: DLSS-G distortion field (LARP_FRAME_WARP_FG_FIELD, LARP_FRAME_WARP_FG_FIELD_UNITS)"
        );
        (on, mvec)
    })
}

/// Whether frames warped under frame generation also get a distortion field.
pub(crate) fn fg_field_active() -> bool {
    with_fg_active() && fg_field_settings().0 && !FIELD_REFUSED.load(Ordering::Relaxed)
}

/// Streamline refused a tag set with the field in it: no more fields this run.
pub(crate) fn fg_field_refused() {
    if !FIELD_REFUSED.swap(true, Ordering::Relaxed) {
        tracing::warn!("frame warp: Streamline refused the distortion field tag; the field is off for this run");
    }
}

const FIELD_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    row_major float4x4 g_rendered_to_target;
    float2 g_inv_size;
    float2 g_depth_size;
    float2 g_scale;
    uint g_zero;
    uint g_latch;
};
Texture2D<float> g_depth : register(t0);
RWTexture2D<float4> g_field : register(u0);
static float4 g_rows[4];

// Where an undistorted (rendered) pixel is shown after the warp.
float2 forward(float2 uv) {
    int2 p = clamp(int2(uv * g_depth_size), int2(0, 0), int2(g_depth_size) - int2(1, 1));
    float d = g_depth.Load(int3(p, 0));
    float4 c = (uv.x * 2.0 - 1.0) * g_rows[0] + (1.0 - uv.y * 2.0) * g_rows[1] + d * g_rows[2] + g_rows[3];
    if (c.w <= 1e-6) {
        return uv;
    }
    return float2(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    if (g_zero != 0u) {
        g_field[id.xy] = float4(0.0, 0.0, 0.0, 0.0);
        return;
    }
    g_rows[0] = g_rendered_to_target[0];
    g_rows[1] = g_rendered_to_target[1];
    g_rows[2] = g_rendered_to_target[2];
    g_rows[3] = g_rendered_to_target[3];
    // A frame our own pass warped: the camera it was run with, as the card had it then.
    if (g_latch != 0u) {
        Slot s = g_slots[g_at & 3u];
        if (s.tag == g_latch && s.seq == s.seq_again && s.seq != 0u) {
            g_rows[0] = s.forth[0];
            g_rows[1] = s.forth[1];
            g_rows[2] = s.forth[2];
            g_rows[3] = s.forth[3];
        }
    }
    float2 uv = (float2(id.xy) + 0.5) * g_inv_size;
    float2 ba = forward(uv) - uv;
    // The inverse: a first guess, then two rounds of fixed-point refinement.
    float2 s = uv - ba;
    s -= forward(s) - uv;
    s -= forward(s) - uv;
    float2 rg = s - uv;
    // Nothing moves by more than a tenth of the screen; such a value is a bad depth.
    rg = clamp(rg, -0.1, 0.1);
    ba = clamp(ba, -0.1, 0.1);
    g_field[id.xy] = float4(rg * g_scale, ba * g_scale);
}
"#;

#[repr(C)]
struct FieldCb {
    rendered_to_target: [f32; 16],
    inv_size: [f32; 2],
    depth_size: [f32; 2],
    scale: [f32; 2],
    zero: u32,
    latch: u32,
}

const FIELD_SLOTS: u32 = 64;
const FIELD_FORMAT: DXGI_FORMAT = DXGI_FORMAT_R16G16B16A16_FLOAT;
const FIELD_REST: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;

struct FieldPass {
    root: ID3D12RootSignature,
    pso: ID3D12PipelineState,
    heap: ID3D12DescriptorHeap,
    cpu_base: usize,
    gpu_base: u64,
    step: u32,
    next_slot: u32,
    field: Option<ID3D12Resource>,
    size: [u32; 2],
    last_log: Option<Instant>,
}

// SAFETY: accessed strictly under the `field_pass` mutex.
unsafe impl Send for FieldPass {}

impl FieldPass {
    fn new(device: &ID3D12Device, hlsl: &str) -> windows::core::Result<Self> {
        Self::with(device, hlsl, 1, 1, (size_of::<FieldCb>() / 4) as u32)
    }

    /// A pass that reads `srvs` textures (t0..) and writes `uavs` (u0..), with `constants`
    /// 32-bit constants at b0; a ring slot of its heap is `srvs + uavs` descriptors.
    fn with(device: &ID3D12Device, hlsl: &str, srvs: u32, uavs: u32, constants: u32) -> windows::core::Result<Self> {
        use windows::Win32::Graphics::Direct3D::ID3DBlob;
        let ranges = [
            D3D12_DESCRIPTOR_RANGE {
                RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV,
                NumDescriptors: srvs,
                BaseShaderRegister: 0,
                RegisterSpace: 0,
                OffsetInDescriptorsFromTableStart: 0,
            },
            D3D12_DESCRIPTOR_RANGE {
                RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_UAV,
                NumDescriptors: uavs,
                BaseShaderRegister: 0,
                RegisterSpace: 0,
                OffsetInDescriptorsFromTableStart: srvs,
            },
        ];
        let params = [
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    Constants: D3D12_ROOT_CONSTANTS {
                        ShaderRegister: 0,
                        RegisterSpace: 0,
                        Num32BitValues: constants,
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE {
                        NumDescriptorRanges: ranges.len() as u32,
                        pDescriptorRanges: ranges.as_ptr(),
                    },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            // The cameras read on the card's clock (section 6), for the shaders that read them.
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_CBV,
                Anonymous: D3D12_ROOT_PARAMETER_0 {
                    Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: 1, RegisterSpace: 0 },
                },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
        ];
        // Past the picture's edges its mirror image is read (our own pass).
        let samplers = [D3D12_STATIC_SAMPLER_DESC {
            Filter: D3D12_FILTER_MIN_MAG_LINEAR_MIP_POINT,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_MIRROR,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_MIRROR,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_MIRROR,
            MipLODBias: 0.0,
            MaxAnisotropy: 1,
            ComparisonFunc: D3D12_COMPARISON_FUNC_NEVER,
            BorderColor: D3D12_STATIC_BORDER_COLOR_OPAQUE_BLACK,
            MinLOD: 0.0,
            MaxLOD: D3D12_FLOAT32_MAX,
            ShaderRegister: 0,
            RegisterSpace: 0,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        }];
        let rs_desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: samplers.len() as u32,
            pStaticSamplers: samplers.as_ptr(),
            Flags: D3D12_ROOT_SIGNATURE_FLAG_NONE,
        };
        let mut rs_blob: Option<ID3DBlob> = None;
        // SAFETY: a valid root signature description; out pointer ours.
        unsafe { D3D12SerializeRootSignature(&rs_desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut rs_blob, None)? };
        let rs_blob = rs_blob.ok_or_else(windows::core::Error::empty)?;
        // SAFETY: the blob's own bytes.
        let root: ID3D12RootSignature = unsafe {
            let bytes = std::slice::from_raw_parts(rs_blob.GetBufferPointer().cast::<u8>(), rs_blob.GetBufferSize());
            device.CreateRootSignature(0, bytes)?
        };
        let code = crate::host::compile(hlsl, windows::core::s!("main"), windows::core::s!("cs_5_1"))?;
        let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
            pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())),
            CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
            ..Default::default()
        };
        // SAFETY: the root signature and the bytecode live through the call.
        let pso: windows::core::Result<ID3D12PipelineState> = unsafe { device.CreateComputePipelineState(&desc) };
        // SAFETY: the description's own reference, dropped once.
        unsafe { std::mem::ManuallyDrop::drop(&mut desc.pRootSignature) };
        let pso = pso?;
        let heap_desc = D3D12_DESCRIPTOR_HEAP_DESC {
            Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV,
            NumDescriptors: FIELD_SLOTS * (srvs + uavs),
            Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE,
            NodeMask: 0,
        };
        // SAFETY: plain descriptor heap creation.
        let heap: ID3D12DescriptorHeap = unsafe { device.CreateDescriptorHeap(&heap_desc)? };
        // SAFETY: the heap's own handles.
        let (cpu_base, gpu_base, step) = unsafe {
            (
                heap.GetCPUDescriptorHandleForHeapStart().ptr,
                heap.GetGPUDescriptorHandleForHeapStart().ptr,
                device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV),
            )
        };
        Ok(Self { root, pso, heap, cpu_base, gpu_base, step, next_slot: 0, field: None, size: [0, 0], last_log: None })
    }

    fn ensure_field(&mut self, device: &ID3D12Device, size: [u32; 2]) -> Option<ID3D12Resource> {
        if self.size == size
            && let Some(field) = &self.field
        {
            return Some(field.clone());
        }
        // Lists that read the old one hold their own reference (`dlssfg` retires it).
        self.field = None;
        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
        let desc = D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Width: u64::from(size[0]),
            Height: size[1],
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: FIELD_FORMAT,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
            Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
            ..Default::default()
        };
        let mut made: Option<ID3D12Resource> = None;
        // SAFETY: plain UAV-capable default-heap texture creation.
        if let Err(e) = unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, FIELD_REST, None, &mut made) } {
            tracing::warn!(error = %e, width = size[0], height = size[1], "frame warp: the distortion field texture was not made");
            return None;
        }
        self.field = made;
        self.size = size;
        self.field.clone()
    }
}

struct FieldState {
    pass: Option<FieldPass>,
    failed: bool,
}

fn field_pass() -> &'static Mutex<FieldState> {
    static PASS: OnceLock<Mutex<FieldState>> = OnceLock::new();
    PASS.get_or_init(|| Mutex::new(FieldState { pass: None, failed: false }))
}

fn field_depth_srv(fmt: DXGI_FORMAT) -> DXGI_FORMAT {
    match fmt {
        DXGI_FORMAT_D32_FLOAT | DXGI_FORMAT_R32_TYPELESS => DXGI_FORMAT_R32_FLOAT,
        DXGI_FORMAT_D32_FLOAT_S8X24_UINT | DXGI_FORMAT_R32G8X24_TYPELESS => DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS,
        DXGI_FORMAT_D24_UNORM_S8_UINT | DXGI_FORMAT_R24G8_TYPELESS => DXGI_FORMAT_R24_UNORM_X8_TYPELESS,
        DXGI_FORMAT_D16_UNORM | DXGI_FORMAT_R16_TYPELESS => DXGI_FORMAT_R16_UNORM,
        other => other,
    }
}

/// Records the distortion field of the frame `record_warp` was just asked to warp
/// on `list`: the mapping between `rendered` and the warp's target camera, or zeros
/// when that frame was not warped. `depth` is the frame's depth copy in its state of
/// rest (`NON_PIXEL_SHADER_RESOURCE`), `depth_size` the part of it the frame uses.
/// The texture comes back in that same state of rest, to be tagged on `list`.
pub(crate) fn record_distortion_field(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    depth: &ID3D12Resource,
    depth_size: [u32; 2],
    window: [u32; 2],
    rendered: &View,
    mvec_scale: [f32; 2],
) -> Option<ID3D12Resource> {
    let target = LAST_TARGET.lock().unwrap_or_else(|e| e.into_inner()).take();
    let latch_tag = LAST_LATCH.swap(0, Ordering::AcqRel);
    if !fg_field_active() {
        return None;
    }
    let mut state = field_pass().lock().unwrap_or_else(|e| e.into_inner());
    if state.failed {
        return None;
    }
    if state.pass.is_none() {
        match FieldPass::new(&host.device, &[LATCH_HLSL, FIELD_HLSL].concat()) {
            Ok(pass) => state.pass = Some(pass),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the distortion field pass was not made; no field this run");
                state.failed = true;
                return None;
            }
        }
    }
    let Some(latch_va) = latch_snap(&host.device) else {
        tracing::warn!("frame warp: no buffer for the cameras read on the card; no distortion field this run");
        state.failed = true;
        return None;
    };
    let pass = state.pass.as_mut()?;
    let size = [(window[0] / 2).max(1), (window[1] / 2).max(1)];
    let field = pass.ensure_field(&host.device, size)?;

    let mvec = fg_field_settings().1;
    let scale = if mvec {
        let inv = |s: f32| if s.is_finite() && s.abs() > 1e-12 { 1.0 / s } else { 1.0 };
        [inv(mvec_scale[0]), inv(mvec_scale[1])]
    } else {
        [1.0, 1.0]
    };
    let mut cb = FieldCb {
        rendered_to_target: [0.0; 16],
        inv_size: [1.0 / size[0] as f32, 1.0 / size[1] as f32],
        depth_size: [depth_size[0].max(1) as f32, depth_size[1].max(1) as f32],
        scale,
        zero: 1,
        latch: 0,
    };
    if let Some(target) = target.as_ref() {
        cb.rendered_to_target = to_f32_16(&rendered.clip_to_clip_of(target));
        cb.zero = 0;
        cb.latch = latch_tag;
    }

    let slot = pass.next_slot % FIELD_SLOTS;
    pass.next_slot = pass.next_slot.wrapping_add(1);
    let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
    let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
    // SAFETY: a live texture of ours.
    let depth_fmt = unsafe { depth.GetDesc() }.Format;
    let srv_depth = D3D12_SHADER_RESOURCE_VIEW_DESC {
        Format: field_depth_srv(depth_fmt),
        ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
        Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
        Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
    };
    let uav_field = D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: FIELD_FORMAT,
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
    };
    // SAFETY: an open list of ours; live resources; descriptors of a ring slot of our
    // own heap; the field is left in its state of rest.
    unsafe {
        host.device.CreateShaderResourceView(depth, Some(&srv_depth), cpu(0));
        host.device.CreateUnorderedAccessView(&field, None, Some(&uav_field), cpu(1));
        list.ResourceBarrier(&[transition(&field, FIELD_REST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetComputeRoot32BitConstants(0, (size_of::<FieldCb>() / 4) as u32, (&raw const cb).cast(), 0);
        list.SetComputeRootDescriptorTable(1, gpu);
        list.SetComputeRootConstantBufferView(2, latch_va);
        list.SetPipelineState(&pass.pso);
        list.Dispatch(size[0].div_ceil(8), size[1].div_ceil(8), 1);
        list.ResourceBarrier(&[transition(&field, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, FIELD_REST)]);
    }

    let tagged = FIELD_TAGGED.fetch_add(1, Ordering::Relaxed) + 1;
    let warped = FIELD_WARPED.fetch_add(u64::from(target.is_some()), Ordering::Relaxed) + u64::from(target.is_some());
    if pass.last_log.is_none_or(|t| t.elapsed() >= std::time::Duration::from_secs(10)) {
        pass.last_log = Some(Instant::now());
        tracing::info!(
            fields = tagged,
            with_warp = warped,
            width = size[0],
            height = size[1],
            depth_format = depth_fmt.0,
            units = if mvec { "mvec" } else { "uv" },
            mvec_scale = format_args!("{} {}", mvec_scale[0], mvec_scale[1]),
            "frame warp: DLSS-G distortion field"
        );
    }
    Some(field)
}

// ---------------------------------------------------------------------------
// Frame generation's inputs in line with the warp
// ---------------------------------------------------------------------------
//
// The distortion field above leaves DLSS-G with a picture of one camera and a depth,
// motion vectors and camera constants of another, and the warp differs from frame to
// frame: what it generates between two frames then does not carry the change of the
// warp in even steps, and a warp that starts while the title's camera still stands
// (stick start) has no motion of the title's to go with at all.
//
// So with NVIDIA's warp, DLSS-G gets everything as of the warped camera: that camera
// in its constants (`plan_for_fg`, asked before they are set), and here the depth
// seen from it and motion vectors from the warped picture to the warped picture of
// the frame before. To DLSS-G the warp is then a turn of the camera like any other,
// and the generated frames step evenly through it. No distortion field is tagged.
//
// A motion vector times `mvecScale` is taken as Streamline has it: from a pixel to
// where it was in the frame before, in UV. `LARP_FRAME_WARP_FG_ALIGN=0` turns this
// off (the distortion field is used again). Our own pass keeps the field: its camera
// is read on the card after the constants are set.

static ALIGN_FAILED: AtomicBool = AtomicBool::new(false);

fn fg_align_setting() -> bool {
    static SET: OnceLock<bool> = OnceLock::new();
    *SET.get_or_init(|| {
        let on = std::env::var("LARP_FRAME_WARP_FG_ALIGN")
            .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
            .unwrap_or(true);
        tracing::info!(on, "frame warp: frame generation's inputs in line with the warp (LARP_FRAME_WARP_FG_ALIGN)");
        on
    })
}

/// Whether frames warped under frame generation go to DLSS-G with their depth, motion vectors
/// and camera brought to the warped camera (and without a distortion field).
pub(crate) fn fg_align_active() -> bool {
    with_fg_active() && !own_pass() && fg_align_setting() && !ALIGN_FAILED.load(Ordering::Relaxed)
}

fn align_failed(why: &str) {
    if !ALIGN_FAILED.swap(true, Ordering::Relaxed) {
        tracing::warn!(why, "frame warp: frame generation's inputs are not brought in line with the warp this run; the distortion field is used");
        println!("frame warp     frame generation's inputs not in line with the warp this run ({why})");
    }
}

/// Whether the dark strip under a car moves with the car for frame generation
/// (`LARP_FRAME_WARP_CAR_SHADOW`, 0 for no; yes by default). The title's vectors there are the
/// road's, which streams past below a shadow that stays with its car: DLSS-G carried the shadow
/// along with the road in the frames it makes. After @c0ldpiston's fix for AMD's generator
/// (VODKA #1604), which finds the car by the same stencil.
fn car_shadow() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var("LARP_FRAME_WARP_CAR_SHADOW")
            .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
            .unwrap_or(true);
        tracing::info!(on, "frame warp: the shadow under a car moves with it for frame generation (LARP_FRAME_WARP_CAR_SHADOW)");
        on
    })
}

/// How a picture of `format` holds its light: 0 about a power of 2.2, 1 PQ, 2 as it is.
fn light_kind(format: DXGI_FORMAT) -> f32 {
    match format {
        DXGI_FORMAT_R10G10B10A2_UNORM => 1.0,
        DXGI_FORMAT_R16G16B16A16_FLOAT | DXGI_FORMAT_R8G8B8A8_UNORM_SRGB | DXGI_FORMAT_B8G8R8A8_UNORM_SRGB => 2.0,
        _ => 0.0,
    }
}

const ALIGN_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    row_major float4x4 g_now;
    row_major float4x4 g_before;
    float2 g_depth_size;
    float2 g_vec_size;
    float2 g_mvec_scale;
    // Not 0: this frame's warp, and the one before's, was held at the edges.
    float2 g_held;
    // The pixels a metre takes up a metre away (0: no car's shadow is looked for), one over the
    // distance from the depth (times y, plus z), and how the picture holds its light.
    float4 g_car;
    float2 g_picture_size;
    // What the ground was shifted by beside the rest (`Lean`), this frame and the one before.
    float2 g_lean;
    float2 g_lean_before;
    float2 g_unused;
};
Texture2D<float> g_depth : register(t0);
Texture2D<float2> g_vectors : register(t1);
Texture2D<uint2> g_kinds : register(t2);    // the title's stencil, in green
Texture2D<float4> g_picture : register(t3); // the frame as rendered
RWTexture2D<float> g_depth_out : register(u0);
RWTexture2D<float2> g_vectors_out : register(u1);

// Past the picture's edges the warp shows its mirror image (section 5).
float2 mirrored(float2 uv) {
    uv = abs(uv);
    return 1.0 - abs(1.0 - uv);
}

float depth_at(float2 uv) {
    int2 p = clamp(int2(mirrored(uv) * g_depth_size), int2(0, 0), int2(g_depth_size) - int2(1, 1));
    return g_depth.Load(int3(p, 0));
}

float4 through(float4x4 m, float2 uv, float d) {
    return (uv.x * 2.0 - 1.0) * m[0] + (1.0 - uv.y * 2.0) * m[1] + d * m[2] + m[3];
}

// Where a rendered pixel is shown after the warp `m`.
float2 shown(float4x4 m, float2 uv, float d) {
    float4 c = through(m, uv, d);
    if (c.w <= 1e-6) {
        return uv;
    }
    return float2(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
}

// The rendered pixel this frame's warp shows at `q`: a first guess, then two rounds of
// fixed-point refinement. Nothing moves by more than a tenth of the screen.
float2 source(float2 q) {
    if (g_held.x != 0.0) {
        return held_source(turn_back(g_now), q, g_lean);
    }
    float2 s = q - (shown(g_now, q, depth_at(q)) - q);
    s -= shown(g_now, s, depth_at(s)) - q;
    s -= shown(g_now, s, depth_at(s)) - q;
    return q + clamp(s - q, -0.1, 0.1);
}

bool car_at(int2 p) {
    return (g_kinds.Load(int3(p, 0)).g & 7u) == 2u;
}

float away_at(int2 p) {
    return 1.0 / max(g_depth.Load(int3(p, 0)) * g_car.y + g_car.z, 1e-6);
}

float3 light_of(float3 c) {
    if (g_car.w == 1.0) {
        float3 e = pow(saturate(c), 1.0 / 78.84375);
        return pow(max(e - 0.8359375, 0.0) / (18.8515625 - 18.6875 * e), 1.0 / 0.1593017578125);
    }
    return g_car.w == 2.0 ? max(c, 0.0) : pow(saturate(c), 2.2);
}

// The light of the picture around a pixel of the depth, over the grain of the asphalt.
float light_at(int2 p) {
    int2 at = int2((float2(p) + 0.5) / g_depth_size * g_picture_size);
    int2 last = int2(g_picture_size) - 1;
    float3 sum = light_of(g_picture.Load(int3(clamp(at, int2(0, 0), last), 0)).rgb);
    sum += light_of(g_picture.Load(int3(clamp(at + int2(2, 1), int2(0, 0), last), 0)).rgb);
    sum += light_of(g_picture.Load(int3(clamp(at + int2(-1, 2), int2(0, 0), last), 0)).rgb);
    sum += light_of(g_picture.Load(int3(clamp(at + int2(-2, -1), int2(0, 0), last), 0)).rgb);
    sum += light_of(g_picture.Load(int3(clamp(at + int2(1, -2), int2(0, 0), last), 0)).rgb);
    return dot(sum, float3(0.2126, 0.7152, 0.0722)) / 5.0;
}

// A shown place's motion `moved`, or the car's where `s` is the dark strip under one.
float2 under_car(float2 s, float2 moved) {
    int2 last = int2(g_depth_size) - 1;
    int2 at = clamp(int2(s * g_depth_size), int2(0, 0), last);
    float away = away_at(at);
    float metre = g_car.x / away;
    if (metre < 12.0 || car_at(at)) {
        return moved;
    }
    // The car right above: no part of one is so thin that four looks miss it. Then its lower edge.
    float reach = min(0.8 * metre, 0.15 * g_depth_size.y);
    float up = 0.0;
    [loop] for (uint i = 1u; i <= 4u; i++) {
        int2 q = at - int2(0, int(ceil(reach * float(i) * 0.25)));
        if (q.y < 0) {
            return moved;
        }
        if (car_at(q)) {
            up = reach * float(i) * 0.25;
            break;
        }
    }
    if (up == 0.0) {
        return moved;
    }
    float below = up - reach * 0.25;
    [unroll] for (uint j = 0u; j < 3u; j++) {
        float middle = 0.5 * (below + up);
        if (car_at(at - int2(0, int(ceil(middle))))) {
            up = middle;
        } else {
            below = middle;
        }
    }
    int2 edge = at - int2(0, int(ceil(up)));
    float car_away = away_at(edge);
    if (abs(car_away - away) > 4.0) {
        return moved;
    }
    // A wheel's own turn is not the car's motion: that is read over the wheels where it can be.
    int2 body = edge;
    [unroll] for (int k = 2; k >= 1; k--) {
        int2 q = edge - int2(0, int(0.4 * float(k) * metre));
        if (q.y >= 0 && car_at(q) && abs(away_at(q) - car_away) < 2.5) {
            body = q;
            break;
        }
    }
    int2 v = clamp(int2((float2(body) + 0.5) / g_depth_size * g_vec_size), int2(0, 0), int2(g_vec_size) - 1);
    float2 with_car = g_vectors.Load(int3(v, 0)) * g_mvec_scale;
    if (length((with_car - moved) * g_vec_size) < 1.0) {
        return moved;
    }
    // Only what is dark next to the road around it: the second brightest of five places, so
    // that one white line among them does not make lit asphalt look dark.
    int2 places[5] = {
        edge + int2(0, int(1.5 * reach)), edge + int2(0, int(2.0 * reach)), edge + int2(0, int(2.5 * reach)),
        at + int2(int(2.2 * metre), 0), at - int2(int(2.2 * metre), 0)
    };
    float first = 0.0;
    float second = 0.0;
    [unroll] for (uint n = 0u; n < 5u; n++) {
        if (all(places[n] >= 0) && all(places[n] <= last) && !car_at(places[n])) {
            float light = light_at(places[n]);
            second = max(second, min(first, light));
            first = max(first, light);
        }
    }
    float dark = second > 1e-4 ? saturate((0.45 - light_at(at) / second) * 5.0) : 0.0;
    return lerp(moved, with_car, dark * (1.0 - smoothstep(0.6, 1.0, up / reach)));
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    if (all(float2(id.xy) < g_depth_size)) {
        float2 s = source((float2(id.xy) + 0.5) / g_depth_size);
        float d = depth_at(s);
        float4 c = through(g_now, s, d);
        g_depth_out[id.xy] = c.w > 1e-6 ? c.z / c.w : d;
    }
    if (all(float2(id.xy) < g_vec_size)) {
        float2 q = (float2(id.xy) + 0.5) / g_vec_size;
        float2 s = source(q);
        int2 p = clamp(int2(mirrored(s) * g_vec_size), int2(0, 0), int2(g_vec_size) - int2(1, 1));
        // Where it was in the frame before as rendered, then where that frame's warp showed it.
        float2 moved = g_vectors.Load(int3(p, 0)) * g_mvec_scale;
        if (g_car.x > 0.0) {
            moved = under_car(mirrored(s), moved);
        }
        float2 was = s + moved;
        float2 at = g_held.y != 0.0 ? held_shown(turn_of(g_before), was, g_lean_before) : shown(g_before, was, depth_at(s));
        g_vectors_out[id.xy] = (at - q) / g_mvec_scale;
    }
}
"#;

#[repr(C)]
struct AlignCb {
    now: [f32; 16],
    before: [f32; 16],
    depth_size: [f32; 2],
    vec_size: [f32; 2],
    mvec_scale: [f32; 2],
    held: [f32; 2],
    car: [f32; 4],
    picture_size: [f32; 2],
    lean: [f32; 2],
    lean_before: [f32; 2],
    unused: [f32; 2],
}

/// A frame left as rendered: clip space to itself.
const UNWARPED: [f32; 16] = [1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0];

struct AlignState {
    pass: Option<FieldPass>,
    depth: Option<ID3D12Resource>,
    vectors: Option<ID3D12Resource>,
    made_for: ([u32; 2], [u32; 2], i32),
    /// The frame before's rendered-to-target clip mapping, whether its warp was held at the
    /// edges, and what its ground was shifted by beside the rest (`None`: it was left as rendered).
    before: Option<([f32; 16], bool, [f32; 2])>,
    frames: u64,
    warped: u64,
}

// SAFETY: accessed strictly under the `align_pass` mutex.
unsafe impl Send for AlignState {}

fn align_pass() -> &'static Mutex<AlignState> {
    static PASS: OnceLock<Mutex<AlignState>> = OnceLock::new();
    PASS.get_or_init(|| {
        Mutex::new(AlignState {
            pass: None,
            depth: None,
            vectors: None,
            made_for: ([0; 2], [0; 2], 0),
            before: None,
            frames: 0,
            warped: 0,
        })
    })
}

/// The format the motion vectors are read in and the one ours are written in.
fn align_vector_formats(fmt: DXGI_FORMAT) -> Option<(DXGI_FORMAT, DXGI_FORMAT)> {
    match fmt {
        DXGI_FORMAT_R16G16_FLOAT | DXGI_FORMAT_R16G16_TYPELESS => Some((DXGI_FORMAT_R16G16_FLOAT, DXGI_FORMAT_R16G16_FLOAT)),
        DXGI_FORMAT_R32G32_FLOAT | DXGI_FORMAT_R32G32_TYPELESS => Some((DXGI_FORMAT_R32G32_FLOAT, DXGI_FORMAT_R32G32_FLOAT)),
        DXGI_FORMAT_R16G16B16A16_FLOAT | DXGI_FORMAT_R16G16B16A16_TYPELESS => {
            Some((DXGI_FORMAT_R16G16B16A16_FLOAT, DXGI_FORMAT_R16G16_FLOAT))
        }
        DXGI_FORMAT_R32G32B32A32_FLOAT | DXGI_FORMAT_R32G32B32A32_TYPELESS => {
            Some((DXGI_FORMAT_R32G32B32A32_FLOAT, DXGI_FORMAT_R32G32_FLOAT))
        }
        _ => None,
    }
}

fn align_texture(device: &ID3D12Device, size: [u32; 2], format: DXGI_FORMAT) -> Option<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0].max(1)),
        Height: size[1].max(1),
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain UAV-capable default-heap texture creation.
    if let Err(e) = unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, FIELD_REST, None, &mut made) } {
        tracing::warn!(error = %e, width = size[0], height = size[1], format = format.0,
            "frame warp: a texture for frame generation's warped inputs was not made");
        return None;
    }
    made
}

/// Records, on `list`, the depth and the motion vectors of the frame `record_warp` was just
/// asked to warp as the warped camera has them, for DLSS-G in place of the title's: the depth
/// seen from the warp's target camera, and vectors from the warped picture to the warped
/// picture of the frame before. `depth` and `vectors` are the frame's copies in their state of
/// rest (`NON_PIXEL_SHADER_RESOURCE`), `depth_size` and `vectors_size` the parts of them the
/// frame uses; ours come back in that same state, of those sizes. `None`: this frame and the
/// one before were left as rendered (the title's own are right as they are), or this is off.
/// `picture` is the frame as rendered, in `COPY_SOURCE` before and after: with it the dark strip
/// under a car gets the car's motion ([`car_shadow`]), on frames left as rendered too.
#[allow(clippy::too_many_arguments)]
pub(crate) fn record_aligned_inputs(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    depth: &ID3D12Resource,
    depth_size: [u32; 2],
    vectors: &ID3D12Resource,
    vectors_size: [u32; 2],
    rendered: &View,
    mvec_scale: [f32; 2],
    reset: bool,
    picture: &ID3D12Resource,
) -> Option<(ID3D12Resource, ID3D12Resource)> {
    if !fg_align_active() {
        return None;
    }
    let mut guard = align_pass().lock().unwrap_or_else(|e| e.into_inner());
    let state = &mut *guard;
    if reset {
        state.before = None;
    }
    if !mvec_scale.iter().all(|s| s.is_finite() && s.abs() > 1e-12) {
        align_failed("the motion vectors have no scale");
        return None;
    }
    // SAFETY: live textures of ours.
    let (depth_fmt, vectors_fmt) = unsafe { (depth.GetDesc().Format, vectors.GetDesc().Format) };
    let Some((vectors_srv, vectors_out)) = align_vector_formats(vectors_fmt) else {
        tracing::warn!(format = vectors_fmt.0, "frame warp: motion vectors of a format the warp of frame generation's inputs does not read");
        align_failed("the motion vectors' format");
        return None;
    };
    if state.pass.is_none() {
        match FieldPass::with(&host.device, &[HOLD_HLSL, ALIGN_HLSL].concat(), 4, 2, (size_of::<AlignCb>() / 4) as u32) {
            Ok(pass) => state.pass = Some(pass),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the pass for frame generation's warped inputs was not made");
                align_failed("its pass was not made");
                return None;
            }
        }
    }
    let made_for = (depth_size, vectors_size, vectors_out.0);
    if state.made_for != made_for || state.depth.is_none() || state.vectors.is_none() {
        // Lists that read the old ones hold their own references (`dlssfg` retires them).
        state.depth = align_texture(&host.device, depth_size, DXGI_FORMAT_R32_FLOAT);
        state.vectors = align_texture(&host.device, vectors_size, vectors_out);
        state.made_for = made_for;
    }
    let (Some(depth_out), Some(vectors_to)) = (state.depth.clone(), state.vectors.clone()) else {
        align_failed("its textures were not made");
        return None;
    };
    let pass = state.pass.as_mut()?;

    let target = LAST_TARGET.lock().unwrap_or_else(|e| e.into_inner()).take();
    LAST_LATCH.store(0, Ordering::Release);
    let held = LAST_HELD.swap(false, Ordering::AcqRel);
    let lean = std::mem::take(&mut *LAST_LEAN.lock().unwrap_or_else(|e| e.into_inner()));
    let now = target.as_ref().map(|target| (to_f32_16(&rendered.clip_to_clip_of(target)), held, lean));
    let before = std::mem::replace(&mut state.before, now);
    state.frames += 1;
    state.warped += u64::from(now.is_some());
    if pass.last_log.is_none_or(|t| t.elapsed() >= std::time::Duration::from_secs(10)) {
        pass.last_log = Some(Instant::now());
        tracing::info!(
            frames = state.frames,
            with_warp = state.warped,
            depth = format_args!("{}x{} format {}", depth_size[0], depth_size[1], depth_fmt.0),
            vectors = format_args!("{}x{} format {}", vectors_size[0], vectors_size[1], vectors_fmt.0),
            mvec_scale = format_args!("{} {}", mvec_scale[0], mvec_scale[1]),
            "frame warp: frame generation's inputs in line with the warp"
        );
    }
    // SAFETY: a live texture.
    let picture_desc = unsafe { picture.GetDesc() };
    let kinds = match depth_fmt {
        DXGI_FORMAT_R32G8X24_TYPELESS => Some(DXGI_FORMAT_X32_TYPELESS_G8X24_UINT),
        DXGI_FORMAT_R24G8_TYPELESS => Some(DXGI_FORMAT_X24_TYPELESS_G8_UINT),
        _ => None,
    }
    .filter(|_| car_shadow());
    let c = &rendered.to_clip;
    // The depth is what the camera's third column makes of a distance, over the fourth's.
    let car = if kinds.is_some() && c[2][3] != 0.0 && c[3][2] != 0.0 {
        [
            (0.5 * f64::from(depth_size[1]) * c[1][1].abs()) as f32,
            (1.0 / c[3][2]) as f32,
            (-c[2][2] / c[2][3] / c[3][2]) as f32,
            light_kind(picture_desc.Format),
        ]
    } else {
        [0.0; 4]
    };
    if now.is_none() && before.is_none() && car[0] == 0.0 {
        return None;
    }

    let cb = AlignCb {
        now: now.map_or(UNWARPED, |n| n.0),
        before: before.map_or(UNWARPED, |b| b.0),
        depth_size: [depth_size[0].max(1) as f32, depth_size[1].max(1) as f32],
        vec_size: [vectors_size[0].max(1) as f32, vectors_size[1].max(1) as f32],
        mvec_scale,
        held: [now, before].map(|f| f32::from(u8::from(f.is_some_and(|f| f.1)))),
        car,
        picture_size: [picture_desc.Width.max(1) as f32, picture_desc.Height.max(1) as f32],
        lean: now.map_or([0.0; 2], |n| n.2),
        lean_before: before.map_or([0.0; 2], |b| b.2),
        unused: [0.0; 2],
    };
    let slot = pass.next_slot % FIELD_SLOTS;
    pass.next_slot = pass.next_slot.wrapping_add(1);
    let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 6 + i) as usize) * (pass.step as usize) };
    let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 6) * u64::from(pass.step) };
    let srv = |format: DXGI_FORMAT| D3D12_SHADER_RESOURCE_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
        Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
        Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 {
            Texture2D: D3D12_TEX2D_SRV {
                MipLevels: 1,
                // The stencil is a depth texture's second plane.
                PlaneSlice: u32::from(matches!(format, DXGI_FORMAT_X32_TYPELESS_G8X24_UINT | DXGI_FORMAT_X24_TYPELESS_G8_UINT)),
                ..Default::default()
            },
        },
    };
    let uav = |format: DXGI_FORMAT| D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: format,
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
    };
    let across = depth_size[0].max(vectors_size[0]).max(1);
    let down = depth_size[1].max(vectors_size[1]).max(1);
    // SAFETY: an open list of ours; live resources; descriptors of a ring slot of our own heap;
    // our two textures are left in their state of rest.
    unsafe {
        host.device.CreateShaderResourceView(depth, Some(&srv(field_depth_srv(depth_fmt))), cpu(0));
        host.device.CreateShaderResourceView(vectors, Some(&srv(vectors_srv)), cpu(1));
        match kinds {
            Some(format) => host.device.CreateShaderResourceView(depth, Some(&srv(format)), cpu(2)),
            None => host.device.CreateShaderResourceView(None::<&ID3D12Resource>, Some(&srv(DXGI_FORMAT_R8G8_UINT)), cpu(2)),
        }
        host.device.CreateShaderResourceView(picture, None, cpu(3));
        host.device.CreateUnorderedAccessView(&depth_out, None, Some(&uav(DXGI_FORMAT_R32_FLOAT)), cpu(4));
        host.device.CreateUnorderedAccessView(&vectors_to, None, Some(&uav(vectors_out)), cpu(5));
        list.ResourceBarrier(&[
            transition(picture, D3D12_RESOURCE_STATE_COPY_SOURCE, FIELD_REST),
            transition(&depth_out, FIELD_REST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS),
            transition(&vectors_to, FIELD_REST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS),
        ]);
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetComputeRoot32BitConstants(0, (size_of::<AlignCb>() / 4) as u32, (&raw const cb).cast(), 0);
        list.SetComputeRootDescriptorTable(1, gpu);
        list.SetPipelineState(&pass.pso);
        list.Dispatch(across.div_ceil(8), down.div_ceil(8), 1);
        list.ResourceBarrier(&[
            transition(picture, FIELD_REST, D3D12_RESOURCE_STATE_COPY_SOURCE),
            transition(&depth_out, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, FIELD_REST),
            transition(&vectors_to, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, FIELD_REST),
        ]);
    }
    Some((depth_out, vectors_to))
}

// ============================================================================
// 5. A mirrored margin around the warp's inputs
// ============================================================================
//
// A warp moves the picture, and along the edges it moves away from there is no
// picture to take: `nvngx_latewarp.dll` repeats the edge line there, a strip of
// streaks a few pixels wide, mostly along the top and the bottom. Under frame
// generation each real frame has a different strip and DLSS-G smears between them.
//
// So the warp is given a picture and a depth with a mirrored margin around them,
// and cameras whose projections cover that wider picture; its output's middle is
// the frame. What the margin brings in is a reflection of the picture's own edge,
// not what is really there, and it has the edge's texture in place of streaks.
//
// A reflection is still seen for what it is where the ground has a pattern: it moves against
// the picture. So of the warped picture only what came from the frame itself is shown: where
// an edge is uncovered, the warp is eased off towards it, over eight times the uncovered
// strip's width, and at the edge itself the picture's own edge is shown. The picture is
// stretched there by a fifth at the most while the camera turns, and nothing in it is made up.
// Frame generation's depth and motion vectors are given the same easing (`ALIGN_HLSL`).
// `LARP_FRAME_WARP_EDGE_HOLD=0` shows the margin as before.

/// The margin on each side, in the output's pixels (`LARP_FRAME_WARP_EDGE_PAD`,
/// 0 for none; 96 by default).
fn edge_pad() -> u32 {
    static PAD: OnceLock<u32> = OnceLock::new();
    *PAD.get_or_init(|| {
        let pad = std::env::var("LARP_FRAME_WARP_EDGE_PAD")
            .ok()
            .and_then(|v| v.trim().parse::<u32>().ok())
            .map_or(96, |v| v.min(256));
        // Whole 8x8 groups on each side.
        let pad = pad / 8 * 8;
        tracing::info!(pixels = pad, "frame warp: mirrored margin around the warp's inputs (LARP_FRAME_WARP_EDGE_PAD)");
        pad
    })
}

const PAD_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    int2 g_src_size;
    int2 g_pad;
};
Texture2D<float4> g_src : register(t0);
RWTexture2D<float4> g_dst : register(u0);

int mirrored(int v, int n) {
    v = v < 0 ? -v - 1 : v;
    v = v >= n ? 2 * n - 1 - v : v;
    return clamp(v, 0, n - 1);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    int2 p = int2(id.xy) - g_pad;
    int2 s = int2(mirrored(p.x, g_src_size.x), mirrored(p.y, g_src_size.y));
    g_dst[id.xy] = g_src.Load(int3(s, 0));
}
"#;

/// Whether the warp is eased off towards an edge it uncovers (`LARP_FRAME_WARP_EDGE_HOLD`,
/// 0 for no; yes by default).
fn edge_hold() -> bool {
    static HOLD: OnceLock<bool> = OnceLock::new();
    *HOLD.get_or_init(|| {
        let on = std::env::var("LARP_FRAME_WARP_EDGE_HOLD")
            .map(|v| !matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"))
            .unwrap_or(true);
        tracing::info!(on, "frame warp: the warp is eased off towards an edge it uncovers (LARP_FRAME_WARP_EDGE_HOLD)");
        on
    })
}

/// A turn of the camera as a mapping of the picture, and the same held at the edges. A turn
/// moves a point the same way at any depth, so one 3x3 matrix says it for the whole picture.
const HOLD_HLSL: &str = r#"
float3x3 turn_rows(float4 r0, float4 r1, float4 r2, float4 r3) {
    return float3x3(r0.xyw, r1.xyw, 0.5 * r2.xyw + r3.xyw);
}

float3x3 turn_of(float4x4 m) {
    return turn_rows(m[0], m[1], m[2], m[3]);
}

// The inverse, but for its scale and sign, which `turned` takes out.
float3x3 turn_inverse(float3x3 m) {
    float3 a = cross(m[1], m[2]);
    float3 b = cross(m[2], m[0]);
    float3 c = cross(m[0], m[1]);
    float s = dot(m[0], a) < 0.0 ? -1.0 : 1.0;
    return transpose(float3x3(a, b, c)) * s;
}

float3x3 turn_back(float4x4 m) {
    return turn_inverse(turn_of(m));
}

float2 turned(float3x3 m, float2 uv) {
    float3 c = mul(float3(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 1.0), m);
    return c.z > 1e-9 ? float2(c.x / c.z * 0.5 + 0.5, 0.5 - c.y / c.z * 0.5) : uv;
}

// The ground's own way to the side in the line `y` (`Lean`): `lean` for each height below a line.
float leaning(float2 lean, float y) {
    return lean.x * max(0.0, y - lean.y);
}

// The place shown at `uv`, the ground's own way taken back; and the other way round.
float2 turned_from(float3x3 back, float2 uv, float2 lean) {
    return turned(back, uv) - float2(leaning(lean, uv.y), 0.0);
}

float2 turned_to(float3x3 forth, float2 uv, float2 lean) {
    float2 q = turned(forth, uv);
    return q + float2(leaning(lean, q.y), 0.0);
}

// How much of a strip `over` wide is taken back `away` from the edge.
float eased(float away, float over) {
    float t = saturate(1.0 - away / max(0.05, 8.0 * over));
    return over * t * t * (3.0 - 2.0 * t);
}

// What the hold takes off the place `back` reads for the shown point `q`.
float2 hold_at(float3x3 back, float2 q, float2 lean) {
    float left = max(0.0, -turned_from(back, float2(0.0, q.y), lean).x);
    float right = max(0.0, turned_from(back, float2(1.0, q.y), lean).x - 1.0);
    float top = max(0.0, -turned(back, float2(q.x, 0.0)).y);
    float bottom = max(0.0, turned(back, float2(q.x, 1.0)).y - 1.0);
    return float2(eased(1.0 - q.x, right) - eased(q.x, left), eased(1.0 - q.y, bottom) - eased(q.y, top));
}

// The point of the rendered picture shown at `q`: never outside it.
float2 held_source(float3x3 back, float2 q, float2 lean) {
    return saturate(turned_from(back, q, lean) - hold_at(back, q, lean));
}

// Where a point of the rendered picture is shown; the easing is undone in four rounds, each
// of which leaves a fifth of the error at the most.
float2 held_shown(float3x3 forth, float2 s, float2 lean) {
    float3x3 back = turn_inverse(forth);
    float2 q = turned_to(forth, s, lean);
    for (uint i = 0u; i < 4u; i++) {
        q = turned_to(forth, s + hold_at(back, q, lean), lean);
    }
    return q;
}
"#;

/// The middle of the padded warp's output, held at the edges. It reads the warped picture, not
/// the rendered one, so what the hold does not move stays as the warp made it, to the bit.
const HELD_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    float4 g_back[4];
    float2 g_inv_size;
    float2 g_size;
    uint g_pad;
    uint3 g_cb_pad;
};
Texture2D<float4> g_src : register(t0);
RWTexture2D<float4> g_out : register(u0);

float4 weights(float f) {
    return float4(f * (-0.5 + f * (1.0 - 0.5 * f)), 1.0 + f * f * (-2.5 + 1.5 * f),
        f * (0.5 + f * (2.0 - 1.5 * f)), f * f * (-0.5 + 0.5 * f));
}

// The warped picture at `pos` (its pixels), by a Catmull-Rom filter held within the four
// nearest pixels, so that no edge rings.
float4 sharp(float2 pos) {
    float2 base = floor(pos - 0.5);
    float2 f = pos - 0.5 - base;
    float4 wx = weights(f.x);
    float4 wy = weights(f.y);
    float4 sum = 0.0;
    float4 least = 1e30;
    float4 most = -1e30;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            float4 c = g_src.Load(int3(int2(base) + int2(x - 1, y - 1) + int(g_pad), 0));
            sum += c * (wx[x] * wy[y]);
            if ((x == 1 || x == 2) && (y == 1 || y == 2)) {
                least = min(least, c);
                most = max(most, c);
            }
        }
    }
    return clamp(sum, least, most);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    if (any(float2(id.xy) >= g_size)) {
        return;
    }
    float3x3 back = turn_rows(g_back[0], g_back[1], g_back[2], g_back[3]);
    float2 pos = float2(id.xy) + 0.5;
    float2 uv = pos * g_inv_size;
    float2 off = hold_at(back, uv, float2(0.0, 0.0));
    if (all(abs(off * g_size) < 0.01)) {
        g_out[id.xy] = g_src.Load(int3(int2(id.xy) + int(g_pad), 0));
        return;
    }
    // The warped picture shows the held point where the warp alone has it.
    float2 at = turned(turn_inverse(back), held_source(back, uv, float2(0.0, 0.0))) * g_size;
    g_out[id.xy] = sharp(at);
}
"#;

/// The rendered picture shifted (`shifted_view`), held at the edge the shift uncovers. Read
/// straight from the picture, once.
const SHIFT_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    float4 g_back[4];
    float2 g_inv_size;
    float2 g_size;
    float2 g_lean;
    uint2 g_unused;
};
Texture2D<float4> g_src : register(t0);
RWTexture2D<float4> g_out : register(u0);

float4 weights(float f) {
    return float4(f * (-0.5 + f * (1.0 - 0.5 * f)), 1.0 + f * f * (-2.5 + 1.5 * f),
        f * (0.5 + f * (2.0 - 1.5 * f)), f * f * (-0.5 + 0.5 * f));
}

// The picture at `pos` (its pixels), by a Catmull-Rom filter held within the four nearest
// pixels, so that no edge rings.
float4 sharp(float2 pos) {
    float2 base = floor(pos - 0.5);
    float2 f = pos - 0.5 - base;
    float4 wx = weights(f.x);
    float4 wy = weights(f.y);
    int2 last = int2(g_size) - 1;
    float4 sum = 0.0;
    float4 least = 1e30;
    float4 most = -1e30;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            float4 c = g_src.Load(int3(clamp(int2(base) + int2(x - 1, y - 1), int2(0, 0), last), 0));
            sum += c * (wx[x] * wy[y]);
            if ((x == 1 || x == 2) && (y == 1 || y == 2)) {
                least = min(least, c);
                most = max(most, c);
            }
        }
    }
    return clamp(sum, least, most);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    if (any(float2(id.xy) >= g_size)) {
        return;
    }
    float2 pos = float2(id.xy) + 0.5;
    float3x3 back = turn_rows(g_back[0], g_back[1], g_back[2], g_back[3]);
    float2 at = held_source(back, pos * g_inv_size, g_lean) * g_size;
    // A line that does not move up or down is read as it is, without the filter's rounding.
    if (abs(at.y - pos.y) < 0.01) {
        at.y = pos.y;
    }
    g_out[id.xy] = sharp(at);
}
"#;

const PAD_DEPTH_FORMAT: DXGI_FORMAT = DXGI_FORMAT_R32_FLOAT;
const PAD_REST: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;

/// What the warp reads and writes in place of the frame's own textures.
struct Padded {
    color: ID3D12Resource,
    depth: ID3D12Resource,
    /// The warp's output, in `UNORDERED_ACCESS` at rest.
    out: ID3D12Resource,
    size: [u32; 2],
    depth_size: [u32; 2],
    pad: u32,
    /// The projections' scale on x and y: the frame's part of the wider picture.
    scale: [f64; 2],
}

struct PadState {
    pass: Option<FieldPass>,
    failed: bool,
    hold: Option<FieldPass>,
    hold_failed: bool,
    shift: Option<FieldPass>,
    made: Option<Padded>,
    key: ([u32; 2], [u32; 2], DXGI_FORMAT, u32),
    /// Earlier sizes' textures: lists still in flight may read them.
    kept: Vec<ID3D12Resource>,
    said: bool,
}

// SAFETY: accessed strictly under the `pad_state` mutex.
unsafe impl Send for PadState {}

fn pad_state() -> &'static Mutex<PadState> {
    static STATE: OnceLock<Mutex<PadState>> = OnceLock::new();
    STATE.get_or_init(|| {
        Mutex::new(PadState {
            pass: None,
            failed: false,
            hold: None,
            hold_failed: false,
            shift: None,
            made: None,
            key: ([0; 2], [0; 2], DXGI_FORMAT_UNKNOWN, 0),
            kept: Vec::new(),
            said: false,
        })
    })
}

fn pad_texture(
    device: &ID3D12Device,
    size: [u32; 2],
    format: DXGI_FORMAT,
    state: D3D12_RESOURCE_STATES,
) -> Option<ID3D12Resource> {
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: u64::from(size[0]),
        Height: size[1],
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Layout: D3D12_TEXTURE_LAYOUT_UNKNOWN,
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    };
    let mut made: Option<ID3D12Resource> = None;
    // SAFETY: plain UAV-capable default-heap texture creation.
    if let Err(e) = unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, state, None, &mut made) } {
        tracing::warn!(error = %e, width = size[0], height = size[1], format = format.0, "frame warp: a margin texture was not made");
        return None;
    }
    made
}

/// The camera `view` with its projection over a picture `scale` times wider: what
/// was at the edge of the frame is at `scale` of the way to the wider picture's.
fn padded_view(view: &View, scale: [f64; 2]) -> View {
    let mut wide = *view;
    for r in 0..4 {
        wide.to_clip[r][0] *= scale[0];
        wide.to_clip[r][1] *= scale[1];
    }
    for c in 0..4 {
        wide.from_clip[0][c] /= scale[0];
        wide.from_clip[1][c] /= scale[1];
    }
    wide
}

/// Records on `list` the copies of the frame's picture and depth with a mirrored
/// margin, and gives what the warp is to read and write in their place. Both
/// sources are in `NON_PIXEL_SHADER_RESOURCE`, and so are the copies after.
/// `None` when there is no margin (the setting, or something of it was not made):
/// the warp then reads the frame's own textures, as it did.
fn record_padded_inputs(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    color: &ID3D12Resource,
    depth: &ID3D12Resource,
    out_size: [u32; 2],
    depth_size: [u32; 2],
    color_fmt: DXGI_FORMAT,
) -> Option<Padded> {
    let pad = edge_pad();
    if pad == 0 || out_size[0] == 0 || out_size[1] == 0 || depth_size[0] == 0 || depth_size[1] == 0 {
        return None;
    }
    let mut state = pad_state().lock().unwrap_or_else(|e| e.into_inner());
    if state.failed {
        return None;
    }
    if state.pass.is_none() {
        match FieldPass::new(&host.device, PAD_HLSL) {
            Ok(pass) => state.pass = Some(pass),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the margin pass was not made; the warp reads the frame as it is");
                state.failed = true;
                return None;
            }
        }
    }
    let format = uav_compatible_format(color_fmt);
    let key = (out_size, depth_size, format, pad);
    if state.made.is_none() || state.key != key {
        if let Some(old) = state.made.take() {
            state.kept.extend([old.color, old.depth, old.out]);
        }
        // The depth's margin, the same part of its picture as the colour's of its own.
        let depth_pad = [
            (f64::from(pad) * f64::from(depth_size[0]) / f64::from(out_size[0])).round() as u32,
            (f64::from(pad) * f64::from(depth_size[1]) / f64::from(out_size[1])).round() as u32,
        ];
        let size = [out_size[0] + 2 * pad, out_size[1] + 2 * pad];
        let wide_depth = [depth_size[0] + 2 * depth_pad[0], depth_size[1] + 2 * depth_pad[1]];
        let made = (|| {
            Some(Padded {
                color: pad_texture(&host.device, size, format, PAD_REST)?,
                depth: pad_texture(&host.device, wide_depth, PAD_DEPTH_FORMAT, PAD_REST)?,
                out: pad_texture(&host.device, size, format, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)?,
                size,
                depth_size: wide_depth,
                pad,
                scale: [
                    f64::from(out_size[0]) / f64::from(size[0]),
                    f64::from(out_size[1]) / f64::from(size[1]),
                ],
            })
        })();
        let Some(made) = made else {
            state.failed = true;
            return None;
        };
        state.made = Some(made);
        state.key = key;
        if !state.said {
            state.said = true;
            tracing::info!(
                pixels = pad,
                width = size[0],
                height = size[1],
                depth_width = wide_depth[0],
                depth_height = wide_depth[1],
                format = format.0,
                "frame warp: the warp reads a picture with a mirrored margin"
            );
        }
    }
    let state = &mut *state;
    let made = state.made.as_ref()?;
    let pass = state.pass.as_mut()?;
    let depth_pad = [(made.depth_size[0] - depth_size[0]) / 2, (made.depth_size[1] - depth_size[1]) / 2];
    // SAFETY: live textures.
    let depth_fmt = unsafe { depth.GetDesc() }.Format;
    let jobs: [(&ID3D12Resource, Option<DXGI_FORMAT>, &ID3D12Resource, DXGI_FORMAT, [u32; 2], [u32; 2], [u32; 2]); 2] = [
        (color, None, &made.color, format, out_size, [pad, pad], made.size),
        (depth, Some(field_depth_srv(depth_fmt)), &made.depth, PAD_DEPTH_FORMAT, depth_size, depth_pad, made.depth_size),
    ];
    // SAFETY: an open list of ours; live resources; descriptors of ring slots of our
    // own heap; each copy is left in its state of rest.
    unsafe {
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetPipelineState(&pass.pso);
        for (src, src_fmt, dst, dst_fmt, src_size, margin, dst_size) in jobs {
            let slot = pass.next_slot % FIELD_SLOTS;
            pass.next_slot = pass.next_slot.wrapping_add(1);
            let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
            let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
            let srv = src_fmt.map(|f| D3D12_SHADER_RESOURCE_VIEW_DESC {
                Format: f,
                ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
                Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
                Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
            });
            let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
                Format: dst_fmt,
                ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
                Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
            };
            host.device.CreateShaderResourceView(src, srv.as_ref().map(std::ptr::from_ref), cpu(0));
            host.device.CreateUnorderedAccessView(dst, None, Some(&uav), cpu(1));
            let cb: [i32; 4] = [src_size[0] as i32, src_size[1] as i32, margin[0] as i32, margin[1] as i32];
            list.ResourceBarrier(&[transition(dst, PAD_REST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
            list.SetComputeRoot32BitConstants(0, 4, cb.as_ptr().cast(), 0);
            list.SetComputeRootDescriptorTable(1, gpu);
            list.Dispatch(dst_size[0].div_ceil(8), dst_size[1].div_ceil(8), 1);
            list.ResourceBarrier(&[transition(dst, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, PAD_REST)]);
        }
    }
    Some(Padded {
        color: made.color.clone(),
        depth: made.depth.clone(),
        out: made.out.clone(),
        size: made.size,
        depth_size: made.depth_size,
        pad: made.pad,
        scale: made.scale,
    })
}

/// Records on `list` the padded warp's middle into `output`, held at the edges the warp
/// uncovers. `back` is the target camera's clip space to the rendered one's, of a warp that
/// only turned the camera. Both textures are in `UNORDERED_ACCESS` before and after. `false`:
/// nothing was recorded (the setting, or the pass was not made).
fn record_held_output(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    padded: &Padded,
    output: &ID3D12Resource,
    out_size: [u32; 2],
    color_fmt: DXGI_FORMAT,
    back: &[f32; 16],
) -> bool {
    if !edge_hold() {
        return false;
    }
    let mut state = pad_state().lock().unwrap_or_else(|e| e.into_inner());
    if state.hold_failed {
        return false;
    }
    if state.hold.is_none() {
        match FieldPass::new(&host.device, &[HOLD_HLSL, HELD_HLSL].concat()) {
            Ok(pass) => state.hold = Some(pass),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the pass that holds the warp at the edges was not made; the mirrored margin is shown");
                println!("frame warp     the pass that holds the warp at the edges was not made ({e}); the mirrored margin is shown");
                state.hold_failed = true;
                return false;
            }
        }
    }
    let Some(pass) = state.hold.as_mut() else { return false };
    let cb = TurnCb {
        back: *back,
        inv_size: [1.0 / out_size[0].max(1) as f32, 1.0 / out_size[1].max(1) as f32],
        size: [out_size[0] as f32, out_size[1] as f32],
        tag: padded.pad,
        pad: [0; 3],
    };
    let slot = pass.next_slot % FIELD_SLOTS;
    pass.next_slot = pass.next_slot.wrapping_add(1);
    let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
    let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
    let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: uav_compatible_format(color_fmt),
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
    };
    // SAFETY: an open list of ours; live resources in the states said; descriptors of a ring
    // slot of our own heap.
    unsafe {
        host.device.CreateShaderResourceView(&padded.out, None, cpu(0));
        host.device.CreateUnorderedAccessView(output, None, Some(&uav), cpu(1));
        list.ResourceBarrier(&[transition(&padded.out, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, PAD_REST)]);
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetComputeRoot32BitConstants(0, (size_of::<TurnCb>() / 4) as u32, (&raw const cb).cast(), 0);
        list.SetComputeRootDescriptorTable(1, gpu);
        list.SetPipelineState(&pass.pso);
        list.Dispatch(out_size[0].div_ceil(8), out_size[1].div_ceil(8), 1);
        list.ResourceBarrier(&[transition(&padded.out, PAD_REST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
    }
    true
}

/// Records on `list` the picture `color` shifted into `output`, held at the edge the shift
/// uncovers, and its ground by `lean` beside. `back` is the target camera's clip space to the
/// rendered one's. `color` is in
/// `NON_PIXEL_SHADER_RESOURCE` and `output` in `UNORDERED_ACCESS`, before and after. `false`:
/// nothing was recorded, its pass was not made.
#[allow(clippy::too_many_arguments)]
fn record_shift(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    color: &ID3D12Resource,
    output: &ID3D12Resource,
    out_size: [u32; 2],
    color_fmt: DXGI_FORMAT,
    back: &[f32; 16],
    lean: Lean,
) -> bool {
    let mut state = pad_state().lock().unwrap_or_else(|e| e.into_inner());
    if state.shift.is_none() {
        match FieldPass::new(&host.device, &[HOLD_HLSL, SHIFT_HLSL].concat()) {
            Ok(pass) => state.shift = Some(pass),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the pass that shifts the picture was not made; the turn is warped instead");
                println!("frame warp     the pass that shifts the picture was not made ({e}); the turn is warped instead");
                SHIFT_FAILED.store(true, Ordering::Relaxed);
                return false;
            }
        }
    }
    let Some(pass) = state.shift.as_mut() else { return false };
    let cb = TurnCb {
        back: *back,
        inv_size: [1.0 / out_size[0].max(1) as f32, 1.0 / out_size[1].max(1) as f32],
        size: [out_size[0] as f32, out_size[1] as f32],
        tag: lean.constants()[0].to_bits(),
        pad: [lean.constants()[1].to_bits(), 0, 0],
    };
    let slot = pass.next_slot % FIELD_SLOTS;
    pass.next_slot = pass.next_slot.wrapping_add(1);
    let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
    let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
    let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: uav_compatible_format(color_fmt),
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
    };
    // SAFETY: an open list of ours; live resources in the states said; descriptors of a ring
    // slot of our own heap.
    unsafe {
        host.device.CreateShaderResourceView(color, None, cpu(0));
        host.device.CreateUnorderedAccessView(output, None, Some(&uav), cpu(1));
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetComputeRoot32BitConstants(0, (size_of::<TurnCb>() / 4) as u32, (&raw const cb).cast(), 0);
        list.SetComputeRootDescriptorTable(1, gpu);
        list.SetPipelineState(&pass.pso);
        list.Dispatch(out_size[0].div_ceil(8), out_size[1].div_ceil(8), 1);
    }
    true
}

/// Records on `list` the copy of the padded warp's middle into `output`, which is
/// in `UNORDERED_ACCESS` before and after, as the padded output is.
fn record_padded_output(list: &ID3D12GraphicsCommandList, padded: &Padded, output: &ID3D12Resource, out_size: [u32; 2]) {
    let src_box = D3D12_BOX {
        left: padded.pad,
        top: padded.pad,
        front: 0,
        right: padded.pad + out_size[0],
        bottom: padded.pad + out_size[1],
        back: 1,
    };
    // SAFETY: an open list of ours; live textures in the states named; the copy
    // locations borrow them for the call alone.
    unsafe {
        list.ResourceBarrier(&[
            transition(&padded.out, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_SOURCE),
            transition(output, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_DEST),
        ]);
        let dst = D3D12_TEXTURE_COPY_LOCATION {
            pResource: std::mem::transmute_copy(output),
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
        };
        let src = D3D12_TEXTURE_COPY_LOCATION {
            pResource: std::mem::transmute_copy(&padded.out),
            Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
            Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
        };
        list.CopyTextureRegion(&dst, 0, 0, 0, &src, Some(&src_box));
        list.ResourceBarrier(&[
            transition(&padded.out, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS),
            transition(output, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS),
        ]);
    }
}

// ============================================================================
// 6. Our own pass: a turn of the picture, its camera read on the card's clock
// ============================================================================
//
// The warp only turns the camera (the orbit is not followed unless asked), and a turn moves
// every point of the picture the same way whatever its depth: one matrix from the target
// camera's clip space to the rendered one's says where each pixel comes from. This pass does
// that and nothing else. It needs no depth and no runtime of NVIDIA's, it has no limit of its
// own on the angle, and past the edges it reads the picture's mirror image.
//
// It does not get its matrix with its commands. A warp is recorded when the frame is handed
// over and runs once the card has drawn the frame, some milliseconds later; the input moves on
// in between. So the matrix lies in a buffer the card reads when the pass runs, and a thread
// keeps writing it until then with the turn as the input now has it (`LARP_FRAME_WARP_LATE=0`
// leaves it as recorded). How long a warp waits on the card is measured, and the turn is taken
// on by an even part of that wait, so that a warp that runs a little sooner or later than the
// last does not show as a step.

/// Each frame's cameras lie in a part of the buffer of its own, in one of several places taken
/// in turn: the place the card is told to read was written whole before it was named.
const LATCH_FRAMES: usize = 4;
const LATCH_SLOTS: usize = 4;
const LATCH_REGION: usize = 768;
/// A frame's camera is kept fresh this long after its recording (ns).
const LATCH_LIVE_NS: u64 = 60_000_000;
/// The part of a warp's wait on the card that the camera is turned on by, and the most (ns).
const LATCH_PART: f64 = 0.7;
const LATCH_MOST_NS: u64 = 12_000_000;

const LATCH_HLSL: &str = r#"
struct Slot {
    uint seq;
    uint tag;
    uint2 slot_pad;
    float4 back[4];
    float4 forth[4];
    uint seq_again;
    uint3 slot_end;
};
cbuffer Latch : register(b1) {
    uint g_at;
    uint3 g_latch_pad;
    Slot g_slots[4];
};
"#;

const TURN_HLSL: &str = r#"
cbuffer Cb : register(b0) {
    float4 g_back[4];
    float2 g_inv_size;
    float2 g_size;
    uint g_tag;
    uint3 g_cb_pad;
};
Texture2D<float4> g_src : register(t0);
RWTexture2D<float4> g_out : register(u0);
SamplerState g_mirror : register(s0);

float low(float4 v) { return min(min(v.x, v.y), min(v.z, v.w)); }
float high(float4 v) { return max(max(v.x, v.y), max(v.z, v.w)); }

// The picture at `uv`, by a Catmull-Rom filter in nine reads: a picture moved by part of a
// pixel keeps its sharpness. Held within its four nearest pixels, so that no edge rings.
float4 sharp(float2 uv) {
    float2 pos = uv * g_size;
    float2 tc1 = floor(pos - 0.5) + 0.5;
    float2 f = pos - tc1;
    float2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    float2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    float2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    float2 w3 = f * f * (-0.5 + 0.5 * f);
    float2 w12 = w1 + w2;
    float2 tc0 = (tc1 - 1.0) * g_inv_size;
    float2 tc3 = (tc1 + 2.0) * g_inv_size;
    float2 tc12 = (tc1 + w2 / w12) * g_inv_size;
    float4 sum = g_src.SampleLevel(g_mirror, float2(tc0.x, tc0.y), 0.0) * (w0.x * w0.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc12.x, tc0.y), 0.0) * (w12.x * w0.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc3.x, tc0.y), 0.0) * (w3.x * w0.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc0.x, tc12.y), 0.0) * (w0.x * w12.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc12.x, tc12.y), 0.0) * (w12.x * w12.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc3.x, tc12.y), 0.0) * (w3.x * w12.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc0.x, tc3.y), 0.0) * (w0.x * w3.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc12.x, tc3.y), 0.0) * (w12.x * w3.y);
    sum += g_src.SampleLevel(g_mirror, float2(tc3.x, tc3.y), 0.0) * (w3.x * w3.y);
    float4 r = g_src.GatherRed(g_mirror, uv);
    float4 g = g_src.GatherGreen(g_mirror, uv);
    float4 b = g_src.GatherBlue(g_mirror, uv);
    float4 a = g_src.GatherAlpha(g_mirror, uv);
    float4 least = float4(low(r), low(g), low(b), low(a));
    float4 most = float4(high(r), high(g), high(b), high(a));
    return clamp(sum, least, most);
}

[numthreads(8, 8, 1)]
void main(uint3 id : SV_DispatchThreadID) {
    float4 r0 = g_back[0];
    float4 r1 = g_back[1];
    float4 r2 = g_back[2];
    float4 r3 = g_back[3];
    // The camera as the card has it now, if it is whole and this frame's; else as recorded.
    if (g_tag != 0u) {
        Slot s = g_slots[g_at & 3u];
        if (s.tag == g_tag && s.seq == s.seq_again && s.seq != 0u) {
            r0 = s.back[0];
            r1 = s.back[1];
            r2 = s.back[2];
            r3 = s.back[3];
        }
    }
    float2 uv = (float2(id.xy) + 0.5) * g_inv_size;
    // A turn moves a point the same way at any depth: half way is as good as any.
    float4 c = (uv.x * 2.0 - 1.0) * r0 + (1.0 - uv.y * 2.0) * r1 + 0.5 * r2 + r3;
    float2 from = uv;
    if (c.w > 1e-6) {
        from = float2(c.x / c.w * 0.5 + 0.5, 0.5 - c.y / c.w * 0.5);
    }
    g_out[id.xy] = sharp(from);
}
"#;

#[repr(C)]
struct TurnCb {
    back: [f32; 16],
    inv_size: [f32; 2],
    size: [f32; 2],
    tag: u32,
    pad: [u32; 3],
}

// The pass is made with the field pass's root signature, whose constants are `FieldCb`'s.
const _: () = assert!(size_of::<TurnCb>() == size_of::<FieldCb>());

/// One place of a frame's part of the buffer, as `Slot` in `LATCH_HLSL` has it.
#[repr(C)]
#[derive(Clone, Copy)]
struct LatchSlot {
    seq: u32,
    tag: u32,
    pad: [u32; 2],
    /// From the target camera's clip space to the rendered one's (our own pass), and back
    /// (the distortion field).
    back: [f32; 16],
    forth: [f32; 16],
    seq_again: u32,
    end: [u32; 3],
}

const _: () = assert!(size_of::<LatchSlot>() == 160 && 16 + LATCH_SLOTS * size_of::<LatchSlot>() <= LATCH_REGION);

/// A frame whose warp may still wait on the card.
#[derive(Clone, Copy)]
struct LatchFrame {
    tag: u32,
    made_ns: u64,
    generation: u64,
    /// The camera it was drawn with, the turn it was recorded with and the most it may have.
    view: View,
    turn: [f64; 2],
    limit: f64,
    /// What the frame before was last turned on by, and when that one was recorded.
    before: [f64; 2],
    before_ns: u64,
    /// What this one is turned on by, as last written.
    extra: [f64; 2],
    seq: u32,
    slot: usize,
    late: bool,
}

struct Latch {
    upload: ID3D12Resource,
    ptr: *mut u8,
    /// The frame's part as the card had it when its warp began: what the passes read.
    snap: ID3D12Resource,
    snap_va: u64,
    frames: [Option<LatchFrame>; LATCH_FRAMES],
    next: u32,
    newest: Option<usize>,
    waker: Option<std::thread::Thread>,
}

// SAFETY: accessed strictly under the `latch` mutex; the mapping lives as long as the buffer.
unsafe impl Send for Latch {}

struct LatchState {
    made: Option<Latch>,
    failed: bool,
}

fn latch() -> &'static Mutex<LatchState> {
    static LATCH: OnceLock<Mutex<LatchState>> = OnceLock::new();
    LATCH.get_or_init(|| Mutex::new(LatchState { made: None, failed: false }))
}

impl Latch {
    fn new(device: &ID3D12Device) -> windows::core::Result<Self> {
        let buffer = |width: usize| D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: width as u64,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: DXGI_FORMAT_UNKNOWN,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            ..Default::default()
        };
        let heap = |kind: D3D12_HEAP_TYPE| D3D12_HEAP_PROPERTIES { Type: kind, ..Default::default() };
        let mut upload: Option<ID3D12Resource> = None;
        let mut snap: Option<ID3D12Resource> = None;
        // SAFETY: plain buffer creation; out pointers ours.
        unsafe {
            device.CreateCommittedResource(
                &heap(D3D12_HEAP_TYPE_UPLOAD),
                D3D12_HEAP_FLAG_NONE,
                &buffer(LATCH_REGION * LATCH_FRAMES),
                D3D12_RESOURCE_STATE_GENERIC_READ,
                None,
                &mut upload,
            )?;
            device.CreateCommittedResource(
                &heap(D3D12_HEAP_TYPE_DEFAULT),
                D3D12_HEAP_FLAG_NONE,
                &buffer(LATCH_REGION),
                D3D12_RESOURCE_STATE_COMMON,
                None,
                &mut snap,
            )?;
        }
        let upload = upload.ok_or_else(windows::core::Error::empty)?;
        let snap = snap.ok_or_else(windows::core::Error::empty)?;
        let mut ptr: *mut c_void = std::ptr::null_mut();
        // SAFETY: a persistent mapping of our upload buffer, never read through; zeroed whole.
        unsafe {
            upload.Map(0, Some(&D3D12_RANGE { Begin: 0, End: 0 }), Some(&mut ptr))?;
            std::ptr::write_bytes(ptr.cast::<u8>(), 0, LATCH_REGION * LATCH_FRAMES);
        }
        // SAFETY: a live buffer of ours.
        let snap_va = unsafe { snap.GetGPUVirtualAddress() };
        Ok(Self { upload, ptr: ptr.cast(), snap, snap_va, frames: [None; LATCH_FRAMES], next: 0, newest: None, waker: None })
    }

    /// Writes frame `at`'s cameras into the next place of its part, then names that place.
    fn write(&mut self, at: usize, back: &[f32; 16], forth: &[f32; 16]) {
        let Some(f) = self.frames[at].as_mut() else { return };
        f.seq = f.seq.wrapping_add(1).max(1);
        f.slot = (f.slot + 1) % LATCH_SLOTS;
        let slot = LatchSlot { seq: f.seq, tag: f.tag, pad: [0; 2], back: *back, forth: *forth, seq_again: 0, end: [0; 3] };
        // SAFETY: inside frame `at`'s part of the mapped buffer (`LATCH_REGION` each, a place
        // 160 bytes from byte 16 on). The place is not the one named, so the card is not
        // reading it; its second count is written last, and a place whose two counts differ
        // is not used by the shaders.
        unsafe {
            let region = self.ptr.add(at * LATCH_REGION);
            let place = region.add(16 + f.slot * size_of::<LatchSlot>()).cast::<LatchSlot>();
            place.write_volatile(slot);
            (&raw mut (*place).seq_again).write_volatile(f.seq);
            std::sync::atomic::fence(Ordering::SeqCst);
            region.cast::<u32>().write_volatile(f.slot as u32);
        }
    }
}

fn latch_made<'a>(state: &'a mut LatchState, device: &ID3D12Device) -> Option<&'a mut Latch> {
    if state.failed {
        return None;
    }
    if state.made.is_none() {
        match Latch::new(device) {
            Ok(made) => state.made = Some(made),
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: the buffer for the cameras read on the card was not made");
                state.failed = true;
                return None;
            }
        }
    }
    state.made.as_mut()
}

/// Where the passes read a frame's cameras from, made at the first asking.
fn latch_snap(device: &ID3D12Device) -> Option<u64> {
    let mut state = latch().lock().unwrap_or_else(|e| e.into_inner());
    latch_made(&mut state, device).map(|l| l.snap_va)
}

/// The two matrices of `frame` turned by `turn`.
fn latch_cameras(frame: &LatchFrame, turn: [f64; 2]) -> ([f32; 16], [f32; 16]) {
    let target = orbit_view(&frame.view, turn[0], turn[1], 0.0);
    (to_f32_16(&target.clip_to_clip_of(&frame.view)), to_f32_16(&frame.view.clip_to_clip_of(&target)))
}

/// Begins `frame` on the card: its cameras as recorded are written, and `list` is told to take
/// its part of the buffer as it is when the card gets there. Gives its tag and where the
/// passes read it.
fn latch_begin(host: &Host, list: &ID3D12GraphicsCommandList, mut frame: LatchFrame) -> Option<(u32, u64)> {
    let mut state = latch().lock().unwrap_or_else(|e| e.into_inner());
    let l = latch_made(&mut state, &host.device)?;
    let at = (l.next as usize) % LATCH_FRAMES;
    l.next = l.next.wrapping_add(1);
    frame.tag = l.next.max(1);
    if let Some(b) = l.newest.and_then(|i| l.frames[i]) {
        frame.before = b.extra;
        frame.before_ns = b.made_ns;
    }
    frame.extra = [0.0; 2];
    frame.seq = 0;
    frame.slot = LATCH_SLOTS - 1;
    l.frames[at] = Some(frame);
    l.newest = Some(at);
    let (back, forth) = latch_cameras(&frame, frame.turn);
    l.write(at, &back, &forth);
    // SAFETY: an open list of ours; live buffers. The copy's target is a buffer no list has
    // used since the last one ran (it takes the copy's state by itself) and is left readable.
    unsafe {
        list.CopyBufferRegion(&l.snap, 0, &l.upload, (at * LATCH_REGION) as u64, LATCH_REGION as u64);
        list.ResourceBarrier(&[transition(
            &l.snap,
            D3D12_RESOURCE_STATE_COPY_DEST,
            D3D12_RESOURCE_STATE_VERTEX_AND_CONSTANT_BUFFER,
        )]);
    }
    if frame.late {
        if l.waker.is_none() {
            match std::thread::Builder::new().name("frame warp: late camera".to_owned()).spawn(latch_thread) {
                Ok(handle) => l.waker = Some(handle.thread().clone()),
                Err(e) => {
                    tracing::warn!("frame warp: no thread for the late camera read ({e}); frames keep the camera they were recorded with");
                    println!("frame warp     no thread for the late camera read ({e}); frames keep the camera they were recorded with");
                }
            }
        }
        if let Some(waker) = &l.waker {
            waker.unpark();
        }
    }
    Some((frame.tag, l.snap_va))
}

fn latch_thread() {
    loop {
        if latch_tick() {
            std::thread::sleep(std::time::Duration::from_micros(500));
        } else {
            std::thread::park_timeout(std::time::Duration::from_millis(250));
        }
    }
}

/// Writes again the cameras of the frames that may still wait on the card, with the input as
/// it is now. Whether there was any such frame.
fn latch_tick() -> bool {
    let now = now_ns();
    let lead = LATCH_LEAD_NS.load(Ordering::Relaxed);
    let mut state = latch().lock().unwrap_or_else(|e| e.into_inner());
    let Some(l) = state.made.as_mut() else { return false };
    let mut live = false;
    for at in 0..LATCH_FRAMES {
        let Some(f) = l.frames[at] else { continue };
        if !f.late || now.saturating_sub(f.made_ns) > LATCH_LIVE_NS {
            continue;
        }
        live = true;
        let rate = if look_locked() || GENERATION.load(Ordering::Acquire) != f.generation {
            [0.0; 2]
        } else {
            POSE.lock().unwrap_or_else(|e| e.into_inner()).turn_rate(now)
        };
        let extra = late_extra(&f, rate, now, lead);
        if extra == f.extra {
            continue;
        }
        let mut turn = [f.turn[0] + extra[0], f.turn[1] + extra[1]];
        let size = turn[0].hypot(turn[1]);
        if !size.is_finite() {
            continue;
        }
        if size > f.limit {
            turn = if f.limit > 0.0 { turn.map(|t| t * f.limit / size) } else { [0.0; 2] };
        }
        let (back, forth) = latch_cameras(&f, turn);
        if let Some(kept) = l.frames[at].as_mut() {
            kept.extra = extra;
        }
        l.write(at, &back, &forth);
    }
    live
}

/// What a frame's turn is taken on by `now`: the camera's turn a second as the input has it,
/// over the time since the frame's recording up to the even part of a warp's wait (`lead_ns`).
/// It grows at once and shrinks gently from what the frame before had (faster when the input
/// has turned round), so that input that stops does not step the picture back.
fn late_extra(f: &LatchFrame, rate: [f64; 2], now: u64, lead_ns: u64) -> [f64; 2] {
    let reach = now.saturating_sub(f.made_ns).min(lead_ns) as f64 * 1e-9;
    let since = now.saturating_sub(f.before_ns.saturating_add(lead_ns)) as f64 * 1e-9;
    std::array::from_fn(|i| {
        let want = rate[i] * reach;
        let before = f.before[i];
        if before == 0.0 {
            want
        } else if want * before >= 0.0 {
            let kept = before * (-since / 0.04).exp();
            if want.abs() >= kept.abs() { want } else { kept }
        } else {
            want + before * (-since / 0.012).exp()
        }
    })
}

/// A warp waited `ns` on the card: the smoothed wait, and the part of it the camera is turned
/// on by.
fn note_latch_wait(ns: u64) {
    let old = LATCH_WAIT_NS.load(Ordering::Relaxed);
    let wait = if old == 0 { ns } else { (old as f64 + (ns as f64 - old as f64) * 0.15) as u64 }.max(1);
    LATCH_WAIT_NS.store(wait, Ordering::Relaxed);
    LATCH_LEAD_NS.store(((wait as f64 * LATCH_PART) as u64).min(LATCH_MOST_NS), Ordering::Relaxed);
}

fn turn_pass() -> &'static Mutex<FieldState> {
    static PASS: OnceLock<Mutex<FieldState>> = OnceLock::new();
    PASS.get_or_init(|| Mutex::new(FieldState { pass: None, failed: false }))
}

/// Records our own warp on `list`: `color` (readable by a compute shader) turned into `output`
/// (in `UNORDERED_ACCESS`), both of `size`. `back` is the turn as recorded, `tag` and
/// `latch_va` the frame's cameras on the card (`latch_begin`). Whether it was recorded.
#[allow(clippy::too_many_arguments)]
fn record_turn(
    host: &Host,
    list: &ID3D12GraphicsCommandList,
    color: &ID3D12Resource,
    output: &ID3D12Resource,
    size: [u32; 2],
    color_fmt: DXGI_FORMAT,
    back: &[f32; 16],
    tag: u32,
    latch_va: u64,
) -> bool {
    let mut state = turn_pass().lock().unwrap_or_else(|e| e.into_inner());
    if state.failed {
        return false;
    }
    if state.pass.is_none() {
        match FieldPass::new(&host.device, &[LATCH_HLSL, TURN_HLSL].concat()) {
            Ok(pass) => {
                state.pass = Some(pass);
                tracing::info!(width = size[0], height = size[1], "frame warp: our own pass made (a turn of the picture, its camera read on the card)");
            }
            Err(e) => {
                tracing::warn!(error = %e, "frame warp: our own pass was not made; no warp from it this run (frame_warp_pass = nvidia uses NVIDIA's)");
                println!("frame warp     our own pass was not made ({e}); no warp from it this run");
                state.failed = true;
                return false;
            }
        }
    }
    let Some(pass) = state.pass.as_mut() else { return false };
    let cb = TurnCb {
        back: *back,
        inv_size: [1.0 / size[0].max(1) as f32, 1.0 / size[1].max(1) as f32],
        size: [size[0] as f32, size[1] as f32],
        tag,
        pad: [0; 3],
    };
    let slot = pass.next_slot % FIELD_SLOTS;
    pass.next_slot = pass.next_slot.wrapping_add(1);
    let cpu = |i: u32| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: pass.cpu_base + ((slot * 2 + i) as usize) * (pass.step as usize) };
    let gpu = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: pass.gpu_base + u64::from(slot * 2) * u64::from(pass.step) };
    let uav = D3D12_UNORDERED_ACCESS_VIEW_DESC {
        Format: uav_compatible_format(color_fmt),
        ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D,
        Anonymous: D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() },
    };
    // SAFETY: an open list of ours; live resources in the states said; descriptors of a ring
    // slot of our own heap; the cameras' buffer lives as long as the run.
    unsafe {
        host.device.CreateShaderResourceView(color, None, cpu(0));
        host.device.CreateUnorderedAccessView(output, None, Some(&uav), cpu(1));
        list.SetDescriptorHeaps(&[Some(pass.heap.clone())]);
        list.SetComputeRootSignature(&pass.root);
        list.SetComputeRoot32BitConstants(0, (size_of::<TurnCb>() / 4) as u32, (&raw const cb).cast(), 0);
        list.SetComputeRootDescriptorTable(1, gpu);
        list.SetComputeRootConstantBufferView(2, latch_va);
        list.SetPipelineState(&pass.pso);
        list.Dispatch(size[0].div_ceil(8), size[1].div_ceil(8), 1);
    }
    true
}

// ============================================================================
// 7. A probe for extra frames: how soon does the card run a queue of its own?
// ============================================================================
//
// Extra frames (the last frame warped again and shown between two of the title's) are only
// worth making if the card runs them at once. The window's swap chain presents on the queue
// the title's draws run on, where a warp recorded at a present waits behind them (10 to 20 ms
// on a card that is busy all the time, `LATCH_WAIT_NS`). `LARP_FRAME_WARP_PROBE=1` measures
// the other way: a queue of its own at high priority is sent a list of nothing but a
// timestamp ten times a second, and the time until the card has run it is written to the log
// every five seconds beside the wait on the title's queue. Nothing else is changed by it.

static PROBE: AtomicBool = AtomicBool::new(false);
static PROBE_STARTED: AtomicBool = AtomicBool::new(false);

struct ProbeDevice(ID3D12Device);

// SAFETY: a Direct3D 12 device may be used from any thread.
unsafe impl Send for ProbeDevice {}

fn probe_start(device: &ID3D12Device) {
    if !PROBE.load(Ordering::Relaxed) || PROBE_STARTED.swap(true, Ordering::AcqRel) {
        return;
    }
    let device = ProbeDevice(device.clone());
    let spawned = std::thread::Builder::new().name("frame warp: probe".to_owned()).spawn(move || {
        let device = device;
        if let Err(e) = probe_run(&device.0) {
            tracing::warn!("frame warp: the probe of a queue of its own stopped ({e})");
            println!("frame warp     the probe of a queue of its own stopped ({e})");
        }
    });
    if let Err(e) = spawned {
        tracing::warn!("frame warp: no thread for the probe of a queue of its own ({e})");
        println!("frame warp     no thread for the probe of a queue of its own ({e})");
    }
}

fn probe_run(device: &ID3D12Device) -> windows::core::Result<()> {
    // SAFETY: plain creation of a queue, a list, a fence and a query heap of our own, used on
    // this thread alone; the list is closed before it is run and reset after it has run.
    unsafe {
        let queue: ID3D12CommandQueue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC {
            Type: D3D12_COMMAND_LIST_TYPE_DIRECT,
            Priority: D3D12_COMMAND_QUEUE_PRIORITY_HIGH.0,
            ..Default::default()
        })?;
        let alloc: ID3D12CommandAllocator = device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT)?;
        let list: ID3D12GraphicsCommandList =
            device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &alloc, None)?;
        list.Close()?;
        let fence: ID3D12Fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE)?;
        let mut heap: Option<ID3D12QueryHeap> = None;
        device.CreateQueryHeap(
            &D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 1, NodeMask: 0 },
            &mut heap,
        )?;
        let heap = heap.ok_or_else(windows::core::Error::empty)?;
        tracing::info!("frame warp: probe of a queue of its own at high priority started (LARP_FRAME_WARP_PROBE)");
        let mut value = 0u64;
        let mut waits: Vec<u64> = Vec::with_capacity(64);
        loop {
            std::thread::sleep(std::time::Duration::from_millis(100));
            alloc.Reset()?;
            list.Reset(&alloc, None)?;
            list.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 0);
            list.Close()?;
            let sent = Instant::now();
            queue.ExecuteCommandLists(&[Some(list.cast()?)]);
            value += 1;
            queue.Signal(&fence, value)?;
            // With no event the call returns once the fence has the value.
            fence.SetEventOnCompletion(value, windows::Win32::Foundation::HANDLE::default())?;
            waits.push(sent.elapsed().as_micros() as u64);
            if waits.len() >= 50 {
                waits.sort_unstable();
                let ms = |us: u64| us as f64 * 1e-3;
                tracing::info!(
                    least_ms = format_args!("{:.2}", ms(waits[0])),
                    median_ms = format_args!("{:.2}", ms(waits[waits.len() / 2])),
                    p95_ms = format_args!("{:.2}", ms(waits[waits.len() * 95 / 100])),
                    most_ms = format_args!("{:.2}", ms(waits[waits.len() - 1])),
                    title_queue_ms = format_args!("{:.1}", LATCH_WAIT_NS.load(Ordering::Relaxed) as f64 * 1e-6),
                    "frame warp: probe: how long a list waits on a queue of its own at high priority (beside the wait on the title's queue)"
                );
                waits.clear();
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_view(pos: [f64; 3], yaw_right: f64, pitch_up: f64) -> View {
        let base = View {
            to_world: [
                [1.0, 0.0, 0.0, 0.0],
                [0.0, 0.0, 1.0, 0.0],
                [0.0, -1.0, 0.0, 0.0],
                [pos[0], pos[1], pos[2], 1.0],
            ],
            from_world: [
                [1.0, 0.0, 0.0, 0.0],
                [0.0, 0.0, -1.0, 0.0],
                [0.0, 1.0, 0.0, 0.0],
                [-pos[0], -pos[2], pos[1], 1.0],
            ],
            to_clip: [
                [1.0, 0.0, 0.0, 0.0],
                [0.0, 1.7777778, 0.0, 0.0],
                [0.0, 0.0, 0.0001, -1.0],
                [0.0, 0.0, 0.1, 0.0],
            ],
            from_clip: [
                [1.0, 0.0, 0.0, 0.0],
                [0.0, 0.5625, 0.0, 0.0],
                [0.0, 0.0, 0.0, 10.0],
                [0.0, 0.0, -1.0, 0.001],
            ],
            near: 0.1,
            far: 1000.0,
            fov: 1.0,
            aspect: 16.0 / 9.0,
        };
        if yaw_right == 0.0 && pitch_up == 0.0 {
            base
        } else {
            build_target_view(&base, yaw_right, pitch_up)
        }
    }

    #[test]
    fn mode_parser_handles_reflex2_aliases_and_defaults_on() {
        assert_eq!(Mode::parse("off"), Some(Mode::Off));
        assert_eq!(Mode::parse("0"), Some(Mode::Off));
        assert_eq!(Mode::parse("default"), Some(Mode::On));
        assert_eq!(Mode::parse("on"), Some(Mode::On));
        assert_eq!(Mode::parse("1"), Some(Mode::On));
        assert_eq!(Mode::parse("auto"), Some(Mode::On));
        assert_eq!(Mode::parse("nvidia"), Some(Mode::On));
        assert_eq!(Mode::parse("reflex2"), Some(Mode::On));
        assert_eq!(Mode::parse("bogus"), None);
    }

    #[test]
    fn axis_calibrator_learns_scale_and_gates_trust() {
        let mut cal = AxisCalibrator::new(6.0, 4000.0, 2e-5);
        assert!(!cal.is_trusted());
        let true_scale = 0.0018_f64;
        for _ in 0..20 {
            cal.measure(20.0, 20.0 * true_scale);
        }
        assert!(cal.is_trusted());
        assert!((cal.per_unit() - true_scale).abs() < 1e-6);

        // Sudden unpredicted camera jump (cutscene / smoothing mismatch) cuts trust.
        for _ in 0..5 {
            cal.measure(20.0, 20.0 * true_scale * 2.5);
        }
        assert!(!cal.is_trusted());
    }

    #[test]
    fn target_view_rotation_matches_observed_delta() {
        let v0 = test_view([10.0, 20.0, 1.8], 0.0, 0.0);
        let v1 = build_target_view(&v0, 0.03, 0.015);
        let (dyaw, dpitch, pos_jump) = observed_camera_delta(&v0, &v1);
        assert!((dyaw - 0.03).abs() < 1e-5, "dyaw={dyaw}");
        assert!((dpitch - 0.015).abs() < 1e-5, "dpitch={dpitch}");
        assert!(pos_jump < 1e-9);
    }

    #[test]
    fn diagonal_turn_respects_radial_limit() {
        let limit = 1.9_f64.to_radians();
        let [x, y] = radial_clamp([0.2, -0.1], limit);
        assert!(x.hypot(y) < limit && x.hypot(y) > 0.95 * limit);
        assert!((x + 2.0 * y).abs() < 1e-10);
        assert_eq!(radial_clamp([f64::NAN, 0.0], limit), [0.0; 2]);
    }

    #[test]
    fn orbit_preserves_pivot_and_rejects_unrelated_translation() {
        let mut v = test_view([15.0, 10.0, 2.0], 0.0, 0.0);
        let mut orbit = Orbit::default();
        for _ in 0..12 {
            let next = orbit_view(&v, 0.01, 0.003, 3.0);
            for i in 0..3 {
                let pivot = |v: &View| v.to_world[3][i] - 3.0 * v.to_world[2][i];
                assert!((pivot(&v) - pivot(&next)).abs() < 1e-9);
                assert!((dot3(axis(&next, 3), axis(&next, i)) + next.from_world[3][i]).abs() < 1e-9);
            }
            orbit.observe(&v, &next, true);
            v = next;
        }
        assert!((orbit.effective() - 3.0).abs() < 1e-8);
        let mut bad = orbit_view(&v, 0.01, 0.0, 0.0);
        bad.to_world[3][2] += 0.5;
        for _ in 0..3 { orbit.observe(&v, &bad, true); }
        assert_eq!(orbit.effective(), 0.0);
        let far = orbit_view(&v, 0.2, 0.1, 5.5);
        assert!(observed_camera_delta(&v, &far).2 <= 0.050001);
    }

    #[test]
    fn steep_pitch_and_yaw_wrap_use_world_z() {
        let v = test_view([0.0; 3], 3.13, -1.16);
        let next = build_target_view(&v, 0.04, -0.01);
        let (yaw, pitch, _) = observed_camera_delta(&v, &next);
        assert!((yaw - 0.04).abs() < 1e-8 && (pitch + 0.01).abs() < 1e-8);
    }

    #[test]
    fn delayed_input_never_rewinds_past_the_consumed_packet() {
        let mut t = PoseTracker::new();
        t.push_mouse(10, 3, 5);
        t.consume_mouse(11);
        let base = t.consumed;
        t.push_mouse(12, 10, 20);
        t.push_mouse(13, 20, 30);
        assert_eq!(t.live_mouse_at(5, base), (3, 5));
        assert_eq!(t.live_mouse_at(12, base), (10, 20));
        assert_eq!(t.live_mouse_at(14, base), (20, 30));
        assert_eq!((t.consumed.mouse_x, t.consumed.mouse_y), (3, 5));
    }

    #[test]
    fn newer_view_consumes_its_input_once_and_cuts_clear_prediction() {
        let mut tracker = PoseTracker::new();
        let v = test_view([0.0; 3], 0.0, 0.0);
        let c = ConsumedInput { first: true, frame_ns: 10_000_000, mouse_ts: 9_000_000,
            scale: [0.001, -0.001], ..Default::default() };
        tracker.predict(&v, c, c.frame_ns, 0, false, [0.0; 2]);
        let c2 = ConsumedInput { frame_ns: 30_000_000, mouse_ts: 29_000_000, mouse_x: 10, ..c };
        let c3 = ConsumedInput { frame_ns: 50_000_000, mouse_ts: 49_000_000, mouse_x: 20, ..c };
        tracker.latest = Some((build_target_view(&v, 0.02, 0.0), c3));
        tracker.push_mouse(48_000_000, 20, 0);
        let pred = tracker.predict(&build_target_view(&v, 0.01, 0.0), c2, 51_000_000, 0, false, [0.0; 2]);
        assert!(pred.newer && (pred.raw[0] - 0.01).abs() < 1e-8);
        assert!(pred.turn[0] > 0.0 && pred.radius == 0.0);
        assert_eq!(tracker.predict(&v, c3, 52_000_000, 0, true, [0.0; 2]).turn, [0.0; 2]);
    }

    #[test]
    fn confidence_and_zoom_recalibrate_without_an_on_off_threshold() {
        let mut a = AxisCalibrator::new(6.0, 4000.0, 2e-5);
        a.observe_mouse(10.0, 0.01, 0.001, 0.0);
        assert!(a.weighted_scale() > 0.0 && a.weighted_scale() < 0.001);
        a.observe_mouse(10.0, -0.005, -0.0005, 0.001);
        assert!(a.weighted_scale() < 0.0 && a.weighted_scale() > -0.0005);
    }

    #[test]
    fn soft_clamp_stays_below_gather_threshold() {
        let lim = 1.9_f64.to_radians();
        assert!((soft_clamp(0.01, lim) - 0.01).abs() < 1e-9);
        assert!(soft_clamp(0.5, lim) < lim);
        assert!(soft_clamp(-0.5, lim) > -lim);
    }
}
