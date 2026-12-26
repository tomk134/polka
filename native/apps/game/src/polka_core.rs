//! `polka-core.exe`: what the launcher starts. It takes the command line and the variables of the launcher's engine (the launcher is VODKA's,
//! for Polka) and does the same with the native port:
//!
//! * `run <the game's program> --execute ... [-- -skipToIIS]`: makes what is missing (the shader pack from the player's own files, the game's
//!   Windows program), starts the game and waits for it.
//! * `prepare-shaders <the game's folder> ...`, `translate <the game's folder>`: makes the shader pack and the Windows program; `prepare-shaders`
//!   then compiles the pipelines without opening the game.
//! * `nvprofile`: nothing to do here.
//!
//! A variable `LARP_<NAME>` of the launcher is handed on as `DARNER_<NAME>`. What it says goes to the standard output, which the launcher shows.
use std::ffi::OsString;
use std::path::{Path, PathBuf};
use std::process::{Command, ExitCode};

const TITLE: &str = "game_scarlett_master.exe";
/// What has to stand in `bin` beside this program.
const NEEDED: [&str; 3] = ["darner_native.dll", "darner-native.exe", "make-pack.exe"];

struct Places {
    here: PathBuf,
    bin: PathBuf,
    home: PathBuf,
}

fn places() -> Result<Places, String> {
    let exe = std::env::current_exe().map_err(|e| format!("where polka-core.exe is cannot be found: {e}"))?;
    let here = exe.parent().ok_or("polka-core.exe has no folder")?.to_path_buf();
    let places = Places { bin: here.join("bin"), home: here.join("home"), here };
    match NEEDED.iter().find(|f| !places.bin.join(f).is_file()) {
        Some(missing) => Err(format!("bin\\{missing} is missing beside polka-core.exe: unpack the whole Polka archive into one folder")),
        None => Ok(places),
    }
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn CreateJobObjectW(security: *const std::ffi::c_void, name: *const u16) -> *mut std::ffi::c_void;
    fn SetInformationJobObject(job: *mut std::ffi::c_void, class: i32, information: *const std::ffi::c_void, length: u32) -> i32;
    fn AssignProcessToJobObject(job: *mut std::ffi::c_void, process: *mut std::ffi::c_void) -> i32;
    fn GetCurrentProcess() -> *mut std::ffi::c_void;
}

/// Whatever this program starts ends with it: the launcher's Cancel ends this program alone, and the game or the pack maker behind it
/// would go on working with nobody to stop them.
fn ends_together() {
    // (JOBOBJECT_EXTENDED_LIMIT_INFORMATION: 144 bytes, the flags at 16; "kill on job close".)
    let mut limits = [0u64; 18];
    limits[2] = 0x2000;
    // SAFETY: plain calls; the structure is as large as said and lives over the call. The job's handle stays open until this process ends,
    // which is what closes the job.
    let joined = unsafe {
        let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
        !job.is_null() && SetInformationJobObject(job, 9, limits.as_ptr().cast(), 144) != 0 && AssignProcessToJobObject(job, GetCurrentProcess()) != 0
    };
    if !joined {
        eprintln!("Polka: what is started here could not be tied to this program ({}): Cancel may leave it running", std::io::Error::last_os_error());
    }
}

fn threads() -> usize {
    std::thread::available_parallelism().map_or(4, usize::from).saturating_sub(2).max(1)
}

/// Runs a tool of `bin` and waits for it; what it says goes where our own words go.
fn tool(command: Command, what: &str) -> Result<(), String> {
    let (status, _) = watched(command, what)?;
    if status.success() { Ok(()) } else { Err(format!("{what}: it ended with {status}")) }
}

/// The two numbers of `<done> of <all>` in a line, behind `mark` where one is given.
fn far(line: &str, mark: &str) -> Option<(u64, u64)> {
    let rest = line[line.find(mark)? + mark.len()..].trim_start();
    let (done, rest) = rest.split_once(" of ")?;
    let all: String = rest.chars().take_while(char::is_ascii_digit).collect();
    Some((done.trim().parse().ok()?, all.parse().ok()?))
}

