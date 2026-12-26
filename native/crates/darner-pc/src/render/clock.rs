//! The card's time of our lists, by what they do (`DARNER_PC_RENDER_TIMES`: 1 by programs of dispatches and by targets of draws, 2 by programs of
//! draws too). `DARNER_PC_RENDER_TIMES_NAMED=<n>`: so many kinds are named.
//!
//! Without that switch one frame of the world every few seconds has the clock ([`frame_ends`]), and a line in the log tells of several of those together:
//! what a frame went to on the player's card in the player's game. In all other frames nothing of it is done. `POLKA_CARD_TIMES=<seconds>` says how often,
//! 0 never.
//!
//! Beside the log, in `<log>.frames.csv`, is what the card did in one frame of [`TOGETHER`] in the order it did it ([`write_down`]): what runs beside
//! what, and what waits for what, is not to be seen in sums.
//!
//! Of draws it also says how many there were, how many in the form that leaves out pixels of each four, how many by mesh programs, how often another pipeline
//! was set, and the pixel programs most of them have.
//!
//! A list takes a timestamp of the card's wherever the kind of its work changes, and one at its end. When the card is through with it
//! ([`super::submit`] knows), the time between two of them is added to what the work was. Nothing waits for a timestamp. Work of two kinds that
//! overlaps on the card counts for the later one, and a queue's time holds whatever the other queue's work took from it.
//!
//! A list that has no timestamp left gives the rest of its time to the last kind that got one. Both reports end with those kinds: how much work came behind
//! them without a mark, and how much time they have because of it.
use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, MutexGuard, OnceLock};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;

use super::given::Given;
use super::recorder::Open;
use super::switched;
use crate::d3d::err;

/// Timestamps of a list at most: what comes behind the last but one counts for the kind before. (With 64, long lists of dispatches gave their second half
/// to one program, and the structures for rays had no line.)
const MARKS: usize = 512;
/// Lists that have some, by their number; and while only some frames are looked at. The last place is for the list of [`super::screen`].
const LISTS: usize = 2048;
const FEW_LISTS: usize = 1024;
/// So many of those frames make a line, and so many kinds it names.
const TOGETHER: u64 = 6;
const LONGEST: usize = 60;
/// The same while a switch is on trial, when one frame of fourteen is looked at.
const ON_TRIAL: u64 = 60;
/// The seconds from one to the next.
const EVERY: u64 = 5;
/// So many frames of a run are written down in their order.
const WRITTEN: u64 = 40;
/// After so many more frames the card is through with one.
const THROUGH: u32 = 12;
/// Pixel programs that are named of a kind of draws.
const PIXELS: usize = 3;
/// Kinds a report names, on the graphics queue and on the compute queue.
const NAMED: [usize; 2] = [36, 14];

/// The end of a list: what goes back to its layout between lists.
pub(crate) const HOME: u64 = 1;
pub(crate) const COPIES: u64 = 2;
pub(crate) const CLEARS: u64 = 3;
pub(crate) const ASIDE: u64 = 4;
pub(crate) const STRUCTURES: u64 = 5;
/// The upscaler, the one that takes the noise out of traced light too, neural rendering, generated pictures; and what is copied for the window.
pub(crate) const UPSCALER: u64 = 6;
pub(crate) const RAYS: u64 = 10;
pub(crate) const NEURAL: u64 = 7;
pub(crate) const BETWEEN: u64 = 8;
pub(crate) const FOR_THE_WINDOW: u64 = 9;

pub(crate) struct Clock {
    heap: ID3D12QueryHeap,
    answers: ID3D12Resource,
    /// The answers, for the processor.
    seen: usize,
    /// Ticks of a millisecond.
    rate: f64,
    lists: usize,
    /// Only some frames are looked at.
    some: bool,
    sums: Mutex<Sums>,
    names: Mutex<HashMap<u64, String>>,
    /// The list of [`super::screen`] that is on its way: its fence, the value it signals, its marks.
    screen: Mutex<Option<(ID3D12Fence, u64, Vec<u64>, usize)>>,
    /// Of each list since its first mark: how often work was of the kind before it, and how often there was no mark left for it.
    unmarked: Vec<[AtomicU32; 2]>,
}

/// One draw, as far as the report tells of it.
pub(crate) struct Draw {
    /// By the form that leaves out pixels of each four; by a mesh program; another pipeline was set for it.
    pub(crate) masked: bool,
    pub(crate) mesh: bool,
    pub(crate) another: bool,
    pub(crate) pixel: Option<u64>,
}

