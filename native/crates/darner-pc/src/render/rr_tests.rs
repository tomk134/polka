//! The camera's constants, which of what was told fits a picture, and the program that makes the guides, on the card.
use super::super::testgpu::{Gpu, committed};
use super::super::textures::Textures;
use super::*;

const PITCH: u32 = 256;
const SIZE: [u32; 2] = [32, 16];
/// The guides are there once, so only one test at a time has them made.
static MAKES: Mutex<()> = Mutex::new(());

/// A camera's constants: turned about the vertical axis, moved by parts of a pixel.
fn constants(angle: f32, jitter: [f32; 2], near: f32) -> [u8; VIEW] {
    let (s, c) = angle.sin_cos();
    let mut words = [0f32; VIEW / 4];
    let turned = [[c, 0.0, s, 0.0], [0.0, 1.0, 0.0, 0.0], [-s, 0.0, c, 0.0], [0.0, 0.0, 0.0, 1.0]];
    for (r, row) in turned.iter().enumerate() {
        for (k, v) in row.iter().enumerate() {
            words[4 * r + k] = *v;
            words[32 + 4 * k + r] = *v;
        }
    }
    (words[16], words[21]) = (1.5, 2.5);
    (words[24], words[25], words[27], words[30]) = (jitter[0], jitter[1], -1.0, near);
    words[48..51].copy_from_slice(&[-10.0, -20.0, -30.0]);
    let mut bytes = [0; VIEW];
    bytes.chunks_exact_mut(4).zip(words).for_each(|(b, w)| b.copy_from_slice(&w.to_le_bytes()));
    bytes
}

#[test]
fn a_camera_is_known_by_its_constants() {
    let view = View::of(&constants(0.5, [0.01, -0.02], 0.1)).unwrap();
    assert_eq!((view.eye, view.jitter), ([10.0, 20.0, 30.0], [0.01, -0.02]));
    assert_eq!((view.projection[2], view.projection[3]), ([0.0, 0.0, 0.0, -1.0], [0.0, 0.0, 0.1, 0.0]));
    // Where it is comes out as nought.
    let m = view.of_world();
    let at: Vec<f32> = (0..3).map(|c| (0..3).map(|r| view.eye[r] * m[r][c]).sum::<f32>() + m[3][c]).collect();
    assert!(at.iter().all(|v| v.abs() < 1e-4), "{at:?}");
    // Its moves, in pixels: x the other way round.
    assert!(view.moved([-0.01 * 0.5 * 200.0, -0.02 * 0.5 * 100.0], [200, 100]) && !view.moved([1.0, 1.0], [200, 100]));
    for broken in [0, 16, 27, 32] {
        let mut bytes = constants(0.5, [0.0; 2], 0.1);
        bytes[4 * broken..4 * broken + 4].copy_from_slice(&7f32.to_le_bytes());
        assert_eq!(View::of(&bytes).is_none(), broken != 16, "word {broken}");
    }
    assert_eq!(View::of(&[0; VIEW]), None);
}

/// Textures as the engine has them; `flags`: a target, depth, written by shaders.
fn made(all: &Textures, object: usize, [width, height]: [u32; 2], format: u32, flags: u32) -> Arc<Tex> {
    all.of(object, &[3, 0, 0, 0, width, 0, height, 1 | 1 << 16, format, 1, 0, 0, flags, 0]).unwrap()
}

fn fill(gpu: &Gpu, tex: &Tex, format: DXGI_FORMAT, bytes: usize, texel: impl Fn(u32, u32) -> u32) {
    let mut rows = vec![0u8; (PITCH * SIZE[1]) as usize];
    for y in 0..SIZE[1] {
        for x in 0..SIZE[0] {
            let at = (y * PITCH) as usize + x as usize * bytes;
            rows[at..at + bytes].copy_from_slice(&texel(x, y).to_le_bytes()[..bytes]);
        }
    }
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, rows.len() as u64, D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&buffer, 0, &rows);
    gpu.copy_rows(&tex.resource, &buffer, format, SIZE, PITCH, true);
}

fn half(h: u16) -> f32 {
    let (e, m) = (i32::from(h >> 10 & 31), f32::from(h & 0x3ff));
    let v = if e == 0 { m * 2f32.powi(-24) } else { (1024.0 + m) * 2f32.powi(e - 25) };
    if h >> 15 != 0 { -v } else { v }
}

