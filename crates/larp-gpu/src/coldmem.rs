//! Title textures nothing has used for a while go to the PC's memory before
//! the card is full, and come back before a list that names them runs.
//!
//! A title texture's host copy ([`crate::resource::HostTexture`]) lives from
//! its first use until the title releases the texture, used or not: 2.6 to
//! 3.1 GB of the card in a session, the largest pool. Past its budget the
//! system moves memory of its own choice, hot or not, and frames take
//! seconds. This moves the cold first (`ID3D12Device::Evict`: the contents
//! stay, the card's memory does not), a little at a time on a thread of its
//! own, from [`AHEAD`] under the target on (`crate::cardmem`).
//!
//! **What may go**: a committed texture of the title's with no twin, of
//! [`LEAST`] or more ([`Cold::may`]). A piece of a shared heap cannot go
//! alone, and the layer's own textures are not asked for through the title's.
//!
//! **Coming back.** Every way to a host copy notes the use and brings the
//! texture back if it is away ([`touch`]): an ask for it
//! (`crate::resource` `hosted`), the submission of a list that names it
//! (`HostList::named`, which holds every texture a draw, dispatch, copy,
//! clear or barrier of the list uses, from a kept view too), and a list of
//! the layer's own that takes it to a layout (`crate::barriers`
//! `append_bracket`: uploads at events, copies back, presents). It comes back
//! through the paging queue (`crate::residency`): the host queues wait for
//! it before the next list, no thread does.
//!
//! The order that makes it safe: a use stores its moment, then reads the
//! state; the thread stores the state, then reads the moment. One of the
//! two sees the other's.
//!
//! `LARP_COLD_TEXTURES` is the seconds without a use after which a texture
//! may go; unset or 0: none does.

use std::sync::atomic::{AtomicU8, AtomicU32, AtomicU64, Ordering::Relaxed, Ordering::SeqCst};
use std::sync::{Arc, Mutex, OnceLock, Weak};
use std::time::Duration;

use windows::Win32::Graphics::Direct3D12::{ID3D12Pageable, ID3D12Resource};
use windows::core::Interface;

use crate::resource::HostTexture;

/// Smaller textures stay: many moves for little memory.
const LEAST: u64 = 1 << 20;
/// How far under the target the card's use may come before textures go.
const AHEAD: u64 = 1 << 30;
/// The most that goes at one look, and how often the thread looks: at most
/// 256 MB a second.
const A_LOOK: u64 = 64 << 20;
const EVERY: Duration = Duration::from_millis(250);
/// The PC's memory left free: what goes needs room there, and a PC short of
/// memory stalls worse than a full card.
const RAM_FLOOR: u64 = 768 << 20;
/// Frames without a use, besides the seconds: at seconds a frame nothing is
/// cold.
const IDLE_FRAMES: u64 = 300;
/// A texture that came back waits twice as long to go again, up to 2^this.
const MOST_DOUBLINGS: u32 = 5;

const HERE: u8 = 0;
const AWAY: u8 = 1;

/// What a host texture carries for this module.
#[derive(Default)]
pub(crate) struct Cold {
    /// It may go at all; set before anything else sees the texture.
    pub(crate) may: bool,
    state: AtomicU8,
    /// Its last use (`crate::host::moment`).
    used: AtomicU64,
    /// How often it came back.
    returns: AtomicU32,
}

static ALL: Mutex<Vec<Weak<HostTexture>>> = Mutex::new(Vec::new());
/// Held while a texture goes or comes back.
static MOVING: Mutex<()> = Mutex::new(());
/// Textures sent away and their bytes, textures brought back and their
/// bytes, looks that found no room in the PC's memory.
static COUNTS: [AtomicU64; 5] = [const { AtomicU64::new(0) }; 5];
/// The bytes away now.
static GONE: AtomicU64 = AtomicU64::new(0);

/// Milliseconds without a use after which a texture may go; `None`: off.
fn idle_ms() -> Option<u64> {
    static MS: OnceLock<Option<u64>> = OnceLock::new();
    *MS.get_or_init(|| parse(std::env::var("LARP_COLD_TEXTURES").ok().as_deref()))
}

