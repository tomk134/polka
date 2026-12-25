//! Times for people: what the structures for rays cost in a frame, piece by piece, and what rays cost afterwards by how the structures were built
//! (measurements, not tests of anything; `docs/PC_RENDER.md`, "Structures for rays").
//!
//! The things are made up, their numbers are not: a frame of the game on a busy street (`bench-mod`, 11,400 frames) brings 37 structures of 7,300
//! triangles in about three geometries up to date, builds one or two, unpacks 180 buffers for them, and builds structures of 4150, 2077, 64, 13 and
//! one instance.
use windows::Win32::Graphics::Direct3D12::*;

use super::mapper::Mapper;
use super::pipelines::tests::compiled;
use super::rays::{self, Built, Geometry, Inputs, NOWHERE, Program, Rays, SMALL_HEAD, TOP};
use super::testgpu::{Gpu, committed};

type List = ID3D12GraphicsCommandList7;

const UPDATE: u32 = 1;
const SMALLER: u32 = 2;
const FAST_TRACE: u32 = 4;
const FAST_BUILD: u32 = 8;
const AGAIN: u32 = 0x20;

/// Structures that move, geometries of each, squares along a side of each geometry.
const MOVING: usize = 37;
const PARTS: usize = 3;
const SIDE: u32 = 35;
/// Structures that stand, and how many instances the frame's structures of instances have.
const STANDING: usize = 500;
const TOPS: [u32; 5] = [4150, 2077, 1, 64, 13];
const STAMPS: u32 = 32;

fn chance(seed: &mut u64) -> u32 {
    *seed = seed.wrapping_mul(6364136223846793005).wrapping_add(1442695040888963407);
    (*seed >> 33) as u32
}
fn part(seed: &mut u64) -> f32 {
    (chance(seed) & 0xffff) as f32 / 65536.0
}

/// A buffer of the card's own that is filled piece by piece.
struct Store {
    buffer: ID3D12Resource,
    va: u64,
    bytes: Vec<u8>,
    room: usize,
}

impl Store {
    fn new(gpu: &Gpu, kind: D3D12_HEAP_TYPE, room: usize) -> Store {
        let buffer = committed(&gpu.device, kind, room as u64, D3D12_RESOURCE_FLAG_NONE);
        // SAFETY: a plain query.
        let va = unsafe { buffer.GetGPUVirtualAddress() };
        Store { buffer, va, bytes: Vec::new(), room }
    }
    fn put(&mut self, words: &[u32]) -> u64 {
        self.bytes.resize(self.bytes.len().next_multiple_of(256), 0);
        let at = self.bytes.len() as u64;
        self.bytes.extend(words.iter().flat_map(|w| w.to_le_bytes()));
        assert!(self.bytes.len() <= self.room, "more room");
        self.va + at
    }
    fn send(&self, gpu: &Gpu, processors: bool) {
        if processors {
            // SAFETY: a buffer the processor writes, as long as what is copied.
            unsafe {
                let mut p = std::ptr::null_mut();
                self.buffer.Map(0, None, Some(&mut p)).unwrap();
                std::ptr::copy_nonoverlapping(self.bytes.as_ptr(), p.cast::<u8>(), self.bytes.len());
            }
        } else {
            gpu.write_buffer(&self.buffer, 0, &self.bytes);
        }
    }
}

/// The corner of a skin: a tube with bulges, bent by `pose`.
fn skin(u: f32, v: f32, seed: f32, pose: f32) -> [f32; 3] {
    let (a, h) = (u * std::f32::consts::TAU, v * 1.8);
    let r = 0.18 + 0.05 * (h * 7.0 + seed * 9.0).sin() + 0.02 * (a * 5.0 + seed).cos();
    let bend = pose * (h * 2.0 + seed * 5.0).sin() * 0.25;
    [r * a.cos() + bend + (seed * 3.0).sin() * 0.4, h, r * a.sin() + bend * 0.5 + (seed * 3.0).cos() * 0.4]
}

/// Corners' numbers of a grid of `side` by `side` squares, in blocks of ten by ten.
fn blocks_of(side: u32) -> Vec<Vec<[u32; 3]>> {
    let mut all = Vec::new();
    for by in 0..side.div_ceil(10) {
        for bx in 0..side.div_ceil(10) {
            let mut block = Vec::new();
            for y in 10 * by..(10 * by + 10).min(side) {
                for x in 10 * bx..(10 * bx + 10).min(side) {
                    let n = |x: u32, y: u32| y * (side + 1) + x;
                    block.extend([[n(x, y), n(x + 1, y), n(x, y + 1)], [n(x + 1, y), n(x + 1, y + 1), n(x, y + 1)]]);
                }
            }
            all.push(block);
        }
    }
    all
}

