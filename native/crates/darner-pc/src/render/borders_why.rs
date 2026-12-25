//! Times for people: why a border between two lists costs what it does, one thing changed at a time. The ways take turns, for what the card's clock
//! does over a second would else be taken for the difference between the first way and the last.
use super::*;

/// So many rounds, in each of which every way runs once.
const ROUNDS: usize = 41;

/// Lists recorded with `f`, sent in so many calls. Microseconds from the first's beginning to the last's end. (In front of it goes work that
/// brings the card to its clock.)
fn run(b: &Bench, lists: u32, calls: usize, f: impl Fn(&List, u32)) -> f64 {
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
                    for _ in 0..40 {
                        l.Dispatch(200, 200, 1);
                        wait(&l);
                    }
                    b.stamp(&l, 0);
                }
                f(&l, n);
                if n == lists - 1 {
                    wait(&l);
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
        b.gpu.device.GetDeviceRemovedReason().unwrap();
    }
    b.took()
}

/// Says so if there is none: a test that measured nothing passes like one that did.
fn bench() -> Option<Bench> {
    let b = Bench::new();
    if b.is_none() {
        let mut device: Option<ID3D12Device> = None;
        // SAFETY: a plain creation.
        let why = unsafe { D3D12CreateDevice(None, D3D_FEATURE_LEVEL_12_1, &mut device) };
        println!("NOTHING IS MEASURED: no device, or no compiler for the programs (a device now: {why:?})");
    }
    b
}

type Ways<'a> = Vec<(&'static str, Box<dyn Fn() -> f64 + 'a>)>;

/// The least of each way, the one below which a quarter of them lie, the middle; and what a border has more than the first way by the quarter's. (The card
/// goes to other programs every two milliseconds or so, for a third of one, and changes over where work waits: so runs are short, and the
/// ones it went through whole are the shorter ones.)
fn compare(ways: &Ways, borders: u32) {
    let mut took = vec![Vec::new(); ways.len()];
    for round in 0..ROUNDS {
        for n in 0..ways.len() {
            let n = (n + round) % ways.len();
            took[n].push(ways[n].1());
        }
    }
    took.iter_mut().for_each(|t| t.sort_by(f64::total_cmp));
    let quarter = |n: usize| took[n][ROUNDS / 4];
    println!("     least   quarter    middle  a border (us)");
    for (n, (name, _)) in ways.iter().enumerate() {
        println!("  {:8.1}  {:8.1}  {:8.1}  {:6.2}  {name}", took[n][0], quarter(n), took[n][ROUNDS / 2], (quarter(n) - quarter(0)) / f64::from(borders));
    }
}

fn no_complaints(b: &Bench) {
    let said = b.gpu.complaints();
    println!("{} complaints{}", said.len(), said.first().map_or(String::new(), |s| format!(": {s}")));
}

/// Dispatches with a barrier between each two: what of a border it is that costs.
#[test]
#[ignore = "a measurement"]
fn why_a_border_costs_more_with_heavier_work() {
    let Some(b) = bench() else { return };
    let b = &b;
    const LISTS: u32 = 112;
    const EACH: u32 = 16;
    for groups in [1u32, 32, 128] {
        // SAFETY: calls into lists of ours, with what `b` holds.
        let go = move |l: &List, n: u32, last: bool| unsafe {
            for i in 0..n {
                l.Dispatch(groups, groups, 1);
                if last || i + 1 != n {
                    wait(l);
                }
            }
        };
        // One list, with something done where the borders would be.
        let one = |at: Box<dyn Fn(&List)>| -> Box<dyn Fn() -> f64 + '_> {
            Box::new(move || {
                run(b, 1, 1, |l, _| {
                    for _ in 0..LISTS {
                        at(l);
                        go(l, EACH, true);
                    }
                })
            })
        };
        let many = |lists: u32, calls: usize, begin: bool, end: bool| -> Box<dyn Fn() -> f64 + '_> {
            Box::new(move || {
                run(b, lists, calls, |l, _| {
                    if begin {
                        wait(l);
                    }
                    go(l, LISTS * EACH / lists, end);
                })
            })
        };
        // SAFETY: as above.
        let heaps = |l: &List| unsafe { l.SetDescriptorHeaps(&[Some(b.heap.clone())]) };
        let ways: Ways = vec![
            ("one list", one(Box::new(|_| ()))),
            ("one list; the barrier twice there", one(Box::new(wait))),
            ("one list; the heaps set again there", one(Box::new(heaps))),
            ("one list; heaps, signatures, pipeline, constants set again there", one(Box::new(|l| b.set(l)))),
            ("112 lists, no barrier at either end", many(LISTS, 1, false, false)),
            ("112 lists, a barrier at the end", many(LISTS, 1, false, true)),
            ("112 lists, a barrier at both ends (the game's)", many(LISTS, 1, true, true)),
            ("112 lists, a barrier at both ends, in 5 calls (the game's)", many(LISTS, 5, true, true)),
            ("112 lists, a barrier at both ends, in 112 calls", many(LISTS, LISTS as usize, true, true)),
            ("28 lists, a barrier at both ends, in 5 calls", many(28, 5, true, true)),
            ("one list, again", one(Box::new(|_| ()))),
        ];
        println!("microseconds for {} dispatches of {groups}x{groups} groups, a barrier between each two:", LISTS * EACH);
        compare(&ways, LISTS - 1);
    }
    no_complaints(b);
}

