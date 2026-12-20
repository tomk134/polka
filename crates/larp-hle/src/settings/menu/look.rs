//! The settings menu's new look: the whole picture in a plum gradient, the
//! tabs along the top, the rows of the tab on the left and what the row
//! picked does on the right, as GTA VI's own settings are laid out.
//!
//! From LarpCity v1.3.1 (`settings/look.rs`, after Darner's F1 menu),
//! GPL-3.0-or-later, onto VODKA's options and controls. The rows, their
//! values and what changing them does are the menu's (`super::menu`); this
//! file says which tab and section a row is in and how it all looks.
//!
//! Painted on the processor (`super::draw`) by a thread of its own, only when
//! something changes, in the typefaces the title itself has loaded
//! (`larp_game::typeface`), and blended over the game by each pixel's alpha
//! (`larp_gpu::overlay`). Its measures and colours are taken from pictures of
//! the title's settings screen; the palms are drawn here. The layout is that of a 1920 x
//! 1080 reference, scaled and kept in a 16:9 area in the middle. The option
//! "Menu style" switches to the classic panel, which is also shown where
//! the picture cannot be painted.

use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};
use std::time::{Duration, Instant};

use larp_game::settings::{ControllerOption, Page, Target, When};
use larp_game::typeface::{self, Faces};

use super::{BACK, Battery, CONFIRM, ControlRow, DOWN, LEFT, NEXT_PAGE, PREV_PAGE, RESET, RESET_ALL, RIGHT, UP, battery};
use super::draw::{self, Canvas, Ink, Rgb};
use crate::modules::gameinput::mnk;
use crate::settings::{self, Opt, State};

/// Whose buttons the menu shows.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Device {
    Keys,
    Xbox,
    PlayStation,
}

/// The last input came from a pad.
static PAD: AtomicBool = AtomicBool::new(false);

/// Whether the menu's last press came from a pad; a change is shown with the
/// next picture.
pub(crate) fn from_pad(pad: bool) {
    PAD.store(pad, Ordering::Relaxed);
}

fn device() -> Device {
    match PAD.load(Ordering::Relaxed) {
        false => Device::Keys,
        true if crate::modules::gameinput::playstation::connected_now() => Device::PlayStation,
        true => Device::Xbox,
    }
}

/// Where the cursor is in the new look.
#[derive(Default)]
pub(super) struct Place {
    tab: usize,
    /// Per tab: the row picked (an index into the tab's rows).
    row: Vec<usize>,
    /// Per tab, the list's vertical offset in the 1920 x 1080 reference layout.
    scroll: Vec<f32>,
    /// Since when the button that restores the whole tab is held, and how full
    /// its ring was last shown, of [`RING`].
    hold: Option<(Instant, u32)>,
    /// What the mouse does.
    pub(super) mouse: super::mouse::Mouse,
    /// Choosing a value of the row from its list (Enter opened it): the
    /// value the cursor is on.
    choosing: Option<usize>,
}

impl Place {
    /// The menu closed: nothing is left half done.
    pub(super) fn leave(&mut self) {
        self.hold = None;
        self.choosing = None;
        self.mouse = Default::default();
    }

    /// Leaves a list of values without a choice; whether one was open.
    pub(super) fn leave_values(&mut self) -> bool {
        self.choosing.take().is_some()
    }
}

/// A row of a tab: an option (an index into the state's) or one of the
/// keyboard and mouse controls.
#[derive(Clone, Copy, Debug)]
enum Item {
    Opt(usize),
    Control(ControlRow),
}

struct Section {
    title: &'static str,
    items: Vec<Item>,
}

struct Tab {
    name: &'static str,
    sections: Vec<Section>,
}

/// The tested options' places: tab, then its sections and their keys. A
/// key that is not an option is passed over.
const LAYOUT: &[(&str, &[(&str, &[&str])])] = &[
    (
        "Display",
        &[
            ("Output", &["display_mode", "frame_rate", "sync_interval", "gamma"]),
            ("HDR", &["hdr", "hdr_peak_brightness", "hdr_black_level", "hdr_brightness", "hdr_paper_white"]),
            ("Menu", &["menu_style", "menu_transparency", "menu_text"]),
            ("Performance overlay", &["panel_scale", "perf_alerts"]),
            ("Camera", &["first_person", "first_person_fov"]),
            ("Screen effects", &["depth_of_field", "motion_blur", "motion_blur_limit", "motion_blur_scale", "vignette", "aim_vignette", "dark_edges", "heat_haze"]),
            ("World", &["draw_scale", "texture_detail", "crowd_density", "traffic_density", "rain_fix"]),
        ],
    ),
    (
        "Upscaling",
        &[
            ("Upscaler", &["upscaler", "upscaler_mode", "upscaler_sharpening", "upscaler_sharpener", "scaling_mode", "taa"]),
            ("Neural", &["ray_reconstruction"]),
        ],
    ),
    (
        "DLSS 5",
        &[
            ("DLSS 5", &["neural_rendering", "neural_rendering_scale", "neural_rendering_strength", "neural_rendering_show"]),
            ("Look", &["neural_rendering_lighting", "neural_rendering_detail", "neural_rendering_shadows", "neural_rendering_highlights", "neural_rendering_color"]),
            ("People", &["neural_rendering_skin", "neural_rendering_skin_detail", "neural_rendering_clothes", "neural_rendering_hair", "neural_rendering_eyes", "neural_rendering_people_in_cars"]),
            ("Cars and world", &["neural_rendering_car_paint", "neural_rendering_cars", "neural_rendering_plants", "neural_rendering_ground", "neural_rendering_buildings", "neural_rendering_lights", "neural_rendering_sky"]),
            ("Materials", &["neural_rendering_metal", "neural_rendering_shiny", "neural_rendering_rough"]),
            ("Where", &["neural_rendering_in_shadow", "neural_rendering_in_light", "neural_rendering_near", "neural_rendering_far", "neural_rendering_motion"]),
        ],
    ),
    (
        "Frames",
        &[
            ("Frame generation", &["frame_generation", "frame_generator"]),
            ("Latency", &["reflex", "frame_warp", "frame_warp_reach"]),
        ],
    ),
    (
        "Controller",
        &[
            ("Xbox & PS5", &["left_stick_sensitivity", "left_stick_curve", "right_stick_sensitivity", "right_stick_curve"]),
            ("PS5: Controller", &["controller_connection", "controller_bluetooth_haptics", "controller_trigger_strength", "controller_stronger_side", "controller_low_battery_warning"]),
            ("PS5: Sound and light", &["controller_speaker", "controller_speaker_volume", "controller_mute_button", "controller_cop_scanner", "controller_light_bar", "controller_light_bar_color"]),
            ("PS5: Driving", &["controller_speed_limiter", "controller_limiter_speed", "controller_limiter_signs", "controller_limiter_brakes"]),
            ("PS5: Touchpad", &["controller_touchpad", "controller_touchpad_sensitivity", "controller_touchpad_invert"]),
            ("PS5: Gyro", &["controller_gyro", "controller_gyro_sensitivity", "controller_gyro_invert"]),
            ("PS5: DualSense Edge", &["controller_edge_left_paddle", "controller_edge_right_paddle", "controller_edge_left_fn", "controller_edge_right_fn"]),
        ],
    ),
];

const CONTROLS_TAB: &str = "Keyboard & Mouse";

/// The untested options' tabs, by their keys.
const UNTESTED_TABS: [&str; 4] = ["Quality", "Shadows", "Textures", "Water"];

fn untested_tab(key: &str) -> usize {
    if key.contains("shadow") || key.starts_with("rt_") {
        1
    } else if key.starts_with("water") || key.starts_with("volumetrics") {
        3
    } else if key.starts_with("tex_")
        || key.contains("lod")
        || key.contains("texture")
        || key.contains("mip")
        || key.contains("cull")
        || key.contains("decoration")
        || key == "object_detail_distance"
    {
        2
    } else {
        0
    }
}

/// The tabs with the options there are, every option in one of them.
fn tabs(s: &State) -> Vec<Tab> {
    let listed = |o: &Opt| !o.def.at_launch() && !o.def.ini_only();
    let mut placed = vec![false; s.opts.len()];
    let mut tabs: Vec<Tab> = LAYOUT
        .iter()
        .map(|(name, sections)| Tab {
            name,
            sections: sections
                .iter()
                .map(|(title, keys)| Section {
                    title,
                    items: keys
                        .iter()
                        .filter_map(|&key| {
                            let o = s.opts.iter().position(|o| o.def.key == key && listed(o))?;
                            placed[o] = true;
                            Some(Item::Opt(o))
                        })
                        .collect(),
                })
                .collect(),
        })
        .collect();
    // Options this layout does not name: under "Other" in the first tab.
    let other = (0..s.opts.len())
        .filter(|&o| !placed[o] && listed(&s.opts[o]) && s.opts[o].def.page != Page::Untested)
        .map(Item::Opt)
        .collect();
    tabs[0].sections.push(Section { title: "Other", items: other });
    let (keys, general): (Vec<_>, Vec<_>) =
        super::control_rows(s)
            .into_iter()
            // The sticks are with the controller's own options.
            .filter(|r| !matches!(r, ControlRow::PadSetting(_)))
            .partition(|r| matches!(r, ControlRow::Bind(_)));
    tabs.push(Tab {
        name: CONTROLS_TAB,
        sections: vec![
            Section { title: "General", items: general.into_iter().map(Item::Control).collect() },
            Section { title: "Keys", items: keys.into_iter().map(Item::Control).collect() },
        ],
    });
    let mut untested: Vec<Vec<Item>> = vec![Vec::new(); UNTESTED_TABS.len()];
    for (o, opt) in s.opts.iter().enumerate() {
        if opt.def.page == Page::Untested && listed(opt) {
            untested[untested_tab(opt.def.key)].push(Item::Opt(o));
        }
    }
    for (name, items) in UNTESTED_TABS.iter().zip(untested) {
        tabs.push(Tab { name, sections: vec![Section { title: UNTESTED, items }] });
    }
    for t in &mut tabs {
        t.sections.retain(|s| !s.items.is_empty());
    }
    tabs.retain(|t| !t.sections.is_empty());
    tabs
}

const UNTESTED: &str = "Untested";

fn rows(tab: &Tab) -> Vec<Item> {
    tab.sections.iter().flat_map(|s| s.items.iter().copied()).collect()
}

/// Whether an option of two values, off and on, stands at on, if its
/// default is known to be either.
fn switch(opt: &Opt) -> Option<bool> {
    let texts = opt.def.choices.iter().map(|c| c.text);
    if !texts.eq(["off", "on"]) {
        return None;
    }
    match (opt.wanted, opt.def.target.layer_default()) {
        (Some(i), _) => Some(i == 1),
        (None, Some("on")) => Some(true),
        (None, Some("off")) => Some(false),
        (None, _) => opt.title.map(|v| v != 0.0),
    }
}