#[test]
fn what_was_told_becomes_the_guides_of_the_picture_it_fits() {
    let Some(gpu) = Gpu::get() else { return };
    let all = Textures::new(&gpu.device).unwrap();
    let [colour, facing, head_on] = [0x100usize, 0x200, 0x300].map(|o| made(&all, o, SIZE, 28, 5));
    let (depth, vectors) = (made(&all, 0x400, SIZE, 20, 2), made(&all, 0x500, SIZE, 34, 5));
    let (far, whose) = (made(&all, 0x600, SIZE, 34, 5), made(&all, 0x700, SIZE, 42, 5));
    let view = View::of(&constants(0.0, [0.0; 2], 0.1)).unwrap();
    let wanted = Wanted { render: SIZE, jitter: [0.0; 2], depth: &depth, vectors: &vectors, hdr: true, vectors_at_output: false };

    // The more is told, the later it fails.
    let mut told = Told::default();
    let why = |told: &Told, w: &Wanted, now| look(told, w, now).err().unwrap_or_default();
    assert!(why(&told, &wanted, 100).contains("surfaces are not found"));
    let weak = |t: &Arc<Tex>| Arc::downgrade(t);
    told.surfaces.push_back(Surfaces { frame: 100, depth: depth.id, size: SIZE, textures: [weak(&colour), weak(&facing), weak(&head_on)] });
    assert!(why(&told, &wanted, 100).contains("camera"));
    let other = View { jitter: [0.5, 0.5], ..view };
    for (frame, view) in [(99, view), (100, other)] {
        told.cameras.push_back(Camera { frame, depth: depth.id, size: SIZE, drawn: true, view });
    }
    // (Without what is mirrored it is made too.)
    assert!(look(&told, &wanted, 100).is_ok_and(|f| f.mirrored.is_none() && f.water.is_none() && f.sure));
    // A camera that moved the picture in another way is one of another frame.
    let moved = Wanted { jitter: [0.3, 0.3], ..wanted };
    assert!(look(&told, &moved, 100).is_ok_and(|f| !f.sure && f.view == other));
    told.mirrored.push_back(Mirrored { frame: 100, depth: depth.id, size: SIZE, textures: [weak(&far), weak(&whose)] });
    assert!(why(&told, &wanted, 100 + FRESH + 1).contains("surfaces are not found"));
    assert!(why(&told, &Wanted { hdr: false, ..wanted }, 100).contains("light"));
    let found = look(&told, &wanted, 100).unwrap();
    // The camera that moved the picture so, not the last one.
    assert!(found.view == view && found.textures().count() == 5);

    // Up (0, 0, 1 is the middle of both numbers; red: how smooth), a sky in the first row, one ray that hit something and one that left the scene.
    // To the right (x is the lower number) and smooth from the middle on.
    fill(&gpu, &colour, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, y| if y == 0 { 0 } else { 0x1d00_00ff });
    fill(&gpu, &facing, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |x, y| match (x, y) {
        (_, 0) => 0,
        (0..16, _) => (0x800 << 12 | 0x800) << 8 | 0x40,
        _ => (0x800 << 12 | 0xc00) << 8 | 0xe0,
    });
    fill(&gpu, &head_on, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, y| if y == 0 { 0 } else { 0xff80_8080 });
    let minus_one = 0xbc00;
    fill(&gpu, &far, DXGI_FORMAT_R16G16_FLOAT, 4, |x, y| match (x, y) {
        (20, 10) => 0x4900,
        (28, 4) => minus_one,
        _ => 0,
    });
    fill(&gpu, &whose, DXGI_FORMAT_R32_UINT, 4, |x, _| if x < 8 { 0x2000_0000 } else { 0 });
    fill(&gpu, &depth, DXGI_FORMAT_R32_TYPELESS, 4, |_, _| 0.01f32.to_bits());
    // The camera went to the side by what moves a surface at this depth by 2.5 pixels; but one row is of a car, which moved by itself.
    let before = View { eye: [10.0 - 2.5 / 2.4, 20.0, 30.0], ..view };
    fill(&gpu, &vectors, DXGI_FORMAT_R16G16_FLOAT, 4, |_, y| if y == 4 { 0x4600 } else { 0x4100 });
    // Light of one half, one number that is none, and a spark. (In eleven, eleven and ten bits.)
    let picture = made(&all, 0x800, SIZE, 26, 5);
    let grey = |half: u32| half >> 4 | half >> 4 << 11 | half >> 5 << 22;
    fill(&gpu, &picture, DXGI_FORMAT_R11G11B10_FLOAT, 4, |x, y| match (x, y) {
        (3, 3) => grey(0x3800) | 0x7ff,
        (12, 12) => grey(0x5000),
        _ => grey(0x3800),
    });
    // The engine's masks: none for reaction, and glass in one column.
    let glass = made(&all, 0x900, SIZE, 61, 5);
    fill(&gpu, &glass, DXGI_FORMAT_R8_UNORM, 1, |x, _| if x == 23 { 0xff } else { 0 });
    assert_eq!([&glass, &picture, &depth].map(|t| mask_format(t, SIZE)), [Some(DXGI_FORMAT_R8_UNORM), None, None]);
    let with = With { picture: &picture, vectors: &vectors, scale: [1.0; 2], masks: [None, Some(&glass)], before: Some(before), kinds: true };
    let mut guides = None;
    let _one = held(&MAKES);
    gpu.run(|l| guides = Some(super::guides(&gpu.device, l, &found, &with, SIZE).unwrap()));
    let raw = |t: &ID3D12Resource, format: DXGI_FORMAT, bytes: u32| {
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
        gpu.copy_rows(t, &buffer, format, SIZE, PITCH, false);
        let rows = gpu.read_buffer(&buffer, 0, (PITCH * SIZE[1]).into());
        move |x: u32, y: u32| -> Vec<u8> {
            let at = (y * PITCH + x * bytes) as usize;
            rows[at..at + bytes as usize].to_vec()
        }
    };
    let read = |t: &ID3D12Resource, format: DXGI_FORMAT, bytes: u32| {
        let raw = raw(t, format, bytes);
        move |x: u32, y: u32| -> Vec<f32> { raw(x, y).chunks_exact(2).map(|b| half(u16::from_le_bytes([b[0], b[1]]))).collect() }
    };
    let near = |a: &[f32], b: &[f32]| a.len() == b.len() && a.iter().zip(b).all(|(a, b)| (a - b).abs() < 2e-3);
    let Guides { surfaces: [colours, mirrors, faces, hits], moved, mask, kinds, .. } = guides.unwrap();
    let (colours, mirrors, faces) = (read(&colours, FORMATS[0], 8), read(&mirrors, FORMATS[1], 8), read(&faces, FORMATS[2], 8));
    let hits = read(&hits, FORMATS[3], 2);
    assert!(near(&colours(5, 0), &[0.5, 0.5, 0.5, 1.0]) && near(&mirrors(5, 0), &[0.0, 0.0, 0.0, 1.0]) && near(&faces(5, 0), &[0.0; 4]) && hits(5, 0)[0] > 65000.0);
    assert!(near(&colours(5, 5), &[1.0, 0.0, 0.0, 1.0]), "{:?}", colours(5, 5));
    assert!(near(&faces(5, 5), &[0.0, 0.0, 1.0, 1.0 - 64.0 / 255.0]), "{:?}", faces(5, 5));
    assert!(near(&faces(20, 5), &[0.5f32.sqrt(), 0.0, 0.5f32.sqrt(), 1.0 - 224.0 / 255.0]), "{:?}", faces(20, 5));
    let m = mirrors(5, 5);
    assert!(m[0] > 0.0 && m[0] < 1.0 && m[0] == m[1] && m[1] == m[2], "{m:?}");
    // The hit itself, what lies beside it, and what nobody traced.
    assert_eq!([hits(20, 10)[0], hits(21, 10)[0], hits(26, 10)[0], hits(3, 10)[0]], [10.0, 10.0, 0.0, 0.0]);
    // A ray into the sky went further than anything.
    assert_eq!([hits(28, 4)[0], hits(29, 5)[0]], [65504.0; 2]);

    // What is mirrored lies as far behind the surface as the ray went, so it moved less; nothing in the sky did. Where no ray went, on what is
    // rough, on what is seen through and on what moved by itself it is the surface.
    let moved = read(&moved.unwrap(), MOVED_FORMAT, 4);
    let along = 1.0 / (1.0f32 + 0.1875 * 0.1875 + 0.125 * 0.125).sqrt();
    let behind = 2.5 * 10.0 / (10.0 + 10.0 * along);
    assert!((moved(20, 10)[0] - behind).abs() < 2e-3 && moved(20, 10)[1].abs() < 1e-3, "{:?}, {behind}", moved(20, 10));
    assert!(moved(29, 5)[0].abs() < 1e-3, "{:?}", moved(29, 5));
    assert_eq!([moved(26, 10)[0], moved(5, 5)[0], moved(5, 0)[0], moved(28, 4)[0]], [2.5, 2.5, 2.5, 6.0]);

    // The spark counts at once and so does glass; the broken number is gone from the picture itself.
    let mask = raw(&mask.unwrap(), MASK_FORMAT, 1);
    assert_eq!([mask(12, 12)[0], mask(13, 12)[0], mask(23, 7)[0], mask(3, 3)[0]], [217, 0, 255, 0]);
    let after = raw(&picture.resource, DXGI_FORMAT_R11G11B10_FLOAT, 4);
    let whole = |x, y| u32::from_le_bytes(after(x, y).try_into().unwrap());
    if read_and_written(&gpu.device, DXGI_FORMAT_R11G11B10_FLOAT) {
        assert_eq!([whole(3, 3), whole(4, 4), whole(12, 12)], [grey(0x3800) & !0x7ff, grey(0x3800), grey(0x5000)]);
    }

    // The material's number, how rough, how far it faces up.
    let kinds = raw(&kinds.unwrap(), SURFACE_FORMAT, 4);
    let kind = |x, y| u32::from_le_bytes(kinds(x, y).try_into().unwrap());
    assert_eq!((kind(5, 0), kind(5, 5) & 31, kind(5, 5) >> 5 & 255, kind(5, 5) >> 19 & 63, kind(20, 5) >> 19 & 63), (0, 29, 191, 63, 45));
    assert!(gpu.complaints().is_empty(), "{:?}", gpu.complaints());
}

