//! Times for people: what each thing NVIDIA's three models are told costs, and what it changes in their pictures (measurements, not tests of anything).
//! They need NVIDIA's files: `DARNER_DLSS_PATH` names their folder.
//!
//! Two of one kind are made, one as the renderer has it and one that differs in one thing. They work by turns on the same pictures, so that what the
//! card's pace does meets both; what is said is the middle of the differences. Then each begins anew and makes the same few pictures, which are compared.
use std::ffi::{CStr, c_void};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::dlss::{Map, NGX, Ngx, well};
use super::generate::{self, Lie, turn};
use super::testgpu::{Gpu, committed};
use super::{dlss, nvidia_files, passes};

pub(super) const SIZE: [u32; 2] = [2560, 1440];
/// Pictures of the moving scene, two pixels further each.
const FRAMES: usize = 6;
const STEP: u32 = 2;

// ---- A scene with noise as rays make it ------------------------------------------------------------------------------------------------------

pub(super) fn hash(mut h: u32) -> u32 {
    h = (h ^ h >> 16).wrapping_mul(0x7feb_352d);
    h = (h ^ h >> 15).wrapping_mul(0x846c_a68b);
    h ^ h >> 16
}

pub(super) fn part(h: u32, n: u32) -> f32 {
    (h >> (8 * n) & 255) as f32 / 255.0
}

#[derive(Clone, Copy)]
pub(super) struct Texel {
    /// As in the engine's target: eight bits of sRGB.
    albedo: [f32; 3],
    specular: [f32; 3],
    normal: [f32; 3],
    rough: f32,
    pub(super) away: f32,
    hit: f32,
    pub(super) colour: [f32; 3],
}

pub(super) fn texel(x: u32, y: u32, n: u32) -> Texel {
    let x = x + STEP * n;
    let thing = hash((x / 160) << 16 ^ (y / 120));
    let fine = hash(x.wrapping_mul(0x9e37_79b1) ^ y.wrapping_mul(0x85eb_ca77));
    let noise = hash(fine ^ n.wrapping_mul(0xc2b2_ae3d) ^ 0x5bd1);
    let rough = [0.03, 0.15, 0.35, 0.6, 0.9][(thing % 5) as usize];
    let grain = if (x / 5 + y / 7) % 2 == 0 { 1.0 } else { 0.7 } * (0.85 + 0.15 * part(fine, 0));
    let srgb = |v: f32| ((v.clamp(0.0, 1.0) * 255.0).round() / 255.0).powf(2.2);
    let albedo = [0, 1, 2].map(|c| srgb((0.2 + 0.75 * part(thing, c + 1)) * grain));
    let metal = thing >> 4 & 7 == 0;
    let specular = if metal { albedo } else { [0.04; 3] };
    let (fx, fy) = (x as f32, y as f32);
    let bump = [0.25 * (fx / 9.0).sin(), 0.25 * (fy / 11.0).cos(), 1.0];
    let long = bump.iter().map(|v| v * v).sum::<f32>().sqrt();
    let away = 4.0 + 60.0 * part(thing, 2) + (fy % 120.0) * 0.02;
    let hit = if rough < 0.65 { 1.0 + 40.0 * part(hash(thing ^ 77), 0) + 0.5 * part(noise, 0) } else { 0.0 };
    // (Few rays for a pixel: most see little, some see a lamp.)
    let light = if part(noise, 1) < 0.7 { 0.5 } else { 2.2 } * (0.8 + 0.4 * (fx / 210.0).sin());
    let mirrored = if part(noise, 2) < 0.8 { 0.4 } else { 9.0 } * (1.0 - rough);
    let colour = [0, 1, 2].map(|c| 3.0 * (if metal { 0.0 } else { albedo[c] * light } + specular[c] * mirrored));
    Texel { albedo, specular, normal: bump.map(|v| v / long), rough, away, hit, colour }
}

/// What a picture says of a pixel, in four numbers.
type Says = fn(&Texel) -> [f32; 4];

fn colour(t: &Texel) -> [f32; 4] {
    [t.colour[0], t.colour[1], t.colour[2], 1.0]
}
fn albedo(t: &Texel) -> [f32; 4] {
    [t.albedo[0], t.albedo[1], t.albedo[2], 1.0]
}
fn specular(t: &Texel) -> [f32; 4] {
    [t.specular[0], t.specular[1], t.specular[2], 1.0]
}
fn facing(t: &Texel) -> [f32; 4] {
    [t.normal[0], t.normal[1], t.normal[2], t.rough]
}
fn rough(t: &Texel) -> [f32; 4] {
    [t.rough; 4]
}
fn hit(t: &Texel) -> [f32; 4] {
    [t.hit; 4]
}
fn depth(t: &Texel) -> [f32; 4] {
    [0.1 / t.away; 4]
}
fn metres(t: &Texel) -> [f32; 4] {
    [t.away; 4]
}
fn moved(_: &Texel) -> [f32; 4] {
    [STEP as f32, 0.0, 0.0, 0.0]
}
fn nothing(_: &Texel) -> [f32; 4] {
    [0.0; 4]
}

