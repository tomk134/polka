//! A look for what kind a thing is of, which may find nothing.
//!
//! The engine asks three lists in turn (title+0x56ed70). For the first two it sees to it that there may be no answer, for the third it does not, and
//! reads a byte of what is not there: on some PCs the game ended so on its title screen, at every start (VODKA's #206). The third one's "nothing"
//! becomes a thing whose byte is 255 here, which the caller takes for "none".
use std::sync::atomic::{AtomicUsize, Ordering::*};

const CALL: usize = 0x56_EDA6;
const THIRD: usize = 0x28C_D220;
/// The call, and what reads its answer behind it: `mov al, [rax+0Eh]`.
const CODE: [u8; 8] = [0xE8, 0x75, 0xE4, 0x35, 0x02, 0x8A, 0x40, 0x0E];

static NONE: [u8; 16] = [0xFF; 16];
static ORIGINAL: AtomicUsize = AtomicUsize::new(0);

extern "system" fn third(list: usize, which: u32) -> *const u8 {
    // SAFETY: the engine's own function, with its own arguments.
    let original: extern "system" fn(usize, u32) -> *const u8 = unsafe { std::mem::transmute(ORIGINAL.load(Acquire)) };
    let there = original(list, which);
    if there.is_null() { NONE.as_ptr() } else { there }
}

/// Before anything of the program at `base` runs.
pub(super) fn install(base: usize) {
    // SAFETY: the program of the build this is for is mapped there; the bytes are compared.
    let placed = unsafe {
        let there = ((base + CALL) as *const [u8; 8]).read_unaligned();
        if there != CODE {
            Err(format!("the code there is {there:02x?}"))
        } else {
            ORIGINAL.store(base + THIRD, Release);
            darner_loader::call_site(base + CALL, &[CODE[0], CODE[1], CODE[2], CODE[3], CODE[4]], third as *const () as usize).map_err(|e| e.to_string())
        }
    };
    if let Err(why) = placed {
        tracing::warn!("the engine: a look for a kind that finds nothing stays as it is: {why}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nothing_is_a_thing_of_no_kind() {
        extern "system" fn found(list: usize, which: u32) -> *const u8 {
            if which == 7 { list as *const u8 } else { std::ptr::null() }
        }
        ORIGINAL.store(found as *const () as usize, Release);
        let thing = [3u8; 16];
        let at = thing.as_ptr() as usize;
        // SAFETY: both have sixteen bytes.
        assert_eq!(unsafe { [*third(at, 7).add(0xE), *third(at, 8).add(0xE)] }, [3, 0xFF]);
        assert_eq!(CALL + 5 + i32::from_le_bytes([CODE[1], CODE[2], CODE[3], CODE[4]]) as usize, THIRD);
    }
}
