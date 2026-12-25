//! Times for people: what a draw costs the card and the processor by how it is asked for and by what is set before it (a measurement, not a test of
//! anything). [`super::indirect_cost`] has the same for dispatches.
//!
//! The triangles are a few pixels large and the programs do next to nothing, so what is timed is the way to them: the card's front end, not its shaders.
use std::time::Instant;

use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::pipelines::Stream;
use super::pipelines::tests::compiled;
use super::testgpu::{Gpu, committed};

/// Draws of one list, and lists of which the least counts.
const EACH: u64 = 4000;
const TIMES: usize = 9;

/// Words, constants and views as a program of the scene has them: a stage's words first, then its constants, then the pixel program's tables. `behind`:
/// the pixel program's words lie behind a view.
fn signature(device: &ID3D12Device, mesh: bool, words: [u32; 2], behind: bool) -> ID3D12RootSignature {
    let first = if mesh { D3D12_SHADER_VISIBILITY_MESH } else { D3D12_SHADER_VISIBILITY_VERTEX };
    let pixel = D3D12_SHADER_VISIBILITY_PIXEL;
    let constants = |seen, count| D3D12_ROOT_PARAMETER1 {
        ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
        Anonymous: D3D12_ROOT_PARAMETER1_0 { Constants: D3D12_ROOT_CONSTANTS { ShaderRegister: 0, RegisterSpace: 0, Num32BitValues: count } },
        ShaderVisibility: seen,
    };
    let view = |seen, register, space, flags| D3D12_ROOT_PARAMETER1 {
        ParameterType: D3D12_ROOT_PARAMETER_TYPE_CBV,
        Anonymous: D3D12_ROOT_PARAMETER1_0 { Descriptor: D3D12_ROOT_DESCRIPTOR1 { ShaderRegister: register, RegisterSpace: space, Flags: flags } },
        ShaderVisibility: seen,
    };
    let volatile = D3D12_ROOT_DESCRIPTOR_FLAG_DATA_VOLATILE;
    let ranges = [(0, 4), (10, 1)].map(|(register, count)| D3D12_DESCRIPTOR_RANGE1 {
        RangeType: D3D12_DESCRIPTOR_RANGE_TYPE_SRV,
        NumDescriptors: count,
        BaseShaderRegister: register,
        RegisterSpace: 2,
        Flags: D3D12_DESCRIPTOR_RANGE_FLAG_DESCRIPTORS_VOLATILE | D3D12_DESCRIPTOR_RANGE_FLAG_DATA_VOLATILE,
        OffsetInDescriptorsFromTableStart: 0,
    });
    let table = |n: usize| D3D12_ROOT_PARAMETER1 {
        ParameterType: D3D12_ROOT_PARAMETER_TYPE_DESCRIPTOR_TABLE,
        Anonymous: D3D12_ROOT_PARAMETER1_0 { DescriptorTable: D3D12_ROOT_DESCRIPTOR_TABLE1 { NumDescriptorRanges: 1, pDescriptorRanges: &ranges[n] } },
        ShaderVisibility: pixel,
    };
    let second = if behind { view(pixel, 0, 0, D3D12_ROOT_DESCRIPTOR_FLAG_DATA_STATIC_WHILE_SET_AT_EXECUTE) } else { constants(pixel, words[1]) };
    let all = [constants(first, words[0]), second, view(first, 1, 1, volatile), view(pixel, 1, 1, volatile), view(pixel, 2, 1, volatile), table(0), table(1)];
    let desc = D3D12_VERSIONED_ROOT_SIGNATURE_DESC {
        Version: D3D_ROOT_SIGNATURE_VERSION_1_1,
        Anonymous: D3D12_VERSIONED_ROOT_SIGNATURE_DESC_0 {
            Desc_1_1: D3D12_ROOT_SIGNATURE_DESC1 {
                NumParameters: all.len() as u32,
                pParameters: all.as_ptr(),
                Flags: D3D12_ROOT_SIGNATURE_FLAG_CBV_SRV_UAV_HEAP_DIRECTLY_INDEXED
                    | D3D12_ROOT_SIGNATURE_FLAG_SAMPLER_HEAP_DIRECTLY_INDEXED
                    | D3D12_ROOT_SIGNATURE_FLAG_DENY_HULL_SHADER_ROOT_ACCESS
                    | D3D12_ROOT_SIGNATURE_FLAG_DENY_DOMAIN_SHADER_ROOT_ACCESS
                    | D3D12_ROOT_SIGNATURE_FLAG_DENY_GEOMETRY_SHADER_ROOT_ACCESS,
                ..Default::default()
            },
        },
    };
    let mut blob: Option<ID3DBlob> = None;
    // SAFETY: the description lives for the call; the blob is read while it is held.
    unsafe {
        D3D12SerializeVersionedRootSignature(&desc, &mut blob, None).unwrap();
        let blob = blob.unwrap();
        device.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap()
    }
}

/// How depth is looked at: written or not, and the test.
type Depth = (bool, D3D12_COMPARISON_FUNC);

fn pipeline(device: &ID3D12Device, root: &ID3D12RootSignature, mesh: bool, first: &[u8], pixel: Option<&[u8]>, colour: bool, (writes, test): Depth) -> ID3D12PipelineState {
    let code = |c: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: c.as_ptr().cast(), BytecodeLength: c.len() };
    let mut s = Stream::default();
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_ROOT_SIGNATURE, root.as_raw());
    s.add(if mesh { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_MS } else { D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_VS }, code(first));
    if let Some(pixel) = pixel {
        s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PS, code(pixel));
    }
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RASTERIZER, D3D12_RASTERIZER_DESC { FillMode: D3D12_FILL_MODE_SOLID, CullMode: D3D12_CULL_MODE_NONE, DepthClipEnable: true.into(), ..Default::default() });
    let depth = D3D12_DEPTH_STENCIL_DESC1 {
        DepthEnable: true.into(),
        DepthWriteMask: if writes { D3D12_DEPTH_WRITE_MASK_ALL } else { D3D12_DEPTH_WRITE_MASK_ZERO },
        DepthFunc: test,
        ..Default::default()
    };
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL1, depth);
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_PRIMITIVE_TOPOLOGY, D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE);
    let mut targets = D3D12_RT_FORMAT_ARRAY::default();
    if colour {
        (targets.RTFormats[0], targets.NumRenderTargets) = (DXGI_FORMAT_R8G8B8A8_UNORM, 1);
    }
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_RENDER_TARGET_FORMATS, targets);
    s.add(D3D12_PIPELINE_STATE_SUBOBJECT_TYPE_DEPTH_STENCIL_FORMAT, DXGI_FORMAT_D32_FLOAT);
    let desc = D3D12_PIPELINE_STATE_STREAM_DESC { SizeInBytes: size_of_val(&s.0[..]), pPipelineStateSubobjectStream: s.0.as_mut_ptr().cast() };
    let device: ID3D12Device2 = device.cast().unwrap();
    // SAFETY: whole parts; what they point at lives for the call.
    unsafe { device.CreatePipelineState(&desc) }.expect("a pipeline")
}

/// A target and a depth of this size, each in the layout they are drawn into, and heaps with their views.
struct Onto {
    _textures: [ID3D12Resource; 2],
    _heaps: [ID3D12DescriptorHeap; 2],
    at: [D3D12_CPU_DESCRIPTOR_HANDLE; 2],
    size: [u32; 2],
}

