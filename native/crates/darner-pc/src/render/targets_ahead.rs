//! Textures the engine draws into, made before it wants them (`docs/PC_RENDER.md`, "Textures").
//!
//! A recording thread makes such a texture when something is first done with it, and the card's memory for it is cleared on the way: 1.7 GB of them in the
//! first frame of the world, and some more in the middle of play when an effect is seen for the first time. A run of the same settings wants the same
//! ones. So the last run's are written down ([`Ahead::write`]), a thread of ours makes them while the game starts, and who wants one takes a finished
//! one of the same description ([`Ahead::take`]). None of them was ever used, so they are what one made on the spot would be, noughts and all.
//!
//! What nobody takes goes when the world has been there for a while, but for a little if the rest was wanted (that is for the effects); and all of it at
//! once when the card's memory is short. `POLKA_PICTURES_AHEAD=0`: each is made when it is wanted, as before.
//!
//! What is written down is the most there was at once of each description, not what there is when it is written: what a menu or an effect has for a while
//! is made in the middle of play too. And what goes in play is made once more when nothing else is to do, one a second, for it comes back with its menu.
use std::collections::HashMap;
use std::hash::Hasher;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard};
use std::time::{Duration, Instant};

use windows::Win32::System::Threading::{GetCurrentThread, SetThreadPriority, THREAD_PRIORITY_BELOW_NORMAL};

use super::card;
use super::fast::Sum;
use super::frames;
use super::textures::{Shape, Tex, Textures};

const FILE: &str = "pictures.bin";
/// In front of the file. Behind it a sum of what follows (u64), and nine words for each texture.
const TAG: &[u8; 8] = b"PLKPICT1";
const WORDS: usize = 9;
/// More than this is no list of ours.
const MOST: usize = 4096;
/// So much of the card's memory stays free of what is made ahead.
const FREE: u64 = 3 << 30;
/// How long the world has been there when what is left is looked at, and when the list is first written; and how often it is written again, if it changed.
const SETTLED: Duration = Duration::from_secs(20);
const WRITTEN: Duration = Duration::from_secs(60);
/// So much may be left over for later if three quarters of all were wanted.
const SPARE: u64 = 512 << 20;
const TURN: Duration = Duration::from_secs(1);
/// What went in play is made once more only while so much of the card's memory is free behind it: with less it would soon be short, and all of this go.
const FREE_IN_PLAY: u64 = 1280 << 20;
/// So many that went are remembered.
const GONE: usize = 64;

#[derive(Default)]
struct Books {
    /// Those still to be made, the last one first.
    waiting: Vec<Shape>,
    ready: Vec<Tex>,
}

/// Those of one description that there are or were.
#[derive(Default)]
struct Seen {
    now: usize,
    /// One for each there ever was at once: its number, by which they are in the order they were wanted in.
    most: Vec<u32>,
    bytes: u64,
}

/// See the module.
#[derive(Default)]
pub(crate) struct Ahead {
    books: Mutex<Books>,
    seen: Mutex<HashMap<Shape, Seen>>,
    /// Went in play and may come back.
    went: Mutex<Vec<(Shape, u64)>>,
    /// The world was there for a while.
    settled: AtomicBool,
    again: AtomicU64,
    /// How many there are in the books: nobody takes the lock for nothing.
    there: AtomicU64,
    /// Bytes made, and taken; textures taken, and wanted before they were made.
    made: AtomicU64,
    taken: AtomicU64,
    took: AtomicU64,
    early: AtomicU64,
}