/// How many values a row has and the index of the one it has, in the order
/// the help lists them; none for a row whose value is not chosen here.
fn values_of(s: &State, item: Item) -> Option<(usize, usize)> {
    match item {
        Item::Opt(o) if s.opts[o].env.is_none() => Some((s.opts[o].def.choices.len() + 1, super::index(s.opts[o].wanted))),
        Item::Opt(_) => None,
        Item::Control(row) => match super::control_choice_count(row) {
            0 => None,
            n => Some((n, super::control_current_idx(row))),
        },
    }
}

/// The row given its value `to`, an index as [`values_of`] counts.
fn set_to(s: &mut State, item: Item, to: usize) {
    match item {
        Item::Opt(o) if !super::hidden(s.opts[o].def, to) => super::change(s, o, super::pick(to)),
        Item::Opt(_) => {}
        Item::Control(row) => super::apply_control_choice(s, row, to),
    }
}

/// A part of the picture the mouse can click; rows are counted from the tab's
/// first.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Hit {
    Tab(usize),
    /// The keys that turn the tabs.
    Before,
    After,
    Row(usize),
    Switch(usize),
    Slider(usize),
    /// The arrows of a row's value.
    Less(usize),
    More(usize),
    /// One of the list a row's value is chosen from.
    Value(usize),
    RestoreAll,
    Restore,
    Back,
}

/// What of the picture shown is at `at` (0 to 1 each way), and how far right
/// that is in the reference's measure. None while there is no picture.
pub(super) fn hit([x, y]: [f32; 2]) -> Option<(Option<Hit>, f32)> {
    let held = job();
    let (_, painted) = held.as_ref()?.painted.as_ref()?;
    let hits = &held.as_ref()?.hits;
    let (w, h) = (painted.width as f32, painted.height as f32);
    let (x, y) = (x * w, y * h);
    let k = (w / 1920.0).min(h / 1080.0);
    let over = hits.iter().rev().find(|([x0, y0, x1, y1], _)| (*x0..*x1).contains(&x) && (*y0..*y1).contains(&y));
    Some((over.map(|(_, hit)| *hit), (x - (w - 1920.0 * k) / 2.0) / k))
}

/// The item of the row so far down the tab shown.
fn item_at(s: &State, row: usize) -> Option<Item> {
    rows(tabs(s).get(s.menu.look.tab)?).get(row).copied()
}

/// Shows the tab.
pub(super) fn go_to(s: &mut State, tab: usize) {
    if tab < tabs(s).len() {
        s.menu.look.tab = tab;
        s.menu.look.hold = None;
        s.menu.note = None;
    }
}

/// Moves the cursor to the row; false if it was there.
pub(super) fn pick_row(s: &mut State, row: usize) -> bool {
    let tab = s.menu.look.tab;
    if item_at(s, row).is_none() || s.menu.look.row.get(tab).is_none_or(|&at| at == row) {
        return false;
    }
    s.menu.look.row[tab] = row;
    s.menu.note = None;
    true
}

/// The wheel: up or down a row, or a value while one is chosen, and no
/// further than the ends.
pub(super) fn turn(s: &mut State, act: u32) {
    let (tab, up) = (s.menu.look.tab, act & UP != 0);
    let (at, n) = match s.menu.look.choosing {
        Some(at) => (at, item_at(s, s.menu.look.row[tab]).and_then(|item| values_of(s, item)).map_or(0, |(n, _)| n)),
        None => (s.menu.look.row.get(tab).copied().unwrap_or(0), tabs(s).get(tab).map_or(0, |t| rows(t).len())),
    };
    if if up { at > 0 } else { at + 1 < n } {
        act_on(s, act);
    }
}

/// A click on a value of the list: takes it.
pub(super) fn take_value(s: &mut State, value: usize) {
    let tab = s.menu.look.tab;
    if s.menu.look.choosing.take().is_some()
        && let Some(item) = s.menu.look.row.get(tab).and_then(|&row| item_at(s, row))
    {
        set_to(s, item, value);
    }
}

/// The option whose value is being chosen from its list or dragged.
pub(super) fn editing(s: &State) -> Option<usize> {
    let row = match s.menu.look.mouse.dragged() {
        Some(row) => row,
        None => {
            s.menu.look.choosing?;
            *s.menu.look.row.get(s.menu.look.tab)?
        }
    };
    match item_at(s, row)? {
        Item::Opt(o) => Some(o),
        Item::Control(_) => None,
    }
}

/// Where the slider of `item` is and its number of stops.
fn stops(s: &State, item: Item) -> Option<(usize, usize)> {
    match item {
        Item::Opt(o) => Some((slider(&s.opts[o])?, s.opts[o].def.choices.len())),
        Item::Control(row) => {
            let n = super::control_choice_count(row);
            (n >= 5 && mnk::enabled()).then(|| (super::control_current_idx(row), n))
        }
    }
}

/// Whether the row has a slider.
pub(super) fn slides(s: &State, row: usize) -> bool {
    item_at(s, row).is_some_and(|item| stops(s, item).is_some())
}

/// The mouse holds the row's slider at `x`: sets it to the nearest stop, one
/// that does not take effect at once only as it lets go. True if it changed.
pub(super) fn slide(s: &mut State, row: usize, x: f32, done: bool) -> bool {
    let Some(item) = item_at(s, row) else { return false };
    let Some((at, n)) = stops(s, item) else { return false };
    let to = ((x - TRACK[0]) / (TRACK[1] - TRACK[0])).clamp(0.0, 1.0) * (n - 1) as f32;
    let to = to.round() as usize;
    if to == at {
        return false;
    }
    match item {
        Item::Opt(o) if done || matches!(s.opts[o].when(s.live), When::Now) => super::change(s, o, Some(to)),
        Item::Opt(_) => return false,
        Item::Control(row) => super::apply_control_choice(s, row, to),
    }
    true
}

/// How long the button that restores the whole tab is held, and the steps its
/// ring fills in.
const HOLD: Duration = Duration::from_millis(900);
const RING: u32 = 24;

/// The new look's share of a poll without a press: fills the ring while the
/// button is `held`, and restores the tab once it is full. True if the menu
/// changed.
pub(super) fn holding(s: &mut State, held: u32, now: Instant) -> bool {
    let Some((since, shown)) = s.menu.look.hold else { return false };
    if held & RESET_ALL == 0 {
        s.menu.look.hold = None;
        return true;
    }
    let full = (now.saturating_duration_since(since).as_secs_f32() / HOLD.as_secs_f32() * RING as f32) as u32;
    if full >= RING {
        s.menu.look.hold = None;
        restore_tab(s);
        return true;
    }
    s.menu.look.hold = Some((since, full));
    full != shown
}

/// Every option of the tab shown back to its default.
fn restore_tab(s: &mut State) {
    let tabs = tabs(s);
    let Some(tab) = tabs.get(s.menu.look.tab) else { return };
    if tab.name == CONTROLS_TAB {
        super::reset_controls(s);
        return;
    }
    for item in rows(tab) {
        if let Item::Opt(o) = item
            && s.opts[o].env.is_none()
        {
            super::change(s, o, None);
        }
    }
}

/// The new look's share of a press: `act`, the actions pressed or repeating.
pub(super) fn act_on(s: &mut State, act: u32) {
    let tabs = tabs(s);
    let n = tabs.len();
    s.menu.look.row.resize(n, 0);
    s.menu.look.tab = s.menu.look.tab.min(n - 1);
    let tab = s.menu.look.tab;
    let list = rows(&tabs[tab]);
    let at = s.menu.look.row[tab].min(list.len().saturating_sub(1));
    let Some(&item) = list.get(at) else { return };
    s.menu.note = None;
    s.menu.look.hold = None;
    // Choosing from the row's list: up and down move, Enter takes, back leaves.
    if let Some(k) = s.menu.look.choosing {
        let Some((n, _)) = values_of(s, item) else {
            s.menu.look.choosing = None;
            return;
        };
        let step = |by: usize| match item {
            Item::Opt(o) => super::step_choice(s.opts[o].def, k, by, n),
            Item::Control(_) => (k + by) % n,
        };
        if act & (UP | LEFT) != 0 {
            s.menu.look.choosing = Some(step(n - 1));
        } else if act & (DOWN | RIGHT) != 0 {
            s.menu.look.choosing = Some(step(1));
        } else if act & CONFIRM != 0 {
            s.menu.look.choosing = None;
            set_to(s, item, k);
        } else if act & BACK != 0 {
            s.menu.look.choosing = None;
        }
        return;
    }
    if act & UP != 0 {
        s.menu.look.row[tab] = (at + list.len() - 1) % list.len();
    } else if act & DOWN != 0 {
        s.menu.look.row[tab] = (at + 1) % list.len();
    } else if act & PREV_PAGE != 0 {
        s.menu.look.tab = (tab + n - 1) % n;
    } else if act & NEXT_PAGE != 0 {
        s.menu.look.tab = (tab + 1) % n;
    } else if act & RESET_ALL != 0 {
        s.menu.look.hold = Some((Instant::now(), 0));
    } else if act & (LEFT | RIGHT | CONFIRM | RESET) != 0 {
        press(s, item, act);
    } else if act & BACK != 0 {
        super::close(s);
    }
}

/// Left, right, Enter or the reset on the row `item`.
fn press(s: &mut State, item: Item, act: u32) {
    let back = act & LEFT != 0;
    match item {
        Item::Opt(o) => {
            if let Some(var) = s.opts[o].def.env.filter(|_| s.opts[o].env.is_some()) {
                s.menu.note = Some(format!("Fixed by {var} in the environment: not changed here."));
            } else if act & RESET != 0 {
                super::change(s, o, None);
            } else if let Some(on) = switch(&s.opts[o]) {
                // Either way to the other: the default is the reset's.
                super::change(s, o, Some(usize::from(!on)));
            } else if let Some(at) = slider(&s.opts[o]).filter(|_| act & CONFIRM == 0) {
                // Along the track, to its ends: the default is the reset's.
                let to = if back { at.saturating_sub(1) } else { (at + 1).min(s.opts[o].def.choices.len() - 1) };
                if to != at {
                    super::change(s, o, Some(to));
                }
            } else if act & CONFIRM != 0 {
                let now = super::index(s.opts[o].wanted);
                let def = s.opts[o].def;
                s.menu.look.choosing = Some(if super::hidden(def, now) { 0 } else { now });
            } else if s.opts[o].def.target == Target::MenuStyle {
                // The other look would take the menu away while one only looks
                // through the values: from the list, with Enter.
                let n = s.opts[o].def.choices.len() + 1;
                let now = super::index(s.opts[o].wanted);
                s.menu.look.choosing = Some(super::step_choice(s.opts[o].def, now, if back { n - 1 } else { 1 }, n));
            } else {
                let n = s.opts[o].def.choices.len() + 1;
                let to = super::step_choice(s.opts[o].def, super::index(s.opts[o].wanted), if back { n - 1 } else { 1 }, n);
                super::change(s, o, super::pick(to));
            }
        }
        Item::Control(row) => {
            if !mnk::enabled() {
                s.menu.note = Some(super::INACTIVE.to_owned());
                return;
            }
            match (row, values_of(s, item)) {
                (ControlRow::Bind(_), _) if act & CONFIRM != 0 => super::start_rebind(s, row),
                (ControlRow::ResetDefaults, _) if act & CONFIRM != 0 => super::reset_controls(s),
                (_, Some((2, now))) if act & RESET == 0 => super::apply_control_choice(s, row, 1 - now.min(1)),
                (_, Some((_, now))) if act & CONFIRM != 0 => s.menu.look.choosing = Some(now),
                (_, Some((n, now))) if act & RESET == 0 => {
                    let to = match n {
                        5.. if back => now.saturating_sub(1),
                        5.. => (now + 1).min(n - 1),
                        _ => (now + if back { n - 1 } else { 1 }) % n,
                    };
                    super::apply_control_choice(s, row, to);
                }
                _ => {}
            }
        }
    }
}

