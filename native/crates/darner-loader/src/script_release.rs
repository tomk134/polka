//! A script that gives back a handle of data it does not have goes on.
//!
//! A clean-up of the script 0x6c653e50 does, for each of two handles, `d = this.data; if (!Equals(d.handle, 0)) { d.handle = 0; release(ref
//! d.handle) }`. When it runs without its data, `d` is nothing, and the interpreter's load at `+0x3de5030` ends the title: `0xc0000005, read
//! 0x2c`. [`crate::null_field`] does not see that one, since the load takes a whole address off the script's stack and not an object and an
//! offset. Here the script goes on where its own "the handle is 0" goes. Why its data is missing is not known, and what it needs later may be
//! missing too.
//!
//! The fault is compared with the title's code, with what its instructions leave in the registers, with the script's number and with the 50
//! bytes of the script around it; anything else goes to the crash report. `POLKA_SCRIPT_RELEASE=0` turns it off. From VODKA's `script_guard.rs`
//! (the interpreter's frame from clancy-larp by ka1qux), GPL-3.0-or-later.

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering::Relaxed};

use windows_sys::Win32::Foundation::EXCEPTION_ACCESS_VIOLATION;
use windows_sys::Win32::System::Diagnostics::Debug::{CONTEXT, EXCEPTION_RECORD, WriteProcessMemory};
use windows_sys::Win32::System::Threading::GetCurrentProcess;

use crate::crash::diagnostic_bytes as read;

const TITLE_HASH: &str = "b99f876b74d4a77f03af5f878223b27bd647b5c35a79d5decd9f716504239e93";
/// The interpreter's load of 32 bits: `mov rcx, [r13]`, `mov rdx, [rcx-8]`, `mov edx, [rdx]` (the fault), `jmp`.
const LOAD_RVA: usize = 0x3de5030;
const LOAD_START: usize = LOAD_RVA - 8;
const LOAD: [u8; 15] = [0x49, 0x8b, 0x4d, 0x00, 0x48, 0x8b, 0x51, 0xf8, 0x8b, 0x12, 0xe9, 0xab, 0x2d, 0x00, 0x00];
/// Its branch: goes on with the step at `rsi + rcx`.
const BRANCH_RVA: usize = 0x3de7e32;
const BRANCH: [u8; 22] = [
    0x4c, 0x8d, 0x7c, 0x0e, 0x02, 0x48, 0x8d, 0x04, 0x0e, 0xc4, 0xc1, 0x7b, 0x10, 0x07, 0x48, 0x89, 0xc6, 0xe9, 0x03, 0xa8, 0xff, 0xff,
];
/// The table of its steps, in `r12`.
const TABLE_RVA: usize = 0x6553900;

const PROGRAM: u32 = 0x6c65_3e50;
/// The script's steps that give a handle back, once per handle. They differ in the local that holds `d` and in the handle's field.
const BLOCKS: [[u8; 50]; 2] = [block(0x7b, 0xb1), block(0xe6, 0x4d)];
/// What the load reads in each: the handle's place in nothing.
const HANDLE_AT: [usize; 2] = [0x2c, 0x30];
/// Where `rsi` is in the steps at the load.
const LOAD_AT: usize = 11;

const fn block(local: u8, field: u8) -> [u8; 50] {
    [
        0x03, 0x8b, 0xd5, 0xa0, 0x87, local, 0x7d, 0x93, field, 0x6d, 0x7d, 0x81, 0xf7, 0xd2, 0xdd, 0x0b, 0x81, 0xf7, 0xd2, 0xe2, 0x48, 0x7c, 0x94, 0xd7,
        0x32, 0x58, 0xdc, 0x32, local, 0x7d, 0x93, field, 0xdd, 0x0b, 0x9e, 0x12, 0xdc, 0x32, local, 0x7d, 0x93, field, 0x1f, 0xcd, 0xa5, 0xd9, 0x5b, 0x22,
        0xa4, 0xd0,
    ]
}

static TITLE_BASE: AtomicUsize = AtomicUsize::new(0);
static SEEN: AtomicU32 = AtomicU32::new(0);

/// Turns this on for a mapped image of the build it knows; whether it is. Call before the title runs.
pub fn release_missing_handles(hash: &str, base: usize) -> bool {
    let on = hash == TITLE_HASH && base != 0 && matches_image(base);
    TITLE_BASE.store(if on { base } else { 0 }, Relaxed);
    on
}

fn matches_image(base: usize) -> bool {
    base.checked_add(LOAD_START).and_then(read) == Some(LOAD) && base.checked_add(BRANCH_RVA).and_then(read) == Some(BRANCH)
}

fn word(address: usize) -> Option<usize> {
    read(address).map(usize::from_le_bytes)
}

