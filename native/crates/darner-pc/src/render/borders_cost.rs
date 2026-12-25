//! Times for people: what a change of layout costs with nothing in front of it, what a texture costs that stays in one layout for reading and
//! writing, and what two lists cost where they meet (a measurement, not a test of anything; `docs/PC_RENDER.md`, "Barriers").
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::Win32::Graphics::Dxgi::{CreateDXGIFactory2, DXGI_CREATE_FACTORY_FLAGS, IDXGIAdapter1, IDXGIFactory4};
use windows::core::Interface;

use super::barriers_cost::{Way, some};
use super::pipelines::tests::compiled;
use super::testgpu::{Gpu, committed};

type List = ID3D12GraphicsCommandList7;

#[path = "borders_why.rs"]
mod why;

const SYNC: D3D12_BARRIER_SYNC = D3D12_BARRIER_SYNC(D3D12_BARRIER_SYNC_ALL_SHADING.0 | D3D12_BARRIER_SYNC_CLEAR_UNORDERED_ACCESS_VIEW.0);
const UAV: D3D12_BARRIER_ACCESS = D3D12_BARRIER_ACCESS_UNORDERED_ACCESS;
const SRV: D3D12_BARRIER_ACCESS = D3D12_BARRIER_ACCESS_SHADER_RESOURCE;
const ANY: D3D12_BARRIER_ACCESS = D3D12_BARRIER_ACCESS_COMMON;
const ALL: D3D12_BARRIER_SYNC = D3D12_BARRIER_SYNC_ALL;

const HOME: Way = (ALL, ANY, D3D12_BARRIER_LAYOUT_COMMON);
const WRITTEN: Way = (SYNC, UAV, D3D12_BARRIER_LAYOUT_UNORDERED_ACCESS);
/// The one layout for reading, copying and writing on this queue: by anybody, and as it is written.
const ONE: Way = (ALL, ANY, D3D12_BARRIER_LAYOUT_DIRECT_QUEUE_COMMON);
const ONE_WRITTEN: Way = (SYNC, UAV, D3D12_BARRIER_LAYOUT_DIRECT_QUEUE_COMMON);
const DIRECT_WRITTEN: Way = (SYNC, UAV, D3D12_BARRIER_LAYOUT_DIRECT_QUEUE_UNORDERED_ACCESS);
const DIRECT_READ: Way = (D3D12_BARRIER_SYNC_ALL_SHADING, SRV, D3D12_BARRIER_LAYOUT_DIRECT_QUEUE_SHADER_RESOURCE);
const DIRECT_GENERIC: Way = (ALL, ANY, D3D12_BARRIER_LAYOUT_DIRECT_QUEUE_GENERIC_READ);
const READ: Way = (D3D12_BARRIER_SYNC_ALL_SHADING, SRV, D3D12_BARRIER_LAYOUT_SHADER_RESOURCE);
const TARGET: Way = (D3D12_BARRIER_SYNC_RENDER_TARGET, D3D12_BARRIER_ACCESS_RENDER_TARGET, D3D12_BARRIER_LAYOUT_RENDER_TARGET);
const DEPTH: Way = (D3D12_BARRIER_SYNC_DEPTH_STENCIL, D3D12_BARRIER_ACCESS_DEPTH_STENCIL_WRITE, D3D12_BARRIER_LAYOUT_DEPTH_STENCIL_WRITE);

const PROGRAMS: &str = "
struct Which { uint a, b; float c; uint d; }; ConstantBuffer<Which> k : register(b0); RWStructuredBuffer<uint> o : register(u0);
[numthreads(8, 8, 1)] void small(uint3 i : SV_DispatchThreadID) { o[(i.x + i.y * 64) & 4095] = i.x * 3 + i.y; }
float4 colour(float2 at) { return float4(at * 0.0007, sin(at.x * 0.01 + k.c), 1); }
[numthreads(8, 8, 1)] void writes(uint3 i : SV_DispatchThreadID) { RWTexture2D<float4> t = ResourceDescriptorHeap[k.a]; t[i.xy] = colour(i.xy); }
[numthreads(8, 8, 1)] void reads(uint3 i : SV_DispatchThreadID) {
    Texture2D<float4> t = ResourceDescriptorHeap[k.b]; float4 s = 0;
    for (uint n = 0; n < 12; n++) s += t[(i.xy + uint2(n * 7, n * 5)) % uint2(2560, 1440)];
    if (dot(s, 1) == 12345.678) o[i.x & 4095] = 1;
}
float4 corner(uint n : SV_VertexID) : SV_Position { return float4(n == 1 ? 3 : -1, n == 2 ? 3 : -1, 0.25 + 0.5 * k.c, 1); }
float4 paint(float4 at : SV_Position) : SV_Target { return colour(at.xy); }
float4 many(uint n : SV_VertexID, uint i : SV_InstanceID) : SV_Position {
    float2 at = float2(n / 3 % 64 + (n % 3 == 1), n / 192 + (n % 3 == 2)) / 64; uint v = n; [loop] for (uint a = 0; a < k.a; a++) v = v * 1664525 + 1013904223;
    return float4(((i + k.d) % 8 + at.x) / 4 - 1, ((i + k.d) / 8 % 8 + at.y) / 4 - 1, 0.25 + 0.5 * k.c + (v == 7 ? 1 : 0), 1);
}
float4 shade(float4 at : SV_Position) : SV_Target { float4 c = colour(at.xy); [loop] for (uint a = 0; a < k.b; a++) c = c * 1.0001 + 0.0001; return c; }
";

