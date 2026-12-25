//! The lighting recorded by four threads at once, and the scene with the water by two, when asked: `POLKA_LIGHTING_SPLIT=1`.
//!
//! However the recording jobs are ordered ([`super::order`]), a frame's recording takes at least as long as its longest job, and that is the lighting's.
//! Its function has places where no target is bound and no branch crosses. There it is cut:
//! * the **first** part copies the depth and gives the targets free, up to `+0x15b5120`;
//! * the **second** goes from there to the marker 0x49: indirect light, the rays of reflections, a mirror's setup;
//! * the **third** from there to `+0x15b63b4`: the mirror's resolve, and the light of what is reflected;
//! * the **fourth** from `+0x15b63ab` to the end: the lights themselves.
//!
//! The job of kind 11 is cut in two at the marker 0x6d.
//!
//! Each part is a job of its own in the frame's list of jobs, right behind the one it was cut from. So the engine gives the card their lists in the old
//! order, and its own notes of which list has a texture in which state hold across them. All parts call the same function of the engine's, from its
//! start, on a thread of their own; calls inside it, at the borders, lead a part to its beginning and away at its end. What the part before had set in
//! the thread's context is set there first ([`at_the_start`], [`water_starts`]).
//!
//! **What the parts share** in the engine's memory, and what is done about each:
//! * Before the marker 0x47 the second part writes what the third and the fourth read (`+0x8769dc0`, `+0x8769d2c`), and reads what the fourth writes
//!   (`+0x8d422a0`). It also is the first to bind the shared table 0x2f, whose maker would else run in the middle of a pass of the third part's. Both
//!   wait for it to be past that ([`Moment::Shared`]).
//! * The first part gives the targets free by way of the state the fourth takes them with: that one waits until the first is out of the engine
//!   ([`Moment::Freed`]).
//! * They have one viewport between them, which each changes: each part has a copy.
//! * The weights of a mirror's filter are uploaded into the second part's context and used in the third's: they are carried over.
//! * The sky, in the first part of the job of kind 11, writes the scene's colours without a word to the engine's notes. The second part asks for that
//!   texture once more, so that the change to a target stays behind the sky.
//!
//! No part is taken ahead of its turn before what it waits for is there ([`may_begin`]). In its turn all before it were taken, so what it waits for is
//! being recorded and nobody waits in a circle. The next frame is only cut when every part of the last one is done.
//!
//! Off by default: it was never played with this renderer. What it brings is in the log's line about recording. From LarpCeption v2 (REA), by way of
//! cuddlyblanket/larp-frontier and larp-more-better, with VODKA's corrections (7de8424a, #3666, #3543, #2784), GPL-3.0-or-later.
use std::cell::{Cell, UnsafeCell};
use std::sync::atomic::{AtomicBool, AtomicI32, AtomicU32, AtomicU64, AtomicUsize, Ordering::*};
use std::sync::{Condvar, Mutex, MutexGuard, PoisonError};
use std::time::{Duration, Instant};

use darner_loader::DetourError;

use super::thread_block;

// ---- The engine's code -------------------------------------------------------------------------------------------------------------------

/// The lighting's function behind the jump its record names, the way out at its end, and the same of the job of kind 11.
const LIGHTING: usize = 0x15B_4AA0;
const LIGHTING_BODY: usize = 0x15B_4AB0;
const LIGHTING_OUT: usize = 0x15B_6D84;
const WATER: usize = 0x125_8AD0;
const WATER_BODY: usize = 0x125_8AE0;
const WATER_OUT: usize = 0x125_9370;
/// Where the second to fourth part, and the second of the other job, begin.
const SECOND: usize = 0x15B_5120;
const THIRD: usize = 0x15B_5C3C;
const FOURTH: usize = 0x15B_63AB;
const WATER_SECOND: usize = 0x125_90B2;

/// `free(pool, record)` of a job that was recorded. It also clears a word of the thread's.
const FREE: usize = 0x4EA_5B20;
const FREE_ENTRY: [u8; 7] = [0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20];
const THREADS_JOB: usize = 0x10E8;

/// A direct call of the engine's.
struct Call {
    rva: usize,
    bytes: [u8; 5],
}

impl Call {
    /// The function it calls.
    const fn to(&self) -> usize {
        let [_, a, b, c, d] = self.bytes;
        (self.rva + 5).wrapping_add_signed(i32::from_le_bytes([a, b, c, d]) as isize)
    }
}

/// Of a job, on the thread that records it: `(task, context, second context)`.
const RECORDS: Call = Call { rva: 0x43C_430F, bytes: [0xE8, 0x5C, 0x00, 0x00, 0x00] };
const VIEWPORT: Call = Call { rva: 0x15B_4B3A, bytes: [0xE8, 0xA1, 0xF3, 0xA4, 0x03] };
const AT_3F: Call = Call { rva: 0x15B_4B71, bytes: [0xE8, 0xDA, 0x4E, 0xDB, 0xFE] };
const AT_SECOND: Call = Call { rva: SECOND, bytes: [0xE8, 0x4B, 0x7A, 0xB1, 0x03] };
const MIRROR_WEIGHTS: Call = Call { rva: 0x25E_852E, bytes: [0xE8, 0x2D, 0x4F, 0x85, 0x02] };
const AT_47: Call = Call { rva: 0x15B_58AE, bytes: [0xE8, 0x9D, 0x41, 0xDB, 0xFE] };
const AT_49: Call = Call { rva: 0x15B_5C66, bytes: [0xE8, 0xE5, 0x3D, 0xDB, 0xFE] };
const MIRROR_RESOLVE: Call = Call { rva: 0x15B_6207, bytes: [0xE8, 0x04, 0x23, 0xCE, 0x01] };
const REFLECTIONS_LIGHT: Call = Call { rva: 0x15B_62EB, bytes: [0xE8, 0x30, 0x40, 0xFE, 0x01] };
const TARGETS_TAKEN: Call = Call { rva: 0x15B_63B4, bytes: [0xE8, 0x27, 0xBF, 0xD1, 0x03] };
const AT_58: Call = Call { rva: 0x125_8B62, bytes: [0xE8, 0xE9, 0x0E, 0x11, 0xFF] };
const AT_6D: Call = Call { rva: 0x125_90BA, bytes: [0xE8, 0x91, 0x09, 0x11, 0xFF] };