impl Onto {
    fn new(gpu: &Gpu, size: [u32; 2]) -> Onto {
        let device: ID3D12Device10 = gpu.device.cast().unwrap();
        let made = |format, flags, layout| {
            let desc = D3D12_RESOURCE_DESC1 {
                Dimension: D3D12_RESOURCE_DIMENSION_TEXTURE2D,
                Width: size[0].into(),
                Height: size[1],
                DepthOrArraySize: 1,
                MipLevels: 1,
                Format: format,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Flags: flags,
                ..Default::default()
            };
            let mut r: Option<ID3D12Resource> = None;
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
            // SAFETY: a plain creation.
            unsafe { device.CreateCommittedResource3(&heap, D3D12_HEAP_FLAG_NONE, &desc, layout, None, None, None, &mut r) }.unwrap();
            r.unwrap()
        };
        let textures = [
            made(DXGI_FORMAT_R8G8B8A8_UNORM, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_BARRIER_LAYOUT_RENDER_TARGET),
            made(DXGI_FORMAT_D32_FLOAT, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL, D3D12_BARRIER_LAYOUT_DEPTH_STENCIL_WRITE),
        ];
        // SAFETY: plain creations.
        unsafe {
            let heaps: [ID3D12DescriptorHeap; 2] = [D3D12_DESCRIPTOR_HEAP_TYPE_RTV, D3D12_DESCRIPTOR_HEAP_TYPE_DSV]
                .map(|kind| device.CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: 1, ..Default::default() }).unwrap());
            let at = heaps.each_ref().map(|h| h.GetCPUDescriptorHandleForHeapStart());
            device.CreateRenderTargetView(&textures[0], None, at[0]);
            device.CreateDepthStencilView(&textures[1], None, at[1]);
            Onto { _textures: textures, _heaps: heaps, at, size }
        }
    }

    fn bind(&self, l: &ID3D12GraphicsCommandList7, colour: bool) {
        let [w, h] = self.size;
        // SAFETY: plain settings with values on our stack.
        unsafe {
            l.OMSetRenderTargets(u32::from(colour), colour.then_some(&raw const self.at[0]), false, Some(&self.at[1]));
            l.RSSetViewports(&[D3D12_VIEWPORT { TopLeftX: 0.0, TopLeftY: 0.0, Width: w as f32, Height: h as f32, MinDepth: 0.0, MaxDepth: 1.0 }]);
            l.RSSetScissorRects(&[windows::Win32::Foundation::RECT { left: 0, top: 0, right: w as i32, bottom: h as i32 }]);
            l.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
        }
    }
}

/// Two timestamps around work.
pub(super) struct Watch<'a> {
    gpu: &'a Gpu,
    queries: ID3D12QueryHeap,
    answers: ID3D12Resource,
    rate: f64,
}

impl Watch<'_> {
    pub(super) fn new(gpu: &Gpu) -> Watch<'_> {
        let mut queries: Option<ID3D12QueryHeap> = None;
        // SAFETY: plain creations.
        unsafe {
            gpu.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2, NodeMask: 0 }, &mut queries).unwrap();
            let rate = gpu.queue.GetTimestampFrequency().unwrap() as f64;
            Watch { gpu, queries: queries.unwrap(), answers: committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 16, D3D12_RESOURCE_FLAG_NONE), rate }
        }
    }

    /// Microseconds of the card and of the processor for what `work` records behind `before`.
    pub(super) fn time(&self, before: impl Fn(&ID3D12GraphicsCommandList7), work: impl Fn(&ID3D12GraphicsCommandList7)) -> [f64; 2] {
        let mut processor = 0.0;
        self.gpu.run(|l| {
            before(l);
            // The card reads on while it draws: without a stop here it goes through `work` in the shadow of what `before` still has to do.
            let all = D3D12_GLOBAL_BARRIER {
                SyncBefore: D3D12_BARRIER_SYNC_ALL,
                SyncAfter: D3D12_BARRIER_SYNC_ALL,
                AccessBefore: D3D12_BARRIER_ACCESS_COMMON,
                AccessAfter: D3D12_BARRIER_ACCESS_COMMON,
            };
            let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &all } };
            // SAFETY: a barrier for everything that lives for the call, and places of our own.
            unsafe {
                l.Barrier(&[group]);
                l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0);
            }
            let began = Instant::now();
            work(l);
            processor = began.elapsed().as_secs_f64() * 1e6;
            // SAFETY: as above.
            unsafe {
                l.EndQuery(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 1);
                l.ResolveQueryData(&self.queries, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2, &self.answers, 0);
            }
        });
        let t: Vec<u64> = self.gpu.read_buffer(&self.answers, 0, 16).chunks(8).map(|b| u64::from_le_bytes(b.try_into().unwrap())).collect();
        [t[1].saturating_sub(t[0]) as f64 / self.rate * 1e6, processor]
    }
}

/// How a draw is asked for.
#[derive(Clone, Copy, PartialEq, Debug)]
enum How {
    /// By the processor.
    Plain,
    /// One call of the card's for each.
    One,
    /// One call for so many whose arguments lie in a row; `counted`: how many the card reads.
    Row { of: u64, counted: bool },
}

/// What is set before each draw.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Set {
    Nothing,
    /// The first so many words of the first stage's.
    Words(u32),
    /// So many of both stages'.
    Both(u32),
    /// The constants of the first stage at another address.
    View,
    /// Three of them.
    Views,
    Table,
    /// What a draw of the scene sets as a rule: both stages' words, three addresses, one table.
    Usual,
    /// The same with another pipeline, and with another root signature too.
    State,
    StateAndUsual,
    SignatureAndUsual,
    /// The usual, with the pixel program's words behind an address.
    UsualBehind,
}

