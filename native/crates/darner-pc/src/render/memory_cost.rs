//! Times for people: what a read costs a program on the card by how the memory behind it was put together (a measurement, not a test of anything).
//!
//! The title's addresses are windows whose memory comes in pieces of 64 KiB from heaps of 4 MiB ([`super::space`]). The card has to look up where each
//! piece lies; how much of that it remembers is its secret, and what it has forgotten costs a walk through its tables.
use windows::Win32::Graphics::Direct3D::ID3DBlob;
use windows::Win32::Graphics::Direct3D12::*;

use super::draw_cost::Watch;
use super::pipelines::tests::compiled;
use super::space::buffer_desc;
use super::testgpu::{Gpu, committed};

const TILE: u64 = 65536;

/// Four words at `b0`, a buffer to read at `t0`, one to write at `u0`.
fn signature(device: &ID3D12Device) -> ID3D12RootSignature {
    let view = |kind| D3D12_ROOT_PARAMETER {
        ParameterType: kind,
        Anonymous: D3D12_ROOT_PARAMETER_0 { Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: 0, RegisterSpace: 0 } },
        ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
    };
    let words = D3D12_ROOT_PARAMETER {
        ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
        Anonymous: D3D12_ROOT_PARAMETER_0 { Constants: D3D12_ROOT_CONSTANTS { ShaderRegister: 0, RegisterSpace: 0, Num32BitValues: 4 } },
        ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
    };
    let all = [words, view(D3D12_ROOT_PARAMETER_TYPE_SRV), view(D3D12_ROOT_PARAMETER_TYPE_UAV)];
    let desc = D3D12_ROOT_SIGNATURE_DESC { NumParameters: 3, pParameters: all.as_ptr(), ..Default::default() };
    let mut blob: Option<ID3DBlob> = None;
    // SAFETY: the description lives for the call; the blob is read while it is held.
    unsafe {
        D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None).unwrap();
        let blob = blob.unwrap();
        device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap()
    }
}

/// A buffer of addresses alone, with heaps of `each` bytes behind it: tile for tile, or in any order.
fn in_pieces(gpu: &Gpu, bytes: u64, each: u64, kind: D3D12_HEAP_TYPE, mixed: bool) -> (ID3D12Resource, Vec<ID3D12Heap>) {
    let mut order: Vec<u32> = (0..(bytes / TILE) as u32).collect();
    if mixed {
        let mut n = 0x9e37_79b9_7f4a_7c15u64;
        for i in (1..order.len()).rev() {
            n = n.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
            order.swap(i, (n >> 33) as usize % (i + 1));
        }
    }
    let per = (each / TILE) as usize;
    // SAFETY: plain creations; every tile of the buffer is mapped once, to a tile of a heap of ours that lives as long as the caller keeps it.
    unsafe {
        let mut buffer: Option<ID3D12Resource> = None;
        gpu.device.CreateReservedResource(&buffer_desc(bytes, D3D12_RESOURCE_FLAG_NONE), D3D12_RESOURCE_STATE_COMMON, None, &mut buffer).unwrap();
        let buffer = buffer.unwrap();
        let heaps: Vec<ID3D12Heap> = order
            .chunks(per)
            .map(|places| {
                let desc = D3D12_HEAP_DESC {
                    SizeInBytes: each,
                    Properties: D3D12_HEAP_PROPERTIES { Type: kind, ..Default::default() },
                    Flags: D3D12_HEAP_FLAG_ALLOW_ONLY_BUFFERS,
                    ..Default::default()
                };
                let mut heap: Option<ID3D12Heap> = None;
                gpu.device.CreateHeap(&desc, &mut heap).unwrap();
                let heap = heap.unwrap();
                let at: Vec<_> = places.iter().map(|&x| D3D12_TILED_RESOURCE_COORDINATE { X: x, ..Default::default() }).collect();
                let one = vec![D3D12_TILE_REGION_SIZE { NumTiles: 1, ..Default::default() }; at.len()];
                let from: Vec<u32> = (0..at.len() as u32).collect();
                let counts = vec![1u32; at.len()];
                gpu.queue.UpdateTileMappings(
                    &buffer,
                    at.len() as u32,
                    Some(at.as_ptr()),
                    Some(one.as_ptr()),
                    &heap,
                    at.len() as u32,
                    None,
                    Some(from.as_ptr()),
                    Some(counts.as_ptr()),
                    D3D12_TILE_MAPPING_FLAG_NONE,
                );
                heap
            })
            .collect();
        (buffer, heaps)
    }
}

