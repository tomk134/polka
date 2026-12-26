//! `POLKA_TREE_DETAIL` (game build 1.0.2.1): the trees keep their detailed models farther away, so the change from a coarse tree to a
//! detailed one, leaves and all, happens where it is not seen.
//!
//! A tree's model has up to four levels, each with the distance it ends at, and a flat stand-in behind the last. The title picks the level
//! by distance and fades from one to the next. Here the first level ends the variable's metres farther (20 without it; 0 leaves the trees
//! alone) and the ones behind it in step, but never past where the last one ends: the stand-in starts where the title starts it, and the
//! title's own fades stay. Only models the list in `keys` knows as trees are touched. Every site's bytes are compared first; a build whose
//! bytes differ is left alone.
//!
//! `POLKA_TREE_FADE` (metres, 40 without it, 0 leaves it): that fade is the title's own, over a wider stretch around the middle it had, as
//! PengVIn's `tree_lod/transitions.rs` has it (GPL-3.0-or-later).
//!
//! `POLKA_TREE_TEXTURES` (4 without it, 1 leaves it): a kind of tree's textures are asked for as if the tree stood that many times nearer, so
//! the leaves are sharp before the detailed model is seen. From PengVIn's `tree_lod/textures.rs` (GPL-3.0-or-later).
//!
//! From Coroq's `hooks/tree_detail.rs` (Copyright (C) 2026 the Coroq contributors, GPL-3.0-or-later). Coroq takes a factor of 1.5 or 2 from
//! the title's Tree quality; here it is metres of the variable's, and that setting stays the title's.

mod keys;

use std::sync::atomic::{AtomicU32, AtomicUsize, Ordering};

/// Metres a tree's first level may be asked to end farther, at the most.
const MOST: f32 = 250.0;

const SCALES: usize = 0x620_34B8;
const ONE: usize = 0x5FC_6ED8;

const ARCHETYPE_INDEX: usize = 0x529_0F80;
const ARCHETYPE_COUNT: usize = 0x767_65A4;
const ARCHETYPE_ROWS: usize = 0x767_65A8;
const ARCHETYPE_GROUPS: usize = 0x767_65B0;
const ARCHETYPE_MAP: usize = 0x767_65B8;
const ARCHETYPES_MOST: u32 = 0xFFFF;
const NO_ARCHETYPE: u32 = 0x3F_FFFF;
const ROW_SIZE: usize = 0xE0;
const ROW_HANDLE: usize = 0x00;
const ROW_KEY: usize = 0x10;
const ROW_USED: usize = 0x24;
const ROW_INDEX: usize = 0x2A;

const OBJECT_MESH: usize = 0x08;
const OBJECT_ARCHETYPE: usize = 0x100;
const OBJECT_LAST_LEVEL: usize = 0x127;
const MESH_LEVELS: usize = 0x50;
const MESH_ENDS: usize = 0x70;

const PICK_LEVEL: usize = 0xB_0760;
/// What both calls in `MARK_LEVELS` lead to: the level of a model at a distance.
const LEVEL: usize = 0x35A_4BF0;
/// Distances beyond this are not a tree's.
const FARTHEST: f32 = 540.0;
/// What the call at title+0xC70397 leads to: a kind's textures are asked for, and the vote beside the picture's is cleared for the next time.
const TEXTURES_ASKED: usize = 0x551_3010;
/// In a kind's row: its place among the textures' requests, and among what the picture said of them.
const ROW_REQUEST: usize = 0x8C;
const ROW_FEEDBACK: usize = 0x28;
/// The requests (0x38 bytes each, the level asked for at 0x28) and what the picture said (a flag word and a distance, as a logarithm in 256ths).
const REQUESTS: usize = 0x767_65E8;
const FEEDBACK: usize = 0x767_6598;
const FEEDBACK_BIAS: usize = 0x767_6648;
/// Below which of these the three finer levels are asked for.
const FEEDBACK_LEVELS: usize = 0x68B_D180;
/// Without `POLKA_TREE_TEXTURES`: a tree's textures are asked for as if it stood this many times nearer.
const TEXTURES_USUAL: &str = "4";
const TEXTURES_MOST: f32 = 8.0;
/// Without `POLKA_TREE_FADE`: metres the fade is wide.
const FADE_USUAL: &str = "30";
const FADE_MOST: f32 = 150.0;
const MARK_LEVELS: usize = 0x6_DFE0;
const LEVEL_ENDS: usize = 0x557_9CE0;
const LEVEL_ENDS_OWN_FADES: usize = 0x4ED_F2B0;
const MARKED_LEVELS: u16 = 0x1F;

