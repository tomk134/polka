//! A frame's job that finds no free context waits for one.
//!
//! The title takes a context for each of a frame's groups of jobs from a pool, and stops itself (`int3`) when none is free, as if that could not
//! be. It can: after a hitch the frame before still has its own. Here the thread that found none waits until one is given back, and looks again
//! at the title's own test, so whoever else waits still gets one by the title's compare-and-swap. Nothing is skipped and no context is made up.
//! After [`WAIT_MOST`] the end goes its usual way.
//!
//! From VODKA's `frame_batch_take.rs` (@switchboy #1428, @BigBungus1234 #3402), GPL-3.0-or-later.

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows_sys::Win32::Foundation::{EXCEPTION_BREAKPOINT, GetLastError, SetLastError};
use windows_sys::Win32::System::Diagnostics::Debug::{CONTEXT, EXCEPTION_RECORD};
use windows_sys::Win32::System::Threading::Sleep;

use crate::crash::diagnostic_bytes;

const TITLE_HASH: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";
/// The image's pointer to the pool, and in the pool the free list's head: the first free context's number in the bits of [`FREE_INDEX`],
/// [`FREE_NONE`] there when none is free.
const POOL_POINTER: usize = 0x99a_ad38;
const FREE_HEAD: usize = 0x20;
const FREE_INDEX: u64 = 0x1_ffff;
const FREE_NONE: u64 = 0x1_fffe;
/// The test of the head, and the `int3` it jumps to when there is none.
const RETEST_RVA: usize = 0x8f_6607;
const RETEST_CODE: [u8; 22] =
    [0x48, 0x8b, 0x0d, 0x2a, 0x47, 0x0b, 0x09, 0x48, 0x8b, 0x41, 0x20, 0x3d, 0xfe, 0xff, 0x01, 0x00, 0x0f, 0x84, 0xca, 0x01, 0x00, 0x00];
const BREAK_RVA: usize = 0x8f_67e7;
/// `rsi` on the way from the test. The other jump to the same `int3` (the pool has no memory, after a context was taken) has another and is left
/// alone.
const EMPTY_RSI: u64 = 0xffff_ffff_0000_0000;
/// Longer than any hitch; past it the pool is stuck, and the report of the end says so.
const WAIT_MOST: Duration = Duration::from_secs(5);

static TITLE_BASE: AtomicUsize = AtomicUsize::new(0);

/// The thread that was interrupted may hold the log's lock, so a thread of ours, asleep until then, does the talking: the longest wait since it
/// spoke last, and how many there have been.
static REPORTER: OnceLock<Option<std::thread::Thread>> = OnceLock::new();
static LONGEST_US: AtomicU64 = AtomicU64::new(0);
static WAITS: AtomicU64 = AtomicU64::new(0);

fn reporter() -> Option<std::thread::Thread> {
    let speak = || {
        loop {
            std::thread::park();
            let us = LONGEST_US.swap(0, Relaxed);
            if us != 0 {
                tracing::warn!("a frame's job found every context taken and waited {:.1} ms for one, {} so far", us as f64 / 1e3, WAITS.load(Relaxed));
            }
            // (At most one line a second.)
            std::thread::sleep(Duration::from_secs(1));
        }
    };
    match std::thread::Builder::new().name("batch waits".into()).spawn(speak) {
        Ok(thread) => Some(thread.thread().clone()),
        Err(error) => {
            tracing::warn!(%error, "a frame's job that waits for a context is not told of");
            None
        }
    }
}

fn tell(waited: Duration) {
    WAITS.fetch_add(1, Relaxed);
    LONGEST_US.fetch_max((waited.as_micros() as u64).max(1), Relaxed);
    if let Some(Some(thread)) = REPORTER.get() {
        thread.unpark();
    }
}

/// Has such jobs wait in the title mapped at `base`, if it is the build this is for; whether they do. Call before the title runs.
pub fn wait_for_batch_contexts(hash: &str, base: usize) -> bool {
    let on = hash == TITLE_HASH && matches_image(base);
    if on {
        REPORTER.get_or_init(reporter);
    }
    TITLE_BASE.store(if on { base } else { 0 }, Relaxed);
    on
}

fn matches_image(base: usize) -> bool {
    base != 0
        && base.checked_add(RETEST_RVA).and_then(diagnostic_bytes) == Some(RETEST_CODE)
        && base.checked_add(BREAK_RVA).and_then(diagnostic_bytes) == Some([0xcc])
}

/// Whether a context is free; none: there is no pool.
fn free(base: usize) -> Option<bool> {
    let pool = usize::from_le_bytes(diagnostic_bytes(base.checked_add(POOL_POINTER)?)?);
    if pool == 0 {
        return None;
    }
    let head = u64::from_le_bytes(diagnostic_bytes(pool.checked_add(FREE_HEAD)?)?);
    Some(head & FREE_INDEX != FREE_NONE)
}

/// For the exception handler: whether `ctx` now goes on at the test.
pub(crate) fn recover(fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT) -> bool {
    let base = TITLE_BASE.load(Relaxed);
    base != 0
        && recover_within(base, fault, ctx, WAIT_MOST, || {
            // SAFETY: a plain wait of a millisecond.
            unsafe { Sleep(1) };
        })
}

