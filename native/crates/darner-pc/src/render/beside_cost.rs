//! Times for people: what is gained if neural rendering, the slide and the generated pictures run on a queue of their own beside the next frame, and whether
//! the pictures are the same there (measurements, not tests of anything). They need NVIDIA's files: `DARNER_DLSS_PATH` names their folder.
use std::any::Any;
use std::sync::Arc;
use std::time::Instant;

use windows::Win32::Graphics::Direct3D::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;
use windows::core::Interface;

use super::dlssg::{Feature, For, Work};
use super::generate::{self, Lie, View, turn};
use super::passes::{self, Pass};
use super::pipelines::tests::compiled;
use super::testgpu::{Gpu, committed};
use super::textures::{Tex, Textures};
use super::warp::{Picture, Warp};
use super::{dlss, neural, nvidia_files, warp};

const SIZE: [u32; 2] = [2560, 1440];
const PITCH: u32 = SIZE[0] * 4;
const FORMAT: DXGI_FORMAT = DXGI_FORMAT_R8G8B8A8_UNORM;
/// Frames on their way at once.
const RING: usize = 3;
const EACH: usize = 3;

/// Where the late work goes.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Way {
    Nowhere,
    /// Into the engine's queue, as before.
    Graphics,
    /// Into a queue for dispatches, of this priority.
    Beside(D3D12_COMMAND_QUEUE_PRIORITY),
    /// The same, and the engine's queue waits for it in the middle of the next frame.
    Halfway,
    /// Into another queue for everything.
    Second,
}

/// What the late work is.
#[derive(Clone, Copy, PartialEq, Debug)]
enum What {
    All,
    Neural,
    Generated,
    /// Computing of ours, so many dispatches.
    Ours(u32),
}

impl Way {
    fn kind(self) -> D3D12_COMMAND_LIST_TYPE {
        if matches!(self, Way::Beside(_) | Way::Halfway) { D3D12_COMMAND_LIST_TYPE_COMPUTE } else { D3D12_COMMAND_LIST_TYPE_DIRECT }
    }

    fn queue(self, gpu: &Gpu) -> ID3D12CommandQueue {
        let priority = match self {
            Way::Beside(priority) => priority,
            Way::Nowhere | Way::Graphics => return gpu.queue.clone(),
            Way::Second | Way::Halfway => D3D12_COMMAND_QUEUE_PRIORITY_NORMAL,
        };
        let desc = D3D12_COMMAND_QUEUE_DESC { Type: self.kind(), Priority: priority.0, ..Default::default() };
        // SAFETY: a plain creation.
        unsafe { gpu.device.CreateCommandQueue(&desc) }.expect("a queue")
    }
}

/// A list, what it needs, and two places for the card's clock.
struct Flight {
    allocator: ID3D12CommandAllocator,
    list: ID3D12GraphicsCommandList7,
    keeps: Vec<Box<dyn Any + Send>>,
}

fn flight(device: &ID3D12Device, kind: D3D12_COMMAND_LIST_TYPE) -> Flight {
    // SAFETY: plain creations.
    unsafe {
        let allocator: ID3D12CommandAllocator = device.CreateCommandAllocator(kind).unwrap();
        let list: ID3D12GraphicsCommandList = device.CreateCommandList(0, kind, &allocator, None).unwrap();
        list.Close().unwrap();
        Flight { allocator, list: list.cast().unwrap(), keeps: Vec::new() }
    }
}

impl Flight {
    fn begin(&mut self) -> ID3D12GraphicsCommandList7 {
        self.keeps.clear();
        // SAFETY: the card is through with both.
        unsafe {
            self.allocator.Reset().unwrap();
            self.list.Reset(&self.allocator, None).unwrap();
        }
        self.list.clone()
    }

    fn go(&self, queue: &ID3D12CommandQueue) {
        // SAFETY: a list of ours, closed here.
        unsafe {
            self.list.Close().expect("the list closes");
            queue.ExecuteCommandLists(&[Some(self.list.cast().unwrap())]);
        }
    }
}

// ---- The late work --------------------------------------------------------------------------------------------------------------------------

/// What the engine gives: pictures of a moving scene, their depth with a stencil, movements, and what each surface is.
struct Scene {
    pictures: Vec<ID3D12Resource>,
    depth: Arc<Tex>,
    vectors: Arc<Tex>,
    kinds: ID3D12Resource,
    _all: Textures,
}

/// Something with edges, waves, noise and large shapes, `n` steps further.
fn scene(x: u32, y: u32, n: u32) -> u32 {
    let (fx, fy) = ((x + 12 * n) as f32, y as f32);
    let hash = ((x + 12 * n).wrapping_mul(0x9e37_79b1) ^ y.wrapping_mul(0x85eb_ca77)).wrapping_mul(0xc2b2_ae3d);
    let noise = (hash >> 24) as f32 / 255.0 * 18.0;
    let wave = 90.0 + 60.0 * (fx / 137.0).sin() * (fy / 91.0).cos();
    let round = ((fx % 400.0 - 200.0).powi(2) + (fy % 360.0 - 180.0).powi(2)).sqrt();
    let (r, g, b) = match round {
        r if r < 90.0 => (200.0 - r, 150.0 - r * 0.7, 120.0 - r * 0.6),
        r if r < 96.0 => (20.0, 18.0, 22.0),
        _ if (x + 12 * n) % 211 < 9 => (60.0, 70.0, 60.0),
        _ => (wave * 0.7, wave, wave * 1.2),
    };
    let byte = |v: f32| (v + noise).clamp(0.0, 255.0) as u32;
    byte(r) | byte(g) << 8 | byte(b) << 16 | 0xff00_0000
}

