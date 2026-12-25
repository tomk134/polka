//! Keeps the card's clock up while the screen is black.
//!
//! On the black screen between two scenes, and while a save loads, the engine gives the card 3 to 11 draws a frame. Reflex's boost keeps the memory's
//! clock up there, but the core's only as far as there is something to do: a menu's draws hold it at 2,000 MHz, a black screen's let it fall to 780,
//! and it comes back 200 to 300 ms after the work does (measured for Tequila on an RTX 4080 SUPER, 2026-12-23). The first frames of the scene behind it
//! take longer for that. So the card gets something to do on those frames: one group of threads that counts, on a compute queue of its own, which
//! nothing of the engine's waits for. A frame with a picture in it ends that at once, and so does a minute.
//!
//! `POLKA_CARD_AWAKE=0` turns it off. From Tequila's and Polka's `cardawake.rs` (GPL-3.0-or-later), without its boost behind menus: that is Reflex's
//! setting here.
use std::mem::ManuallyDrop;
use std::sync::{Mutex, OnceLock, PoisonError};
use std::time::{Duration, Instant};

use windows::Win32::Graphics::Direct3D12::*;
use windows::core::Interface;

use crate::d3d::err;

const CODE: &[u8] = include_bytes!("../../shaders/awake.dxil");
/// A frame of fewer draws leaves the card nothing to do. (A menu has about 77.)
const DARK: u64 = 30;
/// So many dark frames in a row begin it. A single one is the frame without a picture between two shots of a film, and the clock only falls some tenths
/// of a second into the dark.
const BEGINS: u32 = 4;
/// There has to be a picture for this long before the next dark counts as another.
const ENDS: Duration = Duration::from_millis(1500);
/// So long at the most: whoever leaves the game in the dark has an idle card again.
const MOST: Duration = Duration::from_secs(60);
/// How often it goes round: about 8 ms at 2,700 MHz.
const ROUNDS: u32 = 4_000_000;

struct Watch {
    /// The dark frames in a row.
    dark: u32,
    /// When the first dark frame came, and the first with a picture after them.
    since: Option<Instant>,
    picture: Option<Instant>,
}

impl Watch {
    const fn new() -> Watch {
        Watch { dark: 0, since: None, picture: None }
    }

    /// A frame of `draws` ended `now`: whether the card is to have something to do.
    fn frame(&mut self, draws: u64, now: Instant) -> bool {
        if draws >= DARK {
            self.dark = 0;
            if now.duration_since(*self.picture.get_or_insert(now)) >= ENDS {
                self.since = None;
            }
            return false;
        }
        self.picture = None;
        self.dark = self.dark.saturating_add(1);
        self.dark >= BEGINS && now.duration_since(*self.since.get_or_insert(now)) < MOST
    }
}

/// The counting, recorded once and sent again whenever the last one has run.
struct Load {
    queue: ID3D12CommandQueue,
    list: ID3D12CommandList,
    fence: ID3D12Fence,
    sent: u64,
    /// What the list needs as long as it is sent.
    _kept: (ID3D12CommandAllocator, ID3D12RootSignature, ID3D12PipelineState, ID3D12Resource),
}

// SAFETY: D3D12's objects are free-threaded, and whoever sends the list holds the lock it is kept under.
unsafe impl Send for Load {}

impl Load {
    fn new(device: &ID3D12Device) -> Result<Load, String> {
        const KIND: D3D12_COMMAND_LIST_TYPE = D3D12_COMMAND_LIST_TYPE_COMPUTE;
        // SAFETY: plain creations; the descriptions live for the calls, and what the list names is kept beside it.
        unsafe {
            let signature: ID3D12RootSignature = device.CreateRootSignature(0, CODE).map_err(err("the root signature to count with"))?;
            let mut desc = D3D12_COMPUTE_PIPELINE_STATE_DESC {
                pRootSignature: ManuallyDrop::new(Some(signature.clone())),
                CS: D3D12_SHADER_BYTECODE { pShaderBytecode: CODE.as_ptr().cast(), BytecodeLength: CODE.len() },
                ..Default::default()
            };
            let made = device.CreateComputePipelineState::<ID3D12PipelineState>(&desc);
            ManuallyDrop::drop(&mut desc.pRootSignature);
            let pipeline = made.map_err(err("the program that counts"))?;
            let heap = D3D12_HEAP_PROPERTIES { Type: D3D12_HEAP_TYPE_DEFAULT, ..Default::default() };
            let buffer = D3D12_RESOURCE_DESC {
                Dimension: D3D12_RESOURCE_DIMENSION_BUFFER,
                Width: 256,
                Height: 1,
                DepthOrArraySize: 1,
                MipLevels: 1,
                SampleDesc: windows::Win32::Graphics::Dxgi::Common::DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                Layout: D3D12_TEXTURE_LAYOUT_ROW_MAJOR,
                Flags: D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS,
                ..Default::default()
            };
            let mut sums: Option<ID3D12Resource> = None;
            // (A buffer is taken to what a list does with it by itself.)
            device.CreateCommittedResource(&heap, D3D12_HEAP_FLAG_NONE, &buffer, D3D12_RESOURCE_STATE_COMMON, None, &mut sums).map_err(err("the buffer to count in"))?;
            let sums = sums.ok_or("no buffer to count in")?;
            let queue: ID3D12CommandQueue = device.CreateCommandQueue(&D3D12_COMMAND_QUEUE_DESC { Type: KIND, ..Default::default() }).map_err(err("the queue to count on"))?;
            let allocator: ID3D12CommandAllocator = device.CreateCommandAllocator(KIND).map_err(err("the memory to count with"))?;
            let list: ID3D12GraphicsCommandList = device.CreateCommandList(0, KIND, &allocator, &pipeline).map_err(err("the list to count with"))?;
            list.SetComputeRootSignature(&signature);
            list.SetComputeRoot32BitConstant(0, ROUNDS, 0);
            list.SetComputeRootUnorderedAccessView(1, sums.GetGPUVirtualAddress());
            list.Dispatch(1, 1, 1);
            list.Close().map_err(err("the list to count with"))?;
            let fence = device.CreateFence(0, D3D12_FENCE_FLAG_NONE).map_err(err("the fence to count by"))?;
            Ok(Load { queue, list: list.cast().map_err(err("the list to count with"))?, fence, sent: 0, _kept: (allocator, signature, pipeline, sums) })
        }
    }

