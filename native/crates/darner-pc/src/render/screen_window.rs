//! The window's side of the screen: frames that are ready to be shown stand in a line, and one thread of ours draws each picture into the window's
//! buffer and presents it at its time ([`super::generate::Pace`]). A part of [`super`].
//!
//! The engine's thread only puts a frame there. It does not wait while a present or the card keeps the window busy, but for a line that is full.
//!
//! **The queue.** The window's buffers have a queue of the card's to themselves, of high priority. On the engine's queue a present waits behind every
//! list the engine has sent before it, which are those of its next frame by then, and holds up the lists behind it. Whatever writes a buffer of the window
//! has to run on the queue its swap chain was made for: from another one Windows takes the device away at the present. So neural rendering, the warp
//! and the generator work on the engine's queue, into pictures of ours ([`super::generated::Pictures`]); this one waits for the signal behind them and
//! only draws them into the buffer. The other way round, a picture is written again only when this queue is through with it ([`Stage::leaves`]).
//!
//! On a few cards the first present of such a queue was refused (0x887a002b, seen by Darner on an RTX 4070 Laptop and a GTX 1660 Ti). Then the
//! window gets new buffers on the engine's queue, as it was before; if the device went with it, the next start begins there (a file beside the
//! compiled pipelines says so). `POLKA_PRESENT_QUEUE=0`: always the engine's.
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering::*};
use std::sync::{Condvar, MutexGuard, OnceLock, PoisonError};
use std::thread::JoinHandle;
use std::time::Duration;

use windows::Win32::Foundation::{CloseHandle, HANDLE, WAIT_FAILED};
use windows::Win32::System::Threading::{
    CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, CreateEventW, CreateWaitableTimerExW, GetCurrentThread, SetEvent, SetThreadPriority, SetWaitableTimer,
    THREAD_PRIORITY_HIGHEST, TIMER_ALL_ACCESS, WaitForMultipleObjects,
};

use super::generated::Pictures;
use super::streams::{Between, Layers, Watch};
use super::super::generate::{Next, One, Pace};
use super::*;

/// The window is given its first pictures: what is refused then is refused because of the queue.
const FIRST: u64 = 240;
/// The end of a wait is not slept: a timer comes up to half a millisecond late.
const AWAKE: Duration = Duration::from_micros(600);
/// So many frames may stand in the line while there are generated pictures. (The engine's own queue keeps it to about two.)
const LINE: usize = 4;
/// A present that Windows refused because of the queue its buffer was written on.
const WRONG_QUEUE: windows::core::HRESULT = windows::core::HRESULT(0x887a_002bu32 as i32);

/// A frame that is ready to be shown.
pub(super) struct Frame {
    /// They count up from 1.
    pub(super) number: u64,
    pub(super) pictures: Arc<Pictures>,
    /// The card has made them when the engine's queue has come to this.
    pub(super) made: u64,
    pub(super) canvas: Canvas,
    pub(super) bright: bool,
    /// An interface lies over it, and is made for a screen in HDR.
    pub(super) over: Option<bool>,
    pub(super) panes: Vec<Arc<Pane>>,
    /// The present waits for no refresh: ours see to the time.
    pub(super) free: bool,
    /// Somebody wants to have what the window shows.
    pub(super) shot: bool,
    /// The pictures are the engine's own, which it may write only when the window is through with them.
    pub(super) itself: bool,
    /// [`reflex::submitted`].
    pub(super) reflex: u64,
    /// Reflex was told of its present already ([`reflex::handed_over`]).
    pub(super) presented: bool,
    /// Streamline makes pictures to it, behind which it is shown.
    pub(super) between: Option<Between>,
    /// Where the world is in each generated picture, and in the frame's own, against where the interface was drawn for ([`Laid::pinned`]).
    pub(super) pinned: (Vec<[f32; 2]>, [f32; 2]),
}

