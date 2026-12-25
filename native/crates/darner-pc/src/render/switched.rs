//! Switches of ours, and one of them turned every three seconds within a run (`POLKA_TRIAL=<switch>`).
//!
//! Two runs of one build differ by more than most changes are worth: the place, the time of day and the traffic are others. So the run itself is cut into
//! halves: three seconds with the switch, three without, and so on, as long as the world is drawn. What drifts, drifts in both. (Longshot's `HOS_AB` does it
//! like that; the idea is from there, GPL-3.0-or-later.) Once a minute the log has what a frame took in both halves, what the card's graphics
//! queue worked in those the clock looked at ([`super::clock`]), and how far the difference between them is to be believed.
//!
//! * Each period with the switch is compared with the mean of its two neighbours without: that takes a steady drift out.
//! * The first half second behind each turn counts for nobody: the frames under way are still of the other half.
//! * A frame that took more than a quarter of a second is loading or a menu, and is left out.
//!
//! `POLKA_TRIAL=NOTHING` turns no switch: what the log says then is what chance alone makes of it in that place.
//!
//! Only a switch asked at every use can take part, one where nothing that is built with it outlives the turn: a [`Switch`].
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering::Relaxed};
use std::sync::{Mutex, OnceLock};
use std::time::{Duration, Instant};

const PERIOD: Duration = Duration::from_secs(3);
const SETTLES: Duration = Duration::from_millis(500);
const LONGEST: Duration = Duration::from_millis(250);
const EVERY: Duration = Duration::from_secs(60);
/// The name that turns nothing.
const NOTHING: &str = "NOTHING";

/// The half of the trial that is on, and whether anybody asked for the switch.
static SIDE: AtomicBool = AtomicBool::new(false);
static ASKED: AtomicBool = AtomicBool::new(false);

/// The switch that is on trial.
fn named() -> Option<&'static str> {
    static NAME: OnceLock<Option<String>> = OnceLock::new();
    NAME.get_or_init(|| std::env::var("POLKA_TRIAL").ok().map(|v| v.trim().to_owned()).filter(|v| !v.is_empty() && v != "0")).as_deref()
}

/// `POLKA_<NAME>=0|1`, read once; on trial it turns itself.
pub(crate) struct Switch {
    variable: &'static str,
    usual: bool,
    what: &'static str,
    /// 0: not read yet, 1: off, 2: on, 3: on trial.
    is: AtomicU8,
}

impl Switch {
    /// On unless the variable says 0. `what` it does, for the log.
    pub(crate) const fn new(variable: &'static str, what: &'static str) -> Switch {
        Switch { variable, usual: true, what, is: AtomicU8::new(0) }
    }

    /// Off unless the variable says 1.
    pub(crate) const fn for_trying(variable: &'static str, what: &'static str) -> Switch {
        Switch { variable, usual: false, what, is: AtomicU8::new(0) }
    }

    #[inline(always)]
    pub(crate) fn on(&self) -> bool {
        match self.is.load(Relaxed) {
            1 => false,
            2 => true,
            3 => SIDE.load(Relaxed),
            _ => self.read(named(), std::env::var(self.variable).ok()),
        }
    }

    /// Whether it is on now or may be later in this run.
    pub(crate) fn may_be_on(&self) -> bool {
        self.on() || self.is.load(Relaxed) == 3
    }

    #[cold]
    fn read(&self, trial: Option<&str>, value: Option<String>) -> bool {
        if trial == Some(self.variable) {
            // (Two threads may both be the first: it is said twice then.)
            ASKED.store(true, Relaxed);
            tracing::info!("PC renderer: {} is on trial: on and off by turns (POLKA_TRIAL)", self.variable);
            self.is.store(3, Relaxed);
            return SIDE.load(Relaxed);
        }
        let on = match value.as_deref().map(str::trim) {
            Some("0" | "off" | "false" | "no") => false,
            Some("1" | "on" | "true" | "yes") => true,
            None | Some("") => self.usual,
            Some(other) => {
                tracing::warn!("PC renderer: {}={other} is neither 0 nor 1: it stays {}", self.variable, u8::from(self.usual));
                self.usual
            }
        };
        if self.is.swap(1 + u8::from(on), Relaxed) == 0 {
            tracing::info!("PC renderer: {}={}: {} {}", self.variable, u8::from(on), self.what, if on { "is on" } else { "is off" });
        }
        on
    }
}

