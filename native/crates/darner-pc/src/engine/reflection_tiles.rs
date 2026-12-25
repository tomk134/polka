//! Reflections stay whole after the global illumination was at its finest.
//!
//! For each kind of surface that reflects the engine keeps two lists of tiles to trace: by texels of half the size, and by pixels. Its frame reset
//! makes each again out of the object in the list's slot. At the finest global illumination reflections are traced at the screen's size and need one
//! list, so the second slot gets the first's object. At a level that needs both again, the engine then makes both out of the one object, two passes
//! read each other's tiles, and reflections break into squares until the next start. Here the second list gets its own object back before the engine
//! looks.
//!
//! `POLKA_REFLECTION_TILES=0` leaves it. From VODKA's `reflection_tiles` (#5189, @HabibX34 and @man4red), GPL-3.0-or-later.
use std::ffi::c_void;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicUsize, Ordering::*};

use darner_game::hooks::{Hooks, ReflectionTiles};

/// A list's slots, one for each kind of surface.
type Slots = [AtomicUsize; ReflectionTiles::KINDS];

static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
/// Where the slots are: the buffers of the first list and the second, then their views.
static SLOTS: OnceLock<[(usize, usize); 2]> = OnceLock::new();
/// The second list's own objects while its slots hold the first's.
static OWN: [Slots; 2] = [const { [const { AtomicUsize::new(0) }; ReflectionTiles::KINDS] }; 2];

/// Runs the engine's `setup` with every slot of a second list that holds the first's object given back what it had before that, or nothing. An object
/// of its own that the setup puts the first list's in the place of is kept. How many slots were shared. `lists`: the first's, the second's, what is
/// kept.
fn with_own(lists: &[(&Slots, &Slots, &Slots)], setup: impl FnOnce()) -> usize {
    let each = || lists.iter().flat_map(|&(first, second, own)| first.iter().zip(second).zip(own));
    let shares = |a: &AtomicUsize, b: &AtomicUsize| {
        let object = b.load(Relaxed);
        object != 0 && object == a.load(Relaxed)
    };
    let mut shared = 0;
    for ((a, b), own) in each() {
        if shares(a, b) {
            b.store(own.swap(0, Relaxed), Relaxed);
            shared += 1;
        }
    }
    let before: Vec<usize> = each().map(|((_, b), _)| b.load(Relaxed)).collect();
    setup();
    for (((a, b), own), before) in each().zip(before) {
        if before != 0 && shares(a, b) {
            own.store(before, Relaxed);
        }
    }
    shared
}

extern "system" fn setup(reset: *const c_void) {
    // SAFETY: the engine's function, with its own argument.
    let original: extern "system" fn(*const c_void) = unsafe { std::mem::transmute(ORIGINAL.load(Acquire)) };
    let Some(slots) = SLOTS.get() else { return original(reset) };
    // SAFETY: the engine's own aligned pointers, so many of each. Nothing is drawn while the setup, which writes them itself, runs.
    let at = |address: usize| unsafe { &*(address as *const Slots) };
    let lists = [0, 1].map(|i| (at(slots[i].0), at(slots[i].1), &OWN[i]));
    let shared = with_own(&lists, || original(reset));
    if shared != 0 {
        tracing::info!("the engine: {shared} lists of the reflections' tiles are apart again (POLKA_REFLECTION_TILES)");
    }
}

/// Before the title runs. If the code is another one, it is left as it is.
pub(super) fn install(base: usize, hooks: &'static Hooks) {
    if std::env::var("POLKA_REFLECTION_TILES").is_ok_and(|v| v.trim() == "0") {
        tracing::info!("the engine: the lists of the reflections' tiles are its own (POLKA_REFLECTION_TILES=0)");
        return;
    }
    const WITHOUT: &str = "reflections can break into squares after the finest global illumination";
    let Some(tiles) = &hooks.reflection_tiles else {
        tracing::warn!("the engine: the lists of the reflections' tiles are not in the table for this build: {WITHOUT}");
        return;
    };
    let _ = SLOTS.set(tiles.slots.map(|(first, second)| (base + first, base + second)));
    // SAFETY: the program of this build at `base`; the bytes are compared and none of it runs yet; the hook has the function's signature.
    if let Err(why) = unsafe { super::before(base, &tiles.setup, setup as *const () as usize, &ORIGINAL, "the reflections' setup") } {
        tracing::warn!("{why}: {WITHOUT}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn slots() -> Slots {
        [const { AtomicUsize::new(0) }; ReflectionTiles::KINDS]
    }

    fn values(s: &Slots) -> [usize; ReflectionTiles::KINDS] {
        s.each_ref().map(|v| v.load(Relaxed))
    }

    /// The engine's setup: each list out of the object in its slot, or of a new one; at the screen's size the second slots get the first's.
    fn engine(first: &Slots, second: &Slots, full: bool, next: &AtomicUsize) {
        for (a, b) in first.iter().zip(second) {
            for slot in [a, b] {
                if slot.load(Relaxed) == 0 && !(full && std::ptr::eq(slot, b)) {
                    slot.store(next.fetch_add(0x10, Relaxed), Relaxed);
                }
            }
            if full {
                b.store(a.load(Relaxed), Relaxed);
            }
        }
    }

    #[test]
    fn the_second_list_keeps_its_own_objects_over_a_level_that_shares() {
        let (first, second, own, next) = (slots(), slots(), slots(), AtomicUsize::new(0x100));
        let run = |full| with_own(&[(&first, &second, &own)], || engine(&first, &second, full, &next));
        assert_eq!(run(false), 0);
        let (a, b) = (values(&first), values(&second));
        assert!(a.iter().all(|v| !b.contains(v)));
        for _ in 0..3 {
            assert_eq!(run(true), 0);
            assert_eq!((values(&second), values(&own)), (a, b));
            // Another reset at the same level.
            assert_eq!(run(true), 3);
            assert_eq!((values(&second), values(&own)), (a, b));
            assert_eq!(run(false), 3);
            assert_eq!((values(&first), values(&second), values(&own)), (a, b, [0; 3]));
        }
        // No object was made or lost on the way.
        assert_eq!(next.load(Relaxed), 0x100 + 6 * 0x10);
    }

    #[test]
    fn a_start_at_the_level_that_shares_gets_a_second_list_after_it() {
        let (first, second, own, next) = (slots(), slots(), slots(), AtomicUsize::new(0x100));
        let run = |full| with_own(&[(&first, &second, &own)], || engine(&first, &second, full, &next));
        assert_eq!(run(true), 0);
        assert_eq!(run(false), 3);
        assert!(first.iter().zip(&second).all(|(a, b)| a.load(Relaxed) != b.load(Relaxed)));
    }

    #[test]
    fn the_slots_are_four_sets_apart() {
        let tiles = super::super::places().unwrap().reflection_tiles.as_ref().unwrap();
        let mut sets = tiles.slots.map(|(a, b)| [a, b]).concat();
        sets.sort_unstable();
        assert!(sets.iter().all(|at| at % 8 == 0));
        assert!(sets.windows(2).all(|w| w[1] - w[0] >= ReflectionTiles::KINDS * 8));
    }
}
