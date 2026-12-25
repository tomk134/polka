//! Many of the game's reads at the disk at once (docs/PC_SYSTEM.md, "Files").
//!
//! A thread that waits for each of its reads has one on its way, and the few threads there are have four: a disk of today answers thirty in hardly more
//! time. So one thread takes the reads as their turn comes ([`super::Lanes`]) and gives them to Windows without waiting, and Windows says at a port
//! which are there. The other threads only unpack. Reads that lie one behind the other in a file and stand so in the line go as one.
//!
//! What the player is about to see never waits for what is read ahead: some of the places at the disk are not for that ([`allowed`]).
//!
//! Whatever is not plain (a read that fails, a very long one, bytes that make no sense) is done as it was before this, by a thread of its own that
//! tries again and says what is wrong ([`super::Reads::do_it`]).
use std::collections::HashMap;
use std::io;
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering::Relaxed, Ordering::SeqCst};
use std::sync::{Arc, Mutex};
use std::time::Instant;

use windows_sys::Win32::Foundation::{CloseHandle, ERROR_IO_PENDING, GetLastError, HANDLE, INVALID_HANDLE_VALUE, WAIT_TIMEOUT};
use windows_sys::Win32::Storage::FileSystem::ReadFile;
use windows_sys::Win32::System::IO::{CreateIoCompletionPort, GetQueuedCompletionStatusEx, OVERLAPPED, OVERLAPPED_ENTRY, PostQueuedCompletionStatus};

use super::{File, Got, Packing, Reads, SOMETIME, SOON, Source, URGENT, Underway, WAITED, lock};

/// How it is done.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(in crate::system) struct How {
    /// So many at the disk at once.
    pub(in crate::system) most: usize,
    /// Neighbours go as one.
    pub(in crate::system) joined: bool,
    /// Past Windows' cache.
    pub(in crate::system) past: bool,
}

impl How {
    pub(in crate::system) const USUAL: How = How { most: 32, joined: true, past: false };

    /// `POLKA_READS`: 0: as it was before; 1: this; another number: so many at once. `POLKA_READS_JOINED=0`, `POLKA_READS_PAST=1`.
    pub(in crate::system) fn wanted() -> Option<How> {
        let said = |name: &str| std::env::var(name).ok().map(|v| v.trim().to_ascii_lowercase());
        let is = |name: &str, usual: bool| said(name).map_or(usual, |v| !matches!(v.as_str(), "0" | "off" | "false" | "no" | ""));
        let most = match said("POLKA_READS").as_deref() {
            Some("0" | "off" | "false" | "no") => return None,
            Some(text) => text.parse::<usize>().ok().filter(|&n| n > 1).map_or(How::USUAL.most, |n| n.clamp(4, 256)),
            None => How::USUAL.most,
        };
        Some(How { most, joined: is("POLKA_READS_JOINED", How::USUAL.joined), past: is("POLKA_READS_PAST", How::USUAL.past) })
    }
}

/// One read of Windows' is not longer than this, whatever was joined for it.
const JOINED: u64 = 1 << 20;
/// Between neighbours there may be so many bytes that nobody wants. (Each block of a packed file begins on 256 bytes, each piece on 16.)
const BETWEEN: u64 = 256;
/// What is longer has a thread to itself, as before.
const LONG: u64 = 4 << 20;
/// Bytes that were read and wait to be unpacked, or are being read: with more than this no read is begun; with a half of it none that is not urgent.
const HELD: usize = 64 << 20;
/// Whole pages: what a disk is read by past Windows' cache.
const PAGE: u64 = 4096;

/// Memory reads go to first, used again and again.
pub(super) struct Block {
    at: *mut u8,
    room: usize,
    port: Arc<Port>,
}

// SAFETY: memory of its own; Windows writes it while nobody else has it, and then it is only read.
unsafe impl Send for Block {}
unsafe impl Sync for Block {}

