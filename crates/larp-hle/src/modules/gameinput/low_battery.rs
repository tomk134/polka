//! The F10 menu's Low Battery Warning: at 20% and again at 10%, while it is not
//! charging, the pad's light bar flashes, over the police's lights too, and a note shows
//! at the top of the picture. Off unless chosen.
//!
//! To try it with a full battery, save `dualsense-battery-test.txt` beside the
//! program while the game runs, with the percent to pretend (`20`, or `20
//! charging`). One saved before the game started is not read, so a forgotten
//! one does nothing.

use std::collections::BTreeMap;
use std::sync::{Mutex, PoisonError};
use std::time::{Duration, Instant};

use larp_game::settings::ControllerOption;

use super::options;
use super::playstation::Battery;

/// The percents it warns at, and the one past which it would again.
const LOW: u8 = 20;
const LOWEST: u8 = 10;
const RECOVERED: u8 = 30;
/// A pad says it is low for so long before it is believed.
const SETTLE: Duration = Duration::from_secs(3);

/// The flashes: how long each is on and then off, and all of them.
const BLINK: Duration = Duration::from_millis(400);
const FLASHES: Duration = Duration::from_secs(4);
/// The amber of the pad's own charging light: not a colour of the police's.
const AMBER: [u8; 3] = [0x94, 0x4F, 0x00];
const DARK: [u8; 3] = [0, 0, 0];

pub(super) fn wanted() -> bool {
    options::chosen(ControllerOption::LowBattery) == Some(1.0)
}

/// What one pad was warned of.
#[derive(Default)]
struct Warner {
    /// The percent of the last warning, until it recovered.
    warned: Option<u8>,
    /// The next one's percent, and since when the pad says so.
    due: Option<(u8, Instant)>,
    /// Of a battery pretended for a test.
    test: bool,
}

impl Warner {
    /// Whether to warn now.
    fn step(&mut self, now: Instant, battery: Battery, test: bool) -> bool {
        if self.test != test {
            *self = Warner { test, ..Warner::default() };
        }
        if battery.percent > RECOVERED {
            self.warned = None;
        }
        let at = if battery.percent <= LOWEST { LOWEST } else { LOW };
        if battery.charging || battery.percent > LOW || self.warned.is_some_and(|warned| warned <= at) {
            self.due = None;
            return false;
        }
        let since = match self.due {
            Some((due, since)) if due == at => since,
            _ => now,
        };
        self.due = Some((at, since));
        if now.duration_since(since) < SETTLE {
            return false;
        }
        self.warned = Some(at);
        self.due = None;
        true
    }
}

/// Which pad: its Bluetooth address, the same over both connections, else its
/// path.
pub(super) type Key = (Option<[u8; 6]>, Vec<u16>);

/// Kept past a pad's connection, or each one would warn again.
static WARNERS: Mutex<BTreeMap<Key, Warner>> = Mutex::new(BTreeMap::new());

/// The flashes of one pad's light bar.
#[derive(Default)]
pub(super) struct Flash {
    asked: bool,
    since: Option<Instant>,
    /// It has lit the bar, which then needs a colour after it.
    lit: bool,
}

impl Flash {
    /// The pad says `battery`: warns when it is time to.
    pub(super) fn battery(&mut self, now: Instant, key: &Key, battery: Battery) {
        let mut warners = WARNERS.lock().unwrap_or_else(PoisonError::into_inner);
        if !wanted() {
            warners.clear();
            self.asked = false;
            return;
        }
        let pretended = pretended(now);
        let test = pretended.is_some();
        let battery = pretended.unwrap_or(battery);
        if !warners.contains_key(key) {
            warners.insert(key.clone(), Warner::default());
        }
        let warn = warners.get_mut(key).is_some_and(|warner| warner.step(now, battery, test));
        drop(warners);
        if battery.charging {
            self.asked = false;
        } else if warn {
            (self.asked, self.since) = (true, None);
            tracing::info!(percent = battery.percent, test, "low battery warning");
            larp_gpu::overlay::advisor::note(note(battery.percent, test));
        }
    }

