//! Times for people: how fast the game's files are read, one read for each thread against many at once (a measurement, not a test of anything).
//!
//! The reads are real ones: textures at the places and with the sizes a run of the game kept in its store, and packed pieces found in the largest pack.
//! Windows' cache is emptied of these files once, by opening them past it, and each way of reading has reads of its own, so the first round is cold. The
//! second has the same reads again.
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use super::*;

struct Dice(u64);
impl Dice {
    fn below(&mut self, n: usize) -> usize {
        self.0 = self.0.wrapping_mul(0x5851_F42D_4C95_7F2D).wrapping_add(0x1405_7B7E_F767_814F);
        ((self.0 >> 33) as usize) % n.max(1)
    }
}

/// A read of the game's: its file (a place in the list of them), where, how many bytes it has there and unpacked.
#[derive(Clone, Copy)]
struct One {
    file: usize,
    at: u64,
    stored: u32,
    bytes: u32,
    packing: Packing,
}

fn folder(name: &str, usual: &str) -> PathBuf {
    std::env::var_os(name).map_or_else(|| usual.into(), Into::into)
}

fn game() -> PathBuf {
    folder("POLKA_TEST_GAME", r"C:\Games\GTA6_Xbox_v1.0.2.1")
}

fn kept() -> PathBuf {
    folder("POLKA_TEST_STORE", r"C:\Games\Polka-Native\home\cache\dstorage")
}

fn open(path: &Path, name: &str) -> &'static File {
    let there: Vec<u16> = path.as_os_str().encode_wide().chain([0]).collect();
    Box::leak(Box::new(File::open(&there, name).unwrap()))
}

/// Windows lets go of what it has in its cache of a file when somebody opens that past it and nobody has it open otherwise.
fn cold(path: &Path) {
    use std::os::windows::fs::OpenOptionsExt;
    std::fs::OpenOptions::new().read(true).custom_flags(windows_sys::Win32::Storage::FileSystem::FILE_FLAG_NO_BUFFERING).open(path).unwrap();
}

/// The textures of the store, with the names of their files.
fn textures() -> (Vec<String>, Vec<One>) {
    let (index, data) = (std::fs::read(kept().join("index.bin")).unwrap(), std::fs::File::open(kept().join("data.bin")).unwrap());
    let word = |e: &[u8], at: usize| u32::from_le_bytes(e[at..at + 4].try_into().unwrap());
    let long = |e: &[u8], at: usize| u64::from(word(e, at)) | u64::from(word(e, at + 4)) << 32;
    let mut names: Vec<(u64, String)> = Vec::new();
    let mut all = Vec::new();
    for e in index[48..].chunks_exact(72) {
        let sum = long(e, 0);
        let file = names.iter().position(|n| n.0 == sum).unwrap_or_else(|| {
            let mut name = vec![0; word(e, 56) as usize];
            std::os::windows::fs::FileExt::seek_read(&data, &mut name, long(e, 48) + 56).unwrap();
            names.push((sum, String::from_utf8(name).unwrap()));
            names.len() - 1
        });
        all.push(One { file, at: long(e, 24), stored: word(e, 32), bytes: word(e, 40), packing: Packing::Blocks((word(e, 44) >> 1) as u8) });
    }
    (names.into_iter().map(|n| n.1).collect(), all)
}

fn path_of(name: &str) -> PathBuf {
    game().join(name.trim_start_matches("g:\\").trim_start_matches(".\\"))
}

/// Packed pieces in the largest pack, found in parts of it that lie all over. (Read past Windows' cache: that has none of them behind this.)
fn pieces(file: usize, path: &Path, parts: usize) -> Vec<One> {
    const PART: usize = 4 << 20;
    let how = How { most: 4, joined: false, past: true };
    let disk = Disk::new(how).unwrap();
    let bytes = std::fs::metadata(path).unwrap().len();
    let mut unpacker = darner_deflate::Decompressor::new().unwrap();
    let mut out = vec![0; 1 << 20];
    let mut dice = Dice(9);
    let mut all = Vec::new();
    use std::os::windows::fs::{FileExt, OpenOptionsExt};
    let from = std::fs::OpenOptions::new().read(true).custom_flags(windows_sys::Win32::Storage::FileSystem::FILE_FLAG_NO_BUFFERING).open(path).unwrap();
    let block = disk.block(PART);
    for i in 0..parts {
        let step = bytes / parts as u64;
        let at = (i as u64 * step + dice.below((step - PART as u64) as usize) as u64) & !0xFFFF;
        // SAFETY: a block of as many bytes that nobody else has.
        let there = unsafe { std::slice::from_raw_parts_mut(block.at(), PART) };
        assert_eq!(from.seek_read(there, at).unwrap(), PART);
        let starts: Vec<(usize, usize)> = (0..PART - 16)
            .step_by(16)
            .filter(|&k| there[k] == 0x78 && matches!(there[k + 1], 0x01 | 0x5E | 0x9C | 0xDA))
            .filter_map(|k| unpacker.zlib(&there[k..], &mut out).ok().filter(|&n| n > 256).map(|n| (k, n)))
            .collect();
        for two in starts.windows(2) {
            let ((k, n), (next, _)) = (two[0], two[1]);
            if next - k <= n + 1024 {
                all.push(One { file, at: at + k as u64, stored: (next - k) as u32, bytes: n as u32, packing: Packing::Stream });
            }
        }
    }
    all
}