/// The console's packed triangles (`shaders/rays.hlsl`).
fn packed(blocks: &[Vec<[u32; 3]>]) -> Vec<u32> {
    let described: usize = blocks.iter().map(Vec::len).sum();
    let mut words = vec![blocks.len() as u32, described as u32, 0];
    let (mut list, mut numbers) = (Vec::new(), Vec::<u16>::new());
    for (b, block) in blocks.iter().enumerate() {
        let first = numbers.len() as u32;
        words.extend([(first >> 16) << 14, first & 0xffff, 0, 0]);
        let mut known: Vec<u32> = Vec::new();
        for t in block {
            let places = t.map(|c| known.iter().position(|&k| k == c).unwrap_or_else(|| {
                known.push(c);
                known.len() - 1
            }) as u32);
            assert!(known.len() <= 128);
            list.push((b as u32) << 21 | places[0] | places[1] << 7 | places[2] << 14);
        }
        numbers.extend(known.iter().map(|&k| k as u16));
    }
    words.extend(list);
    numbers.resize(numbers.len().next_multiple_of(2), 0);
    words.extend(numbers.chunks(2).map(|c| u32::from(c[0]) | u32::from(c[1]) << 16));
    words
}

/// Positions in 8 bytes behind their head.
fn small(corners: &[[f32; 3]]) -> Vec<u32> {
    let begin = [-4.0f32; 3];
    let step = [1.0 / 65536.0f32, 1.0 / 65536.0, 1.0 / 4096.0];
    let mut words = vec![begin[0].to_bits(), begin[1].to_bits(), begin[2].to_bits(), 2, step[0].to_bits(), step[1].to_bits(), step[2].to_bits(), 0];
    for c in corners {
        let n: [u32; 3] = std::array::from_fn(|i| ((c[i] - begin[i]) / step[i]) as u32);
        words.extend([n[0] << 8 | n[1] & 0xff, n[2] << 16 | n[1] >> 8]);
    }
    words
}

fn both(a: u32, b: u32) -> u64 {
    u64::from(a) | u64::from(b) << 32
}

/// A structure of geometry: what it is made of (for each pose), its flags, where it is.
struct Thing {
    of: [Vec<Geometry>; 2],
    flags: u32,
    at: u64,
    notes: [u64; 2],
}

/// One of our programs, as the recorder has them.
struct Run {
    step: Program,
    words: Vec<u32>,
    from: [u64; 2],
    to: u64,
    groups: u32,
}

/// What the ways of doing it differ in.
#[derive(Clone, Copy, PartialEq, Debug)]
struct Way {
    /// Unpacked triangles are kept from the build before.
    numbers_kept: bool,
    /// The triangles are kept beside the structure for programs that hit one.
    positions: bool,
}
const NOW: Way = Way { numbers_kept: false, positions: true };

pub(super) struct Street {
    r: Rays,
    pub(super) gpu: Gpu,
    moving: Vec<Thing>,
    standing: Vec<Thing>,
    /// The instances' descriptions of each of [`TOPS`], as the engine writes them.
    instances: Vec<u64>,
    /// Structures of them, traced fast.
    lists: Vec<(u64, u64, u64)>,
    bench: ID3D12Resource,
    _stores: Vec<Store>,
    queries: ID3D12QueryHeap,
    times: ID3D12Resource,
    rate: f64,
}

/// Everything waits for everything.
fn wait(l: &List) {
    let all = D3D12_GLOBAL_BARRIER { SyncBefore: D3D12_BARRIER_SYNC_ALL, SyncAfter: D3D12_BARRIER_SYNC_ALL, AccessBefore: D3D12_BARRIER_ACCESS_COMMON, AccessAfter: D3D12_BARRIER_ACCESS_COMMON };
    let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &all } };
    // SAFETY: the description lives for the call.
    unsafe { l.Barrier(&[group]) };
}

impl Street {
    /// `moving`, `standing`: the flags those are built with. `processors`: what moves lies in the PC's own memory.
    fn new(moving: u32, standing: u32, processors: bool) -> Option<Street> {
        Some(Street::with(Gpu::get()?, moving, standing, processors, 5))
    }