    /// The light bar's colour: the flash's for its few seconds, also while the
    /// police's lights show, else `light`, the one it has without.
    pub(super) fn over(&mut self, now: Instant, light: Option<[u8; 3]>) -> Option<[u8; 3]> {
        if self.asked {
            let gone = now.duration_since(*self.since.get_or_insert(now));
            if gone < FLASHES {
                self.lit = true;
                return Some(if gone.as_millis() / BLINK.as_millis() % 2 == 0 { AMBER } else { DARK });
            }
            self.asked = false;
        }
        light.or(self.lit.then_some(super::playstation::LIGHTBAR_DEFAULT))
    }
}

/// The note's lines.
fn note(percent: u8, test: bool) -> [String; 2] {
    let test = if test { "TEST: " } else { "" };
    let percent = if percent < 10 { "under 10%".to_owned() } else { format!("{percent}%") };
    [format!("{test}CONTROLLER BATTERY LOW ({percent})"), "Plug it in to charge it.".to_owned()]
}

/// The battery in a test file's text.
fn parse(text: &str) -> Option<Battery> {
    let text = text.trim_start_matches('\u{feff}').to_ascii_lowercase();
    let mut words = text.split_whitespace();
    let percent = words.next()?.trim_end_matches('%').parse().ok().filter(|percent| *percent <= 100)?;
    let charging = match words.next() {
        None => false,
        Some("charging") => true,
        Some(_) => return None,
    };
    Some(Battery { percent, charging })
}

/// The battery to pretend, looked for every second.
#[cfg(all(windows, not(test)))]
fn pretended(now: Instant) -> Option<Battery> {
    static SEEN: Mutex<Option<(Instant, Option<Battery>)>> = Mutex::new(None);
    let mut seen = SEEN.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some((at, battery)) = *seen
        && now.duration_since(at) < Duration::from_secs(1)
    {
        return battery;
    }
    let battery = std::env::current_exe().ok().and_then(|exe| read_test(&exe.with_file_name("dualsense-battery-test.txt"), started()?));
    if seen.and_then(|(_, before)| before) != battery {
        tracing::warn!(?battery, "low battery warning: the battery pretended by dualsense-battery-test.txt (none: the pad's own)");
    }
    *seen = Some((now, battery));
    battery
}

#[cfg(not(all(windows, not(test))))]
fn pretended(_now: Instant) -> Option<Battery> {
    None
}

/// The battery in the file at `path`, if it was saved after `started` (a
/// `FILETIME`).
#[cfg(windows)]
fn read_test(path: &std::path::Path, started: u64) -> Option<Battery> {
    use std::os::windows::fs::MetadataExt;
    let saved = std::fs::metadata(path).ok()?.last_write_time();
    if saved <= started {
        return None;
    }
    parse(&std::fs::read_to_string(path).ok()?)
}

