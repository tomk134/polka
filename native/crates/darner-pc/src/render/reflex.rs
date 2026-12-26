//! NVIDIA's low latency mode, "Reflex" (`docs/PC_RENDER.md`, "Reflex").
//!
//! The driver holds the engine's thread at the start of a tick of the game until the card can take the frame that tick makes, so what the player
//! does is read as late as it can be. For that it is called there, and it is told where a frame's simulation, its lists and its present begin and end,
//! each time with the frame's number. The number is given at the tick and goes along with the frame:
//!
//! * the tick's thread turns the frame heaps once the frame is built ([`frame_built`]): the frame's simulation is over there, not only when the tick
//!   returns;
//! * the engine's thread that draws takes it from there as it begins ([`posting`]), and puts it into a queue;
//! * the thread that feeds the card takes the oldest as its frame begins ([`submit_begin`]) and gives it away with the frame's last list ([`submitted`]);
//! * the frame carries it to the present of the engine's own picture ([`present_begin`]), on the thread that shows it.
//!
//! Generated pictures are no frames of the engine's. The driver is told so, if it knows the calls for that: the window's queue is one beside the
//! engine's frames ([`beside`]), and each present of a generated picture is marked as one of those ([`Beside`]).
//!
//! Where Streamline shows the pictures all of this goes through it ([`super::streamline`]), which sees to the generated ones' presents itself; it makes
//! none without this mode, so the mode is on then whatever the setting says.
//!
//! A frame no tick built (the loading screen) gets a number of its own. The driver is not loaded before the mode is on, and on a card that is not
//! NVIDIA's nothing happens but one line in the log. From Darner's `reflex.rs` (GPL-3.0-or-later).
use std::collections::VecDeque;
use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU64, AtomicUsize, Ordering::*};
use std::sync::{Mutex, MutexGuard, OnceLock, PoisonError};
use std::time::Instant;

use darner_game::hooks::Hooks;
use windows::Win32::Graphics::Direct3D12::ID3D12CommandQueue;
use windows::Win32::Graphics::Dxgi::{CreateDXGIFactory2, DXGI_CREATE_FACTORY_FLAGS, IDXGIAdapter1, IDXGIFactory4};
use windows::core::Interface;

use super::driver_profile::{Driver, NVIDIA};
use super::switched::Switch;

const SET_SLEEP_MODE: u32 = 0xac1c_a9e0;
const SLEEP: u32 = 0x852c_d1d2;
const SET_LATENCY_MARKER: u32 = 0xd998_4c05;
/// `NvAPI_D3D12_NotifyOutOfBandCommandQueue` and `NvAPI_D3D12_SetAsyncFrameMarker`.
const NOTIFY_QUEUE_BESIDE: u32 = 0x03d6_e8cb;
const SET_ASYNC_MARKER: u32 = 0x13c9_8f73;

/// `NV_SET_SLEEP_MODE_PARAMS_V1`.
#[repr(C)]
struct SleepMode {
    version: u32,
    low_latency: u8,
    boost: u8,
    /// The shortest frame it allows; 0: no limit.
    least_us: u32,
    markers: u8,
    least_queue_time: u8,
    rest: [u8; 30],
}

/// `NV_LATENCY_MARKER_PARAMS_V1`.
#[repr(C)]
struct Marker {
    version: u32,
    frame: u64,
    kind: u32,
    rest: [u64; 8],
}

/// `NV_ASYNC_FRAME_MARKER_PARAMS_V1`.
#[repr(C)]
struct AsyncMarker {
    version: u32,
    frame: u64,
    kind: u32,
    /// Counts the presents.
    present: u64,
    rest: [u8; 56],
}

const _: () = assert!(size_of::<SleepMode>() == 44 && size_of::<Marker>() == 88 && size_of::<AsyncMarker>() == 88);

const fn version<T>() -> u32 {
    size_of::<T>() as u32 | 1 << 16
}

/// `NV_LATENCY_MARKER_TYPE`.
#[derive(Clone, Copy)]
#[repr(u32)]
enum Kind {
    SimulationStart = 0,
    SimulationEnd = 1,
    SubmitStart = 2,
    SubmitEnd = 3,
    PresentStart = 4,
    PresentEnd = 5,
    /// Of a present beside the engine's frames.
    BesideStart = 11,
    BesideEnd = 12,
}

/// Whom the calls go to.
enum Api {
    Driver(Calls),
    Streamline,
}

