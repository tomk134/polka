//! Programs tried out in the game itself, in the place of the pack's: `POLKA_TRY=<folder>`, a measurement for people who write them.
//!
//! `<folder>/in/<hash>.<name>.dxil` is a compute program that binds what the pack's program `<hash>` binds (its root signature is used). Where the engine
//! dispatches that one, now and then, what it may write is kept; both programs run three times in turn on the same bytes, each run by itself on the card and
//! timed (the shortest counts: what else the card does meanwhile only adds); what they wrote is compared, number by number; everything is put back, and the pack's program does the engine's work. The verdict is in
//! `<folder>/out/<hash>.<name>.txt`, and the program's file goes. `<hash>.<name>.look`, an empty file, wants what the program is given and what it writes
//! instead: a folder `<folder>/out/<hash>.<name>`, `things.txt` in it says what lies where. A file `<hash>.<name>.how` beside either has `runs`, `every` and
//! `compared`, a number behind each.
use std::fmt::Write as _;
use std::mem::ManuallyDrop;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering::*};
use std::sync::{Arc, Mutex, OnceLock, RwLock};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::Common::*;

use super::layouts::Layout;
use crate::d3d::err;

/// Bytes in front of the readback: the times, the numbers of groups, the word that says the card is through.
const HEAD: u64 = 512;
const DONE: u64 = 256;
/// More than that a program may not write, or be given.
const MOST: u64 = 900 << 20;
const PASSES: usize = 6;
/// The PC's memory all copies together may take, and what they take.
const HELD_MOST: u64 = 2 << 30;
static HELD: AtomicU64 = AtomicU64::new(0);
/// How many the driver compiles now: some take it a gigabyte and minutes.
static COMPILED_NOW: AtomicU32 = AtomicU32::new(0);
/// The PC's free memory below which no other is begun.
const FREE_LEAST: u64 = 3 << 29;

/// What the card has of ours now, by name, also in the file `flying.txt`: when the card hangs, one of these did it. A start that finds names
/// there tries those alone, one after the other, before all others; one that was alone then is given back as the one that hangs.
struct Flight {
    file: PathBuf,
    now: Vec<String>,
    suspects: Vec<String>,
}

static FLIGHT: Mutex<Option<Flight>> = Mutex::new(None);

impl Flight {
    fn write(&self) {
        // (Suspects that had no turn yet stay suspects.)
        let mut all = self.now.clone();
        if self.suspects.first().is_none_or(|s| !self.now.contains(s)) {
            all.extend(self.suspects.iter().filter(|s| !self.now.contains(s)).cloned());
        }
        if let Err(e) = std::fs::write(&self.file, all.join("\n")).and_then(|()| std::fs::write(self.file.with_extension("later"), self.suspects.join("\n"))) {
            tracing::warn!("PC renderer: {}: {e}", self.file.display());
        }
    }
}

/// The one that has to be tried alone next, if there is one.
fn suspect() -> Option<String> {
    FLIGHT.lock().unwrap_or_else(|e| e.into_inner()).as_ref()?.suspects.first().cloned()
}

/// Whether this one may go to the card now, which is then noted.
fn starts(stem: &str) -> bool {
    let mut flight = FLIGHT.lock().unwrap_or_else(|e| e.into_inner());
    let Some(f) = &mut *flight else { return true };
    if let Some(first) = f.suspects.first()
        && (first != stem || !f.now.is_empty())
    {
        return false;
    }
    if !f.now.iter().any(|n| n == stem) {
        f.now.push(stem.to_owned());
        f.write();
    }
    true
}

/// The card is through with this one; `over`: for good.
fn lands(stem: &str, over: bool) {
    let mut flight = FLIGHT.lock().unwrap_or_else(|e| e.into_inner());
    let Some(f) = &mut *flight else { return };
    let before = (f.now.len(), f.suspects.len());
    f.now.retain(|n| n != stem);
    if over {
        f.suspects.retain(|n| n != stem);
    }
    if before != (f.now.len(), f.suspects.len()) {
        f.write();
    }
}

pub(super) enum What {
    /// All of a texture: the layout of each part now.
    Texture { resource: ID3D12Resource, now: Vec<Layout> },
    Bytes { resource: ID3D12Resource, at: u64, len: u64, address: u64 },
}

pub(super) struct Thing {
    pub(super) label: String,
    pub(super) written: bool,
    pub(super) what: What,
}

/// Where a part of a thing lies in a copy.
struct Part {
    thing: usize,
    sub: u32,
    foot: D3D12_PLACED_SUBRESOURCE_FOOTPRINT,
    rows: u32,
    row: u64,
}

struct Shot {
    parts: Vec<Part>,
    names: Vec<(String, bool, Option<(u64, u64)>)>,
    /// Bytes of one copy.
    size: u64,
    before: ID3D12Resource,
    back: ID3D12Resource,
    order: [bool; PASSES],
    compared: bool,
    groups: Option<[u32; 3]>,
    words: String,
    began: Instant,
    _kept: Vec<Thing>,
}

// SAFETY: D3D12 objects are free-threaded.
unsafe impl Send for Shot {}

#[derive(Default)]
struct Gathered {
    own: Vec<f64>,
    theirs: Vec<f64>,
    ratios: Vec<f64>,
    compared: u32,
    of: Vec<Differs>,
    /// What the program writes that nobody compares or puts back, and why.
    left_out: Vec<String>,
    groups: String,
}

#[derive(Default, Clone)]
struct Differs {
    label: String,
    what: String,
    texels: u64,
    changed: u64,
    unsteady: u64,
    other: u64,
    most: f64,
    sum: f64,
    seen: Vec<String>,
}

