//! A DualSense's motion sensor turns the camera, as the mouse does
//! (`crate::mouselook`) and beside the right stick. Off unless chosen.

use std::time::Instant;

use larp_game::settings::ControllerOption;

use super::options;

/// When the pad's turns move the camera.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum When {
    Off,
    /// While L2 is held, on foot.
    Aiming,
    Always,
}

/// The menu's choice.
pub(crate) fn when() -> When {
    match options::chosen(ControllerOption::Gyro) {
        Some(1.0) => When::Aiming,
        Some(2.0) => When::Always,
        _ => When::Off,
    }
}

/// How far the camera turns for the pad's own turn: across, and up.
pub(crate) fn scale() -> [f32; 2] {
    let far = options::chosen(ControllerOption::GyroSpeed).unwrap_or(1.0);
    let inverted = options::chosen(ControllerOption::GyroInvert) == Some(1.0);
    [far, if inverted { -far } else { far }]
}

/// L2 held this far is aiming.
const AIMING: f32 = 0.2;
/// A longer gap between two reports is not turned through (s).
const GAP: f32 = 0.1;
/// Below the first (degrees a second) a hand is still, above the second the
/// camera gets all of it.
const DEAD: [f32; 2] = [0.25, 2.0];
/// The pad rests while, this long (s), each axis stays in so narrow a band
/// (degrees a second; the accelerometer's, of 8192 to 1 g) and this slow.
const REST: f32 = 1.0;
const REST_TURN: f32 = 1.0;
const REST_SHAKE: i16 = 250;
const REST_SPEED: f32 = 3.0;

/// One report's motion data.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
struct Sample {
    /// Up (front edge up), left, and roll.
    turn: [i16; 3],
    shake: [i16; 3],
    /// The sensor's clock, in thirds of a microsecond.
    clock: u32,
}

/// The motion in a full report. The short Bluetooth one has none.
fn sample(report: &[u8], bluetooth: bool) -> Option<Sample> {
    let at = match (report.first()?, bluetooth) {
        (0x01, false) => 16,
        (0x31, true) => 17,
        _ => return None,
    };
    let data = report.get(at..at + 16)?;
    let word = |i: usize| i16::from_le_bytes([data[2 * i], data[2 * i + 1]]);
    Some(Sample {
        turn: [word(0), word(1), word(2)],
        shake: [word(3), word(4), word(5)],
        clock: u32::from_le_bytes([data[12], data[13], data[14], data[15]]),
    })
}

/// Degrees a second for one count of each axis, from the pad's calibration
/// report (0x05), as Linux works it out; an axis it does not tell, or tells
/// absurdly, gets the sensor's nominal range.
fn calibration(report: &[u8]) -> [f32; 3] {
    const NOMINAL: f32 = 2048.0 / 32767.0;
    let word = |at: usize| {
        report.get(at..at + 2).map_or(0.0, |b| f32::from(i16::from_le_bytes([b[0], b[1]])))
    };
    let speed = word(19) + word(21);
    [0, 1, 2].map(|axis| {
        let rest = word(1 + 2 * axis);
        let range = (word(7 + 4 * axis) - rest).abs() + (word(9 + 4 * axis) - rest).abs();
        let scale = speed / range;
        if report.first() == Some(&0x05) && (NOMINAL / 4.0..=NOMINAL * 4.0).contains(&scale) {
            scale
        } else {
            NOMINAL
        }
    })
}

/// What the axes did since the pad last moved.
#[derive(Clone, Copy)]
struct Rest {
    time: f32,
    count: f32,
    sum: [f32; 3],
    turn: [[f32; 2]; 3],
    shake: [[i16; 2]; 3],
}

impl Rest {
    fn new(turn: [f32; 3], shake: [i16; 3]) -> Self {
        Self { time: 0.0, count: 1.0, sum: turn, turn: turn.map(|v| [v; 2]), shake: shake.map(|v| [v; 2]) }
    }

    /// Adds a sample; what the resting axes read once they rested long enough.
    fn add(&mut self, turn: [f32; 3], shake: [i16; 3], dt: f32) -> Option<[f32; 3]> {
        self.time += dt;
        self.count += 1.0;
        for i in 0..3 {
            self.sum[i] += turn[i];
            self.turn[i] = [self.turn[i][0].min(turn[i]), self.turn[i][1].max(turn[i])];
            self.shake[i] = [self.shake[i][0].min(shake[i]), self.shake[i][1].max(shake[i])];
        }
        let mean = self.sum.map(|sum| sum / self.count);
        let still = self.turn.iter().all(|[low, high]| high - low <= REST_TURN)
            && self.shake.iter().all(|[low, high]| high.saturating_sub(*low) <= REST_SHAKE)
            && mean.iter().all(|v| v.abs() <= REST_SPEED);
        if still && self.time < REST {
            return None;
        }
        *self = Self::new(turn, shake);
        still.then_some(mean)
    }
}

/// One pad's motion, from report to report.
pub(super) struct Gyro {
    scale: [f32; 3],
    /// What the axes read at rest, `None` until the pad has rested.
    drift: Option<[f32; 3]>,
    last: Option<(Sample, Instant)>,
    rest: Option<Rest>,
}

