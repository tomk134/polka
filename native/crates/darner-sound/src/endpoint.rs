//! The output the engine plays through, when the one Windows names will not do.
//!
//! The engine plays through Windows' spatial sound and asks the default output for it, no other. Some outputs have none (those that programs of
//! headsets put in the place of the real ones, for example), and the game would stay silent. The engine's own function goes first here, as always;
//! only when it fails are other ways tried, each through that same function: the same output with the engine's switch for plain stereo, then every
//! other output there is, the likeliest first.
//!
//! When it begins the engine asks once. When it has lost an output later (one was unplugged, or Windows names another), a thread of its own asks
//! ten times a second until something works. An output that was just plugged in may need a moment, and must not lose the game's sound to another
//! one for that: so then it is tried alone for a second, and what is wrong is said once and not each time.
//!
//! Its thread begins to ask when Windows reports a change of outputs or when a stream breaks off, and there is neither if none was ever begun, or if
//! another program had the right output for itself and gives it back. So somebody here tells the engine then ([`watch`]).
//!
//! Two things come before the output Windows names. The player may have chosen a kind of output ([`play_on`]): the game plays on that one while there
//! is one. And a controller is no loudspeaker for the game: Windows makes it the usual output when it is plugged in, and two of its channels are its
//! motors. The game's sound keeps off it ([`off_the_pad`]) unless the player listens there, and is in plain stereo if it has to go there.
//! (`POLKA_DS_GAME_AUDIO=1`: it may.) Both are Polka's; what was learned there is from larpcity/larp's `spatial_fallback.rs` (GPL-3.0-or-later).
use std::ffi::c_void;
use std::sync::atomic::{AtomicBool, AtomicU8, AtomicU32, AtomicUsize, Ordering::*};
use std::sync::{Condvar, Mutex};
use std::time::{Duration, Instant};

use windows::Win32::Foundation::PROPERTYKEY;
use windows::Win32::Media::Audio::{
    AUDCLNT_SHAREMODE_SHARED, DEVICE_STATE_ACTIVE, IAudioClient, IMMDevice, IMMDeviceEnumerator, ISpatialAudioClient, MMDeviceEnumerator, eCommunications,
    eConsole, eMultimedia, eRender,
};
use windows::Win32::System::Com::StructuredStorage::{PROPVARIANT, PropVariantClear};
use windows::Win32::System::Com::{CLSCTX_ALL, COINIT_MULTITHREADED, CoCreateInstance, CoInitializeEx, CoTaskMemFree, STGM_READ};
use windows::Win32::System::Variant::{VT_LPWSTR, VT_UI4};
use windows::core::{GUID, HSTRING, Interface};

use crate::{controller, guard, lock, program};

/// The engine's function: its object, the output, whether that is worn on the head, whether it is another than before, its settings; whether it
/// worked ([`yes`]).
type Begin = unsafe extern "system" fn(*mut c_void, *mut c_void, u32, u32, *const c_void) -> u32;

/// Where it can be called once ours stands in its place.
pub static ENGINES: AtomicUsize = AtomicUsize::new(0);

/// The engine's yes or no is the lowest byte; the others are whatever was in the register.
fn yes(word: u32) -> bool {
    word & 0xFF != 0
}

/// Failures in a row. It begins as if there had been [`PATIENCE`] of them already, for at the start the engine asks only once.
static FAILED: AtomicU32 = AtomicU32::new(PATIENCE);
/// So many failures are the engine's own matter; after them others are tried, at the next one and then at every so many.
const PATIENCE: u32 = 10;
const EVERY: u32 = 20;

/// At a failure with so many `before` it: whether to try other outputs, and whether to say why.
fn others_too(before: u32) -> (bool, bool) {
    let more = before.checked_sub(PATIENCE);
    (more.is_some_and(|more| more.is_multiple_of(EVERY)), more == Some(0))
}

/// # Safety
/// The engine's arguments.
pub unsafe extern "system" fn begin(this: *mut c_void, output: *mut c_void, worn: u32, changed: u32, settings: *const c_void) -> u32 {
    match ENGINES.load(Acquire) {
        0 => 0,
        // SAFETY: the engine's function, whose place this one took, and its own arguments.
        engines => unsafe { begin_with(std::mem::transmute::<usize, Begin>(engines), this, output, worn, changed, settings) },
    }
}

/// # Safety
/// The engine's function and arguments.
unsafe fn begin_with(engines: Begin, this: *mut c_void, output: *mut c_void, worn: u32, changed: u32, settings: *const c_void) -> u32 {
    // SAFETY: by contract; only the output and how it is worn may be others.
    let begin = move |output, worn| unsafe { engines(this, output, worn, changed, settings) };
    // SAFETY: the output is the engine's as long as it is in here.
    let named = unsafe { IMMDevice::from_raw_borrowed(&output) };
    lock(&WATCH).moves = false;
    guard((), || rich_again(named));
    // SAFETY: the engine's object, as above.
    if let Some((answer, now)) = guard(None, || unsafe { before_windows(this, named, worn, program::stereo_switch(), &begin) }) {
        if yes(answer) {
            FAILED.store(0, Relaxed);
        }
        became(this, now);
        return answer;
    }
    let mut answer = begin(output, worn);
    if yes(answer) {
        tracing::info!("sound: plays on the output Windows names (worn on the head: {}, another than before: {})", yes(worn), yes(changed));
        guard((), || played(named.and_then(id_of), worn));
        became(this, Now::Plays);
    } else if let (true, say) = others_too(FAILED.fetch_add(1, Relaxed)) {
        answer = guard(0, || {
            let (answer, now) = elsewhere(named, worn, program::stereo_switch(), &begin, say);
            became(this, now);
            answer
        });
    }
    if yes(answer) {
        FAILED.store(0, Relaxed);
    }
    answer
}

