//! The game's general volume for each kind of output: one for headphones, one for speakers, and the game is given the one of the output the player
//! chose (`game_output`). With Windows' output it keeps its own.
//!
//! It is given once, when the output or its volume is chosen, so that the game's own slider works on from there. Until the world is drawn it goes
//! into every block of settings the engine makes current, for the game takes its volume from the player's profile then. (As in Polka.)
use std::sync::atomic::{AtomicBool, Ordering::*};

use super::*;

/// The game's general volume, 0 to 10: the first of the block's settings of sound (they are copied from there at +0x1D7_0774), that of the effects
/// after it.
const GENERAL: usize = 0x30;

/// The options it comes from.
const OF: [Ours; 3] = [Ours::GameOutput, Ours::HeadphonesVolume, Ours::SpeakersVolume];

/// The world was drawn, and the volume was given once more for it.
static GIVEN: AtomicBool = AtomicBool::new(false);

/// The general volume for the output the player chose; none: the game's own.
fn wanted(opts: &[Opt]) -> Option<f64> {
    let of = |what: Ours| {
        let o = opts.iter().find(|o| o.def.target == Target::Ours(what))?;
        // (What it is by itself is one of its choices.)
        o.value().or_else(|| o.def.choices.iter().find(|c| c.text == what.usual()).map(|c| c.value))
    };
    match of(Ours::GameOutput)? as u32 {
        1 => of(Ours::HeadphonesVolume),
        2 => of(Ours::SpeakersVolume),
        _ => None,
    }
}

/// Whether the volume hangs on this option.
pub(super) fn is_of(target: Target) -> bool {
    matches!(target, Target::Ours(what) if OF.contains(&what))
}

/// The engine is about to make `block` current. What it got, for the log.
///
/// # Safety
/// As for [`super::applying`].
pub(super) unsafe fn applying(opts: &[Opt], block: Block) -> Option<String> {
    if GIVEN.load(Acquire) {
        return None;
    }
    // SAFETY: by contract; read in the engine's code.
    unsafe { put(wanted(opts)?, block) }
}

/// The player changed one of the options, or the world was drawn for the first time: into a copy of the engine's settings, if it is another than there.
///
/// # Safety
/// As for [`super::changing`].
pub(super) unsafe fn changing(opts: &[Opt], changed: &[&str], block: Block) -> Option<String> {
    let ours = |key: &&str| opts.iter().any(|o| o.def.key == *key && is_of(o.def.target));
    if !changed.iter().any(ours) {
        return None;
    }
    // SAFETY: by contract; read in the engine's code.
    unsafe { put(wanted(opts)?, block) }
}

unsafe fn put(volume: f64, block: Block) -> Option<String> {
    // SAFETY: by contract.
    unsafe {
        let was = block.get(GENERAL, Kind::U32);
        block.put(GENERAL, Kind::U32, volume);
        (was != volume).then(|| format!("the general volume = {volume} (it had {was})"))
    }
}

/// Once a frame: the first time after the world was drawn the volume is given again, for the player's profile may have changed it meanwhile.
pub(super) fn frame() {
    if GIVEN.load(Relaxed) || !crate::render::frames::world_drawn() {
        return;
    }
    GIVEN.store(true, Release);
    if let Some(s) = state().as_mut() {
        s.changed.push(KEY);
        CHANGED.store(true, Release);
    }
}

/// The option that stands for all three where one is named.
const KEY: &str = "game_output";

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn each_output_has_its_volume_and_windows_the_games() {
        let of = |text: &str| {
            let mut all = options(Path::new("settings.ini"), &file::File::parse(text));
            // (Whoever runs the tests may have some of the variables.)
            all.iter_mut().for_each(|o| o.env = None);
            all
        };
        let mut block = vec![0u8; BLOCK_SIZE];
        let b = Block(block.as_mut_ptr());
        let mut now = |text: &str, changed: &[&str]| {
            // SAFETY: a block of this test's.
            unsafe {
                b.put(GENERAL, Kind::U32, 7.0);
                changing(&of(text), changed, b);
                b.get(GENERAL, Kind::U32)
            }
        };
        let any = [KEY];
        assert_eq!(now("", &any), 7.0);
        assert_eq!(now("game_output = windows\nheadphones_volume = 3\n", &any), 7.0);
        assert_eq!(now("game_output = headphones\n", &any), 5.0);
        assert_eq!(now("game_output = headphones\nheadphones_volume = 0\n", &["headphones_volume"]), 0.0);
        assert_eq!(now("game_output = speakers\n", &any), 10.0);
        assert_eq!(now("game_output = speakers\nspeakers_volume = 4\n", &["gamma", "speakers_volume"]), 4.0);
        assert_eq!(now("game_output = speakers\n", &["gamma"]), 7.0, "another change leaves it alone");
        // Before the world every block gets it, and nothing else in it changes.
        // SAFETY: as above.
        unsafe {
            b.put(GENERAL, Kind::U32, 7.0);
            assert!(applying(&of("game_output = headphones\n"), b).is_some());
            assert_eq!(b.get(GENERAL, Kind::U32), 5.0);
            assert!(applying(&of(""), b).is_none());
        }
        assert_eq!(block.iter().filter(|&&byte| byte != 0).count(), 1);
    }
}