/// See the module.
pub(super) struct Stage {
    line: Mutex<Line>,
    /// A frame left the line, or was shown.
    room: Condvar,
    /// Something was put there.
    wake: Handle,
    /// The thread's own, and the engine's while nothing is in the line ([`Self::still`]).
    pub(super) window: Mutex<Window>,
    /// Of the engine's queue ([`Frame::made`]), and of the window's: the frames it is through with.
    made: ID3D12Fence,
    left: ID3D12Fence,
    /// The window has a queue to itself.
    own: AtomicBool,
    /// It has buffers.
    open: AtomicBool,
    thread: Mutex<Option<JoinHandle<()>>>,
}

pub(super) struct Line {
    pace: Pace<Arc<Frame>>,
    /// The thread has a picture in its hands.
    busy: bool,
    /// The number of the last frame whose last picture was given to the card.
    sent: u64,
    /// The screen goes.
    over: bool,
    shot: Option<Shot>,
    pub(super) told: Told,
}

/// What is said of the window ([`Screen::line`]).
#[derive(Default)]
pub(super) struct Told {
    pub(super) shown: u64,
    pub(super) covered: u64,
    pub(super) microseconds: u64,
    pub(super) whys: BTreeMap<String, u64>,
    pub(super) chain: Option<String>,
    /// Lists for the frames' pictures, and for the window.
    pub(super) lists: [usize; 2],
    /// Generated pictures: made, shown, left out.
    pub(super) generated: [u64; 3],
}

/// A handle of Windows' of our own.
struct Handle(HANDLE);

// SAFETY: a handle, which any thread may use.
unsafe impl Send for Handle {}
// SAFETY: as above.
unsafe impl Sync for Handle {}

impl Drop for Handle {
    fn drop(&mut self) {
        // SAFETY: a handle of ours that nobody waits for any more. (There is nothing to be done if it does not close.)
        let _ = unsafe { CloseHandle(self.0) };
    }
}

fn event() -> Result<Handle, String> {
    // SAFETY: a plain creation.
    unsafe { CreateEventW(None, false, false, None) }.map(Handle).map_err(err("an event for the window"))
}

/// What the thread does next.
enum Step {
    Again,
    /// Until then (none: until something happens), or until the card has come to this.
    Sleeps(Option<Instant>, Option<u64>),
    Over,
}

impl Stage {
    /// `graphics`: the engine's queue. `made` says which frames are ready.
    pub(super) fn new(device: &ID3D12Device, graphics: &ID3D12CommandQueue, made: ID3D12Fence, own: Option<ID3D12CommandQueue>) -> Result<Arc<Stage>, String> {
        // SAFETY: a plain creation.
        let left = unsafe { device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.map_err(err("a fence for the window"))?;
        let window = Window {
            device: device.clone(),
            queue: own.clone().unwrap_or_else(|| graphics.clone()),
            graphics: graphics.clone(),
            chain: None,
            pass: Pass::new(device)?,
            sheets: Vec::new(),
            air: Air::new(device)?,
            presents: 0,
            beside: reflex::Beside::default(),
            layers: None,
            watch: Watch::default(),
            streamed: 0,
            #[cfg(test)]
            refuses: None,
            #[cfg(test)]
            refuses_buffers: false,
        };
        let line = Line { pace: Pace::with(patience()), busy: false, sent: 0, over: false, shot: None, told: Told::default() };
        Ok(Arc::new(Stage {
            line: Mutex::new(line),
            room: Condvar::new(),
            wake: event()?,
            window: Mutex::new(window),
            made,
            left,
            own: AtomicBool::new(own.is_some()),
            open: AtomicBool::new(false),
            thread: Mutex::new(None),
        }))
    }

    pub(super) fn line(&self) -> MutexGuard<'_, Line> {
        lock(&self.line)
    }

    /// Whether the window has a queue to itself.
    pub(super) fn has_own_queue(&self) -> bool {
        self.own.load(Acquire)
    }

    /// Something could not be shown, or not as it was meant to be.
    pub(super) fn note(&self, why: String) {
        note(&mut self.line().told.whys, why);
    }

    // ---- The engine's side ----------------------------------------------------------------------------------------------------------------

    /// Whether the window has its buffers. (It may lose them on the way from one queue to the other.)
    pub(super) fn is_open(&self) -> bool {
        self.open.load(Acquire)
    }