/// A pass as the scene's: six targets and depth.
struct Pass {
    state: ID3D12PipelineState,
    targets: Vec<ID3D12Resource>,
    at: Vec<D3D12_CPU_DESCRIPTOR_HANDLE>,
    _heap: ID3D12DescriptorHeap,
}

const SIX: &str = "
struct Six { float4 a : SV_Target0, b : SV_Target1, c : SV_Target2, d : SV_Target3, e : SV_Target4, f : SV_Target5; };
Six six(float4 at : SV_Position) { float4 c = colour(at.xy); [loop] for (uint a = 0; a < k.b; a++) c = c * 1.0001 + 0.0001; Six s; s.a = s.b = s.c = s.d = s.e = s.f = c; return s; }
";

impl Pass {
    fn new(b: &Bench) -> Option<Pass> {
        let code = |profile: &str, name: &str| compiled(profile, &format!("{PROGRAMS}{SIX}").replace(&format!(" {name}("), " main("));
        let (corners, pixels) = (code("vs_6_6", "many")?, code("ps_6_6", "six")?);
        let formats = [28, 28, 28, 28, 10, 24].map(DXGI_FORMAT);
        let d = &b.gpu.device;
        // SAFETY: plain creations with descriptions that live for each call.
        unsafe {
            let of = |code: &[u8]| D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() };
            let mut desc = D3D12_GRAPHICS_PIPELINE_STATE_DESC {
                pRootSignature: std::mem::ManuallyDrop::new(Some(b.root.clone())),
                VS: of(&corners),
                PS: of(&pixels),
                SampleMask: u32::MAX,
                PrimitiveTopologyType: D3D12_PRIMITIVE_TOPOLOGY_TYPE_TRIANGLE,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                RasterizerState: D3D12_RASTERIZER_DESC { FillMode: D3D12_FILL_MODE_SOLID, CullMode: D3D12_CULL_MODE_NONE, ..Default::default() },
                NumRenderTargets: 6,
                DSVFormat: DXGI_FORMAT_D32_FLOAT,
                DepthStencilState: D3D12_DEPTH_STENCIL_DESC {
                    DepthEnable: true.into(),
                    DepthWriteMask: D3D12_DEPTH_WRITE_MASK_ALL,
                    DepthFunc: D3D12_COMPARISON_FUNC_GREATER_EQUAL,
                    ..Default::default()
                },
                ..Default::default()
            };
            for (n, format) in formats.into_iter().enumerate() {
                desc.RTVFormats[n] = format;
            }
            desc.BlendState.RenderTarget.iter_mut().for_each(|t| t.RenderTargetWriteMask = 15);
            let state = d.CreateGraphicsPipelineState(&desc).unwrap();
            std::mem::ManuallyDrop::drop(&mut desc.pRootSignature);
            let heap: ID3D12DescriptorHeap = d
                .CreateDescriptorHeap(&D3D12_DESCRIPTOR_HEAP_DESC { Type: D3D12_DESCRIPTOR_HEAP_TYPE_RTV, NumDescriptors: 6, ..Default::default() })
                .unwrap();
            let step = d.GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV) as usize;
            let first = heap.GetCPUDescriptorHandleForHeapStart().ptr;
            let targets: Vec<_> = formats.iter().map(|&f| made(d, [2560, 1440], f, D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET)).collect();
            let at: Vec<_> = (0..6).map(|n| D3D12_CPU_DESCRIPTOR_HANDLE { ptr: first + n * step }).collect();
            targets.iter().zip(&at).for_each(|(t, at)| d.CreateRenderTargetView(t, None, *at));
            Some(Pass { state, targets, at, _heap: heap })
        }
    }

    /// The seven go into their layouts or home, with the barrier for everything in front of it.
    fn go(&self, b: &Bench, l: &List, away: bool) {
        let deep = std::slice::from_ref(&b.depth);
        let ((from, to), (from_deep, to_deep)) = if away { ((HOME, TARGET), (HOME, DEPTH)) } else { ((TARGET, HOME), (DEPTH, HOME)) };
        some(l, from, to, &self.targets, true);
        some(l, from_deep, to_deep, deep, false);
    }

    fn bind(&self, b: &Bench, l: &List) {
        // SAFETY: views that live as long as `self` and `b`.
        unsafe { l.OMSetRenderTargets(6, Some(self.at.as_ptr()), false, Some(&b.dsv)) };
    }

    /// The same as a pass that goes on from list to list.
    fn begin(&self, b: &Bench, l: &List, flags: D3D12_RENDER_PASS_FLAGS) {
        let keep = D3D12_RENDER_PASS_BEGINNING_ACCESS { Type: D3D12_RENDER_PASS_BEGINNING_ACCESS_TYPE_PRESERVE, ..Default::default() };
        let end = || D3D12_RENDER_PASS_ENDING_ACCESS { Type: D3D12_RENDER_PASS_ENDING_ACCESS_TYPE_PRESERVE, ..Default::default() };
        let all: Vec<_> = self.at.iter().map(|&at| D3D12_RENDER_PASS_RENDER_TARGET_DESC { cpuDescriptor: at, BeginningAccess: keep, EndingAccess: end() }).collect();
        let none = D3D12_RENDER_PASS_BEGINNING_ACCESS { Type: D3D12_RENDER_PASS_BEGINNING_ACCESS_TYPE_NO_ACCESS, ..Default::default() };
        let nothing = D3D12_RENDER_PASS_ENDING_ACCESS { Type: D3D12_RENDER_PASS_ENDING_ACCESS_TYPE_NO_ACCESS, ..Default::default() };
        let deep = D3D12_RENDER_PASS_DEPTH_STENCIL_DESC {
            cpuDescriptor: b.dsv,
            DepthBeginningAccess: keep,
            StencilBeginningAccess: none,
            DepthEndingAccess: end(),
            StencilEndingAccess: nothing,
        };
        // SAFETY: as above; the descriptions live for the call.
        unsafe { l.BeginRenderPass(Some(&all), Some(&deep), flags) };
    }
}