/// `upload(context, number, bytes, how many)` and `now(context, number, where)` of a block of constants.
const UPLOAD: usize = 0x4E3_D460;
const NOW: usize = 0x4DA_8E20;

/// Code the parts rely on, besides the calls.
const LIGHTINGS_CODE: &[(usize, &[u8])] = &[
    (LIGHTING, &[0xE9, 0x0B, 0x00, 0x00, 0x00]),
    (LIGHTING_BODY, &[0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54]),
    (LIGHTING_OUT, &[0xE8, 0xF7, 0x65, 0xA7, 0x00, 0xE8, 0xD2, 0xD3, 0xA4, 0x03]),
    // `lea rcx, [rbx+780h]`, `mov [rsp+98h], rcx`: the viewport, and where the function keeps which it is.
    (0x15B_4B2B, &[0x48, 0x8D, 0x8B, 0x80, 0x07, 0x00, 0x00, 0x48, 0x89, 0x8C, 0x24, 0x98, 0x00, 0x00, 0x00]),
    // What the second part finds in dil (`second_has_rays`), and its three questions for it.
    (
        0x15B_4DD8,
        &[
            0x48, 0x8B, 0x05, 0x91, 0x77, 0xA2, 0x07, 0x48, 0x83, 0xB8, 0x48, 0x02, 0x00, 0x00, 0x00, 0x40, 0x0F, 0x95, 0xC7, 0x83, 0x78, 0x08, 0x00, 0x40, 0x0F, 0x95,
            0xC6,
        ],
    ),
    (0x15B_4E09, &[0x40, 0x20, 0xF7]),
    (0x15B_57E8, &[0x40, 0x84, 0xFF]),
    (0x15B_5875, &[0x40, 0x84, 0xFF]),
    (0x15B_59EA, &[0x40, 0x84, 0xFF]),
    (FOURTH, &[0x49, 0x8B, 0x4D, 0x00, 0xBA, 0x01, 0x00, 0x00, 0x00]),
    // The two functions for constants, and how the mirror's setup uses them.
    (UPLOAD, &[0x48, 0x81, 0xC1, 0x80, 0x27, 0x01, 0x00, 0xE9, 0x54, 0xA4, 0x1F, 0xFB]),
    (NOW, &[0x0F, 0xB7, 0xD2, 0x41, 0xB1, 0x01, 0xC1, 0xEA, 0x02, 0xE9, 0xE2, 0xDC, 0x25, 0xFB]),
    (0x25E_851B, &[0x4C, 0x8D, 0x44, 0x24, 0x20, 0x41, 0xB9, 0x30, 0x00, 0x00, 0x00, 0x89, 0xF2, 0xC1, 0xEB, 0x02, 0x48, 0x89, 0xF9]),
    (
        0x25E_8533,
        &[0x48, 0x89, 0xF9, 0x89, 0xF2, 0x49, 0x89, 0xC0, 0xE8, 0xE0, 0x08, 0x7C, 0x02, 0x66, 0xC7, 0x84, 0x5F, 0xC0, 0x70, 0x00, 0x00, 0x00, 0x00],
    ),
];
/// Where the third part begins: a load, and one of the thread's blocks, which the loader has changed if this program is not the process's first.
const THIRDS_LOAD: [u8; 6] = [0x8B, 0x05, 0xEA, 0x2E, 0x85, 0x05];
const THREADS_BLOCKS: [u8; 9] = [0x65, 0x48, 0x8B, 0x0C, 0x25, 0x58, 0x00, 0x00, 0x00];

const WATERS_CODE: &[(usize, &[u8])] = &[
    (WATER_BODY, &[0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57]),
    (WATER_SECOND, &[0x49, 0x8B, 0x0F, 0xBA, 0x6D, 0x00, 0x00, 0x00]),
    (WATER_OUT, &[0xE8, 0x9B, 0x62, 0xDB, 0x00, 0x48, 0x89, 0xF1, 0xBA, 0xCA, 0x33, 0x36, 0x2F]),
    // The end of a pass: `context[1237Ch]` from 1 to 0 (`water_ends`).
    (0x4A_DDF0, &[0x80, 0xB9, 0x7C, 0x23, 0x01, 0x00, 0x01, 0x75, 0x07, 0xC6, 0x81, 0x7C, 0x23, 0x01, 0x00, 0x00, 0xC3]),
    // The view of the scene's colours, the notes of who uses a texture how, and the engine's own use of both in the second part (`ask_for_colours`).
    (COLOURS, &[0x48, 0x8B, 0x05, 0x41, 0x04, 0x24, 0x02, 0xC3]),
    (NOTE, &[0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53]),
    (
        0x125_9248,
        &[
            0x49, 0x8B, 0x3F, 0xE8, 0xC0, 0xC4, 0x1C, 0x04, 0x48, 0x85, 0xC0, 0x74, 0x40, 0x4C, 0x8B, 0x40, 0x08, 0x41, 0x0F, 0xB7, 0x48, 0x12, 0xFF, 0xC9, 0x66, 0x3B, 0x0D,
            0x51, 0xA8, 0x6E, 0x09, 0x73, 0x2C, 0x0F, 0xB7, 0x48, 0x16, 0x4C, 0x8D, 0x4C, 0x24, 0x48, 0xB2, 0x01, 0x66, 0x41, 0x89, 0x49, 0x04, 0x48, 0x89, 0xF9, 0x8B, 0x40,
            0x12, 0x41, 0x89, 0x01, 0xC6, 0x87, 0xA4, 0x21, 0x01, 0x00, 0x01, 0x66, 0xC7, 0x44, 0x24, 0x20, 0x05, 0x01, 0xE8, 0x6B, 0x3B, 0xB6, 0x03,
        ],
    ),
];
const COLOURS: usize = 0x542_5710;
const NOTE: usize = 0x4DB_CE00;
/// One past the last number a texture's kind may have to be noted.
const KINDS_NOTED: usize = 0xA94_3AB8;

