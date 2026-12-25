use std::sync::atomic::AtomicUsize;

use windows::Win32::System::Memory::{MEM_COMMIT, MEM_RESERVE, PAGE_EXECUTE_READWRITE, VirtualAlloc};

use super::*;

/// What this keeps is one for the whole process.
fn alone() -> MutexGuard<'static, ()> {
    static ONE: Mutex<()> = Mutex::new(());
    let one = ONE.lock().unwrap_or_else(PoisonError::into_inner);
    UNDER_WAY.store(0, Relaxed);
    GIVEN_UP.store(false, Relaxed);
    BASE.store(0, Relaxed);
    CUT.iter().for_each(|c| c.store(0, Relaxed));
    READY.iter().for_each(|r| r.store(true, Relaxed));
    MOMENTS.iter().for_each(|m| m.store(true, Relaxed));
    one
}

#[test]
fn the_calls_are_to_what_stands_in_for_them() {
    let marker = 0x36_9A50;
    let to = [&RECORDS, &VIEWPORT, &AT_3F, &AT_SECOND, &MIRROR_WEIGHTS, &AT_47, &AT_49, &MIRROR_RESOLVE, &REFLECTIONS_LIGHT, &TARGETS_TAKEN, &AT_58, &AT_6D].map(Call::to);
    assert_eq!(to, [0x43C_4370, SET_VIEWPORT, marker, BIND_DEPTH, UPLOAD, marker, marker, 0x329_8510, 0x359_A320, 0x52D_22E0, marker, marker]);
}

#[test]
fn parts_are_kinds_behind_the_engines() {
    let names = super::super::places().unwrap().render_phases.as_ref().unwrap().names;
    assert!(names.iter().all(|&(id, _)| (id as usize) < KIND));
    for part in OURS.into_iter().chain([Part::First, Part::Water]) {
        assert!(part.kind() < 256);
        assert_eq!(Part::of_kind(part.kind()), Some(part));
        assert_eq!((Part::LIGHTING | Part::WATER) & part.bit(), part.bit());
    }
    assert_eq!((Part::of_kind(1), Part::of_kind(KIND), Part::LIGHTING & Part::WATER), (None, None, 0));
}

#[test]
fn nothing_the_parts_read_was_moved_for_the_added_threads() {
    let tables = super::super::places().unwrap().subrender.as_ref().unwrap().tables;
    let mut read = vec![RAYS, KINDS_NOTED];
    read.extend(OWN_CONSTANTS.iter().flat_map(|&(a, b)| [a, b]));
    for t in tables {
        assert!(read.iter().all(|at| !(t.rva..t.rva + t.len).contains(at)), "{:#x}", t.rva);
    }
}

/// The engine's list with jobs of ours in it.
struct List {
    words: Vec<u64>,
    kinds: Vec<u32>,
    jobs: Vec<Box<Job>>,
}

impl List {
    fn new(read: usize, jobs: &[(usize, u32)]) -> List {
        let mut it = List { words: vec![0; (FOR_THREADS + 8) / 8], kinds: vec![0; 32], jobs: Vec::new() };
        let kinds = it.kinds.as_ptr() as u64;
        it.words[FOR_THREADS / 8] = kinds;
        for (k, &(function, kind)) in jobs.iter().enumerate() {
            let job = Box::new(Job { after: 0, function, of: 0x1000 + k, with: k as u32, kind, rest: [0; 4] });
            it.words[SLOTS / 8 + (read + 1 + k) % LEN] = &raw const *job as u64;
            it.jobs.push(job);
        }
        it.set(READ, read);
        it.set(COUNT, jobs.len());
        it.set(WRITE, (read + jobs.len()) % LEN);
        it
    }

    fn address(&mut self) -> usize {
        self.words.as_mut_ptr() as usize
    }

    fn set(&mut self, at: usize, value: usize) {
        // SAFETY: words of ours.
        unsafe { ((self.address() + at) as *mut u32).write(value as u32) };
    }

    fn at(&mut self, at: usize) -> usize {
        // SAFETY: as above.
        unsafe { ((self.address() + at) as *const u32).read() as usize }
    }

