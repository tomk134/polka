//! The frames' pictures: ours of the engine's, and with generation those between them ([`generate`]). A part of [`super`]: the engine's thread makes them,
//! on the engine's queue, and [`super::stage`] shows them.
//!
//! The engine draws into its pictures again before the window is through with them: they are copied, the interface beside the picture, and laid over each
//! other when they are shown. With generation the pictures between the last frame and this one are made of the copy. A frame that has nothing to be made
//! of (a menu, a film, a load) is shown as if there were none of this; one that has nothing before it, or failed, is shown in the others' time.
//!
//! What takes long of this goes on a queue beside the engine's ([`super::super::beside`]): there the engine's queue only copies what it writes again.
use std::time::Duration;

use super::super::clock;
use super::super::dlssg::{Feature, For, Work};
use super::super::generate::{self, Generator, Lie, View};
use super::super::streamline::{Constants, Is, Tag};
use super::super::warp;
use super::stage::Frame;
use super::streams::Between;
use super::*;

/// Where a camera `shows` what lies 15 m (`POLKA_PINS_AHEAD`) ahead of the camera `drawn`, the one the interface was drawn for, against the middle: in parts of the picture,
/// to the right and down. Nought if that makes no sense, and never more than a tenth.
fn seen_at(drawn: &View, shows: &View) -> [f64; 2] {
    // (What carries a marker is near: a car or a bike to get on, a door. Farther off the camera's own steps count for less.)
    static AHEAD_M: std::sync::OnceLock<f64> = std::sync::OnceLock::new();
    let ahead = *AHEAD_M.get_or_init(|| std::env::var("POLKA_PINS_AHEAD").ok().and_then(|v| v.trim().parse::<f64>().ok()).filter(|v| v.is_finite() && *v > 0.5).unwrap_or(15.0));
    let [_, _, forward, at] = drawn.axes();
    let p: [f64; 3] = std::array::from_fn(|i| f64::from(at[i]) + ahead * f64::from(forward[i]));
    let through = |m: &[[f64; 4]; 4], v: [f64; 4]| -> [f64; 4] { std::array::from_fn(|c| (0..4).map(|r| v[r] * m[r][c]).sum()) };
    let clip = through(&shows.to_clip, through(&shows.from_world, [p[0], p[1], p[2], 1.0]));
    let part = |v: f64| if v.is_finite() { v.clamp(-0.1, 0.1) } else { 0.0 };
    if clip[3].abs() < 1e-6 { [0.0; 2] } else { [part(0.5 * clip[0] / clip[3]), part(-0.5 * clip[1] / clip[3])] }
}

/// What the interface pins to things of the world (a marker over a car) can go along with the world in generated pictures and under Frame Warp:
/// `POLKA_PINS_FOLLOW=1`. Without it the interface stays where the engine drew it, as Darner and LarpSandwich have it: all of it goes by one
/// point 15 m ahead, so a text that belongs to the screen, and a marker that is nearer than that, stood at two places in turn and flickered
/// (seen with two pictures to a frame, 12-26).
fn pins_follow() -> bool {
    pins_by() != 0.0
}

/// `POLKA_PINS_FOLLOW=<number>`: how much of the way they go (none without it; 0 or off: none).
fn pins_by() -> f32 {
    static BY: std::sync::OnceLock<f32> = std::sync::OnceLock::new();
    *BY.get_or_init(|| match std::env::var("POLKA_PINS_FOLLOW").ok().as_deref().map(str::trim) {
        None | Some("") | Some("off") => 0.0,
        Some(v) => v.parse::<f32>().ok().filter(|v| v.is_finite()).map_or(0.0, |v| v.clamp(-4.0, 4.0)),
    })
}

/// Failures one after the other until it rests.
const ENOUGH: u32 = 8;
/// Sets of pictures that are used in turn. One is on the screen while the next is made, and the one behind that is recorded by then.
const SETS: usize = 3;

/// Ours for a frame, at home between lists.
pub(super) struct Pictures {
    pub(super) size: [u32; 2],
    pub(super) format: DXGI_FORMAT,
    pub(super) real: ID3D12Resource,
    pub(super) generated: Vec<ID3D12Resource>,
    /// The interface: its size and format.
    pub(super) over: Option<(ID3D12Resource, [u32; 2], DXGI_FORMAT)>,
}