/// Water lies over the ground the surfaces' targets hold.
#[test]
fn water_is_told_as_what_the_camera_sees() {
    let Some(gpu) = Gpu::get() else { return };
    let all = Textures::new(&gpu.device).unwrap();
    let [colour, facing, head_on, over] = [0x100usize, 0x200, 0x300, 0x400].map(|o| made(&all, o, SIZE, 28, 5));
    let (depth, vectors, picture) = (made(&all, 0x500, SIZE, 20, 2), made(&all, 0x600, SIZE, 34, 5), made(&all, 0x700, SIZE, 26, 5));
    let (over_depth, over_far) = (made(&all, 0x800, SIZE, 41, 5), made(&all, 0x900, SIZE.map(|s| s / 2), 34, 5));
    let view = View::of(&constants(0.0, [0.0; 2], 0.1)).unwrap();
    let wanted = Wanted { render: SIZE, jitter: [0.0; 2], depth: &depth, vectors: &vectors, hdr: true, vectors_at_output: false };
    let mut told = Told::default();
    let weak = |t: &Arc<Tex>| Arc::downgrade(t);
    told.surfaces.push_back(Surfaces { frame: 100, depth: depth.id, size: SIZE, textures: [weak(&colour), weak(&facing), weak(&head_on)] });
    told.cameras.push_back(Camera { frame: 100, depth: depth.id, size: SIZE, drawn: true, view });
    told.water = Some(Water { frame: 100, textures: [weak(&over), weak(&over_depth), weak(&over_far)] });
    let found = look(&told, &wanted, 100).unwrap();
    assert!(found.water.is_some() && found.textures().count() == 6);
    // What was drawn longer ago is of another view.
    assert!(look(&told, &wanted, 100 + FRESH_WATER + 1).is_ok_and(|f| f.water.is_none()));

    let up = (0x800 << 12 | 0x800) << 8;
    fill(&gpu, &colour, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, _| 0xff00_00ff);
    fill(&gpu, &facing, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, _| up | 0x40);
    fill(&gpu, &head_on, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, _| 0xff80_8080);
    fill(&gpu, &depth, DXGI_FORMAT_R32_TYPELESS, 4, |_, _| 0.01f32.to_bits());
    fill(&gpu, &vectors, DXGI_FORMAT_R16G16_FLOAT, 4, |_, _| 0);
    fill(&gpu, &picture, DXGI_FORMAT_R11G11B10_FLOAT, 4, |_, _| 0);
    // Water on the left, facing right, a tenth rough; behind something from x = 8 on; none from 16 on. (Its roughness is in the last six bits.)
    fill(&gpu, &over, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |x, _| if x < 16 { 0x800 << 12 | 0xc00 | 6 << 24 } else { 0 });
    fill(&gpu, &over_depth, DXGI_FORMAT_R32_FLOAT, 4, |x, _| if x < 8 { 0.02f32 } else { 0.005 }.to_bits());
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&buffer, 0, &0x4900u32.to_le_bytes().repeat((PITCH * SIZE[1] / 4) as usize));
    gpu.copy_rows(&over_far.resource, &buffer, DXGI_FORMAT_R16G16_FLOAT, SIZE.map(|s| s / 2), PITCH, true);
    let with = With { picture: &picture, vectors: &vectors, scale: [1.0; 2], masks: [None; 2], before: None, kinds: true };
    let mut guides = None;
    let _one = held(&MAKES);
    gpu.run(|l| guides = Some(super::guides(&gpu.device, l, &found, &with, SIZE).unwrap()));
    let guides = guides.unwrap();
    let read = |t: &ID3D12Resource, format: DXGI_FORMAT, bytes: u32, x: u32| -> Vec<f32> {
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
        gpu.copy_rows(t, &buffer, format, SIZE, PITCH, false);
        gpu.read_buffer(&buffer, (5 * PITCH + x * bytes).into(), bytes.into()).chunks_exact(2).map(|b| half(u16::from_le_bytes([b[0], b[1]]))).collect()
    };
    let [colours, _, faces, hits] = &guides.surfaces;
    let near = |a: Vec<f32>, b: [f32; 4]| a.iter().zip(b).all(|(a, b)| (a - b).abs() < 2e-3);
    assert!(near(read(faces, FORMATS[2], 8, 4), [0.5f32.sqrt(), 0.0, 0.5f32.sqrt(), 6.0 / 63.0]), "{:?}", read(faces, FORMATS[2], 8, 4));
    assert!(near(read(colours, FORMATS[0], 8, 4), [0.0, 0.0, 0.0, 1.0]) && read(hits, FORMATS[3], 2, 4) == [10.0]);
    for ground in [12, 20] {
        assert!(near(read(faces, FORMATS[2], 8, ground), [0.0, 0.0, 1.0, 1.0 - 64.0 / 255.0]) && near(read(colours, FORMATS[0], 8, ground), [1.0, 0.0, 0.0, 1.0]), "{ground}");
    }
    assert!(gpu.complaints().is_empty(), "{:?}", gpu.complaints());
}

