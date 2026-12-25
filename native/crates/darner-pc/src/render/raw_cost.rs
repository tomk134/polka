//! Times for people: what the engine's programs of `raw.rs` take with the frames before, and what ours take in their place (a measurement, not a test of
//! anything). Both do the same work on the same made-up scene, which stands still: nothing moves, so what the engine's does beside moving things, which
//! is its dearest part, is not in it.
//!
//! `DXC` names the compiler: the programs are compiled here, the engine's from `shaders/replace`.
use std::process::Command;

use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::generate::{self, Lie, turn};
use super::rr_cost::{Clock, SIZE, hash, middle, part, texel, to_half};
use super::testgpu::{Gpu, committed};
use super::{passes, rr_cost::Texel};

const HALF: [u32; 2] = [SIZE[0] / 2, SIZE[1] / 2];
/// Where the program finds more textures it writes: by these numbers in its list.
const LISTED: u32 = 40;

fn compiled(from: &str) -> Vec<u8> {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
    let to = std::env::temp_dir().join(format!("raw_cost_{}.dxil", std::process::id()));
    let dxc = std::env::var("DXC").expect("DXC names the compiler");
    let flags = ["-nologo", "-T", "cs_6_6", "-E", "main", "-HV", "2021", "-O3", "-Qstrip_reflect", "-Qstrip_debug", "-DDARNER_PACK_TABLES"];
    let run = Command::new(dxc).args(flags).arg(root.join(from)).arg("-Fo").arg(&to).output().expect("the compiler runs");
    assert!(run.status.success(), "{from}: {}", String::from_utf8_lossy(&run.stderr));
    let code = std::fs::read(&to).expect("the program");
    std::fs::remove_file(&to).expect("our file goes");
    code
}

/// A texture whose texels are these bytes.
fn filled(gpu: &Gpu, size: [u32; 2], format: DXGI_FORMAT, bytes: usize, of: impl Fn(u32, u32) -> [u8; 8] + Sync) -> ID3D12Resource {
    let pitch = (size[0] * bytes as u32).next_multiple_of(256);
    let mut all = vec![0u8; (pitch * size[1]) as usize];
    for (y, row) in all.chunks_exact_mut(pitch as usize).enumerate() {
        row.chunks_exact_mut(bytes).take(size[0] as usize).enumerate().for_each(|(x, out)| out.copy_from_slice(&of(x as u32, y as u32)[..bytes]));
    }
    let texture = generate::texture(&gpu.device, &generate::plain(size, format, D3D12_RESOURCE_FLAG_NONE)).expect("a texture");
    let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, all.len() as u64, D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&rows, 0, &all);
    gpu.copy_rows(&texture, &rows, format, size, pitch, true);
    texture
}

fn one(v: f32) -> [u8; 8] {
    word(v.to_bits())
}
fn word(v: u32) -> [u8; 8] {
    let b = v.to_le_bytes();
    [b[0], b[1], b[2], b[3], 0, 0, 0, 0]
}
fn four(v: [f32; 4]) -> [u8; 8] {
    let mut all = [0; 8];
    all.chunks_exact_mut(2).zip(v).for_each(|(o, v)| o.copy_from_slice(&to_half(v).to_le_bytes()));
    all
}

/// Words by the place of their row of four.
fn words(rows: usize, of: &[(usize, [f32; 4])]) -> Vec<u8> {
    let mut all = vec![[0f32; 4]; rows];
    of.iter().for_each(|&(row, v)| all[row] = v);
    all.iter().flatten().flat_map(|v| v.to_le_bytes()).collect()
}

/// A number that is none, as the engine's constants have them among the others.
const fn number(v: u32) -> f32 {
    f32::from_bits(v)
}

struct Bound {
    signature: ID3D12RootSignature,
    heap: ID3D12DescriptorHeap,
    /// b128 on, t128 on, t252: buffers.
    constants: Vec<ID3D12Resource>,
    raw: Vec<ID3D12Resource>,
    list: ID3D12Resource,
    writes: Vec<ID3D12Resource>,
    formats: Vec<DXGI_FORMAT>,
    groups: [u32; 2],
}