// ---- What comes before the output Windows names -------------------------------------------------------------------------------------------

/// Where the game's sound plays, as the player chooses it.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum Place {
    /// The output Windows names.
    #[default]
    Windows,
    Headphones,
    Speakers,
}

static CHOSEN: AtomicU8 = AtomicU8::new(Place::Windows as u8);

/// The player chooses the kind of output the game plays on: from now on, or from when the engine first begins one.
pub fn play_on(place: Place) {
    if CHOSEN.swap(place as u8, AcqRel) == place as u8 {
        return;
    }
    let mut watch = lock(&WATCH);
    if watch.object == 0 {
        return;
    }
    watch.moves = true;
    watch.somebody();
    drop(watch);
    BECAME.notify_one();
}

/// The kind of output the player chose.
pub fn chosen() -> Place {
    match CHOSEN.load(Acquire) {
        1 => Place::Headphones,
        2 => Place::Speakers,
        _ => Place::Windows,
    }
}

/// The outputs that are what the player chose, the likeliest first. Headphones: a headset's own (often for its talk) after plain ones. Speakers: those
/// at the PC's own jack before others, one that is no device last. Never a controller's.
fn of_the_kind(outputs: &[Output], place: Place, usual: Option<&str>) -> Vec<usize> {
    let rank = |output: &Output| match (place, output.form) {
        _ if output.controller => None,
        (Place::Headphones, Some(3)) => Some((0, 0)),
        (Place::Headphones, Some(5)) => Some((1, 0)),
        (Place::Speakers, Some(form @ (1 | 2 | 8))) => {
            let bus = match output.bus.as_deref() {
                Some("HDAUDIO") => 0,
                Some("ROOT") => 2,
                _ => 1,
            };
            Some((bus, u32::from(form != 1)))
        }
        _ => None,
    };
    let is_usual = |output: &Output| usual.is_some() && output.id.as_deref() == usual;
    let mut found: Vec<_> = outputs.iter().enumerate().filter_map(|(at, output)| Some((rank(output)?, !is_usual(output), at))).collect();
    found.sort_unstable();
    found.into_iter().map(|(.., at)| at).collect()
}

/// The output of the game's sound that played last and is no controller's, and how it is worn.
static LAST: Mutex<Option<(String, u32)>> = Mutex::new(None);

fn played(id: Option<String>, worn: u32) {
    if let Some(id) = id {
        *lock(&LAST) = Some((id, worn));
    }
}

/// The engine's counts of its streams and of its rings of samples for the output, in the object it is a part of.
const STREAMS: usize = 0x4FC;
const RINGS: usize = 0x52C;

/// Whether the engine's function may be called again. Every way out of it after a failure gives back all it had. With rings left over it would give
/// the same one back again and again, and never return.
///
/// # Safety
/// `this` is the engine's object.
unsafe fn is_empty(this: *const c_void) -> bool {
    // SAFETY: two fields inside the object, by contract.
    let left = [STREAMS, RINGS].map(|at| unsafe { this.byte_add(at).cast::<u32>().read_unaligned() });
    if left != [0, 0] {
        once!(warn, "sound: an output that failed left {} streams and {} rings behind: no other was tried then", left[0], left[1]);
    }
    left == [0, 0]
}

/// Begins on `output`; if it will not, in plain stereo. A controller's is only ever begun in stereo: its other two channels are its motors.
///
/// # Safety
/// `this` and `switch` are the engine's.
unsafe fn begin_on(this: *mut c_void, raw: *mut c_void, output: &Output, worn: u32, switch: *mut u8, begin: &dyn Fn(*mut c_void, u32) -> u32) -> u32 {
    rich_on(&output.id);
    // SAFETY: by contract.
    unsafe {
        if output.controller {
            if switch.is_null() {
                return 0;
            }
            if switch.read_volatile() != 0 {
                return begin(raw, worn);
            }
        }
        let mut answer = if output.controller { 0 } else { begin(raw, worn) };
        if !yes(answer) && (output.controller || is_empty(this)) {
            answer = in_stereo(switch, || begin(raw, worn));
            if yes(answer) {
                stereo_for(output);
            }
        }
        answer
    }
}

