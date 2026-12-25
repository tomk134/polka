//! What is known without the model, and our passes around it on the card.
use super::super::testgpu::{Gpu, committed};
use super::*;
use windows::Win32::Graphics::Direct3D12::*;
use windows::Win32::Graphics::Dxgi::IDXGISwapChain3;

const SIZE: [u32; 2] = [64, 32];

fn key(work: [u32; 2], format: u32, hdr: bool) -> Key {
    Key { epoch: 0, size: SIZE, work, format, hdr }
}

/// What the log heard last, and how many pictures it worked on.
pub(in crate::render) fn state() -> (String, u32) {
    let s = held(&SESSION);
    (s.told.last.clone(), s.worked)
}

#[test]
fn the_model_works_at_even_sizes_no_larger_than_the_picture() {
    assert_eq!(worked_at([2560, 1440], 1.0), [2560, 1440]);
    assert_eq!(worked_at([2560, 1440], 0.75), [1920, 1080]);
    assert_eq!(worked_at([1920, 1080], 0.5), [960, 540]);
    assert_eq!(worked_at([1921, 1081], 0.75), [1440, 810]);
    assert_eq!(worked_at([1, 1], 0.5), [2, 2]);
}

#[test]
fn a_bright_picture_has_ten_bits() {
    assert_eq!(seen_as(23, true), Some(DXGI_FORMAT_R10G10B10A2_UNORM));
    assert_eq!(seen_as(28, true), None);
    assert_eq!([27, 29, 91].map(|f| seen_as(f, false)), [Some(DXGI_FORMAT_R8G8B8A8_UNORM), Some(DXGI_FORMAT_R8G8B8A8_UNORM), Some(DXGI_FORMAT_B8G8R8A8_UNORM)]);
    assert_eq!(seen_as(10, false), None);
}

#[test]
fn the_log_hears_of_a_state_once_and_of_a_wait_only_if_it_lasts() {
    let mut told = Told { last: String::new(), waits: None };
    let start = Instant::now();
    let at = |ms| start + Duration::from_millis(ms);
    let steps = [("works", true, 0), ("waits", false, 10), ("works", true, 20), ("waits", false, 30), ("waits", false, 1900), ("waits", false, 2100), ("waits", false, 9000), ("works", true, 9010)];
    assert_eq!(steps.map(|(state, sure, ms)| told.says(state, sure, at(ms))), [true, false, false, false, false, true, false, true]);
}

#[test]
fn the_reason_names_what_the_player_can_do() {
    let compat = || Some(PathBuf::from("beside.dll"));
    assert!(reason("0x1", true, None, Some([590, 5]), true).contains("590.05"));
    assert!(reason("0x1", false, None, None, true).contains("nvngx_dlssnr.dll is not in the dlss folder"));
    assert!(reason("0x1", false, compat(), None, true).contains("beside.dll"));
    assert!(reason("0x1", true, compat(), None, true).contains("card or driver"));
    assert!(reason("0x1", true, None, None, false).contains("NGX refuses it (0x1)"));
}

#[test]
fn only_the_file_of_the_right_size_counts_as_darner_s() {
    let at = std::env::temp_dir().join(format!("hustler-neural-{}", std::process::id()));
    std::fs::create_dir_all(&at).unwrap();
    std::fs::write(at.join(LIBRARY), b"another").unwrap();
    assert_eq!(beside(&at), None);
    std::fs::remove_file(at.join(LIBRARY)).unwrap();
    std::fs::remove_dir(&at).unwrap();
}

/// The bytes from a row to the next in a buffer.
fn pitch(width: u32) -> u32 {
    (4 * width).next_multiple_of(256)
}

fn read(gpu: &Gpu, from: &ID3D12Resource, [width, height]: [u32; 2]) -> Vec<u32> {
    let to = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(pitch(width) * height), D3D12_RESOURCE_FLAG_NONE);
    // SAFETY: a copy of all of it into a buffer with room, run before either goes.
    unsafe {
        let place = |r: &ID3D12Resource, kind, what| D3D12_TEXTURE_COPY_LOCATION { pResource: std::mem::transmute_copy(r), Type: kind, Anonymous: what };
        let format = from.GetDesc().Format;
        let rows = D3D12_PLACED_SUBRESOURCE_FOOTPRINT { Offset: 0, Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: format, Width: width, Height: height, Depth: 1, RowPitch: pitch(width) } };
        let of = place(from, D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 });
        let into = place(&to, D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: rows });
        gpu.run(|l| l.CopyTextureRegion(&into, 0, 0, 0, &of, None));
    }
    let bytes = gpu.read_buffer(&to, 0, u64::from(pitch(width) * height));
    bytes.chunks_exact(pitch(width) as usize).flat_map(|row| row[..4 * width as usize].chunks_exact(4)).map(|t| u32::from_le_bytes(t.try_into().unwrap())).collect()
}

