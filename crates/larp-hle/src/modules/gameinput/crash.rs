//! Which side the player's car is hit on (F10: Stronger Side; off by default,
//! the PS5 has it not). The title plays a collision the same in both grips; the
//! car's velocity tells where it came from: a hit on the left throws the car to
//! the right. For a moment after one the haptics and the motors of the other
//! grip are turned down.
//!
//! Watched from the title's driving routine ([`super::speed_limiter`]), once a
//! frame, with the calls its speed controller (`0x1408edd50`) makes for the
//! same car: the way it faces (its vtable's +0x470) and its velocity.

use std::collections::VecDeque;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use larp_game::settings::ControllerOption;

/// The car's transform by its number, and the velocity of one. (A log of both
/// calls while driving: the vtable's gives the unit vector ahead, this one m/s.)
const TRANSFORM: usize = 0x50b_b780;
const VELOCITY: usize = 0x4e4_0a00;
const TRANSFORM_ENTRY: [u8; 8] = [0xb8, 0x11, 0x05, 0x00, 0x00, 0x48, 0x8d, 0x15];
const VELOCITY_ENTRY: [u8; 16] =
    [0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x81, 0xec, 0xf8];

/// Kinds of vehicle (+0xfa; 0 is a car) the title steers in other ways.
const NO_CARS: [u8; 6] = [1, 8, 9, 10, 11, 14];

/// A hit changes the velocity by more than tyres and brakes can: this much in
/// a frame (m/s), and this fast (m/s each second).
const CHANGE: f32 = 1.0;
const RATE: f32 = 28.0;
/// Of it, at least so much sideways to be on a side.
const SIDEWAYS: f32 = 0.3;
/// A scrape or a knock takes several frames: the velocity is compared with the
/// one so long ago too. Hard cornering changes it as much (1.3 m/s), so such a
/// hit counts only with haptics as loud as a collision's (a log while driving:
/// 0.0 to 0.3 on the road, under 0.8 for most gear changes, 1.1 to 3.6 for hits).
const SOFT_OVER: Duration = Duration::from_millis(90);
const SOFT_CHANGE: f32 = 0.8;
const LOUD: f32 = 0.8;
/// How long the haptics count as loud after they were.
const LOUD_FOR: Duration = Duration::from_millis(400);
/// Straight into something with a corner of the car, it is turned by at least
/// so much more (radians) than it was turning.
const KICK: f32 = 0.035;
/// How long the hit's side stands out whole, and until it is over.
const WHOLE: Duration = Duration::from_millis(500);
const OVER: Duration = Duration::from_millis(900);

#[repr(C, align(16))]
#[derive(Clone, Copy, Default)]
struct Vector([f32; 4]);

type Transform = extern "system" fn(u32) -> usize;
type Facing = extern "system" fn(usize, *mut Vector, u8) -> usize;
type Velocity = extern "system" fn(usize, *mut Vector) -> usize;

/// The car as it was in one frame.
#[derive(Clone, Copy)]
struct Frame {
    car: usize,
    when: Instant,
    velocity: [f32; 2],
    facing: [f32; 2],
}

/// A hit: when, where (-1 all left to 1 all right), and whether it counts only
/// with loud haptics.
#[derive(Clone, Copy)]
struct Hit {
    when: Instant,
    side: f32,
    soft: bool,
}

/// The last frames, the newest last.
static SEEN: Mutex<VecDeque<Frame>> = Mutex::new(VecDeque::new());
static HIT: Mutex<Option<Hit>> = Mutex::new(None);
/// When the haptics were last loud.
static LOUD_AT: Mutex<Option<Instant>> = Mutex::new(None);

/// Whether the two functions are the expected ones.
///
/// # Safety
/// The title image of `size` bytes is mapped at `base`.
pub(super) unsafe fn known(base: usize, size: usize) -> bool {
    // SAFETY: the caller's; inside the image.
    TRANSFORM.max(VELOCITY) + 16 < size
        && unsafe {
            std::slice::from_raw_parts((base + TRANSFORM) as *const u8, 8) == TRANSFORM_ENTRY
                && std::slice::from_raw_parts((base + VELOCITY) as *const u8, 16) == VELOCITY_ENTRY
        }
}

