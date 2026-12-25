//! Which pipelines are being compiled before play (`docs/PC_RENDER.md`, "Pipelines before play"): so that one the driver ends the process at, or never
//! comes back from, cannot hold up every start.
//!
//! A line is written when one is begun, and another when it is done. What a process left open that broke off was begun on one of its threads, and
//! one of these it was. The next process compiles them first, one at a time: if it breaks off there, too, that one is it, and from then on it is left out.
//! One that takes longer than [`LONGEST`] is known at once. What is left out is compiled when a draw wants it, as without a preparation.
//! Another card, driver or pack begins the file anew, and so does the menu's new look at the pipelines. `POLKA_PIPELINE_JOURNAL=0`: there is none.
use std::collections::{HashMap, HashSet};
use std::fs::{File, OpenOptions};
use std::io::Write;
use std::path::Path;
use std::sync::{Mutex, PoisonError};
use std::time::Duration;

use super::compiled::Name;

pub(super) const FILE: &str = "compiling.bin";
const TAG: &[u8; 8] = b"PLKJOUR1";
const EACH: usize = size_of::<Name>() + 1;
/// The driver may take so long for one. (The longest of the engine's take some 15 s, more with every thread of the processor at work.)
pub(super) const LONGEST: Duration = Duration::from_secs(240);
/// Of the time between two looks no more counts than this: the PC may have slept.
const BETWEEN: Duration = Duration::from_secs(1);

// What a line says of the pipeline it names.
const BEGUN: u8 = 0;
/// While no other was.
const ALONE: u8 = 1;
const DONE: u8 = 2;
/// It took too long.
const STUCK: u8 = 3;
/// Of all that are open: they were broken off by somebody.
const NEVER_MIND: u8 = 4;
// And from an earlier process: open since then, left out since then.
const BEFORE: u8 = 5;
const OUT: u8 = 6;

/// What a file says: those that were open when a process broke off, and those that are left out.
#[derive(Debug, Default, PartialEq, Eq)]
pub(super) struct Said {
    pub(super) open: HashSet<Name>,
    pub(super) out: HashSet<Name>,
    /// It was the last process that broke off there, not one before it.
    late: bool,
}

impl Said {
    /// (The last line may have been cut short.)
    fn of(lines: &[u8]) -> Said {
        let (mut open, mut out, mut late) = (HashMap::<Name, u8>::new(), HashSet::new(), false);
        for line in lines.as_chunks::<EACH>().0 {
            let name = Name::from_le_bytes(line[..16].try_into().expect("sixteen bytes"));
            match line[16] {
                what @ (BEGUN | ALONE | BEFORE) => drop(open.insert(name, what)),
                DONE => drop(open.remove(&name)),
                STUCK => {
                    // (The others had the bad luck to be at work beside it.)
                    open.clear();
                    out.insert(name);
                    late = true;
                }
                OUT => drop(out.insert(name)),
                NEVER_MIND => open.clear(),
                what => tracing::warn!("PC renderer: {FILE} says something nobody knows of a pipeline ({what}); it is passed over"),
            }
        }
        late |= open.values().any(|what| *what != BEFORE);
        out.extend(open.iter().filter(|(_, what)| **what == ALONE).map(|(name, _)| *name));
        Said { open: open.into_iter().filter(|(_, what)| *what != ALONE).map(|(name, _)| name).collect(), out, late }
    }
}

/// See the module.
pub(super) struct Journal {
    file: Mutex<Option<File>>,
    said: Said,
    /// Those at work, and for how long.
    now: Mutex<HashMap<Name, Duration>>,
    longest: Duration,
}