    /// The window gets buffers of this size and format, the first or others. How bright white is ([`Laid::white`]). Nothing is in the line then, and the card
    /// is through with what was.
    pub(super) fn opens(self: &Arc<Self>, hwnd: usize, size: [u32; 2], format: DXGI_FORMAT) -> Result<f32, String> {
        self.settle()?;
        let mut window = lock(&self.window);
        let window = &mut *window;
        let chain = match &mut window.chain {
            Some(chain) if self.is_open() => {
                chain.change(&window.device, size, format)?;
                chain
            }
            _ => {
                window.chain = None;
                let made = window.makes(self, hwnd, size, format)?;
                window.chain.insert(made)
            }
        };
        self.open.store(true, Release);
        let white = if chain.white > 0.0 { format!(", in HDR with white at {} nits", chain.white) } else { String::new() };
        let refresh = if chain.tears { ", not held by the screen's refresh" } else { "" };
        self.line().told.chain = Some(format!("{}x{} of format {}{refresh}{white}", size[0], size[1], format.0));
        Ok(chain.white)
    }

    /// Puts a frame into the line: its `each` generated pictures and its own, where a frame usually has `parts` of them; none: it is shown as soon as it
    /// can be. Waits only while the line is full ([`Pace::is_full`]).
    pub(super) fn push(self: &Arc<Self>, frame: Frame, each: Option<(u32, u32)>) {
        // (Streamline sees to the time itself: one frame may stand there while the one before it is in the thread's hands.)
        let streams = frame.between.is_some();
        self.waits(|line| if streams { line.pace.len() > 0 } else { line.pace.is_full(each.is_some(), line.busy, LINE, strict()) });
        {
            let mut line = self.line();
            let signal = frame.made;
            match each {
                Some((each, parts)) => line.pace.frame(Arc::new(frame), signal, each, parts),
                None => line.pace.plain(Arc::new(frame), signal),
            }
        }
        self.wakes();
    }

    /// Until the window has shown all that was put into the line, and nobody has it in hand. (Generated pictures that wait are left out.)
    pub(super) fn still(self: &Arc<Self>) {
        self.line().pace.hurry();
        self.wakes();
        self.waits(|line| line.busy || line.pace.len() > 0);
    }

    /// The same, and the card is through with it all.
    pub(super) fn settle(self: &Arc<Self>) -> Result<(), String> {
        self.still();
        lock(&self.window).settle()
    }

    /// What the window showed of the frame that wanted it ([`Frame::shot`]), once that was shown.
    pub(super) fn shot(&self) -> Option<Shot> {
        self.line().shot.take()
    }

    /// Lists sent to `queue`, the engine's, from now on may write the pictures frame `last` was shown from (0: none was).
    pub(super) fn leaves(self: &Arc<Self>, last: u64, queue: &ID3D12CommandQueue) -> Result<(), String> {
        if self.has_own_queue() {
            // SAFETY: a fence of ours and a queue of its device. (The signal comes from the window's queue, which never waits for what comes behind this.)
            unsafe {
                if self.left.GetCompletedValue() < last {
                    queue.Wait(&self.left, last).map_err(err("a wait for the window"))?;
                }
            }
        } else if self.line().sent < last {
            // (There a wait on the card would be one for lists that are sent behind it. What was sent before runs before.)
            self.still();
        }
        Ok(())
    }

    fn waits(self: &Arc<Self>, full: impl Fn(&Line) -> bool) {
        self.runs();
        let mut line = self.line();
        if !full(&line) {
            return;
        }
        let began = Instant::now();
        while full(&line) {
            let (now, late) = self.room.wait_timeout(line, Duration::from_millis(500)).unwrap_or_else(PoisonError::into_inner);
            line = now;
            if late.timed_out() {
                drop(line);
                // (It may be gone.)
                self.runs();
                self.wakes();
                line = self.line();
            }
        }
        drop(line);
        slow::spent(On::Room, began.elapsed());
    }

    fn wakes(&self) {
        // SAFETY: an event of ours. (Setting one of those does not fail.)
        let _ = unsafe { SetEvent(self.wake.0) };
    }