impl Scene {
    fn new(gpu: &Gpu) -> Scene {
        let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(PITCH * SIZE[1]), D3D12_RESOURCE_FLAG_NONE);
        let fill = |to: &ID3D12Resource, format, texel: &dyn Fn(u32, u32) -> u32| {
            let bytes: Vec<u8> = (0..SIZE[1]).flat_map(|y| (0..SIZE[0]).map(move |x| (x, y))).flat_map(|(x, y)| texel(x, y).to_le_bytes()).collect();
            gpu.write_buffer(&rows, 0, &bytes);
            gpu.copy_rows(to, &rows, format, SIZE, PITCH, true);
        };
        let all = Textures::new(&gpu.device).unwrap();
        let of = |object: usize, format, flags| all.of(object, &[3, 0, 0, 0, SIZE[0], 0, SIZE[1], 1 | 1 << 16, format, 1, 0, 0, flags, 0]).unwrap();
        let (depth, vectors) = (of(0x300, 19, 2), of(0x400, 34, 5));
        fill(&depth.resource, DXGI_FORMAT_R32_TYPELESS, &|x, y| (0.002 + 0.0001 * ((x / 200 + y / 180) % 7) as f32).to_bits());
        // (Twelve pixels to the left, as halves.)
        fill(&vectors.resource, DXGI_FORMAT_R16G16_FLOAT, &|_, _| 0x4a00);
        let kinds = passes::texture(&gpu.device, SIZE, DXGI_FORMAT_R32_UINT).unwrap();
        fill(&kinds, DXGI_FORMAT_R32_UINT, &|x, y| (x / 160 + y / 90) % 30 | 128 << 5 | 40 << 25);
        let pictures = (0..6)
            .map(|n| {
                let made = passes::texture(&gpu.device, SIZE, FORMAT).unwrap();
                fill(&made, FORMAT, &|x, y| scene(x, y, n));
                made
            })
            .collect();
        Scene { pictures, depth, vectors, kinds, _all: all }
    }
}

/// Ours for a frame.
struct Set {
    seen: ID3D12Resource,
    copies: Arc<generate::Copies>,
    kinds: ID3D12Resource,
    real: ID3D12Resource,
    generated: Vec<ID3D12Resource>,
}

struct Late {
    sets: Vec<Set>,
    warp: Warp,
    feature: Option<Arc<Feature>>,
    earlier: Option<View>,
}

impl Late {
    fn new(gpu: &Gpu) -> Late {
        let one = |format, flags| generate::texture(&gpu.device, &generate::plain(SIZE, format, flags)).unwrap();
        let written = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS;
        let set = |_| Set {
            seen: one(FORMAT, D3D12_RESOURCE_FLAG_NONE),
            copies: Arc::new(generate::Copies::for_tests(one(DXGI_FORMAT_R32G8X24_TYPELESS, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL), one(DXGI_FORMAT_R16G16_FLOAT, D3D12_RESOURCE_FLAG_NONE))),
            kinds: one(DXGI_FORMAT_R32_UINT, written),
            real: one(FORMAT, D3D12_RESOURCE_FLAG_NONE),
            generated: (0..EACH).map(|_| one(FORMAT, written)).collect(),
        };
        Late { sets: (0..RING).map(set).collect(), warp: Warp::default(), feature: None, earlier: None }
    }

    /// What has to be on the engine's queue: the frame's picture, depth, movements and kinds go into textures of ours.
    fn copies(&self, list: &ID3D12GraphicsCommandList7, scene: &Scene, n: usize) {
        let set = &self.sets[n % RING];
        let to = [&set.seen, &set.copies.depth, &set.copies.vectors, &set.kinds];
        let from = [&scene.pictures[n % scene.pictures.len()], &scene.depth.resource, &scene.vectors.resource, &scene.kinds];
        // SAFETY: an open list; all are at home and stay.
        unsafe {
            turn(list, &to, Lie::Home, Lie::CopiedInto);
            to.iter().zip(from).for_each(|(to, from)| list.CopyResource(*to, from));
            turn(list, &to, Lie::CopiedInto, Lie::Home);
        }
    }

    /// The rest, as `State::make` has it.
    fn record(&mut self, gpu: &Gpu, list: &ID3D12GraphicsCommandList7, n: usize, what: What, keeps: &mut Vec<Box<dyn Any + Send>>) {
        let set = &self.sets[n % RING];
        let reset = self.earlier.is_none();
        let said = generate::Said { render: SIZE, vectors_size: SIZE, reset, ..generate::tests::SAID_LARGE };
        let view = generate::tests::view_at(n as f32 * 0.02);
        let made = if what == What::Generated {
            set.seen.clone()
        } else {
            neural::gives(&set.copies, said, Some(set.kinds.clone()));
            // SAFETY: an open list; what it names is kept.
            unsafe { neural::over(&gpu.device, list, &set.seen, None, keeps) }.expect("neural rendering works").0
        };
        // SAFETY: as above.
        unsafe {
            turn(list, &[&set.real], Lie::Home, Lie::CopiedInto);
            list.CopyResource(&set.real, &made);
            turn(list, &[&set.real], Lie::CopiedInto, Lie::Home);
        }
        keeps.push(Box::new(made));
        if what == What::Neural {
            self.earlier = Some(view);
            return;
        }
        let inputs = generate::Inputs { copies: set.copies.clone(), said, view: Some(view), consumed: Default::default() };
        let of = Picture { texture: &set.real, size: SIZE, format: FORMAT };
        let field = self.warp.before_generated(&gpu.device, list, of, &inputs, &view, reset, keeps);
        let field = field.as_ref();
        let feature = self.feature.get_or_insert_with(|| Arc::new(Feature::new(list, For { size: SIZE, format: FORMAT, render: SIZE }).expect("frame generation")));
        let reads: Vec<_> = [&set.real, &set.copies.depth, &set.copies.vectors].into_iter().chain(field.into_iter().flat_map(warp::Told::reads)).collect();
        let writes: Vec<_> = set.generated.iter().collect();
        let earlier = self.earlier.as_ref().unwrap_or(&view);
        let work = Work { feature, picture: &set.real, into: &set.generated, inputs: &inputs, view: &view, earlier, reset, bright: false, field };
        // SAFETY: as above.
        unsafe {
            turn(list, &reads, Lie::Home, Lie::Read);
            turn(list, &writes, Lie::Home, Lie::Written);
            work.record(list).expect("pictures between the frames");
            turn(list, &writes, Lie::Written, Lie::Home);
            turn(list, &reads, Lie::Read, Lie::Home);
        }
        keeps.push(Box::new(feature.clone()));
        self.earlier = Some(field.map_or(view, |told| told.view));
    }
}

/// Neural rendering begins anew: its model is made in the next list.
fn afresh(gpu: &Gpu) {
    neural::ask(false);
    // SAFETY: nothing is recorded: it only lets go of what it had.
    gpu.run(|l| assert!(unsafe { neural::over(&gpu.device, l, &committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 256, D3D12_RESOURCE_FLAG_NONE), None, &mut Vec::new()) }.is_none()));
    neural::ask(true);
}

