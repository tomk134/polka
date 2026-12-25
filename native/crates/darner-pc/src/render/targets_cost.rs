//! Times for people: what the way a target is made costs those who draw into it and read it (a measurement, not a test of anything).
//!
//! The game's scene has six colours of four bytes and a depth with a stencil, 2560x1440. Shaders may write each (the engine asks for it), each has
//! the whole family of its format to be seen as, and none is told its clear colour. Cards keep colours packed, and each of the three could stop that.
//! (On an RTX 5070 Ti none of them does: all seven ways are alike within one in a hundred to draw into, and within two microseconds to clear and read.)
use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::draw_cost::Watch;
use super::pipelines::Stream;
use super::pipelines::tests::compiled;
use super::testgpu::{Gpu, committed};

const SIZE: [u32; 2] = [2560, 1440];
const TARGETS: usize = 6;
const TIMES: usize = 9;

/// Triangles of 32x32 pixels' cells, over the whole screen, each layer nearer than the one before.
const VERTEX: &str = "
struct V { float4 at : SV_Position; nointerpolation uint cell : CELL; float2 uv : UV; };
V main(uint v : SV_VertexID, uint layer : SV_InstanceID) {
    uint cell = v / 6, c = v % 6;
    float2 corner = float2(c == 1 || c == 2 || c == 4, c == 2 || c == 4 || c == 5);
    float2 at = (float2(cell % 80, cell / 80) + corner) / float2(80, 45);
    V o; o.at = float4(at.x * 2 - 1, 1 - at.y * 2, 0.1 + 0.2 * layer, 1); o.cell = cell * 7 + layer; o.uv = at * 60; return o;
}";
/// Colours as a scene's: even over a surface, with a grain in some of them.
const PIXEL: &str = "
struct V { float4 at : SV_Position; nointerpolation uint cell : CELL; float2 uv : UV; };
struct O { float4 t[6] : SV_Target; };
O main(V i) {
    O o;
    float4 even = float4((i.cell * 13) & 255, (i.cell * 57) & 255, (i.cell * 101) & 255, 255) / 255;
    float grain = frac(sin(dot(floor(i.at.xy), float2(12.9898, 78.233))) * 43758.5);
    o.t[0] = even; o.t[1] = even.yzxw; o.t[2] = even * (0.9 + 0.1 * grain); o.t[3] = float4(frac(i.uv), 0, 1);
    o.t[4] = even.zxyw * (0.7 + 0.3 * grain); o.t[5] = 0;
    return o;
}";
const READ: &str = "
Texture2D<float4> t[6] : register(t0);
RWByteAddressBuffer o : register(u0);
[numthreads(8, 8, 1)] void main(uint2 p : SV_DispatchThreadID) {
    float4 s = 0;
    for (uint n = 0; n < 6; n++) s += t[n][p];
    if (dot(s, 1) == -1) o.Store(0, 1);
}";

/// How the targets are made.
#[derive(Clone, Copy)]
struct Way {
    name: &'static str,
    written: bool,
    casts: bool,
    typeless: bool,
    told: bool,
}

struct Set {
    colours: Vec<ID3D12Resource>,
    /// (Kept for the view of it.)
    _depth: ID3D12Resource,
    rtv: ID3D12DescriptorHeap,
    dsv: ID3D12DescriptorHeap,
    srv: ID3D12DescriptorHeap,
    step: usize,
}

