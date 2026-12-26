//! `POLKA_LIGHT` (game build 1.0.2.1): how fast the title's ray-traced bounced light follows the scene, and how far its reflections' rays go.
//! After Nerr's `rtultra.rs` (GPL-3.0-or-later), which sets the same globals while Ray Reconstruction runs; here they are set whatever makes the
//! picture larger, and at any render size.
//!
//! The title blends each frame's bounced light with what it had: of the probes on the screen 99.5 % is the old light, of its cache of light in
//! the world 99.5, 95 and 95 %, and it renews 8 of the cache's parts a frame. So light that changes (a door that opens, a car's lamps, the sun
//! behind a cloud) arrives late. `crisp` (without the variable) keeps 94, 94, 90 and 90 % and renews 12 parts; `max` 86, 90, 82 and 85 % and 24
//! parts, three times a frame. The reflections' rays end after 75 m (150 m for the second kind); they go twice as far, with `max` three times.
//! `off` leaves all of it the title's. Every value is compared with the title's first: a build with others is left alone.
//!
//! The roughness and remap vectors of the highest ray tracing row are `[1, 1, 1, 1]` in the title, of which it takes `1 / (e1 - e0)`: no number.
//! They are given a range, as Nerr does.

const SCREEN_WEIGHT: usize = 0x06B4_DC94;
const SCREEN_KEPT: usize = 0x06B4_DC98;
const KEPT: [usize; 3] = [0x06B4_DD94, 0x06B4_DD9C, 0x06B4_DE28];
const TIMES: usize = 0x06B4_DE20;
const PARTS: usize = 0x06B4_DE24;
const REACH: usize = 0x06B4_E010;
const HIGHEST: usize = 0x06B4_DA60;
const ROUGH: [usize; 5] = [HIGHEST + 0x60, HIGHEST + 0x70, 0x06B4_DF70, 0x06B4_DF80, 0x06B4_DF90];
const REMAP: [usize; 6] = [HIGHEST + 0x80, HIGHEST + 0x90, HIGHEST + 0xA0, 0x0876_E160, 0x0876_E170, 0x0876_E180];

const TITLE_REACH: [f32; 4] = [75.0, 150.0, 75.0, 75.0];

struct Light {
    name: &'static str,
    screen_kept: f32,
    screen_weight: f32,
    kept: [f32; 3],
    times: i32,
    parts: u32,
    reach: f32,
}

const CRISP: Light = Light { name: "crisp", screen_kept: 0.94, screen_weight: 5.0, kept: [0.94, 0.90, 0.90], times: 1, parts: 12, reach: 2.0 };
const MAX: Light = Light { name: "max", screen_kept: 0.86, screen_weight: 3.5, kept: [0.90, 0.82, 0.85], times: 3, parts: 24, reach: 3.0 };

/// The title's own blend: what the screen's probes and the world's cache keep of the frame before, and the screen's weight.
const TITLE_KEPT: (f32, f32, [f32; 3]) = (0.995, 8.0, [0.995, 0.95, 0.95]);
/// Below this many rows drawn the title's blend stays, unless `POLKA_LIGHT` names a preset: with so few rays a frame, light that keeps less of
/// the frames before flickers in the shade (seen at 1280 x 720 under trees).
const ROWS_FOR_FASTER: u32 = 1080;

