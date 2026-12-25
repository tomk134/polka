//! A search among the things in the world that meets one with no model says no to it.
//!
//! Two of the title's filters look a thing's model up by its number and read through the answer without asking whether there is one. A thing on its
//! way out has none, and the read ended the title: in the filter for vehicles as the trainer looked for the nearest one, and in the search over a
//! thing's parts in the title's own play. Each filter has an exit for "not this one" in the same frame, holding nothing, and that is where it goes
//! on.
//!
//! The fault is compared with the title's code and with the registers its instructions leave. `POLKA_MODEL_GUARD=0` turns it off. The places are
//! Darner's (its trainer had this for its own calls) and VODKA's (`script_guard.rs`, there from the LinkoArts fork of larp), GPL-3.0-or-later.

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering::Relaxed};

use windows_sys::Win32::Foundation::EXCEPTION_ACCESS_VIOLATION;
use windows_sys::Win32::System::Diagnostics::Debug::{CONTEXT, EXCEPTION_RECORD};

use crate::crash::diagnostic_read;

const TITLE_HASH: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";

struct Place {
    /// The read that faults, and the code from it on.
    fault: usize,
    code: &'static [u8],
    /// The filter's "no", in the same frame.
    no: usize,
    no_code: &'static [u8],
    /// What it reads of a model that is not there.
    field: usize,
    /// Whether the registers are those of a missing model, and the thing it was asked for.
    missing: fn(&CONTEXT) -> Option<usize>,
}

const PLACES: [Place; 2] = [
    // `mov rax, [rax+0x650]`, `movsxd rcx, [rax+0x10]`; `xor edi, edi`, `mov eax, edi`, `add rsp, 0x28`, the pops. The thing is in rsi.
    Place {
        fault: 0x4be_bb60,
        code: &[0x48, 0x8b, 0x80, 0x50, 0x06, 0x00, 0x00, 0x48, 0x63, 0x48, 0x10],
        no: 0x4be_bbb1,
        no_code: &[0x31, 0xff, 0x89, 0xf8, 0x48, 0x83, 0xc4, 0x28, 0x5b, 0x5d, 0x5f, 0x5e, 0xc3],
        field: 0x650,
        missing: |c| (c.Rax == 0).then_some(c.Rsi as usize),
    },
    // `mov rcx, [r14+8]`, the call of the number of parts, `cmp ebx, eax`; `xor ebp, ebp`, `mov eax, ebp`, `add rsp, 0x78`, the pops. It is the
    // loop's first read, so the registers are as they are set before it; the thing is at rsp+0x60.
    Place {
        fault: 0x4aa_d563,
        code: &[0x49, 0x8b, 0x4e, 0x08, 0xe8, 0x14, 0x8d, 0x30, 0x00, 0x39, 0xc3, 0x0f, 0x83],
        no: 0x4aa_d5e9,
        no_code: &[
            0x31, 0xed, 0x89, 0xe8, 0x48, 0x83, 0xc4, 0x78, 0x5b, 0x5d, 0x5f, 0x5e, 0x41, 0x5c, 0x41, 0x5d, 0x41, 0x5e, 0x41, 0x5f, 0xc3,
        ],
        field: 8,
        missing: |c| ((c.R14, c.R15, c.Rbx, c.Rbp) == (0, 0x40, 0, 0)).then_some(c.Rsp as usize),
    },
];

static TITLE_BASE: AtomicUsize = AtomicUsize::new(0);
static SEEN: [AtomicU32; PLACES.len()] = [const { AtomicU32::new(0) }; PLACES.len()];

/// Turns this on for a mapped image of the build it knows; whether it is. Call before the title runs.
pub fn pass_missing_models(hash: &str, base: usize) -> bool {
    let on = hash == TITLE_HASH && base != 0 && PLACES.iter().all(|p| matches(base, p));
    TITLE_BASE.store(if on { base } else { 0 }, Relaxed);
    on
}

fn matches(base: usize, place: &Place) -> bool {
    let is = |rva: usize, code: &[u8]| {
        let mut there = [0; 32];
        let there = &mut there[..code.len()];
        base.checked_add(rva).is_some_and(|at| diagnostic_read(at, there)) && *there == *code
    };
    is(place.fault, place.code) && is(place.no, place.no_code)
}

