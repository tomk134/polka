//! `Polka.exe`: starts the game. It stands beside the folder `bin` (the library, the tool that makes the game's Windows program, the shader pack).
//!
//! The first start asks for the folder of the player's own copy of the game and keeps it in `polka-game.txt`. Then the game's Windows program is
//! made from that copy (nothing happens if it is up to date), the folders for settings, saves and caches are named, and the game begins.
//!
//! `--game <folder>`: another copy. `--prepare [threads]`: only the shaders are compiled, and it ends. `--no-fg`: without frame generation.
//! `--intro`: with the intro films.
#![windows_subsystem = "windows"]

use std::ffi::{OsStr, OsString, c_void};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::Command;

const TITLE: &str = "game_scarlett_master.exe";
const NEEDED: [&str; 5] = ["darner_native.dll", "darner-native.exe", "render.pack", "render.pipelines", r"D3D12\D3D12Core.dll"];
const NO_WINDOW: u32 = 0x0800_0000;
const BELOW_NORMAL: u32 = 0x0000_4000;

#[repr(C)]
struct BrowseInfo {
    owner: *mut c_void,
    root: *const c_void,
    name: *mut u16,
    title: *const u16,
    flags: u32,
    callback: *const c_void,
    param: isize,
    image: i32,
}

#[link(name = "user32")]
unsafe extern "system" {
    fn MessageBoxW(owner: *mut c_void, text: *const u16, caption: *const u16, kind: u32) -> i32;
}

#[link(name = "shell32")]
unsafe extern "system" {
    fn SHBrowseForFolderW(info: *const BrowseInfo) -> *mut c_void;
    fn SHGetPathFromIDListW(list: *const c_void, path: *mut u16) -> i32;
}

#[link(name = "ole32")]
unsafe extern "system" {
    fn CoInitializeEx(reserved: *const c_void, how: u32) -> i32;
    fn CoTaskMemFree(what: *const c_void);
}

fn wide(text: &str) -> Vec<u16> {
    OsStr::new(text).encode_wide().chain(Some(0)).collect()
}

fn say(text: &str, wrong: bool) {
    let (text, caption) = (wide(text), wide("Polka"));
    // SAFETY: two strings that end in a nought and live until the call is over.
    unsafe { MessageBoxW(std::ptr::null_mut(), text.as_ptr(), caption.as_ptr(), if wrong { 0x10 } else { 0x40 }) };
}

/// The folder the player chooses, or none.
fn ask_folder() -> Option<PathBuf> {
    let title = wide(&format!("Polka: choose the folder of your copy of the game (the one with {TITLE})"));
    let mut name = [0u16; 260];
    let mut path = [0u16; 32768];
    let info = BrowseInfo {
        owner: std::ptr::null_mut(),
        root: std::ptr::null(),
        name: name.as_mut_ptr(),
        title: title.as_ptr(),
        // (Folders of the file system only, the newer look, no button for a new folder.)
        flags: 0x1 | 0x40 | 0x200,
        callback: std::ptr::null(),
        param: 0,
        image: 0,
    };
    // SAFETY: the structure and its strings live until the calls are over; `path` has room for the longest path; the list is freed once.
    unsafe {
        CoInitializeEx(std::ptr::null(), 0x2);
        let list = SHBrowseForFolderW(&info);
        if list.is_null() {
            return None;
        }
        let found = SHGetPathFromIDListW(list, path.as_mut_ptr()) != 0;
        CoTaskMemFree(list);
        if !found {
            return None;
        }
    }
    let end = path.iter().position(|&c| c == 0).unwrap_or(path.len());
    Some(PathBuf::from(OsString::from_wide(&path[..end])))
}

struct Asked {
    game: Option<PathBuf>,
    prepare: Option<usize>,
    frames: bool,
    intro: bool,
}

fn asked() -> Result<Asked, String> {
    let mut a = Asked { game: None, prepare: None, frames: true, intro: false };
    let mut args = std::env::args_os().skip(1).peekable();
    while let Some(arg) = args.next() {
        match arg.to_string_lossy().to_ascii_lowercase().as_str() {
            "--game" | "-game" => a.game = Some(PathBuf::from(args.next().ok_or("--game wants a folder")?)),
            "--prepare" | "-prepare" => {
                let threads = args.peek().and_then(|n| n.to_string_lossy().parse::<usize>().ok());
                if threads.is_some() {
                    args.next();
                }
                let all = std::thread::available_parallelism().map_or(4, usize::from);
                a.prepare = Some(threads.filter(|&n| n > 0).unwrap_or(all.saturating_sub(2).max(1)));
            }
            "--no-fg" | "-nofg" => a.frames = false,
            "--intro" | "-intro" => a.intro = true,
            other => return Err(format!("{other}: not known. Known: --game <folder>, --prepare [threads], --no-fg, --intro")),
        }
    }
    Ok(a)
}