/// Everything the measurements use.
struct Bench {
    gpu: Gpu,
    root: ID3D12RootSignature,
    /// Small, writing a texture, reading one.
    small: ID3D12PipelineState,
    writes: ID3D12PipelineState,
    reads: ID3D12PipelineState,
    /// Into a target, into depth.
    paints: ID3D12PipelineState,
    deepens: ID3D12PipelineState,
    /// Many small triangles into a target.
    crowds: ID3D12PipelineState,
    heap: ID3D12DescriptorHeap,
    rtv: D3D12_CPU_DESCRIPTOR_HANDLE,
    dsv: D3D12_CPU_DESCRIPTOR_HANDLE,
    _heaps: [ID3D12DescriptorHeap; 2],
    buffer: ID3D12Resource,
    written: ID3D12Resource,
    target: ID3D12Resource,
    depth: ID3D12Resource,
    tiny: Vec<ID3D12Resource>,
    queries: ID3D12QueryHeap,
    times: ID3D12Resource,
    rate: f64,
}

fn made(device: &ID3D12Device, [w, h]: [u32; 2], format: DXGI_FORMAT, flags: D3D12_RESOURCE_FLAGS) -> ID3D12Resource {
    let desc = D3D12_RESOURCE_DESC1 {
        Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
        Width: w.into(),
        Height: h,
        DepthOrArraySize: 1,
        MipLevels: 1,
        Format: format,
        SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
        Flags: flags,
        ..Default::default()
    };
    let mut r: Option<ID3D12Resource> = None;
    let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
    let device: ID3D12Device10 = device.cast().unwrap();
    // SAFETY: a plain creation.
    unsafe { device.CreateCommittedResource3(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_BARRIER_LAYOUT_COMMON, None, None, None, &mut r) }.unwrap();
    r.unwrap()
}

/// Says which card the numbers are of. They are about NVIDIA's driver: with that card gone Windows gives the next one without a word, and what comes
/// out then says nothing about it (it happened: the graphics part of the processor, a hundred times slower).
fn only_on_nvidias(device: &ID3D12Device) {
    // SAFETY: plain queries.
    let said = unsafe {
        let factory: IDXGIFactory4 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0)).expect("a factory");
        let adapter: IDXGIAdapter1 = factory.EnumAdapterByLuid(device.GetAdapterLuid()).expect("the device's card");
        adapter.GetDesc1().expect("what the card is")
    };
    let name = String::from_utf16_lossy(&said.Description);
    let name = name.trim_end_matches('\0');
    assert_eq!(said.VendorId, super::driver_profile::NVIDIA, "a measurement for NVIDIA's cards, and Windows gave {name}");
    println!("on {name}:");
}

