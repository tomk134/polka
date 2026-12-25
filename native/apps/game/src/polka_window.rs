//! The launcher's window: the menu of the game (`darner-overlay`, from VODKA's `larp-overlay`) in a window of its own. The page "Play" starts the
//! game; the others change `settings.ini`, the file the game reads at its start and keeps itself.
use std::cell::RefCell;
use std::ffi::c_void;
use std::path::{Path, PathBuf};
use std::process::Child;

use darner_game::settings::{SETTINGS, Setting as Def};
use darner_overlay::settings::{Control, Info, Row, Setting, Status, Tag, Target};
use darner_overlay::{KeyHint, Limiter, Picture, Point, SettingsView, Theme};

use super::{Places, Start, TITLE, VERSION, ask_folder, has_game, say, start, wide};

const TABS: [&str; 5] = ["Play", "Display", "Ray tracing", "World", "Picture"];
const PAGES: [&[&str]; 4] = [
    &[
        "resolution",
        "display_mode",
        "hdr",
        "frame_rate",
        "sync_interval",
        "upscaler",
        "upscaler_mode",
        "upscaler_sharpening",
        "frame_generation",
        "frame_generator",
        "reflex",
        "frame_warp",
    ],
    &["ray_tracing", "ray_reconstruction", "rr_preset", "rr_raw", "neural_rendering", "neural_rendering_scale", "distant_rt_shadows", "mirror_light"],
    &["draw_distance", "crowd_density", "traffic_density", "texture_detail", "motion_blur", "depth_of_field", "first_person", "first_person_fov", "weather"],
    &["exposure", "gamma", "vignette", "lens_flare", "heat_haze", "taa", "hud_scale", "hud_placement", "panel_scale", "panel_side"],
];
/// Behind the menu, where its corners are round.
const BEHIND: [u8; 3] = [0x0b, 0x0b, 0x0d];

// ---- The settings file --------------------------------------------------------------------------------------------------------------------

/// `settings.ini`, line by line: what is not changed here stays as the player (or the game) wrote it.
struct File {
    path: PathBuf,
    lines: Vec<String>,
}

impl File {
    fn read(path: PathBuf) -> File {
        let text = std::fs::read_to_string(&path).unwrap_or_default();
        File { path, lines: text.lines().map(str::to_owned).collect() }
    }

    /// The line of this key, and its value without the note behind it.
    fn find(&self, key: &str) -> Option<(usize, &str)> {
        self.lines.iter().enumerate().find_map(|(n, line)| {
            let (name, value) = line.split_once('=')?;
            let name = name.trim();
            (name == key && !name.starts_with([';', '#'])).then(|| (n, value.split(" ;").next().unwrap_or(value).trim()))
        })
    }

    fn get(&self, key: &str) -> Option<&str> {
        self.find(key).map(|(_, value)| value)
    }

    /// Another value for a key, or none: the game's own again.
    fn set(&mut self, key: &str, value: Option<&str>) -> Result<(), String> {
        match (self.find(key).map(|(n, _)| n), value) {
            (Some(n), Some(value)) => self.lines[n] = format!("{key} = {value}"),
            (Some(n), None) => drop(self.lines.remove(n)),
            (None, Some(value)) => self.lines.push(format!("{key} = {value}")),
            (None, None) => return Ok(()),
        }
        if let Some(folder) = self.path.parent() {
            std::fs::create_dir_all(folder).map_err(|e| format!("{} could not be made: {e}", folder.display()))?;
        }
        std::fs::write(&self.path, self.lines.join("\r\n") + "\r\n").map_err(|e| format!("{} could not be written: {e}", self.path.display()))
    }
}

// ---- What the window shows ----------------------------------------------------------------------------------------------------------------

