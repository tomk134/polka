//! `POLKA_TREE_DISTANCE` (VODKA #1826's tree fix, game build 1.0.2.1). Instanced vegetation (trees,
//! bushes, grass clumps, rocks) is drawn by entity batches, and each batch takes its distances
//! from its own map definition: the batch init (title+0x5290580, `(batch, def, archetype,
//! flags, 0)`) converts def+0x60 (the batch's LOD distance) and def+0x168 (its instances' draw
//! distance). Past that distance the title draws a flat stand-in or nothing. The init is
//! detoured and both values are multiplied by the variable's value (1.5 to 4) before it runs.
//! The site's first bytes are compared first; a build whose bytes differ is left alone.

use std::collections::HashMap;
use std::sync::Mutex;
use std::sync::atomic::{AtomicU32, AtomicU64, AtomicUsize, Ordering};

const BATCH_INIT: usize = 0x529_0580;
/// `push r15; push r14; push r13; push r12; push rsi; push rdi; push rbp; push rbx; sub rsp, 38h`:
/// the four two-byte pushes are displaced.
const BATCH_HEAD: [u8; 16] = [0x41, 0x57, 0x41, 0x56, 0x41, 0x55, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53, 0x48, 0x83, 0xec, 0x38];
const BATCH_DISPLACED: usize = 8;
const DEF_LOD: usize = 0x60;
const DEF_INSTANCES: usize = 0x168;

/// Without the variable: as the game has them.
const USUAL: &str = "2";

static BATCH_ORIGINAL: AtomicUsize = AtomicUsize::new(0);
static TREE_FIX_SCALE: AtomicU32 = AtomicU32::new(0x3f80_0000);
static BATCHES: AtomicU64 = AtomicU64::new(0);
/// Definitions already scaled, with the distance they were left at: a batch made again from
/// the same definition is not scaled twice; a definition loaded again at the same address
/// (its distance the title's again) is.
static DONE: Mutex<Option<HashMap<usize, u32>>> = Mutex::new(None);

extern "system" fn batch_init(batch: usize, def: usize, archetype: usize, flags: u32, extra: usize) -> u64 {
    // SAFETY: the function as it was, with its own arguments.
    let original: extern "system" fn(usize, usize, usize, u32, usize) -> u64 =
        unsafe { std::mem::transmute(BATCH_ORIGINAL.load(Ordering::Acquire)) };
    if def != 0 {
        // SAFETY: the definition the title passes; read and written as the init reads it.
        unsafe { scale_batch_def(def) };
    }
    original(batch, def, archetype, flags, extra)
}

/// # Safety
/// `def` is a batch definition the title passes to the batch init.
unsafe fn scale_batch_def(def: usize) {
    // SAFETY: by contract.
    unsafe {
        // (Before the first read: two threads that make batches of one definition at once would else both take it for the title's, and its
        // instances' distance would be scaled twice.)
        let mut done = DONE.lock().unwrap_or_else(|e| e.into_inner());
        let lod_at = (def + DEF_LOD) as *mut f32;
        let lod = std::ptr::read(lod_at);
        if !(lod.is_finite() && lod > 0.0) {
            return;
        }
        let map = done.get_or_insert_with(HashMap::new);
        if map.get(&def) == Some(&lod.to_bits()) {
            return;
        }
        let scale = f32::from_bits(TREE_FIX_SCALE.load(Ordering::Relaxed));
        // The batch keeps its distance as a u16.
        let new_lod = (lod * scale).min(65000.0);
        std::ptr::write(lod_at, new_lod);
        let at = (def + DEF_INSTANCES) as *mut f32;
        let instances = std::ptr::read(at);
        if instances.is_finite() && instances > 0.0 {
            std::ptr::write(at, (instances * scale).min(65000.0));
        }
        map.insert(def, new_lod.to_bits());
        drop(done);
        let n = BATCHES.fetch_add(1, Ordering::Relaxed);
        if n < 3 || (n + 1).is_power_of_two() {
            tracing::info!(
                "trees: {} batches scaled (latest: lod {lod} -> {new_lod} m, instances {instances} -> {} m)",
                n + 1,
                instances * scale
            );
        }
    }
}