/// Functions that only set something in the calling thread's context.
const BIND_SURFACES: usize = 0x50D_0D10;
const BIND_DEPTH: usize = 0x50C_CB70;
const BIND_CONSTANTS: [usize; 3] = [0x1D_9C50, 0x1D_9CF0, 0x357_4440];
const BIND_COLOURS: usize = 0x50C_C3C0;
const SET_VIEWPORT: usize = 0x500_3EE0;
/// Two blocks of constants of the image's own: where their numbers are, and the blocks.
const OWN_CONSTANTS: [(usize, usize); 2] = [(0x876_A790, 0x876_A750), (0x876_F2E0, 0x876_F2A0)];
/// `[there]+248h` (64 bits) and `[there]+8` (32) are both not nought: there are rays to trace.
const RAYS: usize = 0x8FD_C570;

/// In the thread's block: its context, its number, and what the second part leaves there for those behind it.
const CONTEXT: usize = 0x12A8;
const NUMBER: usize = 0x1294;
/// In a context: the bits for what is new, the places of the blocks of constants and a word for each.
const NEW: usize = 0x20;
const CONSTANTS: usize = 0x5540;
const CONSTANTS_WORDS: usize = 0x70C0;
const CONSTANTS_MOST: usize = (CONSTANTS_WORDS - CONSTANTS) / 8;

// ---- The parts ----------------------------------------------------------------------------------------------------------------------------

/// A part, by its number for [`super::order`] too, which has them behind the engine's kinds of jobs.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
#[repr(u8)]
pub(super) enum Part {
    First = 1,
    Second,
    Third,
    Fourth,
    Water,
    WaterSecond,
}

impl Part {
    const LIGHTING: u32 = Part::First.bit() | Part::Second.bit() | Part::Third.bit() | Part::Fourth.bit();
    const WATER: u32 = Part::Water.bit() | Part::WaterSecond.bit();

    const fn bit(self) -> u32 {
        1 << self as u32
    }

    /// The same as a kind of job.
    pub(super) const fn kind(self) -> usize {
        KIND + self as usize
    }

    pub(super) fn of_kind(kind: usize) -> Option<Part> {
        [Part::First, Part::Second, Part::Third, Part::Fourth, Part::Water, Part::WaterSecond].into_iter().find(|p| p.kind() == kind)
    }

    pub(super) fn name(self) -> &'static str {
        match self {
            Part::First => "lighting (1 of 4)",
            Part::Second => "lighting (2 of 4)",
            Part::Third => "lighting (3 of 4)",
            Part::Fourth => "lighting (4 of 4)",
            Part::Water => "scene, water (1 of 2)",
            Part::WaterSecond => "scene, water (2 of 2)",
        }
    }
}

const KIND: usize = 240;

/// The record of a job, as far as anybody reads it (the engine's are as large).
#[repr(C, align(64))]
struct Job {
    /// What it waits for before it is recorded, if anything.
    after: usize,
    function: usize,
    of: usize,
    with: u32,
    kind: u32,
    rest: [u64; 4],
}

struct Record(UnsafeCell<Job>);

// SAFETY: written by the render thread alone, before the threads that read it are woken and after all of them are done with the frame before (`claim`).
unsafe impl Sync for Record {}

impl Record {
    const NEW: Record = Record(UnsafeCell::new(Job { after: 0, function: 0, of: 0, with: 0, kind: 0, rest: [0; 4] }));

    fn address(&self) -> usize {
        self.0.get() as usize
    }
}

/// Of [`Part::Second`], [`Part::Third`], [`Part::Fourth`] and [`Part::WaterSecond`].
static RECORDS_OF_OURS: [Record; 4] = [Record::NEW; 4];
const OURS: [Part; 4] = [Part::Second, Part::Third, Part::Fourth, Part::WaterSecond];
/// The engine's own records that are first parts in this frame. Whoever records one takes it out: another job of the same function is a whole one.
static CUT: [AtomicUsize; 2] = [const { AtomicUsize::new(0) }; 2];

/// The parts ([`Part::bit`]) that wait or are being recorded.
static UNDER_WAY: AtomicU32 = AtomicU32::new(0);
/// Which of the two jobs may be cut: all it takes is in place.
static READY: [AtomicBool; 2] = [const { AtomicBool::new(false) }; 2];
/// Something of it went wrong while the title ran: nothing is cut any more.
static GIVEN_UP: AtomicBool = AtomicBool::new(false);
static BASE: AtomicUsize = AtomicUsize::new(0);
static FREES: AtomicUsize = AtomicUsize::new(0);

thread_local! {
    /// The part this thread is recording.
    static PART: Cell<Option<Part>> = const { Cell::new(None) };
}

/// The part a job's record is, if it is one. (For every job a thread takes: two comparisons when nothing is cut.)
pub(super) fn part_of(record: usize) -> Option<Part> {
    if record == 0 || !(READY[0].load(Relaxed) || READY[1].load(Relaxed)) {
        return None;
    }
    if let Some(n) = RECORDS_OF_OURS.iter().position(|r| r.address() == record) {
        return Some(OURS[n]);
    }
    let first = CUT.iter().position(|c| c.load(Acquire) == record)?;
    // (The engine uses its records again. One of another job is none, should the one that was cut never have been recorded.)
    // SAFETY: the record of a job a thread has just taken.
    let function = unsafe { (*(record as *const Job)).function };
    (function == BASE.load(Relaxed) + [LIGHTING, WATER][first]).then_some([Part::First, Part::Water][first])
}

/// Whether a job of this kind would not wait for another part if it was recorded now.
pub(super) fn may_begin(kind: usize) -> bool {
    match Part::of_kind(kind) {
        Some(Part::Third) => is(Moment::Shared),
        Some(Part::Fourth) => is(Moment::Shared) && is(Moment::Freed),
        Some(Part::WaterSecond) => is(Moment::WaterBegins),
        _ => true,
    }
}

// ---- What they wait for ---------------------------------------------------------------------------------------------------------------------

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Moment {
    /// The second part is done with what it shares with those behind it.
    Shared,
    /// The first part is out of the engine's function.
    Freed,
    /// The first part of the job of kind 11 is being recorded: what that job had to wait for is done.
    WaterBegins,
    /// A thread has taken the first part.
    Taken,
}