impl Api {
    /// An error says why it is refused.
    fn mode(&self, on: bool, boost: bool) -> Result<(), String> {
        match self {
            Api::Streamline => super::streamline::reflex_mode(u32::from(on) + u32::from(boost), if on { limit_us() } else { 0 }, markers_decide()),
            Api::Driver(calls) => {
                let mut mode = SleepMode {
                    version: version::<SleepMode>(),
                    low_latency: on.into(),
                    boost: boost.into(),
                    least_us: if on { limit_us() } else { 0 },
                    markers: 1,
                    least_queue_time: 0,
                    rest: [0; 30],
                };
                // SAFETY: the renderer's device, and a structure of the version it names.
                let answer = unsafe { (calls.set_sleep_mode)(calls.device as *mut c_void, &mut mode) };
                if answer == 0 { Ok(()) } else { Err(answer.to_string()) }
            }
        }
    }

    /// Whether it did.
    fn sleep(&self, frame: u64) -> bool {
        match self {
            Api::Streamline => super::streamline::sleep(frame),
            // SAFETY: the renderer's device.
            Api::Driver(calls) => unsafe { (calls.sleep)(calls.device as *mut c_void) == 0 },
        }
    }

    fn marker(&self, frame: u64, kind: Kind) -> bool {
        match self {
            Api::Streamline => super::streamline::marker(kind as u32, frame),
            Api::Driver(calls) => {
                let mut marker = Marker { version: version::<Marker>(), frame, kind: kind as u32, rest: [0; 8] };
                // SAFETY: the renderer's device, and a structure of the version it names.
                unsafe { (calls.marker)(calls.device as *mut c_void, &mut marker) == 0 }
            }
        }
    }
}

struct Calls {
    /// (It lives as long as the process.)
    device: usize,
    set_sleep_mode: unsafe extern "C" fn(*mut c_void, *mut SleepMode) -> i32,
    sleep: unsafe extern "C" fn(*mut c_void) -> i32,
    marker: unsafe extern "C" fn(*mut c_void, *mut Marker) -> i32,
    /// (A driver may be too old for these two.)
    beside: Option<unsafe extern "C" fn(*mut c_void, u32) -> i32>,
    async_marker: Option<unsafe extern "C" fn(*mut c_void, *mut AsyncMarker) -> i32>,
}

const OFF: u8 = 0;
const ON: u8 = 1;
const BOOST: u8 = 2;
/// The driver has not been told anything yet.
const NOTHING: u8 = u8::MAX;

/// Looked for when the mode is first to be on.
static API: OnceLock<Result<Api, String>> = OnceLock::new();
static WANTED: AtomicU8 = AtomicU8::new(ON);
static GIVEN: AtomicU8 = AtomicU8::new(NOTHING);
static ACTIVE: AtomicBool = AtomicBool::new(false);

/// What the setting says: 0 off, 1 on, 2 on with the card at its highest clock; none: on. Any thread, any time: the engine's next thread that comes by
/// tells the driver.
pub(crate) fn set(value: Option<f64>) {
    WANTED.store(mode(value), Relaxed);
}

/// The mode the driver is in, by the same numbers.
pub(super) fn now() -> u8 {
    if ACTIVE.load(Relaxed) { GIVEN.load(Relaxed) } else { OFF }
}

fn mode(value: Option<f64>) -> u8 {
    match value {
        None => ON,
        Some(v) if v >= 1.5 => BOOST,
        Some(v) if v >= 0.5 => ON,
        Some(_) => OFF,
    }
}

fn api() -> Option<&'static Api> {
    let wanted = needed(WANTED.load(Relaxed), super::streamline::active());
    if GIVEN.load(Acquire) != wanted {
        give(wanted);
    }
    if ACTIVE.load(Relaxed) { API.get()?.as_ref().ok() } else { None }
}

/// The least time from one frame of the game to the next that the driver keeps to, in microseconds; 0 is none. `POLKA_REFLEX_LIMIT=<1000 to 200000>`,
/// after VODKA's `LARP_SL_REFLEX_LIMIT` (GPL-3.0-or-later), whose `base` and `output` are not here: a number only.
fn limit_us() -> u32 {
    static LIMIT: OnceLock<u32> = OnceLock::new();
    *LIMIT.get_or_init(|| limit_of(&std::env::var("POLKA_REFLEX_LIMIT").unwrap_or_default()))
}

fn limit_of(value: &str) -> u32 {
    match value.trim() {
        "" | "0" | "off" => 0,
        other => match other.parse::<u32>() {
            Ok(us @ 1_000..=200_000) => us,
            _ => {
                tracing::warn!("Reflex: POLKA_REFLEX_LIMIT={value} is no time from 1000 to 200000 microseconds: no limit");
                0
            }
        },
    }
}

