use super::super::files::tests::{Folder, bytes, stream, threads};
use super::*;

fn read_from(from: Source, stored: usize, packing: Packing, out: &mut [u8]) -> Read {
    Read { from, stored: stored as u32, packing, to: out.as_mut_ptr() as usize, bytes: out.len() as u32 }
}

/// What is urgent goes first, and nothing waits for ever.
#[test]
fn every_kind_gets_its_share() {
    let mut lanes = Lanes::default();
    let mut there = [0; 64];
    let left = Arc::new(Left::default());
    let mut add = |lanes: &mut Lanes, lane: usize, n: usize| {
        let read = read_from(Source::Memory(lane + 1), 64, Packing::None, &mut there);
        lanes.add(lane, (0..n).map(|_| Underway::new(read, left.clone())));
    };
    for lane in [SOMETIME, SOON, URGENT] {
        add(&mut lanes, lane, 100);
    }
    let next = |lanes: &mut Lanes| match lanes.next()?.1.read.from {
        Source::Memory(at) => Some(at - 1),
        Source::File(..) => None,
    };
    assert_eq!(next(&mut lanes), Some(URGENT));
    let mut taken = [1, 0, 0];
    for _ in 1..42 {
        taken[next(&mut lanes).unwrap()] += 1;
    }
    assert!((30..=33).contains(&taken[URGENT]) && (7..=9).contains(&taken[SOON]) && (2..=3).contains(&taken[SOMETIME]), "{taken:?}");
    // Whoever comes back after a while has not saved up for it.
    while next(&mut lanes).is_some() {}
    add(&mut lanes, SOMETIME, 50);
    for _ in 0..40 {
        next(&mut lanes);
    }
    add(&mut lanes, URGENT, 50);
    let first: Vec<_> = (0..12).filter_map(|_| next(&mut lanes)).collect();
    assert!(first.iter().filter(|&&lane| lane == URGENT).count() >= 10 && first.contains(&SOMETIME) || first.iter().all(|&lane| lane == URGENT), "{first:?}");
}

/// What a thread of the game stands still for goes first, three in a row, and it can do them itself.
#[test]
fn what_somebody_stands_still_for_goes_before_what_is_urgent() {
    let mut lanes = Lanes::default();
    let mut there = [0; 64];
    let (stream, his, others) = (Arc::new(Left::default()), Arc::new(Left::default()), Arc::new(Left::default()));
    let mut add = |lanes: &mut Lanes, lane: usize, n: usize, left: &Arc<Left>| {
        let read = read_from(Source::Memory(1), 64, Packing::None, &mut there);
        lanes.add(lane, (0..n).map(|_| Underway::new(read, left.clone())));
    };
    add(&mut lanes, URGENT, 2, &stream);
    add(&mut lanes, WAITED, 5, &others);
    add(&mut lanes, WAITED, 2, &his);
    assert_eq!(lanes.count(), 9);
    assert!(lanes.mine(&his).is_some_and(|u| Arc::ptr_eq(&u.left, &his)) && lanes.mine(&stream).is_none());
    let order: Vec<_> = std::iter::from_fn(|| lanes.next()).map(|(lane, u)| (lane, Arc::ptr_eq(&u.left, &his))).collect();
    let [a, b, c] = [(WAITED, false), (WAITED, true), (URGENT, false)];
    assert_eq!(order, [a, a, a, c, a, a, b, c]);
    assert!(lanes.mine(&his).is_none() && lanes.count() == 0);
    // Alone they need no turn of the others.
    add(&mut lanes, WAITED, 5, &his);
    assert_eq!(std::iter::from_fn(|| lanes.next()).count(), 5);
}

#[test]
fn it_knows_what_is_being_read_into() {
    let mut places = Places::default();
    places.add(0x10_0000, 1, 0x1000);
    places.add(0x10_0000, 2, 0x100);
    places.add(0x100_0000, 3, 5 << 20);
    let any = |places: &Places, at: usize, bytes: usize| places.any_in(at, bytes);
    assert!(any(&places, 0x10_0FFF, 1) && any(&places, 0xF_FFFF, 2) && any(&places, 0, 0x200_0000));
    assert!(!any(&places, 0x10_1000, 0x1000) && !any(&places, 0xF_0000, 0x1_0000));
    assert!(any(&places, 0x14F_FFFF, 1) && !any(&places, 0x150_0000, 0x1000));
    places.remove(0x10_0000, 1);
    assert!(any(&places, 0x10_00FF, 1) && !any(&places, 0x10_0100, 0xF00));
    places.remove(0x10_0000, 2);
    places.remove(0x100_0000, 3);
    assert!(!any(&places, 0, usize::MAX));
}

