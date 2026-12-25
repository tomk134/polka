//! When the engine's frames begin and its pictures may be shown (`docs/PC_RENDER.md`, "Pace").
//!
//! The engine tells its device how long a frame is to be and then waits for events: the beginning of the next frame, which it only looks at and
//! goes on without, and the turn of the screen's picture, for which it does wait before each present. That holds it to its rate. Here one clock
//! stands for all of them. It ticks once in the length of a frame, counted from its start, so that being late once does not add up; and an event
//! happens once a tick, so no two waits for the same one end on one tick.
//!
//! A frame that took longer than a tick goes on at once, and the wait after it ends with the next tick of the clock, which may be the next moment: a long
//! frame is followed by a short one by this. `POLKA_EVEN_START=1` holds the short one back a little ([`Even`]); off by itself, for if the card had
//! nothing left to do by then, the time is lost.
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use super::generate::Lately;

/// What a wait of the engine's is for: that one counts its frames.
const FRAME: u32 = 0;
/// And for this one before each present.
const TURN: usize = 2;
/// The engine begins its frame although the wait's time was up.
const BEGINS_ANYWAY: u32 = 2;
/// The shortest frame the engine asks for.
const SIXTIETH: Duration = Duration::from_micros(16_667);
/// Windows wakes a thread somewhat late: the end of a wait is not slept.
const AWAKE: Duration = Duration::from_micros(1500);
/// While more than this is left of a wait, it is looked every so often whether the player is back ([`super::idle`]).
const LONG: Duration = Duration::from_millis(40);
const LOOK: Duration = Duration::from_millis(8);

/// How long a frame is when the engine asks for `asked` and the player wants at most `cap` of them a second. The engine's own settings end at 60,
/// so what is as short as that is as short as the player likes; what it wants longer (a film of 30 pictures a second) stays so.
fn length(asked: Duration, cap: Option<u32>) -> Duration {
    match cap.filter(|&c| c > 0).map(|c| Duration::from_secs(1) / c) {
        Some(least) if asked > SIXTIETH => asked.max(least),
        Some(least) => least,
        None => asked,
    }
}

/// A frame's length for a screen whose refreshes are all as long (`POLKA_EVEN_FRAMES=1`): with generated pictures, 58 of them a second on a
/// screen of 100 refreshes stay for one refresh, then two, and a turn of the camera jumps. So a frame is as long as so many refreshes that each
/// of its pictures, made and generated, stays for a whole number of them: with one generated picture and 100 refreshes, four (25 frames, 50
/// pictures a second). `every` if that is next to what was asked for anyway, or nothing is known.
fn even_length(every: Duration, refresh: Option<Duration>, pictures: u32) -> Duration {
    let Some(refresh) = refresh.filter(|r| !r.is_zero()) else { return every };
    if pictures < 2 {
        return every;
    }
    let unit = refresh.as_secs_f64() * f64::from(pictures);
    let fit = unit * (every.as_secs_f64() / unit - 0.03).ceil().max(1.0);
    if (fit - every.as_secs_f64()).abs() < 0.03 * every.as_secs_f64() { every } else { Duration::from_secs_f64(fit) }
}

/// [`length`], and [`even_length`] where the player asks for it.
fn fitted(asked: Duration, cap: Option<u32>) -> Duration {
    static EVEN: std::sync::OnceLock<bool> = std::sync::OnceLock::new();
    let every = length(asked, cap);
    if !*EVEN.get_or_init(|| std::env::var("POLKA_EVEN_FRAMES").is_ok_and(|v| v.trim() == "1")) {
        return every;
    }
    let Some(refresh) = super::refresh::period() else { return every };
    even_length(every, Some(refresh), super::generate::wanted().map_or(1, |made| made + 1))
}

/// The picture's turns lately, for a start that does not come right behind a long frame's.
#[derive(Default)]
struct Even {
    last: Option<Instant>,
    /// The last one was long.
    long: bool,
    lately: Lately,
}

impl Even {
    /// Longer than this nothing was drawn, or something held the game up: nobody is held back for that.
    const STOP: Duration = Duration::from_millis(250);