/// What a row does when it is pressed or changed.
#[derive(Clone, Copy)]
enum Act {
    Nothing,
    Play,
    Folder,
    Intro,
    Frames,
    Prepare,
    Set(&'static Def),
}

struct App {
    places: Places,
    game: Option<PathBuf>,
    intro: bool,
    frames: bool,
    file: File,
    tab: usize,
    selected: usize,
    scroll: f32,
    status: Option<Status>,
    hover: Option<Target>,
    scale: f32,
    window: *mut c_void,
    preparing: Option<(Child, PathBuf)>,
}

fn row(label: &str, control: Control) -> Row {
    Row::Setting(Setting { label: label.into(), control, changed: false, tag: None })
}

fn heading(title: &str) -> Row {
    Row::Heading { title: title.into(), note: None, major: true }
}

fn on_off(def: &Def) -> bool {
    def.choices.len() == 2 && def.choices[0].text == "off" && def.choices[1].text == "on"
}

impl App {
    fn new(places: Places) -> App {
        let file = File::read(places.settings());
        let game = places.game_kept();
        App { places, game, intro: false, frames: true, file, tab: 0, selected: 1, scroll: 0.0, status: None, hover: None, scale: 1.0, window: std::ptr::null_mut(), preparing: None }
    }

    /// The value of a setting as the file has it, or what the game does without one.
    fn value(&self, def: &Def) -> (String, bool) {
        let usual = def.target.layer_default();
        match self.file.get(def.key) {
            Some(value) => (value.to_owned(), usual.is_none_or(|u| !u.eq_ignore_ascii_case(value))),
            None => (usual.unwrap_or("default").to_owned(), false),
        }
    }

    fn rows(&self) -> (Vec<Row>, Vec<Act>) {
        let mut rows = Vec::new();
        let mut acts = Vec::new();
        let mut add = |row: Row, act: Act| {
            rows.push(row);
            acts.push(act);
        };
        if self.tab == 0 {
            let missing = self.places.missing();
            add(heading("Game"), Act::Nothing);
            add(row("Play", Control::Button(if self.game.is_some() && missing.is_none() { "Start".into() } else { "Not ready".into() })), Act::Play);
            let folder = self.game.as_ref().map_or("Choose...".to_owned(), |g| short(g));
            add(row("Game folder", Control::Button(folder)), Act::Folder);
            add(heading("This start"), Act::Nothing);
            add(row("Frame generation", Control::Switch(self.frames)), Act::Frames);
            add(row("Intro films", Control::Switch(self.intro)), Act::Intro);
            add(heading("Shaders"), Act::Nothing);
            let running = self.preparing.is_some();
            add(row("Prepare shaders", Control::Button(if running { "Running...".into() } else { "Start".into() })), Act::Prepare);
            if missing.is_some() {
                add(heading("Missing files"), Act::Nothing);
                for name in super::NEEDED.iter().filter(|name| !self.places.bin.join(name).is_file()) {
                    let tag = Some(Tag { text: "needed".into(), warn: true });
                    add(Row::Setting(Setting { label: format!("bin\\{name}"), control: Control::Fixed("Missing".into()), changed: false, tag }), Act::Nothing);
                }
            }
        } else {
            add(heading(TABS[self.tab]), Act::Nothing);
            for key in PAGES[self.tab - 1] {
                let Some(def) = SETTINGS.iter().find(|d| d.key == *key) else { continue };
                let (value, changed) = self.value(def);
                let control = if def.choices.is_empty() {
                    Control::Fixed(shown(&value))
                } else if on_off(def) {
                    Control::Switch(value.eq_ignore_ascii_case("on"))
                } else {
                    let index = def.choices.iter().position(|c| c.text.eq_ignore_ascii_case(&value)).unwrap_or(0);
                    Control::Stepper { value: shown(&value), index, count: def.choices.len() }
                };
                add(Row::Setting(Setting { label: def.label.into(), control, changed, tag: None }), Act::Set(def));
            }
        }
        (rows, acts)
    }