fn begins() -> Option<Gpu> {
    let gpu = Gpu::get()?;
    println!("NGX: {:?}", dlss::prepare(&gpu.device, &nvidia_files::folders()));
    generate::ask(EACH as u32);
    warp::ask(true);
    assert_eq!(generate::wanted(), Ok(EACH as u32));
    Some(gpu)
}

// ---- The made-up frame ------------------------------------------------------------------------------------------------------------------------

/// Shadow maps, a scene with six targets, and computing, each of so many pieces.
struct Load {
    root: ID3D12RootSignature,
    shadow: ID3D12PipelineState,
    scene: ID3D12PipelineState,
    light: Pass,
    points: ID3D12Resource,
    targets: Vec<ID3D12Resource>,
    _views: [ID3D12DescriptorHeap; 2],
    rtv: Vec<D3D12_CPU_DESCRIPTOR_HANDLE>,
    dsv: [D3D12_CPU_DESCRIPTOR_HANDLE; 2],
    lit: [ID3D12Resource; 2],
    read: [ID3D12Resource; 3],
}

const POINTS: u32 = 1 << 20;

/// Triangles in a grid that covers all, three corners from memory, moved by the instance.
fn corners(size: &str) -> String {
    format!(
        "struct W {{ uint n; uint grid; uint salt; uint more; }}; ConstantBuffer<W> w : register(b0); StructuredBuffer<float4> p : register(t0);
        struct V {{ float4 at : SV_Position; float4 a : A; float4 b : B; }};
        V main(uint v : SV_VertexID, uint i : SV_InstanceID) {{
            uint t = v / 3 + i * 128 + w.salt * 1237; uint c = v % 3;
            float4 m = p[(t * 3 + c) & {mask}]; float4 q = p[(t * 7 + c * 5) & {mask}];
            float2 cell = float2(t % w.grid, (t / w.grid) % w.grid) / w.grid * 2 - 1;
            V o; o.at = float4(cell + (float2(c == 1, c == 2) + m.xy * 0.2) * {size} / w.grid, 0.2 + 0.6 * frac(m.z + w.salt * 0.37), 1);
            o.a = m; o.b = q; return o; }}",
        mask = POINTS - 1
    )
}