#[derive(Default)]
pub(super) struct Generated {
    each: u32,
    told: Option<(u32, Generator, Result<u32, String>)>,
    /// By the frames' numbers, with the last frame that had them.
    sets: [Option<(Arc<Pictures>, u64)>; SETS],
    feature: Option<Arc<Feature>>,
    failures: u32,
    /// The camera of the frame before, if pictures can be made between it and the next, and when that was.
    earlier: Option<View>,
    last: Option<Instant>,
    made: u64,
    /// [`Frame::pinned`] of the frame that is being made.
    pinned: (Vec<[f32; 2]>, [f32; 2]),
}

/// The queue beside the engine's, and what goes on it.
pub(super) struct Late {
    queue: ID3D12CommandQueue,
    air: Air,
    /// The engine's picture as it was, by the frames' numbers: its size and its format as the card has them.
    seen: [Option<(ID3D12Resource, [u32; 2], DXGI_FORMAT)>; beside::ROUND],
    /// The frame before was made here.
    last: bool,
    left_out: super::super::reflex::LeftOut,
}

impl Late {
    fn new(device: &ID3D12Device) -> Result<Late, String> {
        Ok(Late { queue: beside::queue(device)?, air: Air::of(device, D3D12_COMMAND_LIST_TYPE_COMPUTE)?, seen: Default::default(), last: false, left_out: Default::default() })
    }

    /// Where the engine's `picture` is kept for frame `number`.
    fn place(&mut self, device: &ID3D12Device, picture: &ID3D12Resource, number: u64) -> Result<(ID3D12Resource, [u32; 2]), String> {
        // SAFETY: a plain question about a live texture.
        let desc = unsafe { picture.GetDesc() };
        let (size, format) = ([desc.Width as u32, desc.Height], desc.Format);
        let place = &mut self.seen[number as usize % beside::ROUND];
        // (A list on its way keeps the one that goes.)
        *place = place.take().filter(|p| (p.1, p.2) == (size, format));
        if place.is_none() {
            *place = Some((generate::texture(device, &generate::plain(size, format, D3D12_RESOURCE_FLAG_NONE))?, size, format));
        }
        place.as_ref().map(|p| (p.0.clone(), size)).ok_or_else(|| "no place for the picture".into())
    }

    /// `queue` does what it is given from now on only when the card has come to `until` here.
    fn keeps_back(&self, queue: &ID3D12CommandQueue, until: u64) -> Result<(), String> {
        // SAFETY: a fence of ours and a queue of its device. (What signals it was sent, and waits for nothing that comes behind this.)
        unsafe {
            if self.air.fence.GetCompletedValue() < until {
                queue.Wait(&self.air.fence, until).map_err(err("a wait for the queue beside"))?;
            }
        }
        Ok(())
    }
}

#[cfg(test)]
impl Generated {
    pub(super) fn made(&self) -> u64 {
        self.made
    }

    /// Those of frame `number`, one of the last.
    pub(super) fn last_ones(&self, number: u64) -> Arc<Pictures> {
        self.sets[number as usize % SETS].as_ref().expect("a frame's pictures").0.clone()
    }
}

/// What the engine shows, for [`State::make`].
pub(super) struct Engines<'a> {
    pub(super) picture: &'a Arc<Tex>,
    pub(super) bright: bool,
    pub(super) over: Option<&'a (Arc<Tex>, DXGI_FORMAT, bool)>,
    pub(super) size: [u32; 2],
    /// Where it lies in the window.
    pub(super) canvas: Canvas,
    pub(super) format: DXGI_FORMAT,
    pub(super) panes: &'a [Arc<Pane>],
    /// As [`Laid::white`].
    pub(super) white: f32,
}

/// Whether the time from the last frame to this one says that something held the game up: what the generator knows of the pictures before is worth
/// nothing then, and what it would make of the two is a smear. (`usual`: how long a frame takes lately.)
fn held_up(took: Duration, usual: Duration) -> bool {
    took > Duration::from_millis(100).max(usual * 3)
}