impl Block {
    #[cfg(test)]
    pub(super) fn at(&self) -> *mut u8 {
        self.at
    }

    /// So many bytes of it from there on.
    ///
    /// # Safety
    /// They were written.
    pub(super) unsafe fn part(&self, from: usize, bytes: usize) -> &[u8] {
        assert!(from.checked_add(bytes).is_some_and(|end| end <= self.room));
        // SAFETY: within the block; the caller's.
        unsafe { std::slice::from_raw_parts(self.at.add(from), bytes) }
    }
}

impl Drop for Block {
    fn drop(&mut self) {
        self.port.takes_back(self.at, self.room);
    }
}

fn layout(room: usize) -> std::alloc::Layout {
    std::alloc::Layout::from_size_align(room, PAGE as usize).expect("a power of two")
}

/// Where Windows says that reads are there, and the blocks they go to.
struct Port {
    port: HANDLE,
    /// The thread sleeps there, or is about to: whoever has something for it wakes it.
    rests: AtomicBool,
    /// Bytes of the blocks somebody has.
    held: AtomicUsize,
    free: Mutex<(Vec<(usize, usize)>, usize)>,
}

// SAFETY: a handle of Windows' and memory nobody has.
unsafe impl Send for Port {}
unsafe impl Sync for Port {}

impl Port {
    /// So many bytes that nobody has stay for the next ones.
    const KEPT: usize = 16 << 20;

    fn takes_back(&self, at: *mut u8, room: usize) {
        let kept = {
            let (all, bytes) = &mut *lock(&self.free);
            let kept = *bytes + room <= Self::KEPT;
            if kept {
                all.push((room, at as usize));
                *bytes += room;
            }
            kept
        };
        if !kept {
            // SAFETY: made with this layout.
            unsafe { std::alloc::dealloc(at, layout(room)) };
        }
        // (It may have waited for that.)
        if self.held.fetch_sub(room, SeqCst) >= HELD / 2 {
            self.wakes();
        }
    }

    fn block(self: &Arc<Self>, bytes: usize) -> Option<Block> {
        let room = bytes.max(64 << 10).next_power_of_two();
        let had = {
            let (all, bytes) = &mut *lock(&self.free);
            all.iter().rposition(|&(r, _)| r == room).map(|i| {
                *bytes -= room;
                all.swap_remove(i).1 as *mut u8
            })
        };
        // SAFETY: a layout with bytes.
        let at = had.unwrap_or_else(|| unsafe { std::alloc::alloc(layout(room)) });
        if at.is_null() {
            return None;
        }
        self.held.fetch_add(room, SeqCst);
        Some(Block { at, room, port: self.clone() })
    }

    fn wakes(&self) {
        if self.rests.swap(false, SeqCst) {
            // SAFETY: a port of ours. (If it fails, the thread looks by itself soon.)
            unsafe { PostQueuedCompletionStatus(self.port, 0, 0, std::ptr::null()) };
        }
    }
}

/// See the module.
pub(super) struct Disk {
    port: Arc<Port>,
    how: How,
    /// Those at the disk now.
    pub(super) flying: AtomicUsize,
    counts: Counts,
}

/// Since the last line.
#[derive(Default)]
struct Counts {
    /// Reads Windows was given, those of ours that were in them, their bytes, and microseconds from the one end to the other, all together.
    given: AtomicU64,
    parts: AtomicU64,
    bytes: AtomicU64,
    time: AtomicU64,
    /// The longest of them, and the most there were at once.
    longest: AtomicU64,
    most: AtomicU64,
    /// Microseconds in which there was one at all, and in which the thread was in Windows' function to begin one.
    any: AtomicU64,
    begins: AtomicU64,
    /// Those that failed and were done the other way.
    again: AtomicU64,
}

