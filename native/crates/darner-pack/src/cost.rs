//! Times for people: what a compute program costs on this card in two forms, and whether both write the same (a measurement, not a test of
//! anything). It binds a program by its own binding data, as the renderer does, to made-up inputs a folder describes.
//!
//! `COST_CONTAINERS=<file of containers> COST_HASHES=<hash,hash> COST_OUT=<folder>` with the test `what_is_made_now` writes the programs this tree
//! makes: `<hash>.dxil` and `<hash>.bind`; with `COST_CHECK=<a dxil.dll>` it says what the validator thinks of each.
//!
//! `COST_SCENE=<folder> COST_SIDES=<name=folder/hash;name=folder/hash> [COST_RUNS=n] [COST_DUMP=<folder>]` with the test
//! `what_a_program_costs` runs them one after the other, many times over, and compares what they write with what the first wrote.
//! The folder's `scene.txt`, a line each:
//!
//! ```text
//! groups 320 180 1
//! constant <root parameter> <dword> <hex>
//! buffer <name> <bytes> <file or ->
//! texture <name> <1|2|3> <width> <height> <depth or layers> <mips> <DXGI format> <bytes of a pixel> <file or ->
//! entry <root parameter> <entry of its table> <name> <shape as in the binding data> <DXGI format> [uav]
//! sampler <number in the heap> <D3D12 filter> <address mode>
//! compare <name>                 (written by the program: put back before each run, and compared)
//! ```
use std::collections::BTreeMap;
use std::mem::ManuallyDrop;
use std::path::{Path, PathBuf};

use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::*;

const HEAP: u32 = 1_000_000;
const SAMPLERS: u32 = 2048;

fn var(name: &str) -> String {
    std::env::var(name).unwrap_or_else(|_| panic!("say {name}"))
}

/// The containers of a file as Darner collects them: a tag of eight bytes, then each behind its length.
fn containers(path: &str) -> Vec<Vec<u8>> {
    let data = std::fs::read(path).unwrap();
    let (mut rest, mut out) = (&data[8..], Vec::new());
    while rest.len() > 4 {
        let n = u32::from_le_bytes(*rest.first_chunk().unwrap()) as usize;
        out.push(rest[4..4 + n].to_vec());
        rest = &rest[4 + n..];
    }
    out
}

#[test]
#[ignore = "writes programs for a measurement: see the head of this file"]
fn what_is_made_now() {
    let (out, wanted) = (PathBuf::from(var("COST_OUT")), var("COST_HASHES"));
    let wanted: Vec<u64> = wanted.split(',').map(|h| u64::from_str_radix(h.trim(), 16).unwrap()).collect();
    std::fs::create_dir_all(&out).unwrap();
    set_card(Card { nvidia: true, amd: false, lanes: 32 });
    let run = move || {
        let mut checks = std::env::var("COST_CHECK").ok().map(|dll| darner_shader::emit::validator::Validator::load(Some(Path::new(&dll))).unwrap());
        for c in containers(&var("COST_CONTAINERS")) {
            let hash = hash(&c);
            if !wanted.contains(&hash) {
                continue;
            }
            for made in program(hash, &c) {
                match made {
                    Ok(m) => {
                        std::fs::write(out.join(format!("{hash:016x}.dxil")), &m.code).unwrap();
                        std::fs::write(out.join(format!("{hash:016x}.bind")), &m.bindings).unwrap();
                        let said = checks.as_mut().map(|v| v.validate(&mut m.code.clone()).err().unwrap_or_else(|| "good".into()));
                        println!("{hash:016x}: {} bytes, ours: {} {}", m.code.len(), m.ours, said.unwrap_or_default().lines().next().unwrap_or_default());
                    }
                    Err(m) => println!("{hash:016x}: {}", m.why),
                }
            }
        }
    };
    std::thread::Builder::new().stack_size(STACK).spawn(run).unwrap().join().unwrap();
}

/// The binding data, as far as a compute program needs it (`bindings.rs`).
#[derive(Debug, Default)]
struct Bound {
    user: Vec<[u32; 4]>,
    fixed: Vec<[u32; 10]>,
    roots: [Vec<u8>; 3],
    rooted: Vec<[u32; 3]>,
    raw: Vec<[u32; 4]>,
    views: Vec<[u32; 4]>,
    samplers: Vec<[u32; 4]>,
    unordered: Vec<[u32; 4]>,
}

fn bound(data: &[u8]) -> Bound {
    let mut at = 8;
    let mut word = || {
        at += 4;
        u32::from_le_bytes(*data[at - 4..].first_chunk().unwrap())
    };
    macro_rules! rows {
        () => {{ let n = word(); (0..n).map(|_| std::array::from_fn(|_| word())).collect() }};
    }
    assert_eq!(word(), 0, "code inside the binding data");
    let user = rows!();
    let _: Vec<[u32; 4]> = rows!();
    let fixed = rows!();
    let mut bytes = |at: &mut usize| {
        let n = u32::from_le_bytes(*data[*at..].first_chunk().unwrap()) as usize;
        *at += 4 + n;
        data[*at - n..*at].to_vec()
    };
    let roots = [bytes(&mut at), bytes(&mut at), bytes(&mut at)];
    let mut word = || {
        at += 4;
        u32::from_le_bytes(*data[at - 4..].first_chunk().unwrap())
    };
    macro_rules! rows {
        () => {{ let n = word(); (0..n).map(|_| std::array::from_fn(|_| word())).collect() }};
    }
    let _: Vec<[u32; 5]> = rows!();
    let _: Vec<[u32; 2]> = rows!();
    let _ = [word(), word(), word()];
    let _: Vec<[u32; 4]> = rows!();
    let _: Vec<[u32; 2]> = rows!();
    let (rooted, raw, views) = (rows!(), rows!(), rows!());
    let _shared = word();
    let (samplers, unordered) = (rows!(), rows!());
    Bound { user, fixed, roots, rooted, raw, views, samplers, unordered }
}