impl Bench {
    fn new() -> Option<Bench> {
        let gpu = Gpu::get()?;
        only_on_nvidias(&gpu.device);
        let d = &gpu.device;
        let code = |profile: &str, name: &str| compiled(profile, &PROGRAMS.replace(&format!(" {name}("), " main("));
        let (small, writes, reads) = (code("cs_6_6", "small")?, code("cs_6_6", "writes")?, code("cs_6_6", "reads")?);
        let (corner, paint) = (code("vs_6_6", "corner")?, code("ps_6_6", "paint")?);
        let (many, shade) = (code("vs_6_6", "many")?, code("ps_6_6", "shade")?);
        // SAFETY: plain creations with descriptions that live for each call.
        unsafe {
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
            let desc = D3D12_ROOT_SIGNATURE_DESC {
                NumParameters: 2,
                pParameters: all.as_ptr(),
                Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED,
                ..Default::default()
            };
            let mut blob: Option<ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None).unwrap();
            let blob = blob.unwrap();
            let root: ID3D12RootSignature = d.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap();
            let of = |code: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() };
            let compute = |code: &[u8]| -> ID3D12PipelineState {
                let mut desc =
                    D3D12_COMPUTE_PIPELINE_STATE_DESC { pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())), CS: of(code), ..Default::default() };
                let state = d.CreateComputePipelineState(&desc).unwrap();
                std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
                state
            };
            let drawn = |corners: &[u8], pixels: Option<&[u8]>| -> ID3D12PipelineState {
                let mut desc = D3D12_GRAPHICS_PIPELINE_STATE_DESC {
                    pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())),
                    VS: of(corners),
                    SampleMask: u32::MAX,
                    PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    RasterizerState: D3D12_RASTERIZER_DESC { FillMode: D3D12_FILL_MODE_SOLID, CullMode: D3D12_CULL_MODE_NONE, ..Default::default() },
                    ..Default::default()
                };
                desc.BlendState.RenderTarget[0].RenderTargetWriteMask = 15;
                if let Some(pixels) = pixels {
                    (desc.PS, desc.NumRenderTargets, desc.RTVFormats[0]) = (of(pixels), 1, DXGI_FORMAT_R16G16B16A16_FLOAT);
                } else {
                    desc.DSVFormat = DXGI_FORMAT_D32_FLOAT;
                    desc.DepthStencilState = D3D12_DEPTH_STENCIL_DESC {
                        DepthEnable: true.into(),
                        DepthWriteMask: D3D12_DEPTH_WRITE_MASK_ALL,
                        DepthFunc: D3D12_COMPARISON_FUNC_ALWAYS,
                        ..Default::default()
                    };
                }
                let state = d.CreateGraphicsPipelineState(&desc).unwrap();
                std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
                state
            };
            let heap = |kind, n, flags| -> ID3D12DescriptorHeap {
                d.CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: n, Flags: flags, NodeMask: 0 }).unwrap()
            };
            let views = heap(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, 4, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE);
            let (rtvs, dsvs) = (
                heap(D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 1, D3D12_DESCRIPTOR_HEAP_FLAG_NONE),
                heap(D3D12_DESCRIPTOR_HEAP_TYPE_DSV, 1, D3D12_DESCRIPTOR_HEAP_FLAG_NONE),
            );
            let whole = [2560, 1440];
            let written = made(d, whole, DXGI_FORMAT_R16G16B16A16_FLOAT, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
            let target = made(d, whole, DXGI_FORMAT_R16G16B16A16_FLOAT, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET);
            let depth = made(d, whole, DXGI_FORMAT_R32_TYPELESS, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL);
            // 0: written by shaders; 1 to 3: read by them.
            let (first, step) = (views.GetCPUDescriptorHandleForHeapStart().ptr, d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize);
            let at = |n: usize| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: first + n * step };
            d.CreateUnorderedAccessView(&written, None, None, at(0));
            d.CreateShaderResourceView(&written, None, at(1));
            d.CreateShaderResourceView(&target, None, at(2));
            let seen = D3D12_SHADER_RESOURCE_VIEW_DESC {
                Format: DXGI_FORMAT_R32_FLOAT,
                ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
                Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
                Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
            };
            d.CreateShaderResourceView(&depth, Some(&seen), at(3));
            let (rtv, dsv) = (rtvs.GetCPUDescriptorHandleForHeapStart(), dsvs.GetCPUDescriptorHandleForHeapStart());
            d.CreateRenderTargetView(&target, None, rtv);
            let deep = D3D12_DEPTH_STENCIL_VIEW_DESC { Format: DXGI_FORMAT_D32_FLOAT, ViewDimension: D3D12_DSV_DIMENSION_TEXTURE2D, ..Default::default() };
            d.CreateDepthStencilView(&depth, Some(&deep), dsv);
            let mut queries: Option<ID3D12QueryHeap> = None;
            d.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 }, &mut queries).unwrap();
            let tiny = (0..32).map(|_| made(d, [64, 64], DXGI_FORMAT_R8G8B8A8_UNORM, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS)).collect();
            Some(Bench {
                small: compute(&small),
                writes: compute(&writes),
                reads: compute(&reads),
                paints: drawn(&corner, Some(&paint)),
                crowds: drawn(&many, Some(&shade)),
                deepens: drawn(&corner, None),
                buffer: committed(d, D3D12_HEAP_TYPE_DEFAULT, 65536, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS),
                times: committed(d, D3D12_HEAP_TYPE_DEFAULT, 16, D3D12_RESOURCE_FLAG_NONE),
                rate: gpu.queue.GetTimestampFrequency().unwrap() as f64,
                queries: queries.unwrap(),
                heap: views,
                _heaps: [rtvs, dsvs],
                rtv,
                dsv,
                root,
                written,
                target,
                depth,
                tiny,
                gpu,
            })
        }
    }

    fn set(&self, l: &List) {
        // SAFETY: a list of ours; what is set lives as long as `self`.
        unsafe {
            l.SetDescriptorHeaps(&[Some(self.heap.clone())]);
            l.SetComputeRootSignature(&self.root);
            l.SetGraphicsRootSignature(&self.root);
            l.SetComputeRootUnorderedAccessView(1, self.buffer.GetGPUVirtualAddress());
            l.SetGraphicsRootUnorderedAccessView(1, self.buffer.GetGPUVirtualAddress());
            l.SetPipelineState(&self.small);
            l.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            l.RSSetViewports(&[D3D12_VIEWPORT { TopLeftX: 0.0, TopLeftY: 0.0, Width: 2560.0, Height: 1440.0, MinDepth: 0.0, MaxDepth: 1.0 }]);
            l.RSSetScissorRects(&[windows::Win32::Foundation::RECT { left: 0, top: 0, right: 2560, bottom: 1440 }]);
        }
    }

    fn values(&self, l: &List, view: u32, n: u32) {
        let words = [0, view, (n as f32 * 0.37).fract().to_bits(), 0];
        // SAFETY: four words, as the signature says.
        unsafe {
            l.SetComputeRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
            l.SetGraphicsRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
        }
    }

    /// Microseconds between the two stamps of the run just done.
    fn took(&self) -> f64 {
        let t: Vec<u64> = self.gpu.read_buffer(&self.times, 0, 16).chunks(8).map(|b| u64::from_le_bytes(b.try_into().unwrap())).collect();
        t[1].saturating_sub(t[0]) as f64 / self.rate * 1e6
    }

    fn stamp(&self, l: &List, n: u32) {
        // SAFETY: a list of ours, queries of ours.
        unsafe {
            l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, n);
            if n == 1 {
                l.ResolveQueryData(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &self.times, 0);
            }
        }
    }

    /// The least of several runs, in microseconds for each of `each`.
    fn least(&self, each: u32, before: impl Fn(&List), f: impl Fn(&List, u32), after: impl Fn(&List)) -> f64 {
        let mut least = f64::MAX;
        for _ in 0..9 {
            self.gpu.run(|l| {
                self.set(l);
                before(l);
                wait(l);
                self.stamp(l, 0);
                (0..each).for_each(|n| f(l, n));
                wait(l);
                self.stamp(l, 1);
                after(l);
            });
            least = least.min(self.took() / f64::from(each));
        }
        least
    }
}

