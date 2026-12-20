//! The grips told apart more than the title does (F10: Stronger Side; off by
//! default, the PS5 has it not): where one side of its stereo haptics is the
//! louder, as with the wheels of one side on a rumble strip, the other is
//! turned down by more and the louder a little up. Equal sides stay as they
//! are. The log says how far apart the title itself has them.

use std::sync::atomic::{AtomicU32, Ordering};
use std::time::{Duration, Instant};

/// Below it a side counts as still.
const FLOOR: f32 = 1e-4;
/// The most the louder side is turned up.
const LOUDER: f32 = 1.3;
/// What of a frame's level the follower takes (a frame is 5.3 ms).
const FOLLOW: f32 = 0.3;

/// The sides' levels as the title has them.
static LEVELS: [AtomicU32; 2] = [const { AtomicU32::new(0) }; 2];

pub(in super::super) fn levels() -> [f32; 2] {
    [0, 1].map(|i: usize| f32::from_bits(LEVELS[i].load(Ordering::Relaxed)))
}

pub(super) struct Sides {
    /// Each side's mean square, followed.
    level: [f32; 2],
    /// Each side's gain at the end of the last frame.
    gain: [f32; 2],
    /// For the log: the squares summed, the frames, how much louder the left
    /// and the right were at most (in dB), and since when.
    sum: [f64; 2],
    frames: u32,
    most: [f32; 2],
    since: Option<Instant>,
}

impl Sides {
    pub(super) const fn new() -> Self {
        Self { level: [0.0; 2], gain: [1.0; 2], sum: [0.0; 2], frames: 0, most: [0.0; 2], since: None }
    }

    /// One mixer frame of both sides, told apart by `strength` (0: as it is).
    pub(super) fn apply(&mut self, sides: [&[f32]; 2], strength: f32, out: &mut [Vec<f32>; 2]) {
        for i in 0..2 {
            let mean = sides[i].iter().map(|x| x * x).sum::<f32>() / sides[i].len().max(1) as f32;
            let mean = if mean.is_finite() { mean } else { 0.0 };
            self.level[i] += (mean - self.level[i]) * FOLLOW;
            self.sum[i] += f64::from(mean);
        }
        for i in 0..2 {
            LEVELS[i].store(self.level[i].sqrt().to_bits(), Ordering::Relaxed);
        }
        let hit = super::super::crash::gains();
        let to = gains(self.level.map(f32::sqrt), strength);
        let to = [to[0] * hit[0], to[1] * hit[1]];
        for i in 0..2 {
            let (from, n) = (self.gain[i], sides[i].len().max(1) as f32);
            out[i].clear();
            // Along a line from the last gain, so that nothing clicks.
            out[i].extend(sides[i].iter().enumerate().map(|(k, x)| x * (from + (to[i] - from) * (k + 1) as f32 / n)));
        }
        self.gain = to;
        self.note();
    }

    fn note(&mut self) {
        let [l, r] = self.level.map(f32::sqrt);
        if l.max(r) > 20.0 * FLOOR {
            let apart = 20.0 * (l.max(FLOOR) / r.max(FLOOR)).log10();
            self.most = [self.most[0].max(apart), self.most[1].max(-apart)];
            self.frames += 1;
        }
        let since = *self.since.get_or_insert_with(Instant::now);
        if since.elapsed() < Duration::from_secs(10) {
            return;
        }
        if self.frames > 20 {
            let db = |v: f64| format!("{:.1}", 10.0 * v.max(1e-12).log10());
            tracing::info!(
                left_db = %db(self.sum[0] / f64::from(self.frames)),
                right_db = %db(self.sum[1] / f64::from(self.frames)),
                left_louder_by_db = format_args!("{:.1}", self.most[0]),
                right_louder_by_db = format_args!("{:.1}", self.most[1]),
                "haptics: the sides as the title has them, the last 10 s"
            );
        }
        (self.sum, self.frames, self.most, self.since) = ([0.0; 2], 0, [0.0; 2], Some(Instant::now()));
    }
}

/// The sides' gains for their levels: the quieter one's share of the louder to
/// the power of `strength`.
fn gains([l, r]: [f32; 2], strength: f32) -> [f32; 2] {
    let loud = l.max(r);
    if strength <= 0.0 || loud < FLOOR {
        return [1.0; 2];
    }
    let share = (l.min(r) / loud).clamp(0.0, 1.0);
    let (quiet, loud) = (share.powf(strength), 1.0 + (LOUDER - 1.0) * (1.0 - share.powf(strength)));
    if l < r { [quiet, loud] } else { [loud, quiet] }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_louder_side_stands_out_and_equal_ones_stay() {
        assert_eq!(gains([0.2, 0.1], 0.0), [1.0, 1.0]);
        assert_eq!(gains([0.2, 0.2], 3.0), [1.0, 1.0]);
        assert_eq!(gains([0.0, 0.0], 3.0), [1.0, 1.0]);
        let [l, r] = gains([0.1, 0.2], 2.0);
        assert!((l - 0.25).abs() < 1e-6 && r > 1.2 && r <= LOUDER);
        assert_eq!(gains([0.0, 0.2], 2.0), [0.0, LOUDER]);
    }

    #[test]
    fn it_takes_hold_without_a_jump_and_passes_all_through_when_off() {
        let (loud, soft) = ([0.2f32; 256], [0.1f32; 256]);
        let mut out = [Vec::new(), Vec::new()];
        let mut sides = Sides::new();
        sides.apply([&loud, &soft], 0.0, &mut out);
        assert_eq!((&out[0][..], &out[1][..]), (&loud[..], &soft[..]));
        let mut last = 0.1;
        for _ in 0..40 {
            sides.apply([&loud, &soft], 2.0, &mut out);
            for &x in &out[1] {
                assert!((x - last).abs() < 1e-3);
                last = x;
            }
        }
        assert!((last - 0.025).abs() < 1e-3 && out[0][255] > 0.23);
        sides.apply([&[f32::NAN; 256], &soft], 2.0, &mut out);
        assert!(out[1].iter().all(|x| x.is_finite()));
    }
}