fn filled(gpu: &Gpu, size @ [width, height]: [u32; 2], format: DXGI_FORMAT, texel: impl Fn(u32, u32) -> u32) -> ID3D12Resource {
    let made = written(&gpu.device, size, format).unwrap();
    let from = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(pitch(width) * height), D3D12_RESOURCE_FLAG_NONE);
    let mut bytes = vec![0u8; pitch(width) as usize * height as usize];
    for y in 0..height {
        for x in 0..width {
            let at = (pitch(width) * y + 4 * x) as usize;
            bytes[at..at + 4].copy_from_slice(&texel(x, y).to_le_bytes());
        }
    }
    gpu.write_buffer(&from, 0, &bytes);
    // SAFETY: as in `read`.
    unsafe {
        let place = |r: &ID3D12Resource, kind, what| D3D12_TEXTURE_COPY_LOCATION { pResource: std::mem::transmute_copy(r), Type: kind, Anonymous: what };
        let rows = D3D12_PLACED_SUBRESOURCE_FOOTPRINT { Offset: 0, Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: format, Width: width, Height: height, Depth: 1, RowPitch: pitch(width) } };
        let into = place(&made, D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 });
        let of = place(&from, D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: rows });
        gpu.run(|l| l.CopyTextureRegion(&into, 0, 0, 0, &of, None));
    }
    made
}

/// The largest difference of a colour.
fn apart(a: &[u32], b: &[u32], bits: u32) -> u32 {
    let most = (1 << bits) - 1;
    a.iter().zip(b).flat_map(|(&a, &b)| [0, bits, 2 * bits].map(|at| (a >> at & most).abs_diff(b >> at & most))).max().unwrap()
}

/// A model that changes nothing leaves the picture as it was, at every size and in HDR.
#[test]
fn a_model_that_changes_nothing_leaves_the_picture() {
    let Some(gpu) = Gpu::get() else { return };
    let bridge = Bridge::new(&gpu.device).expect("our passes");
    let eight = |x: u32, y: u32| (4 * x) | (8 * y) << 8 | (255 - 4 * x) << 16 | 0xff00_0000;
    let ten = |x: u32, y: u32| (12 * x) | (24 * y) << 10 | (700 - 11 * x) << 20 | 3 << 30;
    for (format, bits, hdr, work) in [(28, 8, false, SIZE), (28, 8, false, [48, 24]), (28, 8, false, [32, 16]), (24, 10, true, SIZE), (24, 10, true, [32, 16])] {
        let seen = seen_as(format, hdr).unwrap();
        let (key, white) = (key(work, format, hdr), hdr.then_some(200.0));
        let picture = filled(&gpu, SIZE, seen, |x, y| if bits == 8 { eight(x, y) } else { ten(x, y) });
        let [shown, out] = [(work, PROXY), (SIZE, seen)].map(|(size, format)| written(&gpu.device, size, format).unwrap());
        // SAFETY: an open list; all live until it has run.
        gpu.run(|l| unsafe {
            encode(&bridge, l, (&picture, seen), &shown, key, white);
            resolve(&bridge, l, (&picture, seen), [(&shown, PROXY), (&shown, PROXY)], &out, key, white, None);
        });
        let (before, after) = (read(&gpu, &picture, SIZE), read(&gpu, &out, SIZE));
        assert!(apart(&before, &after, bits) <= 1, "format {format}, {work:?}: {} apart", apart(&before, &after, bits));
        assert!(read(&gpu, &shown, work).iter().any(|&t| t & 0xff_ffff != 0), "nothing is shown to the model");
    }
    assert_eq!(gpu.complaints(), Vec::<String>::new());
}

