//! What the engine steadies with its own frames before, given to Ray Reconstruction as this frame made it.
//!
//! Ray Reconstruction takes the noise out of the picture and steadies it. The engine still does that with the bounced light and with the picture at
//! half size, each in a program of its own; both are heavier with the frames before than without. So with Ray Reconstruction on, each can be left to
//! it. That may show: light from few rays that changes slowly and in patches is what Ray Reconstruction is worst at. Both are on since 12-25 (the player's
//! word, to be judged in play); `=0` turns each off.
//!
//! * `POLKA_RAW_LIGHT`: the bounced light of this frame alone (`shaders/raw_light.hlsl`). What widens the marks of light that is new to the
//!   picture is left out too: only the blend with the frames before reads them.
//! * `POLKA_RAW_HALF`: the picture at half size, which the depth of field, the haze of heat and the glow of fog are made of, as the engine makes it
//!   where the camera cuts (`shaders/raw_half.hlsl`). The two passes that find out where the frame before cannot be used are left out too.
//!
//! The probes' own light, the store of light in the world and the rays' hits keep what they gather over time: Ray Reconstruction never sees those.
use std::mem::ManuallyDrop;
use std::sync::OnceLock;
use std::sync::atomic::{AtomicBool, Ordering::Relaxed};

use windows::Win32::Graphics::Direct3D12::*;

use super::switched::Switch;
use crate::d3d::err;

static LIGHT: Switch = Switch::for_trying("POLKA_RAW_LIGHT", "bounced light goes to Ray Reconstruction without the engine's blend with the frames before");
static HALF: Switch = Switch::for_trying("POLKA_RAW_HALF", "the picture at half size (depth of field, haze) is made without the frame before under Ray Reconstruction");

/// One of the engine's programs, ours in its place, and those that work for nobody then.
struct Raw {
    switch: &'static Switch,
    hash: u64,
    code: &'static [u8],
    needless: &'static [u64],
    begun: AtomicBool,
    /// None: the card does not take it.
    state: OnceLock<Option<ID3D12PipelineState>>,
}

static ALL: [Raw; 2] = [
    Raw {
        switch: &LIGHT,
        hash: 0x34fb_51b8_a031_2e82,
        code: include_bytes!("../../shaders/raw_light.dxil"),
        // CS_ScreenSpaceBentCones_DisocclusionDilate, there and back.
        needless: &[0x3811_b073_4e38_9cd6],
        begun: AtomicBool::new(false),
        state: OnceLock::new(),
    },
    Raw {
        switch: &HALF,
        hash: 0xc89f_7bd3_8af4_f529,
        code: include_bytes!("../../shaders/raw_half.dxil"),
        // CS_ReconstructSurfaces, CS_Disocclusion.
        needless: &[0x11bb_ed94_ee7a_3243, 0x488b_12f5_81b3_7bfc],
        begun: AtomicBool::new(false),
        state: OnceLock::new(),
    },
];

/// What is dispatched in the place of the engine's program.
pub(super) enum Instead {
    Nothing,
    /// It binds what the engine's binds.
    Program(ID3D12PipelineState),
}

/// For the program `hash`, which is dispatched with this root signature while Ray Reconstruction is on. `None`: it runs as ever, also while ours is
/// still being compiled.
pub(super) fn instead(device: &ID3D12Device, hash: u64, signature: Option<&ID3D12RootSignature>) -> Option<Instead> {
    let raw = ALL.iter().find(|r| r.hash == hash || r.needless.contains(&hash))?;
    if !raw.switch.may_be_on() {
        return None;
    }
    match raw.state.get() {
        Some(made) => {
            let made = made.as_ref().filter(|_| raw.switch.on())?;
            Some(if raw.hash == hash { Instead::Program(made.clone()) } else { Instead::Nothing })
        }
        None => {
            if raw.hash == hash && !raw.begun.swap(true, Relaxed) {
                begin(raw, device.clone(), signature?.clone());
            }
            None
        }
    }
}

/// Has it compiled beside the game.
fn begin(raw: &'static Raw, device: ID3D12Device, signature: ID3D12RootSignature) {
    let make = move || {
        let made = pipeline(&device, &signature, raw.code);
        if let Err(why) = &made {
            tracing::warn!("Ray Reconstruction: the program in the place of {:016x} is not to be had, so the engine's stays: {why}", raw.hash);
        }
        // (Set once: only one thread was begun.)
        let _ = raw.state.set(made.ok());
    };
    if let Err(e) = std::thread::Builder::new().name("raw light".into()).spawn(make) {
        tracing::warn!("Ray Reconstruction: no thread to compile the program in the place of {:016x}, so the engine's stays: {e}", raw.hash);
    }
}

pub(super) fn pipeline(device: &ID3D12Device, signature: &ID3D12RootSignature, code: &[u8]) -> Result<ID3D12PipelineState, String> {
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
