//! Keeps every press of a PlayStation pad's buttons for the frame that reads it, however long the frame before was (larpcity/larp a5be5808,
//! GPL-3.0-or-later, by way of Polka).
//!
//! The pad reports hundreds of times a second and the game reads its latest state once a frame, so a button pressed and let go inside one long
//! frame was never seen, and two quick presses came as one hold: in a busy scene a pad dropped shots that the keyboard kept ([`crate::keys`]). A press
//! nobody read yet waits [`KEEP`] here for a frame; two come as down, up, down. Everything else passes as it is: a button that is held, one that is
//! let go, and the sticks. A trigger is only ever shown at a level it had: the furthest of the press, or the least between two.
use crate::pad::PadState;

/// How long an unread press waits for a frame, in microseconds: longer than the hitches of a busy scene, not as long as a load.
const KEEP: u64 = 1_000_000;
/// The most unread presses kept for a button: the one the game is about to read and the next. More would still be coming after a mashed button was let
/// go.
const MOST: u8 = 2;
/// A trigger under this was let go.
const LET_GO: f32 = 0.25;

/// The triggers' bits beside the buttons'. (No button has them.)
const TRIGGERS: [u32; 2] = [1 << 14, 1 << 15];
const BUTTONS: u32 = !(TRIGGERS[0] | TRIGGERS[1]);

#[derive(Default)]
pub(crate) struct Taps {
    /// Held in the last report. A trigger is from past half way until it is back under [`LET_GO`]: a finger resting around half way is one press.
    down: u32,
    /// Down in what the game read last.
    shown: u32,
    /// Shown as let go since, for an unread press.
    lifted: u32,
    /// The presses of each button that the game has not read yet, and when they are too old.
    unread: [u8; 32],
    expires: [u64; 32],
    /// Of each trigger: the furthest since it was pressed last, and the least since it was let go last.
    peaks: [f32; 2],
    valleys: [f32; 2],
}

/// The bits that are set, one after the other.
fn each(mut bits: u32) -> impl Iterator<Item = usize> {
    std::iter::from_fn(move || {
        let bit = (bits != 0).then(|| bits.trailing_zeros() as usize)?;
        bits &= bits - 1;
        Some(bit)
    })
}

impl Taps {
    /// The pad reads `pad` at `now` (microseconds): what the game is to see of it. While the input is not the game's (`active`) nothing is kept.
    pub(crate) fn poll(&mut self, mut pad: PadState, active: bool, now: u64) -> PadState {
        if !active {
            *self = Self::default();
            return pad;
        }
        let mut down = pad.buttons & BUTTONS;
        for (i, level) in [pad.left_trigger, pad.right_trigger].into_iter().enumerate() {
            let (peak, valley) = (&mut self.peaks[i], &mut self.valleys[i]);
            match (self.down & TRIGGERS[i] != 0, level) {
                (false, l) if l > 0.5 => (down, *peak) = (down | TRIGGERS[i], l),
                (false, l) => *valley = valley.min(l),
                (true, l) if l < LET_GO => *valley = l,
                (true, l) => (down, *peak) = (down | TRIGGERS[i], peak.max(l)),
            }
        }
        let (press, lift) = self.edges(down, now);
        pad.buttons = (pad.buttons | press & BUTTONS) & !(lift & BUTTONS);
        for (i, level) in [&mut pad.left_trigger, &mut pad.right_trigger].into_iter().enumerate() {
            if press & TRIGGERS[i] != 0 && *level <= 0.5 {
                *level = self.peaks[i];
            }
            if lift & TRIGGERS[i] != 0 && *level > 0.5 {
                *level = self.valleys[i];
            }
        }
        pad
    }

    /// What is shown instead of `down`: the bits that are down for a press the game has not read, and those that are up first because it saw them down
    /// last.
    fn edges(&mut self, down: u32, now: u64) -> (u32, u32) {
        let rising = down & !std::mem::replace(&mut self.down, down);
        for i in each(rising) {
            let waiting = if now < self.expires[i] { self.unread[i] } else { 0 };
            (self.unread[i], self.expires[i]) = ((waiting + 1).min(MOST), now.saturating_add(KEEP));
        }
        let (mut press, mut lift) = (0, 0);
        for i in 0..32 {
            if self.unread[i] != 0 && now >= self.expires[i] {
                self.unread[i] = 0;
            }
            if self.unread[i] != 0 {
                // (It saw it down last: the next press needs it up first.)
                *if self.shown >> i & 1 != 0 { &mut lift } else { &mut press } |= 1 << i;
            }
        }
        self.lifted = lift;
        (press, lift)
    }