fn recover_within(base: usize, fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT, most: Duration, mut pause: impl FnMut()) -> bool {
    // Windows reports the `int3` itself or the byte behind it.
    let at_break = |pc: usize| matches!(pc.checked_sub(base), Some(rva) if rva == BREAK_RVA || rva == BREAK_RVA + 1);
    if fault.ExceptionCode != EXCEPTION_BREAKPOINT
        || fault.ExceptionFlags != 0
        || !at_break(fault.ExceptionAddress as usize)
        || !at_break(ctx.Rip as usize)
        // The branch compares all of eax; the upper half of rax counts changes.
        || ctx.Rax as u32 != FREE_NONE as u32
        || ctx.Rsi != EMPTY_RSI
    {
        return false;
    }
    // The title's code reads its last error after calls of its own, and never expects one from here.
    // SAFETY: this thread's own last error, read and put back below.
    let last = unsafe { GetLastError() };
    let again = matches_image(base) && {
        let began = Instant::now();
        let again = loop {
            match free(base) {
                Some(true) => break true,
                Some(false) if began.elapsed() < most => pause(),
                _ => break false,
            }
        };
        if again {
            tell(began.elapsed());
        }
        again
    };
    // SAFETY: as above.
    unsafe { SetLastError(last) };
    if again {
        ctx.Rip = (base + RETEST_RVA) as u64;
    }
    again
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_test_leads_to_the_breakpoint() {
        let displacement = |at: usize| i32::from_le_bytes(RETEST_CODE[at..at + 4].try_into().unwrap()) as isize;
        assert_eq!((RETEST_RVA + 7).wrapping_add_signed(displacement(3)), POOL_POINTER);
        assert_eq!(usize::from(RETEST_CODE[10]), FREE_HEAD);
        assert_eq!(displacement(12) as u64, FREE_NONE);
        assert_eq!((RETEST_RVA + RETEST_CODE.len()).wrapping_add_signed(displacement(18)), BREAK_RVA);
    }

    #[test]
    fn a_job_without_a_context_waits_for_one_and_other_stops_stay_stops() {
        let mut image = vec![0u8; POOL_POINTER + 8];
        let base = image.as_ptr() as usize;
        image[RETEST_RVA..][..RETEST_CODE.len()].copy_from_slice(&RETEST_CODE);
        assert!(!wait_for_batch_contexts(TITLE_HASH, base), "no breakpoint there");
        image[BREAK_RVA] = 0xcc;
        assert!(!wait_for_batch_contexts("another build", base) && !wait_for_batch_contexts(TITLE_HASH, 0));
        image[RETEST_RVA] ^= 1;
        assert!(!wait_for_batch_contexts(TITLE_HASH, base));
        image[RETEST_RVA] ^= 1;
        assert!(wait_for_batch_contexts(TITLE_HASH, base));

        // SAFETY: plain numbers, pointers and byte arrays.
        let (mut ctx, mut fault): (CONTEXT, EXCEPTION_RECORD) = unsafe { std::mem::zeroed() };
        let at = base + BREAK_RVA;
        ctx.Rip = at as u64;
        ctx.Rax = FREE_NONE | 0x1234_5678_0000_0000;
        ctx.Rsi = EMPTY_RSI;
        fault.ExceptionCode = EXCEPTION_BREAKPOINT;
        fault.ExceptionAddress = at as *mut _;
        let no_wait = || panic!("it waited");
        assert!(!recover_within(base, &fault, &mut ctx, WAIT_MOST, no_wait), "no pool");
        image[POOL_POINTER..].copy_from_slice(&1usize.to_le_bytes());
        assert!(!recover_within(base, &fault, &mut ctx, WAIT_MOST, no_wait), "a pool that cannot be read");

        let pool: [AtomicU64; FREE_HEAD / 8 + 1] = Default::default();
        image[POOL_POINTER..].copy_from_slice(&(pool.as_ptr() as usize).to_le_bytes());
        let head = &pool[FREE_HEAD / 8];
        head.store(FREE_NONE | 0x1234_0000_0000, Relaxed);
        assert!(!recover_within(base, &fault, &mut ctx, Duration::ZERO, no_wait), "none came");
        assert_eq!(ctx.Rip, at as u64);

        // One is given back while it waits, and nothing of the wait shows in the last error.
        // SAFETY: this thread's own last error.
        unsafe { SetLastError(42) };
        let mut looks = 0;
        assert!(recover_within(base, &fault, &mut ctx, WAIT_MOST, || {
            looks += 1;
            if looks == 3 {
                head.store(2, Relaxed);
            }
            // SAFETY: as above.
            unsafe { SetLastError(7) };
        }));
        // SAFETY: as above.
        assert_eq!((looks, ctx.Rip, unsafe { GetLastError() }), (3, (base + RETEST_RVA) as u64, 42));

        // A free context is no reason to go on after another stop, or from the pool that has no memory.
        ctx.Rip = (at + 1) as u64;
        assert!(recover(&fault, &mut CONTEXT { ..ctx }));
        fault.ExceptionFlags = 1;
        assert!(!recover(&fault, &mut CONTEXT { ..ctx }));
        fault.ExceptionFlags = 0;
        assert!(!recover(&fault, &mut CONTEXT { Rsi: 0, ..ctx }));
        assert!(!recover(&fault, &mut CONTEXT { Rax: FREE_NONE | 0x2_0000, ..ctx }));
        assert!(!recover(&fault, &mut CONTEXT { Rip: base as u64, ..ctx }));
        fault.ExceptionAddress = base as *mut _;
        assert!(!recover(&fault, &mut CONTEXT { ..ctx }));
        assert!(!wait_for_batch_contexts(TITLE_HASH, 0));
        fault.ExceptionAddress = at as *mut _;
        assert!(!recover(&fault, &mut CONTEXT { ..ctx }));
    }
}