/// One read of Windows'.
#[repr(C)]
struct Flight {
    /// (First: this is what Windows gives back.)
    place: OVERLAPPED,
    /// Where it goes, if not to the reads' own place.
    block: Option<Arc<Block>>,
    /// Each with where its bytes begin in the block.
    parts: Vec<(Underway, usize)>,
    /// So many bytes have to come.
    needed: usize,
    file: &'static File,
    at: u64,
    lane: usize,
    since: Instant,
}

/// Whether a read of each kind may go to the disk where there are `flying` so far of `most` (`soon`: those that are not urgent; `sometime`: those that are least
/// of all) and bytes of `held` wait.
fn allowed(most: usize, flying: usize, soon: usize, sometime: usize, held: usize) -> [bool; 4] {
    let any = flying < most && held < HELD;
    // (A quarter of the places is for what is urgent.)
    let less = any && soon < most - most / 4 && held < HELD / 2;
    let mut may = [false; 4];
    (may[WAITED], may[URGENT], may[SOON], may[SOMETIME]) = (any, any, less, less && sometime < most / 2);
    may
}

impl Disk {
    pub(super) fn new(how: How) -> io::Result<Disk> {
        // SAFETY: a new port.
        let port = unsafe { CreateIoCompletionPort(INVALID_HANDLE_VALUE, std::ptr::null_mut(), 0, 1) };
        if port.is_null() {
            return Err(io::Error::last_os_error());
        }
        let port = Port { port, rests: AtomicBool::new(false), held: AtomicUsize::new(0), free: Mutex::default() };
        Ok(Disk { port: Arc::new(port), how, flying: AtomicUsize::new(0), counts: Counts::default() })
    }

    pub(super) fn wakes(&self) {
        self.port.wakes();
    }

    #[cfg(test)]
    pub(super) fn block(&self, bytes: usize) -> Block {
        self.port.block(bytes).unwrap()
    }

    /// Whether this one goes to the disk by itself. What does not is for the threads.
    pub(super) fn takes(&self, read: &super::Read) -> bool {
        let fits = read.packing != Packing::None || read.stored <= read.bytes;
        matches!(read.from, Source::File(..)) && read.stored != 0 && read.bytes != 0 && read.to != 0 && fits && u64::from(read.stored) <= LONG
    }

    /// How it goes, for the log.
    pub(super) fn line(&self) -> String {
        let take = |count: &AtomicU64| count.swap(0, Relaxed);
        let c = &self.counts;
        let (given, parts, bytes, time, any) = (take(&c.given), take(&c.parts), take(&c.bytes), take(&c.time), take(&c.any));
        let each = |of: u64| if of == 0 { 0.0 } else { time as f64 / of as f64 };
        format!(
            "at the disk {given} for {parts} of them with {:.1} MiB, {:.2} ms each and {:.1} ms the longest, {:.1} at once while there was any and {} at the most of {}, {} ms to begin them, {} done again by a thread, {} MiB read and not unpacked",
            bytes as f64 / (1 << 20) as f64,
            each(given) / 1000.0,
            take(&c.longest) as f64 / 1000.0,
            each(any),
            take(&c.most),
            self.how.most,
            take(&c.begins) / 1000,
            take(&c.again),
            self.port.held.load(Relaxed) >> 20,
        )
    }
}

/// The thread's own: files as it has them open, and what is on its way.
struct Mine {
    handles: HashMap<usize, HANDLE>,
    flying: [usize; 4],
    /// Since when there is one.
    any: Option<Instant>,
}

impl Reads {
    /// What the thread at the disk does.
    pub(super) fn at_the_disk(&self, disk: &Disk) {
        let mut mine = Mine { handles: HashMap::new(), flying: [0; 4], any: None };
        loop {
            while let Some((lane, first, others)) = self.next_for(disk, &mine) {
                self.begins(disk, &mut mine, lane, first, others);
            }
            // (Whoever puts something into the lines behind this wakes it, and what came in before is found now.)
            disk.port.rests.store(true, SeqCst);
            if let Some((lane, first, others)) = self.next_for(disk, &mine) {
                disk.port.rests.store(false, SeqCst);
                self.begins(disk, &mut mine, lane, first, others);
                continue;
            }
            self.lands(disk, &mut mine);
        }
    }