/// Runs a program and waits for it. What it says is handed on, and how far it is goes to the launcher in the launcher's own words
/// (`PROGRESS <done>/<all>`). With it: the last such numbers.
fn watched(mut command: Command, what: &str) -> Result<(std::process::ExitStatus, Option<(u64, u64)>), String> {
    use std::io::{BufRead, BufReader};
    let mut child = command.stderr(std::process::Stdio::piped()).spawn().map_err(|e| format!("{what}: it could not be started: {e}"))?;
    let mut last = None;
    if let Some(said) = child.stderr.take() {
        for line in BufReader::new(said).split(b'\n').map_while(Result::ok) {
            let line = String::from_utf8_lossy(&line);
            let line = line.trim_end();
            eprintln!("{line}");
            // (The pack maker: "<done> of <all>, <n> s". The game: "compiling before play: <made> of <all> compiled in ...".)
            let now = far(line, "compiling before play:").or_else(|| line.ends_with(" s").then(|| far(line, "")).flatten());
            if let Some((done, all)) = now.filter(|(_, all)| *all > 0) {
                // (The game also says how much of the work is done, which is what the time left depends on: the heavy pipelines come
                // first, so their number alone makes the launcher expect many times too long.)
                let by_work = line.find(" % of the work").and_then(|end| line[..end].rsplit(' ').next()?.parse::<u64>().ok());
                println!("PROGRESS {}/{all}", by_work.map_or(done, |percent| all * percent.min(100) / 100).min(all));
                last = now;
            }
        }
    }
    let status = child.wait().map_err(|e| format!("{what}: it could not be waited for: {e}"))?;
    Ok((status, last))
}

/// The shader pack, made from the player's own files if it is not there yet.
fn pack(places: &Places, game: &Path) -> Result<(), String> {
    let pack = places.bin.join("render.pack");
    // Which programs the pack was made of. A pack of older ones is made anew by itself, so that nobody has to delete it by hand;
    // the old one is kept beside it and comes back if the new one cannot be made. `POLKA_KEEP_PACK=1`: the pack stays as it is.
    let (made, before) = (places.bin.join("render.pack.made"), places.bin.join("render.pack.before"));
    let kept = std::env::var("POLKA_KEEP_PACK").is_ok_and(|v| matches!(v.trim(), "1" | "on"));
    let current = std::fs::read_to_string(&made).is_ok_and(|of| of.trim() == PACK);
    if pack.is_file() {
        if current || kept {
            return Ok(());
        }
        println!("Polka: the shader pack is of an older version: it is made anew.");
        if let Err(e) = std::fs::rename(&pack, &before) {
            println!("Polka: the old shader pack could not be set aside ({e}): it stays in use.");
            return Ok(());
        }
    }
    println!("Polka: making the shader pack from your game files. This happens once and takes a while.");
    let mut make = Command::new(places.bin.join("make-pack.exe"));
    make.arg(game).arg(&pack).arg("--threads").arg(threads().to_string());
    let done = tool(make, "making the shader pack").and_then(|_| if pack.is_file() { Ok(()) } else { Err("making the shader pack: it ended without a pack".to_owned()) });
    match done {
        Ok(()) => {
            if let Err(e) = std::fs::write(&made, PACK) {
                println!("Polka: {} could not be written ({e}): the pack is made again at the next start.", made.display());
            }
            if before.is_file() && let Err(e) = std::fs::remove_file(&before) {
                println!("Polka: {} could not be removed: {e}", before.display());
            }
            Ok(())
        }
        Err(why) if before.is_file() => {
            println!("Polka: {why}: the shader pack from before is used.");
            std::fs::rename(&before, &pack).map_err(|e| format!("{why}; and the pack from before could not be put back: {e}"))
        }
        Err(why) => Err(why),
    }
}

/// Changes whenever the programs in the pack do: a pack made for another value is made anew.
const PACK: &str = "1.1.8-rc6";

/// The game's Windows program, from the player's own copy (nothing happens if it is up to date).
fn program(places: &Places, game: &Path) -> Result<PathBuf, String> {
    // Direct3D's own library, which the launcher downloads from Microsoft beside itself: the game looks for it beside its program.
    let (ours, given) = (places.bin.join(r"D3D12\D3D12Core.dll"), places.here.join(r"D3D12\D3D12Core.dll"));
    if !ours.is_file() {
        if !given.is_file() {
            return Err("D3D12\\D3D12Core.dll is missing: let the launcher install it (System, Runtimes)".into());
        }
        std::fs::create_dir_all(places.bin.join("D3D12")).and_then(|()| std::fs::copy(&given, &ours)).map_err(|e| format!("{} could not be copied: {e}", given.display()))?;
    }
    let program = places.bin.join("darner.exe");
    let mut make = Command::new(places.bin.join("darner-native.exe"));
    make.arg("pc-program").arg(game.join(TITLE)).arg(&program).arg("Polka");
    tool(make, "making the game's Windows program")?;
    Ok(program)
}