/// Streamline lets the driver decide by the markers too. Off as in its own header and in VODKA (`LARP_SL_REFLEX_MARKERS_OPT`); `POLKA_REFLEX_MARKERS_OPT=1`
/// to try it.
fn markers_decide() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| std::env::var("POLKA_REFLEX_MARKERS_OPT").is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "1" | "on" | "true")))
}

/// (Streamline makes no pictures without it.)
fn needed(wanted: u8, streamline: bool) -> u8 {
    if streamline { wanted.max(ON) } else { wanted }
}

#[cold]
fn give(wanted: u8) {
    static ONE: Mutex<()> = Mutex::new(());
    let _one = ONE.lock().unwrap_or_else(PoisonError::into_inner);
    if GIVEN.load(Relaxed) == wanted {
        return;
    }
    let on = wanted != OFF;
    let api = if on { Some(API.get_or_init(load)) } else { API.get() };
    let active = match api {
        None => false,
        Some(Err(why)) => {
            if on {
                tracing::info!("Reflex: not there: {why}");
            }
            false
        }
        Some(Ok(api)) => {
            let boost = wanted == BOOST;
            let through = if matches!(api, Api::Streamline) { ", through Streamline" } else { "" };
            let answer = api.mode(on, boost);
            match &answer {
                Err(why) => tracing::warn!("Reflex: the low latency mode is refused{through}: {why}"),
                Ok(()) => tracing::info!("Reflex: low latency mode {}{through}", if boost { "on, with boost" } else if on { "on" } else { "off" }),
            }
            on && answer.is_ok()
        }
    };
    if !active {
        // (Numbers of before are not to come up when it is on again.)
        BUILT.store(0, Relaxed);
        FRAME.store(0, Relaxed);
        *submitting() = Submitting::new();
    }
    ACTIVE.store(active, Relaxed);
    GIVEN.store(wanted, Release);
}

fn load() -> Result<Api, String> {
    if super::streamline::active() {
        return Ok(Api::Streamline);
    }
    let device = &super::card::get().ok_or("there is no device")?.device;
    // SAFETY: plain queries about the card the device is of.
    let vendor = unsafe {
        let factory: IDXGIFactory4 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0)).map_err(|e| format!("which card it is: {e}"))?;
        let card: IDXGIAdapter1 = factory.EnumAdapterByLuid(device.GetAdapterLuid()).map_err(|e| format!("which card it is: {e}"))?;
        card.GetDesc1().map_err(|e| format!("which card it is: {e}"))?.VendorId
    };
    if vendor != NVIDIA {
        return Err("the card is not NVIDIA's".into());
    }
    let driver = Driver::load().map_err(|why| why.0)?;
    // SAFETY: the driver's functions of these numbers, with their signatures from `nvapi.h`.
    unsafe {
        Ok(Api::Driver(Calls {
            device: device.as_raw() as usize,
            set_sleep_mode: driver.get(SET_SLEEP_MODE).map_err(|why| why.0)?,
            sleep: driver.get(SLEEP).map_err(|why| why.0)?,
            marker: driver.get(SET_LATENCY_MARKER).map_err(|why| why.0)?,
            beside: driver.get(NOTIFY_QUEUE_BESIDE).ok(),
            async_marker: driver.get(SET_ASYNC_MARKER).ok(),
        }))
    }
}

// ---- The frames' numbers ------------------------------------------------------------------------------------------------------------------

/// The last number given; the first is 1.
static LAST: AtomicU64 = AtomicU64::new(0);

fn number() -> u64 {
    LAST.fetch_add(1, Relaxed) + 1
}

/// The tick that runs, the last one that turned the heaps, and the frame that is built and that nobody draws yet (0: none).
static TICK: AtomicU64 = AtomicU64::new(0);
/// The tick whose simulation is not over yet, as far as the driver knows (0: none).
static SIMULATED: AtomicU64 = AtomicU64::new(0);
static TURNED: AtomicU64 = AtomicU64::new(0);
static BUILT: AtomicU64 = AtomicU64::new(0);
/// See [`frame`].
static FRAME: AtomicU64 = AtomicU64::new(0);

/// The number of the frame the card is being fed with now, which is the one in the markers of its present; it stays until the next frame begins.
/// 0: the mode is off, or not there.
#[allow(dead_code)]
pub(crate) fn frame() -> u64 {
    if ACTIVE.load(Relaxed) { FRAME.load(Relaxed) } else { 0 }
}

/// So many frames wait at the most; more are of items that never came.
const POSTED: usize = 4;