#[test]
fn the_newest_model_is_taken_where_the_driver_has_it() {
    // What Windows says of 621.40 and of 566.36.
    let version = |parts: [u64; 4]| parts.iter().fold(0, |v, p| v << 16 | p);
    assert_eq!([own_number(version([32, 0, 16, 2140])), own_number(version([32, 0, 15, 6636]))], [62_140, 56_636]);
    assert_eq!([chosen(OURS, 62_140), chosen(OURS, 0), chosen(OURS, 57_999), chosen(F, 57_999)], [F, F, E, E]);
    // The player's own choice stays, the library's too.
    assert_eq!([chosen(4, 62_140), chosen(E, 62_140), chosen(0, 56_636)], [4, 5, 0]);
}

#[test]
fn a_camera_s_step_is_told_from_the_eyes() {
    let now = View::of(&constants(0.3, [0.0; 2], 0.1)).unwrap();
    let same = relative(&now, &now);
    let near = |a: [[f32; 4]; 3], b: [[f32; 4]; 3]| a.iter().flatten().zip(b.iter().flatten()).all(|(a, b)| (a - b).abs() < 1e-5);
    assert!(near(same, [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0]]), "{same:?}");
    // Up is up in both; a small step far from the middle of the world stays what it is.
    let far = View { eye: [6000.0, 20.0, -9000.0], ..now };
    let then = View { eye: [6000.0, 19.5, -9000.0], ..now };
    assert!(near(relative(&far, &then), [[1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.5], [0.0, 0.0, 1.0, 0.0]]));
    // Without a picture before nothing is said of one.
    let of = |before| words(SIZE, &now, true, KINDS, [1.0; 2], before)[22];
    assert_eq!([of(None), of(Some(&then))], [KINDS, KINDS | BEFORE]);
}

#[test]
fn pictures_it_did_not_make_are_told_together() {
    let mut all = Misses { told: None, lines: 0, alone: 2, could: 1, stood: 1, why: "no camera".into() };
    let start = Instant::now();
    let at = |s| start + Duration::from_secs(s);
    assert_eq!(all.line(at(0)).as_deref(), Some("2 pictures made by DLSS alone (1 right behind one of its own), 1 for which the last one stood; the last: no camera"));
    assert_eq!(all.line(at(1)), None);
    all.stood = 7;
    assert_eq!((all.line(at(4)), all.line(at(5)).is_some()), (None, true));
    // Without an end the log hears of it once a minute.
    (all.lines, all.alone) = (20, 1);
    assert_eq!((all.line(at(64)), all.line(at(65)).is_some()), (None, true));
}

