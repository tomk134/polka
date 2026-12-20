use super::*;
use crate::settings::menu::{BACK, CONFIRM, RIGHT, TOGGLE, input};
use crate::settings::{install, options, save_choice};

/// Runs the test in a process of its own: the options' live values, the
/// settings and the menu are process-wide. True in that process.
fn alone(vars: &[(&str, &str)]) -> bool {
    const CHILD: &str = "LARP_TEST_SETTINGS_SYNC";
    if std::env::var_os(CHILD).is_some() {
        return true;
    }
    let output = std::process::Command::new(std::env::current_exe().unwrap())
        .args(["--exact", std::thread::current().name().unwrap(), "--nocapture"])
        .env(CHILD, "1")
        .env("LARP_MNK", "0")
        .envs(vars.iter().copied())
        .output()
        .unwrap();
    let stdout = String::from_utf8_lossy(&output.stdout);
    assert!(
        output.status.success() && stdout.contains("1 passed;"),
        "{stdout}{}",
        String::from_utf8_lossy(&output.stderr)
    );
    false
}

struct Game(PathBuf);

impl Game {
    fn start(text: &str) -> Game {
        let path = std::env::temp_dir().join(format!("larp-sync-{}.ini", std::process::id()));
        std::fs::write(&path, text).unwrap();
        let file = file::File::parse(text);
        let opts = options(&path, &file);
        install(path.clone(), file, opts);
        state().as_mut().unwrap().live = true;
        Game(path)
    }

    /// The launcher's save: the whole file, as the watcher then finds it.
    fn launcher(&self, text: &str) -> bool {
        std::fs::write(&self.0, text).unwrap();
        take(state().as_mut().unwrap(), text)
    }

    fn look_again(&self) -> bool {
        let text = self.file();
        take(state().as_mut().unwrap(), &text)
    }

    fn file(&self) -> String {
        std::fs::read_to_string(&self.0).unwrap()
    }

    /// What the menu says it is, and what this run uses.
    fn value(&self, key: &str) -> (String, String) {
        let guard = state();
        let o = guard.as_ref().unwrap().opts.iter().find(|o| o.def.key == key).unwrap();
        let text = |pick: Pick| pick.map_or("default", |i| o.def.choices[i].text).to_owned();
        (text(o.wanted), text(o.queued.unwrap_or(o.running)))
    }

    fn both(&self, key: &str, value: &str) {
        assert_eq!(self.value(key), (value.to_owned(), value.to_owned()), "{key}");
    }

    fn menu(&self, key: &str, value: &str) {
        let mut guard = state();
        let s = guard.as_mut().unwrap();
        let o = s.opts.iter().position(|o| o.def.key == key).unwrap();
        let to = parse(s.opts[o].def, value).unwrap();
        menu::change(s, o, to);
    }
}

impl Drop for Game {
    fn drop(&mut self) {
        let _ = std::fs::remove_file(&self.0);
    }
}

fn strength() -> u8 {
    crate::modules::gameinput::trigger_strength()
}

#[test]
fn the_launchers_change_is_live_and_is_not_written_back() {
    if !alone(&[]) {
        return;
    }
    let game = Game::start("[controller]\n; keep me\ncontroller_trigger_strength = 3\nsome_new_key = 1\n");
    let text = "[controller]\n; keep me\ncontroller_trigger_strength = 7\nsome_new_key = 1\ncontroller_speaker = off\n\n[picture]\nframe_rate = 60\n";
    assert!(!game.launcher(text));
    game.both("controller_trigger_strength", "7");
    game.both("controller_speaker", "off");
    // One of the title's own settings goes to it in its next frame.
    game.both("frame_rate", "60");
    assert!(super::super::QUEUED.load(Ordering::Acquire));
    assert!(!game.look_again());
    assert_eq!(game.file(), text);
    assert_eq!(SAVES.load(Ordering::Acquire), 0);

    // The launcher takes the key out to go back to the default.
    game.launcher("[controller]\n; keep me\nsome_new_key = 1\n");
    for key in ["controller_trigger_strength", "controller_speaker", "frame_rate"] {
        game.both(key, "default");
    }
}