/// The player's choice, or another output than the controller Windows names. Nothing: it is Windows' output that counts.
///
/// # Safety
/// `this` and `switch` are the engine's.
unsafe fn before_windows(
    this: *mut c_void,
    named: Option<&IMMDevice>,
    worn: u32,
    switch: *mut u8,
    begin: &dyn Fn(*mut c_void, u32) -> u32,
) -> Option<(u32, Now)> {
    // (The engine always comes with an output.)
    let named = named?;
    // SAFETY: by contract; the engine has begun COM on this thread, since it came with an output.
    unsafe {
        let mut waits = None;
        let place = chosen();
        if place != Place::Windows {
            match on_the_chosen(this, place, switch, begin) {
                Ok(answer) => return Some((answer, if yes(answer) { Now::Plays } else { Now::Silent })),
                Err(there) => waits = there,
            }
        }
        let output = described(named);
        let done = output.controller.then(|| off_the_pad(this, named, &output, worn, switch, begin));
        match (done, waits) {
            (Some(answer), None) => Some((answer, if yes(answer) { Now::Plays } else { Now::Silent })),
            (Some(answer), Some(id)) => Some((answer, if yes(answer) { Now::Elsewhere(id) } else { Now::Silent })),
            (None, None) => None,
            (None, Some(id)) => {
                let answer = begin_on(this, named.as_raw(), &output, worn, switch, begin);
                if yes(answer) {
                    played(output.id, worn);
                    Some((answer, Now::Elsewhere(id)))
                } else {
                    (!is_empty(this)).then_some((answer, Now::Silent))
                }
            }
        }
    }
}

/// Whether it was said that the player's choice does not play. (The engine asks ten times a second while nothing does.)
static SAID: AtomicBool = AtomicBool::new(false);

/// Begins on an output of the kind the player chose. `Err`: none of them would, and which one was there and would not.
///
/// # Safety
/// As for [`before_windows`].
unsafe fn on_the_chosen(this: *mut c_void, place: Place, switch: *mut u8, begin: &dyn Fn(*mut c_void, u32) -> u32) -> Result<u32, Option<String>> {
    let devices = match outputs() {
        Ok(devices) => devices,
        Err(e) => {
            if !SAID.swap(true, Relaxed) {
                tracing::warn!("sound: Windows does not tell which outputs there are ({e}): it plays on the one Windows names, not on the {place:?} chosen");
            }
            return Err(None);
        }
    };
    let all: Vec<Output> = devices.iter().map(|device| described(device)).collect();
    let usual = usual(eConsole).and_then(|device| id_of(&device));
    let worn = u32::from(place == Place::Headphones);
    let mut there = None;
    for at in of_the_kind(&all, place, usual.as_deref()) {
        let output = &all[at];
        // SAFETY: by contract.
        let answer = unsafe { begin_on(this, devices[at].as_raw(), output, worn, switch, begin) };
        if yes(answer) {
            SAID.store(false, Relaxed);
            tracing::info!("sound: plays on {}, the {place:?} the player chose", output.name());
            played(output.id.clone(), worn);
            return Ok(answer);
        }
        there = there.or(output.id.clone());
        // SAFETY: by contract.
        if !unsafe { is_empty(this) } {
            return Ok(answer);
        }
    }
    if !SAID.swap(true, Relaxed) {
        let why = if there.is_some() { "do not begin" } else { "are not there" };
        tracing::warn!("sound: the {place:?} the player chose {why}: it plays on the output Windows names");
    }
    Err(there)
}

/// Windows names a controller. The passes that found nothing, of which every so many is a real one, and whether one is said.
static NOTHING: AtomicU32 = AtomicU32::new(0);

/// `POLKA_DS_GAME_AUDIO=1`: the game may play on a controller.
fn pad_allowed() -> bool {
    std::env::var("POLKA_DS_GAME_AUDIO").is_ok_and(|v| v.trim() == "1")
}

/// Windows names a controller's output, `named`. The game's sound goes where it was last, else to another output Windows names for something, else to
/// the likeliest other one. With headphones in the controller, or if nothing else works, it goes there, in stereo.
///
/// # Safety
/// As for [`before_windows`].
unsafe fn off_the_pad(
    this: *mut c_void,
    named: &IMMDevice,
    pad: &Output,
    worn: u32,
    switch: *mut u8,
    begin: &dyn Fn(*mut c_void, u32) -> u32,
) -> u32 {
    let tried = NOTHING.load(Relaxed);
    if !tried.is_multiple_of(EVERY) {
        NOTHING.store(tried.wrapping_add(1), Relaxed);
        return 0;
    }
    // SAFETY: by contract: COM is there.
    let of = unsafe { controller::container(named) };
    let listens = pad_allowed() || of.is_some_and(|of| controller::headphones_within(of, Duration::from_millis(300)) == Some(true));
    let mut seen: Vec<String> = Vec::new();
    for (device, flag) in if listens { Vec::new() } else { others_than(pad) } {
        let output = described(&device);
        if output.controller || output.id.as_ref().is_some_and(|id| seen.contains(id)) {
            continue;
        }
        seen.extend(output.id.clone());
        let worn = flag.unwrap_or_else(|| output.worn(worn));
        // SAFETY: by contract.
        let answer = unsafe { begin_on(this, device.as_raw(), &output, worn, switch, begin) };
        if yes(answer) {
            NOTHING.store(0, Relaxed);
            tracing::info!("sound: Windows names a controller, {}: the game plays on {} (POLKA_DS_GAME_AUDIO=1 lets it)", pad.name(), output.name());
            played(output.id, worn);
            return answer;
        }
        // SAFETY: by contract.
        if !unsafe { is_empty(this) } {
            NOTHING.store(1, Relaxed);
            return answer;
        }
    }
    // SAFETY: by contract.
    let answer = unsafe { begin_on(this, named.as_raw(), pad, worn, switch, begin) };
    if yes(answer) {
        NOTHING.store(0, Relaxed);
        let why = if listens { "where the player listens" } else { "for no other output works" };
        tracing::info!("sound: plays on the controller, {}, in stereo, {why}", pad.name());
    } else {
        if tried == 0 {
            tracing::warn!("sound: neither the controller Windows names, {}, nor another output plays the game's sound", pad.name());
        }
        NOTHING.store(1, Relaxed);
    }
    answer
}