    fn info(&self, act: Act) -> Info {
        let plain = |title: &str, about: String| Info { title: title.into(), about, ..Info::default() };
        match act {
            Act::Play => {
                let about = match (&self.game, self.places.missing()) {
                    (None, _) => format!("Choose the folder of your copy of the game first: the one with {TITLE}."),
                    (_, Some(missing)) => format!("bin\\{missing} is missing. The README says how it is made."),
                    _ => "Makes the game's Windows program from your copy, if it is not up to date, and starts the game.".into(),
                };
                plain("Play", about)
            }
            Act::Folder => plain("Game folder", self.game.as_ref().map_or("None chosen yet.".into(), |g| g.display().to_string())),
            Act::Intro => plain("Intro films", "Shows the films before the menu. Off: the game goes straight to it.".into()),
            Act::Frames => plain("Frame generation", "Off: this start is without generated pictures, whatever the setting says.".into()),
            Act::Prepare => plain("Prepare shaders", "Compiles the shaders without opening the game, so the first drive has no waits. It can take a while and uses most of the processor.".into()),
            Act::Set(def) => {
                let usual = def.target.layer_default().unwrap_or("the game's own");
                Info { title: def.label.into(), notice: None, about: def.about.into(), facts: vec![("Default".into(), shown(usual))], reset: self.file.get(def.key).is_some() }
            }
            Act::Nothing => Info::default(),
        }
    }

    fn view(&self) -> (SettingsView, Vec<Act>) {
        let (rows, acts) = self.rows();
        let selected = self.selected.min(rows.len().saturating_sub(1));
        let hint = |keys: &[&str], action: &str| KeyHint { keys: keys.iter().map(|k| (*k).into()).collect(), action: action.into() };
        let view = SettingsView {
            version: VERSION.into(),
            tabs: TABS.iter().map(|t| (*t).into()).collect(),
            tab: self.tab,
            limiter: Some(self.ready()),
            fps: None,
            vram: None,
            info: self.info(acts.get(selected).copied().unwrap_or(Act::Nothing)),
            rows,
            selected,
            scroll: self.scroll,
            status: self.status.clone(),
            hints: vec![hint(&["Up", "Down"], "Select"), hint(&["Left", "Right"], "Change"), hint(&["Enter"], "Start"), hint(&["Q", "E"], "Page")],
            hover: self.hover,
        };
        (view, acts)
    }

    /// The line above the rows: whether the game can start, or what is in the way.
    fn ready(&self) -> Limiter {
        let line = |headline: &str, tip: String, urgent: bool| Limiter { headline: headline.into(), figure: None, tip: Some(tip), urgent };
        if let Some((_, log)) = &self.preparing {
            return line("Preparing the shaders", format!("The game can start when this is over. Its log: {}", log.display()), false);
        }
        match (&self.game, self.places.missing()) {
            (None, _) => line("No game folder yet", format!("Choose the folder of your copy of the game: the one with {TITLE}."), true),
            (_, Some(missing)) => line("Not ready", format!("bin\\{missing} is missing. The README says how it is made."), true),
            (Some(_), None) => line("Ready to play", "Your copy of the game and the shader pack are there".into(), false),
        }
    }

    fn told(&mut self, text: String, problem: bool) {
        self.status = Some(Status { text, problem });
    }

    /// A setting one choice on or back.
    fn change(&mut self, def: &'static Def, by: isize) {
        if def.choices.is_empty() {
            return;
        }
        let (value, _) = self.value(def);
        let n = def.choices.len() as isize;
        let next = match def.choices.iter().position(|c| c.text.eq_ignore_ascii_case(&value)) {
            Some(at) => (at as isize + by).rem_euclid(n),
            None => if by > 0 { 0 } else { n - 1 },
        };
        let text = def.choices[next as usize].text;
        match self.file.set(def.key, Some(text)) {
            Ok(()) => self.told(format!("{}: {}", def.label, shown(text)), false),
            Err(why) => self.told(why, true),
        }
    }

    fn reset(&mut self, act: Act) {
        if let Act::Set(def) = act {
            match self.file.set(def.key, None) {
                Ok(()) => self.told(format!("{}: default", def.label), false),
                Err(why) => self.told(why, true),
            }
        }
    }