#[test]
fn both_sides_at_once_keep_both_changes() {
    if !alone(&[]) {
        return;
    }
    let game = Game::start("[controller]\ncontroller_speaker = off\n");
    // Saved by the launcher and not seen yet as the menu saves another.
    std::fs::write(&game.0, "[controller]\ncontroller_speaker = off\ncontroller_cop_scanner = off\n").unwrap();
    game.menu("controller_mute_button", "off");
    assert_eq!(SAVES.load(Ordering::Acquire), 1);
    let saved = game.file();
    assert!(saved.contains("controller_cop_scanner = off") && saved.contains("controller_mute_button = off"), "{saved}");
    game.look_again();
    game.both("controller_cop_scanner", "off");
    game.both("controller_mute_button", "off");
    game.both("controller_speaker", "off");
    assert_eq!(game.file(), saved);

    // The same one: the last choice stands, also where it is the one the
    // menu had already.
    std::fs::write(&game.0, saved.replace("controller_speaker = off", "controller_speaker = on")).unwrap();
    game.menu("controller_speaker", "off");
    assert!(game.file().contains("controller_speaker = off"));
}

#[test]
fn a_save_in_between_is_not_lost() {
    let path = std::env::temp_dir().join(format!("larp-sync-race-{}.ini", std::process::id()));
    std::fs::write(&path, "[controller]\n").unwrap();
    let find = |key| larp_game::settings::SETTINGS.iter().find(|s| s.key == key).unwrap();
    std::thread::scope(|scope| {
        for key in ["controller_speaker", "controller_cop_scanner"] {
            let path = &path;
            scope.spawn(move || {
                let mut file = file::File::parse("");
                for i in 0..40 {
                    // The player's next press tries again where four in a row fail.
                    while save_choice(path, &mut file, find(key), if i % 2 == 0 { "on" } else { "off" }).is_err() {}
                }
            });
        }
    });
    let text = std::fs::read_to_string(&path).unwrap();
    assert!(text.contains("controller_speaker = off"), "{text}");
    assert!(text.contains("controller_cop_scanner = off"), "{text}");
    std::fs::remove_file(path).unwrap();
}

#[test]
fn a_broken_file_changes_nothing() {
    if !alone(&[]) {
        return;
    }
    let start = "[controller]\ncontroller_speaker = off\ncontroller_trigger_strength = 3\n";
    let game = Game::start(start);
    for broken in [
        "",
        "\n\n",
        "[controller]\ncontroller_speaker = off\ncontroller_trig",
        "[controller]\ncontroller_speaker = off\n",
        "[controller]\ncontroller_speaker = on\ncontroller_tr",
        "[controller]\ncontroller_speaker = on\ncontroller_trigger_strength = banana\n",
    ] {
        game.launcher(broken);
        let cut = broken == "[controller]\ncontroller_speaker = off\n";
        // Whole lines that are gone are keys taken out, as the launcher does.
        game.both("controller_trigger_strength", if cut { "default" } else { "3" });
        if !broken.contains("banana") {
            game.both("controller_speaker", "off");
        } else {
            game.both("controller_speaker", "on");
        }
        game.launcher(start);
        game.both("controller_trigger_strength", "3");
        game.both("controller_speaker", "off");
    }
    assert_eq!(read_settings(&game.0).unwrap().as_deref(), Some(start));
    for bytes in [b"\xff\xfe[\0".as_slice(), b"controller_speaker = on\n\0\0\0"] {
        std::fs::write(&game.0, bytes).unwrap();
        assert!(read_settings(&game.0).is_err());
        // Not saved over either.
        game.menu("controller_speaker", "on");
        assert_eq!(std::fs::read(&game.0).unwrap(), bytes);
        game.both("controller_speaker", "off");
    }
}

#[test]
fn a_setting_being_changed_in_the_menu_is_left_alone() {
    if !alone(&[]) {
        return;
    }
    let game = Game::start("[picture]\nmenu_style = classic\n");
    let press = |act| {
        input(act, true);
        input(0, false);
    };
    press(TOGGLE);
    press(CONFIRM);
    press(RIGHT);
    let key = {
        let guard = state();
        let s = guard.as_ref().unwrap();
        s.opts[menu::editing(s).expect("one is being chosen")].def.key
    };
    let choices = larp_game::settings::SETTINGS.iter().find(|s| s.key == key).unwrap().choices;
    let other = choices.last().unwrap().text;
    let text = format!("[picture]\nmenu_style = classic\n{key} = {other}\n[controller]\ncontroller_speaker = off\n");
    assert!(game.launcher(&text));
    game.both(key, "default");
    // The others are taken.
    game.both("controller_speaker", "off");
    assert!(game.look_again());
    // Left without a choice: the launcher's stands.
    press(BACK);
    assert!(!game.look_again());
    assert_eq!(game.value(key).0, other);
    assert_eq!(game.file(), text);
}