/// What a pass over several lists costs at each border, with nothing but draws in the lists and with dispatches in front of each list's draws, as the
/// engine culls.
#[test]
#[ignore = "a measurement"]
fn why_a_border_costs_inside_the_scenes_pass() {
    let Some(b) = bench() else { return };
    let b = &b;
    let Some(pass) = Pass::new(b) else { return };
    let pass = &pass;
    const LISTS: u32 = 12;
    let memory = |from: (D3D12_BARRIER_SYNC, D3D12_BARRIER_ACCESS), to: (D3D12_BARRIER_SYNC, D3D12_BARRIER_ACCESS)| {
        move |l: &List| {
            let g = D3D12_GLOBAL_BARRIER { SyncBefore: from.0, SyncAfter: to.0, AccessBefore: from.1, AccessAfter: to.1 };
            let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &g } };
            // SAFETY: the description lives for the call.
            unsafe { l.Barrier(&[group]) };
        }
    };
    let compute = (D3D12_BARRIER_SYNC_COMPUTE_SHADING, UAV);
    let culled = memory(compute, compute);
    let drawn = memory(compute, (D3D12_BARRIER_SYNC(D3D12_BARRIER_SYNC_ALL_SHADING.0 | D3D12_BARRIER_SYNC_EXECUTE_INDIRECT.0), D3D12_BARRIER_ACCESS(SRV.0 | UAV.0 | D3D12_BARRIER_ACCESS_INDIRECT_ARGUMENT.0)));
    let (culled, drawn) = (&culled, &drawn);
    for (what, vertices, pixels, many) in [("light", 4u32, 4u32, 4u32), ("light", 4, 4, 16), ("heavy vertices", 400, 4, 8), ("heavy pixels", 4, 400, 8)] {
        // SAFETY: calls into lists of ours, with what `b` and `pass` hold.
        let draws = move |l: &List, n: u32| unsafe {
            l.SetPipelineState(&pass.state);
            for i in 0..many {
                let words = [vertices, pixels, 0, n * many + i];
                l.SetGraphicsRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
                l.DrawInstanced(64 * 64 * 3, 1, 0, 0);
            }
        };
        // SAFETY: as above. (Seven, one after the other, two of them long: 30 us in all, as in the game.)
        let cull = move |l: &List, between: &dyn Fn(&List)| unsafe {
            l.SetPipelineState(&b.small);
            for i in 0..7 {
                if i != 0 {
                    between(l);
                }
                let groups = if i % 3 == 1 { 220 } else { 8 };
                l.Dispatch(groups, groups, 1);
            }
        };
        let clear = move |l: &List, n: u32| {
            if n == 0 {
                // SAFETY: as above.
                unsafe {
                    pass.at.iter().for_each(|at| l.ClearRenderTargetView(*at, &[0.0; 4], None));
                    l.ClearDepthStencilView(b.dsv, D3D12_CLEAR_FLAG_DEPTH, 0.0, 0, None);
                }
            }
        };
        type Part<'a> = Box<dyn Fn(&List, u32) + 'a>;
        let first = |n: u32| n == 0;
        let last = |n: u32| n == LISTS - 1;
        let own = |f: Part<'_>| -> f64 { run(b, LISTS, 1, |l, n| f(l, n)) };
        let one = |f: Part<'_>| -> f64 { run(b, 1, 1, |l, _| (0..LISTS).for_each(|n| f(l, n))) };
        let ours = move |l: &List, n: u32, culls: bool| {
            // (Everything home, and dispatches in front that wait for all that was before.)
            pass.go(b, l, true);
            clear(l, n);
            if culls {
                cull(l, &|l| wait(l));
                wait(l);
            }
            pass.bind(b, l);
            draws(l, n);
            pass.go(b, l, false);
        };
        let kept = move |l: &List, n: u32, culls: u32| {
            if first(n) {
                pass.go(b, l, true);
                clear(l, n);
            }
            match culls {
                0 => {}
                1 => {
                    // Everything waits at the border, and stays in its layout.
                    wait(l);
                    cull(l, &|l| wait(l));
                    wait(l);
                }
                _ => {
                    // The dispatches run beside the draws of the list before, the draws wait for the dispatches alone.
                    cull(l, &|l| culled(l));
                    drawn(l);
                }
            }
            pass.bind(b, l);
            draws(l, n);
            if last(n) {
                pass.go(b, l, false);
            }
        };
        let kept_draws = move |l: &List, n: u32| {
            pass.bind(b, l);
            draws(l, n);
            if last(n) {
                pass.go(b, l, false);
            }
        };
        let ways: Ways = vec![
            ("one list, draws alone, nothing between", Box::new(move || one(Box::new(move |l, n| kept(l, n, 0))))),
            ("one list, everything waits", Box::new(move || one(Box::new(move |l, n| { if !first(n) { wait(l); } kept(l, n, 0) })))),
            ("one list, home and back", Box::new(move || one(Box::new(move |l, n| ours(l, n, false))))),
            ("12 lists, home and back (the game's)", Box::new(move || own(Box::new(move |l, n| ours(l, n, false))))),
            ("12 lists, nothing between, targets bound again", Box::new(move || own(Box::new(move |l, n| kept(l, n, 0))))),
            ("12 lists, a pass that is suspended and resumed", Box::new(move || own(Box::new(move |l, n| {
                if first(n) {
                    pass.go(b, l, true);
                    clear(l, n);
                    pass.begin(b, l, D3D12_RENDER_PASS_FLAG_SUSPENDING_PASS);
                } else {
                    pass.begin(b, l, if last(n) { D3D12_RENDER_PASS_FLAG_RESUMING_PASS } else { D3D12_RENDER_PASS_FLAG_SUSPENDING_PASS | D3D12_RENDER_PASS_FLAG_RESUMING_PASS });
                }
                draws(l, n);
                // SAFETY: as above.
                unsafe { l.EndRenderPass() };
                if last(n) {
                    pass.go(b, l, false);
                }
            })))),
        ];
        println!("microseconds for a pass of {LISTS} times {many} draws of 4096 triangles, {what}, into six targets and depth:");
        compare(&ways, LISTS - 1);
        let ways: Ways = vec![
            ("one list, all dispatches first, then all draws", Box::new(move || one(Box::new(move |l, n| {
                if first(n) {
                    pass.go(b, l, true);
                    clear(l, n);
                    (0..LISTS).for_each(|_| cull(l, &|l| culled(l)));
                    drawn(l);
                }
                kept_draws(l, n);
            })))),
            ("one list, the dispatches beside the draws before", Box::new(move || one(Box::new(move |l, n| kept(l, n, 2))))),
            ("one list, everything waits in front of them and behind", Box::new(move || one(Box::new(move |l, n| kept(l, n, 1))))),
            ("12 lists, home and back, everything waits (the game's)", Box::new(move || own(Box::new(move |l, n| ours(l, n, true))))),
            ("12 lists, layouts kept, everything waits", Box::new(move || own(Box::new(move |l, n| kept(l, n, 1))))),
            ("12 lists, layouts kept, the dispatches beside the draws before", Box::new(move || own(Box::new(move |l, n| kept(l, n, 2))))),
        ];
        println!("the same with seven small dispatches in front of each part's draws:");
        compare(&ways, LISTS - 1);
    }
    no_complaints(b);
}