/// How much the sides are told apart, 0 to 1.
fn amount() -> f32 {
    match super::options::chosen(ControllerOption::StrongerSide).unwrap_or(0.0) {
        v if v <= 0.0 => 0.0,
        v if v < 2.0 => 0.5,
        v if v < 4.0 => 0.8,
        _ => 1.0,
    }
}

/// Looks at the car the player drives, once a frame.
///
/// # Safety
/// `vehicle` is the title's vehicle, on its thread, and [`known`] held for
/// the image at `base`.
pub(super) unsafe fn watch(base: usize, vehicle: usize) {
    if amount() == 0.0 {
        return;
    }
    let (mut velocity, mut facing) = (Vector::default(), Vector::default());
    // SAFETY: the caller's; the calls are the title's own for this car.
    unsafe {
        if NO_CARS.contains(&*((vehicle + 0xfa) as *const u8)) {
            return;
        }
        let transform: Transform = std::mem::transmute(base + TRANSFORM);
        let transform = transform(*((vehicle + 0x9c) as *const u32));
        if transform == 0 {
            return;
        }
        let faces: Facing = std::mem::transmute(*((*(vehicle as *const usize) + 0x470) as *const usize));
        faces(vehicle, &raw mut facing, 0);
        let of: Velocity = std::mem::transmute(base + VELOCITY);
        of(transform, &raw mut velocity);
    }
    let now = Instant::now();
    let frame = Frame {
        car: vehicle,
        when: now,
        velocity: [velocity.0[0], velocity.0[1]],
        facing: [facing.0[0], facing.0[1]],
    };
    let Ok(mut seen) = SEEN.lock() else { return };
    if seen.back().is_some_and(|last| last.car != vehicle || now.duration_since(last.when) > Duration::from_millis(150)) {
        seen.clear();
    }
    seen.push_back(frame);
    while seen.len() > 64 || seen.front().is_some_and(|f| now.duration_since(f.when) > Duration::from_millis(400)) {
        seen.pop_front();
    }
    let found = found(seen.make_contiguous());
    drop(seen);
    let Some(hit) = found else { return };
    let Ok(mut last) = HIT.lock() else { return };
    let active = last.filter(|l| l.when.elapsed() < OVER);
    // One from a side is not taken over by the same crash's push from ahead.
    if active.is_some_and(|l| l.side.abs() > hit.side.abs() && (l.side * hit.side <= 0.0 || (hit.soft && !l.soft))) {
        return;
    }
    if active.is_none() && (!hit.soft || loud()) {
        tracing::info!(
            side = format_args!("{:.2}", hit.side),
            scrape = hit.soft,
            "haptics: the car was hit (side: -1 left, 0 ahead or behind, 1 right)"
        );
    }
    *last = Some(hit);
}

/// The hit the last of `frames` shows, if any: a blow since the frame before,
/// or a push over the last few.
fn found(frames: &[Frame]) -> Option<Hit> {
    let (&now, before) = frames.split_last()?;
    let seconds = |from: &Frame| now.when.duration_since(from.when).as_secs_f32();
    let last = before.last()?;
    let reference = before.iter().rposition(|f| now.when.duration_since(f.when) >= SOFT_OVER);
    // How much more it turned in that time than in the time before it.
    let kick = reference.and_then(|at| {
        let from = before[at];
        let older = before[..at].iter().rev().find(|f| from.when.duration_since(f.when) >= SOFT_OVER)?;
        let past = turned(older.facing, from.facing) / from.when.duration_since(older.when).as_secs_f32();
        Some(turned(from.facing, now.facing) - past * seconds(&from))
    });
    if seconds(last) > 0.002
        && let Some(side) = side(last.velocity, now.velocity, now.facing, CHANGE.max(RATE * seconds(last)), kick)
    {
        return Some(Hit { when: now.when, side, soft: false });
    }
    let from = before[reference?];
    let side = side(from.velocity, now.velocity, from.facing, SOFT_CHANGE, kick)?;
    (side != 0.0).then_some(Hit { when: now.when, side, soft: true })
}