impl Journal {
    /// The file in `folder`, unless the switch says there is none. `of`: what a line is good for ([`super::compiled::card`] and the pack).
    pub(super) fn open(folder: &Path, of: Name, longest: Duration) -> Option<Journal> {
        if std::env::var("POLKA_PIPELINE_JOURNAL").is_ok_and(|v| matches!(v.trim().to_ascii_lowercase().as_str(), "0" | "off" | "false" | "no")) {
            tracing::info!("PC renderer: nobody writes down which pipelines are being compiled (POLKA_PIPELINE_JOURNAL=0)");
            return None;
        }
        let path = folder.join(FILE);
        let head = [&TAG[..], &of.to_le_bytes()].concat();
        let said = std::fs::read(&path).ok().and_then(|have| have.strip_prefix(&head[..]).map(Said::of)).unwrap_or_default();
        // (Only what still counts stays in it.)
        let lines = said.out.iter().map(|name| (name, OUT)).chain(said.open.iter().map(|name| (name, BEFORE)));
        let begins = lines.fold(head, |all, (name, what)| [all, line(*name, what).to_vec()].concat());
        let made = std::fs::write(&path, begins).and_then(|()| OpenOptions::new().append(true).open(&path));
        let file = made.inspect_err(|why| tracing::warn!("PC renderer: {}: {why}; nobody writes down which pipelines are being compiled", path.display())).ok()?;
        if !said.open.is_empty() || !said.out.is_empty() {
            let out: Vec<String> = said.out.iter().take(8).map(|name| format!("{name:032x}")).collect();
            tracing::warn!(
                "PC renderer: compiling before play broke off at one of {} pipelines: they go first, one at a time; {} are left out: {}",
                said.open.len(),
                said.out.len(),
                out.join(", ")
            );
        }
        Some(Journal { file: Mutex::new(Some(file)), said, now: Mutex::default(), longest })
    }

    /// What earlier processes left.
    pub(super) fn said(&self) -> &Said {
        &self.said
    }

    fn write(&self, name: Name, what: u8) {
        let mut file = self.file.lock().unwrap_or_else(PoisonError::into_inner);
        if let Some(Err(why)) = file.as_mut().map(|file| file.write_all(&line(name, what))) {
            tracing::warn!("PC renderer: {FILE}: {why}; from here on nobody writes down which pipelines are being compiled");
            *file = None;
        }
    }

    pub(super) fn begins(&self, name: Name, alone: bool) {
        self.write(name, if alone { ALONE } else { BEGUN });
        self.now.lock().unwrap_or_else(PoisonError::into_inner).insert(name, Duration::ZERO);
        #[cfg(test)]
        tests::breaks_at(name);
    }

    pub(super) fn done(&self, name: Name) {
        self.now.lock().unwrap_or_else(PoisonError::into_inner).remove(&name);
        self.write(name, DONE);
    }

    /// Whoever wanted all of this is gone, or waits no longer: no pipeline is to blame.
    pub(super) fn never_mind(&self) {
        self.write(0, NEVER_MIND);
    }

    /// `since` the last look. One that takes too long is written down, and then this process has to end: nobody can end a thread the driver is in.
    pub(super) fn looks(&self, since: Duration) -> Option<Name> {
        let mut now = self.now.lock().unwrap_or_else(PoisonError::into_inner);
        now.values_mut().for_each(|took| *took += since.min(BETWEEN));
        let (&name, _) = now.iter().max_by_key(|(_, took)| **took).filter(|(_, took)| **took > self.longest)?;
        self.write(name, STUCK);
        Some(name)
    }
}

/// Whether the process that wrote it last broke off at a pipeline, or because of one: then the next one gets further.
pub(super) fn broke_off(folder: &Path) -> bool {
    let have = std::fs::read(folder.join(FILE)).unwrap_or_default();
    let Some(lines) = have.strip_prefix(TAG).and_then(|have| have.get(size_of::<Name>()..)) else { return false };
    Said::of(lines).late
}