struct Ask {
    stem: String,
    hash: u64,
    code: Option<Vec<u8>>,
    runs: u32,
    every: u32,
    compared: u32,
    signature: OnceLock<ID3D12RootSignature>,
    state: OnceLock<Result<ID3D12PipelineState, String>>,
    begun: AtomicBool,
    took: AtomicU32,
    met: AtomicU32,
    /// `met` at its last trial.
    last: AtomicU32,
    shots: AtomicU32,
    busy: AtomicBool,
    shot: Mutex<Option<Shot>>,
    heap: Mutex<Option<ID3D12QueryHeap>>,
    buffers: Mutex<Option<(u64, ID3D12Resource, ID3D12Resource)>>,
    gathered: Mutex<Gathered>,
    asked: Instant,
    over: AtomicBool,
}

// SAFETY: as above.
unsafe impl Send for Ask {}
// SAFETY: as above.
unsafe impl Sync for Ask {}

static ON: AtomicBool = AtomicBool::new(false);
static ASKS: RwLock<Vec<Arc<Ask>>> = RwLock::new(Vec::new());

/// Whether any program waits to be tried.
#[inline]
pub(super) fn on() -> bool {
    ON.load(Relaxed)
}

fn folder() -> Option<&'static Path> {
    static FOLDER: OnceLock<Option<PathBuf>> = OnceLock::new();
    FOLDER.get_or_init(|| std::env::var_os("POLKA_TRY").map(PathBuf::from)).as_deref()
}

/// Looks for programs to try from here on, if somebody wants that.
pub(super) fn begin(device: &ID3D12Device, tick: f64) {
    let Some(folder) = folder() else { return };
    let device = device.clone();
    let made = std::thread::Builder::new().name("programs to try".into()).spawn(move || watch(&device, folder, tick));
    if let Err(e) = made {
        tracing::warn!("PC renderer: nobody looks for programs to try: {e}");
    }
}

