//! Times for people: what it costs the card to begin the groups of a dispatch, by the size of a group and by what its program has in it, and what the
//! groups of the game's programs cost that find nothing to do (measurements, not tests of anything).
use windows::Win32::Graphics::Direct3D::ID3DBlob;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::desc::Stage;
use super::pack::{Pack, tests::real};
use super::pipelines::tests::compiled;
use super::plan::WordsAt;
use super::rootsig;
use super::testgpu::{Gpu, committed};

/// Passes in a row that are timed together, and how often: the least counts.
const EACH: u32 = 16;
const TIMES: usize = 9;

struct Bench {
    gpu: Gpu,
    queries: ID3D12QueryHeap,
    times: ID3D12Resource,
}

impl Bench {
    fn new() -> Option<Bench> {
        let gpu = Gpu::get()?;
        let mut queries: Option<ID3D12QueryHeap> = None;
        // SAFETY: a plain creation.
        unsafe { gpu.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 }, &mut queries) }.unwrap();
        let times = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 16, D3D12_RESOURCE_FLAG_NONE);
        Some(Bench { gpu, queries: queries.unwrap(), times })
    }

    /// Microseconds of one pass: `set` once, then `pass` and a barrier for everything, [`EACH`] times.
    fn pass(&self, set: impl Fn(&ID3D12GraphicsCommandList7), pass: impl Fn(&ID3D12GraphicsCommandList7)) -> f64 {
        let mut least = f64::MAX;
        for _ in 0..TIMES {
            // SAFETY: a list of our own, run to its end; what the caller's calls read is there.
            self.gpu.run(|l| unsafe {
                set(l);
                pass(l);
                wait(l);
                l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0);
                for _ in 0..EACH {
                    pass(l);
                    wait(l);
                }
                l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 1);
                l.ResolveQueryData(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &self.times, 0);
            });
            let t: Vec<u64> = self.gpu.read_buffer(&self.times, 0, 16).chunks(8).map(|b| u64::from_le_bytes(b.try_into().unwrap())).collect();
            // SAFETY: a plain question.
            let rate = unsafe { self.gpu.queue.GetTimestampFrequency() }.unwrap() as f64;
            least = least.min((t[1] - t[0]) as f64 / rate * 1e6 / f64::from(EACH));
        }
        least
    }
}

fn wait(list: &ID3D12GraphicsCommandList7) {
    let g = D3D12_GLOBAL_BARRIER {
        SyncBefore: D3D12_BARRIER_SYNC_COMPUTE_SHADING,
        SyncAfter: D3D12_BARRIER_SYNC_COMPUTE_SHADING,
        AccessBefore: D3D12_BARRIER_ACCESS_UNORDERED_ACCESS,
        AccessAfter: D3D12_BARRIER_ACCESS_UNORDERED_ACCESS | D3D12_BARRIER_ACCESS_SHADER_RESOURCE,
    };
    let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &g } };
    // SAFETY: the description lives for the call.
    unsafe { list.Barrier(&[group]) };
}

fn state(device: &ID3D12Device, root: &ID3D12RootSignature, code: &[u8]) -> ID3D12PipelineState {
    let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
        pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())),
        CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
        ..Default::default()
    };
    // SAFETY: a plain creation; the signature's count goes back down.
    unsafe {
        let made = device.CreateComputePipelineState(&desc).unwrap();
        std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
        made
    }
}

fn views(device: &ID3D12Device, count: u32) -> ID3D12DescriptorHeap {
    let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: count, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, NodeMask: 0 };
    // SAFETY: a plain creation.
    unsafe { device.CreateDescriptorHeap(&desc) }.unwrap()
}