    /// The next read, and those that go with it.
    fn next_for(&self, disk: &Disk, mine: &Mine) -> Option<(usize, Underway, Vec<Underway>)> {
        let [urgent, soon, sometime, waited] = mine.flying;
        let may = allowed(disk.how.most, urgent + soon + sometime + waited, soon + sometime, sometime, disk.port.held.load(SeqCst));
        if !may.contains(&true) {
            return None;
        }
        let mut lanes = lock(&self.lanes);
        let (lane, first) = lanes.next_of(may)?;
        let mut others = Vec::new();
        if disk.how.joined
            && let Source::File(file, at) = first.read.from
        {
            let mut end = at + u64::from(first.read.stored);
            let known = |u: &Underway| self.known(&u.read).is_some();
            // (What is kept unpacked lies elsewhere.)
            if !known(&first) {
                while let Some(next) = lanes.next_if(lane, |u| match u.read.from {
                    Source::File(other, place) => {
                        std::ptr::eq(other, file) && place >= end && place - end < BETWEEN && place + u64::from(u.read.stored) - at <= JOINED && !known(u)
                    }
                    Source::Memory(_) => false,
                }) {
                    if let Source::File(_, place) = next.read.from {
                        end = place + u64::from(next.read.stored);
                    }
                    others.push(next);
                }
            }
        }
        Some((lane, first, others))
    }

    /// Gives a read to Windows.
    fn begins(&self, disk: &Disk, mine: &mut Mine, lane: usize, first: Underway, others: Vec<Underway>) {
        let now = Instant::now();
        let mut parts: Vec<(Underway, usize)> = Vec::with_capacity(1 + others.len());
        for mut u in std::iter::once(first).chain(others) {
            self.counts.waited[lane].fetch_max(now.saturating_duration_since(u.since).as_micros() as u64, Relaxed);
            u.begun = Some(now);
            parts.push((u, 0));
        }
        let kept = if parts.len() == 1 { self.known(&parts[0].0.read) } else { None };
        let (file, at, bytes) = match (&kept, parts[0].0.read.from) {
            (Some((store, place)), _) => (store.data(), place.at, place.all()),
            (None, Source::File(file, at)) => {
                let end = parts.iter().map(|(u, _)| match u.read.from {
                    Source::File(_, place) => place + u64::from(u.read.stored),
                    Source::Memory(_) => at,
                });
                (file, at, (end.max().unwrap_or(at) - at) as usize)
            }
            (None, Source::Memory(_)) => return self.there(parts.into_iter().map(|p| p.0)),
        };
        // What is not packed goes to its place at once, if nobody has to cut something off it.
        let alone = parts.len() == 1 && parts[0].0.read.packing == Packing::None && !disk.how.past;
        let from = if disk.how.past { at & !(PAGE - 1) } else { at };
        let whole = if disk.how.past { (at + bytes as u64).next_multiple_of(PAGE) - from } else { bytes as u64 } as usize;
        let block = if alone {
            None
        } else {
            match disk.port.block(whole) {
                Some(block) => Some(Arc::new(block)),
                None => return self.again(disk, parts, file, at, &io::ErrorKind::OutOfMemory.into(), "memory for it"),
            }
        };
        let to = block.as_ref().map_or(parts[0].0.read.to as *mut u8, |b| b.at);
        for (u, within) in &mut parts {
            *within = match (&kept, u.read.from) {
                (None, Source::File(_, place)) => (place - from) as usize,
                _ => (at - from) as usize,
            };
            if let Some((_, place)) = &kept {
                u.kept = Some(*place);
            }
        }
        let handle = match mine.handles.get(&std::ptr::from_ref(file).addr()) {
            Some(&handle) => handle,
            None => match self.opened(disk, file) {
                Ok(handle) => *mine.handles.entry(std::ptr::from_ref(file).addr()).or_insert(handle),
                Err(why) => return self.again(disk, parts, file, at, &why, "opening it once more"),
            },
        };
        // SAFETY: a structure of numbers and nothing.
        let mut place: OVERLAPPED = unsafe { std::mem::zeroed() };
        place.Anonymous.Anonymous.Offset = from as u32;
        place.Anonymous.Anonymous.OffsetHigh = (from >> 32) as u32;
        let (n, needed) = (parts.len() as u64, (at - from) as usize + bytes);
        let flight = Box::into_raw(Box::new(Flight { place, block, parts, needed, file, at, lane, since: now }));
        // SAFETY: the file's handle. The flight, and with it the place the bytes go to, is given up only when the port has said that the read is over.
        let begun = unsafe { ReadFile(handle, to, whole as u32, std::ptr::null_mut(), flight.cast()) != 0 || GetLastError() == ERROR_IO_PENDING };
        if !begun {
            let why = io::Error::last_os_error();
            // SAFETY: Windows did not take it.
            let flight = unsafe { Box::from_raw(flight) };
            self.lets_go(mine, file);
            return self.again(disk, flight.parts, file, at, &why, "a read");
        }
        mine.any.get_or_insert(now);
        mine.flying[lane] += 1;
        let flying = disk.flying.fetch_add(1, Relaxed) + 1;
        let c = &disk.counts;
        c.begins.fetch_add(now.elapsed().as_micros() as u64, Relaxed);
        c.most.fetch_max(flying as u64, Relaxed);
        c.given.fetch_add(1, Relaxed);
        c.parts.fetch_add(n, Relaxed);
        c.bytes.fetch_add(whole as u64, Relaxed);
    }

