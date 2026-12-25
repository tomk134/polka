//! Reads from the game's files, done by threads of ours (docs/PC_SYSTEM.md, "Files").
//!
//! The console had a piece of hardware that read, unpacked and put in place what the engine asked for. Here a few threads do: each takes the next
//! read, unpacks it into its place and says that it has landed. What is urgent goes first, but not at the cost of everything else ([`Lanes`]).
//! Another thread has them from Windows, many at once ([`disk`]). `POLKA_READS=0`: each has its own from Windows and waits for it, as before.

use std::collections::{BTreeMap, VecDeque};
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed, Ordering::SeqCst};
use std::sync::{Arc, Condvar, Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use darner_formats::bcpack::{self, Tables};
use windows_sys::Win32::System::Threading::{INFINITE, WaitOnAddress, WakeByAddressAll};

use super::files::File;
use super::reads_shield as shield;
use super::store::{Key, Place, Store};
use crate::render::{Landing, landed, landing};

#[path = "reads_disk.rs"]
pub(super) mod disk;
use disk::{Block, Disk, How};

/// What was done to a file's bytes, and has to be undone.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Packing {
    None,
    /// zlib.
    Stream,
    /// A texture of the format BC1…BC7, by that number, packed the console's own way.
    Blocks(u8),
}

/// Where a read has its bytes from.
#[derive(Clone, Copy)]
pub(super) enum Source {
    /// This file, from this byte on.
    File(&'static File, u64),
    /// Memory of the engine's.
    Memory(usize),
}

/// One read: so many bytes, unpacked to so many, to an address.
#[derive(Clone, Copy)]
pub(super) struct Read {
    pub(super) from: Source,
    pub(super) stored: u32,
    pub(super) packing: Packing,
    pub(super) to: usize,
    pub(super) bytes: u32,
}

/// How many reads somebody waits for are still on their way.
#[derive(Default)]
pub(super) struct Left {
    reads: AtomicU32,
    /// How many of them did not work.
    failed: AtomicU32,
}

impl Left {
    pub(super) fn none(&self) -> bool {
        self.reads.load(SeqCst) == 0
    }

    pub(super) fn add(&self, reads: usize) {
        self.reads.fetch_add(reads as u32, SeqCst);
    }

    fn one_less(&self, ok: bool) {
        if !ok {
            self.failed.fetch_add(1, SeqCst);
        }
        if self.reads.fetch_sub(1, SeqCst) == 1 {
            // SAFETY: an address nobody writes through here.
            unsafe { WakeByAddressAll(self.reads.as_ptr().cast()) };
        }
    }

    /// Until one of them is there, or so many milliseconds are over.
    pub(super) fn wait_a_little(&self, most: u32) {
        let left = self.reads.load(SeqCst);
        if left != 0 {
            // SAFETY: as in [`Self::wait`].
            unsafe { WaitOnAddress(self.reads.as_ptr().cast(), (&raw const left).cast(), 4, most) };
        }
    }

    /// Until there are none.
    pub(super) fn wait(&self) {
        loop {
            let left = self.reads.load(SeqCst);
            if left == 0 {
                return;
            }
            // SAFETY: both hold four bytes; it returns when they differ, or somebody says that they do.
            unsafe { WaitOnAddress(self.reads.as_ptr().cast(), (&raw const left).cast(), 4, INFINITE) };
        }
    }
}

/// A read on its way.
pub(super) struct Underway {
    read: Read,
    landing: Landing,
    left: Arc<Left>,
    /// Since when it stands in line, when it left that, and when its bytes were there.
    since: Instant,
    begun: Option<Instant>,
    landed: Option<Instant>,
    number: u64,
    lane: usize,
    /// Its bytes as they were read, if somebody has done that already, and if they are from what was kept unpacked, where they lay there.
    got: Option<Got>,
    kept: Option<Place>,
}

/// Where the bytes of a read are that Windows is through with.
enum Got {
    /// Where they are to go.
    Place,
    /// Here, from this byte on.
    In(Arc<Block>, usize),
}

impl Underway {
    /// (The renderer is asked at once where it goes: what a texture is read into is known by its address only until all of it is there.)
    pub(super) fn new(read: Read, left: Arc<Left>) -> Underway {
        let landing = landing(read.to, read.bytes as usize);
        Underway { landing, read, left, since: Instant::now(), begun: None, landed: None, number: 0, lane: SOMETIME, got: None, kept: None }
    }

