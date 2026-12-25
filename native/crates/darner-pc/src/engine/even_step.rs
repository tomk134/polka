//! An even step of game time from frame to frame (`POLKA_EVEN_STEP`).
//!
//! The title takes the time since its last clock reading as a frame's step,
//! and turns the camera by it. When the card is the limit, the driver's sleep
//! (`crate::render::reflex`) moves the start of each tick by some milliseconds, while
//! the frames reach the screen, with those generated between them, at an even
//! pace. A steady turn then goes a longer way in one frame than in the next.
//! Here each step is the average of the last frames' times, held to the real
//! clock: game time never runs ahead of it or behind it for long. A frame that
//! really took much longer or shorter keeps its own time.
//!
//! Unset or `1` on, `0` off, `ab` on and off in turns of eight seconds.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, OnceLock, PoisonError};

/// How much of a frame's time goes into the average, and how much of the
/// distance to the real clock goes into each step.
const FOLLOW: f64 = 0.1;
const RETURN: f64 = 0.2;
/// A frame this much off the average is a hitch or a new pace.
const ODD: f64 = 0.25;
/// Outside these a step is not a frame in play (seconds).
const SHORTEST: f64 = 0.004;
const LONGEST: f64 = 0.12;

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Mode {
    Off,
    On,
    Turns,
}

/// The clock the title reads: now, in seconds, and its steps a second.
fn clock() -> (f64, f64) {
    use windows_sys::Win32::System::Performance::{QueryPerformanceCounter, QueryPerformanceFrequency};
    static STEPS: OnceLock<f64> = OnceLock::new();
    let steps = *STEPS.get_or_init(|| {
        let mut n = 0;
        // SAFETY: a plain question.
        unsafe { QueryPerformanceFrequency(&mut n) };
        n.max(1) as f64
    });
    let mut now = 0;
    // SAFETY: as above.
    unsafe { QueryPerformanceCounter(&mut now) };
    (now as f64 / steps, steps)
}

fn mode() -> Mode {
    static MODE: OnceLock<Mode> = OnceLock::new();
    *MODE.get_or_init(|| {
        let value = std::env::var("POLKA_EVEN_STEP").unwrap_or_default();
        let mode = match value.trim().to_ascii_lowercase().as_str() {
            "0" | "off" | "false" | "no" => Mode::Off,
            "ab" => Mode::Turns,
            _ => Mode::On,
        };
        tracing::info!(?mode, "game time: an even step from frame to frame (POLKA_EVEN_STEP)");
        mode
    })
}

#[derive(Default)]
struct Even {
    /// The last reading of the clock, and the game's time by it (seconds).
    last: Option<f64>,
    title: f64,
    /// The average frame, 0 before the first.
    period: f64,
    /// Frames off the average in a row.
    odd: u32,
}

impl Even {
    /// The step for a frame begun at `now`; `None` for the title's own.
    fn step(&mut self, now: f64) -> Option<f64> {
        let real = now - self.last.replace(now)?;
        if !(SHORTEST..=LONGEST).contains(&real) {
            *self = Self { last: Some(now), title: now, ..Self::default() };
            return None;
        }
        if self.period == 0.0 {
            self.period = real;
            self.title = now;
            return None;
        }
        if (real - self.period).abs() > ODD * self.period {
            self.odd += 1;
            if self.odd > 1 {
                self.period = real;
            }
            let step = now - self.title;
            self.title = now;
            return Some(step);
        }
        self.odd = 0;
        self.period += (real - self.period) * FOLLOW;
        let behind = now - self.title - self.period;
        let step = (self.period + behind * RETURN).clamp(self.period * (1.0 - ODD), self.period * (1.0 + ODD));
        self.title += step;
        Some(step)
    }
}

/// The clock reading (`QueryPerformanceCounter`) the title is to measure this
/// frame's step from, `None` to leave its own.
fn last_count() -> Option<i64> {
    let mode = mode();
    if mode == Mode::Off {
        return None;
    }
    static EVEN: Mutex<Option<Even>> = Mutex::new(None);
    let now = clock().0;
    let mut even = EVEN.lock().unwrap_or_else(PoisonError::into_inner);
    if mode == Mode::Turns && (now / 8.0) as u64 % 2 == 1 {
        *even = None;
        return None;
    }
    let step = even.get_or_insert_default().step(now)?;
    Some(((now - step) * clock().1).round() as i64)
}

/// The title's timer update, its last clock reading (i64), and its first bytes: three pushes, `sub rsp, 70h`.
const UPDATE: usize = 0x222_64D0;
const LAST_COUNT: usize = 0x744_6270;
const HEAD: [u8; 7] = [0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x70];

static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
static COUNT: AtomicUsize = AtomicUsize::new(0);

/// In place of the title's timer update: the reading it measures the frame's step from is set for an even step.
extern "system" fn updating() -> usize {
    if let Some(count) = last_count() {
        // SAFETY: the title's aligned i64, which only the function below, called next on this thread, uses.
        unsafe { (COUNT.load(Ordering::Acquire) as *mut i64).write(count) };
    }
    // SAFETY: the function as it was, which takes nothing.
    let original: extern "system" fn() -> usize = unsafe { std::mem::transmute(ORIGINAL.load(Ordering::Acquire)) };
    original()
}

/// Before the title runs. If the code is another one, its steps are its own.
pub(super) fn install(base: usize) {
    COUNT.store(base + LAST_COUNT, Ordering::Release);
    // SAFETY: the program of this build at `base`; the bytes are compared and none of it runs yet.
    if let Err(why) = unsafe { darner_loader::detour(base + UPDATE, &HEAD, &[], updating as *const () as usize, &ORIGINAL) } {
        tracing::warn!("game time: a frame's step is the title's own: {why}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn run(frames: impl Iterator<Item = f64>) -> (Vec<f64>, f64) {
        let (mut even, mut now, mut title) = (Even::default(), 100.0, 0.0);
        even.step(now);
        let mut steps = Vec::new();
        for frame in frames {
            now += frame;
            let step = even.step(now).unwrap_or(frame);
            title += step;
            steps.push(step);
        }
        (steps, now - 100.0 - title)
    }

    #[test]
    fn a_shaking_start_gives_an_even_step_that_stays_on_the_clock() {
        let (steps, behind) = run((0..400).map(|i| if i % 2 == 0 { 0.036 } else { 0.044 }));
        assert!(steps[100..].iter().all(|s| (s - 0.040).abs() < 0.0015), "{:?}", &steps[100..110]);
        assert!(behind.abs() < 0.006, "{behind}");
    }

    #[test]
    fn a_hitch_keeps_its_time_and_a_new_pace_is_taken_at_once() {
        let (steps, behind) = run((0..60).map(|i| if i == 30 { 0.090 } else { 0.040 }));
        assert!((steps[30] - 0.090).abs() < 0.001 && (steps[31] - 0.040).abs() < 0.001, "{:?}", &steps[29..33]);
        assert!(behind.abs() < 0.001, "{behind}");
        let (steps, behind) = run((0..60).map(|i| if i < 30 { 0.040 } else { 0.017 }));
        assert!((steps[32] - 0.017).abs() < 0.001, "{:?}", &steps[29..34]);
        assert!(behind.abs() < 0.001, "{behind}");
    }

    #[test]
    fn a_pause_starts_anew() {
        let mut even = Even::default();
        assert_eq!(even.step(1.0), None);
        assert_eq!(even.step(1.04), None);
        assert!(even.step(1.08).is_some());
        assert_eq!(even.step(3.0), None);
        assert_eq!(even.step(3.04), None);
        assert!(even.step(3.08).is_some());
    }
}