/// The draws of a kind.
#[derive(Default)]
struct Drawn {
    draws: u64,
    masked: u64,
    meshes: u64,
    others: u64,
    pixels: HashMap<Option<u64>, u64>,
}

impl Drawn {
    fn join(&mut self, other: Drawn) {
        self.draws += other.draws;
        self.masked += other.masked;
        self.meshes += other.meshes;
        self.others += other.others;
        for (pixel, n) in other.pixels {
            *self.pixels.entry(pixel).or_default() += n;
        }
    }

    /// For the report, per frame of so many.
    fn says(&self, frames: f64) -> String {
        let per = |n: u64| n as f64 / frames;
        let mut pixels: Vec<_> = self.pixels.iter().map(|(p, n)| (*n, *p)).collect();
        pixels.sort_unstable_by_key(|&(n, p)| (std::cmp::Reverse(n), p));
        let named: Vec<String> = pixels.iter().take(PIXELS).map(|&(n, p)| format!("{:.0} by {}", per(n), p.map_or("no pixel program".into(), |p| format!("ps={p:016x}")))).collect();
        format!(
            " ({:.0} draws, {:.0} leave out pixels, {:.0} by mesh programs, {:.0} with another pipeline; {})",
            per(self.draws),
            per(self.masked),
            per(self.meshes),
            per(self.others),
            named.join(", ")
        )
    }
}

/// The draws of a list by the kinds of their work, and what else it gives the card to do.
#[derive(Default)]
pub(crate) struct Passes {
    kinds: HashMap<u64, Drawn>,
    pub(super) given: Given,
}

impl Passes {
    pub(crate) fn add(&mut self, kind: u64, draw: Draw) {
        let d = self.kinds.entry(kind).or_default();
        d.draws += 1;
        d.masked += u64::from(draw.masked);
        d.meshes += u64::from(draw.mesh);
        d.others += u64::from(draw.another);
        *d.pixels.entry(draw.pixel).or_default() += 1;
    }
}

/// Since the last report.
#[derive(Default)]
struct Sums {
    frames: u64,
    queues: [Queue; 2],
    /// Ticks and stretches of a kind, by queue.
    kinds: HashMap<(usize, u64), (u64, u64)>,
    /// The draws of those that draw.
    drawn: HashMap<u64, Drawn>,
    given: Given,
    /// Lists beyond [`Clock::lists`].
    without: u64,
    /// Work that needed no mark: it was of the kind before it.
    equal: u64,
    /// Lists that ran out of marks, by queue and the last kind that got one.
    beyond: HashMap<(usize, u64), Beyond>,
    /// Of the frame that is looked at: where each list begins and ends, by queue.
    spans: [Vec<(u64, u64)>; 2],
    /// Of several of those: ticks the queues worked, and from the first list's beginning to the last one's end.
    worked: [[u64; 2]; 2],
    /// Of the first of those: each stretch of work.
    order: Vec<Stretch>,
}

/// What came behind the last mark of lists that ran out of them.
#[derive(Default)]
struct Beyond {
    lists: u64,
    /// Calls for a mark that got none.
    works: u64,
    /// From the last mark to the list's end.
    ticks: u64,
}

impl Sums {
    /// For the end of a report, per frame.
    fn says_unmarked(&self, names: &HashMap<u64, String>, ms: impl Fn(u64) -> f64) -> String {
        let frames = self.frames.max(1) as f64;
        let mut text = format!("; {:.0} times work was of the kind before it; lists that ran out of marks:", self.equal as f64 / frames);
        if self.beyond.is_empty() {
            text.push_str(" none");
        }
        let mut beyond: Vec<_> = self.beyond.iter().collect();
        beyond.sort_by_key(|(_, b)| std::cmp::Reverse(b.ticks));
        for (n, (&(queue, kind), b)) in beyond.into_iter().enumerate() {
            text.push_str(&format!(
                "{} {} on the {} queue, {:.0} works a frame without a mark behind {}, which has {:.2} ms with them",
                if n == 0 { "" } else { "," },
                b.lists,
                ["graphics", "compute"][queue],
                b.works as f64 / frames,
                names.get(&kind).map_or("?", |n| n.as_str()),
                ms(b.ticks),
            ));
        }
        text
    }
}

/// Work of one kind in one list, by the card's clock.
struct Stretch {
    from: u64,
    to: u64,
    queue: usize,
    list: usize,
    kind: u64,
}