    /// What it takes of the threads' time, more or less.
    fn cost(&self) -> u64 {
        (16 << 10) + u64::from(self.read.stored.max(self.read.bytes))
    }
}

/// How urgent a read is: what plays next, what the player is about to see, the rest.
pub(super) const URGENT: usize = 0;
pub(super) const SOON: usize = 1;
pub(super) const SOMETIME: usize = 2;
/// And before all of them what a thread of the game stands still for ([`now`]).
const WAITED: usize = 3;
const NAMES: [&str; 4] = ["urgent", "soon", "some time", "somebody stands still for it"];

/// The reads nobody has begun yet, by how urgent they are. Each kind pays for what it takes, the more urgent ones less, and the one that has paid
/// least is next. One that has stood for long moves up ([`Lanes::OLD`]).
#[derive(Default)]
struct Lanes {
    waiting: [VecDeque<Underway>; 3],
    paid: [u64; 3],
    /// Those of [`WAITED`], and how many of them went in a row.
    waited: VecDeque<Underway>,
    row: usize,
    /// Those that stand for long move up, and so many were taken so far.
    rise: bool,
    taken: usize,
    /// How many did.
    risen: u64,
}

impl Lanes {
    const PRICE: [u64; 3] = [1, 4, 16];
    /// After so many that somebody stands still for comes one of the others.
    const ROW: usize = 3;
    /// What has stood for so long in a lane that is not urgent counts as one of the lane above, but only one of so many that go: a line of old ones does
    /// not crowd out what is urgent.
    const OLD: Duration = Duration::from_millis(500);
    const ONE_OF: usize = 4;

    fn add(&mut self, lane: usize, reads: impl Iterator<Item = Underway>) {
        if lane == WAITED {
            return self.waited.extend(reads);
        }
        // (One that had nothing to do cannot save up for later.)
        if self.waiting[lane].is_empty()
            && let Some(least) = (0..3).filter(|&other| !self.waiting[other].is_empty()).map(|other| self.paid[other]).min()
        {
            self.paid[lane] = self.paid[lane].max(least);
        }
        self.waiting[lane].extend(reads);
    }

    /// The next one, and what kind it is.
    fn next(&mut self) -> Option<(usize, Underway)> {
        self.next_of([true; 4])
    }

    /// The next one of these kinds.
    fn next_of(&mut self, may: [bool; 4]) -> Option<(usize, Underway)> {
        let lane = (0..3).filter(|&lane| may[lane] && !self.waiting[lane].is_empty()).min_by_key(|&lane| self.paid[lane]);
        if may[WAITED]
            && (self.row < Self::ROW || lane.is_none())
            && let Some(next) = self.waited.pop_front()
        {
            self.row += 1;
            return Some((WAITED, next));
        }
        let lane = lane?;
        self.row = 0;
        self.taken += 1;
        let old = |&lane: &usize| may[lane] && self.waiting[lane].front().is_some_and(|u| u.since.elapsed() >= Self::OLD);
        let (lane, price) = match (SOON..=SOMETIME).find(old).filter(|_| self.rise && self.taken.is_multiple_of(Self::ONE_OF)) {
            Some(old) => {
                self.risen += u64::from(old != lane);
                (old, Self::PRICE[old - 1])
            }
            None => (lane, Self::PRICE[lane]),
        };
        let next = self.waiting[lane].pop_front()?;
        self.paid[lane] += next.cost() * price;
        Some((lane, next))
    }

    /// The one that is first in this lane now, if it is one of these. (It goes with the one before it, and pays as that did.)
    fn next_if(&mut self, lane: usize, wanted: impl Fn(&Underway) -> bool) -> Option<Underway> {
        let all = if lane == WAITED { &mut self.waited } else { &mut self.waiting[lane] };
        let next = all.pop_front_if(|u| wanted(u))?;
        if lane != WAITED {
            self.paid[lane] += u64::from(next.read.stored.max(next.read.bytes)) * Self::PRICE[lane];
        }
        Some(next)
    }

    /// Whether there is nothing but what is read some time.
    fn is_calm(&self) -> bool {
        self.waited.is_empty() && self.waiting[URGENT].is_empty() && self.waiting[SOON].is_empty()
    }