fn made(device: &ID3D12Device10, way: Way) -> Set {
    let texture = |format, flags, casts: &[DXGI_FORMAT], layout, clear: Option<&D3D12_CLEAR_VALUE>| {
        let desc = D3D12_RESOURCE_DESC1 {
            Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
            Width: SIZE[0].into(),
            Height: SIZE[1],
            DepthOrArraySize: 1,
            MipLevels: 1,
            Format: format,
            SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
            Flags: flags,
            ..Default::default()
        };
        let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
        let mut r: Option<ID3D12Resource> = None;
        // SAFETY: a plain creation; the descriptions and the list live for the call.
        unsafe {
            device
                .CreateCommittedResource3(&heap, D3D12_HEAP_FLAG_NONE, &desc, layout, clear.map(|c| c as *const _), None, (!casts.is_empty()).then_some(casts), &mut r)
                .expect("a texture")
        };
        r.expect("a texture")
    };
    let family = [DXGI_FORMAT_R8G8B8A8_UNORM_SRGB, DXGI_FORMAT_R8G8B8A8_UINT, DXGI_FORMAT_R8G8B8A8_SNORM, DXGI_FORMAT_R8G8B8A8_SINT];
    let flags = D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET | if way.written { D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS } else { D3D12_RESOURCE_FLAG_NONE };
    let clear = D3D12_CLEAR_VALUE { Format: DXGI_FORMAT_R8G8B8A8_UNORM, ..Default::default() };
    let colours: Vec<_> = (0..TARGETS)
        .map(|_| {
            let format = if way.typeless { DXGI_FORMAT_R8G8B8A8_TYPELESS } else { DXGI_FORMAT_R8G8B8A8_UNORM };
            texture(format, flags, if way.casts { &family } else { &[] }, D3D12_BARRIER_LAYOUT_RENDER_TARGET, way.told.then_some(&clear))
        })
        .collect();
    let far = D3D12_CLEAR_VALUE { Format: DXGI_FORMAT_D32_FLOAT_S8X24_UINT, ..Default::default() };
    let depth = texture(
        if way.told { DXGI_FORMAT_D32_FLOAT_S8X24_UINT } else { DXGI_FORMAT_R32G8X24_TYPELESS },
        D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL,
        &[],
        D3D12_BARRIER_LAYOUT_DEPTH_STENCIL_WRITE,
        way.told.then_some(&far),
    );
    let heap = |kind, count, flags| {
        let desc = D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: count, Flags: flags, ..Default::default() };
        // SAFETY: a plain creation.
        unsafe { device.CreateDescriptorHeap::<ID3D12DescriptorHeap>(&desc) }.expect("a heap")
    };
    let rtv = heap(D3D12_DESCRIPTOR_HEAP_TYPE_RTV, TARGETS as u32, D3D12_DESCRIPTOR_HEAP_FLAG_NONE);
    let dsv = heap(D3D12_DESCRIPTOR_HEAP_TYPE_DSV, 1, D3D12_DESCRIPTOR_HEAP_FLAG_NONE);
    let srv = heap(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, TARGETS as u32, D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE);
    let view = D3D12_RENDER_TARGET_VIEW_DESC { Format: DXGI_FORMAT_R8G8B8A8_UNORM, ViewDimension: D3D12_RTV_DIMENSION_TEXTURE2D, ..Default::default() };
    let seen = D3D12_SHADER_RESOURCE_VIEW_DESC {
        Format: DXGI_FORMAT_R8G8B8A8_UNORM,
        ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
        Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
        Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
    };
    // SAFETY: views of live textures at places inside their heaps.
    unsafe {
        let [step, wide] = [D3D12_DESCRIPTOR_HEAP_TYPE_RTV, D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV].map(|k| device.GetDescriptorHandleIncrementSize(k) as usize);
        for (n, c) in colours.iter().enumerate() {
            device.CreateRenderTargetView(c, Some(&view), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: rtv.GetCPUDescriptorHandleForHeapStart().ptr + n * step });
            device.CreateShaderResourceView(c, Some(&seen), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: srv.GetCPUDescriptorHandleForHeapStart().ptr + n * wide });
        }
        let view = D3D12_DEPTH_STENCIL_VIEW_DESC { Format: DXGI_FORMAT_D32_FLOAT_S8X24_UINT, ViewDimension: D3D12_DSV_DIMENSION_TEXTURE2D, ..Default::default() };
        device.CreateDepthStencilView(&depth, Some(&view), dsv.GetCPUDescriptorHandleForHeapStart());
        Set { colours, _depth: depth, rtv, dsv, srv, step }
    }
}

fn root(device: &ID3D12Device) -> ID3D12RootSignature {
    let range = D3D12_DESCRIPTOR_RANGE { RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV, NumDescriptors: TARGETS as u32, ..Default::default() };
    let all = [
        D3D12_ROOT_PARAMETER {
            ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
            Anonymous: D3D12_ROOT_PARAMETER_0 { DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE { NumDescriptorRanges: 1, pDescriptorRanges: &range } },
            ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
        },
        D3D12_ROOT_PARAMETER { ParameterType: D3D12_ROOT_PARAMETER_TYPE_UAV, ..Default::default() },
    ];
    let desc = D3D12_ROOT_SIGNATURE_DESC { NumParameters: 2, pParameters: all.as_ptr(), ..Default::default() };
    let mut blob: Option<ID3DBlob> = None;
    // SAFETY: the description lives for the call; the blob is read while it is held.
    unsafe {
        D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1_0, &mut blob, None).unwrap();
        let blob = blob.unwrap();
        device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap()
    }
}

