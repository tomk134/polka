//! DualSense haptics (`LARP_DS_HAPTICS`, default on when a PlayStation
//! controller is detected; `0` disables): the PS5 build's haptic sounds,
//! played on the controller's actuators. Ported from lobomfz/VIctory-xmem#273
//! (`crates/victory-loader/src/haptics.rs`, f9b5585), Windows only.
//!
//! Sounds meant for the pad's actuators carry effect route 7, which both
//! builds' mixers send to the `PadHaptics` mix group. A mix group is one of
//! the title's software submixes: per channel, a buffer of 256 floats each
//! mixer frame (pointers at group+0x670, channel count at group+0x7d0). The
//! PS5 build hands that stereo submix to its pad's haptics port; the Xbox
//! build makes the same group but gives it no output (no sends, nothing at
//! group+0x7b0), so it reaches no speaker.
//!
//! A hook in front of the mixer's per-group output step (`0x144e59960`, run
//! on the title's mixer thread once per frame for each live group) copies
//! that group's two channels into a ring; a thread of ours plays the ring on
//! channels 3 and 4 (the actuators) of the controller's 4-channel USB audio
//! endpoint, "Speakers (DualSense Wireless Controller)", through WASAPI in
//! shared mode. Channel 2 is the pad's speaker, which gets the PS5's `Pad`
//! group (`speaker`); channel 1 stays silent. When the groups have nothing to
//! play the title skips them, and the endpoint plays silence.
//!
//! Gain: the title's audio settings give the group `Haptics_PS5_Gain`
//! (+20 dB) on the PS5 and `Haptics_XBOX_Gain` (0 dB) on the Xbox; the read of
//! the Xbox name is pointed at the PS5's. `LARP_HAPTICS_GAIN_DB` adds to it
//! (0 by default).
//!
//! What the actuators get: the DualSense takes every 16th sample of the
//! 48 kHz USB stream without filtering it first, so a tone above 1.5 kHz folds
//! back below it. The PS5 sends 3 kHz samples, which hold nothing above
//! 1.5 kHz; here each channel is clamped and low-passed below that ([`Band`]).
//! The gain, the filter and the streams' timing ([`Stream`]) are ported from
//! Chris346logo/dualsense-ps5-parity 1.3 (GPL-3.0-or-later).
//!
//! Over Bluetooth there is no such endpoint: `bluetooth` sends both in the
//! pad's reports.
//! `LARP_HAPTICS_LOG=1` logs the group's state once and the levels and frame
//! counts every few seconds.

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicUsize, Ordering};
#[cfg(windows)]
use std::sync::Condvar;
use std::sync::{LazyLock, Mutex};
use std::time::{Duration, Instant};

pub(super) mod bluetooth;
mod sides;
pub(super) use sides::levels;
#[cfg(all(windows, feature = "diagnostics"))]
mod cadence;

/// The mixer's per-group output step (title offset) and its first 17 bytes
/// (`push rsi; push rdi; push rbx; sub rsp, 0xa0; mov rsi, [rcx+0x7b0]`, all
/// position independent).
const OUTPUT_STEP: usize = 0x4e5_9960;
const OUTPUT_PROLOGUE: [u8; 17] = [
    0x56, 0x57, 0x53, 0x48, 0x81, 0xec, 0xa0, 0x00, 0x00, 0x00, 0x48, 0x8b, 0xb1, 0xb0, 0x07, 0x00,
    0x00,
];
/// The mix group manager (a pointer, title offset) and the `PadHaptics`
/// group's index (u16, a field of the audio engine object at 0x14aa31d00).
pub(super) const MANAGER: usize = 0xa92_4088;
const PAD_HAPTICS_ID: usize = 0xaa3_6944;
/// In the manager: group count (u32) and the groups (pointer).
pub(super) const GROUP_COUNT: usize = 0x14;
pub(super) const GROUPS: usize = 0x18;
pub(super) const GROUP_SIZE: usize = 0x820;
/// In a group: channel buffer pointers, channel count, output object,
/// output (send) count.
pub(super) const GROUP_BUFFERS: usize = 0x670;
pub(super) const GROUP_CHANNELS: usize = 0x7d0;
const GROUP_OUTPUT: usize = 0x7b0;
const GROUP_SENDS: usize = 0x7cc;

/// Samples per channel in a mixer frame.
pub(super) const FRAME: usize = 256;
/// The mixer's and the controller's rate.
const RATE: u32 = 48_000;
/// Ring capacity in stereo frames (~85 ms); older audio is dropped beyond it.
const RING: usize = 4096;
/// On top of the title's own gain for the group (the PS5's).
const DEFAULT_GAIN_DB: f32 = 0.0;

/// `mov edx, joaat("Haptics_XBOX_Gain")` in the audio settings'
/// registration, and the same with the PS5 build's `Haptics_PS5_Gain`.
const GAIN_NAME: usize = 0x5ad_0dd4;
const XBOX_GAIN: [u8; 5] = [0xba, 0x1b, 0x18, 0x13, 0xf6];
const PS5_GAIN: [u8; 5] = [0xba, 0x79, 0xf1, 0x2a, 0xe4];

static IMAGE: AtomicUsize = AtomicUsize::new(0);
static TRAMPOLINE: AtomicUsize = AtomicUsize::new(0);
static HOOKED: AtomicBool = AtomicBool::new(false);
static PLAYER_STARTED: AtomicBool = AtomicBool::new(false);
static ACTIVE: AtomicBool = AtomicBool::new(false);
static LIVE_DISABLED: AtomicBool = AtomicBool::new(false);
static STOPPING: AtomicBool = AtomicBool::new(false);
static LOG: AtomicBool = AtomicBool::new(false);
static DESCRIBED: AtomicBool = AtomicBool::new(false);
/// Linear gain, as f32 bits.
static GAIN: AtomicU32 = AtomicU32::new(0);

/// Filter length: a Kaiser-windowed sinc (beta 5) cut at 1.3 kHz, 385 taps
/// at 48 kHz (4 ms delay). Flat to 1.1 kHz (-1.2 dB at 1.2 kHz), and at
/// least 53 dB down from 1.5 kHz on, where the pad's 3 kHz would fold it.
const TAPS: usize = 385;
const CUTOFF_HZ: f64 = 1300.0;
const BETA: f64 = 5.0;
/// 48 kHz to the pad's 3 kHz.
#[cfg(test)]
const STEP: usize = 16;

static FILTER: LazyLock<[f32; TAPS]> = LazyLock::new(|| {
    // The zeroth-order modified Bessel function of the first kind.
    let i0 = |x: f64| {
        let (mut sum, mut term, mut k) = (1.0, 1.0, 1.0);
        while term > 1e-12 * sum {
            term *= (x / (2.0 * k)).powi(2);
            sum += term;
            k += 1.0;
        }
        sum
    };
    let middle = (TAPS - 1) as f64 / 2.0;
    let cut = 2.0 * CUTOFF_HZ / f64::from(RATE);
    let taps: Vec<f64> = (0..TAPS)
        .map(|n| {
            let m = n as f64 - middle;
            let sinc = if m == 0.0 { 1.0 } else { (std::f64::consts::PI * cut * m).sin() / (std::f64::consts::PI * cut * m) };
            let r = m / middle;
            sinc * i0(BETA * (1.0 - r * r).sqrt()) / i0(BETA)
        })
        .collect();
    let sum: f64 = taps.iter().sum();
    std::array::from_fn(|n| (taps[n] / sum) as f32)
});

/// One stream's way to the pad: per channel, clamped to -1..1 and
/// low-passed.
struct Band {
    /// Each channel's last [`TAPS`] samples, twice over (a window is then
    /// one slice, oldest first).
    history: Box<[[f32; 2 * TAPS]; 2]>,
    at: usize,
}

impl Band {
    fn new() -> Band {
        Band {
            history: Box::new([[0.0; 2 * TAPS]; 2]),
            at: 0,
        }
    }

