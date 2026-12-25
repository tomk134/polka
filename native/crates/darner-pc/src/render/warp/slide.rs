//! Frame Warp as the player had it in Polka: the picture slides sideways, by whole pixels, to where the newest turn of the camera has it, and nothing
//! bends.
//!
//! NVIDIA's library turns a picture about the eye. That tilts it towards its corners, bows poles and trees near the sides, uncovers strips at the top
//! and the bottom too, and what is generated from it bows with it. A slide leaves every line as it is and moves none up or down. The strip that it
//! uncovers at one side is filled by stretching the picture near that side, up to its own last pixel (`shaders/warp_slide.hlsl`). The library is not
//! needed for any of it.
//!
//! DLSS frame generation is not told of a slide by a field: it gets what it would have got if the engine had drawn the picture there. Depth and
//! movements go along, and the camera is one whose projection is off by as much ([`slid_view`]). A movement also counts how far the slide itself went
//! since the frame before. From Polka's `framewarp.rs`, `framewarp/margin.rs` and `framewarp/guides.rs` (GPL-3.0-or-later).
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::super::generate::{Inputs, Lie, View, turn};
use super::super::passes::{self, Pass};
use super::{Keeps, Picture, Told, orbit_view, yes};

const PICTURE: &[u8] = include_bytes!("../../../shaders/warp_slide_picture.dxil");
const GUIDES: &[u8] = include_bytes!("../../../shaders/warp_slide_guides.dxil");
const WORDS: usize = 6;
/// A smaller turn (degrees) is none.
const LEAST: f64 = 0.02;
/// So far (in pixels) the turn has to be beyond the slide that is shown until that changes.
const HOLD: f64 = 0.75;
/// So many pictures DLSS refuses in a row until those of that size do not slide any more.
const REFUSALS: u32 = 3;

/// Whether pictures slide (`POLKA_FRAME_WARP_SLIDE`, yes by default); else NVIDIA's library turns them.
pub(super) fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = yes(std::env::var("POLKA_FRAME_WARP_SLIDE").ok().as_deref(), true);
        tracing::info!("Frame Warp: {} (POLKA_FRAME_WARP_SLIDE)", if on { "pictures slide sideways, without NVIDIA's library" } else { "NVIDIA's library turns the pictures" });
        on
    })
}

// ---- How far ------------------------------------------------------------------------------------------------------------------------------

/// How far to the right a turn of the camera to the right by `yaw` radians takes the middle of the picture, which is 1 wide (so it is less than nought).
fn shift(view: &View, yaw: f64) -> f64 {
    let m = view.to(&orbit_view(view, yaw, 0.0, 0.0));
    // (The camera turns about its eye: at which depth the middle is looked at does not matter.)
    let at = |c: usize| 0.5 * m[2][c] + m[3][c];
    let by = 0.5 * at(0) / at(3);
    if by.is_finite() { by } else { 0.0 }
}

/// Whole pixels, so that no picture is made anew between its own. What is `shown` stays until the wish is well past it: a steady turn keeps one slide
/// then, and moves evenly.
fn whole_pixels(wish: f64, shown: i32, most: i32) -> i32 {
    let next = if (wish - f64::from(shown)).abs() < HOLD { shown } else { wish.round() as i32 };
    next.clamp(-most, most)
}

/// The most a picture so wide slides: 96 pixels of 2560.
fn most(width: u32) -> i32 {
    (width / 80 * 3) as i32
}

/// The camera that sees the picture where a slide by `part` of its width to the right puts it.
fn slid_view(view: &View, part: f64) -> View {
    let by = 2.0 * part;
    let mut slid = *view;
    for r in 0..4 {
        slid.to_clip[r][0] += by * view.to_clip[r][3];
    }
    for c in 0..4 {
        slid.from_clip[3][c] -= by * view.from_clip[0][c];
    }
    slid
}

/// What the program for depth and movements is told: the part of them that is used, the slides of this frame and the one before (parts of the width), and
/// how many texels one unit of a movement is (the engine's `vectors_scale`, sign and all). None: the numbers make no sense.
fn guide_words(used: [u32; 2], [now, before]: [f64; 2], scale: f32) -> Option<[u32; WORDS]> {
    let wide = f64::from(used[0]);
    let unit = if scale == 0.0 { 1.0 } else { scale };
    // (A movement leads from a pixel to where it was: the slide of then less that of now.)
    let numbers = [now * wide, before * wide, (before - now) * wide / f64::from(unit), unit.into()].map(|v| v as f32);
    let [slid, before, moved, unit] = numbers.map(f32::to_bits);
    numbers.iter().all(|v| v.is_finite()).then_some([used[0], used[1], slid, before, moved, unit])
}

// ---- The card's part ----------------------------------------------------------------------------------------------------------------------

/// A frame's depth and movements after its slide, at home between lists.
struct Guides {
    depth: ID3D12Resource,
    vectors: ID3D12Resource,
    /// The engine's they stand for.
    of: [([u32; 2], DXGI_FORMAT); 2],
}