/// Records a copy of the first picture of `from`, which is at home and has this size, into `to`.
///
/// # Safety
/// An open list; both live until it has run, and `to` is to be copied into.
unsafe fn copy(list: &ID3D12GraphicsCommandList7, from: &ID3D12Resource, to: &ID3D12Resource, [right, bottom]: [u32; 2]) {
    let whole = |r: &ID3D12Resource| D3D12_TEXTURE_COPY_LOCATION {
        // SAFETY: a borrowed pointer nobody releases.
        pResource: unsafe { std::mem::transmute_copy(r) },
        Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 },
    };
    // SAFETY: the caller's.
    unsafe { list.CopyTextureRegion(&whole(to), 0, 0, 0, &whole(from), Some(&D3D12_BOX { right, bottom, back: 1, ..Default::default() })) };
}

/// Records copies: from, to, and how large.
///
/// # Safety
/// As for [`copy`]; what is copied into is at home before and after.
unsafe fn copied(list: &ID3D12GraphicsCommandList7, copies: &[(&ID3D12Resource, &ID3D12Resource, [u32; 2])]) {
    let into: Vec<_> = copies.iter().map(|&(_, to, _)| to).collect();
    // SAFETY: the caller's.
    unsafe {
        generate::turn(list, &into, Lie::Home, Lie::CopiedInto);
        copies.iter().for_each(|&(from, to, size)| copy(list, from, to, size));
        generate::turn(list, &into, Lie::CopiedInto, Lie::Home);
    }
}

impl State {
    /// Until the card is through with all of the frames' pictures.
    pub(super) fn settle(&mut self) -> Result<(), String> {
        self.air.settle(&self.queue)?;
        self.late.as_mut().map_or(Ok(()), |late| late.air.settle(&late.queue))
    }

    /// Whether this frame's work goes beside the next frame: if there is some worth it, and a queue for it.
    fn goes_beside(&mut self, generates: bool) -> bool {
        if !beside::wanted() || !(generates || super::super::neural::waits()) {
            return false;
        }
        if !self.stage.has_own_queue() {
            beside::give_up("the window has no queue of its own");
            return false;
        }
        if self.late.is_none() {
            match Late::new(&self.device) {
                Ok(late) => {
                    tracing::info!("PC renderer: neural rendering, Frame Warp and the generated pictures go beside the next frame (POLKA_BESIDE=0: on the engine's queue)");
                    self.late = Some(late);
                }
                Err(why) => {
                    beside::give_up(&why);
                    return false;
                }
            }
        }
        if let Some(late) = &mut self.late {
            late.left_out.tell(&late.queue);
        }
        true
    }

    /// How many are made to each frame from here on; what changes is said, and what is not needed any more goes.
    fn each(&mut self) -> u32 {
        generate::sweep();
        let (count, who) = generate::asked();
        let wanted = generate::wanted();
        let each = wanted.clone().unwrap_or(0);
        let g = &mut self.generated;
        let now = (count, who, wanted);
        if g.told.as_ref() != Some(&now) {
            match &now.2 {
                Ok(0) if g.told.is_some() => tracing::info!("frame generation: off"),
                Ok(0) => {}
                Ok(n) => tracing::info!("frame generation: on, {}x by {who:?} ({}x was asked for)", n + 1, count + 1),
                Err(why) => tracing::warn!("frame generation: off, {}x was asked for: {why}", count + 1),
            }
            g.told = Some(now);
        }
        if each != g.each {
            g.each = each;
            // (Lists and frames that still use them have them.)
            (g.earlier, g.sets) = (None, Default::default());
            if each == 0 {
                (g.feature, g.failures) = (None, 0);
                generate::let_go();
            }
        }
        each
    }