/// What the program costs at 2560x1440 and whether another one writes the same: `GUIDES` names their sources, the first is the one to compare with.
/// (Made-up pictures: a dry town, a wet street of which every pixel is traced, and one of which each fourth is.)
#[test]
#[ignore = "a measurement; GUIDES=<old.hlsl>;<new.hlsl>"]
fn what_the_guides_cost() {
    const LARGE: [u32; 2] = [2560, 1440];
    let gpu = Gpu::get().expect("a card");
    let sources = std::env::var("GUIDES").expect("GUIDES");
    let codes: Vec<_> = sources.split(';').map(|p| (p, super::super::pipelines::tests::compiled("cs_6_6", &std::fs::read_to_string(p).unwrap()).unwrap())).collect();
    let _one = held(&MAKES);
    let mix = |x: u32, y: u32| {
        let h = (x.wrapping_mul(0x9e37_79b1) ^ y.wrapping_mul(0x85eb_ca77)).wrapping_mul(0xc2b2_ae3d);
        (h ^ h >> 15).wrapping_mul(0x27d4_eb2f)
    };
    let put = |tex: &Tex, format: DXGI_FORMAT, [w, h]: [u32; 2], bytes: u32, texel: &dyn Fn(u32, u32) -> u32| {
        let pitch = (w * bytes).next_multiple_of(256);
        let mut rows = vec![0u8; (pitch * h) as usize];
        for y in 0..h {
            for x in 0..w {
                let at = (y * pitch + x * bytes) as usize;
                rows[at..at + bytes as usize].copy_from_slice(&texel(x, y).to_le_bytes()[..bytes as usize]);
            }
        }
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, rows.len() as u64, D3D12_RESOURCE_FLAG_NONE);
        gpu.write_buffer(&buffer, 0, &rows);
        gpu.copy_rows(&tex.resource, &buffer, format, [w, h], pitch, true);
    };
    let whole = |t: &ID3D12Resource| {
        // SAFETY: a plain question.
        let format = unsafe { t.GetDesc() }.Format;
        let bytes = match format {
            DXGI_FORMAT_R16G16B16A16_FLOAT => 8,
            DXGI_FORMAT_R16_FLOAT => 2,
            DXGI_FORMAT_R8_UNORM => 1,
            _ => 4,
        };
        let size = u64::from(LARGE[0] * bytes * LARGE[1]);
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, size, D3D12_RESOURCE_FLAG_NONE);
        gpu.copy_rows(t, &buffer, plain(format), LARGE, LARGE[0] * bytes, false);
        gpu.read_buffer(&buffer, 0, size)
    };
    let mut heap: Option<ID3D12QueryHeap> = None;
    let desc = D3D12_QUERY_HEAP_DESC { Type: D3D12_QUERY_HEAP_TYPE_TIMESTAMP, Count: 3, NodeMask: 0 };
    // SAFETY: plain creations and questions.
    let ticks = unsafe {
        gpu.device.CreateQueryHeap(&desc, &mut heap).expect("a clock");
        gpu.queue.GetTimestampFrequency().expect("its pace") as f64 / 1000.0
    };
    let (heap, answers) = (heap.expect("a clock"), committed(&gpu.device, D3D12_HEAP_TYPE_READBACK, 24, D3D12_RESOURCE_FLAG_NONE));
    for (scene, name) in ["a dry town", "a wet street", "a wet street, one ray for four pixels"].iter().enumerate() {
        let all = Textures::new(&gpu.device).unwrap();
        let rays = if scene == 2 { LARGE.map(|s| s / 2) } else { LARGE };
        let [colour, facing, head_on] = [0x100usize, 0x200, 0x300].map(|o| made(&all, o, LARGE, 28, 5));
        let (depth, vectors) = (made(&all, 0x400, LARGE, 20, 2), made(&all, 0x500, LARGE, 34, 5));
        let (far, whose) = (made(&all, 0x600, rays, 34, 5), made(&all, 0x700, rays, 42, 5));
        let (picture, glass) = (made(&all, 0x800, LARGE, 26, 5), made(&all, 0x900, LARGE, 61, 5));
        let sky = |y: u32| y < 300;
        // Things of 40 by 30 pixels, each of its own kind; every seventh pixel's way of facing is a little off.
        let thing = |x: u32, y: u32| mix(x / 40, y / 30);
        let shiny = |x, y| thing(x, y) % 10 < if scene == 0 { 1 } else { 8 };
        put(&colour, DXGI_FORMAT_R8G8B8A8_UNORM, LARGE, 4, &|x, y| if sky(y) { 0 } else { 0x0500_0000 | thing(x, y) >> 8 & 0x7f7f7f | mix(x, y) & 0x07_0707 });
        put(&facing, DXGI_FORMAT_R8G8B8A8_UNORM, LARGE, 4, &|x, y| {
            let turn = thing(x, y) >> 4 & 0x1ff;
            let smooth = if shiny(x, y) { 0xb0 + (mix(x, y) & 15) } else { 0x10 + (mix(x, y) & 31) };
            if sky(y) { 0 } else { ((0x700 + turn) << 12 | (0x700 + turn / 2 + if mix(y, x) % 7 == 0 { 40 } else { 0 })) << 8 | smooth }
        });
        put(&head_on, DXGI_FORMAT_R8G8B8A8_UNORM, LARGE, 4, &|x, y| if sky(y) { 0 } else { 0xff40_4040 | thing(x, y) & 0x1f_1f1f });
        put(&far, DXGI_FORMAT_R16G16_FLOAT, rays, 4, &|x, y| match mix(x, y) >> 5 & 15 {
            0 => 0,
            1 => 0xbc00,
            n => 0x4400 + n * 0x90 + (mix(y, x) & 0x3f),
        });
        put(&whose, DXGI_FORMAT_R32_UINT, rays, 4, &|x, y| {
            let at = if scene == 2 { [2 * x, 2 * y] } else { [x, y] };
            let owner = if scene == 2 { (mix(x, y) & 3) << 24 } else { 0 };
            owner | if shiny(at[0], at[1]) && mix(y, x) % 9 != 0 { 0 } else { 0x2000_0000 }
        });
        put(&depth, DXGI_FORMAT_R32_TYPELESS, LARGE, 4, &|x, y| if sky(y) { 0 } else { (0.002 + (y - 300) as f32 * 1e-5 + (thing(x, y) & 7) as f32 * 1e-4).to_bits() });
        put(&vectors, DXGI_FORMAT_R16G16_FLOAT, LARGE, 4, &|x, y| 0x4100 + (thing(x, y) & 0x3f));
        put(&glass, DXGI_FORMAT_R8_UNORM, LARGE, 1, &|x, y| if thing(y, x) % 40 == 0 { 0x90 } else { 0 });
        let view = View::of(&constants(0.0, [0.0; 2], 0.1)).unwrap();
        let wanted = Wanted { render: LARGE, jitter: [0.0; 2], depth: &depth, vectors: &vectors, hdr: true, vectors_at_output: false };
        let weak = |t: &Arc<Tex>| Arc::downgrade(t);
        let mut told = Told::default();
        told.surfaces.push_back(Surfaces { frame: 100, depth: depth.id, size: LARGE, textures: [weak(&colour), weak(&facing), weak(&head_on)] });
        told.cameras.push_back(Camera { frame: 100, depth: depth.id, size: LARGE, drawn: true, view });
        told.mirrored.push_back(Mirrored { frame: 100, depth: depth.id, size: LARGE, textures: [weak(&far), weak(&whose)] });
        let found = look(&told, &wanted, 100).unwrap();
        let before = View { eye: [10.0 - 0.8, 20.0, 30.1], ..view };
        let with = With { picture: &picture, vectors: &vectors, scale: [1.0; 2], masks: [None, Some(&glass)], before: Some(before), kinds: true };
        let mut first: Option<Vec<Vec<u8>>> = None;
        for (source, code) in &codes {
            held(&MADE).get_or_insert_default().pass = Some(Pass::new(&gpu.device, code, WORDS as u32, READS, WRITES).unwrap());
            // (Sparks and broken numbers are taken out of the picture in its place, so each program gets it anew.)
            put(&picture, DXGI_FORMAT_R11G11B10_FLOAT, LARGE, 4, &|x, y| match mix(x, y) % 4096 {
                0 => 0x7ff,
                1..5 => 0x500 | 0x500 << 11 | 0x280 << 22,
                n => (0x380 + (n & 31)) * (1 | 1 << 11) | 0x1c0 << 22,
            });
            let (mut took, mut copied, mut made) = (Vec::new(), Vec::new(), None);
            for _ in 0..60 {
                gpu.run(|l| {
                    // SAFETY: an open list; what it names stays until it has run.
                    unsafe {
                        l.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 0);
                        made = Some(super::guides(&gpu.device, l, &found, &with, LARGE).unwrap());
                        l.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 1);
                        let copies = super::super::generate::copy(l, &depth, &vectors);
                        l.EndQuery(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 2);
                        l.ResolveQueryData(&heap, D3D12_QUERY_TYPE_TIMESTAMP, 0, 3, &answers, 0);
                        copies.expect("copies");
                    }
                });
                let mut seen = std::ptr::null_mut();
                // SAFETY: three numbers the card has written.
                let [a, b, c] = unsafe {
                    answers.Map(0, None, Some(&mut seen)).unwrap();
                    let all = seen.cast::<[u64; 3]>().read();
                    answers.Unmap(0, None);
                    all
                };
                took.push((b - a) as f64 / ticks);
                copied.push((c - b) as f64 / ticks);
            }
            took.sort_by(f64::total_cmp);
            copied.sort_by(f64::total_cmp);
            let out: Vec<Vec<u8>> = made.unwrap().all().chain([&picture.resource]).map(whole).collect();
            let other = |a: &[u8], b: &[u8]| a.iter().zip(b).filter(|(a, b)| a != b).count();
            let apart = first.as_ref().map(|f| f.iter().zip(&out).map(|(a, b)| other(a, b)).collect::<Vec<_>>());
            println!("{name}: {:.3} ms (least {:.3}), the copies behind it {:.3}; bytes apart {apart:?}  {source}", took[30], took[0], copied[30]);
            first.get_or_insert(out);
        }
    }
    println!("{:?}", gpu.complaints());
}