    /// One of those somebody waits for himself, if nobody has begun with it.
    fn mine(&mut self, left: &Arc<Left>) -> Option<Underway> {
        let n = self.waited.iter().position(|u| Arc::ptr_eq(&u.left, left))?;
        self.waited.remove(n)
    }

    fn count(&self) -> usize {
        self.waited.len() + self.waiting.iter().map(VecDeque::len).sum::<usize>()
    }
}

/// The bytes something is being read into, for whoever wants to give that memory to somebody else.
#[derive(Default)]
struct Places {
    /// By where they begin (and by the read's number: there may be two), up to [`Places::SHORT`] bytes of them.
    short: BTreeMap<(usize, u64), usize>,
    long: Vec<(usize, u64, usize)>,
}

impl Places {
    const SHORT: usize = 1 << 20;

    fn add(&mut self, at: usize, number: u64, bytes: usize) {
        if bytes <= Self::SHORT {
            self.short.insert((at, number), bytes);
        } else {
            self.long.push((at, number, bytes));
        }
    }

    fn remove(&mut self, at: usize, number: u64) {
        if self.short.remove(&(at, number)).is_none() {
            self.long.retain(|&(_, other, _)| other != number);
        }
    }

    fn any_in(&self, at: usize, bytes: usize) -> bool {
        let end = at.saturating_add(bytes);
        let meets = |from: usize, bytes: usize| from < end && from.saturating_add(bytes) > at;
        let first = at.saturating_sub(Self::SHORT);
        self.short.range((first, 0)..(end, 0)).any(|(&(from, _), &bytes)| meets(from, bytes)) || self.long.iter().any(|&(from, _, bytes)| meets(from, bytes))
    }
}

/// What has been done since the last time somebody asked.
#[derive(Default)]
struct Counts {
    reads: AtomicU64,
    stored: AtomicU64,
    bytes: AtomicU64,
    kept: AtomicU64,
    reading: AtomicU64,
    unpacking: AtomicU64,
    /// The longest a read of each kind has waited for its turn, and the longest until it was in its place, in microseconds.
    waited: [AtomicU64; 4],
    longest: [AtomicU64; 4],
    /// Reads that took longer than [`LATE`].
    late: AtomicU64,
    failed: AtomicU64,
    /// Textures that were kept: bytes and microseconds to have them from there, and as they lie in the game's files. Those that were unpacked: bytes
    /// as they were packed, and microseconds for that.
    from_there: [AtomicU64; 2],
    in_place_of: AtomicU64,
    textures: [AtomicU64; 2],
}

/// The threads and what they have to do.
struct Reads {
    lanes: Mutex<Lanes>,
    /// Those whose bytes are there and that have to be unpacked (without [`Self::disk`]: none).
    ready: Mutex<Lanes>,
    more: Condvar,
    disk: Option<Disk>,
    places: Mutex<Places>,
    numbers: AtomicU64,
    /// (There for good, as this is.)
    store: Option<&'static Store>,
    tables: Option<Tables>,
    counts: Counts,
    /// What each read took until it was in its place, for whoever measures it.
    #[cfg(test)]
    took: Mutex<Vec<(usize, u32)>>,
}

/// A read that takes longer than this until it is in its place is told of, one in [`SELDOM`] at the most.
const LATE: Duration = Duration::from_millis(250);
const SELDOM: Duration = Duration::from_secs(5);

static READS: OnceLock<Reads> = OnceLock::new();

fn lock<T>(what: &Mutex<T>) -> MutexGuard<'_, T> {
    what.lock().unwrap_or_else(|e| e.into_inner())
}

/// What a thread keeps for its reads.
#[derive(Default)]
struct Room {
    packed: Vec<u8>,
    other: Vec<u8>,
    unpacker: Option<darner_deflate::Decompressor>,
}

impl Room {
    /// What only one read in many has needed goes again.
    fn tidy(&mut self) {
        const KEPT: usize = 16 << 20;
        for buffer in [&mut self.packed, &mut self.other] {
            if buffer.capacity() > KEPT {
                *buffer = Vec::new();
            }
        }
    }
}

/// What is wrong with a read.
enum Wrong {
    /// Its bytes are not to be had.
    Gone(String),
    /// They make no sense.
    Damaged(String),
}

impl<T: Into<String>> From<T> for Wrong {
    fn from(why: T) -> Wrong {
        Wrong::Damaged(why.into())
    }
}