#[derive(Default, Clone, Copy)]
struct Queue {
    first: u64,
    last: u64,
    busy: u64,
    lists: u64,
}

fn lock<T>(m: &Mutex<T>) -> MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

impl Clock {
    pub(crate) fn new(device: &ID3D12Device, some: bool) -> Result<Clock, String> {
        let lists = if some { FEW_LISTS } else { LISTS };
        let count = (MARKS * lists) as u32;
        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_READBACK, ..Default::default() };
        let desc = super::space::buffer_desc(u64::from(count) * 8, D3D12_RESOURCE_FLAG_NONE);
        // SAFETY: plain creations; the descriptions live for the calls. The buffer stays mapped as long as it lives.
        unsafe {
            let queue: ID3D12CommandQueue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC::default()).map_err(err("a queue to ask"))?;
            let rate = queue.GetTimestampFrequency().map_err(err("the card's clock"))? as f64 / 1000.0;
            let mut marks: Option<ID3D12QueryHeap> = None;
            let of = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: count, NodeMask: 0 };
            device.CreateQueryHeap(&of, &mut marks).map_err(err("timestamps"))?;
            let mut answers: Option<ID3D12Resource> = None;
            device
                .CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COPY_DEST, None, &mut answers)
                .map_err(err("room for timestamps"))?;
            let (heap, answers) = (marks.ok_or("no timestamps")?, answers.ok_or("no room for timestamps")?);
            let mut seen = std::ptr::null_mut();
            answers.Map(0, None, Some(&mut seen)).map_err(err("timestamps for the processor"))?;
            Ok(Clock {
                heap,
                answers,
                seen: seen as usize,
                rate,
                lists,
                some,
                sums: Mutex::default(),
                names: Mutex::default(),
                screen: Mutex::default(),
                unmarked: (0..lists).map(|_| Default::default()).collect(),
            })
        }
    }

    /// What is recorded from here on is work of this kind; `name` says what that is, the first time.
    pub(crate) fn mark(&self, open: &mut Open, kind: u64, name: impl FnOnce() -> String) {
        if open.number < self.lists - 1 {
            self.marks(&open.list, open.number, &mut open.marks, kind, name);
        }
    }

    fn marks(&self, list: &ID3D12GraphicsCommandList7, number: usize, marks: &mut Vec<u64>, kind: u64, name: impl FnOnce() -> String) {
        let [equal, beyond] = &self.unmarked[number];
        if marks.is_empty() {
            // (What a list before it left that never ran.)
            equal.store(0, Relaxed);
            beyond.store(0, Relaxed);
        }
        let same = marks.last() == Some(&kind);
        if marks.len() >= MARKS - 1 || same {
            // (Behind work without a mark, the same kind as the last mark's is not the kind before it.)
            let of = if same && beyond.load(Relaxed) == 0 { equal } else { beyond };
            of.fetch_add(1, Relaxed);
            return;
        }
        // SAFETY: a list that is open; a place of its own in the heap.
        unsafe { list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, (number * MARKS + marks.len()) as u32) };
        marks.push(kind);
        lock(&self.names).entry(kind).or_insert_with(name);
    }

    /// The list is closed next.
    pub(crate) fn close(&self, open: &mut Open) {
        self.closes(&open.list, open.number, &open.marks);
        let Passes { kinds, given } = std::mem::take(&mut open.drawn);
        let mut s = lock(&self.sums);
        for (kind, drawn) in kinds {
            s.drawn.entry(kind).or_default().join(drawn);
        }
        s.given.join(given);
    }

    fn closes(&self, list: &ID3D12GraphicsCommandList7, number: usize, marks: &[u64]) {
        if marks.is_empty() {
            return;
        }
        let first = (number * MARKS) as u32;
        let count = marks.len() as u32;
        // SAFETY: as above; the answers have a place for each.
        unsafe {
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, first + count);
            list.ResolveQueryData(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, first, count + 1, &self.answers, u64::from(first) * 8);
        }
    }

    /// The card is through with list `number`, which ran on `queue` behind those that were told of before.
    pub(crate) fn landed(&self, queue: usize, number: usize, marks: &[u64]) {
        let mut s = lock(&self.sums);
        if number >= self.lists || marks.is_empty() {
            s.without += 1;
            return;
        }
        // SAFETY: the answers of this list, which the card has written: its list is through, and is not used again before this call is.
        let at = unsafe { std::slice::from_raw_parts((self.seen as *const u64).add(number * MARKS), marks.len() + 1) };
        for (i, &kind) in marks.iter().enumerate() {
            let k = s.kinds.entry((queue, kind)).or_default();
            k.0 += at[i + 1].saturating_sub(at[i]);
            k.1 += 1;
        }
        let [equal, beyond] = self.unmarked[number].each_ref().map(|n| u64::from(n.swap(0, Relaxed)));
        s.equal += equal;
        if beyond > 0 {
            let last = marks.len() - 1;
            let b = s.beyond.entry((queue, marks[last])).or_default();
            b.lists += 1;
            b.works += beyond;
            b.ticks += at[last + 1].saturating_sub(at[last]);
        }
        let (from, to) = (at[0], at[marks.len()]);
        if self.some && s.frames == 0 {
            s.order.extend(marks.iter().enumerate().map(|(i, &kind)| Stretch { from: at[i], to: at[i + 1], queue, list: number, kind }));
        }
        if self.some {
            s.spans[queue].push((from, to));
            return;
        }
        let q = &mut s.queues[queue];
        if q.lists == 0 {
            (q.first, q.last) = (from, from);
        }
        q.lists += 1;
        q.busy += to.saturating_sub(from.max(q.last));
        q.last = q.last.max(to);
    }

    pub(crate) fn frame(&self) {
        lock(&self.sums).frames += 1;
    }

    /// The card is through with the frame that was looked at.
    fn looked_at(&self, side: Option<bool>) {
        if let Some((fence, signal, marks, queue)) = lock(&self.screen).take() {
            // SAFETY: a plain query. (If the card has not come so far there is nothing to be read.)
            if unsafe { fence.GetCompletedValue() } >= signal {
                self.landed(queue, self.lists - 1, &marks);
            }
        }
        let s = &mut *lock(&self.sums);
        s.frames += 1;
        let order = std::mem::take(&mut s.order);
        if !order.is_empty() {
            self.write_down(order);
        }
        for (n, (spans, worked)) in s.spans.iter_mut().zip(&mut s.worked).enumerate() {
            let [busy, all] = busy(spans);
            if let Some(side) = side.filter(|_| n == 0) {
                switched::card(side, busy as f64 / self.rate);
            }
            worked[0] += busy;
            worked[1] += all;
            spans.clear();
        }
    }

    /// Adds a frame's work to the file beside the log, in the order the card began it (on a thread of its own: the game waits for no disk).
    fn write_down(&self, mut order: Vec<Stretch>) {
        static FRAMES: AtomicU64 = AtomicU64::new(0);
        let Some(log) = std::env::var_os("DARNER_LOG_FILE") else { return };
        let frame = FRAMES.fetch_add(1, Relaxed);
        if frame >= WRITTEN {
            return;
        }
        order.sort_unstable_by_key(|s| (s.from, s.to));
        let first = order[0].from;
        let ms = |ticks: u64| ticks.saturating_sub(first) as f64 / self.rate;
        let names = lock(&self.names);
        let mut text = if frame == 0 { "frame,queue,list,from_ms,to_ms,work\n".to_owned() } else { String::new() };
        for s in &order {
            let name = names.get(&s.kind).map_or("?", |n| n.as_str()).replace('"', "'");
            text.push_str(&format!("{frame},{},{},{:.4},{:.4},\"{name}\"\n", ["graphics", "compute"][s.queue], s.list, ms(s.from), ms(s.to)));
        }
        let file = std::path::PathBuf::from(log).with_extension("frames.csv");
        let write = move || {
            let done = std::fs::OpenOptions::new().create(true).append(true).open(&file).and_then(|mut f| std::io::Write::write_all(&mut f, text.as_bytes()));
            if let Err(why) = done {
                tracing::warn!(%why, file = %file.display(), "PC renderer: the frame's work was not written down");
            }
        };
        if let Err(why) = std::thread::Builder::new().name("card-times".into()).spawn(write) {
            tracing::warn!(%why, "PC renderer: no thread to write down the frame's work");
        }
    }

    /// What the card was given to do since the last report, which has to come behind this: it begins the count of frames anew.
    pub(crate) fn given(&self) -> String {
        let mut s = lock(&self.sums);
        let given = std::mem::take(&mut s.given);
        given.says(s.frames, &lock(&self.names))
    }

    /// What several of them went to, per frame.
    fn few(&self) -> String {
        let s = std::mem::take(&mut *lock(&self.sums));
        let names = lock(&self.names);
        let ms = |ticks: u64| ticks as f64 / self.rate / s.frames.max(1) as f64;
        let of = |kind: u64| ms(s.kinds.iter().filter(|((_, k), _)| *k == kind).map(|(_, (ticks, _))| *ticks).sum());
        let [[graphics, all], [compute, _]] = s.worked;
        super::reflex::card_worked(ms(graphics), ms(all));
        let frames = s.frames.max(1) as f64;
        let mut every = Drawn::default();
        s.drawn.values().for_each(|d| every.join(Drawn { pixels: d.pixels.clone(), ..*d }));
        let mut text = format!(
            "the card's time per frame, of {} frames now and then: the graphics queue worked {:.2} ms of {:.2}, the compute queue {:.2} ms; DLSS {:.2} ms, Ray Reconstruction {:.2} ms, neural rendering {:.2} ms, frame generation {:.2} ms; the longest:",
            s.frames,
            ms(graphics),
            ms(all),
            ms(compute),
            of(UPSCALER),
            of(RAYS),
            of(NEURAL),
            of(BETWEEN),
        );
        text.insert_str(text.len() - "; the longest:".len(), &format!("; all draws together:{}", every.says(frames)));
        let mut kinds: Vec<_> = s.kinds.iter().map(|(&(queue, kind), &(ticks, times))| (ticks, times, queue, kind)).collect();
        kinds.sort_by_key(|k| std::cmp::Reverse(k.0));
        // (`POLKA_CLOCK_KINDS=<number>`: so many are named, for looking at the many small ones.)
        let longest = std::env::var("POLKA_CLOCK_KINDS").ok().and_then(|v| v.trim().parse::<usize>().ok()).unwrap_or(LONGEST);
        let others = &kinds[kinds.len().min(longest)..];
        let times: u64 = others.iter().map(|k| k.1).sum();
        let rest = format!(" | and {:.2} ms in {} more kinds ({:.0}x)", ms(others.iter().map(|k| k.0).sum()), others.len(), times as f64 / s.frames.max(1) as f64);
        for (ticks, times, queue, kind) in kinds.into_iter().take(longest) {
            let name = names.get(&kind).map_or("?", |n| n.as_str());
            text.push_str(&format!(" | {:.2} ms ({:.0}x{}) {name}", ms(ticks), times as f64 / s.frames.max(1) as f64, if queue == 1 { ", compute" } else { "" }));
            text.extend(s.drawn.get(&kind).map(|d| d.says(frames)));
        }
        text.push_str(&rest);
        text.push_str(&s.says_unmarked(&names, ms));
        text
    }

    /// The time since the last report, per frame.
    pub(crate) fn line(&self) -> String {
        let s = std::mem::take(&mut *lock(&self.sums));
        let names = lock(&self.names);
        let frames = s.frames.max(1) as f64;
        let ms = |ticks: u64| ticks as f64 / self.rate / frames;
        let mut text = format!("the card's time per frame over {} frames ({} lists had no clock):", s.frames, s.without);
        for (n, q) in s.queues.iter().enumerate() {
            let mut kinds: Vec<(u64, u64, u64)> = s.kinds.iter().filter(|((of, _), _)| *of == n).map(|((_, k), (t, c))| (*t, *c, *k)).collect();
            kinds.sort_by_key(|k| std::cmp::Reverse(k.0));
            let shown = kinds.len().min(named(n));
            text.push_str(&format!(
                " the {} queue worked {:.2} ms of {:.2} in {:.0} lists, {:.2} ms of it in {} kinds more than these:",
                ["graphics", "compute"][n],
                ms(q.busy),
                ms(q.last - q.first),
                q.lists as f64 / frames,
                ms(kinds[shown..].iter().map(|k| k.0).sum()),
                kinds.len() - shown,
            ));
            for (ticks, count, kind) in &kinds[..shown] {
                let name = names.get(kind).map_or("?", |n| n.as_str());
                text.push_str(&format!(" | {:.3} ms ({:.1}x) {name}", ms(*ticks), *count as f64 / frames));
                text.extend(s.drawn.get(kind).map(|d| d.says(frames)));
            }
            text.push(';');
        }
        text.push_str(s.says_unmarked(&names, ms).trim_start_matches(';'));
        text
    }
}