    /// There is a thread that shows the frames. Without one this shows them itself.
    fn runs(self: &Arc<Self>) {
        let mut thread = lock(&self.thread);
        if thread.as_ref().is_some_and(|t| !t.is_finished()) {
            return;
        }
        if thread.is_some() {
            tracing::warn!("PC renderer: the thread that shows frames ended, and begins again");
            self.line().busy = false;
        }
        let stage = self.clone();
        match std::thread::Builder::new().name("pc-shows".into()).spawn(move || stage.shows()) {
            Ok(new) => *thread = Some(new),
            Err(e) => {
                *thread = None;
                drop(thread);
                self.note(format!("no thread shows frames, the engine's does: {e}"));
                self.line().pace.hurry();
                while matches!(self.step(), Step::Again) {}
            }
        }
    }

    /// The screen goes: the thread ends, and the card is through with everything.
    pub(super) fn ends(&self) {
        {
            let mut line = self.line();
            line.over = true;
            line.pace.hurry();
        }
        self.wakes();
        if lock(&self.thread).take().is_some_and(|t| t.join().is_err()) {
            tracing::warn!("PC renderer: the thread that shows frames did not end well");
        }
        // (Of a device that is gone nobody has anything.)
        if let Err(why) = lock(&self.window).settle() {
            tracing::warn!("PC renderer: the window goes: {why}");
        }
    }

    // ---- The thread that shows them -------------------------------------------------------------------------------------------------------

    fn shows(&self) {
        // SAFETY: this thread's own priority.
        if let Err(e) = unsafe { SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST) } {
            tracing::warn!("PC renderer: the thread that shows frames has no higher priority: {e}");
        }
        let sleeper = Sleeper::new();
        loop {
            match self.step() {
                Step::Again => {}
                Step::Sleeps(until, signal) => sleeper.sleeps(self, until, signal),
                Step::Over => return,
            }
        }
    }

    /// Shows the next picture, if it is time.
    fn step(&self) -> Step {
        let (frame, one, last) = {
            let mut line = self.line();
            let now = Instant::now();
            // SAFETY: a plain query. (A device that is gone says all ones: the next present says why.)
            line.pace.made(unsafe { self.made.GetCompletedValue() }, now);
            let next = line.pace.next(now);
            let left_out = line.pace.left_out();
            if left_out > 0 {
                line.told.generated[2] += left_out;
                frames::left_out(left_out);
            }
            match next {
                Next::Nothing if line.over => return Step::Over,
                Next::Nothing => return Step::Sleeps(None, None),
                Next::Made(signal) => return Step::Sleeps(None, Some(signal)),
                Next::At(at) => return Step::Sleeps(Some(at), line.pace.unmade()),
                Next::Show { of, one, last } => {
                    line.busy = true;
                    (of, one, last)
                }
            }
        };
        // (There is room in the line.)
        self.room.notify_all();
        let (done, lists, streamed) = {
            let mut window = lock(&self.window);
            let done = window.put(&frame, one, self);
            let (lists, streamed) = (window.air.all.len(), std::mem::take(&mut window.streamed));
            if last && self.has_own_queue() {
                // SAFETY: the window's queue, behind the frame's last list, or where that would be. (If it fails the device is gone, and that is found out below.)
                let left = unsafe { window.queue.Signal(&self.left, frame.number) };
                (done.and_then(|shot| left.map_err(err("a signal behind a frame")).map(|()| shot)), lists, streamed)
            } else {
                (done, lists, streamed)
            }
        };
        if let Err(why) = &done {
            self.lost(why, true);
        }
        {
            let mut line = self.line();
            line.busy = false;
            line.sent = if last { frame.number } else { line.sent };
            line.told.lists[1] = lists;
            line.told.generated[0] += streamed;
            line.told.generated[1] += streamed;
            match done {
                Ok(shot) => {
                    line.told.generated[1] += u64::from(one != One::Real);
                    line.shot = shot.or(line.shot.take());
                }
                Err(why) => note(&mut line.told.whys, if one == One::Real { why } else { format!("a generated frame: {why}") }),
            }
        }
        self.room.notify_all();
        Step::Again
    }

    /// Something of a frame failed, or of a present of the window's: if the device is gone the program ends.
    pub(super) fn lost(&self, why: &str, present: bool) {
        let (device, early) = {
            let window = lock(&self.window);
            (window.device.clone(), window.presents < FIRST)
        };
        // (A device that is gone does not come back.)
        // SAFETY: a plain query.
        if unsafe { device.GetDeviceRemovedReason() }.is_ok() {
            return;
        }
        if present && early && self.has_own_queue() {
            not_next_time(why);
        }
        super::super::neural::lost();
        system::lost(&format!("a present: {why}{}", super::super::crash::told(&device)));
    }
}