/// Where the barriers of a border stand, and what it costs that textures go home there.
#[test]
#[ignore = "a measurement"]
fn why_a_border_costs_where_its_barriers_stand() {
    let Some(b) = bench() else { return };
    let b = &b;
    const LISTS: u32 = 28;
    for (groups, each) in [(1u32, 16u32), (32, 16), (128, 6)] {
        let of = &b.tiny[..10];
        // `begin`, `end`: what is done there, and `at_home`: with the textures of the lists before the first and behind the last.
        let way = |begin: fn(&List, &[ID3D12Resource]), end: fn(&List, &[ID3D12Resource]), at_home: bool| -> Box<dyn Fn() -> f64 + '_> {
            Box::new(move || {
                run(b, LISTS, 1, |l, n| {
                    if at_home || n == 0 {
                        begin(l, of);
                    } else {
                        // (Nobody takes them home: the barrier for memory alone, if there is one.)
                        begin(l, &[]);
                    }
                    for i in 0..each {
                        if i != 0 {
                            wait(l);
                        }
                        // SAFETY: a list of ours, with what `b` set.
                        unsafe { l.Dispatch(groups, groups, 1) };
                    }
                    if at_home || n == LISTS - 1 {
                        end(l, of);
                    } else {
                        end(l, &[]);
                    }
                })
            })
        };
        fn both(l: &List, from: Way, to: Way, of: &[ID3D12Resource], global: bool) {
            match (of.is_empty(), global) {
                (true, true) => wait(l),
                (true, false) => {}
                _ => some(l, from, to, of, global),
            }
        }
        let ways: Ways = vec![
            ("one list", Box::new(move || run(b, 1, 1, |l, _| {
                some(l, HOME, WRITTEN, of, true);
                // SAFETY: as above.
                (0..LISTS * each).for_each(|i| unsafe { if i != 0 { wait(l) }; l.Dispatch(groups, groups, 1) });
                some(l, WRITTEN, HOME, of, true);
            }))),
            ("home, everything waits at both ends (the game's)", way(|l, of| both(l, HOME, WRITTEN, of, true), |l, of| both(l, WRITTEN, HOME, of, true), true)),
            ("home, everything waits at the beginning", way(|l, of| both(l, HOME, WRITTEN, of, true), |l, of| both(l, WRITTEN, HOME, of, false), true)),
            ("home, everything waits at the end", way(|l, of| both(l, HOME, WRITTEN, of, false), |l, of| both(l, WRITTEN, HOME, of, true), true)),
            ("layouts kept, everything waits at both ends", way(|l, of| both(l, HOME, WRITTEN, of, true), |l, of| both(l, WRITTEN, HOME, of, true), false)),
            ("layouts kept, everything waits at the beginning", way(|l, of| both(l, HOME, WRITTEN, of, true), |l, of| both(l, WRITTEN, HOME, of, false), false)),
            ("layouts kept, everything waits at the end", way(|l, of| both(l, HOME, WRITTEN, of, false), |l, of| both(l, WRITTEN, HOME, of, true), false)),
            ("layouts kept, nothing waits (a measure, not a way)", way(|l, of| both(l, HOME, WRITTEN, of, false), |l, of| both(l, WRITTEN, HOME, of, false), false)),
        ];
        println!("microseconds for {LISTS} lists of {each} dispatches of {groups}x{groups} groups, a barrier between each two:");
        compare(&ways, LISTS - 1);
    }
    no_complaints(b);
}