// SAFETY: D3D12 objects are free-threaded; a list's place among the answers is its own.
unsafe impl Send for Clock {}
// SAFETY: as above.
unsafe impl Sync for Clock {}

/// How long at least one of these goes on, and from the first beginning to the last end.
fn busy(spans: &mut [(u64, u64)]) -> [u64; 2] {
    spans.sort_unstable();
    let Some(&(first, _)) = spans.first() else { return [0; 2] };
    let (busy, last) = spans.iter().fold((0, first), |(busy, last), &(from, to)| (busy + to.saturating_sub(from.max(last)), last.max(to)));
    [busy, last - first]
}

static CLOCK: OnceLock<Option<Clock>> = OnceLock::new();
/// It runs now.
static RUNS: AtomicBool = AtomicBool::new(false);
/// The next list of [`super::screen`] is to have it.
static SCREEN: AtomicBool = AtomicBool::new(false);

/// 0: no clock is wanted.
pub(crate) fn wanted() -> u32 {
    static WANTED: OnceLock<u32> = OnceLock::new();
    *WANTED.get_or_init(|| std::env::var("DARNER_PC_RENDER_TIMES").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(0))
}

/// Kinds a report names of a queue.
fn named(queue: usize) -> usize {
    static ALL: OnceLock<Option<usize>> = OnceLock::new();
    ALL.get_or_init(|| std::env::var("DARNER_PC_RENDER_TIMES_NAMED").ok()?.trim().parse().ok()).unwrap_or(NAMED[queue])
}