/// `vmulss xmm0, xmm0, [rip + ...]`: the distance a tree's flat stand-in starts at, times the title's own tree quality (1). With the batches'
/// distances scaled and this one not, the stand-in still came at the title's distance, in front of the model that was drawn farther now: the
/// trees looked the same. (The site and its bytes are Coroq's `HANDOFF`, GPL-3.0-or-later.)
const STAND_IN: usize = 0xDC_576F;
const STAND_IN_TITLE: [u8; 8] = [0xC5, 0xFA, 0x59, 0x05, 0xC1, 0x79, 0xAF, 0x05];
/// Constants of the title's, next to its 1.0, that the instruction can take instead: 2 and 4.
const TWO: usize = 0x05FC_6EC4;
const FOUR: usize = 0x05FC_6F88;

/// The stand-ins start `scale` times as far, as the models end: for 2 and 4, which the title has constants for (between them: 2, above: 4).
///
/// # Safety
/// `base` is the title's image, mapped, before its code runs.
unsafe fn stand_ins(base: usize, scale: f32) {
    let (at, by) = if scale >= 4.0 {
        (FOUR, 4.0f32)
    } else if scale >= 2.0 {
        (TWO, 2.0)
    } else {
        tracing::info!("trees: the stand-ins start where the title starts them (below 2 there is no constant for them)");
        return;
    };
    // SAFETY: by contract: inside the image.
    let there = unsafe { ((base + at) as *const f32).read_unaligned() };
    if there != by {
        tracing::warn!("trees: title+{at:#x} is {there}, not {by}: the stand-ins start where the title starts them");
        return;
    }
    let mut ours = STAND_IN_TITLE;
    ours[4..].copy_from_slice(&((at as i64 - (STAND_IN as i64 + 8)) as i32).to_le_bytes());
    // SAFETY: by contract; the old bytes are compared first.
    match unsafe { darner_loader::patch(base + STAND_IN, &STAND_IN_TITLE, &ours) } {
        Ok(()) => tracing::info!("trees: the flat stand-ins start {by} times as far"),
        Err(e) => tracing::warn!("trees: the stand-ins start where the title starts them: {e}"),
    }
}

/// Detours the batch init in the image at `base` (`POLKA_TREE_DISTANCE`, without it 1, which leaves them). Call before the
/// title runs.
pub(super) fn install(base: usize) {
    let text = std::env::var("POLKA_TREE_DISTANCE").unwrap_or_else(|_| USUAL.into());
    let scale = match text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > 1.0 => v.min(4.0),
        Ok(_) => return,
        Err(error) => {
            tracing::warn!("trees: POLKA_TREE_DISTANCE={text:?} is not a number ({error}); tree_fix does nothing");
            return;
        }
    };
    TREE_FIX_SCALE.store(scale.to_bits(), Ordering::Relaxed);
    // SAFETY: inside the mapped image; read before anything is written.
    let head = unsafe { std::slice::from_raw_parts((base + BATCH_INIT) as *const u8, BATCH_HEAD.len()) };
    if head != BATCH_HEAD {
        tracing::warn!("trees: the batch init is not at title+{BATCH_INIT:#x} in this build; tree_fix does nothing");
        return;
    }
    // SAFETY: the function's head (compared above; four whole push instructions, no branch or
    // RIP-relative operand); the hook has its signature; no title code runs yet.
    match unsafe {
        darner_loader::detour(base + BATCH_INIT, &BATCH_HEAD[..BATCH_DISPLACED], &[], batch_init as *const () as usize, &BATCH_ORIGINAL)
    } {
        Ok(()) => {
            tracing::info!("trees: batch init at title+{BATCH_INIT:#x} detoured; batch distances x{scale}");
            // SAFETY: as above.
            unsafe { stand_ins(base, scale) };
        }
        Err(e) => tracing::warn!("trees: batch init at title+{BATCH_INIT:#x} not detoured: {e}"),
    }
}