impl Ahead {
    fn books(&self) -> MutexGuard<'_, Books> {
        lock(&self.books)
    }

    /// The engine has another one.
    pub(super) fn born(&self, t: &Tex) {
        let mut seen = lock(&self.seen);
        let s = seen.entry(t.asked).or_default();
        (s.now, s.bytes) = (s.now + 1, t.bytes);
        if s.now > s.most.len() {
            s.most.push(t.id);
        }
    }

    /// And gives it up.
    pub(super) fn gone(&self, t: &Tex) {
        if let Some(s) = lock(&self.seen).get_mut(&t.asked) {
            s.now = s.now.saturating_sub(1);
        }
        if self.settled.load(Relaxed) {
            let mut went = lock(&self.went);
            if went.len() < GONE {
                went.push((t.asked, t.bytes));
            }
        }
    }

    /// The engine has made its pictures anew, in another size: from here on only what there is counts.
    pub(super) fn anew(&self) {
        lock(&self.seen).retain(|_, s| {
            s.most.truncate(s.now);
            s.now > 0
        });
        lock(&self.went).clear();
    }

    /// What the next run is told of, in the order it was wanted: all there is now, and of what is gone again the latest, with [`SPARE`] bytes.
    fn wanted(&self) -> Vec<Shape> {
        let seen = lock(&self.seen);
        let (mut all, mut late) = (Vec::new(), Vec::new());
        for (shape, s) in seen.iter() {
            all.extend(s.most.iter().take(s.now).map(|&id| (id, *shape)));
            late.extend(s.most.iter().skip(s.now).map(|&id| (id, *shape, s.bytes)));
        }
        late.sort_unstable_by_key(|l| std::cmp::Reverse(l.0));
        let mut bytes = 0;
        all.extend(late.into_iter().take_while(|l| (bytes += l.2, bytes <= SPARE).1).map(|l| (l.0, l.1)));
        all.sort_unstable_by_key(|a| a.0);
        all.into_iter().map(|a| a.1).collect()
    }

    /// Makes one of those that went in play once more, if there is `room` for it.
    fn make_again(&self, textures: &Textures, room: &dyn Fn(u64) -> bool) {
        let Some((shape, bytes)) = lock(&self.went).pop() else { return };
        {
            let b = self.books();
            let there: u64 = b.ready.iter().map(|t| t.bytes).sum();
            // (One of a kind: more never came back at once than there were, and those have their turn.)
            let has = b.ready.iter().filter(|t| t.asked == shape).count();
            let most = lock(&self.seen).get(&shape).map_or(0, |s| s.most.len().saturating_sub(s.now));
            if has >= most || there + bytes > SPARE {
                return;
            }
        }
        if !room(bytes) {
            return;
        }
        match textures.make(shape) {
            Ok(t) => {
                self.made.fetch_add(t.bytes, Relaxed);
                self.again.fetch_add(1, Relaxed);
                let mut b = self.books();
                b.ready.push(t);
                self.count(&b);
            }
            Err(why) => tracing::warn!(why, "PC renderer: a picture that went is not made once more ahead of time"),
        }
    }

    fn count(&self, b: &Books) {
        self.there.store((b.waiting.len() + b.ready.len()) as u64, Relaxed);
    }

    /// One of this description, if there is one. If it is only going to be made: whoever asks makes it, and nobody else does.
    pub(super) fn take(&self, shape: &Shape) -> Option<Tex> {
        if self.there.load(Relaxed) == 0 {
            return None;
        }
        let mut b = self.books();
        let tex = b.ready.iter().position(|t| t.asked == *shape).map(|i| b.ready.swap_remove(i));
        if let Some(t) = &tex {
            self.taken.fetch_add(t.bytes, Relaxed);
            self.took.fetch_add(1, Relaxed);
        } else if let Some(i) = b.waiting.iter().rposition(|s| s == shape) {
            b.waiting.remove(i);
            self.early.fetch_add(1, Relaxed);
        }
        self.count(&b);
        tex
    }

    /// Lets go of what is left, but for `spare` bytes. How many went, with how many bytes.
    fn end(&self, spare: u64) -> (usize, u64) {
        let gone = {
            let mut b = self.books();
            b.waiting.clear();
            let (mut kept, mut ready) = (0, std::mem::take(&mut b.ready));
            // (The small ones stay first: those are most of what comes late.)
            ready.sort_by_key(|t| t.bytes);
            let stays = ready.partition_point(|t| {
                kept += t.bytes;
                kept <= spare
            });
            let gone = ready.split_off(stays);
            b.ready = ready;
            self.count(&b);
            gone
        };
        // (Released outside the lock.)
        (gone.len(), gone.iter().map(|t| t.bytes).sum())
    }

    /// Makes what the last run wanted, one after the other.
    fn make(&self, textures: &Textures, list: Vec<Shape>, room: &dyn Fn() -> bool) {
        let (all, began) = (list.len(), Instant::now());
        {
            let mut b = self.books();
            b.waiting = list;
            b.waiting.reverse();
            self.count(&b);
        }
        let mut made = 0;
        loop {
            let Some(shape) = self.books().waiting.pop() else { break };
            if !room() {
                tracing::info!("PC renderer: the card has no room for more pictures ahead of time");
                _ = self.end(u64::MAX);
                break;
            }
            match textures.make(shape) {
                Ok(t) => {
                    self.made.fetch_add(t.bytes, Relaxed);
                    made += 1;
                    let mut b = self.books();
                    b.ready.push(t);
                    self.count(&b);
                }
                Err(why) => {
                    // (Whoever wants it will ask for it again, and say so too.)
                    tracing::warn!(why, "PC renderer: no more pictures are made ahead of time");
                    _ = self.end(u64::MAX);
                    break;
                }
            }
        }
        tracing::info!(
            "PC renderer: {made} of {all} pictures of the last run are made ahead with {} MiB, in {:.0} ms",
            self.made.load(Relaxed) >> 20,
            began.elapsed().as_secs_f64() * 1e3
        );
    }

    /// What a thread of its own does. `folder`: where the list is kept.
    pub(super) fn work(&self, textures: &Textures, folder: &Path) {
        if std::env::var("POLKA_PICTURES_AHEAD").is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no")) {
            tracing::info!("PC renderer: pictures are made when they are wanted (POLKA_PICTURES_AHEAD=0)");
            return;
        }
        // SAFETY: this thread's own. (If it stays as it is, it is only less polite.)
        let _ = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL) };
        let path = folder.join(FILE);
        let mut kept = match std::fs::read(&path) {
            Ok(bytes) => bytes,
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Vec::new(),
            Err(e) => {
                tracing::warn!("PC renderer: {}: {e}", path.display());
                Vec::new()
            }
        };
        match read(&kept) {
            Some(list) => self.make(textures, list, &|| card::memory_used().is_none_or(|[used, room]| used + FREE < room)),
            None if !kept.is_empty() => tracing::warn!("PC renderer: {} is no list of pictures: it is made anew", path.display()),
            None => {}
        }
        let (mut world, mut settled, mut written) = (None, false, None::<Instant>);
        loop {
            std::thread::sleep(TURN);
            if card::short() && self.there.load(Relaxed) != 0 {
                let (n, bytes) = self.end(0);
                tracing::info!("PC renderer: {n} pictures made ahead went, {} MiB: the card's memory is short", bytes >> 20);
            }
            if settled && !card::short() {
                self.make_again(textures, &|bytes| card::memory_used().is_some_and(|[used, room]| used + bytes + FREE_IN_PLAY < room));
            }
            if world.is_none() && frames::world_drawn() {
                world = Some(Instant::now());
            }
            if world.is_none_or(|w| w.elapsed() < SETTLED) {
                continue;
            }
            if !std::mem::replace(&mut settled, true) {
                let [made, taken] = [&self.made, &self.taken].map(|n| n.load(Relaxed));
                let (n, bytes) = self.end(if taken >= made / 4 * 3 { SPARE } else { 0 });
                tracing::info!("PC renderer: {}; {n} went, {} MiB", self.line(), bytes >> 20);
                self.settled.store(true, Relaxed);
            }
            if written.is_none_or(|w| w.elapsed() >= WRITTEN) {
                written = Some(Instant::now());
                let now = list(&self.wanted());
                if now != kept {
                    match write(&path, &now) {
                        Ok(()) => kept = now,
                        Err(e) => {
                            tracing::warn!("PC renderer: {}: {e}; the next run makes its pictures as this one did", path.display());
                            return;
                        }
                    }
                }
            }
        }
    }

    pub(super) fn line(&self) -> String {
        let n = |v: &AtomicU64| v.load(Relaxed);
        format!(
            "{} MiB of pictures made ahead ({} of them once more), {} taken with {} MiB, {} wanted before they were made, {} left",
            n(&self.made) >> 20,
            n(&self.again),
            n(&self.took),
            n(&self.taken) >> 20,
            n(&self.early),
            n(&self.there)
        )
    }
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