/// For the exception handler: whether `ctx` now goes on at a filter's "no".
pub(crate) fn recover(fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT) -> bool {
    let base = TITLE_BASE.load(Relaxed);
    let Some(which) = (base != 0).then(|| recover_for(base, fault, ctx, crate::repeats::gets_on)).flatten() else { return false };
    let n = SEEN[which].fetch_add(1, Relaxed).saturating_add(1);
    if n <= 4 || n.is_power_of_two() {
        tracing::warn!("a search at +{:#x} met a thing with no model: not this one (POLKA_MODEL_GUARD), {n} so far", PLACES[which].fault);
    }
    true
}

fn recover_for(base: usize, fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT, gets_on: impl FnOnce(usize) -> bool) -> Option<usize> {
    if fault.ExceptionCode != EXCEPTION_ACCESS_VIOLATION || fault.NumberParameters < 2 || fault.ExceptionInformation[0] != 0 {
        return None;
    }
    let rva = (ctx.Rip as usize).checked_sub(base)?;
    let which = PLACES.iter().position(|p| p.fault == rva)?;
    let place = &PLACES[which];
    let thing = (place.missing)(ctx)?;
    if fault.ExceptionInformation[1] != place.field || !matches(base, place) || !gets_on(thing) {
        return None;
    }
    ctx.Rip = (base + place.no) as u64;
    Some(which)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_a_missing_model_at_a_known_place_is_passed_by() {
        let mut image = vec![0u8; PLACES[0].no + 64];
        for p in &PLACES {
            image[p.fault..][..p.code.len()].copy_from_slice(p.code);
            image[p.no..][..p.no_code.len()].copy_from_slice(p.no_code);
        }
        let base = image.as_ptr() as usize;
        assert!(pass_missing_models(TITLE_HASH, base));
        assert!(!pass_missing_models("another title", base) && !pass_missing_models(TITLE_HASH, 0));
        let at = |which: usize| {
            // SAFETY: plain numbers, pointers and byte arrays.
            let (mut fault, mut ctx): (EXCEPTION_RECORD, CONTEXT) = unsafe { std::mem::zeroed() };
            fault.ExceptionCode = EXCEPTION_ACCESS_VIOLATION;
            fault.NumberParameters = 2;
            fault.ExceptionInformation[1] = PLACES[which].field;
            ctx.Rip = (base + PLACES[which].fault) as u64;
            (ctx.R15, ctx.Rsi, ctx.Rsp) = (0x40, 0x5000, 0x7000);
            (fault, ctx)
        };
        for (which, thing) in [(0, 0x5000), (1, 0x7000)] {
            let (fault, mut ctx) = at(which);
            assert_eq!(recover_for(base, &fault, &mut ctx, |_| false), None, "given up");
            assert_eq!(recover_for(base, &fault, &mut ctx, |t| t == thing), Some(which));
            assert_eq!(ctx.Rip as usize, base + PLACES[which].no);
        }
        let left = |which: usize, spoil: fn(&mut EXCEPTION_RECORD, &mut CONTEXT)| {
            let (mut fault, mut ctx) = at(which);
            spoil(&mut fault, &mut ctx);
            let rip = ctx.Rip;
            assert_eq!(recover_for(base, &fault, &mut ctx, |_| true), None);
            assert_eq!(ctx.Rip, rip);
        };
        // The look-up gave something, a write, another field, another place, a part behind the first.
        left(0, |_, c| c.Rax = 9);
        left(1, |_, c| c.R14 = 9);
        left(1, |_, c| c.Rbx = 1);
        left(0, |f, _| f.ExceptionInformation[0] = 1);
        left(0, |f, _| f.ExceptionInformation[1] = 8);
        left(1, |_, c| c.Rip += 4);
        // Code that is not this build's, also when it changed later.
        for at in [PLACES[0].fault, PLACES[0].no + 12] {
            image[at] ^= 1;
            left(0, |_, _| ());
            assert!(!pass_missing_models(TITLE_HASH, base));
            image[at] ^= 1;
        }
    }
}
