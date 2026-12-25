//! What is made of a frame once the engine is through with it (neural rendering, Frame Warp, the generated pictures), on a queue of its own beside the next
//! frame.
//!
//! On the engine's queue the next frame waits for some 15 ms of that, and while it goes most of the card has nothing to do: it is computing in few, wide
//! pieces. On a queue for computing it goes beside the next frame's drawing. Measured on an RTX 5070 Ti with NVIDIA's own libraries and a load in the place
//! of the engine's (`beside_cost.rs`): 32.0 ms a frame instead of 37.5, 21.5 instead of 23.5, and every picture the same to the last bit. What it costs: a
//! frame's own picture is ready later, by 24 ms there, as it shares the card with the next one.
//!
//! The engine draws into its pictures again at once. So what the late work reads is copied on the engine's queue: the picture and the interface
//! ([`super::screen`]), depth and movements ([`super::generate`]), and what each surface is has more than one texture to go round ([`super::rr`]). The
//! engine's queue begins no frame before the late work of the one before the last is done, so three of each are enough.
//!
//! `POLKA_BESIDE=0`: all of it on the engine's queue, as before. So it is as well where the window has no queue of its own.
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};

use windows::Win32::Graphics::Direct3D12::*;

use super::switched::Switch;
use crate::d3d::err;

/// So many of what the engine's queue writes for the late work go round.
pub(super) const ROUND: usize = 3;

/// It went wrong, or there is no queue for it: not again in this run.
static NOT: AtomicBool = AtomicBool::new(false);
/// For the tests, which compare both ways: 1 on the engine's queue, 2 beside.
#[cfg(test)]
pub(super) static WAY: std::sync::atomic::AtomicU8 = std::sync::atomic::AtomicU8::new(0);

static BESIDE: Switch = Switch::new("POLKA_BESIDE", "neural rendering, Frame Warp and the generated pictures beside the next frame");

/// Whether the late work is to go beside the next frame.
pub(super) fn wanted() -> bool {
    #[cfg(test)]
    match WAY.load(Relaxed) {
        1 => return false,
        2 => return true,
        _ => {}
    }
    !NOT.load(Relaxed) && BESIDE.on()
}

/// Whether it may, now or later: what the engine's queue writes for it goes round then. (On trial the way changes, and what is recorded already does not.)
pub(super) fn may() -> bool {
    #[cfg(test)]
    if WAY.load(Relaxed) > 0 {
        return true;
    }
    !NOT.load(Relaxed) && BESIDE.may_be_on()
}

/// From here on it stays on the engine's queue.
pub(super) fn give_up(why: &str) {
    if !NOT.swap(true, Relaxed) {
        tracing::warn!("PC renderer: neural rendering, Frame Warp and the generated pictures go back to the engine's queue: {why}");
    }
}

/// The queue for it.
pub(super) fn queue(device: &ID3D12Device) -> Result<ID3D12CommandQueue, String> {
    let desc = D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_COMPUTE, Priority: D3D12_COMMAND_QUEUE_PRIORITY_NORMAL.0, ..Default::default() };
    // SAFETY: a plain creation.
    unsafe { device.CreateCommandQueue(&desc) }.map_err(err("a queue beside the engine's"))
}
