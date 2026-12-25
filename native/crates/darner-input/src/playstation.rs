//! PlayStation pads read straight from HID: the PS4's DualShock 4 (both
//! revisions and Sony's wireless adapter) and the PS5's DualSense and
//! DualSense Edge. They are not XInput devices, so without a remapper (Steam
//! Input, DS4Windows) XInput never lists them. Reports can be USB or
//! Bluetooth. A scan thread looks for new pads every [`SCAN`]; each pad has a
//! reader thread that keeps its latest state until the pad goes away, and
//! sends the pad the motor speeds the title last asked for. How the pads read
//! here go together with XInput's is [`crate::joined`]'s.
//!
//! Unset, `DARNER_DS_TRIGGERS` defaults to on when a PlayStation controller is
//! detected (forwarding the title's PS5 adaptive-trigger effects, light bar, R2
//! vehicle notch and PS5 rumble curve); set `0` to turn them off.
//!
//! The DualShock 4 reading and the rumble reports (both pads, with the CRC
//! that Bluetooth output reports carry) are ported from
//! FrancescoGelosoEterea/VIscosity, commit d8db7a0 (`gameinput/hid.rs`, by
//! marquezini), GPL-3.0 like this crate. Its report layouts are the ones
//! Linux's `hid-playstation` and `hid-sony` drivers read and write. This
//! reader opens Sony's pads only.

use crate::ps5_trigger::Intensity;
use crate::pad::{
    A, B, DOWN, LEFT, LEFT_SHOULDER, LEFT_STICK, MENU, PadState, RIGHT, RIGHT_SHOULDER,
    RIGHT_STICK, UP, VIEW, X, Y,
};
use crate::hotkeys::{CREATE, GUIDE, MISC, PADDLE_L1, PADDLE_L2, PADDLE_R1, PADDLE_R2, TOUCHPAD, create_is_select};
use crate::speaker::Audio;

const SONY: u16 = 0x054C;
/// The DualShock 4 wireless adapter: a USB device that sends the USB
/// reports of the pad paired with it, and reports while no pad is.
const DONGLE: u16 = 0x0BA0;

/// The pads we read.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Sony {
    DualShock4,
    DualSense,
}

impl Sony {
    /// The pad with this vendor and product id, `None` for anything else.
    pub(super) fn of(vendor: u16, product: u16) -> Option<Sony> {
        match (vendor, product) {
            // Both revisions, and the wireless adapter.
            (SONY, 0x05C4 | 0x09CC | DONGLE) => Some(Sony::DualShock4),
            // DualSense and DualSense Edge.
            (SONY, 0x0CE6 | 0x0DF2) => Some(Sony::DualSense),
            _ => None,
        }
    }

    /// The calibration feature report: asking for it switches a pad on
    /// Bluetooth from its short reports to the full ones.
    fn full_reports_feature(self) -> u8 {
        match self {
            Sony::DualShock4 => 0x02,
            Sony::DualSense => 0x05,
        }
    }

    /// The feature report with the pad's Bluetooth address at 1..7: the
    /// DualSense's on both transports, the DualShock 4's over USB only.
    fn pairing_feature(self) -> u8 {
        match self {
            Sony::DualShock4 => 0x12,
            Sony::DualSense => 0x09,
        }
    }

    fn name(self) -> &'static str {
        match self {
            Sony::DualShock4 => "DualShock 4",
            Sony::DualSense => "DualSense",
        }
    }
}

/// One DualSense adaptive-trigger effect: the eleven bytes Sony's output
/// report carries (mode, then ten parameters).
pub(super) type Trigger = [u8; 11];

/// The latest effect on each trigger. Zero mode means no active effect.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(super) struct Triggers {
    pub left: Trigger,
    pub right: Trigger,
}

/// Real adaptive-trigger & lightbar presets as the title's PlayStation version sets them
/// (its control settings), for the 1.0.2.1 build.
pub(super) mod title_presets {
    use super::{Trigger, encode_multi_position};

    /// 10-zone `Strength` curves (`0` = disabled, `1..=8` = resistance level).
    pub const RIFLE_SHOTGUN_SNIPER: [u8; 10] = [1, 1, 1, 1, 1, 1, 1, 2, 2, 1];
    pub const VEH_BRAKE_HEAVY: [u8; 10] = [0, 0, 0, 2, 3, 5, 5, 3, 2, 2];

    /// Lightbar RGB colors from `<Category>lightEffects</Category>`.
    pub const LIGHTBAR_MAGENTA: [u8; 3] = [0xF3, 0x30, 0xD9];
    pub const LIGHTBAR_RED: [u8; 3] = [0xFF, 0x00, 0x00];
    pub const LIGHTBAR_AMBER: [u8; 3] = [0x94, 0x4F, 0x00];
    pub const LIGHTBAR_WHITE: [u8; 3] = [0xFF, 0xFF, 0xFF];

    pub fn resistance(strengths: [u8; 10]) -> Trigger {
        encode_multi_position(0x21, strengths, 0)
    }
}

/// `DARNER_DS_TRIGGERS` parsed setting (whitespace-trimmed).
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum TriggerSetting {
    Off,
    Auto,
    ForceOn,
    Test,
    Demo,
}

fn parse_trigger_setting(raw: Option<&str>) -> TriggerSetting {
    let Some(val) = raw.map(str::trim) else {
        return TriggerSetting::Auto;
    };
    if val.is_empty() {
        return TriggerSetting::Auto;
    }
    if val == "0"
        || val.eq_ignore_ascii_case("off")
        || val.eq_ignore_ascii_case("false")
        || val.eq_ignore_ascii_case("no")
    {
        return TriggerSetting::Off;
    }
    match val {
        "1" => TriggerSetting::ForceOn,
        "2" => TriggerSetting::Test,
        "3" => TriggerSetting::Demo,
        _ if val.eq_ignore_ascii_case("on")
            || val.eq_ignore_ascii_case("true")
            || val.eq_ignore_ascii_case("yes") =>
        {
            TriggerSetting::ForceOn
        }
        _ => TriggerSetting::Auto,
    }
}

fn trigger_setting() -> TriggerSetting {
    static SETTING: std::sync::LazyLock<TriggerSetting> = std::sync::LazyLock::new(|| {
        parse_trigger_setting(std::env::var("DARNER_DS_TRIGGERS").ok().as_deref())
    });
    *SETTING
}

/// Whether a PlayStation pad is currently connected (initialized from
/// [`present`] at startup and updated dynamically by the HID scan/reader
/// threads when pads connect or disconnect after launch).
static CONNECTED_NOW: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Set when the process is exiting so every open pad sends a trigger release
/// (`0x05`) and motor stop `(0, 0)` before termination.
static RELEASING: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// Whether the startup trigger/notch/rumble hooks should be placed (active
/// immediately if a pad is present or forced on, otherwise in standby until a
/// PlayStation pad connects). `false` when `DARNER_DS_TRIGGERS=0`, or in auto
/// mode when `DARNER_DUALSENSE=0`.
pub(super) fn hooks_enabled() -> bool {
    match trigger_setting() {
        TriggerSetting::Off => false,
        TriggerSetting::ForceOn | TriggerSetting::Test | TriggerSetting::Demo => true,
        TriggerSetting::Auto => mode() != Mode::Off,
    }
}

/// `DARNER_DS_TRIGGERS=0`: disable adaptive triggers, title light bar, R2 notch and PS5 rumble curve.
/// `DARNER_DS_TRIGGERS=1`: forward the title's DualSense effects & trigger rumble (default when a PlayStation controller is
/// connected, including pads connected after launch).
/// `DARNER_DS_TRIGGERS=2`: fixed strong feedback test on both triggers.
/// `DARNER_DS_TRIGGERS=3`: the title's PlayStation preset demo (left = brake curve, right = rifle break).
pub(super) fn enabled() -> bool {
    use std::sync::atomic::Ordering;
    match trigger_setting() {
        TriggerSetting::Off => false,
        TriggerSetting::ForceOn | TriggerSetting::Test | TriggerSetting::Demo => true,
        TriggerSetting::Auto => mode() != Mode::Off && CONNECTED_NOW.load(Ordering::Acquire),
    }
}

fn sync_active_hooks() {
    let active = enabled();
    darner_loader::vehicle_notch::set_active(active);
    darner_loader::ps5_rumble::set_active(active);
}

pub(super) fn clear_triggers() {
    *HOOKED
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner) = Triggers::default();
}

fn clear_effects() {
    clear_triggers();
    *TITLE_LIGHTBAR
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner) = None;
}

/// Optional DualSense lightbar override via `DARNER_DS_LIGHTBAR`
/// (`#RRGGBB`, `RRGGBB`, `red`, `amber`, `magenta`, `white`).
pub(super) fn configured_lightbar() -> Option<[u8; 3]> {
    *LIGHTBAR.lock().unwrap_or_else(std::sync::PoisonError::into_inner)
}

static LIGHTBAR: std::sync::LazyLock<std::sync::Mutex<Option<[u8; 3]>>> = std::sync::LazyLock::new(|| {
    std::sync::Mutex::new(std::env::var("DARNER_DS_LIGHTBAR").ok().and_then(|raw| parse_lightbar_color(&raw)))
});

/// The light bar's colour from now on, in the words of `DARNER_DS_LIGHTBAR`; any other word (`dynamic`): the game's own.
pub fn set_lightbar(word: &str) {
    *LIGHTBAR.lock().unwrap_or_else(std::sync::PoisonError::into_inner) = parse_lightbar_color(word);
}

fn parse_lightbar_color(raw: &str) -> Option<[u8; 3]> {
    let s = raw.trim();
    if s.eq_ignore_ascii_case("off") {
        return Some([0, 0, 0]);
    }
    if s.eq_ignore_ascii_case("blue") {
        return Some(LIGHTBAR_DEFAULT);
    }
    if s.eq_ignore_ascii_case("red") {
        return Some(title_presets::LIGHTBAR_RED);
    }
    if s.eq_ignore_ascii_case("amber") || s.eq_ignore_ascii_case("orange") {
        return Some(title_presets::LIGHTBAR_AMBER);
    }
    if s.eq_ignore_ascii_case("magenta") || s.eq_ignore_ascii_case("pink") {
        return Some(title_presets::LIGHTBAR_MAGENTA);
    }
    if s.eq_ignore_ascii_case("white") {
        return Some(title_presets::LIGHTBAR_WHITE);
    }
    let hex = s.strip_prefix('#').unwrap_or(s);
    if hex.len() != 6 {
        return None;
    }
    let r = u8::from_str_radix(&hex[0..2], 16).ok()?;
    let g = u8::from_str_radix(&hex[2..4], 16).ok()?;
    let b = u8::from_str_radix(&hex[4..6], 16).ok()?;
    Some([r, g, b])
}

/// A strong vibration on both triggers: full force on every zone. It stays
/// until the process ends, so a pad that takes it is easy to tell from one
/// that does not.
fn test_effect() -> Triggers {
    Triggers {
        left: zone_effect(0x21, 7, 0),
        right: zone_effect(0x21, 7, 0),
    }
}

/// Sends real the title's own PlayStation presets (left = heavy brake curve, right = rifle break).
fn title_demo_effect() -> Triggers {
    Triggers {
        left: title_presets::resistance(title_presets::VEH_BRAKE_HEAVY),
        right: title_presets::resistance(title_presets::RIFLE_SHOTGUN_SNIPER),
    }
}

/// Cleanly disables an adaptive trigger motor (DualSense mode `0x05`).
pub(super) const fn effect_off() -> Trigger {
    [0x05, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
}

/// Encodes a 10-zone `Strength` array (`0` = zone inactive, `1..=8` = force)
/// into DualSense's 11-byte multi-position payload (`0x21` Feedback,
/// `0x25` Weapon, or `0x26` Vibration with `frequency_hz` at byte 9).
pub(super) fn encode_multi_position(mode: u8, strengths: [u8; 10], frequency_hz: u8) -> Trigger {
    let mut effect = [0u8; 11];
    let mut mask = 0u16;
    let mut packed = 0u32;
    for (zone, &strength) in strengths.iter().enumerate() {
        if strength == 0 {
            continue;
        }
        mask |= 1u16 << zone;
        let force = u32::from(strength.min(8) - 1);
        packed |= force << (3 * zone);
    }
    if mask == 0 {
        return effect_off();
    }
    effect[0] = mode;
    effect[1] = (mask & 0xFF) as u8;
    effect[2] = ((mask >> 8) & 0x03) as u8;
    effect[3..7].copy_from_slice(&packed.to_le_bytes());
    effect[9] = frequency_hz;
    effect
}

/// Sony's uniform zone-bitmask form across all 10 zones (`force` in `0..=7`).
fn zone_effect(mode: u8, force: u8, frequency: u8) -> Trigger {
    let mut effect = [0u8; 11];
    effect[0] = mode;
    effect[1] = 0xFF; // zones 0..7
    effect[2] = 0x03; // zones 8..9
    let force = u32::from(force.min(7));
    let mut bits = 0u32;
    for zone in 0..10 {
        bits |= force << (3 * zone);
    }
    effect[3..7].copy_from_slice(&bits.to_le_bytes());
    effect[9] = frequency;
    effect
}

static HOOKED: std::sync::Mutex<Triggers> = std::sync::Mutex::new(Triggers {
    left: [0; 11],
    right: [0; 11],
});

fn lock_triggers(slot: &'static std::sync::Mutex<Triggers>) -> Triggers {
    *slot
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}

/// Whose strength one of the menu's rows sets.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum TriggerRow {
    Both,
    L2,
    R2,
}

/// The strengths as they are now, by [`TriggerRow`]: an [`Intensity`] and one, or nought for "as both".
static STRENGTHS: std::sync::LazyLock<[std::sync::atomic::AtomicU8; 3]> = std::sync::LazyLock::new(|| {
    let word = |name, words: &[&'static str]| strength_of(darner_core::switch::word(name, words));
    const SIDE: &[&str] = &["same", "strong", "medium", "weak", "off"];
    [
        word("DARNER_DS_TRIGGER_STRENGTH", &SIDE[1..]).max(1),
        word("DARNER_DS_TRIGGER_STRENGTH_LEFT", SIDE),
        word("DARNER_DS_TRIGGER_STRENGTH_RIGHT", SIDE),
    ]
    .map(std::sync::atomic::AtomicU8::new)
});

fn strength_of(word: Option<&str>) -> u8 {
    word.filter(|word| !word.eq_ignore_ascii_case("same")).map_or(0, |word| Intensity::parse(Some(word)) as u8 + 1)
}

/// How strong a DualSense's trigger effects are from now on: `strong`, `medium`, `weak`, `off`, and `same` (as both) for one of them. At the
/// start `DARNER_DS_TRIGGER_STRENGTH`, `_LEFT` (L2) and `_RIGHT` (R2) say so.
pub fn set_trigger_strength(row: TriggerRow, word: &str) {
    let strength = strength_of(Some(word));
    let strength = if row == TriggerRow::Both { strength.max(1) } else { strength };
    STRENGTHS[row as usize].store(strength, std::sync::atomic::Ordering::Relaxed);
}

fn side_intensity(row: TriggerRow) -> Intensity {
    let [both, own] = [TriggerRow::Both, row].map(|row| STRENGTHS[row as usize].load(std::sync::atomic::Ordering::Relaxed));
    match if own == 0 { both } else { own } {
        2 => Intensity::Medium,
        3 => Intensity::Weak,
        4 => Intensity::Off,
        _ => Intensity::Strong,
    }
}

/// The effects to send: the title's own (from the hook), scaled by
/// [`set_trigger_strength`]. None while another program's window is in front.
pub(super) fn triggers() -> Triggers {
    if RELEASING.load(std::sync::atomic::Ordering::Acquire)
        || !crate::frame::focused()
        || !crate::Feedback::current().enabled()
        || !enabled()
    {
        return Triggers::default();
    }
    // Debug sanity modes (`DARNER_DS_TRIGGERS=2` test, `3` demo) bypass intensity
    // scaling so hardware checks stay deterministic even when strength is Off.
    match trigger_setting() {
        TriggerSetting::Test => return test_effect(),
        TriggerSetting::Demo => return title_demo_effect(),
        _ => {}
    }
    let raw = lock_triggers(&HOOKED);
    Triggers {
        left: crate::ps5_trigger::scale_encoded(raw.left, side_intensity(TriggerRow::L2)),
        right: crate::ps5_trigger::scale_encoded(raw.right, side_intensity(TriggerRow::R2)),
    }
}

/// Resolves the hardware report triggers from the previous sent state and the
/// newly desired state: if a previously active trigger (`mode != 0 && mode != 0x05`)
/// drops to zero, emit `effect_off()` (`0x05`) so the hardware releases it.
pub(super) fn resolve_trigger_transition(sent: Triggers, wanted: Triggers) -> Triggers {
    let transition = |prev: Trigger, next: Trigger| -> Trigger {
        if next[0] != 0 {
            next
        } else if prev[0] != 0 && prev[0] != 0x05 {
            effect_off()
        } else {
            [0u8; 11]
        }
    };
    Triggers {
        left: transition(sent.left, wanted.left),
        right: transition(sent.right, wanted.right),
    }
}

/// Where the title's `pad` class apply lives in the 1.0.2.1 image, and the
/// vtable slot that holds it (also the base vtable's slot 22).
const APPLY_RVA: usize = 0xc16250;
const APPLY_SLOT_RVA: usize = 0x65f1cf0;
/// Upper bound on the mapped image, for validating pointers the title passes.
const IMAGE_MAX: usize = 0xb06c200;

/// The light bar colour the title's own effects asked for last (target 4 of
/// its effect objects: type 1 sets the colour from the bytes at +0x10, type 2
/// puts the default back), as the PS5 build shows it (police lights and the
/// like). From lobomfz/VIctory-xmem#273 (`pad_effects.rs`). `None`: the pad's
/// own colour, or `DARNER_DS_LIGHTBAR`'s.
static TITLE_LIGHTBAR: std::sync::Mutex<Option<[u8; 3]>> = std::sync::Mutex::new(None);

/// The light bar to show: `DARNER_DS_LIGHTBAR`'s, else the title's live PS5
/// light bar colour.
pub(super) fn lightbar() -> Option<[u8; 3]> {
    configured_lightbar().or_else(|| {
        *TITLE_LIGHTBAR
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner)
    })
}