    /// The game read `pad`: a button it now sees down, and did not before, was a press read.
    pub(crate) fn read(&mut self, pad: PadState) {
        let trigger = |i: usize, level: f32| if level > 0.5 { TRIGGERS[i] } else { 0 };
        let seen = pad.buttons & BUTTONS | trigger(0, pad.left_trigger) | trigger(1, pad.right_trigger);
        for i in each(seen & self.lifted) {
            self.unread[i] = 0;
        }
        for i in each(seen & !self.shown) {
            self.unread[i] = self.unread[i].saturating_sub(1);
        }
        self.shown = seen;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pad::{A, CREATE, TOUCHPAD, VIEW};

    fn pad(buttons: u32) -> PadState {
        PadState { buttons, ..PadState::REST }
    }

    fn trigger(right_trigger: f32) -> PadState {
        PadState { right_trigger, ..PadState::REST }
    }

    /// Reports every 4 ms from `from` to before `to` ms with what `at` holds; what is shown after the last.
    fn hold(t: &mut Taps, from: u64, to: u64, at: impl Fn(u64) -> PadState) -> PadState {
        (from..to).step_by(4).fold(PadState::REST, |_, ms| t.poll(at(ms), true, ms * 1000))
    }

    #[test]
    fn a_press_inside_a_long_frame_reaches_the_game_once() {
        for (tap, rest) in [(pad(A), pad(0)), (trigger(0.8), trigger(0.0)), (pad(CREATE | TOUCHPAD | VIEW), pad(CREATE))] {
            let mut t = Taps::default();
            // Read, then a frame of 150 ms with a 60 ms press in it.
            let before = hold(&mut t, 0, 20, |_| rest);
            t.read(before);
            let after = hold(&mut t, 20, 170, |ms| if (40..100).contains(&ms) { tap } else { rest });
            assert_eq!(after, tap);
            t.read(after);
            assert_eq!(hold(&mut t, 170, 200, |_| rest), rest, "one press, one read");
        }
    }

    #[test]
    fn a_hold_and_its_release_pass_at_once() {
        let mut t = Taps::default();
        assert_eq!(t.poll(pad(A), true, 0), pad(A));
        t.read(pad(A));
        assert_eq!(hold(&mut t, 4, 400, |_| pad(A)), pad(A));
        assert_eq!(t.poll(pad(0), true, 400_000), pad(0));
        // A held trigger follows the finger, above and below half way.
        assert_eq!(t.poll(trigger(0.7), true, 404_000), trigger(0.7));
        t.read(trigger(0.7));
        for (n, level) in [0.9, 0.55, 0.45, 0.3, 0.52, 0.48, 0.6, 0.1, 0.0].into_iter().enumerate() {
            let now = 408_000 + 4_000 * n as u64;
            assert_eq!(t.poll(trigger(level), true, now), trigger(level));
            if n % 2 == 0 {
                t.read(trigger(level));
            }
        }
    }

    #[test]
    fn two_presses_inside_a_frame_stay_two() {
        let mut t = Taps::default();
        let poll = |t: &mut Taps, level: f32, ms: u64| t.poll(trigger(level), true, ms * 1000);
        // Down at the read, let go to 0.1 and pulled again before the next.
        let first = poll(&mut t, 0.9, 0);
        t.read(first);
        poll(&mut t, 0.1, 4);
        assert_eq!(poll(&mut t, 0.7, 8), trigger(0.1));
        t.read(trigger(0.1));
        assert_eq!(poll(&mut t, 0.8, 12), trigger(0.8));
        t.read(trigger(0.8));
        assert_eq!(poll(&mut t, 0.0, 16), trigger(0.0));
    }

    #[test]
    fn a_mashed_button_stops_with_the_finger() {
        let mut t = Taps::default();
        // Ten presses in 800 ms while a frame takes 160 ms.
        let mash = |ms: u64| pad(if ms < 800 && ms % 80 < 40 { A } else { 0 });
        let mut late = 0;
        for n in 1..=12 {
            let seen = hold(&mut t, 160 * (n - 1), 160 * n, mash);
            t.read(seen);
            late += u32::from(160 * n > 800 && seen.buttons & A != 0);
        }
        assert!(late <= 2, "{late} presses after the last one");
    }

    #[test]
    fn a_press_nobody_reads_is_forgotten() {
        let mut t = Taps::default();
        t.poll(pad(A), true, 0);
        // Something of ours has the input.
        assert_eq!(t.poll(pad(0), false, 4_000), pad(0));
        assert_eq!(t.poll(pad(0), true, 8_000), pad(0));
        t.poll(pad(A), true, 12_000);
        assert_eq!(t.poll(pad(0), true, 900_000), pad(A));
        assert_eq!(t.poll(pad(0), true, 1_100_000), pad(0), "it waited too long");
        // And does not come back with the next one.
        t.poll(pad(A), true, 1_104_000);
        t.read(pad(A));
        assert_eq!(t.poll(pad(0), true, 1_108_000), pad(0));
    }
}