    /// Makes the frame's pictures, and those between the last frame and this one: the frame for the window, and how many generated ones it has of how many
    /// parts (none: it is shown as it comes). `plain`: there are to be none. The list is on its way when this comes back.
    pub(super) fn make(&mut self, of: &Engines, plain: bool) -> Result<(Frame, Option<(u32, u32)>), String> {
        let each = self.each();
        // (Streamline makes them at the present, if the picture is all there is in the window.)
        let streams = each > 0 && generate::asked().1 == Generator::Streamline && of.canvas.is_whole();
        let ours = if streams { 0 } else { each };
        let now = Instant::now();
        let took = self.generated.last.replace(now).map_or(Duration::ZERO, |last| now.saturating_duration_since(last));
        // (Whatever ends this early leaves the next frame without one before it.)
        let earlier = self.generated.earlier.take().filter(|_| !held_up(took, frames::usual()));
        let mut inputs = (each > 0).then(generate::take).flatten().filter(|_| !plain).and_then(|i| i.view.map(|view| (i, view)));
        let number = self.number + 1;
        let beside = self.goes_beside(inputs.is_some());
        let mut of_it = self.pictures(of, inputs.as_ref().map_or(0, |_| ours), number, beside);
        if inputs.is_some()
            && let Err(why) = &of_it
        {
            generate::give_up(why.clone());
            inputs = None;
            of_it = self.pictures(of, 0, number, beside);
        }
        // (Without memory for a copy the engine's own is shown, and the engine waits for that.)
        let pictures = of_it.map_err(|why| self.stage.note(format!("a copy of the picture, which is shown itself: {why}"))).ok();
        let n = self.air.open(&self.device)?;
        let mut keeps = warp::Keeps::new();
        let over = of.over.zip(pictures.as_ref().and_then(|p| p.over.as_ref())).map(|(engine_s, (ours, size, _))| (&engine_s.0.resource, ours, *size));
        // Beside the next frame: what the engine writes again is copied on its queue, and the rest goes on the other. `m`: the list there.
        let place = match (&pictures, &mut self.late) {
            (Some(pictures), Some(late)) if beside => match late.place(&self.device, &of.picture.resource, number) {
                Ok(place) => Some((place, pictures, late)),
                Err(why) => {
                    beside::give_up(&why);
                    None
                }
            },
            _ => None,
        };
        let (list, seen, m) = if let Some(((seen, whole), pictures, late)) = place {
            let copies: Vec<_> = std::iter::once((&of.picture.resource, &seen, whole)).chain(over).collect();
            // SAFETY: the list is open; the engine's pictures are at home, as are ours, and all are kept with it.
            unsafe { copied(&self.air.all[n].list, &copies) };
            let flight = &mut self.air.all[n];
            flight.pictures.extend(std::iter::once(of.picture).chain(of.over.map(|o| &o.0)).cloned());
            flight.keeps.push(Box::new((pictures.clone(), seen.clone())));
            self.air.fly(n, &self.queue)?;
            // SAFETY: a fence of ours and a queue of its device.
            unsafe { late.queue.Wait(&self.air.fence, self.air.n) }.map_err(err("a wait for the frame"))?;
            let m = late.air.open(&self.device)?;
            keeps.push(Box::new(seen.clone()));
            (late.air.all[m].list.clone(), Some(seen), Some(m))
        } else {
            // (What was made beside this comes first: both ways use the same.)
            if let Some(late) = self.late.as_mut().filter(|late| late.last) {
                late.last = false;
                late.keeps_back(&self.queue, late.air.n)?;
            }
            (self.air.all[n].list.clone(), None, None)
        };
        let picture = seen.as_ref().unwrap_or(&of.picture.resource);
        let mut clock = clock::of_the_screen();
        let mut mark = |kind, name| clock.iter_mut().for_each(|clock| clock.mark(&list, kind, name));
        mark(clock::NEURAL, "neural rendering");
        // SAFETY: an open list of ours; the picture is at home and kept with the list.
        let worked = unsafe { super::super::neural::over(&self.device, &list, picture, of.bright.then_some(of.white), &mut keeps) };
        let (texture, format) = worked.as_ref().map_or((picture, of.format), |(t, f)| (t, *f));
        // (Before the interface and the panels come over it. With generation the copy is turned, below.)
        mark(clock::FOR_THE_WINDOW, "copies for the window, and the warp");
        let turned = if each > 0 { None } else { self.warp.shows(&self.device, &list, warp::Picture { texture, size: of.size, format }, &mut keeps) };
        let texture = turned.as_ref().unwrap_or(texture);
        let itself = pictures.is_none();
        if let Some(pictures) = &pictures {
            // (Neural rendering's has the format of the engine's, or a kin the card copies.)
            let copies: Vec<_> = std::iter::once((texture, &pictures.real, of.size)).chain(over.filter(|_| m.is_none())).collect();
            // SAFETY: an open list of ours; all are at home, and kept with the list.
            unsafe { copied(&list, &copies) };
        }
        let pictures = pictures.clone().unwrap_or_else(|| {
            let over = of.over.map(|(t, format, _)| (t.resource.clone(), size_of_it(t), *format));
            Arc::new(Pictures { size: of.size, format, real: texture.clone(), generated: Vec::new(), over })
        });
        if inputs.is_some() {
            mark(clock::BETWEEN, "frame generation");
        }
        self.generated.pinned = Default::default();
        let (mut sent, mut between) = (None, None);
        let made = match inputs {
            Some((inputs, view)) if streams => {
                let frame = *sent.insert(reflex::submitted());
                between = self.tells(of, &list, &pictures, &inputs, view, earlier, frame, each, &mut keeps);
                None
            }
            Some((inputs, view)) => Some(self.generates(of, &list, &pictures, &inputs, view, earlier, &mut keeps)),
            None => None,
        };
        clock.iter().for_each(|clock| clock.close(&list));
        keeps.push(Box::new((pictures.clone(), worked)));
        let queue = match (m, &mut self.late) {
            (Some(m), Some(late)) => {
                late.air.all[m].keeps.append(&mut keeps);
                let before = late.air.n;
                late.air.fly(m, &late.queue)?;
                late.last = true;
                // (So the next frame's lists begin behind the work of the one before this: nothing it still reads is written again.)
                late.keeps_back(&self.queue, before)?;
                clock.into_iter().for_each(|clock| clock.sent(&late.air.fence, late.air.n, true));
                &late.queue
            }
            _ => {
                let flight = &mut self.air.all[n];
                flight.pictures.extend(std::iter::once(of.picture).chain(of.over.map(|o| &o.0)).cloned());
                flight.keeps.append(&mut keeps);
                self.air.fly(n, &self.queue)?;
                clock.into_iter().for_each(|clock| clock.sent(&self.air.fence, self.air.n, false));
                &self.queue
            }
        };
        // SAFETY: a fence of ours and a queue of its device.
        unsafe { queue.Signal(&self.ready, number) }.map_err(err("a frame's pictures"))?;
        // (Only now is it certain that there is a frame of this number to wait for.)
        self.number = number;
        if let Some((_, last)) = &mut self.generated.sets[number as usize % SETS] {
            *last = number;
        }
        let told = sent.unwrap_or_else(reflex::submitted);
        // (Streamline sees to that itself.)
        reflex::generates(made.is_some() && each > 0);
        let presented = made.is_some() && each > 0 && reflex::handed_over(told);
        let frame = Frame {
            number,
            pictures,
            made: number,
            canvas: of.canvas,
            bright: of.bright,
            over: of.over.map(|o| o.2),
            panes: of.panes.to_vec(),
            free: each > 0,
            shot: plain,
            itself,
            reflex: told,
            presented,
            between,
            pinned: std::mem::take(&mut self.generated.pinned),
        };
        Ok((frame, made.map(|made| (made, each + 1))))
    }