const PLAIN_SCALE: [u8; 8] = [0xC7, 0x44, 0x24, 0x48, 0x00, 0x00, 0x80, 0x3F];

const READ: [(usize, &[u8]); 13] = [
    (SCALES, &[0, 0, 0x80, 0x3F, 0, 0, 0x80, 0x3F, 0, 0, 0xC0, 0x3F, 0, 0, 0, 0x40]),
    (ONE, &[0, 0, 0x80, 0x3F]),
    (ARCHETYPE_INDEX, &[0x41, 0x56, 0x56, 0x57, 0x55, 0x53, 0x8B, 0x05, 0x24, 0x56, 0x3E, 0x02]),
    (PICK_LEVEL, &[0x41, 0x57, 0x41, 0x56, 0x41, 0x54, 0x56, 0x57, 0x55, 0x53]),
    (MARK_LEVELS, &[0x41, 0x57, 0x41, 0x56, 0x56, 0x57, 0x55, 0x53]),
    (LEVEL_ENDS, &[0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x20, 0xC5]),
    (LEVEL_ENDS_OWN_FADES, &[0x41, 0x56, 0x56, 0x57, 0x53, 0x48, 0x83, 0xEC, 0x28]),
    (0x5_1BE1, &[0x48, 0x89, 0xCB]),
    (0x5_1C76, &PLAIN_SCALE),
    (0x8_FE5E, &[0x48, 0x89, 0xCF]),
    (0x8_FF16, &PLAIN_SCALE),
    (0x509_3273, &[0x49, 0x89, 0xCE]),
    (0x509_3F36, &PLAIN_SCALE),
];

struct Call {
    at: usize,
    old: [u8; 5],
    hook: usize,
}

struct Slot {
    at: usize,
    title: usize,
    hook: usize,
}

fn calls() -> [Call; 8] {
    [
        Call { at: 0xC7_0397, old: [0xE8, 0x74, 0x2C, 0x8A, 0x04], hook: textures_asked as *const () as usize },
        Call { at: 0x6_E11D, old: [0xE8, 0xCE, 0x6A, 0x53, 0x03], hook: near_level as *const () as usize },
        Call { at: 0x6_E14F, old: [0xE8, 0x9C, 0x6A, 0x53, 0x03], hook: far_level as *const () as usize },
        Call { at: 0x5_1C8C, old: [0xE8, 0xCF, 0xEA, 0x05, 0x00], hook: pick_for_rbx as *const () as usize },
        Call { at: 0x8_FF2C, old: [0xE8, 0x2F, 0x08, 0x02, 0x00], hook: pick_for_rdi as *const () as usize },
        Call { at: 0x509_3F4A, old: [0xE8, 0x11, 0xC8, 0x01, 0xFB], hook: pick_for_r14 as *const () as usize },
        Call { at: 0x4EC_70D1, old: [0xE8, 0x0A, 0x6F, 0x1A, 0xFB], hook: mark_levels as *const () as usize },
        Call { at: 0x557_9B17, old: [0xE8, 0xC4, 0x44, 0xAF, 0xFA], hook: mark_levels as *const () as usize },
    ]
}

fn slots() -> [Slot; 3] {
    [
        Slot { at: 0x646_D1E8, title: LEVEL_ENDS, hook: level_ends::<LEVEL_ENDS> as *const () as usize },
        Slot { at: 0x646_D858, title: LEVEL_ENDS, hook: level_ends::<LEVEL_ENDS> as *const () as usize },
        Slot {
            at: 0x646_DEB8,
            title: LEVEL_ENDS_OWN_FADES,
            hook: level_ends::<LEVEL_ENDS_OWN_FADES> as *const () as usize,
        },
    ]
}

type Address = *const u8;
type PickLevel = unsafe extern "system" fn(*mut u32, *mut i32, Address, u32, u32, u32, f32, u32, u8, f32);
type MarkLevels = unsafe extern "system" fn(Address, Address, Address, f32, *mut u16);
type LevelEnds = unsafe extern "system" fn(Address, *mut f32, *mut f32) -> u32;
type Level = unsafe extern "system" fn(Address, f32, Address, u32, u32, f32) -> u32;
type ArchetypeIndex = unsafe extern "system" fn(u32) -> u32;