/// Whether a trial goes on: the clock looks at as many frames as it can then.
#[inline]
pub(crate) fn on_trial() -> bool {
    named().is_some()
}

/// The half a frame that is recorded now is of. `None`: no trial, or a frame that counts for nobody.
pub(crate) fn side() -> Option<bool> {
    named()?;
    let t = TRIAL.lock().unwrap_or_else(|e| e.into_inner());
    t.counts.then(|| SIDE.load(Relaxed))
}

/// The card worked so many milliseconds on a frame of that half (as [`side`] said while it was recorded).
pub(crate) fn card(side: bool, ms: f64) {
    TRIAL.lock().unwrap_or_else(|e| e.into_inner()).halves.card(side, ms);
}

/// The sum of some frames and how many they were.
#[derive(Clone, Copy, Default)]
struct Mean {
    sum: f64,
    count: u32,
}

impl Mean {
    fn add(&mut self, v: f64) {
        self.sum += v;
        self.count += 1;
    }
    fn is(&self) -> Option<f64> {
        (self.count > 0).then(|| self.sum / f64::from(self.count))
    }
}

/// One period: which half, a frame's time, the card's work.
#[derive(Clone, Copy, Default)]
struct Period {
    on: bool,
    frames: Mean,
    card: Mean,
}

#[derive(Default)]
struct Halves(Vec<Period>);

/// The difference that is found, and how far off it may be (95 of 100 times it is not).
type Found = (f64, f64);

impl Halves {
    fn begin(&mut self, on: bool) {
        self.0.push(Period { on, ..Period::default() });
    }

    fn frame(&mut self, ms: f64) {
        if let Some(p) = self.0.last_mut() {
            p.frames.add(ms);
        }
    }

    /// (What the card says comes some frames later: it belongs to the last period of that half.)
    fn card(&mut self, side: bool, ms: f64) {
        if let Some(p) = self.0.iter_mut().rev().take(2).find(|p| p.on == side) {
            p.card.add(ms);
        }
    }

    fn mean(&self, on: bool, of: fn(&Period) -> Mean) -> Mean {
        self.0.iter().filter(|p| p.on == on).map(of).fold(Mean::default(), |a, m| Mean { sum: a.sum + m.sum, count: a.count + m.count })
    }

    /// Each period with the switch against the mean of its neighbours without.
    fn difference(&self, of: fn(&Period) -> Mean) -> Option<Found> {
        let d: Vec<f64> = self
            .0
            .windows(3)
            .filter(|w| w[1].on && !w[0].on && !w[2].on)
            .filter_map(|w| Some(of(&w[1]).is()? - (of(&w[0]).is()? + of(&w[2]).is()?) / 2.0))
            .collect();
        if d.len() < 4 {
            return None;
        }
        let n = d.len() as f64;
        let mean = d.iter().sum::<f64>() / n;
        let variance = d.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / (n - 1.0);
        // (Neighbours that two of them share make the mean less sure than as many that share none: by the root of 4/3.)
        Some((mean, 2.0 * (variance / n * 4.0 / 3.0).sqrt()))
    }

    fn line(&self, name: &str) -> String {
        let half = |on| {
            let (f, c) = (self.mean(on, |p| p.frames), self.mean(on, |p| p.card));
            let card = c.is().map_or("the card not measured".to_owned(), |ms| format!("the card's graphics queue worked {ms:.2} ms in {} of them", c.count));
            format!("{}: {} frames of {:.2} ms, {card}", if on { "on" } else { "off" }, f.count, f.is().unwrap_or(0.0))
        };
        let found = |what, d: Option<Found>| match d {
            None => format!("{what}: too few periods yet"),
            Some((mean, off)) => format!("{what}: with it {mean:+.2} ms (+-{off:.2}{})", if mean.abs() <= off { ", so nothing is found" } else { "" }),
        };
        format!(
            "trial of {name} over {} periods: {}; {}; {}; {}",
            self.0.len(),
            half(true),
            half(false),
            found("a frame", self.difference(|p| p.frames)),
            found("the card", self.difference(|p| p.card)),
        )
    }
}

struct Trial {
    halves: Halves,
    last: Option<Instant>,
    turned: Option<Instant>,
    said: Option<Instant>,
    /// Frames recorded now count for the half that is on.
    counts: bool,
}

static TRIAL: Mutex<Trial> = Mutex::new(Trial { halves: Halves(Vec::new()), last: None, turned: None, said: None, counts: false });