    /// The jobs in their order: the engine's by their place, the parts by their name.
    fn order(&mut self) -> Vec<Result<usize, Part>> {
        let (read, count) = (self.at(READ), self.at(COUNT));
        let job = |k: usize| self.words[SLOTS / 8 + (read + 1 + k) % LEN] as usize;
        (0..count)
            .map(|k| match RECORDS_OF_OURS.iter().position(|r| r.address() == job(k)) {
                Some(n) => Err(OURS[n]),
                None => Ok(self.jobs.iter().position(|j| &raw const **j as usize == job(k)).unwrap()),
            })
            .collect()
    }
}

#[test]
fn the_parts_stand_behind_the_job_they_were_cut_from() {
    let _alone = alone();
    let jobs = [(1, 90), (2, 91), (LIGHTING, 1), (3, 92), (WATER, 11), (4, 93)];
    use Part::*;
    for read in [0, 5, 120, 124, 127] {
        let mut list = List::new(read, &jobs);
        // SAFETY: a list of ours.
        unsafe { cut(list.address()) };
        assert_eq!(list.order(), [Ok(0), Ok(1), Ok(2), Err(Second), Err(Third), Err(Fourth), Ok(3), Ok(4), Err(WaterSecond), Ok(5)], "from {read}");
        assert_eq!((list.at(COUNT), list.at(WRITE)), (10, (read + 10) % LEN));
        // Each knows what it is, and is of the job it was cut from.
        let record = |n: usize| &raw const *list.jobs[n] as usize;
        assert_eq!([0, 2, 4].map(|n| part_of(record(n))), [None, Some(First), Some(Water)]);
        for (r, part) in RECORDS_OF_OURS.iter().zip(OURS) {
            assert_eq!(part_of(r.address()), Some(part));
            let (from, body) = if part == WaterSecond { (4, WATER_BODY) } else { (2, LIGHTING_BODY) };
            // SAFETY: nobody else has them.
            let job = unsafe { &*r.0.get() };
            assert_eq!((job.after, job.function, job.of, job.with, job.kind), (0, body, 0x1000 + from, from as u32, list.jobs[from].kind));
        }
        assert_eq!(UNDER_WAY.load(Relaxed), Part::LIGHTING | Part::WATER);
        // The light waits for its first parts; what the water waits for is there.
        assert_eq!([Second, Third, Fourth, WaterSecond].map(|p| may_begin(p.kind())), [true, false, false, true]);
        // The next frame while parts are left: whole.
        let mut next = List::new(read, &jobs);
        // SAFETY: as above.
        unsafe { cut(next.address()) };
        assert_eq!(next.order(), [0, 1, 2, 3, 4, 5].map(Ok));
        UNDER_WAY.store(0, Relaxed);
    }
}

#[test]
fn a_list_that_is_not_as_expected_stays_as_it_is() {
    let _alone = alone();
    let jobs = [(1, 90), (LIGHTING, 1), (3, 92), (4, 93)];
    let whole = |list: &mut List| {
        let before = list.words.clone();
        // SAFETY: a list of ours.
        unsafe { cut(list.address()) };
        assert_eq!((&list.words == &before, UNDER_WAY.load(Relaxed)), (true, 0));
    };
    whole(&mut List::new(3, &jobs[..3]));
    whole(&mut List::new(3, &[(1, 90), (LIGHTING, 2), (LIGHTING_BODY, 1), (4, 93)]));
    whole(&mut List::new(3, &[&jobs[..], &[(7, 9); 115]].concat()));
    let mut list = List::new(3, &jobs);
    // Its jobs are the render thread's own.
    list.kinds[1] = 0x8000_0000;
    whole(&mut list);
    list.kinds[1] = 0;
    list.jobs[1].after = 0x10;
    whole(&mut list);
    list.jobs[1].after = 0;
    list.set(WRITE, 9);
    whole(&mut list);
    list.set(WRITE, 7);
    GIVEN_UP.store(true, Relaxed);
    whole(&mut list);
    GIVEN_UP.store(false, Relaxed);
    // SAFETY: as above.
    unsafe {
        cut(0);
        cut(list.address());
    }
    assert_eq!(list.at(COUNT), 7);
    // The record of the job that was cut, used for another one: no part.
    let first = &raw const *list.jobs[1] as usize;
    assert_eq!(part_of(first), Some(Part::First));
    list.jobs[1].function = 3;
    assert_eq!(part_of(first), None);
}

