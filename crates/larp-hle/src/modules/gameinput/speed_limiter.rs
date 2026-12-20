//! The Adaptive Speed Limiter, as the PS5 build has it. Ported from
//! Chris346logo/dualsense-ps5-parity 1.3 (`dualsense/limiter.rs`,
//! GPL-3.0-or-later).
//!
//! Both builds' driving routine (PS5 `0x370cd00`, Xbox `0x14381fd30`) ends
//! the same way: the player's controls update (`0x370d2f0` / `0x142e16180`)
//! takes, while the "limit speed" control flag (0x20) is on, the road's
//! speed limit from the vehicle's route (capped at 60 m/s), keeps it as the
//! controls' target (+0xac) and has the title's speed controller (`0x64e920`
//! / `0x1454155c0`) set the gas below it and the brake above it (the PS5
//! recording: the target held at 20.2 m/s on the residential road, 38 m/s on
//! the highway, the gas modulated and the brake applied over it). What only
//! the PS5 has is the gate that turns the flag on (`0x370ce19`..`0x370cee1`);
//! at that point the Xbox build calls the gate's kill-switch lookup and drops
//! its answer, then stamps the re-arm time (+0x114) on every frame. The call
//! is redirected here ([`stub`]), and the gate runs as on the PS5:
//!
//! - the setting: the menu's Adaptive Speed Limiter (+0x27c of the PS5's
//!   settings); here a PlayStation pad being connected and the F10 menu's
//!   option of the same name ([`super::playstation::limiter_setting`]; the
//!   notch follows it, as on the PS5);
//! - the vehicle's driving object (+8 of the state) has its script flag
//!   +0x14d set; accelerate below 0.88 and no brake; state +0x28 clear;
//!   the vehicle's slot-18 component without bit 0x10 of +0x12; and the
//!   re-arm time clear (the title clears it 1750 ms after it was set);
//! - the kill switch: on the PS5, while the system its lookup names is
//!   active, the gate also needs two globals to differ; the Xbox build has
//!   no counterpart of them (nothing there writes or compares them), so
//!   the lookup is called, as the Xbox code does, and not held against it.
//!
//! The controls update raises the road's speed with the accelerate value: by
//! half of it, over the first 4 s it is held (`0x142e16698` asks how long that
//! is). The limiter keeps to the road's signs instead, unless the menu's option is
//! turned off ([`held_for`], [`road`]); another lets it brake ([`output`]).
//!
//! Three ways out, as the PS5's:
//!
//! - it passes: the flag goes on, the controls update runs, and the PS5's
//!   output block for a frame with the limiter on (`0x370cee9`.., `bl` = 1)
//!   sets the gas; the title then resumes at its target-speed cap
//!   (`0x14381ff77`);
//! - only the re-arm time stops it (`0x370cec7`): the PS5 leaves the time as
//!   it is (`0x370cf99`), so the limiter comes back 1750 ms after the last
//!   frame that failed (the recording: 1.77 s after each kickdown or brake).
//!   Here the Xbox code resumes past its stamp (`0x14381fef4`). 1.2 let the
//!   Xbox stamp it again on those frames too, so the time never ran out and
//!   the limiter did not come back once it had let go;
//! - anything else stops it: the Xbox code runs as it was (the stamp, as the
//!   PS5's `0x370cf88`, the controls update and the output block with
//!   `bl` = 0, which is the Xbox's own).

use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::time::{Duration, Instant};

use larp_game::settings::ControllerOption;