    /// The pad's sample for the next stream frame.
    fn push(&mut self, frame: [f32; 2]) -> [f32; 2] {
        for (history, x) in self.history.iter_mut().zip(frame) {
            let x = if x.is_finite() { x.clamp(-1.0, 1.0) } else { 0.0 };
            history[self.at] = x;
            history[self.at + TAPS] = x;
        }
        self.at = (self.at + 1) % TAPS;
        let at = self.at;
        self.history.each_ref().map(|history| dot(&history[at..at + TAPS], &FILTER[..]).clamp(-1.0, 1.0))
    }

    fn reset(&mut self) {
        *self = Band::new();
    }
}

/// `a . b`, in eight lanes (vectorised).
fn dot(a: &[f32], b: &[f32]) -> f32 {
    let mut lanes = [0f32; 8];
    let (a8, b8) = (a.chunks_exact(8), b.chunks_exact(8));
    let tail: f32 = a8.remainder().iter().zip(b8.remainder()).map(|(x, y)| x * y).sum();
    for (x, y) in a8.zip(b8) {
        for i in 0..8 {
            lanes[i] += x[i] * y[i];
        }
    }
    lanes.iter().sum::<f32>() + tail
}

/// A sound starts playing once this much of it is queued (16 ms; the
/// mixer's frames come in bursts, and the endpoint's queue rides them
/// out), or its first frame has waited as long (a shorter sound).
const START: usize = 768;
const START_WAIT: Duration = Duration::from_millis(16);
/// The endpoint is kept at most this full (24 ms).
const TARGET: u32 = 1152;
/// More than this queued in all (60 ms: the mixer's clock well ahead of
/// the pad's) goes back to [`START`], the oldest frames dropped.
const MOST: usize = 2880;
/// Once the queue is empty, the endpoint is kept from running dry with
/// silence (above 3 ms, topped up by 2 ms), which also plays out the
/// filter's tail...
const LOW: u32 = 144;
const TOP_UP: u32 = 96;
/// ...until this much silence (50 ms): the sound is over.
const QUIET: usize = 2400;
/// One stream's way to the endpoint: a sound starts once [`START`] of it
/// is queued (or its first frame has waited [`START_WAIT`]) and ends after
/// [`QUIET`] frames with nothing from it.
#[derive(Default)]
struct Stream {
    playing: bool,
    waiting: Option<Instant>,
    quiet: usize,
}

impl Stream {
    /// Whether to take its frames now, with `queued` of them waiting.
    fn ready(&mut self, queued: usize) -> bool {
        if self.playing {
            return true;
        }
        if queued == 0 {
            self.waiting = None;
            return false;
        }
        let since = *self.waiting.get_or_insert_with(Instant::now);
        if queued < START && since.elapsed() < START_WAIT {
            return false;
        }
        *self = Stream { playing: true, waiting: None, quiet: 0 };
        true
    }

    /// After `n` frames went out, `real` of them its own: false once the
    /// sound is over.
    fn played(&mut self, n: usize, real: usize) -> bool {
        self.quiet = if real > 0 { 0 } else { self.quiet + n };
        if self.quiet >= QUIET {
            self.playing = false;
        }
        self.playing
    }
}

/// The oldest frames to drop from `queued` when it and the endpoint's
/// `padding` together pass [`MOST`] (the mixer's clock ahead of the
/// pad's): back to [`START`].
fn excess(queued: usize, padding: u32) -> usize {
    let total = queued + padding as usize;
    if total > MOST { (total - START).min(queued) } else { 0 }
}

/// Whether the pad's endpoint is open.
static PLAYING: AtomicBool = AtomicBool::new(false);

/// Whether the haptics go to the pad: the PS5's behaviour that goes with
/// them (`engine_haptics`, `ps5_rumble`) is on only then.
pub(super) fn playing() -> bool {
    PLAYING.load(Ordering::Relaxed) && ACTIVE.load(Ordering::Relaxed)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum HapticsSetting {
    Off,
    Auto,
    ForceOn,
}

fn parse_haptics_setting(raw: Option<&str>) -> HapticsSetting {
    let Some(val) = raw.map(str::trim) else {
        return HapticsSetting::Auto;
    };
    if val.is_empty() {
        return HapticsSetting::Auto;
    }
    if val == "0"
        || val.eq_ignore_ascii_case("off")
        || val.eq_ignore_ascii_case("false")
        || val.eq_ignore_ascii_case("no")
    {
        return HapticsSetting::Off;
    }
    if val == "1"
        || val.eq_ignore_ascii_case("on")
        || val.eq_ignore_ascii_case("true")
        || val.eq_ignore_ascii_case("yes")
    {
        return HapticsSetting::ForceOn;
    }
    HapticsSetting::Auto
}

/// Stereo frames from the mixer to the player.
struct Ring {
    data: Box<[[f32; 2]]>,
    start: usize,
    len: usize,
    /// For the log: mixer frames seen, frames dropped, peak before gain.
    frames: u64,
    dropped: u64,
    peak: f32,
}

impl Ring {
    fn new(capacity: usize) -> Self {
        Self {
            data: vec![[0.0; 2]; capacity].into_boxed_slice(),
            start: 0,
            len: 0,
            frames: 0,
            dropped: 0,
            peak: 0.0,
        }
    }

    fn push(&mut self, left: &[f32], right: &[f32]) {
        let cap = self.data.len();
        for (&l, &r) in left.iter().zip(right) {
            if self.len == cap {
                self.start = (self.start + 1) % cap;
                self.len -= 1;
                self.dropped += 1;
            }
            self.data[(self.start + self.len) % cap] = [l, r];
            self.len += 1;
            self.peak = self.peak.max(l.abs()).max(r.abs());
        }
        self.frames += 1;
    }

    /// Takes up to `out.len()` frames; returns how many.
    fn pop_into(&mut self, out: &mut [[f32; 2]]) -> usize {
        let n = out.len().min(self.len);
        let cap = self.data.len();
        for (i, o) in out[..n].iter_mut().enumerate() {
            *o = self.data[(self.start + i) % cap];
        }
        self.start = (self.start + n) % cap;
        self.len -= n;
        n
    }

    /// Drops the oldest frames beyond `max`, so latency stays bounded when
    /// the mixer runs a little faster than the controller.
    fn trim(&mut self, max: usize) {
        if self.len > max {
            let extra = self.len - max;
            self.start = (self.start + extra) % self.data.len();
            self.len = max;
            self.dropped += extra as u64;
        }
    }

    /// Whether nothing in it is louder than `floor`.
    fn silent(&self, floor: f32) -> bool {
        let cap = self.data.len();
        (0..self.len).all(|i| self.data[(self.start + i) % cap].iter().all(|x| x.abs() <= floor))
    }

    fn clear(&mut self) {
        self.start = 0;
        self.len = 0;
    }
}

static RING_STATE: Mutex<Option<Ring>> = Mutex::new(None);

fn lock() -> std::sync::MutexGuard<'static, Option<Ring>> {
    RING_STATE.lock().unwrap_or_else(|e| e.into_inner())
}

/// Writes `frames` (stereo, before gain) into `out`, an interleaved buffer of
/// `channels` channels, on channels 3 and 4; every other channel is zero.
fn interleave(frames: &[[f32; 2]], gain: f32, channels: usize, out: &mut [f32]) {
    out.fill(0.0);
    if channels < 4 {
        return;
    }
    for (frame, o) in frames.iter().zip(out.chunks_exact_mut(channels)) {
        o[2] = (frame[0] * gain).clamp(-1.0, 1.0);
        o[3] = (frame[1] * gain).clamp(-1.0, 1.0);
    }
}

/// The actuator gain's range in dB, for the variable and the F10 row alike.
const GAIN_DB_RANGE: std::ops::RangeInclusive<f32> = -24.0..=24.0;

/// The linear actuator gain for `db`, clamped to [`GAIN_DB_RANGE`]; `None`
/// for NaN or an infinity.
fn linear_gain(db: f32) -> Option<f32> {
    db.is_finite().then(|| 10f32.powf(db.clamp(*GAIN_DB_RANGE.start(), *GAIN_DB_RANGE.end()) / 20.0))
}