/// The first so many bytes of a buffer, which grows for them.
fn part(buffer: &mut Vec<u8>, bytes: usize) -> &mut [u8] {
    if buffer.len() < bytes {
        buffer.resize(bytes, 0);
    }
    &mut buffer[..bytes]
}

impl Reads {
    /// `how`: many at once at the disk; none: one for each thread.
    fn new(store: Option<&'static Store>, how: Option<How>) -> Reads {
        let tables = Tables::builtin().inspect_err(|why| tracing::error!("files: no packed texture can be read: {why:?}")).ok();
        let disk = how.and_then(|how| {
            let disk = Disk::new(how);
            disk.inspect_err(|why| tracing::warn!("files: each thread reads for itself, for Windows gives no port: {why}")).ok()
        });
        let lanes = || Mutex::new(Lanes { rise: disk.is_some(), ..Default::default() });
        Reads {
            lanes: lanes(),
            ready: lanes(),
            more: Condvar::new(),
            disk,
            places: Mutex::default(),
            numbers: AtomicU64::new(1),
            store,
            tables,
            counts: Counts::default(),
            #[cfg(test)]
            took: Mutex::default(),
        }
    }

    /// The line the threads that unpack take from.
    fn theirs(&self) -> &Mutex<Lanes> {
        if self.disk.is_some() { &self.ready } else { &self.lanes }
    }

    /// Where a texture lies that was kept unpacked.
    fn known(&self, read: &Read) -> Option<(&'static Store, Place)> {
        match (read.packing, read.from, self.store) {
            (Packing::Blocks(format), Source::File(file, at), Some(store)) => Some((store, store.place(&Key::new(file, at, read.stored, read.bytes, format))?)),
            _ => None,
        }
    }

    /// Nobody waits for anything, more or less.
    fn is_calm(&self) -> bool {
        const FEW: usize = 4;
        self.disk.as_ref().is_none_or(|disk| disk.flying.load(Relaxed) < FEW) && lock(&self.lanes).is_calm() && lock(&self.ready).is_calm()
    }

    /// Begins with these, when their turn comes.
    fn start(&self, lane: usize, mut reads: Vec<Underway>) {
        let first = self.numbers.fetch_add(reads.len() as u64, Relaxed);
        {
            let now = Instant::now();
            let mut places = lock(&self.places);
            for (underway, number) in reads.iter_mut().zip(first..) {
                (underway.number, underway.lane, underway.since) = (number, lane, now);
                if matches!(underway.landing, Landing::There) {
                    places.add(underway.read.to, number, underway.read.bytes as usize);
                }
            }
        }
        let Some(disk) = &self.disk else {
            let n = reads.len();
            lock(&self.lanes).add(lane, reads.into_iter());
            return if n == 1 { self.more.notify_one() } else { self.more.notify_all() };
        };
        // (What does not come from the disk, or not in the plain way, is for the threads at once.)
        let (reads, others): (Vec<_>, Vec<_>) = reads.into_iter().partition(|u| disk.takes(&u.read) && !matches!(u.landing, Landing::Across));
        if !reads.is_empty() {
            lock(&self.lanes).add(lane, reads.into_iter());
            disk.wakes();
        }
        if !others.is_empty() {
            self.there(others.into_iter());
        }
    }

    /// Windows is through with these, or has nothing to do with them.
    fn there(&self, all: impl Iterator<Item = Underway>) {
        let mut n = 0;
        for underway in all {
            // (Nothing is left to do: that is no reason to wake a thread.)
            if matches!((&underway.got, &underway.landing), (Some(Got::Place), Landing::There)) {
                self.finish(underway, &mut Room::default());
                continue;
            }
            n += 1;
            lock(&self.ready).add(underway.lane, std::iter::once(underway));
        }
        match n {
            0 => {}
            1 => self.more.notify_one(),
            _ => self.more.notify_all(),
        }
    }

    /// What each thread does. (`n`: which one it is.)
    fn work(&self, n: usize) {
        let mut room = Room::default();
        loop {
            let (lane, next) = {
                let mut lanes = lock(self.theirs());
                loop {
                    if let Some(next) = lanes.next() {
                        break next;
                    }
                    lanes = self.more.wait(lanes).unwrap_or_else(|e| e.into_inner());
                }
            };
            let raised = if n < shield::THREADS && lane != SOMETIME { shield::raised() } else { None };
            self.finish(next, &mut room);
            drop(raised);
        }
    }