/// What stands between two calls: nothing, a signal, a wait for a fence that is there already, one for a fence the processor signals a moment later.
#[test]
#[ignore = "a measurement"]
fn why_a_border_costs_between_calls() {
    let Some(b) = bench() else { return };
    let b = &b;
    // SAFETY: plain creations.
    let fence = || -> ID3D12Fence { unsafe { b.gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE) }.unwrap() };
    let (there, signalled, count) = (fence(), fence(), std::cell::Cell::new(0u64));
    // SAFETY: a fence of ours.
    unsafe { there.Signal(1) }.unwrap();
    // `long`: how many dispatches the first call has (each is some 10 us).
    let go = |long: u32, calls: usize, between: &dyn Fn()| -> f64 {
        // SAFETY: lists of our own, run to their end before they go.
        unsafe {
            let d = &b.gpu.device;
            let list = |f: &dyn Fn(&List)| -> (ID3D12CommandAllocator, Option<ID3D12CommandList>) {
                let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).unwrap();
                let l: List = l.cast().unwrap();
                b.set(&l);
                f(&l);
                l.Close().unwrap();
                (a, Some(l.cast().unwrap()))
            };
            let work = |l: &List, n: u32| (0..n).for_each(|_| { l.Dispatch(200, 200, 1); wait(l) });
            let first = list(&|l| { wait(l); b.stamp(l, 0); work(l, long) });
            let second = list(&|l| { work(l, 4); b.stamp(l, 1) });
            let q = &b.gpu.queue;
            if calls == 1 {
                q.ExecuteCommandLists(&[first.1.clone(), second.1.clone()]);
            } else {
                q.ExecuteCommandLists(&[first.1.clone()]);
                between();
                q.ExecuteCommandLists(&[second.1.clone()]);
            }
            let end = fence();
            q.Signal(&end, 1).unwrap();
            end.SetEventOnCompletion(1, Default::default()).unwrap();
        }
        b.took()
    };
    let q = &b.gpu.queue;
    let next = || { count.set(count.get() + 1); count.get() };
    for long in [0u32, 1, 10, 100] {
        let go = &go;
        // SAFETY: fences of ours on our queue.
        let ways: Ways = unsafe { vec![
            ("one call", Box::new(move || go(long, 1, &|| ()))),
            ("two calls", Box::new(move || go(long, 2, &|| ()))),
            ("two calls, a signal between", Box::new(|| go(long, 2, &|| q.Signal(&signalled, next()).unwrap()))),
            ("two calls, a wait for a fence that is there", Box::new(|| go(long, 2, &|| q.Wait(&there, 1).unwrap()))),
            ("two calls, a wait for a fence the processor signals right behind it", Box::new(|| { let f = fence(); go(long, 2, &|| { q.Wait(&f, 1).unwrap(); f.Signal(1).unwrap() }) })),
        ] };
        println!("microseconds from the beginning of a call with {long} dispatches to the end of the next one's four:");
        compare(&ways, 1);
    }
    no_complaints(b);
}

