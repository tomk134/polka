//! Whether the PC has so little memory left that what we keep for later is worth less than room: then the caches of our own go back, a little at a
//! time ([`super::streamed`], and the blocks reads go into: [`crate::render`]'s files). [`super::trim`] is another matter: that takes what the driver
//! and the game have in use, and waits for a quiet moment.
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};
use std::time::{Duration, Instant};

use windows_sys::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};

/// With less than the first free it is scarce, until there is as much as the second. (With one bound the caches would come and go.)
const BOUNDS: [u64; 2] = [3 << 30, 4 << 30];
/// So much of each cache goes at a time: what comes back has to be filled again, and giving memory back takes time, too.
pub(crate) const STEP: usize = 16 << 20;

static SCARCE: AtomicBool = AtomicBool::new(false);

/// `free`: of the PC's memory, and of what Windows may still promise.
fn scarce(free: [u64; 2], was: bool) -> bool {
    free[0].min(free[1]) < BOUNDS[usize::from(was)]
}

/// As it was seen last.
pub(crate) fn is() -> bool {
    SCARCE.load(Relaxed)
}

/// The PC's free memory now, where Windows says it.
pub(crate) fn free() -> Option<u64> {
    let mut m = MEMORYSTATUSEX { dwLength: size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
    // SAFETY: a structure of the size it says.
    (unsafe { GlobalMemoryStatusEx(&mut m) } != 0).then_some(m.ullAvailPhys)
}

/// Looks. (A question of a microsecond; for whoever comes by some times a second.)
pub(crate) fn look() -> bool {
    /// It is said no more often than this, on a PC that is at the bound all the time.
    const SAID: Duration = Duration::from_secs(60);
    static LAST: Mutex<Option<Instant>> = Mutex::new(None);
    let mut m = MEMORYSTATUSEX { dwLength: size_of::<MEMORYSTATUSEX>() as u32, ..Default::default() };
    // SAFETY: a structure of the size it says.
    if unsafe { GlobalMemoryStatusEx(&mut m) } == 0 {
        return is();
    }
    let (was, free) = (is(), [m.ullAvailPhys, m.ullAvailPageFile]);
    let now = scarce(free, was);
    if now != was {
        SCARCE.store(now, Relaxed);
        let mut last = LAST.lock().unwrap_or_else(|e| e.into_inner());
        if last.is_none_or(|at| at.elapsed() >= SAID) {
            *last = Some(Instant::now());
            let [free, promised] = free.map(|b| b >> 20);
            let what = if now { "short of memory: what is only kept for later goes back" } else { "no longer short of memory" };
            tracing::info!("system: the PC is {what} ({free} MiB free, {promised} MiB more could be promised)");
        }
    }
    now
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn it_is_over_only_with_some_more_room() {
        let gib = |n: u64| n << 30;
        assert!(!scarce([gib(3), gib(9)], false) && scarce([gib(3) - 1, gib(9)], false));
        assert!(scarce([gib(4) - 1, gib(9)], true) && !scarce([gib(4), gib(4)], true));
        // What Windows can promise counts as well.
        assert!(scarce([gib(9), gib(2)], false));
        look();
    }
}