/// The present's.
#[derive(Default)]
pub(super) struct Slide {
    picture: Option<Pass>,
    guides: Option<Pass>,
    slid: Option<(ID3D12Resource, [u32; 2], DXGI_FORMAT)>,
    made: Option<Arc<Guides>>,
    /// The last picture's, in pixels to the right.
    pixels: i32,
    /// The same as a part of its width, as DLSS was told of it.
    before: f64,
    trouble: Trouble,
}

/// What went wrong lately. A slide that fails is left alone for some seconds, longer each time, and then tried again: the card's memory may only have been
/// full for a moment.
#[derive(Default)]
struct Trouble {
    until: Option<Instant>,
    times: u32,
    /// How many pictures in a row DLSS made nothing of, and the size it is not asked for any more.
    refusals: u32,
    refused: Option<[u32; 2]>,
}

impl Trouble {
    fn over(&self, size: [u32; 2], now: Instant) -> bool {
        self.refused != Some(size) && self.until.is_none_or(|until| now >= until)
    }

    /// How long it is left alone.
    fn fails(&mut self, now: Instant) -> Duration {
        self.times += 1;
        let rest = Duration::from_secs((5 << (self.times - 1).min(4)).min(60));
        self.until = Some(now + rest);
        rest
    }

    /// Whether that was once too often.
    fn refuses(&mut self, size: [u32; 2]) -> bool {
        self.refusals += 1;
        if self.refusals >= REFUSALS {
            (self.refusals, self.refused) = (0, Some(size));
        }
        self.refused == Some(size)
    }
}

impl Slide {
    /// Whether pictures of this size slide now.
    pub(super) fn may(&self, size: [u32; 2]) -> bool {
        on() && self.trouble.over(size, Instant::now())
    }

    /// Whether DLSS made nothing of pictures of this size that were slid.
    pub(super) fn refused(&self, size: [u32; 2]) -> bool {
        self.trouble.refused == Some(size)
    }

    /// The next picture is shown where the engine drew it.
    pub(super) fn still(&mut self) {
        (self.pixels, self.before) = (0, 0.0);
    }

    /// Nobody wants it: its textures go. (Lists that still use them have them.)
    pub(super) fn let_go(&mut self) {
        self.still();
        (self.slid, self.made) = (None, None);
    }

    /// It came to nothing, and `why`.
    pub(super) fn failed(&mut self, why: &str) {
        self.let_go();
        let rest = self.trouble.fails(Instant::now());
        tracing::warn!("Frame Warp: no picture slides for {} s: {why}", rest.as_secs());
    }

    /// DLSS made nothing of a picture of this size that was slid: whether they do not slide any more.
    pub(super) fn refuses(&mut self, size: [u32; 2]) -> bool {
        self.still();
        let over = self.trouble.refuses(size);
        tracing::warn!("Frame Warp: DLSS frame generation made nothing of a picture that was slid{}", if over { ": those of this size stay where they are from here on" } else { "" });
        over
    }

    /// Slides `picture` for a turn to the right by `yaw` radians: how many pixels to the right (0: not at all), and where it is then, at home.
    pub(super) fn shows(
        &mut self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList7,
        picture: Picture,
        view: &View,
        yaw: f64,
        keeps: &mut Keeps,
    ) -> Result<(i32, Option<ID3D12Resource>), String> {
        let pixels = self.next(picture.size, view, yaw);
        if pixels == 0 {
            return Ok((0, None));
        }
        let into = self.place(device, picture)?;
        // SAFETY: an open list of ours; the picture is at home and stays with the list, as does ours.
        unsafe {
            self.records(device, list, picture, pixels, &into);
            turn(list, &[picture.texture], Lie::Read, Lie::Home);
        }
        keeps.push(Box::new(into.clone()));
        self.trouble.times = 0;
        Ok((pixels, Some(into)))
    }