    /// Does a read, and says so.
    fn finish(&self, underway: Underway, room: &mut Room) {
        let now = Instant::now();
        let Underway { read, landing, left, number, since, begun, landed: there_since, lane, got, kept } = underway;
        if begun.is_none() {
            self.counts.waited[lane].fetch_max(now.saturating_duration_since(since).as_micros() as u64, Relaxed);
        }
        let there = matches!(landing, Landing::There);
        // (What was read for it and makes no sense is read once more.)
        let ok = !matches!(landing, Landing::Across) && (got.is_some_and(|got| self.takes(&read, kept, got, room)) || self.do_it(&read, room));
        self.counts.reads.fetch_add(1, Relaxed);
        if !ok {
            self.counts.failed.fetch_add(1, Relaxed);
        }
        landed(landing, read.bytes as usize, ok);
        if there {
            lock(&self.places).remove(read.to, number);
        }
        left.one_less(ok);
        let all = since.elapsed();
        self.counts.longest[lane].fetch_max(all.as_micros() as u64, Relaxed);
        #[cfg(test)]
        lock(&self.took).push((lane, all.as_micros() as u32));
        if all >= LATE {
            let begun = begun.unwrap_or(now);
            let ready = there_since.unwrap_or(begun);
            self.late(&read, lane, [begun - since, ready - begun, now.saturating_duration_since(ready), now.elapsed()]);
        }
    }

    /// A read took long: the log says what of that was what, now and then.
    fn late(&self, read: &Read, lane: usize, parts: [Duration; 4]) {
        static LAST: Mutex<(Option<Instant>, u64)> = Mutex::new((None, 0));
        self.counts.late.fetch_add(1, Relaxed);
        let others = {
            let mut last = lock(&LAST);
            if last.0.is_some_and(|at| at.elapsed() < SELDOM) {
                last.1 += 1;
                return;
            }
            last.0 = Some(Instant::now());
            std::mem::take(&mut last.1)
        };
        let [turn, disk, line, does] = parts.map(|part| part.as_secs_f64() * 1e3);
        let waits = [&self.lanes, &self.ready].map(|lanes| lock(lanes).count());
        let flying = self.disk.as_ref().map_or(0, |disk| disk.flying.load(Relaxed));
        let does_it = if self.disk.is_some() { "to unpack it" } else { "to read and unpack it" };
        tracing::info!(
            "files: a read took {:.0} ms ({}): {turn:.0} ms until its turn, {disk:.0} ms at the disk, {line:.0} ms until a thread had time, {does:.0} ms {does_it}; {} bytes of {}, {:?}; {} wait for their turn, {flying} are at the disk, {} wait for a thread; {others} more since the last such line",
            parts.iter().sum::<Duration>().as_secs_f64() * 1e3,
            NAMES[lane],
            read.stored,
            from(read),
            read.packing,
            waits[0],
            waits[1],
        );
    }

    /// Puts what was read for this one in its place. Not (then nothing is said yet): it makes no sense.
    fn takes(&self, read: &Read, kept: Option<Place>, got: Got, room: &mut Room) -> bool {
        // SAFETY: as in [`Self::do_it`]. (There are bytes, and there is a place: others are not read ahead ([`Disk::takes`]).)
        let out = unsafe { std::slice::from_raw_parts_mut(read.to as *mut u8, read.bytes as usize) };
        let stored = read.stored as usize;
        let n = match got {
            Got::Place => stored,
            Got::In(block, from) => {
                // SAFETY: so many bytes were read into it from there on.
                let part = |bytes| unsafe { block.part(from, bytes) };
                match (kept, read.packing, read.from, &self.store) {
                    (Some(place), Packing::Blocks(format), Source::File(file, at), Some(store)) => {
                        let began = Instant::now();
                        let n = store.take(&Key::new(file, at, read.stored, read.bytes, format), &file.name, &place, part(place.all()), out);
                        let Some(n) = n else { return false };
                        self.was_kept(read, place.all(), began.elapsed());
                        n
                    }
                    (_, Packing::None, ..) => {
                        out[..stored].copy_from_slice(part(stored));
                        stored
                    }
                    _ => match self.unpack(read, part(stored), out, &mut room.unpacker) {
                        Ok(n) => {
                            self.keeps(read, &out[..n]);
                            n
                        }
                        Err(_) => return false,
                    },
                }
            }
        };
        out[n..].fill(0);
        self.counts.stored.fetch_add(read.stored.into(), Relaxed);
        self.counts.bytes.fetch_add(n as u64, Relaxed);
        true
    }