/// The outputs that may do instead of the controller `pad`, the best first, and how they are worn where that is known.
fn others_than(pad: &Output) -> Vec<(IMMDevice, Option<u32>)> {
    let mut all = Vec::new();
    let last = lock(&LAST).clone();
    all.extend(last.and_then(|(id, worn)| Some((by_id(&id).filter(is_there)?, Some(worn)))));
    all.extend([eConsole, eMultimedia, eCommunications].into_iter().filter_map(usual).map(|device| (device, None)));
    match outputs() {
        Ok(devices) => {
            let told: Vec<Output> = devices.iter().map(|device| look_at(device).0).collect();
            all.extend(in_order(&told, pad.id.as_deref()).into_iter().map(|at| (devices[at].clone(), None)));
        }
        Err(e) => tracing::warn!("sound: Windows does not tell which outputs there are besides the controller: {e}"),
    }
    all
}

/// The output Windows has for this use.
fn usual(of: windows::Win32::Media::Audio::ERole) -> Option<IMMDevice> {
    // SAFETY: Windows' interface for it, on a thread that has begun COM.
    unsafe {
        let all: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL).ok()?;
        all.GetDefaultAudioEndpoint(eRender, of).ok()
    }
}

fn is_there(output: &IMMDevice) -> bool {
    // SAFETY: Windows' interface for it.
    unsafe { output.GetState() }.is_ok_and(|state| state == DEVICE_STATE_ACTIVE)
}

// ---- Who tells the engine that it could begin again --------------------------------------------------------------------------------------

/// What came of the last try.
#[derive(Clone, Debug, PartialEq)]
enum Now {
    Plays,
    /// No output would.
    Silent,
    /// It plays on another one, for somebody has the one Windows names for himself: this one.
    Elsewhere(String),
}

struct Watch {
    /// The engine's object of the last try.
    object: usize,
    now: Now,
    /// There is somebody who watches.
    watched: bool,
    /// The player chose another kind of output, which the engine has not begun yet.
    moves: bool,
}

impl Watch {
    fn somebody(&mut self) {
        if !self.watched {
            let begun = std::thread::Builder::new().name("sound: outputs".into()).spawn(|| guard((), self::watch));
            self.watched = begun.is_ok();
            if let Err(e) = begun {
                tracing::warn!("sound: nobody watches the outputs, the game stays on the one it has: {e}");
            }
        }
    }
}

static WATCH: Mutex<Watch> = Mutex::new(Watch { object: 0, now: Now::Plays, watched: false, moves: false });
static BECAME: Condvar = Condvar::new();
/// The outputs are looked at so often while something is not as it should be.
const LOOKS: Duration = Duration::from_secs(2);

/// How often the engine was told to go back to the right output although it could not begin there: once too often, and it stays where it is. There is a
/// gap in the sound each time.
#[derive(Default)]
struct Back {
    last: Option<Instant>,
    in_vain: u32,
}

impl Back {
    fn may(&mut self, now: Instant) -> bool {
        const TRIES: u32 = 3;
        // (Somebody took the output again much later: that is another matter.)
        if self.last.take().is_some_and(|last| now.duration_since(last) < Duration::from_secs(60)) {
            self.in_vain += 1;
        } else if self.in_vain < TRIES {
            self.in_vain = 0;
        }
        self.in_vain < TRIES
    }
}

fn became(this: *mut c_void, now: Now) {
    let mut watch = lock(&WATCH);
    (watch.object, watch.now) = (this as usize, now);
    if watch.now != Now::Plays {
        watch.somebody();
    }
    drop(watch);
    BECAME.notify_one();
}