/// Bytes come from files and from memory, packed or not, and what is behind the end of a stream is nought.
#[test]
fn reads_end_up_in_their_places() {
    threads();
    let folder = Folder::new("reads");
    let says = bytes(50_000, 11);
    let mut all = bytes(333, 12);
    all.extend(stream(&says));
    let n = all.len() - 333;
    let file = folder.file("a.bin", &all).file();
    let (mut a, mut b, mut c, mut d) = (vec![1; 50_000], vec![1; 60_000], vec![1; 50_000], vec![1; 333]);
    let packed = stream(&says);
    let good = now(vec![
        read_from(Source::File(file, 333), n, Packing::Stream, &mut a),
        read_from(Source::File(file, 333), n, Packing::Stream, &mut b),
        read_from(Source::Memory(packed.as_ptr() as usize), packed.len(), Packing::Stream, &mut c),
        read_from(Source::File(file, 0), 333, Packing::None, &mut d),
    ]);
    assert!(good && a == says && c == says && d == all[..333]);
    assert!(b[..50_000] == says && b[50_000..].iter().all(|&byte| byte == 0));
    // One or two are read by whoever asks.
    a.fill(0);
    assert!(now(vec![read_from(Source::File(file, 333), n, Packing::Stream, &mut a)]) && a == says);
}

/// What cannot be read is nought, whoever waits goes on, and it is counted.
#[test]
fn a_read_that_fails_ends_too() {
    threads();
    let folder = Folder::new("fails");
    let mut all = stream(&bytes(5000, 13));
    all[2000] ^= 0x40;
    let file = folder.file("a.bin", &all).file();
    for ask in [1, 5] {
        let mut out = vec![vec![1; 5000]; ask];
        assert!(!now(out.iter_mut().map(|out| read_from(Source::File(file, 0), all.len(), Packing::Stream, out)).collect()));
        assert!(out.iter().flatten().all(|&byte| byte == 0));
    }
    let mut out = vec![1; 100];
    assert!(!now(vec![read_from(Source::File(file, all.len() as u64 - 50), 100, Packing::None, &mut out)]));
    assert!(out.iter().all(|&byte| byte == 0));
}

/// What cannot be read for a moment is read a moment later.
#[test]
fn a_file_that_is_out_of_reach_for_a_moment_is_read_all_the_same() {
    use std::os::windows::io::AsRawHandle;

    use windows_sys::Win32::Storage::FileSystem::{LOCKFILE_EXCLUSIVE_LOCK, LockFileEx, UnlockFile};
    threads();
    let folder = Folder::new("moment");
    let all = bytes(20_000, 14);
    let file = folder.file("a.bin", &all).file();
    // Another one's lock on some of it: reads of that fail, others do not.
    let other = std::fs::File::open(folder.0.join("a.bin")).unwrap();
    let locked = std::thread::scope(|s| {
        // SAFETY: a file that is open, and a structure of numbers.
        unsafe {
            let mut place = std::mem::zeroed();
            assert!(LockFileEx(other.as_raw_handle(), LOCKFILE_EXCLUSIVE_LOCK, 0, 10_000, 0, &mut place) != 0);
        }
        let before = crate::system::files::AGAIN.load(Relaxed);
        let mut out = vec![1; 1000];
        assert!(now(vec![read_from(Source::File(file, 15_000), 1000, Packing::None, &mut out)]) && out == all[15_000..16_000]);
        let (tells, begins) = std::sync::mpsc::channel();
        let reader = s.spawn(move || {
            let began = Instant::now();
            tells.send(()).unwrap();
            let mut out = vec![1; 20_000];
            let ok = now(vec![read_from(Source::File(file, 0), 20_000, Packing::None, &mut out)]);
            (ok, out, began.elapsed())
        });
        begins.recv().unwrap();
        std::thread::sleep(std::time::Duration::from_millis(60));
        // SAFETY: as above.
        assert!(unsafe { UnlockFile(other.as_raw_handle(), 0, 0, 10_000, 0) } != 0);
        let (ok, out, took) = reader.join().unwrap();
        assert!(ok && out == all, "it was given up");
        assert!(crate::system::files::AGAIN.load(Relaxed) >= before + 2);
        took
    });
    assert!(locked >= std::time::Duration::from_millis(60), "{locked:?}");
}

/// Many at once from many threads: all of them right, and nothing is left on the way.
#[test]
fn many_threads_ask_at_once() {
    threads();
    let folder = Folder::new("crowd");
    let says = bytes(1 << 20, 14);
    let file = folder.file("a.bin", &says).file();
    std::thread::scope(|scope| {
        for t in 0..6u32 {
            let says = &says;
            scope.spawn(move || {
                let mut out = vec![0u8; 64 * 3000];
                for round in 0..20u32 {
                    out.fill(0);
                    let from = |i: usize| (bytes(4, t * 1000 + round * 70 + i as u32)[1] as usize * 3989 + i * 7) % ((1 << 20) - 3000);
                    let left = Arc::new(Left::default());
                    let reads: Vec<_> = out.chunks_mut(3000).enumerate().map(|(i, out)| read_from(Source::File(file, from(i) as u64), 3000, Packing::None, out)).collect();
                    left.add(reads.len());
                    let first = reads[0].to;
                    start((t % 3) as usize, reads.into_iter().map(|read| Underway::new(read, left.clone())).collect());
                    left.wait();
                    assert!(!into(first, 64 * 3000), "round {round}");
                    for (i, out) in out.chunks(3000).enumerate() {
                        assert!(out == &says[from(i)..from(i) + 3000], "thread {t}, round {round}, read {i}");
                    }
                }
            });
        }
    });
}