fn change(l: &ID3D12GraphicsCommandList7, textures: &[ID3D12Resource], back: bool, read: D3D12_BARRIER_LAYOUT) {
    let ends = [
        (D3D12_BARRIER_SYNC_RENDER_TARGET, D3D12_BARRIER_ACCESS_RENDER_TARGET, D3D12_BARRIER_LAYOUT_RENDER_TARGET),
        (D3D12_BARRIER_SYNC_ALL_SHADING, D3D12_BARRIER_ACCESS_SHADER_RESOURCE, read),
    ];
    let (a, b) = if back { (ends[1], ends[0]) } else { (ends[0], ends[1]) };
    let all: Vec<_> = textures
        .iter()
        .map(|t| D3D12_TEXTURE_BARRIER {
            SyncBefore: a.0,
            SyncAfter: b.0,
            AccessBefore: a.1,
            AccessAfter: b.1,
            LayoutBefore: a.2,
            LayoutAfter: b.2,
            // SAFETY: borrowed for the call: the textures outlive it.
            pResource: unsafe { std::mem::transmute_copy(t) },
            Subresources: D3D12_BARRIER_SUBRESOURCE_RANGE { IndexOrFirstMipLevel: u32::MAX, ..Default::default() },
            ..Default::default()
        })
        .collect();
    let group = D3D12_BARRIER_GROUP {
        Type: D3D12_BARRIER_TYPE_TEXTURE,
        NumBarriers: all.len() as u32,
        Anonymous: D3D12_BARRIER_GROUP_0 { pTextureBarriers: all.as_ptr() },
    };
    // SAFETY: barriers that live for the call, of live textures.
    unsafe { l.Barrier(&[group]) };
}