    pub(super) fn with(gpu: Gpu, moving: u32, standing: u32, processors: bool, mut seed: u64) -> Street {
        let r = Rays::new(&gpu.device, &Mapper::new(&gpu.device).unwrap()).expect("structures for rays");
        let mut store = Store::new(&gpu, if processors { D3D12_HEAP_TYPE_UPLOAD } else { D3D12_HEAP_TYPE_DEFAULT }, 32 << 20);
        let mut still = Store::new(&gpu, D3D12_HEAP_TYPE_DEFAULT, 128 << 20);
        let blocks = blocks_of(SIDE);
        let triangles = 2 * SIDE * SIDE;
        let count = (SIDE + 1) * (SIDE + 1);
        let mut things = Vec::new();
        for _ in 0..MOVING {
            let mut of = [Vec::new(), Vec::new()];
            for _ in 0..PARTS {
                let s = part(&mut seed);
                let numbers = store.put(&packed(&blocks));
                for (pose, of) in of.iter_mut().enumerate() {
                    let corners: Vec<[f32; 3]> =
                        (0..count).map(|n| skin((n % (SIDE + 1)) as f32 / SIDE as f32, (n / (SIDE + 1)) as f32 / SIDE as f32, s, 0.2 + pose as f32 * 0.4)).collect();
                    let at = store.put(&small(&corners)) + SMALL_HEAD;
                    of.push(Geometry([1 << 32, 0, both(53, 16), both(3 * triangles, count), numbers, at, 8]));
                }
            }
            things.push((of, moving));
        }
        // What stands: boxes with much on them, of 100 to 5000 triangles.
        let mut others = Vec::new();
        for n in 0..STANDING {
            let mut of = Vec::new();
            for _ in 0..1 + n % 3 {
                let side = 5 + (chance(&mut seed) % 12) * (1 + chance(&mut seed) % 3);
                let s = part(&mut seed);
                let corners: Vec<u32> = (0..(side + 1) * (side + 1))
                    .flat_map(|n| skin((n % (side + 1)) as f32 / side as f32, (n / (side + 1)) as f32 / side as f32, s, 0.3).map(f32::to_bits))
                    .collect();
                let numbers: Vec<u16> = blocks_of(side).concat().iter().flatten().map(|&n| n as u16).collect();
                let words: Vec<u32> = numbers.chunks(2).map(|c| u32::from(c[0]) | u32::from(*c.get(1).unwrap_or(&0)) << 16).collect();
                let (numbers_at, corners_at) = (still.put(&words), still.put(&corners));
                // (Every fourth has holes a program looks at.)
                let opaque = u64::from(chance(&mut seed) % 4 != 0);
                of.push(Geometry([opaque << 32, 0, both(57, 6), both(6 * side * side, (side + 1) * (side + 1)), numbers_at, corners_at, 12]));
            }
            others.push(([of.clone(), of], standing));
        }
        let made = |(of, flags): ([Vec<Geometry>; 2], u32)| {
            let sizes = r.sizes(&Inputs::new(1, flags, of[0].len() as u32, of[0].as_ptr() as u64), &of[0]);
            Thing { of, flags, at: r.take(sizes[0]).expect("memory"), notes: [sizes[1], sizes[2]] }
        };
        let moving: Vec<Thing> = things.into_iter().map(&made).collect();
        let standing: Vec<Thing> = others.into_iter().map(&made).collect();
        let instances = TOPS
            .iter()
            .map(|&many| {
                let words: Vec<u32> = (0..many)
                    .flat_map(|n| {
                        // The first ones are who moves; the far list has large things over a wide place, the near one small ones on a street.
                        let near = many != TOPS[0];
                        let of = if near && (n as usize) < moving.len() { &moving[n as usize] } else { &standing[chance(&mut seed) as usize % STANDING] };
                        let (wide, tall) = if near { (120.0, 1.0 + part(&mut seed) * 2.0) } else { (1500.0, 4.0 + part(&mut seed) * 20.0) };
                        let (a, x, z) = (part(&mut seed) * 6.28, (part(&mut seed) - 0.5) * wide, (part(&mut seed) - 0.5) * wide);
                        let rows = [a.cos() * tall, 0.0, a.sin() * tall, x, 0.0, tall, 0.0, 0.0, -a.sin() * tall, 0.0, a.cos() * tall, z];
                        let mut words = rows.map(f32::to_bits).to_vec();
                        words.extend([n | 0xff << 24, 0, of.at as u32, (of.at >> 32) as u32]);
                        words
                    })
                    .collect();
                still.put(&words)
            })
            .collect();
        store.send(&gpu, processors);
        still.send(&gpu, false);
        let bench = rays::own_buffer(&gpu.device, 256 << 20).unwrap();
        let mut queries: Option<ID3D12QueryHeap> = None;
        // SAFETY: plain creations.
        unsafe { gpu.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: STAMPS, NodeMask: 0 }, &mut queries).unwrap() };
        let mut s = Street {
            lists: Vec::new(),
            times: committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(8 * STAMPS), D3D12_RESOURCE_FLAG_NONE),
            // SAFETY: a plain query.
            rate: unsafe { gpu.queue.GetTimestampFrequency() }.unwrap() as f64,
            queries: queries.unwrap(),
            r,
            gpu,
            moving,
            standing,
            instances,
            bench,
            _stores: vec![store, still],
        };
        s.lists = s.tops(FAST_TRACE);
        // Everything is there once.
        for half in [&s.moving, &s.standing] {
            for some in half.chunks(100) {
                s.gpu.run(|l| {
                    let (first, second, builds, _) = s.plan(some, 0, false, NOW);
                    s.programs(l);
                    s.dispatch(l, &first);
                    rays::barrier(l);
                    s.dispatch(l, &second);
                    s.build(l, &builds);
                    rays::barrier(l);
                });
            }
        }
        s
    }

    /// The structures of frame `n`, as the recorder does them.
    pub(super) fn frame(&self, l: &List, n: usize) {
        let (first, second, builds, _) = self.plan(&self.moving, n % 2, true, NOW);
        self.programs(l);
        self.dispatch(l, &first);
        rays::barrier(l);
        self.dispatch(l, &second);
        self.build(l, &builds);
        rays::barrier(l);
        self.build_tops(l, &self.lists, FAST_TRACE, &[0, 1, 2, 3, 4]);
        rays::barrier(l);
    }

    fn programs(&self, l: &List) {
        // SAFETY: a list of ours.
        unsafe { l.SetComputeRootSignature(&self.r.signature) };
    }

    fn dispatch(&self, l: &List, runs: &[Run]) {
        let mut last = None;
        for s in runs {
            // SAFETY: programs of ours with their parameters, as the recorder sets them.
            unsafe {
                if last != Some(s.step) {
                    last = Some(s.step);
                    l.SetPipelineState(self.r.program(s.step));
                }
                l.SetComputeRoot32BitConstants(0, s.words.len() as u32, s.words.as_ptr().cast(), 0);
                l.SetComputeRootShaderResourceView(1, s.from[0]);
                l.SetComputeRootShaderResourceView(2, s.from[1]);
                l.SetComputeRootUnorderedAccessView(3, s.to);
                l.SetComputeRootUnorderedAccessView(4, s.to);
                l.Dispatch(s.groups, 1, 1);
            }
        }
    }

    /// What the recorder makes of these: unpacking, what is kept beside, builds (where to, flags, geometries, notes), and how much of the bench is used.
    #[allow(clippy::type_complexity)]
    fn plan(&self, things: &[Thing], pose: usize, again: bool, way: Way) -> (Vec<Run>, Vec<Run>, Vec<(u64, u32, Vec<D3D12_RAYTRACING_GEOMETRY_DESC>, u64)>, u64) {
        // SAFETY: a plain query.
        let mut free = unsafe { self.bench.GetGPUVirtualAddress() };
        let begin = free;
        let mut room = |bytes: u64| {
            let at = free;
            free = (at + bytes).next_multiple_of(256);
            assert!(free - begin <= 256 << 20);
            at
        };
        let (mut first, mut second, mut builds) = (Vec::new(), Vec::new(), Vec::new());
        for t in things {
            let of = &t.of[pose];
            let all: u32 = of.iter().map(Geometry::triangles).sum();
            let place = if way.positions {
                let kept = 4 * (of.len() as u64 + 2) + 36 * u64::from(all);
                self.r.built(t.at, Built { flags: t.flags, sum: 1, small: false }, kept, false).0
            } else {
                NOWHERE
            };
            let mut geometries = Vec::new();
            let mut before = 0;
            for (i, g) in of.iter().enumerate() {
                let (mut numbers_at, mut corners_at) = (g.numbers_at(), g.corners_at());
                let [numbers, corners] = g.unpacked();
                if numbers != 0 {
                    let to = room(numbers);
                    let words = vec![g.triangles(), 0, 1 << 24, g.counts().1, 0];
                    if !way.numbers_kept || !again {
                        first.push(Run { step: Program::Triangles, words, from: [numbers_at; 2], to, groups: g.triangles().div_ceil(128) });
                    }
                    numbers_at = to;
                }
                if corners != 0 {
                    let to = room(corners);
                    let from = corners_at - SMALL_HEAD;
                    first.push(Run { step: Program::Corners, words: vec![g.counts().1, 0, 1 << 24, 8, 0], from: [from; 2], to, groups: g.counts().1.div_ceil(64) });
                    corners_at = to;
                }
                geometries.push(g.for_card([0, numbers_at, corners_at]));
                if place != NOWHERE {
                    let mut words: Vec<u32> = [1.0f32, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 1.0, 0.0].map(f32::to_bits).to_vec();
                    words.extend([g.triangles(), before, i as u32, of.len() as u32, g.corners_format(), 12, 0, g.counts().1, g.number_bytes(), 0, place, all]);
                    second.push(Run { step: Program::Positions, words, from: [corners_at, numbers_at], to: self.r.pool(), groups: g.triangles().div_ceil(64) });
                }
                before += g.triangles();
            }
            let flags = if again { self.r.again(t.flags) } else { t.flags };
            builds.push((t.at, flags, geometries, room(t.notes[usize::from(again)].max(256))));
        }
        (first, second, builds, free - begin)
    }

    #[allow(clippy::type_complexity)]
    fn build(&self, l: &List, builds: &[(u64, u32, Vec<D3D12_RAYTRACING_GEOMETRY_DESC>, u64)]) {
        for (to, flags, geometries, notes) in builds {
            let desc = D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_DESC {
                DestAccelerationStructureData: *to,
                Inputs: rays::inputs(1, *flags, geometries.len() as u32, 0, geometries),
                SourceAccelerationStructureData: if flags & AGAIN != 0 { *to } else { 0 },
                ScratchAccelerationStructureData: *notes,
            };
            // SAFETY: a list of ours; geometries that live for the call.
            unsafe { l.BuildRaytracingAccelerationStructure(&desc, None) };
        }
    }

    /// The bytes of what stands once it is made smaller.
    fn smaller(&self) -> u64 {
        let sizes = rays::own_buffer(&self.gpu.device, 8 * self.standing.len() as u64).unwrap();
        let places: Vec<u64> = self.standing.iter().map(|t| t.at).collect();
        self.gpu.run(|l| {
            // SAFETY: structures that are built, and a buffer with room for a size of each.
            unsafe {
                let desc = D3D12_RAYTRACING_ACCELERATION_STRUCTURE_POSTBUILD_INFO_DESC {
                    DestBuffer: sizes.GetGPUVirtualAddress(),
                    InfoType: D3D12_RAYTRACING_ACCELERATION_STRUCTURE_POSTBUILD_INFO_COMPACTED_SIZE,
                };
                l.EmitRaytracingAccelerationStructurePostbuildInfo(&desc, &places);
            }
            rays::barrier(l);
        });
        self.gpu.read_buffer(&sizes, 0, 8 * places.len() as u64).chunks(8).map(|b| u64::from_le_bytes(b.try_into().unwrap())).sum()
    }

    /// Memory for the structures of instances with these flags.
    fn tops(&self, flags: u32) -> Vec<(u64, u64, u64)> {
        TOPS.iter()
            .map(|&n| {
                let sizes = ask(&self.gpu.device, n, flags);
                (self.r.take(sizes[0]).expect("memory"), sizes[1], sizes[2])
            })
            .collect()
    }

    fn build_tops(&self, l: &List, tops: &[(u64, u64, u64)], flags: u32, which: &[usize]) {
        // SAFETY: a plain query.
        let mut notes = unsafe { self.bench.GetGPUVirtualAddress() } + (64 << 20);
        for &i in which {
            let (to, build, update) = tops[i];
            let desc = D3D12_BUILD_RAYTRACING_ACCELERATION_STRUCTURE_DESC {
                DestAccelerationStructureData: to,
                Inputs: rays::inputs(TOP, flags, TOPS[i], self.instances[i], &[]),
                SourceAccelerationStructureData: if flags & AGAIN != 0 { to } else { 0 },
                ScratchAccelerationStructureData: notes,
            };
            notes += (if flags & AGAIN != 0 { update } else { build }).max(256).next_multiple_of(65536);
            // SAFETY: as above.
            unsafe { l.BuildRaytracingAccelerationStructure(&desc, None) };
        }
    }

    /// Microseconds each piece took (its least, and the middle one) over some runs. `f` calls the stamp it is given behind each piece.
    fn pieces(&self, rounds: usize, f: impl Fn(&List, usize, &dyn Fn(&List))) -> Vec<[f64; 2]> {
        let mut all: Vec<Vec<f64>> = Vec::new();
        for round in 0..rounds {
            let n = std::cell::Cell::new(0u32);
            self.gpu.run(|l| {
                let stamp = |l: &List| {
                    wait(l);
                    // SAFETY: queries of ours.
                    unsafe { l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, n.get()) };
                    n.set(n.get() + 1);
                };
                self.programs(l);
                stamp(l);
                f(l, round, &stamp);
                // SAFETY: as above.
                unsafe { l.ResolveQueryData(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0, n.get(), &self.times, 0) };
            });
            let t: Vec<u64> = self.gpu.read_buffer(&self.times, 0, u64::from(8 * n.get())).chunks(8).map(|b| u64::from_le_bytes(b.try_into().unwrap())).collect();
            all.push(t.windows(2).map(|w| w[1].saturating_sub(w[0]) as f64 / self.rate * 1e6).collect());
        }
        (0..all[0].len())
            .map(|i| {
                let mut of: Vec<f64> = all.iter().map(|a| a[i]).collect();
                of.sort_by(f64::total_cmp);
                [of[0], of[of.len() / 2]]
            })
            .collect()
    }
}

