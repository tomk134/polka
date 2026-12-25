//! The row that switches the neural pass on. All else about it are settings like any other (`neural_rendering_*` in `darner_game::settings`), which
//! [`super::look`] puts on the same page.
use std::path::Path;

const ROWS: &[(&str, &str, &str)] = &[(
    "enabled",
    "Enable DLSS 5",
    "Turns on NVIDIA's DLSS 5 neural rendering. After the frame has been upscaled, an AI model works on the finished picture and adjusts its light and fine detail; the rows below set how much, and how much of it each kind of thing takes. It costs extra GPU time, so expect fewer frames per second. It needs DLSS as the upscaler, or FSR or DittoSR with frame generation on. If NVIDIA's library refuses (card, driver or model too old), the picture stays as it is without it and the status line says why. Default: Off.",
)];
pub(super) fn rows() -> impl Iterator<Item = &'static str> {
    ROWS.iter().map(|r| r.0)
}
fn idx(k: &str) -> usize {
    ROWS.iter().position(|r| r.0 == k).expect("known NR row")
}
pub(super) fn label(k: &str) -> String {
    ROWS[idx(k)].1.into()
}
/// Whether it is on is a setting of this program (`neural_rendering`).
const ENABLED: &str = "neural_rendering";
fn enabled() -> usize {
    crate::settings::shown().iter().find(|o| o.def.key == ENABLED).map_or(0, |o| match &o.fixed {
        Some((value, _)) => usize::from(value == "on"),
        None => o.pick.unwrap_or(0),
    })
}

pub(super) struct Row {
    pub values: Vec<String>,
    pub at: usize,
    pub help: String,
}
pub(super) fn default_index(_: &str) -> usize {
    0
}
pub(super) fn row(key: &str) -> Row {
    Row { values: vec!["Off".into(), "On".into()], at: enabled(), help: ROWS[idx(key)].2.into() }
}
/// Darner's menu kept the rest in a file of its own.
pub(super) fn load(path: &Path) {
    let old = path.with_file_name("dlss5.ini");
    if old.is_file() {
        tracing::info!("settings: {} is not read any more: DLSS 5 has its settings in {} (neural_rendering_*)", old.display(), path.display());
    }
}
pub(super) fn set(_: &Path, key: &str, index: Option<usize>) -> Result<(), String> {
    match key {
        "enabled" => crate::settings::choose(ENABLED, index),
        _ => Err("Invalid neural option".into()),
    }
}

/// Whether a setting is about how the model works; the others say how much of it one kind of thing takes.
pub(super) fn works(key: &str) -> bool {
    ["scale", "style", "strength", "detail", "local_tone", "skin_detail", "auto_mask", "ui_correction", "preset", "show"].iter().any(|k| key.strip_prefix("neural_rendering_") == Some(k))
}

#[test]
fn what_a_thing_takes_is_told_from_how_the_model_works() {
    use darner_game::settings::{NEURAL_PARTS, Neural, SETTINGS, Target};
    let of = |part: bool| SETTINGS.iter().filter(|s| s.key.starts_with("neural_rendering_") && matches!(s.target, Target::Neural(Neural::Part(_))) == part).collect::<Vec<_>>();
    assert_eq!(of(true).len(), NEURAL_PARTS);
    assert!(of(true).iter().all(|s| !works(s.key)) && of(false).iter().all(|s| works(s.key)));
    assert_eq!(of(false).len(), 10);
}