struct Thing {
    /// Where it lies while it is used, and what it begins as.
    r: ID3D12Resource,
    first: ID3D12Resource,
    desc: D3D12_RESOURCE_DESC,
    pixel: u32,
    written: bool,
}

struct Entry_ {
    name: String,
    shape: u32,
    format: DXGI_FORMAT,
    uav: bool,
    slot: u32,
}

struct Bench {
    device: ID3D12Device,
    queue: ID3D12CommandQueue,
    fence: ID3D12Fence,
    at: std::cell::Cell<u64>,
    heap: ID3D12DescriptorHeap,
    samplers: ID3D12DescriptorHeap,
    step: [u32; 2],
}

fn transition(r: &ID3D12Resource, from: D3D12_RESOURCE_STATES, to: D3D12_RESOURCE_STATES) -> D3D12_RESOURCE_BARRIER {
    D3D12_RESOURCE_BARRIER {
        Type: D3D12_RESOURCE_BARRIER_TYPE_TRANSITION,
        Anonymous: D3D12_RESOURCE_BARRIER_0 {
            Transition: ManuallyDrop::new(D3D12_RESOURCE_TRANSITION_BARRIER {
                // SAFETY: a borrowed pointer nobody releases.
                pResource: unsafe { std::mem::transmute_copy(r) },
                Subresource: D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES,
                StateBefore: from,
                StateAfter: to,
            }),
        },
        ..Default::default()
    }
}

fn unordered_barrier() -> D3D12_RESOURCE_BARRIER {
    D3D12_RESOURCE_BARRIER { Type: D3D12_RESOURCE_BARRIER_TYPE_UAV, ..Default::default() }
}

fn location(r: &ID3D12Resource, sub: Option<D3D12_PLACED_SUBRESOURCE_FOOTPRINT>, index: u32) -> D3D12_TEXTURE_COPY_LOCATION {
    // SAFETY: a borrowed pointer nobody releases.
    let r = unsafe { std::mem::transmute_copy(r) };
    match sub {
        Some(foot) => D3D12_TEXTURE_COPY_LOCATION { pResource: r, Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: foot } },
        None => D3D12_TEXTURE_COPY_LOCATION { pResource: r, Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: index } },
    }
}