impl Load {
    fn new(gpu: &Gpu) -> Load {
        let d = &gpu.device;
        let shadow = compiled("vs_6_6", &corners("2.0")).expect("dxc");
        let wide = compiled("vs_6_6", &corners("4.0")).expect("dxc");
        let pixel = compiled(
            "ps_6_6",
            &format!(
                "StructuredBuffer<float4> p : register(t0); struct V {{ float4 at : SV_Position; float4 a : A; float4 b : B; }}; struct O {{ float4 t[6] : SV_Target0; }};
                O main(V v) {{ float4 s = v.a; uint2 at = uint2(v.at.xy);
                    [loop] for (uint n = 0; n < 6; n++) {{ s += p[(at.x * 13 + at.y * 2560 + n * 4099 + uint(v.b.x * 64)) & {mask}] * sin(s.yzwx + v.b); }}
                    O o; o.t[0] = s; o.t[1] = s.yzwx; o.t[2] = normalize(s); o.t[3] = s * s; o.t[4] = v.a; o.t[5] = v.b; return o; }}",
                mask = POINTS - 1
            ),
        )
        .expect("dxc");
        let light = compiled(
            "cs_6_6",
            "struct W { uint n; uint taps; uint a; uint b; }; ConstantBuffer<W> w : register(b0); Texture2D<float4> t[3] : register(t0); RWTexture2D<float4> o : register(u0); SamplerState s : register(s0);
            [numthreads(8, 8, 1)] void main(uint3 i : SV_DispatchThreadID) { float2 at = (i.xy + 0.5) / float2(2560, 1440); float4 c = 0;
                [loop] for (uint n = 0; n < w.taps; n++) { float2 by = float2(sin(n * 2.4 + w.n), cos(n * 2.4 + w.n)) * (n + 1) * 0.0015; c += t[0].SampleLevel(s, at + by, 0) * exp(-c * 0.1) + t[1].SampleLevel(s, at - by, 0) * t[2].SampleLevel(s, at + by.yx, 0); }
                o[i.xy] = c / w.taps; }",
        )
        .expect("dxc");
        let parameters = [
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_32BIT_CONSTANTS,
                Anonymous: D3D12_ROOT_PARAMETER_0 { Constants: D3D12_ROOT_CONSTANTS { Num32BitValues: 4, ..Default::default() } },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
            D3D12_ROOT_PARAMETER {
                ParameterType: D3D12_ROOT_PARAMETER_TYPE_SRV,
                Anonymous: D3D12_ROOT_PARAMETER_0 { Descriptor: D3D12_ROOT_DESCRIPTOR::default() },
                ShaderVisibility: D3D12_SHADER_VISIBILITY_ALL,
            },
        ];
        let desc = D3D12_ROOT_SIGNATURE_DESC { NumParameters: 2, pParameters: parameters.as_ptr(), ..Default::default() };
        let formats = [DXGI_FORMAT_R11G11B10_FLOAT, FORMAT, FORMAT, FORMAT, DXGI_FORMAT_R16G16_FLOAT, FORMAT];
        let points = committed(d, D3D12_HEAP_TYPE_DEFAULT, u64::from(POINTS) * 16, D3D12_RESOURCE_FLAG_NONE);
        let mut last = 1u32;
        let numbers: Vec<u8> = (0..POINTS * 4)
            .flat_map(|_| {
                last = last.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
                ((last >> 8) as f32 / (1u32 << 24) as f32).to_le_bytes()
            })
            .collect();
        gpu.write_buffer(&points, 0, &numbers);
        let target = |size, format, flags, layout| -> ID3D12Resource {
            let desc = generate::plain(size, format, flags);
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
            let mut made = None;
            // SAFETY: a plain creation.
            unsafe { d.cast::<ID3D12Device10>().unwrap().CreateCommittedResource3(&heap, D3D12_HEAP_FLAG_NONE, &desc, layout, None, None, None, &mut made) }.unwrap();
            made.unwrap()
        };
        let mut targets: Vec<_> = formats.iter().map(|&f| target(SIZE, f, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET, D3D12_BARRIER_LAYOUT_RENDER_TARGET)).collect();
        let deep = |size| target(size, DXGI_FORMAT_D32_FLOAT, D3D12_RESOURCE_FLAG_ALLOW_DEPTH_STENCIL, D3D12_BARRIER_LAYOUT_DEPTH_STENCIL_WRITE);
        // SAFETY: descriptions that live for the calls, programs of ours, views in heaps with room.
        unsafe {
            let mut blob: Option<ID3DBlob> = None;
            D3D12SerializeRootSignature(&desc, D3D_ROOT_SIGNATURE_VERSION_1, &mut blob, None).unwrap();
            let blob = blob.unwrap();
            let root: ID3D12RootSignature = d.CreateRootSignature(0, std::slice::from_raw_parts(blob.GetBufferPointer().cast(), blob.GetBufferSize())).unwrap();
            let code = |c: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: c.as_ptr().cast(), BytecodeLength: c.len() };
            let state = |vs: &[u8], ps: Option<&[u8]>| -> ID3D12PipelineState {
                let mut desc = D3D12_GRAPHICS_PIPELINE_STATE_DESC {
                    pRootSignature: std::mem::ManuallyDrop::new(Some(root.clone())),
                    VS: code(vs),
                    PS: ps.map(code).unwrap_or_default(),
                    SampleMask: u32::MAX,
                    RasterizerState: D3D12_RASTERIZER_DESC { FillMode: D3D12_FILL_MODE_SOLID, CullMode: D3D12_CULL_MODE_NONE, DepthClipEnable: true.into(), ..Default::default() },
                    DepthStencilState: D3D12_DEPTH_STENCIL_DESC { DepthEnable: true.into(), DepthWriteMask: D3D12_DEPTH_WRITE_MASK_ALL, DepthFunc: D3D12_COMPARISON_FUNC_GREATER, ..Default::default() },
                    DSVFormat: DXGI_FORMAT_D32_FLOAT,
                    PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
                    SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                    ..Default::default()
                };
                if ps.is_some() {
                    desc.NumRenderTargets = 6;
                    for (i, format) in formats.iter().enumerate() {
                        desc.RTVFormats[i] = *format;
                        desc.BlendState.RenderTarget[i].RenderTargetWriteMask = 15;
                    }
                }
                let made = d.CreateGraphicsPipelineState(&desc).unwrap();
                std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
                made
            };
            let heap = |kind, n| -> ID3D12DescriptorHeap { d.CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: kind, NumDescriptors: n, ..Default::default() }).unwrap() };
            let views = [heap(D3D12_DESCRIPTOR_HEAP_TYPE_RTV, 6), heap(D3D12_DESCRIPTOR_HEAP_TYPE_DSV, 2)];
            let at = |heap: &ID3D12DescriptorHeap, kind, n: usize| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: heap.GetCPUDescriptorHandleForHeapStart().ptr + n * d.GetDescriptorHandleIncrementSize(kind) as usize };
            let rtv: Vec<_> = (0..6).map(|n| at(&views[0], D3D12_DESCRIPTOR_HEAP_TYPE_RTV, n)).collect();
            targets.iter().zip(&rtv).for_each(|(t, v)| d.CreateRenderTargetView(t, None, *v));
            let dsv = [0, 1].map(|n| at(&views[1], D3D12_DESCRIPTOR_HEAP_TYPE_DSV, n));
            for (size, view) in [([2048, 2048], dsv[0]), (SIZE, dsv[1])] {
                let made = deep(size);
                d.CreateDepthStencilView(&made, None, view);
                targets.push(made);
            }
            let texture = |f| passes::texture(d, SIZE, f).unwrap();
            Load {
                shadow: state(&shadow, None),
                scene: state(&wide, Some(&pixel)),
                root,
                light: Pass::new(d, &light, 4, 3, 1).unwrap(),
                points,
                targets,
                _views: views,
                rtv,
                dsv,
                lit: [texture(DXGI_FORMAT_R16G16B16A16_FLOAT), texture(DXGI_FORMAT_R16G16B16A16_FLOAT)],
                read: [texture(DXGI_FORMAT_R16G16B16A16_FLOAT), texture(FORMAT), texture(DXGI_FORMAT_R16G16B16A16_FLOAT)],
            }
        }
    }

    /// So many draws into shadow maps, into six targets, and dispatches over the whole picture.
    fn record(&mut self, gpu: &Gpu, list: &ID3D12GraphicsCommandList7, [shadows, draws, lights]: [u32; 3]) {
        // SAFETY: an open list of the graphics queue's kind; all it names stays.
        unsafe {
            let draw = |[w, h]: [u32; 2], many: u32, grid: u32| {
                list.RSSetViewports(&[D3D12_VIEWPORT { Width: w as f32, Height: h as f32, MaxDepth: 1.0, ..Default::default() }]);
                list.RSSetScissorRects(&[windows::Win32::Foundation::RECT { right: w as i32, bottom: h as i32, ..Default::default() }]);
                list.IASetPrimitiveTopology(D3D_PRIMITIVE_TOPOLOGY_TRIANGLELIST);
                for n in 0..many {
                    list.SetGraphicsRoot32BitConstants(0, 4, [n, grid, n % 64, 0].as_ptr().cast(), 0);
                    list.DrawInstanced(384, 64, 0, 0);
                }
            };
            list.SetGraphicsRootSignature(&self.root);
            list.SetGraphicsRootShaderResourceView(1, self.points.GetGPUVirtualAddress());
            if shadows > 0 {
                list.SetPipelineState(&self.shadow);
                for part in 0..4 {
                    list.ClearDepthStencilView(self.dsv[0], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                    list.OMSetRenderTargets(0, None, false, Some(&self.dsv[0]));
                    draw([2048, 2048], shadows / 4 + u32::from(part < shadows % 4), 900);
                }
            }
            if draws > 0 {
                list.SetPipelineState(&self.scene);
                list.ClearDepthStencilView(self.dsv[1], D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                list.OMSetRenderTargets(6, Some(self.rtv.as_ptr()), false, Some(&self.dsv[1]));
                draw(SIZE, draws, 360);
            }
        }
        for n in 0..lights {
            let into = &self.lit[n as usize % 2];
            // SAFETY: as above.
            unsafe { turn(list, &[into], Lie::Home, Lie::Written) };
            let formats = [DXGI_FORMAT_R16G16B16A16_FLOAT, FORMAT, DXGI_FORMAT_R16G16B16A16_FLOAT];
            let reads: Vec<_> = self.read.iter().zip(formats).map(|(t, f)| Some((t, f))).collect();
            self.light.run(&gpu.device, list, &[n, 12, 0, 0], &reads, &[(into, DXGI_FORMAT_R16G16B16A16_FLOAT)], SIZE.map(|n| n.div_ceil(8)));
            // SAFETY: as above.
            unsafe { turn(list, &[into], Lie::Written, Lie::Home) };
        }
    }
}

// ---- The measurements ------------------------------------------------------------------------------------------------------------------------

/// Stamps of the card's: two for each list, by the frame's place in the ring.
struct Stamps {
    heap: ID3D12QueryHeap,
    answers: ID3D12Resource,
    seen: *const u64,
    rate: f64,
}

impl Stamps {
    fn new(gpu: &Gpu) -> Stamps {
        let count = 4 * RING as u32;
        let answers = committed(&gpu.device, D3D12_HEAP_TYPE_READBACK, u64::from(count) * 8, D3D12_RESOURCE_FLAG_NONE);
        let mut heap: Option<ID3D12QueryHeap> = None;
        let mut seen = std::ptr::null_mut();
        // SAFETY: plain creations; it stays mapped as long as it lives.
        unsafe {
            gpu.device.CreateQueryHeap(&D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: count, NodeMask: 0 }, &mut heap).unwrap();
            answers.Map(0, None, Some(&mut seen)).unwrap();
            Stamps { heap: heap.unwrap(), answers, seen: seen as *const u64, rate: gpu.queue.GetTimestampFrequency().unwrap() as f64 / 1000.0 }
        }
    }

    /// `which`: 0 for the graphics queue's list, 1 for the late one's.
    fn begin(&self, list: &ID3D12GraphicsCommandList7, place: usize, which: usize) {
        // SAFETY: an open list; a place inside the heap.
        unsafe { list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, (4 * place + 2 * which) as u32) };
    }

    fn end(&self, list: &ID3D12GraphicsCommandList7, place: usize, which: usize) {
        let first = (4 * place + 2 * which) as u32;
        // SAFETY: as above; the answers have a place for each.
        unsafe {
            list.EndQuery(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, first + 1);
            list.ResolveQueryData(&self.heap, D3D12_QUERY_TYPE_TIMESTAMP, first, 2, &self.answers, u64::from(first) * 8);
        }
    }

    /// Beginning and end, in ticks.
    fn of(&self, place: usize, which: usize) -> [u64; 2] {
        // SAFETY: the card is through with the list that wrote them.
        unsafe { std::slice::from_raw_parts(self.seen.add(4 * place + 2 * which), 2).try_into().unwrap() }
    }
}