/// The game's side had to end the process though it was asked to stop: no pipeline is to blame.
pub(super) fn never_mind(folder: &Path) {
    let path = folder.join(FILE);
    if !path.exists() {
        return;
    }
    if let Err(why) = OpenOptions::new().append(true).open(&path).and_then(|mut file| file.write_all(&line(0, NEVER_MIND))) {
        tracing::warn!("PC renderer: {}: {why}; the next start takes what was being compiled for what it broke off at", path.display());
    }
}

fn line(name: Name, what: u8) -> [u8; EACH] {
    let mut line = [what; EACH];
    line[..16].copy_from_slice(&name.to_le_bytes());
    line
}

#[cfg(test)]
pub(super) mod tests {
    use super::*;
    use crate::render::compiled::tests::folder as test_folder;

    /// `<name>`: the process ends when that pipeline is begun; with `stuck ` before it, it never comes back.
    pub(crate) const BREAKS: &str = "POLKA_TEST_BREAKS_AT";

    pub(super) fn breaks_at(name: Name) {
        let Ok(of) = std::env::var(BREAKS) else { return };
        let (stuck, of) = of.strip_prefix("stuck ").map_or((false, &*of), |of| (true, of));
        if of == format!("{name:032x}") {
            while stuck {
                std::thread::sleep(Duration::from_secs(1));
            }
            crate::system::gone(77);
        }
    }

    #[test]
    fn what_a_process_broke_off_at_is_found_and_left_out() {
        let folder = test_folder("journal");
        std::fs::create_dir_all(&folder).unwrap();
        let open = |of| Journal::open(&folder, of, Duration::from_secs(3)).unwrap();
        let set = |names: &[Name]| names.iter().copied().collect::<HashSet<_>>();
        assert!(!broke_off(&folder));
        let one = open(1);
        let said = |j: &Journal| (j.said().open.clone(), j.said().out.clone());
        assert_eq!(one.said(), &Said::default());
        (1..=5).for_each(|n| one.begins(n, false));
        (one.done(2), one.done(4));
        drop(one);
        assert!(broke_off(&folder));
        // (One that ends before it began with anything is no reason to try again.)
        drop(open(1));
        assert!(!broke_off(&folder));
        // Three were at work. They are tried one at a time, and at one of them it breaks off again.
        let two = open(1);
        assert_eq!(said(&two), (set(&[1, 3, 5]), set(&[])));
        (two.begins(1, true), two.done(1), two.begins(3, true));
        drop(two);
        assert!(broke_off(&folder));
        let three = open(1);
        assert_eq!(said(&three), (set(&[5]), set(&[3])));
        (three.begins(5, true), three.done(5), three.begins(6, false), three.done(6));
        drop(three);
        assert!(!broke_off(&folder), "it came to its end");
        // One that never comes back; the time the PC slept is not its.
        let four = open(1);
        (four.begins(7, false), four.begins(8, false));
        assert_eq!(four.looks(Duration::from_secs(9999)), None);
        four.done(8);
        four.begins(9, false);
        assert_eq!((0..3).filter_map(|_| four.looks(BETWEEN)).collect::<Vec<_>>(), [7]);
        drop(four);
        assert!(broke_off(&folder));
        let five = open(1);
        assert_eq!(said(&five), (set(&[]), set(&[3, 7])));
        // The player did not want to wait.
        five.begins(10, false);
        five.never_mind();
        assert!(!broke_off(&folder));
        five.begins(11, false);
        never_mind(&folder);
        drop(five);
        assert!(!broke_off(&folder));
        assert_eq!(said(&open(1)), (set(&[]), set(&[3, 7])));
        // A line that was cut short, and another driver.
        let path = folder.join(FILE);
        let cut = [std::fs::read(&path).unwrap(), line(12, BEGUN)[..9].to_vec()].concat();
        std::fs::write(&path, cut).unwrap();
        assert_eq!(open(1).said().out, set(&[3, 7]));
        assert_eq!(open(2).said(), &Said::default());
        let _ = std::fs::remove_dir_all(&folder);
    }
}