/// The colour the PS5 build puts back with a type 2 effect on the light bar.
const LIGHTBAR_DEFAULT: [u8; 3] = [0, 0, 0x40];

/// Points the title's pad apply at [`apply_hook`], which forwards the effects
/// it builds and then runs the original, and installs the PS5 R2 vehicle notch
/// and rumble curve (ported from larpcity/larp #1525/#1380/#1672). Placed unless `DARNER_DS_TRIGGERS=0` (or `DARNER_DUALSENSE=0`
/// in auto mode), and only when the slot still holds the expected function.
/// Hooks activate automatically when a PlayStation pad is present at startup or
/// connects later, leaving Xbox controllers untouched while none is connected.
///
/// # Safety
/// `base` is where the title's image of `size` bytes is mapped, and none of its code runs yet.
pub(super) unsafe fn install_hook(base: usize, size: usize) {
    use std::sync::atomic::Ordering;

    CONNECTED_NOW.store(present(), Ordering::Release);
    if !hooks_enabled() {
        tracing::debug!("adaptive triggers: disabled (DARNER_DS_TRIGGERS=0 or DARNER_DUALSENSE=0)");
        return;
    }
    let active = enabled();
    let original = base + APPLY_RVA;
    let ours = apply_hook as *const () as usize;
    ORIGINAL.store(original, Ordering::Release);
    // SAFETY: the slot is in the mapped image's read-only data; the original is known before it is replaced.
    let placed = unsafe { darner_loader::patch(base + APPLY_SLOT_RVA, &original.to_le_bytes(), &ours.to_le_bytes()) };
    if let Err(error) = placed {
        tracing::warn!(%error, "adaptive triggers: none, the pad apply slot is not as expected");
        return;
    }
    if active {
        tracing::info!("adaptive triggers: forwarding the title's DualSense effects");
    } else {
        tracing::info!(
            "adaptive triggers: hooks ready in standby (will activate automatically when a PlayStation pad connects; DARNER_DS_TRIGGERS=0 disables)"
        );
    }
    // SAFETY: `base` is the mapped title image (`size` bytes) and title
    // code is not running yet.
    unsafe {
        darner_loader::vehicle_notch::install(base, size, false, active);
        darner_loader::ps5_rumble::install(base, size, active);
    }
}

static ORIGINAL: std::sync::atomic::AtomicUsize = std::sync::atomic::AtomicUsize::new(0);

unsafe extern "system" fn apply_hook(
    pad: *mut std::ffi::c_void,
    list: *const std::ffi::c_void,
) -> u8 {
    use std::sync::atomic::Ordering;
    darner_loader::vehicle_notch::set_pad(pad as usize);
    let original = ORIGINAL.load(Ordering::Acquire);
    if original == 0 {
        return 0;
    }
    // SAFETY: the slot held this function until [`install_hook`] replaced it.
    let apply: unsafe extern "system" fn(*mut std::ffi::c_void, *const std::ffi::c_void) -> u8 =
        unsafe { std::mem::transmute(original) };
    // SAFETY: forwarded from the title's call.
    let result = unsafe { apply(pad, list) };
    if enabled()
        && !RELEASING.load(Ordering::Acquire)
    {
        let base = original - APPLY_RVA;
        // SAFETY: the list is the title's, and `capture` checks every pointer.
        unsafe { capture(base, list) };
    }
    result
}

/// Reads the effect objects the title built and keeps the last one of each
/// trigger. The list is `{ pointer, count }` at `list`.
unsafe fn capture(base: usize, list: *const std::ffi::c_void) {
    // The title sends an effect when it changes, not every frame: a trigger
    // keeps its effect until the title sends another or releases it.
    if list.is_null() {
        return;
    }
    // SAFETY: the title passes this layout.
    let objects =
        unsafe { std::ptr::read_unaligned(list.cast::<*const *const std::ffi::c_void>()) };
    let count = unsafe { std::ptr::read_unaligned((list as *const u8).add(8).cast::<u32>()) };
    if objects.is_null() || count == 0 || count > 64 {
        return;
    }
    let in_image = |address: usize, size: usize| {
        address >= base && address.saturating_add(size) <= base.saturating_add(IMAGE_MAX)
    };
    let feedback = crate::Feedback::current();
    let mut found = lock_triggers(&HOOKED);
    for index in 0..count as usize {
        // SAFETY: checked pointer array.
        let object = unsafe { std::ptr::read_unaligned(objects.add(index)) };
        // The objects are heap allocations; only their vtable and getter
        // have to be in the title image.
        if object.is_null() {
            continue;
        }
        // SAFETY: the object starts with its vtable.
        let vtable = unsafe { std::ptr::read_unaligned(object.cast::<usize>()) };
        if !in_image(vtable, 16) {
            continue;
        }
        // SAFETY: the type getter is the object's second vtable method.
        let getter = unsafe { std::ptr::read_unaligned((vtable as *const usize).add(1)) };
        if !in_image(getter, 1) {
            continue;
        }
        let getter: unsafe extern "system" fn(*const std::ffi::c_void) -> i32 =
            unsafe { std::mem::transmute(getter) };
        // SAFETY: a method of this object's vtable.
        let ty = unsafe { getter(object) };
        // SAFETY: the object has its target at +8 and its values from +0x10.
        let target = unsafe { std::ptr::read_unaligned((object as *const u8).add(8).cast::<u32>()) };
        let values = unsafe { std::ptr::read_unaligned((object as *const u8).add(0x10).cast::<[u8; 16]>()) };
        // Targets: 0 and 1 the rumble motors (they reach the pad as rumble
        // already), 2 L2, 3 R2, 4 the light bar (lobomfz/VIctory-xmem#273).
        if target == 4 {
            let colour = match ty {
                1 => Some([values[0], values[1], values[2]]),
                2 => Some(LIGHTBAR_DEFAULT),
                _ => None,
            };
            if let Some(colour) = colour {
                *TITLE_LIGHTBAR
                    .lock()
                    .unwrap_or_else(std::sync::PoisonError::into_inner) = Some(colour);
            }
            continue;
        }
        let slot = match target {
            2 => &mut found.left,
            3 => &mut found.right,
            _ => continue,
        };
        let Some(effect) = crate::ps5_trigger::decode(ty, &values) else {
            continue;
        };
        // A release is no effect: the pad loop sends the pad its release.
        let bytes = crate::ps5_trigger::encode(effect);
        *slot = if bytes[0] == 0x05 { [0; 11] } else { bytes };
    }
    keep(feedback, found);
}

/// These are the triggers' effects from now on, unless the player muted
/// them since they were asked for at the strength `feedback`.
pub(super) fn keep(feedback: crate::Feedback, effects: Triggers) {
    let mut hooked = HOOKED
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner);
    if feedback.allows() {
        *hooked = effects;
    }
}

/// The D-pad hat (low nibble of the first button byte): 0 up, clockwise in
/// eighths, 8 and above centred.
fn hat(value: u8) -> u32 {
    match value & 0xF {
        0 => UP,
        1 => UP | RIGHT,
        2 => RIGHT,
        3 => RIGHT | DOWN,
        4 => DOWN,
        5 => DOWN | LEFT,
        6 => LEFT,
        7 => LEFT | UP,
        _ => 0,
    }
}

/// Face buttons in the first button byte, the rest in the second and third
/// (the PS button and the mute button have no console pad button). Both pads
/// lay the three bytes out alike; the DualShock 4's Share is the
/// DualSense's Create.
const BUTTONS: [(usize, u8, u32); 11] = [
    (0, 0x10, X), // square
    (0, 0x20, A), // cross
    (0, 0x40, B), // circle
    (0, 0x80, Y), // triangle
    (1, 0x01, LEFT_SHOULDER),
    (1, 0x02, RIGHT_SHOULDER),
    (1, 0x10, CREATE), // create: not the game's View (`crate::hotkeys`)
    (1, 0x20, MENU), // options
    (1, 0x40, LEFT_STICK),
    (1, 0x80, RIGHT_STICK),
    (2, 0x02, VIEW | TOUCHPAD), // touchpad click
];

/// The buttons in the third button byte that no console pad has. The PS button on both pads; on the DualSense's full reports also mute and a
/// DualSense Edge's Fn (0x10 left, 0x20 right) and back buttons (0x40 left, 0x80 right), which a plain DualSense leaves at 0. The other reports count
/// in the byte's upper six bits.
fn extra_buttons(pad: Sony, report_id: u8, bluetooth: bool, byte: u8) -> u32 {
    let full = matches!((pad, report_id, bluetooth), (Sony::DualSense, 0x01, false) | (Sony::DualSense, 0x31, true));
    let known = [(0x01, GUIDE), (0x04, MISC), (0x10, PADDLE_L2), (0x20, PADDLE_R2), (0x40, PADDLE_L1), (0x80, PADDLE_R1)];
    let there = &known[..if full { known.len() } else { 1 }];
    there.iter().filter(|(mask, _)| byte & mask != 0).fold(0, |all, (_, bit)| all | bit)
}

/// Offsets of `(sticks, triggers, buttons)` inside a Sony HID input report.
fn report_offsets(pad: Sony, report_id: u8, bluetooth: bool) -> Option<(usize, usize, usize)> {
    match (pad, report_id, bluetooth) {
        (Sony::DualSense, 0x01, false) => Some((1, 5, 8)),
        (Sony::DualSense, 0x31, true) => Some((2, 6, 9)),
        (Sony::DualSense, 0x01, true) => Some((1, 8, 5)),
        (Sony::DualShock4, 0x01, _) => Some((1, 8, 5)),
        (Sony::DualShock4, 0x11, _) => Some((3, 10, 7)),
        _ => None,
    }
}

/// Raw `(create_or_share_held, touchpad_click_held)` bits for a Sony HID report.
fn raw_clicks(pad: Sony, report: &[u8], bluetooth: bool) -> (bool, bool) {
    let Some(&report_id) = report.first() else {
        return (false, false);
    };
    let Some((_, _, buttons)) = report_offsets(pad, report_id, bluetooth) else {
        return (false, false);
    };
    if report.len() < buttons + 3 {
        return (false, false);
    }
    let bytes = &report[buttons..buttons + 3];
    (bytes[1] & 0x10 != 0, bytes[2] & 0x02 != 0)
}

/// Applies a split-click right-half override (`VIEW` -> `MENU`) while keeping
/// `VIEW` set if Create/Share is held simultaneously and gives it too.
fn apply_split_click(state: &mut PadState, create_held: bool) {
    if !create_held {
        state.buttons &= !VIEW;
    }
    state.buttons |= MENU;
}

/// A stick byte (0 to 255, the hardware's centre 128) as -1 to 1 with the
/// centre exactly 0: 128 steps below it, 127 above. Centred on 127.5
/// instead, a stick at rest read +1/255 on every axis. Not a calibration
/// and no dead zone: the ends still reach -1 and 1. (Tequila v0.3.0,
/// 49973e7, GPL-3.0.)
fn stick_axis(v: u8) -> f32 {
    let from_centre = f32::from(v) - 128.0;
    (from_centre / if v < 128 { 128.0 } else { 127.0 }).clamp(-1.0, 1.0)
}

/// Whether the mute button is held, from one input report; `None` from a
/// report that does not say.
fn mute_held(pad: Sony, report: &[u8], bluetooth: bool) -> Option<bool> {
    let at = match (pad, report.first()?, bluetooth) {
        (Sony::DualSense, 0x01, false) => 10,
        (Sony::DualSense, 0x31, true) => 11,
        _ => return None,
    };
    report.get(at).map(|buttons| buttons & 0x04 != 0)
}

/// Whether headphones are in the pad's jack, from one input report (the
/// second status byte's bit 0, as Linux's `hid-playstation` reads it); `None`
/// from a report that does not say.
fn headphones(pad: Sony, report: &[u8], bluetooth: bool) -> Option<bool> {
    let at = match (pad, report.first()?, bluetooth) {
        (Sony::DualSense, 0x01, false) => 54,
        (Sony::DualSense, 0x31, true) => 55,
        _ => return None,
    };
    report.get(at).map(|status| status & 1 != 0)
}

/// The pad in one input report, `None` for a report of another kind.
/// `bluetooth`: the pad is connected over Bluetooth, where the DualSense's
/// full report is 0x31 (one byte further in) and 0x01 is the short report
/// the pad sends before it was asked for the full one. The DualShock 4's
/// 0x01 is the same report over USB and Bluetooth (buttons before the
/// triggers, as in the DualSense's short one), and its full Bluetooth report
/// 0x11 is that two bytes further in; 0x11 is never a USB report, so it
/// needs no transport.
pub(super) fn parse(pad: Sony, report: &[u8], bluetooth: bool) -> Option<PadState> {
    // Offsets of the sticks (LX LY RX RY), the triggers (L2 R2) and the
    // three button bytes.
    let (sticks, triggers, buttons) = report_offsets(pad, *report.first()?, bluetooth)?;
    if report.len() < sticks + 4 || report.len() < triggers + 2 || report.len() < buttons + 3 {
        return None;
    }
    let bytes = &report[buttons..buttons + 3];
    // 0 to 255 with 128 centred; down is positive on the pad, up here.
    let axis = stick_axis;
    let mut pressed = BUTTONS.iter().filter(|&&(byte, mask, _)| bytes[byte] & mask != 0).fold(hat(bytes[0]), |all, &(_, _, bit)| all | bit);
    if pressed & CREATE != 0 && create_is_select() {
        pressed |= VIEW;
    }
    Some(PadState {
        buttons: pressed | extra_buttons(pad, report[0], bluetooth, bytes[2]),
        left_trigger: f32::from(report[triggers]) / 255.0,
        right_trigger: f32::from(report[triggers + 1]) / 255.0,
        left_x: axis(report[sticks]),
        left_y: -axis(report[sticks + 1]),
        right_x: axis(report[sticks + 2]),
        right_y: -axis(report[sticks + 3]),
    })
}

/// The Bluetooth address in a pairing feature report (0x09, the address at
/// 1..7 on both transports), `None` when it is too short or all zeros.
fn mac(pairing: &[u8]) -> Option<[u8; 6]> {
    let mac: [u8; 6] = pairing.get(1..7)?.try_into().ok()?;
    (mac != [0; 6]).then_some(mac)
}

/// The Bluetooth address in the serial number Windows gives a Bluetooth HID
/// device (twelve hex digits, the first byte first as the address is
/// written; separators allowed), in the pairing report's order (last byte
/// first), `None` for anything else. A DualShock 4 on Bluetooth has no
/// pairing report to ask, and without the address its USB twin is not
/// recognised: only that is lost when this reads nothing.
fn serial_mac(serial: &str) -> Option<[u8; 6]> {
    let digits: Vec<u8> = serial
        .bytes()
        .filter(|c| !matches!(c, b':' | b'-'))
        .map(|c| char::from(c).to_digit(16).map(|d| d as u8))
        .collect::<Option<_>>()?;
    if digits.len() != 12 {
        return None;
    }
    let mut mac = [0u8; 6];
    // Last byte first.
    for (byte, pair) in mac.iter_mut().rev().zip(digits.chunks(2)) {
        *byte = pair[0] << 4 | pair[1];
    }
    (mac != [0; 6]).then_some(mac)
}

/// The DualShock 4 adapter's report while no pad is paired with it: bit 2
/// of byte 31 of its 64-byte USB report, which a pad (wired or through the
/// adapter) leaves clear (as Linux's `hid-sony` reads it).
fn dongle_empty(report: &[u8]) -> bool {
    report.len() >= 64 && report[0] == 0x01 && report[31] & 0x04 != 0
}

/// CRC-32 (IEEE) as Sony's Bluetooth output reports carry it.
fn crc32(parts: &[&[u8]]) -> u32 {
    let mut crc = !0u32;
    for byte in parts.iter().flat_map(|p| p.iter()) {
        crc ^= u32::from(*byte);
        for _ in 0..8 {
            crc = (crc >> 1) ^ (0xEDB8_8320 & (crc & 1).wrapping_neg());
        }
    }
    !crc
}

/// The output report that sets the motors (`low` the left, heavy one;
/// `high` the right, light one) and, on a DualSense, the adaptive-trigger
/// effects in `triggers`. Over Bluetooth the report is 78 bytes ending in
/// its CRC (seeded with 0xA2, the HID output header). Windows takes a write
/// as long as the device's longest output report (`length`, 547 bytes for
/// these pads over Bluetooth), so the report is padded with zeros to that
/// after the CRC, which stays at 74.
#[cfg(test)]
pub(super) fn rumble_report(
    pad: Sony,
    bluetooth: bool,
    length: usize,
    low: u16,
    high: u16,
    triggers: Triggers,
) -> Vec<u8> {
    rumble_report_with_lightbar(pad, bluetooth, length, low, high, triggers, None)
}