/// Four words at b0, one buffer to write at u0, and the whole view heap: 0 a texture to read, 1 one to write.
fn signature(device: &ID3D12Device) -> ID3D12RootSignature {
    let all = [
        D3D12_ROOT_PARAMETER {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
            Anonymous: D3D12_ROOT_PARAMETER_0 { Constants: D3D12_ROOT_CONSTANTS { ShaderRegister: 0, RegisterSpace: 0, Num32BitValues: 4 } },
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        },
        D3D12_ROOT_PARAMETER {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_UAV,
            Anonymous: D3D12_ROOT_PARAMETER_0 { Descriptor: D3D12_ROOT_DESCRIPTOR { ShaderRegister: 0, RegisterSpace: 0 } },
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        },
    ];
    let desc = D3D12_ROOT_SIGNATURE_DESC { NumParameters: 2, pParameters: all.as_ptr(), Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED, ..Default::default() };
    let mut blob: Option<ID3DBlob> = None;
    // SAFETY: the description lives for the call; the blob is read while it is held.
    unsafe {
        D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None).unwrap();
        let blob = blob.unwrap();
        device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap()
    }
}

fn picture(device: &ID3D12Device) -> ID3D12Resource {
    let desc = D3D12_RESOURCE_DESC {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: 2560,
        Height: 1440,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: DXGI_FORMAT_R8G8B8A8_UNORM,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
        ..Default::default()
    };
    let mut r: Option<ID3D12Resource> = None;
    // SAFETY: a plain creation.
    unsafe {
        device.CreateCommittedResource(&D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() }, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_UNORDERED_ACCESS, None, &mut r)
    }
    .unwrap();
    r.unwrap()
}