/// The angle from one way to another, to the left positive.
fn turned(from: [f32; 2], to: [f32; 2]) -> f32 {
    (from[0] * to[1] - from[1] * to[0]).atan2(from[0] * to[0] + from[1] * to[1])
}

/// Whether the haptics are, or just were, as loud as a collision's.
fn loud() -> bool {
    let mut at = LOUD_AT.lock().unwrap_or_else(|e| e.into_inner());
    if super::haptics::levels().into_iter().any(|l| l > LOUD) {
        *at = Some(Instant::now());
    }
    at.is_some_and(|at| at.elapsed() < LOUD_FOR)
}

/// The hit that is felt now, its side.
fn felt() -> Option<(Duration, f32)> {
    let loud = loud();
    let hit = (*HIT.lock().unwrap_or_else(|e| e.into_inner()))?;
    let since = hit.when.elapsed();
    (since < OVER && hit.side != 0.0 && (!hit.soft || loud)).then_some((since, hit.side))
}

/// Where a change of velocity of at least `least` came from: -1 the left to 1
/// the right, 0 ahead or behind. `kick` is how much the car was turned by it,
/// which tells the corner where the push is along the car.
fn side(before: [f32; 2], after: [f32; 2], facing: [f32; 2], least: f32, kick: Option<f32>) -> Option<f32> {
    let by = [after[0] - before[0], after[1] - before[1]];
    let change = by[0].hypot(by[1]);
    let ahead = facing[0].hypot(facing[1]);
    // More than 60 m/s is the car being put elsewhere.
    if !(least..60.0).contains(&change) || ahead.is_nan() || ahead < 0.1 {
        return None;
    }
    // To the right of the way it faces, and along it.
    let right = (by[0] * facing[1] - by[1] * facing[0]) / ahead / change;
    if right.abs() >= SIDEWAYS {
        return Some(-right.clamp(-1.0, 1.0));
    }
    let along = by[0] * facing[0] + by[1] * facing[1];
    Some(match kick {
        // Stopped at its front left it turns to the left, pushed at its rear left to the right.
        Some(kick) if kick.abs() >= KICK => (kick.signum() * along.signum()) * (kick.abs() / (2.0 * KICK)).min(1.0),
        _ => 0.0,
    })
}

/// The gains of the left and the right grip now.
pub(super) fn gains() -> [f32; 2] {
    let amount = amount();
    if amount == 0.0 {
        return [1.0; 2];
    }
    felt().map_or([1.0; 2], |(since, side)| gains_at(since, side, amount))
}

fn gains_at(since: Duration, side: f32, amount: f32) -> [f32; 2] {
    let left = 1.0 - since.saturating_sub(WHOLE).as_secs_f32() / (OVER - WHOLE).as_secs_f32();
    // Half sideways is already all on that side.
    let turned = (side.abs() * 1.6).min(1.0) * amount * left.clamp(0.0, 1.0);
    let (strong, weak) = (1.0 + 0.3 * turned, 1.0 - turned);
    if side < 0.0 { [strong, weak] } else if side > 0.0 { [weak, strong] } else { [1.0; 2] }
}

/// The motors' speeds (the left, heavy one; the right, light one) with the
/// hit's side: the stronger of the two there.
pub(super) fn motors(speeds: (u16, u16)) -> (u16, u16) {
    if speeds == (0, 0) || amount() == 0.0 {
        return speeds;
    }
    felt().map_or(speeds, |(_, side)| motors_at(speeds, side, amount()))
}