/// Numbers, and whether a tick gave them.
struct Submitting {
    posted: VecDeque<(u64, bool)>,
    current: Option<(u64, bool)>,
}

impl Submitting {
    const fn new() -> Submitting {
        Submitting { posted: VecDeque::new(), current: None }
    }

    /// The frame with number `built` is drawn from here on (0: nobody built it).
    fn post(&mut self, built: u64) {
        self.posted.push_back(if built != 0 { (built, true) } else { (number(), false) });
        while self.posted.len() > POSTED {
            self.posted.pop_front();
        }
    }

    fn begin(&mut self) -> u64 {
        let next = self.posted.pop_front().unwrap_or_else(|| (number(), false));
        self.current = Some(next);
        next.0
    }

    fn present(&mut self) -> (u64, bool) {
        self.current.take().unwrap_or_else(|| (number(), false))
    }
}

static SUBMITTING: Mutex<Submitting> = Mutex::new(Submitting::new());

fn submitting() -> MutexGuard<'static, Submitting> {
    SUBMITTING.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Since the last line: sleeps, their microseconds, the longest; presents with a tick's number, and with one of their own; calls refused.
static COUNTS: [AtomicU64; 6] = [const { AtomicU64::new(0) }; 6];

fn mark(api: &Api, frame: u64, kind: Kind) {
    COUNTS[5].fetch_add((!api.marker(frame, kind)).into(), Relaxed);
}

/// Off, the tick does not wait. Then the driver makes the wait in the window's present, and with generated pictures three in four of those come too late to
/// be shown: 51 pictures a second instead of 125 (12-25). So it is on unless that is to be measured again.
static SLEEPS: Switch = Switch::new("POLKA_REFLEX_SLEEP", "the game's tick waits as long as the driver says (Reflex)");

/// We make pictures between the engine's ourselves (not Streamline).
static GENERATES: AtomicBool = AtomicBool::new(false);

/// The driver takes each present of a generated picture for a frame, and its wait before a tick is then nothing or most of a frame. (As Darner has it.)
static OWN_WAIT: Switch = Switch::new("POLKA_OWN_WAIT", "while pictures are generated a tick waits by our own reckoning, not the driver's (Reflex)");

/// Whether we make pictures between the engine's from here on.
pub(super) fn generates(ours: bool) {
    if GENERATES.swap(ours, Relaxed) != ours {
        super::lead::anew();
        if ACTIVE.load(Relaxed)
            && OWN_WAIT.on()
            && let Some(Ok(api @ Api::Driver(_))) = API.get()
        {
            // (Its own way to wait would only come on top of ours. Boost and the markers stay.)
            let answer = api.mode(!ours, GIVEN.load(Relaxed) == BOOST);
            tracing::info!(
                "Reflex: {} ({})",
                if ours { "pictures are generated, and the wait before a tick is ours from here on" } else { "no pictures are generated, and the wait before a tick is the driver's again" },
                answer.map_or_else(|why| format!("refused: {why}"), |()| "done".to_owned())
            );
        }
    }
}

/// Whether ticks wait by our own reckoning ([`super::lead`]).
pub(super) fn ours() -> bool {
    ACTIVE.load(Relaxed) && GENERATES.load(Relaxed) && OWN_WAIT.on() && matches!(API.get(), Some(Ok(Api::Driver(_))))
}

/// Lately, in microseconds: how long the driver's wait before a tick was, and how long it was from one tick to the next. (Each a mean that follows
/// slowly.)
static HELD: [AtomicU64; 2] = [AtomicU64::new(0), AtomicU64::new(0)];

fn held(began: Instant, slept: u64) {
    static LAST: Mutex<Option<Instant>> = Mutex::new(None);
    let between = LAST.lock().unwrap_or_else(PoisonError::into_inner).replace(began).map_or(0, |last| began.saturating_duration_since(last).as_micros() as u64);
    stuck(slept, between);
    for (mean, now) in HELD.iter().zip([slept, between]) {
        let before = mean.load(Relaxed);
        mean.store(if before == 0 { now } else { (before * 15 + now) / 16 }, Relaxed);
    }
}

/// How many more ticks go without the driver's wait.
static LET_GO: AtomicU64 = AtomicU64::new(0);