static BASE: AtomicUsize = AtomicUsize::new(0);
/// The metres asked for, as bits.
static ASKED: AtomicU32 = AtomicU32::new(0);
/// Trees whose ends were asked for, for the log.
static SEEN: std::sync::atomic::AtomicU64 = std::sync::atomic::AtomicU64::new(0);
/// How wide the fade from the first level to the next is asked to be, in metres, as bits.
static FADE: AtomicU32 = AtomicU32::new(0);

/// How many times nearer a tree is taken to stand when its textures are asked for, as bits. Nought: as the title asks.
static TEXTURES: AtomicU32 = AtomicU32::new(0);

thread_local! {
    /// The model of the tree whose levels the title marks on this thread, and how far each way more of them is wanted.
    static FADING: std::cell::Cell<(usize, f32)> = const { std::cell::Cell::new((0, 0.0)) };
}

unsafe fn read<T: Copy>(from: Address, offset: usize) -> T {
    unsafe { from.add(offset).cast::<T>().read_unaligned() }
}

/// The factor that has a tree's first level end `farther` metres farther, and the ones behind it in step; less where the level before the
/// last would otherwise pass the last's end, and one where nothing can be gained.
fn widest(ends: &[f32; 4], last: usize, farther: f32) -> f32 {
    if !(1..=3).contains(&last) || !farther.is_finite() || farther <= 0.0 {
        return 1.0;
    }
    let mut before = 0.0;
    for &end in &ends[..=last] {
        if !end.is_finite() || end <= before {
            return 1.0;
        }
        before = end;
    }
    let scale = (1.0 + farther / ends[0]).min(ends[last] / ends[last - 1] * 0.999);
    if scale.is_finite() && scale > 1.0 { scale } else { 1.0 }
}

unsafe fn is_tree(base: Address, archetype: u32, index: impl FnOnce(u32) -> u32) -> bool {
    if archetype & NO_ARCHETYPE == NO_ARCHETYPE {
        return false;
    }
    unsafe {
        let count = base.add(ARCHETYPE_COUNT).cast::<u32>().read_volatile();
        let rows = base.add(ARCHETYPE_ROWS).cast::<Address>().read_volatile();
        let groups = base.add(ARCHETYPE_GROUPS).cast::<u32>().read_volatile();
        let map = base.add(ARCHETYPE_MAP).cast::<Address>().read_volatile();
        if rows.is_null() || map.is_null() || count == 0 || count > ARCHETYPES_MOST || !groups.is_power_of_two() {
            return false;
        }
        let index = index(archetype);
        if index >= count {
            return false;
        }
        let row = rows.add(index as usize * ROW_SIZE);
        read::<u32>(row, ROW_HANDLE) == archetype
            && read::<u8>(row, ROW_USED) != 0
            && u32::from(read::<u16>(row, ROW_INDEX)) == index
            && keys::TREES.binary_search(&read(row, ROW_KEY)).is_ok()
    }
}

unsafe fn scale_of(base: Address, object: Address, mesh: Address, last: u32, index: impl FnOnce(u32) -> u32) -> f32 {
    if !(1..=3).contains(&last) || object.is_null() || mesh.is_null() {
        return 1.0;
    }
    unsafe {
        let asked = f32::from_bits(ASKED.load(Ordering::Relaxed));
        if asked <= 0.0
            || read::<Address>(object, OBJECT_MESH) != mesh
            || u32::from(read::<u8>(object, OBJECT_LAST_LEVEL) & 3) != last
            || !is_tree(base, read(object, OBJECT_ARCHETYPE), index)
        {
            return 1.0;
        }
        let levels = read::<[usize; 4]>(mesh, MESH_LEVELS);
        if levels.iter().enumerate().any(|(i, &level)| (level != 0) != (i <= last as usize)) {
            return 1.0;
        }
        widest(&read(mesh, MESH_ENDS), last as usize, asked)
    }
}

unsafe fn title_scale_of(object: Address, mesh: Address, last: u32) -> f32 {
    let base = BASE.load(Ordering::Acquire);
    unsafe {
        scale_of(base as Address, object, mesh, last, |archetype| {
            std::mem::transmute::<usize, ArchetypeIndex>(base + ARCHETYPE_INDEX)(archetype)
        })
    }
}

#[unsafe(naked)]
unsafe extern "system" fn pick_for_rbx() {
    core::arch::naked_asm!("mov [rsp + 0x50], rbx", "jmp {pick}", pick = sym pick_level)
}