#[test]
#[ignore = "a measurement"]
fn what_reads_cost_by_how_memory_lies() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    // Where the next read goes nobody knows before the last one is there. (What it reads is nought.)
    let source = |threads: u32| {
        format!(
            "cbuffer W : register(b0) {{ uint reach, steps, start, near; }}; ByteAddressBuffer b : register(t0); RWByteAddressBuffer o : register(u0);
            uint mix(uint x) {{ x ^= x >> 16; x *= 0x7feb352d; x ^= x >> 15; x *= 0x846ca68b; return x ^ (x >> 16); }}
            [numthreads({threads}, 1, 1)] void main(uint3 i : SV_DispatchThreadID) {{
                uint at = mix(i.x + start * 0x9e3779b9);
                [loop] for (uint n = 0; n < steps; ++n) at = mix(at + n + b.Load(at & reach & ~3u));
                o.Store((i.x & 1023) * 4, at); }}"
        )
    };
    let (Some(alone), Some(many)) = (compiled("cs_6_6", &source(1)), compiled("cs_6_6", &source(32))) else { return };
    let root = signature(d);
    let made = |code: &[u8]| -> ID3D12PipelineState {
        let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
            pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())),
            CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
            ..Default::default()
        };
        // SAFETY: a plain creation; the signature is given back behind it.
        unsafe {
            let state = d.CreateComputePipelineState(&desc).unwrap();
            std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
            state
        }
    };
    let states = [made(&alone), made(&many)];
    let out = committed(d, D3D12_HEAP_TYPE_DEFAULT, 65536, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
    let watch = Watch::new(&gpu);
    const ALL: u64 = 1 << 30;
    println!("ns for a read: one thread, each read after the last (64, 256, 1024 MiB); then 131072 threads at a time, by reads in all");
    for which in 0..6 {
        let (name, (buffer, _heaps)) = match which {
            0 => ("in one piece", (committed(d, D3D12_HEAP_TYPE_DEFAULT, ALL, D3D12_RESOURCE_FLAG_NONE), Vec::new())),
            1 => ("in one piece the processor writes", (committed(d, D3D12_HEAP_TYPE_GPU_UPLOAD, ALL, D3D12_RESOURCE_FLAG_NONE), Vec::new())),
            2 => ("tiles in order out of one heap", in_pieces(&gpu, ALL, ALL, D3D12_HEAP_TYPE_DEFAULT, false)),
            3 => ("tiles in any order out of heaps of 4 MiB", in_pieces(&gpu, ALL, 4 << 20, D3D12_HEAP_TYPE_DEFAULT, true)),
            4 => ("the same, the processor writes them (the title's space)", in_pieces(&gpu, ALL, 4 << 20, D3D12_HEAP_TYPE_GPU_UPLOAD, true)),
            _ => ("the processor writes them, in order out of one heap", in_pieces(&gpu, ALL, ALL, D3D12_HEAP_TYPE_GPU_UPLOAD, false)),
        };
        let mut says = String::new();
        for (state, groups, steps) in [(0usize, 1u32, 2048u32), (1, 4096, 32)] {
            for reach in [64u64 << 20, 256 << 20, ALL] {
                let mut least = f64::MAX;
                for turn in 0..=4u32 {
                    let took = watch.time(
                        // SAFETY: a state, a signature and buffers of ours; whatever is read lies in the buffer.
                        |l| unsafe {
                            l.SetPipelineState(&states[state]);
                            l.SetComputeRootSignature(&root);
                            l.SetComputeRootShaderResourceView(1, buffer.GetGPUVirtualAddress());
                            l.SetComputeRootUnorderedAccessView(2, out.GetGPUVirtualAddress());
                            let words = [(reach - 1) as u32, steps, turn * 977 + 1, 0];
                            l.SetComputeRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
                        },
                        // SAFETY: as above.
                        |l| unsafe { l.Dispatch(groups, 1, 1) },
                    );
                    if turn > 0 {
                        let reads = f64::from(steps) * if state == 0 { 1.0 } else { f64::from(groups) * 32.0 };
                        least = least.min(took[0] * 1e3 / reads);
                    }
                }
                says.push_str(&if state == 0 { format!("{least:8.0}") } else { format!("{least:8.3}") });
            }
            says.push_str("  |");
        }
        println!("  {says}  {name}");
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}