/// A row's control at the right of the list.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Control {
    /// Off or on, as a switch.
    Switch(bool),
    /// A number on a track, so much of it filled.
    Slider(f32),
    /// One of a list: the value, its place ("2 / 5") and both arrows.
    Choice,
}

/// A line of the list as it is laid out.
#[derive(Clone)]
enum Line {
    Heading(String),
    /// `place`: the value's number in its list, from 1, and the list's length.
    Row { label: String, value: String, place: Option<(usize, usize)>, control: Control, dim: bool, pending: bool },
}

/// The places of a slider's handle at its ends.
const TRACK: [f32; 2] = [671.0, 851.5];
const LIST_TOP: f32 = 171.0;
/// Rows are shown whole to here, and fade out over [`FADE`] below.
const LIST_BOTTOM: f32 = 796.0;
const FADE: f32 = 50.0;

#[derive(Clone)]
struct ListLayout {
    bounds: Vec<(f32, f32)>,
    scroll: f32,
}

impl ListLayout {
    fn new(lines: &[Line], picked: usize, previous: f32) -> Self {
        let mut y = LIST_TOP;
        let mut bounds = Vec::with_capacity(lines.len());
        for (i, line) in lines.iter().enumerate() {
            if i > 0 && matches!(line, Line::Heading(_)) {
                y += 30.0;
            }
            bounds.push((y, y + 68.0));
            y += 68.0;
        }
        let mut scroll = previous.clamp(0.0, (y - LIST_BOTTOM).max(0.0));
        if let Some(&(start, end)) = bounds.get(picked) {
            // Keep a section heading with its first row when scrolling back up.
            let start = if picked > 0 && matches!(lines[picked - 1], Line::Heading(_)) {
                bounds[picked - 1].0
            } else {
                start
            };
            scroll = scroll.clamp(end - LIST_BOTTOM, start - LIST_TOP);
        }
        Self { bounds, scroll }
    }
}

/// What the picture shows, read from the state under its lock, so that the
/// painting needs nothing of it.
#[derive(Clone)]
struct View {
    title: &'static str,
    tabs: Vec<String>,
    tab: usize,
    lines: Vec<Line>,
    layout: ListLayout,
    picked: usize,
    help_title: String,
    help_text: String,
    options: Vec<(String, bool)>,
    /// The option the cursor is on while a value is chosen from the list.
    choosing: Option<usize>,
    notes: Vec<String>,
    foot_note: Option<String>,
    /// What limits the frame rate now, as the advisor has it.
    limiter: String,
    battery: Option<Battery>,
    device: Device,
    /// How full the ring of the button held to restore the tab is, 0 to 1.
    hold: f32,
    /// How much of the game shows through the background, in percent.
    see: u8,
    /// The text's own scale (letters and button prompts, not the layout).
    text: f32,
    words: Words,
}