fn watch(device: &ID3D12Device, folder: &Path, tick: f64) {
    let (wanted, said) = (folder.join("in"), folder.join("out"));
    for d in [&wanted, &said] {
        if let Err(e) = std::fs::create_dir_all(d) {
            tracing::warn!("PC renderer: {}: {e}", d.display());
        }
    }
    let file = folder.join("flying.txt");
    let names = |p: &Path| std::fs::read_to_string(p).unwrap_or_default().lines().filter(|l| !l.is_empty()).map(str::to_owned).collect::<Vec<_>>();
    let (mut flew, later) = (names(&file), names(&file.with_extension("later")));
    if let [one] = &flew[..] {
        let text = "FAILED: THE CARD HUNG (or the game ended) while this program alone was on it. Look for a loop without a hard bound and for places beyond a buffer's end.\n";
        if let Err(e) = std::fs::write(said.join(format!("{one}.txt")), text) {
            tracing::warn!("PC renderer: {one}: {e}");
        }
        for kind in ["dxil", "look", "how"] {
            let from = wanted.join(format!("{one}.{kind}"));
            if from.exists()
                && let Err(e) = std::fs::rename(&from, folder.join("hung").join(from.file_name().unwrap_or_default()))
            {
                tracing::warn!("PC renderer: {}: {e}", from.display());
            }
        }
        tracing::warn!("PC renderer: {one} was alone on the card when it hung");
        flew.clear();
    }
    flew.extend(later.into_iter().filter(|l| !flew.contains(l)).collect::<Vec<_>>());
    flew.retain(|s| wanted.join(format!("{s}.dxil")).exists() || wanted.join(format!("{s}.look")).exists());
    if !flew.is_empty() {
        tracing::warn!("PC renderer: on the card when it hung, now tried alone: {}", flew.join(", "));
    }
    let flight = Flight { file, now: Vec::new(), suspects: flew };
    flight.write();
    *FLIGHT.lock().unwrap_or_else(|e| e.into_inner()) = Some(flight);
    tracing::info!("PC renderer: programs to try come from {}", wanted.display());
    // (While the world is loaded the memory is needed for that.)
    std::thread::sleep(Duration::from_secs(70));
    loop {
        std::thread::sleep(Duration::from_millis(60));
        let mut asks = ASKS.read().unwrap_or_else(|e| e.into_inner()).clone();
        // The oldest first, and of a program that has some on their way the others' first.
        let mut files: Vec<_> = std::fs::read_dir(&wanted).into_iter().flatten().flatten().map(|f| (f.metadata().and_then(|m| m.modified()).ok(), f.path())).collect();
        files.sort();
        let mut turns: Vec<(usize, PathBuf)> = Vec::with_capacity(files.len());
        for (_, path) in files {
            let of = path.file_stem().and_then(|s| s.to_str()).and_then(|s| s.get(..16)).unwrap_or_default().to_owned();
            let before = asks.iter().filter(|a| a.stem.starts_with(&of) && !path.with_extension("").ends_with(&a.stem)).count();
            let same = turns.iter().filter(|(_, p)| p.extension() == path.extension() && p.file_name().and_then(|n| n.to_str()).is_some_and(|n| n.starts_with(&of))).count();
            turns.push((before + same, path));
        }
        let suspect = suspect();
        turns.sort_by_key(|(n, p)| if p.file_stem().and_then(|s| s.to_str()) == suspect.as_deref() { 0 } else { n + 1 });
        for (_, path) in turns {
            let end = path.extension().and_then(|e| e.to_str()).unwrap_or_default();
            let stem = path.file_stem().and_then(|e| e.to_str()).unwrap_or_default().to_owned();
            if !matches!(end, "dxil" | "look") || asks.iter().any(|a| a.stem == stem) || asks.iter().filter(|a| a.code.is_none() || a.state.get().is_some()).count() >= 16 && suspect.as_deref() != Some(&*stem) || asks.len() >= 40 && suspect.as_deref() != Some(&*stem) {
                continue;
            }
            let Some(hash) = stem.get(..16).and_then(|h| u64::from_str_radix(h, 16).ok()) else { continue };
            let how = std::fs::read_to_string(path.with_extension("how")).unwrap_or_default();
            let number = |name: &str, or: u32| {
                let mut words = how.split_whitespace();
                words.find(|w| *w == name).and_then(|_| words.next()?.parse().ok()).unwrap_or(or)
            };
            let code = if end == "dxil" {
                match std::fs::read(&path) {
                    Ok(c) => Some(c),
                    Err(e) => {
                        tracing::warn!("PC renderer: {}: {e}", path.display());
                        continue;
                    }
                }
            } else {
                None
            };
            let look = code.is_none();
            let ask = Arc::new(Ask {
                stem,
                hash,
                code,
                runs: if look { 1 } else { number("runs", 40).max(1) },
                every: number("every", if look { 1 } else { 7 }).max(1),
                compared: if look { 1 } else { number("compared", 8) },
                signature: OnceLock::new(),
                state: OnceLock::new(),
                begun: AtomicBool::new(false),
                took: AtomicU32::new(0),
                met: AtomicU32::new(0),
                last: AtomicU32::new(0),
                shots: AtomicU32::new(0),
                busy: AtomicBool::new(false),
                shot: Mutex::new(None),
                heap: Mutex::new(None),
                buffers: Mutex::new(None),
                gathered: Mutex::default(),
                asked: Instant::now(),
                over: AtomicBool::new(false),
            });
            asks.push(ask.clone());
            ASKS.write().unwrap_or_else(|e| e.into_inner()).push(ask);
            ON.store(true, Relaxed);
        }
        for ask in &asks {
            let room = || COMPILED_NOW.load(Relaxed) < 3 && crate::system::scarce::free().is_none_or(|b| b > FREE_LEAST);
            if ask.code.is_some() && ask.signature.get().is_some() && ask.state.get().is_none() && !ask.begun.load(Relaxed) && room() {
                ask.begun.store(true, Relaxed);
                COMPILED_NOW.fetch_add(1, Relaxed);
                // (The driver takes minutes for some.)
                let (device, ask) = (device.clone(), ask.clone());
                let made = std::thread::Builder::new().name("a program to try".into()).spawn(move || {
                    if let (Some(code), Some(signature)) = (&ask.code, ask.signature.get()) {
                        let began = Instant::now();
                        let state = pipeline(&device, signature, code);
                        ask.took.store(began.elapsed().as_millis() as u32, Relaxed);
                        let _ = ask.state.set(state);
                    }
                    COMPILED_NOW.fetch_sub(1, Relaxed);
                });
                if let Err(e) = made {
                    COMPILED_NOW.fetch_sub(1, Relaxed);
                    tracing::warn!("PC renderer: no thread for a program to try: {e}");
                }
            }
            let ready = ask.shot.lock().unwrap_or_else(|e| e.into_inner()).take_if(|s| through(s));
            if let Some(shot) = ready {
                let done = match &ask.code {
                    Some(_) => take(ask, &shot, tick),
                    None => lay(&said.join(&ask.stem), &shot),
                };
                if let Err(why) = done {
                    end(ask, &wanted, &said, &format!("FAILED: {why}\n"));
                }
                drop(shot);
                lands(&ask.stem, false);
                if ask.shots.load(Relaxed) >= ask.runs {
                    let text = if ask.code.is_some() { verdict(ask) } else { "LOOKED\n".into() };
                    end(ask, &wanted, &said, &text);
                }
                ask.busy.store(false, Release);
            }
            if let Some(Err(why)) = ask.state.get() {
                end(ask, &wanted, &said, &format!("FAILED: the card takes no such program: {why}\n"));
            }
            let (met, shots, since) = (ask.met.load(Relaxed), ask.shots.load(Relaxed), ask.asked.elapsed().as_secs());
            if (met == 0 && since > 240) || since > 900 {
                let waits = if ask.code.is_some() && met > 0 && ask.state.get().is_none() { "; the driver is still not through with compiling it" } else { "" };
                end(ask, &wanted, &said, &format!("FAILED: in {since} s the game ran this program {met} times, tried {shots} times{waits}\n"));
            }
        }
        if asks.iter().any(|a| a.over.load(Relaxed)) {
            let mut all = ASKS.write().unwrap_or_else(|e| e.into_inner());
            all.retain(|a| !a.over.load(Relaxed));
            ON.store(!all.is_empty(), Relaxed);
        }
    }
}

impl Drop for Ask {
    fn drop(&mut self) {
        if let Some((size, ..)) = self.buffers.get_mut().unwrap_or_else(|e| e.into_inner()).take() {
            HELD.fetch_sub(4 * size, Relaxed);
        }
    }
}

/// The word of an ask that is over.
fn end(ask: &Ask, wanted: &Path, said: &Path, text: &str) {
    if ask.over.swap(true, AcqRel) {
        return;
    }
    lands(&ask.stem, true);
    let to = said.join(format!("{}.txt", ask.stem));
    let half = to.with_extension("part");
    if let Err(e) = std::fs::write(&half, text).and_then(|()| std::fs::rename(&half, &to)) {
        tracing::warn!("PC renderer: {}: {e}", to.display());
    }
    for kind in ["dxil", "look", "how"] {
        let from = wanted.join(format!("{}.{kind}", ask.stem));
        if from.exists()
            && let Err(e) = std::fs::remove_file(&from)
        {
            tracing::warn!("PC renderer: {}: {e}", from.display());
        }
    }
}