/// The start gain from `LARP_HAPTICS_GAIN_DB`'s text: [`DEFAULT_GAIN_DB`]
/// when it is unset or not a number, and clamped like the F10 row, so a
/// value such as `40` cannot turn every effect into a clipped full-strength
/// buzz.
fn gain_from_text(text: Option<&str>) -> f32 {
    let db = text.and_then(|v| v.trim().parse::<f32>().ok()).filter(|db| db.is_finite());
    if let Some(db) = db.filter(|db| !GAIN_DB_RANGE.contains(db)) {
        tracing::warn!(db, "LARP_HAPTICS_GAIN_DB is outside -24..+24 dB; clamped");
    }
    db.and_then(linear_gain).unwrap_or_else(|| 10f32.powf(DEFAULT_GAIN_DB / 20.0))
}

fn gain_from_env() -> f32 {
    gain_from_text(std::env::var("LARP_HAPTICS_GAIN_DB").ok().as_deref())
}

/// The `PadHaptics` group, once the title has made it.
///
/// # Safety
/// The title's image is mapped at `base`.
unsafe fn pad_haptics_group(base: usize) -> Option<usize> {
    // SAFETY: globals of the mapped image; the manager and its groups are the
    // title's, alive while its mixer runs.
    unsafe {
        let manager = std::ptr::read_volatile((base + MANAGER) as *const usize);
        if manager == 0 {
            return None;
        }
        let id = std::ptr::read_volatile((base + PAD_HAPTICS_ID) as *const u16);
        let count = std::ptr::read_volatile((manager + GROUP_COUNT) as *const u32);
        let groups = std::ptr::read_volatile((manager + GROUPS) as *const usize);
        (id != 0xffff && u32::from(id) < count && groups != 0)
            .then(|| groups + usize::from(id) * GROUP_SIZE)
    }
}

/// In front of the mixer's per-group output step.
unsafe extern "system" fn output_step(group: usize) -> usize {
    #[cfg(all(windows, feature = "diagnostics"))]
    // SAFETY: the displaced prologue reads this live group's output object.
    unsafe {
        cadence::observe(group);
    }
    let feedback = super::Feedback::current();
    if feedback.enabled() && ACTIVE.load(Ordering::Relaxed) {
        let base = IMAGE.load(Ordering::Relaxed);
        // SAFETY: the title's group, on its mixer thread, after the frame's mix and effects.
        unsafe {
            if pad_haptics_group(base) == Some(group) {
                take(group, feedback);
            }
        }
    }
    // SAFETY: the mapped image and a live group, on the title's mixer thread,
    // before any other group reads this one.
    unsafe {
        if super::speaker::is_pad(group) {
            super::speaker::take(group);
        } else if let Some(bus) = super::speaker::bus(IMAGE.load(Ordering::Relaxed), group) {
            super::speaker::take_bus(group, bus);
        }
    }
    let original = TRAMPOLINE.load(Ordering::Relaxed);
    // SAFETY: our trampoline executes the displaced prologue and jumps back.
    unsafe { std::mem::transmute::<usize, unsafe extern "system" fn(usize) -> usize>(original)(group) }
}

/// Copies the group's frame into the ring.
///
/// # Safety
/// `group` is the title's `PadHaptics` group, during its output step.
unsafe fn take(group: usize, feedback: super::Feedback) {
    // SAFETY: fields of the title's group; its buffers hold FRAME floats each.
    unsafe {
        let channels = std::ptr::read_volatile((group + GROUP_CHANNELS) as *const u32) as usize;
        let buffers = (group + GROUP_BUFFERS) as *const *const f32;
        if LOG.load(Ordering::Relaxed) && !DESCRIBED.swap(true, Ordering::Relaxed) {
            tracing::info!(
                group = format_args!("{group:#x}"),
                channels,
                output = format_args!(
                    "{:#x}",
                    std::ptr::read_volatile((group + GROUP_OUTPUT) as *const usize)
                ),
                sends = std::ptr::read_volatile((group + GROUP_SENDS) as *const u32),
                "haptics: first PadHaptics frame"
            );
        }
        if channels == 0 {
            return;
        }
        let left = *buffers;
        let right = if channels >= 2 { *buffers.add(1) } else { left };
        if left.is_null() || right.is_null() {
            return;
        }
        let left = std::slice::from_raw_parts(left, FRAME);
        let right = std::slice::from_raw_parts(right, FRAME);
        if feedback.allows() {
            // The mixer's thread alone comes here.
            static APART: Mutex<(sides::Sides, [Vec<f32>; 2])> = Mutex::new((sides::Sides::new(), [Vec::new(), Vec::new()]));
            let strength = super::options::chosen(larp_game::settings::ControllerOption::StrongerSide).unwrap_or(0.0);
            let mut held = APART.lock().unwrap_or_else(|e| e.into_inner());
            let (apart, out) = &mut *held;
            apart.apply([left, right], strength, out);
            if let Some(ring) = lock().as_mut() {
                ring.push(&out[0], &out[1]);
            }
        }
    }
}

/// Starts the WASAPI player thread and enables ring capture once (at startup
/// when a PlayStation pad is present or `LARP_DS_HAPTICS=1`, or later when a
/// PlayStation pad connects after launch).
#[cfg(windows)]
fn start_player() {
    if STOPPING.load(Ordering::Acquire) || PLAYER_STARTED.swap(true, Ordering::AcqRel) {
        return;
    }
    *lock() = Some(Ring::new(RING));
    ACTIVE.store(true, Ordering::Release);
    if let Err(e) = std::thread::Builder::new()
        .name("larp-haptics".into())
        .spawn(player::run)
    {
        ACTIVE.store(false, Ordering::Release);
        PLAYER_STARTED.store(false, Ordering::Release);
        tracing::warn!(error = %e, "haptics: the player thread did not start");
        return;
    }
    tracing::info!(
        gain_db = format_args!(
            "{:.1}",
            20.0 * f32::from_bits(GAIN.load(Ordering::Relaxed)).log10()
        ),
        log = LOG.load(Ordering::Relaxed),
        "haptics: the PadHaptics submix goes to the DualSense's actuators (LARP_DS_HAPTICS, LARP_HAPTICS_GAIN_DB, LARP_HAPTICS_LOG)"
    );
}

#[cfg(windows)]
static WAKE_SEQ: Mutex<u64> = Mutex::new(0);
#[cfg(windows)]
static WAKE: Condvar = Condvar::new();