/// What the model darkens is darker in the picture.
#[test]
fn the_model_s_change_is_laid_on_the_picture() {
    let Some(gpu) = Gpu::get() else { return };
    let bridge = Bridge::new(&gpu.device).expect("our passes");
    let key = key([32, 16], 28, false);
    let picture = filled(&gpu, SIZE, PROXY, |_, _| 0xff80_8080);
    let given = filled(&gpu, key.work, PROXY, |_, _| 0xff40_4040);
    let [shown, out] = [key.work, SIZE].map(|size| written(&gpu.device, size, PROXY).unwrap());
    // SAFETY: as above.
    gpu.run(|l| unsafe {
        encode(&bridge, l, (&picture, PROXY), &shown, key, None);
        resolve(&bridge, l, (&picture, PROXY), [(&shown, PROXY), (&given, PROXY)], &out, key, None, None);
    });
    let want = vec![0xff40_4040; (SIZE[0] * SIZE[1]) as usize];
    assert!(apart(&read(&gpu, &out, SIZE), &want, 8) <= 1);
}

/// Without a file of settings it works as the menu says it does.
#[test]
fn the_settings_defaults_are_those_it_begins_with() {
    use darner_game::settings::{SETTINGS, Target};
    let mut options = Options { preset: 9, style: 9, tone: 9.0, structure: 9.0, skin: 9.0, mask: false, ui: true, strength: 0.5, show: true, parts: [1.5; NEURAL_PARTS] };
    let mut told = 0;
    for of in SETTINGS {
        let Target::Neural(what) = of.target else { continue };
        let usual = of.choices.iter().find(|c| Some(c.text) == of.target.layer_default());
        options.set(what, usual.unwrap_or_else(|| panic!("{} has no such choice", of.key)).value as f32);
        told += 1;
    }
    assert_eq!((options, told), (DEFAULTS, 9 + NEURAL_PARTS));
    assert_eq!(BY_KIND.load(Relaxed), DEFAULTS.by_kind());
}

#[test]
fn the_answer_is_laid_on_the_picture_only_where_it_differs() {
    let mut all = Options { parts: [1.0; NEURAL_PARTS], ..DEFAULTS };
    // (What moves fast takes the light alone, unless that is off.)
    assert!(all.lays() && !all.by_kind() && !all.sorts());
    all.set(Neural::Part(NeuralPart::Motion), 0.0);
    assert!(!all.lays() && !all.by_kind());
    for (what, value, [lays, by_kind, sorts]) in [
        (Neural::Strength, 0.5, [true, false, false]),
        (Neural::Show, 1.0, [true, true, false]),
        (Neural::Part(NeuralPart::Skin), 0.05, [true, true, false]),
        (Neural::Part(NeuralPart::Inside), 0.5, [true, true, false]),
        (Neural::Part(NeuralPart::Glowing), 1.25, [true, true, true]),
        (Neural::Part(NeuralPart::CarPaint), 0.0, [true, true, true]),
        (Neural::Part(NeuralPart::Rough), 0.5, [true, true, true]),
        (Neural::Part(NeuralPart::Far), 0.5, [true, true, false]),
        (Neural::Part(NeuralPart::Color), 0.0, [true, false, false]),
        (Neural::Detail, 0.5, [false, false, false]),
    ] {
        let mut one = all;
        one.set(what, value);
        assert_eq!([one.lays(), one.by_kind(), one.sorts()], [lays, by_kind, sorts], "{what:?}");
    }
    // Numbers from a file that make no sense do no harm.
    all.set(Neural::Part(NeuralPart::Sky), 50.0);
    assert_eq!(all.parts[NeuralPart::Sky as usize], 2.0);
}

#[test]
fn one_over_the_distance_comes_of_the_depth() {
    let near = |a: f32, b: f32| (a - b).abs() < 1e-4 * b.abs().max(1.0);
    // Inverted, with and without an end: 1 at the near plane, 0 at the far one.
    let [by, and] = away([0.1, 1000.0], true);
    assert!(near(by + and, 10.0) && near(and, 0.001));
    assert_eq!(away([f32::INFINITY, 0.1], true), [10.0, 0.0]);
    let [by, and] = away([0.1, 1000.0], false);
    assert!(near(and, 10.0) && near(by + and, 0.001));
    assert_eq!([stencil_and_depth(DXGI_FORMAT_R32G8X24_TYPELESS).is_some(), stencil_and_depth(DXGI_FORMAT_R32_TYPELESS).is_some()], [true, false]);
}