/// Runs of neighbours as the engine asks for them, one to eight, in an order of chance.
fn runs(mut all: Vec<One>, dice: &mut Dice) -> Vec<Vec<One>> {
    all.sort_by_key(|o| (o.file, o.at));
    all.dedup_by_key(|o| (o.file, o.at));
    let mut runs: Vec<Vec<One>> = Vec::new();
    let mut most = 1;
    for o in all {
        match runs.last_mut() {
            Some(run) if run.len() < most && run.last().is_some_and(|l| l.file == o.file && l.at + u64::from(l.stored) + 4096 >= o.at) => run.push(o),
            _ => {
                most = 1 + dice.below(8);
                runs.push(vec![o]);
            }
        }
    }
    for i in (1..runs.len()).rev() {
        runs.swap(i, dice.below(i + 1));
    }
    runs
}

/// What a round has shown: reads and MiB (as they are stored) in a second, and for each lane the middle, the 99th of 100 and the longest, in ms.
struct Seen {
    reads: f64,
    mb: f64,
    lanes: [[f64; 3]; 3],
    line: String,
}

impl std::fmt::Display for Seen {
    fn fmt(&self, f: &mut std::fmt::Formatter) -> std::fmt::Result {
        write!(f, "{:7.0} reads/s {:6.0} MiB/s", self.reads, self.mb)?;
        for (name, [half, most, longest]) in ["urgent", "soon", "some time"].iter().zip(self.lanes) {
            write!(f, "; {name} {half:.1}/{most:.1}/{longest:.1}")?;
        }
        Ok(())
    }
}

/// Reads all of these: at once, or (`paced`) urgent ones all the time and a load of others every half second.
fn round(files: &[(PathBuf, String)], runs: &[Vec<One>], how: Option<How>, store: Option<&'static Store>, paced: bool) -> Seen {
    let reads: &'static Reads = Box::leak(Box::new(Reads::new(store, how)));
    reads.begins_to_work(crate::system::reading_threads()).unwrap();
    let files: Vec<&'static File> = files.iter().map(|(path, name)| open(path, name)).collect();
    let all: usize = runs.iter().flatten().map(|o| o.bytes as usize).sum();
    let stored: u64 = runs.iter().flatten().map(|o| u64::from(o.stored)).sum();
    let count: usize = runs.iter().map(Vec::len).sum();
    let mut out = vec![1u8; all];
    let mut dice = Dice(77);
    let left = Arc::new(Left::default());
    let mut at = 0;
    let mut ready: Vec<(usize, Vec<Underway>)> = Vec::new();
    for run in runs {
        let lane = [URGENT, URGENT, URGENT, URGENT, URGENT, SOON, SOON, SOON, SOMETIME, SOMETIME][dice.below(10)];
        let these = run.iter().map(|o| {
            let to = out[at..].as_mut_ptr() as usize;
            at += o.bytes as usize;
            Underway::new(Read { from: Source::File(files[o.file], o.at), stored: o.stored, packing: o.packing, to, bytes: o.bytes }, left.clone())
        });
        let these: Vec<_> = these.collect();
        left.add(these.len());
        ready.push((lane, these));
    }
    let began = Instant::now();
    if paced {
        let (urgent, others): (Vec<_>, Vec<_>) = ready.into_iter().partition(|r| r.0 == URGENT);
        const LOADS: usize = 6;
        let steps = LOADS * 50;
        let (each, load) = (urgent.len().div_ceil(steps), others.len().div_ceil(LOADS));
        let (mut urgent, mut others) = (urgent.into_iter(), others.into_iter());
        for step in 0..steps {
            urgent.by_ref().take(each).for_each(|(lane, these)| reads.start(lane, these));
            if step % 50 == 0 {
                others.by_ref().take(load).for_each(|(lane, these)| reads.start(lane, these));
            }
            std::thread::sleep((began + Duration::from_millis(10) * (step as u32 + 1)).saturating_duration_since(Instant::now()));
        }
    } else {
        ready.into_iter().for_each(|(lane, these)| reads.start(lane, these));
    }
    left.wait();
    let took = began.elapsed().as_secs_f64();
    assert_eq!(left.failed.load(SeqCst), 0);
    assert!(out.iter().step_by(4099).any(|&b| b != 1));
    // (The last ones say how long they took a moment later.)
    std::thread::sleep(Duration::from_millis(20));
    let waits = lock(&reads.took).clone();
    let lanes = std::array::from_fn(|lane| {
        let mut all: Vec<u32> = waits.iter().filter(|w| w.0 == lane).map(|w| w.1).collect();
        all.sort_unstable();
        let at = |part: f64| all.get((((all.len() as f64) * part) as usize).min(all.len().saturating_sub(1))).map_or(0.0, |&us| f64::from(us) / 1e3);
        [at(0.5), at(0.99), at(1.0)]
    });
    Seen { reads: count as f64 / took, mb: stored as f64 / took / f64::from(1 << 20), lanes, line: reads.line() }
}