#[test]
fn the_water_waits_as_long_as_the_job_it_was_cut_from() {
    let _alone = alone();
    for (word, there) in [(0, false), (3, false), (-1, true)] {
        let after = AtomicI32::new(word);
        let mut list = List::new(0, &[(1, 90), (WATER, 11), (3, 92), (4, 93)]);
        list.jobs[1].after = after.as_ptr() as usize;
        // SAFETY: a list of ours.
        unsafe { cut(list.address()) };
        assert_eq!((list.at(COUNT), may_begin(Part::WaterSecond.kind())), (5, there), "{word}");
        // Its own record waits for nothing: the engine would count the word a second time.
        // SAFETY: nobody else has it.
        assert_eq!(unsafe { (*RECORDS_OF_OURS[3].0.get()).after }, 0);
        came(Moment::WaterBegins);
        assert!(may_begin(Part::WaterSecond.kind()));
        UNDER_WAY.store(0, Relaxed);
    }
}

#[test]
fn whoever_waits_goes_on_when_the_moment_comes_and_not_before() {
    let _alone = alone();
    for round in 0..200 {
        MOMENTS.iter().for_each(|m| m.store(false, Release));
        let did = AtomicUsize::new(0);
        std::thread::scope(|s| {
            for _ in 0..3 {
                s.spawn(|| {
                    wait_for(Moment::Shared);
                    assert_eq!(did.load(Acquire), 1, "{round}");
                });
            }
            let fourth = s.spawn(|| {
                assert!(wait_until_freed(Duration::from_secs(20)));
                assert_eq!(did.load(Acquire), 1);
            });
            came(Moment::Taken);
            if round % 2 == 0 {
                std::thread::yield_now();
            }
            did.store(1, Release);
            came(Moment::Shared);
            came(Moment::Freed);
            fourth.join().unwrap();
        });
    }
    // One nobody takes is not waited for without end; one that is there is not waited for at all.
    MOMENTS.iter().for_each(|m| m.store(false, Release));
    assert!(!wait_until_freed(Duration::from_millis(5)));
    came(Moment::Freed);
    assert!(wait_until_freed(Duration::ZERO));
    assert!(!GIVEN_UP.load(Relaxed));
}

/// Code of ours that can be run: at `[0]`, room for 4 KiB.
fn page(code: &[u8]) -> usize {
    // SAFETY: fresh memory.
    unsafe {
        let page = VirtualAlloc(None, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE).cast::<u8>();
        assert!(!page.is_null());
        std::ptr::copy_nonoverlapping(code.as_ptr(), page, code.len());
        page as usize
    }
}