    /// The turn would be at `at`; one tick is `every`: how much later it is to be. Only after a frame that took longer than they do in the middle, only
    /// where frames take longer than a tick anyway, and never so long that the next is late itself.
    fn hold(&mut self, at: Instant, every: Duration) -> Duration {
        let Some(gap) = self.last.map(|last| at.saturating_duration_since(last)).filter(|&gap| gap < Self::STOP) else {
            *self = Even { last: Some(at), ..Default::default() };
            return Duration::ZERO;
        };
        let usual = self.lately.usual();
        let limited = self.lately.is_known() && usual > every * 53 / 50;
        let hold = if limited && self.long { (usual * 4 / 5).saturating_sub(gap) } else { Duration::ZERO };
        self.long = gap + hold > usual * 23 / 20;
        self.lately.one(gap + hold);
        self.last = Some(at + hold);
        hold
    }
}

struct Clock {
    asked: Duration,
    /// The length of a frame now, since when, and the tick that was then.
    every: Duration,
    since: Instant,
    first: u64,
    /// The tick the last wait for each event ended on.
    last: [u64; 3],
}

impl Clock {
    /// Frames are `every` long from `now` on.
    fn set(&mut self, every: Duration, now: Instant) {
        // (Ticks only count up.)
        let first = self.last.into_iter().max().unwrap_or(0);
        (self.every, self.since, self.first) = (every, now, first);
    }

    /// The tick a wait for `event` that begins `now` and lasts `limit` at the most is to end on, and how long that takes. (Longer than `limit`: its
    /// time is up first.)
    fn next(&self, event: usize, limit: Duration, now: Instant) -> (u64, Duration) {
        let (gone, every) = (now.saturating_duration_since(self.since).as_nanos(), self.every.as_nanos().max(1));
        let last = self.last[event];
        let tick = (self.first + (gone / every) as u64 + 1).max(last + 1);
        let left = Duration::from_nanos((u128::from(tick - self.first) * every).saturating_sub(gone) as u64);
        // What has happened since the last wait for it ended is not waited for again: a frame that took longer than a tick goes on at once. (Not
        // for a wait that only looks.)
        if limit >= left && tick > last + 1 { (tick - 1, Duration::ZERO) } else { (tick, left) }
    }
}

/// See the module.
pub(super) struct Pace {
    clock: Mutex<Clock>,
    /// None: it is not wanted. (One thread waits for the picture's turn.)
    even: Option<Mutex<Even>>,
    /// The most frames a second the player wants.
    cap: fn() -> Option<u32>,
    /// Is told that a frame begins, with the length it should have, and says its number.
    begins: fn(Duration) -> u64,
    /// Waits that ended with their event, of them at once, and with their time; microseconds slept.
    counts: [AtomicU64; 4],
}

impl Pace {
    pub(super) fn new(cap: fn() -> Option<u32>, begins: fn(Duration) -> u64) -> Pace {
        let clock = Clock { asked: SIXTIETH, every: SIXTIETH, since: Instant::now(), first: 0, last: [0; 3] };
        let even = std::env::var("POLKA_EVEN_START").is_ok_and(|v| v.trim() == "1");
        if even {
            tracing::info!("pace: no frame starts right behind a long one (POLKA_EVEN_START)");
        }
        Pace { clock: Mutex::new(clock), even: even.then(Mutex::default), cap, begins, counts: Default::default() }
    }

    fn clock(&self) -> std::sync::MutexGuard<'_, Clock> {
        self.clock.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// The engine wants frames of so many microseconds (0: as it likes).
    pub(super) fn set(&self, microseconds: u32) {
        let asked = if microseconds == 0 { SIXTIETH } else { Duration::from_micros(microseconds.into()) };
        let every = fitted(asked, (self.cap)());
        {
            let mut c = self.clock();
            c.asked = asked;
            c.set(every, Instant::now());
        }
        tracing::info!("PC renderer: the engine wants a frame every {microseconds} microseconds; it gets one every {every:?}");
    }