/// Tells the engine to begin anew: every so often while it is silent, as soon as it can have the output Windows names (or the player) when it plays on
/// another, and when the player chooses another kind of output.
fn watch() {
    // SAFETY: this thread has not used COM yet.
    let _ = unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) };
    let mut back = Back::default();
    loop {
        let (object, now) = {
            let mut watch = lock(&WATCH);
            while watch.now == Now::Plays && !watch.moves {
                watch = BECAME.wait(watch).unwrap_or_else(|e| e.into_inner());
            }
            (watch.object, watch.now.clone())
        };
        if lock(&WATCH).moves {
            // (The engine does not listen while it is at an output. What it begins next takes the wish away.)
            if program::may_change(object) {
                lock(&WATCH).moves = false;
                tracing::info!("sound: the engine is told to go to another output: {:?}", chosen());
                program::outputs_changed(object);
            }
            std::thread::sleep(Duration::from_millis(100));
            continue;
        }
        std::thread::sleep(LOOKS);
        let tells = match &now {
            Now::Plays => false,
            Now::Silent => true,
            Now::Elsewhere(id) => by_id(id).is_some_and(|output| lets_others(&output)) && back.may(Instant::now()),
        };
        let mut watch = lock(&WATCH);
        if !tells || watch.now != now {
            continue;
        }
        if matches!(now, Now::Elsewhere(_)) {
            back.last = Some(Instant::now());
            // (What the engine begins next says how it is then.)
            watch.now = Now::Plays;
            tracing::info!("sound: the output the game should play on is free again");
        }
        drop(watch);
        program::outputs_changed(object);
    }
}

fn by_id(id: &str) -> Option<IMMDevice> {
    // SAFETY: Windows' interface for it, on a thread that has begun COM.
    unsafe {
        let all: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL).ok()?;
        all.GetDevice(&HSTRING::from(id)).ok()
    }
}

/// Whether an output plays what several programs give it. It does not while one of them has it for itself, nor while it is not quite there yet.
fn lets_others(output: &IMMDevice) -> bool {
    // SAFETY: Windows' interfaces; the format is Windows' own and is freed. Nothing is played: the stream goes before it began.
    unsafe {
        let Ok(client) = output.Activate::<IAudioClient>(CLSCTX_ALL, None) else { return false };
        let Ok(format) = client.GetMixFormat() else { return false };
        let begun = client.Initialize(AUDCLNT_SHAREMODE_SHARED, 0, 0, 0, format, None);
        CoTaskMemFree(Some(format.cast()));
        begun.is_ok()
    }
}

/// The output for which the switch for plain stereo is on, if that was done here: another one may have the rich formats.
static STEREO: Mutex<Option<Option<String>>> = Mutex::new(None);

fn rich_again(named: Option<&IMMDevice>) {
    let mut stereo = lock(&STEREO);
    if stereo.as_ref().is_some_and(|only| named.is_none_or(|named| id_of(named) != *only)) {
        *stereo = None;
        // SAFETY: the engine's switch, which was off before it was set here.
        unsafe { program::stereo_switch().write_volatile(0) };
    }
}

/// The next output to begin is this one.
fn rich_on(id: &Option<String>) {
    let mut stereo = lock(&STEREO);
    if stereo.as_ref().is_some_and(|only| only != id) {
        *stereo = None;
        // SAFETY: the engine's switch, which was off before it was set here.
        unsafe { program::stereo_switch().write_volatile(0) };
    }
}

fn stereo_for(output: &Output) {
    *lock(&STEREO) = Some(output.id.clone());
}

/// What an output says of itself.
#[derive(Clone, Debug, Default, PartialEq)]
struct Output {
    id: Option<String>,
    name: Option<String>,
    /// Windows' `EndpointFormFactor`.
    form: Option<u32>,
    /// How many formats of spatial sound it has.
    formats: u32,
    /// The bus it is on, as Windows names it.
    bus: Option<String>,
    /// It is a PlayStation controller's.
    controller: bool,
}

impl Output {
    fn name(&self) -> &str {
        self.name.as_deref().unwrap_or("an output without a name")
    }

    /// Which are tried first: headphones and headsets, then loudspeakers, then the other real ones, then all of which one cannot tell. A controller is
    /// the last one.
    fn rank(&self) -> u8 {
        match self.form {
            _ if self.controller => 4,
            Some(3 | 5) => 0,
            Some(1) => 1,
            Some(2 | 6..=9) => 2,
            _ => 3,
        }
    }

    /// Whether it is worn on the head; `otherwise` where one cannot tell.
    fn worn(&self, otherwise: u32) -> u32 {
        match self.form {
            Some(3 | 5) => 1,
            Some(1 | 2 | 7..=9) => 0,
            _ => otherwise,
        }
    }
}

/// The outputs that may do instead of `failed`, the likeliest first.
fn in_order(outputs: &[Output], failed: Option<&str>) -> Vec<usize> {
    let same = |id: &Option<String>| id.as_deref().zip(failed).is_some_and(|(id, failed)| id.eq_ignore_ascii_case(failed));
    let mut order: Vec<usize> = (0..outputs.len()).filter(|&at| outputs[at].formats > 0 && !same(&outputs[at].id)).collect();
    order.sort_by_key(|&at| (outputs[at].rank(), std::cmp::Reverse(outputs[at].formats)));
    order
}