pub(super) fn rumble_report_with_lightbar(
    pad: Sony,
    bluetooth: bool,
    length: usize,
    low: u16,
    high: u16,
    triggers: Triggers,
    lightbar: Option<[u8; 3]>,
) -> Vec<u8> {
    let (low, high) = ((low >> 8) as u8, (high >> 8) as u8);
    let min_usb = if pad == Sony::DualSense && lightbar.is_some() {
        48
    } else {
        32
    };
    let mut r = vec![0u8; if bluetooth { 78 } else { length.max(min_usb) }];
    // Where the part both transports share (flags, then the motors) starts.
    let common = match (pad, bluetooth) {
        (Sony::DualSense, false) => {
            r[0] = 0x02;
            1
        }
        (Sony::DualSense, true) => {
            r[0] = 0x31;
            r[1] = 0x00; // sequence 0
            r[2] = 0x10; // the tag Sony's driver sends
            3
        }
        (Sony::DualShock4, false) => {
            r[0] = 0x05;
            1
        }
        (Sony::DualShock4, true) => {
            r[0] = 0x11;
            r[1] = 0xC0; // a HID report, with a CRC
            3
        }
    };
    // DualSense: compatible vibration and haptics select, plus the triggers
    // that carry an effect. DualShock 4: motors, plus RGB light bar when set.
    // On a cable neither of the first two while the motors rest: they take the
    // actuators from the sound that plays on them ([`crate::haptics`]), so a
    // report about the light bar alone would end the haptics, and without them
    // the motors stop as well (SDL sends the same).
    r[common] = match pad {
        Sony::DualSense if !bluetooth && (low, high) == (0, 0) => 0x00,
        Sony::DualSense => 0x03,
        Sony::DualShock4 => 0x01,
    };
    let motors = match pad {
        Sony::DualSense => common + 2,
        Sony::DualShock4 => common + 3,
    };
    r[motors] = high;
    r[motors + 1] = low;
    match pad {
        Sony::DualSense => {
            if triggers.right[0] != 0 {
                r[common] |= 0x04;
                r[common + 10..common + 21].copy_from_slice(&triggers.right);
            }
            if triggers.left[0] != 0 {
                r[common] |= 0x08;
                r[common + 21..common + 32].copy_from_slice(&triggers.left);
            }
            if let Some([red, green, blue]) = lightbar
                && r.len() > common + 46
            {
                // DS_OUTPUT_VALID_FLAG1_LIGHTBAR_CONTROL_ENABLE (0x04)
                r[common + 1] |= 0x04;
                r[common + 38] |= 0x02; // lightbar setup enable
                r[common + 41] = 0x02; // enable LEDs immediately
                r[common + 44] = red;
                r[common + 45] = green;
                r[common + 46] = blue;
            }
        }
        Sony::DualShock4 => {
            if let Some([red, green, blue]) = lightbar
                && r.len() > common + 7
            {
                // DS4_OUTPUT_VALID_FLAG0_LED (0x02): RGB at common+5..=common+7
                // (USB bytes 6..=8, Bluetooth bytes 8..=10).
                r[common] |= 0x02;
                r[common + 5] = red;
                r[common + 6] = green;
                r[common + 7] = blue;
            }
        }
    }
    if bluetooth {
        let crc = crc32(&[&[0xA2], &r[..74]]);
        r[74..].copy_from_slice(&crc.to_le_bytes());
        r.resize(length.max(78), 0);
    }
    r
}

/// Builds the shutdown output report sent when the game exits: stops both
/// rumble motors, explicitly releases both DualSense adaptive triggers (`0x05`),
/// and optionally restores the default light bar colour if the title changed it.
pub(super) fn release_report(
    pad: Sony,
    bluetooth: bool,
    length: usize,
    reset_lightbar: bool,
) -> Vec<u8> {
    rumble_report_with_lightbar(
        pad,
        bluetooth,
        length,
        0,
        0,
        Triggers {
            left: effect_off(),
            right: effect_off(),
        },
        reset_lightbar.then_some(LIGHTBAR_DEFAULT),
    )
}

/// What a DualSense's audio needs of its reports.
#[derive(Clone, Copy, PartialEq, Eq)]
struct PadAudio {
    speaker: Audio,
    /// The speaker's volume, part of the report only while it plays.
    volume: u8,
    /// The mute button's light; `None` leaves it alone.
    mute_light: Option<bool>,
}

impl PadAudio {
    /// With the speaker's volume as chosen. While the speaker does not play a
    /// change of it is no change of the report.
    fn new(speaker: Audio, mute_light: Option<bool>) -> Self {
        let volume = match speaker {
            Audio::Speaker => crate::speaker::volume(),
            _ => crate::speaker::SPEAKER_VOLUME,
        };
        Self { speaker, volume, mute_light }
    }

    /// The pad's, `before` being what it was, after a report of this that may
    /// not have arrived: the speaker is given back and the light put out
    /// until a report that does so goes out.
    fn unconfirmed(self, before: Self) -> Self {
        Self {
            speaker: if self.speaker == Audio::Speaker { Audio::Speaker } else { before.speaker },
            mute_light: if before.mute_light == Some(true) { before.mute_light } else { self.mute_light },
            ..self
        }
    }
}

/// Puts `audio` into a DualSense's `report`; any other pad's stays as it is.
/// `still`: the report has the motors at rest.
fn set_audio(pad: Sony, bluetooth: bool, report: &mut [u8], audio: PadAudio, still: bool) {
    if pad != Sony::DualSense {
        return;
    }
    let e = &mut report[if bluetooth { 3 } else { 1 }..];
    crate::speaker::set_report(e, audio.speaker, audio.volume);
    if audio.speaker == Audio::Speaker {
        if still {
            // "Haptics select" clear, over Bluetooth too: set, the pad plays the
            // motors' bytes in place of the haptics' sound, so a report that only
            // turns the speaker on would end the haptics.
            e[0] &= !0x02;
        }
        if e.len() > 37 {
            // The speaker's preamp, and the bit without which the pad turns
            // its speaker down.
            e[1] |= 0x80;
            e[7] |= 0x08;
            e[37] = 0x02;
        }
    }
    if let Some(lit) = audio.mute_light {
        // Linux's DS_OUTPUT_VALID_FLAG1_MIC_MUTE_LED_CONTROL_ENABLE.
        e[1] |= 0x01;
        e[8] = u8::from(lit);
    }
    if bluetooth {
        let crc = crc32(&[&[0xA2], &report[..74]]);
        report[74..78].copy_from_slice(&crc.to_le_bytes());
    }
}

/// What one output report tells a pad.
#[derive(Clone, Copy, PartialEq)]
struct Output {
    motors: (u16, u16),
    triggers: Triggers,
    lightbar: Option<[u8; 3]>,
    audio: PadAudio,
}

/// What a reader knows of what its pad was told. A report that does not go out
/// may still have arrived, or in part, so the pad is then taken to have begun
/// what the report was to begin, and not to have ended what it was to end; and
/// it is told again until it takes one.
struct Told {
    pad: Output,
    /// The last report, whether or not it went out.
    tried: Output,
    /// When that one failed, and how many have since one went out.
    failed: Option<std::time::Instant>,
    fails: u32,
    /// Whether the pad has confirmed that its speaker is on: by the last
    /// whole report. One that failed to turn it on changes nothing of that;
    /// one that failed to turn it off may have.
    speaker_on: bool,
}

impl Told {
    /// The wait before the same is told again: twice as long after each
    /// failure, up to [`Self::LONGEST`]. It may be what stops the motors.
    const AGAIN: std::time::Duration = std::time::Duration::from_millis(100);
    const LONGEST: std::time::Duration = std::time::Duration::from_secs(1);

    fn new(pad: Output) -> Told {
        Told { pad, tried: pad, failed: None, fails: 0, speaker_on: false }
    }

    /// Whether `next` is to be sent.
    fn due(&self, next: &Output, now: std::time::Instant) -> bool {
        let wait = (Self::AGAIN * (1 << self.fails.saturating_sub(1).min(5))).min(Self::LONGEST);
        *next != self.tried || self.failed.is_some_and(|at| now.saturating_duration_since(at) >= wait)
    }

    /// The report that tells `next`.
    fn report(&self, pad: Sony, bluetooth: bool, length: usize, next: &Output) -> Vec<u8> {
        let triggers = resolve_trigger_transition(self.pad.triggers, next.triggers);
        let mut report =
            rumble_report_with_lightbar(pad, bluetooth, length, next.motors.0, next.motors.1, triggers, next.lightbar);
        set_audio(pad, bluetooth, &mut report, next.audio, next.motors == (0, 0));
        report
    }

    /// The report for `next` went out whole, or not.
    fn sent(&mut self, next: Output, went: bool, now: std::time::Instant) {
        self.tried = next;
        self.failed = (!went).then_some(now);
        self.fails = if went { 0 } else { self.fails.saturating_add(1) };
        let on = next.audio.speaker == Audio::Speaker;
        self.speaker_on = on && (went || self.speaker_on);
        if went {
            self.pad = next;
            return;
        }
        let trigger = |before: Trigger, next: Trigger| if matches!(next[0], 0 | 0x05) { before } else { next };
        self.pad = Output {
            motors: next.motors,
            triggers: Triggers {
                left: trigger(self.pad.triggers.left, next.triggers.left),
                right: trigger(self.pad.triggers.right, next.triggers.right),
            },
            lightbar: next.lightbar.or(self.pad.lightbar),
            audio: next.audio.unconfirmed(self.pad.audio),
        };
    }
}

pub(super) use host::{pads_into, rumble, stop_rumble};
pub(super) use host::hid_paths;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Mode {
    Off,
    Auto,
    Both,
    Native,
}

fn parse_dualsense_mode(raw: Option<&str>) -> Mode {
    let Some(val) = raw.map(str::trim) else {
        return Mode::Auto;
    };
    if val == "0"
        || val.eq_ignore_ascii_case("off")
        || val.eq_ignore_ascii_case("false")
        || val.eq_ignore_ascii_case("no")
    {
        return Mode::Off;
    }
    if val == "1" {
        return Mode::Both;
    }
    if val.eq_ignore_ascii_case("native") {
        return Mode::Native;
    }
    Mode::Auto
}

/// `DARNER_DUALSENSE`, named before the DualShock 4 was read and kept for
/// both: 0 disables HID, 1 combines it with host pads, native prefers
/// reporting HID pads exclusively. Auto allows HID beside idle host pads
/// and defers to nearby host button and trigger changes.
pub(super) fn mode() -> Mode {
    static MODE: std::sync::LazyLock<Mode> = std::sync::LazyLock::new(|| {
        parse_dualsense_mode(std::env::var("DARNER_DUALSENSE").ok().as_deref())
    });
    *MODE
}

/// Whether a PlayStation pad (DualSense, DualSense Edge or DualShock 4) is
/// connected, read from the HID device paths alone, without opening one:
/// the prompts begin as PlayStation's when it is (unless `DARNER_PROMPTS=xbox`).
/// None with `DARNER_DUALSENSE=0`, which reads no PlayStation pad.
pub(super) fn present() -> bool {
    mode() != Mode::Off && hid_paths().iter().any(|path| in_path(&String::from_utf16_lossy(path)).is_some())
}

/// The PlayStation pad a HID device path names by its vendor and product
/// id: `vid_054c&pid_0ce6` on USB, `vid&0002054c_pid&0ce6` on Bluetooth.
pub(super) fn in_path(path: &str) -> Option<Sony> {
    let path = path.to_ascii_lowercase();
    let hex = |key: &str| -> Option<u16> {
        let at = path.find(key)? + key.len();
        u16::from_str_radix(path.get(at..at + 4)?, 16).ok()
    };
    let vendor = hex("vid_").or_else(|| hex("vid&0002"))?;
    let product = hex("pid_").or_else(|| hex("pid&"))?;
    Sony::of(vendor, product)
}

mod host {
    use std::sync::atomic::{AtomicU64, Ordering};
    use std::sync::{Condvar, LazyLock, Mutex, PoisonError};
    use std::time::{Duration, Instant};