/// For the exception handler: whether `ctx` now goes on past the fault.
pub(crate) fn recover(fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT) -> bool {
    let base = TITLE_BASE.load(Relaxed);
    let Some(handle) = (base != 0).then(|| recover_for(base, fault, ctx, crate::repeats::gets_on)).flatten() else { return false };
    let n = SEEN.fetch_add(1, Relaxed).saturating_add(1);
    if n <= 8 || n.is_power_of_two() {
        tracing::warn!("script {PROGRAM:#010x} gave back handle {handle} of data it does not have: skipped as if it were 0 (POLKA_SCRIPT_RELEASE), {n} so far");
    }
    true
}

/// Which handle the script skips now; none: `ctx` and the script are as they were.
fn recover_for(base: usize, fault: &EXCEPTION_RECORD, ctx: &mut CONTEXT, gets_on: impl FnOnce(usize) -> bool) -> Option<usize> {
    if fault.ExceptionCode != EXCEPTION_ACCESS_VIOLATION
        || fault.ExceptionFlags != 0
        || fault.NumberParameters != 2
        || fault.ExceptionInformation[0] != 0
        || fault.ExceptionAddress as usize != ctx.Rip as usize
        || ctx.Rip as usize != base + LOAD_RVA
    {
        return None;
    }
    let (handle, top) = missing(base, fault.ExceptionInformation[1], ctx)?;
    // (The one change to the title's memory: a word, so all of it or nothing.)
    if !gets_on(ctx.Rsi as usize) || !write(ctx.R13 as usize, top) {
        return None;
    }
    ctx.Rcx = (BLOCKS[handle].len() - LOAD_AT) as u64;
    ctx.Rip = (base + BRANCH_RVA) as u64;
    Some(handle)
}

/// Which handle the script was about to give back, and the top of its stack without the load's address, the one value these steps have there.
fn missing(base: usize, address: usize, ctx: &CONTEXT) -> Option<(usize, usize)> {
    let handle = HANDLE_AT.iter().position(|&at| at == address)?;
    let frame = ctx.Rsp as usize;
    let thread = word(frame.checked_add(0x58)?)?;
    let stack = thread.checked_add(0x90)?;
    let top = word(stack)?;
    let slot = top.checked_sub(8)?;
    let steps = (ctx.Rsi as usize).checked_sub(LOAD_AT)?;
    let next = steps.checked_add(BLOCKS[handle].len())?;
    let program = word(frame.checked_add(0x50)?)?;
    let sound = matches_image(base)
        // The script's thread, running, as the interpreter's frame and registers have it.
        && word(frame.checked_add(0x70)?)? == stack
        && ctx.R13 as usize == stack
        && ctx.Rbp as usize == thread
        && ctx.R12 as usize == base + TABLE_RVA
        && read::<1>(thread.checked_add(0x10)?)? == [1]
        // What the load's two instructions before the fault left.
        && ctx.Rcx as usize == top
        && ctx.Rdx as usize == address
        && word(slot)? == address
        && stack.is_multiple_of(8)
        && top.is_multiple_of(8)
        // The script, its steps, and the one it goes on with, operands and all.
        && u32::from_le_bytes(read(program.checked_add(0x10)?)?) == PROGRAM
        && read(steps)? == BLOCKS[handle]
        && read::<10>(next).is_some();
    sound.then_some((handle, slot))
}