    /// Sends it again, unless the last one still runs: whether it did.
    fn send(&mut self) -> Result<bool, String> {
        // SAFETY: a closed list whose last run is over, and objects that live as long as this does.
        unsafe {
            if self.fence.GetCompletedValue() < self.sent {
                return Ok(false);
            }
            self.queue.ExecuteCommandLists(&[Some(self.list.clone())]);
            self.sent += 1;
            self.queue.Signal(&self.fence, self.sent).map_err(err("the sign that it has counted"))?;
        }
        Ok(true)
    }
}

fn on() -> bool {
    static ON: OnceLock<bool> = OnceLock::new();
    *ON.get_or_init(|| {
        let on = !std::env::var("POLKA_CARD_AWAKE").is_ok_and(|v| ["0", "off", "false", "no"].contains(&v.trim()));
        tracing::info!("the card {} (POLKA_CARD_AWAKE)", if on { "is kept awake on black screens" } else { "may fall asleep on black screens" });
        on
    })
}

/// The engine ended a frame that had so many draws.
pub(super) fn frame(draws: u64) {
    /// (No load: nobody needed one yet, or it failed and is not tried again.)
    struct Now {
        watch: Watch,
        load: Option<Load>,
        failed: bool,
    }
    static NOW: Mutex<Now> = Mutex::new(Now { watch: Watch::new(), load: None, failed: false });
    if !on() {
        return;
    }
    let mut now = NOW.lock().unwrap_or_else(PoisonError::into_inner);
    if !now.watch.frame(draws, Instant::now()) || now.failed {
        return;
    }
    let done = match (&mut now.load, super::card::get()) {
        (Some(load), _) => load.send(),
        (None, None) => return,
        (none, Some(card)) => Load::new(&card.device).and_then(|load| none.insert(load).send()),
    };
    if let Err(why) = done {
        tracing::warn!("the card gets nothing to do on black screens from here on: {why}");
        (now.load, now.failed) = (None, true);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Frames of `draws` for `ms`, at 60 a second: what the last of them says.
    fn play(watch: &mut Watch, at: &mut Instant, draws: u64, ms: u64) -> bool {
        let end = *at + Duration::from_millis(ms);
        let mut said = false;
        while *at < end {
            said = watch.frame(draws, *at);
            *at += Duration::from_micros(16_667);
        }
        said
    }

    #[test]
    fn only_a_black_screen_gets_something_to_do_and_the_world_never() {
        let (mut watch, mut at) = (Watch::new(), Instant::now());
        assert!(!play(&mut watch, &mut at, 6000, 3000));
        assert!(!play(&mut watch, &mut at, 77, 200_000), "a menu has its own work");
        assert!(play(&mut watch, &mut at, 3, 100), "before the clock has fallen");
        assert!(!watch.frame(6000, at), "the first frame of the world ends it");
        assert!(!play(&mut watch, &mut at, 3, 30), "one frame without a picture is nothing yet");
        assert!(play(&mut watch, &mut at, 3, 100));
    }

    #[test]
    fn a_game_left_in_the_dark_has_an_idle_card_after_a_minute_and_the_next_dark_an_awake_one() {
        let (mut watch, mut at) = (Watch::new(), Instant::now());
        assert!(play(&mut watch, &mut at, 3, 59_000));
        assert!(!play(&mut watch, &mut at, 3, 2000) && !play(&mut watch, &mut at, 3, 300_000));
        assert!(!play(&mut watch, &mut at, 6000, 1000));
        assert!(!play(&mut watch, &mut at, 3, 1000), "a flash of a picture begins nothing anew");
        assert!(!play(&mut watch, &mut at, 6000, 2000));
        assert!(play(&mut watch, &mut at, 3, 1000));
    }

    #[test]
    fn a_count_ends_and_is_sent_again() {
        let Some(gpu) = crate::render::testgpu::Gpu::get() else { return };
        let mut load = Load::new(&gpu.device).unwrap();
        let began = Instant::now();
        while load.sent < 3 && began.elapsed() < Duration::from_secs(10) {
            load.send().unwrap();
            std::thread::sleep(Duration::from_millis(1));
        }
        assert_eq!(load.sent, 3, "after {:?}", began.elapsed());
        // SAFETY: a plain question.
        while unsafe { load.fence.GetCompletedValue() } < 3 && began.elapsed() < Duration::from_secs(10) {
            std::thread::sleep(Duration::from_millis(1));
        }
        println!("3 counts in {:?}", began.elapsed());
    }
}