pub(super) fn to_half(v: f32) -> u16 {
    let bits = v.to_bits();
    let sign = (bits >> 16 & 0x8000) as u16;
    let small = f32::from_bits(bits & 0x7fff_ffff);
    if small < 6.2e-5 {
        return sign | (small * 16_777_216.0).round() as u16;
    }
    sign | ((small.min(65504.0).to_bits() - (112 << 23) + 0x1000) >> 13) as u16
}

fn from_half(h: u16) -> f32 {
    let small = u32::from(h & 0x7fff);
    let v = if small < 0x400 { small as f32 / 16_777_216.0 } else { f32::from_bits((small << 13) + (112 << 23)) };
    if h & 0x8000 != 0 { -v } else { v }
}

fn each(format: DXGI_FORMAT) -> u32 {
    match format {
        DXGI_FORMAT_R16G16B16A16_FLOAT => 8,
        DXGI_FORMAT_R16_FLOAT => 2,
        DXGI_FORMAT_R8_UNORM => 1,
        _ => 4,
    }
}

fn pack(format: DXGI_FORMAT, v: [f32; 4], out: &mut [u8]) {
    let byte = |v: f32| (v.clamp(0.0, 1.0) * 255.0).round() as u8;
    match format {
        DXGI_FORMAT_R16G16B16A16_FLOAT | DXGI_FORMAT_R16G16_FLOAT | DXGI_FORMAT_R16_FLOAT => {
            out.chunks_exact_mut(2).zip(v).for_each(|(o, v)| o.copy_from_slice(&to_half(v).to_le_bytes()));
        }
        DXGI_FORMAT_R8_UNORM | DXGI_FORMAT_R8G8B8A8_UNORM => out.iter_mut().zip(v).for_each(|(o, v)| *o = byte(v)),
        DXGI_FORMAT_R32_FLOAT | DXGI_FORMAT_R32G8X24_TYPELESS => out.copy_from_slice(&v[0].to_le_bytes()),
        DXGI_FORMAT_R11G11B10_FLOAT => {
            let [r, g, b, _] = v.map(|v| u32::from(to_half(v.max(0.0))));
            out.copy_from_slice(&(((r + 8) >> 4) | ((g + 8) >> 4) << 11 | ((b + 16) >> 5) << 22).to_le_bytes());
        }
        other => panic!("{other:?} is not made here"),
    }
}

/// One picture of the scene on the card. (A few threads: there are many of them.)
fn made(gpu: &Gpu, format: DXGI_FORMAT, says: Says, n: u32) -> ID3D12Resource {
    let [w, h] = SIZE;
    let bytes = each(format);
    let pitch = (w * bytes).next_multiple_of(256);
    let mut all = vec![0u8; (pitch * h) as usize];
    std::thread::scope(|s| {
        for (part, rows) in all.chunks_mut((pitch * h / 6) as usize).enumerate() {
            s.spawn(move || {
                for (y, row) in rows.chunks_exact_mut(pitch as usize).enumerate() {
                    let y = part as u32 * (h / 6) + y as u32;
                    row.chunks_exact_mut(bytes as usize).take(w as usize).enumerate().for_each(|(x, out)| pack(format, says(&texel(x as u32, y, n)), out));
                }
            });
        }
    });
    let deep = format == DXGI_FORMAT_R32G8X24_TYPELESS;
    let flags = if deep { D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL } else { D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS };
    let texture = generate::texture(&gpu.device, &generate::plain(SIZE, format, flags)).expect("a texture");
    let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, all.len() as u64, D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&rows, 0, &all);
    gpu.copy_rows(&texture, &rows, if deep { DXGI_FORMAT_R32_TYPELESS } else { format }, SIZE, pitch, true);
    texture
}

/// Something of the scene in all its pictures.
fn film(gpu: &Gpu, format: DXGI_FORMAT, says: Says) -> Vec<ID3D12Resource> {
    (0..FRAMES as u32).map(|n| made(gpu, format, says, n)).collect()
}

// ---- One of the library's, and what it takes -----------------------------------------------------------------------------------------------------

#[derive(Clone, Copy, Debug)]
enum Told {
    U(u32),
    I(i32),
    F(f32),
}
use Told::*;

impl Told {
    fn tell(self, map: Map, name: &CStr) {
        match self {
            U(v) => map.u32(name, v),
            I(v) => map.i32(name, v),
            F(v) => map.f32(name, v),
        }
    }
}

type Name = &'static CStr;
type Matrix = [[f32; 4]; 4];

/// How one is made, and what it is told of each picture.
#[derive(Clone)]
struct How {
    feature: i32,
    made: Vec<(Name, Told)>,
    /// Pictures by their names, none for "there is none".
    given: Vec<(Name, Option<Vec<ID3D12Resource>>)>,
    said: Vec<(Name, Told)>,
    matrices: Vec<(Name, Matrix)>,
    out: (Name, DXGI_FORMAT),
    reset: Name,
    /// Calls for a picture, and what counts them.
    calls: (u32, Option<Name>),
    /// What it reads lies ready for programs to read, not in the layout for everything.
    ready: bool,
}

