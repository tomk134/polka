//! Room for the jobs of a frame that starts before the last one is done.
//!
//! The engine hands a frame's jobs out in groups, each with a context of 38 KB from a pool. It asks its settings for the pool's size once, at the
//! start, and they say three: enough for the console, where a frame that takes long holds up the next. Here one can overtake it after a hitch, and
//! the engine stops itself when no context is free. So the pool gets [`TIMES`] as many, and a job that finds none all the same waits for one
//! ([`darner_loader::wait_for_batch_contexts`]).
//!
//! `POLKA_BATCH_CONTEXTS=0` leaves both as they were. From VODKA's `batch_contexts.rs` (@notgoodatstocks #4882, Vilocity), GPL-3.0-or-later.
use std::sync::atomic::{AtomicUsize, Ordering::*};

/// The question for the pool's size where the pool is made, and the look-up it calls: `(table, its size, the entry, what it is without one)`.
const CALL: usize = 0x5ad_a160;
const CALL_WAS: [u8; 5] = [0xe8, 0xdb, 0x4d, 0x5f, 0xff];
const LOOK_UP: usize = 0x50c_ef40;

/// How many times as many contexts, and never more than so many.
const TIMES: u32 = 4;
const MOST: u32 = 32;

type LookUp = extern "system" fn(usize, u32, u32, u32) -> u32;
static ORIGINAL: AtomicUsize = AtomicUsize::new(0);

/// How many for `asked`: never fewer.
fn contexts(asked: u32) -> u32 {
    asked.saturating_mul(TIMES).min(MOST).max(asked)
}

extern "system" fn sized(table: usize, buckets: u32, entry: u32, usual: u32) -> u32 {
    // SAFETY: the engine's own function, with its own arguments.
    let look_up: LookUp = unsafe { std::mem::transmute(ORIGINAL.load(Acquire)) };
    let asked = look_up(table, buckets, entry, usual);
    let given = contexts(asked);
    tracing::info!("the engine: {given} contexts for its groups of jobs in place of {asked} (POLKA_BATCH_CONTEXTS)");
    given
}

/// Before the title runs. Each of the two is left as it is where its code is another one.
pub(super) fn install(base: usize) {
    if std::env::var("POLKA_BATCH_CONTEXTS").is_ok_and(|v| v.trim() == "0") {
        tracing::info!("the engine: the contexts for its groups of jobs are its own (POLKA_BATCH_CONTEXTS=0)");
        return;
    }
    if !darner_loader::wait_for_batch_contexts(crate::title::BUILD, base) {
        tracing::warn!("the engine: a job that finds no free context is left to stop the game: its code is another one");
    }
    ORIGINAL.store(base + LOOK_UP, Release);
    // SAFETY: the program of this build at `base`; the bytes are compared and none of it runs yet; the hook has the look-up's signature.
    if let Err(why) = unsafe { darner_loader::call_site(base + CALL, &CALL_WAS, sized as *const () as usize) } {
        tracing::warn!("the engine: no more contexts for its groups of jobs: {why}");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_call_is_the_look_ups() {
        let to = i32::from_le_bytes(CALL_WAS[1..].try_into().unwrap());
        assert_eq!((CALL + 5).wrapping_add_signed(to as isize), LOOK_UP);
    }

    #[test]
    fn three_become_twelve_and_no_number_gets_smaller() {
        extern "system" fn look_up(table: usize, buckets: u32, entry: u32, usual: u32) -> u32 {
            if (table, buckets, entry, usual) == (0x1_2345_6789, 16, 73, 1) { 3 } else { 0 }
        }
        ORIGINAL.store(look_up as *const () as usize, Release);
        assert_eq!(sized(0x1_2345_6789, 16, 73, 1), 12);
        assert_eq!([0, 1, 8, 9, 40, u32::MAX].map(contexts), [0, 4, 32, 32, 40, u32::MAX]);
    }
}