static MOMENTS: [AtomicBool; 4] = [const { AtomicBool::new(true) }; 4];
static TOLD: Mutex<()> = Mutex::new(());
static CAME: Condvar = Condvar::new();

fn told() -> MutexGuard<'static, ()> {
    TOLD.lock().unwrap_or_else(PoisonError::into_inner)
}

fn is(moment: Moment) -> bool {
    MOMENTS[moment as usize].load(Acquire)
}

fn came(moment: Moment) {
    if !MOMENTS[moment as usize].swap(true, AcqRel) {
        // (Whoever looked before that is in its sleep once the lock is to be had.)
        drop(told());
        CAME.notify_all();
    }
}

/// The calling thread waits for a moment, however long it takes: to go on without would be worse. A long wait is told of, once.
fn wait_for(moment: Moment) {
    if is(moment) {
        return;
    }
    const LONG: Duration = Duration::from_secs(1);
    let since = Instant::now();
    let mut lock = told();
    while !is(moment) {
        lock = CAME.wait_timeout(lock, LONG).unwrap_or_else(PoisonError::into_inner).0;
        if since.elapsed() >= LONG && !is(moment) && !GIVEN_UP.swap(true, Relaxed) {
            tracing::error!(
                "the engine: a part of the lighting's recording waits for {moment:?} for {:.1} s (under way: {:#x}): nothing is cut any more (POLKA_LIGHTING_SPLIT)",
                since.elapsed().as_secs_f32(),
                UNDER_WAY.load(Relaxed),
            );
        }
    }
}

/// The fourth part waits for the first to be out of the engine. One that no thread takes for `most` is not waited for (`false`): that costs a late frame,
/// and a picture that may be wrong once.
fn wait_until_freed(most: Duration) -> bool {
    let since = Instant::now();
    let mut lock = told();
    while !is(Moment::Freed) {
        if is(Moment::Taken) {
            drop(lock);
            wait_for(Moment::Freed);
            return true;
        }
        let Some(left) = most.checked_sub(since.elapsed()).filter(|left| !left.is_zero()) else { return false };
        lock = CAME.wait_timeout(lock, left).unwrap_or_else(PoisonError::into_inner).0;
    }
    true
}

// ---- Into the frame's list ----------------------------------------------------------------------------------------------------------------------

/// The frame's jobs, in the list the engine's function gets: a ring of so many pointers, where the next goes, the last one taken, how many there are, and
/// for each kind whether its jobs are for the recording threads.
const LEN: usize = 128;
const SLOTS: usize = 0x50;
const WRITE: usize = 0x450;
const READ: usize = 0x454;
const COUNT: usize = 0x458;
const FOR_THREADS: usize = 0x530;
/// The most jobs there may be with the parts: behind them there is an empty place for every thread.
const MOST: usize = 121;

/// Cuts the frame's jobs, where that can be. On the render thread, before the first one goes to a recording thread.
///
/// # Safety
/// `list` is the engine's list, which nobody else is at, or nought.
pub(super) unsafe fn cut(list: usize) {
    if list == 0 || GIVEN_UP.load(Relaxed) {
        return;
    }
    let base = BASE.load(Relaxed);
    if READY[0].load(Relaxed) {
        // SAFETY: by contract.
        unsafe { cut_one(list, (base + LIGHTING, 1), 0, &OURS[..3], base + LIGHTING_BODY) };
    }
    if READY[1].load(Relaxed) {
        // SAFETY: by contract.
        unsafe { cut_one(list, (base + WATER, 11), 1, &OURS[3..], base + WATER_BODY) };
    }
}

/// Puts `parts` behind the job with the function and the kind `of`, which becomes the first part. `true`: it did.
///
/// # Safety
/// See [`cut`].
unsafe fn cut_one(list: usize, of: (usize, u32), which: usize, parts: &[Part], body: usize) -> bool {
    let word = |at: usize| (list + at) as *mut u32;
    let slots = (list + SLOTS) as *mut usize;
    // SAFETY (all of it): the engine's list, by contract; the places in it are below `LEN`; its records are as `Job` has them.
    unsafe {
        let (write, read, count) = (word(WRITE).read() as usize, word(READ).read() as usize, word(COUNT).read() as usize);
        if count < 4 || count + parts.len() > MOST || read >= LEN || write >= LEN || (read + count) % LEN != write {
            return false;
        }
        let kinds = ((list + FOR_THREADS) as *const usize).read() as *const u32;
        if kinds.is_null() || kinds.add(of.1 as usize).read() == 0x8000_0000 {
            return false;
        }
        let slot = |k: usize| slots.add((read + 1 + k) % LEN);
        let job = |k: usize| slot(k).read() as *const Job;
        let ours = |j: *const Job| RECORDS_OF_OURS.iter().any(|r| r.address() == j as usize);
        let found = (0..count).find(|&k| {
            let j = job(k);
            !j.is_null() && !ours(j) && ((*j).function, (*j).kind) == of
        });
        let Some(at) = found else { return false };
        let first = job(at);
        // (The lighting waits for nothing. Should it, it is left whole: nobody would wait for the parts behind it.)
        if which == 0 && (*first).after != 0 {
            return false;
        }
        let mask = if which == 0 { Part::LIGHTING } else { Part::WATER };
        if !claim(mask) {
            return false;
        }
        if which == 0 {
            *held() = None;
            [Moment::Shared, Moment::Freed, Moment::Taken].iter().for_each(|&m| MOMENTS[m as usize].store(false, Release));
        } else {
            // (The engine counts such a word down below nought when what it stands for is done.)
            let done = (*first).after == 0 || (*((*first).after as *const AtomicI32)).load(Acquire) < 0;
            MOMENTS[Moment::WaterBegins as usize].store(done, Release);
        }
        for k in (at + 1..count).rev() {
            slot(k + parts.len()).write(slot(k).read());
        }
        for (n, &part) in parts.iter().enumerate() {
            let place = OURS.iter().position(|&p| p == part).expect("one of ours");
            let record = &RECORDS_OF_OURS[place];
            *record.0.get() = Job { after: 0, function: body, of: (*first).of, with: (*first).with, kind: of.1, rest: [0; 4] };
            slot(at + 1 + n).write(record.address());
        }
        CUT[which].store(first as usize, Release);
        word(WRITE).write(((write + parts.len()) % LEN) as u32);
        word(COUNT).write((count + parts.len()) as u32);
    }
    static SAID: [AtomicBool; 2] = [const { AtomicBool::new(false) }; 2];
    if !SAID[which].swap(true, Relaxed) {
        tracing::info!("the engine: {} is recorded in {} parts now (POLKA_LIGHTING_SPLIT)", ["the lighting", "the scene with the water"][which], parts.len() + 1);
    }
    true
}