    /// Sleeps until reads are there (or something else is to be done), and hands them on.
    fn lands(&self, disk: &Disk, mine: &mut Mine) {
        const ENTRIES: usize = 64;
        // SAFETY: structures of numbers.
        let mut entries: [OVERLAPPED_ENTRY; ENTRIES] = unsafe { std::mem::zeroed() };
        let mut n = 0;
        // SAFETY: our port, and room for so many. (Half a second at the most: if nobody woke it, that is all there is lost.)
        let done = unsafe { GetQueuedCompletionStatusEx(disk.port.port, entries.as_mut_ptr(), ENTRIES as u32, &mut n, 500, 0) };
        disk.port.rests.store(false, SeqCst);
        if done == 0 {
            // SAFETY: a plain question.
            let why = unsafe { GetLastError() };
            if why != WAIT_TIMEOUT {
                super::once(format_args!("the port of the reads at the disk does not answer: {}", io::Error::from_raw_os_error(why as i32)));
                std::thread::sleep(std::time::Duration::from_millis(1));
            }
            return;
        }
        let now = Instant::now();
        for entry in entries.iter().take(n as usize).filter(|entry| !entry.lpOverlapped.is_null()) {
            // SAFETY: one of ours ([`Self::begins`]), which Windows gives back once.
            let flight = unsafe { Box::from_raw(entry.lpOverlapped.cast::<Flight>()) };
            mine.flying[flight.lane] -= 1;
            disk.flying.fetch_sub(1, Relaxed);
            let took = now.saturating_duration_since(flight.since).as_micros() as u64;
            disk.counts.time.fetch_add(took, Relaxed);
            disk.counts.longest.fetch_max(took, Relaxed);
            let Flight { place, block, parts, needed, file, at, .. } = *flight;
            let bytes = entry.dwNumberOfBytesTransferred as usize;
            if place.Internal != 0 || bytes < needed {
                let why = if place.Internal != 0 { io::Error::other(format!("status {:#x}", place.Internal as u32)) } else { io::ErrorKind::UnexpectedEof.into() };
                self.lets_go(mine, file);
                self.again(disk, parts, file, at, &why, "a read on its way");
                continue;
            }
            self.there(parts.into_iter().map(|(mut u, within)| {
                u.landed = Some(now);
                u.got = Some(match &block {
                    Some(block) => Got::In(block.clone(), within),
                    None => Got::Place,
                });
                u
            }));
        }
        if let Some(any) = mine.any.take() {
            disk.counts.any.fetch_add(any.elapsed().as_micros() as u64, Relaxed);
            mine.any = (disk.flying.load(Relaxed) != 0).then(Instant::now);
        }
    }