/// What a run of frames came to, in milliseconds: from one frame to the next (the middle one of all), the graphics queue's list, the late one from its
/// beginning to its end, and from the end of the frame's own work to the end of the late one.
#[derive(Debug)]
struct Came {
    frame: f64,
    mean: f64,
    graphics: f64,
    late: f64,
    ready: f64,
}

/// Where Ray Reconstruction is worked out: not at all, last on the engine's queue, or first in the late work.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Rays {
    No,
    Own,
    Late,
}

fn frames(gpu: &Gpu, scene: &Scene, load: &mut Load, way: Way, what: What, pieces: [[u32; 3]; 2], count: usize) -> Came {
    frames_with(gpu, scene, load, way, what, pieces, count, Rays::No)
}

#[allow(clippy::too_many_arguments)]
fn frames_with(gpu: &Gpu, scene: &Scene, load: &mut Load, way: Way, what: What, pieces: [[u32; 3]; 2], count: usize, where_rays: Rays) -> Came {
    let mut rays = (where_rays != Rays::No).then(|| dlss::tests::RaysAlone::new(gpu, 6));
    let queue = way.queue(gpu);
    afresh(gpu);
    let mut late = Late::new(gpu);
    let mut ours = Load::new(gpu);
    let stamps = Stamps::new(gpu);
    let mut first: Vec<_> = (0..RING).map(|_| flight(&gpu.device, D3D12_COMMAND_LIST_TYPE_DIRECT)).collect();
    let mut before: Vec<_> = (0..RING).map(|_| flight(&gpu.device, D3D12_COMMAND_LIST_TYPE_DIRECT)).collect();
    let mut second: Vec<_> = (0..RING).map(|_| flight(&gpu.device, way.kind())).collect();
    // SAFETY: plain creations.
    let [ready, done]: [ID3D12Fence; 2] = [(); 2].map(|()| unsafe { gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.unwrap());
    let (mut frames, mut graphics, mut lates, mut readies) = (Vec::new(), Vec::new(), Vec::new(), Vec::new());
    let mut ends: Option<u64> = None;
    let begins = count / 6;
    for n in 0..count + RING {
        let place = n % RING;
        if n >= RING {
            // SAFETY: a fence of ours; without an event the call itself waits.
            unsafe { [&ready, &done].iter().for_each(|f| f.SetEventOnCompletion((n - RING + 1) as u64, Default::default()).unwrap()) };
            if n - RING >= begins {
                let ms = |ticks: u64| ticks as f64 / stamps.rate;
                let own = stamps.of(place, 0);
                graphics.push(ms(own[1] - own[0]));
                let mut end = own[1];
                if way != Way::Nowhere {
                    let of = stamps.of(place, 1);
                    lates.push(ms(of[1] - of[0]));
                    readies.push(ms(of[1].saturating_sub(own[1])));
                    end = of[1];
                }
                if let Some(before) = ends.replace(end) {
                    frames.push(ms(end.saturating_sub(before)));
                }
            }
        }
        if n >= count {
            continue;
        }
        let begun = before[place].begin();
        stamps.begin(&begun, place, 0);
        load.record(gpu, &begun, pieces[0]);
        before[place].go(&gpu.queue);
        if way == Way::Halfway && n > 0 {
            // SAFETY: a fence of ours; what signals it was sent before.
            unsafe { gpu.queue.Wait(&done, n as u64) }.unwrap();
        }
        let f = &mut first[place];
        let list = f.begin();
        load.record(gpu, &list, pieces[1]);
        if let Some(rays) = rays.as_mut().filter(|_| where_rays == Rays::Own) {
            rays.record(&list);
        }
        late.copies(&list, scene, n);
        stamps.end(&list, place, 0);
        f.go(&gpu.queue);
        // SAFETY: fences of ours, queues of one device.
        unsafe { gpu.queue.Signal(&ready, n as u64 + 1) }.unwrap();
        if way != Way::Nowhere {
            let f = &mut second[place];
            let list = f.begin();
            stamps.begin(&list, place, 1);
            let mut keeps = Vec::new();
            if let Some(rays) = rays.as_mut().filter(|_| where_rays == Rays::Late) {
                rays.record(&list);
            }
            match what {
                What::Ours(many) => ours.record(gpu, &list, [0, 0, many]),
                what => late.record(gpu, &list, n, what, &mut keeps),
            }
            stamps.end(&list, place, 1);
            f.keeps = keeps;
            // SAFETY: as above.
            unsafe { queue.Wait(&ready, n as u64 + 1) }.unwrap();
            f.go(&queue);
        }
        // SAFETY: as above.
        unsafe { queue.Signal(&done, n as u64 + 1) }.unwrap();
    }
    // SAFETY: a plain question.
    unsafe { gpu.device.GetDeviceRemovedReason() }.expect("the device is there");
    let mean = |v: &[f64]| v.iter().sum::<f64>() / v.len().max(1) as f64;
    let all = mean(&frames);
    frames.sort_by(f64::total_cmp);
    Came { frame: frames[frames.len() / 2], mean: all, graphics: mean(&graphics), late: mean(&lates), ready: mean(&readies) }
}

/// So many pieces of a kind take about `want` milliseconds.
fn tuned(gpu: &Gpu, load: &mut Load, kind: usize, want: f64) -> u32 {
    let stamps = Stamps::new(gpu);
    let mut many = 8u32;
    for _ in 0..6 {
        let mut least = f64::MAX;
        for _ in 0..12 {
            let mut pieces = [0; 3];
            pieces[kind] = many;
            gpu.run(|l| {
                stamps.begin(l, 0, 0);
                load.record(gpu, l, pieces);
                stamps.end(l, 0, 0);
            });
            let [from, to] = stamps.of(0, 0);
            least = least.min((to - from) as f64 / stamps.rate);
        }
        many = ((f64::from(many) * want / least).round() as u32).clamp(1, 6000);
    }
    many
}

#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_the_late_work_gains_beside_the_next_frame() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    let count = std::env::var("BESIDE_FRAMES").ok().and_then(|n| n.parse().ok()).unwrap_or(200usize);
    let ms = |ways: [f64; 3], load: &mut Load| -> [u32; 3] { [0, 1, 2].map(|k| if ways[k] > 0.0 { tuned(&gpu, load, k, ways[k]) } else { 0 }) };
    let half = ms([5.0, 6.0, 4.0], &mut load);
    let rest = ms([0.0, 0.0, 14.0], &mut load);
    println!("the first half: {half:?} (shadow draws, scene draws, dispatches); the rest: {rest:?}");
    let none = [0; 3];
    let kinds = [("nothing", [none; 2]), ("a first half of 15 ms", [half, none]), ("  and 14 ms of computing behind it", [half, rest])];
    let alone = [("15 ms of shadow maps", ms([15.0, 0.0, 0.0], &mut load)), ("15 ms of a scene with six targets", ms([0.0, 15.0, 0.0], &mut load)), ("15 ms of computing", ms([0.0, 0.0, 15.0], &mut load))];
    let kinds: Vec<_> = kinds.into_iter().chain(alone.map(|(name, p)| (name, [p, none]))).collect();
    use Way::*;
    let ways = [Nowhere, Graphics, Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL), Beside(D3D12_COMMAND_QUEUE_PRIORITY_HIGH), Second, Graphics, Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL)];
    let warm = Instant::now();
    frames(&gpu, &scene, &mut load, Graphics, What::All, [half, rest], 120);
    println!("(warm after {:?})", warm.elapsed());
    for (name, pieces) in kinds {
        println!("{name}:");
        for way in ways {
            let c = frames(&gpu, &scene, &mut load, way, What::All, pieces, count);
            println!(
                "  a frame {:6.2} ms (mean {:6.2}), the graphics list {:6.2}, the late work {:6.2}, ready {:6.2} after the frame's own  {way:?}",
                c.frame, c.mean, c.graphics, c.late, c.ready
            );
        }
    }
    println!("{:?}", gpu.complaints());
}