#[test]
fn a_border_makes_the_call_or_leads_on_with_every_register_and_the_stack_as_they_were() {
    static ELSEWHERE: AtomicUsize = AtomicUsize::new(0);
    extern "C" fn ask(rbx: usize, rdi: *mut usize) -> usize {
        // SAFETY: the place in the border's frame.
        let was = unsafe { rdi.read() };
        assert_eq!((was, rdi as usize % 16), (rbx + 1, 0));
        if rbx == 5 {
            return 0;
        }
        // SAFETY: as above.
        unsafe { rdi.write(700) };
        ELSEWHERE.load(Relaxed)
    }
    extern "C" fn called(a: usize, b: usize, c: usize, d: usize) -> usize {
        a + 10 * b + 100 * c + 1000 * d
    }
    border!(test_border, ask, TEST_TO, TEST_BEHIND);
    let begin = [
        0x53, 0x57, 0x48, 0x83, 0xEC, 0x28, // push rbx, rdi; sub rsp, 28h
        0x48, 0x89, 0xCB, 0x48, 0x8D, 0x79, 0x01, // mov rbx, rcx; lea rdi, [rcx+1]
    ];
    let end = [0x48, 0x83, 0xC4, 0x28, 0x5F, 0x5B, 0xC3]; // add rsp, 28h; pop rdi, rbx; ret
    let code = [
        &begin[..],
        &[0xE8, 0, 0, 0, 0, 0x48, 0x01, 0xF8], // the call; add rax, rdi
        &end,
        // Elsewhere: lea rax, [rdi+rcx]; add rax, rdx; add rax, r8; add rax, r9.
        &[0x48, 0x8D, 0x04, 0x0F, 0x48, 0x01, 0xD0, 0x4C, 0x01, 0xC0, 0x4C, 0x01, 0xC8],
        &end,
    ]
    .concat();
    let at = page(&code);
    ELSEWHERE.store(at + begin.len() + 8 + end.len(), Relaxed);
    TEST_TO.store(called as *const () as usize, Relaxed);
    TEST_BEHIND.store(at + begin.len() + 5, Relaxed);
    // SAFETY: the page of above; five bytes of a call.
    let run: extern "C" fn(usize, usize, usize, usize) -> usize = unsafe {
        darner_loader::replace(at + begin.len(), &[0xE8, 0, 0, 0, 0], test_border as *const () as usize).unwrap();
        std::mem::transmute(at)
    };
    assert_eq!(run(5, 2, 3, 4), called(5, 2, 3, 4) + 6, "the call was made, and rdi is as it was");
    assert_eq!(run(8, 2, 3, 4), 700 + 8 + 2 + 3 + 4, "elsewhere, with another rdi and the same arguments");
}

#[test]
fn a_part_has_a_viewport_of_its_own_and_the_function_keeps_which() {
    let _alone = alone();
    static SET: AtomicUsize = AtomicUsize::new(0);
    extern "C" fn set(viewport: usize) {
        SET.store(viewport, Relaxed);
    }
    SET_VIEWPORT_AT.store(set as *const () as usize, Relaxed);
    // sub rsp, 0A8h; mov [rsp+98h], rcx; the call; mov rax, [rsp+98h]; add rsp, 0A8h; ret
    let begin = [0x48, 0x81, 0xEC, 0xA8, 0, 0, 0, 0x48, 0x89, 0x8C, 0x24, 0x98, 0, 0, 0];
    let end = [0x48, 0x8B, 0x84, 0x24, 0x98, 0, 0, 0, 0x48, 0x81, 0xC4, 0xA8, 0, 0, 0, 0xC3];
    let at = page(&[&begin[..], &[0xE8, 0, 0, 0, 0], &end].concat());
    // SAFETY: the page of above.
    let run: extern "C" fn(usize) -> usize = unsafe {
        darner_loader::call_site(at + begin.len(), &[0xE8, 0, 0, 0, 0], viewport_set as *const () as usize).unwrap();
        std::mem::transmute(at)
    };
    let engines = [7u8; VIEWPORT_LEN];
    let of = engines.as_ptr() as usize;
    let mut own = Vec::new();
    for part in [Part::First, Part::Second, Part::Third, Part::Fourth] {
        PART.set(Some(part));
        let kept = run(of);
        assert_eq!(kept, SET.load(Relaxed));
        // SAFETY: a copy of ours.
        assert_eq!(unsafe { &*(kept as *const [u8; VIEWPORT_LEN]) }, &engines);
        own.push(kept);
    }
    own.push(of);
    own.sort_unstable();
    own.dedup();
    assert_eq!(own.len(), 5);
    for part in [None, Some(Part::Water)] {
        PART.set(part);
        assert_eq!((run(of), SET.load(Relaxed)), (of, of), "{part:?}");
    }
    PART.set(None);
}