impl How {
    fn make(&mut self, name: Name, to: Told) {
        self.made.retain(|m| m.0 != name);
        self.made.push((name, to));
    }

    fn give(&mut self, name: Name, to: Option<Vec<ID3D12Resource>>) {
        self.given.retain(|m| m.0 != name);
        self.given.push((name, to));
    }
}

struct One {
    how: How,
    ngx: Ngx,
    handle: *mut c_void,
    params: *mut c_void,
    outs: Vec<ID3D12Resource>,
}

impl One {
    fn new(gpu: &Gpu, how: How) -> Result<One, u32> {
        let &ngx = NGX.get().expect("the driver's part");
        let mut params = std::ptr::null_mut();
        // SAFETY: a place for the answer.
        assert!(well(unsafe { (ngx.allocate)(&mut params) }));
        let map = Map(params);
        how.made.iter().for_each(|&(name, v)| v.tell(map, name));
        let (mut handle, mut said) = (std::ptr::null_mut(), 0);
        // SAFETY: an open list, a place for the answer.
        gpu.run(|list| said = unsafe { (ngx.create)(list.as_raw(), how.feature, params, &mut handle) });
        if !well(said) || handle.is_null() {
            return Err(said);
        }
        let outs = (0..how.calls.0).map(|_| passes::texture(&gpu.device, SIZE, how.out.1).expect("a texture")).collect();
        Ok(One { how, ngx, handle, params, outs })
    }

    fn record(&self, list: &ID3D12GraphicsCommandList7, n: usize, reset: bool) {
        let (map, how) = (Map(self.params), &self.how);
        for (name, film) in &how.given {
            map.resource(name, film.as_ref().map_or(std::ptr::null_mut(), |film| film[n % film.len()].as_raw()));
        }
        how.said.iter().for_each(|&(name, v)| v.tell(map, name));
        how.matrices.iter().for_each(|(name, m)| map.pointer(name, m.as_ptr().cast()));
        // (Some are there under two names.)
        let mut reads: Vec<&ID3D12Resource> = how.given.iter().filter_map(|(_, f)| f.as_ref().map(|f| &f[n % f.len()])).collect();
        reads.sort_by_key(|r| r.as_raw() as usize);
        reads.dedup_by_key(|r| r.as_raw() as usize);
        let outs: Vec<_> = self.outs.iter().collect();
        // SAFETY: an open list; whoever records it keeps this until it has run.
        unsafe {
            if how.ready {
                turn(list, &reads, Lie::Home, Lie::Read);
            }
            turn(list, &outs, Lie::Home, Lie::Written);
            for (k, out) in self.outs.iter().enumerate() {
                map.resource(how.out.0, out.as_raw());
                if let Some(name) = how.calls.1 {
                    map.u32(name, k as u32 + 1);
                }
                map.u32(how.reset, u32::from(reset && k == 0));
                map.i32(how.reset, i32::from(reset && k == 0));
                let said = (self.ngx.evaluate)(list.as_raw(), self.handle, self.params, std::ptr::null());
                assert!(well(said), "{said:#x}");
            }
            turn(list, &outs, Lie::Written, Lie::Home);
            if how.ready {
                turn(list, &reads, Lie::Read, Lie::Home);
            }
        }
    }
}

impl Drop for One {
    fn drop(&mut self) {
        // SAFETY: made by the library for us; every list here is waited for.
        unsafe {
            (self.ngx.release)(self.handle);
            (self.ngx.destroy)(self.params);
        }
    }
}

// ---- The clock and the comparison --------------------------------------------------------------------------------------------------------------

/// A queue, and the card's clock around what is recorded for it.
pub(super) struct Clock {
    queue: ID3D12CommandQueue,
    kind: D3D12_COMMAND_LIST_TYPE,
    heap: ID3D12QueryHeap,
    answers: ID3D12Resource,
    rate: f64,
}

