//! The renderer: what draws the game's frame (`docs/PC_RENDER.md`).
//!
//! The engine's own graphics functions are replaced as a whole: what they would have written as console commands is read from the
//! engine's state and recorded into D3D12 command lists of ours. No console command, table or descriptor is made or read on the way.
//!
//! * [`desc`]: a pipeline as the engine describes it (programs by hash, fixed-function state).
//! * [`plan`]: what a pipeline of ours wants set before a draw or dispatch, in root parameter order.
//! * [`pack`]: the finished PC programs and their binding data ([`bindings`]). [`rootsig`]: a pipeline's root signature and its plan, made
//!   of that data. [`pipelines`]: all of it for a description, and the pipeline state from a thread of its own ([`values`] and [`joined`]: which
//!   programs fit each other; [`formats`]: the engine's formats as the card has them). [`programs`]: the engine's pipeline objects.
//! * [`card`]: which card, and its device. [`space`]: the title's memory on the card, [`buffers`]: what the engine puts into it. [`textures`], [`targets`], [`views`]: what is
//!   drawn into and read from. [`files`]: the textures of the game's files. [`rays`]: the structures rays are traced through.
//! * [`device`]: what the engine takes for the console's device; [`objects`], [`resources`], [`samplers`]: what that gives it; [`sizes`], [`pace`],
//!   [`met`]: what it answers and hears.
//! * [`engine`]: what is read of the engine's state. [`recorder`]: draws, dispatches, clears, copies and queries, made of it; [`layouts`]: the
//!   barriers between them. [`submit`]: the lists on the card's queues. [`present`]: the end of a frame. [`screen`]: the window.
//! * [`neural`]: NVIDIA's neural rendering on the finished picture, under the interface.
//! * [`dlss`]: NVIDIA's upscaler in the place of the engine's. [`generate`], [`dlssg`], [`streamline`]: pictures between the engine's frames.
//! * [`hooks`]: the engine's functions that all this takes the place of, [`on256`]: numbers changed in others; [`start`]: how it gets there. [`sheet`]: what is in our textures,
//!   [`listing`]: what was drawn, [`figures`]: what the player's panel shows of it, [`crash`]: what the card was at when it stopped, [`driver`]: what the driver does about pipelines.
mod ahead;
mod awake;
mod beside;
pub mod bindings;
pub(crate) mod buffers;
mod cached;
pub(crate) mod canvas;
mod card;
pub(crate) mod clock;
pub(crate) mod compiled;
mod crash;
pub(crate) mod cvv;
mod driver;
mod driver_threads;
mod driver_profile;
pub(crate) mod created;
pub mod desc;
pub(crate) mod dlss;
pub(crate) mod neural;
mod neural_direct;
mod dlssg;
pub(crate) mod streamline;
mod nvidia_files;
mod device;
pub mod formats;
pub mod joined;
pub mod pack;
pub mod pipelines;
pub mod plan;
pub(crate) mod pool;
pub(crate) mod pt;
pub mod rootsig;
pub(crate) mod rr;
pub mod values;
pub(crate) mod decode;
mod ends;
pub(crate) mod engine;
mod fast;
mod field;
pub(crate) mod figures;
mod finished;
pub mod generate;
mod given;
mod given_back;
pub(crate) mod files;
mod files_card;
mod files_tiles;
pub mod frames;
pub(crate) mod fsr;
pub(crate) mod handles;
pub(crate) mod hdr;
mod hooks;
mod lead;
mod lend;
pub(crate) mod kept;
mod journal;
pub(crate) mod labels;
pub(crate) mod laid;
pub(crate) mod light;
mod layouts;
pub(crate) mod libraries;
pub(crate) mod limit;
pub(crate) mod mapper;
mod meshtrim;
mod met;
mod numbers;
mod objects;
mod on256;
pub(crate) mod idle;
mod pace;
mod passes;
pub mod pictures;
mod present;
mod listing;
mod tryout;
mod looks;
mod screen;
pub(crate) mod sharpen;
mod sheet;
pub(crate) mod places;
mod prepare;
pub(crate) mod promise;
pub(crate) mod refresh;
pub(crate) mod programs;
pub(crate) mod rays;
mod raw;
pub(crate) mod read_back;
pub(crate) mod recorder;
mod rectangles;
pub(crate) mod reflex;
pub(crate) mod records;
pub(crate) mod resources;
mod sampler_places;
pub(crate) mod samplers;
mod sizes;
pub(crate) mod slow;
pub(crate) mod space;
mod start;
mod stock;
pub(crate) mod submit;
pub(crate) mod switched;
pub(crate) mod targets;
pub(crate) mod targets_ahead;
pub(crate) mod textures;
mod unchanged;
pub mod upscaler;
mod tokens;
mod trial;
mod turns;
pub(crate) mod views;
pub(crate) mod warp;
mod work;
#[cfg(test)]
pub(crate) mod testgpu;
#[cfg(test)]
mod barriers_cost;
#[cfg(test)]
mod borders_cost;
#[cfg(test)]
mod indirect_cost;
#[cfg(test)]
mod launch_cost;
#[cfg(test)]
mod beside_cost;
#[cfg(test)]
mod draw_cost;
#[cfg(test)]
mod raw_cost;
#[cfg(test)]
mod rr_cost;
#[cfg(test)]
mod memory_cost;
#[cfg(test)]
mod rays_cost;
#[cfg(test)]
mod targets_cost;