/// The parts of a set are under way from now on, unless one of the frame before still is.
fn claim(parts: u32) -> bool {
    let free = UNDER_WAY.fetch_update(AcqRel, Acquire, |now| (now & parts == 0).then_some(now | parts));
    if let Err(now) = free {
        static TIMES: AtomicU64 = AtomicU64::new(0);
        let times = TIMES.fetch_add(1, Relaxed) + 1;
        if times == 1 || (times >= 64 && times.is_power_of_two()) {
            tracing::warn!("the engine: a frame's lighting is recorded whole, for parts of the last one are not done ({now:#x}), {times} times so far");
        }
    }
    free.is_ok()
}

// ---- On the recording threads ---------------------------------------------------------------------------------------------------------------------

/// The function at `rva`.
macro_rules! engines {
    ($rva:expr, $kind:ty) => {
        std::mem::transmute::<usize, $kind>(BASE.load(Relaxed) + $rva)
    };
}

/// In place of the engine's call that records a job on a recording thread.
extern "system" fn recorded(task: usize, context: usize, second: usize) -> u64 {
    // SAFETY: the engine's function, with its own arguments; a task begins with its job's record.
    let (record, engines) = unsafe {
        let engines = engines!(RECORDS.to(), extern "system" fn(usize, usize, usize) -> u64);
        (if task == 0 { 0 } else { (task as *const usize).read() }, engines)
    };
    let Some(part) = part_of(record) else { return engines(task, context, second) };
    match part {
        Part::First => {
            CUT[0].store(0, Release);
            came(Moment::Taken);
        }
        Part::Water => {
            CUT[1].store(0, Release);
            // (The engine has waited by now for what the job had to wait for.)
            came(Moment::WaterBegins);
        }
        Part::WaterSecond => wait_for(Moment::WaterBegins),
        _ => {}
    }
    PART.set(Some(part));
    let answer = engines(task, context, second);
    PART.set(None);
    // Whatever way it went: nobody is to wait for it any more.
    match part {
        Part::First => came(Moment::Freed),
        Part::Second => came(Moment::Shared),
        _ => {}
    }
    // The last of it: from here on the render thread may use the records anew.
    UNDER_WAY.fetch_and(!part.bit(), Release);
    answer
}

/// In place of the engine's function that takes back the record of a job: ours are not of its pool.
extern "system" fn free(pool: usize, record: usize) -> u64 {
    if RECORDS_OF_OURS.iter().any(|r| r.address() == record) {
        let block = thread_block();
        if block != 0 {
            // SAFETY: the word the function clears first.
            unsafe { ((block + THREADS_JOB) as *mut usize).write(0) };
        }
        return 0;
    }
    // SAFETY: the function as it was, with its own arguments.
    let engines: extern "system" fn(usize, usize) -> u64 = unsafe { std::mem::transmute(FREES.load(Acquire)) };
    engines(pool, record)
}

/// The viewport the lighting changes as it goes, and one for each part.
const VIEWPORT_LEN: usize = 0x730;
#[repr(align(64))]
struct Viewport(UnsafeCell<[u8; VIEWPORT_LEN]>);

// SAFETY: each part has its own, and one thread records a part.
unsafe impl Sync for Viewport {}
static VIEWPORTS: [Viewport; 4] = [const { Viewport(UnsafeCell::new([0; VIEWPORT_LEN])) }; 4];

/// The viewport for this part in place of the engine's; nought: the engine's.
extern "C" fn own_viewport(engines: usize) -> usize {
    let n = match PART.get() {
        Some(part @ (Part::First | Part::Second | Part::Third | Part::Fourth)) if engines != 0 => part as usize - 1,
        _ => return 0,
    };
    let own = VIEWPORTS[n].0.get();
    // SAFETY: nobody writes the engine's while its parts are recorded, for each has a copy; and this one is this thread's.
    unsafe { std::ptr::copy_nonoverlapping(engines as *const u8, own.cast(), VIEWPORT_LEN) };
    own as usize
}

/// Binds one of [`OWN_CONSTANTS`], as the engine does where it is bound first.
///
/// # Safety
/// `context` is the calling thread's.
unsafe fn bind_own(context: usize, (number, block): (usize, usize)) {
    let base = BASE.load(Relaxed);
    // SAFETY (all of it): by contract; the places in a context are the engine's own.
    unsafe {
        let number = u32::from(((base + number) as *const u16).read());
        let place = (number >> 2) as usize;
        if number == 0 || place >= CONSTANTS_MOST {
            return;
        }
        let there = (context + CONSTANTS + place * 8) as *mut u64;
        if there.read() != (base + block) as u64 {
            there.write((base + block) as u64);
            let new = (context + NEW) as *mut u64;
            new.write(new.read() | 0x1000 << (number & 3));
            engines!(NOW, extern "system" fn(usize, u32, usize))(context, number, 0);
            ((context + CONSTANTS_WORDS + place * 2) as *mut u16).write(0);
        }
    }
}

/// Binds what is bound at the beginning of a part that is not the first. `rest`: what the second part binds itself too.
///
/// # Safety
/// `context` is the calling thread's or nought.
unsafe fn bind(context: usize, rest: bool) {
    // SAFETY: by contract; functions of the engine's that set something in the thread's context and nothing else.
    unsafe {
        if context != 0 {
            engines!(BIND_SURFACES, extern "system" fn(usize))(context);
            OWN_CONSTANTS.iter().for_each(|&c| bind_own(context, c));
        }
        if rest {
            engines!(BIND_DEPTH, extern "system" fn())();
            BIND_CONSTANTS.iter().for_each(|&f| engines!(f, extern "system" fn())());
        }
    }
}