fn pipeline(device: &ID3D12Device, signature: &ID3D12RootSignature, code: &[u8]) -> Result<ID3D12PipelineState, String> {
    let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
        pRootSignature: ManuallyDrop::new(Some(signature.clone())),
        CS: D3D12_SHADER_BYTECODE { pShaderBytecode: code.as_ptr().cast(), BytecodeLength: code.len() },
        ..Default::default()
    };
    // SAFETY: a plain creation; the code lives for the call.
    let made = unsafe { device.CreateComputePipelineState(&desc) };
    // SAFETY: ours, let go once.
    unsafe { ManuallyDrop::drop(&mut desc.pRootSignature) };
    made.map_err(err("its pipeline"))
}

/// A trial that is due now for this program, which the engine dispatches with this root signature.
pub(super) fn due(hash: u64, signature: Option<&ID3D12RootSignature>) -> Option<Due> {
    let asks = ASKS.read().unwrap_or_else(|e| e.into_inner());
    // One dispatch serves one of them: the one that waits longest.
    let mut next: Option<(u32, u32, &Arc<Ask>)> = None;
    let suspect = suspect();
    for ask in asks.iter().filter(|a| a.hash == hash && !a.over.load(Relaxed)) {
        if ask.signature.get().is_none() {
            let _ = ask.signature.set(signature?.clone());
        }
        let met = ask.met.fetch_add(1, Relaxed) + 1;
        let ready = ask.code.is_none() || matches!(ask.state.get(), Some(Ok(_)));
        let waited = met.wrapping_sub(ask.last.load(Relaxed));
        if suspect.as_ref().is_some_and(|s| *s != ask.stem) || !ready || waited < ask.every || ask.shots.load(Relaxed) >= ask.runs || ask.busy.load(Acquire) {
            continue;
        }
        if next.is_none_or(|(late, _, _)| waited - ask.every > late) {
            next = Some((waited - ask.every, met, ask));
        }
    }
    let (_, met, ask) = next?;
    if ask.busy.swap(true, AcqRel) {
        return None;
    }
    if !starts(&ask.stem) {
        ask.busy.store(false, Release);
        return None;
    }
    ask.last.store(met, Relaxed);
    Some(Due(ask.clone()))
}

pub(super) struct Due(Arc<Ask>);

impl Due {
    /// Whether what the program only reads is wanted too.
    pub(super) fn looks(&self) -> bool {
        self.0.code.is_none()
    }

    /// What the program writes and the trial neither compares nor puts back. It is said with the verdict.
    pub(super) fn leaves_out(&self, what: Vec<String>) {
        let mut g = self.0.gathered.lock().unwrap_or_else(|e| e.into_inner());
        for w in what {
            if g.left_out.len() < 24 && !g.left_out.contains(&w) {
                g.left_out.push(w);
            }
        }
    }

    /// Records it. `own`: the pack's program; `dispatch` records the engine's dispatch by whatever program is set. Behind it the state is the pack's
    /// again, and what is written has the bytes from before.
    ///
    /// # Safety
    /// `list` is open, the program's arguments are set in it, the things live and have the layouts they say.
    pub(super) unsafe fn run(
        self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList7,
        own: &ID3D12PipelineState,
        things: Vec<Thing>,
        groups: Option<[u32; 3]>,
        words: String,
        dispatch: impl Fn(),
    ) {
        // SAFETY: the caller's.
        if let Err(why) = unsafe { self.record(device, list, own, things, groups, words, dispatch) } {
            tracing::warn!("PC renderer: {} is not tried: {why}", self.0.stem);
            self.0.gathered.lock().unwrap_or_else(|e| e.into_inner()).groups = why;
            lands(&self.0.stem, false);
            self.0.busy.store(false, Release);
        }
    }

