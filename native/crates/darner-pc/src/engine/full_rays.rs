//! Raw reflections: with Ray Reconstruction the engine traces what is mirrored for every pixel that is drawn.
//!
//! Its table of the quality of traced light has a row for each level. Those the consoles have trace reflections at half of each side, a quarter of
//! the rays, and make them larger behind that. Its own smoothing hides it; Ray Reconstruction, which gets the rays as they are
//! ([`crate::render`]'s `rr::filters_off`), can only smear it, and with those filters off nothing even makes them larger. So every row gets the
//! finest one's sizes, before the engine reads any of them.
//!
//! What goes with that: at full size nothing is enlarged ([`ENLARGE`]); the engine's two lists of tiles, before and behind the enlarging, are one
//! and the same then, which it would free twice ([`freeing`]); and a ray is not looked for in the picture first, where only what is on the screen
//! can be found ([`PICK`]).
//!
//! It costs the card about four times the reflections' rays. `POLKA_FULL_RAYS=0` leaves them at half, `POLKA_RAYS_ON_SCREEN=1` has them looked for
//! in the picture first.
//!
//! (From VODKA's `beer.rs` and LarpSandwich's `engine/reflections.rs`: Fidelity, Foxhound's Beer RR and larp-rt-ultra; GPL-3.0-or-later.)
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering::*};

use darner_loader::callhook::{Regs, hook_entry};

const ROWS: usize = 0x06B4_D760;
const ROW: usize = 0x100;
/// In a row: how often each side of the solid things', the water's and the glass's reflections is halved.
const HALVED: usize = 0x20;
/// The rows of the consoles. The finest one, behind them, is at full size as it is.
const CONSOLES: usize = 3;
const HALF: [u8; 12] = [1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0];
const FULL: [u8; 12] = [0; 12];
/// A byte: the reflections are to be made larger. The engine writes it at `STORE` when a level is chosen: `seta [ENLARGE]`, in whose place
/// `rr::filters_off` has put `mov byte [ENLARGE], 0`.
const ENLARGE: usize = 0x06B4_DF58;
const STORE: (usize, [u8; 7]) = (0x015E_B674, [0xC6, 0x05, 0xDD, 0x28, 0x56, 0x05, 0x00]);

/// The choice between the solid things' two first passes: `setae al` (the one that looks in the picture first, where that is good enough), and
/// `mov al, 0` (always the other).
const PICK: usize = 0x0359_2879;
const LOOKS_FIRST: [u8; 3] = [0x0F, 0x93, 0xC0];
const TRACES_ALL: [u8; 3] = [0xC6, 0xC0, 0x00];

/// The engine's function that frees what its reflections have.
const FREE: (usize, [u8; 16]) = (0x0358_D170, [0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xEC, 0x28]);
/// Three pointers each: the lists of tiles before and behind the enlarging, and their views.
const LISTS: [(usize, usize); 2] = [(0x0876_E640, 0x0876_E680), (0x0876_E660, 0x0876_E6A0)];

/// Where the choice of the first pass is, as the engine has it and as ours.
pub(crate) fn pick() -> (usize, [u8; 3], [u8; 3]) {
    (PICK, LOOKS_FIRST, TRACES_ALL)
}

static BASE: AtomicUsize = AtomicUsize::new(0);

unsafe extern "C" fn freeing(_: *mut Regs) {
    let base = BASE.load(Relaxed);
    if base == 0 {
        return;
    }
    // SAFETY: the engine's own pointers, on the thread that frees them next.
    let once = unsafe { only_once(base) };
    static SAID: AtomicBool = AtomicBool::new(false);
    if once > 0 && !SAID.swap(true, Relaxed) {
        tracing::info!("raw reflections: {once} of the engine's lists are freed once, not twice");
    }
}

/// Where both of a pair are the same, the first is nothing from here on. How many were.
///
/// # Safety
/// The engine's pointers are at `base` + [`LISTS`], and nobody else uses them now.
unsafe fn only_once(base: usize) -> u32 {
    let mut once = 0;
    for (before, behind) in LISTS {
        for i in 0..3 {
            // SAFETY: by contract.
            unsafe {
                let first = (base + before + i * 8) as *mut u64;
                let there = first.read_volatile();
                if there != 0 && there == ((base + behind + i * 8) as *const u64).read_volatile() {
                    first.write_volatile(0);
                    once += 1;
                }
            }
        }
    }
    once
}