    /// Tells Streamline of a frame, `frame` by Reflex's count, whose picture without the interface is in `pictures`: what goes with it to the present, where
    /// `each` pictures are to be made to it.
    #[allow(clippy::too_many_arguments)]
    fn tells(
        &mut self,
        of: &Engines,
        list: &ID3D12GraphicsCommandList7,
        pictures: &Arc<Pictures>,
        inputs: &generate::Inputs,
        view: View,
        earlier: Option<View>,
        frame: u64,
        each: u32,
        keeps: &mut warp::Keeps,
    ) -> Option<Between> {
        let said = &inputs.said;
        let reset = said.reset || earlier.is_none();
        let turned = warp::Picture { texture: &pictures.real, size: of.size, format: of.format };
        let told = self.warp.before_generated(&self.device, list, turned, inputs, &view, reset, keeps);
        let shown = told.as_ref().map_or(view, |told| told.view);
        let guides = told.as_ref().and_then(|told| told.guides.as_ref());
        let [depth, vectors] = guides.map_or([&inputs.copies.depth, &inputs.copies.vectors], |[depth, vectors]| [depth, vectors]);
        // SAFETY: plain questions about live textures.
        let descs = [depth, vectors].map(|t| unsafe { t.GetDesc() }.Format);
        let mut tags = vec![Tag { is: Is::Depth, texture: depth, size: said.render }, Tag { is: Is::Movements, texture: vectors, size: said.vectors_size }];
        if let Some(field) = told.as_ref().and_then(|told| told.field.as_ref()) {
            // SAFETY: as above.
            let desc = unsafe { field.GetDesc() };
            tags.push(Tag { is: Is::Field, texture: field, size: [desc.Width as u32, desc.Height] });
        }
        let constants = Constants::of(&shown, earlier.as_ref().unwrap_or(&shown), said, reset);
        let done = if frame == 0 { Err("the frame has no number: low latency is not on".to_owned()) } else { streamline::camera(frame, &constants) };
        // SAFETY: an open list of ours; all are at home, and the list keeps them: the copies here, what is the warp's by itself.
        let done = done.and_then(|()| unsafe { streamline::tag(frame, list, &tags) });
        drop(tags);
        keeps.push(Box::new(inputs.copies.clone()));
        let g = &mut self.generated;
        if let Err(why) = done {
            if told.is_some() {
                // (It may be what Streamline does not take: the next goes without.)
                self.warp.refuses(of.size);
            }
            g.failures += 1;
            if g.failures >= ENOUGH {
                streamline::fails(&format!("{ENOUGH} frames one after the other, the last: {why}"));
                g.failures = 0;
            }
            self.stage.note(format!("Streamline: a frame without generated ones: {why}"));
            return None;
        }
        g.failures = 0;
        g.earlier = Some(shown);
        Some(Between { count: each, depth: descs[0], movements: descs[1] })
    }