impl Bound {
    /// `reads`, by register, and `writes` too, those from [`LISTED`] on by their number in the program's list.
    fn new(gpu: &Gpu, constants: Vec<Vec<u8>>, raw: Vec<Vec<u8>>, reads: &[(u32, &ID3D12Resource, DXGI_FORMAT)], writes: &[(u32, ID3D12Resource, DXGI_FORMAT)], groups: [u32; 2]) -> Bound {
        let buffer = |bytes: &Vec<u8>| {
            let b = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, bytes.len().next_multiple_of(256) as u64, D3D12_RESOURCE_FLAG_NONE);
            gpu.write_buffer(&b, 0, bytes);
            b
        };
        let root = |kind, register, space| D3D12_ROOT_PARAMETER1 {
            ParameterType: kind,
            Anonymous: D3D12_ROOT_PARAMETER1_0 { Descriptor: D3D12_ROOT_DESCRIPTOR1 { ShaderRegister: register, RegisterSpace: space, Flags: D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE } },
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        };
        let ranges = [(D3D12_DESCRIPTOR_RANGE_TYPE_SRV, 32, 0), (D3D12_DESCRIPTOR_RANGE_TYPE_UAV, 8, 32)].map(|(kind, count, at)| D3D12_DESCRIPTOR_RANGE1 {
            RangeType: kind,
            NumDescriptors: count,
            BaseShaderRegister: 0,
            RegisterSpace: 2,
            Flags: D3D12_DESCRIPTOR_RANGE_FLAG_DESCRIPTORS_VOLATILE | D3D12_DESCRIPTOR_RANGE_FLAG_DATA_VOLATILE,
            OffsetInDescriptorsFromTableStart: at,
        });
        let mut params = vec![
            D3D12_ROOT_PARAMETER1 {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
                Anonymous: D3D12_ROOT_PARAMETER1_0 { Constants: D3D12_ROOT_CONSTANTS { ShaderRegister: 0, RegisterSpace: 0, Num32BitValues: 12 } },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            D3D12_ROOT_PARAMETER1 {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
                Anonymous: D3D12_ROOT_PARAMETER1_0 { DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1 { NumDescriptorRanges: 2, pDescriptorRanges: ranges.as_ptr() } },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            root(D3D12_ROOT_PARAMETER_TYPE_SRV, 252, 1),
        ];
        params.extend((0..constants.len() as u32).map(|i| root(D3D12_ROOT_PARAMETER_TYPE_CBV, 128 + i, 1)));
        params.extend((0..raw.len() as u32).map(|i| root(D3D12_ROOT_PARAMETER_TYPE_SRV, 128 + i, 1)));
        let samplers = [D3D12_FILTER_MIN_MAG_MIP_POINT, D3D12_FILTER_MIN_MAG_MIP_LINEAR].into_iter().enumerate().map(|(i, filter)| D3D12_STATIC_SAMPLER_DESC {
            Filter: filter,
            AddressU: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressV: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            AddressW: D3D12_TEXTURE_ADDRESS_MODE_CLAMP,
            MaxLOD: f32::MAX,
            ShaderRegister: i as u32,
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            ..Default::default()
        });
        let samplers: Vec<_> = samplers.collect();
        let desc = D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
            Version: D3D_ROOT_SIGNATURE_VERSION_1_1,
            Anonymous: D3D12_VERSIONED_ROOT_SIGNATURE_DESC_0 {
                Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1 {
                    NumParameters: params.len() as u32,
                    pParameters: params.as_ptr(),
                    NumStaticSamplers: samplers.len() as u32,
                    pStaticSamplers: samplers.as_ptr(),
                    Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED,
                },
            },
        };
        // SAFETY: descriptions that live for the calls; views into a heap of the size asked for.
        unsafe {
            let mut blob: Option<ID3DBlob> = None;
            D3D12SerializeVersionedRootSignature(&desc, &mut blob, None).expect("a root signature");
            let blob = blob.expect("a root signature");
            let signature = gpu.device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).expect("a root signature");
            let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: 80, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, NodeMask: 0 };
            let heap: ID3D12DescriptorHeap = gpu.device.CreateDescriptorHeap(&desc).expect("a heap");
            let step = gpu.device.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
            let start = heap.GetCPUDescriptorHandleForHeapStart().ptr;
            for &(at, texture, format) in reads {
                let view = D3D12_SHADER_RESOURCE_VIEW_DESC {
                    Format: format,
                    ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
                    Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
                    Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
                };
                gpu.device.CreateShaderResourceView(texture, Some(&view), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start + at as usize * step });
            }
            for (at, texture, format) in writes {
                let view = D3D12_UNORDERED_ACCESS_VIEW_DESC { Format: *format, ViewDimension: D3D12_UAV_DIMENSION_TEXTURE2D, ..Default::default() };
                let slot = if *at < LISTED { 32 + at } else { *at };
                gpu.device.CreateUnorderedAccessView(texture, None, Some(&view), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start + slot as usize * step });
            }
            // (Entry n of the program's list is slot LISTED + n.)
            let list = (0..40u32).flat_map(|n| (LISTED + n).to_le_bytes()).collect();
            let (mut kept, mut formats): (Vec<ID3D12Resource>, _) = (Vec::new(), Vec::new());
            for (_, t, format) in writes {
                if !kept.contains(t) {
                    kept.push(t.clone());
                    formats.push(*format);
                }
            }
            Bound { signature, heap, constants: constants.iter().map(buffer).collect(), raw: raw.iter().map(buffer).collect(), list: buffer(&list), writes: kept, formats, groups }
        }
    }

    fn pipeline(&self, gpu: &Gpu, code: &[u8]) -> ID3D12PipelineState {
        super::raw::pipeline(&gpu.device, &self.signature, code).expect("a pipeline")
    }

    fn record(&self, list: &ID3D12GraphicsCommandList7, state: &ID3D12PipelineState) {
        let writes: Vec<_> = self.writes.iter().collect();
        // SAFETY: an open list; all it names lives here and is waited for.
        unsafe {
            turn(list, &writes, Lie::Home, Lie::Written);
            list.SetDescriptorHeaps(&[Some(self.heap.clone())]);
            list.SetComputeRootSignature(&self.signature);
            list.SetPipelineState(state);
            list.SetComputeRoot32BitConstants(0, 12, [0u32; 12].as_ptr().cast(), 0);
            list.SetComputeRootDescriptorTable(1, self.heap.GetGPUDescriptorHandleForHeapStart());
            list.SetComputeRootShaderResourceView(2, self.list.GetGPUVirtualAddress());
            for (i, b) in self.constants.iter().enumerate() {
                list.SetComputeRootConstantBufferView(3 + i as u32, b.GetGPUVirtualAddress());
            }
            for (i, b) in self.raw.iter().enumerate() {
                list.SetComputeRootShaderResourceView((3 + self.constants.len() + i) as u32, b.GetGPUVirtualAddress());
            }
            // (Four times: one alone is short beside the clock's own steps.)
            for _ in 0..4 {
                list.Dispatch(self.groups[0], self.groups[1], 1);
                turn(list, &writes, Lie::Written, Lie::Written);
            }
            turn(list, &writes, Lie::Written, Lie::Home);
        }
    }

    /// What the program writes, texture by texture; a texel it leaves alone is all `0x5a`.
    fn written(&self, gpu: &Gpu, state: &ID3D12PipelineState) -> Vec<Vec<u8>> {
        let each = |f: DXGI_FORMAT| if f == FOUR { 8 } else { 4 };
        let rows: Vec<_> = self.writes.iter().zip(&self.formats).map(|(t, &f)| {
            // SAFETY: a plain question.
            let desc = unsafe { t.GetDesc() };
            let size = [desc.Width as u32, desc.Height];
            let pitch = size[0] * each(f);
            assert_eq!(pitch % 256, 0);
            let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(pitch * size[1]), D3D12_RESOURCE_FLAG_NONE);
            gpu.write_buffer(&rows, 0, &vec![0x5a; (pitch * size[1]) as usize]);
            gpu.copy_rows(t, &rows, f, size, pitch, true);
            (rows, size, pitch)
        }).collect();
        gpu.run(|list| self.record(list, state));
        let read = |((t, &f), (rows, size, pitch)): ((&ID3D12Resource, &DXGI_FORMAT), &(ID3D12Resource, [u32; 2], u32))| {
            gpu.copy_rows(t, rows, f, *size, *pitch, false);
            gpu.read_buffer(rows, 0, u64::from(pitch * size[1]))
        };
        self.writes.iter().zip(&self.formats).zip(&rows).map(read).collect()
    }

    /// How the engine's program without frames before and ours differ: by whole texels of four bytes.
    fn same(&self, gpu: &Gpu, what: &str, usual: &str, raw: &str) {
        let [a, b] = [usual, raw].map(|from| self.written(gpu, &self.pipeline(gpu, &compiled(from))));
        for (n, (a, b)) in a.iter().zip(&b).enumerate() {
            let word = |v: &[u8]| u32::from_le_bytes([v[0], v[1], v[2], v[3]]);
            let words = || a.chunks_exact(4).map(word).zip(b.chunks_exact(4).map(word));
            let differ = words().filter(|(a, b)| a != b).count();
            let alone = [words().filter(|w| w.0 == 0x5a5a_5a5a).count(), words().filter(|w| w.1 == 0x5a5a_5a5a).count()];
            // How far in the numbers' own steps, whichever way the word is cut: two halves, nine bits a colour with one exponent, or six, five and five.
            let cut = |w: u32, at: &[(u32, u32)]| at.iter().map(|&(from, bits)| (w >> from & ((1 << bits) - 1)) as i32).collect::<Vec<_>>();
            let steps = |at: &[(u32, u32)]| words().filter(|w| w.0 != w.1).map(|(a, b)| cut(a, at).iter().zip(cut(b, at)).map(|(a, b)| (a - b).abs()).max().unwrap_or(0)).fold([0usize; 4], |mut n, by| {
                n[(by.max(1) - 1).min(3) as usize] += 1;
                n
            });
            let kinds = [("halves", steps(&[(0, 16), (16, 16)])), ("9 9 9 5", steps(&[(0, 9), (9, 9), (18, 9), (27, 5)])), ("6 5 5", steps(&[(0, 6), (6, 5), (11, 5)]))];
            println!("{what}, texture {n}: {differ} of {} words differ, by 1, 2, 3 and more steps {kinds:?}; left alone: {alone:?}", a.len() / 4);
        }
    }

    fn compare(&self, gpu: &Gpu, what: &str, usual: &str, raw: &str) {
        let states = [usual, raw].map(|from| self.pipeline(gpu, &compiled(from)));
        let clock = Clock::new(gpu, D3D12_COMMAND_LIST_TYPE_DIRECT);
        let mut took = [Vec::new(), Vec::new()];
        for n in 0..300usize {
            for which in [n % 2, (n + 1) % 2] {
                let ms = clock.of(gpu, |list| self.record(list, &states[which])) / 4.0;
                if n >= 60 {
                    took[which].push(ms);
                }
            }
        }
        let by = middle(took[0].iter().zip(&took[1]).map(|(a, b)| b - a).collect());
        let [usual, raw] = took.map(middle);
        println!("{what}: {usual:.3} ms as it is, {raw:.3} without the frames before, {by:+.3}");
    }
}