/// Whether there are rays to trace, as the first part finds out for the second, from the pointer at `at`.
///
/// # Safety
/// It is the engine's.
unsafe fn second_has_rays(at: *const usize) -> bool {
    // SAFETY: by contract.
    unsafe {
        let p = at.read();
        p != 0 && ((p + 0x248) as *const u64).read() != 0 && ((p + 8) as *const u32).read() != 0
    }
}

/// At the marker 0x3f of the lighting, behind what every part needs: a part that is not the first goes to where it begins. Nought: on as ever. `this`: the
/// job's object; `rdi`: the register there and at the beginning of the part.
extern "C" fn at_the_start(this: usize, rdi: *mut usize) -> usize {
    let base = BASE.load(Relaxed);
    let part = PART.get();
    let begins = match part {
        Some(Part::Second) => SECOND,
        Some(Part::Third) => THIRD,
        Some(Part::Fourth) => FOURTH,
        _ => return 0,
    };
    let second = part == Some(Part::Second);
    let block = thread_block();
    // SAFETY (all of it): the engine's thread, whose block the function's start has made; what is written there the parts before write in theirs.
    unsafe {
        // The depth is copied: the first part does it, whose list the card runs first.
        ((block + 0x973) as *mut u8).write(1);
        ((block + 0x974) as *mut u32).write_unaligned(0);
        if !second {
            // What the second part leaves of the reflections' rays.
            ((block + 0x9A0) as *mut u32).write_unaligned(0);
            ((block + 0x9A4) as *mut u8).write(1);
            ((block + 0x9A5) as *mut u8).write(0);
        }
        bind(((block + CONTEXT) as *const usize).read(), !second);
        rdi.write(if second { second_has_rays((base + RAYS) as *const usize).into() } else { this });
    }
    base + begins
}

/// Where the second part begins the first is done.
extern "C" fn at_the_second(_: usize, _: *mut usize) -> usize {
    if PART.get() == Some(Part::First) { BASE.load(Relaxed) + LIGHTING_OUT } else { 0 }
}

/// At the marker 0x49 the second part is done.
extern "C" fn at_the_third(_: usize, _: *mut usize) -> usize {
    if PART.get() != Some(Part::Second) {
        return 0;
    }
    came(Moment::Shared);
    BASE.load(Relaxed) + LIGHTING_OUT
}

/// Before the targets are taken for the lights the third part is done, and the fourth waits until it may.
extern "C" fn at_the_fourth(_: usize, _: *mut usize) -> usize {
    match PART.get() {
        Some(Part::Third) => BASE.load(Relaxed) + LIGHTING_OUT,
        Some(Part::Fourth) => {
            wait_for(Moment::Shared);
            if !wait_until_freed(Duration::from_millis(100)) && !GIVEN_UP.swap(true, Relaxed) {
                tracing::warn!("the engine: no thread took the first part of the lighting: nothing is cut any more (POLKA_LIGHTING_SPLIT)");
            }
            0
        }
        _ => 0,
    }
}

/// In place of the marker 0x47: the second part is done with what others read.
extern "system" fn at_47(context: usize, marker: u32) -> u64 {
    if PART.get() == Some(Part::Second) {
        came(Moment::Shared);
    }
    // SAFETY: the function this call was to.
    unsafe { engines!(AT_47.to(), extern "system" fn(usize, u32) -> u64)(context, marker) }
}

/// The weights of a mirror's filter, as the second part uploaded them: the number of their block, and they.
type Weights = (u32, [u8; 48]);
static WEIGHTS: Mutex<Option<Weights>> = Mutex::new(None);

fn held() -> MutexGuard<'static, Option<Weights>> {
    WEIGHTS.lock().unwrap_or_else(PoisonError::into_inner)
}

type Upload = extern "system" fn(usize, u32, *const u8, usize) -> usize;

/// In place of the upload of these weights.
extern "system" fn weights_uploaded(context: usize, number: u32, bytes: *const u8, len: usize) -> usize {
    if PART.get() == Some(Part::Second) && len == 48 && !bytes.is_null() && number != 0 && ((number >> 2) as usize) < CONSTANTS_MOST {
        // SAFETY: as many bytes as the caller says, which has just written them.
        *held() = Some((number, unsafe { bytes.cast::<[u8; 48]>().read_unaligned() }));
    }
    // SAFETY: the function this call was to, with its own arguments.
    unsafe { engines!(UPLOAD, Upload)(context, number, bytes, len) }
}

/// In place of what comes before a mirror's resolve: the third part waits for the setup, and uploads the weights into its own context.
extern "system" fn mirror_resolves(a: usize, b: usize, c: usize, d: usize) -> u64 {
    if PART.get() == Some(Part::Third) {
        wait_for(Moment::Shared);
        let weights = held().take();
        // SAFETY: the calling thread's context; the functions the setup calls, with the same arguments.
        unsafe {
            let context = ((thread_block() + CONTEXT) as *const usize).read();
            if context != 0
                && let Some((number, bytes)) = weights
            {
                let at = engines!(UPLOAD, Upload)(context, number, bytes.as_ptr(), bytes.len());
                engines!(NOW, extern "system" fn(usize, u32, usize))(context, number, at);
                ((context + CONSTANTS_WORDS + (number >> 2) as usize * 2) as *mut u16).write(0);
            }
        }
    }
    // SAFETY: the function this call was to, with its own arguments.
    unsafe { engines!(MIRROR_RESOLVE.to(), extern "system" fn(usize, usize, usize, usize) -> u64)(a, b, c, d) }
}

/// In place of the light for what the rays of reflections found: the third part waits until the second has bound the table it binds.
extern "system" fn reflections_light() -> u64 {
    if PART.get() == Some(Part::Third) {
        wait_for(Moment::Shared);
    }
    // SAFETY: the function this call was to.
    unsafe { engines!(REFLECTIONS_LIGHT.to(), extern "system" fn() -> u64)() }
}