/// Grey light as the engine's samples have it (11, 11 and 10 bits), and the brightness of what it writes (9, 9, 9 and 5 bits).
fn grey(power: u32) -> u32 {
    let e = 15 + power;
    e << 6 | e << 17 | e << 27
}

fn bright(word: u32) -> f32 {
    (word & 511) as f32 * 2f32.powi((word >> 27) as i32 - 24)
}

#[test]
fn mirrored_light_is_as_bright_as_the_engine_makes_it() {
    let Some(gpu) = Gpu::get() else { return };
    let all = Textures::new(&gpu.device).unwrap();
    let (samples, exposure) = (made(&all, 0x100, SIZE, 26, 5), made(&all, 0x200, SIZE, 41, 5));
    let [rays, lit] = [0x300usize, 0x400].map(|o| made(&all, o, SIZE, 42, 5));
    let material = made(&all, 0x500, SIZE, 28, 5);
    fill(&gpu, &exposure, DXGI_FORMAT_R32_FLOAT, 4, |_, _| 1f32.to_bits());
    // (All face up and are as rough: 0, 0, 1 is the middle of both numbers.)
    fill(&gpu, &material, DXGI_FORMAT_R8G8B8A8_UNORM, 4, |_, _| 0x4000_0000 | 0x800 << 12 | 0x800);
    // One without a ray in the first column, one the engine left out in the second.
    fill(&gpu, &rays, DXGI_FORMAT_R32_UINT, 4, |x, _| [u32::MAX, 0xa000_0001].get(x as usize).copied().unwrap_or(0x8000_0001));
    let scales = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, 256, D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&scales, 0, &[2f32.to_le_bytes(), 0.5f32.to_le_bytes()].concat());
    // SAFETY: a plain question.
    let at = unsafe { scales.GetGPUVirtualAddress() };
    let run = |light: &dyn Fn(u32, u32) -> u32, scales: u64| {
        fill(&gpu, &samples, DXGI_FORMAT_R11G11B10_FLOAT, 4, light);
        fill(&gpu, &lit, DXGI_FORMAT_R32_UINT, 4, |_, _| 7);
        let own = if scales == 0 { [2f32.to_bits(), 0.5f32.to_bits(), 1] } else { [0; 3] };
        let words = [1f32.to_bits(), 1f32.to_bits(), 4f32.to_bits(), 0x1688, own[0], own[1], own[2]];
        let l = energy::Lit { samples: &samples, rays: &rays, material: (&material, 28), exposure: &exposure, lit: &lit, scales, words };
        gpu.run(|list| energy::record(&gpu.device, list, &l).unwrap());
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
        gpu.copy_rows(&lit.resource, &buffer, DXGI_FORMAT_R32_UINT, SIZE, PITCH, false);
        let rows = gpu.read_buffer(&buffer, 0, (PITCH * SIZE[1]).into());
        move |x: u32, y: u32| {
            let at = (y * PITCH + 4 * x) as usize;
            u32::from_le_bytes(rows[at..at + 4].try_into().unwrap())
        }
    };
    for from in [at, 0] {
        // What is as bright everywhere stays so; what no ray of this picture is behind is the engine's.
        let even = run(&|_, _| grey(2), from);
        for y in 0..SIZE[1] {
            assert_eq!([even(0, y), even(1, y)], [7, 7]);
            assert!((2..SIZE[0]).all(|x| (bright(even(x, y)) - 4.0).abs() < 0.05), "row {y}: {}", bright(even(9, y)));
        }
        // One bright point in sixteen: the mean is far below the plain one, and above the dark ones'.
        let spots = run(&|x, y| if x % 4 == 0 && y % 4 == 0 { grey(6) } else { grey(0) }, from);
        let points: Vec<f32> = (0..SIZE[1]).flat_map(|y| (2..SIZE[0]).map(move |x| (x, y))).map(|(x, y)| bright(spots(x, y))).collect();
        let mean = points.iter().sum::<f32>() / points.len() as f32;
        let plain = (0..SIZE[1]).flat_map(|y| (2..SIZE[0]).map(move |x| (x, y))).map(|(x, y)| if x % 4 == 0 && y % 4 == 0 { 64.0 } else { 1.0 }).sum::<f32>() / points.len() as f32;
        assert!(mean > 1.0 && mean < 0.6 * plain, "{mean} of {plain}");
        assert!(bright(spots(8, 8)) < 32.0 && bright(spots(8, 8)) > bright(spots(9, 9)), "{} beside {}", bright(spots(8, 8)), bright(spots(9, 9)));
    }
    assert!(gpu.complaints().is_empty(), "{:?}", gpu.complaints());
}