/// The game's process, with the launcher's variables under the names the port knows.
fn game(places: &Places, program: &Path, folder: &Path) -> Result<Command, String> {
    let mut start = Command::new(program);
    start.current_dir(&places.bin);
    let mut given = Vec::new();
    for (name, value) in std::env::vars_os() {
        let known = name.to_string_lossy().to_ascii_uppercase();
        if known.starts_with("DARNER_") || known.starts_with("POLKA_") {
            // (The launcher says what the player chose there by these names: the size of the picture and every other choice made before the start.
            // They go on to the game, behind ours.)
            start.env_remove(&name);
            given.push((known, value));
        } else if let Some(rest) = known.strip_prefix("LARP_") {
            given.push((format!("DARNER_{rest}"), value));
        }
    }
    let (data, cache) = (places.home.join("data"), places.home.join("cache"));
    start.env("DARNER_HOME", &places.home).env("DARNER_DATA_DIR", &data).env("DARNER_CACHE_DIR", &cache).env("DARNER_GAME_DIR", folder);
    start.env("DARNER_UPDATE_CHECK", "0");
    // (Reflections as the rays give them, at full size: what Polka is played with.)
    start.env("POLKA_RAW_LIGHT", "0").env("POLKA_RAW_HALF", "0");
    // (After ours: a folder the player chose in the launcher wins.)
    for (name, value) in given {
        if !value.is_empty() {
            start.env(name, value);
        }
    }
    for at in [&data, &cache] {
        let at = start.get_envs().find(|(name, _)| *name == if at == &data { "DARNER_DATA_DIR" } else { "DARNER_CACHE_DIR" }).and_then(|(_, v)| v.map(PathBuf::from)).unwrap_or_else(|| at.clone());
        std::fs::create_dir_all(&at).map_err(|e| format!("{} could not be made: {e}", at.display()))?;
    }
    Ok(start)
}

fn code(status: std::process::ExitStatus) -> ExitCode {
    if status.success() { ExitCode::SUCCESS } else { ExitCode::from(status.code().map_or(1, |c| (c & 0xff).max(1) as u8)) }
}

/// The console whose settings the engine takes (`--console series-s`, `series-x`), as the launcher chose it.
fn console(start: &mut Command, rest: &[OsString]) {
    if let Some(which) = rest.iter().position(|a| a == "--console").and_then(|at| rest.get(at + 1)) {
        start.env("DARNER_CONSOLE", which);
    }
}

fn waited(mut start: Command, what: &str) -> Result<ExitCode, String> {
    start.status().map(code).map_err(|e| format!("{what}: it could not be started: {e}"))
}

fn run() -> Result<ExitCode, String> {
    ends_together();
    let mut args = std::env::args_os().skip(1);
    let command = args.next().map(|a| a.to_string_lossy().into_owned()).unwrap_or_default();
    let rest: Vec<OsString> = args.collect();
    match command.as_str() {
        "nvprofile" => Ok(ExitCode::SUCCESS),
        "run" => {
            let title = rest.first().map(PathBuf::from).ok_or("run: which program of the game?")?;
            let folder = title.parent().ok_or("run: the game's program has no folder")?.to_path_buf();
            if !folder.join(TITLE).is_file() {
                return Err(format!("there is no {TITLE} in {}", folder.display()));
            }
            let places = places()?;
            pack(&places, &folder)?;
            let program = program(&places, &folder)?;
            let mut start = game(&places, &program, &folder)?;
            console(&mut start, &rest);
            let after = rest.iter().position(|a| a == "--").map_or(&[][..], |at| &rest[at + 1..]);
            if after.iter().any(|a| a.eq_ignore_ascii_case("-skipToIIS")) {
                start.env("DARNER_SKIP_INTRO", "on");
            }
            waited(start, "the game")
        }
        "prepare-shaders" | "translate" => {
            let folder = rest.first().map(PathBuf::from).ok_or("which folder of the game?")?;
            if !folder.join(TITLE).is_file() {
                return Err(format!("there is no {TITLE} in {}", folder.display()));
            }
            let places = places()?;
            pack(&places, &folder)?;
            let program = program(&places, &folder)?;
            if command == "translate" {
                return Ok(ExitCode::SUCCESS);
            }
            println!("Polka: compiling the pipelines.");
            let mut start = game(&places, &program, &folder)?;
            console(&mut start, &rest);
            start.env("DARNER_PC_RENDER_COMPILE", threads().to_string());
            let (status, last) = watched(start, "compiling the pipelines")?;
            if status.success() {
                // (The launcher's closing line: so many are ready.)
                let (made, all) = last.unwrap_or((0, 0));
                println!("prepared {all}/{all} shaders ({} cached, 0 newly translated, {made} pipelines, 0 skipped)", all.saturating_sub(made));
            }
            Ok(code(status))
        }
        other => Err(format!("{other}: not known. Known: run, prepare-shaders, translate, nvprofile")),
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(code) => code,
        Err(why) => {
            eprintln!("Polka: {why}");
            ExitCode::FAILURE
        }
    }
}