/// What each of the models in NVIDIA's files costs alone on the card, for a picture of 2560x1440 (`auto`, A and B of neural rendering; the generated pictures).
#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_each_model_costs() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    let none = [[0; 3]; 2];
    for round in 0..2 {
        for (name, preset) in [("auto", 0.0), ("A", 1.0), ("B", 2.0)] {
            neural::tune(darner_game::settings::Neural::Preset, preset);
            let c = frames(&gpu, &scene, &mut load, Way::Graphics, What::Neural, none, 150);
            println!("neural rendering, model {name}: {:.2} ms, {} ({round})", c.late, neural::status());
        }
        let c = frames(&gpu, &scene, &mut load, Way::Graphics, What::Generated, none, 150);
        println!("the slide and {EACH} generated pictures: {:.2} ms ({round})", c.late);
    }
    println!("{:?}", gpu.complaints());
}

/// What is gained if Ray Reconstruction goes beside the next frame too, with a frame of about the game's own weight.
#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_the_rays_gain_beside_the_next_frame() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    let first = [4.0, 4.0, 2.0].iter().enumerate().map(|(k, &ms)| tuned(&gpu, &mut load, k, ms)).collect::<Vec<_>>();
    let rest = [tuned(&gpu, &mut load, 0, 1.0), tuned(&gpu, &mut load, 1, 2.0), tuned(&gpu, &mut load, 2, 10.0)];
    let pieces = [[first[0], first[1], first[2]], rest];
    let beside = Way::Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL);
    frames(&gpu, &scene, &mut load, Way::Graphics, What::All, pieces, 120);
    for round in 0..2 {
        for (name, way, rays) in [
            ("the frame's own work alone", Way::Nowhere, Rays::No),
            ("all on the engine's queue", Way::Graphics, Rays::Own),
            ("as now: only the rest beside", beside, Rays::Own),
            ("the rays beside as well", beside, Rays::Late),
        ] {
            let c = frames_with(&gpu, &scene, &mut load, way, What::All, pieces, 150, rays);
            println!(
                "a frame {:6.2} ms (mean {:6.2}), the graphics list {:6.2}, the late work {:6.2}, ready {:6.2} after the frame's own  {name} ({round})",
                c.frame, c.mean, c.graphics, c.late, c.ready
            );
        }
    }
    println!("{:?}", gpu.complaints());
}