/// The time from one frame that is looked at to the next; none: none is.
fn now_and_then() -> Option<Duration> {
    static TIME: OnceLock<Option<Duration>> = OnceLock::new();
    *TIME.get_or_init(|| {
        let seconds = std::env::var("POLKA_CARD_TIMES").ok().and_then(|v| v.trim().parse().ok()).unwrap_or(EVERY);
        (seconds > 0).then(|| Duration::from_secs(seconds))
    })
}

/// Starts the clock, if one is wanted.
pub(crate) fn start(device: &ID3D12Device) {
    CLOCK.get_or_init(|| {
        if wanted() == 0 && now_and_then().is_none() {
            return None;
        }
        Clock::new(device, wanted() == 0).inspect_err(|why| tracing::warn!(why, "PC renderer: no clock of the card's")).ok()
    });
    RUNS.store(wanted() > 0, Relaxed);
}

/// The clock, if it runs now.
#[inline]
pub(crate) fn running() -> Option<&'static Clock> {
    if RUNS.load(Relaxed) { CLOCK.get()?.as_ref() } else { None }
}

/// The clock for a list with these marks, whether it still runs or not.
#[inline]
pub(crate) fn of(marks: &[u64]) -> Option<&'static Clock> {
    if marks.is_empty() { running() } else { CLOCK.get()?.as_ref() }
}

