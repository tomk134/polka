//! What is changed in the engine itself, apart from the functions that reached for the console (those are [`crate::render`]'s, [`crate::system`]'s
//! and the sound's): mistakes of its own that a PC brings out, sizes it has for one screen only, and what the player's settings ask of it.
//!
//! All of it is of one build of the game. Every change compares the bytes it replaces first; one that does not fit stops the start, for then the
//! program is not the one these tables are of.
use std::sync::atomic::AtomicUsize;

use darner_game::hooks::{Function, Hooks};

mod batches;
mod beside;
pub mod budget;
pub mod crowds;
pub mod cutscene_bars;
mod even_step;
mod hair;
pub(crate) mod full_rays;
mod node_lock;
mod node_wait;
pub(crate) mod shadow_raster;
mod shadow_reach;
pub(crate) mod rt_light;
mod tree_detail;
mod tree_distance;
mod truekeys;
pub mod effects;
pub mod first_person;
mod instances;
pub(crate) mod jobs;
mod kind_lookup;
mod lighting_split;
pub(crate) mod order;
pub mod rain;
mod rain_range;
mod ranges;
mod record_guard;
mod record_room;
mod reflection_tiles;
pub mod shapes;
mod small;
mod tables;
mod textures;
pub mod threads;
pub mod view_angle;
mod weather;
mod weathers;

pub use small::leave_out_levels;

/// Where the engine has its functions and data.
pub fn places() -> Result<&'static Hooks, String> {
    darner_game::hooks::hooks(crate::title::BUILD).ok_or_else(|| "the engine: no table for this build of the game".into())
}

/// What a table must have for this build.
fn known<T>(entry: Option<T>, what: &str) -> Result<T, String> {
    entry.ok_or_else(|| format!("the engine: {what} is not in the table for this build"))
}

/// Puts `ours` before a function of the engine's, which can be called through `original` from then on.
///
/// # Safety
/// `f` is of the program mapped at `base`, of which nothing runs yet, and `ours` has the function's signature.
unsafe fn before(base: usize, f: &Function, ours: usize, original: &AtomicUsize, what: &str) -> Result<(), String> {
    // SAFETY: by contract; the bytes are compared.
    unsafe { darner_loader::detour(base + f.rva, f.entry, f.rip_relative, ours, original) }.map_err(|e| format!("the engine: {what} at +{:#x}: {e}", f.rva))
}

/// Changes some bytes of the engine's code.
///
/// # Safety
/// `rva` is in the program mapped at `base`, and nobody runs that code now.
unsafe fn change(base: usize, rva: usize, old: &[u8], new: &[u8], what: &str) -> Result<(), String> {
    // SAFETY: by contract; the bytes are compared.
    unsafe { darner_loader::patch(base + rva, old, new) }.map_err(|e| format!("the engine: {what} at +{rva:#x}: {e}"))
}

/// The calling thread's block of the program's thread-local data (nought: it has none).
pub(crate) fn thread_block() -> usize {
    let array: usize;
    // SAFETY: the thread's own pointer to its array of blocks.
    unsafe { std::arch::asm!("mov {}, gs:[0x58]", out(reg) array, options(nostack, readonly, preserves_flags)) };
    match darner_loader::title_tls_index() {
        // SAFETY: the array has a place for every module with such data.
        Some(slot) if array != 0 => unsafe { ((array + slot as usize * 8) as *const usize).read() },
        _ => 0,
    }
}

/// Puts all of them in place.
///
/// # Safety
/// The program of this build ([`crate::title::BUILD`]) is mapped at `base` and nothing of it runs yet; the settings are loaded.
pub unsafe fn install(base: usize) -> Result<(), String> {
    let hooks = places()?;
    // SAFETY: by contract.
    unsafe {
        ranges::install(base, hooks)?;
        tables::install(base, hooks)?;
        textures::install(base)?;
        small::install(base, hooks)?;
        jobs::install(base)?;
        order::install(base, hooks)?;
        effects::install(base)?;
        first_person::install(base, hooks)?;
        view_angle::install(base)?;
        crowds::install(base, hooks)?;
        rain_range::install(base, hooks)?;
        weathers::install(base)?;
    }
    cutscene_bars::install(base);
    // (Polka's: each leaves the engine as it is where its code is another one.)
    tree_distance::install(base);
    tree_detail::install(base);
    // SAFETY: by contract.
    unsafe { rt_light::install(base) };
    shadow_reach::install(base);
    shadow_raster::install(base);
    even_step::install(base);
    // SAFETY: by contract.
    unsafe { hair::install(base) };
    truekeys::install();
    node_lock::install(crate::title::BUILD, base);
    node_wait::install(crate::title::BUILD, base);
    kind_lookup::install(base);
    // (Ends of the game that players met, kept from happening.)
    record_guard::install(crate::title::BUILD, base);
    record_room::install(crate::title::BUILD, base);
    batches::install(base);
    instances::install(base);
    reflection_tiles::install(base, hooks);
    // (Only if asked for.)
    lighting_split::install(base);
    // (These two only if they are asked for: `DARNER_WEATHER_FIX=1`, `DARNER_RAIN_FIX=1` or the setting.)
    weather::install(base);
    rain::install(base, weather::installed());
    tracing::info!("the engine: every change is in place");
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Polka's own changes, which leave the engine as it is with no more than a warning where its code is another one: none of them does with the game's
    /// program. (Nothing of it runs here; one test, for the changes keep what they replaced once for the whole process.)
    #[test]
    #[ignore = "needs the game's program (HUSTLER_TEST_PROGRAM)"]
    fn what_may_be_left_out_fits_the_program() {
        let file = std::fs::read(std::env::var("HUSTLER_TEST_PROGRAM").unwrap()).unwrap();
        let info = darner_pe::ImageInfo::parse(&file).unwrap();
        let mut image = vec![0u8; info.size_of_image as usize];
        for section in &info.sections {
            let (from, len) = (section.file_offset as usize, section.file_size.min(section.virtual_size) as usize);
            let len = len.min(file.len().saturating_sub(from));
            image[section.rva as usize..][..len].copy_from_slice(&file[from..][..len]);
        }
        let base = image.as_ptr() as usize;
        let was = |rva: usize| {
            let s = info.sections.iter().find(|s| (s.rva..s.rva + s.file_size).contains(&(rva as u32))).unwrap();
            &file[rva - s.rva as usize + s.file_offset as usize..][..5]
        };
        batches::install(base);
        instances::guard(base);
        reflection_tiles::install(base, places().unwrap());
        assert!(darner_loader::release_missing_handles(crate::title::BUILD, base));
        for (what, rva) in [("the batches' contexts", 0x5AD_A160), ("what stands in the world", 0x25E_6326), ("the reflections' tiles", 0x1EE_A9E0)] {
            // SAFETY: in the image of above, which the changes write through its address.
            let now: [u8; 5] = unsafe { ((base + rva) as *const [u8; 5]).read_volatile() };
            assert_ne!(now, was(rva), "{what}: +{rva:#x} is as it was");
        }
        drop(image);
    }
}