fn ask(device: &ID3D12Device, instances: u32, flags: u32) -> [u64; 3] {
    use windows::core::Interface;
    let device: ID3D12Device5 = device.cast().unwrap();
    let mut info = D3D12_RAYTRACING_ACCELERATION_STRUCTURE_PREBUILD_INFO::default();
    // SAFETY: a plain question.
    unsafe { device.GetRaytracingAccelerationStructurePrebuildInfo(&rays::inputs(TOP, flags & !AGAIN, instances, 256, &[]), &mut info) };
    [info.ResultDataMaxSizeInBytes, info.ScratchDataSizeInBytes, info.UpdateScratchDataSizeInBytes]
}

fn show(what: &str, t: [f64; 2]) {
    println!("  {:8.1} {:8.1}  {what}", t[0], t[1]);
}

/// The frame's structures, piece by piece with a wait behind each, and all as the recorder does them.
#[test]
#[ignore = "a measurement"]
fn what_a_frames_structures_cost() {
    println!("microseconds (least, middle):");
    for (name, flags) in [("as asked: to be updated, made smaller, built fast", UPDATE | SMALLER | FAST_BUILD), ("to be updated, built fast", UPDATE | FAST_BUILD), ("to be updated, traced fast", UPDATE | FAST_TRACE)] {
        let Some(s) = Street::new(flags, SMALLER | FAST_BUILD, false) else { return };
        println!("what moves is built {name}:");
        let tops = s.tops(FAST_TRACE);
        let pieces = s.pieces(25, |l, round, stamp| {
            let (first, second, builds, _) = s.plan(&s.moving, round % 2, true, NOW);
            let (triangles, corners): (Vec<Run>, Vec<Run>) = first.into_iter().partition(|r| r.step == Program::Triangles);
            s.dispatch(l, &triangles);
            stamp(l);
            s.dispatch(l, &corners);
            stamp(l);
            s.dispatch(l, &second);
            stamp(l);
            s.build(l, &builds);
            stamp(l);
            for i in 0..TOPS.len() {
                s.build_tops(l, &tops, FAST_TRACE, &[i]);
                stamp(l);
            }
            s.build_tops(l, &tops, FAST_TRACE, &[0, 1, 2, 3, 4]);
            stamp(l);
            let (first, second, builds, _) = s.plan(&s.moving, 1 - round % 2, true, NOW);
            s.dispatch(l, &first);
            rays::barrier(l);
            s.dispatch(l, &second);
            s.build(l, &builds);
            rays::barrier(l);
            s.build_tops(l, &tops, FAST_TRACE, &[0, 1, 2, 3, 4]);
            stamp(l);
            let (first, _, builds, _) = s.plan(&s.moving, round % 2, true, Way { positions: false, ..NOW });
            s.dispatch(l, &first);
            rays::barrier(l);
            s.build(l, &builds);
            rays::barrier(l);
            s.build_tops(l, &tops, FAST_TRACE, &[0, 1, 2, 3, 4]);
            stamp(l);
            let (first, second, builds, _) = s.plan(&s.moving, 1 - round % 2, true, Way { numbers_kept: true, ..NOW });
            s.dispatch(l, &first);
            rays::barrier(l);
            s.dispatch(l, &second);
            s.build(l, &builds);
            rays::barrier(l);
            s.build_tops(l, &tops, FAST_TRACE, &[0, 1, 2, 3, 4]);
            stamp(l);
            let (first, second, builds, _) = s.plan(&s.moving, 1 - round % 2, false, NOW);
            s.dispatch(l, &first);
            s.dispatch(l, &second);
            stamp(l);
            s.build(l, &builds);
            stamp(l);
        });
        let names = ["triangles unpacked", "corners unpacked", "triangles kept beside", "brought up to date", "4150 instances", "2077", "1", "64", "13", "all five at once", "the whole as it is now", "the whole without what is kept beside", "the whole with triangles unpacked once", "(unpacking)", "all of them built anew"];
        pieces.iter().zip(names).for_each(|(t, name)| show(name, *t));
        let said = s.gpu.complaints();
        assert!(said.is_empty(), "{}", said.join(" | "));
    }
}