/// The library may refuse a picture now and then; only if it goes on it is not asked any more.
#[test]
fn a_single_refusal_is_not_the_end() {
    let mut s = Session { made: None, refused: None, last: None, failures: 0, complained: None, told: Told { last: String::new(), waits: None }, worked: 0 };
    for n in 1..ENOUGH {
        s.fails(key(SIZE, 28, false), "no");
        assert_eq!((s.failures, s.refused), (n, None));
    }
    s.fails(key(SIZE, 28, false), "no");
    assert_eq!((s.failures, s.refused), (0, Some(key(SIZE, 28, false))));
    NO_USE.store(false, Relaxed);
}

/// Fills one plane of a texture with both, whose texels have `bytes` bytes.
fn fill_plane(gpu: &Gpu, to: &ID3D12Resource, plane: u32, format: DXGI_FORMAT, bytes: usize, texel: impl Fn(u32, u32) -> u32) {
    let [width, height] = SIZE;
    let from = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(pitch(width) * height), D3D12_RESOURCE_FLAG_NONE);
    let mut rows = vec![0u8; pitch(width) as usize * height as usize];
    for y in 0..height {
        for x in 0..width {
            let at = (pitch(width) * y) as usize + bytes * x as usize;
            rows[at..at + bytes].copy_from_slice(&texel(x, y).to_le_bytes()[..bytes]);
        }
    }
    gpu.write_buffer(&from, 0, &rows);
    // SAFETY: as in `read`.
    unsafe {
        let place = |r: &ID3D12Resource, kind, what| D3D12_TEXTURE_COPY_LOCATION { pResource: std::mem::transmute_copy(r), Type: kind, Anonymous: what };
        let rows = D3D12_PLACED_SUBRESOURCE_FOOTPRINT { Offset: 0, Footprint: D3D12_SUBRESOURCE_FOOTPRINT { Format: format, Width: width, Height: height, Depth: 1, RowPitch: pitch(width) } };
        let into = place(to, D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: plane });
        let of = place(&from, D3D12_TEXTURE_COPY_TYPE_PLACED_FOOTPRINT, D3D12_TEXTURE_COPY_LOCATION_0 { PlacedFootprint: rows });
        gpu.run(|l| l.CopyTextureRegion(&into, 0, 0, 0, &of, None));
    }
}