impl Clock {
    pub(super) fn new(gpu: &Gpu, kind: D3D12_COMMAND_LIST_TYPE) -> Clock {
        let mut heap: Option<ID3D12QueryHeap> = None;
        // SAFETY: plain creations and a question.
        unsafe {
            let queue: ID3D12CommandQueue = gpu.device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC { Type: kind, ..Default::default() }).expect("a queue");
            gpu.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 }, &mut heap).expect("a clock");
            let rate = queue.GetTimestampFrequency().expect("its pace") as f64 / 1000.0;
            Clock { queue, kind, heap: heap.expect("a clock"), answers: committed(&gpu.device, D3D12_HEAP_TYPE_READBACK, 16, D3D12_RESOURCE_FLAG_NONE), rate }
        }
    }

    /// How long what `f` records takes, in milliseconds.
    pub(super) fn of(&self, gpu: &Gpu, f: impl FnOnce(&ID3D12GraphicsCommandList7)) -> f64 {
        // SAFETY: a list of our own, waited for before anything goes; both numbers are written then.
        unsafe {
            let allocator: ID3D12CommandAllocator = gpu.device.CreateCommandAllocator(self.kind).expect("memory for a list");
            let list: ID3D12GraphicsCommandList = gpu.device.CreateCommandList(0, self.kind, &allocator, None).expect("a list");
            let list: ID3D12GraphicsCommandList7 = list.cast().expect("a list");
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, 0);
            f(&list);
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, 1);
            list.ResolveQueryData(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &self.answers, 0);
            list.Close().expect("the list closes");
            self.queue.ExecuteCommandLists(&[Some(list.cast().expect("a list"))]);
            let fence: ID3D12Fence = gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).expect("a fence");
            self.queue.Signal(&fence, 1).expect("a signal");
            fence.SetEventOnCompletion(1, Default::default()).expect("a wait");
            gpu.device.GetDeviceRemovedReason().expect("the device is there");
            let mut seen = std::ptr::null_mut();
            self.answers.Map(0, None, Some(&mut seen)).expect("mapped");
            let [from, to] = seen.cast::<[u64; 2]>().read();
            self.answers.Unmap(0, None);
            to.saturating_sub(from) as f64 / self.rate
        }
    }
}

pub(super) fn middle(mut v: Vec<f64>) -> f64 {
    v.sort_by(f64::total_cmp);
    v[v.len() / 2]
}

/// The last picture of a few from the beginning on, as it would be shown: numbers up to 255.
fn picture(gpu: &Gpu, one: &One, clock: &Clock) -> Vec<f32> {
    for n in 0..FRAMES {
        clock.of(gpu, |list| one.record(list, n, n == 0));
    }
    let (out, format) = (one.outs.last().expect("a picture"), one.how.out.1);
    let pitch = SIZE[0] * each(format);
    let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(pitch * SIZE[1]), D3D12_RESOURCE_FLAG_NONE);
    gpu.copy_rows(out, &rows, format, SIZE, pitch, false);
    let bytes = gpu.read_buffer(&rows, 0, u64::from(pitch * SIZE[1]));
    let light = |h: u32| {
        let v = from_half(h as u16).max(0.0);
        (v / (1.0 + v)).powf(1.0 / 2.2) * 255.0
    };
    match format {
        DXGI_FORMAT_R16G16B16A16_FLOAT => bytes.chunks_exact(8).flat_map(|p| [0, 2, 4].map(|c| light(u32::from(p[c]) | u32::from(p[c + 1]) << 8))).collect(),
        DXGI_FORMAT_R11G11B10_FLOAT => {
            let word = |p: &[u8]| u32::from_le_bytes([p[0], p[1], p[2], p[3]]);
            bytes.chunks_exact(4).map(word).flat_map(|v| [(v & 0x7ff) << 4, (v >> 11 & 0x7ff) << 4, (v >> 22) << 5].map(light)).collect()
        }
        _ => bytes.chunks_exact(4).flat_map(|p| [p[0], p[1], p[2]].map(f32::from)).collect(),
    }
}

fn apart(a: &[f32], b: &[f32]) -> String {
    let (mut most, mut sum, mut over, mut any) = (0f32, 0f64, 0usize, 0usize);
    for (a, b) in a.iter().zip(b) {
        let by = (a - b).abs();
        most = most.max(by);
        sum += f64::from(by);
        over += usize::from(by > 1.0);
        any += usize::from(by > 0.0);
    }
    if any == 0 { "the same to the last bit".into() } else { format!("{:.4} of 255 in the mean, up to {most:.1}, more than one step in {:.3} %", sum / a.len() as f64, over as f64 / a.len() as f64 * 100.0) }
}

/// What a case is called, how it differs, and the kind of queue it goes on.
struct Case<'a> {
    name: &'static str,
    differs: Box<dyn Fn(&mut How) + 'a>,
    kind: D3D12_COMMAND_LIST_TYPE,
}

fn case<'a>(name: &'static str, differs: impl Fn(&mut How) + 'a) -> Case<'a> {
    Case { name, differs: Box::new(differs), kind: D3D12_COMMAND_LIST_TYPE_DIRECT }
}