#[test]
fn what_cannot_change_now_waits_and_is_told() {
    if !alone(&[("LARP_SHARPENING", "0.5"), ("LARP_VIGNETTE", "0")]) {
        return;
    }
    let game = Game::start("[picture]\n");
    let told = || status(state().as_ref().unwrap(), (7, 99), false);
    let fixed = told();
    assert!(fixed.starts_with("{\"version\":1,\"pid\":7,\"started\":99,\"nextStart\":[],\"fixed\":{"), "{fixed}");
    assert!(fixed.contains(r#""upscaler_sharpening":"LARP_SHARPENING""#), "{fixed}");
    assert!(fixed.contains(r#""vignette":"LARP_VIGNETTE""#), "{fixed}");
    let used = larp_gpu::sharpen::strength();

    game.launcher("[picture]\nhdr = on\nupscaler_sharpening = 0.9\n");
    assert_eq!(game.value("hdr"), ("on".into(), "default".into()));
    // The variable still wins; the choice is kept for a run without it.
    assert_eq!(game.value("upscaler_sharpening"), ("0.9".into(), "default".into()));
    assert_eq!(larp_gpu::sharpen::strength(), used);
    assert!(told().contains("\"nextStart\":[\"hdr\"]"), "{}", told());
    let waiting = status(state().as_ref().unwrap(), (7, 99), true);
    assert!(waiting.contains("\"controller_gyro\"") && waiting.contains("\"hdr\""), "{waiting}");
    // Back to what runs: nothing waits.
    game.launcher("[picture]\n");
    assert!(told().contains("\"nextStart\":[]"));
}

#[test]
fn a_choice_beats_the_launchers_trigger_strength_and_light_bar() {
    // The official launcher always sends `strong`.
    if !alone(&[("LARP_DS_TRIGGER_STRENGTH", "strong"), ("LARP_DS_LIGHTBAR", "red")]) {
        return;
    }
    let game = Game::start("[controller]\n");
    let red = crate::modules::gameinput::light_bar_colour();
    assert_eq!((strength(), red), (10, Some([255, 0, 0])));
    game.launcher("[controller]\ncontroller_trigger_strength = 3\ncontroller_light_bar_color = green\n");
    assert_eq!((strength(), crate::modules::gameinput::light_bar_colour()), (3, Some([0, 255, 0])));
    game.menu("controller_trigger_strength", "7");
    assert_eq!(strength(), 7);
    game.launcher("[controller]\n");
    assert_eq!((strength(), crate::modules::gameinput::light_bar_colour()), (10, red));
}

#[test]
fn the_launchers_trigger_strength_counts_only_on_default() {
    if !alone(&[("LARP_DS_TRIGGER_STRENGTH", "weak")]) {
        return;
    }
    let game = Game::start("[controller]\n");
    let weak = strength();
    assert_eq!(weak, 3);
    game.launcher("[controller]\ncontroller_trigger_strength = 10\n");
    assert_eq!(strength(), 10);
    game.launcher("[controller]\n");
    assert_eq!(strength(), weak);
}

#[cfg(windows)]
#[test]
fn the_status_file_names_this_run() {
    let (pid, started) = this_run().unwrap();
    assert_eq!(pid, std::process::id());
    assert!(started > 0);
    assert_eq!(this_run(), Some((pid, started)));
    let dir = std::env::temp_dir().join(format!("larp-status-{}", std::process::id()));
    std::fs::create_dir(&dir).unwrap();
    let path = dir.join(STATUS);
    write_status(&path, "one").unwrap();
    write_status(&path, "two").unwrap();
    assert_eq!(std::fs::read_to_string(&path).unwrap(), "two");
    assert_eq!(std::fs::read_dir(&dir).unwrap().count(), 1);
    std::fs::remove_dir_all(dir).unwrap();
}
