//! The launcher's changes of settings.ini while the title runs, given to the
//! title as the menu's own are, and the status file that tells the launcher
//! which of its settings wait for the next start.
//!
//! The file is the one place the two sides meet. Each saves only the one
//! setting it changed into the file as it finds it, and this side never
//! writes what it took from there, so a change goes round once.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Duration;

use larp_game::settings::{Setting, When};

use super::{Opt, Pick, State, file, menu, parse, read_settings, state};
use crate::modules::gameinput::mnk::BindingWatch;

/// The menu's own saves, so that a read begun before one is not taken.
static SAVES: AtomicU64 = AtomicU64::new(0);
const EVERY: Duration = Duration::from_millis(300);
/// Beside settings.ini. The launcher reads it (`launcher/src-tauri/src/live.rs`).
const STATUS: &str = "settings-status.json";

/// The menu saved a choice. Called with the state's lock held.
pub(super) fn saved() {
    SAVES.fetch_add(1, Ordering::Release);
}

/// What `file` has for `def`: `default` for a key it does not have, the last
/// valid of several, none for a key without a value the option takes.
fn chosen(file: &file::File, def: &Setting) -> Option<Pick> {
    let mut there = false;
    let mut pick = None;
    for e in file.entries().filter(|e| e.key == def.key) {
        there = true;
        pick = parse(def, e.value).or(pick);
    }
    if there { pick } else { Some(None) }
}

/// Whether the file at `path` has another choice for `def` than `to`.
pub(super) fn differs(path: &Path, def: &Setting, to: Pick) -> bool {
    let Ok(Some(text)) = read_settings(path) else { return false };
    chosen(&file::File::parse(&text), def).is_some_and(|pick| pick != to)
}

/// Why `text` cannot be the whole file, after `known`.
fn broken(known: &file::File, text: &str) -> Option<String> {
    let now = file::File::parse(text);
    if now.entries().next().is_none() && known.entries().next().is_some() && !text.contains('[') {
        return Some("it has no settings".into());
    }
    let old = known.text();
    if !text.ends_with('\n') && old.trim_end() != text.trim_end() && old.starts_with(text) {
        return Some("it ends in the middle".into());
    }
    let odd = known.stray_lines();
    now.strays()
        .zip(now.stray_lines())
        .find(|(_, line)| !odd.contains(line))
        .map(|(n, _)| format!("line {n} is not a `key = value` line"))
}

/// Takes what the launcher, or an editor, changed in the file: only the
/// options whose value is another one. True if one is being changed in the
/// menu right now, to be asked about again.
fn take(s: &mut State, text: &str) -> bool {
    if let Some(why) = broken(&s.file, text) {
        tracing::warn!(path = %s.path.display(), "settings: changed file not taken, {why}; the settings stay as they are");
        return false;
    }
    let file = file::File::parse(text);
    let editing = menu::editing(s);
    let mut again = false;
    let mut changed = false;
    for o in 0..s.opts.len() {
        let opt = &s.opts[o];
        let def = opt.def;
        if def.at_launch() {
            continue;
        }
        let Some(to) = chosen(&file, def) else {
            tracing::warn!("settings: no value of {} ({}) in the changed file, kept", def.key, file::values(def));
            continue;
        };
        if opt.wanted == to {
            continue;
        }
        if editing == Some(o) {
            again = true;
            continue;
        }
        let was = opt.text(opt.wanted);
        let when = menu::give(s, o, to);
        println!("settings       from settings.ini: {} {was} -> {}, {when}", def.key, s.opts[o].text(to));
        changed = true;
    }
    s.file = file;
    if changed {
        menu::redraw(s);
    }
    again
}

/// Whether the option's choice waits for the next start.
fn waits(opt: &Opt, live: bool) -> bool {
    opt.env.is_none() && opt.wanted != opt.running && matches!(opt.when(live), When::Start(_))
}

