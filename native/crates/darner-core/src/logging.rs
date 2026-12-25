//! One tracing setup for every binary.
//!
//! Filter with `DARNER_LOG` (falls back to `RUST_LOG`), e.g.
//! `DARNER_LOG=darner_loader=trace,info`. A plain release build logs info
//! and above whatever the filter asks for; a build with the `diagnostics`
//! feature can log every level and by default logs the layer's own debug
//! lines too. Set `DARNER_LOG_FILE` to an absolute path to mirror the same
//! events to a plain-text file, replacing the previous run's log.
//!
//! # Levels
//!
//! - `error`: something failed and has consequences the layer cannot
//!   cover (the device is removed, a call with no fallback fails).
//! - `warn`: something went wrong or is not supported and the layer fell
//!   back in a way that may show (a feature refused, a file missing, a view
//!   left null). Once per kind, with a count if it repeats; never for an
//!   expected event.
//! - `info`, what a release build shows: what is running (build, console,
//!   title, device, the settings and switches in effect, the upscaler),
//!   milestones (the world is running, the title exited), and the periodic
//!   frame line with the presents' timing. A few dozen lines at the start,
//!   then a few lines each report.
//! - `debug`, what a diagnostics build shows: the periodic reports of
//!   counters, once-per-kind notes, the debugging switches' states, and
//!   events that come at most a few hundred times a run.
//! - `trace`: one line per object, call or frame beyond that; shown only
//!   when `DARNER_LOG` asks for it.
//!
//! # Form
//!
//! - A message starts with its subject and a colon (`copy queue: ...`,
//!   `pipelines: ...`): the thing it is about, in plain words, not the
//!   module, which the target already names.
//! - Then what happened, in plain words. A report says what it counts and
//!   over what (`per frame`, `since the last line`).
//! - Every number has a label and a unit (`sent 12.3 MB/frame`,
//!   `waited 0.4 ms`); identifiers are fields (`hash=...`).
//! - No history and no commentary: no "as before", run names, or why the
//!   code is as it is. That is for comments.
//! - A count that shows a wrong premise when it is not 0 says `expected 0`.
//! - A long report continues on lines indented two spaces; no line much
//!   past 200 characters.

use std::fs::File;
use std::path::Path;

use tracing_subscriber::EnvFilter;
use tracing_subscriber::filter::LevelFilter;
use tracing_subscriber::layer::SubscriberExt;
use tracing_subscriber::util::SubscriberInitExt;

use crate::log_behind::Behind;
pub use crate::log_behind::{go as write_behind, stop as write_at_once, written};

/// The most verbose level this build can log.
const CAP: LevelFilter = if cfg!(feature = "diagnostics") {
    LevelFilter::TRACE
} else {
    LevelFilter::INFO
};

/// The filter without `DARNER_LOG`: info, and in a diagnostics build the
/// debug lines of the layer's own crates (every target starting `darner`).
const DEFAULT: &str = if cfg!(feature = "diagnostics") {
    "info,darner=debug"
} else {
    "info"
};

pub fn init() {
    let filter = std::env::var("DARNER_LOG")
        .or_else(|_| std::env::var("RUST_LOG"))
        .ok()
        .and_then(|v| EnvFilter::try_new(v).ok())
        .unwrap_or_else(|| EnvFilter::new(DEFAULT));
    let path = std::env::var_os("DARNER_LOG_FILE");
    // (A process this one starts gets the same file: it writes behind what is there, and does not empty it under us.)
    let goes_on = path.is_some() && std::env::var_os(BEGUN) == path;
    if let Some(path) = path.as_ref().filter(|_| !goes_on) {
        // SAFETY: the first thing a process does, before it has threads that look at its variables.
        unsafe { std::env::set_var(BEGUN, path) };
    }
    let _ = subscriber(filter, path.as_deref().map(Path::new), goes_on).try_init();
}

/// The log file that a process above this one has begun already.
const BEGUN: &str = "DARNER_LOG_FILE_BEGUN";

/// `goes_on`: what is in it stays. Either way each line goes to the end of the file, whoever else writes there.
fn open_log(path: &Path, goes_on: bool) -> anyhow::Result<File> {
    anyhow::ensure!(path.is_absolute(), "expected an absolute log path");
    crate::ensure_outside_repo(path)?;
    if !goes_on {
        File::create(path)?;
    }
    Ok(File::options().append(true).create(true).open(path)?)
}

fn subscriber(filter: EnvFilter, path: Option<&Path>, goes_on: bool) -> impl tracing::Subscriber + Send + Sync {
    // Proton can lose stderr. Keep both outputs under the same level and target filters.
    let file_layer =
        path.filter(|path| !path.as_os_str().is_empty())
            .and_then(|path| match open_log(path, goes_on) {
                Ok(file) => Some(
                    tracing_subscriber::fmt::layer()
                        .with_ansi(false)
                        .with_writer(Behind::new(file)),
                ),
                Err(error) => {
                    eprintln!("logging: cannot open {path:?}: {error}, continuing with stderr");
                    None
                }
            });
    tracing_subscriber::registry()
        .with(CAP)
        .with(filter)
        .with(
            tracing_subscriber::fmt::layer()
                .with_target(true)
                .with_writer(Behind::new(std::io::stderr())),
        )
        .with(file_layer)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::Scratch;
    use std::fs;

    #[test]
    fn log_mirrors_filtered_events_as_plain_text_for_the_current_run() {
        let dir = Scratch::new("log");
        let path = dir.0.join("last run.log");
        fs::write(&path, "previous run").unwrap();
        let sub = subscriber(EnvFilter::new("warn"), Some(&path), false);
        tracing::subscriber::with_default(sub, || {
            tracing::info!("filtered out");
            tracing::warn!("current run");
        });
        let log = fs::read_to_string(&path).unwrap();
        assert!(log.contains("current run"));
        assert!(!log.contains("previous run"));
        assert!(!log.contains("filtered out"));
        assert!(!log.contains('\x1b'));
    }

    #[test]
    fn two_processes_share_a_log_and_no_line_is_lost() {
        let dir = Scratch::new("log-shared");
        let path = dir.0.join("run.log");
        let line = |goes_on, text: &'static str| {
            let sub = subscriber(EnvFilter::new("warn"), Some(&path), goes_on);
            (sub, text)
        };
        let ((first, a), (second, b)) = (line(false, "of the first"), line(true, "of the second"));
        tracing::subscriber::with_default(first, || {
            tracing::warn!("{a}");
            tracing::subscriber::with_default(second, || tracing::warn!("{b}"));
            tracing::warn!("{a} again");
        });
        let log = fs::read_to_string(&path).unwrap();
        assert!(!log.contains('\0'));
        assert!(["of the first\n", "of the second", "of the first again"].iter().all(|t| log.contains(t)), "{log}");
    }

    #[test]
    fn disabled_or_unavailable_log_keeps_stderr_enabled() {
        let dir = Scratch::new("log-fallback");
        let path = dir.0.join("last-run.log");
        fs::write(&path, "keep").unwrap();
        for dest in [None, Some(Path::new("")), Some(dir.0.as_path())] {
            let sub = subscriber(EnvFilter::new("info"), dest, false);
            tracing::subscriber::with_default(sub, || {
                assert!(tracing::enabled!(tracing::Level::INFO))
            });
        }
        fs::write(dir.0.join(crate::policy::ROOT_MARKER), "").unwrap();
        assert!(open_log(&path, false).is_err());
        assert_eq!(fs::read_to_string(path).unwrap(), "keep");
    }
}