fn parse(raw: Option<&str>) -> Option<u64> {
    raw.and_then(|v| v.trim().parse::<u64>().ok()).filter(|&s| s != 0).map(|s| s.max(5) * 1000)
}

/// Whether a title texture's host copy of `bytes` may go.
pub(crate) fn may(committed: bool, twin: bool, bytes: u64) -> bool {
    idle_ms().is_some() && committed && !twin && bytes >= LEAST
}

/// `texture`, just made, may go when it is cold ([`Cold::may`]).
pub(crate) fn made(texture: &Arc<HostTexture>) {
    texture.cold().used.store(crate::host::moment(), SeqCst);
    ALL.lock().unwrap_or_else(|e| e.into_inner()).push(Arc::downgrade(texture));
    static STARTED: std::sync::Once = std::sync::Once::new();
    STARTED.call_once(|| {
        tracing::info!(idle_ms = idle_ms(), "cold memory: textures not used for that long go to the PC's memory (LARP_COLD_TEXTURES)");
        if let Err(error) = std::thread::Builder::new().name("cold memory".into()).spawn(run) {
            tracing::warn!(%error, "cold memory: its thread did not start, every texture stays on the card");
        }
    });
}

/// `texture` is used at `now` (`crate::host::moment`): back on the card
/// first if it is away.
#[inline]
pub(crate) fn touch(texture: &HostTexture, now: u64) {
    let cold = texture.cold();
    if !cold.may {
        return;
    }
    if cold.used.load(Relaxed) != now {
        cold.used.store(now, SeqCst);
    }
    if cold.state.load(SeqCst) != HERE {
        back(texture);
    }
}

#[cold]
#[inline(never)]
fn back(texture: &HostTexture) {
    let _moving = MOVING.lock().unwrap_or_else(|e| e.into_inner());
    let cold = texture.cold();
    // (The thread had only looked at it, or another use brought it back.)
    if cold.state.load(SeqCst) == HERE {
        return;
    }
    let Some(host) = crate::host::host() else { return };
    if !crate::residency::enqueue(&host.device, &texture.texture) && !resident(host, &texture.texture) {
        // Left away: the next use asks again.
        return;
    }
    cold.state.store(HERE, SeqCst);
    cold.returns.fetch_add(1, Relaxed);
    GONE.fetch_sub(texture.bytes(), Relaxed);
    COUNTS[2].fetch_add(1, Relaxed);
    COUNTS[3].fetch_add(texture.bytes(), Relaxed);
}

/// Back on this thread's time, where the paging queue refused.
fn resident(host: &crate::host::Host, texture: &ID3D12Resource) -> bool {
    let pageable = match texture.cast::<ID3D12Pageable>() {
        Ok(pageable) => pageable,
        Err(error) => {
            tracing::error!(%error, "cold memory: a texture could not be asked back");
            return false;
        }
    };
    const TRIES: u32 = 40;
    for attempt in 1..=TRIES {
        // SAFETY: a live pageable of the device.
        match unsafe { host.device.MakeResident(&[Some(pageable.clone())]) } {
            Ok(()) => return true,
            Err(error) if attempt == TRIES => {
                tracing::error!(%error, "cold memory: a texture could not be brought back to the card");
            }
            Err(_) => std::thread::sleep(Duration::from_millis(5)),
        }
    }
    false
}

/// Sends `texture` away unless it was used meanwhile. `Err`: the host
/// refused.
fn send(host: &crate::host::Host, texture: &HostTexture, idle: u64) -> windows::core::Result<bool> {
    let pageable = texture.texture.cast::<ID3D12Pageable>()?;
    let _moving = MOVING.lock().unwrap_or_else(|e| e.into_inner());
    let cold = texture.cold();
    cold.state.store(AWAY, SeqCst);
    if !crate::host::long_ago(cold.used.load(SeqCst), idle, IDLE_FRAMES) {
        cold.state.store(HERE, SeqCst);
        return Ok(false);
    }
    // SAFETY: a live pageable of the device, resident once (made so, or by
    // `back`), and in no list the card may still run: its last use is
    // `IDLE_FRAMES` frames and seconds ago, and a use from here on waits
    // for `MOVING` and brings it back.
    if let Err(error) = unsafe { host.device.Evict(&[Some(pageable)]) } {
        cold.state.store(HERE, SeqCst);
        return Err(error);
    }
    GONE.fetch_add(texture.bytes(), Relaxed);
    COUNTS[0].fetch_add(1, Relaxed);
    COUNTS[1].fetch_add(texture.bytes(), Relaxed);
    Ok(true)
}