/// Each kind of thing takes as much of the change as it is to, by the engine's stencil and the surface's material number.
#[test]
fn each_thing_takes_its_own_part_of_the_change() {
    let Some(gpu) = Gpu::get() else { return };
    let bridge = Bridge::new(&gpu.device).expect("our passes");
    let key = key(SIZE, 28, false);
    // Eight blocks beside each other: the stencil and the material of each.
    const WALL: u32 = 10;
    let blocks: [(u32, u32); 8] = [(1, 29), (1, 9), (1, 6), (0, WALL), (2, 1), (2, WALL), (8, WALL), (7, 0)];
    let at = |x: u32| blocks[(x / 8) as usize];
    // (Neither smooth, metal nor facing up: roughness one half.)
    let surface = filled(&gpu, SIZE, DXGI_FORMAT_R32_UINT, |x, _| at(x).1 | 128 << 5 | 40 << 25);
    let depth = super::super::generate::texture(&gpu.device, &plain(SIZE, DXGI_FORMAT_R32G8X24_TYPELESS, D3D12_RESOURCE_FLAG_NONE)).unwrap();
    fill_plane(&gpu, &depth, 0, DXGI_FORMAT_R32_TYPELESS, 4, |_, _| 0.01f32.to_bits());
    fill_plane(&gpu, &depth, 1, DXGI_FORMAT_R8_TYPELESS, 1, |x, _| at(x).0);
    let vectors = filled(&gpu, SIZE, DXGI_FORMAT_R16G16_FLOAT, |_, _| 0);
    let picture = filled(&gpu, SIZE, PROXY, |_, _| 0xff80_8080);
    let given = filled(&gpu, SIZE, PROXY, |_, _| 0xff40_4040);
    let said = Said { render: SIZE, vectors_size: SIZE, vectors_scale: [1.0; 2], jitter: [0.0; 2], reset: true, planes: [0.1, 1000.0], fov: 1.0, inverted: true, vectors_jittered: false };
    let inputs = Inputs { copies: Arc::new(Copies { depth, vectors, of: Default::default() }), said, kinds: Some(Kinds(surface)) };
    let laid = |how: Options| {
        let out = written(&gpu.device, SIZE, PROXY).unwrap();
        // SAFETY: an open list; all live until it has run.
        gpu.run(|l| unsafe { resolve(&bridge, l, (&picture, PROXY), [(&picture, PROXY), (&given, PROXY)], &out, key, None, Some((&inputs, &how))) });
        let all = read(&gpu, &out, SIZE);
        // The middle of each block, in red.
        std::array::from_fn::<u32, 8, _>(|n| all[(SIZE[0] * 16 + 8 * n as u32 + 4) as usize] & 0xff)
    };
    let usual = laid(DEFAULTS);
    let [skin, clothes, hair, wall, paint, car, plant, sky] = usual;
    assert!((0x79..0x80).contains(&skin), "{usual:x?}");
    assert!((0x68..0x78).contains(&clothes) && hair == clothes, "{usual:x?}");
    assert!([wall, paint, car, plant, sky].iter().all(|v| v.abs_diff(0x40) <= 1), "{usual:x?}");
    // One kind alone.
    let mut how = Options { parts: [0.0; NEURAL_PARTS], ..DEFAULTS };
    for part in [NeuralPart::CarPaint, NeuralPart::Metal, NeuralPart::Smooth, NeuralPart::Rough, NeuralPart::InShadow, NeuralPart::InLight, NeuralPart::Near, NeuralPart::Far, NeuralPart::Darkening, NeuralPart::Brightening, NeuralPart::Color] {
        how.set(Neural::Part(part), 1.0);
    }
    let alone = laid(how);
    assert!(alone[4].abs_diff(0x40) <= 1 && [0, 1, 2, 3, 5, 6, 7].iter().all(|&n| alone[n] == 0x80), "{alone:x?}");
    // Nothing may be darkened, and half of all of it.
    how.set(Neural::Part(NeuralPart::Darkening), 0.0);
    assert_eq!(laid(how), [0x80; 8]);
    let half = laid(Options { strength: 0.5, ..DEFAULTS });
    assert!((0x60..0x70).contains(&half[3]), "{half:x?}");
    // Painted by kind, they all differ (skin red, clothes and hair not).
    let shown = laid(Options { show: true, ..DEFAULTS });
    assert!(shown[0] > shown[2] && shown[2] > shown[1] && shown[4] > shown[3], "{shown:x?}");
    assert_eq!(gpu.complaints(), Vec::<String>::new());
}

/// The library itself, from where a player's would be found.
#[test]
#[ignore = "needs a card and a driver that have it, and NVIDIA's files"]
fn the_library_works_on_a_picture() {
    let gpu = Gpu::get().expect("a card");
    let folders = folders();
    println!("NGX: {folders:?}, {:?}", super::super::dlss::prepare(&gpu.device, &folders));
    let &(ngx, able) = CORE.get().expect("the driver's part");
    let size = [1280, 720];
    // (Darner's file, past NGX: its whole path.)
    let direct = std::env::var_os("HUSTLER_NR_DIRECT").map(|file| neural_direct::get(&gpu.device, Some(file.into())).expect("the library itself"));
    let mut feature = Err(String::new());
    gpu.run(|l| feature = Feature::new(ngx, direct, l, size));
    let feature = feature.map_err(|said| why_not(able, ngx, &said)).expect("the model");
    let [picture, out] = [(); 2].map(|()| written(&gpu.device, size, PROXY).unwrap());
    let depth = written(&gpu.device, size, DXGI_FORMAT_R32_FLOAT).unwrap();
    let vectors = written(&gpu.device, size, DXGI_FORMAT_R16G16_FLOAT).unwrap();
    let said = Said { render: size, vectors_size: size, vectors_scale: [1.0; 2], jitter: [0.0; 2], reset: true, planes: [0.1, 1000.0], fov: 1.0, inverted: true, vectors_jittered: false };
    let inputs = Inputs { copies: Arc::new(Copies { depth, vectors, of: Default::default() }), said, kinds: None };
    let mut done = Err(String::new());
    // SAFETY: an open list; all live until it has run.
    gpu.run(|l| unsafe {
        turn(l, &[&out], Lie::Home, Lie::Written);
        done = feature.evaluate(l, &picture, &out, size, &inputs, &DEFAULTS, true);
        turn(l, &[&out], Lie::Written, Lie::Home);
    });
    done.expect("a picture");
}

