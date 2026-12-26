//! Path traced light after VIPT (noasden, GPL-3.0-or-later: github.com/noasden/VIPT), which stands on VODKA's renderer; here it is brought to
//! this one a step at a time. `POLKA_PATH_TRACING=1` asks for it.
//!
//! The first step, and all there is so far: the engine's passes that VIPT runs its own beside, before or in place of are known by the hash of
//! their programs, and the log says which of them this game's frames have, on which queue and how large. Nothing is drawn and nothing is left
//! out. (A hash that is the same names the same program; it does not say that what is bound to it here lies where VIPT reads it.)

use std::sync::OnceLock;
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering::Relaxed};
use std::time::{Duration, Instant};

/// The engine's programs VIPT knows, and what each is to it.
const PASSES: [(u64, &str); 33] = [
    (0x008f_3e09_ac72_b1e0, "what is said of each thing of a series (standard_inst:CS_RaytracingResolve)"),
    (0x1171_43a2_78e9_a631, "how open each pixel is (cones)"),
    (0x17e7_3620_4a05_a105, "its probes (9)"),
    (0x191e_caed_66ee_a3b1, "the sun's shadows, the first pass"),
    (0x2cc4_c197_ee29_e291, "its lists of tiles that mirror"),
    (0x2dc3_64df_5d32_78b8, "its gather of the probes (A)"),
    (0x307e_048e_4cdd_99d4, "its lists of the lamps of each tile"),
    (0x3273_8648_a576_fea0, "what the materials are made of (standard:CS_RaytracingResolve)"),
    (0x3499_2f2b_65a7_89a5, "the last pass over what glass mirrors"),
    (0x34fb_51b8_a031_2e82, "its filter of the gathered light (reads the motion vectors)"),
    (0x3811_b073_4e38_9cd6, "cones (2)"),
    (0x39f0_e9ae_b156_a61c, "its probes (1)"),
    (0x51b2_cf55_e244_b3f5, "its probes (8)"),
    (0x559d_9f01_84e1_5fe3, "its rays to the lamps for shadows"),
    (0x66d8_f8f6_a74f_eddb, "its probes (3)"),
    (0x6bb4_93a3_9685_ddcc, "its probes (6)"),
    (0x7168_dd78_1ca7_efb9, "its mirrors' first pass"),
    (0x7188_3e40_620a_567a, "the last pass over its reflections"),
    (0x8cb2_7ccf_2d50_c606, "its probes (7)"),
    (0x940c_2635_dc13_12f4, "its gather of the probes (B)"),
    (0x9a33_a94e_2820_9a2f, "the last pass over what water mirrors"),
    (0x9c15_f00b_c280_65f6, "the last pass over the lamps in the haze"),
    (0xa14c_1da4_be7b_9837, "the tiles of the glass in front"),
    (0xa1b2_0bc4_7e3c_9597, "the sun's records"),
    (0xa53a_7977_fe76_2268, "the lights (the irradiance cache's shading)"),
    (0xb48d_48f8_304e_5bd3, "its probes (5)"),
    (0xb538_852f_58c9_9307, "where it puts its light probes"),
    (0xcb6a_dcc6_da26_13ff, "its probes (2)"),
    (0xdce0_85c0_7b94_14b6, "the blur after its reflections"),
    (0xf0c9_1b4d_2578_f5bf, "the first pass that reads what each surface is of"),
    (0xf133_e35e_fed2_a48a, "the sun's shadows, the last pass"),
    (0xf22a_76fc_b967_ee59, "the probe trace (names the material records of the frame)"),
    (0xffdb_4344_5541_c981, "its probes (4)"),
];

/// How often each was met, by its place in [`PASSES`].
static MET: [AtomicU32; 33] = [const { AtomicU32::new(0) }; 33];
/// Dispatches looked at, and whether the summary was written.
static LOOKED: AtomicU64 = AtomicU64::new(0);
static BEGAN: OnceLock<Instant> = OnceLock::new();
static SUMMED: AtomicU32 = AtomicU32::new(0);
/// After this long in the world the log says which were met and which never.
const SUM_AFTER: Duration = Duration::from_secs(45);

/// Whether the player asked for path traced light (`POLKA_PATH_TRACING=1`, read once).
pub(crate) fn requested() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = std::env::var("POLKA_PATH_TRACING").is_ok_and(|v| v.trim() == "1");
        if on {
            tracing::info!("path tracing: asked for; so far the engine's passes are only looked for and written down, nothing is drawn with them");
        }
        on
    })
}

/// A dispatch of the engine's with the compute program `hash`: `later` on its second queue; the groups, or where the card reads them.
pub(crate) fn observe(hash: u64, later: bool, groups: [u32; 3], indirect: Option<u64>) {
    LOOKED.fetch_add(1, Relaxed);
    let began = *BEGAN.get_or_init(Instant::now);
    if let Ok(i) = PASSES.binary_search_by_key(&hash, |p| p.0) {
        if MET[i].fetch_add(1, Relaxed) == 0 {
            let size = indirect.map_or_else(|| format!("{} x {} x {} groups", groups[0], groups[1], groups[2]), |at| format!("groups read at {at:#x}"));
            tracing::info!("path tracing: met {hash:016x}, {}: {size}, on the {} queue", PASSES[i].1, if later { "second" } else { "first" });
        }
    }
    if began.elapsed() >= SUM_AFTER && SUMMED.swap(1, Relaxed) == 0 {
        let never: Vec<String> = PASSES.iter().zip(&MET).filter(|(_, n)| n.load(Relaxed) == 0).map(|(p, _)| format!("{:016x} ({})", p.0, p.1)).collect();
        let met = PASSES.len() - never.len();
        tracing::info!("path tracing: {met} of {} passes met in {} dispatches over {} s; never met: {}", PASSES.len(), LOOKED.load(Relaxed), SUM_AFTER.as_secs(), if never.is_empty() { "none".to_owned() } else { never.join(", ") });
        for (p, n) in PASSES.iter().zip(&MET).filter(|(_, n)| n.load(Relaxed) != 0) {
            tracing::info!("path tracing: {:016x} {} times ({})", p.0, n.load(Relaxed), p.1);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::PASSES;

    #[test]
    fn the_passes_are_in_order_and_each_is_there_once() {
        assert!(PASSES.windows(2).all(|w| w[0].0 < w[1].0));
    }
}
