//! The engine makes its shadow maps smaller by drawing instead of by a compute shader, when asked: `POLKA_SHADOW_RASTER=1`.
//!
//! Every shadow map gets smaller levels for its soft edges and for what is far away. The console's cards let a compute shader write a depth texture; a
//! PC's do not, so each map has another texture beside it that the shader writes, and the parts are copied over and back ([`render::textures`]'s twins).
//! The engine still has the way for cards that cannot: one byte, stored as 1 by the shadows' start, makes it draw the levels, and its maps are then
//! plain depth textures. The view of a map it draws from names the whole texture then, as the compute way's does, which is the second edit.
//!
//! Off by default: it was only ever measured on another card (LARP Even Better's `LARP_X_SHADOW_RASTER`, GPL-3.0-or-later, says about 350 MB less card
//! memory). Its log line at a start says whether the maps still have another beside them.
//!
//! [`render::textures`]: crate::render
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering::*};

struct Edit {
    rva: usize,
    was: &'static [u8],
    new: &'static [u8],
}

const EDITS: [Edit; 2] = [
    // The levels and slices a map's view names: all of them, for every kind of shadow but the fourth.
    //   mov eax, C1h; mov ecx, 21h; cmovne ecx, eax; mov word [r15+12h], 0; mov word [r15+14h], cx; mov word [r15+16h], 1000h
    //   jne other; mov dword [r15+12h], 210000h; mov word [r15+16h], 1000h; jmp on; other: or dword [r15+12h], -1; or word [r15+16h], -1; on:
    Edit {
        rva: 0x106_534F,
        was: &[
            0xB8, 0xC1, 0x00, 0x00, 0x00, 0xB9, 0x21, 0x00, 0x00, 0x00, 0x0F, 0x45, 0xC8, 0x66, 0x41, 0xC7, 0x47, 0x12, 0x00, 0x00, 0x66, 0x41, 0x89, 0x4F, 0x14, 0x66,
            0x41, 0xC7, 0x47, 0x16, 0x00, 0x10,
        ],
        new: &[
            0x75, 0x11, 0x41, 0xC7, 0x47, 0x12, 0x00, 0x00, 0x21, 0x00, 0x66, 0x41, 0xC7, 0x47, 0x16, 0x00, 0x10, 0xEB, 0x0D, 0x41, 0x83, 0x4F, 0x12, 0xFF, 0x66, 0x41,
            0x83, 0x4F, 0x16, 0xFF, 0x66, 0x90,
        ],
    },
    // The one store of the byte: `mov [by compute], bpl` (1) becomes `mov byte [by compute], 0`.
    Edit { rva: 0x0CB_FE81, was: &[0x40, 0x88, 0x2D, 0xF8, 0xFC, 0x7D, 0x07], new: &[0xC6, 0x05, 0xF8, 0xFC, 0x7D, 0x07, 0x00] },
];

static BY_DRAWING: AtomicBool = AtomicBool::new(false);

/// Before the title runs. Both edits or none: with the byte alone the maps' views would name one level of what is drawn.
pub(super) fn install(base: usize) {
    if !std::env::var("POLKA_SHADOW_RASTER").is_ok_and(|v| v.trim() == "1") {
        return;
    }
    for (i, e) in EDITS.iter().enumerate() {
        // SAFETY: the program of this build at `base`; the bytes are compared, the instructions stay whole and nothing jumps between them, and none of it
        // runs yet.
        let Err(why) = (unsafe { darner_loader::patch(base + e.rva, e.was, e.new) }) else { continue };
        tracing::warn!("the engine: its shadow maps stay with their compute shader: {why}");
        for e in &EDITS[..i] {
            // SAFETY: as above: what was just written, back.
            if let Err(why) = unsafe { darner_loader::patch(base + e.rva, e.new, e.was) } {
                tracing::error!("the engine: half of the edit for its shadow maps could not be taken back: {why}");
            }
        }
        return;
    }
    BY_DRAWING.store(true, Relaxed);
    tracing::info!("the engine: makes its shadow maps smaller by drawing (POLKA_SHADOW_RASTER)");
}

/// The sizes of depth texture told of already, and whether they had another beside them.
static TOLD: Mutex<Vec<([u32; 3], bool)>> = Mutex::new(Vec::new());
const MOST_TOLD: usize = 24;

/// For a 16-bit depth texture just made, which is what the shadow maps are: tells once for every size whether shaders still have another to write.
pub(crate) fn map_made(size: [u32; 3], another: bool) {
    if !BY_DRAWING.load(Relaxed) {
        return;
    }
    let mut told = TOLD.lock().unwrap_or_else(|e| e.into_inner());
    if told.len() >= MOST_TOLD || told.contains(&(size, another)) {
        return;
    }
    told.push((size, another));
    let [width, height, slices] = size;
    if another {
        tracing::warn!("the engine: shadow maps of {width}x{height}x{slices} still have another texture for shaders to write (POLKA_SHADOW_RASTER)");
    } else {
        tracing::info!("the engine: shadow maps of {width}x{height}x{slices} have no other texture beside them (POLKA_SHADOW_RASTER)");
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn what_is_written_is_as_long_as_what_was_there_and_stores_to_the_same_byte() {
        for e in &EDITS {
            assert_eq!(e.was.len(), e.new.len());
        }
        let [view, byte] = &EDITS;
        assert_eq!(byte.was[3..7], byte.new[2..6]);
        // (The old store ends with the address; the new one has the value behind it, and both end at the same place.)
        assert_eq!((byte.was.len(), byte.new[6]), (7, 0));
        // The two jumps land on the other kinds' store and behind the edit.
        assert_eq!((view.new[0], 2 + usize::from(view.new[1])), (0x75, 19));
        assert_eq!(view.new[19..21], [0x41, 0x83]);
        assert_eq!((view.new[17], 19 + usize::from(view.new[18])), (0xEB, view.new.len()));
    }

    #[test]
    #[ignore = "needs the game's program (HUSTLER_TEST_PROGRAM)"]
    fn the_program_has_the_bytes() {
        let file = std::fs::read(std::env::var("HUSTLER_TEST_PROGRAM").unwrap()).unwrap();
        let info = darner_pe::ImageInfo::parse(&file).unwrap();
        for e in &EDITS {
            let s = info.sections.iter().find(|s| (s.rva as usize..(s.rva + s.file_size) as usize).contains(&e.rva)).unwrap();
            let at = e.rva - s.rva as usize + s.file_offset as usize;
            assert_eq!(&file[at..at + e.was.len()], e.was, "title+{:#x}", e.rva);
        }
    }
}