/// Where the least delay is to be had for the most gain: parts of the work, computing of ours in its place, and a wait in the middle of the next frame.
#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_makes_the_late_work_slow_beside_the_next_frame() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    let half = [5.0, 6.0, 4.0].iter().enumerate().map(|(k, &ms)| tuned(&gpu, &mut load, k, ms)).collect::<Vec<_>>();
    let rest = [0, 0, tuned(&gpu, &mut load, 2, 14.0)];
    let pieces = [[half[0], half[1], half[2]], rest];
    println!("{pieces:?}");
    // (The highest priority of all is for whoever Windows lets have it.)
    let desc = D3D12_COMMAND_QUEUE_DESC { Type: D3D12_COMMAND_LIST_TYPE_COMPUTE, Priority: D3D12_COMMAND_QUEUE_PRIORITY_GLOBAL_REALTIME.0, ..Default::default() };
    // SAFETY: a plain creation.
    let most = unsafe { gpu.device.CreateCommandQueue::<ID3D12CommandQueue>(&desc) };
    println!("a queue of the highest priority: {:?}", most.as_ref().map(|_| "there"));
    let beside = Way::Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL);
    let real = Way::Beside(D3D12_COMMAND_QUEUE_PRIORITY_GLOBAL_REALTIME);
    frames(&gpu, &scene, &mut load, Way::Graphics, What::All, pieces, 120);
    for what in [What::All, What::Neural, What::Generated] {
        println!("{what:?}:");
        for way in [Way::Graphics, beside, Way::Halfway].into_iter().chain(most.is_ok().then_some(real)) {
            let c = frames(&gpu, &scene, &mut load, way, what, pieces, 150);
            println!(
                "  a frame {:6.2} ms (mean {:6.2}), the graphics list {:6.2}, the late work {:6.2}, ready {:6.2} after the frame's own  {way:?}",
                c.frame, c.mean, c.graphics, c.late, c.ready
            );
        }
    }
    println!("{:?}", gpu.complaints());
}

/// The last pictures of a run of frames: what is shown of the frame, and those before it.
fn pictures(gpu: &Gpu, scene: &Scene, load: Option<(&mut Load, [u32; 3])>, way: Way, count: usize) -> Vec<Vec<u8>> {
    let queue = way.queue(gpu);
    afresh(gpu);
    let mut late = Late::new(gpu);
    let mut load = load;
    let mut lists: Vec<_> = (0..RING).map(|_| [flight(&gpu.device, D3D12_COMMAND_LIST_TYPE_DIRECT), flight(&gpu.device, way.kind())]).collect();
    // SAFETY: plain creations.
    let [ready, done]: [ID3D12Fence; 2] = [(); 2].map(|()| unsafe { gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.unwrap());
    for n in 0..count {
        let [first, second] = &mut lists[n % RING];
        let signal = n as u64 + 1;
        // SAFETY: fences of ours, queues of one device; lists begin anew when the card is through with them.
        unsafe {
            if n >= RING {
                [&ready, &done].iter().for_each(|f| f.SetEventOnCompletion(signal - RING as u64, Default::default()).unwrap());
            }
            let list = first.begin();
            if let Some((load, pieces)) = &mut load {
                load.record(gpu, &list, *pieces);
            }
            late.copies(&list, scene, n);
            first.go(&gpu.queue);
            gpu.queue.Signal(&ready, signal).unwrap();
            let list = second.begin();
            let mut keeps = Vec::new();
            late.record(gpu, &list, n, What::All, &mut keeps);
            second.keeps = keeps;
            queue.Wait(&ready, signal).unwrap();
            second.go(&queue);
            queue.Signal(&done, signal).unwrap();
        }
    }
    // SAFETY: as above.
    unsafe { done.SetEventOnCompletion(count as u64, Default::default()).unwrap() };
    let set = &late.sets[(count - 1) % RING];
    let rows = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(PITCH * SIZE[1]), D3D12_RESOURCE_FLAG_NONE);
    let read = |from: &ID3D12Resource| {
        gpu.copy_rows(from, &rows, FORMAT, SIZE, PITCH, false);
        gpu.read_buffer(&rows, 0, u64::from(PITCH * SIZE[1]))
    };
    std::iter::once(&set.seen).chain(std::iter::once(&set.real)).chain(&set.generated).map(read).collect()
}

/// How many bytes differ, the most by which, and the mean.
fn apart(a: &[u8], b: &[u8]) -> String {
    let (n, most, sum) = a.iter().zip(b).fold((0u64, 0u8, 0u64), |(n, most, sum), (a, b)| {
        let by = a.abs_diff(*b);
        (n + u64::from(by > 0), most.max(by), sum + u64::from(by))
    });
    if n == 0 { "the same".into() } else { format!("{:.3} % of the bytes, by up to {most}, {:.5} in the mean", n as f64 / a.len() as f64 * 100.0, sum as f64 / a.len() as f64) }
}

#[test]
#[ignore = "a comparison for people, with NVIDIA's files"]
fn whether_the_pictures_are_the_same_beside_the_next_frame() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    let (beside, normal) = (Way::Beside, D3D12_COMMAND_QUEUE_PRIORITY_NORMAL);
    let first = pictures(&gpu, &scene, None, Way::Graphics, 16);
    let names = ["what it is made of", "neural rendering", "generated 1", "generated 2", "generated 3"];
    println!("neural rendering changes {}", apart(&first[0], &first[1]));
    println!("the second generated one is not the frame's own: {}", apart(&first[1], &first[3]));
    for (name, way, busy) in [
        ("graphics again", Way::Graphics, false),
        ("beside", beside(normal), false),
        ("beside again", beside(normal), false),
        ("beside, high priority", beside(D3D12_COMMAND_QUEUE_PRIORITY_HIGH), false),
        ("beside, with a load on the graphics queue", beside(normal), true),
    ] {
        let load = busy.then_some((&mut load, [200, 60, 4]));
        let these = pictures(&gpu, &scene, load, way, 16);
        println!("{name}:");
        names.iter().zip(first.iter().zip(&these)).for_each(|(of, (a, b))| println!("  {of}: {}", apart(a, b)));
    }
    // Whether both queues' clocks are one.
    let queue = beside(normal).queue(&gpu);
    // SAFETY: plain questions.
    unsafe {
        let mut at = [(0u64, 0u64); 2];
        for (q, (card, pc)) in [&gpu.queue, &queue].into_iter().zip(&mut at) {
            q.GetClockCalibration(card, pc).unwrap();
        }
        println!("the clocks: {:?} and {:?} ticks a second; now {at:?}", gpu.queue.GetTimestampFrequency(), queue.GetTimestampFrequency());
    }
    println!("{:?}", gpu.complaints());
}

