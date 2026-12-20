//! The mouse in the menu's new look: each painting says where its parts are
//! ([`Hit`]), and a click there does what the keys would.

use std::sync::atomic::{AtomicI32, Ordering};

use super::look::{self, Hit};
use super::{CONFIRM, DOWN, LEFT, NEXT_PAGE, PREV_PAGE, RESET, RESET_ALL, RIGHT, UP, fov};
use crate::settings::State;

/// The wheel turned over the open menu since last taken (positive: up).
static WHEEL: AtomicI32 = AtomicI32::new(0);
/// One notch of it.
const NOTCH: i32 = 120;

/// A wheel message's turn while the menu is open.
pub(crate) fn wheel(delta: i32) {
    WHEEL.fetch_add(delta, Ordering::Relaxed);
}

/// What the left button does in the menu.
#[derive(Default)]
pub(super) struct Mouse {
    /// It was up at the last poll: one held as the menu opens is no click.
    up: bool,
    /// What it went down on and holds: a slider's row, or a button that acts
    /// while held or when let go.
    on: Option<Hit>,
}

impl Mouse {
    /// The row whose slider it holds.
    pub(super) fn dragged(&self) -> Option<usize> {
        match self.on {
            Some(Hit::Slider(row)) => Some(row),
            _ => None,
        }
    }
}

/// The button the mouse holds down, as the keys' bits.
pub(super) fn held(s: &State) -> u32 {
    if s.menu.look.mouse.on == Some(Hit::RestoreAll) { RESET_ALL } else { 0 }
}

/// The mouse's share of a poll of the open menu. True if it changed.
pub(super) fn poll(s: &mut State) -> bool {
    let down = crate::modules::gameinput::mnk::os_button_down(1);
    let at = fov::cursor().and_then(look::hit);
    let turned = WHEEL.load(Ordering::Relaxed) / NOTCH;
    if turned != 0 {
        WHEEL.fetch_sub(turned * NOTCH, Ordering::Relaxed);
    }
    step(s, at, down, turned)
}

/// `at`: what the cursor is on and how far right, in the reference's measure;
/// none outside the window.
fn step(s: &mut State, at: Option<(Option<Hit>, f32)>, down: bool, turned: i32) -> bool {
    let was_up = std::mem::replace(&mut s.menu.look.mouse.up, !down);
    let over = at.and_then(|(hit, _)| hit);
    if let Some(on) = s.menu.look.mouse.on {
        if let (Hit::Slider(row), Some((_, x))) = (on, at) {
            let changed = look::slide(s, row, x, !down);
            if !down {
                s.menu.look.mouse.on = None;
            }
            return changed;
        }
        if down {
            return false;
        }
        s.menu.look.mouse.on = None;
        // Closes as the button comes up, so that the game does not see it.
        if on == Hit::Back && over == Some(Hit::Back) {
            super::close(s);
            return true;
        }
        return false;
    }
    if down && was_up {
        let Some(hit) = over else { return false };
        look::from_pad(false);
        return click(s, hit, at.map_or(0.0, |(_, x)| x));
    }
    if turned == 0 || down || at.is_none() {
        return false;
    }
    look::from_pad(false);
    for _ in 0..turned.unsigned_abs().min(8) {
        look::turn(s, if turned > 0 { UP } else { DOWN });
    }
    true
}

fn click(s: &mut State, hit: Hit, x: f32) -> bool {
    // A click beside the list of values leaves it.
    let listed = !matches!(hit, Hit::Value(_)) && s.menu.look.leave_values();
    match hit {
        Hit::Tab(tab) => look::go_to(s, tab),
        Hit::Before => look::act_on(s, PREV_PAGE),
        Hit::After => look::act_on(s, NEXT_PAGE),
        Hit::Row(row) => {
            // The row picked already: as Enter, but a slider has its track.
            if !look::pick_row(s, row) && !listed && !look::slides(s, row) {
                look::act_on(s, CONFIRM);
            }
        }
        Hit::Switch(row) | Hit::Less(row) | Hit::More(row) => {
            look::pick_row(s, row);
            look::act_on(s, match hit {
                Hit::Switch(_) => CONFIRM,
                Hit::Less(_) => LEFT,
                _ => RIGHT,
            });
        }
        Hit::Slider(row) => {
            look::pick_row(s, row);
            s.menu.look.mouse.on = Some(hit);
            look::slide(s, row, x, false);
        }
        Hit::Value(value) => look::take_value(s, value),
        Hit::Restore => look::act_on(s, RESET),
        Hit::RestoreAll => {
            s.menu.look.mouse.on = Some(hit);
            look::act_on(s, RESET_ALL);
        }
        Hit::Back => {
            s.menu.look.mouse.on = Some(hit);
            return listed;
        }
    }
    true
}

#[cfg(test)]
pub(super) fn test_step(s: &mut State, hit: Option<Hit>, x: f32, down: bool, turned: i32) -> bool {
    step(s, Some((hit, x)), down, turned)
}
