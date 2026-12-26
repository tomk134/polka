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
//! It costs the card about four times the reflections' rays. `POLKA_FULL_RAYS=0` leaves them at half. Every ray is traced, as Beer RR has it.
//! `POLKA_RAYS_ON_SCREEN=1` looks for a ray in the picture first, as the title does (0.8 ms of 29 less on an RTX 5070 Ti at 1440p): that pass
//! is another program, behind which mirrored light was not made as bright as the engine makes it (`rr::energy`), and a mirror showed only what
//! the screen shows.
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
/// The player wants reflections at full size also where the engine's own filters stay.
static WANTED: AtomicBool = AtomicBool::new(false);

/// Every row of the table was changed. (Not the same as `BASE`: that is there before the rows are written, for the hooks.)
static READY: AtomicBool = AtomicBool::new(false);

/// Full-size tracing is in place for this run.
pub(crate) fn installed() -> bool {
    READY.load(Relaxed)
}

/// The player's choice ([`darner_game::settings::Ours::FullReflections`]); counts at the start.
pub(crate) fn ask(on: bool) {
    WANTED.store(on, Relaxed);
}

/// The engine's function that begins a frame of its reflections.
const FRAME: (usize, [u8; 6]) = (0x0022_AEE0, [0x56, 0x53, 0x48, 0x83, 0xEC, 0x28]);
/// The row that is in use.
const QUALITY: usize = 0x06B4_DEF4;

/// With the rows at full size nothing is to be made larger: the engine's byte says so before each of its frames. (It writes the byte itself when a
/// level is chosen, by the level alone.) From LarpSandwich's and Clyxly's `engine/reflections.rs` (GPL-3.0-or-later).
unsafe extern "C" fn frame(_: *mut Regs) {
    let base = BASE.load(Relaxed);
    if base == 0 {
        return;
    }
    // SAFETY: the engine's own numbers, on the thread that begins its frame; the row is looked at before it is read.
    unsafe {
        let row = ((base + QUALITY) as *const i32).read_volatile();
        let enlarge = u8::from(!(0..=CONSOLES as i32).contains(&row) || ((base + ROWS + row as usize * ROW + HALVED) as *const i32).read_volatile() != 0);
        if ((base + ENLARGE) as *const u8).read_volatile() != enlarge {
            ((base + ENLARGE) as *mut u8).write_volatile(enlarge);
            static TIMES: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
            let times = TIMES.fetch_add(1, Relaxed) + 1;
            if times == 1 || times % 1000 == 0 {
                tracing::info!("reflections: the engine had its switch for making them larger at {}, which is not what row {row} of its table traces; put back ({times} times)", 1 - enlarge);
            }
        }
    }
}

/// Full size while the engine's own filters stay: for the player who asks for it ([`ask`]) where raw reflections are not in use.
///
/// # Safety
/// As [`install`]; nothing of [`install`] was put in place.
pub(crate) unsafe fn install_filtered(base: usize) {
    if !WANTED.load(Relaxed) {
        return;
    }
    let row = |n: usize| base + ROWS + n * ROW + HALVED;
    // SAFETY: by contract: the engine's code and data, which nobody changes now; all of it is compared before anything is changed.
    let done = unsafe {
        (|| -> Result<(), String> {
            let there = |n: usize| (row(n) as *const [u8; 12]).read_unaligned();
            if let Some(n) = (0..CONSOLES).find(|&n| there(n) != HALF) {
                return Err(format!("row {n} of its table is {:02x?}", there(n)));
            }
            hook_entry(base + FREE.0, &FREE.1, freeing).map_err(|e| format!("what frees them: {e:#}"))?;
            hook_entry(base + FRAME.0, &FRAME.1, frame).map_err(|e| format!("its reflections' frame: {e:#}"))?;
            BASE.store(base, Release);
            for n in 0..CONSOLES {
                darner_loader::patch(row(n), &HALF, &FULL).map_err(|e| format!("row {n} of its table: {e}"))?;
            }
            READY.store(true, Release);
            Ok(())
        })()
    };
    match done {
        Ok(()) => tracing::info!("full-detail reflections: traced for every pixel that is drawn, smoothed by the engine's own filters"),
        Err(why) => tracing::warn!("full-detail reflections: the engine traces them at half of each side: {why}"),
    }
}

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
    let all = !says("POLKA_RAYS_ON_SCREEN", false);
    match unsafe { place(base, all) } {
        Ok(()) => tracing::info!("raw reflections: traced for every pixel that is drawn; {}", if all { "every ray is traced" } else { "a ray is looked for in the picture first (POLKA_RAYS_ON_SCREEN=1)" }),
        Err(why) => tracing::warn!("raw reflections: the engine traces them at half of each side: {why}"),
    }
}

/// In a row: three distances in metres, one each for the solid things', the water's and the glass's reflections. 50 in every row that traces.
/// (What they bound is not read from the engine's code yet: things come into the reflections at about that distance from the camera.)
const REACH: usize = 0xDC;
const REACH_TITLE: f32 = 50.0;
/// Without `POLKA_RAY_REACH`, in metres.
const REACH_USUAL: &str = "50";
const REACH_MOST: f32 = 500.0;

/// `POLKA_RAY_REACH=<metres>` (150 without it; 50 is the title's and leaves the table alone): the rows' three distances.
///
/// # Safety
/// As [`install`].
pub(crate) unsafe fn reach(base: usize) {
    let text = std::env::var("POLKA_RAY_REACH").unwrap_or_else(|_| REACH_USUAL.into());
    let asked = match text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > REACH_TITLE => v.min(REACH_MOST),
        Ok(_) => return,
        Err(error) => {
            tracing::warn!("reflections' reach: POLKA_RAY_REACH={text:?} is not a number ({error}); it stays the title's");
            return;
        }
    };
    let bytes = |v: f32| -> [u8; 12] { [v.to_le_bytes(), v.to_le_bytes(), v.to_le_bytes()].concat().try_into().expect("twelve bytes") };
    let (title, ours) = (bytes(REACH_TITLE), bytes(asked));
    let mut rows = 0;
    for n in 0..=CONSOLES {
        let at = base + ROWS + n * ROW + REACH;
        // SAFETY: by contract: the engine's table, which nobody reads yet. A row with other values stays.
        unsafe {
            if (at as *const [u8; 12]).read_unaligned() != title {
                continue;
            }
            match darner_loader::patch(at, &title, &ours) {
                Ok(()) => rows += 1,
                Err(e) => tracing::warn!("reflections' reach: row {n} stays at the title's: {e}"),
            }
        }
    }
    tracing::info!("reflections' reach: {rows} rows of the title's table say {asked} m where they said {REACH_TITLE}");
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
        // (The engine sets its switch for making them larger again while it runs, by the time of day's update for one: before each of its
        // frames the switch is what the row in use traces. Without it a picture of full size is made larger once more and comes in squares.)
        if let Err(e) = hook_entry(base + FRAME.0, &FRAME.1, frame) {
            tracing::warn!("raw reflections: the engine's switch for making them larger is set once, not before each frame: {e:#}");
        }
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
        READY.store(true, Release);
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