    #[expect(clippy::too_many_arguments, reason = "what a dispatch is")]
    unsafe fn record(
        &self,
        device: &ID3D12Device,
        list: &ID3D12GraphicsCommandList7,
        own: &ID3D12PipelineState,
        things: Vec<Thing>,
        groups: Option<[u32; 3]>,
        words: String,
        dispatch: impl Fn(),
    ) -> Result<(), String> {
        let ask = &*self.0;
        let (parts, size) = parts(device, &things);
        let written: u64 = parts.iter().filter(|p| things[p.thing].written).map(|p| p.foot.Footprint.RowPitch as u64 * u64::from(p.rows)).sum();
        if size > MOST {
            return Err(format!("it would take {} MB ({} of them written)", size >> 20, written >> 20));
        }
        let look = ask.code.is_none();
        let copies = if look { 2 } else { 3 };
        let mut kept = ask.buffers.lock().unwrap_or_else(|e| e.into_inner());
        if kept.as_ref().is_none_or(|k| k.0 != size) {
            if let Some((old, ..)) = kept.take() {
                HELD.fetch_sub(4 * old, Relaxed);
            }
            if HELD.load(Relaxed) > 0 && HELD.load(Relaxed) + 4 * size > HELD_MOST {
                // Later, when others are through.
                lands(&ask.stem, false);
                ask.busy.store(false, Release);
                return Ok(());
            }
            *kept = Some((size, beside(device, size.max(256))?, super::sheet::buffer(device, HEAD + copies * size, D3D12_HEAP_TYPE_READBACK)?));
            HELD.fetch_add(4 * size, Relaxed);
        }
        let (_, before, back) = kept.clone().ok_or("no buffers")?;
        drop(kept);
        let mut heap = ask.heap.lock().unwrap_or_else(|e| e.into_inner());
        if heap.is_none() {
            let desc = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 2 * PASSES as u32, NodeMask: 0 };
            // SAFETY: a plain creation.
            unsafe { device.CreateQueryHeap(&desc, &mut *heap) }.map_err(err("the clock's heap"))?;
        }
        let clock = heap.clone().ok_or("no clock")?;
        drop(heap);
        let n = ask.shots.load(Relaxed);
        let compared = look || ask.compared > 0 && n % (ask.runs / ask.compared).max(1) == 0;
        // (Who goes first changes from one time to the next.)
        let order = if n % 2 == 0 { [false, true, true, false, false, true] } else { [true, false, false, true, true, false] };
        // The word that says the card is through is not there yet.
        let mut p = std::ptr::null_mut();
        // SAFETY: a readback buffer the card is through with; everything below is recorded into the caller's list, with buffers the shot keeps.
        unsafe {
            back.Map(0, Some(&D3D12_RANGE { Begin: 0, End: 0 }), Some(&mut p)).map_err(err("the readback"))?;
            p.cast::<u8>().add(DONE as usize).cast::<u32>().write_volatile(0);
            back.Unmap(0, None);
            let writes = |p: &&Part| things[p.thing].written;
            let all = |_: &&Part| true;
            wait(list);
            copy(list, &things, parts.iter().filter(writes), &before, 0, false);
            if look {
                copy(list, &things, parts.iter().filter(all), &back, HEAD, false);
                wait(list);
                list.SetPipelineState(own);
                dispatch();
                wait(list);
                copy(list, &things, parts.iter().filter(writes), &back, HEAD + size, false);
                wait(list);
                copy(list, &things, parts.iter().filter(writes), &before, 0, true);
            } else {
                let Some(Ok(theirs)) = ask.state.get() else { return Err("no pipeline".into()) };
                let mut owns = 0;
                for (i, &its) in order.iter().enumerate() {
                    list.SetPipelineState(if its { theirs } else { own });
                    wait(list);
                    list.EndQuery(&clock, D3D12_QUERY_TYPE_TIMESTAMP, 2 * i as u32);
                    dispatch();
                    wait(list);
                    list.EndQuery(&clock, D3D12_QUERY_TYPE_TIMESTAMP, 2 * i as u32 + 1);
                    // Copy 0 has what the pack's wrote, 1 what it wrote the second time, 2 what the new one did.
                    let place = if its { 2 } else { owns };
                    owns += u64::from(!its);
                    if compared && (its || owns <= 2) {
                        copy(list, &things, parts.iter().filter(writes), &back, HEAD + place * size, false);
                        wait(list);
                    }
                    copy(list, &things, parts.iter().filter(writes), &before, 0, true);
                    wait(list);
                }
                list.ResolveQueryData(&clock, D3D12_QUERY_TYPE_TIMESTAMP, 0, 2 * PASSES as u32, &back, 0);
            }
            wait(list);
            list.SetPipelineState(own);
            let done = D3D12_WRITEBUFFERIMMEDIATE_PARAMETER { Dest: back.GetGPUVirtualAddress() + DONE, Value: 1 };
            list.WriteBufferImmediate(1, &done, Some(&D3D12_WRITEBUFFERIMMEDIATE_MODE_MARKER_OUT));
        }
        let names = things.iter().map(|t| (t.label.clone(), t.written, if let What::Bytes { address, len, .. } = t.what { Some((address, len)) } else { None })).collect();
        ask.shots.fetch_add(1, Relaxed);
        let shot = Shot { parts, names, size, before, back, order, compared, groups, words, began: Instant::now(), _kept: things };
        *ask.shot.lock().unwrap_or_else(|e| e.into_inner()) = Some(shot);
        Ok(())
    }
}

/// A buffer in the PC's memory both sides reach, which can be copied to and from.
fn beside(device: &ID3D12Device, bytes: u64) -> Result<ID3D12Resource, String> {
    let heap = D3D12_HEAP_PROPERTIES {
        Type: D3D12_HEAP_TYPE_CUSTOM,
        CPUPageProperty: D3D12_CPU_PAGE_PROPERTY_WRITE_BACK,
        MemoryPoolPreference: D3D12_MEMORY_POOL_L0,
        ..Default::default()
    };
    let desc = super::space::buffer_desc(bytes, D3D12_RESOURCE_FLAG_NONE);
    let mut r: Option<ID3D12Resource> = None;
    // SAFETY: a plain creation.
    unsafe { device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &desc, D3D12_RESOURCE_STATE_COMMON, None, &mut r) }.map_err(err("a buffer beside the card"))?;
    r.ok_or_else(|| "no buffer beside the card".into())
}

fn through(s: &Shot) -> bool {
    let mut p = std::ptr::null_mut();
    // SAFETY: a live readback buffer; the word is the card's to write.
    unsafe {
        if s.back.Map(0, None, Some(&mut p)).is_err() {
            return s.began.elapsed().as_secs() > 20;
        }
        let done = p.cast::<u8>().add(DONE as usize).cast::<u32>().read_volatile() == 1;
        s.back.Unmap(0, None);
        done || s.began.elapsed().as_secs() > 60
    }
}

fn parts(device: &ID3D12Device, things: &[Thing]) -> (Vec<Part>, u64) {
    let (mut all, mut end) = (Vec::new(), 0u64);
    for (thing, t) in things.iter().enumerate() {
        match &t.what {
            What::Bytes { len, .. } => {
                let from = end.next_multiple_of(512);
                let foot = D3D12_PLACED_SUBRESOURCE_FOOTPRINT {
                    Offset: from,
                    Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: DXGI_FORMAT_UNKNOWN, Width: *len as u32, Height: 1, Depth: 1, RowPitch: *len as u32 },
                };
                all.push(Part { thing, sub: 0, foot, rows: 1, row: *len });
                end = from + len;
            }
            What::Texture { resource, now } => {
                for sub in 0..now.len() as u32 {
                    let (mut foot, mut rows, mut row, mut bytes) = (D3D12_PLACED_SUBRESOURCE_FOOTPRINT::default(), 0, 0, 0);
                    let from = end.next_multiple_of(512);
                    // SAFETY: plain queries of a live texture.
                    unsafe { device.GetCopyableFootprints(&resource.GetDesc(), sub, 1, from, Some(&mut foot), Some(&mut rows), Some(&mut row), Some(&mut bytes)) };
                    if bytes != u64::MAX {
                        end = from + bytes;
                        all.push(Part { thing, sub, foot, rows, row });
                    }
                }
            }
        }
    }
    (all, end.next_multiple_of(512))
}