    /// Records the making of the pictures between the last frame and this one, whose own is in `pictures`: how many there are to be shown.
    #[allow(clippy::too_many_arguments)]
    fn generates(
        &mut self,
        of: &Engines,
        list: &ID3D12GraphicsCommandList7,
        pictures: &Arc<Pictures>,
        inputs: &generate::Inputs,
        view: View,
        earlier: Option<View>,
        keeps: &mut warp::Keeps,
    ) -> u32 {
        let each = pictures.generated.len() as u32;
        let made_for = For { size: of.size, format: of.format, render: inputs.said.render };
        let reset = inputs.said.reset || earlier.is_none();
        let bright = of.format == DXGI_FORMAT_R16G16B16A16_FLOAT || of.bright && of.white > 0.0;
        let turned = warp::Picture { texture: &pictures.real, size: of.size, format: of.format };
        let field = self.warp.before_generated(&self.device, list, turned, inputs, &view, reset, keeps);
        let feature = match self.generated.feature.clone().filter(|f| f.of == made_for) {
            Some(feature) => Ok(feature),
            None => Feature::new(list, made_for).map(Arc::new),
        };
        let done = feature.as_ref().map_err(String::clone).and_then(|feature| {
            let field = field.as_ref();
            let reads: Vec<_> = [&pictures.real, &inputs.copies.depth, &inputs.copies.vectors].into_iter().chain(field.into_iter().flat_map(warp::Told::reads)).collect();
            let writes: Vec<_> = pictures.generated.iter().collect();
            let earlier = earlier.as_ref().unwrap_or(&view);
            let work = Work { feature, picture: &pictures.real, into: &pictures.generated, inputs, view: &view, earlier, reset, bright, field };
            // SAFETY: an open list of ours; the pictures are at home, and all is kept with the list, the feature too.
            unsafe {
                generate::turn(list, &reads, Lie::Home, Lie::Read);
                generate::turn(list, &writes, Lie::Home, Lie::Written);
                let done = work.record(list);
                generate::turn(list, &writes, Lie::Written, Lie::Home);
                generate::turn(list, &reads, Lie::Read, Lie::Home);
                done
            }
        });
        keeps.push(Box::new((inputs.copies.clone(), feature.clone().ok())));
        let g = &mut self.generated;
        // (One that cannot be made is not asked for at every frame.)
        let unmade = feature.is_err();
        g.feature = feature.ok();
        if let Err(why) = done {
            if field.is_some() {
                // (It may be what DLSS does not take: the next goes without.)
                self.warp.refuses(of.size);
            }
            g.failures += 1;
            if unmade || g.failures >= ENOUGH {
                let times = if unmade { "it is not made".to_owned() } else { format!("{} failures one after the other, the last", g.failures) };
                generate::give_up(format!("{times}: {why} (a newer nvngx_dlssg.dll in the folder dlss beside the program may help)"));
                g.failures = 0;
            }
            self.stage.note(format!("a generated frame: {why}"));
            return 0;
        }
        g.failures = 0;
        let shown = field.map_or(view, |told| told.view);
        g.earlier = Some(shown);
        if !reset && pins_follow() {
            let (before, now) = (seen_at(&view, earlier.as_ref().unwrap_or(&view)), seen_at(&view, &shown));
            let parts = f64::from(each + 1);
            let between = (1..=each).map(|i| {
                let t = f64::from(i) / parts;
                [0, 1].map(|c| (before[c] + (now[c] - before[c]) * t) as f32)
            });
            let by = pins_by();
            g.pinned = (between.map(|p| p.map(|v| v * by)).collect(), now.map(|v| v as f32 * by));
            static SAID: std::sync::atomic::AtomicU32 = std::sync::atomic::AtomicU32::new(0);
            if (before[0].abs() > 0.004 || now[0].abs() > 0.002) && SAID.fetch_add(1, std::sync::atomic::Ordering::Relaxed) < 12 {
                tracing::info!("interface: what is pinned to the world goes along: the frame before had it at {before:?}, this one at {now:?} of the picture, {each} pictures between, times {by}");
            }
        }
        if reset {
            // (Between this and what was before there is nothing to be made: the engine's own is shown.)
            return 0;
        }
        if g.made == 0 {
            tracing::info!("frame generation: the first pictures are made: {}x, {made_for:?}, interface {}", each + 1, if of.over.is_some() { "beside it" } else { "none or in the picture" });
        }
        g.made += u64::from(each);
        each
    }