/// A picture of 2560x1440 in groups of several sizes, by programs that do nothing, little or something.
#[test]
#[ignore = "a measurement"]
fn what_groups_cost() {
    let Some(b) = Bench::new() else { return };
    let d = &b.gpu.device;
    let (root, heap, pictures) = (signature(d), views(d, 2), [picture(d), picture(d)]);
    let written = committed(d, D3D12_HEAP_TYPE_DEFAULT, 65536, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
    // SAFETY: two views in a heap of two; the pictures stay in the layout both kinds of access may use.
    unsafe {
        let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
        let at = heap.GetCPUDescriptorHandleForHeapStart();
        d.CreateUnorderedAccessView(&pictures[0], None, None, at);
        d.CreateUnorderedAccessView(&pictures[1], None, None, D3D12_CPU_DESCRIPTOR_HANDLE { ptr: at.ptr + step });
    }
    const HEAD: &str = "cbuffer W : register(b0) { uint4 w; }; RWByteAddressBuffer o : register(u0);\nstatic RWTexture2D<float4> A = ResourceDescriptorHeap[0];\nstatic RWTexture2D<float4> B = ResourceDescriptorHeap[1];\n";
    let bodies = [
        ("nothing", "", "if (w.x) o.Store(i.x & 1023, i.y);"),
        ("nothing, an atomic never reached", "", "if (w.x) o.InterlockedAdd(0, i.y);"),
        ("nothing, waves of 32 asked for", "[WaveSize(32)]", "if (w.x) o.Store(i.x & 1023, i.y);"),
        ("nothing, the lane's number for the thread's", "", "if (w.x) o.Store(((g.x * 8 + WaveGetLaneIndex()) & 255) * 4, g.y);"),
        ("nothing, memory of the group", "", "if (w.x) { s[n & 31] = i.x; GroupMemoryBarrierWithGroupSync(); o.Store((i.x & 255) * 4, s[(n + 7) & 31]); }"),
        ("one read, one write", "", "B[i.xy] = A[i.xy] * 0.5 + 0.1;"),
        ("five reads, one write", "", "float4 c = 0; [unroll] for (int k = 0; k < 5; ++k) c += A[i.xy + int2(k, k * 3)]; B[i.xy] = c;"),
    ];
    let sizes = [(8u32, 4u32), (8, 8), (16, 8), (16, 16), (32, 16), (32, 32)];
    println!("us for 2560x1440 threads, in groups of   {}", sizes.map(|(x, y)| format!("{:>7}", format!("{x}x{y}"))).join(" "));
    for (name, attribute, body) in bodies {
        let mut row = Vec::new();
        for (x, y) in sizes {
            let source = format!("{HEAD}groupshared uint s[32];\n{attribute} [numthreads({x}, {y}, 1)] void main(uint3 i : SV_DispatchThreadID, uint3 g : SV_GroupID, uint n : SV_GroupIndex) {{ {body} }}");
            let Some(code) = compiled("cs_6_6", &source) else { return };
            let made = state(d, &root, &code);
            // SAFETY: everything named is alive until the list has run.
            let took = b.pass(
                |l| unsafe {
                    l.SetDescriptorHeaps(&[Some(heap.clone())]);
                    l.SetComputeRootSignature(&root);
                    l.SetPipelineState(&made);
                    l.SetComputeRoot32BitConstants(0, 4, [0u32; 4].as_ptr().cast(), 0);
                    l.SetComputeRootUnorderedAccessView(1, written.GetGPUVirtualAddress());
                },
                |l| unsafe { l.Dispatch(2560 / x, 1440_u32.div_ceil(y), 1) },
            );
            row.push(format!("{took:7.1}"));
        }
        println!("  {name:<43}{}", row.join(" "));
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// Programs of the game that shade what rays hit, given nothing but noughts: no bin has a ray, and each group ends at the first question. The engine
/// starts `most rays of a bin / 32` x `bins` groups of each (the greatest here were met in a frame), of which nearly all end so.
#[test]
#[ignore = "a measurement; needs the pack (`HUSTLER_TEST_PACK`)"]
fn what_groups_without_a_ray_cost() {
    let Some(b) = Bench::new() else { return };
    let d = &b.gpu.device;
    let pack = Pack::open(&real()).unwrap();
    let nought = committed(d, D3D12_HEAP_TYPE_DEFAULT, 1 << 20, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
    b.gpu.write_buffer(&nought, 0, &vec![0; 1 << 20]);
    for (hash, x, y) in [
        (0x230256e20bfd61ab_u64, 524, 218),
        (0x230256e20bfd61ab, 115, 103),
        (0x230256e20bfd61ab, 35, 52),
        (0x9a6eb0b35e956927, 997, 43),
        (0x9d4962b03185c07b, 195, 51),
        (0xe82463dae16a79ee, 47, 108),
        (0x3b9d6c2ddaae83d8, 331, 9),
        (0x230256e20bfd61ab, 1, 1),
    ] {
        let program = pack.program(hash, Stage::Compute).unwrap();
        let made = rootsig::build(&[(Stage::Compute, &program.bindings)], false).unwrap();
        // SAFETY: the bytes of a signature.
        let root: ID3D12RootSignature = unsafe { d.CreateRootSignature(0, &made.bytes) }.unwrap();
        let began = std::time::Instant::now();
        let pipeline = state(d, &root, &program.code);
        let compiled = began.elapsed();
        let heap = views(d, 1024);
        let plan = &made.plan.stages[0];
        // SAFETY: null views inside the heap; the list's calls name what lives until it has run.
        let took = unsafe {
            let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
            let (cpu, gpu) = (heap.GetCPUDescriptorHandleForHeapStart(), heap.GetGPUDescriptorHandleForHeapStart());
            let mut next = 4;
            // The four every program shares: raw buffers.
            for n in 0..4 {
                null_view(d, 11, false, D3D12_CPU_DESCRIPTOR_HANDLE { ptr: cpu.ptr + n * step });
            }
            let mut tables = Vec::new();
            for (runs, writes) in [(&plan.srvs, false), (&plan.uavs, true)] {
                for run in runs {
                    tables.push((run.param, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: gpu.ptr + (next * step) as u64 }));
                    for (n, view) in &run.views {
                        null_view(d, view.shape & 0x3f, writes, D3D12_CPU_DESCRIPTOR_HANDLE { ptr: cpu.ptr + (next + *n as usize) * step });
                    }
                    next += run.count as usize;
                }
            }
            assert!(next <= 1024 && plan.samplers.is_empty(), "{hash:016x}");
            let at = nought.GetGPUVirtualAddress();
            b.pass(
                |l| {
                    l.SetDescriptorHeaps(&[Some(heap.clone())]);
                    l.SetComputeRootSignature(&root);
                    l.SetPipelineState(&pipeline);
                    match plan.words.as_ref().map(|w| (w.at, w.count)) {
                        Some((WordsAt::Constants { param }, count)) => l.SetComputeRoot32BitConstants(param, count, [0u32; 64].as_ptr().cast(), 0),
                        Some((WordsAt::View { param }, _)) => l.SetComputeRootConstantBufferView(param, at),
                        None => {}
                    }
                    plan.cbvs.iter().map(|c| c.param).chain(plan.root_cbvs.iter().map(|c| c.param)).for_each(|p| l.SetComputeRootConstantBufferView(p, at));
                    plan.raw_srvs.iter().map(|c| c.param).chain(plan.root_srvs.iter().map(|c| c.param)).for_each(|p| l.SetComputeRootShaderResourceView(p, at));
                    plan.root_uavs.iter().for_each(|c| l.SetComputeRootUnorderedAccessView(c.param, at));
                    tables.iter().for_each(|&(p, g)| l.SetComputeRootDescriptorTable(p, g));
                    if let Some(system) = made.plan.system {
                        l.SetComputeRootDescriptorTable(system, gpu);
                    }
                },
                |l| l.Dispatch(x, y, 1),
            )
        };
        println!("  {hash:016x} {x:4} x {y:3} groups: {took:7.1} us, {:6.2} ns a group (compiled in {compiled:.1?})", took * 1000.0 / f64::from(x * y));
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// A view of nothing, of the shape the binding data names.
unsafe fn null_view(device: &ID3D12Device, shape: u8, writes: bool, at: D3D12_CPU_DESCRIPTOR_HANDLE) {
    let raw = shape == 11;
    let format = if raw { DXGI_FORMAT_R32_TYPELESS } else { DXGI_FORMAT_R32_FLOAT };
    // SAFETY: a place in the caller's heap; no resource is named.
    unsafe {
        if writes {
            let mut v = D3D12_UNORDERED_ACCESS_VIEW_DESC { Format: format, ..Default::default() };
            match shape {
                10 | 11 => {
                    v.ViewDimension = D3D12_UAV_DIMENSION_BUFFER;
                    v.Anonymous.Buffer = D3D12_BUFFER_UAV { NumElements: 4, Flags: if raw { D3D12_BUFFER_UAV_FLAG_RAW } else { D3D12_BUFFER_UAV_FLAG_NONE }, ..Default::default() };
                }
                4 => {
                    v.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE3D;
                    v.Anonymous.Texture3D = D3D12_TEX3D_UAV { WSize: 1, ..Default::default() };
                }
                7 => {
                    v.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2DARRAY;
                    v.Anonymous.Texture2DArray = D3D12_TEX2D_ARRAY_UAV { ArraySize: 1, ..Default::default() };
                }
                _ => v.ViewDimension = D3D12_UAV_DIMENSION_TEXTURE2D,
            }
            device.CreateUnorderedAccessView(None, None, Some(&v), at);
        } else {
            let mut v = D3D12_SHADER_RESOURCE_VIEW_DESC { Format: format, Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING, ..Default::default() };
            match shape {
                10 | 11 => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_BUFFER;
                    v.Anonymous.Buffer = D3D12_BUFFER_SRV { NumElements: 4, Flags: if raw { D3D12_BUFFER_SRV_FLAG_RAW } else { D3D12_BUFFER_SRV_FLAG_NONE }, ..Default::default() };
                }
                1 => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE1D;
                    v.Anonymous.Texture1D = D3D12_TEX1D_SRV { MipLevels: 1, ..Default::default() };
                }
                4 => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE3D;
                    v.Anonymous.Texture3D = D3D12_TEX3D_SRV { MipLevels: 1, ..Default::default() };
                }
                5 => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURECUBE;
                    v.Anonymous.TextureCube = D3D12_TEXCUBE_SRV { MipLevels: 1, ..Default::default() };
                }
                7 => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2DARRAY;
                    v.Anonymous.Texture2DArray = D3D12_TEX2D_ARRAY_SRV { MipLevels: 1, ArraySize: 1, ..Default::default() };
                }
                _ => {
                    v.ViewDimension = D3D12_SRV_DIMENSION_TEXTURE2D;
                    v.Anonymous.Texture2D = D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() };
                }
            }
            device.CreateShaderResourceView(None, Some(&v), at);
        }
    }
}