pub(crate) use files::Landing;
pub use prepare::{compile_everything, only_compiles};
pub use start::{Places, install};

/// Makes the device this renderer draws with. An error says what the PC's cards lack. Call once, before anything else asks for a device.
pub fn card() -> Result<(), String> {
    card::make().map_err(|e| format!("PC renderer: {e}"))
}

/// The player's card: so many-th of [`cards`], from 1 (none: Windows' choice). Before [`card`].
pub(crate) fn choose_card(which: Option<usize>) {
    card::choose(which);
}

pub(crate) use canvas::meant_for;
pub(crate) use prepare::{ANEW, begins_again, set_threads as set_compile_threads};

/// How far the engine's bars above and below its scenes are in is known from here on.
///
/// # Safety
/// The program of this build is mapped at `base`, for good.
pub unsafe fn watch_scene_bars(base: usize) {
    // SAFETY: the caller's.
    unsafe { canvas::install(base) }
}

/// The names of the PC's graphics cards, in the order the setting `adapter` counts them: `#1` is the first.
pub fn cards() -> Vec<String> {
    card::names()
}

/// Wants pictures of everything this renderer draws into, at the end of the next frame: files whose names begin with `path`.
pub fn contact_sheet(path: &std::path::Path) {
    sheet::ask(path);
}

/// How many of the engine's pipelines are asked for and not made yet.
pub fn pipelines_waiting() -> u64 {
    hooks::pipelines_waiting()
}

/// Whether pipelines nobody wants any more stay ([`pipelines::all_stay`]).
pub(crate) fn pipelines_stay(on: bool) {
    pipelines::all_stay(on);
}

/// Whether pipelines are being made, or the driver's own threads work on some.
pub(crate) fn compiles() -> bool {
    /// Milliseconds in a second that are nothing (`driver::quiet` has the same measure).
    const NOTHING: f64 = 20.0;
    pipelines_waiting() > 0 || driver::lately() > NOTHING
}

/// How many bytes of the card's memory are in pictures that the engine gave up and that are not gone yet.
pub(crate) fn pictures_given_up() -> u64 {
    hooks::pictures_given_up()
}

/// How many bytes of memory the card has (0: there is no card yet).
pub(crate) fn card_memory() -> u64 {
    card::get().map_or(0, |card| card.memory)
}

/// The graphics cards of this PC by name, the fastest first.
pub(crate) fn card_names() -> Vec<String> {
    card::names()
}

/// What the game has of the card's memory, and what it may have.
pub(crate) fn card_memory_used() -> Option<[u64; 2]> {
    card::memory_used()
}

/// How the picture is made, for the speed panel: the size the engine draws in for a picture of `size` and who makes it that large, whether Ray
/// Reconstruction makes the pictures, what DLSS 5 and frame generation say of themselves, and Reflex's mode (0 off, 1 on, 2 with boost).
pub(crate) struct Made {
    pub(crate) upscaler: Option<(&'static str, [u32; 2])>,
    pub(crate) rays: bool,
    pub(crate) neural: String,
    pub(crate) generated: String,
    pub(crate) reflex: u8,
    pub(crate) warp: String,
}

pub(crate) fn made(size: [u32; 2]) -> Made {
    Made { upscaler: upscaler::draws_for(size), rays: rr::on(), neural: neural::status(), generated: generate::status(), reflex: reflex::now(), warp: warp::status() }
}

/// The card's memory: what the game has and may have, whether it is short, all the card has, and the PC's memory that the card shares (used, may).
pub(crate) fn card_memory_all() -> (Option<[u64; 2]>, bool, u64, Option<[u64; 2]>) {
    (card::memory_used(), card::short(), card::memory_in_all(), card::memory_shared())
}

/// The card's name.
pub(crate) fn card_name() -> Option<String> {
    figures::card_name()
}

/// NVIDIA's driver keeps so many MiB for this program's programs, from the next start on.
pub(crate) fn keep_room(mib: u32) -> Result<(), String> {
    driver_profile::keep_room(mib)
}

/// How busy the card is, in percent, by its driver's word and by the time of our own lists ([`work`]).
pub(crate) fn card_busy() -> Option<f32> {
    work::busier(driver_profile::busy(), work::share())
}

/// Where so many bytes of the game's files go that somebody wants at this address.
pub(crate) fn landing(at: usize, bytes: usize) -> Landing {
    handles::files().map_or(Landing::There, |files| files.landing(at, bytes))
}

/// They are there, or (`ok`) will not come.
pub(crate) fn landed(landing: Landing, bytes: usize, ok: bool) {
    if let (Landing::Texture(buffer, from), Some(files)) = (landing, handles::files()) {
        files.bytes_landed(&buffer, from, bytes, ok);
    }
}

/// Streamed memory goes back to its pool, and others get it: nothing of it may be seen any more.
pub(crate) fn memory_goes(address: usize, bytes: usize) {
    hooks::streamed_out(address, bytes);
}