    /// A texture was there as it was kept, in so many bytes and so long.
    fn was_kept(&self, read: &Read, bytes: usize, took: Duration) {
        let c = &self.counts;
        c.kept.fetch_add(1, Relaxed);
        c.from_there[0].fetch_add(bytes as u64, Relaxed);
        c.from_there[1].fetch_add(took.as_micros() as u64, Relaxed);
        c.in_place_of.fetch_add(read.stored.into(), Relaxed);
    }

    /// A texture was unpacked: it is kept so, if they are.
    fn keeps(&self, read: &Read, bytes: &[u8]) {
        if let (Packing::Blocks(format), Source::File(file, at), Some(store)) = (read.packing, read.from, &self.store) {
            store.keep(Key::new(file, at, read.stored, read.bytes, format), &file.name, bytes);
        }
    }

    /// Whether the bytes are in their place. If not, there are noughts.
    fn do_it(&self, read: &Read, room: &mut Room) -> bool {
        if read.bytes == 0 {
            return true;
        }
        if read.to == 0 {
            said(read, "there is no place for it");
            return false;
        }
        // SAFETY: the place is the engine's for this read, or the renderer's, which has as many bytes; nobody else touches it until it has landed.
        let out = unsafe { std::slice::from_raw_parts_mut(read.to as *mut u8, read.bytes as usize) };
        let mut why = String::new();
        // (Damaged bytes are read once more.)
        for _ in 0..2 {
            let done = self.unpacked(read, out, room);
            room.tidy();
            match done {
                Ok(n) => {
                    out[n..].fill(0);
                    self.counts.stored.fetch_add(u64::from(read.stored), Relaxed);
                    self.counts.bytes.fetch_add(n as u64, Relaxed);
                    return true;
                }
                Err(Wrong::Damaged(wrong)) => why = wrong,
                Err(Wrong::Gone(wrong)) => {
                    why = wrong;
                    break;
                }
            }
        }
        said(read, &why);
        out.fill(0);
        false
    }

    /// Fills `out` from its beginning on, and says how far.
    fn unpacked(&self, read: &Read, out: &mut [u8], room: &mut Room) -> Result<usize, Wrong> {
        let stored = read.stored as usize;
        if read.packing == Packing::None {
            let out = out.get_mut(..stored).ok_or("it is longer than its place")?;
            self.have(read, out)?;
            return Ok(stored);
        }
        let Room { packed, other, unpacker } = room;
        if let (Packing::Blocks(format), Source::File(file, at), Some(store)) = (read.packing, read.from, &self.store) {
            let key = Key::new(file, at, read.stored, read.bytes, format);
            let began = Instant::now();
            let n = store.get(&key, &file.name, out, other);
            self.has_read(began);
            if let Some(n) = n {
                self.was_kept(read, n, began.elapsed());
                return Ok(n);
            }
        }
        let packed = match read.from {
            // SAFETY: the engine's memory, which has as many bytes until the read has landed.
            Source::Memory(at) => unsafe { std::slice::from_raw_parts(at as *const u8, stored) },
            Source::File(..) => {
                let packed = part(packed, stored);
                self.have(read, packed)?;
                &*packed
            }
        };
        let n = self.unpack(read, packed, out, unpacker)?;
        self.keeps(read, &out[..n]);
        Ok(n)
    }

    /// Unpacks these bytes of a read, and says how many that are then.
    fn unpack(&self, read: &Read, packed: &[u8], out: &mut [u8], unpacker: &mut Option<darner_deflate::Decompressor>) -> Result<usize, Wrong> {
        let began = Instant::now();
        let n = match read.packing {
            Packing::Blocks(format) => {
                let tables = self.tables.as_ref().ok_or("there are no tables for it")?;
                bcpack::decode(format, packed, out, tables).map(|()| out.len()).map_err(|e| format!("a packed texture: {e:?}"))
            }
            _ => {
                if unpacker.is_none() {
                    *unpacker = darner_deflate::Decompressor::new();
                }
                unpacker.as_mut().ok_or("no memory to unpack it")?.zlib(packed, out).map_err(|e| format!("a packed stream: {e:?}"))
            }
        }?;
        let took = began.elapsed().as_micros() as u64;
        self.counts.unpacking.fetch_add(took, Relaxed);
        if matches!(read.packing, Packing::Blocks(_)) {
            self.counts.textures[0].fetch_add(packed.len() as u64, Relaxed);
            self.counts.textures[1].fetch_add(took, Relaxed);
        }
        Ok(n)
    }