#[cfg(windows)]
fn wake_seq() -> u64 {
    *WAKE_SEQ
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

#[cfg(windows)]
fn wake_player() {
    let mut seq = WAKE_SEQ
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    *seq = seq.wrapping_add(1);
    WAKE.notify_all();
}

#[cfg(windows)]
fn wait_for_retry(since_seq: u64, timeout: std::time::Duration) {
    let guard = WAKE_SEQ
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    let _ = WAKE.wait_timeout_while(guard, timeout, |seq| {
        *seq == since_seq && !STOPPING.load(Ordering::Acquire)
    });
}

/// Called by [`super::playstation`] when a PlayStation pad connects after
/// launch so USB PadHaptics starts automatically even if the pad was asleep or
/// unplugged at startup, and wakes an already-running player thread immediately
/// on USB replug instead of waiting out the 3-second retry sleep.
#[cfg(windows)]
pub(super) fn on_playstation_connected() {
    if HOOKED.load(Ordering::Acquire)
        && !STOPPING.load(Ordering::Acquire)
        && !LIVE_DISABLED.load(Ordering::Acquire)
    {
        start_player();
        wake_player();
    }
}

/// Updates the USB actuator gain live in dB (clamped to `-24..=24` dB).
#[allow(dead_code)] // live F10 setting in LarpCity; VODKA sets it at start
pub(super) fn set_gain_db(db: f32) {
    if let Some(linear) = linear_gain(db) {
        GAIN.store(linear.to_bits(), Ordering::Relaxed);
    }
}

/// Whether the PadHaptics mixer hook is installed (so live toggling is available).
#[cfg(windows)]
#[allow(dead_code)] // live F10 setting in LarpCity; VODKA sets it at start
pub(super) fn is_hooked() -> bool {
    HOOKED.load(Ordering::Acquire)
}

/// Applies a live USB PadHaptics mode (`"0"`, `"1"`, or `"auto"`) from the F10
/// menu. Returns `true` if applied immediately, or `false` if the mixer hook
/// was disabled at startup (requires restart).
#[cfg(windows)]
#[allow(dead_code)] // live F10 setting in LarpCity; VODKA sets it at start
pub(super) fn set_live_mode(mode: &str) -> bool {
    if !HOOKED.load(Ordering::Acquire) || STOPPING.load(Ordering::Acquire) {
        return false;
    }
    match parse_haptics_setting(Some(mode)) {
        HapticsSetting::Off => {
            LIVE_DISABLED.store(true, Ordering::Release);
            ACTIVE.store(false, Ordering::Release);
            if let Some(ring) = lock().as_mut() {
                ring.clear();
            }
        }
        HapticsSetting::ForceOn => {
            LIVE_DISABLED.store(false, Ordering::Release);
            if PLAYER_STARTED.load(Ordering::Acquire) {
                ACTIVE.store(true, Ordering::Release);
            } else {
                start_player();
            }
        }
        HapticsSetting::Auto => {
            LIVE_DISABLED.store(false, Ordering::Release);
            if super::playstation::present() {
                if PLAYER_STARTED.load(Ordering::Acquire) {
                    ACTIVE.store(true, Ordering::Release);
                } else {
                    start_player();
                }
            } else {
                ACTIVE.store(false, Ordering::Release);
                if let Some(ring) = lock().as_mut() {
                    ring.clear();
                }
            }
        }
    }
    true
}

/// Drop mixed audio without tearing down the controller or overriding the
/// user's choice of haptics backend.
pub(super) fn clear_pending() {
    if let Some(ring) = lock().as_mut() {
        ring.clear();
    }
}

/// Stops ring capture and signals the WASAPI player thread to stop on exit.
/// Safe and idempotent when called repeatedly or when haptics was never started.
#[cfg(windows)]
pub(super) fn stop() {
    STOPPING.store(true, Ordering::Release);
    ACTIVE.store(false, Ordering::Release);
    clear_pending();
    wake_player();
}

#[cfg(all(windows, test))]
pub(super) fn player_started_for_test() -> bool {
    PLAYER_STARTED.load(Ordering::Acquire)
}

#[cfg(all(windows, test))]
pub(super) fn reset_for_test() {
    STOPPING.store(false, Ordering::Release);
    ACTIVE.store(false, Ordering::Release);
    LIVE_DISABLED.store(false, Ordering::Release);
}

#[cfg(windows)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum HookDisabledBy {
    Haptics,
    DualSense,
}

// Only Auto consults the HID setting. Explicit haptics can use USB audio
// independently of HID.
#[cfg(windows)]
fn hook_disabled_by(
    setting: HapticsSetting,
    mode: impl FnOnce() -> super::playstation::Mode,
) -> Option<HookDisabledBy> {
    match setting {
        HapticsSetting::Off => Some(HookDisabledBy::Haptics),
        HapticsSetting::Auto if mode() == super::playstation::Mode::Off => {
            Some(HookDisabledBy::DualSense)
        }
        HapticsSetting::Auto | HapticsSetting::ForceOn => None,
    }
}

/// Points the group's gain at the PS5's name.
///
/// # Safety
/// The image of `size` bytes at `base` stays mapped and nothing of it runs yet.
#[cfg(windows)]
unsafe fn patch_gain(base: usize, size: usize) -> Result<(), String> {
    if GAIN_NAME + XBOX_GAIN.len() > size {
        return Err("the image is too small".into());
    }
    // SAFETY: the caller's; the bytes are compared first.
    unsafe { larp_loader::patch(base + GAIN_NAME, &XBOX_GAIN, &PS5_GAIN) }.map_err(|e| e.to_string())
}