/// A texture of the guides, as numbers.
fn numbers(gpu: &Gpu, t: &ID3D12Resource, format: DXGI_FORMAT, bytes: u32) -> impl Fn(u32, u32) -> Vec<f32> + use<> {
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
    gpu.copy_rows(t, &buffer, format, SIZE, PITCH, false);
    let rows = gpu.read_buffer(&buffer, 0, (PITCH * SIZE[1]).into());
    move |x, y| {
        let at = (y * PITCH + x * bytes) as usize;
        rows[at..at + bytes as usize].chunks_exact(2).map(|b| half(u16::from_le_bytes([b[0], b[1]]))).collect()
    }
}

/// A texture of four or eight bytes a point.
fn fill_wide(gpu: &Gpu, tex: &ID3D12Resource, format: DXGI_FORMAT, texel: impl Fn(u32, u32) -> Vec<u8>) {
    let mut rows = vec![0u8; (PITCH * SIZE[1]) as usize];
    for (x, y) in (0..SIZE[1]).flat_map(|y| (0..SIZE[0]).map(move |x| (x, y))) {
        let point = texel(x, y);
        let at = y as usize * PITCH as usize + x as usize * point.len();
        rows[at..at + point.len()].copy_from_slice(&point);
    }
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, rows.len() as u64, D3D12_RESOURCE_FLAG_NONE);
    gpu.write_buffer(&buffer, 0, &rows);
    gpu.copy_rows(tex, &buffer, format, SIZE, PITCH, true);
}

fn halves(v: [u16; 4]) -> Vec<u8> {
    v.iter().flat_map(|v| v.to_le_bytes()).collect()
}