/// Each of `cases` against `usual`: what it costs more or less, and what it changes.
fn compare(gpu: &Gpu, usual: &How, cases: &[Case]) {
    const TURNS: usize = 90;
    let direct = Clock::new(gpu, D3D12_COMMAND_LIST_TYPE_DIRECT);
    let first = One::new(gpu, usual.clone()).expect("the usual one");
    (0..60).for_each(|n| _ = direct.of(gpu, |list| first.record(list, n, n == 0)));
    // (The first few from the beginning on still differ from all that follow: they are for nobody.)
    let early = picture(gpu, &first, &direct);
    let before = picture(gpu, &first, &direct);
    println!("the first against the second: {}", apart(&early, &before));
    println!("again: {}; brightness {:.1} of 255 in the mean", apart(&before, &picture(gpu, &first, &direct)), before.iter().map(|v| f64::from(*v)).sum::<f64>() / before.len() as f64);
    for Case { name, differs, kind } in cases {
        let mut how = usual.clone();
        differs(&mut how);
        let second = match One::new(gpu, how) {
            Ok(second) => second,
            Err(said) => {
                println!("{name}: refused ({said:#x})");
                continue;
            }
        };
        let clock = Clock::new(gpu, *kind);
        let (mut a, mut b) = (Vec::new(), Vec::new());
        for n in 0..TURNS {
            // (Whoever comes second finds the card awake: each is second by turns.)
            for which in [n % 2, (n + 1) % 2] {
                if which == 0 {
                    a.push(direct.of(gpu, |list| first.record(list, n, n == 0)));
                } else {
                    b.push(clock.of(gpu, |list| second.record(list, n, n == 0)));
                }
            }
        }
        let by = middle(a.iter().zip(&b).skip(10).map(|(a, b)| b - a).collect());
        println!("{name}: {:.3} ms against {:.3}, {by:+.3}; {}", middle(b.split_off(10)), middle(a.split_off(10)), apart(&before, &picture(gpu, &second, &clock)));
    }
    println!("{:?}", gpu.complaints());
}

fn begins() -> Option<Gpu> {
    let gpu = Gpu::get()?;
    println!("NGX: {:?}", dlss::prepare(&gpu.device, &nvidia_files::folders()));
    Some(gpu)
}

const SAME: Matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0]];
const LENS: Matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.78, 0.0, 0.0], [0.0, 0.0, 0.0, -1.0], [0.0, 0.0, 0.1, 0.0]];
const FOUR: DXGI_FORMAT = DXGI_FORMAT_R16G16B16A16_FLOAT;
const SMALL: DXGI_FORMAT = DXGI_FORMAT_R11G11B10_FLOAT;
const BYTES: DXGI_FORMAT = DXGI_FORMAT_R8G8B8A8_UNORM;

/// Ray Reconstruction as `dlss.rs` and `rr.rs` ask for it in the game: the engine's picture of four halves, the same again for the answer.
fn rays(gpu: &Gpu) -> How {
    let of = |format: DXGI_FORMAT, says: Says| Some(film(gpu, format, says));
    How {
        feature: 13,
        made: vec![
            (c"CreationNodeMask", U(1)),
            (c"VisibilityNodeMask", U(1)),
            (c"Width", U(SIZE[0])),
            (c"Height", U(SIZE[1])),
            (c"OutWidth", U(SIZE[0])),
            (c"OutHeight", U(SIZE[1])),
            (c"PerfQualityValue", I(5)),
            // (Light, movement as large as what is drawn, depth the other way round, its own exposure.)
            (c"DLSS.Feature.Create.Flags", I(1 | 2 | 8 | 64)),
            (c"DLSS.Enable.Output.Subrects", I(0)),
            (c"FreeMemOnReleaseFeature", I(1)),
            (c"DLSS.Denoise.Mode", I(1)),
            (c"DLSS.Roughness.Mode", U(1)),
            (c"DLSS.Use.HW.Depth", U(1)),
            (c"RayReconstruction.Hint.Render.Preset.DLAA", U(6)),
        ],
        given: vec![
            (c"Color", of(FOUR, colour)),
            (c"Depth", of(DXGI_FORMAT_R32G8X24_TYPELESS, depth)),
            (c"MotionVectors", of(DXGI_FORMAT_R16G16_FLOAT, moved)),
            (c"DLSS.Input.DiffuseAlbedo", of(FOUR, albedo)),
            (c"DLSS.Input.SpecularAlbedo", of(FOUR, specular)),
            (c"GBuffer.Normals", of(FOUR, facing)),
            (c"DLSSD.SpecularHitDistance", of(DXGI_FORMAT_R16_FLOAT, hit)),
            (c"DLSS.Input.Bias.Current.Color.Mask", of(DXGI_FORMAT_R8_UNORM, nothing)),
            (c"GBuffer.SpecularMvec", of(DXGI_FORMAT_R16G16_FLOAT, moved)),
            (c"ExposureTexture", None),
            (c"GBuffer.Roughness", None),
        ],
        said: vec![
            (c"Jitter.Offset.X", F(0.1)),
            (c"Jitter.Offset.Y", F(0.1)),
            (c"MV.Scale.X", F(1.0)),
            (c"MV.Scale.Y", F(1.0)),
            (c"Sharpness", F(0.0)),
            (c"DLSS.Pre.Exposure", F(1.0)),
            (c"DLSS.Exposure.Scale", F(1.0)),
            (c"FrameTimeDeltaInMsec", F(30.0)),
            (c"DLSS.Render.Subrect.Dimensions.Width", U(SIZE[0])),
            (c"DLSS.Render.Subrect.Dimensions.Height", U(SIZE[1])),
        ],
        matrices: vec![(c"WorldToViewMatrix", SAME), (c"ViewToClipMatrix", LENS)],
        out: (c"Output", FOUR),
        reset: c"Reset",
        calls: (1, None),
        ready: false,
    }
}