/// Where the title is, and the blend of the preset in use, once it is in place; whether the player named the preset.
static PLACED: std::sync::Mutex<Option<(usize, f32, f32, [f32; 3], &'static str)>> = std::sync::Mutex::new(None);
static NAMED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

/// The picture is drawn at this size from here on: how much bounced light keeps of the frames before goes by it.
pub(crate) fn rendered(size: [u32; 2]) {
    let placed = match PLACED.lock() {
        Ok(placed) => *placed,
        Err(e) => {
            tracing::warn!("light: rendered: what is in place cannot be read ({e}); the blend stays");
            return;
        }
    };
    let Some((base, kept, weight, world, name)) = placed else { return };
    let faster = size[1] >= ROWS_FOR_FASTER || NAMED.load(std::sync::atomic::Ordering::Relaxed);
    let (kept, weight, world) = if faster { (kept, weight, world) } else { TITLE_KEPT };
    // SAFETY: the title's data, compared at the start; plain numbers its frames read.
    unsafe {
        if near(read::<f32>(base, SCREEN_KEPT), kept) {
            return;
        }
        write(base, SCREEN_KEPT, kept);
        write(base, SCREEN_WEIGHT, weight);
        for (rva, kept) in KEPT.into_iter().zip(world) {
            write(base, rva, kept);
        }
    }
    if faster {
        tracing::info!("light: {name}: the picture is drawn at {size:?}: bounced light keeps {:.1} % of the frame before on the screen", kept * 100.0);
    } else {
        tracing::info!("light: the picture is drawn at {size:?}, under {ROWS_FOR_FASTER} rows: bounced light keeps what the title has it keep ({:.1} %), so that shade does not flicker; POLKA_LIGHT={name} keeps the faster one", kept * 100.0);
    }
}

/// # Safety
/// `base` is the title's image and `rva` lies in its data, which can be written.
unsafe fn read<T: Copy>(base: usize, rva: usize) -> T {
    // SAFETY: by contract.
    unsafe { ((base + rva) as *const T).read_unaligned() }
}

/// # Safety
/// As [`read`].
unsafe fn write<T: Copy>(base: usize, rva: usize, value: T) {
    // SAFETY: by contract.
    unsafe { ((base + rva) as *mut T).write_unaligned(value) }
}

fn near(a: f32, b: f32) -> bool {
    (a - b).abs() < 1e-4
}

/// # Safety
/// `base` is the title's image, mapped, before its code runs.
pub(crate) unsafe fn install(base: usize) {
    // SAFETY: by contract, here and below.
    let mut mended = 0;
    for (places, range) in [(&ROUGH[..], [1.0f32, 2.0, 1.0, 1.0]), (&REMAP[..], [0.0, 0.25, 0.0, 0.0])] {
        for &rva in places {
            let v: [f32; 4] = unsafe { read(base, rva) };
            if (v[1] - v[0]).abs() < 1e-4 && v[0] > 0.5 {
                unsafe { write(base, rva, range) };
                mended += 1;
            }
        }
    }
    if mended > 0 {
        tracing::info!("light: {mended} ranges of the highest ray tracing row had no width and have one now");
    }
    let text = std::env::var("POLKA_LIGHT").unwrap_or_default();
    NAMED.store(!text.trim().is_empty(), std::sync::atomic::Ordering::Relaxed);
    let light = match text.trim().to_ascii_lowercase().as_str() {
        "" | "crisp" | "1" | "on" => CRISP,
        "max" => MAX,
        "0" | "off" => {
            tracing::info!("light: POLKA_LIGHT={text}: bounced light and the reflections' reach are the title's");
            return;
        }
        _ => {
            tracing::warn!("light: POLKA_LIGHT={text:?} is not crisp, max or off: crisp");
            CRISP
        }
    };
    let (f, i) = (|rva| unsafe { read::<f32>(base, rva) }, |rva| unsafe { read::<i32>(base, rva) });
    let titles = near(f(SCREEN_KEPT), 0.995)
        && near(f(SCREEN_WEIGHT), 8.0)
        && near(f(KEPT[0]), 0.995)
        && near(f(KEPT[1]), 0.95)
        && near(f(KEPT[2]), 0.95)
        && i(TIMES) == 1
        && i(PARTS) == 8
        && unsafe { read::<[f32; 4]>(base, REACH) }.iter().zip(TITLE_REACH).all(|(a, b)| near(*a, b));
    if !titles {
        tracing::warn!("light: the title's values for bounced light are not the known ones: they are left alone");
        return;
    }
    unsafe {
        write(base, SCREEN_KEPT, light.screen_kept);
        write(base, SCREEN_WEIGHT, light.screen_weight);
        for (rva, kept) in KEPT.into_iter().zip(light.kept) {
            write(base, rva, kept);
        }
        write(base, TIMES, light.times);
        write(base, PARTS, light.parts);
        write(base, REACH, TITLE_REACH.map(|d| d * light.reach));
    }
    match PLACED.lock() {
        Ok(mut placed) => *placed = Some((base, light.screen_kept, light.screen_weight, light.kept, light.name)),
        Err(e) => tracing::warn!("light: install: what is in place cannot be kept ({e}); the blend does not go by the picture's size"),
    }
    tracing::info!(
        "light: {}: bounced light keeps {:.0} % of the frame before on the screen and {:.0}, {:.0}, {:.0} % in the world, {} parts renewed {} times a frame; the reflections' rays go {} times as far ({:?} m)",
        light.name,
        light.screen_kept * 100.0,
        light.kept[0] * 100.0,
        light.kept[1] * 100.0,
        light.kept[2] * 100.0,
        light.parts,
        light.times,
        light.reach,
        TITLE_REACH.map(|d| d * light.reach)
    );
}