/// The guides before anything stands before the surfaces: colours of 1, nothing mirrored, facing right, as rough as can be, no ray.
fn plain_guides(gpu: &Gpu) -> [ID3D12Resource; 4] {
    let guides = FORMATS.map(|f| texture(&gpu.device, SIZE, f).unwrap());
    for (guide, v) in guides.iter().zip([[0x3c00; 4], [0, 0, 0, 0x3c00], [0x3c00, 0, 0, 0x3c00]]) {
        fill_wide(gpu, guide, FORMATS[0], |_, _| halves(v));
    }
    fill_wide(gpu, &guides[3], FORMATS[3], |_, _| vec![0; 2]);
    guides
}

#[test]
fn glass_has_guides_of_its_own() {
    let Some(gpu) = Gpu::get() else { return };
    let all = Textures::new(&gpu.device).unwrap();
    let (layer, far) = (made(&all, 0x100, SIZE, 17, 5), made(&all, 0x200, SIZE, 34, 5));
    let (whose, depth) = (made(&all, 0x300, SIZE, 42, 5), made(&all, 0x400, SIZE, 20, 2));
    let view = View::of(&constants(0.0, [0.0; 2], 0.1)).unwrap();

    // What was told counts for a while, for a picture of its size, and in the formats it has.
    let mut told = Told::default();
    let weak = |t: &Arc<Tex>| Arc::downgrade(t);
    assert!(glass::look(&told, SIZE, 100).is_ok_and(|p| p.is_none()));
    told.glass = Some(glass::Glass { frame: 100, layer: weak(&layer), far: weak(&far), whose: Some(weak(&whose)) });
    assert!(glass::look(&told, SIZE, 100 + FRESH + 1).is_ok_and(|p| p.is_none()));
    assert!(glass::look(&told, [64, 32], 100).is_err_and(|why| why.contains("the picture is [64, 32]")));
    told.glass.as_mut().unwrap().layer = weak(&whose);
    assert!(glass::look(&told, SIZE, 100).is_err_and(|why| why.contains("formats")));
    told.glass.as_mut().unwrap().layer = weak(&layer);
    let pane = glass::look(&told, SIZE, 100).unwrap().unwrap();
    assert_eq!(pane.textures().count(), 3);

    // Columns: no glass, glass behind the surface, glass whose ray went 10, one that left the scene, one the engine left out beside that.
    let at = |x: u32| [0u32, 1, 2, 3, 4].get(x as usize / 4).copied().unwrap_or(0);
    fill_wide(&gpu, &layer.resource, DXGI_FORMAT_R32G32_UINT, |x, _| {
        let pane = 0x0800_0000 | 0x800 << 12 | 0x800;
        let (first, near) = [(0u32, 0f32), (pane, 0.005), (pane, 0.02), (pane, 0.02), (pane, 0.02)][at(x) as usize];
        [first.to_le_bytes(), near.to_le_bytes()].concat()
    });
    fill(&gpu, &depth, DXGI_FORMAT_R32_TYPELESS, 4, |_, _| 0.01f32.to_bits());
    fill(&gpu, &far, DXGI_FORMAT_R16G16_FLOAT, 4, |x, _| [0, 0x4900, 0x4900, 0xbc00, 0x4900][at(x) as usize]);
    fill(&gpu, &whose, DXGI_FORMAT_R32_UINT, 4, |x, _| if at(x) == 4 { 0xa000_0000 } else { 0x8000_0000 });
    let guides = plain_guides(&gpu);
    let reflector = texture(&gpu.device, SIZE, glass::DEPTH).unwrap();
    gpu.run(|l| {
        guides.iter().chain([&reflector]).for_each(|g| turn(l, g, Is::Home, Is::Written));
        glass::record(&gpu.device, l, &pane, &view, (&depth.resource, DXGI_FORMAT_R32_FLOAT_X8X24_TYPELESS), &guides, &reflector, SIZE).unwrap();
        guides.iter().chain([&reflector]).for_each(|g| turn(l, g, Is::Written, Is::Home));
    });
    let [colours, mirrors, faces] = [0, 1, 2].map(|i| numbers(&gpu, &guides[i], FORMATS[i], 8));
    let hits = numbers(&gpu, &guides[3], FORMATS[3], 2);
    // No glass, or behind the surface: all as it was.
    for x in [1, 5] {
        assert_eq!((colours(x, 5), mirrors(x, 5), faces(x, 5), hits(x, 5)), (vec![1.0; 4], vec![0.0, 0.0, 0.0, 1.0], vec![1.0, 0.0, 0.0, 1.0], vec![0.0]));
    }
    let f = faces(9, 5);
    assert!(f[0].abs() < 2e-3 && f[1].abs() < 2e-3 && f[2] > 0.99 && (f[3] - 8.0 / 31.0).abs() < 1e-3, "{f:?}");
    let (m, c) = (mirrors(9, 5)[0], colours(9, 5)[0]);
    assert!(m > 0.01 && m < 0.2 && c > 0.3 && c < 0.8, "{m} {c}");
    // Far away; and what the engine left out takes its neighbour's.
    assert_eq!([hits(9, 5)[0], hits(13, 5)[0], hits(16, 5)[0]], [10.0, 65504.0, 65504.0]);
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, (PITCH * SIZE[1]).into(), D3D12_RESOURCE_FLAG_NONE);
    gpu.copy_rows(&reflector, &buffer, glass::DEPTH, SIZE, PITCH, false);
    let rows = gpu.read_buffer(&buffer, 0, PITCH.into());
    let near = |x: usize| f32::from_le_bytes(rows[4 * x..4 * x + 4].try_into().unwrap());
    assert_eq!([near(1), near(5), near(9)], [0.01, 0.01, 0.02]);
    assert!(gpu.complaints().is_empty(), "{:?}", gpu.complaints());
}