/// Rays over a picture of 2560x1440: from the eye into the near list and, where that has nothing, the far one; then one from each hit in any direction. What
/// was hit goes into a sum, so that two ways of building can be compared.
const TRACES: &str = "
RaytracingAccelerationStructure near_list : register(t0);
RaytracingAccelerationStructure far_list : register(t1);
RWByteAddressBuffer o : register(u0);
cbuffer W : register(b0) { uint kind; };
uint next(inout uint s) { s = s * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28) + 4)) ^ s) * 277803737u; return (w >> 22) ^ w; }
float4 trace(float3 from, float3 to, bool looks) {
    RayQuery<RAY_FLAG_CULL_BACK_FACING_TRIANGLES> q;
    RayDesc r; r.Origin = from; r.Direction = to; r.TMin = 0.001; r.TMax = 10000;
    for (uint part = 0; part < 2; ++part) {
        if (part == 0) q.TraceRayInline(near_list, 0, 0xff, r); else q.TraceRayInline(far_list, 0, 0xff, r);
        uint n = 0;
        [loop] while (q.Proceed()) { if (++n > 64) { q.Abort(); break; } float2 b = q.CandidateTriangleBarycentrics(); if (frac(b.x * 7) > 0.4) q.CommitNonOpaqueTriangleHit(); }
        if (q.CommittedStatus() == COMMITTED_TRIANGLE_HIT) return float4(from + to * q.CommittedRayT(), q.CommittedRayT());
    }
    return float4(0, 0, 0, -1);
}
[numthreads(8, 4, 1)] void main(uint2 id : SV_DispatchThreadID) {
    float2 at = (id + 0.5) / float2(2560, 1440) * 2 - 1;
    float3 eye = float3(0, 1.7, 0), to = normalize(float3(at.x * 1.3, -at.y * 0.73, 1));
    float4 hit = trace(eye, to, false);
    uint2 sum = uint2(hit.w > 0 ? 1 : 0, hit.w > 0 ? uint(hit.w * 16) : 0);
    if (kind == 1 && hit.w > 0) {
        uint s = id.x * 1973 + id.y * 9277 + 1;
        float z = next(s) / 4294967296.0 * 2 - 1, a = next(s) / 4294967296.0 * 6.2831853, r = sqrt(max(0, 1 - z * z));
        float4 second = trace(hit.xyz - to * 0.01, float3(r * cos(a), abs(z), r * sin(a)), false);
        sum = uint2(second.w > 0 ? 1 : 0, second.w > 0 ? uint(second.w * 16) : 0);
    }
    uint old; o.InterlockedAdd(0, sum.x, old); o.InterlockedAdd(4, sum.y, old);
}";