    /// Windows was at a read for this thread since then.
    fn has_read(&self, began: Instant) {
        let time = began.elapsed();
        self.counts.reading.fetch_add(time.as_micros() as u64, Relaxed);
        shield::has_read(time);
    }

    /// The bytes as they are stored.
    fn have(&self, read: &Read, out: &mut [u8]) -> Result<(), Wrong> {
        match read.from {
            Source::File(file, at) => {
                let began = Instant::now();
                file.read(at, out).map_err(|e| Wrong::Gone(e.to_string()))?;
                self.has_read(began);
            }
            // SAFETY: the engine's memory, which has as many bytes until the read has landed.
            Source::Memory(at) => out.copy_from_slice(unsafe { std::slice::from_raw_parts(at as *const u8, out.len()) }),
        }
        Ok(())
    }
}

/// Where its bytes are, for the log.
fn from(read: &Read) -> String {
    match read.from {
        Source::File(file, at) => format!("{} at {at:#x}", file.name),
        Source::Memory(at) => format!("memory at {at:#x}"),
    }
}

/// A read went wrong.
fn said(read: &Read, why: &str) {
    static SAID: AtomicU64 = AtomicU64::new(0);
    if SAID.fetch_add(1, Relaxed) < 32 {
        tracing::error!("files: {} bytes of {} ({:?}, {} unpacked) cannot be read: {why}", read.stored, from(read), read.packing, read.bytes);
    }
}

/// Said, but not without end.
fn once(what: std::fmt::Arguments) {
    static SAID: AtomicU64 = AtomicU64::new(0);
    if SAID.fetch_add(1, Relaxed) < 32 {
        tracing::warn!("files: {what}");
    }
}

fn reads() -> &'static Reads {
    READS.get().expect("the threads are there before the game")
}

/// Begins with these, when their turn comes.
pub(super) fn start(lane: usize, all: Vec<Underway>) {
    reads().start(lane, all);
}

/// Does these, comes back when all of them are done, and says whether all of them worked.
pub(super) fn now(all: Vec<Read>) -> bool {
    thread_local! {
        static ROOM: std::cell::RefCell<Room> = std::cell::RefCell::default();
    }
    /// So many whoever asks does alone: the threads would not have woken up sooner.
    const ALONE: usize = 2;
    let left = Arc::new(Left::default());
    left.add(all.len());
    let mut all: Vec<Underway> = all.into_iter().map(|read| Underway::new(read, left.clone())).collect();
    let mine = if all.len() <= ALONE { all.split_off(0) } else { Vec::new() };
    let reads = reads();
    let finish = |read| ROOM.with_borrow_mut(|room| reads.finish(read, room));
    mine.into_iter().for_each(finish);
    if !all.is_empty() {
        // (Not behind what is read ahead for streams; and he helps with his own until all of them are begun.)
        reads.start(WAITED, all);
        // (What is ready to be unpacked first: the disk takes the others meanwhile.)
        let one = |lanes: &Mutex<Lanes>| lock(lanes).mine(&left);
        while let Some(read) = one(&reads.ready).or_else(|| one(&reads.lanes)) {
            finish(read);
        }
    }
    left.wait();
    left.failed.load(SeqCst) == 0
}

/// Whether something is being read into these bytes.
pub(super) fn into(at: usize, bytes: usize) -> bool {
    READS.get().is_some_and(|reads| lock(&reads.places).any_in(at, bytes))
}

/// How it goes, for the log.
pub(super) fn line() -> String {
    READS.get().map_or_else(|| "files: none yet".into(), Reads::line)
}