#[unsafe(naked)]
unsafe extern "system" fn pick_for_rdi() {
    core::arch::naked_asm!("mov [rsp + 0x50], rdi", "jmp {pick}", pick = sym pick_level)
}

#[unsafe(naked)]
unsafe extern "system" fn pick_for_r14() {
    core::arch::naked_asm!("mov [rsp + 0x50], r14", "jmp {pick}", pick = sym pick_level)
}

#[allow(clippy::too_many_arguments)]
unsafe extern "system" fn pick_level(
    level: *mut u32,
    fade: *mut i32,
    mesh: Address,
    flags: u32,
    shift: u32,
    last: u32,
    distance: f32,
    forced: u32,
    hold: u8,
    object: Address,
) {
    unsafe {
        let title: PickLevel = std::mem::transmute(BASE.load(Ordering::Acquire) + PICK_LEVEL);
        let scale = title_scale_of(object, mesh, last);
        title(level, fade, mesh, flags, shift, last, distance, forced, hold, scale);
    }
}

unsafe extern "system" fn mark_levels(object: Address, entity: Address, pass: Address, scale: f32, marks: *mut u16) {
    unsafe {
        let title: MarkLevels = std::mem::transmute(BASE.load(Ordering::Acquire) + MARK_LEVELS);
        let last = u32::from(read::<u8>(object, OBJECT_LAST_LEVEL) & 3);
        if last != 0 && scale.is_finite() && scale > 0.0 {
            let most = title_scale_of(object, read(object, OBJECT_MESH), last);
            if most > 1.0 && (scale * most).is_finite() {
                // Both levels are wanted over the whole of the wider fade.
                let before = FADING.replace((read::<Address>(object, OBJECT_MESH) as usize, fade_asked()));
                title(object, entity, pass, scale * most, marks);
                let marked = marks.read_unaligned() & MARKED_LEVELS != 0;
                if !marked {
                    title(object, entity, pass, scale, marks);
                }
                FADING.set(before);
                return;
            }
        }
        title(object, entity, pass, scale, marks);
    }
}

/// The first level's end and the width of its fade (the title fades over the `width` metres before `end`), made `asked` metres wide around
/// the middle it had: no nearer than the camera and no farther than halfway to where the next level ends. None: it stays as it is.
/// (PengVIn's `tree_lod/transitions.rs`, GPL-3.0-or-later.)
fn wider(end: f32, width: f32, behind: f32, asked: f32) -> Option<(f32, f32)> {
    if !(width > 0.0 && width < asked && width <= end && behind.is_finite() && behind > end) {
        return None;
    }
    let extra = (asked - width) * 0.5;
    let (before, after) = (extra.min(end - width), extra.min((behind - end) * 0.5));
    Some((end + after, width + before + after))
}

/// The level of its textures a kind of tree gets (0 to 3, the finest), where the title asked for `stock`: the one its distance would give it
/// `nearer` times nearer. Never a coarser one. (PengVIn's `tree_lod/textures.rs`, GPL-3.0-or-later.)
fn finer(stock: u8, nearer: f32, distance: f32, bias: f32, levels: [f32; 3]) -> u8 {
    if stock >= 3 || !(nearer > 1.0) || !distance.is_finite() || !bias.is_finite() || !levels.iter().all(|l| l.is_finite()) || levels[0] > levels[1] || levels[1] > levels[2]
    {
        return stock;
    }
    let taken = (distance - nearer.log2()).max(0.0) + bias;
    levels.iter().position(|&level| taken < level).map_or(stock, |i| stock.max(3 - i as u8))
}

/// In the place of the call at title+0xC70397, right behind where the title wrote the level a kind's textures are asked for at.
unsafe extern "system" fn textures_asked(row: Address) {
    unsafe {
        let base = BASE.load(Ordering::Acquire);
        let nearer = f32::from_bits(TEXTURES.load(Ordering::Relaxed));
        if nearer > 1.0 && !row.is_null() && read::<u8>(row, ROW_USED) != 0 && keys::TREES.binary_search(&read(row, ROW_KEY)).is_ok() {
            let (request, requests, said) =
                (read::<u32>(row, ROW_REQUEST), read::<Address>(base as Address, REQUESTS), read::<Address>(base as Address, FEEDBACK));
            if request != u32::MAX && !requests.is_null() && !said.is_null() {
                let [flags, distance] = read::<[u32; 2]>(said, 8 * usize::from(read::<u16>(row, ROW_FEEDBACK)));
                if flags & 0x10 != 0 {
                    let level = requests.add(0x38 * request as usize + 0x28).cast_mut();
                    let stock = level.read();
                    let now = finer(stock, nearer, distance as f32 / 256.0, read(base as Address, FEEDBACK_BIAS), read(base as Address, FEEDBACK_LEVELS));
                    if now > stock {
                        level.write(now);
                    }
                }
            }
        }
        std::mem::transmute::<usize, unsafe extern "system" fn(Address)>(base + TEXTURES_ASKED)(row);
    }
}

