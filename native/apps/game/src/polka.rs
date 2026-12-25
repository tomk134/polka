//! `Polka.exe`: the launcher. It stands beside the folder `bin` (the library, the tool that makes the game's Windows program, the shader pack).
//!
//! Its window has the look of the menu in the game (the same drawing, `darner-overlay`, which comes from VODKA's `larp-overlay`): a page to
//! start the game from, and pages with the settings, which it keeps in the same `settings.ini` the game reads.
//!
//! The first start asks for the folder of the player's own copy of the game and keeps it in `polka-game.txt`. To start, the game's Windows
//! program is made from that copy (nothing happens if it is up to date), the folders for settings, saves and caches are named, and the game
//! begins.
//!
//! `--play`: starts the game at once, without the window. `--prepare [threads]`: only the shaders are compiled, and it ends.
//! `--game <folder>`: another copy. `--no-fg`: without frame generation. `--intro`: with the intro films.
#![windows_subsystem = "windows"]

mod polka_window;

use std::ffi::{OsStr, OsString, c_void};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::{Child, Command};

pub(crate) const TITLE: &str = "game_scarlett_master.exe";
pub(crate) const NEEDED: [&str; 5] = ["darner_native.dll", "darner-native.exe", "render.pack", "render.pipelines", r"D3D12\D3D12Core.dll"];
pub(crate) const VERSION: &str = "1.0.2";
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

pub(crate) fn wide(text: &str) -> Vec<u16> {
    OsStr::new(text).encode_wide().chain(Some(0)).collect()
}

pub(crate) fn say(text: &str, wrong: bool) {
    let (text, caption) = (wide(text), wide("Polka"));
    // SAFETY: two strings that end in a nought and live until the call is over.
    unsafe { MessageBoxW(std::ptr::null_mut(), text.as_ptr(), caption.as_ptr(), if wrong { 0x10 } else { 0x40 }) };
}

/// The folder the player chooses, or none. `owner`: the window it belongs to, or null.
pub(crate) fn ask_folder(owner: *mut c_void) -> Option<PathBuf> {
    let title = wide(&format!("Polka: choose the folder of your copy of the game (the one with {TITLE})"));
    let mut name = [0u16; 260];
    let mut path = vec![0u16; 32768];
    let info = BrowseInfo {
        owner,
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
    play: bool,
    frames: bool,
    intro: bool,
    shot: Option<PathBuf>,
}

fn threads_usual() -> usize {
    std::thread::available_parallelism().map_or(4, usize::from).saturating_sub(2).max(1)
}

fn asked() -> Result<Asked, String> {
    let mut a = Asked { game: None, prepare: None, play: false, frames: true, intro: false, shot: None };
    let mut args = std::env::args_os().skip(1).peekable();
    while let Some(arg) = args.next() {
        match arg.to_string_lossy().to_ascii_lowercase().as_str() {
            "--game" | "-game" => a.game = Some(PathBuf::from(args.next().ok_or("--game wants a folder")?)),
            "--prepare" | "-prepare" => {
                let threads = args.peek().and_then(|n| n.to_string_lossy().parse::<usize>().ok());
                if threads.is_some() {
                    args.next();
                }
                a.prepare = Some(threads.filter(|&n| n > 0).unwrap_or_else(threads_usual));
            }
            "--play" | "-play" => a.play = true,
            "--no-fg" | "-nofg" => a.frames = false,
            "--intro" | "-intro" => a.intro = true,
            // (For looking at the window without a screen: its pages as pictures.)
            "--shot" => a.shot = Some(PathBuf::from(args.next().ok_or("--shot wants a folder")?)),
            other => return Err(format!("{other}: not known. Known: --play, --game <folder>, --prepare [threads], --no-fg, --intro")),
        }
    }
    Ok(a)
}

/// Where everything is.
pub(crate) struct Places {
    pub(crate) here: PathBuf,
    pub(crate) bin: PathBuf,
    pub(crate) home: PathBuf,
}

impl Places {
    fn new() -> Result<Places, String> {
        let exe = std::env::current_exe().map_err(|e| format!("Where Polka.exe is cannot be found: {e}"))?;
        let here = exe.parent().ok_or("Polka.exe has no folder")?.to_path_buf();
        Ok(Places { bin: here.join("bin"), home: here.join("home"), here })
    }

    fn kept(&self) -> PathBuf {
        self.here.join("polka-game.txt")
    }

    /// The folder of the player's copy that was kept, if the game is still in it.
    pub(crate) fn game_kept(&self) -> Option<PathBuf> {
        let text = std::fs::read_to_string(self.kept()).ok()?;
        Some(PathBuf::from(text.trim_start_matches('\u{feff}').trim())).filter(|f| has_game(f))
    }

    pub(crate) fn keep_game(&self, folder: &Path) {
        if let Err(e) = std::fs::write(self.kept(), folder.to_string_lossy().as_bytes()) {
            // (It is asked for again the next time; the game can start.)
            eprintln!("Polka: {} could not be written: {e}", self.kept().display());
        }
    }

    /// The first of the files in `bin` that is not there.
    pub(crate) fn missing(&self) -> Option<&'static str> {
        NEEDED.iter().copied().find(|f| !self.bin.join(f).is_file())
    }

    /// The player's settings: the file the game has made, or where it will make it.
    pub(crate) fn settings(&self) -> PathBuf {
        let data = self.home.join("data");
        let made = std::fs::read_dir(&data).ok().into_iter().flatten().flatten().map(|e| e.path().join("settings.ini")).find(|p| p.is_file());
        made.unwrap_or_else(|| data.join("7952987A").join("settings.ini"))
    }
}