/// What it costs the engine's queue that another one gets the card for a moment in its middle, as the window's does for each picture it shows: a
/// queue for graphics, or one for dispatches, which has a way into the card of its own.
#[test]
#[ignore = "a measurement"]
fn what_a_turn_of_another_queue_costs() {
    let Some(b) = bench() else { return };
    let b = &b;
    let Some(pass) = Pass::new(b) else { return };
    let pass = &pass;
    const TURNS: usize = 8;
    const APART: std::time::Duration = std::time::Duration::from_micros(900);
    let d = &b.gpu.device;
    let queue = |kind, priority: D3D12_COMMAND_QUEUE_PRIORITY| -> ID3D12CommandQueue {
        // SAFETY: a plain creation.
        unsafe { d.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC { Type: kind, Priority: priority.0, ..Default::default() }) }.unwrap()
    };
    // The picture: written whole by a triangle, or by a program.
    let shown = |kind, whole: bool| -> (ID3D12CommandAllocator, ID3D12CommandList) {
        // SAFETY: a list of ours.
        unsafe {
            let a: ID3D12CommandAllocator = d.CreateCommandAllocator(kind).unwrap();
            let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, kind, &a, None).unwrap();
            let l: List = l.cast().unwrap();
            let words = [0u32, 1, 0, 0];
            if kind == D3D12_COMMAND_LIST_TYPE_DIRECT {
                b.set(&l);
                if whole {
                    let of = std::slice::from_ref(&b.target);
                    some(&l, HOME, TARGET, of, false);
                    l.OMSetRenderTargets(1, Some(&b.rtv), false, None);
                    b.values(&l, 1, 1);
                    l.SetPipelineState(&b.paints);
                    l.DrawInstanced(3, 1, 0, 0);
                    some(&l, TARGET, HOME, of, false);
                }
            } else {
                l.SetDescriptorHeaps(&[Some(b.heap.clone())]);
                l.SetComputeRootSignature(&b.root);
                l.SetComputeRootUnorderedAccessView(1, b.buffer.GetGPUVirtualAddress());
                l.SetComputeRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
                if whole {
                    let of = std::slice::from_ref(&b.written);
                    some(&l, HOME, WRITTEN, of, false);
                    l.SetPipelineState(&b.writes);
                    l.Dispatch(320, 180, 1);
                    some(&l, WRITTEN, HOME, of, false);
                }
            }
            l.Close().unwrap();
            (a, l.cast().unwrap())
        }
    };
    use {D3D12_COMMAND_LIST_TYPE_COMPUTE as DISPATCHES, D3D12_COMMAND_LIST_TYPE_DIRECT as DRAWS};
    use {D3D12_COMMAND_QUEUE_PRIORITY_HIGH as HIGH, D3D12_COMMAND_QUEUE_PRIORITY_NORMAL as NORMAL};
    let others = [("a queue for graphics, high (ours today)", DRAWS, HIGH, true), ("a queue for graphics, normal", DRAWS, NORMAL, true), ("a queue for graphics, high, with nothing in its list", DRAWS, HIGH, false),
        ("a queue for dispatches, high", DISPATCHES, HIGH, true), ("a queue for dispatches, normal", DISPATCHES, NORMAL, true)]
        .map(|(name, kind, priority, whole)| (name, queue(kind, priority), shown(kind, whole)));
    for (what, drawn) in [("dispatches", false), ("draws", true)] {
        let late = std::cell::RefCell::new(vec![Vec::new(); others.len()]);
        // The engine's work, some 9 ms of it, and beside it `TURNS` pictures.
        let go = |other: Option<usize>| -> f64 {
            // SAFETY: lists of our own, run to their end before they go.
            unsafe {
                let a: ID3D12CommandAllocator = d.CreateCommandAllocator(DRAWS).unwrap();
                let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, DRAWS, &a, None).unwrap();
                let l: List = l.cast().unwrap();
                b.set(&l);
                b.stamp(&l, 0);
                if drawn {
                    pass.go(b, &l, true);
                    pass.bind(b, &l);
                    l.SetPipelineState(&pass.state);
                    for i in 0..2160u32 {
                        if i % 60 == 59 {
                            wait(&l);
                        }
                        let words = [4u32, 4, 0, i];
                        l.SetGraphicsRoot32BitConstants(0, 4, words.as_ptr().cast(), 0);
                        l.DrawInstanced(64 * 64 * 3, 1, 0, 0);
                    }
                    pass.go(b, &l, false);
                } else {
                    for _ in 0..800 {
                        l.Dispatch(200, 200, 1);
                        wait(&l);
                    }
                }
                b.stamp(&l, 1);
                l.Close().unwrap();
                let end: ID3D12Fence = d.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                b.gpu.queue.ExecuteCommandLists(&[Some(l.cast().unwrap())]);
                b.gpu.queue.Signal(&end, 1).unwrap();
                if let Some(other) = other {
                    let (_, queue, (_, list)) = &others[other];
                    let there: ID3D12Fence = d.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                    for n in 0..TURNS {
                        let began = std::time::Instant::now();
                        while began.elapsed() < APART {
                            std::hint::spin_loop();
                        }
                        let began = std::time::Instant::now();
                        queue.ExecuteCommandLists(&[Some(list.clone())]);
                        queue.Signal(&there, n as u64 + 1).unwrap();
                        while there.GetCompletedValue() <= n as u64 && began.elapsed().as_millis() < 100 {
                            std::hint::spin_loop();
                        }
                        late.borrow_mut()[other].push(began.elapsed().as_secs_f64() * 1e6);
                    }
                }
                end.SetEventOnCompletion(1, Default::default()).unwrap();
                d.GetDeviceRemovedReason().unwrap();
            }
            b.took()
        };
        let go = &go;
        let mut ways: Ways = vec![("nobody", Box::new(move || go(None)))];
        for (n, (name, ..)) in others.iter().enumerate() {
            ways.push((name, Box::new(move || go(Some(n)))));
        }
        println!("microseconds for the engine's {what}, with {TURNS} pictures of 2560x1440 made beside them by (what is more is for each picture):");
        compare(&ways, TURNS as u32);
        for ((name, ..), mut late) in others.iter().zip(late.take()) {
            late.sort_by(f64::total_cmp);
            println!("  a picture was there after {:.0} us in the middle, {:.0} at the longest: {name}", late[late.len() / 2], late[late.len() - 1]);
        }
    }
    no_complaints(b);
}