    /// Whether the window is to close.
    fn press(&mut self, act: Act, by: isize) -> bool {
        match act {
            Act::Nothing => {}
            Act::Intro => self.intro = !self.intro,
            Act::Frames => self.frames = !self.frames,
            Act::Set(def) => self.change(def, by),
            Act::Folder => {
                if let Some(folder) = ask_folder(self.window) {
                    if has_game(&folder) {
                        self.places.keep_game(&folder);
                        self.told(format!("Game folder: {}", folder.display()), false);
                        self.game = Some(folder);
                    } else {
                        self.told(format!("There is no {TITLE} in {}", folder.display()), true);
                    }
                }
            }
            Act::Play | Act::Prepare => {
                if self.preparing.is_some() {
                    self.told("The shaders are being prepared: wait for that to end.".into(), true);
                    return false;
                }
                let Some(game) = self.game.clone() else {
                    self.told("Choose the game folder first.".into(), true);
                    return false;
                };
                let prepare = matches!(act, Act::Prepare).then(super::threads_usual);
                match start(&self.places, &Start { game: &game, frames: self.frames, intro: self.intro, prepare }) {
                    Ok((child, log)) if prepare.is_some() => {
                        self.preparing = Some((child, log));
                        self.told("Preparing the shaders...".into(), false);
                        // SAFETY: our window.
                        unsafe { SetTimer(self.window, 1, 500, std::ptr::null()) };
                    }
                    Ok(_) => return true,
                    Err(why) => {
                        self.told(why.lines().next().unwrap_or_default().to_owned(), true);
                        say(&why, true);
                    }
                }
            }
        }
        false
    }

    /// Whether preparing the shaders is over, and says how it went.
    fn prepared(&mut self) {
        let Some((child, log)) = &mut self.preparing else { return };
        let over = match child.try_wait() {
            Ok(None) => return,
            Ok(Some(status)) if status.success() => (format!("The shaders are prepared. Log: {}", log.display()), false),
            Ok(Some(status)) => (format!("Preparing the shaders ended with {status}. Log: {}", log.display()), true),
            Err(e) => (format!("Preparing the shaders could not be watched: {e}"), true),
        };
        self.preparing = None;
        self.told(over.0, over.1);
        // SAFETY: our window and its timer.
        unsafe { KillTimer(self.window, 1) };
    }

    /// The next row that is a setting, from `from` in the direction of `by`.
    fn step(&mut self, by: isize) {
        let (view, _) = self.view();
        let mut at = view.selected as isize;
        loop {
            at += by;
            match view.rows.get(usize::try_from(at).unwrap_or(usize::MAX)) {
                Some(Row::Setting(_)) => break,
                Some(Row::Heading { .. }) => {}
                None => return,
            }
        }
        self.selected = at as usize;
        self.scroll = view.scroll_to(self.selected);
    }