/// The status file: which run it is from, the settings that wait for the
/// next start and the ones a variable fixes. Only names the program itself
/// gives; keys and variables need no escapes.
fn status(s: &State, run: (u32, u64), gyro_waits: bool) -> String {
    let given = || s.opts.iter().filter(|o| !o.def.at_launch());
    let next: Vec<String> = given()
        .filter(|o| waits(o, s.live) || (gyro_waits && o.def.key == "controller_gyro" && o.env.is_none()))
        .map(|o| format!("\"{}\"", o.def.key))
        .collect();
    let fixed: BTreeMap<_, _> = given()
        .filter(|o| o.env.is_some())
        .filter_map(|o| Some((o.def.key, o.def.env?)))
        .collect();
    let fixed: Vec<String> = fixed.iter().map(|(key, var)| format!("\"{key}\":\"{var}\"")).collect();
    format!(
        "{{\"version\":1,\"pid\":{},\"started\":{},\"nextStart\":[{}],\"fixed\":{{{}}}}}\n",
        run.0,
        run.1,
        next.join(","),
        fixed.join(",")
    )
}

/// This process and when it started, as the system counts it: together never
/// another process's.
#[cfg(windows)]
fn this_run() -> Option<(u32, u64)> {
    use windows_sys::Win32::Foundation::FILETIME;
    use windows_sys::Win32::System::Threading::{GetCurrentProcess, GetProcessTimes};
    let mut times = [FILETIME { dwLowDateTime: 0, dwHighDateTime: 0 }; 4];
    let [made, exit, kernel, user] = &mut times;
    // SAFETY: this process's own handle and four writable results.
    let done = unsafe { GetProcessTimes(GetCurrentProcess(), made, exit, kernel, user) } != 0;
    let started = u64::from(made.dwHighDateTime) << 32 | u64::from(made.dwLowDateTime);
    done.then(|| (std::process::id(), started))
}

#[cfg(not(windows))]
fn this_run() -> Option<(u32, u64)> {
    None
}

fn write_status(path: &Path, text: &str) -> std::io::Result<()> {
    let new: PathBuf = path.with_extension(format!("json.{}.new", std::process::id()));
    let result = std::fs::write(&new, text).and_then(|()| std::fs::rename(&new, path));
    if result.is_err() {
        let _ = std::fs::remove_file(&new);
    }
    result
}

/// Watches the settings file for the rest of the run. Call after
/// [`super::load`].
pub fn watch() {
    let worker = std::thread::Builder::new().name("settings-watch".into()).spawn(|| {
        let Some(path) = state().as_ref().map(|s| s.path.clone()) else { return };
        let status_path = path.with_file_name(STATUS);
        let run = this_run();
        let mut told = String::new();
        let mut refused = false;
        let mut watch = BindingWatch::default();
        loop {
            let revision = SAVES.load(Ordering::Acquire);
            // A file that is missing or unreadable for now keeps the settings.
            let text = read_settings(&path).ok().flatten();
            let settled = watch.observe(revision, text).map(str::to_owned);
            let now = {
                let mut guard = state();
                let Some(s) = guard.as_mut() else { return };
                if let Some(text) = settled
                    // The menu saves with the lock held: after one, the next read counts.
                    && SAVES.load(Ordering::Acquire) == revision
                {
                    watch.pending = take(s, &text);
                }
                run.map(|run| status(s, run, crate::mouselook::gyro_waits()))
            };
            if let Some(now) = now.filter(|now| *now != told) {
                match write_status(&status_path, &now) {
                    Ok(()) => (told, refused) = (now, false),
                    Err(e) if !refused => {
                        refused = true;
                        tracing::warn!(%e, "settings: no status file for the launcher");
                    }
                    Err(_) => {}
                }
            }
            std::thread::sleep(EVERY);
        }
    });
    if let Err(error) = worker {
        tracing::warn!(%error, "settings: could not watch settings.ini");
    }
}

#[cfg(test)]
mod tests;