#[test]
#[ignore = "a measurement"]
fn what_the_way_targets_are_made_costs() {
    let Some(gpu) = Gpu::get() else { return };
    let programs = [compiled("vs_6_0", VERTEX), compiled("ps_6_0", PIXEL), compiled("cs_6_0", READ)];
    let [Some(vertex), Some(pixel), Some(read)] = programs else { return };
    let device: ID3D12Device10 = gpu.device.cast().unwrap();
    let root = root(&gpu.device);
    let code = |c: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: c.as_ptr().cast(), BytecodeLength: c.len() };
    let mut s = Stream::default();
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_ROOT_SIGNATURE, root.as_raw());
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_VS, code(&vertex));
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS, code(&pixel));
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RASTERIZER, D3D12_RASTERIZER_DESC { FillMode: D3D12_FILL_MODE_SOLID, CullMode: D3D12_CULL_MODE_NONE, DepthClipEnable: true.into(), ..Default::default() });
    let depth = D3D12_DEPTH_STENCIL_DESC1 { DepthEnable: true.into(), DepthWriteMask: D3D12_DEPTH_WRITE_MASK_ALL, DepthFunc: D3D12_COMPARISON_FUNC_GREATER, ..Default::default() };
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL1, depth);
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PRIMITIVE_TOPOLOGY, D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE);
    let mut targets = D3D12_RT_FORMAT_ARRAY { NumRenderTargets: TARGETS as u32, ..Default::default() };
    targets.RTFormats[..TARGETS].fill(DXGI_FORMAT_R8G8B8A8_UNORM);
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RENDER_TARGET_FORMATS, targets);
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL_FORMAT, DXGI_FORMAT_D32_FLOAT_S8X24_UINT);
    let desc = D3D12_PIPELINE_STATE_STREAM_DESC { SizeInBytes: size_of_val(&s.0[..]), pPipelineStateSubobjectStream: s.0.as_mut_ptr().cast() };
    // SAFETY: whole parts; what they point at lives for the calls.
    let (draw, read): (ID3D12PipelineState, ID3D12PipelineState) = unsafe {
        let compute = D3D12_COMPUTE_PIPELINE_STATE_DESC { pRootSignature: std::mem::transmute_copy(&root), CS: code(&read), ..Default::default() };
        (device.CreatePipelineState(&desc).expect("a pipeline"), device.CreateComputePipelineState(&compute).expect("a pipeline"))
    };
    let out = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 256, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS);
    let plain = Way { name: "drawn into alone", written: false, casts: false, typeless: false, told: false };
    let ways = [
        plain,
        Way { name: "alone, its clear colour told", told: true, ..plain },
        Way { name: "alone, a family's formats", casts: true, ..plain },
        Way { name: "written by shaders too", written: true, ..plain },
        Way { name: "written, a family's formats (ours)", written: true, casts: true, ..plain },
        Way { name: "written, a family's, colour told", written: true, casts: true, told: true, ..plain },
        Way { name: "written, typeless", written: true, typeless: true, ..plain },
    ];
    let sets = ways.map(|w| made(&device, w));
    let watch = Watch::new(&gpu);
    let clear = |l: &ID3D12GraphicsCommandList7, s: &Set, colour: f32| {
        // SAFETY: views of live textures in the layouts for it.
        unsafe {
            for n in 0..TARGETS {
                l.ClearRenderTargetView(D3D12_CPU_DESCRIPTOR_HANDLE { ptr: s.rtv.GetCPUDescriptorHandleForHeapStart().ptr + n * s.step }, &[colour; 4], None);
            }
            l.ClearDepthStencilView(s.dsv.GetCPUDescriptorHandleForHeapStart(), D3D12_CLEAR_FLAG_DEPTH | D3D12_CLEAR_FLAG_STENCIL, 0.0, 0, None);
        }
    };
    let drawn = |l: &ID3D12GraphicsCommandList7, s: &Set| {
        // SAFETY: plain settings with values on our stack, and a draw of a live pipeline.
        unsafe {
            l.SetGraphicsRootSignature(&root);
            l.SetPipelineState(&draw);
            l.OMSetRenderTargets(TARGETS as u32, Some(&s.rtv.GetCPUDescriptorHandleForHeapStart()), true, Some(&s.dsv.GetCPUDescriptorHandleForHeapStart()));
            l.RSSetViewports(&[D3D12_VIEWPORT { TopLeftX: 0.0, TopLeftY: 0.0, Width: SIZE[0] as f32, Height: SIZE[1] as f32, MinDepth: 0.0, MaxDepth: 1.0 }]);
            l.RSSetScissorRects(&[windows::Win32::Foundation::RECT { left: 0, top: 0, right: SIZE[0] as i32, bottom: SIZE[1] as i32 }]);
            l.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
            l.DrawInstanced(80 * 45 * 6, 4, 0, 0);
        }
    };
    let look = |l: &ID3D12GraphicsCommandList7, s: &Set| {
        // SAFETY: a live pipeline, its table and its buffer.
        unsafe {
            l.SetComputeRootSignature(&root);
            l.SetPipelineState(&read);
            l.SetDescriptorHeaps(&[Some(s.srv.clone())]);
            l.SetComputeRootDescriptorTable(0, s.srv.GetGPUDescriptorHandleForHeapStart());
            l.SetComputeRootUnorderedAccessView(1, out.GetGPUVirtualAddress());
            l.Dispatch(SIZE[0] / 8, SIZE[1] / 8, 1);
        }
    };
    println!("microseconds of the card for six targets and a depth of 2560x1440: cleared, drawn over four times, handed to the readers, read, read in the common layout");
    let mut took = vec![[f64::MAX; 5]; ways.len()];
    for _ in 0..TIMES {
        for (set, least) in sets.iter().zip(&mut took) {
            let mut keep = |n: usize, t: [f64; 2]| least[n] = least[n].min(t[0]);
            keep(0, watch.time(|_| {}, |l| clear(l, set, 0.0)));
            keep(1, watch.time(|l| clear(l, set, 0.0), |l| drawn(l, set)));
            for (n, layout) in [(3, D3D12_BARRIER_LAYOUT_SHADER_RESOURCE), (4, D3D12_BARRIER_LAYOUT_COMMON)] {
                let seen = watch.time(
                    |l| {
                        clear(l, set, 0.0);
                        drawn(l, set);
                    },
                    |l| change(l, &set.colours, false, layout),
                );
                if n == 3 {
                    keep(2, seen);
                }
                keep(n, watch.time(|_| {}, |l| look(l, set)));
                gpu.run(|l| change(l, &set.colours, true, layout));
            }
        }
    }
    for (way, t) in ways.iter().zip(&took) {
        println!("  {:6.1} {:7.1} {:6.1} {:6.1} {:6.1}  {}", t[0], t[1], t[2], t[3], t[4], way.name);
    }
    for c in gpu.complaints() {
        println!("complaint: {c}");
    }
}