/// The kill-switch lookup's call in the Xbox driving routine, where the
/// routine reaches its target-speed cap, and its controls update call just
/// past the re-arm stamp.
const CALL_SITE: usize = 0x381_fee6;
const CALL: [u8; 5] = [0xe8, 0xa5, 0x75, 0x78, 0x01];
const RESUME: usize = 0x381_ff77;
const PAST_STAMP: usize = 0x381_fef4;
/// The bytes between the call and [`PAST_STAMP`]: `mov rcx, rdi` and the
/// stamp, `mov [rsi+0x114], ebp`.
const STAMP: [u8; 9] = [0x48, 0x89, 0xf9, 0x89, 0xae, 0x14, 0x01, 0x00, 0x00];
/// The title functions the PS5 gate and its output block call, in the Xbox
/// build (PS5 in brackets).
const KILL_SWITCH: usize = 0x4fa_7490; // 0x370dac0
const VEHICLE_SLOT_18: usize = 0x505_72a0; // 0x28bdb0
const SET_FLAG: usize = 0x1a7_b4d0; // 0x370ca00
const UPDATE_CONTROLS: usize = 0x2e1_6180; // 0x370d2f0
const DRIVER_CHECK: usize = 0x4fe_3840; // 0x73b180
const VEHICLE_CHECK: usize = 0x4eb_36c0; // 0xdf6560

/// The controls update's call for the milliseconds since accelerate was
/// pressed, and the title function it calls.
const HELD_FOR_SITE: usize = 0x2e1_6698;
const HELD_FOR_CALL: [u8; 5] = [0xe8, 0x23, 0xa0, 0xfa, 0x01];
const SINCE: usize = 0x4dc_06c0;

/// The controls update's call for the road's speed at the vehicle's place on
/// its route, and the title function it calls: between the +0x78 of two of
/// the route's points (0xa0 bytes each, 4 speeds from +0x70 on).
const ROAD_SITE: usize = 0x2e1_6648;
const ROAD_CALL: [u8; 5] = [0xe8, 0x93, 0x9f, 0x30, 0x00];
const ROAD: usize = 0x312_05e0;
/// The title's road network: by region, its nodes (0x34 bytes each, the place
/// at +0 and the speed as a half at +0x24), as `0x144eb7050` finds one. A
/// route's point names its node at +0x58 (the region, then the number); the
/// speed the route then gives the point varies about the node's from trip to
/// trip and slows for bends.
const NETWORK: usize = 0xa9e_88c0;
const REGIONS: u32 = 0x12c0;
/// The title's controller settles a little under the speed it is given; with 5%
/// more the car went some 2 mph faster than the traffic.
const SETTLES: f32 = 1.02;
/// The most brake the limiter gives.
const MOST_BRAKE: f32 = 0.6;
/// How fast its speed rises and falls where the road's changes, in m/s each
/// second.
const RISES: f32 = 5.0;
const FALLS: f32 = 6.0;
/// The limiter's share of the route's own speed where the node is not known:
/// it was 53 to 58 mph on a road signed 60.
const UNKNOWN: f32 = 1.08;

type Road = extern "system" fn(usize, u8, *mut f32);
type Since = extern "system" fn(u32) -> u32;
type Plain = extern "system" fn() -> u8;
type Lookup = extern "system" fn(u32) -> usize;
type SetFlag = extern "system" fn(usize, u32, u8);
type Update = extern "system" fn(usize);
type Check = extern "system" fn(usize, u8) -> u8;
type CheckId = extern "system" fn(u32, u8) -> u8;