#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_each_thing_the_rays_are_told_costs() {
    let Some(gpu) = begins() else { return };
    let gpu = &gpu;
    let flags = |h: &mut How, to: i32| h.make(c"DLSS.Feature.Create.Flags", I(to));
    let colours = |h: &mut How, format: DXGI_FORMAT| {
        h.give(c"DLSS.Input.DiffuseAlbedo", Some(film(gpu, format, albedo)));
        h.give(c"DLSS.Input.SpecularAlbedo", Some(film(gpu, format, specular)));
    };
    let mut computing = case("on a queue for computing", |_| {});
    computing.kind = D3D12_COMMAND_LIST_TYPE_COMPUTE;
    let cases = [
        case("the same again", |_| {}),
        computing,
        case("what it reads ready to be read", |h| h.ready = true),
        case("the answer in 11, 11 and 10 bits", |h| h.out.1 = SMALL),
        case("the picture in 11, 11 and 10 bits", |h| h.give(c"Color", Some(film(gpu, SMALL, colour)))),
        case("both colours of surfaces in 11, 11 and 10 bits", |h| colours(h, SMALL)),
        case("both colours of surfaces in bytes", |h| colours(h, BYTES)),
        case("depth in a texture of its own, 32 bits", |h| h.give(c"Depth", Some(film(gpu, DXGI_FORMAT_R32_FLOAT, depth)))),
        case("CONTROL, has to differ: no movement", |h| h.give(c"MotionVectors", Some(film(gpu, DXGI_FORMAT_R16G16_FLOAT, nothing)))),
        case("no mask", |h| h.give(c"DLSS.Input.Bias.Current.Color.Mask", None)),
        case("not where mirrored things were", |h| h.give(c"GBuffer.SpecularMvec", None)),
        case("not how far mirrored light went", |h| h.give(c"DLSSD.SpecularHitDistance", None)),
        case("neither of the three", |h| {
            for name in [c"DLSS.Input.Bias.Current.Color.Mask", c"GBuffer.SpecularMvec", c"DLSSD.SpecularHitDistance"] {
                h.give(name, None);
            }
        }),
        case("no exposure of its own", |h| flags(h, 1 | 2 | 8)),
        case("roughness by itself", |h| {
            h.make(c"DLSS.Roughness.Mode", U(0));
            h.give(c"GBuffer.Roughness", Some(film(gpu, DXGI_FORMAT_R8_UNORM, rough)));
        }),
        case("depth in metres", |h| {
            h.make(c"DLSS.Use.HW.Depth", U(0));
            flags(h, 1 | 2 | 64);
            h.give(c"Depth", Some(film(gpu, DXGI_FORMAT_R32_FLOAT, metres)));
        }),
        case("movement not marked as small", |h| flags(h, 1 | 8 | 64)),
        case("a part of the answer may be asked for", |h| h.make(c"DLSS.Enable.Output.Subrects", I(1))),
        case("a folded network", |h| h.make(c"DLSS.Use.Folded.Network", U(1))),
        case("an unfolded network", |h| h.make(c"DLSS.Use.Folded.Network", U(0))),
    ];
    compare(gpu, &rays(gpu), &cases);
}

// ---- The other two ----------------------------------------------------------------------------------------------------------------------------

/// As the picture is shown.
fn shown(t: &Texel) -> [f32; 4] {
    let [r, g, b] = t.colour.map(|v| (v / (1.0 + v)).powf(1.0 / 2.2));
    [r, g, b, 1.0]
}

/// A picture under one of a library's names, and the part of it that counts: all.
macro_rules! part {
    ($how:expr, $name:literal, $film:expr) => {{
        $how.given.push((name(concat!($name, "\0")), $film));
        for (n, v) in [("X", 0), ("Y", 0)].iter().map(|(a, v)| (format!(concat!($name, "SubrectBase{}\0"), a), *v)).chain([(concat!($name, "SubrectWidth\0").to_owned(), SIZE[0]), (concat!($name, "SubrectHeight\0").to_owned(), SIZE[1])]) {
            $how.said.push((name(n.leak()), U(v)));
        }
    }};
}

fn name(of: &'static str) -> Name {
    CStr::from_bytes_with_nul(of.as_bytes()).expect("a name")
}