/// Where the structures for rays are built.
#[derive(Clone, Copy, PartialEq, Debug)]
enum Builds {
    No,
    /// In the engine's list, as the engine has them.
    There,
    /// On a queue for dispatches of this priority, while the engine's draws; it waits for them before the first ray.
    Beside(D3D12_COMMAND_QUEUE_PRIORITY),
}

/// Whether anything is gained if the structures for rays are built beside the drawing of their own frame, while the late work of the frame before goes on. The
/// engine's order leaves 4 to 6 ms between the builds and the first ray (`bench-mod`, ten frames).
#[test]
#[ignore = "a measurement, with NVIDIA's files"]
fn what_builds_gain_beside_the_drawing() {
    let Some(gpu) = begins() else { return };
    let scene = Scene::new(&gpu);
    let mut load = Load::new(&gpu);
    // Up to the builds; from there to the first ray; the rest.
    let mut part = |ways: [f64; 3]| -> [u32; 3] { [0, 1, 2].map(|k| if ways[k] > 0.0 { tuned(&gpu, &mut load, k, ways[k]) } else { 0 }) };
    let pieces = [part([4.0, 0.0, 3.0]), part([1.0, 3.5, 0.0]), part([0.0, 0.0, 11.0])];
    let street = super::rays_cost::Street::with(gpu, 1 | 2 | 8, 2 | 8, false, 5);
    let gpu = &street.gpu;
    println!("{pieces:?}");
    let normal = Builds::Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL);
    let high = Builds::Beside(D3D12_COMMAND_QUEUE_PRIORITY_HIGH);
    for round in 0..2 {
        for (late_work, builds) in
            [(true, Builds::No), (true, Builds::There), (true, normal), (true, high), (true, Builds::There), (false, Builds::No), (false, Builds::There), (false, normal)]
        {
            let c = with_builds(&street, gpu, &scene, &mut load, pieces, late_work, builds, 150);
            println!("  a frame {:6.2} ms (mean {:6.2}), the late work {}: {builds:?} ({round})", c.0, c.1, if late_work { "beside it" } else { "not there" });
        }
    }
    println!("{:?}", gpu.complaints());
}

#[allow(clippy::too_many_arguments)]
fn with_builds(street: &super::rays_cost::Street, gpu: &Gpu, scene: &Scene, load: &mut Load, pieces: [[u32; 3]; 3], late_work: bool, builds: Builds, count: usize) -> (f64, f64) {
    let queue = Way::Beside(D3D12_COMMAND_QUEUE_PRIORITY_NORMAL).queue(gpu);
    let priority = if let Builds::Beside(p) = builds { p } else { D3D12_COMMAND_QUEUE_PRIORITY_NORMAL };
    let builders = Way::Beside(priority).queue(gpu);
    afresh(gpu);
    let mut late = Late::new(gpu);
    let stamps = Stamps::new(gpu);
    let lists = |kind| -> Vec<Flight> { (0..RING).map(|_| flight(&gpu.device, kind)).collect() };
    let (mut a, mut b, mut c) = (lists(D3D12_COMMAND_LIST_TYPE_DIRECT), lists(D3D12_COMMAND_LIST_TYPE_DIRECT), lists(D3D12_COMMAND_LIST_TYPE_DIRECT));
    let (mut second, mut third) = (lists(D3D12_COMMAND_LIST_TYPE_COMPUTE), lists(D3D12_COMMAND_LIST_TYPE_COMPUTE));
    // SAFETY: plain creations.
    let [ready, done, half, built]: [ID3D12Fence; 4] = [(); 4].map(|()| unsafe { gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.unwrap());
    let (mut frames, mut before) = (Vec::new(), None::<u64>);
    for n in 0..count + RING {
        let (place, signal) = (n % RING, n as u64 + 1);
        if n >= RING {
            // SAFETY: fences of ours; without an event the call itself waits.
            unsafe { [&ready, &done].iter().for_each(|f| f.SetEventOnCompletion(signal - RING as u64, Default::default()).unwrap()) };
            let end = stamps.of(place, 0)[1];
            if let Some(was) = before.replace(end).filter(|_| n - RING > count / 6) {
                frames.push(end.saturating_sub(was) as f64 / stamps.rate);
            }
        }
        if n >= count {
            continue;
        }
        // SAFETY: lists and fences of ours, queues of one device; each signal is sent before what waits for it.
        unsafe {
            let list = a[place].begin();
            stamps.begin(&list, place, 0);
            load.record(gpu, &list, pieces[0]);
            if builds == Builds::There {
                street.frame(&list, n);
            }
            a[place].go(&gpu.queue);
            if matches!(builds, Builds::Beside(_)) {
                gpu.queue.Signal(&half, signal).unwrap();
                let list = third[place].begin();
                street.frame(&list, n);
                builders.Wait(&half, signal).unwrap();
                third[place].go(&builders);
                builders.Signal(&built, signal).unwrap();
            }
            let list = b[place].begin();
            load.record(gpu, &list, pieces[1]);
            b[place].go(&gpu.queue);
            if matches!(builds, Builds::Beside(_)) {
                gpu.queue.Wait(&built, signal).unwrap();
            }
            let list = c[place].begin();
            load.record(gpu, &list, pieces[2]);
            late.copies(&list, scene, n);
            stamps.end(&list, place, 0);
            c[place].go(&gpu.queue);
            gpu.queue.Signal(&ready, signal).unwrap();
            if late_work {
                let list = second[place].begin();
                let mut keeps = Vec::new();
                late.record(gpu, &list, n, What::All, &mut keeps);
                second[place].keeps = keeps;
                queue.Wait(&ready, signal).unwrap();
                second[place].go(&queue);
            }
            queue.Signal(&done, signal).unwrap();
        }
    }
    // SAFETY: a plain question.
    unsafe { gpu.device.GetDeviceRemovedReason() }.expect("the device is there");
    let mean = frames.iter().sum::<f64>() / frames.len() as f64;
    frames.sort_by(f64::total_cmp);
    (frames[frames.len() / 2], mean)
}
