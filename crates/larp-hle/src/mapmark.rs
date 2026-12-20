//! Where a destination or marker goes that is set on the title's map.
//!
//! On the press the title asks the GPU what its 3D map shows under the cursor
//! (the request: `0x1422da890`, the cursor in pixels) and reads the answer two
//! frames later (`0x142a65a80`), which a console's GPU has written by then.
//! Here the answer is later: the buffer still holds that of a few presses
//! before, and the marker went there.
//!
//! So the place is worked out on the press, with the cast that the title makes
//! each frame for what the cursor is on (`0x142324f00`), and given as the
//! answer.

use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};

#[repr(C, align(16))]
#[derive(Clone, Copy, Debug, Default, PartialEq)]
struct Vec4([f32; 4]);

/// The request's call in the map's input, and what it calls.
const ASK_SITE: usize = 0x232_4198;
const ASK_CALL: [u8; 5] = [0xe8, 0xf3, 0x66, 0xfb, 0xff];
const ASK: usize = 0x22d_a890;
/// The answer's call in the map's update, and what it calls.
const ANSWER_SITE: usize = 0x232_519e;
const ANSWER_CALL: [u8; 5] = [0xe8, 0x5d, 0x9a, 0x75, 0x00];
const ANSWER: usize = 0x2a7_ec00;
/// The cast from the map's pixels to the world at a height.
const CAST: usize = 0x2a7_eb60;
const CAST_ENTRY: [u8; 8] = [0x48, 0x83, 0xec, 0x28, 0xc5, 0xf8, 0x28, 0xda];
/// In the map's camera: its viewport, and the height of the ground it is over.
const VIEWPORT: usize = 0x1c0;
const HEIGHT: usize = 0x308;

type Ask = extern "system" fn(usize, *const Vec4) -> u32;
type Answer = extern "system" fn(usize, *mut Vec4) -> u8;
type Cast = extern "system" fn(usize, *const Vec4, f32, *mut Vec4);

static BASE: AtomicUsize = AtomicUsize::new(0);
/// The viewport a place was last asked for, and the place.
static ASKED: Mutex<Option<(usize, Vec4)>> = Mutex::new(None);

/// Puts both calls through here. Checks the code first.
///
/// # Safety
/// The title's image of [`crate::mouselook::BUILD`] is mapped at `base` and
/// none of its code runs yet.
pub(crate) unsafe fn install(base: usize) -> Result<(), String> {
    // SAFETY: the caller's; mapped code, and the calls are compared first.
    unsafe {
        if std::slice::from_raw_parts((base + CAST) as *const u8, CAST_ENTRY.len()) != CAST_ENTRY
            || std::slice::from_raw_parts((base + ANSWER_SITE) as *const u8, 5) != ANSWER_CALL
        {
            return Err("not the code expected".into());
        }
        BASE.store(base, Ordering::Release);
        larp_loader::call_site(base + ASK_SITE, &ASK_CALL, ask as *const () as usize).map_err(|e| e.to_string())?;
        larp_loader::call_site(base + ANSWER_SITE, &ANSWER_CALL, answer as *const () as usize).map_err(|e| e.to_string())
    }
}

extern "system" fn ask(viewport: usize, cursor: *const Vec4) -> u32 {
    let base = BASE.load(Ordering::Acquire);
    // SAFETY: the title's own call; and its cast, with this call's viewport and
    // cursor, and the height its open map's camera has.
    let (id, at) = unsafe {
        let ask: Ask = std::mem::transmute(base + ASK);
        let id = ask(viewport, cursor);
        let camera = crate::mouselook::live_map_camera();
        let known = viewport != 0 && camera != 0 && *((camera + VIEWPORT) as *const usize) == viewport;
        let at = known.then(|| {
            let cast: Cast = std::mem::transmute(base + CAST);
            let mut at = Vec4([f32::NAN; 4]);
            cast(viewport, cursor, *((camera + HEIGHT) as *const f32), &mut at);
            at
        });
        (id, at.filter(usable))
    };
    tracing::info!(at = ?at.map(|v| v.0), "map: a place is asked for under the cursor (none: the title's own answer is used)");
    *ASKED.lock().unwrap_or_else(|e| e.into_inner()) = at.map(|at| (viewport, at));
    id
}

extern "system" fn answer(viewport: usize, out: *mut Vec4) -> u8 {
    let asked = ASKED.lock().unwrap_or_else(|e| e.into_inner()).take_if(|(of, _)| *of == viewport);
    match asked {
        Some((_, at)) => {
            // SAFETY: the title's own slot for the answer.
            unsafe { *out = at };
            1
        }
        None => {
            // SAFETY: the title's own call.
            let answer: Answer = unsafe { std::mem::transmute(BASE.load(Ordering::Acquire) + ANSWER) };
            answer(viewport, out)
        }
    }
}

/// A place on the map: finite, and not the cast's nothing.
fn usable(at: &Vec4) -> bool {
    at.0[..3].iter().all(|v| v.is_finite() && v.abs() < 50_000.0) && at.0[..2] != [0.0; 2]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_calls_go_to_the_functions_named() {
        for (site, call, to) in [(ASK_SITE, ASK_CALL, ASK), (ANSWER_SITE, ANSWER_CALL, ANSWER)] {
            let by = i32::from_le_bytes(call[1..].try_into().unwrap());
            assert_eq!((site + 5).wrapping_add_signed(by as isize), to);
        }
    }

    #[test]
    fn only_a_place_is_used() {
        assert!(usable(&Vec4([-2878.0, 2367.0, 6.0, 0.0])));
        assert!(!usable(&Vec4([f32::NAN; 4])) && !usable(&Vec4::default()) && !usable(&Vec4([1e9, 0.0, 0.0, 0.0])));
    }
}