/// Neural rendering as `neural.rs` asks for it, with what the settings say of it at first.
fn neural(gpu: &Gpu) -> How {
    let of = |format: DXGI_FORMAT, says: Says| Some(film(gpu, format, says));
    let mut how = How {
        feature: 18,
        made: vec![(c"CreationNodeMask", U(1)), (c"VisibilityNodeMask", U(1)), (c"DLSSNR.Upscaling", U(0)), (c"DLSSNR.Hint.Render.Preset", U(0)), (c"DLSSNR.Scale", F(1.0)), (c"DLSSNR.ScalingRatio", F(1.0))],
        given: Vec::new(),
        said: vec![
            (c"DLSSNR.MVecScaleX", F(1.0)),
            (c"DLSSNR.MVecScaleY", F(1.0)),
            (c"DLSSNR.ScalingRatio", F(1.0)),
            (c"DLSSNR.Intensity", F(1.0)),
            (c"DLSSNR.LocalToneStrength", F(0.0)),
            (c"DLSSNR.LocalStructureStrength", F(1.0)),
            (c"DLSSNR.SkinStructureStrength", F(0.0)),
            (c"DLSSNR.Enabled", U(1)),
            (c"DLSSNR.DepthInverted", U(1)),
            (c"DLSSNR.Style", U(0)),
            (c"DLSSNR.UseAutoMask", U(1)),
            (c"DLSSNR.UICorrection", U(0)),
        ],
        matrices: Vec::new(),
        out: (c"DLSSNR.Output", BYTES),
        reset: c"DLSSNR.Reset",
        calls: (1, None),
        ready: false,
    };
    for name in [c"Width", c"OutWidth", c"DLSSNR.Width", c"DLSSNR.InputWidth", c"DLSSNR.OutputWidth", c"DLSSNR.Output.Width"] {
        how.make(name, U(SIZE[0]));
    }
    for name in [c"Height", c"OutHeight", c"DLSSNR.Height", c"DLSSNR.InputHeight", c"DLSSNR.OutputHeight", c"DLSSNR.Output.Height"] {
        how.make(name, U(SIZE[1]));
    }
    let picture = of(BYTES, shown);
    part!(how, "DLSSNR.Backbuffer", picture.clone());
    part!(how, "DLSSNR.Color", picture);
    part!(how, "DLSSNR.Depth", of(DXGI_FORMAT_R32G8X24_TYPELESS, depth));
    part!(how, "DLSSNR.MVec", of(DXGI_FORMAT_R16G16_FLOAT, moved));
    how.said.extend([(c"DLSSNR.OutputSubrectBaseX", U(0)), (c"DLSSNR.OutputSubrectBaseY", U(0)), (c"DLSSNR.OutputSubrectWidth", U(SIZE[0])), (c"DLSSNR.OutputSubrectHeight", U(SIZE[1]))]);
    how
}

#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_each_thing_neural_rendering_is_told_costs() {
    let Some(gpu) = begins() else { return };
    let gpu = &gpu;
    let say = |h: &mut How, name: Name, to: Told| {
        h.said.retain(|s| s.0 != name);
        h.said.push((name, to));
    };
    let mut computing = case("on a queue for computing", |_| {});
    computing.kind = D3D12_COMMAND_LIST_TYPE_COMPUTE;
    // (The picture under one of its two names only is refused: 0xbad00005.)
    let cases = [
        case("the same again", |_| {}),
        computing,
        case("what it reads ready to be read", |h| h.ready = true),
        case("the picture and the answer in 11, 11 and 10 bits", |h| {
            let picture = Some(film(gpu, SMALL, shown));
            h.give(c"DLSSNR.Color", picture.clone());
            h.give(c"DLSSNR.Backbuffer", picture);
            h.out.1 = SMALL;
        }),
        case("depth in a texture of its own, 32 bits", |h| h.give(c"DLSSNR.Depth", Some(film(gpu, DXGI_FORMAT_R32_FLOAT, depth)))),
        case("CONTROL, has to differ: structure at nought", |h| say(h, c"DLSSNR.LocalStructureStrength", F(0.0))),
        case("CONTROL, has to differ: another picture", |h| {
            let picture = Some(film(gpu, BYTES, albedo));
            h.give(c"DLSSNR.Color", picture.clone());
            h.give(c"DLSSNR.Backbuffer", picture);
        }),
        case("without its own mask", |h| say(h, c"DLSSNR.UseAutoMask", U(0))),
        case("no skin strength said", |h| say(h, c"DLSSNR.SkinStructureStrength", F(-1.0))),
    ];
    compare(gpu, &neural(gpu), &cases);
}