/// The barrier for everything.
fn wait(l: &List) {
    let g = D3D12_GLOBAL_BARRIER { SyncBefore: ALL, SyncAfter: ALL, AccessBefore: ANY, AccessAfter: ANY };
    let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &g } };
    // SAFETY: the description lives for the call.
    unsafe { l.Barrier(&[group]) };
}

#[test]
#[ignore = "a measurement"]
fn what_a_change_costs_with_nothing_in_front() {
    let Some(b) = Bench::new() else { return };
    const EACH: u32 = 1000;
    println!("microseconds for one change, there and back again {EACH} times with nothing between:");
    println!("  {:7.3}  a barrier for everything", b.least(EACH, |_| (), |l, _| wait(l), |_| ()));
    let big = [("written by shaders", std::slice::from_ref(&b.written), WRITTEN), ("a target", std::slice::from_ref(&b.target), TARGET), ("depth", std::slice::from_ref(&b.depth), DEPTH)];
    let change = |of: &[ID3D12Resource], from: Way, to: Way, global: bool| {
        b.least(
            EACH,
            |l| if from.2 != HOME.2 { some(l, HOME, from, of, false) },
            |l, _| {
                some(l, from, to, of, global);
                some(l, to, from, of, global);
            },
            |l| if from.2 != HOME.2 { some(l, from, HOME, of, false) },
        ) / 2.0
    };
    for (name, of, there) in big {
        println!("  {:7.3}  {name}, 2560x1440, from home (ours today)", change(of, HOME, there, false));
        println!("  {:7.3}  {name}, 2560x1440, from home, with the barrier for everything", change(of, HOME, there, true));
        println!("  {:7.3}  {name}, 2560x1440, from the direct queue's common", change(of, ONE, there, false));
        println!("  {:7.3}  {name}, 2560x1440, from the direct queue's generic read", change(of, DIRECT_GENERIC, there, false));
        println!("  {:7.3}  {name}, 2560x1440, from read by shaders", change(of, READ, there, false));
        println!("  {:7.3}  {name}, 2560x1440, home and the direct queue's common", change(of, HOME, ONE, false));
    }
    let of = std::slice::from_ref(&b.written);
    println!("  {:7.3}  written by shaders, the direct queue's two", change(of, DIRECT_READ, DIRECT_WRITTEN, false));
    println!("  {:7.3}  written by shaders, one layout, two uses, a texture's barrier", change(of, ONE, ONE_WRITTEN, false));
    let one = &b.tiny[..1];
    println!("  {:7.3}  a texture of 64x64 written by shaders, from home", change(one, HOME, WRITTEN, false));
    for n in [2, 8, 32] {
        println!("  {:7.3}  {n} of those in one call, each", change(&b.tiny[..n], HOME, WRITTEN, false) / n as f64);
        let apart = b.least(
            EACH / 10,
            |_| (),
            |l, _| {
                b.tiny[..n].iter().for_each(|t| some(l, HOME, WRITTEN, std::slice::from_ref(t), false));
                b.tiny[..n].iter().for_each(|t| some(l, WRITTEN, HOME, std::slice::from_ref(t), false));
            },
            |_| (),
        );
        println!("  {:7.3}  {n} of those in {n} calls, each", apart / 2.0 / n as f64);
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// Written, then read, both by everything on the card: what the layouts make of the texture's compression shows in the sum.
#[test]
#[ignore = "a measurement"]
fn what_one_layout_costs_who_reads_and_writes() {
    let Some(b) = Bench::new() else { return };
    const EACH: u32 = 40;
    // SAFETY: calls into lists of ours, with what `b` holds.
    let write = |l: &List, n| unsafe {
        b.values(l, 1, n);
        l.SetPipelineState(&b.writes);
        l.Dispatch(320, 180, 1);
    };
    let paint = |l: &List, n| unsafe {
        b.values(l, 2, n);
        l.OMSetRenderTargets(1, Some(&b.rtv), false, None);
        l.SetPipelineState(&b.paints);
        l.DrawInstanced(3, 1, 0, 0);
    };
    let deepen = |l: &List, n| unsafe {
        b.values(l, 3, n);
        l.OMSetRenderTargets(0, None, false, Some(&b.dsv));
        l.ClearDepthStencilView(b.dsv, D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
        l.SetPipelineState(&b.deepens);
        l.DrawInstanced(3, 1, 0, 0);
    };
    let read = |l: &List, view, n| unsafe {
        b.values(l, view, n);
        l.SetPipelineState(&b.reads);
        l.Dispatch(320, 180, 1);
    };
    println!("microseconds for a 2560x1440 texture (a round of writing it whole and reading 12 texels for each; only written; only read):");
    let kinds: [(&str, &ID3D12Resource, u32, &dyn Fn(&List, u32), &[(&str, Way, Way)]); 3] = [
        (
            "written by shaders",
            &b.written,
            1,
            &write,
            &[
                ("home, written (ours today)", HOME, WRITTEN),
                ("the direct queue's common for both", ONE, ONE_WRITTEN),
                ("the direct queue's common, written", ONE, WRITTEN),
                ("read by shaders, written", READ, WRITTEN),
                ("the direct queue's two", DIRECT_READ, DIRECT_WRITTEN),
            ],
        ),
        (
            "a target",
            &b.target,
            2,
            &paint,
            &[
                ("home (ours today)", HOME, TARGET),
                ("the direct queue's common", ONE, TARGET),
                ("the direct queue's generic read", DIRECT_GENERIC, TARGET),
                ("read by shaders", READ, TARGET),
            ],
        ),
        (
            "depth",
            &b.depth,
            3,
            &deepen,
            &[
                ("home (ours today)", HOME, DEPTH),
                ("the direct queue's common", ONE, DEPTH),
                ("the direct queue's generic read", DIRECT_GENERIC, DEPTH),
                ("read by shaders", READ, DEPTH),
            ],
        ),
    ];
    for (name, texture, view, fill, ways) in kinds {
        let of = std::slice::from_ref(texture);
        // (Twice around, so that what the card's clock does over time shows.)
        for turn in 0..2 {
            for (how, at_rest, written) in ways {
                let lay = |l: &List| if at_rest.2 != HOME.2 { some(l, HOME, *at_rest, of, true) };
                let back = |l: &List| if at_rest.2 != HOME.2 { some(l, *at_rest, HOME, of, true) };
                // (A barrier of memory in front of each in every way: they differ in the layouts alone.)
                let to = |l: &List, a: Way, c: Way| if a.2 == c.2 { wait(l) } else { some(l, a, c, of, true) };
                let round = b.least(
                    EACH,
                    lay,
                    |l, n| {
                        to(l, *at_rest, *written);
                        fill(l, n);
                        to(l, *written, *at_rest);
                        read(l, view, n);
                    },
                    back,
                );
                let only_written = b.least(
                    EACH,
                    |l| {
                        lay(l);
                        to(l, *at_rest, *written);
                    },
                    |l, n| {
                        wait(l);
                        fill(l, n);
                    },
                    |l| {
                        to(l, *written, *at_rest);
                        back(l);
                    },
                );
                let only_read = b.least(
                    EACH,
                    |l| {
                        lay(l);
                        to(l, *at_rest, *written);
                        fill(l, 1);
                        to(l, *written, *at_rest);
                    },
                    |l, n| {
                        wait(l);
                        read(l, view, n);
                    },
                    back,
                );
                println!("  {round:8.2} {only_written:8.2} {only_read:8.2}  {name}, {how}{}", if turn == 0 { "" } else { ", again" });
            }
        }
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// Many lists in one call, as the engine's threads hand them in.
#[test]
#[ignore = "a measurement"]
fn what_lists_cost_where_they_meet() {
    let Some(b) = Bench::new() else { return };
    const LISTS: u32 = 120;
    let of = &b.tiny[..10];
    #[derive(Clone, Copy, PartialEq)]
    enum Border {
        /// The next list needs nothing of the one before (nothing stands between them: a measure, not a way).
        Bare,
        End,
        Both,
        /// Ten textures go home and leave it again, with both barriers for everything (ours today); with the one at the beginning.
        Changes,
        ChangesOnce,
    }
    for (what, groups, inside) in [("one small dispatch", [1, 1], 1u32), ("ten small dispatches, each behind a barrier", [1, 1], 10), ("ten of 64x64 groups", [64, 64], 10)] {
        println!("microseconds for each of {LISTS} lists of {what} (the card; the call that sends them; writing them down):");
        for (name, border) in [
            ("nothing between lists", Border::Bare),
            ("one barrier for everything", Border::End),
            ("two, one at each end", Border::Both),
            ("two, and ten textures home and back (ours today)", Border::Changes),
            ("one, and ten textures home and back", Border::ChangesOnce),
        ] {
            let (mut least, mut sent, mut told) = (f64::MAX, f64::MAX, f64::MAX);
            for _ in 0..9 {
                // SAFETY: lists of our own, run to their end before they go.
                unsafe {
                    let began = std::time::Instant::now();
                    let lists: Vec<(ID3D12CommandAllocator, List)> = (0..LISTS)
                        .map(|n| {
                            let d = &b.gpu.device;
                            let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                            let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).unwrap();
                            let l: List = l.cast().unwrap();
                            b.set(&l);
                            if n == 0 {
                                wait(&l);
                                b.stamp(&l, 0);
                            }
                            match border {
                                Border::Both => wait(&l),
                                Border::Changes => some(&l, HOME, WRITTEN, of, true),
                                Border::ChangesOnce => some(&l, HOME, WRITTEN, of, false),
                                _ => {}
                            }
                            for i in 0..inside {
                                if i != 0 {
                                    wait(&l);
                                }
                                l.Dispatch(groups[0], groups[1], 1);
                            }
                            match border {
                                Border::Both | Border::End => wait(&l),
                                Border::Changes | Border::ChangesOnce => some(&l, WRITTEN, HOME, of, true),
                                Border::Bare => {}
                            }
                            if n == LISTS - 1 {
                                wait(&l);
                                b.stamp(&l, 1);
                            }
                            l.Close().unwrap();
                            (a, l)
                        })
                        .collect();
                    told = told.min(began.elapsed().as_secs_f64() * 1e6);
                    let all: Vec<Option<ID3D12CommandList>> = lists.iter().map(|(_, l)| Some(l.cast().unwrap())).collect();
                    let began = std::time::Instant::now();
                    b.gpu.queue.ExecuteCommandLists(&all);
                    sent = sent.min(began.elapsed().as_secs_f64() * 1e6);
                    let fence: ID3D12Fence = b.gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                    b.gpu.queue.Signal(&fence, 1).unwrap();
                    fence.SetEventOnCompletion(1, Default::default()).unwrap();
                }
                least = least.min(b.took());
            }
            let of = |v: f64| v / f64::from(LISTS);
            println!("  {:7.2} {:7.2} {:7.2}  {name}", of(least), of(sent), of(told));
        }
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// The same dispatches, a barrier between each two, in as many lists as the engine makes of a frame, sent in as many calls, and in one; and with what the
/// card's clock ([`super::clock`]) writes at the end of each list: whether the time it finds between lists is there without it.
#[test]
#[ignore = "a measurement"]
fn what_a_frame_in_one_list_would_gain() {
    let Some(b) = Bench::new() else { return };
    const WORK: u32 = 1792;
    // SAFETY: plain creations.
    let (heap, answers) = unsafe {
        let mut heap: Option<ID3D12QueryHeap> = None;
        let of = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 4096, NodeMask: 0 };
        b.gpu.device.CreateQueryHeap(&of, &mut heap).unwrap();
        (heap.unwrap(), committed(&b.gpu.device, D3D12_HEAP_TYPE_READBACK, 4096 * 8, D3D12_RESOURCE_FLAG_NONE))
    };
    for groups in [1u32, 32, 128] {
        println!("milliseconds on the card for {WORK} dispatches of {groups}x{groups} groups, a barrier between each two:");
        for (name, lists, calls, clocked) in [("112 lists in 5 calls", 112u32, 5usize, false), ("112 lists in one call", 112, 1, false), ("16 lists in 5 calls", 16, 5, false), ("one list", 1, 1, false), ("112 lists in 5 calls, with the clock", 112, 5, true)] {
            let mut least = f64::MAX;
            for _ in 0..9 {
                // SAFETY: lists of our own, run to their end before they go.
                unsafe {
                    let all: Vec<(ID3D12CommandAllocator, List)> = (0..lists)
                        .map(|n| {
                            let d = &b.gpu.device;
                            let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                            let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).unwrap();
                            let l: List = l.cast().unwrap();
                            b.set(&l);
                            if n == 0 {
                                wait(&l);
                                b.stamp(&l, 0);
                            }
                            if clocked {
                                l.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, n * 2);
                            }
                            for _ in 0..WORK / lists {
                                l.Dispatch(groups, groups, 1);
                                wait(&l);
                            }
                            if clocked {
                                l.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, n * 2 + 1);
                                l.ResolveQueryData(&heap, D3D12_QUERY_TYPE_TIMESTAMP, n * 2, 2, &answers, u64::from(n) * 16);
                            }
                            if n == lists - 1 {
                                b.stamp(&l, 1);
                            }
                            l.Close().unwrap();
                            (a, l)
                        })
                        .collect();
                    let sent: Vec<Option<ID3D12CommandList>> = all.iter().map(|(_, l)| Some(l.cast().unwrap())).collect();
                    sent.chunks(sent.len().div_ceil(calls)).for_each(|some| b.gpu.queue.ExecuteCommandLists(some));
                    let fence: ID3D12Fence = b.gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                    b.gpu.queue.Signal(&fence, 1).unwrap();
                    fence.SetEventOnCompletion(1, Default::default()).unwrap();
                }
                least = least.min(b.took());
            }
            println!("  {:7.3}  {name}", least / 1000.0);
        }
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// One pass drawn by several lists in a row, as the engine's threads record it; and passes that follow each other.
#[test]
#[ignore = "a measurement"]
fn what_a_border_costs_inside_a_pass() {
    let Some(b) = Bench::new() else { return };
    let of = std::slice::from_ref(&b.target);
    // SAFETY: calls into lists of ours, with what `b` holds.
    let draws = |l: &List, how_many: u32, vertices: u32, pixels: u32, from: u32| unsafe {
        l.OMSetRenderTargets(1, Some(&b.rtv), false, None);
        l.SetPipelineState(&b.crowds);
        for n in 0..how_many {
            let words = [vertices, pixels, 0, from + n];
            l.SetGraphicsRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
            l.DrawInstanced(64 * 64 * 3, 1, 0, 0);
        }
    };
    const LISTS: u32 = 12;
    println!("microseconds for each of {LISTS} lists of one pass (home and back with the barriers for everything, ours today; the barrier for everything alone; nothing between):");
    for (what, vertices, pixels) in [("light", 4, 4), ("heavy vertices", 200, 4), ("heavy pixels", 4, 400), ("both heavy", 200, 400)] {
        for how_many in [4, 40, 200] {
            let mut leasts = [f64::MAX; 3];
            for _ in 0..9 {
                for (way, least) in leasts.iter_mut().enumerate() {
                    // SAFETY: lists of our own, run to their end before they go.
                    unsafe {
                        let lists: Vec<(ID3D12CommandAllocator, List)> = (0..LISTS)
                            .map(|n| {
                                let d = &b.gpu.device;
                                let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                                let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).unwrap();
                                let l: List = l.cast().unwrap();
                                b.set(&l);
                                if n == 0 {
                                    wait(&l);
                                    b.stamp(&l, 0);
                                }
                                if way == 1 && n != 0 {
                                    wait(&l);
                                }
                                if way == 0 || n == 0 {
                                    some(&l, HOME, TARGET, of, true);
                                }
                                draws(&l, how_many, vertices, pixels, n * how_many);
                                if way == 0 || n == LISTS - 1 {
                                    some(&l, TARGET, HOME, of, true);
                                }
                                if n == LISTS - 1 {
                                    b.stamp(&l, 1);
                                }
                                l.Close().unwrap();
                                (a, l)
                            })
                            .collect();
                        let all: Vec<Option<ID3D12CommandList>> = lists.iter().map(|(_, l)| Some(l.cast().unwrap())).collect();
                        b.gpu.queue.ExecuteCommandLists(&all);
                        let fence: ID3D12Fence = b.gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                        b.gpu.queue.Signal(&fence, 1).unwrap();
                        fence.SetEventOnCompletion(1, Default::default()).unwrap();
                    }
                    *least = least.min(b.took() / f64::from(LISTS));
                }
            }
            println!("  {:8.2} {:8.2} {:8.2}  {how_many} draws of 4096 triangles, {what}", leasts[0], leasts[1], leasts[2]);
        }
    }
    println!("microseconds for a pass and the next, which reads nothing of it, by what the barrier between them says:");
    let g = |from: Way, to: Way| move |l: &List| {
        let g = D3D12_GLOBAL_BARRIER { SyncBefore: from.0, SyncAfter: to.0, AccessBefore: from.1, AccessAfter: to.1 };
        let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &g } };
        // SAFETY: the description lives for the call.
        unsafe { l.Barrier(&[group]) };
    };
    let pixels: Way = (D3D12_BARRIER_SYNC_PIXEL_SHADING, SRV, HOME.2);
    let shading: Way = (D3D12_BARRIER_SYNC_ALL_SHADING, SRV, HOME.2);
    let compute: Way = (D3D12_BARRIER_SYNC_COMPUTE_SHADING, UAV, HOME.2);
    let ways: [(&str, Box<dyn Fn(&List)>); 8] = [
        ("everything for everything (ours today)", Box::new(wait)),
        ("nothing", Box::new(|_: &List| ())),
        ("targets for everything", Box::new(g((TARGET.0, TARGET.1, HOME.2), HOME))),
        ("targets for all shading", Box::new(g(TARGET, shading))),
        ("targets for pixels", Box::new(g(TARGET, pixels))),
        ("compute writes for everything", Box::new(g(compute, HOME))),
        ("compute writes for compute", Box::new(g(compute, compute))),
        ("compute writes for pixels", Box::new(g(compute, pixels))),
    ];
    // SAFETY: as above.
    let small = |l: &List, groups: u32| unsafe {
        b.values(l, 0, 1);
        l.SetPipelineState(&b.small);
        l.Dispatch(groups, groups, 1);
    };
    for (what, kind) in [("draws, then draws", 0), ("draws, then dispatches with the barrier between each two", 1), ("dispatches, then draws", 2)] {
        for (name, way) in &ways {
            let took = b.least(
                20,
                |l| some(l, HOME, TARGET, of, true),
                |l, n| match kind {
                    0 => {
                        draws(l, 20, 200, 200, n * 20);
                        way(l);
                    }
                    1 => {
                        draws(l, 20, 200, 200, n * 20);
                        wait(l);
                        for _ in 0..10 {
                            small(l, 16);
                            way(l);
                        }
                    }
                    _ => {
                        small(l, 128);
                        way(l);
                        draws(l, 20, 200, 200, n * 20);
                    }
                },
                |l| some(l, TARGET, HOME, of, true),
            );
            println!("  {took:8.2}  {what}: {name}");
        }
    }
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}