fn sum(words: &[u8]) -> u64 {
    let mut s = Sum::default();
    s.write(words);
    s.finish()
}

/// The file for these.
fn list(shapes: &[Shape]) -> Vec<u8> {
    let words = |s: &Shape| [s.dimension, s.width as u32, (s.width >> 32) as u32, s.height, s.depth, s.mips, s.format, s.samples, s.flags];
    let all: Vec<u8> = shapes.iter().take(MOST).flat_map(words).flat_map(u32::to_le_bytes).collect();
    [&TAG[..], &sum(&all).to_le_bytes(), &all].concat()
}

/// What stands in it. `None`: it is not whole, or something else.
fn read(file: &[u8]) -> Option<Vec<Shape>> {
    let (of, all) = file.strip_prefix(TAG)?.split_first_chunk::<8>()?;
    if u64::from_le_bytes(*of) != sum(all) || !all.len().is_multiple_of(4 * WORDS) || all.len() > MOST * 4 * WORDS {
        return None;
    }
    let shape = |w: [u32; WORDS]| Shape {
        dimension: w[0],
        width: u64::from(w[1]) | u64::from(w[2]) << 32,
        height: w[3],
        depth: w[4],
        mips: w[5],
        format: w[6],
        samples: w[7],
        flags: w[8],
    };
    let (words, _) = all.as_chunks::<4>();
    Some(words.as_chunks::<WORDS>().0.iter().map(|w| shape(w.map(u32::from_le_bytes))).collect())
}