#[test]
#[ignore = "a measurement: it reads some GB of the game's files"]
fn many_reads_at_once_against_one_for_each_thread() {
    let (names, mut all) = textures();
    let mut files: Vec<(PathBuf, String)> = names.into_iter().map(|name| (path_of(&name), name)).collect();
    files.push((game().join("levels.rpf"), "g:\\levels.rpf".into()));
    files.iter().for_each(|f| cold(&f.0));
    let large = files.len() - 1;
    let found = pieces(large, &files[large].0, 300);
    println!("{} textures, {} pieces of {} KiB in the middle", all.len(), found.len(), {
        let mut sizes: Vec<_> = found.iter().map(|o| o.stored >> 10).collect();
        sizes.sort_unstable();
        sizes.get(sizes.len() / 2).copied().unwrap_or(0)
    });
    all.extend(found);
    let of = |most, joined, past| Some(How { most, joined, past });
    let ways = [
        ("one for each thread", None),
        ("8 at once", of(8, true, false)),
        ("16 at once", of(16, true, false)),
        ("32 at once", of(32, true, false)),
        ("64 at once", of(64, true, false)),
        ("32, none joined", of(32, false, false)),
        ("32, past the cache", of(32, true, true)),
        ("16, past the cache", of(16, true, true)),
    ];
    let paced = std::env::var("POLKA_TEST_PACED").is_ok();
    let runs = runs(all, &mut Dice(3));
    println!("{} reads in {} runs; {}", runs.iter().map(Vec::len).sum::<usize>(), runs.len(), if paced { "as in play" } else { "all at once" });
    // (Twice, each time with other reads: what differs from the one to the other is chance.)
    let sets: Vec<Vec<Vec<One>>> = (0..ways.len() * 2).map(|i| runs.iter().skip(i).step_by(ways.len() * 2).cloned().collect()).collect();
    for warm in [false, true] {
        for (i, set) in sets.iter().enumerate() {
            let (name, how) = ways[i % ways.len()];
            let seen = round(&files, set, how, None, paced);
            println!("{} {name:20} {seen}", if warm { "warm" } else { "cold" });
            if i < ways.len() {
                println!("        {}", seen.line);
            }
        }
    }
}

#[test]
#[ignore = "a measurement: it copies the store and reads some GB of the game's files"]
fn textures_kept_unpacked_against_the_game_s_own() {
    let (names, all) = textures();
    let files: Vec<(PathBuf, String)> = names.into_iter().map(|name| (path_of(&name), name)).collect();
    files.iter().for_each(|f| cold(&f.0));
    let copy = crate::system::files::tests::Folder::new("store-cost");
    for name in ["data.bin", "index.bin"] {
        std::fs::copy(kept().join(name), copy.0.join(name)).unwrap();
    }
    let runs = runs(all, &mut Dice(3));
    let sets: Vec<Vec<Vec<One>>> = (0..8).map(|i| runs.iter().skip(i).step_by(8).cloned().collect()).collect();
    cold(&copy.0.join("data.bin"));
    let store: &'static Store = Box::leak(Box::new(Store::open(&copy.0, 20 << 30).unwrap()));
    for how in [Some(How::USUAL), None] {
        // (Those of the second way have been read by nobody either.)
        let sets = if how.is_some() { &sets[..4] } else { &sets[4..] };
        for warm in [false, true] {
            for (i, set) in sets.iter().enumerate() {
                let store = (i % 2 == 1).then_some(store);
                let what = if store.is_some() { "as they were kept" } else { "unpacked" };
                let seen = round(&files, set, how, store, false);
                println!("{} {} {what:18} {seen}\n        {}", if warm { "warm" } else { "cold" }, if how.is_some() { "many at once" } else { "one a thread" }, seen.line);
            }
        }
    }
}