/// Seen on an RTX 4060 (12-26) in the game's pause menu and map: 79 draws a frame, the card works 3 ms, and the driver's wait before each tick is
/// 37 ms of a frame's 42.7, so the menu runs at 23 fps for as long as it is open; setting the mode anew does not end it. A wait of more than seven
/// tenths of a frame of 35 ms or longer leaves the frame's own work under 13 ms, so nothing but the wait makes the frame that long. After thirty
/// such ticks in a row the driver's wait is left out for the next 600. `POLKA_REFLEX_LET_GO=0`: never.
fn stuck(slept: u64, between: u64) {
    static IN_A_ROW: AtomicU64 = AtomicU64::new(0);
    static OFF_BY_PLAYER: OnceLock<bool> = OnceLock::new();
    // (12-26, the same card on another day: 30.4 ms of 36.6 in the map, 27 fps. A limit of 30 frames a second makes frames of 33.3 ms, which stay
    // under this.)
    if between < 35_000 || slept * 10 < between * 7 {
        IN_A_ROW.store(0, Relaxed);
        return;
    }
    if IN_A_ROW.fetch_add(1, Relaxed) + 1 < 30 || *OFF_BY_PLAYER.get_or_init(|| std::env::var("POLKA_REFLEX_LET_GO").is_ok_and(|v| matches!(v.trim(), "0" | "off"))) {
        return;
    }
    IN_A_ROW.store(0, Relaxed);
    LET_GO.store(600, Relaxed);
    tracing::warn!(
        "Reflex: the driver's wait is {:.1} ms of each frame's {:.1} for thirty frames in a row: the next 600 frames go without it",
        slept as f64 / 1000.0,
        between as f64 / 1000.0
    );
}

/// The card's clock says how much of a frame's time its graphics queue worked. Seen on an RTX 4060 with generated pictures (12-25): the driver's wait
/// before a tick stays at 32 ms of a frame's 45 for as long as the game runs, while the card works less than half of that time, and only a new start
/// of the game ends it. So when frames are that long, most of that is the driver's wait and the card is not busy, the low latency mode is set anew:
/// off and on again, which makes the driver measure afresh. No more often than every twenty seconds. `POLKA_REFLEX_ANEW=0`: never.
pub(super) fn card_worked(worked_ms: f64, all_ms: f64) {
    static LAST: Mutex<Option<Instant>> = Mutex::new(None);
    static OFF_BY_PLAYER: OnceLock<bool> = OnceLock::new();
    const LONG: u64 = 40_000;
    let [slept, between] = [HELD[0].load(Relaxed), HELD[1].load(Relaxed)];
    // (`all_ms` is the time the card's work spans, not the frame's: a frame of 48 ms whose work spans 36 would look busy by it.)
    let _ = all_ms;
    if !ACTIVE.load(Relaxed) || ours() || between < LONG || slept * 10 < between * 6 || worked_ms * 1000.0 >= between as f64 * 0.75 {
        return;
    }
    if *OFF_BY_PLAYER.get_or_init(|| std::env::var("POLKA_REFLEX_ANEW").is_ok_and(|v| matches!(v.trim(), "0" | "off"))) {
        return;
    }
    let mut last = LAST.lock().unwrap_or_else(PoisonError::into_inner);
    if last.is_some_and(|at| at.elapsed() < std::time::Duration::from_secs(20)) {
        return;
    }
    *last = Some(Instant::now());
    let Some(api) = api() else { return };
    let boost = GIVEN.load(Relaxed) == BOOST;
    let answer = api.mode(false, false).and_then(|()| api.mode(true, boost));
    tracing::warn!(
        "Reflex: the driver holds each frame back {:.1} ms of {:.1} while the card works {worked_ms:.1} ms of {all_ms:.1}: the low latency mode is set anew ({})",
        slept as f64 / 1000.0,
        between as f64 / 1000.0,
        answer.map_or_else(|why| format!("refused: {why}"), |()| "done".to_owned())
    );
    for mean in &HELD {
        mean.store(0, Relaxed);
    }
}

fn tick_begins() {
    let Some(api) = api() else { return };
    let frame = number();
    // (Streamline paces its pictures by it.)
    if ours() {
        let began = Instant::now();
        super::lead::waits(frame);
        let slept = began.elapsed().as_micros() as u64;
        COUNTS[0].fetch_add(1, Relaxed);
        COUNTS[1].fetch_add(slept, Relaxed);
        COUNTS[2].fetch_max(slept, Relaxed);
    } else if matches!(api, Api::Driver(_)) && LET_GO.load(Relaxed) > 0 {
        LET_GO.fetch_sub(1, Relaxed);
    } else if SLEEPS.on() || matches!(api, Api::Streamline) {
        let began = Instant::now();
        let done = api.sleep(frame);
        let slept = began.elapsed().as_micros() as u64;
        COUNTS[0].fetch_add(1, Relaxed);
        COUNTS[1].fetch_add(slept, Relaxed);
        COUNTS[2].fetch_max(slept, Relaxed);
        COUNTS[5].fetch_add((!done).into(), Relaxed);
        held(began, slept);
    }
    TICK.store(frame, Relaxed);
    SIMULATED.store(frame, Relaxed);
    super::lead::begins(frame);
    mark(api, frame, Kind::SimulationStart);
}