/// Where the frames that are looked at are.
enum Look {
    /// None is until then.
    Not(Option<Instant>),
    /// The engine records one. On trial: the half it is of ([`switched`]).
    Goes(Option<bool>),
    /// The card works on it, for so many more frames.
    Lands(u32, Option<bool>),
}

/// The engine's frame is over; `world`: the last ones were of the world.
pub(crate) fn frame_ends(world: bool) {
    static LOOK: Mutex<(Look, u64)> = Mutex::new((Look::Not(None), 0));
    let Some(clock) = CLOCK.get().and_then(Option::as_ref) else { return };
    let Some(every) = now_and_then().filter(|_| clock.some) else {
        clock.frame();
        return;
    };
    let (look, frames) = &mut *lock(&LOOK);
    let now = Instant::now();
    match look {
        Look::Not(until) if world && until.is_none_or(|until| now >= until) => {
            RUNS.store(true, Relaxed);
            *look = Look::Goes(switched::side());
        }
        Look::Not(_) => {}
        Look::Goes(side) => {
            RUNS.store(false, Relaxed);
            // (Its present comes after this.)
            SCREEN.store(true, Relaxed);
            // (A half that turned meanwhile is nobody's.)
            *look = Look::Lands(THROUGH, side.filter(|s| switched::side() == Some(*s)));
        }
        Look::Lands(0, side) => {
            SCREEN.store(false, Relaxed);
            clock.looked_at(*side);
            // On trial as many as there can be, and the line as often as else.
            let trial = switched::on_trial();
            *look = Look::Not(Some(if trial { now } else { now + every }));
            *frames += 1;
            if *frames >= if trial { ON_TRIAL } else { TOGETHER } {
                *frames = 0;
                let given = clock.given();
                tracing::info!("PC renderer: {}", clock.few());
                tracing::info!("PC renderer: {given}");
            }
        }
        Look::Lands(left, _) => *left -= 1,
    }
}