/// How much to send at this look: what the use is over `target` less
/// [`AHEAD`], at most [`A_LOOK`] and what the PC has room for.
fn wanted(used: u64, target: u64, ram: Option<u64>) -> (u64, bool) {
    let over = used.saturating_sub(target.saturating_sub(AHEAD)).min(A_LOOK);
    let room = ram.map_or(0, |free| free.saturating_sub(RAM_FLOOR));
    (over.min(room), over > room)
}

fn run() {
    let Some(idle) = idle_ms() else { return };
    let mut looks = 0u32;
    let mut said = [0u64; 5];
    loop {
        std::thread::sleep(EVERY);
        looks += 1;
        let (Some(host), Some(f)) = (crate::host::host(), crate::cardmem::fresh_figures()) else { continue };
        if f.budget == 0 {
            continue;
        }
        let (wanted, short) = wanted(f.used, f.target(), crate::host::available_physical_ram());
        if short {
            COUNTS[4].fetch_add(1, Relaxed);
        }
        let line = looks.is_multiple_of(80);
        if wanted == 0 && !line {
            continue;
        }
        // Held past the table's lock: the last one gone frees the texture.
        let mut held = Vec::new();
        {
            let mut all = ALL.lock().unwrap_or_else(|e| e.into_inner());
            all.retain(|t| t.upgrade().map(|t| held.push(t)).is_some());
        }
        let wait = |t: &HostTexture| idle << t.cold().returns.load(Relaxed).min(MOST_DOUBLINGS);
        let mut cold: Vec<&Arc<HostTexture>> = held
            .iter()
            .filter(|t| {
                t.cold().state.load(Relaxed) == HERE
                    && crate::host::long_ago(t.cold().used.load(Relaxed), wait(t), IDLE_FRAMES)
            })
            .collect();
        // The longest unused first.
        cold.sort_unstable_by_key(|t| t.cold().used.load(Relaxed) & 0xffff_ffff);
        let mut sent = 0;
        for t in &cold {
            if sent >= wanted {
                break;
            }
            match send(host, t, wait(t)) {
                Ok(true) => sent += t.bytes(),
                Ok(false) => {}
                Err(error) => {
                    tracing::warn!(%error, "cold memory: the host refused to send a texture away, none goes from here on");
                    return;
                }
            }
        }
        if line {
            let now = COUNTS.each_ref().map(|c| c.load(Relaxed));
            let mb = |b: u64| b >> 20;
            tracing::info!(
                away_mb = mb(GONE.load(Relaxed)),
                cold_here = cold.len(),
                cold_here_mb = mb(cold.iter().filter(|t| t.cold().state.load(Relaxed) == HERE).map(|t| t.bytes()).sum()),
                of = held.len(),
                of_mb = mb(held.iter().map(|t| t.bytes()).sum()),
                sent = now[0] - said[0],
                sent_mb = mb(now[1] - said[1]),
                returned = now[2] - said[2],
                returned_mb = mb(now[3] - said[3]),
                looks_short_of_ram = now[4] - said[4],
                used_mb = mb(f.used),
                target_mb = mb(f.target()),
                "cold memory: title textures in the PC's memory, and since the last line"
            );
            said = now;
        }
    }
}

/// Whether any texture may go: a submission then notes what its lists use.
pub(crate) fn on() -> bool {
    idle_ms().is_some()
}

/// `texture` is freed: away or not, it is nowhere now.
pub(crate) fn freed(texture: &HostTexture) {
    if texture.cold().state.load(SeqCst) == AWAY {
        GONE.fetch_sub(texture.bytes(), Relaxed);
    }
}