fn fade_asked() -> f32 {
    f32::from_bits(FADE.load(Ordering::Relaxed))
}

/// The distance a level is asked for, for the tree whose levels are being marked: `pad` metres nearer for the first that may be drawn and
/// as much farther for the last, so that both sides of the wider fade are there to be drawn.
fn padded(model: Address, distance: f32, by: f32) -> f32 {
    let (mesh, pad) = FADING.get();
    if pad > 0.0 && mesh != 0 && mesh == model as usize && (0.0..=FARTHEST).contains(&distance) { (distance + by * pad).max(0.0) } else { distance }
}

unsafe extern "system" fn near_level(view: Address, distance: f32, model: Address, index: u32, flags: u32, scale: f32) -> u32 {
    unsafe {
        let title: Level = std::mem::transmute(BASE.load(Ordering::Acquire) + LEVEL);
        title(view, padded(model, distance, -1.0), model, index, flags, scale)
    }
}

unsafe extern "system" fn far_level(view: Address, distance: f32, model: Address, index: u32, flags: u32, scale: f32) -> u32 {
    unsafe {
        let title: Level = std::mem::transmute(BASE.load(Ordering::Acquire) + LEVEL);
        title(view, padded(model, distance, 1.0), model, index, flags, scale)
    }
}

unsafe extern "system" fn level_ends<const TITLE: usize>(object: Address, ends: *mut f32, fades: *mut f32) -> u32 {
    unsafe {
        let title: LevelEnds = std::mem::transmute(BASE.load(Ordering::Acquire) + TITLE);
        let last = title(object, ends, fades);
        if (1..=3).contains(&last) {
            let most = title_scale_of(object, read(object, OBJECT_MESH), last);
            if most > 1.0 {
                let given = ends.cast::<[f32; 4]>().read_unaligned();
                let scale = if given[last as usize - 1] * most < given[last as usize] { most } else { 1.0 };
                for (i, end) in given[..last as usize].iter().enumerate() {
                    ends.add(i).write_unaligned(end * scale);
                }
                // Three levels before the last: the middle one ends halfway between its neighbours at the least, so that its fade has room too.
                if last == 3 && scale > 1.0 {
                    let (first, third) = (given[0] * scale, given[2] * scale);
                    let middle = (given[1] * scale).max((first + third) * 0.5);
                    if middle < third {
                        ends.add(1).write_unaligned(middle);
                    }
                }
                let (end, width, behind) = (given[0] * scale, fades.read_unaligned(), if last == 1 { given[1] } else { given[1] * scale });
                let made = wider(end, width, behind, fade_asked());
                if let Some((end, width)) = made {
                    ends.write_unaligned(end);
                    fades.write_unaligned(width);
                }
                // The fades behind the first: each as wide as asked for, or as the stretch its level has between the ends before and behind it.
                let mut before = made.map_or(end, |m| m.0);
                for i in 1..last as usize {
                    let (end, width) = (ends.add(i).read_unaligned(), fades.add(i).read_unaligned());
                    let most = fade_asked().min(end - before);
                    if width > 0.0 && most > width {
                        fades.add(i).write_unaligned(most);
                    }
                    before = end;
                }
                let n = SEEN.fetch_add(1, Ordering::Relaxed);
                if n < 24 || n.is_power_of_two() {
                    tracing::info!(
                        "trees: tree {n}: last level {last}, ends {given:?} m with fades {:?} m, x{scale}; its first now ends at {:?} over {:?} m",
                        fades.cast::<[f32; 4]>().read_unaligned(),
                        made.map_or(end, |m| m.0),
                        made.map_or(width, |m| m.1)
                    );
                }
            }
        }
        last
    }
}

unsafe fn same(at: usize, bytes: &[u8]) -> bool {
    unsafe { std::slice::from_raw_parts(at as Address, bytes.len()) == bytes }
}