/// Darner's file called past NGX, picture after picture for `HUSTLER_NR_SECONDS` (120): without Streamline Darner's own renderer lost the card's device
/// with it within half a minute. `HUSTLER_NR_DIRECT`: the file.
#[test]
#[ignore = "needs a card that has it, Darner's file, and minutes of the card"]
fn darner_s_file_holds_for_a_while() {
    let gpu = Gpu::get().expect("a card");
    println!("NGX: {:?}", super::super::dlss::prepare(&gpu.device, &folders()));
    let &(ngx, _) = CORE.get().expect("the driver's part");
    let file = std::env::var_os("HUSTLER_NR_DIRECT").expect("the file");
    let direct = neural_direct::get(&gpu.device, Some(file.into())).expect("the library itself");
    let of = |name: &str, or: u64| std::env::var(name).ok().and_then(|v| v.parse().ok()).unwrap_or(or);
    let (size, work, seconds) = ([2560u32, 1440], of("HUSTLER_NR_WORK", 1440) as u32, of("HUSTLER_NR_SECONDS", 120));
    let work = [work * 16 / 9, work];
    let mut feature = Err(String::new());
    gpu.run(|l| feature = Feature::new(ngx, Some(direct), l, work));
    let feature = feature.expect("the model");
    println!("made at {work:?} for {size:?}");
    let pictures: Vec<_> = (0..6u32)
        .map(|n| filled(&gpu, work, PROXY, |x, y| ((x + 24 * n) * 5 & 255) | ((y * 3 + 11 * n) & 255) << 8 | (((x + 24 * n) / 64 + y / 64) % 2 * 200) << 16 | 0xff00_0000))
        .collect();
    let out = written(&gpu.device, work, PROXY).unwrap();
    let depth = written(&gpu.device, work, DXGI_FORMAT_R32_FLOAT).unwrap();
    let vectors = written(&gpu.device, work, DXGI_FORMAT_R16G16_FLOAT).unwrap();
    let said = Said { render: work, vectors_size: work, vectors_scale: [1.0; 2], jitter: [0.0; 2], reset: true, planes: [0.1, 1000.0], fov: 1.0, inverted: true, vectors_jittered: false };
    let mut inputs = Inputs { copies: Arc::new(Copies { depth, vectors, of: Default::default() }), said, kinds: None };
    let mut shown = std::env::var_os("HUSTLER_NR_WINDOW").map(|_| Shown::new(&gpu, work));
    let begun = Instant::now();
    let mut n = 0;
    while begun.elapsed().as_secs() < seconds {
        let mut done = Err(String::new());
        let mut record = |l: &ID3D12GraphicsCommandList7| unsafe {
            turn(l, &[&out], Lie::Home, Lie::Written);
            done = feature.evaluate(l, &pictures[n % pictures.len()], &out, work, &inputs, &DEFAULTS, n == 0);
            turn(l, &[&out], Lie::Written, Lie::Home);
        };
        match &mut shown {
            Some(shown) => shown.picture(&gpu, &out, record),
            // (An open list; all live until it has run.)
            None => gpu.run(&mut record),
        }
        done.unwrap_or_else(|e| panic!("picture {n}, after {:?}: {e}", begun.elapsed()));
        // SAFETY: a plain question.
        unsafe { gpu.device.GetDeviceRemovedReason() }.unwrap_or_else(|e| panic!("the device is lost at picture {n}, after {:?}: {e}", begun.elapsed()));
        inputs.said.reset = false;
        n += 1;
    }
    if let Some(shown) = &mut shown {
        shown.end();
    }
    let (before, after) = (read(&gpu, &pictures[(n - 1) % pictures.len()], work), read(&gpu, &out, work));
    println!("{n} pictures in {:?}; the last is changed by up to {} of 255", begun.elapsed(), apart(&before, &after, 8));
    assert!(after.iter().any(|&t| t & 0xff_ffff != 0), "the picture is black");
}

/// A window that shows each picture, with three on their way at once, as the game's has them.
struct Shown {
    swap: IDXGISwapChain3,
    fence: ID3D12Fence,
    frames: Vec<(ID3D12CommandAllocator, ID3D12GraphicsCommandList7, u64)>,
    n: u64,
}