fn colour(t: &Texel) -> [u8; 8] {
    let [r, g, b] = t.colour;
    four([r, g, b, 1.0])
}

const FOUR: DXGI_FORMAT = DXGI_FORMAT_R16G16B16A16_FLOAT;
const ONE: DXGI_FORMAT = DXGI_FORMAT_R32_FLOAT;
const PAIR: DXGI_FORMAT = DXGI_FORMAT_R16G16_FLOAT;
const PACKED: DXGI_FORMAT = DXGI_FORMAT_R9G9B9E5_SHAREDEXP;

/// The bounced light: a wall of things that face the camera, every one with a history of fifteen frames; two of five tiles mirror something.
#[test]
#[ignore = "a measurement; DXC names the compiler"]
fn what_each_program_takes_without_the_frames_before() {
    let Some(gpu) = Gpu::get() else { return };
    let gpu = &gpu;
    // (No times with the debug layer, which only is to see both programs run then.)
    let times = !std::env::var("HUSTLER_D3D_DEBUG").is_ok_and(|v| v == "1");
    let [w, h] = SIZE.map(|v| v as f32);
    let away = |x, y| texel(x, y, 0).away;
    let light = filled(gpu, SIZE, FOUR, 8, |x, y| colour(&texel(x, y, 0)));
    // (As the title keeps light: nine bits a colour and one exponent.)
    let packed = |x: u32, y: u32| word(16 << 27 | (part(hash(x ^ y << 13), 0) * 511.0) as u32 * 0x0004_0201);
    let shared = filled(gpu, SIZE, PACKED, 4, packed);
    let deep = filled(gpu, SIZE, ONE, 4, |x, y| one(1.0 - 0.1 / away(x, y)));
    let mirrors = |x: u32, y: u32| hash(x / 16 << 12 | y / 16) % 5 < 2;
    let before = filled(gpu, SIZE, ONE, 4, |x, y| one(if mirrors(x, y) { -away(x, y) } else { away(x, y) }));
    let still = filled(gpu, SIZE, PAIR, 4, |_, _| [0; 8]);
    // Faces the camera, in twice twelve bits and as the pass writes it.
    let faces = filled(gpu, SIZE, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, _| [0, 8, 128, 0, 0, 0, 0, 0]);
    let faced = filled(gpu, SIZE, DXGI_FORMAT_R16G16_UNORM, 4, |_, _| [0, 128, 0, 128, 0, 0, 0, 0]);
    // (Fifteen frames, and as rough as it is now: where that changed the engine begins anew.)
    // In whole numbers: as a number with a point so small a one is nothing to the card.
    let lasted = filled(gpu, SIZE, DXGI_FORMAT_R8_UINT, 1, |_, _| word(1 << 4 | 15));
    let kinds = filled(gpu, SIZE, DXGI_FORMAT_R8G8_UINT, 2, |_, _| [0; 8]);
    let rough = filled(gpu, SIZE, DXGI_FORMAT_R8G8_UINT, 2, |_, _| [79, 0, 0, 0, 0, 0, 0, 0]);
    let asks = filled(gpu, SIZE, DXGI_FORMAT_R8G8_UINT, 2, |x, y| [0, if mirrors(x, y) { 4 } else { 0 }, 0, 0, 0, 0, 0, 0]);
    let tiles = filled(gpu, [160, 90], DXGI_FORMAT_R8_UINT, 1, |_, _| [0; 8]);
    let shade = filled(gpu, HALF, DXGI_FORMAT_R16G16_FLOAT, 4, |x, y| {
        let [a, b, c, d, ..] = four([0.9, away(2 * x, 2 * y), 0.0, 0.0]);
        [a, b, c, d, 0, 0, 0, 0]
    });
    let small = filled(gpu, HALF, DXGI_FORMAT_R16_UINT, 2, |x, y| word(hash(x << 11 ^ y) & 0xffff));
    let tone = filled(gpu, [1, 1], ONE, 4, |_, _| one(1.0));
    let written = |size, format| passes::texture(&gpu.device, size, format).expect("a texture");
    let [transparent, depth, normal, meta, mirrored, whole, diffuse] =
        [ONE, ONE, DXGI_FORMAT_R16G16_UNORM, DXGI_FORMAT_R32_UINT, ONE, FOUR, ONE].map(|f| written(SIZE, f));
    let halved = written(HALF, ONE);
    let main = |lasts: f32| words(33, &[
        (1, [w, h, 1.0 / w, 1.0 / h]),
        (2, [number(1), 0.0, 0.0, number(1)]),
        (7, [0.0, 0.0, 0.0, 10.0]),
        (8, [0.0, number(16), number(16), 0.01]),
        (11, [0.0, 0.0, 0.0, 0.5]),
        (13, [0.0, 0.0, 0.0, 1.0]),
        (16, [0.0, 0.0, 20.0, 0.0]),
        (21, [1.0, 0.0, 0.0, 0.0]),
        (22, [0.0, 0.5625, 0.0, 0.0]),
        (23, [0.0, 0.0, 1.0, 0.0]),
        (30, [0.0, 0.0, lasts, 0.0]),
        (32, [w / 2.0, h / 2.0, 0.5, 0.0]),
    ]);
    let tonemap = words(43, &[(9, [1.0, 0.0, 0.0, 0.0]), (42, [number(1), 0.0, 0.0, 0.0])]);
    let matrix = words(30, &[(26, [1.0, 0.0, 0.0, 0.0]), (27, [0.0, 1.0 / 0.5625, 0.0, 0.0]), (28, [0.0, 0.0, 0.0, 1.0])]);
    // From 8 on: how depth becomes a distance, and the lens.
    let mut camera = vec![0f32; 32];
    camera[2..13].copy_from_slice(&[0.1, 0.0, 1.0, 0.0, 0.0, 0.0, 0.5625, 0.0, 0.0, 0.0, 1.0]);
    (camera[19], camera[20]) = (1.0, 1.0);
    let bytes = |v: &[f32]| v.iter().flat_map(|v| v.to_le_bytes()).collect::<Vec<u8>>();
    let steady = bytes(&[1.0, 1.0, 1.0, 1.0]);
    // (`lasts`: how much of what was before is kept; at nought every pixel begins anew.)
    let bounced = |lasts| Bound::new(
        gpu,
        vec![main(lasts), tonemap.clone(), vec![0; 158 * 16], matrix.clone()],
        vec![bytes(&camera), steady.clone(), steady.clone()],
        &[
            (0, &shared, PACKED),
            (1, &shared, PACKED),
            (2, &shared, PACKED),
            (3, &tone, ONE),
            (4, &shade, DXGI_FORMAT_R16G16_FLOAT),
            (5, &faced, DXGI_FORMAT_R16G16_UNORM),
            (6, &tiles, DXGI_FORMAT_R8_UINT),
            (7, &kinds, DXGI_FORMAT_R8G8_UINT),
            (8, &still, PAIR),
            (9, &deep, ONE),
            (10, &before, ONE),
            (11, &faces, DXGI_FORMAT_R8G8B8A8_UNORM),
            (12, &shared, PACKED),
            (13, &lasted, DXGI_FORMAT_R8_UINT),
            (14, &rough, DXGI_FORMAT_R8G8_UINT),
            (15, &asks, DXGI_FORMAT_R8G8_UINT),
            (16, &small, DXGI_FORMAT_R16_UINT),
            (17, &light, FOUR),
            (18, &small, DXGI_FORMAT_R16_UINT),
            (19, &light, FOUR),
        ],
        &[
            (0, transparent.clone(), ONE),
            (1, transparent.clone(), ONE),
            (2, depth.clone(), ONE),
            (3, normal.clone(), DXGI_FORMAT_R16G16_UNORM),
            (4, meta.clone(), DXGI_FORMAT_R32_UINT),
            (5, mirrored.clone(), ONE),
            (6, whole.clone(), FOUR),
            (7, mirrored.clone(), ONE),
            (LISTED + 22, diffuse.clone(), ONE),
            (LISTED + 23, diffuse.clone(), ONE),
            (LISTED + 26, halved.clone(), ONE),
        ],
        [320, 360],
    );
    const LIGHT: [&str; 2] = ["../../shaders/replace/34fb51b8a0312e82.compute.hlsl", "shaders/raw_light.hlsl"];
    let with = bounced(1.0);
    if times {
        with.compare(gpu, "the bounced light", LIGHT[0], LIGHT[1]);
    }
    // (The fourth is how many frames went in, the lowest four bits: it says whether the engine's program had a past at all in this scene.)
    let lasted = with.written(gpu, &with.pipeline(gpu, &compiled(LIGHT[0]))).swap_remove(3);
    let mut gone = [0usize; 16];
    lasted.chunks_exact(4).for_each(|v| gone[usize::from(v[0] & 15)] += 1);
    println!("so many pixels of the engine's had 0, 1, 2... frames in them: {gone:?}");
    bounced(0.0).same(gpu, "the bounced light where nothing was before", LIGHT[0], LIGHT[1]);

    let changes = filled(gpu, SIZE, DXGI_FORMAT_R8_UNORM, 1, |x, y| [u8::from(hash(x << 12 ^ y) % 50 == 0) * 255, 0, 0, 0, 0, 0, 0, 0]);
    let halves = filled(gpu, HALF, PACKED, 4, packed);
    let answers = [ONE, ONE].map(|f| written(HALF, f));
    let lens = words(15, &[(0, [0.0, 0.0, 0.1, 0.0]), (5, [1.0, 2.0, 40.0, 100.0]), (9, [2.0, 2.0, 0.0, 0.0]), (14, [0.0, 0.0, 1.0, 0.0])]);
    let half = |cut: u32| words(2, &[(0, [w / 2.0, h / 2.0, 2.0 / w, 2.0 / h]), (1, [number(cut), 0.0, number(1), 0.0])]);
    let halfway = |cut| Bound::new(
        gpu,
        vec![lens.clone(), half(cut)],
        vec![bytes(&[0.0, 1.0, 0.0, 2.0]), steady.clone(), steady.clone(), bytes(&camera)],
        &[(0, &deep, ONE), (1, &light, FOUR), (2, &halves, PACKED), (3, &tone, ONE), (4, &still, PAIR), (5, &changes, DXGI_FORMAT_R8_UNORM)],
        &[(0, answers[0].clone(), ONE), (1, answers[1].clone(), ONE), (2, answers[0].clone(), ONE), (3, answers[1].clone(), ONE)],
        [160, 90],
    );
    const SMALL: [&str; 2] = ["../../shaders/replace/c89f7bd38af4f529.compute.hlsl", "shaders/raw_half.hlsl"];
    if times {
        halfway(0).compare(gpu, "the picture at half size", SMALL[0], SMALL[1]);
    }
    halfway(1).same(gpu, "the picture at half size where the camera cuts", SMALL[0], SMALL[1]);
    let said = gpu.complaints();
    println!("{said:?}");
    assert!(said.is_empty());
}