/// A tick that builds a frame, as the engine has it, and the frame begins on the thread that feeds the card.
#[cfg(test)]
pub(super) fn a_frame() {
    tick_begins();
    frame_built();
    tick_ends();
    submitting().post(BUILT.swap(0, Relaxed));
    submit_begin();
}

/// The simulation of `frame` is over: that is said once.
fn simulated(frame: u64) {
    if frame != 0
        && SIMULATED.compare_exchange(frame, 0, Relaxed, Relaxed).is_ok()
        && let Some(api) = api()
    {
        mark(api, frame, Kind::SimulationEnd);
    }
}

/// (A tick that built no frame has not said it yet.)
fn tick_ends() {
    simulated(TICK.swap(0, Relaxed));
}

/// The frame heaps turn: the tick has built its frame. (Outside of a tick, and at its second turn, nothing.)
pub(super) fn frame_built() {
    let frame = TICK.load(Relaxed);
    if frame != 0 && TURNED.swap(frame, Relaxed) != frame {
        simulated(frame);
        super::lead::built(frame);
        BUILT.store(frame, Relaxed);
    }
}

/// The thread that feeds the card begins a frame.
pub(super) fn submit_begin() {
    let Some(api) = api() else { return };
    let frame = submitting().begin();
    FRAME.store(frame, Relaxed);
    mark(api, frame, Kind::SubmitStart);
}

/// The frame's last list went to the card: its number, for [`present_begin`] (0: the mode is off).
pub(super) fn submitted() -> u64 {
    let Some(api) = api() else { return 0 };
    let (frame, ticked) = submitting().present();
    FRAME.store(frame, Relaxed);
    COUNTS[if ticked { 3 } else { 4 }].fetch_add(1, Relaxed);
    mark(api, frame, Kind::SubmitEnd);
    super::lead::whole(frame);
    frame
}

/// Right before the window is given the engine's own picture of the frame of this number.
pub(super) fn present_begin(frame: u64) {
    if let Some(api) = api().filter(|_| frame != 0) {
        mark(api, frame, Kind::PresentStart);
    }
}

pub(super) fn present_end(frame: u64) {
    if let Some(api) = api().filter(|_| frame != 0) {
        mark(api, frame, Kind::PresentEnd);
    }
}

static HANDED: Switch = Switch::new("POLKA_REFLEX_HANDED", "Reflex is told of a frame's present as it is handed over, not when its turn comes behind the generated pictures");

/// The frame is on its way to the window, where the pictures generated before it are shown first, each at its time. To the driver that is its present:
/// told of the later one it takes three quarters of a frame's time for a queue of frames that wait, and holds the engine back until there is none, which
/// there always is. No frame was faster then than the slowest had been (42.9, 36.0 and 33.7 ms, whatever was drawn). Whether it was told.
pub(super) fn handed_over(frame: u64) -> bool {
    if frame == 0 || !HANDED.on() {
        return false;
    }
    present_begin(frame);
    present_end(frame);
    true
}

/// `POLKA_REFLEX_BESIDE=0`: the driver is not told which presents are of generated pictures.
fn tells_of_generated() -> bool {
    static TELLS: OnceLock<bool> = OnceLock::new();
    *TELLS.get_or_init(|| !std::env::var("POLKA_REFLEX_BESIDE").is_ok_and(|v| v.trim() == "0"))
}

/// The driver's word on the window's own queue: whether it takes that one as beside the engine's frames. Asked once for each such queue, when the mode
/// is on.
#[derive(Default)]
pub(super) struct Beside {
    /// None: not asked yet.
    taken: Option<bool>,
    presents: u64,
    refused: u32,
}

impl Beside {
    /// So many refusals one after the other, and no present is marked any more.
    const ENOUGH: u32 = 64;

    /// Around the present of a generated picture of the engine's frame `frame`, on `queue`.
    pub(super) fn begins(&mut self, queue: &ID3D12CommandQueue, frame: u64) -> bool {
        let Some(Api::Driver(api)) = api().filter(|_| frame != 0 && tells_of_generated()) else { return false };
        if !*self.taken.get_or_insert_with(|| beside(api, queue)) || self.refused >= Self::ENOUGH {
            return false;
        }
        self.presents += 1;
        self.mark(api, queue, frame, Kind::BesideStart)
    }