/// Whether it matters to the card that a list was made anew or taken again, and that its dispatches lie in a bundle. (A bundle holds no barriers, so
/// those stand around it.)
#[test]
#[ignore = "a measurement"]
fn whether_a_list_taken_again_or_a_bundle_is_cheaper() {
    let Some(b) = bench() else { return };
    let b = &b;
    const LISTS: u32 = 28;
    const EACH: u32 = 16;
    let d = &b.gpu.device;
    // SAFETY: plain creations.
    let kept: Vec<(ID3D12CommandAllocator, List)> = unsafe {
        (0..LISTS)
            .map(|_| {
                let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).unwrap();
                let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &a, None).unwrap();
                l.Close().unwrap();
                (a, l.cast().unwrap())
            })
            .collect()
    };
    for groups in [1u32, 32] {
        // SAFETY: a bundle of ours, which lives until all runs are over; the card is through with the last run when the next one begins.
        let (_memory, bundle) = unsafe {
            let a: ID3D12CommandAllocator = d.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_BUNDLE).unwrap();
            let l: ID3D12GraphicsCommandList = d.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_BUNDLE, &a, &b.small).unwrap();
            l.SetComputeRootSignature(&b.root);
            (0..EACH).for_each(|_| l.Dispatch(groups, groups, 1));
            l.Close().unwrap();
            (a, l)
        };
        // SAFETY: calls into lists of ours, with what `b` holds.
        let plain = move |l: &List| unsafe { (0..EACH).for_each(|_| l.Dispatch(groups, groups, 1)) };
        let bundle = &bundle;
        // SAFETY: as above.
        let bundled = move |l: &List| unsafe { l.ExecuteBundle(bundle) };
        let work = |l: &List, f: &dyn Fn(&List)| {
            wait(l);
            f(l);
            wait(l);
        };
        let work = &work;
        let again = || -> f64 {
            // SAFETY: lists the card is through with, run to their end before they are taken again.
            unsafe {
                for (n, (a, l)) in kept.iter().enumerate() {
                    a.Reset().unwrap();
                    l.Reset(a, None).unwrap();
                    b.set(l);
                    if n == 0 {
                        for _ in 0..40 {
                            l.Dispatch(200, 200, 1);
                            wait(l);
                        }
                        b.stamp(l, 0);
                    }
                    work(l, &plain);
                    if n + 1 == kept.len() {
                        b.stamp(l, 1);
                    }
                    l.Close().unwrap();
                }
                let sent: Vec<Option<ID3D12CommandList>> = kept.iter().map(|(_, l)| Some(l.cast().unwrap())).collect();
                b.gpu.queue.ExecuteCommandLists(&sent);
                let fence: ID3D12Fence = d.CreateFence(0, D3D12_FENCE_FLAG_NONE).unwrap();
                b.gpu.queue.Signal(&fence, 1).unwrap();
                fence.SetEventOnCompletion(1, Default::default()).unwrap();
                d.GetDeviceRemovedReason().unwrap();
            }
            b.took()
        };
        let ways: Ways = vec![
            ("lists made anew", Box::new(move || run(b, LISTS, 1, |l, _| work(l, &plain)))),
            ("lists taken again", Box::new(again)),
            ("lists made anew, the dispatches in a bundle", Box::new(move || run(b, LISTS, 1, |l, _| work(l, &bundled)))),
        ];
        println!("microseconds for {LISTS} lists of {EACH} dispatches of {groups}x{groups} groups, a barrier at both ends of each:");
        compare(&ways, LISTS);
    }
    no_complaints(b);
}