/// The look's own words.
#[derive(Clone)]
struct Words {
    buttons: [(&'static str, char); 3],
}

const WORDS: Words = Words {
    buttons: [("RESTORE ALL", 'Y'), ("RESTORE DEFAULT", 'X'), ("BACK", 'B')],
};

/// The number of one of the menu's own options, or its default.
fn own(s: &State, target: Target, default: f64) -> f64 {
    s.opts.iter().find(|o| o.def.target == target).and_then(Opt::written).unwrap_or(default)
}

/// Whether the new look is chosen.
pub(super) fn chosen(s: &State) -> bool {
    s.opts.iter().any(|o| o.def.target == Target::MenuStyle && o.written() != Some(0.0))
}

/// A value as it is shown here: "on" as "On", the title's own as the game's.
fn capital(text: &str) -> String {
    if let Some(rest) = text.strip_prefix("title").filter(|r| r.is_empty() || r.starts_with(" (")) {
        return format!("Game default{rest}");
    }
    let mut chars = text.chars();
    chars.next().map_or_else(String::new, |c| c.to_uppercase().chain(chars).collect())
}

/// A value's number: "75%" is 75, "96 deg" is 96.
fn number(text: &str) -> Option<f64> {
    text.trim_end_matches(" deg").trim_end_matches('%').parse().ok()
}

/// An option of numbers, shown on a track: which of its choices it stands at,
/// its default's where none is chosen. None where it is no such option, or
/// what its default is cannot be told.
fn slider(opt: &Opt) -> Option<usize> {
    let choices = opt.def.choices;
    let numbers = choices.iter().filter(|c| number(c.text).is_some()).count();
    if numbers < 5 || numbers + 1 < choices.len() || opt.env.is_some() {
        return None;
    }
    if let Some(i) = opt.wanted {
        return Some(i);
    }
    let near = |v: f64| {
        (0..choices.len()).min_by(|&a, &b| (choices[a].value - v).abs().total_cmp(&(choices[b].value - v).abs()))
    };
    match opt.def.target {
        Target::Controller(ControllerOption::BluetoothHaptics) => {
            near(f64::from(crate::modules::gameinput::bluetooth_haptics_default()))
        }
        Target::Controller(ControllerOption::TriggerStrength) => near(f64::from(crate::modules::gameinput::trigger_strength_default())),
        target => match target.layer_default() {
            Some(text) => choices.iter().position(|c| c.text == text || number(text).is_some_and(|n| number(c.text) == Some(n))),
            None => opt.title.and_then(near),
        },
    }
}

/// How many steps [`slider`]s and rows of controls have from one end to the
/// other, and how far along `at` is.
fn along(at: usize, count: usize) -> f32 {
    at as f32 / (count - 1).max(1) as f32
}

fn line(s: &State, item: Item, listening: bool) -> Line {
    match item {
        Item::Opt(o) => {
            let opt = &s.opts[o];
            let label = opt.def.label.to_owned();
            if let Some((text, _)) = &opt.env {
                return Line::Row { label, value: text.clone(), place: None, control: Control::Choice, dim: true, pending: false };
            }
            let pending = opt.wanted != opt.running && matches!(opt.when(s.live), When::Start(_));
            if let Some(at) = slider(opt) {
                let value = capital(opt.def.choices[at].text);
                let control = Control::Slider(along(at, opt.def.choices.len()));
                return Line::Row { label, value, place: None, control, dim: false, pending };
            }
            let control = switch(opt).map_or(Control::Choice, Control::Switch);
            let shown: Vec<usize> = (0..=opt.def.choices.len()).filter(|&i| !super::hidden(opt.def, i)).collect();
            let now = super::index(opt.wanted);
            let place = shown.iter().position(|&i| i == now).map(|i| (i + 1, shown.len()));
            Line::Row { label, value: capital(&opt.text(opt.wanted)), place, control, dim: false, pending }
        }
        Item::Control(row) => {
            let (label, value, _, _) = super::control_row_view(s, row);
            let n = super::control_choice_count(row);
            let now = super::control_current_idx(row);
            let control = match n {
                2 => Control::Switch(now == 1),
                5.. => Control::Slider(along(now, n)),
                _ => Control::Choice,
            };
            let value = match n {
                _ if listening => "Press a key...".to_owned(),
                0 => capital(&value),
                _ => capital(&super::control_choice_text(row, now)),
            };
            let place = (n > 0).then_some((now + 1, n));
            Line::Row { label: label.to_owned(), value, place, control, dim: !mnk::enabled(), pending: false }
        }
    }
}

/// The help's title, text, values and notes for the row `item`.
fn help(s: &State, item: Item) -> (String, String, Vec<(String, bool)>, Vec<String>) {
    match item {
        Item::Opt(o) => {
            let opt = &s.opts[o];
            let shown = opt.def.choices.len() + 1;
            let options = (0..shown).map(|i| (capital(&opt.text(super::pick(i))), super::index(opt.wanted) == i)).collect();
            let mut notes = Vec::new();
            match (&opt.env, opt.def.env) {
                (Some((text, _)), Some(var)) => {
                    notes.push(format!("Fixed by {var}={text} in the environment; the file's value is not used."));
                }
                _ => {
                    let when = opt.when(s.live);
                    let soon = matches!(when, When::Now | When::Reset);
                    let running = if opt.wanted != opt.running && !soon {
                        format!("This run: {}.", opt.text(opt.running))
                    } else {
                        settings::ours_status(opt.def)
                    };
                    // A line after a tab: plain help under the pink note, in white.
                    notes.push(format!("{}\t{running}", settings::file::when(when)));
                }
            }
            if s.manager.is_none() && opt.def.target.in_block() {
                notes.push("No hooks for this build: the title's settings are not changed.".to_owned());
            }
            if opt.def.page == Page::Untested {
                notes.push("\tUntested: read by the game, its effect on this PC is not known.".to_owned());
            }
            (opt.def.label.to_uppercase(), opt.def.about.to_owned(), options, notes)
        }
        Item::Control(row) => {
            let (label, _, when, about) = super::control_row_view(s, row);
            let now = super::control_current_idx(row);
            let options = (0..super::control_choice_count(row)).map(|i| (capital(&super::control_choice_text(row, i)), i == now)).collect();
            let note = match row {
                _ if !mnk::enabled() => super::INACTIVE.to_owned(),
                ControlRow::Bind(_) if s.menu.rebind.is_some() => {
                    "Press a key or Mouse1 to Mouse5.\tEsc cancels, Delete clears it.".to_owned()
                }
                ControlRow::Bind(i) => format!("Select, then press the new key.\tDefault: {}.", mnk::CONTROLS[i].default_text),
                _ if when == "next start" => "Takes effect at the next start.".to_owned(),
                _ => "Takes effect at once.".to_owned(),
            };
            (label.to_uppercase(), about.to_owned(), options, vec![note])
        }
    }
}

fn view(s: &mut State) -> View {
    let tabs = tabs(s);
    s.menu.look.row.resize(tabs.len(), 0);
    s.menu.look.scroll.resize(tabs.len(), 0.0);
    let tab = s.menu.look.tab.min(tabs.len() - 1);
    let list = rows(&tabs[tab]);
    let at = s.menu.look.row[tab].min(list.len().saturating_sub(1));
    let mut lines = Vec::new();
    let (mut picked, mut n) = (0, 0);
    for section in &tabs[tab].sections {
        lines.push(Line::Heading(section.title.to_uppercase()));
        for &item in &section.items {
            if n == at {
                picked = lines.len();
            }
            lines.push(line(s, item, n == at && s.menu.rebind.is_some()));
            n += 1;
        }
    }
    let (help_title, help_text, options, notes) = list.get(at).map_or_else(Default::default, |&item| help(s, item));
    let waits = lines.iter().any(|l| matches!(l, Line::Row { pending: true, .. }));
    let layout = ListLayout::new(&lines, picked, s.menu.look.scroll[tab]);
    s.menu.look.scroll[tab] = layout.scroll;
    View {
        title: "VODKA SETTINGS",
        tabs: tabs.iter().map(|t| t.name.to_uppercase()).collect(),
        tab,
        lines,
        layout,
        picked,
        help_title,
        help_text,
        options,
        choosing: s.menu.look.choosing,
        notes,
        foot_note: s.menu.note.clone().or_else(|| waits.then(|| "Some changes apply when the game restarts.".to_owned())),
        limiter: larp_gpu::overlay::advisor::limiter().0,
        battery: battery(),
        device: device(),
        hold: s.menu.look.hold.map_or(0.0, |(_, full)| full as f32 / RING as f32),
        see: own(s, Target::MenuTransparency, 0.0).mul_add(100.0, 0.5).clamp(0.0, 90.0) as u8,
        text: own(s, Target::MenuText, 1.0) as f32,
        words: WORDS,
    }
}

/// A painting and what of it the mouse can click.
type Picture = (Vec<[u8; 4]>, Vec<([f32; 4], Hit)>);

/// What the painting thread is to paint next, and what it painted.
#[derive(Default)]
struct Job {
    /// The menu as it stands, and its number; none while it is hidden.
    view: Option<(u64, View)>,
    /// Since when the menu shows.
    since: Option<Instant>,
    /// The output's size, as the last present asked for it.
    size: (u32, u32),
    painted: Option<(u64, larp_gpu::overlay::Painted)>,
    /// What of that picture the mouse can click, later ones over earlier.
    hits: Vec<([f32; 4], Hit)>,
}

static JOB: Mutex<Option<Job>> = Mutex::new(None);
static WAKE: Condvar = Condvar::new();
static NUMBER: AtomicU64 = AtomicU64::new(0);

fn job() -> std::sync::MutexGuard<'static, Option<Job>> {
    JOB.lock().unwrap_or_else(|e| e.into_inner())
}

/// Paints the newest menu for the size last asked for, off the presenting
/// thread: a 4K picture takes longer than a frame may.
fn painter() {
    let mut held = job();
    loop {
        let next = held.as_ref().and_then(|j| {
            let (number, view) = j.view.as_ref()?;
            let fits = j.painted.as_ref().is_some_and(|(n, p)| n == number && (p.width, p.height) == j.size);
            (!fits && j.size.0 > 0).then(|| (*number, view.clone(), j.size))
        });
        let Some((number, view, (width, height))) = next else {
            held = WAKE.wait(held).unwrap_or_else(|e| e.into_inner());
            continue;
        };
        drop(held);
        // An output too small or a failed painting: an empty picture, not asked again.
        let (pixels, hits) = typeface::faces()
            .and_then(|faces| paint(&view, &faces, width, height))
            .unwrap_or_else(|| (vec![[0; 4]; (width * height) as usize], Vec::new()));
        let painted = larp_gpu::overlay::Painted { width, height, pixels: Arc::new(pixels) };
        held = job();
        if let Some(j) = held.as_mut().filter(|j| j.view.is_some()) {
            j.painted = Some((number, painted));
            j.hits = hits;
            show_picture();
        }
    }
}

/// Has the presents draw the newest picture, under [`JOB`]'s lock.
fn show_picture() {
    larp_gpu::overlay::show_painted(Arc::new(|width, height| {
        let mut held = job();
        let j = held.as_mut()?;
        if j.size != (width, height) {
            j.size = (width, height);
            WAKE.notify_all();
        }
        j.painted.as_ref().filter(|(_, p)| (p.width, p.height) == (width, height)).map(|(_, p)| p.clone())
    }));
}

/// Shows the menu as it stands in the new look. False if it cannot be (the
/// caller shows the classic panel).
pub(super) fn show(s: &mut State) -> bool {
    static WORKS: OnceLock<bool> = OnceLock::new();
    if s.opts.is_empty() || !larp_gpu::overlay::paints() {
        return false;
    }
    let view = view(s);
    // Without any typeface nothing can be written.
    let works = *WORKS.get_or_init(|| {
        typeface::faces().is_some()
            && std::thread::Builder::new().name("settings look".into()).spawn(painter).is_ok()
    });
    if !works {
        return false;
    }
    let number = NUMBER.fetch_add(1, Ordering::Relaxed) + 1;
    let mut held = job();
    let j = held.get_or_insert_with(Job::default);
    let opening = j.view.is_none();
    j.view = Some((number, view));
    if opening {
        j.since = Some(Instant::now());
        // The present then says the output's size, and draws what there is.
        show_picture();
    }
    WAKE.notify_all();
    true
}

/// The menu closed or went to the classic panel: nothing painted after this
/// is shown.
pub(super) fn hide() {
    if let Some(j) = job().as_mut() {
        j.view = None;
        j.painted = None;
        j.hits.clear();
        // Open for a while and never drawn: the classic panel from now on.
        if j.since.take().is_some_and(|at| at.elapsed() > Duration::from_secs(3)) {
            larp_gpu::overlay::painted_for_long();
        }
    }
}

// ---------------------------------------------------------------- painting

/// The colour at the darkest corner of the background and at its lightest.
const DUSK: Rgb = (0x42, 0x2A, 0x4E);
const DAWN: Rgb = (0x93, 0x52, 0x87);
/// How light it is between them at the left, the middle and the right; at the
/// top, two fifths down and at the bottom.
const LIGHT: [[f32; 3]; 3] = [[0.39, 0.85, 0.97], [0.12, 0.46, 0.92], [0.0, 0.13, 0.45]];
const PALM: Rgb = (0x42, 0x2B, 0x4E);

const WHITE: Rgb = (0xFA, 0xFA, 0xFC);
const TEXT: Rgb = (0xF0, 0xE6, 0xF0);
const INK: Rgb = (0x22, 0x1A, 0x2A);
const PINK: Rgb = (0xF0, 0x79, 0xA4);
/// The ring of a button to hold, until it is filled.
const RING_GREY: Rgb = (0x7E, 0x7C, 0x7E);
const BLACK: Rgb = (0x10, 0x0C, 0x12);
const LINE: Rgb = (0x2E, 0x22, 0x34);

/// The reference's measures scaled into the picture: `k` pixels to one, and
/// the 16:9 area's corner.
#[derive(Clone, Copy)]
struct Geo {
    k: f32,
    ox: f32,
    oy: f32,
    /// The text's own scale.
    text: f32,
}

impl Geo {
    fn x(&self, v: f32) -> f32 {
        self.ox + v * self.k
    }
    fn y(&self, v: f32) -> f32 {
        self.oy + v * self.k
    }
    fn s(&self, v: f32) -> f32 {
        v * self.k
    }
    fn at(&self, [x0, y0, x1, y1]: [f32; 4]) -> [f32; 4] {
        [self.x(x0), self.y(y0), self.x(x1), self.y(y1)]
    }
    /// The height of a text's capitals.
    fn cap(&self, v: f32) -> f32 {
        (v * self.k * self.text).max(5.0)
    }
}

/// Numbers that look drawn at random, the same each time.
struct Chance(u32);

impl Chance {
    fn next(&mut self, from: f32, to: f32) -> f32 {
        self.0 = self.0.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        from + (to - from) * ((self.0 >> 8) as f32 / 16_777_216.0)
    }
}

/// A fan palm as a shadow: `foot` of its trunk, its crown at `top`, its leaves
/// reaching so far.
fn palm(c: &mut Canvas, foot: [f32; 2], top: [f32; 2], long: f32, seed: u32) {
    let ink = Ink(PALM, 1.0);
    let mut chance = Chance(seed);
    let (bend, thick) = (chance.next(-0.06, 0.06) * long, long * 0.105);
    let middle = |t: f32| [foot[0] + (top[0] - foot[0]) * t + bend * t * (1.0 - t) * 4.0, foot[1] + (top[1] - foot[1]) * t];
    let side = |t: f32, way: f32| {
        // Slimmer up to the old leaves under the crown.
        let w = thick * (1.0 - 0.28 * t + 0.35 * ((t - 0.62) / 0.38).max(0.0)) * way;
        [middle(t)[0] + w, middle(t)[1]]
    };
    let trunk: Vec<[f32; 2]> =
        (0..=12).map(|i| side(i as f32 / 12.0, -1.0)).chain((0..=12).rev().map(|i| side(i as f32 / 12.0, 1.0))).collect();
    c.filled(&trunk, ink);
    // The stubs of old leaves at both sides.
    for i in 0..26 {
        let t = (i as f32 + chance.next(0.0, 0.9)) / 26.0;
        for way in [-1.0f32, 1.0] {
            let out = thick * chance.next(0.12, 0.42);
            let [x, y] = side(t, way * 0.9);
            c.filled(&[[x, y + thick * 0.5], [x + way * out, y - thick * chance.next(0.2, 0.6)], [x, y - thick * 0.25]], ink);
        }
    }
    // Each leaf: where it points (0 up, further round to a side), how far its
    // fan is from the crown and how large it is.
    const LEAVES: [(f32, f32, f32); 13] = [
        (-2.62, 0.78, 0.40), (2.5, 0.82, 0.42), (-2.0, 0.80, 0.46), (1.95, 0.76, 0.48), (-1.42, 0.72, 0.50),
        (1.36, 0.70, 0.50), (-0.86, 0.62, 0.50), (0.8, 0.66, 0.48), (-0.34, 0.56, 0.46), (0.22, 0.58, 0.50),
        (-1.65, 0.34, 0.40), (1.6, 0.36, 0.42), (0.0, 0.16, 0.44),
    ];
    for (turn, stalk, reach) in LEAVES {
        let turn = turn + chance.next(-0.13, 0.13);
        let (stalk, reach) = (long * stalk * chance.next(0.88, 1.08), long * reach * chance.next(0.94, 1.12));
        let (sin, cos) = turn.sin_cos();
        let hub = [top[0] + sin * stalk, top[1] - cos * stalk * 0.8 + stalk * 0.1];
        let bow = [(top[0] + hub[0]) / 2.0, (top[1] + hub[1]) / 2.0 - stalk * 0.14];
        c.line(top, bow, long * 0.024, ink);
        c.line(bow, hub, long * 0.02, ink);
        // The fan opens on from its stalk, turned down by its weight.
        let facing = turn + (1.0 - turn.abs() / 3.2) * turn.signum() * chance.next(0.1, 0.45);
        const BLADES: i32 = 17;
        for blade in 0..BLADES {
            let off = blade as f32 / (BLADES - 1) as f32 * 2.0 - 1.0;
            let (sin, cos) = (facing + off * 1.5 + chance.next(-0.06, 0.06)).sin_cos();
            let length = reach * (1.0 - 0.3 * off * off) * chance.next(0.84, 1.12);
            let sag = length * chance.next(0.22, 0.5) * (0.25 + 0.75 * sin.abs());
            let at = |t: f32| [hub[0] + sin * length * t, hub[1] - cos * length * t + sag * t * t * t];
            // Blades grow together over the fan's inner part, then part.
            let wide = |t: f32| length * 0.036 * (t / 0.35).min((1.0 - t) / 0.65).clamp(0.0, 1.0).sqrt();
            let edge = |t: f32, way: f32| [at(t)[0] + cos * wide(t) * way, at(t)[1] + sin * wide(t) * way];
            let outline: Vec<[f32; 2]> =
                (0..=10).map(|i| edge(i as f32 / 10.0, 1.0)).chain((1..10).rev().map(|i| edge(i as f32 / 10.0, -1.0))).collect();
            c.filled(&outline, ink);
        }
    }
}

/// The background alone, `see` percent see-through: dusk at the bottom left to
/// dawn at the top right, and palms.
fn background(w: u32, h: u32, see: u8) -> Vec<[u8; 4]> {
    let curve = |t: f32, m: f32, v: [f32; 3]| {
        // The parabola through three points, at 0, `m` and 1.
        v[0] * (t - m) * (t - 1.0) / m + v[1] * t * (t - 1.0) / (m * (m - 1.0)) + v[2] * t * (t - m) / (1.0 - m)
    };
    let alpha = (255.0 * (1.0 - f32::from(see) / 100.0)).round() as u8;
    let mut px = Vec::with_capacity((w * h) as usize);
    for y in 0..h {
        let t = y as f32 / (h - 1).max(1) as f32;
        let ends = [0, 1, 2].map(|n| curve(t, 0.42, [LIGHT[0][n], LIGHT[1][n], LIGHT[2][n]]));
        for x in 0..w {
            let light = curve(x as f32 / (w - 1).max(1) as f32, 0.5, ends).clamp(0.0, 1.0);
            // Half a step up or down by the place, or wide areas show bands.
            let grain = ((x.wrapping_mul(0x9E37_79B1) ^ y.wrapping_mul(0x85EB_CA6B)).wrapping_mul(0xC2B2_AE35) >> 24) as f32 / 256.0;
            let of = |a: u8, b: u8| (f32::from(a) + (f32::from(b) - f32::from(a)) * light + grain) as u8;
            px.push([of(DUSK.0, DAWN.0), of(DUSK.1, DAWN.1), of(DUSK.2, DAWN.2), alpha]);
        }
    }
    let mut c = Canvas::new(w, h, px);
    let k = (w as f32 / 1920.0).min(h as f32 / 1080.0);
    let at = |x: f32, y: f32| [w as f32 - (1920.0 - x) * k, h as f32 - (1080.0 - y) * k];
    palm(&mut c, at(1150.0, 1110.0), at(1138.0, 915.0), 128.0 * k, 7);
    palm(&mut c, at(1440.0, 1130.0), at(1424.0, 715.0), 216.0 * k, 21);
    palm(&mut c, at(1800.0, 1130.0), at(1812.0, 810.0), 176.0 * k, 5);
    // The palms are as see-through as the rest.
    for p in &mut c.px {
        p[3] = alpha;
    }
    c.px
}

/// The last background made: it is the same from one press to the next.
fn kept_background(w: u32, h: u32, see: u8) -> Vec<[u8; 4]> {
    type Made = ((u32, u32, u8), Vec<[u8; 4]>);
    static KEPT: Mutex<Option<Made>> = Mutex::new(None);
    let mut kept = KEPT.lock().unwrap_or_else(|e| e.into_inner());
    match kept.as_ref() {
        Some((of, px)) if *of == (w, h, see) => px.clone(),
        _ => {
            let px = background(w, h, see);
            *kept = Some(((w, h, see), px.clone()));
            px
        }
    }
}

/// The radius of a button.
const BUTTON: f32 = 13.2;

/// The controller's battery at the top right: its percent, and a battery as
/// full, with a bolt on it while it charges.
fn paint_battery(c: &mut Canvas, geo: Geo, faces: &Faces, battery: Battery) {
    const RED: (u8, u8, u8) = (0xFF, 0x6B, 0x6B);
    let (mid, right) = (47.0, 1875.0);
    let ink = if battery.percent <= 20 && !battery.charging { Ink(RED, 1.0) } else { Ink(WHITE, 1.0) };
    let [x0, y0, x1, y1] = [right - 54.0, mid - 13.0, right - 5.0, mid + 13.0];
    c.ring(geo.at([x0, y0, x1, y1]), geo.s(5.0), geo.s(2.4), ink);
    c.round(geo.at([x1 + 1.0, mid - 5.0, right, mid + 5.0]), geo.s(1.5), ink);
    let full = (x1 - x0 - 10.0) * f32::from(battery.percent.min(100)) / 100.0;
    let inside = if battery.charging { Ink(WHITE, 0.45) } else { ink };
    c.round(geo.at([x0 + 5.0, y0 + 5.0, x0 + 5.0 + full, y1 - 5.0]), geo.s(1.5), inside);
    if battery.charging {
        let x = (x0 + x1) / 2.0;
        let at = |dx: f32, dy: f32| [geo.x(x + dx), geo.y(mid + dy)];
        c.filled(&[at(3.0, -11.0), at(-8.0, 2.0), at(-1.0, 2.0), at(-3.0, 11.0), at(8.0, -2.0), at(1.0, -2.0)], ink);
    }
    let cap = geo.cap(CAP);
    let left = geo.x(x0 - 14.0);
    let text = format!("{}%", battery.percent);
    let around = (Ink(LINE, 0.55), geo.s(1.3));
    c.outlined(left - draw::width(&faces.label, cap, &text), geo.y(mid), cap, &faces.label, &text, ink, around);
}

/// A button as the device last used has it, its middle at `(x, mid)`; one to
/// hold has a ring, so full. Returns where its left is.
#[allow(clippy::too_many_arguments)]
fn button(c: &mut Canvas, geo: Geo, faces: &Faces, x: f32, mid: f32, key: char, device: Device, hold: Option<f32>) -> f32 {
    let (r, t) = (geo.s(BUTTON) * geo.text, geo.s(1.6).max(1.0));
    let (dark, light) = (Ink(BLACK, 1.0), Ink(WHITE, 1.0));
    // A ring's ink: white as far as it is full, clockwise from the top.
    let filled = |x: f32, full: f32| {
        move |px: f32, py: f32| {
            let turn = (px - x).atan2(mid - py).rem_euclid(std::f32::consts::TAU) / std::f32::consts::TAU;
            if turn < full { light } else { Ink(RING_GREY, 1.0) }
        }
    };
    if device == Device::Keys {
        let word = match key {
            'A' => "ENTER",
            'X' => "SPACE",
            'Y' => "F",
            _ => "ESC",
        };
        let cap = geo.cap(11.0);
        let half = (draw::width(&faces.heading, cap, word) / 2.0 + geo.s(8.0)).max(r);
        let x = x + r - half;
        if let Some(full) = hold {
            let (wide, high) = (half + 3.0 * t, r + 3.0 * t);
            c.round([x - wide - t, mid - high - t, x + wide + t, mid + high + t], geo.s(9.5), dark);
            let around = [x - wide, mid - high, x + wide, mid + high];
            c.shape(around, filled(x, full), draw::rounded(around, geo.s(8.2)));
        }
        c.round([x - half - t, mid - r - t, x + half + t, mid + r + t], geo.s(6.4), dark);
        c.round([x - half, mid - r, x + half, mid + r], geo.s(5.0), light);
        c.text_middle(x, mid, cap, &faces.heading, word, dark);
        return x - half;
    }
    if let Some(full) = hold {
        let out = r * 1.55;
        c.round([x - out - t, mid - out - t, x + out + t, mid + out + t], out + t, dark);
        c.shape([x - out, mid - out, x + out, mid + out], filled(x, full), |px, py| (px - x).hypot(py - mid) - out);
    }
    let t = if hold.is_some() { r * 0.24 } else { t };
    c.round([x - r - t, mid - r - t, x + r + t, mid + r + t], r + t, dark);
    c.round([x - r, mid - r, x + r, mid + r], r, light);
    if device == Device::Xbox {
        c.text_middle(x, mid, r * 1.05, &faces.heading, &key.to_string(), dark);
        return x - r;
    }
    let t = r * 0.2;
    match key {
        'A' => {
            let o = r * 0.46;
            c.line([x - o, mid - o], [x + o, mid + o], t, dark);
            c.line([x - o, mid + o], [x + o, mid - o], t, dark);
        }
        'X' => c.ring([x - r * 0.59, mid - r * 0.59, x + r * 0.59, mid + r * 0.59], 0.0, t, dark),
        'Y' => {
            let (top, low, o) = (mid - r * 0.62, mid + r * 0.36, r * 0.57);
            let corners = [[x, top], [x + o, low], [x - o, low]];
            for n in 0..3 {
                c.line(corners[n], corners[(n + 1) % 3], t, dark);
            }
        }
        _ => c.ring([x - r * 0.7, mid - r * 0.7, x + r * 0.7, mid + r * 0.7], r, t, dark),
    }
    x - r
}

/// The key that turns the tabs at one end of them.
fn tab_key(c: &mut Canvas, geo: Geo, faces: &Faces, x: f32, mid: f32, word: &str) {
    let cap = geo.s(13.5);
    let (half, high) = ((draw::width(&faces.strong, cap, word) / 2.0 + geo.s(5.0)).max(geo.s(14.0)), geo.s(12.5));
    let t = geo.s(2.2).max(1.0);
    c.round([x - half - t, mid - high - t, x + half + t, mid + high + t], geo.s(6.0), Ink((8, 4, 10), 1.0));
    c.round([x - half, mid - high, x + half, mid + high], geo.s(4.0), Ink(WHITE, 1.0));
    c.text_middle(x, mid, cap, &faces.strong, word, Ink((8, 4, 10), 1.0));
}

/// A row's control at the right of the list, its middle at `mid`.
fn draw_control(c: &mut Canvas, geo: Geo, faces: &Faces, line: &Line, mid: f32, label_end: f32, picked: bool) {
    let Line::Row { value, place, control, dim, .. } = line else { return };
    let face = &faces.label;
    let cap = geo.cap(CAP);
    let ink = row_ink(picked, *dim);
    let (t, line) = (geo.s(1.55).max(1.0), Ink((0x36, 0x2B, 0x3B), 1.0));
    match *control {
        Control::Switch(on) => {
            let at = [geo.x(873.6), mid - geo.s(15.3), geo.x(936.8), mid + geo.s(15.3)];
            let [x0, y0, x1, y1] = at;
            let r = (y1 - y0) / 2.0;
            let track = match (on, picked) {
                (true, _) => Ink(PINK, 1.0),
                // The row shows through.
                (_, true) => Ink(WHITE, 0.22),
                _ => Ink((0x8C, 0x73, 0x92), 1.0),
            };
            let half = t / 2.0;
            c.round([x0 + half, y0 + half, x1 - half, y1 - half], r - half, track);
            c.ring(at, r, t, line);
            let (kx, kr, kt) = (if on { x1 - geo.s(15.8) } else { x0 + geo.s(15.8) }, geo.s(9.75), geo.s(1.4).max(1.0));
            c.round([kx - kr - kt, mid - kr - kt, kx + kr + kt, mid + kr + kt], r, line);
            c.round([kx - kr, mid - kr, kx + kr, mid + kr], r, Ink(WHITE, 1.0));
            c.text_right(geo.x(846.0), mid, cap, face, if on { "On" } else { "Off" }, ink);
        }
        Control::Slider(part) => {
            let [x0, y0, x1, y1] = [geo.x(670.0), mid - geo.s(6.75), geo.x(852.0), mid + geo.s(6.75)];
            c.rect([x0, y0, x1, y1], line);
            let track = if picked { Ink((0xC4, 0xB6, 0xC8), 1.0) } else { Ink((0x8E, 0x72, 0x90), 1.0) };
            c.rect([x0 + t, y0 + t, x1 - t, y1 - t], track);
            let (from, to) = (geo.x(TRACK[0]), geo.x(TRACK[1]));
            let at = from + (to - from) * part.clamp(0.0, 1.0);
            c.rect([x0 + t, y0 + t, at.max(x0 + t), y1 - t], Ink(PINK, 1.0));
            let (w, h) = (geo.s(3.4), geo.s(3.95));
            c.rect([at - w, y0 - h, at + w, y1 + h], Ink(BLACK, 1.0));
            c.rect([at - w + t, y0 - h + t, at + w - t, y1 + h - t], Ink(PINK, 1.0));
            let room = geo.s(94.0);
            let wide = draw::width(face, cap, value);
            c.text_middle(geo.x(906.0), mid, if wide > room { cap * room / wide } else { cap }, face, value, ink);
        }
        Control::Choice => {
            let mut end = geo.x(936.0);
            if let Some((at, of)) = place {
                for (x, way) in [(892.0, -1.0), (929.0, 1.0)] {
                    let (x, w, h) = (geo.x(x), geo.s(4.6) * way, geo.s(9.0));
                    c.line([x - w, mid - h], [x + w, mid], geo.s(2.6), ink);
                    c.line([x + w, mid], [x - w, mid + h], geo.s(2.6), ink);
                }
                let faint = Ink(ink.0, ink.1 * 0.5);
                let (at, of) = (at.to_string(), of.to_string());
                let x = c.text_right(geo.x(849.0), mid, cap, face, &of, ink) - geo.s(14.0);
                let x = c.text_right(x, mid, cap * 1.15, face, "/", faint) - geo.s(14.0);
                end = c.text_right(x, mid, cap, face, &at, ink) - geo.s(19.0);
            }
            let shown = draw::fitted(face, cap, value, (end - label_end - geo.s(24.0)).max(geo.s(120.0)));
            c.text_right(end, mid, cap, face, &shown, ink);
        }
    }
}

/// The height of the capitals in a row's text.
const CAP: f32 = 18.75;

fn row_ink(picked: bool, dim: bool) -> Ink {
    if picked { Ink(INK, 1.0) } else { Ink(TEXT, if dim { 0.45 } else { 1.0 }) }
}

/// The picture of `v` for an output `w` x `h`.
fn paint(v: &View, faces: &Faces, w: u32, h: u32) -> Option<Picture> {
    if w < 64 || h < 36 {
        return None;
    }
    let ground = kept_background(w, h, v.see);
    let mut c = Canvas::new(w, h, ground.clone());
    let mut hits = Vec::new();
    let k = (w as f32 / 1920.0).min(h as f32 / 1080.0);
    let geo = Geo { k, ox: (w as f32 - 1920.0 * k) / 2.0, oy: (h as f32 - 1080.0 * k) / 2.0, text: v.text };
    let hair = geo.s(1.4).max(1.0);
    let (white, text) = (Ink(WHITE, 1.0), Ink(TEXT, 1.0));
    // Parts of the picture go back to the ground by `back`, 0 to 1.
    let undo = |c: &mut Canvas, [x0, y0, x1, y1]: [f32; 4], back: &dyn Fn(f32, f32) -> f32| {
        for y in (y0.floor().max(0.0) as i32)..(y1.ceil() as i32).min(c.h) {
            for x in (x0.floor().max(0.0) as i32)..(x1.ceil() as i32).min(c.w) {
                let t = back(x as f32 + 0.5, y as f32 + 0.5).clamp(0.0, 1.0);
                if t > 0.0 {
                    let i = (y * c.w + x) as usize;
                    let g = ground[i];
                    c.px[i] = std::array::from_fn(|n| draw::mix(c.px[i][n], g[n], t));
                }
            }
        }
    };

    // The title and the tabs: a strip over the list's width, each tab slanted
    // at both sides, the one shown white. What does not fit is faded out; the
    // strip slides so that the tab shown is in sight.
    c.text(geo.x(33.75), geo.y(46.0), geo.cap(26.0).min(geo.s(30.0)), &faces.heading, v.title, white);
    let (ty0, ty1) = (geo.y(76.8), geo.y(112.0));
    let tmid = (ty0 + ty1) / 2.0;
    let (room0, room1) = (geo.x(80.0), geo.x(984.0));
    let (pad_x, gap, slant, fade) = (geo.s(17.5), geo.s(3.0), geo.s(4.5), geo.s(40.0));
    let tab_cap = geo.s(18.75);
    let widths: Vec<f32> = v.tabs.iter().map(|n| draw::width(&faces.heading, tab_cap, n) + 2.0 * pad_x).collect();
    let starts: Vec<f32> = (0..widths.len()).map(|i| widths[..i].iter().sum::<f32>() + gap * i as f32).collect();
    let row_len = starts[v.tab.max(widths.len() - 1)] + widths[widths.len() - 1];
    let room = room1 - room0;
    let shown_end = starts[v.tab] + widths[v.tab] + if v.tab + 1 < widths.len() { fade } else { 0.0 };
    let shift = (shown_end - room).max(0.0).min((row_len - room).max(0.0));
    for (i, name) in v.tabs.iter().enumerate() {
        let x0 = room0 + starts[i] - shift;
        let x1 = x0 + widths[i];
        if x1 <= room0 || x0 >= room1 {
            continue;
        }
        let active = i == v.tab;
        // Both sides lean as "/": the bottom further left than the top.
        let edge = move |px: f32, py: f32| {
            let off = slant * ((py - ty0) / (ty1 - ty0) - 0.5);
            (x0 - off - px).max(px - (x1 - off)).max(ty0 - py).max(py - ty1)
        };
        let around = [x0 - slant, ty0, x1 + slant, ty1];
        hits.push(([x0.max(room0 - slant), ty0, x1.min(room1), ty1], Hit::Tab(i)));
        c.shape(around, |_, _| if active { white } else { Ink(WHITE, 0.08) }, edge);
        if !active {
            c.shape(around, |_, _| Ink(WHITE, 0.24), |x, y| edge(x, y).max(-edge(x, y) - hair));
        }
        c.text(x0 + pad_x, tmid, tab_cap, &faces.heading, name, if active { Ink((0x1E, 0x1C, 0x19), 1.0) } else { white });
    }
    let (hidden_l, hidden_r) = (shift > 0.5, row_len - shift > room + 0.5);
    undo(&mut c, [0.0, ty0 - 1.0, room0 + fade, ty1 + 1.0], &|x, _| {
        if x < room0 - slant { 1.0 } else if hidden_l { (room0 + fade - x) / fade } else { 0.0 }
    });
    undo(&mut c, [room1 - fade, ty0 - 1.0, w as f32, ty1 + 1.0], &|x, _| {
        if hidden_r { (x - room1 + fade) / fade } else if x > room1 + slant { 1.0 } else { 0.0 }
    });
    let keys = match v.device {
        Device::PlayStation => ["L1", "R1"],
        Device::Xbox => ["LB", "RB"],
        Device::Keys => ["Q", "E"],
    };
    let after = (room0 + row_len.min(room) + geo.s(34.0)).min(geo.x(1020.0));
    for (x, word, hit) in [(geo.x(48.0), keys[0], Hit::Before), (after, keys[1], Hit::After)] {
        tab_key(&mut c, geo, faces, x, tmid, word);
        hits.push(([x - geo.s(22.0), ty0 - geo.s(4.0), x + geo.s(22.0), ty1 + geo.s(4.0)], hit));
    }

    // The list.
    let cap = geo.cap(CAP);
    if let Some(battery) = v.battery {
        paint_battery(&mut c, geo, faces, battery);
    }
    let head_cap = geo.cap(25.5);
    let scroll = v.layout.scroll;
    let (lx0, lx1) = (32.0, 969.0);
    let end = v.layout.bounds.last().map_or(LIST_TOP, |b| b.1);
    let more = end - scroll > LIST_BOTTOM + 0.5;
    let mut place = (0, 0);
    for (i, (line, &(y0, y1))) in v.lines.iter().zip(&v.layout.bounds).enumerate() {
        if matches!(line, Line::Row { .. }) {
            place.1 += 1;
            if i == v.picked {
                place.0 = place.1;
            }
        }
        let (y0, y1) = (y0 - scroll, y1 - scroll);
        if y0 < LIST_TOP - 0.5 || y0 > LIST_BOTTOM + FADE {
            continue;
        }
        let mid = geo.y((y0 + y1) / 2.0);
        match line {
            Line::Heading(title) => {
                c.text(geo.x(33.75), geo.y(y0 + 35.5), head_cap, &faces.heading, title, white);
            }
            Line::Row { label, dim, pending, control, place: of, .. } => {
                let picked = i == v.picked;
                let low = y1.min(LIST_BOTTOM + FADE / 2.0);
                let mut part = |x0: f32, x1: f32, hit: Hit| {
                    // Not one all but faded out.
                    if low - y0 > 12.0 {
                        hits.push((geo.at([x0, y0, x1, low]), hit));
                    }
                };
                let row = place.1 - 1;
                part(lx0, lx1, Hit::Row(row));
                match control {
                    Control::Switch(_) => part(800.0, 945.0, Hit::Switch(row)),
                    Control::Slider(_) => part(TRACK[0] - 8.0, TRACK[1] + 8.0, Hit::Slider(row)),
                    Control::Choice if of.is_some() => {
                        part(877.0, 910.5, Hit::Less(row));
                        part(910.5, 948.0, Hit::More(row));
                    }
                    Control::Choice => {}
                }
                if picked {
                    // White to the middle, then along a slant to a light veil.
                    let [bx0, by0, bx1, by1] = geo.at([lx0, y0 - 0.5, lx1, y1 - 1.0]);
                    let (from, to) = (bx0 + (bx1 - bx0) * 0.53, bx1);
                    let veil = |x: f32, y: f32| {
                        let t = ((x + (y - by0) * 0.9 - from) / (to + (by1 - by0) * 0.9 - from)).clamp(0.0, 1.0);
                        Ink(WHITE, 1.0 - 0.62 * t.powf(0.8))
                    };
                    c.shape([bx0, by0, bx1, by1], veil, rounded_none([bx0, by0, bx1, by1]));
                    c.ring([bx0, by0, bx1, by1], 0.0, hair, Ink(WHITE, 0.35));
                } else {
                    let [bx0, by1, bx1, _] = geo.at([lx0, y1 - 1.0, 955.0, 0.0]);
                    let from = bx0 + (bx1 - bx0) * 0.55;
                    let faint = |x: f32, _: f32| Ink(WHITE, 0.2 * (1.0 - ((x - from) / (bx1 - from)).clamp(0.0, 1.0)));
                    c.shape([bx0, by1 - hair, bx1, by1], faint, rounded_none([bx0, by1 - hair, bx1, by1]));
                }
                if *pending {
                    c.round(geo.at([lx0 + 5.0, (y0 + y1) / 2.0 - 3.5, lx0 + 12.0, (y0 + y1) / 2.0 + 3.5]), geo.s(4.0), Ink(PINK, 1.0));
                }
                let label = draw::fitted(&faces.label, cap, label, geo.s(570.0));
                let end = c.text(geo.x(49.5), mid, cap, &faces.label, &label, row_ink(picked, *dim));
                draw_control(&mut c, geo, faces, line, mid, end, picked);
            }
        }
    }
    let (f0, f1) = (geo.y(LIST_BOTTOM - 4.0), geo.y(LIST_BOTTOM + FADE));
    undo(&mut c, [0.0, f0, geo.x(1000.0), geo.y(LIST_BOTTOM + FADE + 140.0)], &|_, y| {
        if more { (y - f0) / (f1 - f0) } else if y > f1 { 1.0 } else { 0.0 }
    });
    // Where the row picked is in the list: "17 / 24".
    let around = (Ink(LINE, 0.55), geo.s(1.3));
    if place.0 > 0 {
        let mid = geo.y(880.0);
        let wide = |t: &str| draw::width(&faces.label, cap, t);
        let x = geo.x(35.0);
        let (here, all) = (place.0.to_string(), place.1.to_string());
        c.outlined(x, mid, cap, &faces.label, &here, white, around);
        let x = x + wide(&here) + geo.s(15.0);
        c.outlined(x, mid, cap * 1.15, &faces.label, "/", Ink(WHITE, 0.5), around);
        c.outlined(x + wide("/") + geo.s(17.0), mid, cap, &faces.label, &all, Ink(WHITE, 0.5), around);
    }
    let limiter = draw::fitted(&faces.label, cap * 0.8, &format!("Limiter: {}", v.limiter), geo.s(700.0));
    let x = geo.x(lx1) - draw::width(&faces.label, cap * 0.8, &limiter);
    c.outlined(x, geo.y(880.0), cap * 0.8, &faces.label, &limiter, Ink(WHITE, 0.6), around);
    if end - LIST_TOP > LIST_BOTTOM - LIST_TOP + 0.5 {
        let total = end - LIST_TOP;
        let view = LIST_BOTTOM - LIST_TOP;
        let t0 = LIST_TOP + view * scroll / total;
        c.round(geo.at([977.5, t0, 985.0, t0 + view * view / total]), geo.s(4.0), Ink(WHITE, 0.24));
    }

    // The help at the right.
    let (hx0, hx1) = (1181.5, 1875.0);
    let room = geo.s(hx1 - hx0 - 20.0);
    let title_cap = (0..12).map(|n| head_cap * (1.0 - n as f32 * 0.05)).find(|&cap| draw::width(&faces.heading, cap, &v.help_title) <= room);
    c.text(geo.x(hx0), geo.y(206.5), title_cap.unwrap_or(head_cap * 0.4), &faces.heading, &v.help_title, white);
    let [bx0, by0, bx1, by1] = geo.at([hx0 - 1.0, 236.3, hx1, 238.0]);
    let from = bx0 + (bx1 - bx0) * 0.62;
    let under = [bx0, by0, bx1, by1.max(by0 + 1.0)];
    c.shape(under, |x, _| Ink(PINK, 1.0 - ((x - from) / (bx1 - from)).clamp(0.0, 1.0)), rounded_none(under));
    let step = 39.0 * geo.text;
    let mut hy = 280.5;
    for line in draw::wrap(&faces.label, cap, &v.help_text, room) {
        c.text(geo.x(hx0), geo.y(hy), cap, &faces.label, &line, text);
        hy += step;
    }
    let over = |c: &mut Canvas, hy: f32, t: &str, face: &larp_game::typeface::Typeface, ink: Ink| {
        c.text(geo.x(hx0), geo.y(hy), cap, face, t, ink);
    };
    if let Some(now) = v.choosing {
        hy += step * 0.5;
        // A long list shows the part around the value the cursor is on.
        let fits = (((960.0 - hy) / step) as usize).clamp(4, 16);
        let first = now.saturating_sub(fits / 2).min(v.options.len().saturating_sub(fits));
        for (n, (option, current)) in v.options.iter().enumerate().skip(first).take(fits) {
            let on = n == now;
            hits.push((geo.at([hx0, hy - step / 2.0, hx1, hy + step / 2.0]), Hit::Value(n)));
            if on {
                c.rect([geo.x(hx0), geo.y(hy - step * 0.46), geo.x(hx1), geo.y(hy + step * 0.46)], Ink(WHITE, 0.92));
            }
            let ink = if on { Ink(INK, 1.0) } else { text };
            let face = if *current { &faces.strong } else { &faces.label };
            c.text(geo.x(hx0 + 16.0), geo.y(hy), cap, face, option, ink);
            hy += step;
        }
    } else {
        hy += step * 0.55;
        for note in &v.notes {
            // A line after a tab: plain help under the pink one, in white.
            let (warn, plain) = note.split_once('\t').unwrap_or((note.as_str(), ""));
            for (part, ink) in [(warn, Ink((0xFF, 0x9C, 0xC2), 1.0)), (plain, text)] {
                for line in draw::wrap(&faces.label, cap, part, room) {
                    if hy < 985.0 {
                        over(&mut c, hy, &line, &faces.label, ink);
                    }
                    hy += step;
                }
            }
        }
    }

    // The foot: what the menu says, and the buttons.
    let foot = geo.y(1037.5);
    let mut right = geo.x(1866.0);
    let around = (Ink(BLACK, 1.0), geo.s(1.6));
    for (word, key) in v.words.buttons.iter().rev() {
        let left = button(&mut c, geo, faces, right, foot, *key, v.device, (*key == 'Y').then_some(v.hold));
        let foot_cap = geo.cap(17.5);
        let x = left - geo.s(13.0) - draw::width(&faces.button, foot_cap, word);
        c.outlined(x, foot, foot_cap, &faces.button, word, white, around);
        let hit = match key {
            'Y' => Hit::RestoreAll,
            'X' => Hit::Restore,
            _ => Hit::Back,
        };
        hits.push(([x - geo.s(6.0), foot - geo.s(24.0), right + geo.s(BUTTON + 6.0) * geo.text, foot + geo.s(24.0)], hit));
        right = x - geo.s(21.0) - geo.s(BUTTON) * geo.text;
    }
    if let Some(note) = v.foot_note.as_ref() {
        let beside = right - geo.x(35.0);
        let (mid, room) = if draw::width(&faces.label, cap, note) <= beside { (foot, beside) } else { (geo.y(985.0), geo.s(1100.0)) };
        let note = draw::fitted(&faces.label, cap, note, room);
        c.outlined(geo.x(35.0), mid, cap, &faces.label, &note, Ink((0xFF, 0x9C, 0xC2), 1.0), (Ink(LINE, 0.8), geo.s(1.3)));
    }
    Some((c.px, hits))
}

/// The distance from a box with square corners.
fn rounded_none([x0, y0, x1, y1]: [f32; 4]) -> impl Fn(f32, f32) -> f32 {
    move |x, y| (x0 - x).max(x - x1).max(y0 - y).max(y - y1)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::settings::{SETTINGS, file};

    fn state() -> State {
        // A file for each test: they run at the same time and save.
        static NEXT: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
        let n = NEXT.fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        State {
            path: std::env::temp_dir().join(format!("larp-look-{}-{n}.ini", std::process::id())),
            file: file::File::parse(""),
            opts: SETTINGS
                .iter()
                .map(|def| Opt { def, wanted: None, running: None, queued: None, title: None, env: None })
                .collect(),
            menu: Default::default(),
            manager: None,
            live: false,
            applied: false,
        }
    }

    #[test]
    fn every_option_and_control_has_one_row() {
        let s = state();
        let tabs = tabs(&s);
        let mut seen = vec![0; s.opts.len()];
        let mut controls = 0;
        for item in tabs.iter().flat_map(rows) {
            match item {
                Item::Opt(o) => seen[o] += 1,
                Item::Control(_) => controls += 1,
            }
        }
        for (opt, seen) in s.opts.iter().zip(seen) {
            assert_eq!(seen, usize::from(!opt.def.at_launch()), "{}", opt.def.key);
        }
        assert_eq!(controls, super::super::control_rows(&s).iter().filter(|r| !matches!(r, ControlRow::PadSetting(_))).count());
        for (_, sections) in LAYOUT {
            for key in sections.iter().flat_map(|(_, keys)| keys.iter()) {
                assert!(SETTINGS.iter().any(|d| d.key == *key), "{key} is no option");
            }
        }
        assert!(!tabs[0].sections.iter().any(|s| s.title == "Other"), "an option has no place of its own");
    }

    #[test]
    fn moving_up_from_the_bottom_moves_the_highlight_inside_the_list() {
        let mut s = state();
        act_on(&mut s, UP);
        let last = view(&mut s);
        assert_eq!(last.layout.bounds[last.picked].1 - last.layout.scroll, LIST_BOTTOM);
        act_on(&mut s, UP);
        let up = view(&mut s);
        assert!(up.picked < last.picked);
        assert_eq!(up.layout.scroll, last.layout.scroll);
        act_on(&mut s, NEXT_PAGE);
        assert_eq!(view(&mut s).layout.scroll, 0.0);
        act_on(&mut s, PREV_PAGE);
        let back = view(&mut s);
        assert_eq!((back.picked, back.layout.scroll), (up.picked, up.layout.scroll));
    }

    #[test]
    fn a_switch_flips_a_list_steps_and_the_reset_gives_the_default_back() {
        let mut s = state();
        let find = |s: &State, key: &str| s.opts.iter().position(|o| o.def.key == key).unwrap();
        let go = |s: &mut State, o: usize| {
            for (t, tab) in tabs(s).iter().enumerate() {
                if let Some(r) = rows(tab).iter().position(|i| matches!(i, Item::Opt(i) if *i == o)) {
                    s.menu.look.row.resize(tabs(s).len(), 0);
                    (s.menu.look.tab, s.menu.look.row[t]) = (t, r);
                }
            }
        };
        let speaker = find(&s, "controller_speaker");
        go(&mut s, speaker);
        for expected in [Some(0), Some(1), Some(0)] {
            act_on(&mut s, RIGHT);
            assert_eq!(s.opts[speaker].wanted, expected);
        }
        act_on(&mut s, RESET);
        assert_eq!(s.opts[speaker].wanted, None);

        let haptics = find(&s, "controller_bluetooth_haptics");
        go(&mut s, haptics);
        // From the default's place on the track, 4, and no further than its end.
        act_on(&mut s, RIGHT);
        assert_eq!(s.opts[haptics].wanted, Some(4));
        for _ in 0..9 {
            act_on(&mut s, RIGHT);
        }
        assert_eq!(s.opts[haptics].wanted, Some(9));
        assert!(matches!(line(&s, Item::Opt(haptics), false), Line::Row { control: Control::Slider(1.0), .. }));
        act_on(&mut s, CONFIRM);
        assert_eq!(s.menu.look.choosing, Some(10));
        act_on(&mut s, UP);
        act_on(&mut s, CONFIRM);
        assert_eq!(s.opts[haptics].wanted, Some(8));
        // The whole tab, once the button was held long enough.
        for (ms, held, full) in [(300, RESET_ALL, 8), (800, RESET_ALL, 21), (850, 0, 0)] {
            if s.menu.look.hold.is_none() {
                act_on(&mut s, RESET_ALL);
            }
            let since = s.menu.look.hold.unwrap().0;
            assert!(holding(&mut s, held, since + Duration::from_millis(ms)));
            assert_eq!(s.menu.look.hold.map_or(0, |h| h.1), full);
            assert!(s.opts[haptics].wanted.is_some());
        }
        assert!(!holding(&mut s, RESET_ALL, Instant::now() + HOLD));
        act_on(&mut s, RESET_ALL);
        assert!(holding(&mut s, RESET_ALL, Instant::now() + HOLD));
        assert!(s.menu.look.hold.is_none());
        assert_eq!(s.opts[haptics].wanted, None);
        let _ = std::fs::remove_file(&s.path);
    }

    #[test]
    fn the_mouse_clicks_drags_and_holds() {
        use super::super::mouse::{held, test_step as mouse};
        let mut s = state();
        s.path = std::env::temp_dir().join(format!("larp-look-mouse-{}.ini", std::process::id()));
        s.menu.open = true;
        s.menu.new_look = true;
        let at = |s: &State, key: &str| {
            let o = s.opts.iter().position(|o| o.def.key == key).unwrap();
            tabs(s)
                .iter()
                .enumerate()
                .find_map(|(t, tab)| Some((t, rows(tab).iter().position(|i| matches!(i, Item::Opt(i) if *i == o))?, o)))
                .unwrap()
        };
        let (tab, speaker_row, speaker) = at(&s, "controller_speaker");
        let (_, haptics_row, haptics) = at(&s, "controller_bluetooth_haptics");
        act_on(&mut s, 0);
        // Held as the menu opened: no click.
        assert!(!mouse(&mut s, Some(Hit::Tab(tab)), 0.0, true, 0));
        let click = |s: &mut State, hit: Hit| {
            mouse(s, Some(hit), 0.0, false, 0);
            assert!(mouse(s, Some(hit), 0.0, true, 0), "{hit:?}");
            mouse(s, Some(hit), 0.0, false, 0);
        };
        click(&mut s, Hit::Tab(tab));
        assert_eq!(s.menu.look.tab, tab);
        click(&mut s, Hit::After);
        click(&mut s, Hit::Before);
        assert_eq!(s.menu.look.tab, tab);
        click(&mut s, Hit::Switch(speaker_row));
        assert_eq!((s.menu.look.row[tab], s.opts[speaker].wanted), (speaker_row, Some(0)));
        // A drag goes with the mouse, also off the track.
        mouse(&mut s, Some(Hit::Slider(haptics_row)), TRACK[0], true, 0);
        assert_eq!(s.opts[haptics].wanted, Some(0));
        assert!(mouse(&mut s, None, 5000.0, true, 0));
        assert_eq!(s.opts[haptics].wanted, Some(9));
        mouse(&mut s, None, 5000.0, false, 0);
        assert!(!mouse(&mut s, Some(Hit::Slider(haptics_row)), TRACK[0], false, 0));
        assert_eq!(s.opts[haptics].wanted, Some(9));
        click(&mut s, Hit::Restore);
        assert_eq!(s.opts[haptics].wanted, None);
        // A row's list by a second click, and a value of it.
        let (_, touch_row, touch) = at(&s, "controller_touchpad");
        click(&mut s, Hit::Row(touch_row));
        assert_eq!(s.menu.look.choosing, None);
        click(&mut s, Hit::Row(touch_row));
        assert!(s.menu.look.choosing.is_some());
        click(&mut s, Hit::Value(3));
        assert_eq!((s.menu.look.choosing, s.opts[touch].wanted), (None, Some(2)));
        click(&mut s, Hit::Less(touch_row));
        assert_eq!(s.opts[touch].wanted, Some(1));
        // The wheel stops at the ends.
        for _ in 0..=touch_row / 8 {
            assert!(mouse(&mut s, None, 0.0, false, 8));
        }
        assert_eq!(s.menu.look.row[tab], 0);
        assert!(mouse(&mut s, None, 0.0, false, -1));
        assert_eq!(s.menu.look.row[tab], 1);
        // Held on Restore All, let go before it is full.
        assert!(mouse(&mut s, Some(Hit::RestoreAll), 0.0, true, 0));
        assert!(held(&s) == RESET_ALL && s.menu.look.hold.is_some());
        mouse(&mut s, Some(Hit::RestoreAll), 0.0, false, 0);
        assert_eq!(held(&s), 0);
        // Back closes as the button comes up on it.
        mouse(&mut s, Some(Hit::Back), 0.0, true, 0);
        assert!(s.menu.open);
        assert!(mouse(&mut s, Some(Hit::Back), 0.0, false, 0));
        assert!(!s.menu.open);
        let _ = std::fs::remove_file(&s.path);
    }

    #[test]
    fn the_menu_style_row_switches_the_look() {
        let mut s = state();
        s.menu.new_look = true;
        assert!(chosen(&s));
        let style = s.opts.iter().position(|o| o.def.key == "menu_style").unwrap();
        s.menu.look.row = vec![rows(&tabs(&s)[0]).iter().position(|i| matches!(i, Item::Opt(o) if *o == style)).unwrap()];
        // Looking through the values leaves the look; Enter takes one.
        super::super::act_on(&mut s, RIGHT);
        assert!(chosen(&s) && s.opts[style].wanted.is_none() && s.menu.look.choosing.is_some());
        super::super::act_on(&mut s, super::BACK);
        assert!(chosen(&s) && s.menu.look.choosing.is_none());
        super::super::act_on(&mut s, RIGHT);
        super::super::act_on(&mut s, CONFIRM);
        assert_eq!((chosen(&s), s.opts[style].wanted), (false, Some(0)));
        // The classic panel has the row too.
        s.menu.new_look = false;
        s.menu.page = 0;
        s.menu.cursor[0] = super::super::on_page(&s, 0).iter().position(|&o| o == style).unwrap();
        for act in [CONFIRM, DOWN, CONFIRM] {
            super::super::act_on(&mut s, act);
        }
        assert!(chosen(&s));
        let _ = std::fs::remove_file(&s.path);
        assert_eq!(capital("title (3)"), "Game default (3)");
    }

    #[test]
    fn every_tab_paints_and_the_background_is_see_through() {
        let mut s = state();
        let style = s.opts.iter().position(|o| o.def.target == Target::MenuTransparency).unwrap();
        (s.opts[style].wanted, s.opts[style].running) = (Some(2), Some(2));
        for tab in 0..tabs(&s).len() {
            s.menu.look.tab = tab;
            let v = view(&mut s);
            let (px, hits) = paint(&v, &typeface::boxes(), 1280, 720).expect("painted");
            assert!(hits.iter().any(|h| h.1 == Hit::Tab(v.tab)) && hits.iter().any(|h| h.1 == Hit::Back));
            assert!(hits.iter().all(|([x0, y0, x1, y1], _)| x0 < x1 && y0 < y1 && *x1 <= 1280.0 && *y1 <= 720.0), "{hits:?}");
            assert_eq!(px.len(), 1280 * 720);
            assert!(px.iter().any(|p| p[3] == 255) && px.iter().any(|p| p[3] == 204));
        }
        assert!(paint(&view(&mut s), &typeface::boxes(), 32, 18).is_none());
    }

    /// Pictures of the tabs in the folder `LARP_MENU_SHOT`, over a grey.
    #[test]
    #[ignore = "writes pictures; run with LARP_MENU_SHOT"]
    fn look_pictures() {
        let Some(dir) = std::env::var_os("LARP_MENU_SHOT") else { return };
        if let Some(movie) = std::env::var_os("LARP_FONT_MOVIE") {
            typeface::note_movie(&std::fs::read(movie).unwrap());
        }
        let faces = typeface::faces().unwrap();
        let (w, h) = (2560u32, 1440u32);
        paint(&view(&mut state()), &faces, w, h);
        let mut s = state();
        for (tab, name) in tabs(&s).iter().map(|t| t.name).enumerate() {
            s.menu.look.tab = tab;
            s.menu.look.row = vec![2; 16];
            s.menu.look.choosing = (tab == 1).then_some(3);
            let began = std::time::Instant::now();
            s.menu.look.hold = (tab >= 3).then(|| (Instant::now(), if tab == 3 { 0 } else { 9 }));
            PAD.store(tab != 4, Ordering::Relaxed);
            let mut v = view(&mut s);
            if tab != 4 && tab != 2 {
                v.device = Device::PlayStation;
            }
            v.battery = [Battery { percent: 70, charging: false }, Battery { percent: 40, charging: true }, Battery { percent: 10, charging: false }].get(tab).copied();
            let (px, _) = paint(&v, &faces, w, h).unwrap();
            println!("{name}: {:?}", began.elapsed());
            let mut ppm = b"P6\n2560 1440\n255\n".to_vec();
            for p in px {
                let a = u32::from(p[3]);
                ppm.extend(p[..3].iter().map(|&c| ((u32::from(c) * a + 90 * (255 - a)) / 255) as u8));
            }
            std::fs::write(std::path::Path::new(&dir).join(format!("{tab}.ppm")), ppm).unwrap();
        }
    }
}