/// At the marker 0x58 of the other job: its second part goes to where it begins. `rdi`: the job's object is in it.
extern "C" fn water_starts(_: usize, rdi: *mut usize) -> usize {
    if PART.get() != Some(Part::WaterSecond) {
        return 0;
    }
    let block = thread_block();
    // SAFETY (all of it): as in `at_the_start`; the viewports of the job's object are one for each thread.
    unsafe {
        let context = ((block + CONTEXT) as *const usize).read();
        let thread = usize::from(((block + NUMBER) as *const u8).read());
        if context != 0 {
            engines!(BIND_SURFACES, extern "system" fn(usize))(context);
            OWN_CONSTANTS.iter().for_each(|&c| bind_own(context, c));
        }
        engines!(SET_VIEWPORT, extern "system" fn(usize))(rdi.read() + 0x7C0 + thread * VIEWPORT_LEN);
        engines!(BIND_COLOURS, extern "system" fn(u32))(0);
        bind(0, true);
        if context != 0 {
            let view = engines!(COLOURS, extern "system" fn() -> usize)();
            let kinds = ((BASE.load(Relaxed) + KINDS_NOTED) as *const u16).read();
            ask_for_colours(context, view, kinds, engines!(NOTE, Note));
        }
    }
    BASE.load(Relaxed) + WATER_SECOND
}

type Note = extern "system" fn(usize, u8, usize, *const u8, u16);

/// Notes in this part's list that shaders write the scene's colours, as the engine does further on: the sky in the list before does so without a note.
///
/// # Safety
/// `context` is the calling thread's, and `view` nought or one of the engine's.
unsafe fn ask_for_colours(context: usize, view: usize, kinds: u16, note: Note) {
    if view == 0 {
        return;
    }
    // SAFETY (all of it): by contract; read as the engine's own code does (`WATERS_CODE`).
    unsafe {
        let texture = ((view + 8) as *const usize).read();
        if texture == 0 || ((texture + 0x12) as *const u16).read().wrapping_sub(1) >= kinds {
            return;
        }
        let mut range = [0u8; 8];
        std::ptr::copy_nonoverlapping((view + 0x12) as *const u8, range.as_mut_ptr(), 6);
        ((context + 0x1_21A4) as *mut u8).write(1);
        note(context, 1, texture, range.as_ptr(), 0x105);
    }
}

/// At the marker 0x6d the first part of that job is done: its pass ends, and it leaves by the function's own way out.
extern "C" fn water_ends(_: usize, _: *mut usize) -> usize {
    if PART.get() != Some(Part::Water) {
        return 0;
    }
    // SAFETY: the calling thread's context, and the byte the engine's own end of a pass clears.
    unsafe {
        let context = ((thread_block() + CONTEXT) as *const usize).read();
        if context != 0 {
            let open = (context + 0x1_237C) as *mut u8;
            if open.read() == 1 {
                open.write(0);
            }
        }
    }
    BASE.load(Relaxed) + WATER_OUT
}

// ---- In the engine's code -------------------------------------------------------------------------------------------------------------------------

/// In place of the call that sets the lighting's viewport: this part's copy, also where the function keeps which it is (`[rsp+98h]` before the call).
#[unsafe(naked)]
unsafe extern "C" fn viewport_set() {
    core::arch::naked_asm!(
        "push rcx",
        "sub rsp, 0x20",
        "call {own}",
        "add rsp, 0x20",
        "pop rcx",
        "test rax, rax",
        "jz 2f",
        "mov rcx, rax",
        "mov [rsp + 0xa0], rax",
        "2:",
        "jmp qword ptr [rip + {engines}]",
        own = sym own_viewport,
        engines = sym SET_VIEWPORT_AT,
    )
}

static SET_VIEWPORT_AT: AtomicUsize = AtomicUsize::new(0);

/// A piece of code the engine jumps to where it had a call, so that no address to come back to is on any stack: `ask` says where this part goes on. Nought:
/// the call is made as it was, and the engine goes on behind it.
macro_rules! border {
    ($name:ident, $ask:path, $to:ident, $behind:ident) => {
        /// Where the call went, and where the engine goes on.
        static $to: AtomicUsize = AtomicUsize::new(0);
        static $behind: AtomicUsize = AtomicUsize::new(0);

        #[unsafe(naked)]
        unsafe extern "C" fn $name() {
            core::arch::naked_asm!(
                // (The stack is a multiple of 16 where the engine calls.)
                "push rcx",
                "push rdx",
                "push r8",
                "push r9",
                "sub rsp, 0x70",
                "movups [rsp + 0x20], xmm0",
                "movups [rsp + 0x30], xmm1",
                "movups [rsp + 0x40], xmm2",
                "movups [rsp + 0x50], xmm3",
                "mov [rsp + 0x60], rdi",
                "mov rcx, rbx",
                "lea rdx, [rsp + 0x60]",
                "call {ask}",
                "movups xmm0, [rsp + 0x20]",
                "movups xmm1, [rsp + 0x30]",
                "movups xmm2, [rsp + 0x40]",
                "movups xmm3, [rsp + 0x50]",
                "mov rdi, [rsp + 0x60]",
                "add rsp, 0x70",
                "pop r9",
                "pop r8",
                "pop rdx",
                "pop rcx",
                "test rax, rax",
                "jnz 2f",
                "call qword ptr [rip + {to}]",
                "jmp qword ptr [rip + {behind}]",
                "2:",
                "jmp rax",
                ask = sym $ask,
                to = sym $to,
                behind = sym $behind,
            )
        }
    };
}

border!(border_start, at_the_start, START_TO, START_BEHIND);
border!(border_second, at_the_second, SECOND_TO, SECOND_BEHIND);
border!(border_third, at_the_third, THIRD_TO, THIRD_BEHIND);
border!(border_fourth, at_the_fourth, FOURTH_TO, FOURTH_BEHIND);
border!(border_water_start, water_starts, WATER_START_TO, WATER_START_BEHIND);
border!(border_water_end, water_ends, WATER_END_TO, WATER_END_BEHIND);

/// What stands in the place of a call.
enum By {
    /// Another function, called.
    Call(usize),
    /// One of the borders, jumped to: that, where it finds what the call was to, and what is behind it.
    Jump(usize, &'static AtomicUsize, &'static AtomicUsize),
}

