//! truekeys (<https://github.com/FiveNine/truekeys>), the keyboard and mouse mod, where the player has installed it.
//!
//! Its installer puts the mod in the place of one of the game's libraries (`amd_fidelityfx_loader_xbox.dll`, the first one beside it as
//! `amd_fidelityfx_loader_xbox_original.dll`) and `truekeys.ini` beside them. A layer loads that library with the game's others, and the mod with it.
//! Here nothing of that library is needed ([`crate::system`] answers what the game asks of it), so nobody loaded it and the mod never ran. Now it is
//! loaded for the mod's sake, before anything of the game runs, as a layer does. Only with `POLKA_TRUEKEYS=1`: a run with it made a third of the frames.
//!
//! How it is known to be installed is VODKA's (`larp-hle`, `mouselook.rs`): an uninstall by hand can leave the files, but then both libraries are the same.
use std::path::{Path, PathBuf};

const MOD: &str = "amd_fidelityfx_loader_xbox.dll";
const FIRST: &str = "amd_fidelityfx_loader_xbox_original.dll";
const SETTINGS: &str = "truekeys.ini";

/// The mod, if it is installed in the game's folder.
fn installed(game: &Path) -> Option<PathBuf> {
    let library = |name: &str| std::fs::read(game.join(name)).ok().filter(|bytes| !bytes.is_empty());
    let differ = library(FIRST).zip(library(MOD)).is_some_and(|(first, active)| first != active);
    (game.join(SETTINGS).is_file() && differ).then(|| game.join(MOD))
}

fn game() -> Option<PathBuf> {
    let named = std::env::var_os("DARNER_GAME_DIR").filter(|v| !v.is_empty()).map(PathBuf::from);
    named.or_else(|| Some(std::env::current_exe().ok()?.parent()?.to_owned()))
}

/// Loads it, if it is there.
pub(super) fn install() {
    use std::os::windows::ffi::OsStrExt;
    use windows_sys::Win32::Foundation::GetLastError;
    use windows_sys::Win32::System::LibraryLoader::{LOAD_WITH_ALTERED_SEARCH_PATH, LoadLibraryExW};
    let Some(file) = game().and_then(|game| installed(&game)) else { return };
    if !std::env::var("POLKA_TRUEKEYS").is_ok_and(|v| v.trim() == "1") {
        tracing::info!("truekeys: installed in the game's folder, and left out: POLKA_TRUEKEYS=1 loads it");
        return;
    }
    let path: Vec<u16> = file.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: a whole path with an end. The library is the player's mod, which stays; what it needs lies beside it.
    let library = unsafe { LoadLibraryExW(path.as_ptr(), std::ptr::null_mut(), LOAD_WITH_ALTERED_SEARCH_PATH) };
    if library.is_null() {
        // SAFETY: of this thread, right after the call.
        let error = unsafe { GetLastError() };
        tracing::warn!("truekeys: installed in the game's folder, but Windows does not load {} (error {error})", file.display());
    } else {
        tracing::info!("truekeys: loaded from {} (the keyboard and mouse are the mod's; its own log says what it does)", file.display());
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn it_is_known_by_its_files() {
        let dir = std::env::temp_dir().join(format!("polka-truekeys-{}", std::process::id()));
        std::fs::create_dir_all(&dir).unwrap();
        let put = |name: &str, bytes: &str| std::fs::write(dir.join(name), bytes).unwrap();
        assert!(super::installed(&dir).is_none());
        put(super::SETTINGS, "");
        put(super::MOD, "the mod");
        assert!(super::installed(&dir).is_none());
        put(super::FIRST, "the mod");
        assert!(super::installed(&dir).is_none());
        put(super::FIRST, "the first");
        assert_eq!(super::installed(&dir), Some(dir.join(super::MOD)));
        std::fs::remove_dir_all(&dir).unwrap();
    }
}