/// When this process started, as a `FILETIME`.
#[cfg(windows)]
fn started() -> Option<u64> {
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, GetProcessTimes};
    let zero = FILETIME { dwLowDateTime: 0, dwHighDateTime: 0 };
    let (mut created, mut exited, mut kernel, mut user) = (zero, zero, zero, zero);
    // SAFETY: this process, and four places for the times.
    let told = unsafe { GetProcessTimes(GetCurrentProcess(), &mut created, &mut exited, &mut kernel, &mut user) };
    (told != 0).then(|| u64::from(created.dwHighDateTime) << 32 | u64::from(created.dwLowDateTime))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn battery(percent: u8, charging: bool) -> Battery {
        Battery { percent, charging }
    }

    #[test]
    fn it_warns_once_at_each_level_until_charged_past_thirty() {
        let start = Instant::now();
        let mut warner = Warner::default();
        let mut second = 0;
        // Ten seconds of one reading: how often it warned.
        let mut hold = |percent, charging, test| {
            (0..10).filter(|_| {
                second += 1;
                warner.step(start + Duration::from_secs(second), battery(percent, charging), test)
            }).count()
        };
        assert_eq!((hold(30, false, false), hold(20, true, false)), (0, 0));
        assert_eq!((hold(20, false, false), hold(20, false, false)), (1, 0));
        // To 30% and back is the same warning.
        assert_eq!((hold(30, true, false), hold(20, false, false)), (0, 0));
        assert_eq!((hold(10, false, false), hold(5, false, false)), (1, 0));
        assert_eq!((hold(20, false, false), hold(10, false, false)), (0, 0));
        assert_eq!((hold(40, true, false), hold(20, false, false)), (0, 1));
        assert_eq!((hold(40, true, false), hold(5, false, false), hold(20, false, false)), (0, 1, 0));
        // A test says nothing of the real battery, nor that of the test.
        assert_eq!((hold(20, false, true), hold(20, false, true), hold(20, false, false)), (1, 0, 1));
    }

    #[test]
    fn a_short_low_reading_is_not_believed() {
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let mut warner = Warner::default();
        assert!(!warner.step(at(0), battery(5, false), false));
        assert!(!warner.step(at(2900), battery(5, false), false));
        assert!(!warner.step(at(3000), battery(70, false), false));
        assert!(!warner.step(at(3100), battery(5, false), false));
        assert!(!warner.step(at(6000), battery(5, false), false));
        assert!(warner.step(at(6100), battery(5, false), false));
    }

    #[test]
    fn the_flash_cuts_in_over_the_police_and_gives_the_light_back() {
        let start = Instant::now();
        let at = |ms| start + Duration::from_millis(ms);
        let (red, blue) = (Some([0xFF, 0, 0]), Some([0, 0, 0xFF]));
        let mut flash = Flash::default();
        assert_eq!((flash.over(at(0), red), flash.over(at(0), None)), (red, None));
        flash.asked = true;
        // The police's lights go on changing under it.
        assert_eq!(flash.over(at(0), red), Some(AMBER));
        assert_eq!(flash.over(at(400), blue), Some(DARK));
        assert_eq!(flash.over(at(800), red), Some(AMBER));
        assert_eq!(flash.over(at(3999), blue), Some(DARK));
        assert_eq!((flash.over(at(4000), red), flash.over(at(4400), blue)), (red, blue));
        // A bar nothing else sets does not stay as the flash left it.
        assert_eq!(flash.over(at(20_000), None), Some(super::super::playstation::LIGHTBAR_DEFAULT));
    }

    #[test]
    fn nothing_is_warned_of_unless_chosen_and_charging_ends_the_flash() {
        let start = Instant::now();
        let at = |s| start + Duration::from_secs(s);
        let key = (Some([7; 6]), vec![]);
        let mut flash = Flash::default();
        for s in 0..10 {
            flash.battery(at(s), &key, battery(5, false));
        }
        assert!(!flash.asked);
        options::set(ControllerOption::LowBattery, Some(1.0));
        for s in 10..20 {
            flash.battery(at(s), &key, battery(5, false));
        }
        let asked = flash.asked;
        // The same pad connects again: no second warning.
        let mut again = Flash::default();
        for s in 20..30 {
            again.battery(at(s), &key, battery(5, false));
        }
        flash.battery(at(30), &key, battery(5, true));
        options::set(ControllerOption::LowBattery, None);
        again.battery(at(31), &key, battery(5, false));
        assert!(asked && !again.asked && !flash.asked);
        assert!(WARNERS.lock().unwrap_or_else(PoisonError::into_inner).is_empty());
    }

    #[test]
    fn a_test_file_is_read_only_if_saved_after_the_start() {
        assert_eq!(parse("\u{feff}20\r\n"), Some(battery(20, false)));
        assert_eq!(parse("10% Charging"), Some(battery(10, true)));
        for bad in ["", "low", "101", "-5", "20 full"] {
            assert_eq!(parse(bad), None, "{bad}");
        }
        #[cfg(windows)]
        {
            let path = std::env::temp_dir().join(format!("larp-battery-test-{}.txt", std::process::id()));
            std::fs::write(&path, "20").unwrap();
            let started = started().unwrap();
            let (now, later) = (read_test(&path, started), read_test(&path, u64::MAX));
            std::fs::remove_file(&path).unwrap();
            assert_eq!((now, later, read_test(&path, started)), (Some(battery(20, false)), None, None));
        }
    }

    #[test]
    fn the_note_tells_a_test_apart() {
        assert_eq!(note(20, false)[0], "CONTROLLER BATTERY LOW (20%)");
        assert_eq!(note(5, true)[0], "TEST: CONTROLLER BATTERY LOW (under 10%)");
    }
}