    /// If [`Self::begins`] said yes.
    pub(super) fn ends(&mut self, queue: &ID3D12CommandQueue, frame: u64) {
        if let Some(Api::Driver(api)) = api() {
            self.mark(api, queue, frame, Kind::BesideEnd);
        }
    }

    fn mark(&mut self, api: &Calls, queue: &ID3D12CommandQueue, frame: u64, kind: Kind) -> bool {
        let Some(call) = api.async_marker else { return false };
        let mut marker = AsyncMarker { version: version::<AsyncMarker>(), frame, kind: kind as u32, present: self.presents, rest: [0; 56] };
        // SAFETY: a live queue, and a structure of the version it names.
        let answer = unsafe { call(queue.as_raw(), &mut marker) };
        if answer == 0 {
            self.refused = 0;
            return true;
        }
        self.refused += 1;
        if self.refused == 1 || self.refused == Self::ENOUGH {
            let then = if self.refused == 1 { "" } else { ", every time: they are not marked any more" };
            tracing::warn!("Reflex: the driver refuses the marker of a generated picture's present: {answer}{then}");
        }
        false
    }
}

/// The driver's word on the queue that makes neural rendering and the generated pictures beside the engine's next frame ([`super::beside`]): asked once,
/// when the mode is on. Not told of it, the driver takes that work for the frame's own and may let the engine sleep until it is done, which is the time
/// that queue is there to save. `POLKA_REFLEX_LATE=0`: it is not told.
#[derive(Default)]
pub(super) struct LeftOut(Option<bool>);

impl LeftOut {
    pub(super) fn tell(&mut self, queue: &ID3D12CommandQueue) {
        /// `NV_OUT_OF_BAND_CQ_TYPE`: nothing on it counts for a frame.
        const IGNORED: u32 = 2;
        if self.0.is_some() || std::env::var("POLKA_REFLEX_LATE").is_ok_and(|v| v.trim() == "0") {
            return;
        }
        let Some(Api::Driver(api)) = api() else { return };
        let Some(call) = api.beside else {
            self.0 = Some(false);
            return;
        };
        // SAFETY: a live queue.
        let answer = unsafe { call(queue.as_raw(), IGNORED) };
        self.0 = Some(answer == 0);
        if answer == 0 {
            tracing::info!("Reflex: the queue beside the engine's is left out of the frames' times");
        } else {
            tracing::warn!("Reflex: the driver does not leave the queue beside the engine's out of the frames' times: {answer}");
        }
    }
}

fn beside(api: &Calls, queue: &ID3D12CommandQueue) -> bool {
    /// `NV_OUT_OF_BAND_CQ_TYPE`: it draws and presents, or it only presents.
    const DRAWS_AND_PRESENTS: u32 = 3;
    const PRESENTS: u32 = 1;
    let (Some(call), Some(_)) = (api.beside, api.async_marker) else {
        tracing::info!("Reflex: this driver has no word for generated pictures");
        return false;
    };
    // SAFETY: a live queue. (The second is asked for only if the first is refused.)
    let mut refused = [DRAWS_AND_PRESENTS, PRESENTS].into_iter().map(|kind| unsafe { call(queue.as_raw(), kind) }).take_while(|&answer| answer != 0);
    if let (Some(first), Some(second)) = (refused.next(), refused.next()) {
        tracing::warn!("Reflex: the driver does not take the window's queue as one beside the engine's frames: {first}, {second}");
        return false;
    }
    tracing::info!("Reflex: the window's queue is beside the engine's frames, and generated pictures are marked");
    true
}

/// What was counted since the last line; none while the mode is off.
pub(super) fn line() -> Option<String> {
    let [sleeps, slept, longest, ticked, own, refused] = COUNTS.each_ref().map(|c| c.swap(0, Relaxed));
    ACTIVE.load(Relaxed).then(|| {
        let each = slept as f64 / 1000.0 / sleeps.max(1) as f64;
        format!(
            "Reflex: {sleeps} sleeps before a tick, {each:.1} ms each, the longest {:.1} ms; {ticked} presents with a tick's number, {own} with one of their own; {refused} calls refused",
            longest as f64 / 1000.0
        )
    })
}

// ---- What the engine calls ----------------------------------------------------------------------------------------------------------------

static TICKING: AtomicUsize = AtomicUsize::new(0);
static POSTING: AtomicUsize = AtomicUsize::new(0);

/// In place of the engine's tick of the game in play, which reads the pads, moves the world and builds the frame.
extern "system" fn ticking(state: usize) -> usize {
    // SAFETY: what the detour left there: the engine's function, with this signature.
    let original: extern "system" fn(usize) -> usize = unsafe { std::mem::transmute(TICKING.load(Acquire)) };
    tick_begins();
    let done = original(state);
    tick_ends();
    done
}