    fn page(&mut self, tab: usize) {
        (self.tab, self.selected, self.scroll) = (tab % TABS.len(), 1, 0.0);
    }
}

/// A value of the file as the window shows it.
fn shown(value: &str) -> String {
    match value.to_ascii_lowercase().as_str() {
        "dlss" => "DLSS".into(),
        "fsr" => "FSR".into(),
        "xess" => "XeSS".into(),
        "dittosr" => "DittoSR".into(),
        "rcas" => "RCAS".into(),
        "taa" => "TAA".into(),
        _ => {
            let mut letters = value.chars();
            letters.next().map_or(String::new(), |first| first.to_uppercase().chain(letters).collect())
        }
    }
}

fn short(path: &Path) -> String {
    let text = path.display().to_string();
    if text.chars().count() <= 26 { text } else { format!("...{}", text.chars().rev().take(23).collect::<Vec<_>>().into_iter().rev().collect::<String>()) }
}

/// The picture over [`BEHIND`], as Windows wants it: blue, green, red, nothing; the top row first.
fn pixels(p: &Picture) -> Vec<u8> {
    let mut out = Vec::with_capacity(p.pixels.len() * 4);
    for (rgb, &a) in p.pixels.iter().zip(&p.alpha) {
        let over = |c: usize| (u32::from(rgb[c]) + u32::from(BEHIND[c]) * (255 - u32::from(a)) / 255).min(255) as u8;
        out.extend_from_slice(&[over(2), over(1), over(0), 255]);
    }
    out
}

// ---- Windows ------------------------------------------------------------------------------------------------------------------------------

#[repr(C)]
struct Class {
    size: u32,
    style: u32,
    procedure: unsafe extern "system" fn(*mut c_void, u32, usize, isize) -> isize,
    class_extra: i32,
    window_extra: i32,
    instance: *mut c_void,
    icon: *mut c_void,
    cursor: *mut c_void,
    background: *mut c_void,
    menu: *const u16,
    name: *const u16,
    small_icon: *mut c_void,
}

#[repr(C)]
struct Message {
    window: *mut c_void,
    message: u32,
    w: usize,
    l: isize,
    time: u32,
    at: [i32; 2],
    private: u32,
}

#[repr(C)]
struct Paint {
    context: *mut c_void,
    erase: i32,
    rect: [i32; 4],
    restore: i32,
    update: i32,
    reserved: [u8; 32],
}

#[repr(C)]
struct BitmapHeader {
    size: u32,
    width: i32,
    height: i32,
    planes: u16,
    bits: u16,
    compression: u32,
    image: u32,
    x: i32,
    y: i32,
    used: u32,
    important: u32,
}

#[link(name = "user32")]
unsafe extern "system" {
    fn RegisterClassExW(class: *const Class) -> u16;
    fn CreateWindowExW(ex: u32, class: *const u16, name: *const u16, style: u32, x: i32, y: i32, w: i32, h: i32, parent: *mut c_void, menu: *mut c_void, instance: *mut c_void, param: *const c_void) -> *mut c_void;
    fn DefWindowProcW(window: *mut c_void, message: u32, w: usize, l: isize) -> isize;
    fn ShowWindow(window: *mut c_void, how: i32) -> i32;
    fn GetMessageW(message: *mut Message, window: *mut c_void, first: u32, last: u32) -> i32;
    fn TranslateMessage(message: *const Message) -> i32;
    fn DispatchMessageW(message: *const Message) -> isize;
    fn PostQuitMessage(code: i32);
    fn DestroyWindow(window: *mut c_void) -> i32;
    fn InvalidateRect(window: *mut c_void, rect: *const c_void, erase: i32) -> i32;
    fn BeginPaint(window: *mut c_void, paint: *mut Paint) -> *mut c_void;
    fn EndPaint(window: *mut c_void, paint: *const Paint) -> i32;
    fn AdjustWindowRectEx(rect: *mut [i32; 4], style: u32, menu: i32, ex: u32) -> i32;
    fn GetSystemMetrics(which: i32) -> i32;
    fn LoadCursorW(instance: *mut c_void, name: *const u16) -> *mut c_void;
    fn SetProcessDPIAware() -> i32;
    fn SetTimer(window: *mut c_void, id: usize, milliseconds: u32, procedure: *const c_void) -> usize;
    fn KillTimer(window: *mut c_void, id: usize) -> i32;
}

#[link(name = "gdi32")]
unsafe extern "system" {
    #[allow(clippy::too_many_arguments)]
    fn SetDIBitsToDevice(context: *mut c_void, x: i32, y: i32, w: u32, h: u32, from_x: i32, from_y: i32, first: u32, lines: u32, bits: *const c_void, header: *const BitmapHeader, usage: u32) -> i32;
}

#[link(name = "kernel32")]
unsafe extern "system" {
    fn GetModuleHandleW(name: *const u16) -> *mut c_void;
}

thread_local! {
    static APP: RefCell<Option<App>> = const { RefCell::new(None) };
}

/// The style of a window with a title bar, a button to close and one to put it away, of a fixed size.
const STYLE: u32 = 0x00C0_0000 | 0x0008_0000 | 0x0002_0000;

fn header(p: &Picture) -> BitmapHeader {
    BitmapHeader { size: 40, width: p.width as i32, height: -(p.height as i32), planes: 1, bits: 32, compression: 0, image: 0, x: 0, y: 0, used: 0, important: 0 }
}

/// What the window does with a message; with it, whether it is to be drawn again, and whether it is to close.
fn handle(app: &mut App, message: u32, w: usize, l: isize) -> (bool, bool) {
    let at = || Point { x: f32::from(l as i16) / app.scale, y: f32::from((l >> 16) as i16) / app.scale };
    match message {
        // The pointer moves.
        0x200 => {
            let hover = app.view().0.target(at());
            let other = hover != app.hover;
            app.hover = hover;
            (other, false)
        }
        // The left button goes down.
        0x201 => {
            let (view, acts) = app.view();
            let act = |row: usize| acts.get(row).copied().unwrap_or(Act::Nothing);
            let close = match view.target(at()) {
                Some(Target::Tab(tab)) => {
                    app.page(tab);
                    false
                }
                Some(Target::Close) => true,
                Some(Target::Row(row)) => {
                    app.selected = row;
                    false
                }
                Some(Target::Previous(row)) => {
                    app.selected = row;
                    app.press(act(row), -1)
                }
                Some(Target::Next(row) | Target::Switch(row) | Target::Press(row)) => {
                    app.selected = row;
                    app.press(act(row), 1)
                }
                Some(Target::Reset) => {
                    app.reset(act(view.selected));
                    false
                }
                Some(Target::Scrollbar(to)) => {
                    app.scroll = to;
                    false
                }
                Some(Target::Slider(..)) | None => false,
            };
            (true, close)
        }
        // The wheel.
        0x20A => {
            let turned = f32::from((w >> 16) as i16) / 120.0;
            let most = app.view().0.scroll_most();
            app.scroll = (app.scroll - turned * 48.0).clamp(0.0, most.max(0.0));
            (true, false)
        }
        // A key goes down.
        0x100 => {
            let (view, acts) = app.view();
            let act = acts.get(view.selected).copied().unwrap_or(Act::Nothing);
            let close = match w {
                0x26 => {
                    app.step(-1);
                    false
                }
                0x28 => {
                    app.step(1);
                    false
                }
                0x25 => matches!(act, Act::Set(_)) && app.press(act, -1),
                0x27 => matches!(act, Act::Set(_)) && app.press(act, 1),
                0x0D => app.press(act, 1),
                0x20 => {
                    app.reset(act);
                    false
                }
                0x51 => {
                    app.page(app.tab + TABS.len() - 1);
                    false
                }
                0x45 | 0x09 => {
                    app.page(app.tab + 1);
                    false
                }
                0x1B => true,
                _ => return (false, false),
            };
            (true, close)
        }
        // The timer: is preparing over?
        0x113 => {
            let was = app.preparing.is_some();
            app.prepared();
            (was && app.preparing.is_none(), false)
        }
        _ => (false, false),
    }
}

unsafe extern "system" fn procedure(window: *mut c_void, message: u32, w: usize, l: isize) -> isize {
    match message {
        // Paint.
        0x0F => {
            let picture = APP.with_borrow(|app| app.as_ref().map(|app| app.view().0.draw(&Theme::EMBER, app.scale)));
            // SAFETY: our window; the structure is the call's to fill; the bits are as many as the header says and live until the call is over.
            unsafe {
                let mut paint: Paint = std::mem::zeroed();
                let context = BeginPaint(window, &mut paint);
                if let Some(p) = picture {
                    let bits = pixels(&p);
                    SetDIBitsToDevice(context, 0, 0, p.width, p.height, 0, 0, 0, p.height, bits.as_ptr().cast(), &header(&p), 0);
                }
                EndPaint(window, &paint);
            }
            0
        }
        // Erase: all of it is painted anyway.
        0x14 => 1,
        // Destroyed.
        0x02 => {
            // SAFETY: a plain call.
            unsafe { PostQuitMessage(0) };
            0
        }
        0x200 | 0x201 | 0x20A | 0x100 | 0x113 => {
            let (again, close) = APP.with_borrow_mut(|app| app.as_mut().map_or((false, false), |app| handle(app, message, w, l)));
            // SAFETY: our window.
            unsafe {
                if close {
                    DestroyWindow(window);
                } else if again {
                    InvalidateRect(window, std::ptr::null(), 0);
                }
            }
            0
        }
        // SAFETY: what Windows gave us, handed on.
        _ => unsafe { DefWindowProcW(window, message, w, l) },
    }
}

/// Shows the window until the player closes it or starts the game.
pub(crate) fn show(places: Places) -> Result<(), String> {
    let mut app = App::new(places);
    // SAFETY: plain calls; the class and its strings live until the window is gone; messages are the calls' to fill.
    unsafe {
        SetProcessDPIAware();
        let high = GetSystemMetrics(1) as f32;
        app.scale = ((high * 0.62 / 630.0) * 20.0).round().clamp(16.0, 40.0) / 20.0;
        let first = app.view().0.draw(&Theme::EMBER, app.scale);
        let instance = GetModuleHandleW(std::ptr::null());
        let (class, name) = (wide("PolkaLauncher"), wide("Polka"));
        let registered = RegisterClassExW(&Class {
            size: size_of::<Class>() as u32,
            style: 0,
            procedure,
            class_extra: 0,
            window_extra: 0,
            instance,
            icon: std::ptr::null_mut(),
            // (The arrow.)
            cursor: LoadCursorW(std::ptr::null_mut(), 32512 as *const u16),
            background: std::ptr::null_mut(),
            menu: std::ptr::null(),
            name: class.as_ptr(),
            small_icon: std::ptr::null_mut(),
        });
        if registered == 0 {
            return Err(format!("The window's class was not taken: {}", std::io::Error::last_os_error()));
        }
        let mut rect = [0, 0, first.width as i32, first.height as i32];
        AdjustWindowRectEx(&mut rect, STYLE, 0, 0);
        let (width, height) = (rect[2] - rect[0], rect[3] - rect[1]);
        let (x, y) = ((GetSystemMetrics(0) - width) / 2, (GetSystemMetrics(1) - height) / 2);
        let window = CreateWindowExW(0, class.as_ptr(), name.as_ptr(), STYLE, x.max(0), y.max(0), width, height, std::ptr::null_mut(), std::ptr::null_mut(), instance, std::ptr::null());
        if window.is_null() {
            return Err(format!("The window was not made: {}", std::io::Error::last_os_error()));
        }
        app.window = window;
        APP.set(Some(app));
        ShowWindow(window, 5);
        let mut message: Message = std::mem::zeroed();
        while GetMessageW(&mut message, std::ptr::null_mut(), 0, 0) > 0 {
            TranslateMessage(&message);
            DispatchMessageW(&message);
        }
    }
    APP.set(None);
    Ok(())
}

/// Every page as a picture file (`page-<n>.bmp`) in `folder`: to look at the window without a screen.
pub(crate) fn shots(places: &Places, folder: &Path) -> Result<(), String> {
    std::fs::create_dir_all(folder).map_err(|e| format!("{} could not be made: {e}", folder.display()))?;
    let mut app = App::new(Places { here: places.here.clone(), bin: places.bin.clone(), home: places.home.clone() });
    for tab in 0..TABS.len() {
        app.page(tab);
        let p = app.view().0.draw(&Theme::EMBER, 1.0);
        let bits = pixels(&p);
        let mut file = Vec::with_capacity(54 + bits.len());
        file.extend_from_slice(b"BM");
        file.extend_from_slice(&(54 + bits.len() as u32).to_le_bytes());
        file.extend_from_slice(&[0; 4]);
        file.extend_from_slice(&54u32.to_le_bytes());
        let h = header(&p);
        for word in [h.size, h.width as u32, h.height as u32, u32::from(h.planes) | u32::from(h.bits) << 16, 0, bits.len() as u32, 0, 0, 0, 0] {
            file.extend_from_slice(&word.to_le_bytes());
        }
        file.extend_from_slice(&bits);
        let path = folder.join(format!("page-{tab}.bmp"));
        std::fs::write(&path, file).map_err(|e| format!("{} could not be written: {e}", path.display()))?;
    }
    Ok(())
}