/// How the thread sleeps: until something is put into the line, the card has made a frame, or it is time.
struct Sleeper {
    made: Option<Handle>,
    timer: Option<Handle>,
}

impl Sleeper {
    fn new() -> Sleeper {
        // SAFETY: plain creations.
        let timer = unsafe { CreateWaitableTimerExW(None, None, CREATE_WAITABLE_TIMER_HIGH_RESOLUTION, TIMER_ALL_ACCESS.0) };
        let timer = timer.inspect_err(|e| tracing::warn!("PC renderer: no timer for the window, its thread looks every half millisecond: {e}")).ok().map(Handle);
        let made = event().inspect_err(|why| tracing::warn!("PC renderer: {why}: the window's thread looks every half millisecond")).ok();
        Sleeper { made, timer }
    }

    fn sleeps(&self, stage: &Stage, until: Option<Instant>, signal: Option<u64>) {
        const HALF: Duration = Duration::from_micros(500);
        let left = until.map(|until| until.saturating_duration_since(Instant::now()));
        if let Some(left) = left.filter(|&left| left <= AWAKE) {
            let began = Instant::now();
            while began.elapsed() < left {
                std::thread::yield_now();
            }
            return;
        }
        let mut handles = vec![stage.wake.0];
        // (Whatever cannot be waited for is looked at again soon.)
        let mut soon = false;
        if let Some(signal) = signal {
            // SAFETY: an event of ours, and a fence of the stage's.
            match &self.made {
                Some(made) if unsafe { stage.made.SetEventOnCompletion(signal, made.0) }.is_ok() => handles.push(made.0),
                _ => soon = true,
            }
        }
        let sleeps = if soon { Some(HALF) } else { left.map(|left| left - AWAKE) };
        if let Some(time) = sleeps {
            // (In parts of 100 ns, from now on.)
            let due = -((time.as_nanos() / 100) as i64).max(1);
            // SAFETY: a timer of ours; the time lives for the call.
            match &self.timer {
                Some(timer) if unsafe { SetWaitableTimer(timer.0, &due, 0, None, None, false) }.is_ok() => handles.push(timer.0),
                _ => return std::thread::sleep(time.min(HALF)),
            }
        }
        // SAFETY: live handles. (Half a second at the most: if one was lost, that is all there is lost.)
        if unsafe { WaitForMultipleObjects(&handles, false, 500) } == WAIT_FAILED {
            std::thread::sleep(HALF);
        }
    }
}

/// `POLKA_FG_DELAY=<percent>`: how long a frame may wait until those before it are shown, in the middle, as a part of the time a frame takes (33).
fn patience() -> f64 {
    let of = std::env::var("POLKA_FG_DELAY").ok().and_then(|v| v.trim().parse::<f64>().ok()).filter(|p| p.is_finite());
    of.map_or(1.0 / 3.0, |percent| percent.clamp(0.0, 100.0) / 100.0)
}

/// `POLKA_MENU_LINE=0`: the first frame without generated pictures (a menu's) waits until all before it were shown, as it did.
fn strict() -> bool {
    static STRICT: OnceLock<bool> = OnceLock::new();
    *STRICT.get_or_init(|| {
        let strict = std::env::var("POLKA_MENU_LINE").is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no"));
        if strict {
            tracing::info!("PC renderer: a menu's first frame waits until the window has shown all before it (POLKA_MENU_LINE=0)");
        }
        strict
    })
}

// ---------------------------------------------------------------------------
// The window's queue
// ---------------------------------------------------------------------------

/// Where it is written down that the card was lost at the first presents of a queue of the window's own.
static MARK: OnceLock<PathBuf> = OnceLock::new();