/// All before is done and seen before all that comes.
///
/// # Safety
/// `list` is open.
unsafe fn wait(list: &ID3D12GraphicsCommandList7) {
    let all = D3D12_GLOBAL_BARRIER {
        SyncBefore: D3D12_BARRIER_SYNC_ALL,
        SyncAfter: D3D12_BARRIER_SYNC_ALL,
        AccessBefore: D3D12_BARRIER_ACCESS_COMMON,
        AccessAfter: D3D12_BARRIER_ACCESS_COMMON,
    };
    let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_GLOBAL, NumBarriers: 1, Anonymous: D3D12_BARRIER_GROUP_0 { pGlobalBarriers: &all } };
    // SAFETY: the caller's list; the barrier lives for the call.
    unsafe { list.Barrier(&[group]) };
}

/// Copies parts to a buffer from `base` on, or back from there. The textures have their layouts again behind it.
///
/// # Safety
/// As [`Due::run`]; nothing before is still at work on the things.
unsafe fn copy<'a>(list: &ID3D12GraphicsCommandList7, things: &[Thing], parts: impl Iterator<Item = &'a Part>, buffer: &ID3D12Resource, base: u64, back: bool) {
    let parts: Vec<&Part> = parts.collect();
    let turn = |leave: bool| {
        let mut all = Vec::new();
        for p in &parts {
            let What::Texture { resource, now } = &things[p.thing].what else { continue };
            let is = now[p.sub as usize];
            if is == Layout::Home {
                continue;
            }
            let (sync, access) = is.uses();
            let (copy_access, copy_layout) = if back { (D3D12_BARRIER_ACCESS_COPY_DEST, D3D12_BARRIER_LAYOUT_COPY_DEST) } else { (D3D12_BARRIER_ACCESS_COPY_SOURCE, D3D12_BARRIER_LAYOUT_COPY_SOURCE) };
            let (own, copies) = ((sync, access, is.api()), (D3D12_BARRIER_SYNC_COPY, copy_access, copy_layout));
            let (from, to) = if leave { (own, copies) } else { (copies, own) };
            all.push(D3D12_TEXTURE_BARRIER {
                SyncBefore: from.0,
                SyncAfter: to.0,
                AccessBefore: from.1,
                AccessAfter: to.1,
                LayoutBefore: from.2,
                LayoutAfter: to.2,
                // SAFETY: lent for the call; nothing is counted.
                pResource: unsafe { std::mem::transmute_copy(resource) },
                Subresources: D3D12_BARRIER_SUBRESOURCE_RANGE { IndexOrFirstMipLevel: p.sub, ..Default::default() },
                Flags: D3D12_TEXTURE_BARRIER_FLAG_NONE,
            });
        }
        if !all.is_empty() {
            let group = D3D12_BARRIER_GROUP { Type: D3D12_BARRIER_TYPE_TEXTURE, NumBarriers: all.len() as u32, Anonymous: D3D12_BARRIER_GROUP_0 { pTextureBarriers: all.as_ptr() } };
            // SAFETY: the caller's list; the barriers live for the call.
            unsafe { list.Barrier(&[group]) };
        }
    };
    turn(true);
    for p in &parts {
        // SAFETY: the caller's.
        unsafe {
            match &things[p.thing].what {
                What::Bytes { resource, at, len, .. } => {
                    if back {
                        list.CopyBufferRegion(resource, *at, buffer, base + p.foot.Offset, *len);
                    } else {
                        list.CopyBufferRegion(buffer, base + p.foot.Offset, resource, *at, *len);
                    }
                }
                What::Texture { resource, .. } => {
                    let mut foot = p.foot;
                    foot.Offset += base;
                    let own = D3D12_TEXTURE_COPY_LOCATION {
                        pResource: std::mem::transmute_copy(resource),
                        Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX,
                        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: p.sub },
                    };
                    let there = D3D12_TEXTURE_COPY_LOCATION {
                        pResource: std::mem::transmute_copy(buffer),
                        Type: D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT,
                        Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: foot },
                    };
                    let (to, from) = if back { (own, there) } else { (there, own) };
                    list.CopyTextureRegion(&to, 0, 0, 0, &from, None);
                }
            }
        }
    }
    turn(false);
}

struct Mapped<'a>(&'a ID3D12Resource, &'a [u8]);

impl<'a> Mapped<'a> {
    fn new(r: &'a ID3D12Resource) -> Result<Self, String> {
        let mut p = std::ptr::null_mut();
        // SAFETY: a live buffer in the PC's memory the card is through with; it stays mapped as long as this lives.
        unsafe {
            r.Map(0, None, Some(&mut p)).map_err(err("reading what was written"))?;
            Ok(Mapped(r, std::slice::from_raw_parts(p.cast(), r.GetDesc().Width as usize)))
        }
    }
}

impl Drop for Mapped<'_> {
    fn drop(&mut self) {
        // SAFETY: mapped in [`Self::new`].
        unsafe { self.0.Unmap(0, None) };
    }
}