/// Tries `begin` with the engine's switch for plain stereo on. It stays on if that worked; if it was on already there is nothing new to try.
///
/// # Safety
/// `switch` is null or the engine's.
unsafe fn in_stereo(switch: *mut u8, begin: impl FnOnce() -> u32) -> u32 {
    // SAFETY: by contract.
    unsafe {
        if switch.is_null() || switch.read_volatile() != 0 {
            return 0;
        }
        switch.write_volatile(1);
        let answer = begin();
        if !yes(answer) {
            switch.write_volatile(0);
        }
        answer
    }
}

fn elsewhere(named: Option<&IMMDevice>, worn: u32, switch: *mut u8, begin: &dyn Fn(*mut c_void, u32) -> u32, say: bool) -> (u32, Now) {
    let mut failed = None;
    if let Some(named) = named {
        let (output, why) = look_at(named);
        if say {
            let why = why.map_or("although it has formats for it".into(), |e| format!("({e})"));
            tracing::warn!("sound: no spatial sound on the output Windows names, {} (form {:?}) {why}", output.name(), output.form);
        }
        if output.formats > 0 {
            // SAFETY: the engine's switch.
            let answer = unsafe { in_stereo(switch, || begin(named.as_raw(), worn)) };
            if yes(answer) {
                tracing::info!("sound: plays on {} in stereo", output.name());
                stereo_for(&output);
                return (answer, Now::Plays);
            }
        }
        failed = output.id;
    }
    let devices = match outputs() {
        Ok(devices) => devices,
        Err(e) => {
            if say {
                tracing::warn!("sound: Windows does not tell which other outputs there are: {e}");
            }
            return (0, Now::Silent);
        }
    };
    let outputs: Vec<Output> = devices.iter().map(|device| look_at(device).0).collect();
    for at in in_order(&outputs, failed.as_deref()) {
        let (output, raw) = (&outputs[at], devices[at].as_raw());
        let worn = output.worn(worn);
        // (A controller only in stereo: the other channels are its motors.)
        let mut answer = if output.controller { 0 } else { begin(raw, worn) };
        if !yes(answer) {
            // SAFETY: the engine's switch.
            answer = unsafe { in_stereo(switch, || begin(raw, worn)) };
            if yes(answer) {
                stereo_for(output);
            }
        }
        if yes(answer) {
            tracing::info!("sound: plays on {} instead (form {:?}, worn on the head: {})", output.name(), output.form, yes(worn));
            // (Only what is in the way of the right one can go.)
            let right = failed.filter(|_| named.is_some_and(|named| !lets_others(named)));
            return (answer, right.map_or(Now::Plays, Now::Elsewhere));
        }
    }
    if say {
        tracing::error!("sound: none of {} outputs has spatial sound: the game is silent until one has", outputs.len());
    }
    (0, Now::Silent)
}

/// The outputs that are there.
fn outputs() -> windows::core::Result<Vec<IMMDevice>> {
    // SAFETY: Windows' interface for it; the engine has begun COM on this thread, since it came with an output.
    unsafe {
        let all: IMMDeviceEnumerator = CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL)?;
        let there = all.EnumAudioEndpoints(eRender, DEVICE_STATE_ACTIVE)?;
        Ok((0..there.GetCount()?).filter_map(|at| there.Item(at).ok()).collect())
    }
}

fn id_of(output: &IMMDevice) -> Option<String> {
    // SAFETY: Windows' interface; what it allocated is freed.
    unsafe {
        let id = output.GetId().ok()?;
        let text = id.to_string().ok();
        CoTaskMemFree(Some(id.0.cast()));
        text
    }
}

const NAME: PROPERTYKEY = PROPERTYKEY { fmtid: GUID::from_u128(0xa45c254e_df1c_4efd_8020_67d146a850e0), pid: 14 };
const BUS: PROPERTYKEY = PROPERTYKEY { fmtid: NAME.fmtid, pid: 24 };
const FORM: PROPERTYKEY = PROPERTYKEY { fmtid: GUID::from_u128(0x1da5d803_d492_4edd_8c23_e0c0ffee7f0e), pid: 0 };

/// What the output says, and why it has no format of spatial sound if it has none.
fn look_at(device: &IMMDevice) -> (Output, Option<windows::core::Error>) {
    let mut output = described(device);
    // SAFETY: Windows' interfaces.
    let formats = unsafe {
        device
            .Activate::<ISpatialAudioClient>(CLSCTX_ALL, None)
            .and_then(|client| client.GetSupportedAudioObjectFormatEnumerator())
            .and_then(|formats| formats.GetCount())
    };
    match formats {
        Ok(formats) => output.formats = formats,
        Err(e) => return (output, Some(e)),
    }
    (output, None)
}