    use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
        DIGCF_DEVICEINTERFACE, DIGCF_PRESENT, SP_DEVICE_INTERFACE_DATA,
        SP_DEVICE_INTERFACE_DETAIL_DATA_W, SP_DEVINFO_DATA, SetupDiCreateDeviceInfoList,
        SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInfo, SetupDiEnumDeviceInterfaces,
        SetupDiGetClassDevsW, SetupDiGetDeviceInterfaceDetailW, SetupDiGetDevicePropertyW,
        SetupDiOpenDeviceInterfaceW,
    };
    use windows_sys::Win32::Devices::HumanInterfaceDevice::{
        HIDD_ATTRIBUTES, HIDP_CAPS, HIDP_STATUS_SUCCESS, HidD_FreePreparsedData,
        HidD_GetAttributes, HidD_GetFeature, HidD_GetHidGuid, HidD_GetPreparsedData,
        HidD_GetSerialNumberString, HidP_GetCaps,
    };
    use windows_sys::Win32::Devices::Properties::{DEVPKEY_Device_ContainerId, DEVPROP_TYPE_GUID};
    use windows_sys::Win32::Foundation::{
        CloseHandle, ERROR_IO_INCOMPLETE, ERROR_IO_PENDING, GENERIC_READ, GENERIC_WRITE, GetLastError, HANDLE,
        INVALID_HANDLE_VALUE, WAIT_TIMEOUT,
    };
    use windows_sys::Win32::Storage::FileSystem::{
        CreateFileW, FILE_FLAG_OVERLAPPED, FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
        ReadFile, WriteFile,
    };
    use windows_sys::Win32::System::IO::{
        CancelIoEx, GetOverlappedResult, GetOverlappedResultEx, OVERLAPPED,
    };
    use windows_sys::Win32::System::Threading::CreateEventW;

    use darner_sound::controller::Container;

    use crate::feedback::Motors;
    use crate::speaker;
    use crate::taps::Taps;
    use super::{
        Audio, CONNECTED_NOW, DONGLE, Output, PadAudio, PadState, RELEASING, SONY, Sony, Told, Triggers,
        apply_split_click, clear_effects, dongle_empty, effect_off, enabled, headphones, lightbar, mac,
        mute_held, parse, raw_clicks, release_report, rumble_report_with_lightbar, serial_mac, set_audio,
        sync_active_hooks, triggers,
    };

    /// How often to look for newly connected pads.
    const SCAN: Duration = Duration::from_secs(2);

    /// A pad in full-report mode sends reports all the time (hundreds a
    /// second); this long without one and we ask it whether it is still
    /// there. Over Bluetooth Windows can keep the device after the pad is
    /// switched off or out of range, and a read then waits for ever.
    const QUIET_MS: u32 = 500;

    /// The longest an output report may take to go out before it is given up.
    const WRITE_MS: u32 = 100;

    struct Pad {
        /// This connection's: a pad that reconnects gets a new one.
        id: u64,
        /// The open HID handle (`HANDLE` as `usize`); valid while listed in [`PADS`].
        handle: usize,
        path: Vec<u16>,
        /// The pad's Bluetooth address, the same over USB and Bluetooth:
        /// one pad seen through both is opened once.
        mac: Option<[u8; 6]>,
        /// A DualSense on a cable, and the physical device it is, where Windows says: its sound output is a part of the same one.
        wired: bool,
        container: Option<Container>,
        /// `None` until the first report, and while the pad is silent.
        state: Option<PadState>,
        /// The presses in the reports since the last frame.
        taps: Taps,
        /// Active virtual D-pad button pulse emitted by a touchpad swipe, merged
        /// on poll until its expiration so it never sticks if HID reports pause.
        touch_pulse: Option<(u32, Instant)>,
        /// The motor speeds (low, high) the title asked for last; the
        /// reader sends them when they change.
        rumble: Motors,
        /// Set by the reader once it leaves the read loop to send its final
        /// exit release report, so a retry cancel cannot abort that write.
        releasing: bool,
    }

    /// The open pads, in the order they were found.
    static PADS: Mutex<Vec<Pad>> = Mutex::new(Vec::new());
    /// Notified whenever a pad reader finishes releasing and leaves [`PADS`].
    static RELEASED: Condvar = Condvar::new();

    fn lock() -> std::sync::MutexGuard<'static, Vec<Pad>> {
        PADS.lock().unwrap_or_else(PoisonError::into_inner)
    }

    /// Paths found to be a pad already open over its other transport, with
    /// its address: not opened again on every scan (two feature reports
    /// and a log line each time) while that pad stays open.
    static TWINS: Mutex<Vec<(Vec<u16>, [u8; 6])>> = Mutex::new(Vec::new());

    /// Microseconds since the first that was asked for, for [`Taps`].
    fn micros(now: Instant) -> u64 {
        static BEGAN: LazyLock<Instant> = LazyLock::new(Instant::now);
        now.saturating_duration_since(*BEGAN).as_micros() as u64
    }

    /// `games`: what is read is the game's ([`crate::frame::is_the_games`]).
    fn fill_states_at(pads: &mut [Pad], now: Instant, games: bool, out: &mut Vec<(u64, PadState)>) {
        out.clear();
        out.extend(pads.iter_mut().filter_map(|pad| {
            let mut state = pad.taps.poll(pad.state?, games, micros(now));
            pad.taps.read(state);
            if let Some((buttons, expires)) = pad.touch_pulse
                && now < expires
            {
                state.buttons |= buttons;
            }
            Some((pad.id, state))
        }));
    }

    fn fill_states(pads: &mut [Pad], out: &mut Vec<(u64, PadState)>) {
        fill_states_at(pads, Instant::now(), crate::frame::is_the_games(), out);
    }

    /// Tells the speaker whose it is: the one DualSense on a cable. With two of them nothing says which the player holds, so it is neither; nor is
    /// it one whose device is not known, as its sound output is not either. With the lock of [`PADS`], so that nobody tells it an older state.
    fn tell_speaker(pads: &[Pad]) {
        let mut wired = pads.iter().filter(|pad| pad.wired);
        let one = wired.next().filter(|_| wired.next().is_none());
        let known = one.and_then(|pad| Some((pad.id, pad.container?)));
        speaker::own(known.map(|(id, _)| id), known.map(|(_, container)| container));
    }

    /// Fills `out` with the open pads' latest states and connection ids, oldest
    /// connection first, without the pads that are silent or yet to report;
    /// the first call starts looking for them.
    pub(in super::super) fn pads_into(out: &mut Vec<(u64, PadState)>) {
        static STARTED: LazyLock<()> = LazyLock::new(|| {
            let looking = std::thread::Builder::new().name("input: PlayStation pads".into()).spawn(|| {
                while !RELEASING.load(Ordering::Acquire) {
                    scan();
                    std::thread::sleep(SCAN);
                }
            });
            if let Err(error) = looking {
                tracing::warn!(%error, "PlayStation pads: not looked for");
            }
        });
        LazyLock::force(&STARTED);
        fill_states(&mut lock(), out)
    }

    /// Asks pad `id` (a connection id from [`pads_into`]) to run its motors at
    /// these speeds; its reader sends them with the next report. A pad that
    /// went away is ignored.
    pub(in super::super) fn rumble(id: u64, request: Motors) {
        if let Some(pad) = lock().iter_mut().find(|pad| pad.id == id) {
            pad.rumble = request;
        }
    }

    /// Stops rumble motors and releases DualSense adaptive triggers (`0x05`) on
    /// every open PlayStation pad before the process exits. Safe
    /// and idempotent when called repeatedly or before the PlayStation HID
    /// backend was ever initialized (does not start the scan thread). Cancels
    /// pending HID reads so each reader writes its release report immediately,
    /// and waits up to 250 ms for the writes to finish.
    pub(in super::super) fn stop_rumble() -> bool {
        RELEASING.store(true, Ordering::Release);
        CONNECTED_NOW.store(false, Ordering::Release);
        sync_active_hooks();
        clear_effects();
        let deadline = Instant::now() + Duration::from_millis(250);
        let mut pads = lock();
        if pads.is_empty() {
            return false;
        }
        let cancel_waiting = |pads: &mut Vec<Pad>| {
            for pad in pads.iter_mut() {
                pad.rumble = Motors::default();
                if !pad.releasing {
                    // SAFETY: `pad.handle` stays open until `read` removes it from `PADS`.
                    unsafe { CancelIoEx(pad.handle as HANDLE, std::ptr::null()) };
                }
            }
        };
        cancel_waiting(&mut pads);
        while !pads.is_empty() {
            let Some(left) = deadline.checked_duration_since(Instant::now()) else {
                break;
            };
            let step = left.min(Duration::from_millis(50));
            let (guard, wait_result) = RELEASED
                .wait_timeout(pads, step)
                .unwrap_or_else(PoisonError::into_inner);
            pads = guard;
            if wait_result.timed_out() && !pads.is_empty() {
                // Covers a reader that entered `ReadFile` just after the first cancel.
                cancel_waiting(&mut pads);
            }
        }
        true
    }

    /// Removes pad `id` from [`PADS`], updates [`CONNECTED_NOW`], wakes any
    /// waiting [`stop_rumble`] call, and deactivates PS5-only hooks when no
    /// PlayStation pad remains connected.
    pub(super) fn on_pad_disconnected(id: u64) {
        let any_open = {
            let mut pads = lock();
            pads.retain(|pad| pad.id != id);
            tell_speaker(&pads);
            let any = !pads.is_empty();
            CONNECTED_NOW.store(any, Ordering::Release);
            RELEASED.notify_all();
            any
        };
        if !any_open {
            sync_active_hooks();
            if !enabled() {
                clear_effects();
            }
        }
    }

    #[cfg(test)]
    pub(super) fn insert_test_pad(id: u64, releasing: bool) {
        insert_test_pad_at(id, releasing, false, None);
    }

    #[cfg(test)]
    pub(super) fn insert_test_pad_at(id: u64, releasing: bool, wired: bool, container: Option<Container>) {
        let mut pads = lock();
        pads.push(Pad {
            id,
            handle: 0,
            path: Vec::new(),
            mac: None,
            wired,
            container,
            state: None,
            taps: Taps::default(),
            touch_pulse: None,
            rumble: crate::Feedback::current().motors(0x8000, 0x4000),
            releasing,
        });
        tell_speaker(&pads);
        drop(pads);
        CONNECTED_NOW.store(true, Ordering::Release);
        sync_active_hooks();
    }

    #[cfg(test)]
    #[test]
    fn fill_states_reuses_capacity_and_skips_silent_pads() {
        let state = PadState {
            buttons: 0x4,
            ..Default::default()
        };
        let pad = |id, state, touch_pulse| Pad {
            id,
            handle: 0,
            path: Vec::new(),
            mac: None,
            wired: false,
            container: None,
            state,
            taps: Taps::default(),
            touch_pulse,
            rumble: Motors::default(),
            releasing: false,
        };
        let t0 = Instant::now();
        let mut pads = [
            pad(1, Some(state), Some((super::UP, t0 + Duration::from_millis(80)))),
            pad(2, None, Some((super::DOWN, t0 + Duration::from_millis(80)))),
        ];
        let mut out = Vec::with_capacity(2);
        out.push((99, PadState::default()));
        let pointer = out.as_ptr();
        let capacity = out.capacity();

        fill_states_at(&mut pads, t0 + Duration::from_millis(20), true, &mut out);
        assert_eq!(
            out,
            [(
                1,
                PadState {
                    buttons: 0x4 | super::UP,
                    ..Default::default()
                }
            )]
        );
        assert_eq!(out.capacity(), capacity);
        assert_eq!(out.as_ptr(), pointer);

        // Once expired, the swipe pulse stops merging automatically even without new HID reports.
        fill_states_at(&mut pads, t0 + Duration::from_millis(80), true, &mut out);
        assert_eq!(out, [(1, state)]);
    }

    #[cfg(test)]
    #[test]
    fn split_click_override_keeps_create_view_bit_when_both_held() {
        let mut only_touchpad = PadState {
            buttons: super::VIEW,
            ..Default::default()
        };
        apply_split_click(&mut only_touchpad, false);
        assert_eq!(only_touchpad.buttons, super::MENU);

        let mut with_create = PadState {
            buttons: super::VIEW,
            ..Default::default()
        };
        apply_split_click(&mut with_create, true);
        assert_eq!(with_create.buttons, super::VIEW | super::MENU);
    }

    /// Windows sizes each report buffer for its top-level HID collection.
    /// The calibration and pairing reports use the same feature buffer; an
    /// output report is written as long as `output`, 0 when the pad
    /// declares none (then it does not rumble).
    struct Reports {
        input: Vec<u8>,
        feature: Vec<u8>,
        output: usize,
    }

    impl Reports {
        fn for_device(handle: HANDLE) -> Option<Self> {
            let mut data = 0;
            // SAFETY: the device is open and the output is writable.
            if !unsafe { HidD_GetPreparsedData(handle, &mut data) } {
                return None;
            }
            let mut caps = HIDP_CAPS::default();
            // SAFETY: `data` was obtained above and is released after its last use.
            let status = unsafe { HidP_GetCaps(data, &mut caps) };
            unsafe { HidD_FreePreparsedData(data) };
            if status != HIDP_STATUS_SUCCESS
                || caps.InputReportByteLength == 0
                || caps.FeatureReportByteLength == 0
            {
                return None;
            }
            Some(Self {
                input: vec![0; usize::from(caps.InputReportByteLength)],
                feature: vec![0; usize::from(caps.FeatureReportByteLength)],
                output: usize::from(caps.OutputReportByteLength),
            })
        }
    }

    /// Feature report `id` into `buffer` (its first byte), `false` when the
    /// pad did not answer. A round trip to the pad, so over Bluetooth it also
    /// tells whether the pad is still there.
    fn feature(handle: HANDLE, id: u8, buffer: &mut [u8]) -> bool {
        buffer.fill(0);
        buffer[0] = id;
        // SAFETY: the buffer is as long as we say.
        unsafe { HidD_GetFeature(handle, buffer.as_mut_ptr().cast(), buffer.len() as u32) }
    }

    /// Asks for the calibration report: it switches a pad on Bluetooth to
    /// full reports (DualSense 0x31, DualShock 4 0x11), again after it
    /// reconnected; over USB it changes nothing. `false` when the pad did
    /// not answer.
    fn full_reports(handle: HANDLE, pad: Sony, buffer: &mut [u8]) -> bool {
        feature(handle, pad.full_reports_feature(), buffer)
    }

    /// The pad's Bluetooth address, `None` when it does not tell: from its
    /// pairing report, or for a DualShock 4 on Bluetooth (no pairing report
    /// there) from the serial number Windows gives the device.
    fn address(handle: HANDLE, pad: Sony, bluetooth: bool, buffer: &mut [u8]) -> Option<[u8; 6]> {
        if pad == Sony::DualShock4 && bluetooth {
            let mut serial = [0u16; 128];
            // SAFETY: the buffer is as long as we say, in bytes.
            let ok = unsafe {
                HidD_GetSerialNumberString(
                    handle,
                    serial.as_mut_ptr().cast(),
                    size_of_val(&serial) as u32,
                )
            };
            let end = serial.iter().position(|&c| c == 0).unwrap_or(serial.len());
            return ok
                .then(|| serial_mac(&String::from_utf16_lossy(&serial[..end])))
                .flatten();
        }
        feature(handle, pad.pairing_feature(), buffer)
            .then(|| mac(buffer))
            .flatten()
    }

    /// Writes one output report, waiting at most [`WRITE_MS`] for it;
    /// `false` when it did not go out (the reader then notices a pad that
    /// went away on its own).
    fn write(handle: HANDLE, event: HANDLE, report: &[u8]) -> bool {
        // SAFETY: plain data; only the event is set.
        let mut overlapped: OVERLAPPED = unsafe { std::mem::zeroed() };
        overlapped.hEvent = event;
        let mut put = 0;
        // SAFETY: the report and `overlapped` outlive the write: every way
        // out below waits for it to end first.
        let started = unsafe {
            WriteFile(
                handle,
                report.as_ptr(),
                report.len() as u32,
                std::ptr::null_mut(),
                &mut overlapped,
            )
        };
        // SAFETY: plain query.
        if started == 0 && unsafe { GetLastError() } != ERROR_IO_PENDING {
            return false;
        }
        // SAFETY: the write started above.
        if unsafe { GetOverlappedResultEx(handle, &overlapped, &mut put, WRITE_MS, 0) } != 0 {
            return put as usize >= report.len();
        }
        // SAFETY: cancel the write and wait for it to end, so nothing reads
        // the report once we return.
        unsafe {
            CancelIoEx(handle, &overlapped);
            GetOverlappedResult(handle, &overlapped, &mut put, 1);
        }
        false
    }

    /// What became of the last output report.
    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    enum Sending {
        /// Still going out: the next one waits.
        Busy,
        /// None is on its way.
        Free,
        /// It did not go out.
        Failed,
    }

    /// The output report on its way to the pad, one at a time, while the
    /// reader reads on (from Tequila v0.6.0, dbc058a8, GPL-3.0-or-later).
    /// Waiting for each here held the input back: in a fight the motors,
    /// trigger effects and light bar change nearly every frame, and over
    /// Bluetooth a report can take many input reports' time, so presses came
    /// late the more the pad had to shake.
    struct Sender {
        handle: HANDLE,
        event: HANDLE,
        /// Boxed, and the report not touched while it goes out: Windows
        /// reads and writes both until the write ends.
        overlapped: Box<OVERLAPPED>,
        report: Vec<u8>,
        /// When the one on its way was started.
        started: Option<Instant>,
    }

    impl Sender {
        /// `event`: a manual-reset event of this writer's alone.
        fn new(handle: HANDLE, event: HANDLE) -> Self {
            // SAFETY: plain data.
            let overlapped = Box::new(unsafe { std::mem::zeroed() });
            Self { handle, event, overlapped, report: Vec::new(), started: None }
        }

        /// Starts `report`; `false` when it cannot be. Only while [`Sending::Free`].
        fn start(&mut self, report: Vec<u8>) -> bool {
            debug_assert!(self.started.is_none());
            self.report = report;
            // SAFETY: plain data; only the event is set.
            *self.overlapped = unsafe { std::mem::zeroed() };
            self.overlapped.hEvent = self.event;
            // SAFETY: the report and `overlapped` stay as they are until the
            // write ended: `check` and `stop` alone clear `started`, and
            // dropping this stops it first.
            let started = unsafe {
                WriteFile(
                    self.handle,
                    self.report.as_ptr(),
                    self.report.len() as u32,
                    std::ptr::null_mut(),
                    &mut *self.overlapped,
                )
            };
            // SAFETY: plain query.
            if started == 0 && unsafe { GetLastError() } != ERROR_IO_PENDING {
                return false;
            }
            self.started = Some(Instant::now());
            true
        }

        /// Looks at the last report without waiting for it; one that took
        /// longer than [`WRITE_MS`] is given up.
        fn check(&mut self) -> Sending {
            let Some(started) = self.started else {
                return Sending::Free;
            };
            let mut put = 0;
            // SAFETY: the write started in `start`.
            if unsafe { GetOverlappedResultEx(self.handle, &*self.overlapped, &mut put, 0, 0) } != 0 {
                self.started = None;
                return if put as usize >= self.report.len() { Sending::Free } else { Sending::Failed };
            }
            // SAFETY: plain query.
            if matches!(unsafe { GetLastError() }, ERROR_IO_INCOMPLETE | WAIT_TIMEOUT) {
                if started.elapsed() < Duration::from_millis(u64::from(WRITE_MS)) {
                    return Sending::Busy;
                }
                self.stop();
            }
            self.started = None;
            Sending::Failed
        }

        /// Gives up the report on its way, if one is, and waits for it to end.
        fn stop(&mut self) {
            if self.started.take().is_none() {
                return;
            }
            let mut put = 0;
            // SAFETY: the write started in `start`; nothing reads the report
            // or `overlapped` once this returned.
            unsafe {
                CancelIoEx(self.handle, &*self.overlapped);
                GetOverlappedResult(self.handle, &*self.overlapped, &mut put, 1);
            }
        }
    }

    impl Drop for Sender {
        fn drop(&mut self) {
            self.stop();
        }
    }

    /// A pipe nobody reads from yet stands for a pad whose link is busy.
    #[cfg(test)]
    #[test]
    fn an_output_report_under_way_does_not_hold_up_the_input() {
        #[link(name = "kernel32")]
        unsafe extern "system" {
            fn CreateNamedPipeW(
                name: *const u16,
                open: u32,
                mode: u32,
                instances: u32,
                out_size: u32,
                in_size: u32,
                timeout: u32,
                security: *const std::ffi::c_void,
            ) -> HANDLE;
        }
        const DUPLEX: u32 = 3;
        let name = format!(r"\\.\pipe\hustler-pad-output-{}", std::process::id());
        let name: Vec<u16> = name.encode_utf16().chain([0]).collect();
        // SAFETY: a NUL-terminated name, no security attributes; no buffers,
        // so a write is under way until the far end reads it.
        let pad = unsafe {
            CreateNamedPipeW(name.as_ptr(), DUPLEX | FILE_FLAG_OVERLAPPED, 0, 1, 0, 0, 0, std::ptr::null())
        };
        assert_ne!(pad, INVALID_HANDLE_VALUE);
        // SAFETY: as above.
        let far = unsafe {
            CreateFileW(
                name.as_ptr(),
                GENERIC_READ | GENERIC_WRITE,
                0,
                std::ptr::null(),
                OPEN_EXISTING,
                0,
                std::ptr::null_mut(),
            )
        };
        assert_ne!(far, INVALID_HANDLE_VALUE);
        // SAFETY: unnamed manual-reset events; no security attributes.
        let [event, wrote] =
            [(); 2].map(|()| unsafe { CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()) });
        let mut output = Sender::new(pad, wrote);
        assert_eq!(output.check(), Sending::Free);
        assert!(output.start(vec![1; 48]));

        // An input report gets through while the output one is under way.
        // SAFETY: plain data; the buffer and `overlapped` outlive the read.
        let (mut overlapped, mut input): (OVERLAPPED, _) = (unsafe { std::mem::zeroed() }, [0u8; 8]);
        overlapped.hEvent = event;
        let mut count = 0;
        unsafe {
            ReadFile(pad, input.as_mut_ptr(), 8, std::ptr::null_mut(), &mut overlapped);
            assert_ne!(WriteFile(far, [7u8; 8].as_ptr(), 8, &mut count, std::ptr::null_mut()), 0);
            assert_ne!(GetOverlappedResultEx(pad, &overlapped, &mut count, 5_000, 0), 0);
        }
        assert_eq!((count, input), (8, [7; 8]));
        assert_ne!(output.check(), Sending::Free, "the output report went out unread");

        // It is given up after a while, and the next goes out whole.
        std::thread::sleep(Duration::from_millis(u64::from(WRITE_MS) + 20));
        output.check();
        assert_eq!(output.check(), Sending::Free);
        assert!(output.start(vec![2; 48]));
        let mut got = [0u8; 48];
        // SAFETY: the buffer is as long as we say.
        assert_ne!(unsafe { ReadFile(far, got.as_mut_ptr(), 48, &mut count, std::ptr::null_mut()) }, 0);
        assert_eq!((count, got), (48, [2; 48]));
        assert_eq!(output.check(), Sending::Free);
        drop(output);
        // SAFETY: ours, and nothing uses them any more.
        for handle in [event, wrote, far, pad] {
            unsafe { CloseHandle(handle) };
        }
    }

    /// Opens the pads not open yet, each with a reader thread.
    fn scan() {
        if RELEASING.load(Ordering::Acquire) {
            return;
        }
        let paths = hid_paths();
        {
            let pads = lock();
            // A twin whose pad went away is opened again: over USB, say,
            // after the Bluetooth link dropped with the cable still in.
            TWINS
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .retain(|(path, mac)| {
                    paths.contains(path) && pads.iter().any(|pad| pad.mac == Some(*mac))
                });
        }
        for path in paths {
            if RELEASING.load(Ordering::Acquire) {
                return;
            }
            // Cheap filter before opening anything: Sony's vendor id is in
            // the path, as `vid_054c` (USB) or `vid&0002054c` (Bluetooth).
            let lower = String::from_utf16_lossy(&path).to_ascii_lowercase();
            if !lower.contains("054c") {
                continue;
            }
            if lock().iter().any(|pad| pad.path == path)
                || TWINS
                    .lock()
                    .unwrap_or_else(PoisonError::into_inner)
                    .iter()
                    .any(|(twin, _)| *twin == path)
            {
                continue;
            }
            let Some((handle, mut reports, pad, dongle)) = open(&path) else {
                continue;
            };
            // The Bluetooth HID service in the path; reports longer than USB's
            // 64 bytes are Bluetooth's too.
            let bluetooth = lower.contains("{00001124-") || reports.input.len() > 64;
            let wired = pad == Sony::DualSense && !bluetooth;
            let container = wired.then(|| container_of(&path)).flatten();
            let link = Link {
                pad,
                dongle,
                bluetooth,
                container,
            };
            let name = pad.name();
            // A paired pad that is switched off can still be listed over
            // Bluetooth, and the DualShock 4 adapter without a pad: it does
            // not answer.
            if !full_reports(handle, pad, &mut reports.feature) {
                tracing::debug!(path = %lower, pad = name, "PlayStation pad listed but not answering");
                // SAFETY: just opened, nothing else has it.
                unsafe { CloseHandle(handle) };
                continue;
            }
            let mac = address(handle, pad, bluetooth, &mut reports.feature);
            if wired && container.is_none() {
                tracing::warn!(path = %lower, "controller speaker: Windows does not say which device this pad is, so its sound output is not known; its sounds stay on the normal output");
            }
            static NEXT_ID: AtomicU64 = AtomicU64::new(0);
            let raw = handle as usize;
            let id = {
                let mut pads = lock();
                if RELEASING.load(Ordering::Acquire) {
                    None
                } else {
                    let twin = mac.is_some() && pads.iter().any(|pad| pad.mac == mac);
                    (!twin).then(|| {
                        let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
                        pads.push(Pad {
                            id,
                            handle: raw,
                            path: path.clone(),
                            mac,
                            wired,
                            container,
                            state: None,
                            taps: Taps::default(),
                            touch_pulse: None,
                            rumble: Motors::default(),
                            releasing: false,
                        });
                        tell_speaker(&pads);
                        id
                    })
                }
            };
            let Some(id) = id else {
                if !RELEASING.load(Ordering::Acquire) {
                    tracing::info!(path = %lower, pad = name, bluetooth, "PlayStation pad already open over the other transport");
                    if let Some(mac) = mac {
                        TWINS
                            .lock()
                            .unwrap_or_else(PoisonError::into_inner)
                            .push((path, mac));
                    }
                }
                // SAFETY: just opened, nothing else has it.
                unsafe { CloseHandle(handle) };
                continue;
            };
            tracing::info!(path = %lower, pad = name, bluetooth, "PlayStation pad connected");
            let was_connected = CONNECTED_NOW.swap(true, Ordering::AcqRel);
            sync_active_hooks();
            crate::haptics::on_playstation_connected();
            if !was_connected && enabled() {
                tracing::info!(
                    "PlayStation pad active: DualSense adaptive triggers, light bar, R2 notch, and PS5 rumble curve enabled"
                );
            }
            if let Err(error) = std::thread::Builder::new()
                .name("input: PlayStation pad".into())
                .spawn(move || read(raw as HANDLE, id, link, reports))
            {
                on_pad_disconnected(id);
                // SAFETY: just opened, and no reader has it.
                unsafe { CloseHandle(handle) };
                tracing::warn!(%error, "could not start a PlayStation pad reader");
            }
        }
        // If a paired-but-asleep Bluetooth pad was listed at startup without
        // answering, keep `CONNECTED_NOW` synced to actually open pads so Xbox
        // controllers keep their stock rumble curve while no PS pad is awake.
        let any_open = !lock().is_empty();
        if CONNECTED_NOW.swap(any_open, Ordering::AcqRel) != any_open {
            sync_active_hooks();
        }
    }

    /// What a reader needs to know about its pad.
    #[derive(Clone, Copy)]
    struct Link {
        pad: Sony,
        /// The DualShock 4 adapter, which reports while no pad is paired.
        dongle: bool,
        bluetooth: bool,
        /// [`Pad::container`].
        container: Option<Container>,
    }

    /// Reads reports until the pad goes away, then forgets it. Beside that
    /// it sends the pad the motor speeds the title asked for, when they
    /// changed ([`Sender`]): here rather than on the title's thread, which a
    /// write to a pad that went quiet would hold up.
    fn read(handle: HANDLE, id: u64, link: Link, mut reports: Reports) {
        let Link {
            pad: kind,
            dongle,
            bluetooth,
            container,
        } = link;
        // Sets the state (and optional touchpad pulse update), returning the
        // motor speeds the title wants.
        let set = |state: Option<PadState>, pulse: Option<Option<(u32, Instant)>>| {
            lock().iter_mut().find(|pad| pad.id == id).map(|pad| {
                pad.state = state;
                match state {
                    Some(state) => _ = pad.taps.poll(state, crate::frame::is_the_games(), micros(Instant::now())),
                    None => pad.taps = Taps::default(),
                }
                if let Some(pulse) = pulse {
                    pad.touch_pulse = pulse;
                }
                pad.rumble
            })
        };
        let touchpad_mode = crate::touchpad::mode();
        let mut touchpad = crate::touchpad::TouchpadTracker::new();
        // SAFETY: unnamed manual-reset events; no security attributes.
        let (event, wrote) = unsafe {
            (
                CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()),
                CreateEventW(std::ptr::null(), 1, 0, std::ptr::null()),
            )
        };
        let mut request = Motors::default();
        let mut told = Told::new(Output {
            // A new connection's motors are still.
            motors: (0, 0),
            // A pad keeps the last trigger effect it was sent (a run that
            // ended, or crashed, with one set leaves it stiff); as if one were
            // set, so the first report releases both triggers.
            triggers: Triggers { left: [0xFF; 11], right: [0xFF; 11] },
            lightbar: None,
            // As if the mute light were lit: a run that crashed may have left it.
            audio: PadAudio::new(Audio::Untouched, speaker::mute_button().then_some(true)),
        });
        // Held as it connects is no press.
        let mut mute_was_held = true;
        let mut jack = None;
        let mut write_failed = false;
        // The reports go out beside the reads; `going`: what the one on its
        // way tells.
        let mut sender = Sender::new(handle, wrote);
        let mut going: Option<Output> = None;
        let refused = |write_failed: &mut bool| {
            if !*write_failed && !RELEASING.load(Ordering::Acquire) {
                *write_failed = true;
                tracing::info!(
                    pad = kind.name(),
                    bluetooth,
                    "a PlayStation pad output report did not go out; it is sent again until one does"
                );
            }
        };
        // Clear any leftover adaptive-trigger resistance from a previous
        // session before the title sets new effects.
        release_adaptive_triggers(handle, wrote, kind, bluetooth, reports.output, PadAudio::new(Audio::Untouched, None));
        let why = 'pad: loop {
            if RELEASING.load(Ordering::Acquire) {
                break 'pad "exiting";
            }
            if event.is_null() {
                break 'pad "no event";
            }
            let sending = sender.check();
            if sending != Sending::Busy
                && let Some(told_now) = going.take()
            {
                let went = sending == Sending::Free;
                told.sent(told_now, went, Instant::now());
                if !went {
                    refused(&mut write_failed);
                }
            }
            let muted = speaker::muted() && speaker::owned_by(id);
            let next = Output {
                motors: request.speeds(),
                triggers: triggers(),
                // (Without one the light stays as it is.)
                lightbar: lightbar().or(told.pad.lightbar),
                audio: PadAudio::new(
                    speaker::audio(id, told.pad.audio.speaker, false),
                    speaker::mute_light(told.pad.audio.mute_light, muted),
                ),
            };
            // While one is on its way the newest is told after it: this runs
            // again at the pad's next input report.
            if sending != Sending::Busy
                && told.due(&next, Instant::now())
                && reports.output > 0
                && !wrote.is_null()
            {
                if sender.start(told.report(kind, bluetooth, reports.output, &next)) {
                    going = Some(next);
                } else {
                    told.sent(next, false, Instant::now());
                    refused(&mut write_failed);
                }
            }
            // Each turn, not only with a report: another pad may have had the
            // speaker in between.
            speaker::path_set(id, told.speaker_on);
            if RELEASING.load(Ordering::Acquire) {
                break 'pad "exiting";
            }
            // SAFETY: plain data; only the event is set.
            let mut overlapped: OVERLAPPED = unsafe { std::mem::zeroed() };
            overlapped.hEvent = event;
            let mut got = 0;
            // SAFETY: the buffer and `overlapped` outlive the read: every way
            // out below waits for it to end first.
            let started = unsafe {
                ReadFile(
                    handle,
                    reports.input.as_mut_ptr(),
                    reports.input.len() as u32,
                    std::ptr::null_mut(),
                    &mut overlapped,
                )
            };
            // SAFETY: plain query.
            if started == 0 && unsafe { GetLastError() } != ERROR_IO_PENDING {
                break 'pad if RELEASING.load(Ordering::Acquire) {
                    "exiting"
                } else {
                    "read failed"
                };
            }
            loop {
                // SAFETY: the read started above.
                let done =
                    unsafe { GetOverlappedResultEx(handle, &overlapped, &mut got, QUIET_MS, 0) };
                if done != 0 {
                    if got == 0 {
                        break 'pad "read nothing";
                    }
                    break;
                }
                // SAFETY: plain query.
                if unsafe { GetLastError() } != WAIT_TIMEOUT {
                    break 'pad if RELEASING.load(Ordering::Acquire) {
                        "exiting"
                    } else {
                        "read failed"
                    };
                }
                if RELEASING.load(Ordering::Acquire) {
                    // SAFETY: cancel the read and wait for it to end before leaving.
                    unsafe {
                        CancelIoEx(handle, &overlapped);
                        GetOverlappedResult(handle, &overlapped, &mut got, 1);
                    }
                    break 'pad "exiting";
                }
                // Silent: whatever was held is not held any more, and the
                // pad may be gone without the read failing.
                touchpad.reset();
                set(None, Some(None));
                if !full_reports(handle, kind, &mut reports.feature) {
                    // SAFETY: cancel the read and wait for it to end, so
                    // nothing writes into the input buffer once we return.
                    unsafe {
                        CancelIoEx(handle, &overlapped);
                        GetOverlappedResult(handle, &overlapped, &mut got, 1);
                    }
                    break 'pad "not answering";
                }
            }
            let report = &reports.input[..got as usize];
            if let Some(plugged) = headphones(kind, report, bluetooth) {
                speaker::headphones(id, plugged);
                if jack.replace(plugged) != Some(plugged)
                    && let Some(container) = container
                {
                    darner_sound::controller::jack(container, jack);
                }
            }
            if let Some(held) = mute_held(kind, report, bluetooth) {
                if held && !mute_was_held && speaker::available() && speaker::owned_by(id) {
                    speaker::mute_pressed();
                }
                mute_was_held = held;
            }
            // The adapter without a pad: nothing held, and no pad listed.
            let mut pulse_update: Option<Option<(u32, Instant)>> = None;
            let state = if dongle && dongle_empty(report) {
                touchpad.reset();
                pulse_update = Some(None);
                Some(None)
            } else {
                parse(kind, report, bluetooth).map(|mut state| {
                    if touchpad_mode != crate::touchpad::TouchpadMode::Off {
                        let packets =
                            crate::touchpad::parse_report(kind, report, bluetooth);
                        let (create_held, click_held) = raw_clicks(kind, report, bluetooth);
                        let now = Instant::now();
                        let out = touchpad.update(
                            touchpad_mode,
                            &packets,
                            click_held,
                            crate::mouselook::map_active(),
                            crate::held_out(),
                            now,
                        );
                        if out.click_as_menu {
                            apply_split_click(&mut state, create_held && crate::hotkeys::create_is_select());
                        }
                        if out.clear_pulse {
                            pulse_update = Some(None);
                        }
                        if out.pulse_buttons != 0 {
                            pulse_update = Some(Some((
                                out.pulse_buttons,
                                now + crate::touchpad::PULSE_DURATION,
                            )));
                        }
                    }
                    Some(state)
                })
            };
            if let Some(state) = state
                && let Some(asked) = set(state, pulse_update)
            {
                request = asked;
            }
        };
        // Before the reports below, which use its event, and before the
        // handles close. Whether one still on its way arrives is not known.
        drop(sender);
        if let Some(next) = going.take() {
            told.sent(next, false, Instant::now());
        }
        let parting = PadAudio::new(
            speaker::audio(id, told.pad.audio.speaker, true),
            speaker::mute_light(told.pad.audio.mute_light, false),
        );
        if RELEASING.load(Ordering::Acquire) {
            if let Some(pad) = lock().iter_mut().find(|pad| pad.id == id) {
                pad.releasing = true;
            }
            if reports.output > 0 && !wrote.is_null() {
                let mut report =
                    release_report(kind, bluetooth, reports.output, told.pad.lightbar.is_some());
                set_audio(kind, bluetooth, &mut report, parting, true);
                // Once more if it did not go out: nothing else ends the
                // speaker, the motors and the triggers after this.
                let _ = write(handle, wrote, &report) || write(handle, wrote, &report);
            }
        }
        tracing::info!(
            why,
            pad = kind.name(),
            bluetooth,
            "PlayStation pad disconnected"
        );
        // Release adaptive triggers before closing the HID handle so resistance
        // does not stick until the pad is power-cycled. The speaker's path and
        // the mute light with them.
        release_adaptive_triggers(handle, wrote, kind, bluetooth, reports.output, parting);
        on_pad_disconnected(id);
        if let Some(container) = container {
            darner_sound::controller::jack(container, None);
        }
        // SAFETY: ours, and nothing uses them any more.
        unsafe {
            for event in [event, wrote] {
                if !event.is_null() {
                    CloseHandle(event);
                }
            }
            CloseHandle(handle);
        }
    }

    /// Writes DualSense `effect_off` (mode `0x05`) on both triggers, and
    /// `audio`. No-op for DualShock 4 or when output reports / write event are
    /// unavailable.
    fn release_adaptive_triggers(
        handle: HANDLE,
        wrote: HANDLE,
        kind: Sony,
        bluetooth: bool,
        output_len: usize,
        audio: PadAudio,
    ) {
        if kind != Sony::DualSense || output_len == 0 || wrote.is_null() {
            return;
        }
        let off = Triggers {
            left: effect_off(),
            right: effect_off(),
        };
        let mut report = rumble_report_with_lightbar(kind, bluetooth, output_len, 0, 0, off, None);
        set_audio(kind, bluetooth, &mut report, audio, true);
        if !write(handle, wrote, &report) {
            tracing::debug!(
                pad = kind.name(),
                bluetooth,
                "DualSense adaptive-trigger release report did not go out"
            );
        }
    }

    /// The pad at `path` opened for reading and writing, which pad it is and
    /// whether it is the DualShock 4 adapter; `None` when it is something
    /// else or cannot be opened.
    fn open(path: &[u16]) -> Option<(HANDLE, Reports, Sony, bool)> {
        let mut name = path.to_vec();
        name.push(0);
        // SAFETY: a terminated path; no security attributes or template.
        let handle = unsafe {
            CreateFileW(
                name.as_ptr(),
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                std::ptr::null(),
                OPEN_EXISTING,
                FILE_FLAG_OVERLAPPED,
                std::ptr::null_mut(),
            )
        };
        if handle == INVALID_HANDLE_VALUE {
            return None;
        }
        let mut attributes = HIDD_ATTRIBUTES {
            Size: size_of::<HIDD_ATTRIBUTES>() as u32,
            ..Default::default()
        };
        // SAFETY: an open device and room for its attributes.
        let ours = unsafe { HidD_GetAttributes(handle, &mut attributes) }
            .then(|| Sony::of(attributes.VendorID, attributes.ProductID))
            .flatten();
        if let Some(pad) = ours
            && let Some(reports) = Reports::for_device(handle)
        {
            let dongle = attributes.VendorID == SONY && attributes.ProductID == DONGLE;
            return Some((handle, reports, pad, dongle));
        }
        // SAFETY: just opened.
        unsafe { CloseHandle(handle) };
        None
    }

    /// The physical device that the one at the interface `path` is a part of,
    /// where Windows says.
    fn container_of(path: &[u16]) -> Option<Container> {
        let path: Vec<u16> = path.iter().copied().chain([0]).collect();
        let mut id = windows::core::GUID::zeroed();
        let mut kind = 0;
        // SAFETY: a terminated path, and queries into structures of ours of the
        // sizes given; the list is destroyed before returning.
        let told = unsafe {
            let set = SetupDiCreateDeviceInfoList(std::ptr::null(), std::ptr::null_mut());
            if set == INVALID_HANDLE_VALUE as isize {
                return None;
            }
            let mut interface =
                SP_DEVICE_INTERFACE_DATA { cbSize: size_of::<SP_DEVICE_INTERFACE_DATA>() as u32, ..std::mem::zeroed() };
            let mut device = SP_DEVINFO_DATA { cbSize: size_of::<SP_DEVINFO_DATA>() as u32, ..std::mem::zeroed() };
            // The list is empty until the interface's device is put in it.
            let told = SetupDiOpenDeviceInterfaceW(set, path.as_ptr(), 0, &mut interface) != 0
                && SetupDiEnumDeviceInfo(set, 0, &mut device) != 0
                && SetupDiGetDevicePropertyW(
                    set,
                    &device,
                    &DEVPKEY_Device_ContainerId,
                    &mut kind,
                    (&raw mut id).cast(),
                    size_of_val(&id) as u32,
                    std::ptr::null_mut(),
                    0,
                ) != 0;
            SetupDiDestroyDeviceInfoList(set);
            told
        };
        if told && kind == DEVPROP_TYPE_GUID { Container::new(id.to_u128()) } else { None }
    }

    /// The device paths of the HID devices present, without terminators.
    pub(in super::super) fn hid_paths() -> Vec<Vec<u16>> {
        let mut paths = Vec::new();
        // SAFETY: plain queries into buffers we own; the list is destroyed
        // before returning.
        unsafe {
            let mut guid = std::mem::zeroed();
            HidD_GetHidGuid(&mut guid);
            let set = SetupDiGetClassDevsW(
                &guid,
                std::ptr::null(),
                std::ptr::null_mut(),
                DIGCF_PRESENT | DIGCF_DEVICEINTERFACE,
            );
            if set == INVALID_HANDLE_VALUE as isize {
                return paths;
            }
            for index in 0.. {
                let mut interface = SP_DEVICE_INTERFACE_DATA {
                    cbSize: size_of::<SP_DEVICE_INTERFACE_DATA>() as u32,
                    ..std::mem::zeroed()
                };
                if SetupDiEnumDeviceInterfaces(set, std::ptr::null(), &guid, index, &mut interface)
                    == 0
                {
                    break;
                }
                let mut size = 0;
                SetupDiGetDeviceInterfaceDetailW(
                    set,
                    &interface,
                    std::ptr::null_mut(),
                    0,
                    &mut size,
                    std::ptr::null_mut(),
                );
                if size == 0 {
                    continue;
                }
                // u64s keep the detail's alignment.
                let mut buffer = vec![0u64; (size as usize).div_ceil(8)];
                let detail = buffer
                    .as_mut_ptr()
                    .cast::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>();
                (*detail).cbSize = size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>() as u32;
                if SetupDiGetDeviceInterfaceDetailW(
                    set,
                    &interface,
                    detail,
                    size,
                    std::ptr::null_mut(),
                    std::ptr::null_mut(),
                ) == 0
                {
                    continue;
                }
                let start = std::ptr::addr_of!((*detail).DevicePath).cast::<u16>();
                let room = (size as usize
                    - std::mem::offset_of!(SP_DEVICE_INTERFACE_DETAIL_DATA_W, DevicePath))
                    / 2;
                let wide = std::slice::from_raw_parts(start, room);
                let end = wide.iter().position(|&c| c == 0).unwrap_or(room);
                paths.push(wide[..end].to_vec());
            }
            SetupDiDestroyDeviceInfoList(set);
        }
        paths
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn a_playstation_pad_is_found_by_its_device_path() {
        use super::{Sony, in_path};
        let usb = r"\\?\HID#VID_054C&PID_0CE6&MI_03#8&1a2b3c&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        let bluetooth = concat!(
            r"\\?\hid#{00001124-0000-1000-8000-00805f9b34fb}_vid&0002054c_pid&0ce6",
            "#9&2b3c4d&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}",
        );
        let edge = r"\\?\HID#VID_054C&PID_0DF2#7&aa&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        let ds4 = r"\\?\HID#VID_054C&PID_09CC#7&bb&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        let xbox = r"\\?\HID#VID_045E&PID_0B13&IG_00#7&cc&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        let sony_other = r"\\?\HID#VID_054C&PID_1234#7&dd&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        assert_eq!(in_path(usb), Some(Sony::DualSense));
        assert_eq!(in_path(bluetooth), Some(Sony::DualSense));
        assert_eq!(in_path(edge), Some(Sony::DualSense));
        assert_eq!(in_path(ds4), Some(Sony::DualShock4));
        assert_eq!(in_path(xbox), None);
        assert_eq!(in_path(sony_other), None);
        // Sony headphones share the vendor id: not a pad.
        let headphones = r"\\?\hid#{0000111e-0000-1000-8000-00805f9b34fb}_vid&0002054c_pid&0d58#a&2&0&0000#{4d1e55b2-f16f-11cf-88cb-001111000030}";
        assert_eq!(in_path(headphones), None);
        assert_eq!(in_path("no ids here"), None);
    }

    use super::*;

    #[test]
    fn the_pairing_report_holds_the_address() {
        let mut pairing = [0u8; 20];
        pairing[0] = 0x09;
        pairing[1..7].copy_from_slice(&[1, 2, 3, 4, 5, 6]);
        assert_eq!(mac(&pairing), Some([1, 2, 3, 4, 5, 6]));
        // a pad that answered with nothing cannot be told apart
        assert_eq!(mac(&[0x09; 1]), None);
        assert_eq!(mac(&[0x09, 0, 0, 0, 0, 0, 0]), None);
    }

    #[test]
    fn a_usb_report_reads_as_a_pad() {
        let mut report = [0u8; 64];
        report[0] = 0x01;
        report[1..5].copy_from_slice(&[0, 255, 128, 128]); // left stick: left, down
        report[5] = 255; // L2
        report[8] = 0x20 | 2; // cross, D-pad right
        report[9] = 0x20 | 0x01; // options, L1
        let pad = parse(Sony::DualSense, &report, false).unwrap();
        assert_eq!(pad.buttons, A | RIGHT | MENU | LEFT_SHOULDER);
        assert_eq!(
            (pad.left_x, pad.left_y, pad.left_trigger),
            (-1.0, -1.0, 1.0)
        );
        assert!(at_rest(pad.right_x) && at_rest(pad.right_y));
    }

    #[test]
    fn bluetooth_reports_read_one_byte_further_in() {
        let mut report = [0u8; 78];
        report[0] = 0x31;
        report[2..6].copy_from_slice(&[128, 0, 255, 128]); // left up, right right
        report[7] = 255; // R2
        report[9] = 0x80 | 8; // triangle, D-pad centred
        let pad = parse(Sony::DualSense, &report, true).unwrap();
        assert_eq!(pad.buttons, Y);
        assert_eq!(
            (pad.left_y, pad.right_x, pad.right_trigger),
            (1.0, 1.0, 1.0)
        );
        // the same bytes over USB are not a pad report
        assert_eq!(parse(Sony::DualSense, &report, false), None);
    }

    #[test]
    fn the_short_bluetooth_report_reads_too() {
        let mut report = [0u8; 78];
        report[0] = 0x01;
        report[1..5].copy_from_slice(&[128; 4]);
        report[5] = 0x40 | 4; // circle, D-pad down
        report[7] = 0x02; // touchpad click
        report[8] = 128; // L2 halfway
        let pad = parse(Sony::DualSense, &report, true).unwrap();
        assert_eq!(pad.buttons, B | DOWN | VIEW | TOUCHPAD);
        assert!((pad.left_trigger - 0.5).abs() < 0.01);
    }

    // Ported from VIscosity's hid.rs tests (commit d8db7a0), adapted to
    // this reader: sticks centre at 128 here, which reads as exactly 0.

    /// A DualSense USB report: sticks, triggers, counter, three button
    /// bytes, the rest zero.
    fn dualsense_usb(sticks: [u8; 4], triggers: [u8; 2], buttons: [u8; 3]) -> Vec<u8> {
        let mut r = vec![0u8; 64];
        r[0] = 0x01;
        r[1..5].copy_from_slice(&sticks);
        r[5..7].copy_from_slice(&triggers);
        r[8..11].copy_from_slice(&buttons);
        r
    }

    fn at_rest(v: f32) -> bool {
        v == 0.0
    }

    #[test]
    fn a_dualsense_on_usb_reads_as_a_console_pad() {
        // Cross, R1, Options, D-pad down-left; left stick fully up and
        // left, right stick at rest, L2 full.
        let r = dualsense_usb([0, 0, 128, 128], [255, 0], [0x20 | 5, 0x02 | 0x20, 0]);
        let pad = parse(Sony::DualSense, &r, false).unwrap();
        assert_eq!(pad.buttons, A | RIGHT_SHOULDER | MENU | DOWN | LEFT);
        assert_eq!((pad.left_x, pad.left_y), (-1.0, 1.0));
        assert!(at_rest(pad.right_x) && at_rest(pad.right_y));
        assert_eq!((pad.left_trigger, pad.right_trigger), (1.0, 0.0));
    }

    #[test]
    fn a_dualsense_on_bluetooth_reads_in_both_report_forms() {
        // The full report: the USB layout one byte later.
        let usb = dualsense_usb([255, 255, 0, 255], [0, 128], [0x80 | 8, 0x40, 0x02]);
        let mut full = vec![0x31, 0x00];
        full.extend(&usb[1..]);
        full.resize(78, 0);
        let pad = parse(Sony::DualSense, &full, true).unwrap();
        assert_eq!(pad, parse(Sony::DualSense, &usb, false).unwrap());
        assert_eq!(pad.buttons, Y | LEFT_STICK | VIEW | TOUCHPAD);
        assert_eq!(
            (pad.left_x, pad.left_y, pad.right_x, pad.right_y),
            (1.0, -1.0, -1.0, -1.0)
        );
        // The short report before the full ones are asked for: buttons
        // before triggers.
        let short = [0x01, 128, 128, 128, 128, 0x10, 0x01, 0, 0, 255];
        let pad = parse(Sony::DualSense, &short, true).unwrap();
        assert_eq!(pad.buttons, X | UP | LEFT_SHOULDER);
        assert_eq!(pad.right_trigger, 1.0);
    }

    #[test]
    fn the_buttons_no_console_pad_has_are_read_where_they_are() {
        let usb = |third| dualsense_usb([128; 4], [0; 2], [8, 0, third]);
        let read = |third| parse(Sony::DualSense, &usb(third), false).unwrap().buttons;
        assert_eq!([0x01, 0x04, 0x10, 0x20, 0x40, 0x80].map(read), [GUIDE, MISC, PADDLE_L2, PADDLE_R2, PADDLE_L1, PADDLE_R1]);
        let short = [0x01, 128, 128, 128, 128, 8, 0, 0xfd, 0, 0];
        assert_eq!(parse(Sony::DualSense, &short, true).unwrap().buttons, GUIDE, "the rest counts reports");
        assert_eq!(parse(Sony::DualShock4, &short, true).unwrap().buttons, GUIDE);
    }

    #[test]
    fn a_dualshock_4_reads_on_usb_and_bluetooth() {
        let mut usb = vec![0u8; 64];
        usb[0] = 0x01;
        usb[1..5].copy_from_slice(&[128, 128, 255, 0]);
        usb[5] = 0x40 | 2; // circle, D-pad right
        usb[6] = 0x10 | 0x80; // share, R3
        usb[7] = 0x02; // touchpad click
        usb[8] = 0;
        usb[9] = 255;
        let pad = parse(Sony::DualShock4, &usb, false).unwrap();
        assert_eq!(pad.buttons, B | RIGHT | VIEW | TOUCHPAD | CREATE | RIGHT_STICK);
        assert_eq!(
            (pad.right_x, pad.right_y, pad.right_trigger),
            (1.0, 1.0, 1.0)
        );
        assert!(at_rest(pad.left_x) && at_rest(pad.left_y) && pad.left_trigger == 0.0);
        // The same 0x01 report on Bluetooth, before the full ones: the 10
        // bytes the pad sends then.
        assert_eq!(parse(Sony::DualShock4, &usb[..10], true), Some(pad));
        // The full Bluetooth report: two bytes further in.
        let mut bt = vec![0x11, 0xC0, 0x00];
        bt.extend(&usb[1..]);
        bt.resize(547, 0);
        assert_eq!(parse(Sony::DualShock4, &bt, true), Some(pad));
        // Reports that are not input state, or too short.
        assert_eq!(parse(Sony::DualShock4, &[0x05, 0, 0], false), None);
        assert_eq!(parse(Sony::DualShock4, &usb[..9], false), None);
        assert_eq!(parse(Sony::DualSense, &[], false), None);
        // A DualShock 4 report is not a DualSense's, nor the other way.
        assert_eq!(parse(Sony::DualSense, &bt, true), None);
        assert_eq!(parse(Sony::DualShock4, &[0x31; 78], true), None);
    }

    #[test]
    fn the_adapter_without_a_pad_reads_as_no_pad() {
        let mut report = [0u8; 64];
        report[0] = 0x01;
        assert!(!dongle_empty(&report));
        report[31] = 0x04;
        assert!(dongle_empty(&report));
        // only the 64-byte USB report says so
        assert!(!dongle_empty(&report[..32]));
    }

    #[test]
    fn a_bluetooth_serial_number_holds_the_address_last_byte_first() {
        let pairing = Some([0x56, 0x34, 0x12, 0xEF, 0xCD, 0xAB]);
        assert_eq!(serial_mac("abcdef123456"), pairing);
        assert_eq!(serial_mac("AB:CD:EF:12:34:56"), pairing);
        assert_eq!(serial_mac("ab-cd-ef-12-34-56"), pairing);
        assert_eq!(serial_mac("000000000000"), None);
        assert_eq!(serial_mac("abcdef12345"), None);
        assert_eq!(serial_mac("abcdef1234567"), None);
        assert_eq!(serial_mac("Wireless Controller"), None);
        assert_eq!(serial_mac(""), None);
    }

    #[test]
    fn the_crc_is_ieee_crc_32() {
        assert_eq!(crc32(&[b"1234", b"56789"]), 0xCBF4_3926);
    }

    #[test]
    fn rumble_reports_put_the_motors_where_sony_reads_them() {
        let r = rumble_report(Sony::DualSense, false, 48, 0xFF00, 0x8000, Triggers::default());
        assert_eq!(r.len(), 48);
        assert_eq!(&r[..5], &[0x02, 0x03, 0x00, 0x80, 0xFF]);
        let r = rumble_report(Sony::DualShock4, false, 32, 0x1000, 0x2000, Triggers::default());
        assert_eq!(r.len(), 32);
        assert_eq!(&r[..6], &[0x05, 0x01, 0x00, 0x00, 0x20, 0x10]);
        // Over Bluetooth the CRC ends the 78-byte report however long the
        // write is.
        for pad in [Sony::DualSense, Sony::DualShock4] {
            for length in [78, 547] {
                let r = rumble_report(pad, true, length, 0xFFFF, 0, Triggers::default());
                assert_eq!(r.len(), length);
                let crc = crc32(&[&[0xA2], &r[..74]]);
                assert_eq!(&r[74..78], &crc.to_le_bytes());
                assert!(r[78..].iter().all(|&b| b == 0));
            }
        }
        let r = rumble_report(Sony::DualSense, true, 547, 0xFFFF, 0, Triggers::default());
        assert_eq!(&r[..7], &[0x31, 0x00, 0x10, 0x03, 0x00, 0x00, 0xFF]);
        let r = rumble_report(Sony::DualShock4, true, 547, 0xFFFF, 0, Triggers::default());
        assert_eq!(&r[..8], &[0x11, 0xC0, 0x00, 0x01, 0x00, 0x00, 0x00, 0xFF]);
    }

    #[test]
    fn a_centred_stick_reads_exactly_zero_and_the_ends_reach_one() {
        assert_eq!(stick_axis(128), 0.0);
        assert_eq!((stick_axis(0), stick_axis(255)), (-1.0, 1.0));
        assert_eq!((stick_axis(64), stick_axis(192)), (-0.5, 64.0 / 127.0));
        assert_eq!((stick_axis(127), stick_axis(129)), (-1.0 / 128.0, 1.0 / 127.0));
        // Every byte: inside the range, the exact step from the centre on
        // its side, strictly rising, and of the sign of its side.
        for v in 0..=255u8 {
            let a = stick_axis(v);
            assert!((-1.0..=1.0).contains(&a), "{v}");
            let expected = (f32::from(v) - 128.0) / if v < 128 { 128.0 } else { 127.0 };
            assert_eq!(a, expected, "{v}");
            assert_eq!(a < 0.0, v < 128, "{v}");
            assert_eq!(a > 0.0, v > 128, "{v}");
            if v < 255 {
                assert!(a < stick_axis(v + 1), "{v}");
            }
        }
    }

    #[test]
    fn headphones_are_read_from_full_reports_only() {
        let mut usb = [0u8; 64];
        usb[0] = 0x01;
        assert_eq!(headphones(Sony::DualSense, &usb, false), Some(false));
        usb[54] = 0x03;
        assert_eq!(headphones(Sony::DualSense, &usb, false), Some(true));
        assert_eq!(headphones(Sony::DualSense, &usb[..10], true), None);
        assert_eq!(headphones(Sony::DualShock4, &usb, false), None);
        let mut bluetooth = [0u8; 78];
        bluetooth[0] = 0x31;
        bluetooth[55] = 0x01;
        assert_eq!(headphones(Sony::DualSense, &bluetooth, true), Some(true));
    }

    #[test]
    fn the_mute_button_is_read_from_a_dualsenses_full_reports() {
        let mut usb = [0u8; 64];
        usb[0] = 0x01;
        usb[10] = 0xFB;
        assert_eq!(mute_held(Sony::DualSense, &usb, false), Some(false));
        usb[10] = 0x04;
        assert_eq!(mute_held(Sony::DualSense, &usb, false), Some(true));
        let mut bluetooth = [0u8; 78];
        bluetooth[0] = 0x31;
        assert_eq!(mute_held(Sony::DualSense, &bluetooth, true), Some(false));
        bluetooth[11] = 0x04;
        assert_eq!(mute_held(Sony::DualSense, &bluetooth, true), Some(true));
        // The short report over Bluetooth, and a DualShock 4's counter there.
        assert_eq!(mute_held(Sony::DualSense, &[0x01, 0, 0, 0, 0, 0, 0, 0x04, 0, 0], true), None);
        assert_eq!(mute_held(Sony::DualShock4, &usb, false), None);
    }

    #[test]
    fn the_mute_light_is_sent_over_both_connections() {
        for (bluetooth, length, shared) in [(false, 48, 1), (true, 547, 3)] {
            for (light, sent) in [(Some(true), (1, 1)), (Some(false), (1, 0)), (None, (0, 0))] {
                let mut report = rumble_report(Sony::DualSense, bluetooth, length, 0, 0, Triggers::default());
                set_audio(Sony::DualSense, bluetooth, &mut report, PadAudio::new(Audio::Untouched, light), true);
                assert_eq!((report[shared + 1] & 1, report[shared + 8]), sent);
                if bluetooth {
                    assert_eq!(report[74..78], crc32(&[&[0xA2], &report[..74]]).to_le_bytes());
                }
            }
        }
    }

    #[test]
    fn a_new_speaker_volume_is_sent_over_both_connections() {
        use speaker::{Choice, set};
        let _routing = speaker::ROUTING.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        let sent = PadAudio::new(Audio::Speaker, None);
        assert_eq!(sent.volume, 0x64);
        let silent = PadAudio::new(Audio::Untouched, None);
        set(Choice::Volume, Some(80.0));
        let next = PadAudio::new(Audio::Speaker, None);
        // No report for it while the speaker does not play.
        let still = PadAudio::new(Audio::Untouched, None) == silent;
        set(Choice::Volume, None);
        assert!(next != sent && still);
        for (bluetooth, length, shared) in [(false, 48, 1), (true, 547, 3)] {
            let mut report = rumble_report(Sony::DualSense, bluetooth, length, 0, 0, Triggers::default());
            set_audio(Sony::DualSense, bluetooth, &mut report, next, true);
            assert_eq!((report[shared] & 0x20, report[shared + 5]), (0x20, 80));
            if bluetooth {
                assert_eq!(report[74..78], crc32(&[&[0xA2], &report[..74]]).to_le_bytes());
            }
        }
    }

    #[test]
    fn only_a_dualsense_report_carries_its_audio() {
        let on = PadAudio { speaker: Audio::Speaker, volume: 0x64, mute_light: None };
        let off = Triggers::default();
        // Report id, then the shared part: flags (the haptics' sound left on
        // while the motors rest), volume at 5, path at 7, the preamp.
        for (motors, wired, flags) in [((0, 0), 0xa0, 0x01 | 0xa0), ((0xFFFF, 0x8000), 0x03 | 0xa0, 0x03 | 0xa0)] {
            let mut usb = rumble_report(Sony::DualSense, false, 48, motors.0, motors.1, off);
            set_audio(Sony::DualSense, false, &mut usb, on, motors == (0, 0));
            assert_eq!((usb[0], usb[1], usb[6], usb[8]), (0x02, wired, 0x64, 0x38));
            assert_eq!((usb[2], usb[38]), (0x80, 0x02));
            // The same shared part over Bluetooth, and the CRC over what is sent.
            let mut report = rumble_report(Sony::DualSense, true, 547, motors.0, motors.1, off);
            set_audio(Sony::DualSense, true, &mut report, on, motors == (0, 0));
            assert_eq!((report[0], report[3], report[8], report[10]), (0x31, flags, 0x64, 0x38));
            assert_eq!((report[4], report[40], report.len()), (0x80, 0x02, 547));
            assert_eq!(report[74..78], crc32(&[&[0xA2], &report[..74]]).to_le_bytes());
        }
        // Nothing playing: as it was.
        let plain = rumble_report(Sony::DualSense, true, 547, 1, 1, off);
        let mut report = plain.clone();
        set_audio(Sony::DualSense, true, &mut report, PadAudio::new(Audio::Untouched, None), true);
        assert_eq!(report, plain);
        for bluetooth in [false, true] {
            let plain = rumble_report(Sony::DualShock4, bluetooth, 78, 1, 1, off);
            let mut report = plain.clone();
            set_audio(Sony::DualShock4, bluetooth, &mut report, on, true);
            assert_eq!(report, plain);
        }
    }

    use crate::speaker;

    /// A pad that was told nothing yet and is to do nothing.
    fn idle() -> Output {
        Output {
            motors: (0, 0),
            triggers: Triggers::default(),
            lightbar: None,
            audio: PadAudio::new(Audio::Untouched, None),
        }
    }

    const LEFT_AT: usize = 22;
    const RIGHT_AT: usize = 11;

    /// The report sent for `next`, which goes out or not, `ms` after `start`;
    /// `None` when none is due.
    fn tell(told: &mut Told, next: Output, went: bool, start: std::time::Instant, ms: u64) -> Option<Vec<u8>> {
        let now = start + std::time::Duration::from_millis(ms);
        told.due(&next, now).then(|| {
            let report = told.report(Sony::DualSense, false, 48, &next);
            told.sent(next, went, now);
            report
        })
    }

    #[test]
    fn a_failed_release_is_sent_again_until_it_goes_out() {
        let start = std::time::Instant::now();
        let active = Triggers { left: [0x21; 11], right: [0x26; 11] };
        for side in [LEFT_AT, RIGHT_AT] {
            let mut told = Told::new(Output { triggers: active, ..idle() });
            let mut wanted = active;
            if side == LEFT_AT { wanted.left = [0; 11] } else { wanted.right = [0; 11] }
            let next = Output { triggers: wanted, ..idle() };
            let mut tell = |went, ms| tell(&mut told, next, went, start, ms);
            for (went, ms) in [(false, 0), (false, 100), (true, 300)] {
                let report = tell(went, ms).unwrap();
                assert_eq!(report[side..side + 11], effect_off());
                let (other, effect) = if side == LEFT_AT { (RIGHT_AT, active.right) } else { (LEFT_AT, active.left) };
                assert_eq!(report[other..other + 11], effect, "the other trigger keeps its effect");
                // Not with every input report in between.
                assert!(went || tell(false, ms + 99).is_none());
            }
            // It went out: that was all.
            assert!(tell(true, 10_000).is_none());
        }
    }

    #[test]
    fn a_new_trigger_effect_wins_over_a_failed_release_and_one_that_may_have_begun_ends() {
        let start = std::time::Instant::now();
        let active = Triggers { left: [0x21; 11], right: [0x26; 11] };
        let mut told = Told::new(Output { triggers: active, ..idle() });
        assert!(tell(&mut told, idle(), false, start, 0).is_some());
        // At once, being another.
        let report = tell(&mut told, Output { triggers: active, ..idle() }, true, start, 1).unwrap();
        assert_eq!((&report[LEFT_AT..LEFT_AT + 11], &report[RIGHT_AT..RIGHT_AT + 11]), (&active.left[..], &active.right[..]));
        // Off, and an effect whose report failed: it may be set.
        assert!(tell(&mut told, idle(), true, start, 2).is_some());
        assert!(tell(&mut told, Output { triggers: active, ..idle() }, false, start, 3).is_some());
        let report = tell(&mut told, idle(), true, start, 4).unwrap();
        assert_eq!((&report[LEFT_AT..LEFT_AT + 11], &report[RIGHT_AT..RIGHT_AT + 11]), (&effect_off()[..], &effect_off()[..]));
        // An explicit off is nothing to release.
        let off = Output { triggers: Triggers { left: effect_off(), right: effect_off() }, ..idle() };
        assert!(tell(&mut told, off, true, start, 5).is_some());
        assert!(tell(&mut told, off, true, start, 10_000).is_none());
    }

    #[test]
    fn a_pad_that_takes_nothing_is_told_ever_less_often() {
        let start = std::time::Instant::now();
        let mut told = Told::new(idle());
        let on = Output { motors: (0x8000, 0x8000), ..idle() };
        let tries: Vec<u64> = (0..6_000).step_by(100).filter(|&ms| tell(&mut told, on, false, start, ms).is_some()).collect();
        assert_eq!(tries, [0, 100, 300, 700, 1500, 2500, 3500, 4500, 5500]);
        // A change is told at once, and the count begins again with the first
        // that goes out.
        assert!(tell(&mut told, idle(), true, start, 5_501).is_some());
        assert!(tell(&mut told, on, false, start, 5_502).is_some());
        assert!(tell(&mut told, on, true, start, 5_602).is_some());
    }

    #[test]
    fn a_failed_stop_of_the_motors_is_sent_again() {
        let start = std::time::Instant::now();
        let mut told = Told::new(idle());
        assert!(tell(&mut told, idle(), true, start, 0).is_none());
        let report = tell(&mut told, Output { motors: (0x8000, 0x4000), ..idle() }, true, start, 1).unwrap();
        assert!(report[3] > 0 && report[4] > report[3]);
        for (went, ms) in [(false, 2), (false, 102), (true, 302)] {
            assert_eq!(tell(&mut told, idle(), went, start, ms).unwrap()[3..5], [0, 0]);
        }
        assert!(tell(&mut told, idle(), true, start, 10_000).is_none());
        // The light bar and the mute light may have got there.
        let lit = Output {
            lightbar: Some([1, 2, 3]),
            audio: PadAudio::new(Audio::Untouched, Some(true)),
            ..idle()
        };
        assert!(tell(&mut told, lit, false, start, 10_001).is_some());
        assert_eq!(told.pad.lightbar, Some([1, 2, 3]));
        assert_eq!(speaker::mute_light(told.pad.audio.mute_light, false), Some(false));
        let dark = Output { audio: PadAudio::new(Audio::Untouched, Some(false)), ..idle() };
        for (went, ms) in [(false, 10_002), (true, 10_202)] {
            let report = tell(&mut told, dark, went, start, ms).unwrap();
            assert_eq!((report[2] & 0x01, report[9]), (0x01, 0));
        }
        assert_eq!(told.pad.audio.mute_light, Some(false));
    }

    /// The speaker's path through reports that fail: what the pad is sent, and
    /// whether the title's main output is left out.
    #[test]
    fn a_failed_report_never_leaves_the_speaker_on_nor_the_sounds_nowhere() {
        const ID: u64 = 80;
        let _routing = speaker::ROUTING.lock().unwrap_or_else(std::sync::PoisonError::into_inner);
        speaker::test(true);
        let device = darner_sound::controller::Container::new(1);
        speaker::own(Some(ID), device);
        speaker::headphones(ID, false);
        let start = std::time::Instant::now();
        let mut told = Told::new(idle());
        // One turn of the player and of the reader: the report's enable bits
        // and path, if one is sent, and whether the sounds are the pad's.
        let turn = |told: &mut Told, went: bool, ms: u64| {
            speaker::route(Some(ID));
            let audio = PadAudio::new(speaker::audio(ID, told.pad.audio.speaker, false), None);
            let report = tell(told, Output { audio, ..idle() }, went, start, ms);
            speaker::path_set(ID, told.speaker_on);
            (report.map(|r| (r[1] & 0xA0, r[8] & 0x30)), speaker::routed())
        };
        const ON: Option<(u8, u8)> = Some((0xA0, 0x30));
        const BACK: Option<(u8, u8)> = Some((0x80, 0));
        // The first does not go out: the main output has the sounds, and an
        // unchanged one that does gives them to the pad.
        assert_eq!(turn(&mut told, false, 0), (ON, false));
        assert_eq!(turn(&mut told, false, 50), (None, false));
        assert_eq!(turn(&mut told, true, 200), (ON, true));
        assert_eq!(turn(&mut told, true, 201), (None, true));
        // Headphones: off at once, and told until the pad took it.
        speaker::headphones(ID, true);
        assert!(!speaker::routed());
        assert_eq!(turn(&mut told, false, 300), (BACK, false));
        assert_eq!(turn(&mut told, false, 350), (None, false));
        assert_eq!(turn(&mut told, false, 500), (BACK, false));
        // The game closes meanwhile: the speaker is still to be given back.
        assert_eq!(speaker::audio(ID, told.pad.audio.speaker, true), Audio::Restored);
        assert_eq!(turn(&mut told, true, 900), (BACK, false));
        assert!(matches!(turn(&mut told, true, 901), (Some((0, 0)), false)));
        assert_eq!(turn(&mut told, true, 10_000), (None, false));
        assert_eq!(speaker::audio(ID, told.pad.audio.speaker, true), Audio::Untouched);
        // Out again, and in while the report that turns it on fails: it may
        // have arrived.
        speaker::headphones(ID, false);
        assert_eq!(turn(&mut told, false, 10_001), (ON, false));
        speaker::headphones(ID, true);
        assert_eq!(turn(&mut told, true, 10_002), (BACK, false));
        // Another pad has the speaker: this one gives it back, and takes it
        // again from the start.
        speaker::headphones(ID, false);
        assert_eq!(turn(&mut told, true, 10_003), (ON, true));
        speaker::own(None, None);
        assert!(!speaker::routed() && !speaker::armed());
        // Back before this reader's next turn: the pad still has it on.
        speaker::own(Some(ID), device);
        speaker::headphones(ID, false);
        assert_eq!(turn(&mut told, true, 10_005), (None, true));
        speaker::own(None, None);
        assert_eq!(turn(&mut told, false, 10_006), (BACK, false));
        assert_eq!(turn(&mut told, true, 10_206), (BACK, false));
        speaker::route(None);
        speaker::test(false);
    }

    /// Pads coming and going as the scan and the readers see them, with the
    /// sound output still open: nothing of the hooks stays on without a
    /// DualSense that is known to be on it.
    #[test]
    fn the_audio_hooks_follow_the_pads_that_are_open() {
        // (The list of pads is the process's.)
        if !crate::alone(concat!(module_path!(), "::the_audio_hooks_follow_the_pads_that_are_open"), &[]) {
            return;
        }
        speaker::test(true);
        let [first, second] = [1, 2].map(|id| darner_sound::controller::Container::new(id).unwrap());
        // The player's turn on an output that Windows lists: whose speaker it is, and the hooks.
        let turn = |output| {
            let owner = speaker::usb_owner(output);
            speaker::route(owner);
            (owner, speaker::armed())
        };
        const NOBODYS: (Option<u64>, bool) = (None, false);
        // No pad; one that is no DualSense on a cable.
        assert_eq!(turn(first), NOBODYS);
        host::insert_test_pad(9201, true);
        assert_eq!(turn(first), NOBODYS);
        host::insert_test_pad_at(9202, true, true, Some(first));
        assert_eq!(turn(first), (Some(9202), true));
        // A second on a cable: no telling which the player holds.
        host::insert_test_pad_at(9203, true, true, Some(second));
        assert!(!speaker::armed(), "at once");
        assert_eq!([first, second].map(turn), [NOBODYS; 2]);
        // The first goes, and Windows keeps its output: the second plays on its own alone.
        host::on_pad_disconnected(9202);
        assert!(speaker::owned_elsewhere(Some(first)) && !speaker::owned_elsewhere(Some(second)));
        assert_eq!(turn(second), (Some(9203), true));
        assert_eq!(turn(first), NOBODYS);
        host::on_pad_disconnected(9203);
        assert_eq!([first, second].map(turn), [NOBODYS; 2]);
        // Connected again; then one that Windows says nothing of: no output is known as its.
        host::insert_test_pad_at(9204, true, true, Some(first));
        assert_eq!(turn(first), (Some(9204), true));
        host::on_pad_disconnected(9204);
        assert!(!speaker::armed(), "at once");
        host::insert_test_pad_at(9205, true, true, None);
        assert_eq!(turn(first), NOBODYS);
        host::on_pad_disconnected(9205);
        host::on_pad_disconnected(9201);
    }

    /// The light bar, the triggers and the end of a rumble leave the haptics that go as sound alone; only motors that run take the actuators.
    #[test]
    fn a_wired_dualsense_gets_the_rumble_flags_only_with_motors_that_run() {
        let red = Some([255, 0, 0]);
        let on = Triggers { left: [0x01; 11], right: Trigger::default() };
        // (Under 0x100 is nothing for the pad, which takes the upper byte.)
        for still in [(0, 0), (0xFF, 0x80)] {
            for (triggers, light, others) in [(Triggers::default(), None, 0), (Triggers::default(), red, 0), (on, red, 0x08)] {
                let r = rumble_report_with_lightbar(Sony::DualSense, false, 48, still.0, still.1, triggers, light);
                assert_eq!((r[1], r[3], r[4]), (others, 0, 0));
                assert_eq!(r[2] & 0x04 != 0, light.is_some());
            }
        }
        for run in [(0x100, 0), (0, 0x100), (0xFFFF, 0xFFFF)] {
            assert_eq!(rumble_report(Sony::DualSense, false, 48, run.0, run.1, Triggers::default())[1], 0x03);
        }
        // What the reader sends: the motors run, stop, and the light changes.
        let light = Output { lightbar: red, ..idle() };
        let mut told = Told::new(idle());
        for (next, flags) in [(Output { motors: (0x8000, 0), ..idle() }, 0x03), (idle(), 0), (light, 0)] {
            assert_eq!(told.report(Sony::DualSense, false, 48, &next)[1], flags);
            told.sent(next, true, std::time::Instant::now());
        }
        // Over Bluetooth, and on a DualShock 4, as it was.
        assert_eq!(rumble_report(Sony::DualSense, true, 78, 0, 0, Triggers::default())[3], 0x03);
        assert_eq!(rumble_report(Sony::DualShock4, false, 32, 0, 0, Triggers::default())[1], 0x01);
    }

    #[test]
    fn dualsense_reports_carry_trigger_effects() {
        let triggers = Triggers {
            right: [0x06, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10],
            left: [0x03, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20],
        };
        let r = rumble_report(Sony::DualSense, false, 48, 0, 0, triggers);
        assert_eq!(r[1], 0x04 | 0x08);
        assert_eq!(&r[11..22], &triggers.right);
        assert_eq!(&r[22..33], &triggers.left);

        // Bluetooth moves the shared part three bytes in, so the effects do
        // too.
        let r = rumble_report(Sony::DualSense, true, 547, 0, 0, triggers);
        assert_eq!(r[3], 0x03 | 0x04 | 0x08);
        assert_eq!(&r[13..24], &triggers.right);
        assert_eq!(&r[24..35], &triggers.left);

        // The DualShock 4 has no adaptive triggers; only the motors.
        let r = rumble_report(Sony::DualShock4, false, 32, 0, 0, triggers);
        assert_eq!(r[1], 0x01);
        assert!(r[2..].iter().all(|&b| b == 0));
    }

    #[test]
    fn title_presets_encode_multi_position_and_lightbar() {
        let pistol = title_presets::resistance([1, 1, 1, 1, 1, 1, 1, 1, 2, 1]);
        assert_eq!(pistol[0], 0x21);
        assert_eq!(&pistol[1..3], &[0xFF, 0x03]);
        // Zone 8 has strength 2 (encoded 1), others have strength 1 (encoded 0).
        let packed = u32::from_le_bytes(pistol[3..7].try_into().unwrap());
        assert_eq!((packed >> (3 * 8)) & 0x7, 1);
        assert_eq!((packed >> (3 * 7)) & 0x7, 0);

        let brake = title_presets::resistance(title_presets::VEH_BRAKE_HEAVY);
        assert_eq!(brake[0], 0x21);
        // Zones 0..=2 disabled (0), zones 3..=9 enabled -> 0b11_1111_1000 = 0x03F8.
        assert_eq!(&brake[1..3], &[0xF8, 0x03]);

        let usb = rumble_report_with_lightbar(
            Sony::DualSense,
            false,
            48,
            0,
            0,
            Triggers::default(),
            Some(title_presets::LIGHTBAR_MAGENTA),
        );
        assert_eq!(usb[2] & 0x04, 0x04);
        assert_eq!(&usb[45..48], &[0xF3, 0x30, 0xD9]);

        let bt = rumble_report_with_lightbar(
            Sony::DualSense,
            true,
            547,
            0,
            0,
            Triggers::default(),
            Some(title_presets::LIGHTBAR_RED),
        );
        assert_eq!(bt[4] & 0x04, 0x04);
        assert_eq!(&bt[47..50], &[0xFF, 0x00, 0x00]);
    }

    #[test]
    fn dualshock4_lightbar_report_sets_rgb_over_usb_and_bluetooth_and_resets_on_exit() {
        // USB report 0x05: flags at [1] (0x01 rumble | 0x02 LED = 0x03), RGB at [6..9].
        let usb = rumble_report_with_lightbar(
            Sony::DualShock4,
            false,
            32,
            0x8000,
            0x4000,
            Triggers::default(),
            Some(title_presets::LIGHTBAR_MAGENTA),
        );
        assert_eq!(usb[0], 0x05);
        assert_eq!(usb[1], 0x03);
        assert_eq!((usb[4], usb[5]), (0x40, 0x80));
        assert_eq!(&usb[6..9], &title_presets::LIGHTBAR_MAGENTA);

        // Bluetooth report 0x11: flags at [3] (0x03), RGB at [8..11], valid CRC-32 at [74..78].
        let bt = rumble_report_with_lightbar(
            Sony::DualShock4,
            true,
            547,
            0x2000,
            0x1000,
            Triggers::default(),
            Some(title_presets::LIGHTBAR_RED),
        );
        assert_eq!(bt[0], 0x11);
        assert_eq!(bt[1], 0xC0);
        assert_eq!(bt[3], 0x03);
        assert_eq!((bt[6], bt[7]), (0x10, 0x20));
        assert_eq!(&bt[8..11], &title_presets::LIGHTBAR_RED);
        let crc = crc32(&[&[0xA2], &bt[..74]]);
        assert_eq!(&bt[74..78], &crc.to_le_bytes());

        // Exit release with reset_lightbar = true restores default PlayStation blue.
        let reset_usb = release_report(Sony::DualShock4, false, 32, true);
        assert_eq!(reset_usb[1], 0x03);
        assert_eq!((reset_usb[4], reset_usb[5]), (0, 0));
        assert_eq!(&reset_usb[6..9], &LIGHTBAR_DEFAULT);

        // Without a lightbar colour, LED flag stays clear (0x01).
        let no_led = rumble_report(Sony::DualShock4, false, 32, 0x8000, 0, Triggers::default());
        assert_eq!(no_led[1], 0x01);
        assert_eq!(&no_led[6..9], &[0, 0, 0]);
    }

    #[test]
    fn sony_pads_are_known_by_vendor_and_product() {
        assert_eq!(Sony::of(0x054C, 0x0CE6), Some(Sony::DualSense));
        assert_eq!(Sony::of(0x054C, 0x0DF2), Some(Sony::DualSense));
        assert_eq!(Sony::of(0x054C, 0x05C4), Some(Sony::DualShock4));
        assert_eq!(Sony::of(0x054C, 0x09CC), Some(Sony::DualShock4));
        assert_eq!(Sony::of(0x054C, 0x0BA0), Some(Sony::DualShock4));
        assert_eq!(Sony::of(0x054C, 0x0268), None); // DualShock 3
        assert_eq!(Sony::of(0x045E, 0x0B12), None);
    }

    #[test]
    fn env_parsers_trim_cmd_trailing_spaces() {
        // Windows cmd `set VAR=0 && ...` leaves a trailing space on the value.
        assert_eq!(parse_trigger_setting(None), TriggerSetting::Auto);
        assert_eq!(parse_trigger_setting(Some("")), TriggerSetting::Auto);
        assert_eq!(parse_trigger_setting(Some("   ")), TriggerSetting::Auto);
        assert_eq!(parse_trigger_setting(Some("0")), TriggerSetting::Off);
        assert_eq!(parse_trigger_setting(Some("0 ")), TriggerSetting::Off);
        assert_eq!(parse_trigger_setting(Some(" off ")), TriggerSetting::Off);
        assert_eq!(parse_trigger_setting(Some("FALSE")), TriggerSetting::Off);
        assert_eq!(parse_trigger_setting(Some("1 ")), TriggerSetting::ForceOn);
        assert_eq!(parse_trigger_setting(Some(" true ")), TriggerSetting::ForceOn);
        assert_eq!(parse_trigger_setting(Some("2 ")), TriggerSetting::Test);
        assert_eq!(parse_trigger_setting(Some(" 3 ")), TriggerSetting::Demo);

        assert_eq!(parse_dualsense_mode(None), Mode::Auto);
        assert_eq!(parse_dualsense_mode(Some("0 ")), Mode::Off);
        assert_eq!(parse_dualsense_mode(Some(" off ")), Mode::Off);
        assert_eq!(parse_dualsense_mode(Some("1 ")), Mode::Both);
        assert_eq!(parse_dualsense_mode(Some(" Native ")), Mode::Native);
        assert_eq!(parse_dualsense_mode(Some("oops")), Mode::Auto);

    }

    #[test]
    fn exit_release_report_releases_both_triggers_and_stops_motors() {
        let usb = release_report(Sony::DualSense, false, 48, false);
        assert_eq!(usb[0], 0x02);
        assert_eq!(usb[1], 0x04 | 0x08); // no rumble mode: motors off
        assert_eq!(usb[2] & 0x04, 0); // lightbar untouched
        assert_eq!((usb[3], usb[4]), (0, 0)); // motors off
        assert_eq!(&usb[11..22], &effect_off()); // R2 off (0x05)
        assert_eq!(&usb[22..33], &effect_off()); // L2 off (0x05)

        let bt = release_report(Sony::DualSense, true, 547, true);
        assert_eq!(bt[0], 0x31);
        assert_eq!(bt[3], 0x03 | 0x04 | 0x08);
        assert_eq!(bt[4] & 0x04, 0x04); // lightbar reset requested
        assert_eq!((bt[5], bt[6]), (0, 0));
        assert_eq!(&bt[13..24], &effect_off());
        assert_eq!(&bt[24..35], &effect_off());
        assert_eq!(&bt[47..50], &LIGHTBAR_DEFAULT);
        let crc = crc32(&[&[0xA2], &bt[..74]]);
        assert_eq!(&bt[74..78], &crc.to_le_bytes());

        let ds4 = release_report(Sony::DualShock4, false, 32, false);
        assert_eq!(&ds4[..6], &[0x05, 0x01, 0x00, 0x00, 0x00, 0x00]);
    }

    fn pads() -> Vec<(u64, PadState)> {
        let mut out = Vec::new();
        pads_into(&mut out);
        out
    }

    /// With a pad connected: sends the fixed test effect (feedback on the
    /// right trigger, a weapon stop on the left) for a few seconds. A pad that
    /// takes it is easy to tell from one that does not.
    #[test]
    #[ignore = "needs a pad: cargo test -p darner-input connected_playstation_triggers -- --ignored --nocapture"]
    fn connected_playstation_triggers() {
        use std::time::{Duration, Instant};
        // The setting is read once, and nothing else has asked yet.
        // SAFETY: this test runs by itself; no other thread reads the environment.
        unsafe { std::env::set_var("DARNER_DS_TRIGGERS", "2") };
        let found = Instant::now();
        while pads().is_empty() && found.elapsed() < Duration::from_secs(5) {
            std::thread::sleep(Duration::from_millis(100));
        }
        eprintln!("sending the fixed trigger effect for 8 seconds");
        std::thread::sleep(Duration::from_secs(8));
    }

    #[test]
    fn zero_strength_vibration_releases_trigger_off() {
        // Mode 0x26 with strength 0 must emit effect_off (0x05), not an
        // all-zones-enabled payload with force=0 (which DualSense latches stiff).
        let zero_vib = crate::ps5_trigger::encode(crate::ps5_trigger::Trigger::Vibration {
            position: 0,
            amplitude: 0,
            frequency: 40,
        });
        assert_eq!(zero_vib, effect_off());
        let active = Triggers {
            left: [0; 11],
            right: zone_effect(0x26, 4, 54),
        };
        let released = resolve_trigger_transition(active, Triggers::default());
        assert_eq!(released.right, effect_off());
    }

    #[test]
    fn lightbar_color_parser_supports_off_and_named_presets() {
        assert_eq!(parse_lightbar_color("off"), Some([0, 0, 0]));
        assert_eq!(parse_lightbar_color(" OFF "), Some([0, 0, 0]));
        assert_eq!(parse_lightbar_color("blue"), Some(LIGHTBAR_DEFAULT));
        assert_eq!(parse_lightbar_color("#FF0080"), Some([0xFF, 0x00, 0x80]));
        assert_eq!(parse_lightbar_color("red "), Some(title_presets::LIGHTBAR_RED));
        assert_eq!(parse_lightbar_color("invalid"), None);
    }

    #[test]
    fn shutdown_is_idempotent_uninitialized_and_through_disconnect_with_active_trigger() {
        use std::sync::atomic::Ordering;
        use std::time::{Duration, Instant};

        let this = concat!(module_path!(), "::shutdown_is_idempotent_uninitialized_and_through_disconnect_with_active_trigger");
        if !crate::alone(this, &[]) {
            return;
        }

        // 1. Repeated shutdown when the PS5 backend was never initialized:
        //    idempotent, returns false, and never spawns the haptics thread.
        crate::shut_down();
        crate::shut_down();
        assert!(!stop_rumble());
        assert!(!crate::haptics::player_started_for_test());
        assert_eq!(triggers(), Triggers::default());

        // Reset releasing flag for the active-trigger disconnect & shutdown scenarios.
        RELEASING.store(false, Ordering::Release);
        crate::haptics::reset_for_test();

        // 2. Pad connects (partial init: state = None) while an adaptive trigger
        //    and dynamic lightbar are active, then disconnects mid-effect.
        let weapon = crate::ps5_trigger::encode(crate::ps5_trigger::Trigger::Weapon {
            start: 2,
            end: 6,
            strength: 8,
        });
        let active = Triggers {
            left: [0; 11],
            right: weapon,
        };
        host::insert_test_pad(9001, true);
        *HOOKED
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner) = active;
        *TITLE_LIGHTBAR
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner) =
            Some(title_presets::LIGHTBAR_RED);
        assert_eq!(triggers(), active);
        assert_eq!(lightbar(), Some(title_presets::LIGHTBAR_RED));

        host::on_pad_disconnected(9001);
        assert!(!CONNECTED_NOW.load(Ordering::Acquire));
        assert_eq!(triggers(), Triggers::default());
        assert_eq!(lightbar(), None);
        // Any active trigger transitions cleanly to DualSense mode 0x05 (off).
        let transition = resolve_trigger_transition(active, triggers());
        assert_eq!(transition.right, effect_off());

        // Repeated shutdown after disconnect must remain a fast no-op.
        crate::shut_down();
        crate::shut_down();
        assert!(!stop_rumble());

        // 3. Concurrent disconnect during shutdown while a trigger is active
        //    (e.g. host_gpu_failed + PadReleaseGuard unwinding simultaneously):
        //    first shutdown wakes promptly on disconnect, second is a no-op.
        RELEASING.store(false, Ordering::Release);
        crate::haptics::reset_for_test();
        host::insert_test_pad(9002, true);
        *HOOKED
            .lock()
            .unwrap_or_else(std::sync::PoisonError::into_inner) = active;
        let disconnector = std::thread::spawn(|| {
            std::thread::sleep(Duration::from_millis(15));
            let rel = release_report(Sony::DualSense, false, 48, true);
            assert_eq!(&rel[11..22], &effect_off());
            assert_eq!(&rel[22..33], &effect_off());
            host::on_pad_disconnected(9002);
        });
        let started = Instant::now();
        assert!(stop_rumble());
        assert!(
            started.elapsed() < Duration::from_millis(200),
            "shutdown should wake promptly when the pad finishes releasing"
        );
        disconnector.join().unwrap();
        // Second and third shutdown calls (e.g. PadReleaseGuard drop) are idempotent.
        crate::shut_down();
        assert!(!stop_rumble());
        assert_eq!(triggers(), Triggers::default());
    }

    /// With a pad connected: rumbles each PlayStation pad for a second, then
    /// prints every change of state for `DARNER_PAD_SECONDS` (default 20).
    #[test]
    #[ignore = "needs a pad: cargo test -p darner-input connected_playstation_pads -- --ignored --nocapture"]
    fn connected_playstation_pads() {
        use std::time::{Duration, Instant};
        let found = Instant::now();
        while pads().is_empty() && found.elapsed() < Duration::from_secs(5) {
            std::thread::sleep(Duration::from_millis(100));
        }
        let ids: Vec<u64> = pads().iter().map(|&(id, _)| id).collect();
        eprintln!("PlayStation pads: {ids:?}");
        for &id in &ids {
            rumble(id, crate::Feedback::current().motors(0xFFFF, 0x8000));
        }
        std::thread::sleep(Duration::from_secs(1));
        for &id in &ids {
            rumble(id, crate::feedback::Motors::default());
        }
        let seconds = std::env::var("DARNER_PAD_SECONDS")
            .ok()
            .and_then(|s| s.trim().parse().ok())
            .unwrap_or(20);
        let end = Instant::now() + Duration::from_secs(seconds);
        let mut last = Vec::new();
        while Instant::now() < end {
            let now = pads();
            if now != last {
                for (id, pad) in &now {
                    eprintln!(
                        "pad {id}: buttons {:#06x} lt {:.2} rt {:.2} left ({:.2}, {:.2}) right ({:.2}, {:.2})",
                        pad.buttons,
                        pad.left_trigger,
                        pad.right_trigger,
                        pad.left_x,
                        pad.left_y,
                        pad.right_x,
                        pad.right_y
                    );
                }
                last = now;
            }
            std::thread::sleep(Duration::from_millis(8));
        }
    }
}

#[test]
fn one_trigger_has_its_own_strength_or_that_of_both() {
    use TriggerRow::*;
    // (Other tests ask for the strength too.)
    if !crate::alone(concat!(module_path!(), "::one_trigger_has_its_own_strength_or_that_of_both"), &[]) {
        return;
    }
    let now = || [L2, R2].map(side_intensity);
    set_trigger_strength(Both, "weak");
    set_trigger_strength(L2, "same");
    set_trigger_strength(R2, "off");
    assert_eq!(now(), [Intensity::Weak, Intensity::Off]);
    set_trigger_strength(Both, "strong");
    set_trigger_strength(R2, "medium");
    assert_eq!(now(), [Intensity::Strong, Intensity::Medium]);
    set_trigger_strength(R2, "same");
    assert_eq!(now(), [Intensity::Strong; 2]);
}