/// One trial's times and differences.
fn take(ask: &Ask, s: &Shot, tick: f64) -> Result<(), String> {
    let back = Mapped::new(&s.back)?;
    let bytes = back.1;
    if bytes[DONE as usize] != 1 {
        return Err("the card did not come to its end".into());
    }
    let ticks: Vec<u64> = bytes[..16 * PASSES].chunks_exact(8).map(|b| u64::from_le_bytes(b.try_into().expect("eight"))).collect();
    let mut g = ask.gathered.lock().unwrap_or_else(|e| e.into_inner());
    let (mut own, mut theirs) = (f64::INFINITY, f64::INFINITY);
    for (i, &its) in s.order.iter().enumerate() {
        let ms = ticks[2 * i + 1].saturating_sub(ticks[2 * i]) as f64 * tick;
        if its { theirs = theirs.min(ms) } else { own = own.min(ms) }
    }
    g.own.push(own);
    g.theirs.push(theirs);
    if own > 0.0 {
        g.ratios.push(theirs / own);
    }
    g.groups = s.groups.map_or_else(|| "by the card's count".into(), |n| format!("{n:?}"));
    if !s.compared {
        return Ok(());
    }
    let before = Mapped::new(&s.before)?;
    g.compared += 1;
    for (t, (label, written, _)) in s.names.iter().enumerate().filter(|(_, n)| n.1) {
        debug_assert!(written);
        let at = match g.of.iter().position(|d| d.label == *label) {
            Some(i) => i,
            None => {
                g.of.push(Differs { label: label.clone(), ..Default::default() });
                g.of.len() - 1
            }
        };
        let d = &mut g.of[at];
        for p in s.parts.iter().filter(|p| p.thing == t) {
            let f = &p.foot.Footprint;
            let format = plain(f.Format.0);
            let texel = if format == 0 { 4 } else { (p.row / u64::from(f.Width.max(1))).max(1) as usize };
            if d.what.is_empty() {
                d.what = if format == 0 { format!("{} bytes", p.row) } else { format!("{}x{}x{} format {}", f.Width, f.Height, f.Depth, f.Format.0) };
            }
            for y in 0..(p.rows * f.Depth.max(1)) as usize {
                let from = p.foot.Offset as usize + y * f.RowPitch as usize;
                let row = |base: usize, of: &'_ [u8]| -> *const u8 { of[base + from..][..p.row as usize].as_ptr() };
                let size = s.size as usize;
                let (h, n) = (HEAD as usize, p.row as usize);
                // SAFETY: rows of the two mapped buffers, whose bounds were looked at just now.
                let [was, one, two, new] = unsafe { [row(0, before.1), row(h, bytes), row(h + size, bytes), row(h + 2 * size, bytes)].map(|r| std::slice::from_raw_parts(r, n)) };
                d.texels += (n / texel) as u64;
                if one == new && one == two && was == one {
                    continue;
                }
                for x in 0..n / texel {
                    let of = |r: &'_ [u8]| -> [u8; 16] {
                        let mut b = [0; 16];
                        b[..texel.min(16)].copy_from_slice(&r[x * texel..][..texel.min(16)]);
                        b
                    };
                    let (a, b, c) = (of(one), of(two), of(new));
                    d.changed += u64::from(of(was) != a);
                    if a != b {
                        d.unsteady += 1;
                        continue;
                    }
                    if a == c {
                        continue;
                    }
                    d.other += 1;
                    let (va, vc) = (numbers(format, &a), numbers(format, &c));
                    let far = va.iter().zip(&vc).map(|(a, c)| if a.to_bits() == c.to_bits() { 0.0 } else { f64::from((a - c).abs()) }).fold(0.0, |m: f64, v| if v.is_nan() { f64::INFINITY } else { m.max(v) });
                    d.most = d.most.max(far);
                    d.sum += if far.is_finite() { far } else { 0.0 };
                    if d.seen.len() < 12 && (d.seen.len() as u64) * 97 <= d.other {
                        let raw = |b: &[u8; 16]| b[..texel.min(16)].iter().rev().map(|b| format!("{b:02x}")).collect::<String>();
                        let place = if format == 0 { format!("byte {:#x}", 4 * x) } else { format!("part {} at {x},{y}", p.sub) };
                        d.seen.push(format!("{place}: before {} the pack's {} {va:?} the new one's {} {vc:?}", raw(&of(was)), raw(&a), raw(&c)));
                    }
                }
            }
        }
    }
    Ok(())
}

/// The format a typeless one is read as here; 0: bytes of a buffer, by words.
fn plain(format: i32) -> i32 {
    match format {
        1 => 2,
        9 => 10,
        15 => 16,
        23 => 24,
        27 => 28,
        33 => 34,
        39 | 40 => 41,
        44 => 41,
        48 => 49,
        53 | 55 => 54,
        60 => 61,
        f => f,
    }
}

fn half(b: &[u8]) -> f32 {
    let h = u32::from(u16::from_le_bytes([b[0], b[1]]));
    small(h & 0x7fff, 10) * if h >> 15 != 0 { -1.0 } else { 1.0 }
}

/// A number with five bits of exponent above `bits` of mantissa.
fn small(v: u32, bits: u32) -> f32 {
    let (e, m) = (v >> bits & 31, (v & ((1 << bits) - 1)) as f32 / (1 << bits) as f32);
    match e {
        0 => m * 2f32.powi(-14),
        31 => if m == 0.0 { f32::INFINITY } else { f32::NAN },
        _ => (1.0 + m) * 2f32.powi(e as i32 - 15),
    }
}