fn write(address: usize, value: usize) -> bool {
    let mut wrote = 0;
    // SAFETY: the kernel checks the place, which was read above as the top of the script's stack; the source is a live word.
    let ok = unsafe { WriteProcessMemory(GetCurrentProcess(), address as *const _, (&raw const value).cast(), size_of::<usize>(), &mut wrote) };
    ok != 0 && wrote == size_of::<usize>()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn image() -> Vec<u8> {
        let mut image = vec![0u8; BRANCH_RVA + 64];
        image[LOAD_START..][..LOAD.len()].copy_from_slice(&LOAD);
        image[BRANCH_RVA..][..BRANCH.len()].copy_from_slice(&BRANCH);
        image
    }

    /// A script's thread at the load, with the registers and places of a player's dump.
    struct Script {
        base: usize,
        code: Vec<u8>,
        program: Vec<usize>,
        frame: Vec<usize>,
        values: Vec<usize>,
        thread: Vec<usize>,
    }

    impl Script {
        fn new(base: usize) -> Self {
            let mut it = Self {
                base,
                code: [&BLOCKS.concat()[..], &[0x03, 0x8b, 0, 0, 0, 0, 0, 0, 0, 0]].concat(),
                program: vec![0; 30],
                frame: vec![0; 16],
                values: vec![7; 4],
                thread: vec![0; 0x98 / 8],
            };
            it.program[0x10 / 8] = PROGRAM as usize;
            it.frame[0x50 / 8] = it.program.as_ptr() as usize;
            it.frame[0x58 / 8] = it.thread.as_ptr() as usize;
            it.frame[0x70 / 8] = it.thread.as_ptr() as usize + 0x90;
            it.thread[0x10 / 8] = 1;
            it.thread[0x90 / 8] = it.values.as_ptr() as usize + 3 * 8;
            it
        }

        /// The top of its stack, as the kernel wrote it.
        fn top(&self) -> usize {
            // SAFETY: a word of the vector above.
            unsafe { self.thread.as_ptr().add(0x90 / 8).read_volatile() }
        }

        /// The fault at the load for `handle`.
        fn at(&mut self, handle: usize) -> (EXCEPTION_RECORD, CONTEXT) {
            let address = HANDLE_AT[handle];
            self.values[2] = address;
            // SAFETY: plain numbers, pointers and byte arrays.
            let (mut fault, mut ctx): (EXCEPTION_RECORD, CONTEXT) = unsafe { std::mem::zeroed() };
            fault.ExceptionCode = EXCEPTION_ACCESS_VIOLATION;
            fault.ExceptionAddress = (self.base + LOAD_RVA) as *mut _;
            fault.NumberParameters = 2;
            fault.ExceptionInformation[1] = address;
            ctx.Rip = (self.base + LOAD_RVA) as u64;
            ctx.Rsp = self.frame.as_ptr() as u64;
            ctx.Rbp = self.thread.as_ptr() as u64;
            ctx.R13 = self.thread.as_ptr() as u64 + 0x90;
            ctx.R12 = (self.base + TABLE_RVA) as u64;
            ctx.Rcx = self.values.as_ptr() as u64 + 3 * 8;
            ctx.Rdx = address as u64;
            ctx.Rsi = (self.code.as_ptr() as usize + handle * 50 + LOAD_AT) as u64;
            (fault, ctx)
        }

        fn refuses(&self, fault: &EXCEPTION_RECORD, mut ctx: CONTEXT, what: &str) {
            let before = (ctx.Rip, ctx.Rcx, self.top());
            assert_eq!(recover_for(self.base, fault, &mut ctx, |_| true), None, "{what}");
            assert_eq!((ctx.Rip, ctx.Rcx, self.top()), before, "{what}");
        }
    }

    #[test]
    fn both_handles_take_the_scripts_own_branch() {
        let image = image();
        let base = image.as_ptr() as usize;
        for handle in 0..2 {
            let mut script = Script::new(base);
            let (fault, mut ctx) = script.at(handle);
            let (rsi, top) = (ctx.Rsi, script.top());
            // One that asks again and again is given up, and nothing has changed.
            assert_eq!(recover_for(base, &fault, &mut ctx, |_| false), None);
            assert_eq!((script.top(), ctx.Rip as usize), (top, base + LOAD_RVA));
            assert_eq!(recover_for(base, &fault, &mut ctx, |at| at == rsi as usize), Some(handle));
            assert_eq!((ctx.Rip as usize, ctx.Rsi, script.top()), (base + BRANCH_RVA, rsi, top - 8));
            // The branch adds the two: the end of these steps.
            assert_eq!((ctx.Rsi + ctx.Rcx) as usize, script.code.as_ptr() as usize + (handle + 1) * 50);
        }
    }

    #[test]
    fn a_load_that_is_not_quite_this_one_is_left() {
        let mut image = image();
        let base = image.as_ptr() as usize;
        let mut script = Script::new(base);
        let spoils: [(&str, fn(&mut CONTEXT)); 9] = [
            ("rcx", |c| c.Rcx += 8),
            ("rdx", |c| c.Rdx = 0),
            ("rbp", |c| c.Rbp += 8),
            ("rsi", |c| c.Rsi += 1),
            ("rsp", |c| c.Rsp += 8),
            ("r12", |c| c.R12 += 8),
            ("r13", |c| c.R13 += 8),
            ("no frame", |c| c.Rsp = 0),
            ("elsewhere", |c| c.Rip += 2),
        ];
        for (what, spoil) in spoils {
            let (fault, mut ctx) = script.at(0);
            spoil(&mut ctx);
            script.refuses(&fault, ctx, what);
        }
        let (mut fault, ctx) = script.at(0);
        fault.ExceptionInformation[1] = 0x30;
        script.refuses(&fault, ctx, "the other handle's field");
        fault.ExceptionInformation = [0; 15];
        fault.ExceptionInformation[..2].copy_from_slice(&[1, 0x2c]);
        script.refuses(&fault, ctx, "a write");
        let (fault, ctx) = script.at(0);
        for at in 0..50 {
            script.code[at] ^= 1;
            script.refuses(&fault, ctx, "other steps");
            script.code[at] ^= 1;
        }
        script.program[0x10 / 8] ^= 1;
        script.refuses(&fault, ctx, "another script");
        script.program[0x10 / 8] ^= 1;
        script.thread[0x10 / 8] = 2;
        script.refuses(&fault, ctx, "a thread that has ended");
        script.thread[0x10 / 8] = 1;
        for at in [LOAD_START, LOAD_RVA, BRANCH_RVA, BRANCH_RVA + BRANCH.len() - 1] {
            image[at] ^= 1;
            script.refuses(&fault, ctx, "other code");
            assert!(!release_missing_handles(TITLE_HASH, base));
            image[at] ^= 1;
        }
        // Nothing of the above stayed.
        assert_eq!(recover_for(base, &fault, &mut { ctx }, |_| true), Some(0));
        assert!(!release_missing_handles("another title", base) && !release_missing_handles(TITLE_HASH, 0));
    }
}