/// The folder for what one run leaves the next. (Before there is a screen.)
pub(in super::super) fn remembers_in(folder: &Path) {
    let _ = MARK.set(folder.join("present-queue-lost.txt"));
}

fn not_next_time(why: &str) {
    let Some(path) = MARK.get() else { return };
    let kept = path.parent().map_or(Ok(()), std::fs::create_dir_all).and_then(|()| std::fs::write(path, why));
    match kept {
        Ok(()) => tracing::warn!("PC renderer: the card was lost at the first presents of the window's own queue: the next start uses the engine's ({})", path.display()),
        Err(e) => tracing::warn!("PC renderer: the card was lost at the first presents of the window's own queue, which the next start does not know: {e}"),
    }
}

/// A queue for the window alone; none: it is to be on the engine's.
pub(super) fn queue_of_its_own(device: &ID3D12Device) -> Option<ID3D12CommandQueue> {
    let asked = std::env::var("POLKA_PRESENT_QUEUE").unwrap_or_default();
    match asked.trim() {
        "0" => {
            tracing::info!("PC renderer: the window is on the engine's queue (POLKA_PRESENT_QUEUE=0)");
            return None;
        }
        "1" => {}
        _ => {
            if let Some(path) = MARK.get().filter(|path| path.exists()) {
                tracing::warn!(
                    "PC renderer: the window is on the engine's queue: an earlier run lost the card at the first presents of one of its own. POLKA_PRESENT_QUEUE=1, or without {}, it is tried again",
                    path.display()
                );
                return None;
            }
        }
    }
    let desc = D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_DIRECT, Priority: D3D12_COMMAND_QUEUE_PRIORITY_HIGH.0, ..Default::default() };
    // SAFETY: a plain creation.
    match unsafe { device.CreateCommandQueue::<ID3D12CommandQueue>(&desc) } {
        Ok(queue) => Some(queue),
        Err(e) => {
            tracing::warn!("PC renderer: no queue for the window alone, it is on the engine's: {e}");
            None
        }
    }
}

// ---------------------------------------------------------------------------
// The window
// ---------------------------------------------------------------------------

/// What only one thread at a time has to do with.
pub(super) struct Window {
    pub(super) device: ID3D12Device,
    /// The one the buffers are made for, and the engine's.
    pub(super) queue: ID3D12CommandQueue,
    graphics: ID3D12CommandQueue,
    pub(super) chain: Option<Chain>,
    pass: Pass,
    pub(super) sheets: Vec<Sheet>,
    pub(super) air: Air,
    presents: u64,
    beside: reflex::Beside,
    /// For Streamline.
    layers: Option<Layers>,
    watch: Watch,
    /// So many pictures of Streamline's were shown since somebody looked.
    streamed: u64,
    /// The present of this number is refused.
    #[cfg(test)]
    pub(super) refuses: Option<u64>,
    /// There are no buffers for a queue of its own.
    #[cfg(test)]
    pub(super) refuses_buffers: bool,
}

/// Why a picture was not shown: a present says it with a number.
enum Failed {
    Present(windows::core::Error),
    Else(String),
}

impl From<String> for Failed {
    fn from(why: String) -> Failed {
        Failed::Else(why)
    }
}

impl From<Failed> for String {
    fn from(why: Failed) -> String {
        match why {
            Failed::Present(e) => err("a present")(e),
            Failed::Else(why) => why,
        }
    }
}

impl Window {
    /// Until the card is through with every present.
    pub(super) fn settle(&mut self) -> Result<(), String> {
        self.air.settle(&self.queue)
    }

    /// One of the frame's pictures goes into the window, with what lies over it. What the window shows then, if somebody wants to have it.
    fn put(&mut self, frame: &Frame, one: One, stage: &Stage) -> Result<Option<Shot>, String> {
        let refused = match self.gives(frame, one, stage) {
            Err(Failed::Present(e)) => e,
            done => return done.map_err(String::from),
        };
        // SAFETY: a plain query.
        let gone = unsafe { self.device.GetDeviceRemovedReason() }.is_err();
        if gone || !stage.has_own_queue() || self.presents >= FIRST && refused.code() != WRONG_QUEUE {
            return Err(Failed::Present(refused).into());
        }
        self.goes_to_the_engine_s_queue(stage, &refused)?;
        self.gives(frame, one, stage).map_err(String::from)
    }