/// What has stood for long in a line that is not urgent gets its turn among what is, and that comes no later for it than by one of four.
#[test]
fn what_stands_for_long_moves_up() {
    let mut there = [0; 64];
    let left = Arc::new(Left::default());
    let read = read_from(Source::Memory(1), 64, Packing::None, &mut there);
    let of = |lanes: &mut Lanes, rise: bool, age: Duration| {
        lanes.rise = rise;
        for (lane, age) in [(URGENT, Duration::ZERO), (SOMETIME, age)] {
            lanes.add(lane, (0..40).map(|_| Underway { since: Instant::now().checked_sub(age).unwrap(), ..Underway::new(read, left.clone()) }));
        }
        (0..32).filter(|_| lanes.next().unwrap().0 == SOMETIME).count()
    };
    let young = of(&mut Lanes::default(), true, Duration::ZERO);
    assert_eq!(young, of(&mut Lanes::default(), false, Duration::from_secs(3)), "the old way");
    let mut lanes = Lanes::default();
    let old = of(&mut lanes, true, Duration::from_secs(3));
    assert!(young <= 3 && (8..=9).contains(&old) && lanes.risen >= 7, "{young} {old} {}", lanes.risen);
}

/// Every way of reading brings the same: neighbours, very long ones, packed ones, and those that cannot be had are nought and counted.
#[test]
fn all_ways_of_reading_bring_the_same() {
    let folder = Folder::new("ways");
    let says = bytes(6 << 20, 21);
    let packed: Vec<Vec<u8>> = (0..60).map(|i| stream(&bytes(9000 + 501 * i, 30 + i as u32))).collect();
    let mut all = says.clone();
    let mut at = Vec::new();
    for p in &packed {
        at.push(all.len() as u64);
        all.extend(p);
    }
    let broken = all.len() as u64;
    all.extend(&packed[0]);
    let n = all.len();
    all[n - packed[0].len() / 2] ^= 0x55;
    let file = folder.file("a.bin", &all).file();
    let ways = [None, Some(How::USUAL), Some(How { most: 4, joined: false, past: false }), Some(How { past: true, ..How::USUAL })];
    for how in ways {
        let reads: &'static Reads = Box::leak(Box::new(Reads::new(None, how)));
        reads.begins_to_work(3).unwrap();
        let mut outs: Vec<Vec<u8>> = (0..60).map(|i| vec![1; 9000 + 501 * i]).collect();
        let mut plain: Vec<Vec<u8>> = (0..200).map(|i| vec![1; 700 + 13 * i]).collect();
        let from = |i: usize| (i * (i + 11) * 131) as u64;
        let (mut long, mut bad, mut over) = (vec![1; 6 << 20], vec![1; 9000], vec![1; 500]);
        let left = Arc::new(Left::default());
        let mut lanes: [Vec<Underway>; 3] = Default::default();
        let mut add = |lane: usize, read: Read| lanes[lane].push(Underway::new(read, left.clone()));
        for (i, out) in outs.iter_mut().enumerate() {
            add(i / 20, read_from(Source::File(file, at[i]), packed[i].len(), Packing::Stream, out));
        }
        for (i, out) in plain.iter_mut().enumerate() {
            add(i % 3, read_from(Source::File(file, from(i)), 700 + 13 * i, Packing::None, out));
        }
        add(SOON, read_from(Source::File(file, 0), 6 << 20, Packing::None, &mut long));
        add(SOON, read_from(Source::File(file, broken), packed[0].len(), Packing::Stream, &mut bad));
        add(URGENT, read_from(Source::File(file, n as u64 - 100), 500, Packing::None, &mut over));
        left.add(lanes.iter().map(Vec::len).sum());
        lanes.into_iter().enumerate().for_each(|(lane, all)| reads.start(lane, all));
        left.wait();
        assert_eq!(left.failed.load(SeqCst), 2, "{how:?}: {}", reads.line());
        assert!(outs.iter().enumerate().all(|(i, out)| *out == bytes(9000 + 501 * i, 30 + i as u32)), "{how:?}");
        assert!(plain.iter().enumerate().all(|(i, out)| out[..] == says[from(i) as usize..][..700 + 13 * i]), "{how:?}");
        assert!(long == says && bad.iter().chain(&over).all(|&b| b == 0), "{how:?}");
        let places = lock(&reads.places);
        assert_eq!(places.long.len() + places.short.len(), 0);
    }
}