fn says(name: &str, default: bool) -> bool {
    std::env::var(name).map_or(default, |v| v.trim() != "0")
}

/// Puts it in place, for this run. The engine's own filters are off already; where they are not (their code is another), or anything here is not as
/// it should be, the reflections stay at half and the log says it.
///
/// # Safety
/// The program of this build is mapped at `base` and nothing of it runs yet.
pub(crate) unsafe fn install(base: usize) {
    if !says("POLKA_FULL_RAYS", true) {
        tracing::info!("raw reflections: traced at half of each side (POLKA_FULL_RAYS=0)");
        return;
    }
    // SAFETY: by contract; all of it is compared before anything is changed.
    match unsafe { place(base, !says("POLKA_RAYS_ON_SCREEN", false)) } {
        Ok(()) => tracing::info!("raw reflections: traced for every pixel that is drawn"),
        Err(why) => tracing::warn!("raw reflections: the engine traces them at half of each side: {why}"),
    }
}

/// # Safety
/// As [`install`].
unsafe fn place(base: usize, all: bool) -> Result<(), String> {
    let row = |n: usize| base + ROWS + n * ROW + HALVED;
    // SAFETY: by contract: the engine's code and data, which nobody changes now.
    unsafe {
        let there = |n: usize| (row(n) as *const [u8; 12]).read_unaligned();
        if let Some(n) = (0..CONSOLES).find(|&n| there(n) != HALF) {
            return Err(format!("row {n} of its table is {:02x?}", there(n)));
        }
        let (store, pick) = (((base + STORE.0) as *const [u8; 7]).read_unaligned(), ((base + PICK) as *const [u8; 3]).read_unaligned());
        if store != STORE.1 || pick != LOOKS_FIRST {
            return Err(format!("its code is another ({store:02x?}, {pick:02x?})"));
        }
        // (First what can fail. Without it a change of the picture's size would free lists twice.)
        hook_entry(base + FREE.0, &FREE.1, freeing).map_err(|e| format!("what frees them: {e:#}"))?;
        BASE.store(base, Release);
        for n in 0..CONSOLES {
            if let Err(e) = darner_loader::patch(row(n), &HALF, &FULL) {
                for done in 0..n {
                    if let Err(e) = darner_loader::patch(row(done), &FULL, &HALF) {
                        tracing::warn!("raw reflections: row {done} stays changed: {e}");
                    }
                }
                return Err(format!("row {n} of its table: {e}"));
            }
        }
        ((base + ENLARGE) as *mut u8).write_volatile(0);
        if all && let Err(e) = darner_loader::patch(base + PICK, &LOOKS_FIRST, &TRACES_ALL) {
            tracing::warn!("raw reflections: rays are looked for in the picture first: {e}");
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_one_is_freed_once() {
        let mut data = vec![0u64; (LISTS[1].1 + 0x40 - LISTS[0].0) / 8];
        let base = (data.as_mut_ptr() as usize).wrapping_sub(LISTS[0].0);
        // SAFETY: all of it is in `data`.
        unsafe {
            let put = |at: usize, v: u64| (base.wrapping_add(at) as *mut u64).write(v);
            let get = |at: usize| (base.wrapping_add(at) as *const u64).read();
            put(LISTS[0].0, 5);
            put(LISTS[0].1, 5);
            put(LISTS[1].0 + 8, 6);
            put(LISTS[1].1 + 8, 7);
            assert_eq!(only_once(base), 1);
            assert_eq!((get(LISTS[0].0), get(LISTS[0].1), get(LISTS[1].0 + 8), get(LISTS[1].1 + 8)), (0, 5, 6, 7));
            assert_eq!(only_once(base), 0);
        }
    }

    #[test]
    fn its_addresses_are_those_of_the_engines_own_instructions() {
        // `mov byte [rip + ..], 0` ends seven bytes on.
        let (at, code) = STORE;
        assert_eq!(at + 7 + i32::from_le_bytes([code[2], code[3], code[4], code[5]]) as usize, ENLARGE);
        assert_eq!((HALF.len(), LOOKS_FIRST.len()), (FULL.len(), TRACES_ALL.len()));
    }
}