/// Three generated pictures as `dlssg.rs` asks for them.
fn generated(gpu: &Gpu) -> How {
    let of = |format: DXGI_FORMAT, says: Says| Some(film(gpu, format, says));
    let aspect = SIZE[0] as f32 / SIZE[1] as f32;
    // (The lens of the scene and its way back; the camera stands still, what is seen goes by.)
    let lens: Matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, aspect, 0.0, 0.0], [0.0, 0.0, 0.0, -1.0], [0.0, 0.0, 0.1, 0.0]];
    let back: Matrix = [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0 / aspect, 0.0, 0.0], [0.0, 0.0, 0.0, 10.0], [0.0, 0.0, -1.0, 0.0]];
    let mut how = How {
        feature: 11,
        made: vec![
            (c"CreationNodeMask", U(1)),
            (c"VisibilityNodeMask", U(1)),
            (c"Width", U(SIZE[0])),
            (c"Height", U(SIZE[1])),
            (c"DLSSG.BackbufferFormat", U(BYTES.0 as u32)),
            (c"DLSSG.InternalWidth", U(SIZE[0])),
            (c"DLSSG.InternalHeight", U(SIZE[1])),
            (c"DLSSG.DynamicResolution", U(0)),
        ],
        given: [c"DLSSG.HUDLess", c"DLSSG.UI", c"DLSSG.UIAlpha", c"DLSSG.OutputReal", c"DLSSG.OutputDisableInterpolation", c"DLSSG.BidirectionalDistortionField"].map(|n| (n, None)).to_vec(),
        said: Vec::new(),
        matrices: vec![(c"DLSSG.CameraViewToClip", lens), (c"DLSSG.ClipToCameraView", back), (c"DLSSG.ClipToLensClip", SAME), (c"DLSSG.ClipToPrevClip", SAME), (c"DLSSG.PrevClipToClip", SAME)],
        out: (c"DLSSG.OutputInterpolated", BYTES),
        reset: c"DLSSG.Reset",
        calls: (3, Some(c"DLSSG.MultiFrameIndex")),
        ready: true,
    };
    for name in [c"DLSSG.JitterOffsetX", c"DLSSG.JitterOffsetY", c"DLSSG.CameraPinholeOffsetX", c"DLSSG.CameraPinholeOffsetY", c"DLSSG.CameraPosX", c"DLSSG.CameraPosY", c"DLSSG.CameraPosZ"] {
        how.said.push((name, F(0.0)));
    }
    for (name, v) in [
        (c"DLSSG.MvecScaleX", 1.0 / SIZE[0] as f32),
        (c"DLSSG.MvecScaleY", 1.0 / SIZE[1] as f32),
        (c"DLSSG.CameraUpX", 0.0),
        (c"DLSSG.CameraUpY", 1.0),
        (c"DLSSG.CameraUpZ", 0.0),
        (c"DLSSG.CameraRightX", 1.0),
        (c"DLSSG.CameraRightY", 0.0),
        (c"DLSSG.CameraRightZ", 0.0),
        (c"DLSSG.CameraFwdX", 0.0),
        (c"DLSSG.CameraFwdY", 0.0),
        (c"DLSSG.CameraFwdZ", -1.0),
        (c"DLSSG.CameraNear", 0.1),
        (c"DLSSG.CameraFar", 10000.0),
        (c"DLSSG.CameraFOV", 1.0),
        (c"DLSSG.CameraAspectRatio", aspect),
    ] {
        how.said.push((name, F(v)));
    }
    for (name, v) in [
        (c"DLSSG.MultiFrameCount", 3),
        (c"DLSSG.ColorBuffersHDR", 0),
        (c"DLSSG.DepthInverted", 1),
        (c"DLSSG.CameraMotionIncluded", 1),
        (c"DLSSG.NotRenderingGameFrames", 0),
        (c"DLSSG.OrthoProjection", 0),
        (c"DLSSG.MvecDilated", 0),
        (c"DLSSG.MvecJittered", 0),
        (c"DLSSG.MenuDetectionEnabled", 0),
    ] {
        how.said.push((name, U(v)));
    }
    part!(how, "DLSSG.Backbuffer", of(BYTES, shown));
    part!(how, "DLSSG.MVecs", of(DXGI_FORMAT_R16G16_FLOAT, moved));
    part!(how, "DLSSG.Depth", of(DXGI_FORMAT_R32G8X24_TYPELESS, depth));
    how
}

#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_each_thing_frame_generation_is_told_costs() {
    let Some(gpu) = begins() else { return };
    let gpu = &gpu;
    let say = |h: &mut How, name: Name, to: u32| {
        h.said.retain(|s| s.0 != name);
        h.said.push((name, U(to)));
    };
    let mut computing = case("on a queue for computing", |_| {});
    computing.kind = D3D12_COMMAND_LIST_TYPE_COMPUTE;
    let cases = [
        case("the same again", |_| {}),
        computing,
        case("what it reads at home", |h| h.ready = false),
        case("depth in a texture of its own, 32 bits", |h| h.give(c"DLSSG.Depth", Some(film(gpu, DXGI_FORMAT_R32_FLOAT, depth)))),
        case("CONTROL, has to differ: movements ten times as large", |h| {
            h.said.retain(|s| s.0 != c"DLSSG.MvecScaleX");
            h.said.push((c"DLSSG.MvecScaleX", F(10.0 / SIZE[0] as f32)));
        }),
        case("CONTROL, has to differ: another picture", |h| h.give(c"DLSSG.Backbuffer", Some(film(gpu, BYTES, albedo)))),
        case("depth in 16 bits", |h| h.give(c"DLSSG.Depth", Some(film(gpu, DXGI_FORMAT_R16_FLOAT, depth)))),
        case("movements said to be the nearest thing's", |h| say(h, c"DLSSG.MvecDilated", 1)),
        case("the picture as one without an interface too", |h| {
            let picture = h.given.iter().find(|g| g.0 == c"DLSSG.Backbuffer").and_then(|g| g.1.clone());
            h.give(c"DLSSG.HUDLess", picture);
        }),
    ];
    compare(gpu, &generated(gpu), &cases);
}