/// Puts the hook in front of the mixer's output step and starts the player
/// when enabled (on by default when a PlayStation controller is detected or
/// connects later; `LARP_DS_HAPTICS=0` disables it).
///
/// # Safety
/// The image of `size` bytes at `base` stays mapped and nothing of it runs yet.
#[cfg(windows)]
pub(super) unsafe fn apply_asked(base: usize, size: usize) {
    use windows_sys::Win32::System::Memory::{
        MEM_COMMIT, MEM_RESERVE, PAGE_EXECUTE_READWRITE, VirtualAlloc, VirtualProtect,
    };
    let setting = parse_haptics_setting(std::env::var("LARP_DS_HAPTICS").ok().as_deref());
    match hook_disabled_by(setting, super::playstation::mode) {
        Some(HookDisabledBy::Haptics) => {
            #[cfg(feature = "diagnostics")]
            cadence::on_hook(Err(
                "LARP_DS_HAPTICS=0 disables the mixer hook. Restore Auto for haptics and DualSense, then restart.",
            ));
            tracing::debug!("haptics: disabled by LARP_DS_HAPTICS=0");
            return;
        }
        Some(HookDisabledBy::DualSense) => {
            #[cfg(feature = "diagnostics")]
            cadence::on_hook(Err(
                "LARP_DUALSENSE=0 disables the mixer hook with automatic haptics. Restore Auto for DualSense and restart.",
            ));
            tracing::debug!("haptics: skipped because LARP_DUALSENSE=0");
            return;
        }
        None => {}
    }
    LOG.store(super::playstation::env_flag("LARP_HAPTICS_LOG"), Ordering::Relaxed);
    if OUTPUT_STEP + OUTPUT_PROLOGUE.len() > size {
        #[cfg(feature = "diagnostics")]
        cadence::on_hook(Err("mixer output step outside the main image"));
        return;
    }
    let at = base + OUTPUT_STEP;
    // SAFETY: inside the mapped image (checked above); nothing runs yet.
    let found = unsafe { std::slice::from_raw_parts(at as *const u8, OUTPUT_PROLOGUE.len()) };
    if found != OUTPUT_PROLOGUE {
        #[cfg(feature = "diagnostics")]
        cadence::on_hook(Err("unexpected mixer output step prologue"));
        tracing::warn!(
            "haptics: not hooked, the mixer's output step is not the expected code (another build?)"
        );
        return;
    }
    let jump = |to: usize| -> [u8; 14] {
        let mut j = [0xff, 0x25, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
        j[6..].copy_from_slice(&(to as u64).to_le_bytes());
        j
    };
    // SAFETY: a fresh page of our own for the trampoline.
    let trampoline = unsafe {
        VirtualAlloc(
            std::ptr::null(),
            64,
            MEM_COMMIT | MEM_RESERVE,
            PAGE_EXECUTE_READWRITE,
        )
    }
    .cast::<u8>();
    if trampoline.is_null() {
        #[cfg(feature = "diagnostics")]
        cadence::on_hook(Err("mixer trampoline allocation failed"));
        return;
    }
    // SAFETY: our page: the displaced prologue, then a jump back after it.
    unsafe {
        std::ptr::copy_nonoverlapping(OUTPUT_PROLOGUE.as_ptr(), trampoline, OUTPUT_PROLOGUE.len());
        let back = jump(at + OUTPUT_PROLOGUE.len());
        std::ptr::copy_nonoverlapping(
            back.as_ptr(),
            trampoline.add(OUTPUT_PROLOGUE.len()),
            back.len(),
        );
    }
    GAIN.store(gain_from_env().to_bits(), Ordering::Relaxed);
    TRAMPOLINE.store(trampoline as usize, Ordering::Relaxed);
    IMAGE.store(base, Ordering::Relaxed);
    let mut patch = [0x90u8; OUTPUT_PROLOGUE.len()];
    patch[..14].copy_from_slice(&jump(
        output_step as unsafe extern "system" fn(usize) -> usize as usize,
    ));
    let mut old = 0;
    // SAFETY: the title's function head (checked above), made writable for the write and put back.
    unsafe {
        if VirtualProtect(
            at as *const _,
            patch.len(),
            PAGE_EXECUTE_READWRITE,
            &mut old,
        ) == 0
        {
            #[cfg(feature = "diagnostics")]
            cadence::on_hook(Err("mixer output step not writable"));
            tracing::warn!("haptics: not hooked, the mixer's code would not become writable");
            return;
        }
        std::ptr::copy_nonoverlapping(patch.as_ptr(), at as *mut u8, patch.len());
        VirtualProtect(at as *const _, patch.len(), old, &mut old);
    }
    HOOKED.store(true, Ordering::Release);
    // SAFETY: as this function's contract.
    let parts = unsafe { [("PS5 gain", patch_gain(base, size)), ("PS5 engine settings", super::engine_haptics::install(base, size))] };
    for (what, result) in parts {
        match result {
            Ok(()) => tracing::info!("haptics: {what}: as on the PS5"),
            Err(why) => tracing::warn!("haptics: {what}: not placed: {why}"),
        }
    }
    // SAFETY: as this function's contract.
    match unsafe { super::speaker::install(base, size) } {
        Ok(()) => tracing::info!(
            "controller speaker: ready (phone, calls and police radio play on a USB DualSense; LARP_DS_SPEAKER=both adds the normal output, 0 disables)"
        ),
        Err(why) => tracing::warn!("controller speaker: not installed: {why}"),
    }
    #[cfg(feature = "diagnostics")]
    cadence::on_hook(Ok(()));
    if setting == HapticsSetting::ForceOn || super::playstation::present() {
        start_player();
    } else {
        tracing::info!(
            "haptics: mixer hook ready in standby (will start automatically when a PlayStation pad connects; LARP_DS_HAPTICS=0 disables)"
        );
    }
}

/// Plays the ring on the controller's audio endpoint.
#[cfg(windows)]
mod player {
    use super::super::{Feedback, playstation, speaker};
    use super::{
        Band, GAIN, LOG, LOW, PLAYING, RATE, STOPPING, Stream, TARGET, TOP_UP, excess, interleave, lock,
    };
    use std::sync::atomic::Ordering;
    use std::time::{Duration, Instant};

    use windows::Win32::Foundation::PROPERTYKEY;
    use windows::Win32::Media::Audio::Endpoints::IAudioEndpointVolume;
    use windows::Win32::Media::Audio::{
        AUDCLNT_SHAREMODE_SHARED, DEVICE_STATE_ACTIVE, IAudioClient, IAudioRenderClient, IMMDevice,
        IMMDeviceEnumerator, MMDeviceEnumerator, eRender,
    };
    use windows::Win32::System::Com::StructuredStorage::PropVariantClear;
    use windows::Win32::System::Com::{
        CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree,
        STGM_READ,
    };
    use windows::Win32::System::Variant::{VT_LPWSTR, VT_UI4};
    use windows::core::GUID;

    /// `PKEY_Device_FriendlyName`.
    const FRIENDLY_NAME: PROPERTYKEY = PROPERTYKEY {
        fmtid: GUID::from_u128(0xa45c254e_df1c_4efd_8020_67d146a850e0),
        pid: 14,
    };
    /// `PKEY_AudioEndpoint_Disable_SysFx`: 0 when Windows' audio
    /// enhancements are on for the device.
    const DISABLE_SYSFX: PROPERTYKEY = PROPERTYKEY {
        fmtid: GUID::from_u128(0x1da5d803_d492_4edd_8c23_e0c0ffee7f0e),
        pid: 5,
    };
    /// Buffer asked of WASAPI (100 ns units).
    const BUFFER_HNS: i64 = 400_000;
    /// `WAVE_FORMAT_IEEE_FLOAT` and `WAVE_FORMAT_EXTENSIBLE`.
    const FLOAT_TAG: u16 = 3;
    const EXTENSIBLE_TAG: u16 = 0xfffe;
    /// `KSDATAFORMAT_SUBTYPE_IEEE_FLOAT`.
    const FLOAT_SUBTYPE: GUID = GUID::from_u128(0x00000003_0000_0010_8000_00aa00389b71);

    pub fn run() {
        // SAFETY: COM on this thread of ours.
        if let Err(e) = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) }.ok() {
            tracing::warn!(error = %e, "haptics: no COM; not played");
            return;
        }
        let mut announced = false;
        // Looks without a pause for a pad's endpoint: Windows adds it up to a
        // few seconds after the pad itself.
        let mut soon = 0u32;
        // A pad (this connection of it) whose link did not carry the stream.
        let mut given_up = None;
        while !STOPPING.load(Ordering::Acquire) {
            let before_probe = super::wake_seq();
            if let Some(id) = playstation::media_pad() {
                if given_up != Some(id) {
                    announced = false;
                    soon = 20;
                    let played = super::bluetooth::play(id);
                    speaker::route(false);
                    PLAYING.store(false, Ordering::Release);
                    if let Err(why) = played {
                        given_up = Some(id);
                        tracing::warn!(why, "haptics: this Bluetooth link does not carry them; plain rumble, and the speaker's sounds on the normal output, until the pad reconnects");
                    }
                    super::clear_pending();
                    super::wait_for_retry(before_probe, Duration::from_millis(250));
                    continue;
                }
                super::clear_pending();
                super::wait_for_retry(before_probe, Duration::from_secs(1));
                continue;
            }
            // SAFETY: COM calls with parameters built here.
            match unsafe { find() } {
                Ok(Some((device, name))) => {
                    announced = false;
                    // SAFETY: as above.
                    let played = unsafe { play(&device, &name) };
                    speaker::route(false);
                    PLAYING.store(false, Ordering::Release);
                    if let Err(e) = played {
                        if !STOPPING.load(Ordering::Acquire) {
                            tracing::warn!(error = %e, "haptics: playback stopped; looking for the controller again");
                        }
                    }
                }
                Ok(None) if !announced => {
                    tracing::warn!(
                        "haptics: no DualSense to play on yet (USB or Bluetooth); looking again every few seconds"
                    );
                    announced = true;
                }
                Ok(None) => {}
                Err(e) => tracing::warn!(error = %e, "haptics: could not list audio endpoints"),
            }
            if let Some(ring) = lock().as_mut() {
                ring.clear();
            }
            if STOPPING.load(Ordering::Acquire) {
                break;
            }
            let pause = if soon > 0 { Duration::from_millis(300) } else { Duration::from_secs(3) };
            soon = soon.saturating_sub(1);
            super::wait_for_retry(before_probe, pause);
        }
    }

    /// Whether an endpoint name is the controller's.
    pub(super) fn is_dualsense(name: &str) -> bool {
        name.contains("DualSense") || name.contains("Wireless Controller")
    }

    /// Picks the first matching DualSense candidate whose probed channel count
    /// is 4, skipping non-DualSense endpoints and any candidate whose probe
    /// fails (e.g. a stale or asleep Bluetooth "Wireless Controller" endpoint).
    pub(super) fn select_endpoint<D, E, I, F>(candidates: I, mut probe_channels: F) -> Option<(D, String)>
    where
        I: IntoIterator<Item = (D, String)>,
        F: FnMut(&D, &str) -> Result<u16, E>,
        E: std::fmt::Display,
    {
        for (device, name) in candidates {
            if !is_dualsense(&name) {
                continue;
            }
            match probe_channels(&device, &name) {
                Ok(4) => return Some((device, name)),
                Ok(channels) => {
                    tracing::debug!(name, channels, "haptics: skipping non-4-channel controller endpoint");
                }
                Err(error) => {
                    tracing::debug!(name, %error, "haptics: skipping unavailable controller endpoint");
                }
            }
        }
        None
    }

    /// The controller's endpoint: a render endpoint by its name, with 4 channels.
    unsafe fn find() -> windows::core::Result<Option<(IMMDevice, String)>> {
        // SAFETY: COM calls with parameters built here; the property and the
        // mix format are read, then freed.
        unsafe {
            let devices: IMMDeviceEnumerator =
                CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)?;
            let list = devices.EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE)?;
            let count = list.GetCount()?;
            let mut candidates = Vec::with_capacity(count as usize);
            for i in 0..count {
                let Ok(device) = list.Item(i) else {
                    continue;
                };
                let Ok(store) = device.OpenPropertyStore(STGM_READ) else {
                    continue;
                };
                let Ok(mut value) = store.GetValue(&FRIENDLY_NAME) else {
                    continue;
                };
                let inner = &value.Anonymous.Anonymous;
                let name = if inner.vt == VT_LPWSTR && !inner.Anonymous.pwszVal.is_null() {
                    inner.Anonymous.pwszVal.to_string().unwrap_or_default()
                } else {
                    String::new()
                };
                let _ = PropVariantClear(&mut value);
                candidates.push((device, name));
            }
            Ok(select_endpoint(candidates, |device, _| {
                let client: IAudioClient = device.Activate(CLSCTX_ALL, None)?;
                let format = client.GetMixFormat()?;
                if format.is_null() {
                    return Ok(0);
                }
                let channels = (*format).nChannels;
                CoTaskMemFree(Some(format as *const _));
                Ok::<u16, windows::core::Error>(channels)
            }))
        }
    }

    /// Puts the controller's own Windows volume at 100%, unmuted: it scales
    /// the haptics and the speaker, and the PS5 has no such volume. No other
    /// device's volume is touched; `LARP_DS_KEEP_VOLUME=1` leaves this one
    /// too. Warns of audio enhancements, which may reshape the haptics.
    unsafe fn check_endpoint(device: &IMMDevice, name: &str) {
        // SAFETY: COM calls on the endpoint; the property is freed after.
        unsafe {
            if let Ok(volume) = device.Activate::<IAudioEndpointVolume>(CLSCTX_ALL, None) {
                let level = volume.GetMasterVolumeLevelScalar().unwrap_or(1.0);
                let muted = volume.GetMute().is_ok_and(|m| m.as_bool());
                let percent = (level * 100.0).round();
                if level < 0.995 || muted {
                    if super::super::playstation::env_flag("LARP_DS_KEEP_VOLUME") {
                        tracing::warn!(percent, muted, "haptics: the controller's Windows volume is low; its speaker and haptics are weaker for it (LARP_DS_KEEP_VOLUME)");
                    } else {
                        let set = volume
                            .SetMasterVolumeLevelScalar(1.0, std::ptr::null())
                            .and_then(|()| volume.SetMute(false, std::ptr::null()));
                        let now = volume.GetMasterVolumeLevelScalar().unwrap_or(level);
                        tracing::info!(was = percent, was_muted = muted, now = (now * 100.0).round(), ok = set.is_ok(), "haptics: the controller's Windows volume set to 100% (LARP_DS_KEEP_VOLUME=1 leaves it)");
                    }
                }
            }
            let enhanced = device.OpenPropertyStore(STGM_READ).ok().and_then(|store| {
                let mut value = store.GetValue(&DISABLE_SYSFX).ok()?;
                let inner = &value.Anonymous.Anonymous;
                let on = (inner.vt == VT_UI4).then(|| inner.Anonymous.ulVal == 0);
                let _ = PropVariantClear(&mut value);
                on
            });
            if enhanced == Some(true) {
                tracing::warn!("haptics: Windows audio enhancements are on for \"{name}\" and may reshape the haptics: turn them off (Sound settings)");
            }
        }
    }

    unsafe fn play(device: &IMMDevice, name: &str) -> windows::core::Result<()> {
        // SAFETY: COM calls with parameters built here; the render buffer is
        // written only between `GetBuffer` and `ReleaseBuffer`.
        unsafe {
            let client: IAudioClient = device.Activate(CLSCTX_ALL, None)?;
            let format = client.GetMixFormat()?;
            if format.is_null() {
                tracing::warn!(name, "haptics: controller returned null mix format; retrying");
                return Ok(());
            }
            let f = *format;
            let float = f.wFormatTag == FLOAT_TAG
                || (f.wFormatTag == EXTENSIBLE_TAG && f.cbSize >= 22 && {
                    // WAVEFORMATEXTENSIBLE: SubFormat after the 18-byte header and 6 more bytes.
                    let sub = (format as *const u8)
                        .add(24)
                        .cast::<GUID>()
                        .read_unaligned();
                    sub == FLOAT_SUBTYPE
                });
            let channels = usize::from(f.nChannels);
            let rate = f.nSamplesPerSec;
            let bits = f.wBitsPerSample;
            let result =
                client.Initialize(AUDCLNT_SHAREMODE_SHARED, 0, BUFFER_HNS, 0, format, None);
            CoTaskMemFree(Some(format as *const _));
            result?;
            if !(float && bits == 32 || !float && bits == 16) {
                tracing::warn!(
                    bits,
                    float,
                    "haptics: the controller's mix format is not 32-bit float or 16-bit; not played"
                );
                return Ok(());
            }
            if rate != RATE {
                tracing::warn!(
                    rate,
                    "haptics: the controller's rate is not 48 kHz; haptics will play off pitch"
                );
            }
            check_endpoint(device, name);
            let size = client.GetBufferSize()?;
            let render: IAudioRenderClient = client.GetService()?;
            client.Start()?;
            let mut applied = Feedback::default();
            let mut running = true;
            PLAYING.store(true, Ordering::Release);
            let (mut haptics, mut voice) = (Stream::default(), Stream::default());
            let mut band = Band::new();
            tracing::info!(
                name,
                channels,
                rate,
                bits,
                buffer = size,
                "haptics: playing on the controller's channels 3 and 4, its speaker on channel 2"
            );
            let target = TARGET.min(size);
            let mut frames = vec![[0f32; 2]; size as usize];
            let mut spoken = vec![0f32; size as usize];
            let mut mixed = vec![0f32; size as usize * channels];
            let mut logged = Instant::now();
            let (mut played, mut voiced) = (0u64, 0u64);
            // The first minutes are told in the log, like Bluetooth's.
            let (mut window, mut told, mut felt, mut said_all, mut peak) = (Instant::now(), 0, 0u64, 0u64, 0f32);
            while !STOPPING.load(Ordering::Acquire) {
                std::thread::sleep(Duration::from_millis(2));
                if STOPPING.load(Ordering::Acquire) || playstation::media_pad().is_some() {
                    break;
                }
                // Reset the dedicated controller stream to discard samples
                // already submitted to WASAPI, including a fast mute/unmute.
                let now = Feedback::current();
                if now != applied {
                    if running {
                        client.Stop()?;
                        client.Reset()?;
                        running = false;
                    }
                    haptics = Stream::default();
                    band.reset();
                    applied = now;
                }
                // Made by the title after the endpoint may have opened.
                speaker::route(true);
                // The vibration setting mutes the haptics, not the speaker.
                if !applied.enabled() && !speaker::available() {
                    continue;
                }
                if !running {
                    client.Start()?;
                    running = true;
                }
                if LOG.load(Ordering::Relaxed) && logged.elapsed() >= Duration::from_secs(5) {
                    let secs = logged.elapsed().as_secs_f32();
                    if let Some(ring) = lock().as_mut() {
                        tracing::info!(
                            mixer_frames_per_s = ring.frames as f32 / secs,
                            dropped = ring.dropped,
                            peak_db = 20.0 * ring.peak.max(1e-9).log10(),
                            played_per_s = played as f32 / secs,
                            spoken_per_s = voiced as f32 / secs,
                            "haptics: levels"
                        );
                        (ring.frames, ring.dropped, ring.peak) = (0, 0, 0.0);
                    }
                    logged = Instant::now();
                    (played, voiced) = (0, 0);
                }
                let padding = client.GetCurrentPadding()?;
                let room = target.saturating_sub(padding) as usize;
                let haptic_frames = {
                    let mut guard = lock();
                    let Some(ring) = guard.as_mut() else {
                        return Ok(());
                    };
                    if haptics.ready(ring.len) {
                        ring.trim(ring.len - excess(ring.len, padding));
                        ring.len
                    } else {
                        0
                    }
                };
                let speaker_frames = if voice.ready(speaker::queued()) {
                    speaker::drop_oldest(excess(speaker::queued(), padding));
                    speaker::queued()
                } else {
                    0
                };
                let n = match speaker::together(haptic_frames, speaker_frames).min(room) {
                    // Nothing came: silence through the filter, keeping the
                    // endpoint from running dry and playing out the tail.
                    0 if (haptics.playing || voice.playing) && padding < LOW => {
                        ((LOW + TOP_UP - padding) as usize).min(room)
                    }
                    n => n,
                };
                if n == 0 {
                    continue;
                }
                let real = match lock().as_mut() {
                    Some(ring) if haptics.playing => ring.pop_into(&mut frames[..n]),
                    _ => 0,
                };
                frames[real..n].fill([0.0; 2]);
                let said = if voice.playing { speaker::drain_into(&mut spoken[..n]) } else { 0 };
                if haptics.playing {
                    let gain = f32::from_bits(GAIN.load(Ordering::Relaxed));
                    for frame in &mut frames[..n] {
                        *frame = band.push(frame.map(|x| x * gain));
                    }
                }
                // Muted since: the frames taken are not played.
                if !applied.allows() {
                    frames[..n].fill([0.0; 2]);
                }
                let data = render.GetBuffer(n as u32)?;
                let out = &mut mixed[..n * channels];
                interleave(&frames[..n], 1.0, channels, out);
                speaker::interleave(&spoken[..said], channels, out);
                if float {
                    std::ptr::copy_nonoverlapping(out.as_ptr(), data.cast::<f32>(), out.len());
                } else {
                    let data = std::slice::from_raw_parts_mut(data.cast::<i16>(), out.len());
                    for (d, &s) in data.iter_mut().zip(out.iter()) {
                        *d = (s * 32767.0).round() as i16;
                    }
                }
                render.ReleaseBuffer(n as u32, 0)?;
                played += real as u64;
                voiced += said as u64;
                felt += real as u64;
                said_all += said as u64;
                peak = frames[..n].iter().flatten().fold(peak, |m, x| m.max(x.abs()));
                if window.elapsed() >= Duration::from_secs(10) {
                    if told < 30 {
                        told += 1;
                        let (speaker_over, speaker_gaps) = speaker::trouble();
                        tracing::info!(haptics_ms = felt / 48, speaker_ms = said_all / 48, haptics_peak = peak, speaker_over, speaker_gaps, "haptics: USB, the last 10 s");
                    }
                    (window, felt, said_all, peak) = (Instant::now(), 0, 0, 0.0);
                }
                if haptics.playing && !haptics.played(n, real) {
                    band.reset();
                }
                if voice.playing {
                    voice.played(n, said);
                }
            }
            let _ = client.Stop();
            Ok(())
        }
    }
}