pub(crate) fn has_game(folder: &Path) -> bool {
    folder.join(TITLE).is_file()
}

/// How the game is to begin.
pub(crate) struct Start<'a> {
    pub(crate) game: &'a Path,
    pub(crate) frames: bool,
    pub(crate) intro: bool,
    /// Only the shaders are compiled, on so many threads.
    pub(crate) prepare: Option<usize>,
}

/// Makes the game's Windows program and starts it. With it: where its log is.
pub(crate) fn start(places: &Places, how: &Start) -> Result<(Child, PathBuf), String> {
    if let Some(missing) = places.missing() {
        return Err(format!("bin\\{missing} is missing.\n\nREADME.md says how it is made."));
    }
    let (data, cache, logs) = (places.home.join("data"), places.home.join("cache"), places.home.join("logs"));
    for folder in [&data, &cache, &logs] {
        std::fs::create_dir_all(folder).map_err(|e| format!("{} could not be made: {e}", folder.display()))?;
    }
    let program = places.bin.join("darner.exe");
    // The game's Windows program, from the player's own copy.
    let made = Command::new(places.bin.join("darner-native.exe"))
        .arg("pc-program")
        .arg(how.game.join(TITLE))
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
    let log = logs.join(format!("{}-{stamp}.log", if how.prepare.is_some() { "prepare" } else { "play" }));
    let mut start = Command::new(&program);
    start.current_dir(&places.bin);
    // Only these switches: none taken over from where this was started.
    for (name, _) in std::env::vars_os() {
        let known = name.to_string_lossy().to_ascii_uppercase();
        if known.starts_with("DARNER_") || known.starts_with("POLKA_") {
            start.env_remove(&name);
        }
    }
    start.env("DARNER_HOME", &places.home).env("DARNER_DATA_DIR", &data).env("DARNER_CACHE_DIR", &cache).env("DARNER_GAME_DIR", how.game);
    start.env("DARNER_UPDATE_CHECK", "0").env("DARNER_LOG_FILE", &log);
    for (folder, name) in [("dlss", "DARNER_DLSS_PATH"), ("streamline", "DARNER_STREAMLINE_DIR")] {
        if places.here.join(folder).is_dir() {
            start.env(name, places.here.join(folder));
        }
    }
    if !how.frames {
        start.env("DARNER_FRAME_GENERATION", "off");
    }
    if !how.intro {
        start.env("DARNER_SKIP_INTRO", "on");
    }
    if let Some(threads) = how.prepare {
        start.env("DARNER_PC_RENDER_COMPILE", threads.to_string()).creation_flags(NO_WINDOW | BELOW_NORMAL);
    }
    let child = start.spawn().map_err(|e| format!("bin\\darner.exe could not be started: {e}"))?;
    Ok((child, log))
}

fn run() -> Result<Option<String>, String> {
    let asked = asked()?;
    let places = Places::new()?;
    if let Some(folder) = &asked.shot {
        return polka_window::shots(&places, folder).map(|()| None);
    }
    if !asked.play && asked.prepare.is_none() {
        if let Some(game) = asked.game.as_deref().filter(|g| has_game(g)) {
            places.keep_game(game);
        }
        return polka_window::show(places).map(|()| None);
    }
    let game = match asked.game.filter(|g| has_game(g)).or_else(|| places.game_kept()) {
        Some(game) => game,
        None => {
            let chosen = ask_folder(std::ptr::null_mut()).ok_or("No game folder was chosen.")?;
            if !has_game(&chosen) {
                return Err(format!("There is no {TITLE} in {}.", chosen.display()));
            }
            chosen
        }
    };
    places.keep_game(&game);
    let (mut child, log) = start(&places, &Start { game: &game, frames: asked.frames, intro: asked.intro, prepare: asked.prepare })?;
    if asked.prepare.is_none() {
        return Ok(None);
    }
    let status = child.wait().map_err(|e| format!("Preparing the shaders could not be waited for: {e}"))?;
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