/// The channels of a texel. (Whole numbers as such.)
fn numbers(format: i32, b: &[u8; 16]) -> [f32; 4] {
    let word = |i: usize| u32::from_le_bytes([b[4 * i], b[4 * i + 1], b[4 * i + 2], b[4 * i + 3]]);
    let short = |i: usize| u16::from_le_bytes([b[2 * i], b[2 * i + 1]]);
    let w = word(0);
    match format {
        2 | 6 | 16 | 41 | 0 => [0, 1, 2, 3].map(|i| f32::from_bits(word(i))),
        3 | 7 | 17 | 42 => [0, 1, 2, 3].map(|i| word(i) as f32),
        10 | 34 | 54 => [0, 1, 2, 3].map(|i| half(&b[2 * i..])),
        11 | 35 | 56 => [0, 1, 2, 3].map(|i| f32::from(short(i)) / 65535.0),
        13 | 37 | 58 => [0, 1, 2, 3].map(|i| (f32::from(short(i) as i16) / 32767.0).max(-1.0)),
        12 | 36 | 57 => [0, 1, 2, 3].map(|i| f32::from(short(i))),
        24 => [(w & 1023) as f32 / 1023.0, (w >> 10 & 1023) as f32 / 1023.0, (w >> 20 & 1023) as f32 / 1023.0, (w >> 30) as f32 / 3.0],
        26 => [small(w & 0x7ff, 6), small(w >> 11 & 0x7ff, 6), small(w >> 22, 5), 0.0],
        67 => {
            let e = 2f32.powi((w >> 27) as i32 - 24);
            [(w & 511) as f32 * e, (w >> 9 & 511) as f32 * e, (w >> 18 & 511) as f32 * e, 0.0]
        }
        28 | 29 | 49 | 61 | 87 => [0, 1, 2, 3].map(|i| f32::from(b[i]) / 255.0),
        31 | 51 | 63 => [0, 1, 2, 3].map(|i| (f32::from(b[i] as i8) / 127.0).max(-1.0)),
        _ => [0, 1, 2, 3].map(|i| f32::from(b[i])),
    }
}

fn middle(all: &[f64]) -> f64 {
    let mut all = all.to_vec();
    all.sort_by(f64::total_cmp);
    all.get(all.len() / 2).copied().unwrap_or(0.0)
}

fn verdict(ask: &Ask) -> String {
    let g = ask.gathered.lock().unwrap_or_else(|e| e.into_inner());
    let (own, theirs, ratio) = (middle(&g.own), middle(&g.theirs), middle(&g.ratios));
    let mut r = g.ratios.clone();
    r.sort_by(f64::total_cmp);
    let tenth = |n: usize| r.get(r.len() * n / 10).copied().unwrap_or(0.0);
    let mut text = format!(
        "TIME the pack's {own:.4} ms, the new one {theirs:.4} ms: {:+.1} % (from {:+.1} to {:+.1} in eight of ten; {} trials, groups {}); the driver compiled it in {:.1} s\n",
        (ratio - 1.0) * 100.0,
        (tenth(1) - 1.0) * 100.0,
        (tenth(9) - 1.0) * 100.0,
        g.own.len(),
        g.groups,
        f64::from(ask.took.load(Relaxed)) / 1e3
    );
    let other: u64 = g.of.iter().map(|d| d.other).sum();
    let changed: u64 = g.of.iter().map(|d| d.changed).sum();
    let _ = writeln!(text, "RESULT {} ({} trials compared; the pack's program changed {changed} texels or words in all of them)", if other == 0 { "THE SAME, bit for bit" } else { "NOT THE SAME" }, g.compared);
    for w in &g.left_out {
        let _ = writeln!(text, "NOT COMPARED {w}");
    }
    for d in &g.of {
        let _ = writeln!(
            text,
            "{} ({}): of {} texels {} are changed, {} come out another way each time the pack's program runs, {} are other than the pack's: by {:.6} at most, {:.8} on average of those",
            d.label, d.what, d.texels, d.changed, d.unsteady, d.other, d.most, if d.other == 0 { 0.0 } else { d.sum / d.other as f64 }
        );
        d.seen.iter().for_each(|s| drop(writeln!(text, "    {s}")));
    }
    text
}

/// What a program was given and what it wrote, into files.
fn lay(to: &Path, s: &Shot) -> Result<(), String> {
    let said = |e: std::io::Error| format!("{}: {e}", to.display());
    std::fs::create_dir_all(to).map_err(said)?;
    let back = Mapped::new(&s.back)?;
    let mut text = format!("groups {}\nwords {}\n", s.groups.map_or_else(|| "by the card's count".into(), |n| format!("{n:?}")), s.words);
    for (n, p) in s.parts.iter().enumerate() {
        let (label, written, bytes) = &s.names[p.thing];
        let f = &p.foot.Footprint;
        for (after, base) in [(false, HEAD), (true, HEAD + s.size)] {
            if after && !written {
                continue;
            }
            let mut rows = Vec::with_capacity(p.row as usize * p.rows as usize);
            for y in 0..(p.rows * f.Depth.max(1)) as usize {
                let from = (base + p.foot.Offset) as usize + y * f.RowPitch as usize;
                rows.extend_from_slice(&back.1[from..from + p.row as usize]);
            }
            let file = format!("{n:03}{}.bin", if after { "-after" } else { "" });
            std::fs::write(to.join(&file), rows).map_err(said)?;
            let what = match bytes {
                Some((address, len)) => format!("buffer {len} bytes at {address:#x}"),
                None => format!("texture part {} {}x{}x{} format {} row {} bytes, {} rows", p.sub, f.Width, f.Height, f.Depth, f.Format.0, p.row, p.rows),
            };
            let _ = writeln!(text, "{file} {label} {what}{}", if *written { if after { " (written: behind the program)" } else { " (written: in front of the program)" } } else { "" });
        }
    }
    std::fs::write(to.join("things.txt"), text).map_err(said)
}