impl By {
    fn border(code: unsafe extern "C" fn(), to: &'static AtomicUsize, behind: &'static AtomicUsize) -> By {
        By::Jump(code as *const () as usize, to, behind)
    }
}

/// Whether the engine has `was` at `rva`.
///
/// # Safety
/// The program is mapped at `base`.
unsafe fn has(base: usize, rva: usize, was: &[u8]) -> Result<(), String> {
    // SAFETY: by contract.
    let now = unsafe { std::slice::from_raw_parts((base + rva) as *const u8, was.len()) };
    if now == was { Ok(()) } else { Err(format!("other code at +{rva:#x}: {now:02x?}")) }
}

/// All of these calls get what stands beside them, or none does.
///
/// # Safety
/// The program of this build is mapped at `base` and nothing of it runs yet; what stands in for a call does what it did.
unsafe fn place(base: usize, calls: &[(&Call, By)]) -> Result<(), String> {
    // SAFETY (all of it): by contract; the bytes are compared, and each is one instruction that nothing jumps into.
    unsafe {
        for (call, _) in calls {
            has(base, call.rva, &call.bytes)?;
        }
        for (n, (call, by)) in calls.iter().enumerate() {
            let at = base + call.rva;
            let placed: Result<(), DetourError> = match by {
                By::Call(ours) => darner_loader::call_site(at, &call.bytes, *ours),
                By::Jump(ours, to, behind) => {
                    to.store(base + call.to(), Release);
                    behind.store(at + 5, Release);
                    darner_loader::replace(at, &call.bytes, *ours)
                }
            };
            let Err(why) = placed else { continue };
            for (call, _) in &calls[..n] {
                let at = base + call.rva;
                let now = (at as *const [u8; 5]).read_unaligned();
                if let Err(why) = darner_loader::patch(at, &now, &call.bytes) {
                    // (What stands there then does what the call did, for no job is ever cut.)
                    tracing::error!("the engine: the call at +{:#x} could not be put back: {why}", call.rva);
                }
            }
            return Err(format!("the call at +{:#x}: {why}", call.rva));
        }
    }
    Ok(())
}

/// Whether anybody asked for it.
pub(super) fn wanted() -> bool {
    std::env::var("POLKA_LIGHTING_SPLIT").is_ok_and(|v| v.trim() == "1")
}

/// Before the title runs, and behind the hook for its own function that starts the recording. What does not fit stays whole.
pub(super) fn install(base: usize) {
    if !wanted() {
        return;
    }
    if let Err(why) = try_to_install(base) {
        tracing::warn!("the engine: its lighting is recorded in one part: {why}");
    }
}

fn try_to_install(base: usize) -> Result<(), String> {
    if !super::threads::phases_hooked() {
        return Err("there are no more recording threads than the engine's own".into());
    }
    if darner_loader::title_tls_index().is_none() {
        return Err("where the engine's threads have their own data is not known".into());
    }
    // SAFETY: the program of this build at `base`, none of which runs yet.
    unsafe { fit(base) }
}

/// # Safety
/// The program of this build is mapped at `base` and nothing of it runs yet.
unsafe fn fit(base: usize) -> Result<(), String> {
    let function = |f: usize| By::Call(f);
    BASE.store(base, Release);
    SET_VIEWPORT_AT.store(base + SET_VIEWPORT, Release);
    // SAFETY (all of it): by contract.
    unsafe {
        let lighting = || {
            LIGHTINGS_CODE.iter().try_for_each(|&(rva, was)| has(base, rva, was))?;
            has(base, THIRD, &THIRDS_LOAD)?;
            let load = ((base + THIRD + THIRDS_LOAD.len()) as *const [u8; 9]).read_unaligned();
            // (As it was, or the loader's call with a long no-op behind it.)
            if load != THREADS_BLOCKS && !(load[0] == 0xE8 && load[5..] == [0x0F, 0x1F, 0x40, 0x00]) {
                return Err(format!("other code at +{THIRD:#x}: {load:02x?}"));
            }
            Ok(())
        };
        let water = || WATERS_CODE.iter().try_for_each(|&(rva, was)| has(base, rva, was));
        lighting()?;
        has(base, FREE + 0x23, &[0x48, 0xC7, 0x80, 0xE8, 0x10, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])?;
        place(base, &[(&RECORDS, function(recorded as *const () as usize))])?;
        darner_loader::detour(base + FREE, &FREE_ENTRY, &[], free as *const () as usize, &FREES).map_err(|e| format!("a record given back, +{FREE:#x}: {e}"))?;
        place(
            base,
            &[
                (&VIEWPORT, function(viewport_set as *const () as usize)),
                (&AT_3F, By::border(border_start, &START_TO, &START_BEHIND)),
                (&AT_SECOND, By::border(border_second, &SECOND_TO, &SECOND_BEHIND)),
                (&MIRROR_WEIGHTS, function(weights_uploaded as *const () as usize)),
                (&AT_47, function(at_47 as *const () as usize)),
                (&AT_49, By::border(border_third, &THIRD_TO, &THIRD_BEHIND)),
                (&MIRROR_RESOLVE, function(mirror_resolves as *const () as usize)),
                (&REFLECTIONS_LIGHT, function(reflections_light as *const () as usize)),
                (&TARGETS_TAKEN, By::border(border_fourth, &FOURTH_TO, &FOURTH_BEHIND)),
            ],
        )?;
        READY[0].store(true, Release);
        let waters = water().and_then(|()| {
            place(
                base,
                &[(&AT_58, By::border(border_water_start, &WATER_START_TO, &WATER_START_BEHIND)), (&AT_6D, By::border(border_water_end, &WATER_END_TO, &WATER_END_BEHIND))],
            )
        });
        match waters {
            Ok(()) => READY[1].store(true, Release),
            Err(why) => tracing::warn!("the engine: the scene with the water is recorded in one part: {why}"),
        }
    }
    tracing::info!("the engine: the lighting is recorded by four threads (POLKA_LIGHTING_SPLIT; not played yet: 0 or nothing if the picture is wrong)");
    Ok(())
}

#[cfg(test)]
#[path = "lighting_split_tests.rs"]
mod tests;