    /// The window does without a queue of its own from here on: it gets new buffers.
    fn goes_to_the_engine_s_queue(&mut self, stage: &Stage, why: &windows::core::Error) -> Result<(), String> {
        tracing::warn!("PC renderer: present {} of the window's own queue was refused ({why}): from now on it is on the engine's queue", self.presents + 1);
        let old = self.chain.take().ok_or("there is no window")?;
        let (window, size, format) = (old.window, old.size, old.format);
        stage.open.store(false, Release);
        self.settle()?;
        // (A window has one chain at a time: the old one goes first, with every buffer.)
        drop(old);
        self.gives_its_queue_up(stage)?;
        self.chain = Some(Chain::new(&self.device, &self.queue, window, size, format)?);
        stage.open.store(true, Release);
        Ok(())
    }

    /// Buffers for the window: on its own queue, or on the engine's if there are none for that one.
    fn makes(&mut self, stage: &Stage, hwnd: usize, size: [u32; 2], format: DXGI_FORMAT) -> Result<Chain, String> {
        #[cfg(test)]
        let refuses = self.refuses_buffers && stage.has_own_queue();
        #[cfg(not(test))]
        let refuses = false;
        match if refuses { Err("the test refuses".to_owned()) } else { Chain::new(&self.device, &self.queue, hwnd, size, format) } {
            Err(why) if stage.has_own_queue() => {
                tracing::warn!("PC renderer: no buffers for the window's own queue ({why}): it is on the engine's queue");
                self.gives_its_queue_up(stage)?;
                Chain::new(&self.device, &self.queue, hwnd, size, format)
            }
            made => made,
        }
    }

    /// From here on the window's lists go to the engine's queue. (It has no buffers now, and the card is through with all that was.)
    fn gives_its_queue_up(&mut self, stage: &Stage) -> Result<(), String> {
        stage.own.store(false, Release);
        // Whoever waits for this queue on the card need not any more: nothing is signalled there from now on ([`Stage::leaves`]).
        // SAFETY: a fence of ours.
        unsafe { stage.left.Signal(1 << 62) }.map_err(err("a signal for the engine's queue"))?;
        self.queue = self.graphics.clone();
        Ok(())
    }

