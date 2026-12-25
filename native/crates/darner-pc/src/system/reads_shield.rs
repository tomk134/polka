//! Two of the threads that read stand above the engine's workers while they are at a read somebody waits for or is about to see.
//!
//! Those workers take every processor there is, and what the player drives towards lies packed in memory meanwhile. So that it is never the other way
//! round, both threads together may stand up there for [`MOST`] of each [`WINDOW`]; time in which Windows reads does not count, for no processor is
//! needed then. When that is used up a read is done as all others are. (From VODKA's `dstorage/shield.rs`.)
use std::cell::Cell;
use std::collections::VecDeque;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows_sys::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_HIGHEST, THREAD_PRIORITY_NORMAL};

/// So many of the threads.
pub(super) const THREADS: usize = 2;
const MOST: Duration = Duration::from_millis(60);
const WINDOW: Duration = Duration::from_millis(100);

/// What was used of late: until when, and how much.
struct Used {
    all: Duration,
    parts: VecDeque<(Instant, Duration)>,
}

impl Used {
    fn has_room(&mut self, now: Instant) -> bool {
        while let Some(&(end, time)) = self.parts.front()
            && now.saturating_duration_since(end) >= WINDOW
        {
            self.parts.pop_front();
            self.all -= time;
        }
        self.all < MOST
    }

    fn add(&mut self, now: Instant, time: Duration) {
        self.all += time;
        self.parts.push_back((now, time));
    }
}

static USED: Mutex<Used> = Mutex::new(Used { all: Duration::ZERO, parts: VecDeque::new() });
/// Reads that were done so, and those for which there was no time left.
static DONE: AtomicU64 = AtomicU64::new(0);
static REFUSED: AtomicU64 = AtomicU64::new(0);

thread_local! {
    /// How long Windows has read for this thread since it was raised.
    static READ: Cell<Duration> = const { Cell::new(Duration::ZERO) };
}

/// Windows has read for this thread for so long.
pub(super) fn has_read(time: Duration) {
    READ.set(READ.get() + time);
}

/// The thread stands above others until this goes.
pub(super) struct Raised {
    since: Instant,
    /// (It is this thread's.)
    _here: std::marker::PhantomData<*mut ()>,
}

fn stand(how: i32) -> bool {
    // SAFETY: this thread's own.
    unsafe { SetThreadPriority(GetCurrentThread(), how) != 0 }
}

/// Raises this thread for good. (The one at the disk: it does next to nothing, but has to do it at once.)
pub(super) fn above_others() {
    if !stand(THREAD_PRIORITY_HIGHEST) {
        tracing::warn!("files: the thread at the disk does not stand above others: {}", std::io::Error::last_os_error());
    }
}

/// Raises this thread, if there is time left for that.
pub(super) fn raised() -> Option<Raised> {
    let now = Instant::now();
    if !USED.lock().unwrap_or_else(|e| e.into_inner()).has_room(now) {
        REFUSED.fetch_add(1, Relaxed);
        return None;
    }
    if !stand(THREAD_PRIORITY_HIGHEST) {
        return None;
    }
    DONE.fetch_add(1, Relaxed);
    READ.set(Duration::ZERO);
    Some(Raised { since: now, _here: std::marker::PhantomData })
}

impl Drop for Raised {
    fn drop(&mut self) {
        let took = self.since.elapsed().saturating_sub(READ.get());
        if !stand(THREAD_PRIORITY_NORMAL) {
            tracing::warn!("files: a thread that reads stays above others: {}", std::io::Error::last_os_error());
        }
        USED.lock().unwrap_or_else(|e| e.into_inner()).add(Instant::now(), took);
    }
}

/// Of the reads since the last time: how many were done above others, and how many not for want of time.
pub(super) fn counts() -> [u64; 2] {
    [&DONE, &REFUSED].map(|n| n.swap(0, Relaxed))
}

#[cfg(test)]
mod tests {
    use windows_sys::Win32::System::Threading::GetThreadPriority;

    use super::*;

    #[test]
    fn so_much_of_each_window_and_no_more() {
        let ms = Duration::from_millis;
        let mut used = Used { all: Duration::ZERO, parts: VecDeque::new() };
        let began = Instant::now();
        let at = |n: u64| began + ms(n);
        assert!(used.has_room(at(0)));
        used.add(at(30), ms(30));
        assert!(used.has_room(at(30)));
        used.add(at(70), ms(40));
        assert!(!used.has_room(at(70)) && !used.has_room(at(129)));
        // The first is forgotten.
        assert!(used.has_room(at(130)));
        assert_eq!((used.all, used.parts.len()), (ms(40), 1));
        assert!(used.has_room(at(500)) && used.all.is_zero());
    }

    #[test]
    fn a_thread_is_raised_for_as_long_as_it_works() {
        // SAFETY: this thread's own.
        let now = || unsafe { GetThreadPriority(GetCurrentThread()) };
        assert_eq!(now(), THREAD_PRIORITY_NORMAL);
        let raised = raised().expect("there is time");
        assert_eq!(now(), THREAD_PRIORITY_HIGHEST);
        drop(raised);
        assert_eq!(now(), THREAD_PRIORITY_NORMAL);
    }
}
