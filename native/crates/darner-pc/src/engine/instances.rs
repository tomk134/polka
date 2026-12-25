//! The engine's list of the things that stand in the world never grows over its end.
//!
//! What stands still has a record of 32 bytes in one list for the whole world, with room for 47,500. A record is added by moving the list's end up,
//! with no look at how much room there is, and the pointer to the end lies directly behind the last record: the one record too many overwrites it, and
//! from then on every pass over the list runs through whatever memory that names. Players met it (VODKA #2700, @0-afk620; #3217, @sanleesam) where
//! far more is loaded than on the console.
//!
//! VODKA's guard refuses while there is still room for 256, since it looks before the engine moves the end, and is only on when asked for. Here the
//! move itself looks, in one step with it: only the record that would land on the pointer is refused, so nothing is while the list has room. What is
//! refused is not drawn until the engine adds it again.
//!
//! Only with `POLKA_INSTANCE_GUARD=1`, for it was not played yet.
use std::sync::atomic::{AtomicU64, Ordering::*};

/// `lock xadd [the end], rax` with 32 in rax, behind three pushes (rsi, rdi, rbx). Nothing has been written then; rcx, rdx and xmm0 hold what goes into
/// the record, and r8 to r11 nothing yet.
const MOVE_UP: usize = 0x25E_6326;
const MOVE_UP_WAS: [u8; 9] = [0xF0, 0x48, 0x0F, 0xC1, 0x05, 0x41, 0x8E, 0xF9, 0x06];
/// The pointer to the end, and as an address also the end of the room.
const END: usize = 0x957_F170;
#[cfg(test)]
const FIRST: usize = 0x940_BFF0;

static REFUSED: AtomicU64 = AtomicU64::new(0);

/// In the place of the rest of the engine's function when there is no room: its callers do not look at what it answers.
extern "system" fn full() -> usize {
    let n = REFUSED.fetch_add(1, Relaxed) + 1;
    if n.is_power_of_two() {
        tracing::warn!("the engine: its list of what stands in the world is full: {n} not added (POLKA_INSTANCE_GUARD)");
    }
    0
}

/// Moves the end at `end` up by a record and leaves where it was in rax, as the instruction did, unless there is no room up to `end`: then it leaves the
/// engine's function, by way of `full`.
fn stub(end: usize, full: usize) -> Vec<u8> {
    let mut code = vec![0x49, 0xB8]; // mov r8, end
    code.extend_from_slice(&(end as u64).to_le_bytes());
    code.extend_from_slice(&[0x49, 0x8B, 0x00]); // mov rax, [r8]
    code.extend_from_slice(&[0x4C, 0x39, 0xC0]); // again: cmp rax, r8
    code.extend_from_slice(&[0x73, 0x0C]); // jae no_room
    code.extend_from_slice(&[0x4C, 0x8D, 0x50, 0x20]); // lea r10, [rax + 32]
    code.extend_from_slice(&[0xF0, 0x4D, 0x0F, 0xB1, 0x10]); // lock cmpxchg [r8], r10
    code.extend_from_slice(&[0x75, 0xF0]); // jne again
    code.push(0xC3); // ret
    code.extend_from_slice(&[0x58, 0x5B, 0x5F, 0x5E]); // no_room: pop rax (the way back into the function), rbx, rdi, rsi
    code.extend_from_slice(&[0x48, 0xB8]); // mov rax, full
    code.extend_from_slice(&(full as u64).to_le_bytes());
    code.extend_from_slice(&[0xFF, 0xE0]); // jmp rax
    code
}

/// Before the title runs, if it is asked for.
pub(super) fn install(base: usize) {
    if std::env::var("POLKA_INSTANCE_GUARD").is_ok_and(|v| v.trim() == "1") {
        guard(base);
    }
}

/// If the code is another one, it is left as it is.
pub(super) fn guard(base: usize) {
    let stub = stub(base + END, full as *const () as usize);
    // SAFETY: the program of this build at `base`; the bytes are compared and none of it runs yet; the stub does what the instruction did and changes only
    // registers that are free there, or leaves the function as its own end does.
    if let Err(why) = unsafe { darner_loader::call_stub(base + MOVE_UP, &MOVE_UP_WAS, &stub) } {
        tracing::warn!("the engine: its list of what stands in the world is unguarded: {why}");
        return;
    }
    tracing::info!("the engine: its list of what stands in the world stops at its end (POLKA_INSTANCE_GUARD)");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_instruction_moves_the_end_which_lies_behind_the_last_record() {
        let to = i32::from_le_bytes(MOVE_UP_WAS[5..].try_into().unwrap());
        assert_eq!((MOVE_UP + MOVE_UP_WAS.len()).wrapping_add_signed(to as isize), END);
        assert_eq!(FIRST + 47_500 * 32, END);
    }

    #[test]
    fn every_record_there_is_room_for_is_added_and_none_more() {
        use windows::Win32::System::Memory::{MEM_COMMIT, MEM_RESERVE, PAGE_EXECUTE_READWRITE, VirtualAlloc};
        const ROOM: usize = 1000;
        // The records, and the pointer to their end behind them.
        let mut list = vec![0u64; ROOM * 4 + 1];
        let first = list.as_mut_ptr() as usize;
        let end = first + ROOM * 32;
        // The engine's function as far as it matters: its pushes, the instruction, a write into the record, its pops.
        let before = [0x56, 0x57, 0x53, 0xB8, 0x20, 0, 0, 0];
        let after = [0x48, 0x89, 0x08, 0x5B, 0x5F, 0x5E, 0xC3];
        // SAFETY: a page of this test's, written and then run as the engine's function is.
        let add: extern "system" fn(u64) -> usize = unsafe {
            let page = VirtualAlloc(None, 4096, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE).cast::<u8>();
            assert!(!page.is_null());
            for (i, b) in before.iter().chain(&MOVE_UP_WAS).chain(&after).enumerate() {
                page.add(i).write(*b);
            }
            (end as *mut usize).write(first);
            let stub = stub(end, full as *const () as usize);
            darner_loader::call_stub(page as usize + before.len(), &MOVE_UP_WAS, &stub).unwrap();
            std::mem::transmute(page)
        };
        let refused = REFUSED.load(Relaxed);
        // From several threads at once, more than there is room for.
        let added: Vec<usize> = std::thread::scope(|s| {
            let some: Vec<_> = (0..8u64).map(|t| s.spawn(move || (1..=200).filter_map(|i| Some(add(t * 1000 + i)).filter(|&at| at != 0)).collect::<Vec<_>>())).collect();
            some.into_iter().flat_map(|t| t.join().unwrap()).collect()
        });
        assert_eq!(added.len(), ROOM);
        assert_eq!(added.iter().collect::<std::collections::HashSet<_>>().len(), ROOM);
        assert!(added.iter().all(|at| (first..end).contains(at) && (at - first) % 32 == 0));
        assert_eq!(REFUSED.load(Relaxed) - refused, 8 * 200 - ROOM as u64);
        // SAFETY: the list of above.
        assert_eq!(unsafe { (end as *const usize).read_volatile() }, end, "the pointer to the end is whole");
        // The engine takes some away: there is room again.
        // SAFETY: as above.
        unsafe { (end as *mut usize).write_volatile(end - 64) };
        assert_eq!([add(1), add(2), add(3)], [end - 64, end - 32, 0]);
        drop(list);
    }
}