impl Bench {
    // SAFETY (all of it): plain D3D12 calls on live objects with valid descriptions; everything a list names lives until the queue is through.
    unsafe fn new() -> Self {
        unsafe {
            if std::env::var("COST_DEBUG").is_ok() {
                let mut debug: Option<ID3D12Debug> = None;
                D3D12GetDebugInterface(&mut debug).unwrap();
                debug.unwrap().EnableDebugLayer();
            }
            let mut device: Option<ID3D12Device> = None;
            D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_1, &mut device).unwrap();
            let device = device.unwrap();
            let queue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_DIRECT, ..Default::default() }).unwrap();
            let fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
            let heap = |kind, n| {
                let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: n, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, NodeMask: 0 };
                device.CreateDescriptorHeap::<ID3D12DescriptorHeap>(&desc).unwrap()
            };
            let (views, samplers) = (heap(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, HEAP), heap(D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER, SAMPLERS));
            let step = [D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, D3D12_DESCRIPTOR_HEAP_TYPE_SAMPLER].map(|k| device.GetDescriptorHandleIncrementSize(k));
            Self { device, queue, fence, at: 0.into(), heap: views, samplers, step }
        }
    }

    unsafe fn resource(&self, desc: &D3D12_RESOURCE_DESC, heap: D3D12_HEAP_TYPE, state: D3D12_RESOURCE_STATES) -> ID3D12Resource {
        let mut r = None;
        unsafe { self.device.CreateCommittedResource(&D3D12_HEAP_PROPERTIES { Type: heap, ..Default::default() }, D3D12_HEAP_FLAG_NONE, desc, state, None, &mut r) }.unwrap_or_else(|e| panic!("{e}: {desc:?}"));
        r.unwrap()
    }

    fn buffer_desc(bytes: u64, unordered: bool) -> D3D12_RESOURCE_DESC {
        D3D12_RESOURCE_DESC {
            Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
            Width: bytes,
            Height: 1,
            DepthOrArraySize: 1,
            MipLevels: 1,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
            Flags: if unordered { D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS } else { D3D12_RESOURCE_FLAG_NONE },
            ..Default::default()
        }
    }

    unsafe fn upload(&self, bytes: &[u8]) -> ID3D12Resource {
        unsafe {
            let r = self.resource(&Self::buffer_desc(bytes.len().max(16) as u64, false), D3D12_HEAP_TYPE_UPLOAD, D3D12_RESOURCE_STATE_GENERIC_READ);
            let mut p = std::ptr::null_mut();
            r.Map(0, None, Some(&mut p)).unwrap();
            std::ptr::copy_nonoverlapping(bytes.as_ptr(), p.cast(), bytes.len());
            r.Unmap(0, None);
            r
        }
    }

    /// Runs what `f` records and waits for it.
    unsafe fn run(&self, f: impl FnOnce(&ID3D12GraphicsCommandList)) {
        unsafe {
            let alloc: ID3D12CommandAllocator = self.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
            let list: ID3D12GraphicsCommandList = self.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &alloc, None).unwrap();
            f(&list);
            list.Close().unwrap();
            self.queue.ExecuteCommandLists(&[Some(list.cast().unwrap())]);
            let n = self.at.get() + 1;
            self.at.set(n);
            self.queue.Signal(&self.fence, n).unwrap();
            while self.fence.GetCompletedValue() < n {
                std::thread::yield_now();
            }
            self.device.GetDeviceRemovedReason().expect("the card stopped");
        }
    }

    /// Where the parts of a picture lie in a buffer, and its bytes.
    unsafe fn feet(&self, desc: &D3D12_RESOURCE_DESC) -> (Vec<D3D12_PLACED_SUBRESOURCE_FOOTPRINT>, u64) {
        let layers = if desc.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE3D { 1 } else { u32::from(desc.DepthOrArraySize) };
        let n = u32::from(desc.MipLevels) * layers;
        let (mut feet, mut all) = (vec![D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default(); n as usize], 0);
        unsafe { self.device.GetCopyableFootprints(desc, 0, n, 0, Some(feet.as_mut_ptr()), None, None, Some(&mut all)) };
        (feet, all)
    }

    /// `first` filled with `bytes` (rows without gaps; the parts of a picture that are not given stay nought), and `r` as it.
    unsafe fn thing(&self, desc: D3D12_RESOURCE_DESC, pixel: u32, bytes: &[u8], name: &str) -> Thing {
        unsafe {
            let state = D3D12_RESOURCE_STATE_COPY_DEST;
            let (r, first) = (self.resource(&desc, D3D12_HEAP_TYPE_DEFAULT, state), self.resource(&desc, D3D12_HEAP_TYPE_DEFAULT, state));
            if desc.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER {
                let mut all = bytes.to_vec();
                all.resize(desc.Width as usize, 0);
                let up = self.upload(&all);
                self.run(|l| l.CopyResource(&first, &up));
            } else {
                let (feet, all) = self.feet(&desc);
                let mut out = vec![0u8; all as usize];
                let mut from = bytes;
                for f in &feet {
                    let foot = f.Footprint;
                    // (A block of a compressed format has the size `pixel` too.)
                    let block = if (70..=84).contains(&desc.Format.0) || (94..=99).contains(&desc.Format.0) { 4 } else { 1 };
                    let row = (foot.Width.div_ceil(block) * pixel) as usize;
                    for n in 0..foot.Height.div_ceil(block) * foot.Depth {
                        if from.len() < row {
                            break;
                        }
                        let at = f.Offset as usize + (n * foot.RowPitch) as usize;
                        out[at..at + row].copy_from_slice(&from[..row]);
                        from = &from[row..];
                    }
                }
                assert!(from.is_empty(), "{name}: {} bytes too many", from.len());
                let up = self.upload(&out);
                self.run(|l| feet.iter().zip(0..).for_each(|(f, i)| l.CopyTextureRegion(&location(&first, None, i), 0, 0, 0, &location(&up, Some(*f), 0), None)));
            }
            self.run(|l| {
                l.ResourceBarrier(&[transition(&first, state, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
                l.CopyResource(&r, &first);
                l.ResourceBarrier(&[transition(&r, state, D3D12_RESOURCE_STATE_ALL_SHADER_RESOURCE)]);
            });
            Thing { r, first, desc, pixel, written: false }
        }
    }

    unsafe fn place(&self, slot: u32) -> (D3D12_CPU_DESCRIPTOR_HANDLE, D3D12_GPU_DESCRIPTOR_HANDLE) {
        let at = u64::from(slot) * u64::from(self.step[0]);
        unsafe {
            let (c, g) = (self.heap.GetCPUDescriptorHandleForHeapStart(), self.heap.GetGPUDescriptorHandleForHeapStart());
            (D3D12_CPU_DESCRIPTOR_HANDLE { ptr: c.ptr + at as usize }, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: g.ptr + at })
        }
    }

    /// A view of `t` in slot `slot`, by its shape in the binding data's numbers.
    unsafe fn view(&self, slot: u32, t: Option<&Thing>, shape: u32, format: DXGI_FORMAT, pixel: u32, uav: bool) {
        let at = unsafe { self.place(slot) }.0;
        let r = t.map(|t| &t.r);
        let (width, layers) = t.map_or((16, 1), |t| (t.desc.Width as u32, u32::from(t.desc.DepthOrArraySize)));
        let (raw, elements) = (shape == 11, if shape == 11 { width / 4 } else { width / pixel.max(1) });
        let format = if raw { DXGI_FORMAT_R32_TYPELESS } else { format };
        unsafe {
            if uav {
                let (dim, view) = match shape {
                    10 | 11 => (D3D12_UAV_DIMENSION_BUFFER, D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Buffer: D3D12_BUFFER_UAV { NumElements: elements, Flags: if raw { D3D12_BUFFER_UAV_FLAG_RAW } else { D3D12_BUFFER_UAV_FLAG_NONE }, ..Default::default() } }),
                    2 => (D3D12_UAV_DIMENSION_TEXTURE2D, D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_UAV::default() }),
                    4 => (D3D12_UAV_DIMENSION_TEXTURE3D, D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture3D: D3D12_TEX3D_UAV { WSize: u32::MAX, ..Default::default() } }),
                    7 => (D3D12_UAV_DIMENSION_TEXTURE2DARRAY, D3D12_UNORDERED_ACCESS_VIEW_DESC_0 { Texture2DArray: D3D12_TEX2D_ARRAY_UAV { ArraySize: layers, ..Default::default() } }),
                    other => panic!("an unordered view of shape {other}"),
                };
                let desc = D3D12_UNORDERED_ACCESS_VIEW_DESC { Format: format, ViewDimension: dim, Anonymous: view };
                return self.device.CreateUnorderedAccessView(r, None, Some(&desc), at);
            }
            let mips = u32::MAX;
            let (dim, view) = match shape {
                1 => (D3D12_SRV_DIMENSION_TEXTURE1D, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture1D: D3D12_TEX1D_SRV { MipLevels: mips, ..Default::default() } }),
                2 => (D3D12_SRV_DIMENSION_TEXTURE2D, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: mips, ..Default::default() } }),
                4 => (D3D12_SRV_DIMENSION_TEXTURE3D, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture3D: D3D12_TEX3D_SRV { MipLevels: mips, ..Default::default() } }),
                5 => (D3D12_SRV_DIMENSION_TEXTURECUBE, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { TextureCube: D3D12_TEXCUBE_SRV { MipLevels: mips, ..Default::default() } }),
                7 => (D3D12_SRV_DIMENSION_TEXTURE2DARRAY, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2DArray: D3D12_TEX2D_ARRAY_SRV { MipLevels: mips, ArraySize: layers, ..Default::default() } }),
                10 | 11 => (D3D12_SRV_DIMENSION_BUFFER, D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Buffer: D3D12_BUFFER_SRV { NumElements: elements, Flags: if raw { D3D12_BUFFER_SRV_FLAG_RAW } else { D3D12_BUFFER_SRV_FLAG_NONE }, ..Default::default() } }),
                other => panic!("a view of shape {other}"),
            };
            let desc = D3D12_SHADER_RESOURCE_VIEW_DESC { Format: format, ViewDimension: dim, Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING, Anonymous: view };
            self.device.CreateShaderResourceView(r, Some(&desc), at);
        }
    }

    /// The bytes of `t`, rows without gaps.
    unsafe fn read(&self, t: &Thing) -> Vec<u8> {
        unsafe {
            let buffer = t.desc.Dimension == D3D12_RESOURCE_DIMENSION_BUFFER;
            let (feet, all) = if buffer { (Vec::new(), t.desc.Width) } else { self.feet(&t.desc) };
            let back = self.resource(&Self::buffer_desc(all, false), D3D12_HEAP_TYPE_READBACK, D3D12_RESOURCE_STATE_COPY_DEST);
            self.run(|l| {
                l.ResourceBarrier(&[transition(&t.r, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_SOURCE)]);
                if buffer {
                    l.CopyResource(&back, &t.r);
                }
                feet.iter().zip(0..).for_each(|(f, i)| l.CopyTextureRegion(&location(&back, Some(*f), 0), 0, 0, 0, &location(&t.r, None, i), None));
                l.ResourceBarrier(&[transition(&t.r, D3D12_RESOURCE_STATE_COPY_SOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
            });
            let mut p = std::ptr::null_mut();
            back.Map(0, None, Some(&mut p)).unwrap();
            let bytes = std::slice::from_raw_parts(p.cast::<u8>(), all as usize);
            if buffer {
                return bytes.to_vec();
            }
            let mut out = Vec::new();
            for f in &feet {
                let foot = f.Footprint;
                for n in 0..foot.Height * foot.Depth {
                    let at = f.Offset as usize + (n * foot.RowPitch) as usize;
                    out.extend(&bytes[at..at + (foot.Width * t.pixel) as usize]);
                }
            }
            out
        }
    }
}

/// One program, ready to run.
struct Side {
    name: String,
    root: ID3D12RootSignature,
    state: ID3D12PipelineState,
    set: Vec<Set>,
}

enum Set {
    Words(Vec<u32>),
    View(D3D12_ROOT_PARAMETER_TYPE, u64),
    Table(D3D12_GPU_DESCRIPTOR_HANDLE),
}

struct Scene {
    groups: [u32; 3],
    constants: BTreeMap<(u32, u32), u32>,
    things: BTreeMap<String, Thing>,
    entries: BTreeMap<(u32, u32), Entry_>,
    /// Where the words of each table begin, in dwords.
    tables: BTreeMap<u32, u32>,
    /// Slots of the four views all programs share.
    shared: u32,
    /// The first slot nobody has.
    free: u32,
    _kept: Vec<ID3D12Resource>,
}

fn number(w: &str) -> u32 {
    w.parse().unwrap_or_else(|_| panic!("{w} is no number"))
}

unsafe fn scene(b: &Bench, folder: &Path) -> Scene {
    let text = std::fs::read_to_string(folder.join("scene.txt")).unwrap();
    let mut s = Scene { groups: [1; 3], constants: BTreeMap::new(), things: BTreeMap::new(), entries: BTreeMap::new(), tables: BTreeMap::new(), shared: 0, free: 16, _kept: Vec::new() };
    let file = |name: &str| if name == "-" { Vec::new() } else { std::fs::read(folder.join(name)).unwrap_or_else(|e| panic!("{name}: {e}")) };
    let mut strides = vec![0u32; HEAP as usize];
    unsafe {
        for line in text.lines() {
            let w: Vec<&str> = line.split('#').next().unwrap().split_whitespace().collect();
            match &w[..] {
                [] => {}
                ["groups", x, y, z] => s.groups = [x, y, z].map(|w| number(w)),
                ["constant", slot, dword, v] => drop(s.constants.insert((number(slot), number(dword)), u32::from_str_radix(v, 16).unwrap())),
                ["buffer", name, bytes, from] => {
                    let desc = Bench::buffer_desc(u64::from(number(bytes)).next_multiple_of(256), true);
                    drop(s.things.insert(name.to_string(), b.thing(desc, 1, &file(from), name)));
                }
                ["texture", name, dim, width, height, depth, mips, format, pixel, from] => {
                    let block = matches!(number(format), 70..=84 | 94..=99);
                    let desc = D3D12_RESOURCE_DESC {
                        Dimension: D3D12_RESOURCE_DIMENSION(1 + number(dim) as i32),
                        Width: u64::from(number(width)),
                        Height: number(height),
                        DepthOrArraySize: number(depth) as u16,
                        MipLevels: number(mips) as u16,
                        Format: DXGI_FORMAT(number(format) as i32),
                        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                        Flags: if block { D3D12_RESOURCE_FLAG_NONE } else { D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS },
                        ..Default::default()
                    };
                    drop(s.things.insert(name.to_string(), b.thing(desc, number(pixel), &file(from), name)));
                }
                ["entry", slot, entry, name, shape, format, more @ ..] => {
                    let e = Entry_ { name: name.to_string(), shape: number(shape) & 0x7f, format: DXGI_FORMAT(number(format) as i32), uav: more.first() == Some(&"uav"), slot: s.free };
                    let t = s.things.get(*name);
                    assert!(t.is_some() || *name == "-", "{line}: no such thing");
                    let bytes = more.iter().find_map(|m| m.strip_prefix("stride=")).map_or(4, number);
                    strides[s.free as usize] = bytes;
                    b.view(s.free, t, e.shape, e.format, bytes, e.uav);
                    s.free += 1;
                    s.entries.insert((number(slot), number(entry)), e);
                }
                ["view", slot, name, shape, format, more @ ..] => {
                    let bytes = more.iter().find_map(|m| m.strip_prefix("stride=")).map_or(4, number);
                    strides[number(slot) as usize] = bytes;
                    b.view(number(slot), s.things.get(*name), number(shape) & 0x7f, DXGI_FORMAT(number(format) as i32), bytes, more.first() == Some(&"uav"));
                    s.free = s.free.max(number(slot) + 1);
                }
                ["sampler", n, filter, address] => {
                    let mode = D3D12_TEXTURE_ADDRESS_MODE(number(address) as i32);
                    let desc = D3D12_SAMPLER_DESC { Filter: D3D12_FILTER(number(filter) as i32), AddressU: mode, AddressV: mode, AddressW: mode, MaxAnisotropy: 1, ComparisonFunc: D3D12_COMPARISON_FUNC_LESS_EQUAL, MaxLOD: 16.0, ..Default::default() };
                    let at = b.samplers.GetCPUDescriptorHandleForHeapStart();
                    b.device.CreateSampler(&desc, D3D12_CPU_DESCRIPTOR_HANDLE { ptr: at.ptr + (number(n) * b.step[1]) as usize });
                }
                ["compare", name] => {
                    let t = s.things.get_mut(*name).unwrap_or_else(|| panic!("{line}: no such thing"));
                    t.written = true;
                    b.run(|l| l.ResourceBarrier(&[transition(&t.r, D3D12_RESOURCE_STATE_ALL_SHADER_RESOURCE, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]));
                }
                other => panic!("a scene's line: {other:?}"),
            }
        }
        // The null view, and the four all programs share: the tables' words, the shifts (none begins early), the arena (nothing), the strides.
        b.view(NULL_VIEW, None, 11, DXGI_FORMAT_UNKNOWN, 4, false);
        let mut words = vec![NULL_VIEW; 1 << 16];
        for (&(slot, entry), e) in &s.entries {
            let next = s.tables.len() as u32 * 2048 + 64;
            words[(*s.tables.entry(slot).or_insert(next) + entry) as usize] = e.slot;
        }
        let bytes = |w: &[u32]| w.iter().flat_map(|w| w.to_le_bytes()).collect::<Vec<u8>>();
        for (name, data) in [(" words", bytes(&words)), (" shifts", vec![0; 4 * HEAP as usize]), (" arena", vec![0; 4096]), (" strides", bytes(&strides))] {
            let t = b.thing(Bench::buffer_desc(data.len() as u64, true), 1, &data, name);
            b.view(s.free, Some(&t), 11, DXGI_FORMAT_UNKNOWN, 4, false);
            s.free += 1;
            s.things.insert(name.to_owned(), t);
        }
        s.shared = s.free - 4;
    }
    s
}

unsafe fn side(b: &Bench, s: &mut Scene, name: &str, path: &str) -> Side {
    let code = std::fs::read(format!("{path}.dxil")).unwrap();
    // (A variant tried by hand binds what the program it comes from binds.)
    let (path_, _) = path.split_once('@').unwrap_or((path, ""));
    let binds = [format!("{path}.bind"), format!("{path_}.bind")].iter().find_map(|p| std::fs::read(p).ok()).expect("its binding data");
    let binds = bound(&binds);
    let mut params = Vec::new();
    let mut ranges: Vec<Box<D3D12_DESCRIPTOR_RANGE>> = Vec::new();
    let mut set = Vec::new();
    let all = D3D12_SHADER_VISIBILITY_ALL;
    let count = binds.user.iter().map(|u| u[0] + 1).max().unwrap_or(0).next_multiple_of(4);
    if count > 0 {
        let mut words = vec![0; count as usize];
        for &[at, slot, from, dword] in &binds.user {
            words[at as usize] = match from {
                0 => *s.constants.get(&(slot, dword)).unwrap_or_else(|| panic!("{name} wants constant {slot} {dword}")),
                2 => s.tables.get(&slot).map_or(0, |t| t * 32),
                _ => 0,
            };
        }
        let constants = D3D12_ROOT_CONSTANTS { ShaderRegister: 0, RegisterSpace: 0, Num32BitValues: count };
        params.push(D3D12_ROOT_PARAMETER { ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS, Anonymous: D3D12_ROOT_PARAMETER_0 { Constants: constants }, ShaderVisibility: all });
        set.push(Set::Words(words));
    }
    let address = |slot: u32, entry: u32| {
        let e = s.entries.get(&(slot, entry)).unwrap_or_else(|| panic!("{name} wants entry {slot} {entry}"));
        unsafe { s.things[&e.name].r.GetGPUVirtualAddress() }
    };
    let root = |kind, register: u32| D3D12_ROOT_PARAMETER { ParameterType: kind, Anonymous: D3D12_ROOT_PARAMETER_0 { Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: register, RegisterSpace: 1 } }, ShaderVisibility: all };
    for &[register, slot, entry] in &binds.rooted {
        params.push(root(D3D12_ROOT_PARAMETER_TYPE_CBV, register));
        set.push(Set::View(D3D12_ROOT_PARAMETER_TYPE_CBV, address(slot, entry)));
    }
    for &[register, slot, entry, _] in &binds.raw {
        assert!(register < 248, "a structure for rays: not here");
        params.push(root(D3D12_ROOT_PARAMETER_TYPE_SRV, register));
        set.push(Set::View(D3D12_ROOT_PARAMETER_TYPE_SRV, address(slot, entry)));
    }
    // (The engine's own root views are not made here: none of the programs so far has one.)
    assert!(binds.roots.iter().flatten().all(|r| *r >= 128), "{name}: root views {:?}", binds.roots);
    unsafe {
        let mut table = |kind, register, space, count, at| {
            ranges.push(Box::new(D3D12_DESCRIPTOR_RANGE { RangeType: kind, NumDescriptors: count, BaseShaderRegister: register, RegisterSpace: space, OffsetInDescriptorsFromTableStart: 0 }));
            let range: *const _ = &**ranges.last().unwrap();
            params.push(D3D12_ROOT_PARAMETER { ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE, Anonymous: D3D12_ROOT_PARAMETER_0 { DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE { NumDescriptorRanges: 1, pDescriptorRanges: range } }, ShaderVisibility: all });
            set.push(Set::Table(at));
        };
        for (rows, uav) in [(&binds.views, false), (&binds.unordered, true)] {
            if rows.is_empty() {
                continue;
            }
            let first = s.free;
            for &[register, slot, entry, shape] in rows {
                let e = s.entries.get(&(slot, entry)).unwrap_or_else(|| panic!("{name} wants entry {slot} {entry}, shape {shape}, unordered {uav}"));
                assert_eq!((e.shape, e.uav), (shape & 0x7f, uav), "{name}: entry {slot} {entry} (whole numbers: {})", shape >> 7);
                let t = s.things.get(&e.name);
                b.device.CopyDescriptorsSimple(0, b.place(0).0, b.place(0).0, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
                b.view(first + register, t, e.shape, e.format, stride(e.format), uav);
            }
            let count = rows.last().unwrap()[0] + 1;
            s.free += count;
            let kind = if uav { D3D12_DESCRIPTOR_RANGE_TYPE_UAV } else { D3D12_DESCRIPTOR_RANGE_TYPE_SRV };
            table(kind, 0, 2, count, b.place(first).1);
        }
        for &[register, _, first, count] in &binds.samplers {
            let at = b.samplers.GetGPUDescriptorHandleForHeapStart();
            table(D3D12_DESCRIPTOR_RANGE_TYPE_SAMPLER, register, 2, count, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: at.ptr + u64::from(first * b.step[1]) });
        }
        table(D3D12_DESCRIPTOR_RANGE_TYPE_SRV, 252, 1, 4, b.place(s.shared).1);
        let fixed: Vec<D3D12_STATIC_SAMPLER_DESC> = binds
            .fixed
            .iter()
            .zip(0..)
            .map(|(f, n)| D3D12_STATIC_SAMPLER_DESC {
                Filter: D3D12_FILTER(f[0] as i32),
                AddressU: D3D12_TEXTURE_ADDRESS_MODE(f[1] as i32),
                AddressV: D3D12_TEXTURE_ADDRESS_MODE(f[2] as i32),
                AddressW: D3D12_TEXTURE_ADDRESS_MODE(f[3] as i32),
                MipLODBias: f32::from_bits(f[4]),
                MaxAnisotropy: f[5],
                ComparisonFunc: D3D12_COMPARISON_FUNC(f[6] as i32),
                BorderColor: D3D12_STATIC_BORDER_COLOR(f[7] as i32),
                MinLOD: f32::from_bits(f[8]),
                MaxLOD: f32::from_bits(f[9]),
                ShaderRegister: n,
                RegisterSpace: 0,
                ShaderVisibility: all,
            })
            .collect();
        let desc = D3D12_ROOT_SIGNATURE_DESC {
            NumParameters: params.len() as u32,
            pParameters: params.as_ptr(),
            NumStaticSamplers: fixed.len() as u32,
            pStaticSamplers: fixed.as_ptr(),
            Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED | D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED,
        };
        let (mut blob, mut why): (Option<ID3DBlob>, Option<ID3DBlob>) = (None, None);
        if let Err(e) = D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, Some(&mut why)) {
            let why = why.map(|w| String::from_utf8_lossy(std::slice::from_raw_parts(w.GetBufferPointer().cast(), w.GetBufferSize())).into_owned());
            panic!("{name}: {e} {why:?}");
        }
        let blob = blob.unwrap();
        let root: ID3D12RootSignature = b.device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap();
        let state = D3D12_COMPUTE_PIPELINE_STATE_DESC {
            pRootSignature: std::mem::transmute_copy(&root),
            CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
            ..Default::default()
        };
        let began = std::time::Instant::now();
        let state = b.device.CreateComputePipelineState(&state).unwrap_or_else(|e| panic!("{name}: the card takes no such program: {e}"));
        let state: ID3D12PipelineState = state;
        println!("{name}: {} bytes of code, compiled in {:.0} ms, the driver's form {} bytes", code.len(), began.elapsed().as_secs_f64() * 1e3, state.GetCachedBlob().map_or(0, |b| b.GetBufferSize()));
        Side { name: name.to_owned(), root, state, set }
    }
}

/// The bytes of an element of the formats typed buffers have here.
fn stride(format: DXGI_FORMAT) -> u32 {
    match format.0 {
        1..=4 => 16,
        5..=8 => 12,
        9..=22 => 8,
        23..=47 => 4,
        48..=59 => 2,
        60..=66 => 1,
        _ => 4,
    }
}

impl Side {
    /// Its state and what it binds; then `groups`.
    unsafe fn record(&self, l: &ID3D12GraphicsCommandList, groups: [u32; 3]) {
        unsafe {
            l.SetComputeRootSignature(&self.root);
            l.SetPipelineState(&self.state);
            for (n, s) in (0..).zip(&self.set) {
                match s {
                    Set::Words(w) => l.SetComputeRoot32BitConstants(n, w.len() as u32, w.as_ptr().cast(), 0),
                    Set::View(D3D12_ROOT_PARAMETER_TYPE_CBV, at) => l.SetComputeRootConstantBufferView(n, *at),
                    Set::View(_, at) => l.SetComputeRootShaderResourceView(n, *at),
                    Set::Table(at) => l.SetComputeRootDescriptorTable(n, *at),
                }
            }
            l.Dispatch(groups[0], groups[1], groups[2]);
        }
    }
}

/// How two readings of the same words differ: how many do, and by how many units in the last place at most (of 32 bit floats, where both are
/// numbers of one sign).
fn differ(a: &[u8], b: &[u8], half: bool) -> (usize, usize, u32) {
    let (mut n, mut other, mut most) = (0, 0, 0);
    let mut one = |x: u32, y: u32, top: u32, end: u32| {
        if x != y {
            n += 1;
            if x & top != y & top || x & !top > end || y & !top > end {
                other += 1;
            } else {
                most = most.max(x.abs_diff(y));
            }
        }
    };
    if half {
        a.chunks_exact(2).zip(b.chunks_exact(2)).for_each(|(a, b)| one(u16::from_le_bytes([a[0], a[1]]).into(), u16::from_le_bytes([b[0], b[1]]).into(), 0x8000, 0x7c00));
    } else {
        a.chunks_exact(4).zip(b.chunks_exact(4)).for_each(|(a, b)| one(u32::from_le_bytes([a[0], a[1], a[2], a[3]]), u32::from_le_bytes([b[0], b[1], b[2], b[3]]), 1 << 31, 0x7f80_0000));
    }
    (n, other, most)
}

#[test]
#[ignore = "a measurement on the card: see the head of this file"]
fn what_a_program_costs() {
    let folder = PathBuf::from(var("COST_SCENE"));
    let runs: u32 = std::env::var("COST_RUNS").map_or(40, |r| r.parse().unwrap());
    unsafe {
        let b = Bench::new();
        let mut s = scene(&b, &folder);
        let sides: Vec<Side> = var("COST_SIDES").split(';').map(|p| p.split_once('=').expect("name=folder/hash")).map(|(name, path)| side(&b, &mut s, name, path)).collect();
        let heaps = [Some(b.heap.clone()), Some(b.samplers.clone())];
        let written: Vec<(&String, &Thing)> = s.things.iter().filter(|t| t.1.written).collect();
        let put_back = |l: &ID3D12GraphicsCommandList| {
            let of = |a, b| written.iter().map(|t| transition(&t.1.r, a, b)).collect::<Vec<_>>();
            l.ResourceBarrier(&of(D3D12_RESOURCE_STATE_UNORDERED_ACCESS, D3D12_RESOURCE_STATE_COPY_DEST));
            written.iter().for_each(|t| l.CopyResource(&t.1.r, &t.1.first));
            l.ResourceBarrier(&of(D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS));
        };
        let mut queries: Option<ID3D12QueryHeap> = None;
        b.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 }, &mut queries).unwrap();
        let queries = queries.unwrap();
        let back = b.resource(&Bench::buffer_desc(256, false), D3D12_HEAP_TYPE_READBACK, D3D12_RESOURCE_STATE_COPY_DEST);
        let tick = 1e3 / b.queue.GetTimestampFrequency().unwrap() as f64;
        // One run of `side`, its milliseconds: the first is over before the second begins.
        let time = |side: &Side, groups: [u32; 3], times: u32| {
            b.run(|l| {
                l.SetDescriptorHeaps(&heaps);
                put_back(l);
                l.EndQuery(&queries, D3D12_QUERY_TYPE_TIMESTAMP, 0);
                for _ in 0..times {
                    side.record(l, groups);
                    l.ResourceBarrier(&[unordered_barrier()]);
                }
                l.EndQuery(&queries, D3D12_QUERY_TYPE_TIMESTAMP, 1);
                l.ResolveQueryData(&queries, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &back, 0);
            });
            let mut p = std::ptr::null_mut();
            back.Map(0, None, Some(&mut p)).unwrap();
            let t = *p.cast::<[u64; 2]>();
            back.Unmap(0, None);
            (t[1] - t[0]) as f64 * tick
        };
        // A few groups first: what would hold the card too long is not begun (Windows takes it from a program after two seconds).
        let whole = s.groups[0] * s.groups[1] * s.groups[2];
        for side in &sides {
            let mut part = [s.groups[0].min(8), 1, 1];
            loop {
                let ms = time(side, part, 1);
                let n = part[0] * part[1] * part[2];
                let all = ms * f64::from(whole) / f64::from(n);
                assert!(ms < 200.0, "{}: {ms:.1} ms for {n} groups of {whole}", side.name);
                if part == s.groups {
                    break;
                }
                if all > 400.0 {
                    println!("{}: {ms:.2} ms for {n} groups of {whole}", side.name);
                }
                part = [(part[0] * 8).min(s.groups[0]), if part[0] == s.groups[0] { (part[1] * 8).min(s.groups[1]) } else { 1 }, if part[1] == s.groups[1] { s.groups[2] } else { 1 }];
            }
        }
        // What each writes.
        let read = |side: &Side| {
            time(side, s.groups, 1);
            written.iter().map(|t| b.read(t.1)).collect::<Vec<_>>()
        };
        let first = read(&sides[0]);
        for side in &sides {
            let now = read(side);
            for (n, (name, t)) in written.iter().enumerate() {
                let (words, other, most) = differ(&first[n], &now[n], t.desc.Format.0 == 10 || t.desc.Format.0 == 54 || t.desc.Format.0 == 34);
                let begun = b.read(&Thing { r: t.first.clone(), first: t.first.clone(), desc: t.desc, pixel: t.pixel, written: false }.as_unordered(&b));
                let changed = now[n].chunks_exact(4).zip(begun.chunks_exact(4)).filter(|(a, b)| a != b).count();
                println!("{} {name}: writes {changed} of {} words, {words} other than {}'s ({other} of them no numbers of one sign), by {most} units in the last place at most", side.name, now[n].len() / 4, sides[0].name);
                if let Ok(dump) = std::env::var("COST_DUMP") {
                    std::fs::create_dir_all(&dump).unwrap();
                    std::fs::write(Path::new(&dump).join(format!("{}.{name}", side.name)), &now[n]).unwrap();
                }
            }
        }
        // The card wakes up; then all in turn.
        let began = std::time::Instant::now();
        while began.elapsed().as_millis() < 700 {
            sides.iter().for_each(|side| drop(time(side, s.groups, 1)));
        }
        // (Programs that change what they read are run once behind each putting back.)
        let mut times = vec![Vec::new(); sides.len()];
        for r in 0..runs as usize {
            for n in 0..sides.len() {
                let n = (n + r) % sides.len();
                times[n].push(time(&sides[n], s.groups, 1));
            }
        }
        let mut middle0 = 0.0;
        for (n, t) in times.iter_mut().enumerate() {
            t.sort_by(f64::total_cmp);
            let (low, middle) = (t[t.len() / 10], t[t.len() / 2]);
            if n == 0 {
                middle0 = middle;
            }
            println!("COST {}: middle {middle:.4} ms, lowest tenth {low:.4}, highest {:.4}, against the first {:+.1} %", sides[n].name, t[t.len() - 1], (middle / middle0 - 1.0) * 100.0);
        }
    }
}

impl Thing {
    /// Ready to be read back like one a program wrote.
    fn as_unordered(self, b: &Bench) -> Self {
        // SAFETY: as in [`Bench`].
        unsafe {
            let r = b.resource(&self.desc, D3D12_HEAP_TYPE_DEFAULT, D3D12_RESOURCE_STATE_COPY_DEST);
            b.run(|l| {
                l.CopyResource(&r, &self.first);
                l.ResourceBarrier(&[transition(&r, D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_UNORDERED_ACCESS)]);
            });
            Self { r, ..self }
        }
    }
}