/// What Windows says of the output, without opening it: how many formats it has is not among it.
fn described(device: &IMMDevice) -> Output {
    let mut output = Output { id: id_of(device), ..Output::default() };
    // SAFETY: Windows' interfaces; what it allocated is freed, and a value is read as what it says it is.
    unsafe {
        if let Ok(store) = device.OpenPropertyStore(STGM_READ) {
            let read = |key: &PROPERTYKEY, take: &mut dyn FnMut(&PROPVARIANT)| {
                if let Ok(mut value) = store.GetValue(key) {
                    take(&value);
                    let _ = PropVariantClear(&mut value);
                }
            };
            for (key, text) in [(&NAME, &mut output.name), (&BUS, &mut output.bus)] {
                read(key, &mut |value| {
                    let value = &value.Anonymous.Anonymous;
                    if value.vt == VT_LPWSTR && !value.Anonymous.pwszVal.is_null() {
                        *text = value.Anonymous.pwszVal.to_string().ok();
                    }
                });
            }
            read(&FORM, &mut |value| {
                let value = &value.Anonymous.Anonymous;
                if value.vt == VT_UI4 {
                    output.form = Some(value.Anonymous.ulVal);
                }
            });
        }
        output.controller = controller::is_controller(device, output.name.as_deref().unwrap_or_default());
    }
    output
}

#[cfg(test)]
mod tests {
    use std::cell::Cell;

    use super::*;

    fn output(id: &str, form: Option<u32>, formats: u32) -> Output {
        Output { id: Some(id.into()), form, formats, ..Output::default() }
    }

    fn on(bus: &str, id: &str, form: u32) -> Output {
        Output { bus: Some(bus.into()), controller: id.contains("DualSense"), ..output(id, Some(form), 1) }
    }

    #[test]
    fn the_players_choice_is_told_by_what_windows_says_of_an_output() {
        let all = [
            on("USB", "Headset Earphone (A50 X Voice)", 5),
            on("HDAUDIO", "XG27ACDNG (NVIDIA High Definition Audio)", 9),
            on("USB", "Speakers (HyperX QuadCast S)", 1),
            on("ROOT", "CABLE Input (VB-Audio Virtual Cable)", 1),
            on("HDAUDIO", "Speakers (Realtek(R) Audio)", 1),
            on("USB", "Headphones (A50 X Game)", 3),
            on("USB", "Speakers (DualSense Wireless Controller)", 1),
        ];
        let usual = all[2].id.as_deref();
        assert_eq!(of_the_kind(&all, Place::Headphones, usual), [5, 0]);
        assert_eq!(of_the_kind(&all, Place::Speakers, usual), [4, 2, 3]);
        assert!(of_the_kind(&all, Place::Windows, usual).is_empty());
        // Of two alike, the one Windows plays on.
        let two = [on("USB", "a", 3), on("USB", "b", 3)];
        assert_eq!(of_the_kind(&two, Place::Headphones, Some("b")), [1, 0]);
        assert_eq!(of_the_kind(&two, Place::Headphones, None), [0, 1]);
    }

    #[test]
    fn a_controller_is_the_last_one_tried() {
        let all = [on("USB", "Speakers (DualSense Wireless Controller)", 1), output("virtual", None, 9), output("screen", Some(9), 4)];
        assert_eq!(in_order(&all, None), [2, 1, 0]);
    }

    /// (An output that begins is not tried here: which one is in stereo is known once for the whole program.)
    #[test]
    fn a_controller_is_only_ever_begun_in_stereo() {
        let mut engine = vec![0u32; 0x600 / 4];
        let this = engine.as_mut_ptr().cast::<c_void>();
        let (pad, other) = (on("USB", "DualSense", 1), on("USB", "loud", 1));
        let mut switch = 0u8;
        let place = &raw mut switch;
        let calls = Cell::new(Vec::new());
        let begin = |_: *mut c_void, worn: u32| {
            let mut all = calls.take();
            // SAFETY: the test's own switch.
            all.push((worn, unsafe { place.read() }));
            calls.set(all);
            0
        };
        // SAFETY: the test's object and switch, or none.
        unsafe {
            assert_eq!(begin_on(this, std::ptr::null_mut(), &pad, 1, place, &begin), 0);
            assert_eq!((calls.take(), place.read()), (vec![(1, 1)], 0));
            assert_eq!(begin_on(this, std::ptr::null_mut(), &other, 0, place, &begin), 0);
            assert_eq!((calls.take(), place.read()), (vec![(0, 0), (0, 1)], 0), "any other as it is, then in stereo");
            assert_eq!(begin_on(this, std::ptr::null_mut(), &pad, 1, std::ptr::null_mut(), &begin), 0);
            assert_eq!(calls.take(), []);
            // What is left behind ends it.
            this.byte_add(RINGS).cast::<u32>().write(2);
            assert_eq!(begin_on(this, std::ptr::null_mut(), &other, 0, place, &begin), 0);
            assert_eq!(calls.take(), [(0, 0)]);
        }
    }

    #[test]
    fn the_likeliest_output_comes_first_and_the_failed_one_not_again() {
        let outputs = [
            output("virtual", None, 9),
            output("screen", Some(9), 4),
            output("{FAILED}", Some(3), 9),
            output("loud", Some(1), 1),
            output("mute", Some(3), 0),
            output("loud too", Some(1), 5),
            output("ears", Some(5), 1),
            output("ears too", Some(3), 1),
        ];
        assert_eq!(in_order(&outputs, Some("{failed}")), [6, 7, 5, 3, 1, 0]);
        // Without a name to go by, none can be left out.
        assert_eq!(in_order(&outputs, None)[0], 2);
        assert!(in_order(&[], None).is_empty());
    }