/// Puts the new list in the place of the old one, or leaves that.
fn write(path: &Path, bytes: &[u8]) -> std::io::Result<()> {
    let beside: PathBuf = path.with_extension("new");
    std::fs::write(&beside, bytes)?;
    std::fs::rename(&beside, path)
}

#[cfg(test)]
mod tests {
    use super::super::textures::{DEPTH, TARGET, UNORDERED};
    use super::*;
    use crate::render::testgpu::Gpu;

    fn shape(width: u64, format: u32, flags: u32) -> Shape {
        Shape { dimension: 3, width, height: 64, depth: 1, mips: 1, format, samples: 1, flags }
    }

    #[test]
    fn a_list_reads_as_it_was_written_or_not_at_all() {
        let all = [shape(64, 10, TARGET), shape(1 << 33, 20, DEPTH), shape(64, 10, TARGET)];
        let file = list(&all);
        assert_eq!(read(&file).as_deref(), Some(&all[..]));
        assert_eq!(read(&list(&[])).as_deref(), Some(&[][..]));
        assert!(read(&[]).is_none() && read(&file[..file.len() - 1]).is_none() && read(&file[1..]).is_none());
        let mut other = file.clone();
        *other.last_mut().unwrap() ^= 1;
        assert!(read(&other).is_none());
    }

    #[test]
    fn what_was_made_ahead_is_taken_once_and_the_rest_goes() {
        let Some(gpu) = Gpu::get() else { return };
        let textures = Textures::new(&gpu.device).expect("textures");
        let (a, b, c) = (shape(64, 10, TARGET), shape(128, 19, DEPTH | UNORDERED), shape(2048, 10, TARGET | UNORDERED));
        let words = |s: &Shape| [s.dimension, 0, 0, 0, s.width as u32, 0, s.height, s.depth | s.mips << 16, s.format, s.samples, 0, 0, s.flags, 0];
        textures.ahead.make(&textures, vec![a, a, b, c, c], &|| true);
        assert_eq!(textures.ahead.there.load(Relaxed), 5);
        // Two of one kind for two objects, and a third is made.
        let of = |object: usize, s: &Shape| textures.of(object, &words(s)).expect("a texture");
        let ids = [of(0x1000, &a), of(0x2000, &a), of(0x3000, &a), of(0x4000, &b)].map(|t| t.id);
        assert_eq!((ids[0].min(ids[1]), ids[0].max(ids[1]), ids[2], ids[3]), (1, 2, 6, 3));
        // The same texture stays with its object, and those that are there are what the next run is told of.
        assert_eq!(of(0x1000, &a).id, ids[0]);
        let mut there = textures.shapes();
        there.sort_by_key(|s| s.width);
        assert_eq!(there, [a, a, a, b]);
        // Only one that is as large as what may stay does.
        let each = textures.ahead.books().ready[0].bytes;
        assert_eq!(textures.ahead.end(each + 1), (1, each));
        assert_eq!(textures.ahead.end(0), (1, each));
        assert!(textures.ahead.there.load(Relaxed) == 0 && textures.ahead.take(&c).is_none());
        // Whoever comes before it is made makes it, and nobody else.
        textures.ahead.make(&textures, vec![a, c], &|| {
            if textures.ahead.books().waiting.len() == 1 {
                assert!(textures.ahead.take(&c).is_none());
            }
            true
        });
        assert_eq!((textures.ahead.there.load(Relaxed), textures.ahead.early.load(Relaxed)), (1, 1));
        // No room: none are waited for.
        textures.ahead.make(&textures, vec![a, c], &|| false);
        assert!(textures.ahead.books().waiting.is_empty());
        assert_eq!(gpu.complaints(), Vec::<String>::new());
    }