/// Hooks the mixer when `LARP_DS_HAPTICS` is on (default on when a PlayStation
/// controller is detected; `0` disables), once, in the main image.
#[cfg(windows)]
pub(super) fn install() {
    static INSTALLED: AtomicBool = AtomicBool::new(false);
    if INSTALLED.swap(true, Ordering::AcqRel) {
        return;
    }
    let Some(base) = crate::runtime::main_image() else {
        #[cfg(feature = "diagnostics")]
        cadence::on_hook(Err("main image unavailable"));
        return;
    };
    // SAFETY: called while the HLE modules are set up, before the title runs.
    unsafe { apply_asked(base, crate::runtime::image_size(base)) };
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn title_slider_mutes_all_feedback_and_discards_pending_data() {
        use super::super::{Feedback, playstation};

        // Isolate title settings, the audio ring and the live trigger gate
        // from the other tests. This fixture opens no hardware devices.
        const CHILD: &str = "LARP_TEST_CONTROLLER_FEEDBACK";
        if std::env::var_os(CHILD).is_none() {
            let output = std::process::Command::new(std::env::current_exe().unwrap())
                .args(["--exact", std::thread::current().name().unwrap(), "--nocapture"])
                .env(CHILD, "1")
                .env("LARP_DS_TRIGGERS", "1")
                .output()
                .unwrap();
            let stdout = String::from_utf8_lossy(&output.stdout);
            assert!(
                output.status.success() && stdout.contains("1 passed;"),
                "{stdout}{}",
                String::from_utf8_lossy(&output.stderr)
            );
            return;
        }

        let apply = |strength: u32| {
            let mut block = [0u8; larp_game::settings::BLOCK_SIZE];
            block[0x230..0x234].copy_from_slice(&strength.to_le_bytes());
            // SAFETY: complete private settings block, no title initialized.
            unsafe { crate::settings::applying(block.as_mut_ptr()) };
        };
        apply(10);
        let original = Feedback::current();
        let motors = original.motors(10, 20);
        assert_eq!(motors.speeds(), (10, 20));
        let mut ring = Ring::new(8);
        ring.push(&[1.0], &[1.0]);
        *lock() = Some(ring);
        playstation::set_live_trigger_intensity("strong");
        playstation::set_levels(original, 1.0, 1.0);
        let active = playstation::triggers();
        assert_ne!(active, playstation::Triggers::default());

        apply(0);
        assert_eq!(motors.speeds(), (0, 0));
        assert_eq!(lock().as_ref().unwrap().len, 0);
        assert_eq!(playstation::triggers(), playstation::Triggers::default());
        playstation::set_levels(Feedback::current(), 1.0, 1.0);
        apply(1);
        // A late event from before the mute must also stay silent.
        playstation::set_levels(original, 1.0, 1.0);
        assert_eq!(playstation::triggers(), playstation::Triggers::default());
        assert_eq!(motors.speeds(), (0, 0));
        let resumed = Feedback::current();
        assert_eq!(resumed.motors(10, 20).speeds(), (10, 20));
        playstation::set_levels(resumed, 1.0, 1.0);
        assert_eq!(playstation::triggers(), active);
    }

    #[test]
    fn ring_keeps_order_and_drops_oldest() {
        let mut r = Ring::new(4);
        r.push(&[1.0, 2.0, 3.0], &[-1.0, -2.0, -3.0]);
        r.push(&[4.0, 5.0], &[-4.0, -5.0]);
        assert_eq!(r.dropped, 1);
        assert_eq!(r.frames, 2);
        assert_eq!(r.peak, 5.0);
        let mut out = [[0.0; 2]; 8];
        assert_eq!(r.pop_into(&mut out), 4);
        assert_eq!(
            out[..4],
            [[2.0, -2.0], [3.0, -3.0], [4.0, -4.0], [5.0, -5.0]]
        );
        assert_eq!(r.pop_into(&mut out), 0);
        r.push(&[1.0, 2.0, 3.0], &[0.0; 3]);
        r.trim(1);
        assert_eq!(r.pop_into(&mut out), 1);
        assert_eq!(out[0], [3.0, 0.0]);
    }

    #[test]
    fn interleaves_on_channels_3_and_4() {
        let mut out = [9.0f32; 8];
        interleave(&[[0.1, -0.2], [0.5, 0.9]], 2.0, 4, &mut out);
        assert_eq!(out, [0.0, 0.0, 0.2, -0.4, 0.0, 0.0, 1.0, 1.0]);
        // Fewer than 4 channels: nothing is played.
        let mut out = [9.0f32; 4];
        interleave(&[[0.1, 0.2], [0.3, 0.4]], 1.0, 2, &mut out);
        assert_eq!(out, [0.0; 4]);
    }

    #[cfg(windows)]
    #[test]
    fn endpoint_names() {
        assert!(player::is_dualsense(
            "Speakers (DualSense Wireless Controller)"
        ));
        assert!(player::is_dualsense("Speakers (Wireless Controller)"));
        assert!(!player::is_dualsense("Speakers (Realtek(R) Audio)"));
    }

    #[cfg(windows)]
    #[test]
    fn endpoint_selection_skips_failing_and_stereo_endpoints_to_reach_usb_4ch() {
        let candidates = vec![
            (0u32, "Speakers (Realtek(R) Audio)".to_owned()),
            (1u32, "Speakers (Wireless Controller)".to_owned()),
            (2u32, "Headset (Wireless Controller)".to_owned()),
            (3u32, "Speakers (DualSense Wireless Controller)".to_owned()),
        ];
        let picked = player::select_endpoint(candidates, |&id, _| match id {
            1 => Err("AUDCLNT_E_DEVICE_INVALIDATED"),
            2 => Ok(2),
            3 => Ok(4),
            other => panic!("non-DualSense endpoint {other} should not be probed"),
        });
        assert_eq!(
            picked,
            Some((3u32, "Speakers (DualSense Wireless Controller)".to_owned()))
        );

        // When every matching candidate fails or is non-4-channel, returns None cleanly.
        let none = player::select_endpoint(
            vec![
                (10u32, "Speakers (Wireless Controller)".to_owned()),
                (11u32, "Headset (DualSense Wireless Controller)".to_owned()),
            ],
            |&id, _| if id == 10 { Err("unavailable") } else { Ok(2) },
        );
        assert_eq!(none, None);
    }

    #[cfg(windows)]
    #[test]
    fn wake_player_interrupts_reconnect_wait_promptly() {
        let seq = wake_seq();
        let waker = std::thread::spawn(|| {
            std::thread::sleep(Duration::from_millis(20));
            wake_player();
        });
        let started = Instant::now();
        wait_for_retry(seq, Duration::from_secs(3));
        assert!(
            started.elapsed() < Duration::from_millis(500),
            "retry wait should wake promptly on USB reconnect or shutdown"
        );
        waker.join().unwrap();
    }

    #[cfg(windows)]
    #[test]
    fn mixer_hook_respects_haptics_and_dualsense_modes() {
        use super::super::playstation::Mode;

        for mode in [Mode::Off, Mode::Auto, Mode::Both, Mode::Native] {
            let blocker = |raw| hook_disabled_by(parse_haptics_setting(raw), || mode);
            assert_eq!(blocker(Some("0")), Some(HookDisabledBy::Haptics));
            assert_eq!(blocker(Some("1")), None);
            for raw in [None, Some("auto")] {
                assert_eq!(
                    blocker(raw),
                    (mode == Mode::Off).then_some(HookDisabledBy::DualSense)
                );
            }
        }
    }

    #[cfg(windows)]
    #[test]
    fn explicit_haptics_skips_dualsense_mode_lookup() {
        let mode = || -> super::super::playstation::Mode {
            panic!("only Auto should consult LARP_DUALSENSE")
        };
        assert_eq!(
            hook_disabled_by(HapticsSetting::Off, mode),
            Some(HookDisabledBy::Haptics)
        );
        assert_eq!(hook_disabled_by(HapticsSetting::ForceOn, mode), None);
    }

    #[test]
    fn haptics_env_parser_trims_whitespace() {
        assert_eq!(parse_haptics_setting(None), HapticsSetting::Auto);
        assert_eq!(parse_haptics_setting(Some("")), HapticsSetting::Auto);
        assert_eq!(parse_haptics_setting(Some("   ")), HapticsSetting::Auto);
        assert_eq!(parse_haptics_setting(Some("0")), HapticsSetting::Off);
        // Windows cmd `set LARP_DS_HAPTICS=0 && ...` leaves a trailing space.
        assert_eq!(parse_haptics_setting(Some("0 ")), HapticsSetting::Off);
        assert_eq!(parse_haptics_setting(Some(" off ")), HapticsSetting::Off);
        assert_eq!(parse_haptics_setting(Some("FALSE")), HapticsSetting::Off);
        assert_eq!(parse_haptics_setting(Some("1")), HapticsSetting::ForceOn);
        assert_eq!(parse_haptics_setting(Some("1 ")), HapticsSetting::ForceOn);
        assert_eq!(parse_haptics_setting(Some(" true ")), HapticsSetting::ForceOn);
    }

    #[test]
    fn live_gain_updates_linear_scale_and_clamps() {
        set_gain_db(0.0);
        assert!((f32::from_bits(GAIN.load(Ordering::Relaxed)) - 1.0).abs() < 1e-5);
        set_gain_db(6.0);
        assert!((f32::from_bits(GAIN.load(Ordering::Relaxed)) - 1.995_262).abs() < 1e-4);
        set_gain_db(100.0);
        let max_scale = 10f32.powf(24.0 / 20.0);
        assert!((f32::from_bits(GAIN.load(Ordering::Relaxed)) - max_scale).abs() < 1e-4);
        set_gain_db(-100.0);
        let min_scale = 10f32.powf(-24.0 / 20.0);
        assert!((f32::from_bits(GAIN.load(Ordering::Relaxed)) - min_scale).abs() < 1e-5);
        set_gain_db(f32::NAN);
        set_gain_db(f32::INFINITY);
        assert!((f32::from_bits(GAIN.load(Ordering::Relaxed)) - min_scale).abs() < 1e-5);
    }

    #[test]
    fn the_start_gain_is_clamped_like_the_live_one() {
        let db = |db: f32| 10f32.powf(db / 20.0);
        let close = |a: f32, b: f32| (a - b).abs() < 1e-4;
        assert!(close(gain_from_text(Some("40")), db(24.0)));
        assert!(close(gain_from_text(Some("-100")), db(-24.0)));
        assert!(close(gain_from_text(Some(" 8 ")), db(8.0)));
        assert!(close(gain_from_text(Some("0")), 1.0));
        for junk in [None, Some(""), Some("x"), Some("NaN"), Some("inf")] {
            assert!(close(gain_from_text(junk), db(DEFAULT_GAIN_DB)), "{junk:?}");
        }
    }

    /// The gain at `hz` of what [`Band`] gives the pad, read the way the
    /// pad reads it (every 16th sample), against the input's.
    fn gain_db(hz: f64) -> f64 {
        let mut band = Band::new();
        let n = 48_000;
        let tone = |i: usize| 0.5 * (2.0 * std::f64::consts::PI * hz * i as f64 / 48_000.0).sin();
        let picked: Vec<f64> = (0..n).map(|i| f64::from(band.push([tone(i) as f32; 2])[0])).step_by(STEP).collect();
        // After the filter's start, the 3 kHz samples' power against the
        // tone's (0.125 for 0.5 amplitude).
        let tail = &picked[picked.len() / 2..];
        let power = tail.iter().map(|x| x * x).sum::<f64>() / tail.len() as f64;
        10.0 * (power / 0.125).log10()
    }

    #[test]
    fn passes_the_band_and_folds_nothing_back() {
        for hz in [30.0, 100.0, 250.0, 500.0, 1000.0] {
            let db = gain_db(hz);
            assert!(db.abs() < 0.3, "{hz} Hz: {db:.2} dB");
        }
        // Above 1.5 kHz the pad would read a tone folded below it.
        for hz in [1600.0, 2000.0, 2700.0, 3100.0, 4500.0, 9000.0] {
            let db = gain_db(hz);
            assert!(db < -38.0, "{hz} Hz folds back at {db:.1} dB");
        }
    }

    #[test]
    fn streams_start_and_end_together() {
        let mut s = Stream::default();
        assert!(!s.ready(0));
        // A whole start's worth queued: it starts at once, and keeps going
        // while frames come.
        assert!(s.ready(768));
        assert!(s.played(256, 256));
        assert!(s.played(2000, 0));
        // 2400 frames with nothing from it: the sound is over.
        assert!(!s.played(400, 0));
        assert!(!s.playing);
        // The mixer ahead of the pad: back to a start's worth in all.
        assert_eq!(excess(100, 1000), 0);
        assert_eq!(excess(2500, 500), 2500 + 500 - 768);
        assert_eq!(excess(2000, 1000), 2000);
    }

    #[test]
    fn clamped_and_unity_at_rest() {
        // Clamped input never leaves -1..1.
        let mut band = Band::new();
        assert!((0..2000).map(|_| band.push([50.0, -50.0])).all(|s| s[0] <= 1.0 && s[1] >= -1.0));
        // A constant passes as it is, at full resolution (no 8-bit steps).
        let mut band = Band::new();
        let last = (0..2000).map(|_| band.push([0.003, -0.25])).last().unwrap();
        assert!((last[0] - 0.003).abs() < 1e-5 && (last[1] + 0.25).abs() < 1e-5, "{last:?}");
        // Quiet texture is kept: a -50 dB tone comes out, not rounded to 0.
        let mut band = Band::new();
        let tone = |i: usize| 0.003 * (2.0 * std::f32::consts::PI * 150.0 * i as f32 / 48_000.0).sin();
        let out: Vec<f32> = (0..9600).map(|i| band.push([tone(i); 2])[0]).collect();
        let peak = out[4800..].iter().fold(0f32, |m, x| m.max(x.abs()));
        assert!((peak - 0.003).abs() < 2e-4, "{peak}");
    }
}