unsafe fn put_back(at: usize, old: &[u8]) {
    let now = unsafe { std::slice::from_raw_parts(at as Address, old.len()) }.to_vec();
    if now != old
        && let Err(e) = unsafe { darner_loader::patch(at, &now, old) }
    {
        tracing::error!("trees: tree detail: title+{:#x} not put back: {e}", at - BASE.load(Ordering::Acquire));
    }
}

unsafe fn place(base: usize) -> Result<(), String> {
    let (calls, slots) = (calls(), slots());
    let mut expected: Vec<(usize, Vec<u8>)> = calls.iter().map(|c| (c.at, c.old.to_vec())).collect();
    expected.extend(slots.iter().map(|s| (s.at, (base + s.title).to_le_bytes().to_vec())));
    let mut relied_on = READ.iter().copied().chain(expected.iter().map(|(at, old)| (*at, &old[..])));
    if let Some((at, _)) = relied_on.find(|&(at, bytes)| unsafe { !same(base + at, bytes) }) {
        return Err(format!("title+{at:#x} is not what this option was read from"));
    }
    BASE.store(base, Ordering::Release);
    let placed = unsafe {
        calls.iter().try_for_each(|c| darner_loader::call_site(base + c.at, &c.old, c.hook)).and_then(|()| {
            slots.iter().try_for_each(|s| darner_loader::patch(base + s.at, &(base + s.title).to_le_bytes(), &s.hook.to_le_bytes()))
        })
    };
    placed.map_err(|e| {
        for (at, old) in expected.iter().rev() {
            unsafe { put_back(base + at, old) };
        }
        e.to_string()
    })
}

/// Without the variable: metres.
// (10: measured at one place of the city at 2560x1440, the two passes that draw the world's surfaces took 9.2 ms of the card with 200, 8.8 with 100,
// 6.5 with 40, 5.8 with 20 and 3.9 with the title's own ends; the frames a second went 29.7, 30.7, 32.7, 33.8, 35.1. What the eye minds from afar
// are the flat stand-ins, which `tree_distance` moves away for about one frame a second.)
const USUAL: &str = "10";

/// Places the hooks in the image at `base` (`POLKA_TREE_DETAIL`: metres, without it 20; 0 leaves the trees alone). Call before the title runs.
pub(super) fn install(base: usize) {
    let text = std::env::var("POLKA_TREE_DETAIL").unwrap_or_else(|_| USUAL.into());
    let asked = match text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > 0.0 => v.min(MOST),
        Ok(_) => {
            tracing::info!("trees: POLKA_TREE_DETAIL={text}: the trees' models end where the title ends them");
            return;
        }
        Err(error) => {
            tracing::warn!("trees: POLKA_TREE_DETAIL={text:?} is not a number ({error}); the trees' models end where the title ends them");
            return;
        }
    };
    ASKED.store(asked.to_bits(), Ordering::Relaxed);
    let fade_text = std::env::var("POLKA_TREE_FADE").unwrap_or_else(|_| FADE_USUAL.into());
    let fade = match fade_text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > 0.0 => v.min(FADE_MOST),
        Ok(_) => 0.0,
        Err(error) => {
            tracing::warn!("trees: POLKA_TREE_FADE={fade_text:?} is not a number ({error}); the fades stay as wide as the title has them");
            0.0
        }
    };
    FADE.store(fade.to_bits(), Ordering::Relaxed);
    let textures_text = std::env::var("POLKA_TREE_TEXTURES").unwrap_or_else(|_| TEXTURES_USUAL.into());
    let textures = match textures_text.trim().parse::<f32>() {
        Ok(v) if v.is_finite() && v > 1.0 => v.min(TEXTURES_MOST),
        Ok(_) => 0.0,
        Err(error) => {
            tracing::warn!("trees: POLKA_TREE_TEXTURES={textures_text:?} is not a number ({error}); the trees' textures are asked for as the title asks");
            0.0
        }
    };
    TEXTURES.store(textures.to_bits(), Ordering::Relaxed);
    match unsafe { place(base) } {
        Ok(()) => tracing::info!(
            "trees: {} kinds of tree keep their detailed models {asked} m farther, no farther than where each one's last ends, and fade \
             to the next over up to {fade} m (0: as the title has it); their textures are asked for as if they stood {textures} times nearer \
             (0: as the title asks); the stand-ins stay",
            keys::TREES.len()
        ),
        Err(why) => tracing::warn!("trees: {why}: the trees' models end where the title ends them"),
    }
}