impl Shown {
    fn new(gpu: &Gpu, [width, height]: [u32; 2]) -> Shown {
        use windows::Win32::UI::WindowsAndMessaging::{CreateWindowExW, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_POPUP, WS_VISIBLE};
        use windows::Win32::Graphics::Dxgi::*;
        // SAFETY: plain creations, for a window of ours.
        unsafe {
            let class = windows::core::w!("STATIC");
            let window = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW, class, class, WS_POPUP | WS_VISIBLE, 40, 40, 640, 360, None, None, None, None).expect("a window");
            let factory: IDXGIFactory5 = CreateDXGIFactory2(DXGI_CREATE_FACTORY_FLAGS(0)).expect("DXGI");
            let desc = DXGI_SWAP_CHAIN_DESC1 {
                Width: width,
                Height: height,
                Format: PROXY,
                SampleDesc: DXGI_SAMPLE_DESC { Count: 1, Quality: 0 },
                BufferUsage: DXGI_USAGE_RENDER_TARGET_OUTPUT,
                BufferCount: 3,
                SwapEffect: DXGI_SWAP_EFFECT_FLIP_DISCARD,
                Flags: DXGI_SWAP_CHAIN_FLAG_ALLOW_TEARING.0 as u32,
                ..Default::default()
            };
            let swap = factory.CreateSwapChainForHwnd(&gpu.queue, window, &desc, None, None).expect("its buffers").cast().expect("its buffers");
            let frame = |_| {
                let of: ID3D12CommandAllocator = gpu.device.CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT).expect("an allocator");
                let list: ID3D12GraphicsCommandList7 = gpu.device.CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, &of, None).expect("a list");
                list.Close().expect("a list closes");
                (of, list, 0)
            };
            Shown { swap, fence: gpu.device.CreateFence(0, D3D12_FENCE_FLAG_NONE).expect("a fence"), frames: (0..3).map(frame).collect(), n: 0 }
        }
    }

    fn picture(&mut self, gpu: &Gpu, out: &ID3D12Resource, record: impl FnOnce(&ID3D12GraphicsCommandList7)) {
        use windows::Win32::Graphics::Dxgi::DXGI_PRESENT_ALLOW_TEARING;
        let at = (self.n % 3) as usize;
        self.n += 1;
        let (of, list, last) = &mut self.frames[at];
        // SAFETY: the list has run before it is written anew; the window's buffer goes back to how a present wants it.
        unsafe {
            self.fence.SetEventOnCompletion(*last, Default::default()).expect("a wait");
            of.Reset().expect("the allocator");
            list.Reset(&*of, None).expect("the list");
            record(list);
            let buffer: ID3D12Resource = self.swap.GetBuffer(self.swap.GetCurrentBackBufferIndex()).expect("a buffer");
            let change = |before, after| {
                let change = D3D12_RESOURCE_TRANSITION_BARRIER { pResource: std::mem::transmute_copy(&buffer), Subresource: 0, StateBefore: before, StateAfter: after };
                list.ResourceBarrier(&[D3D12_RESOURCE_BARRIER { Type: D3D12_RESOURCE_BARRIER_TYPE_TRANSITION, Anonymous: D3D12_RESOURCE_BARRIER_0 { Transition: std::mem::ManuallyDrop::new(change) }, ..Default::default() }]);
            };
            change(D3D12_RESOURCE_STATE_PRESENT, D3D12_RESOURCE_STATE_COPY_DEST);
            let whole = |r: &ID3D12Resource| D3D12_TEXTURE_COPY_LOCATION { pResource: std::mem::transmute_copy(r), Type: D3D12_TEXTURE_COPY_TYPE_SUBRESOURCE_INDEX, Anonymous: D3D12_TEXTURE_COPY_LOCATION_0 { SubresourceIndex: 0 } };
            list.CopyTextureRegion(&whole(&buffer), 0, 0, 0, &whole(out), None);
            change(D3D12_RESOURCE_STATE_COPY_DEST, D3D12_RESOURCE_STATE_PRESENT);
            list.Close().expect("the list closes");
            gpu.queue.ExecuteCommandLists(&[Some(list.cast().expect("a list"))]);
            self.swap.Present(0, DXGI_PRESENT_ALLOW_TEARING).ok().expect("a present");
            gpu.queue.Signal(&self.fence, self.n).expect("a signal");
            *last = self.n;
        }
    }

    fn end(&mut self) {
        // SAFETY: a plain wait.
        unsafe { self.fence.SetEventOnCompletion(self.n, Default::default()) }.expect("a wait");
    }
}