impl Gyro {
    /// `report`: the pad's calibration, feature report 0x05.
    pub(super) fn new(report: &[u8]) -> Self {
        Self { scale: calibration(report), drift: None, last: None, rest: None }
    }

    /// Sends the camera how the pad turned since its last report; `l2` as the
    /// title gets it.
    pub(super) fn read(&mut self, report: &[u8], bluetooth: bool, l2: f32, now: Instant) {
        let when = when();
        if when == When::Off {
            (self.last, self.rest) = (None, None);
            return;
        }
        let Some([left, up]) = sample(report, bluetooth).and_then(|s| self.turned(s, now)) else { return };
        if when == When::Always || l2 >= AIMING {
            crate::mouselook::gyro_turned(left, up);
        }
    }

    /// How far the pad turned since the last sample: left and up, in radians.
    fn turned(&mut self, new: Sample, now: Instant) -> Option<[f32; 2]> {
        let (old, then) = self.last.replace((new, now))?;
        if new == old {
            return None;
        }
        let dt = match new.clock.wrapping_sub(old.clock) {
            // A sensor clock that stands still: by ours.
            0 => now.saturating_duration_since(then).as_secs_f32(),
            thirds => (f64::from(thirds) / 3e6) as f32,
        };
        if dt > GAP {
            self.rest = None;
            return None;
        }
        let turn = [0, 1, 2].map(|i| f32::from(new.turn[i]) * self.scale[i]);
        match &mut self.rest {
            None => self.rest = Some(Rest::new(turn, new.shake)),
            Some(rest) => {
                if let Some(read) = rest.add(turn, new.shake, dt) {
                    // Half way from then on: no jump if a hand only held still.
                    self.drift = Some(self.drift.map_or(read, |old| [0, 1, 2].map(|i| (old[i] + read[i]) / 2.0)));
                }
            }
        }
        let drift = self.drift.unwrap_or_default();
        let (up, left) = (turn[0] - drift[0], turn[1] - drift[1]);
        let share = ((up.hypot(left) - DEAD[0]) / (DEAD[1] - DEAD[0])).clamp(0.0, 1.0);
        Some([left, up].map(|v| (v * share * dt).to_radians()))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A calibration report: `speed` degrees a second read as `plus` and `minus`
    /// counts on each axis, about `rest`.
    fn calibrated(speed: i16, plus: i16, minus: i16, rest: i16) -> Vec<u8> {
        let mut report = vec![0u8; 41];
        report[0] = 0x05;
        let mut put = |at: usize, v: i16| report[at..at + 2].copy_from_slice(&v.to_le_bytes());
        for axis in 0..3 {
            put(1 + 2 * axis, rest);
            put(7 + 4 * axis, plus);
            put(9 + 4 * axis, minus);
        }
        put(19, speed);
        put(21, speed);
        report
    }

    fn at(turn: [i16; 3], clock: u32) -> Sample {
        Sample { turn, shake: [0, 8192, 0], clock }
    }

    const MS: u32 = 3000;

    #[test]
    fn motion_is_read_from_full_reports_only() {
        let expected = Sample { turn: [-2, 300, 5], shake: [1, 8192, -7], clock: 0x8000_0001 };
        for (id, from, len, bluetooth) in [(0x01, 16, 64, false), (0x31, 17, 78, true)] {
            let mut report = vec![0u8; len];
            report[0] = id;
            for (i, v) in expected.turn.iter().chain(&expected.shake).enumerate() {
                report[from + 2 * i..][..2].copy_from_slice(&v.to_le_bytes());
            }
            report[from + 12..][..4].copy_from_slice(&expected.clock.to_le_bytes());
            assert_eq!(sample(&report, bluetooth), Some(expected));
            assert_eq!(sample(&report, !bluetooth), None);
            assert_eq!(sample(&report[..from + 15], bluetooth), None);
        }
        // The short Bluetooth report, also as long as Windows makes it.
        assert_eq!(sample(&[0x01; 10], true), None);
        assert_eq!(sample(&[0x01; 78], true), None);
        assert_eq!(sample(&[], true), None);
    }

    #[test]
    fn the_pads_calibration_is_used_unless_it_makes_no_sense() {
        let scale = calibration(&calibrated(540, 8640, -8640, 0))[0];
        assert!((scale - 0.0625).abs() < 1e-6);
        // About a resting point that is not zero.
        assert_eq!(calibration(&calibrated(540, 8660, -8620, 20)), [scale; 3]);
        let nominal = [2048.0 / 32767.0; 3];
        for bad in [
            vec![],
            vec![0x05],
            vec![0u8; 41],
            calibrated(540, 0, 0, 0),
            calibrated(0, 8640, -8640, 0),
            calibrated(540, 3, -3, 0),
            calibrated(-540, 8640, -8640, 0),
        ] {
            assert_eq!(calibration(&bad), nominal);
        }
    }

    #[test]
    fn a_turn_is_as_far_as_the_pad_turned_however_often_it_reports() {
        // 100 degrees a second to the left for half a second, up at half that.
        let turn = [800, 1600, 0];
        let calibration = calibrated(540, 8640, -8640, 0);
        for (every, steps) in [(1u32, 500u32), (4, 125), (25, 20)] {
            let mut gyro = Gyro::new(&calibration);
            let now = Instant::now();
            // The sensor's clock runs over on the way.
            let start = u32::MAX - 100 * MS;
            assert_eq!(gyro.turned(at(turn, start), now), None, "nothing before the first report");
            let mut sum = [0.0f32; 2];
            for i in 1..=steps {
                let sample = at(turn, start.wrapping_add(i * every * MS));
                let [left, up] = gyro.turned(sample, now).unwrap();
                sum = [sum[0] + left, sum[1] + up];
                assert_eq!(gyro.turned(sample, now), None, "the same report again");
            }
            let [left, up] = sum.map(f32::to_degrees);
            assert!((left - 50.0).abs() < 0.01 && (up - 25.0).abs() < 0.01, "{left} {up}");
        }
    }

    #[test]
    fn a_gap_turns_nothing_and_a_dead_sensor_clock_gives_way_to_ours() {
        let mut gyro = Gyro::new(&[]);
        let now = Instant::now();
        gyro.turned(at([0, 1600, 0], 0), now);
        assert_eq!(gyro.turned(at([0, 1600, 0], 101 * MS), now), None);
        // The clock went back: a gap too.
        assert_eq!(gyro.turned(at([0, 1600, 0], 50 * MS), now), None);
        assert!(gyro.turned(at([0, 1600, 0], 54 * MS), now).is_some());
        let later = now + std::time::Duration::from_millis(10);
        let [left, _] = gyro.turned(at([0, 1601, 0], 54 * MS), later).unwrap();
        assert!((left.to_degrees() - 1.0).abs() < 0.01, "{left}");
    }

    #[test]
    fn a_still_hand_moves_nothing_and_the_dead_zone_has_no_edge() {
        let turned = |counts: i16| {
            let mut gyro = Gyro::new(&calibrated(540, 8640, -8640, 0));
            let now = Instant::now();
            gyro.turned(at([0, counts, 0], 0), now);
            gyro.turned(at([0, counts, 0], 4 * MS), now).unwrap()[0].to_degrees() / 0.004
        };
        assert_eq!((turned(0), turned(4), turned(-4)), (0.0, 0.0, 0.0));
        let mut before = 0.0;
        for counts in 5..40 {
            let speed = turned(counts);
            assert!(speed > before && speed - before < 0.2, "{counts}: {before} to {speed}");
            assert!((speed + turned(-counts)).abs() < 1e-5);
            before = speed;
        }
        assert!((turned(32) - 2.0).abs() < 1e-3);
    }

    #[test]
    fn drift_is_learned_only_while_the_pad_rests() {
        let now = Instant::now();
        let mut clock = 0u32;
        let mut run = |gyro: &mut Gyro, ms: u32, turn: &dyn Fn(u32) -> [i16; 3], shake: i16| {
            let mut sum = 0.0;
            for i in 0..ms / 4 {
                clock += 4 * MS;
                let sample = Sample { turn: turn(i), shake: [0, 8192 + shake * (i % 2) as i16, 0], clock };
                sum += gyro.turned(sample, now).map_or(0.0, |t| t[0].to_degrees());
            }
            sum
        };
        let mut gyro = Gyro::new(&calibrated(540, 8640, -8640, 0));
        // Adrift by 1.5 degrees a second, with some noise.
        let resting = |i: u32| [(i % 3) as i16, 24 + (i % 2) as i16, -8];
        run(&mut gyro, 900, &resting, 20);
        assert_eq!(gyro.drift, None);
        run(&mut gyro, 300, &resting, 20);
        assert!((gyro.drift.unwrap()[1] - 1.53).abs() < 0.05, "{:?}", gyro.drift);
        assert_eq!(run(&mut gyro, 2000, &resting, 20), 0.0, "a resting pad turns nothing");
        // Turned on purpose: evenly, unsteadily, and slowly in a hand that shakes.
        let drift = gyro.drift;
        assert!(run(&mut gyro, 3000, &|_| [0, 160, 0], 20) > 20.0);
        run(&mut gyro, 3000, &|i| [0, if i % 100 < 50 { 10 } else { 40 }, 0], 20);
        run(&mut gyro, 3000, &|_| [0, 40, 0], 600);
        assert_eq!(gyro.drift, drift);
    }

    #[test]
    fn it_is_off_unless_chosen() {
        assert_eq!((when(), scale()), (When::Off, [1.0, 1.0]));
        options::set(ControllerOption::Gyro, Some(0.0));
        assert_eq!(when(), When::Off);
        options::set(ControllerOption::Gyro, None);
        options::set(ControllerOption::GyroSpeed, Some(2.2));
        options::set(ControllerOption::GyroInvert, Some(1.0));
        assert_eq!(scale(), [2.2, -2.2]);
        options::set(ControllerOption::GyroSpeed, None);
        options::set(ControllerOption::GyroInvert, None);
    }
}