static BASE: AtomicUsize = AtomicUsize::new(0);
/// `RESUME` and `PAST_STAMP` in the image, for [`stub`].
static RESUME_AT: AtomicUsize = AtomicUsize::new(0);
static PAST_STAMP_AT: AtomicUsize = AtomicUsize::new(0);
/// The controls update runs for the limiter now.
static HOLDING: AtomicBool = AtomicBool::new(false);
/// Whether collisions can be watched.
static CRASHES: AtomicBool = AtomicBool::new(false);
/// Whether it has held yet, for the log.
static HELD: AtomicBool = AtomicBool::new(false);
/// What the log last said, and when: the gate's answer, the speed held and
/// what stopped it.
static SAID: Mutex<Option<(Instant, Gate, f32, &'static str)>> = Mutex::new(None);

/// Notes in the log, at most twice a second, that the gate's answer, its
/// reason or the speed it holds (by 1 m/s) changed.
fn say(gate: Gate, target: f32, why: &'static str, accelerate: f32, braking: f32) {
    let Ok(mut said) = SAID.try_lock() else { return };
    if said.is_some_and(|(when, g, t, w)| {
        when.elapsed() < Duration::from_millis(500) || (g == gate && w == why && (t - target).abs() < 1.0)
    }) {
        return;
    }
    *said = Some((Instant::now(), gate, target, why));
    tracing::info!(
        ?gate,
        target_mph = format_args!("{:.0}", target * 2.236_936),
        why,
        r2 = format_args!("{accelerate:.2}"),
        l2 = format_args!("{braking:.2}"),
        "speed limiter: changed"
    );
}

/// What the gate did with a driving frame.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
#[repr(u8)]
pub(super) enum Gate {
    /// It failed: the Xbox code runs as it was, the re-arm stamp included.
    Failed = 0,
    /// It held: the frame is done up to the target-speed cap.
    Held = 1,
    /// Only the re-arm time stopped it: past the stamp.
    Rearming = 2,
}

/// What the driving routine holds where it is redirected, as [`stub`]
/// passes it.
#[repr(C)]
struct Frame {
    gas: *mut f32,
    brake: *mut f32,
    out: *mut f32,
    accelerate: f32,
    braking: f32,
}

/// Redirects the kill-switch call.
///
/// # Safety
/// The title image of `size` bytes is mapped at `base` and no title code
/// runs yet.
pub(super) unsafe fn install(base: usize, size: usize) -> Result<(), String> {
    if RESUME >= size {
        return Err("not this image".into());
    }
    // SAFETY: the caller's; mapped code.
    if unsafe { std::slice::from_raw_parts((base + CALL_SITE + CALL.len()) as *const u8, STAMP.len()) } != STAMP {
        return Err(format!("title+{:#x} is not the expected code", CALL_SITE + CALL.len()));
    }
    BASE.store(base, Ordering::Release);
    RESUME_AT.store(base + RESUME, Ordering::Release);
    PAST_STAMP_AT.store(base + PAST_STAMP, Ordering::Release);
    // SAFETY: the caller's; the call is compared first.
    unsafe { larp_loader::call_site(base + CALL_SITE, &CALL, stub as *const () as usize) }.map_err(|e| e.to_string())?;
    // SAFETY: as above.
    if let Err(error) = unsafe { larp_loader::call_site(base + HELD_FOR_SITE, &HELD_FOR_CALL, held_for as *const () as usize) } {
        tracing::warn!(%error, "speed limiter: it goes over the road's speed with R2, as on the PS5");
    }
    // SAFETY: as above.
    if let Err(error) = unsafe { larp_loader::call_site(base + ROAD_SITE, &ROAD_CALL, road as *const () as usize) } {
        tracing::warn!(%error, "speed limiter: its speed is the title's own");
    }
    // SAFETY: as above.
    let crashes = unsafe { super::crash::known(base, size) };
    CRASHES.store(crashes, Ordering::Release);
    if !crashes {
        tracing::warn!(size, "haptics: the side of a crash is not told apart: the title's functions are not the expected ones");
    }
    Ok(())
}

/// Whether an option that is off by default is on.
fn asked(option: ControllerOption) -> bool {
    super::options::chosen(option) == Some(1.0)
}

/// In place of the controls update's question for the road's speed: for the
/// limiter, as much of it or of the signs' as the menu's options say.
extern "system" fn road(route: usize, lane: u8, out: *mut f32) {
    at::<Road>(ROAD)(route, lane, out);
    if !HOLDING.load(Ordering::Relaxed) {
        return;
    }
    // SAFETY: the controls update's own slot and the vehicle's route, which
    // it found to have points; the index is bounded as the title bounds it.
    unsafe {
        let own = *out;
        // One without a limit stays so.
        if own.is_finite() && own > 0.0 && own < 100.0 {
            let node = node_speed(route);
            let share = super::options::chosen(ControllerOption::LimiterSpeed).unwrap_or(1.0);
            *out = if super::options::on(ControllerOption::LimiterSigns) { eased(limit(own, node) * share) } else { own * share };
            say_road(route, own, node, *out);
        }
    }
}

/// The speed to hold of the route's own and its node's: the node's, as a sign
/// has it, but the route's where that is much slower, for a bend or a stop.
fn limit(own: f32, node: Option<f32>) -> f32 {
    const MPH: f32 = 0.447_04;
    match node {
        Some(node) if own < 0.72 * node => own,
        Some(node) => {
            let five = (node / (5.0 * MPH)).round() * 5.0 * MPH;
            let sign = if (five - node).abs() < 1.5 * MPH { five } else { node };
            sign * SETTLES
        }
        None => own * UNKNOWN,
    }
}

/// `to`, reached bit by bit from the speed last held, if that was just now.
fn eased(to: f32) -> f32 {
    static LAST: Mutex<Option<(Instant, f32)>> = Mutex::new(None);
    let Ok(mut last) = LAST.try_lock() else { return to };
    let held = match *last {
        Some((when, from)) if when.elapsed() < Duration::from_millis(500) => toward(from, to, when.elapsed().as_secs_f32()),
        _ => to,
    };
    *last = Some((Instant::now(), held));
    held
}

fn toward(from: f32, to: f32, seconds: f32) -> f32 {
    to.clamp(from - FALLS * seconds, from + RISES * seconds)
}

/// The speed of the road node the vehicle is at on its route.
///
/// # Safety
/// `route` is a route of the title's with points, on the title's thread.
unsafe fn node_speed(route: usize) -> Option<f32> {
    // SAFETY: the caller's; the indices are bounded as the title bounds them.
    unsafe {
        let count = (*((route + 0x15f0) as *const i32)).clamp(0, 35);
        let now = (*((route + 0x1684) as *const i32)).clamp(0, count.max(1) - 1);
        let past = *((route + 0x1690) as *const f32) > 0.5;
        // The nearer of the two points it is between, else the other.
        let near = [now + i32::from(past), now + i32::from(!past)];
        near.into_iter().filter(|&at| at < count).find_map(|at| point_speed(route + 0x10 + at as usize * 0xa0))
    }
}

/// The speed of a route point's node; none where it has none, or the node is
/// not near the point (which may be moved into its lane).
///
/// # Safety
/// As [`node_speed`]; `point` is one of the route's.
unsafe fn point_speed(point: usize) -> Option<f32> {
    // SAFETY: the caller's; the network, its regions and their nodes are read
    // as the title's own lookup reads them.
    unsafe {
        let id = *((point + 0x58) as *const u32);
        let (region, number) = (id & 0xffff, id >> 16);
        if region >= REGIONS {
            return None;
        }
        let network = *((BASE.load(Ordering::Acquire) + NETWORK) as *const usize);
        if network == 0 {
            return None;
        }
        let region = *((network + 0xc30 + region as usize * 8) as *const usize);
        if region == 0 || number >= u32::from(*((region + 8) as *const u16)) {
            return None;
        }
        let nodes = *(region as *const usize);
        if nodes == 0 {
            return None;
        }
        let node = nodes + number as usize * 0x34;
        let same = (0..2).all(|i| (*((node + i * 4) as *const f32) - *((point + i * 4) as *const f32)).abs() < 60.0);
        let speed = half(*((node + 0x24) as *const u16));
        (same && (1.0..80.0).contains(&speed)).then_some(speed)
    }
}

/// A 16-bit float's value.
fn half(bits: u16) -> f32 {
    let (exponent, fraction) = (i32::from(bits >> 10 & 31), f32::from(bits & 0x3ff) / 1024.0);
    let value = match exponent {
        0 => fraction * 2f32.powi(-14),
        31 => f32::INFINITY,
        _ => (1.0 + fraction) * 2f32.powi(exponent - 15),
    };
    if bits & 0x8000 != 0 { -value } else { value }
}

/// Notes in the log the road's speeds where they changed (by 1 m/s), at most
/// twice a second.
///
/// # Safety
/// `route` is a route of the title's with points.
unsafe fn say_road(route: usize, own: f32, node: Option<f32>, held: f32) {
    static SAID: Mutex<Option<(Instant, f32, f32)>> = Mutex::new(None);
    let Ok(mut said) = SAID.try_lock() else { return };
    let speed = node.unwrap_or(0.0);
    if said.is_some_and(|(when, v, n)| {
        when.elapsed() < Duration::from_millis(500) || ((v - held).abs() < 1.0 && (n - speed).abs() < 0.4)
    }) {
        return;
    }
    *said = Some((Instant::now(), held, speed));
    // SAFETY: the caller's.
    let id = unsafe {
        let count = (*((route + 0x15f0) as *const i32)).clamp(1, 35);
        let now = (*((route + 0x1684) as *const i32)).clamp(0, count - 1) as usize;
        *((route + 0x10 + now * 0xa0 + 0x58) as *const u32)
    };
    let mph = |v: f32| format!("{:.1}", v * 2.236_936);
    tracing::info!(
        node_mph = %node.map_or("none".into(), mph),
        route_mph = %mph(own),
        held_mph = %mph(held),
        id = format_args!("{id:08x}"),
        "speed limiter: the road"
    );
}

/// In place of the controls update's question how long accelerate is held:
/// where the limiter keeps to the signs not at all, so that nothing is added to
/// their speed.
extern "system" fn held_for(since: u32) -> u32 {
    if HOLDING.load(Ordering::Relaxed) && super::options::on(ControllerOption::LimiterSigns) {
        return 0;
    }
    at::<Since>(SINCE)(since)
}

fn at<T>(offset: usize) -> T {
    let address = BASE.load(Ordering::Acquire) + offset;
    // SAFETY: `T` is the type of the title function at `offset` (above).
    unsafe { std::mem::transmute_copy(&address) }
}

/// At the call: the state (rsi), the controls (rdi), the gas, brake and
/// output slots (r15, r14, rbx) and the accelerate and brake values (xmm7,
/// xmm6) go to [`gate`]. A frame that failed returns to the routine, as the
/// call would; a frame it held leaves for the target-speed cap; a frame the
/// re-arm time stopped goes on past the stamp, with the controls in rcx as
/// the routine's `mov rcx, rdi` leaves them.
#[unsafe(naked)]
extern "system" fn stub() {
    core::arch::naked_asm!(
        "sub rsp, 0x48",
        "mov [rsp + 0x20], r15",
        "mov [rsp + 0x28], r14",
        "mov [rsp + 0x30], rbx",
        "movss [rsp + 0x38], xmm7",
        "movss [rsp + 0x3c], xmm6",
        "mov rcx, rsi",
        "mov rdx, rdi",
        "lea r8, [rsp + 0x20]",
        "call {gate}",
        "add rsp, 0x48",
        "cmp al, 1",
        "je 2f",
        "ja 3f",
        "ret",
        "2:",
        "add rsp, 8",
        "jmp qword ptr [rip + {resume}]",
        "3:",
        "add rsp, 8",
        "mov rcx, rdi",
        "jmp qword ptr [rip + {past_stamp}]",
        gate = sym gate,
        resume = sym RESUME_AT,
        past_stamp = sym PAST_STAMP_AT,
    )
}

/// The PS5 gate for one driving frame ([`Gate`] as u8).
extern "system" fn gate(state: usize, controls: usize, frame: *const Frame) -> u8 {
    // The call the Xbox code makes here, made as it was.
    at::<Plain>(KILL_SWITCH)();
    if CRASHES.load(Ordering::Acquire) {
        // SAFETY: the routine's state and the vehicle it drives, as [`holds`]
        // reads them, on the title's thread.
        unsafe {
            let driving = *((state + 8) as *const usize);
            let vehicle = if driving == 0 { 0 } else { *((driving + 8) as *const usize) & !0xf };
            if vehicle != 0 {
                super::crash::watch(BASE.load(Ordering::Acquire), vehicle);
            }
        }
    }
    // SAFETY: the routine's own state, controls and slots, live for the
    // frame; the calls are the title's, on its thread, with the arguments
    // the PS5 code gives them.
    let (gate, why) =
        if super::playstation::limiter_setting() { unsafe { holds(state, &*frame) } } else { (Gate::Failed, "off") };
    let mut held_at = 0.0;
    if gate == Gate::Held {
        // SAFETY: as above.
        let target = unsafe {
            at::<SetFlag>(SET_FLAG)(controls, 0x20, 1);
            HOLDING.store(true, Ordering::Relaxed);
            at::<Update>(UPDATE_CONTROLS)(controls);
            HOLDING.store(false, Ordering::Relaxed);
            output(state, controls, &*frame);
            *((controls + 0xac) as *const f32)
        };
        if !HELD.swap(true, Ordering::Relaxed) {
            tracing::info!(metres_per_second = target, "speed limiter: holding the road's speed for the first time");
        }
        held_at = target;
    }
    // SAFETY: the routine's slots, as above.
    let (accelerate, braking) = unsafe { ((*frame).accelerate, (*frame).braking) };
    say(gate, held_at, why, accelerate, braking);
    gate as u8
}

/// The gate's conditions (PS5 `0x370ce19`..`0x370cecd`), in its order: the
/// re-arm time is asked last, and alone it does not stamp.
///
/// # Safety
/// As [`gate`].
unsafe fn holds(state: usize, frame: &Frame) -> (Gate, &'static str) {
    // SAFETY: the caller's.
    unsafe {
        let driving = *((state + 8) as *const usize);
        if driving == 0 {
            return (Gate::Failed, "not driving");
        }
        let vehicle = *((driving + 8) as *const usize) & !0xf;
        if vehicle == 0 {
            return (Gate::Failed, "no vehicle");
        }
        let slot = at::<Lookup>(VEHICLE_SLOT_18)(*((vehicle + 0x9c) as *const u32));
        let why = if *((driving + 0x14d) as *const u8) != 1 {
            "the game does not allow it here"
        } else if !pedals(frame.accelerate, frame.braking) {
            "R2 past the bump, or braking"
        } else if *((state + 0x28) as *const u8) != 0 {
            "the driver's state"
        } else if slot != 0 && *((slot + 0x12) as *const u8) & 0x10 != 0 {
            "the vehicle"
        } else {
            ""
        };
        match verdict(why.is_empty(), *((state + 0x114) as *const u32)) {
            Gate::Rearming => (Gate::Rearming, "coming back"),
            gate => (gate, why),
        }
    }
}

/// The gate's answer once its other conditions are known, and the re-arm
/// time (0 when clear).
fn verdict(passes: bool, rearm: u32) -> Gate {
    match (passes, rearm) {
        (false, _) => Gate::Failed,
        (true, 0) => Gate::Held,
        (true, _) => Gate::Rearming,
    }
}

/// As compared there: brake at or below 0 and accelerate below 0.88 (a NaN
/// fails both).
fn pedals(accelerate: f32, braking: f32) -> bool {
    0.0 >= braking && 0.88 > accelerate
}

/// The PS5's output block for a frame with the limiter on (`0x370cee9`,
/// `bl` = 1): only while the controls hold a pedal state (+0x44), the gas
/// takes the controls' (bounded by the accelerate value where the driver
/// checks pass). The PS5 leaves the brake as it is, so that the car only rolls
/// down to a lower limit; with the menu's option it takes the controls' too, as
/// the Xbox build's own block (`0x14381ff64`) does.
///
/// # Safety
/// As [`gate`].
unsafe fn output(state: usize, controls: usize, frame: &Frame) {
    // SAFETY: the caller's.
    unsafe {
        if *((controls + 0x44) as *const u8) != 1 {
            return;
        }
        let pedal = *((controls + 0x38) as *const f32);
        let flags = *((controls + 0x204) as *const u32);
        let gas = if flags & 0x20004 != 0 {
            pedal
        } else {
            let link = *((*((state + 8) as *const usize) + 8) as *const usize);
            let vehicle = link & !0xf;
            let bounded = at::<Check>(DRIVER_CHECK)(vehicle, 0) == 0
                || at::<CheckId>(VEHICLE_CHECK)(*((vehicle + 0x9c) as *const u32), 0) != 0;
            if bounded { lesser(frame.accelerate, pedal) } else { pedal }
        };
        *frame.gas = gas;
        if asked(ControllerOption::LimiterBrakes) {
            *frame.brake = brake(*frame.brake, *((controls + 0x3c) as *const f32));
        }
        *frame.out = *frame.brake;
    }
}

/// The brake: the player's, or the limiter's where that is more.
fn brake(own: f32, wanted: f32) -> f32 {
    if wanted.is_finite() { own.max(wanted.min(MOST_BRAKE)) } else { own }
}

/// `vminss a, b`: `a` when below `b`, else `b` (also when either is NaN).
fn lesser(a: f32, b: f32) -> f32 {
    if a < b { a } else { b }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pedals_as_compared() {
        assert!(pedals(0.7, 0.0));
        assert!(pedals(0.0, -0.1));
        assert!(!pedals(0.88, 0.0));
        assert!(!pedals(0.5, 0.01));
        assert!(!pedals(f32::NAN, 0.0));
        assert!(!pedals(0.5, f32::NAN));
    }

    #[test]
    fn the_rearm_time_alone_does_not_stamp() {
        assert_eq!(verdict(true, 0), Gate::Held);
        assert_eq!(verdict(true, 0x1234), Gate::Rearming);
        assert_eq!(verdict(false, 0), Gate::Failed);
        assert_eq!(verdict(false, 0x1234), Gate::Failed);
    }

    #[test]
    fn past_the_stamp_is_the_controls_update() {
        // `call` at PAST_STAMP, right after the 9 bytes of `mov rcx, rdi` and
        // the stamp that follow the kill-switch call.
        assert_eq!(CALL_SITE + CALL.len() + STAMP.len(), PAST_STAMP);
    }

    #[test]
    fn the_roads_speed_is_the_nodes_but_for_bends() {
        let mph = |v: f32| v / 2.236_936;
        let near = |a: f32, b: f32| assert!((a - b).abs() < 0.02, "{a} {b}");
        assert_eq!((half(0x4eb4), half(0x3c00), half(0xc000), half(0)), (26.8125, 1.0, -2.0, 0.0));
        // 60 as a half is a little off it.
        near(limit(mph(53.0), Some(26.8125)), mph(60.0 * SETTLES));
        near(limit(mph(62.0), Some(26.8125)), mph(60.0 * SETTLES));
        near(limit(mph(34.0), Some(mph(30.0))), mph(30.0 * SETTLES));
        near(limit(mph(17.0), Some(mph(60.0))), mph(17.0));
        near(limit(mph(50.0), None), mph(50.0 * UNKNOWN));
    }

    #[test]
    fn it_brakes_to_a_lower_limit_bit_by_bit() {
        assert_eq!((brake(0.0, 0.3), brake(0.0, 1.0), brake(0.8, 0.3)), (0.3, MOST_BRAKE, 0.8));
        assert_eq!((brake(0.1, f32::NAN), brake(0.0, -1.0)), (0.1, 0.0));
        assert_eq!((toward(27.0, 18.0, 0.5), toward(27.0, 26.0, 0.5)), (27.0 - FALLS / 2.0, 26.0));
        assert_eq!(toward(18.0, 27.0, 0.1), 18.0 + RISES / 10.0);
    }

    #[test]
    fn lesser_is_vminss() {
        assert_eq!(lesser(0.3, 0.6), 0.3);
        assert_eq!(lesser(0.6, 0.3), 0.3);
        assert_eq!(lesser(f32::NAN, 0.3), 0.3);
        assert!(lesser(0.3, f32::NAN).is_nan());
    }

    #[test]
    fn call_reaches_the_kill_switch() {
        let rel = i32::from_le_bytes(CALL[1..].try_into().unwrap());
        assert_eq!((CALL_SITE + 5).wrapping_add_signed(rel as isize), KILL_SWITCH);
        let rel = i32::from_le_bytes(HELD_FOR_CALL[1..].try_into().unwrap());
        assert_eq!((HELD_FOR_SITE + 5).wrapping_add_signed(rel as isize), SINCE);
        let rel = i32::from_le_bytes(ROAD_CALL[1..].try_into().unwrap());
        assert_eq!((ROAD_SITE + 5).wrapping_add_signed(rel as isize), ROAD);
    }
}