    /// Slides the picture generated ones are to be made of, in its place, for a turn to the right by `yaw` radians: how many pixels to the right, and what
    /// DLSS is told. `reset`: there is none before it. Nothing is recorded if it fails.
    #[allow(clippy::too_many_arguments)]
    pub(super) fn before_generated(
        &mut self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList7,
        picture: Picture,
        inputs: &Inputs,
        view: &View,
        reset: bool,
        yaw: f64,
        keeps: &mut Keeps,
    ) -> Result<(i32, Told), String> {
        if !reset {
            // (Something was made of the last one.)
            self.trouble.refusals = 0;
        }
        let pixels = self.next(picture.size, view, yaw);
        let now = f64::from(pixels) / f64::from(picture.size[0].max(1));
        let before = if reset { now } else { self.before };
        let said = &inputs.said;
        if said.vectors_size != said.render {
            return Err(format!("the movements are {:?} and the depth is {:?}", said.vectors_size, said.render));
        }
        let words = guide_words(said.render, [now, before], said.vectors_scale[0]).ok_or("its movements have no scale")?;
        let guides = self.guides_for(device, inputs)?;
        let into = if pixels == 0 { None } else { Some(self.place(device, picture)?) };
        let Some(pass) = &mut self.guides else { return Err("nothing is made for it".into()) };
        let (engines, ours) = ([&inputs.copies.depth, &inputs.copies.vectors], [&guides.depth, &guides.vectors]);
        // (Always, once there are slides: DLSS then sees the same textures in every frame.)
        // SAFETY: an open list of ours; the copies are at home, and all of them stay with the list.
        unsafe {
            turn(list, &engines, Lie::Home, Lie::Read);
            turn(list, &ours, Lie::Home, Lie::Written);
            let [reads, writes] = [engines, ours].map(|two| [0, 1].map(|i| (two[i], guides.of[i].1)));
            pass.run(device, list, &words, &reads.map(Some), &[(writes[0].0, DXGI_FORMAT_R32_FLOAT), writes[1]], said.render.map(|n| n.div_ceil(8)));
            turn(list, &ours, Lie::Written, Lie::Home);
            turn(list, &engines, Lie::Read, Lie::Home);
        }
        if let Some(into) = into {
            // SAFETY: as above; both are as large and of the same format.
            unsafe {
                self.records(device, list, picture, pixels, &into);
                turn(list, &[picture.texture], Lie::Read, Lie::CopiedInto);
                list.CopyResource(picture.texture, &into);
                turn(list, &[picture.texture], Lie::CopiedInto, Lie::Home);
            }
            keeps.push(Box::new(into));
        }
        self.before = now;
        self.trouble.times = 0;
        let told = Told { field: None, guides: Some([guides.depth.clone(), guides.vectors.clone()]), view: slid_view(view, now) };
        keeps.push(Box::new(guides));
        Ok((pixels, told))
    }

    fn next(&mut self, size: [u32; 2], view: &View, yaw: f64) -> i32 {
        let turns = yaw.abs().to_degrees() >= LEAST;
        self.pixels = if turns { whole_pixels(shift(view, yaw) * f64::from(size[0]), self.pixels, most(size[0])) } else { 0 };
        self.pixels
    }

    /// Where a picture goes when it slides, and the program that takes it there.
    fn place(&mut self, device: &ID3D12Device, picture: Picture) -> Result<ID3D12Resource, String> {
        if self.picture.is_none() {
            self.picture = Some(Pass::new(device, PICTURE, WORDS as u32, 1, 1)?);
        }
        if let Some(slid) = self.slid.as_ref().filter(|s| (s.1, s.2) == (picture.size, picture.format)) {
            return Ok(slid.0.clone());
        }
        let made = passes::texture(device, picture.size, picture.format)?;
        self.slid = Some((made.clone(), picture.size, picture.format));
        Ok(made)
    }

    /// Records the slide of `picture`, which is at home and left as programs read it, into `into`, which is at home.
    ///
    /// # Safety
    /// `list` is open; [`Self::place`] went well; both textures live until the list has run.
    unsafe fn records(&mut self, device: &ID3D12Device, list: &ID3D12GraphicsCommandList7, picture: Picture, pixels: i32, into: &ID3D12Resource) {
        let Some(pass) = &mut self.picture else { return };
        let [w, h] = picture.size;
        let words = [w, h, (pixels as f32).to_bits(), 0, 0, 1f32.to_bits()];
        // SAFETY: the caller's.
        unsafe {
            turn(list, &[picture.texture], Lie::Home, Lie::Read);
            turn(list, &[into], Lie::Home, Lie::Written);
            pass.run(device, list, &words, &[Some((picture.texture, picture.format))], &[(into, picture.format)], picture.size.map(|n| n.div_ceil(8)));
            turn(list, &[into], Lie::Written, Lie::Home);
        }
    }

    /// Ours for the frame's depth and movements, and the program that fills them.
    fn guides_for(&mut self, device: &ID3D12Device, inputs: &Inputs) -> Result<Arc<Guides>, String> {
        // SAFETY: plain questions about live textures.
        let of = [&inputs.copies.depth, &inputs.copies.vectors].map(|t| unsafe { t.GetDesc() }).map(|d| ([d.Width as u32, d.Height], passes::plain(d.Format)));
        if self.guides.is_none() {
            self.guides = Some(Pass::new(device, GUIDES, WORDS as u32, 2, 2)?);
        }
        if let Some(guides) = self.made.as_ref().filter(|g| g.of == of) {
            return Ok(guides.clone());
        }
        let [depth, vectors] = of;
        if !matches!(vectors.1, DXGI_FORMAT_R16G16_FLOAT | DXGI_FORMAT_R32G32_FLOAT | DXGI_FORMAT_R16G16B16A16_FLOAT) {
            return Err(format!("nobody knows movements of format {}", vectors.1.0));
        }
        if of.iter().any(|(size, _)| (0..2).any(|i| size[i] < inputs.said.render[i])) {
            return Err(format!("depth and movements ({of:?}) are smaller than what was drawn"));
        }
        let made = Arc::new(Guides { depth: passes::texture(device, depth.0, DXGI_FORMAT_R32_FLOAT)?, vectors: passes::texture(device, vectors.0, vectors.1)?, of });
        tracing::info!("Frame Warp: DLSS frame generation gets depth and movements that go along with the slide: {of:?}");
        self.made = Some(made.clone());
        Ok(made)
    }
}

#[cfg(test)]
#[path = "slide_tests.rs"]
mod tests;