/// In place of the engine's function by which the thread that draws begins a frame. `token`: 0 for a new one; one that is shown again has its own, and no
/// beginning on the thread that feeds the card. (The upscaler asks for its resets here: a function's place can be taken once.)
extern "system" fn posting(token: u64) -> u64 {
    // SAFETY: as above.
    let original: extern "system" fn(u64) -> u64 = unsafe { std::mem::transmute(POSTING.load(Acquire)) };
    super::upscaler::frame_begins();
    let built = BUILT.swap(0, Relaxed);
    if token == 0 && ACTIVE.load(Relaxed) {
        super::lead::drawn(built);
        submitting().post(built);
    }
    original(token)
}

/// Without the first there is no sleep, without the second frames have numbers of their own: the game runs either way.
///
/// # Safety
/// `base` is where the program of `hooks` is mapped; nothing of it runs yet.
pub unsafe fn install(base: usize, hooks: &'static Hooks) {
    for (f, ours, original, what) in [
        (&hooks.ingame_tick, ticking as *const () as usize, &TICKING, "the tick of the game"),
        (&hooks.post_frame_token, posting as *const () as usize, &POSTING, "the beginning of a frame that is drawn"),
    ] {
        let Some(f) = f else {
            tracing::warn!("Reflex: {what} is not in the table for this build");
            continue;
        };
        // SAFETY: by contract; the bytes are compared.
        if let Err(e) = unsafe { darner_loader::detour(base + f.rva, f.entry, f.rip_relative, ours, original) } {
            tracing::warn!("Reflex: {what} at +{:#x}: {e}", f.rva);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_setting_has_three_values_and_is_on_by_itself() {
        assert_eq!([None, Some(0.0), Some(1.0), Some(2.0)].map(mode), [ON, OFF, ON, BOOST]);
    }

    #[test]
    fn a_limit_is_a_time_in_microseconds_or_none() {
        assert_eq!(["", "off", "0", "10000", "999", "base", " 4000 "].map(limit_of), [0, 0, 0, 10_000, 0, 0, 4_000]);
    }

    #[test]
    fn with_streamline_it_is_never_off() {
        assert_eq!([OFF, ON, BOOST].map(|m| needed(m, true)), [ON, ON, BOOST]);
        assert_eq!([OFF, ON, BOOST].map(|m| needed(m, false)), [OFF, ON, BOOST]);
    }

    #[test]
    fn structures_say_their_size_and_lie_as_the_driver_has_them() {
        assert_eq!((version::<SleepMode>(), version::<Marker>()), (0x1_002c, 0x1_0058));
        assert_eq!((std::mem::offset_of!(SleepMode, least_us), std::mem::offset_of!(SleepMode, markers)), (8, 12));
        assert_eq!((std::mem::offset_of!(Marker, frame), std::mem::offset_of!(Marker, kind)), (8, 16));
        assert_eq!((version::<AsyncMarker>(), std::mem::offset_of!(AsyncMarker, present), std::mem::offset_of!(AsyncMarker, rest)), (0x1_0058, 24, 32));
    }

    #[test]
    fn a_ticks_number_arrives_at_its_present() {
        let mut s = Submitting::new();
        // Two frames on their way: the older one is first.
        s.post(1001);
        s.post(1002);
        assert_eq!((s.begin(), s.present()), (1001, (1001, true)));
        assert_eq!((s.begin(), s.present()), (1002, (1002, true)));
        // Nobody built it, or it never began: a number of its own, each time another.
        s.post(0);
        let own = s.begin();
        assert_eq!(s.present(), (own, false));
        assert!(s.present().0 > own);
        // Items that never came are dropped, the oldest first.
        (1..=6).for_each(|n| s.post(2000 + n));
        assert_eq!((s.posted.len(), s.begin()), (POSTED, 2003));
    }

    #[test]
    fn heaps_that_turn_outside_of_a_tick_build_nothing() {
        frame_built();
        assert_eq!(BUILT.load(Relaxed), 0);
        TICK.store(7, Relaxed);
        SIMULATED.store(7, Relaxed);
        frame_built();
        assert_eq!(SIMULATED.load(Relaxed), 0, "its simulation is over there");
        assert_eq!(BUILT.swap(0, Relaxed), 7);
        frame_built();
        assert_eq!(BUILT.load(Relaxed), 0, "its second turn");
        TICK.store(0, Relaxed);
        assert_eq!(frame(), 0, "the mode is off");
    }
}