#[test]
fn the_scenes_colours_are_asked_for_as_the_engine_does() {
    static ASKED: Mutex<Vec<(usize, u8, usize, [u8; 6], u16)>> = Mutex::new(Vec::new());
    extern "system" fn note(context: usize, one: u8, texture: usize, range: *const u8, state: u16) {
        // SAFETY: six bytes of the caller's.
        ASKED.lock().unwrap().push((context, one, texture, unsafe { range.cast::<[u8; 6]>().read() }, state));
    }
    let (mut texture, mut view, context) = ([0u64; 4], [0u64; 4], vec![0u64; 0x1_2200 / 8]);
    let (texture_at, view_at, context_at) = (texture.as_ptr() as usize, view.as_ptr() as usize, context.as_ptr() as usize);
    view[1] = texture_at as u64;
    // SAFETY (all of it): memory of this test's, as large as the places that are read and written.
    unsafe {
        ((view.as_mut_ptr() as usize + 0x12) as *mut [u8; 6]).write([1, 2, 3, 4, 5, 6]);
        ask_for_colours(context_at, 0, 9, note);
        ask_for_colours(context_at, view_at, 9, note);
        ((texture.as_mut_ptr() as usize + 0x12) as *mut u16).write(10);
        ask_for_colours(context_at, view_at, 9, note);
        assert!(ASKED.lock().unwrap().is_empty(), "no texture, of kind nought, of one past the last");
        ((texture.as_mut_ptr() as usize + 0x12) as *mut u16).write(9);
        ask_for_colours(context_at, view_at, 9, note);
        assert_eq!(*ASKED.lock().unwrap(), [(context_at, 1, texture_at, [1, 2, 3, 4, 5, 6], 0x105)]);
        assert_eq!(((context_at + 0x1_21A4) as *const u8).read_volatile(), 1);
        // And whether there are rays to trace.
        let mut there = vec![0u64; 0x250 / 8];
        let at = there.as_ptr() as usize;
        assert!(!second_has_rays(&0) && !second_has_rays(&at));
        there[0x248 / 8] = 1 << 40;
        assert!(!second_has_rays(&(there.as_ptr() as usize)));
        there[1] = 1 << 32;
        assert!(!second_has_rays(&(there.as_ptr() as usize)));
        there[1] = 4;
        assert!(second_has_rays(&(there.as_ptr() as usize)));
    }
}

#[test]
#[ignore = "needs the game's program (HUSTLER_TEST_PROGRAM)"]
fn it_fits_the_program_and_changes_what_it_says() {
    let _alone = alone();
    READY.iter().for_each(|r| r.store(false, Relaxed));
    let file = std::fs::read(std::env::var("HUSTLER_TEST_PROGRAM").unwrap()).unwrap();
    let info = darner_pe::ImageInfo::parse(&file).unwrap();
    let mut image = vec![0u8; info.size_of_image as usize];
    for section in &info.sections {
        let from = section.file_offset as usize;
        let len = (section.file_size.min(section.virtual_size) as usize).min(file.len().saturating_sub(from));
        image[section.rva as usize..][..len].copy_from_slice(&file[from..][..len]);
    }
    let before = image.clone();
    // SAFETY: a copy of the program in which nothing runs.
    unsafe { fit(image.as_ptr() as usize) }.unwrap();
    assert!(READY.iter().all(|r| r.load(Relaxed)));
    // SAFETY: the copy, which was written through its address.
    let after = unsafe { std::slice::from_raw_parts(image.as_ptr(), image.len()) };
    let mut changed: Vec<usize> = (0..image.len()).step_by(4096).filter(|&p| after[p..][..4096.min(image.len() - p)] != before[p..][..4096.min(image.len() - p)]).collect();
    let mut wanted: Vec<_> = [&RECORDS, &VIEWPORT, &AT_3F, &AT_SECOND, &MIRROR_WEIGHTS, &AT_47, &AT_49, &MIRROR_RESOLVE, &REFLECTIONS_LIGHT, &TARGETS_TAKEN, &AT_58, &AT_6D]
        .map(|c| c.rva)
        .into_iter()
        .chain([FREE])
        .collect();
    for &rva in &wanted {
        assert_ne!(after[rva..][..5], before[rva..][..5], "+{rva:#x}");
    }
    wanted.iter_mut().for_each(|rva| *rva -= *rva % 4096);
    wanted.sort_unstable();
    wanted.dedup();
    changed.sort_unstable();
    assert_eq!(changed, wanted, "nothing else");
}
