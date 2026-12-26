//! `POLKA_SHADOW_REACH=<metres>`: the sun's sharp shadows reach that much further (game build
//! 1.0.2.1). The title draws the sun's shadows in four layers of the same size in pixels, so
//! each is coarser than the one before. Every frame it works out where they end
//! (title+0xcc1690, from the first at 6.4 m, the second at 17.3 m and the third at 49.9 m to the
//! last at 176.6 m), scaled by the camera's height. The ends of the second and the third are
//! moved out by the metres asked for. The first moves by less, since it is spread over all it
//! covers and the shadows nearest to the camera are in it. The last stays.
//! The function's first bytes are compared first; a build whose bytes differ is left alone.

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicUsize, Ordering::*};

const SPLIT: usize = 0xCC_1690;
/// `push r14; push rsi; push rdi; push rbx; sub rsp, 1C8h`, all displaced.
const SPLIT_HEAD: [u8; 12] = [0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x81, 0xec, 0xc8, 0x01, 0x00, 0x00];
/// Where each layer ends, in metres, behind where the first begins.
const ENDS: usize = 0x84D_DB40;
const LAYERS: usize = 0x84D_DBE0;
/// The part of the metres that the first layer's end moves by.
const FIRST: f32 = 0.4;

/// Without the variable, in metres: none. (20 had the nearest layer end at 14.4 m, not 6.4: the same pixels over more than twice the
/// distance, and the shadows next to the camera, of leaves on a car, crawled and flickered.)
const USUAL: &str = "0";

static ORIGINAL: AtomicUsize = AtomicUsize::new(0);
static BASE: AtomicUsize = AtomicUsize::new(0);
static REACH: AtomicU32 = AtomicU32::new(0);
static SAID: AtomicBool = AtomicBool::new(false);

/// `ends` with the layers between the first's begin and the last's end reaching `reach` further.
/// They keep their order, and each keeps a part of what lies before the last's end.
fn reached(ends: &mut [f32], reach: f32) {
    let Some(last) = ends.len().checked_sub(1).filter(|&n| n >= 2) else { return };
    let far = ends[last];
    if !ends.iter().all(|e| e.is_finite()) || !ends.windows(2).all(|w| w[0] < w[1]) {
        return;
    }
    for (at, end) in ends.iter_mut().enumerate().take(last).skip(1) {
        let most = far * (1.0 - 0.15 * (last - at) as f32);
        *end = end.max((*end + reach * if at == 1 { FIRST } else { 1.0 }).min(most));
    }
}

extern "system" fn split(bend: f32) {
    // SAFETY: the function as it was, with its own argument.
    let original: extern "system" fn(f32) = unsafe { std::mem::transmute(ORIGINAL.load(Acquire)) };
    original(bend);
    let base = BASE.load(Relaxed);
    // SAFETY: the title's own count and its five floats, which it just wrote on this thread.
    let ends = unsafe {
        let layers = std::ptr::read((base + LAYERS) as *const i32);
        if !(2..=4).contains(&layers) {
            return;
        }
        std::slice::from_raw_parts_mut((base + ENDS) as *mut f32, layers as usize + 1)
    };
    let mut was = [0.0; 5];
    was[..ends.len()].copy_from_slice(ends);
    reached(ends, f32::from_bits(REACH.load(Relaxed)));
    if ends[..] != was[..ends.len()] && !SAID.swap(true, Relaxed) {
        tracing::info!("shadow reach: the sun's shadow layers end at {ends:.1?} m (the title's {:.1?})", &was[..ends.len()]);
    }
}

/// Detours the split in the image at `base` (`POLKA_SHADOW_REACH`, 0 without it, which leaves them). Call before the
/// title runs.
pub(super) fn install(base: usize) {
    let text = std::env::var("POLKA_SHADOW_REACH").unwrap_or_else(|_| USUAL.into());
    let reach = match text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > 0.0 => v.min(60.0),
        Ok(_) => {
            tracing::info!("shadow reach: the sun's shadow layers end where the title has them end (POLKA_SHADOW_REACH=<metres> moves them out)");
            return;
        }
        Err(error) => {
            tracing::warn!("shadow reach: POLKA_SHADOW_REACH={text:?} is not a number ({error}); nothing changes");
            return;
        }
    };
    // SAFETY: inside the mapped image; read before anything is written.
    let head = unsafe { std::slice::from_raw_parts((base + SPLIT) as *const u8, SPLIT_HEAD.len()) };
    if head != SPLIT_HEAD {
        tracing::warn!("shadow reach: the split is not at title+{SPLIT:#x} in this build; nothing changes");
        return;
    }
    REACH.store(reach.to_bits(), Relaxed);
    BASE.store(base, Relaxed);
    // SAFETY: the function's head (compared above; whole instructions, no branch or RIP-relative
    // operand); the hook has its signature; no title code runs yet.
    match unsafe { darner_loader::detour(base + SPLIT, &SPLIT_HEAD, &[], split as *const () as usize, &ORIGINAL) } {
        Ok(()) => tracing::info!("shadow reach: the sun's sharp shadows reach {reach} m further"),
        Err(e) => tracing::warn!("shadow reach: the split at title+{SPLIT:#x} not detoured: {e}"),
    }
}

#[cfg(test)]
mod tests {
    use super::reached;

    #[test]
    fn the_middle_layers_reach_further_and_the_last_stays() {
        let mut ends = [0.05, 6.4, 17.3, 49.9, 176.55];
        reached(&mut ends, 10.0);
        for (end, expected) in ends.iter().zip([0.05, 10.4, 27.3, 59.9, 176.55]) {
            assert!((end - expected).abs() < 1e-3, "{ends:?}");
        }
    }

    #[test]
    fn layers_keep_their_order_and_never_come_nearer() {
        for own in [[0.05, 6.4, 17.3, 49.9, 60.0], [0.05, 1.0, 2.0, 4.0, 8.0], [0.05, 50.0, 80.0, 99.0, 100.0]] {
            for layers in 2..=4 {
                let mut ends = own;
                reached(&mut ends[..=layers], 60.0);
                assert!(ends.windows(2).all(|w| w[0] < w[1]), "{own:?} {layers}: {ends:?}");
                assert!(ends.iter().zip(own).all(|(new, old)| *new >= old), "{own:?} {layers}: {ends:?}");
                assert_eq!(ends[layers], own[layers]);
            }
        }
        let mut broken = [0.05, f32::NAN, 17.3, 49.9, 176.55];
        reached(&mut broken, 10.0);
        assert_eq!(broken[2], 17.3);
    }
}