    #[test]
    fn an_output_that_only_seems_to_be_free_is_not_gone_back_to_for_ever() {
        let (mut back, began) = (Back::default(), Instant::now());
        let mut may = |after: u64| {
            let may = back.may(began + Duration::from_secs(after));
            if may {
                back.last = Some(began + Duration::from_secs(after));
            }
            may
        };
        // Somebody has it now and then: each time it is given back, the sound goes back too.
        assert!((0..20).all(|n| may(n * 600)));
        // It is free, and yet the engine cannot begin there.
        assert_eq!([20_000, 20_005, 20_010, 20_015, 20_020, 30_000].map(may), [true, true, true, false, false, false]);
    }

    /// (Nothing is heard of it.)
    #[test]
    #[ignore = "asks this PC's outputs"]
    fn an_output_nobody_has_for_himself_lets_others() {
        // SAFETY: this thread has not used COM yet.
        unsafe { CoInitializeEx(None, COINIT_MULTITHREADED) }.unwrap();
        for device in outputs().unwrap() {
            let (output, why) = look_at(&device);
            println!("{}: form {:?}, {} formats {why:?}; lets others: {}", output.name(), output.form, output.formats, lets_others(&device));
            println!("    on {:?}, a controller's: {}", output.bus, output.controller);
            assert_eq!(by_id(output.id.as_deref().unwrap()).and_then(|same| id_of(&same)), output.id);
        }
        assert!(by_id("{no such output}").is_none());
        let all: Vec<_> = outputs().unwrap().iter().map(described).collect();
        for place in [Place::Headphones, Place::Speakers] {
            println!("{place:?}: {:?}", of_the_kind(&all, place, None).into_iter().map(|at| all[at].name()).collect::<Vec<_>>());
        }
    }

    #[test]
    fn what_is_worn_on_the_head_is_told_from_what_is_not() {
        let worn = |form, otherwise| output("", form, 1).worn(otherwise);
        assert_eq!([worn(Some(3), 0), worn(Some(5), 0), worn(Some(1), 1), worn(Some(9), 1)], [1, 1, 0, 0]);
        assert_eq!([worn(None, 1), worn(None, 0), worn(Some(10), 1), worn(Some(6), 1)], [1, 0, 1, 1]);
    }

    #[test]
    fn the_stereo_switch_stays_on_only_where_it_helped() {
        let mut switch = 0;
        let place = &raw mut switch;
        // SAFETY: the test's own switch, or none.
        unsafe {
            assert_eq!(in_stereo(place, || u32::from(place.read()) * 0x100), 0x100);
            assert_eq!(place.read(), 0, "an answer whose lowest byte is 0 is a failure");
            assert_eq!(in_stereo(place, || 0x101), 0x101);
            assert_eq!(place.read(), 1);
            assert_eq!(in_stereo(place, || panic!("it was on already")), 0);
            assert_eq!(in_stereo(std::ptr::null_mut(), || panic!("there is none")), 0);
        }
    }

    #[test]
    fn others_are_tried_at_the_start_or_when_the_right_one_had_its_time_and_why_is_said_once() {
        let of = |from: u32, what: fn((bool, bool)) -> bool| (from..60).filter(|&before| what(others_too(before))).collect::<Vec<_>>();
        assert_eq!((of(PATIENCE, |it| it.0), of(PATIENCE, |it| it.1)), (vec![10, 30, 50], vec![10]));
        assert_eq!((of(0, |it| it.0), of(0, |it| it.1)), (vec![10, 30, 50], vec![10]));
    }

    #[test]
    fn an_output_that_works_is_begun_once_and_left_alone_and_one_that_was_lost_is_given_time() {
        // (A choice before the engine has an output only waits for it.)
        for place in [Place::Headphones, Place::Speakers, Place::Windows] {
            play_on(place);
            assert_eq!(chosen(), place);
        }
        assert!(!lock(&WATCH).watched);
        thread_local!(static CALLS: Cell<usize> = const { Cell::new(0) });
        unsafe extern "system" fn engines(this: *mut c_void, output: *mut c_void, worn: u32, changed: u32, settings: *const c_void) -> u32 {
            CALLS.set(CALLS.get() + 1);
            if (this as usize, output as usize, worn, changed, settings as usize) == (1, 0, 1, 2, 3) { 0x101 } else { 0 }
        }
        // SAFETY: the test's function looks at nothing.
        let begin = |worn| unsafe { begin_with(engines, std::ptr::dangling_mut(), std::ptr::null_mut(), worn, 2, 3 as *const c_void) };
        assert_eq!(FAILED.load(Relaxed), PATIENCE);
        assert_eq!((begin(1), CALLS.get()), (0x101, 1));
        for _ in 0..PATIENCE {
            assert_eq!(begin(0), 0);
        }
        assert_eq!((CALLS.get(), FAILED.load(Relaxed)), (1 + PATIENCE as usize, PATIENCE));
        assert_eq!((begin(1), FAILED.load(Relaxed)), (0x101, 0));
    }
}