    /// Waits for an event, `milliseconds` at the most. Whether it came, and the number of the frame that begins with it.
    pub(super) fn wait(&self, event: u32, milliseconds: u32, how: u32) -> (bool, Option<u64>) {
        let place = (event as usize).min(2);
        let limit = Duration::from_millis(milliseconds.into());
        let (tick, left, every) = {
            let mut c = self.clock();
            let now = Instant::now();
            // (The player may have changed it.)
            let every = fitted(c.asked, (self.cap)());
            if every != c.every {
                if every.abs_diff(c.every) > Duration::from_millis(1) {
                    tracing::info!("pace: a frame every {every:?} and no longer every {:?}", c.every);
                }
                c.set(every, now);
            }
            let (tick, left) = c.next(place, limit, now);
            (tick, left, every)
        };
        let came = left <= limit;
        let mut slept = left.min(limit);
        if place == TURN && came
            && let Some(even) = &self.even
        {
            let hold = even.lock().unwrap_or_else(PoisonError::into_inner).hold(Instant::now() + slept, every);
            slept = (slept + hold).min(limit);
        }
        sleep(slept);
        if came {
            let mut c = self.clock();
            c.last[place] = c.last[place].max(tick);
        }
        let [with, at_once, without, time] = &self.counts;
        if came { with } else { without }.fetch_add(1, Relaxed);
        at_once.fetch_add((came && left.is_zero()).into(), Relaxed);
        time.fetch_add(slept.as_micros() as u64, Relaxed);
        let begins = event == FRAME && (came || how & BEGINS_ANYWAY != 0);
        (came, begins.then(|| (self.begins)(every)))
    }

    pub(super) fn line(&self) -> String {
        let (asked, every) = {
            let c = self.clock();
            (c.asked, c.every)
        };
        let [with, at_once, without, time] = self.counts.each_ref().map(|c| c.load(Relaxed));
        format!("pace: a frame every {every:?} (the engine asks for {asked:?}); {with} waits for an event, {at_once} of them over at once, {without} that only looked; slept {} ms in all", time / 1000)
    }
}