    /// The set of pictures for frame `number`, with `each` generated ones at least. The lists the engine's queue is given from now on may write it, and
    /// those of the one `beside` it.
    fn pictures(&mut self, of: &Engines, each: u32, number: u64, beside: bool) -> Result<Arc<Pictures>, String> {
        let over = of.over.map(|(t, format, _)| (size_of_it(t), *format));
        let place = number as usize % SETS;
        let texture = |size, format, flags| generate::texture(&self.device, &generate::plain(size, format, flags));
        let had = self.generated.sets[place].take().filter(|(p, _)| (p.size, p.format) == (of.size, of.format));
        let whole = |p: &Pictures| p.generated.len() >= each as usize && over.is_none_or(|over| p.over.as_ref().is_some_and(|o| (o.1, o.2) == over));
        let (made, last) = match had {
            Some((had, last)) if whole(&had) => (had, last),
            // (What fits stays, and with it that somebody may still look at it.)
            had => {
                let last = had.as_ref().map_or(0, |(_, last)| *last);
                let had = had.as_ref().map(|(p, _)| p);
                let real = had.map_or_else(|| texture(of.size, of.format, D3D12_RESOURCE_FLAG_NONE), |p| Ok(p.real.clone()))?;
                let mut generated = had.map_or(Vec::new(), |p| p.generated.clone());
                while generated.len() < each as usize {
                    generated.push(texture(of.size, of.format, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS)?);
                }
                let fits = had.and_then(|p| p.over.clone()).filter(|o| over.is_none_or(|over| (o.1, o.2) == over));
                let over = match (fits, over) {
                    (None, Some((size, format))) => Some((texture(size, format, D3D12_RESOURCE_FLAG_NONE)?, size, format)),
                    (fits, _) => fits,
                };
                (Arc::new(Pictures { size: of.size, format: of.format, real, generated, over }), last)
            }
        };
        self.stage.leaves(last, &self.queue)?;
        if let Some(late) = self.late.as_ref().filter(|_| beside) {
            self.stage.leaves(last, &late.queue)?;
        }
        self.generated.sets[place] = Some((made.clone(), last));
        Ok(made)
    }
}

/// How large the engine takes a picture to be.
fn size_of_it(t: &Tex) -> [u32; 2] {
    [t.title.width as u32, t.title.height]
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_frame_that_was_held_up_has_nothing_before_it() {
        let ms = Duration::from_millis;
        assert!(!held_up(ms(55), ms(17)) && !held_up(ms(99), ms(20)), "frames that are long and short in turn");
        assert!(held_up(ms(120), ms(33)) && held_up(ms(400), ms(50)));
        assert!(!held_up(ms(120), ms(45)) && held_up(ms(140), ms(45)));
    }
}