/// The folder of the player's copy: the one asked for, the one kept, or the one chosen now. It is kept.
fn game(here: &Path, asked: Option<PathBuf>) -> Result<PathBuf, String> {
    let kept = here.join("polka-game.txt");
    let before = std::fs::read_to_string(&kept).ok().map(|text| PathBuf::from(text.trim_start_matches('\u{feff}').trim()));
    let has = |folder: &PathBuf| folder.join(TITLE).is_file();
    let folder = match asked.or(before).filter(has) {
        Some(folder) => folder,
        None => {
            let chosen = ask_folder().ok_or("No game folder was chosen.")?;
            if !has(&chosen) {
                return Err(format!("There is no {TITLE} in {}.", chosen.display()));
            }
            chosen
        }
    };
    if let Err(e) = std::fs::write(&kept, folder.to_string_lossy().as_bytes()) {
        // (It is asked for again the next time; the game can start.)
        eprintln!("Polka: {} could not be written: {e}", kept.display());
    }
    Ok(folder)
}

fn run() -> Result<Option<String>, String> {
    let asked = asked()?;
    let exe = std::env::current_exe().map_err(|e| format!("Where Polka.exe is cannot be found: {e}"))?;
    let here = exe.parent().ok_or("Polka.exe has no folder")?.to_path_buf();
    let bin = here.join("bin");
    let game = game(&here, asked.game)?;
    if let Some(missing) = NEEDED.iter().find(|f| !bin.join(f).is_file()) {
        return Err(format!("bin\\{missing} is missing.\n\nREADME.md says how it is made."));
    }
    let home = here.join("home");
    let (data, cache, logs) = (home.join("data"), home.join("cache"), home.join("logs"));
    for folder in [&data, &cache, &logs] {
        std::fs::create_dir_all(folder).map_err(|e| format!("{} could not be made: {e}", folder.display()))?;
    }
    let program = bin.join("darner.exe");
    // The game's Windows program, from the player's own copy.
    let made = Command::new(bin.join("darner-native.exe"))
        .arg("pc-program")
        .arg(game.join(TITLE))
        .arg(&program)
        .arg("Polka")
        .creation_flags(NO_WINDOW)
        .output()
        .map_err(|e| format!("bin\\darner-native.exe could not be started: {e}"))?;
    if !made.status.success() {
        let why = String::from_utf8_lossy(&made.stderr);
        return Err(format!("The game's Windows program was not made ({}).\n\n{}", made.status, why.trim()));
    }

    let stamp = std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs());
    let log = logs.join(format!("{}-{stamp}.log", if asked.prepare.is_some() { "prepare" } else { "play" }));
    let mut start = Command::new(&program);
    start.current_dir(&bin);
    // Only these switches: none taken over from where this was started.
    for (name, _) in std::env::vars_os() {
        let known = name.to_string_lossy().to_ascii_uppercase();
        if known.starts_with("DARNER_") || known.starts_with("POLKA_") {
            start.env_remove(&name);
        }
    }
    start.env("DARNER_HOME", &home).env("DARNER_DATA_DIR", &data).env("DARNER_CACHE_DIR", &cache).env("DARNER_GAME_DIR", &game);
    start.env("DARNER_UPDATE_CHECK", "0").env("DARNER_LOG_FILE", &log);
    for (folder, name) in [("dlss", "DARNER_DLSS_PATH"), ("streamline", "DARNER_STREAMLINE_DIR")] {
        if here.join(folder).is_dir() {
            start.env(name, here.join(folder));
        }
    }
    if !asked.frames {
        start.env("DARNER_FRAME_GENERATION", "off");
    }
    if !asked.intro {
        start.env("DARNER_SKIP_INTRO", "on");
    }
    let Some(threads) = asked.prepare else {
        start.spawn().map_err(|e| format!("bin\\darner.exe could not be started: {e}"))?;
        return Ok(None);
    };
    start.env("DARNER_PC_RENDER_COMPILE", threads.to_string()).creation_flags(NO_WINDOW | BELOW_NORMAL);
    let status = start.status().map_err(|e| format!("bin\\darner.exe could not be started: {e}"))?;
    if status.success() {
        Ok(Some(format!("The shaders are prepared.\n\nIts log: {}", log.display())))
    } else {
        Err(format!("Preparing the shaders ended with {status}.\n\nIts log: {}", log.display()))
    }
}

fn main() {
    match run() {
        Ok(None) => {}
        Ok(Some(done)) => say(&done, false),
        Err(why) => {
            say(&why, true);
            std::process::exit(1);
        }
    }
}