fn motors_at((left, right): (u16, u16), side: f32, amount: f32) -> (u16, u16) {
    let strong = left.max(right);
    let turned = (side.abs() * 1.6).min(1.0) * amount;
    let weak = |v: u16| (f32::from(v) * (1.0 - turned)) as u16;
    if side < 0.0 { (strong, weak(right)) } else { (weak(left), strong) }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The frames of a car at 30 a second, by their velocity and facing.
    fn run(of: &[([f32; 2], [f32; 2])]) -> Vec<Frame> {
        let start = Instant::now();
        of.iter()
            .enumerate()
            .map(|(i, &(velocity, facing))| Frame { car: 1, when: start + Duration::from_millis(33) * i as u32, velocity, facing })
            .collect()
    }

    fn hit(of: &[([f32; 2], [f32; 2])]) -> Option<(f32, bool)> {
        found(&run(of)).map(|h| (h.side, h.soft))
    }

    const NORTH: [f32; 2] = [0.0, 1.0];

    #[test]
    fn a_hit_is_on_the_side_it_throws_the_car_from() {
        // Facing north at 20 m/s, thrown east: hit on the left.
        assert_eq!(hit(&[([0.0, 20.0], NORTH), ([4.0, 20.0], NORTH)]), Some((-1.0, false)));
        assert_eq!(hit(&[([0.0, 20.0], NORTH), ([-4.0, 20.0], NORTH)]), Some((1.0, false)));
        // Facing east, thrown south (its right): the left again.
        assert_eq!(hit(&[([20.0, 0.0], [1.0, 0.0]), ([20.0, -4.0], [1.0, 0.0])]), Some((-1.0, false)));
        // Into a wall, and from behind.
        assert_eq!(hit(&[([0.0, 20.0], NORTH), ([0.0, 5.0], NORTH)]), Some((0.0, false)));
        assert_eq!(hit(&[([0.0, 5.0], NORTH), ([0.3, 9.0], NORTH)]), Some((0.0, false)));
    }

    #[test]
    fn a_scrape_over_some_frames_is_a_soft_hit() {
        let of = [0.0, 0.0, -0.4, -0.8, -1.2].map(|x| ([x, 17.0], NORTH));
        let (side, soft) = hit(&of).unwrap();
        assert!(side > 0.9 && soft);
    }

    #[test]
    fn a_corner_hit_head_on_is_told_by_the_turn() {
        // Straight ahead, then stopped at the front left: it turns left.
        let left = [-0.1, 0.995];
        let mut of = vec![([0.0, 20.0], NORTH); 8];
        of.push(([0.0, 14.0], left));
        assert!(hit(&of).unwrap().0 < -0.9);
        of[8].1 = [0.1, 0.995];
        assert!(hit(&of).unwrap().0 > 0.9);
        // Turning at one rate while braking hard is none.
        let of: Vec<_> = (0..9)
            .map(|i| {
                let a = 0.04 * i as f32;
                ([0.0, 20.0 - 0.4 * i as f32], [-a.sin(), a.cos()])
            })
            .collect();
        assert_eq!(hit(&of), None);
    }

    #[test]
    fn driving_is_no_hit() {
        assert_eq!(hit(&[([0.0, 30.0], NORTH), ([0.0, 29.5], NORTH)]), None);
        assert_eq!(hit(&[([0.0, 30.0], NORTH), ([0.5, 30.0], NORTH)]), None);
        assert_eq!(hit(&[([0.0, 70.0], NORTH), ([0.0, 0.0], NORTH)]), None);
        assert_eq!(hit(&[([0.0, 20.0], [0.0; 2]), ([4.0, 20.0], [0.0; 2])]), None);
        assert_eq!(hit(&[([0.0, 20.0], NORTH), ([f32::NAN, 20.0], NORTH)]), None);
        assert_eq!(hit(&[([0.0, 20.0], NORTH)]), None);
    }

    #[test]
    fn the_other_grip_is_turned_down_for_a_moment() {
        assert_eq!(gains_at(Duration::ZERO, -1.0, 1.0), [1.3, 0.0]);
        assert_eq!(gains_at(Duration::ZERO, 1.0, 0.5), [0.5, 1.15]);
        assert_eq!(gains_at(OVER, -1.0, 1.0), [1.0, 1.0]);
        assert_eq!(gains_at(Duration::ZERO, 0.0, 1.0), [1.0, 1.0]);
        assert_eq!(motors_at((100, 40), -1.0, 1.0), (100, 0));
        assert_eq!(motors_at((100, 40), 1.0, 0.5), (50, 100));
    }
}