fn sleep(time: Duration) {
    if time.is_zero() {
        return;
    }
    let until = Instant::now() + time;
    // (A long wait is one while nobody plays, or for a film: whoever touches something then is not kept waiting.)
    while until.saturating_duration_since(Instant::now()) > LONG {
        std::thread::sleep(LOOK);
        if super::idle::stirs() {
            return;
        }
    }
    let time = until.saturating_duration_since(Instant::now());
    if let Some(most) = time.checked_sub(AWAKE) {
        std::thread::sleep(most);
    }
    while Instant::now() < until {
        std::hint::spin_loop();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const MS: Duration = Duration::from_millis(1);

    #[test]
    fn a_frame_fits_the_refreshes_of_a_screen_that_has_them_all_alike() {
        let (thirtieth, us) = (Duration::from_micros(33_333), |d: Duration| d.as_micros() / 100);
        // 100 refreshes, one generated picture: four refreshes a frame.
        assert_eq!(us(even_length(thirtieth, Some(Duration::from_micros(9961)), 2)), 398);
        // 60 and 120 refreshes: a thirtieth fits as it is.
        assert_eq!(even_length(thirtieth, Some(Duration::from_micros(16_667)), 2), thirtieth);
        assert_eq!(even_length(thirtieth, Some(Duration::from_micros(8333)), 2), thirtieth);
        // No generated pictures, or no screen that is known: as asked.
        assert_eq!(even_length(thirtieth, Some(Duration::from_micros(9961)), 1), thirtieth);
        assert_eq!(even_length(thirtieth, None, 2), thirtieth);
    }

    #[test]
    fn a_frame_is_as_long_as_the_engine_and_the_player_want() {
        let of = |us, cap| length(Duration::from_micros(us), cap).as_micros();
        assert_eq!([None, Some(0), Some(60), Some(240), Some(40), Some(30)].map(|cap| of(16_667, cap)), [16_667, 16_667, 16_666, 4_166, 25_000, 33_333]);
        // Shorter than its shortest is no shorter than the player's.
        assert_eq!((of(8_333, None), of(8_333, Some(60))), (8_333, 16_666));
        // What it wants longer stays; a player who wants fewer gets fewer.
        assert_eq!([None, Some(240), Some(20)].map(|cap| of(33_333, cap)), [33_333, 33_333, 50_000]);
    }

    #[test]
    fn an_event_happens_once_a_tick_and_lateness_does_not_add_up() {
        let start = Instant::now();
        let mut c = Clock { asked: SIXTIETH, every: 10 * MS, since: start, first: 0, last: [0; 3] };
        let ever = 1000 * MS;
        assert_eq!(c.next(2, ever, start + 3 * MS), (1, 7 * MS));
        c.last[2] = 1;
        // Woken a little early: the next one is a tick later all the same. Another event has its own.
        assert_eq!(c.next(2, ever, start + 9 * MS), (2, 11 * MS));
        assert_eq!(c.next(0, ever, start + 9 * MS), (1, MS));
        // A little late: the wait is shorter by that.
        assert_eq!(c.next(2, ever, start + 12 * MS), (2, 8 * MS));
        // Late by more than a tick: over at once, on the tick that passed; and then in step again.
        assert_eq!(c.next(2, ever, start + 34 * MS), (3, Duration::ZERO));
        c.last[2] = 3;
        assert_eq!(c.next(2, ever, start + 34 * MS), (4, 6 * MS));
        // One that only looks finds nothing unless the tick is that near.
        assert_eq!(c.next(0, Duration::ZERO, start + 34 * MS), (4, 6 * MS));
        // Frames of another length count on from the last tick.
        c.set(20 * MS, start + 50 * MS);
        assert_eq!(c.next(2, ever, start + 55 * MS), (4, 15 * MS));
        assert_eq!(c.next(0, ever, start + 55 * MS), (3, Duration::ZERO));
    }

    /// The time from turn to turn (milliseconds) of frames that are ready so long after the turn before.
    fn turns(ready: &[u64], every: Duration) -> Vec<f64> {
        let (mut even, mut at) = (Even::default(), Instant::now());
        even.hold(at, every);
        let turn = |&took: &u64| {
            let next = at + Duration::from_millis(took);
            let next = next + even.hold(next, every);
            (next - std::mem::replace(&mut at, next)).as_secs_f64() * 1000.0
        };
        ready.iter().map(turn).collect()
    }

    #[test]
    fn a_short_frame_behind_a_long_one_is_held_back_and_no_other() {
        let tick = Duration::from_micros(16_667);
        let pairs: Vec<_> = (0..40).map(|i| if i % 2 == 0 { 55 } else { 17 }).collect();
        let gaps = turns(&pairs, tick);
        assert!(gaps[12..].iter().all(|&gap| gap > 25.0), "{gaps:?}");
        // Even ones are never held, nor is a game that is as fast as it is to be, nor one that stood still.
        assert!(turns(&[30; 40], tick).iter().all(|&gap| (gap - 30.0).abs() < 0.1));
        assert!(turns(&[17; 40], tick).iter().all(|&gap| (gap - 17.0).abs() < 0.1));
        let mut stopped = [30; 20];
        stopped[10] = 900;
        assert!((turns(&stopped, tick)[11] - 30.0).abs() < 0.1);
    }

    #[test]
    fn a_frame_is_counted_where_it_begins() {
        static BEGAN: AtomicU64 = AtomicU64::new(0);
        let p = Pace::new(|| Some(200), |every| {
            assert_eq!(every, 5 * MS);
            BEGAN.fetch_add(1, Relaxed) + 1
        });
        p.set(16_667);
        // The engine's loop: it looks whether its frame may begin and begins it, and waits for the turn of the picture.
        let began = Instant::now();
        for n in 1..=10 {
            assert_eq!(p.wait(FRAME, 0, BEGINS_ANYWAY).1, Some(n));
            assert_eq!(p.wait(2, u32::MAX, 0), (true, None));
        }
        let took = began.elapsed();
        assert!(took >= 49 * MS && took < 90 * MS, "{took:?}");
        // One that only looks, and does not begin it.
        assert_eq!(p.wait(FRAME, 0, 0), (false, None));
        assert_eq!(BEGAN.load(Relaxed), 10);
        // And one that waits for it.
        assert_eq!(p.wait(FRAME, u32::MAX, 0), (true, Some(11)));
    }
}