/// What rays cost by the flags the structures were built with, and after how many updates.
#[test]
#[ignore = "a measurement"]
fn what_rays_cost_by_how_the_structures_were_built() {
    println!("microseconds (least, middle) for 3.7 million rays from the eye, and for those with one more from each hit:");
    let ways = [
        ("as asked but for the lists", UPDATE | SMALLER | FAST_BUILD, SMALLER | FAST_BUILD, FAST_TRACE),
        ("lists built fast too", UPDATE | SMALLER | FAST_BUILD, SMALLER | FAST_BUILD, FAST_BUILD),
        ("what stands is traced fast", UPDATE | SMALLER | FAST_BUILD, SMALLER | FAST_TRACE, FAST_TRACE),
        ("what stands is traced fast, lists built fast", UPDATE | SMALLER | FAST_BUILD, SMALLER | FAST_TRACE, FAST_BUILD),
        ("everything is traced fast", UPDATE | SMALLER | FAST_TRACE, SMALLER | FAST_TRACE, FAST_TRACE),
    ];
    for (seed, (name, moving, standing, top)) in [5u64, 77, 1234].into_iter().flat_map(|seed| ways.map(|w| (seed, w))) {
        let Some(gpu) = Gpu::get() else { return };
        let s = Street::with(gpu, moving, standing, false, seed);
        let Some(code) = compiled("cs_6_6", TRACES) else { return };
        let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
            pRootSignature: std::mem::ManuallyDrop::new(Some(s.r.signature.clone())),
            CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
            ..Default::default()
        };
        // SAFETY: a plain creation.
        let program: ID3D12PipelineState = unsafe { s.gpu.device.CreateComputePipelineState(&desc) }.expect("the program");
        // SAFETY: ours, once.
        unsafe { std::mem::ManuallyDrop::drop(&mut desc.pRootSignature) };
        let tops = s.tops(top);
        let sums = rays::own_buffer(&s.gpu.device, 256).unwrap();
        let bytes: u64 = s.standing.iter().map(|t| s.r.at(t.at).map_or(0, |(n, _)| n)).sum();
        println!("street {seed}, {name}: {} MiB of what stands, {} KiB when it was made smaller", bytes >> 20, s.smaller() >> 10);
        for updates in [0usize, 60] {
            // It is built in one pose and brought up to date from there on.
            s.gpu.run(|l| {
                let (first, _, builds, _) = s.plan(&s.moving, 0, false, NOW);
                s.programs(l);
                s.dispatch(l, &first);
                rays::barrier(l);
                s.build(l, &builds);
                rays::barrier(l);
            });
            for n in 0..updates {
                s.gpu.run(|l| {
                    let (first, _, builds, _) = s.plan(&s.moving, 1 - n % 2, true, NOW);
                    s.programs(l);
                    s.dispatch(l, &first);
                    rays::barrier(l);
                    s.build(l, &builds);
                    rays::barrier(l);
                });
            }
            s.gpu.write_buffer(&sums, 0, &[0; 32]);
            let t = s.pieces(15, |l, _, stamp| {
                s.build_tops(l, &tops, top, &[0, 1]);
                stamp(l);
                for kind in 0..2u32 {
                    // SAFETY: the program's parameters.
                    unsafe {
                        l.SetComputeRootSignature(&s.r.signature);
                        l.SetPipelineState(&program);
                        l.SetComputeRoot32BitConstants(0, 1, (&raw const kind).cast(), 0);
                        l.SetComputeRootShaderResourceView(1, tops[1].0);
                        l.SetComputeRootShaderResourceView(2, tops[0].0);
                        l.SetComputeRootUnorderedAccessView(3, sums.GetGPUVirtualAddress() + u64::from(16 * kind));
                        l.SetComputeRootUnorderedAccessView(4, sums.GetGPUVirtualAddress());
                        l.Dispatch(320, 360, 1);
                    }
                    stamp(l);
                }
            });
            println!(" after {updates} updates:");
            t.iter().zip(["the two large lists built", "rays from the eye", "with one more from each hit"]).for_each(|(t, name)| show(name, *t));
            let said: Vec<u32> = s.gpu.read_buffer(&sums, 0, 32).chunks(4).map(|b| u32::from_le_bytes(b.try_into().unwrap())).collect();
            println!("           hits {} and {}, far away in all {:#x} and {:#x}", said[0] / 15, said[4] / 15, said[1], said[5]);
        }
        let said = s.gpu.complaints();
        assert!(said.is_empty(), "{}", said.join(" | "));
    }
}