    #[test]
    fn what_was_there_for_a_while_is_told_too_and_made_once_more() {
        let Some(gpu) = Gpu::get() else { return };
        let textures = Textures::new(&gpu.device).expect("textures");
        let (a, b, c) = (shape(64, 10, TARGET), shape(128, 19, DEPTH | UNORDERED), shape(256, 28, TARGET));
        let words = |s: &Shape| [s.dimension, 0, 0, 0, s.width as u32, 0, s.height, s.depth | s.mips << 16, s.format, s.samples, 0, 0, s.flags, 0];
        let of = |object: usize, s: &Shape| textures.of(object, &words(s)).expect("a texture").id;
        let ahead = &textures.ahead;
        (of(0x1000, &a), of(0x2000, &b), of(0x3000, &a));
        // A menu's come and go, twice; before the world is there for a while nothing is made for it.
        for _ in 0..2 {
            (of(0x4000, &c), of(0x5000, &c));
            (textures.let_go(0x4000, 0), textures.let_go(0x5000, 0));
        }
        textures.let_go(0x3000, 0);
        assert_eq!(ahead.wanted(), [a, b, a, c, c]);
        assert_eq!(textures.shapes(), [a, b]);
        ahead.make_again(&textures, &|_| true);
        assert_eq!(ahead.there.load(Relaxed), 0);
        ahead.settled.store(true, Relaxed);
        (of(0x4000, &c), of(0x5000, &c));
        (textures.let_go(0x4000, 0), textures.let_go(0x5000, 0));
        ahead.make_again(&textures, &|_| false);
        assert_eq!(ahead.there.load(Relaxed), 0, "there was no room");
        (0..4).for_each(|_| ahead.make_again(&textures, &|_| true));
        assert_eq!((ahead.there.load(Relaxed), ahead.again.load(Relaxed)), (1, 1));
        let before = ahead.took.load(Relaxed);
        of(0x4000, &c);
        assert_eq!((ahead.there.load(Relaxed), ahead.took.load(Relaxed)), (0, before + 1));
        // In another size all is another matter.
        ahead.anew();
        assert_eq!(ahead.wanted(), [a, b, c]);
        assert_eq!(gpu.complaints(), Vec::<String>::new());
    }

    /// Times for people: what the pictures of a run cost to make, with the card's memory empty and nearly full. `POLKA_TEST_PICTURES`: the list.
    #[test]
    #[ignore = "a measurement: it fills the card's memory for some seconds"]
    fn what_making_a_picture_costs() {
        use windows::Win32::Graphics::Direct3D12::{D3D12_HEAP_DESC, D3D12_HEAP_PROPERTIES, D3D12_HEAP_TYPE_DEFAULT, ID3D12Heap};
        let Some(gpu) = Gpu::get() else { return };
        let path = std::env::var("POLKA_TEST_PICTURES").unwrap_or_else(|_| r"C:\Games\Polka-Native\home\cache\pipelines\pc\pictures.bin".into());
        let all = read(&std::fs::read(path).unwrap()).unwrap();
        let memory = || {
            use windows::Win32::Graphics::Dxgi::*;
            // SAFETY: plain questions about the card of the device.
            unsafe {
                let factory: IDXGIFactory4 = CreateDXGIFactory1().unwrap();
                let adapter: IDXGIAdapter3 = factory.EnumAdapterByLuid(gpu.device.GetAdapterLuid()).unwrap();
                let mut said = DXGI_QUERY_VIDEO_MEMORY_INFO::default();
                adapter.QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &mut said).unwrap();
                [said.CurrentUsage, said.Budget]
            }
        };
        let mut heaps: Vec<ID3D12Heap> = Vec::new();
        for free in [None, Some(4u64 << 30), Some(3400 << 20)] {
            while free.is_some_and(|free| memory()[0] + free < memory()[1]) {
                let mut heap = None;
                let desc = D3D12_HEAP_DESC { SizeInBytes: 128 << 20, Properties: D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() }, ..Default::default() };
                // SAFETY: a plain creation.
                unsafe { gpu.device.CreateHeap(&desc, &mut heap) }.unwrap();
                heaps.extend(heap);
            }
            let textures = Textures::new(&gpu.device).unwrap();
            let [used, room] = memory().map(|n| n >> 20);
            let mut took = Vec::new();
            let held: Vec<_> = all
                .iter()
                .map(|shape| {
                    let began = Instant::now();
                    let t = textures.make(*shape).unwrap();
                    took.push((began.elapsed().as_secs_f64() * 1e3, t.bytes >> 20, *shape));
                    t
                })
                .collect();
            let after = memory()[0] >> 20;
            took.sort_by(|a, b| b.0.total_cmp(&a.0));
            println!(
                "{used} of {room} MiB before, {after} behind: {} pictures in {:.0} ms, the middle {:.2} ms, the longest {:?}",
                all.len(),
                took.iter().map(|t| t.0).sum::<f64>(),
                took[took.len() / 2].0,
                took.iter().take(4).map(|t| format!("{:.1} ms for {} MiB, {}x{}x{} of {}", t.0, t.1, t.2.width, t.2.height, t.2.depth, t.2.format)).collect::<Vec<_>>()
            );
            drop(held);
        }
    }
}