#[test]
#[ignore = "a measurement"]
fn what_draws_cost() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    const HEAD: &str = "cbuffer W : register(b0) { uint4 w[6]; }; cbuffer C : register(b1, space1) { float4 c[4]; }; ";
    let places = "float4 of(uint n, uint i) { return float4((n == 2 ? 0.05 : -0.05) + (w[5].x & 7) * 0.1 + c[1].x, n == 1 ? -0.05 : 0.05, 0.5 + c[w[0].y & 3].y, 1); }";
    let vertex = format!("{HEAD}{places} float4 main(uint n : SV_VertexID, uint i : SV_InstanceID) : SV_Position {{ return of(n % 3, i); }}");
    let mesh = format!(
        "{HEAD}{places} struct V {{ float4 at : SV_Position; }}; [outputtopology(\"triangle\")] [numthreads(3, 1, 1)] void main(uint n : SV_GroupIndex, out vertices V v[3], out indices uint3 t[1]) {{
            SetMeshOutputCounts(3, 1); t[0] = uint3(0, 1, 2); v[n].at = of(n, 0); }}"
    );
    let pixel = |k: u32| {
        format!("{HEAD} cbuffer E : register(b2, space1) {{ float4 e[4]; }}; Texture2D<float4> t[4] : register(t0, space2); Texture2D<float4> u : register(t10, space2);
            float4 main(float4 at : SV_Position) : SV_Target {{ return t[w[0].x & 3][uint2(at.xy) & 3] + u[uint2(0, 0)] + c[0] + e[w[5].w & 3] + asfloat(w[3].x) + {k}; }}")
    };
    let made: Vec<Vec<u8>> = [("vs_6_6", vertex), ("ms_6_6", mesh), ("ps_6_6", pixel(1)), ("ps_6_6", pixel(2))].iter().map_while(|(p, s)| compiled(p, s)).collect();
    let Ok([vertex, mesh, one, two]) = <[Vec<u8>; 4]>::try_from(made) else { return };
    let depth = (true, D3D12_COMPARISON_FUNC_GREATER_EQUAL);
    // By vertex and mesh programs: the signature, another one, the one with words behind a view; and the pipelines of each.
    let sets = [false, true].map(|is_mesh| {
        let first = if is_mesh { &mesh } else { &vertex };
        let roots = [signature(d, is_mesh, [24, 24], false), signature(d, is_mesh, [25, 24], false), signature(d, is_mesh, [24, 24], true)];
        let states = [(0, &one), (0, &two), (1, &one), (1, &two), (2, &one)].map(|(r, p)| pipeline(d, &roots[r], is_mesh, first, Some(p), true, depth));
        (roots, states)
    });
    let onto = Onto::new(&gpu, [256, 256]);
    // SAFETY: plain creations and lists of our own, run to their end; buffers and heaps hold what the calls read.
    unsafe {
        let constants = committed(d, D3D12_HEAP_TYPE_DEFAULT, 1 << 20, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&constants, 0, &vec![0u8; 1 << 20]);
        let indices = committed(d, D3D12_HEAP_TYPE_DEFAULT, 256, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&indices, 0, &[0u16, 1, 2, 0].iter().flat_map(|n| n.to_le_bytes()).collect::<Vec<u8>>());
        let heap: ID3D12DescriptorHeap = d
            .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: 4096, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, ..Default::default() })
            .unwrap();
        let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        let nought = D3D12_SHADER_RESOURCE_VIEW_DESC {
            Format: DXGI_FORMAT_R8G8B8A8_UNORM,
            ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
            Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
            Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
        };
        let start = heap.GetCPUDescriptorHandleForHeapStart();
        (0..4096).for_each(|i| d.CreateShaderResourceView(None, Some(&nought), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start.ptr + (i * step) as usize }));
        let table = heap.GetGPUDescriptorHandleForHeapStart();

        // The arguments of each kind: first those that draw, then those that hold nothing; and numbers of draws for counted rows.
        let kinds = [
            ("draw", D3D12_INDIRECT_ARGUMENT_TYPE_DRAW, vec![3u32, 1, 0, 0]),
            ("indexed draw", D3D12_INDIRECT_ARGUMENT_TYPE_DRAW_INDEXED, vec![3u32, 1, 0, 0, 0]),
            ("mesh dispatch", D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH_MESH, vec![1u32, 1, 1]),
        ];
        let counts = committed(d, D3D12_HEAP_TYPE_DEFAULT, 65536, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&counts, 0, &[EACH as u32, 8, 0].iter().flat_map(|n| n.to_le_bytes()).collect::<Vec<u8>>());
        let watch = Watch::new(&gpu);
        for (kind, (kind_name, argument, words)) in kinds.iter().enumerate() {
            let is_mesh = kind == 2;
            let (roots, states) = &sets[usize::from(is_mesh)];
            let stride = 4 * words.len() as u64;
            let argument = D3D12_INDIRECT_ARGUMENT_DESC { Type: *argument, ..Default::default() };
            let desc = D3D12_COMMAND_SIGNATURE_DESC { ByteStride: stride as u32, NumArgumentDescs: 1, pArgumentDescs: &argument, NodeMask: 0 };
            let mut calls: Option<ID3D12CommandSignature> = None;
            d.CreateCommandSignature(&desc, None, &mut calls).unwrap();
            let calls = calls.unwrap();
            let arguments = committed(d, D3D12_HEAP_TYPE_DEFAULT, 2 * EACH * stride, D3D12_RESOURCE_FLAG_NONE);
            let mut nothing = words.clone();
            nothing[if is_mesh { 0 } else { 1 }] = 0;
            let all: Vec<u8> = [words, &nothing].iter().flat_map(|w| (0..EACH).flat_map(|_| w.iter().flat_map(|n| n.to_le_bytes()))).collect();
            gpu.write_buffer(&arguments, 0, &all);

            let mut cases: Vec<(How, Set, bool)> = Vec::new();
            for holds in [true, false] {
                let rows = [2u64, 8, EACH].iter().flat_map(|&of| [false, true].map(|counted| How::Row { of, counted }));
                cases.extend([How::Plain, How::One].into_iter().chain(rows).map(|how| (how, Set::Nothing, holds)));
            }
            for how in [How::Plain, How::One] {
                let sets = [Set::Words(1), Set::Words(4), Set::Words(24), Set::Both(24), Set::View, Set::Views, Set::Table, Set::State, Set::Usual, Set::UsualBehind, Set::StateAndUsual, Set::SignatureAndUsual];
                cases.extend(sets.map(|set| (how, set, true)));
            }
            cases.extend([Set::Words(1), Set::View, Set::Table, Set::State, Set::Usual, Set::StateAndUsual, Set::SignatureAndUsual].map(|set| (How::One, set, false)));

            println!("a {kind_name}: us of the card, us of the processor that records it, by how it is asked for and what is set before each");
            let mut least = vec![[f64::MAX; 2]; cases.len()];
            for turn in 0..=TIMES {
                for (&(how, set, holds), least) in cases.iter().zip(&mut least) {
                    let behind = set == Set::UsualBehind;
                    let address = constants.GetGPUVirtualAddress();
                    let whole = |l: &ID3D12GraphicsCommandList7, i: u64, root: usize| {
                        let words = [(i & 0xff) as u32; 25];
                        l.SetGraphicsRoot32BitConstants(0, if root == 1 { 25 } else { 24 }, words.as_ptr().cast(), 0);
                        if behind {
                            l.SetGraphicsRootConstantBufferView(1, address + 256 * (i & 0xfff));
                        } else {
                            l.SetGraphicsRoot32BitConstants(1, 24, words.as_ptr().cast(), 0);
                        }
                        (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, address + 256 * (i + u64::from(p) & 0xfff)));
                        l.SetGraphicsRootDescriptorTable(5, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: table.ptr + 4 * u64::from(step) * (i & 0x3ff) });
                    };
                    let took = watch.time(
                        |l| {
                            l.SetDescriptorHeaps(&[Some(heap.clone())]);
                            onto.bind(l, true);
                            l.IASetIndexBuffer(Some(&D3D12_INDEX_BUFFER_VIEW { BufferLocation: indices.GetGPUVirtualAddress(), SizeInBytes: 256, Format: DXGI_FORMAT_R16_UINT }));
                            let of = if behind { [2, 4] } else { [0, 0] };
                            l.SetGraphicsRootSignature(&roots[of[0]]);
                            l.SetPipelineState(&states[of[1]]);
                            whole(l, 0, of[0]);
                            l.SetGraphicsRootDescriptorTable(6, table);
                        },
                        |l| {
                            let mut i = 0;
                            while i < EACH {
                                let words = [(i & 0xff) as u32; 24];
                                match set {
                                    Set::Nothing => {}
                                    Set::Words(n) => l.SetGraphicsRoot32BitConstants(0, n, words.as_ptr().cast(), 0),
                                    Set::Both(n) => {
                                        l.SetGraphicsRoot32BitConstants(0, n, words.as_ptr().cast(), 0);
                                        l.SetGraphicsRoot32BitConstants(1, n, words.as_ptr().cast(), 0);
                                    }
                                    Set::View => l.SetGraphicsRootConstantBufferView(2, address + 256 * (i & 0xfff)),
                                    Set::Views => (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, address + 256 * (i + u64::from(p) & 0xfff))),
                                    Set::Table => l.SetGraphicsRootDescriptorTable(5, D3D12_GPU_DESCRIPTOR_HANDLE { ptr: table.ptr + 4 * u64::from(step) * (i & 0x3ff) }),
                                    Set::Usual | Set::UsualBehind => whole(l, i, 0),
                                    Set::State => l.SetPipelineState(&states[(i & 1) as usize]),
                                    Set::StateAndUsual => {
                                        l.SetPipelineState(&states[(i & 1) as usize]);
                                        whole(l, i, 0);
                                    }
                                    Set::SignatureAndUsual => {
                                        let n = (i & 1) as usize;
                                        l.SetPipelineState(&states[2 * n]);
                                        l.SetGraphicsRootSignature(&roots[n]);
                                        whole(l, i, n);
                                        l.SetGraphicsRootDescriptorTable(6, table);
                                    }
                                }
                                let place = (u64::from(!holds) * EACH + i) * stride;
                                match (how, kind) {
                                    (How::Plain, 0) => l.DrawInstanced(3, holds.into(), 0, 0),
                                    (How::Plain, 1) => l.DrawIndexedInstanced(3, holds.into(), 0, 0, 0),
                                    (How::Plain, _) => l.DispatchMesh(holds.into(), 1, 1),
                                    (How::One, _) => l.ExecuteIndirect(&calls, 1, &arguments, place, None, 0),
                                    (How::Row { of, counted: false }, _) => l.ExecuteIndirect(&calls, of as u32, &arguments, place, None, 0),
                                    // (The number is at least as large as the most.)
                                    (How::Row { of, .. }, _) => l.ExecuteIndirect(&calls, of as u32, &arguments, place, &counts, 0),
                                }
                                i += if let How::Row { of, .. } = how { of } else { 1 };
                            }
                        },
                    );
                    // (The first turn wakes the card up and has the driver finish the pipelines.)
                    if turn > 0 {
                        (0..2).for_each(|n| least[n] = least[n].min(took[n] / EACH as f64));
                    }
                }
            }
            for ((how, set, holds), [card, processor]) in cases.iter().zip(&least) {
                println!("  {card:7.3} {processor:7.3}  {how:?}, {set:?}{}", if *holds { "" } else { ", nothing to draw" });
            }
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// What a pixel costs that lies behind what is there, by the form of its program: the quad mask leaves pixels out with `discard`, and such a program is not
/// marked for the early test. Whether the card tests before it all the same is what this tells.
#[test]
#[ignore = "a measurement"]
fn what_hidden_pixels_cost() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    const HEAD: &str = "cbuffer W : register(b0) { uint4 w[6]; }; ";
    let vertex = "cbuffer W : register(b0) { uint4 w[6]; }; float4 main(uint n : SV_VertexID) : SV_Position { return float4(n == 2 ? 3 : -1, n == 1 ? -3 : 1, asfloat(w[0].y), 1); }";
    // One quad of sixteen is far away, the rest near: no part of the card's coarse test can throw a block of pixels out whole.
    let holes = "float main(float4 at : SV_Position) : SV_Depth { uint2 q = uint2(at.xy) >> 1; return ((q.x + q.y * 5) & 15) == 0 ? 0.1 : 0.9; }";
    let body = |early: bool, mask: bool| {
        format!(
            "{HEAD}{} float4 main(float4 at : SV_Position) : SV_Target {{ {} float4 v = at.xyxy; [loop] for (uint n = 0; n < 40; ++n) v = v * 1.0001 + sin(v.yzwx); return v; }}",
            if early { "[earlydepthstencil]" } else { "" },
            if mask { "uint2 p = uint2(at.xy) & 1; if ((w[w[0].z].x >> (p.x | p.y << 1) & 1) == 0) discard;" } else { "" }
        )
    };
    let sources = [("vs_6_6", vertex.to_owned()), ("ps_6_6", holes.to_owned()), ("ps_6_6", body(false, false)), ("ps_6_6", body(true, false)), ("ps_6_6", body(false, true)), ("ps_6_6", body(true, true))];
    let promised = body(false, true).replace("float4 main(float4 at : SV_Position) : SV_Target {", "struct O { float4 c : SV_Target; float z : SV_DepthLessEqual; }; O main(float4 at : SV_Position) { O o; o.z = at.z;").replace("return v;", "o.c = v; return o;");
    let sources = sources.into_iter().chain([("ps_6_6", promised)]).collect::<Vec<_>>();
    let made: Vec<Vec<u8>> = sources.iter().map_while(|(p, s)| compiled(p, s)).collect();
    let Ok([vertex, holes, plain, early, mask, mask_early, promised]) = <[Vec<u8>; 7]>::try_from(made) else { return };
    let root = signature(d, false, [24, 24], false);
    let onto = Onto::new(&gpu, [2560, 1440]);
    let depths = [((true, D3D12_COMPARISON_FUNC_GREATER_EQUAL), "written, nearer"), ((false, D3D12_COMPARISON_FUNC_GREATER_EQUAL), "not written, nearer"), ((false, D3D12_COMPARISON_FUNC_EQUAL), "not written, equal")];
    let sets = |l: &ID3D12GraphicsCommandList7, place: f32, mask: u32| {
        // SAFETY: parameters of the signature in place.
        unsafe {
            l.SetGraphicsRoot32BitConstants(0, 4, [0, place.to_bits(), 0, 0].as_ptr().cast(), 0);
            l.SetGraphicsRoot32BitConstants(1, 4, [mask, 0, 0, 0].as_ptr().cast(), 0);
        }
    };
    let lays = pipeline(d, &root, false, &vertex, Some(&holes), false, (true, D3D12_COMPARISON_FUNC_ALWAYS));
    let flat = pipeline(d, &root, false, &vertex, None, false, (true, D3D12_COMPARISON_FUNC_ALWAYS));
    let watch = Watch::new(&gpu);
    println!("ms of the card for ten pictures of 2560x1440:");
    for (there, before) in [("behind a wall", 0.9f32), ("behind a wall with holes in one quad of sixteen", f32::NAN), ("in front of everything", 0.1)] {
        for (depth, depth_name) in depths {
            // (Equal: the wall itself for the holes, else what is there.)
            let equal = depth.1 == D3D12_COMPARISON_FUNC_EQUAL;
            let place = match (equal, before) {
                (true, b) if b == 0.9 => 0.5,
                (true, _) => 0.1,
                _ => 0.5,
            };
            for (name, code, bits) in [("plain", &plain, 0xf), ("plain, marked early", &early, 0xf), ("quad form, all pixels", &mask, 0xf), ("quad form, two of four", &mask, 6), ("quad form marked early, two of four", &mask_early, 6), ("quad form that promises no nearer depth, all pixels", &promised, 0xf)] {
                let state = pipeline(d, &root, false, &vertex, Some(code), true, depth);
                let mut least = f64::MAX;
                for _ in 0..4 {
                    let took = watch.time(
                        |l| {
                            onto.bind(l, false);
                            // SAFETY: plain draws of ours.
                            unsafe {
                                l.SetGraphicsRootSignature(&root);
                                l.SetPipelineState(if before.is_nan() { &lays } else { &flat });
                                sets(l, if before.is_nan() { 0.0 } else { before }, 0xf);
                                l.DrawInstanced(3, 1, 0, 0);
                                onto.bind(l, true);
                                l.SetPipelineState(&state);
                            }
                            sets(l, place, bits);
                        },
                        // SAFETY: as above.
                        |l| (0..10).for_each(|_| unsafe { l.DrawInstanced(3, 1, 0, 0) }),
                    );
                    least = least.min(took[0] / 1000.0);
                }
                println!("  {least:7.3}  {there}; depth {depth_name}; {name}");
            }
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// What of another pipeline costs: its programs, its state, what its programs read, how often it comes, and whether work under way is waited for.
#[test]
#[ignore = "a measurement"]
fn what_another_pipeline_costs() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    // Fields of 32x32 pixels, one after the other, so that no draw waits for the pixels of the one before.
    const HEAD: &str = "cbuffer W : register(b0) { uint4 w[6]; }; cbuffer C : register(b1, space1) { float4 c[4]; }; cbuffer E : register(b2, space1) { float4 e[4]; };
        Texture2D<float4> t[4] : register(t0, space2); ";
    let vertex = |k: f32| {
        format!("{HEAD} float4 main(uint n : SV_VertexID) : SV_Position {{ float2 at = float2(w[0].x & 63, w[0].x >> 6 & 63) / 32 - 1; float s = asfloat(w[0].y);
            return float4(at + float2(n == 2 ? s : 0, n == 1 ? s : 0), 0.5 + {k}, 1); }}")
    };
    let pixel = |k: u32, first: &str, reads: &str| {
        format!("{HEAD} float4 main(float4 at : SV_Position) : SV_Target {{ {first} float4 v = at.xyxy; [loop] for (uint n = 0; n < w[0].z; ++n) v = v * 1.0001 + sin(v.yzwx); return v + {k} + {reads}; }}")
    };
    const TABLE: &str = "t[w[0].x & 3][uint2(0, 0)]";
    // (By a name of its own: DXC breaks down over a cast that is read at once.)
    const HEAP: [&str; 2] = ["Texture2D<float4> h = ResourceDescriptorHeap[w[1].x];", "h.Load(int3(0, 0, 0))"];
    // (A pair of programs for each kind of reading; then many of the first kind.)
    let kinds = [("", "0"), ("", "c[w[1].x & 3]"), ("", TABLE), (HEAP[0], HEAP[1]), ("if ((w[1].y & 1) != 0) discard;", "0"), ("", "c[w[1].x & 3] + e[0] + t[1][uint2(0, 0)]")];
    let sources: Vec<(&str, String)> = [("vs_6_6", vertex(0.0)), ("vs_6_6", vertex(0.1))]
        .into_iter()
        .chain(kinds.iter().flat_map(|(first, reads)| [1, 2].map(|k| ("ps_6_6", pixel(k, first, reads)))))
        .chain((3..65).map(|k| ("ps_6_6", pixel(k, "", "0"))))
        .collect();
    let code: Vec<Vec<u8>> = sources.iter().map_while(|(p, s)| compiled(p, s)).collect();
    if code.len() != sources.len() {
        return;
    }
    let (vertices, pixels) = code.split_at(2);
    let root = signature(d, false, [24, 24], false);
    let other_root = signature(d, false, [25, 24], false);
    let onto = Onto::new(&gpu, [2048, 2048]);
    let watch = Watch::new(&gpu);
    const NEARER: Depth = (true, D3D12_COMPARISON_FUNC_GREATER_EQUAL);
    let of = |v: usize, p: usize, depth| pipeline(d, &root, false, &vertices[v], Some(&pixels[p]), true, depth);
    let alone = |v: usize, depth| pipeline(d, &root, false, &vertices[v], None, false, depth);
    let pair = |kind: usize, depth| vec![of(0, 2 * kind, depth), of(0, 2 * kind + 1, depth)];
    // The states in turn; how many draws each has; whether the root signature goes with it.
    type Case<'a> = (&'a str, Vec<ID3D12PipelineState>, u64, bool);
    let cases: Vec<Case> = vec![
        ("the same all along", vec![of(0, 0, NEARER)], 1, false),
        ("the same all along, it reads a table", vec![of(0, 4, NEARER)], 1, false),
        ("another pixel program", pair(0, NEARER), 1, false),
        ("  every second draw", pair(0, NEARER), 2, false),
        ("  every fourth draw", pair(0, NEARER), 4, false),
        ("  every sixteenth draw", pair(0, NEARER), 16, false),
        ("  64 of them in turn", (12..76).map(|p| if p < 74 { of(0, p, NEARER) } else { of(0, p - 74, NEARER) }).collect(), 1, false),
        ("  they read constants by address", pair(1, NEARER), 1, false),
        ("  they read a table", pair(2, NEARER), 1, false),
        ("  they read the heap by number", pair(3, NEARER), 1, false),
        ("  they leave pixels out", pair(4, NEARER), 1, false),
        ("  they read all of it", pair(5, NEARER), 1, false),
        ("  no test of depth, but written", pair(0, (true, D3D12_COMPARISON_FUNC_ALWAYS)), 1, false),
        ("  depth not written", pair(0, (false, D3D12_COMPARISON_FUNC_GREATER_EQUAL)), 1, false),
        ("  equal depth, not written", pair(0, (false, D3D12_COMPARISON_FUNC_EQUAL)), 1, false),
        ("another vertex program", vec![of(0, 0, NEARER), of(1, 0, NEARER)], 1, false),
        ("both others", vec![of(0, 0, NEARER), of(1, 1, NEARER)], 1, false),
        ("the same programs, depth not written", vec![of(0, 0, NEARER), of(0, 0, (false, NEARER.1))], 1, false),
        ("the same programs, another test", vec![of(0, 0, NEARER), of(0, 0, (true, D3D12_COMPARISON_FUNC_ALWAYS))], 1, false),
        ("one leaves pixels out", vec![of(0, 0, NEARER), of(0, 8, NEARER)], 1, false),
        ("depth alone, the same", vec![alone(0, NEARER)], 1, false),
        ("depth alone, another vertex program", vec![alone(0, NEARER), alone(1, NEARER)], 1, false),
        ("the same programs, another signature", vec![of(0, 0, NEARER), pipeline(d, &other_root, false, &vertices[0], Some(&pixels[0]), true, NEARER)], 1, true),
    ];
    // SAFETY: plain creations and lists of our own, run to their end; states, parameters and descriptors of ours.
    unsafe {
        let constants = committed(d, D3D12_HEAP_TYPE_DEFAULT, 65536, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&constants, 0, &[0u8; 65536]);
        let heap: ID3D12DescriptorHeap = d
            .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: 8, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, ..Default::default() })
            .unwrap();
        let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV);
        let nought = D3D12_SHADER_RESOURCE_VIEW_DESC {
            Format: DXGI_FORMAT_R8G8B8A8_UNORM,
            ViewDimension: D3D12_SRV_DIMENSION_TEXTURE2D,
            Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
            Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Texture2D: D3D12_TEX2D_SRV { MipLevels: 1, ..Default::default() } },
        };
        let start = heap.GetCPUDescriptorHandleForHeapStart();
        (0..8).for_each(|i| d.CreateShaderResourceView(None, Some(&nought), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start.ptr + (i * step) as usize }));
        let rest = |l: &ID3D12GraphicsCommandList7| {
            (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, constants.GetGPUVirtualAddress()));
            (5..7).for_each(|p| l.SetGraphicsRootDescriptorTable(p, heap.GetGPUDescriptorHandleForHeapStart()));
            l.SetGraphicsRoot32BitConstants(1, 8, [0u32; 8].as_ptr().cast(), 0);
        };
        for (what, size, loops, many) in [("a few pixels, a short program", 0.003f32, 0u32, EACH), ("400 pixels, 200 rounds", 0.027, 200, EACH)] {
            println!("us of the card and of the processor for a draw of {what}:");
            for (name, states, run, roots) in &cases {
                let mut least = [f64::MAX; 2];
                for turn in 0..=TIMES {
                    let took = watch.time(
                        |l| {
                            l.SetDescriptorHeaps(&[Some(heap.clone())]);
                            onto.bind(l, !name.starts_with("depth alone"));
                            l.ClearDepthStencilView(onto.at[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                            l.SetGraphicsRootSignature(&root);
                            l.SetPipelineState(&states[0]);
                            rest(l);
                        },
                        |l| {
                            for i in 0..many {
                                if states.len() > 1 && i % run == 0 {
                                    let n = (i / run) as usize % states.len();
                                    l.SetPipelineState(&states[n]);
                                    if *roots {
                                        l.SetGraphicsRootSignature(if n == 0 { &root } else { &other_root });
                                        rest(l);
                                    }
                                }
                                let words = [i as u32, size.to_bits(), loops];
                                l.SetGraphicsRoot32BitConstants(0, 3, words.as_ptr().cast(), 0);
                                if i == 0 || *roots {
                                    l.SetGraphicsRoot32BitConstants(1, 3, words.as_ptr().cast(), 0);
                                }
                                l.DrawInstanced(3, 1, 0, 0);
                            }
                        },
                    );
                    if turn > 0 {
                        (0..2).for_each(|n| least[n] = least[n].min(took[n] / many as f64));
                    }
                }
                println!("  {:7.3} {:7.3}  {name}", least[0], least[1]);
            }
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// What a mesh program that waits for memory costs, by how it goes through its 128 vertices and triangles. The game's programs read a group's header
/// (three reads, each at a place the one before named), then for each vertex an index and what it names, and a triangle.
#[test]
#[ignore = "a measurement"]
fn what_waiting_mesh_programs_cost() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    const BYTES: u64 = 64 << 20;
    // `k`: tells one program from another. `once`: the header is read before the rounds. `together`: what all rounds read is asked for at once.
    let mesh = |threads: u32, once: bool, together: bool, k: u32| {
        let head = "next(b, next(b, next(b, seed)))";
        let rounds = 128 / threads;
        let (before, within) = if once { (format!("uint h = {head};"), String::new()) } else { (String::new(), format!("uint h = {head};")) };
        let write = "v[n].at = float4(0.9 + 1e-9 * (c & 7), 0.9 + 1e-9 * (c >> 29), 0.5, 1); t[n] = uint3(n, (n + 1 + (q >> 31)) & 127, (n + 2) & 127);";
        let body = if together {
            let all = |f: &str| (0..rounds).map(|r| f.replace('#', &r.to_string())).collect::<String>();
            format!(
                "{} {} {} {}",
                all("uint n# = i + # * T; "),
                all("uint a# = next(b, (h & ~0xfff) + n# * 4); uint q# = next(b, (h & ~0xfff) + 2048 + n# * 4); "),
                all("uint c# = next(b, (h & ~0xffff) + (a# & 0xfffc)); "),
                all(&format!("{{ uint n = n#, c = c#, q = q#; {write} }} ")),
            )
        } else {
            format!(
                "[loop] for (uint r = 0; r < {rounds}; ++r) {{ uint n = i + r * T; {within} uint a = next(b, (h & ~0xfff) + n * 4);
                    uint c = next(b, (h & ~0xffff) + (a & 0xfffc)); uint q = next(b, (h & ~0xfff) + 2048 + n * 4); {write} }}"
            )
        };
        format!(
            "#define T {threads}
            cbuffer W : register(b0) {{ uint4 w[6]; }}; struct V {{ float4 at : SV_Position; }};
            uint next(ByteAddressBuffer b, uint at) {{ return b.Load(at & {}); }}
            [outputtopology(\"triangle\")] [numthreads(T, 1, 1)]
            void main(uint i : SV_GroupIndex, uint3 g : SV_GroupID, out vertices V v[128], out indices uint3 t[128]) {{
                SetMeshOutputCounts(128, 128);
                ByteAddressBuffer b = ResourceDescriptorHeap[0];
                uint seed = (w[0].x * 7919 + g.x * 104729 + {k}) * 64; {before} {body} }}",
            BYTES - 4
        )
    };
    let forms = [
        ("128 threads", 128, false, false),
        ("32 threads, four rounds", 32, false, false),
        ("32 threads, four rounds, the header once", 32, true, false),
        ("32 threads, four rounds together", 32, true, true),
        ("64 threads, two rounds", 64, false, false),
        ("64 threads, two rounds together", 64, true, true),
    ];
    let mut code = Vec::new();
    for (_, threads, once, together) in forms {
        for k in [1, 2] {
            let Some(c) = compiled("ms_6_6", &mesh(threads, once, together, k)) else { return };
            code.push(c);
        }
    }
    let root = signature(d, true, [24, 24], false);
    let states: Vec<_> = code.iter().map(|c| pipeline(d, &root, true, c, None, false, (true, D3D12_COMPARISON_FUNC_GREATER_EQUAL))).collect();
    let onto = Onto::new(&gpu, [2048, 2048]);
    let watch = Watch::new(&gpu);
    // SAFETY: plain creations and lists of our own, run to their end; the buffer holds what the programs read, whatever it names lies in it.
    unsafe {
        let memory = committed(d, D3D12_HEAP_TYPE_DEFAULT, BYTES, D3D12_RESOURCE_FLAG_NONE);
        let mut n = 0x9e37_79b9_7f4a_7c15u64;
        let words: Vec<u8> = (0..BYTES / 8)
            .flat_map(|_| {
                n ^= n << 13;
                n ^= n >> 7;
                n ^= n << 17;
                n.to_le_bytes()
            })
            .collect();
        gpu.write_buffer(&memory, 0, &words);
        let heap: ID3D12DescriptorHeap = d
            .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: 128, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, ..Default::default() })
            .unwrap();
        let view = D3D12_SHADER_RESOURCE_VIEW_DESC {
            Format: DXGI_FORMAT_R32_TYPELESS,
            ViewDimension: D3D12_SRV_DIMENSION_BUFFER,
            Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
            Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Buffer: D3D12_BUFFER_SRV { NumElements: (BYTES / 4) as u32, Flags: D3D12_BUFFER_SRV_FLAG_RAW, ..Default::default() } },
        };
        let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV) as usize;
        let start = heap.GetCPUDescriptorHandleForHeapStart().ptr;
        (0..128).for_each(|i| d.CreateShaderResourceView(&memory, Some(&view), D3D12_CPU_DESCRIPTOR_HANDLE { ptr: start + i * step }));
        // What is set before each draw of 8 groups of the second form, and how it is asked for.
        let constants = committed(d, D3D12_HEAP_TYPE_DEFAULT, 1 << 22, D3D12_RESOURCE_FLAG_NONE);
        let calls_of = committed(d, D3D12_HEAP_TYPE_DEFAULT, 1 << 20, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&calls_of, 0, &(0..65536u32).flat_map(|i| [8u32, 1, 1, i]).flat_map(u32::to_le_bytes).collect::<Vec<u8>>());
        let argument = D3D12_INDIRECT_ARGUMENT_DESC { Type: D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH_MESH, ..Default::default() };
        let desc = D3D12_COMMAND_SIGNATURE_DESC { ByteStride: 16, NumArgumentDescs: 1, pArgumentDescs: &argument, NodeMask: 0 };
        let mut calls: Option<ID3D12CommandSignature> = None;
        d.CreateCommandSignature(&desc, None, &mut calls).unwrap();
        let calls = calls.unwrap();
        println!("us of the card for a draw of 8 groups that wait for memory, by what is set before each: asked for by the processor, by the card's numbers");
        let sets = ["nothing but its number", "an address of the mesh program's", "an address of the pixel program's", "three addresses", "a table", "all of it", "another state", "another state and all of it", "a stencil value", "a viewport"];
        for (kind, name) in sets.iter().enumerate() {
            let mut says = String::new();
            for by_card in [false, true] {
                let mut least = f64::MAX;
                for turn in 0..=TIMES {
                    let took = watch.time(
                        |l| {
                            l.SetDescriptorHeaps(&[Some(heap.clone())]);
                            onto.bind(l, false);
                            l.ClearDepthStencilView(onto.at[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                            l.SetGraphicsRootSignature(&root);
                            l.SetPipelineState(&states[2]);
                            (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, constants.GetGPUVirtualAddress()));
                            (5..7).for_each(|p| l.SetGraphicsRootDescriptorTable(p, heap.GetGPUDescriptorHandleForHeapStart()));
                        },
                        |l| {
                            for i in 0..4096u32 {
                                let at = constants.GetGPUVirtualAddress() + u64::from(i % 4096) * 256;
                                let table = D3D12_GPU_DESCRIPTOR_HANDLE { ptr: heap.GetGPUDescriptorHandleForHeapStart().ptr + u64::from(i & 63) * step as u64 };
                                match kind {
                                    1 => l.SetGraphicsRootConstantBufferView(2, at),
                                    2 => l.SetGraphicsRootConstantBufferView(3, at),
                                    3 => (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, at)),
                                    4 => l.SetGraphicsRootDescriptorTable(5, table),
                                    5 | 7 => {
                                        (2..5).for_each(|p| l.SetGraphicsRootConstantBufferView(p, at));
                                        l.SetGraphicsRootDescriptorTable(5, table);
                                    }
                                    8 => l.OMSetStencilRef(i & 255),
                                    9 => l.RSSetViewports(&[D3D12_VIEWPORT { TopLeftX: (i & 7) as f32, TopLeftY: 0.0, Width: 2000.0, Height: 2000.0, MinDepth: 0.0, MaxDepth: 1.0 }]),
                                    _ => {}
                                }
                                if matches!(kind, 6 | 7) {
                                    l.SetPipelineState(&states[2 + (i & 1) as usize]);
                                }
                                l.SetGraphicsRoot32BitConstant(0, i * 8 + turn as u32 * 131, 0);
                                if by_card {
                                    l.ExecuteIndirect(&calls, 1, &calls_of, u64::from(i) * 16, None, 0);
                                } else {
                                    l.DispatchMesh(8, 1, 1);
                                }
                            }
                        },
                    );
                    if turn > 0 {
                        least = least.min(took[0] / 4096.0);
                    }
                }
                says.push_str(&format!("{least:8.3}"));
            }
            println!("  {says}  {name}");
        }
        println!("ns of the card for a group of 128 vertices, by the groups of a draw; the same program all along, then two in turn");
        for (f, (name, threads, ..)) in forms.iter().enumerate() {
            let mut says = String::new();
            for groups in [1u32, 4, 16, 64] {
                let draws = 8192 / groups;
                for two in [false, true] {
                    let mut least = f64::MAX;
                    for turn in 0..=TIMES {
                        let took = watch.time(
                            |l| {
                                l.SetDescriptorHeaps(&[Some(heap.clone())]);
                                onto.bind(l, false);
                                l.ClearDepthStencilView(onto.at[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                                l.SetGraphicsRootSignature(&root);
                                l.SetPipelineState(&states[2 * f]);
                            },
                            |l| {
                                for i in 0..draws {
                                    if two {
                                        l.SetPipelineState(&states[2 * f + (i & 1) as usize]);
                                    }
                                    l.SetGraphicsRoot32BitConstant(0, i * groups + turn as u32 * 131, 0);
                                    l.DispatchMesh(groups, 1, 1);
                                }
                            },
                        );
                        if turn > 0 {
                            least = least.min(took[0] * 1e3 / f64::from(draws * groups));
                        }
                    }
                    says.push_str(&format!("{least:9.1}"));
                }
                says.push_str("  |");
            }
            println!("  {says}  {name} ({threads})");
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// The same by how much a mesh program hands on for each vertex. The card keeps room for all that is declared before a group begins, so what a
/// group hands on and how long it lives say together how many can be under way.
#[test]
#[ignore = "a measurement"]
fn what_mesh_programs_that_hand_on_much_cost() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    const BYTES: u64 = 64 << 20;
    // `most`: the vertices and triangles of a group; each of `threads` makes `most / threads` of them. `counts`: what it says it makes, said
    // where it stands: `S` at the start, `L` when the header is there. (More than that nobody writes.)
    let mesh = |most: u32, threads: u32, together: bool, rows: u32, counts: (char, u32)| {
        let rounds = most / threads;
        let member = if rows == 0 { String::new() } else { format!("float{} r[{rows}] : TEXCOORD0;", if rows > 12 { 3 } else { 4 }) };
        let more = if rows == 0 { String::new() } else { format!("[unroll] for (uint j = 0; j < {rows}; ++j) v[n].r[j] = float4(c, q, j, c ^ q){};", if rows > 12 { ".xyz" } else { "" }) };
        let guard = if counts.1 < most { format!("if (n < {}) ", counts.1) } else { String::new() };
        let write = format!("{guard}{{ v[n].at = float4(0.9 + 1e-9 * (c & 7), 0.9 + 1e-9 * (c >> 29), 0.5, 1); {more} t[n] = uint3(n, (n + 1 + (q >> 31)) % {0}, (n + 2) % {0}); }}", counts.1);
        let said = format!("SetMeshOutputCounts({0} + (h_ >> 31), {0} + (h_ >> 31));", counts.1);
        let (early, late) = if counts.0 == 'S' { (said.replace("h_", "w[1].y"), String::new()) } else { (String::new(), said.replace("h_", "(h & w[1].y)")) };
        let body = if together {
            let all = |f: &str| (0..rounds).map(|r| f.replace('#', &r.to_string())).collect::<String>();
            format!(
                "uint h = next(b, next(b, next(b, seed))); {} {} {} {}",
                all("uint n# = i + # * T; "),
                all("uint a# = next(b, (h & ~0xfff) + n# * 4); uint q# = next(b, (h & ~0xfff) + 2048 + n# * 4); "),
                all("uint c# = next(b, (h & ~0xffff) + (a# & 0xfffc)); "),
                all(&format!("{{ uint n = n#, c = c#, q = q#; {write} }} ")),
            )
        } else {
            format!(
                "[loop] for (uint r = 0; r < {rounds}; ++r) {{ uint n = i + r * T; uint h = next(b, next(b, next(b, seed))); {late} uint a = next(b, (h & ~0xfff) + n * 4);
                    uint c = next(b, (h & ~0xffff) + (a & 0xfffc)); uint q = next(b, (h & ~0xfff) + 2048 + n * 4); {write} }}"
            )
        };
        format!(
            "#define T {threads}
            #define M {most}
            cbuffer W : register(b0) {{ uint4 w[6]; }}; struct V {{ float4 at : SV_Position; {member} }};
            uint next(ByteAddressBuffer b, uint at) {{ return b.Load(at & {}); }}
            [outputtopology(\"triangle\")] [numthreads(T, 1, 1)]
            void main(uint i : SV_GroupIndex, uint3 g : SV_GroupID, out vertices V v[M], out indices uint3 t[M]) {{
                {early}
                ByteAddressBuffer b = ResourceDescriptorHeap[0];
                uint seed = (w[0].x * 7919 + g.x * 104729 + 1) * 64; {body} }}",
            BYTES - 4
        )
    };
    let pixel = |rows: u32, read: u32| {
        if read == 0 {
            return "float4 main(float4 at : SV_Position) : SV_Target { return at; }".to_owned();
        }
        format!("float4 main(float4 at : SV_Position, float{0} r[{rows}] : TEXCOORD0) : SV_Target {{ float4 all = at; [unroll] for (uint j = 0; j < {read}; ++j) all += r[j]{1}; return all; }}", if rows > 12 { 3 } else { 4 }, if rows > 12 { ".xyzz" } else { "" })
    };
    // (The last: how many of the rows the pixel program reads, at the most.)
    type Form = (&'static str, u32, u32, bool, (char, u32), u32);
    let forms: [Form; 12] = [
        ("128 vertices by 128 threads", 128, 128, false, ('S', 128), 99),
        ("  it says 64 at the start", 128, 128, false, ('S', 64), 99),
        ("  it says 64 when it has read the header", 128, 128, false, ('L', 64), 99),
        ("  it says 128 when it has read the header", 128, 128, false, ('L', 128), 99),
        ("  it says 32 when it has read the header", 128, 128, false, ('L', 32), 99),
        ("  the pixel program takes them and reads two", 128, 128, false, ('S', 128), 2),
        ("128 vertices by 32 threads in four rounds (ours)", 128, 32, false, ('S', 128), 99),
        ("  it says 64 at the start", 128, 32, false, ('S', 64), 99),
        ("128 vertices by 32 threads, all rounds together", 128, 32, true, ('S', 128), 99),
        ("64 vertices by 64 threads", 64, 64, false, ('S', 64), 99),
        ("64 vertices by 32 threads in two rounds", 64, 32, false, ('S', 64), 99),
        ("32 vertices by 32 threads", 32, 32, false, ('S', 32), 99),
    ];
    let many = [0u32, 2, 4, 6, 8, 12, 14, 16, 17, 18, 20];
    let root = signature(d, true, [24, 24], false);
    let mut states = Vec::new();
    for (_, most, threads, together, counts, read) in forms {
        for rows in many {
            let (Some(m), Some(p)) = (compiled("ms_6_6", &mesh(most, threads, together, rows, counts)), compiled("ps_6_6", &pixel(rows, read.min(rows)))) else { return };
            states.push(pipeline(d, &root, true, &m, Some(&p), true, (true, D3D12_COMPARISON_FUNC_GREATER_EQUAL)));
        }
    }
    let onto = Onto::new(&gpu, [2048, 2048]);
    let watch = Watch::new(&gpu);
    // SAFETY: as in the measurement above.
    unsafe {
        let memory = committed(d, D3D12_HEAP_TYPE_DEFAULT, BYTES, D3D12_RESOURCE_FLAG_NONE);
        let mut n = 0x9e37_79b9_7f4a_7c15u64;
        let words = (0..BYTES / 8).flat_map(|_| {
            n = n.wrapping_mul(6_364_136_223_846_793_005).wrapping_add(1_442_695_040_888_963_407);
            (n ^ n >> 29).to_le_bytes()
        });
        gpu.write_buffer(&memory, 0, &words.collect::<Vec<u8>>());
        let heap: ID3D12DescriptorHeap = d
            .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_CBV_SRV_UAV, NumDescriptors: 1, Flags: D3D12_DESCRIPTOR_HEAP_FLAG_SHADER_VISIBLE, ..Default::default() })
            .unwrap();
        let view = D3D12_SHADER_RESOURCE_VIEW_DESC {
            Format: DXGI_FORMAT_R32_TYPELESS,
            ViewDimension: D3D12_SRV_DIMENSION_BUFFER,
            Shader4ComponentMapping: D3D12_DEFAULT_SHADER_4_COMPONENT_MAPPING,
            Anonymous: D3D12_SHADER_RESOURCE_VIEW_DESC_0 { Buffer: D3D12_BUFFER_SRV { NumElements: (BYTES / 4) as u32, Flags: D3D12_BUFFER_SRV_FLAG_RAW, ..Default::default() } },
        };
        d.CreateShaderResourceView(&memory, Some(&view), heap.GetCPUDescriptorHandleForHeapStart());
        println!("ns of the card for 128 vertices, by the rows handed on beside the position {many:?}, in draws of 1024 vertices");
        for (f, (name, most, ..)) in forms.iter().enumerate() {
            let mut says = String::new();
            for r in 0..many.len() {
                let (groups, draws) = (1024 / most, 2048u32);
                let mut least = f64::MAX;
                for turn in 0..=TIMES {
                    let took = watch.time(
                        |l| {
                            l.SetDescriptorHeaps(&[Some(heap.clone())]);
                            onto.bind(l, true);
                            l.ClearDepthStencilView(onto.at[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                            l.SetGraphicsRootSignature(&root);
                            l.SetPipelineState(&states[f * many.len() + r]);
                        },
                        |l| {
                            for i in 0..draws {
                                l.SetGraphicsRoot32BitConstant(0, i * groups + turn as u32 * 131, 0);
                                l.DispatchMesh(groups, 1, 1);
                            }
                        },
                    );
                    if turn > 0 {
                        least = least.min(took[0] * 1e3 / f64::from(draws * 8));
                    }
                }
                says.push_str(&format!("{least:8.1}"));
            }
            println!("  {says}  {name}");
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// What it costs that the card reads a draw's numbers itself, by how far apart they lie, in which memory, and whether it has them at hand.
#[test]
#[ignore = "a measurement"]
fn what_numbers_from_far_apart_cost() {
    let Some(gpu) = Gpu::get() else { return };
    let d = &gpu.device;
    let mesh = "struct V { float4 at : SV_Position; }; cbuffer W : register(b0) { uint4 w[6]; };
        [outputtopology(\"triangle\")] [numthreads(32, 1, 1)] void main(uint i : SV_GroupIndex, uint3 g : SV_GroupID, out vertices V v[32], out indices uint3 t[32]) {
            SetMeshOutputCounts(32, 32); v[i].at = float4(0.9 + 1e-9 * i, 0.9 + 1e-9 * (g.x + w[0].x), 0.5, 1); t[i] = uint3(i, (i + 1) & 31, (i + 2) & 31); }";
    let (Some(m), Some(p)) = (compiled("ms_6_6", mesh), compiled("ps_6_6", "float4 main(float4 at : SV_Position) : SV_Target { return at; }")) else { return };
    let root = signature(d, true, [24, 24], false);
    let state = pipeline(d, &root, true, &m, Some(&p), true, (true, D3D12_COMPARISON_FUNC_GREATER_EQUAL));
    let onto = Onto::new(&gpu, [2048, 2048]);
    let watch = Watch::new(&gpu);
    const DRAWS: u64 = 1024;
    const BYTES: u64 = 128 << 20;
    // SAFETY: plain creations and lists of our own, run to their end; the buffers hold what the calls read.
    unsafe {
        let argument = D3D12_INDIRECT_ARGUMENT_DESC { Type: D3D12_INDIRECT_ARGUMENT_TYPE_DISPATCH_MESH, ..Default::default() };
        let desc = D3D12_COMMAND_SIGNATURE_DESC { ByteStride: 12, NumArgumentDescs: 1, pArgumentDescs: &argument, NodeMask: 0 };
        let mut calls: Option<ID3D12CommandSignature> = None;
        d.CreateCommandSignature(&desc, None, &mut calls).unwrap();
        let calls = calls.unwrap();
        // (To push everything else out of the card's cache.)
        let others = [0, 1].map(|_| committed(d, D3D12_HEAP_TYPE_DEFAULT, BYTES, D3D12_RESOURCE_FLAG_NONE));
        println!("us of the card for a draw of one group, its numbers so many bytes apart: at hand, then not in the cache");
        for (name, kind) in [("card's memory", D3D12_HEAP_TYPE_DEFAULT), ("card's, the processor writes it", D3D12_HEAP_TYPE_GPU_UPLOAD), ("the PC's memory", D3D12_HEAP_TYPE_UPLOAD)] {
            for apart in [16u64, 32, 128, 256, 1024, 4096, 65536] {
                let numbers = committed(d, kind, DRAWS * apart, D3D12_RESOURCE_FLAG_NONE);
                let bytes: Vec<u8> = (0..DRAWS * apart / 4).flat_map(|_| 1u32.to_le_bytes()).collect();
                if kind == D3D12_HEAP_TYPE_DEFAULT {
                    gpu.write_buffer(&numbers, 0, &bytes);
                } else {
                    let mut to = std::ptr::null_mut();
                    numbers.Map(0, None, Some(&mut to)).unwrap();
                    std::ptr::copy_nonoverlapping(bytes.as_ptr(), to.cast::<u8>(), bytes.len());
                    numbers.Unmap(0, None);
                }
                let mut says = String::new();
                for cold in [false, true] {
                    let mut least = f64::MAX;
                    for turn in 0..=TIMES {
                        let took = watch.time(
                            |l| {
                                if cold {
                                    l.CopyBufferRegion(&others[turn & 1], 0, &others[1 - (turn & 1)], 0, BYTES);
                                }
                                onto.bind(l, false);
                                l.ClearDepthStencilView(onto.at[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                                l.SetGraphicsRootSignature(&root);
                                l.SetPipelineState(&state);
                                l.SetGraphicsRoot32BitConstant(0, 0, 0);
                            },
                            |l| (0..DRAWS).for_each(|i| l.ExecuteIndirect(&calls, 1, &numbers, i * apart, None, 0)),
                        );
                        if turn > 0 {
                            least = least.min(took[0] / DRAWS as f64);
                        }
                    }
                    says.push_str(&format!("{least:8.3}"));
                }
                println!("  {says}  {apart:6} bytes apart, {name}");
            }
        }
    }
    let said = gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}
