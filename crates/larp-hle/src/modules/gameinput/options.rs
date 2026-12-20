//! The controller's options of the F10 menu: the PS5 version's own, which the
//! Xbox build's menus leave out, each on until it is turned off, and how the
//! pad is reached.

use std::sync::atomic::{AtomicU32, Ordering};

use larp_game::settings::ControllerOption;

/// No choice made: the default.
const NONE: u32 = u32::MAX;
/// The choices, as `f32` bits (none of which is [`NONE`]).
static CHOSEN: [AtomicU32; 25] = [const { AtomicU32::new(NONE) }; 25];

/// What was chosen; `None` leaves the default.
pub(super) fn chosen(option: ControllerOption) -> Option<f32> {
    let bits = CHOSEN[option as usize].load(Ordering::Relaxed);
    (bits != NONE).then(|| f32::from_bits(bits))
}

/// Whether one of the switches is on.
pub(super) fn on(option: ControllerOption) -> bool {
    chosen(option) != Some(0.0)
}

/// Sets `option`, at once.
pub fn set(option: ControllerOption, value: Option<f32>) {
    CHOSEN[option as usize].store(value.filter(|v| v.is_finite()).map_or(NONE, f32::to_bits), Ordering::Relaxed);
    if option == ControllerOption::MuteButton && value != Some(1.0) {
        super::speaker::unmute();
    }
    #[cfg(windows)]
    if option == ControllerOption::SpeedLimiter {
        super::playstation::sync_active_hooks();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn options_are_on_until_turned_off_and_apart() {
        assert!(on(ControllerOption::LightBar));
        set(ControllerOption::LightBar, Some(0.0));
        assert!(!on(ControllerOption::LightBar) && on(ControllerOption::CopScanner));
        set(ControllerOption::LightBar, Some(1.0));
        assert!(on(ControllerOption::LightBar));
        set(ControllerOption::LightBar, None);
        assert_eq!(chosen(ControllerOption::LightBar), None);
        assert_eq!(ControllerOption::GyroInvert as usize, CHOSEN.len() - 1);
    }
}
