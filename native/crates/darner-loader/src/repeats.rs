//! Whether answering a fault gets the title on.
//!
//! A fault that is answered costs microseconds, and a place that asks again at once would come back for ever: the title would hang where it
//! should have ended with a report. A place that needs more than [`MOST`] answers on one thread within [`TIGHT`] is given up. (From VODKA's
//! `script_guard.rs`, GPL-3.0-or-later.)

use std::cell::Cell;
use std::time::{Duration, Instant};

/// A retry in every frame, for two objects, stays far below.
const MOST: u32 = 64;
const TIGHT: Duration = Duration::from_millis(100);

/// A place, since when, and how often.
#[derive(Clone, Copy)]
struct Repeat(usize, Option<Instant>, u32);

thread_local! {
    static REPEATS: Cell<[Repeat; 8]> = const { Cell::new([Repeat(0, None, 0); 8]) };
}

/// Counts an answer for `place` (the script's instruction, the object) on this thread; `false`: it repeats without the title getting on. No lock
/// and no allocation: the handler of a fault asks.
pub(crate) fn gets_on(place: usize) -> bool {
    let now = Instant::now();
    REPEATS
        .try_with(|repeats| {
            let mut all = repeats.get();
            let on = counted(&mut all, place, now);
            repeats.set(all);
            on
        })
        .unwrap_or(false)
}

fn counted(repeats: &mut [Repeat; 8], place: usize, now: Instant) -> bool {
    let recent = |r: &Repeat| r.1.is_some_and(|since| now.saturating_duration_since(since) < TIGHT);
    if let Some(repeat) = repeats.iter_mut().find(|r| r.0 == place && recent(r)) {
        repeat.2 += 1;
        return repeat.2 <= MOST;
    }
    // The oldest makes room; one never used is older than any.
    if let Some(oldest) = repeats.iter_mut().min_by_key(|r| r.1) {
        *oldest = Repeat(place, Some(now), 1);
    }
    true
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_tight_loop_is_given_up_and_a_retry_each_frame_is_not() {
        let mut all = [Repeat(0, None, 0); 8];
        let start = Instant::now();
        // Two places in each frame of 4 ms, for four seconds.
        for frame in 0..1000 {
            let at = start + Duration::from_millis(frame * 4);
            assert!(counted(&mut all, 1, at) && counted(&mut all, 2, at), "{frame}");
        }
        let later = start + Duration::from_secs(10);
        assert!((0..MOST).all(|_| counted(&mut all, 1, later)));
        assert!(!counted(&mut all, 1, later));
        // The other place has its own count, and so has this one once time has passed.
        assert!(counted(&mut all, 2, later) && counted(&mut all, 1, later + TIGHT));
    }
}