    /// The file once more, for reads that end at the port.
    fn opened(&self, disk: &Disk, file: &File) -> io::Result<HANDLE> {
        let handle = file.once_more(disk.how.past)?;
        // SAFETY: two handles of ours.
        if unsafe { CreateIoCompletionPort(handle, disk.port.port, 1, 0) }.is_null() {
            let why = io::Error::last_os_error();
            // SAFETY: just opened, and nobody else has it.
            unsafe { CloseHandle(handle) };
            return Err(why);
        }
        Ok(handle)
    }

    /// Something was wrong with the file: the next read has it opened anew. (Reads that are still on their way with the old handle end there: it is closed
    /// when they have, by Windows.)
    fn lets_go(&self, mine: &mut Mine, file: &File) {
        if let Some(handle) = mine.handles.remove(&std::ptr::from_ref(file).addr()) {
            // SAFETY: ours, and nobody begins a read with it from here on.
            unsafe { CloseHandle(handle) };
        }
    }

    /// These did not work this way: a thread does them, tries again, and says if they cannot be had.
    fn again(&self, disk: &Disk, parts: Vec<(Underway, usize)>, file: &File, at: u64, why: &io::Error, what: &str) {
        if disk.counts.again.fetch_add(parts.len() as u64, Relaxed) == 0 {
            super::once(format_args!("{what} did not work for {} at {at:#x}: {why}; a thread does it by itself (counted from here on)", file.name));
        }
        self.there(parts.into_iter().map(|(mut u, _)| {
            (u.got, u.kept) = (None, None);
            u
        }));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_urgent_always_finds_a_place() {
        let may = |flying, soon, sometime, held| allowed(32, flying, soon, sometime, held);
        assert_eq!(may(0, 0, 0, 0), [true; 4]);
        // Half of the places are for what is read some time, three quarters for all that is not urgent.
        assert_eq!(may(16, 16, 16, 0), [true, true, false, true]);
        assert_eq!(may(24, 24, 10, 0), [true, false, false, true]);
        assert_eq!(may(31, 24, 10, 0), [true, false, false, true]);
        assert_eq!(may(32, 0, 0, 0), [false; 4]);
        // So it is with the memory.
        assert_eq!(may(0, 0, 0, HELD / 2), [true, false, false, true]);
        assert_eq!(may(0, 0, 0, HELD), [false; 4]);
        for most in 4..=256 {
            assert!(allowed(most, most - most / 4, most - most / 4, 0, 0)[URGENT] && !allowed(most, most - most / 4, most - most / 4, 0, 0)[SOON]);
        }
    }

    #[test]
    fn blocks_are_used_again() {
        let disk = Disk::new(How::USUAL).unwrap();
        let a = disk.port.block(70_000).unwrap();
        let at = a.at;
        assert_eq!((a.room, at.addr() % PAGE as usize, disk.port.held.load(SeqCst)), (128 << 10, 0, 128 << 10));
        drop(a);
        assert_eq!(disk.port.held.load(SeqCst), 0);
        let b = disk.port.block(100_000).unwrap();
        assert!(b.at == at && disk.port.block(100_000).unwrap().at != at);
    }
}