impl Reads {
    fn line(&self) -> String {
        let take = |count: &AtomicU64| count.swap(0, Relaxed);
        let (counts, mb) = (&self.counts, |bytes: u64| bytes as f64 / (1 << 20) as f64);
        let (waiting, risen) = {
            let (mut lanes, ready) = (lock(&self.lanes), lock(&self.ready));
            (lanes.count() + ready.count(), std::mem::take(&mut lanes.risen))
        };
        let [above, refused] = shield::counts();
        let ms = |all: &[AtomicU64; 4]| all.each_ref().map(|n| (take(n) / 1000).to_string()).join("/");
        let disk = self.disk.as_ref().map_or_else(|| "one for each thread at a time".into(), Disk::line);
        format!(
            "files: {} reads, {:.1} MiB to {:.1} MiB, {} textures as they were kept; {} ms reading, {} ms unpacking, {} ms the longest wait for its turn and {} ms until it was there (urgent/soon/some time/stood still for), {} took over {} ms, {risen} moved up, {waiting} waiting, {above} done above other threads ({refused} not for want of time), {} tried again, {} failed; {disk}; {}",
            take(&counts.reads),
            mb(take(&counts.stored)),
            mb(take(&counts.bytes)),
            counts.kept.load(Relaxed),
            take(&counts.reading) / 1000,
            take(&counts.unpacking) / 1000,
            ms(&counts.waited),
            ms(&counts.longest),
            take(&counts.late),
            LATE.as_millis(),
            super::files::AGAIN.load(Relaxed),
            take(&counts.failed),
            self.store.map_or_else(|| "nothing is kept".into(), |store| format!("{}{}", store.line(), self.worth())),
        )
    }

    /// Whether what is kept unpacked is worth it: what the last ones from there took, and what they would have taken packed.
    fn worth(&self) -> String {
        let take = |count: &AtomicU64| count.swap(0, Relaxed);
        let c = &self.counts;
        let (kept, [bytes, time], packed) = (take(&c.kept), c.from_there.each_ref().map(take), take(&c.in_place_of));
        // (Of all so far: a few textures say little.)
        let [unpacked, took] = c.textures.each_ref().map(|n| n.load(Relaxed));
        if kept == 0 || unpacked == 0 {
            return String::new();
        }
        let mb = |bytes: u64| bytes as f64 / (1 << 20) as f64;
        format!(
            ", {kept} read from there with {:.1} MiB and {:.1} ms of a thread, in place of {:.1} MiB and about {:.1} ms",
            mb(bytes),
            time as f64 / 1e3,
            mb(packed),
            took as f64 / 1e3 * packed as f64 / unpacked as f64
        )
    }

    /// Starts the threads.
    fn begins_to_work(&'static self, threads: usize) -> Result<(), String> {
        let thread = |name: String, f: Box<dyn FnOnce() + Send>| std::thread::Builder::new().name(name).spawn(f).map(drop);
        for i in 0..threads.max(1) {
            thread(format!("pc-reads-{i}"), Box::new(move || self.work(i))).map_err(|e| format!("a thread that reads files: {e}"))?;
        }
        if let Some(disk) = &self.disk {
            let works = move || {
                shield::above_others();
                self.at_the_disk(disk);
            };
            thread("pc-disk".into(), Box::new(works)).map_err(|e| format!("the thread that reads files: {e}"))?;
        }
        if let Some(store) = self.store {
            thread("pc-kept".into(), Box::new(move || store.work(&|| self.is_calm()))).map_err(|e| format!("the thread that keeps textures: {e}"))?;
        }
        Ok(())
    }
}

/// Starts the threads.
pub(super) fn install(threads: usize, store: Option<Store>) -> Result<(), String> {
    install_with(threads, store, How::wanted())
}

fn install_with(threads: usize, store: Option<Store>, how: Option<How>) -> Result<(), String> {
    match &how {
        Some(how) => tracing::info!("files: up to {} reads at the disk at once{}{} (POLKA_READS)", how.most, if how.joined { ", neighbours as one" } else { "" }, if how.past { ", past Windows' cache" } else { "" }),
        None => tracing::info!("files: each of {threads} threads reads for itself (POLKA_READS=0)"),
    }
    if READS.set(Reads::new(store.map(|store| &*Box::leak(Box::new(store))), how)).is_err() {
        return Err("the threads that read are there already".into());
    }
    reads().begins_to_work(threads)
}

#[cfg(test)]
#[path = "reads_tests.rs"]
mod tests;
#[cfg(test)]
#[path = "reads_cost.rs"]
mod cost;