/// What the card, its driver and the runtime say they have for rays.
#[test]
#[ignore = "a question"]
fn what_the_card_has_for_rays() {
    let Some(gpu) = Gpu::get() else { return };
    let models: Vec<String> = [0x67, 0x68, 0x69, 0x6a]
        .into_iter()
        .map(|asked| {
            let mut model = D3D12_FEATURE_DATA_SHADER_MODEL { HighestShaderModel: D3D_SHADER_MODEL(asked) };
            // SAFETY: a plain question.
            let said = unsafe { gpu.device.CheckFeatureSupport(D3D12_FEATURE_SHADER_MODEL, (&raw mut model).cast(), size_of_val(&model) as u32) };
            said.map_or_else(|e| format!("{asked:#x}: {}", e.message()), |()| format!("{asked:#x}: {:#x}", model.HighestShaderModel.0))
        })
        .collect();
    let mut options = D3D12_FEATURE_DATA_D3D12_OPTIONS5::default();
    // SAFETY: as above.
    unsafe { gpu.device.CheckFeatureSupport(D3D12_FEATURE_D3D12_OPTIONS5, (&raw mut options).cast(), size_of_val(&options) as u32) }.expect("options 5");
    println!("ray tracing tier {}; shader models {models:?}", options.RaytracingTier.0);
}