    fn gives(&mut self, frame: &Frame, one: One, stage: &Stage) -> Result<Option<Shot>, Failed> {
        let chain = self.chain.as_ref().ok_or_else(|| "there is no window".to_owned())?;
        let pictures = &frame.pictures;
        let texture = match one {
            One::Generated(i) => pictures.generated.get(i).ok_or_else(|| "there is no such picture".to_owned())?,
            One::Real => &pictures.real,
        };
        let n = self.air.open(&self.device)?;
        let list = self.air.all[n].list.clone();
        // SAFETY: a plain query.
        let (buffer, view) = &chain.targets[unsafe { chain.swap.GetCurrentBackBufferIndex() } as usize];
        let over = frame.over.zip(pictures.over.as_ref()).map(|(bright, (t, _, format))| Part { texture: t, format: *format, bright });
        let pinned = match one {
            One::Generated(i) => frame.pinned.0.get(i).copied().unwrap_or_default(),
            One::Real => frame.pinned.1,
        };
        let laid = Laid { under: Part { texture, format: pictures.format, bright: frame.bright }, over, white: chain.white, pinned };
        // SAFETY: an open list of ours; the buffer, the pictures (kept with the list) and the panels' sheets live until it has run.
        let read = unsafe {
            barrier(&list, buffer, Use::Shown, Use::Target);
            self.pass.draw(&self.device, &list, n as u32, *view, frame.canvas, pictures.size, chain.format, &laid, Draws::Whole)?;
            for pane in &frame.panes {
                let sheet = Sheet::of(&mut self.sheets, &self.device, pane, self.air.fence.GetCompletedValue());
                // (The picture is shown without it, then.)
                if let Err(why) = sheet.and_then(|at| self.pass.lay(&self.device, &list, chain.format, pane, at, chain.white, false)) {
                    stage.note(format!("a panel: {why}"));
                }
            }
            let mut now = Use::Target;
            let read = if frame.shot && one == One::Real {
                barrier(&list, buffer, now, Use::CopiedFrom);
                now = Use::CopiedFrom;
                Some(read_back(&self.device, &list, buffer)?)
            } else {
                None
            };
            barrier(&list, buffer, now, Use::Shown);
            read
        };
        // What Streamline makes its pictures of. (Without it the frame is shown as it is.)
        let own = one == One::Real;
        let mut streams = None;
        if let Some(between) = frame.between.as_ref().filter(|_| own) {
            let told = Layers::of(&mut self.layers, &self.device, chain).and_then(|layers| {
                for ((texture, place), draws) in layers.both.iter().zip(layers.places).zip([Draws::Scene, Draws::Above]) {
                    let format = if draws == Draws::Scene { chain.format } else { layers.interface };
                    // SAFETY: as above; both textures stay for as long as the window has this size, and are at home between lists.
                    unsafe {
                        barrier(&list, texture, Use::Shown, Use::Target);
                        self.pass.draw(&self.device, &list, n as u32, place, frame.canvas, pictures.size, format, &laid, draws)?;
                        for pane in frame.panes.iter().filter(|_| draws == Draws::Above) {
                            let at = Sheet::of(&mut self.sheets, &self.device, pane, self.air.fence.GetCompletedValue())?;
                            self.pass.lay(&self.device, &list, format, pane, at, chain.white, true)?;
                        }
                        barrier(&list, texture, Use::Target, Use::Shown);
                    }
                }
                // SAFETY: as above.
                unsafe { layers.tells(frame.reflex, &list) }?;
                Ok(layers.formats(between))
            });
            match told {
                Ok(formats) => streams = Some((between.count, formats)),
                Err(why) => stage.note(format!("Streamline: a frame without generated ones: {why}")),
            }
        }
        self.air.all[n].keeps.push(Box::new(pictures.clone()));
        // SAFETY: a fence of ours and a queue of its device. (Whoever signals it waits for nothing that comes behind this, on whichever queue this is.)
        unsafe {
            if stage.made.GetCompletedValue() < frame.made {
                self.queue.Wait(&stage.made, frame.made).map_err(err("a wait for a frame's pictures"))?;
            }
        }
        self.air.fly(n, &self.queue)?;
        self.sheets.iter_mut().filter(|s| s.until == u64::MAX).for_each(|s| s.until = self.air.n);
        let mut shot = None;
        if let Some((bytes, footprint)) = read {
            self.air.settle(&self.queue)?;
            shot = Some(Shot { size: chain.size, format: chain.format, pitch: footprint.RowPitch as usize, rows: mapped(&bytes)?, white: chain.white });
        }
        let streams = streams.is_some_and(|(count, formats)| match streamline::on(count, formats) {
            Ok(_) => true,
            Err(why) => {
                streamline::fails(&why);
                false
            }
        });
        if !streams && streamline::active() {
            streamline::off();
        }
        // (Never the engine's own queue: the driver would take the engine's frames for something beside them.)
        let marked = !own && stage.has_own_queue() && self.beside.begins(&self.queue, frame.reflex);
        let tells = own && !frame.presented;
        if tells {
            reflex::present_begin(frame.reflex);
        }
        let began = Instant::now();
        let done = chain.present(frame.free);
        slow::spent(On::Present, began.elapsed());
        if tells {
            reflex::present_end(frame.reflex);
        } else if marked {
            self.beside.ends(&self.queue, frame.reflex);
        }
        #[cfg(test)]
        let done = if self.refuses == Some(self.presents) && stage.has_own_queue() { Err(WRONG_QUEUE.into()) } else { done };
        done.map_err(Failed::Present)?;
        self.presents += 1;
        frames::given(!own);
        if streams {
            let more = self.watch.looks(chain.window);
            (0..more).for_each(|_| frames::given(true));
            self.streamed += u64::from(more);
        }
        Ok(shot)
    }
}