impl Trial {
    /// A frame ended at `now`; the half of the next one.
    fn frame(&mut self, world: bool, now: Instant, side: bool) -> bool {
        let took = self.last.replace(now).map(|last| now - last);
        if !world {
            // Behind a menu or a black screen it begins with a new period.
            (self.turned, self.counts) = (None, false);
            return side;
        }
        if let Some(took) = took.filter(|t| self.counts && *t < LONGEST) {
            self.halves.frame(took.as_secs_f64() * 1e3);
        }
        if self.turned.is_none_or(|at| now - at >= PERIOD) {
            (self.turned, self.counts) = (Some(now), false);
            self.halves.begin(!side);
            return !side;
        }
        self.counts = self.turned.is_some_and(|at| now - at >= SETTLES);
        side
    }
}

/// The engine's frame is over; `world`: the last ones were of the world.
pub(crate) fn frame_ends(world: bool) {
    let Some(name) = named() else { return };
    let now = Instant::now();
    let mut t = TRIAL.lock().unwrap_or_else(|e| e.into_inner());
    let side = t.frame(world, now, SIDE.load(Relaxed));
    SIDE.store(side, Relaxed);
    let since = *t.said.get_or_insert(now);
    if world && now - since >= EVERY {
        t.said = Some(now);
        if name != NOTHING && !ASKED.load(Relaxed) {
            tracing::warn!("PC renderer: POLKA_TRIAL={name}: nobody asked for a switch of that name that can be turned in play, so both halves are the same");
        }
        tracing::info!("PC renderer: {}", t.halves.line(name));
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_switch_says_what_its_variable_says() {
        let of = |usual: bool, value: Option<&str>| Switch { variable: "POLKA_OF_A_TEST", usual, what: "a test", is: AtomicU8::new(0) }.read(None, value.map(str::to_owned));
        assert_eq!([Some("0"), Some("1"), None, Some("what?")].map(|v| of(true, v)), [false, true, true, true]);
        assert_eq!([Some("0"), Some("1"), None, Some("")].map(|v| of(false, v)), [false, true, false, false]);
    }

    /// The switch saves two milliseconds of forty while the place gets slower all the time: found, and no more than that. With no switch nothing is.
    #[test]
    fn a_trial_finds_what_a_switch_saves_and_nothing_where_there_is_nothing() {
        for (saves, drift) in [(2.0, 0.01), (0.0, 0.01)] {
            let mut t = Trial { halves: Halves::default(), last: None, turned: None, said: None, counts: false };
            let (mut now, mut side) = (Instant::now(), false);
            let mut turns = 0;
            for n in 0..6000u32 {
                // Now and then a frame stands still, which counts for nobody.
                let stood = if n % 500 == 7 { 400.0 } else { 0.0 };
                let ms = 40.0 + drift * f64::from(n) / 10.0 + f64::from(n * 7919 % 13) / 10.0 - if side { saves } else { 0.0 };
                now += Duration::from_secs_f64((ms + stood) / 1e3);
                let was = side;
                side = t.frame(true, now, side);
                turns += u32::from(side != was);
                if t.counts && n % 14 == 0 {
                    t.halves.card(side, ms - 3.0);
                }
            }
            assert!((70..=90).contains(&turns), "{turns}");
            let line = t.halves.line("X");
            for of in [(|p: &Period| p.frames) as fn(&Period) -> Mean, |p| p.card] {
                let (mean, off) = t.halves.difference(of).unwrap();
                assert!((mean + saves).abs() <= off.max(0.1) && off < 0.5, "{mean} {off}: {line}");
            }
            assert!(t.halves.mean(true, |p| p.frames).count > 2000);
            assert_eq!(line.contains("nothing is found"), saves == 0.0, "{line}");
        }
    }

    #[test]
    fn a_menu_ends_a_period() {
        let mut t = Trial { halves: Halves::default(), last: None, turned: None, said: None, counts: false };
        let start = Instant::now();
        let at = |ms: u64| start + Duration::from_millis(ms);
        assert!(t.frame(true, at(0), false));
        assert!(t.frame(true, at(400), true) && !t.counts);
        assert!(t.frame(true, at(600), true) && t.counts);
        assert!(t.frame(false, at(640), true) && !t.counts);
        assert!(!t.frame(true, at(9000), true) && !t.counts);
        assert_eq!(t.halves.0.len(), 2);
    }
}