/// The clock for a list of [`super::screen`].
pub(crate) struct OfTheScreen(&'static Clock, Vec<u64>);

/// If the next one is to have it.
#[inline]
pub(crate) fn of_the_screen() -> Option<OfTheScreen> {
    if !SCREEN.load(Relaxed) || !SCREEN.swap(false, Relaxed) {
        return None;
    }
    Some(OfTheScreen(CLOCK.get()?.as_ref()?, Vec::new()))
}

impl OfTheScreen {
    pub(crate) fn mark(&mut self, list: &ID3D12GraphicsCommandList7, kind: u64, name: &str) {
        self.0.marks(list, self.0.lists - 1, &mut self.1, kind, || name.into());
    }

    /// The list is closed next.
    pub(crate) fn close(&self, list: &ID3D12GraphicsCommandList7) {
        self.0.closes(list, self.0.lists - 1, &self.1);
    }

    /// It went to the engine's queue, or to the one `beside` it; the card is through with it when `fence` says `signal`.
    pub(crate) fn sent(self, fence: &ID3D12Fence, signal: u64, beside: bool) {
        *lock(&self.0.screen) = Some((fence.clone(), signal, self.1, usize::from(beside)));
    }
}

#[cfg(test)]
mod tests {
    use super::super::testgpu::Gpu;
    use super::*;
    use windows::core::Interface;

    #[test]
    fn work_side_by_side_counts_once() {
        assert_eq!(busy(&mut []), [0, 0]);
        assert_eq!(busy(&mut [(50, 60), (10, 20), (15, 30), (18, 22)]), [30, 50]);
    }

    /// Frames now and then: the line has the time of each kind per frame, and the screen's list among them.
    #[test]
    fn frames_that_are_looked_at_now_and_then_have_a_line_together() {
        let Some(gpu) = Gpu::get() else { return };
        let clock: &'static Clock = Box::leak(Box::new(Clock::new(&gpu.device, true).expect("a clock")));
        let bytes = 32 << 20;
        let made = || super::super::testgpu::committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, bytes, D3D12_RESOURCE_FLAG_NONE);
        let (from, to) = (made(), made());
        // SAFETY: a plain creation, and a signal from the processor.
        let fence: ID3D12Fence = unsafe { gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.unwrap();
        for n in 1..=2 {
            let mut screen = OfTheScreen(clock, Vec::new());
            gpu.run(|list| {
                screen.mark(list, NEURAL, "DLSS 5");
                // SAFETY: buffers of this size; nobody else uses them.
                unsafe { list.CopyBufferRegion(&to, 0, &from, 0, bytes) };
                screen.mark(list, BETWEEN, "frame generation");
                screen.close(list);
            });
            screen.sent(&fence, n, false);
            // (The second one is not through yet, as far as anybody knows.)
            if n == 1 {
                unsafe { fence.Signal(1) }.unwrap();
            }
            clock.looked_at(None);
        }
        let line = clock.few();
        assert!(line.contains("of 2 frames now and then") && line.contains("DLSS 5") && !line.contains("neural rendering 0.00 ms"), "{line}");
        assert!(lock(&clock.sums).kinds.is_empty() && lock(&clock.screen).is_none());
        let said = gpu.complaints();
        assert!(said.is_empty(), "{}", said.join(" | "));
    }

    /// A list with more kinds of work than marks: the report says what came behind the last one, how much, and how long that took. The next list of the
    /// same number begins anew.
    #[test]
    fn a_list_that_runs_out_of_marks_is_told_of() {
        let Some(gpu) = Gpu::get() else { return };
        let clock = Clock::new(&gpu.device, false).expect("a clock");
        let bytes = 32 << 20;
        let made = || super::super::testgpu::committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, bytes, D3D12_RESOURCE_FLAG_NONE);
        let (from, to) = (made(), made());
        let list_of = |kinds: &[u64]| {
            let mut marks = Vec::new();
            gpu.run(|list| {
                let mut open = Open { list: list.cast().unwrap(), number: 5, name: 0, marks: Vec::new(), crumbs: Vec::new(), drawn: Default::default() };
                for &kind in kinds {
                    clock.mark(&mut open, kind, || format!("work {kind}"));
                }
                // SAFETY: buffers of this size; nobody else uses them. (Behind the last mark, so its time is that kind's.)
                unsafe { open.list.CopyBufferRegion(&to, 0, &from, 0, bytes) };
                clock.close(&mut open);
                marks = open.marks;
            });
            marks
        };
        let most = MARKS as u64 - 1;
        // Each kind twice in a row, and 40 kinds too many. The last one that got a mark comes again behind those: that is work without one too.
        let mut kinds: Vec<u64> = (1000..1000 + most + 40).flat_map(|kind| [kind, kind]).collect();
        kinds.push(1000 + most - 1);
        let marks = list_of(&kinds);
        assert_eq!((marks.len() as u64, marks.last()), (most, Some(&(1000 + most - 1))));
        clock.landed(0, 5, &marks);
        clock.frame();
        {
            let s = lock(&clock.sums);
            let b = &s.beyond[&(0, 1000 + most - 1)];
            assert_eq!((s.equal, s.beyond.len(), b.lists, b.works), (most, 1, 1, 81));
            assert_eq!(b.ticks, s.kinds[&(0, 1000 + most - 1)].0);
            assert!(b.ticks > 0);
        }
        let line = clock.line();
        assert!(line.contains(&format!("{most} times work was of the kind before it")), "{line}");
        assert!(line.contains(&format!("1 on the graphics queue, 81 works a frame without a mark behind work {}", 1000 + most - 1)), "{line}");

        // One that is full to the last mark has lost nothing. What a list left that never ran does not count for the next.
        list_of(&kinds);
        let marks = list_of(&(1000..1000 + most).collect::<Vec<_>>());
        clock.landed(0, 5, &marks);
        clock.frame();
        let line = clock.line();
        assert!(line.contains(" 0 times work was of the kind before it; lists that ran out of marks: none"), "{line}");
        let said = gpu.complaints();
        assert!(said.is_empty(), "{}", said.join(" | "));
    }

    /// Lists with work of two kinds: each has its time, the queue's is no more than from the first list's beginning to the last one's end, and a report
    /// begins anew.
    #[test]
    fn a_list_says_how_long_the_card_took_for_each_kind_of_work() {
        let Some(gpu) = Gpu::get() else { return };
        let clock = Clock::new(&gpu.device, false).expect("a clock");
        let bytes = 32 << 20;
        let made = |n: u8| super::super::testgpu::committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, bytes, [D3D12_RESOURCE_FLAG_NONE; 2][usize::from(n)]);
        let (from, to) = (made(0), made(1));
        for number in [3usize, 7] {
            let mut marks = Vec::new();
            gpu.run(|list| {
                let mut open = Open { list: list.cast().unwrap(), number, name: 0, marks: Vec::new(), crumbs: Vec::new(), drawn: Default::default() };
                clock.mark(&mut open, 11, || "a large copy".into());
                // SAFETY: buffers of this size; nobody else uses them.
                unsafe { open.list.CopyBufferRegion(&to, 0, &from, 0, bytes) };
                clock.mark(&mut open, 11, || unreachable!("it is the same kind"));
                clock.mark(&mut open, 12, || "a small one".into());
                // SAFETY: as above.
                unsafe { open.list.CopyBufferRegion(&to, 0, &from, 0, 256) };
                open.drawn.given.dispatch(11, super::super::given::Went::NoArguments, false);
                clock.close(&mut open);
                marks = open.marks;
            });
            assert_eq!(marks, [11, 12]);
            clock.landed(0, number, &marks);
        }
        clock.landed(1, LISTS, &[11]);
        (0..2).for_each(|_| clock.frame());
        {
            let s = lock(&clock.sums);
            let (large, small, q) = (s.kinds[&(0, 11)], s.kinds[&(0, 12)], s.queues[0]);
            assert_eq!((large.1, small.1, q.lists, s.without), (2, 2, 2, 1));
            assert!(large.0 > small.0, "{large:?} {small:?}");
            assert!(q.busy >= large.0 && q.busy <= q.last - q.first, "{} of {}", q.busy, q.last - q.first);
        }
        let given = clock.given();
        assert!(given.contains("1.0 without arguments (1.0 a large copy)"), "{given}");
        assert!(!clock.given().contains("without arguments"));
        let line = clock.line();
        assert!(line.contains("over 2 frames") && line.contains("a large copy") && line.contains("a small one"), "{line}");
        assert!(clock.line().contains("over 0 frames") && lock(&clock.sums).kinds.is_empty());
        let said = gpu.complaints();
        assert!(said.is_empty(), "{}", said.join(" | "));
    }
}
