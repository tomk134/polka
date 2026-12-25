use super::super::super::generate::{self, Copies, Said};
use super::super::super::testgpu::{Gpu, committed};
use super::super::ConsumedInput;
use super::super::tests::test_view;
use super::*;

const AT: [f64; 3] = [4200.0, -3000.0, 23.0];

/// Where a point of the world is in a picture 1 wide and 1 high.
fn seen(view: &View, point: [f64; 3]) -> [f64; 2] {
    let by = |v: [f64; 4], m: &[[f64; 4]; 4]| -> [f64; 4] { std::array::from_fn(|c| (0..4).map(|r| v[r] * m[r][c]).sum()) };
    let clip = by(by([point[0], point[1], point[2], 1.0], &view.from_world), &view.to_clip);
    [0.5 + 0.5 * clip[0] / clip[3], 0.5 - 0.5 * clip[1] / clip[3]]
}

/// A point of the world by where it is before the camera of [`test_view`]: so far to the right, up and ahead.
fn before_it(right: f64, up: f64, ahead: f64) -> [f64; 3] {
    [AT[0] + right, AT[1] + ahead, AT[2] + up]
}

#[test]
fn a_turn_to_the_right_takes_the_picture_to_the_left() {
    let view = test_view(AT, 0.0, 0.0);
    let yaw = 1f64.to_radians();
    // Half the width is the tangent of half the angle of view, which is 1 here.
    assert!((shift(&view, yaw) + 0.5 * yaw.tan()).abs() < 1e-6, "{}", shift(&view, yaw));
    assert!((shift(&view, -yaw) - 0.5 * yaw.tan()).abs() < 1e-6);
    assert_eq!(shift(&view, 0.0), 0.0);
    // What was ahead is where the turned camera sees it.
    let ahead = before_it(0.0, 0.0, 50.0);
    let slid = slid_view(&view, shift(&view, yaw));
    assert!((seen(&slid, ahead)[0] - seen(&test_view(AT, yaw, 0.0), ahead)[0]).abs() < 1e-5);
}

#[test]
fn a_slide_moves_everything_sideways_by_as_much_and_nothing_up_or_down() {
    let view = test_view(AT, 0.3, -0.2);
    let slid = slid_view(&view, 0.0125);
    for (x, y, z) in [(0.0, 0.0, 5.0), (-3.0, 1.0, 9.0), (40.0, -12.0, 200.0)] {
        let (was, is) = (seen(&view, before_it(x + 0.3 * z, y - 0.2 * z, z)), seen(&slid, before_it(x + 0.3 * z, y - 0.2 * z, z)));
        assert!((is[0] - was[0] - 0.0125).abs() < 1e-6 && (is[1] - was[1]).abs() < 1e-6, "{was:?} {is:?}");
    }
    // Its way back is that of its way there.
    let product: [[f64; 4]; 4] = std::array::from_fn(|i| std::array::from_fn(|j| (0..4).map(|k| slid.to_clip[i][k] * slid.from_clip[k][j]).sum()));
    let one: [[f64; 4]; 4] = std::array::from_fn(|i| std::array::from_fn(|j| (0..4).map(|k| view.to_clip[i][k] * view.from_clip[k][j]).sum()));
    assert!((0..16).all(|n| (product[n / 4][n % 4] - one[n / 4][n % 4]).abs() < 1e-6), "{product:?} {one:?}");
    assert_eq!((slid.to_world, slid.fov, slid.aspect), (view.to_world, view.fov, view.aspect));
}

#[test]
fn a_slide_is_whole_pixels_and_holds_through_small_changes() {
    assert_eq!(whole_pixels(12.4, 0, 96), 12);
    // A steady turn, foretold a little more and a little less.
    for wish in [12.4, 11.6, 12.74, 11.26] {
        assert_eq!(whole_pixels(wish, 12, 96), 12, "{wish}");
    }
    assert_eq!(whole_pixels(12.76, 12, 96), 13);
    assert_eq!(whole_pixels(-12.76, -12, 96), -13);
    assert_eq!(whole_pixels(0.6, 0, 96), 0);
    assert_eq!(whole_pixels(0.8, 0, 96), 1);
    assert_eq!((whole_pixels(500.0, 0, 96), whole_pixels(-500.0, 0, 96)), (96, -96));
    assert_eq!((most(2560), most(3840), most(1920)), (96, 144, 72));
}

#[test]
fn a_turn_too_small_to_see_and_a_picture_without_one_before_slide_nothing() {
    let (mut slide, view) = (Slide::default(), test_view(AT, 0.0, 0.0));
    let one = 1f64.to_radians();
    let steady = slide.next([2560, 1440], &view, one);
    assert_eq!(steady, (-0.5 * one.tan() * 2560.0).round() as i32);
    assert_eq!(slide.next([2560, 1440], &view, one * 1.01), steady, "it holds");
    assert_eq!(slide.next([2560, 1440], &view, 0.0), 0, "a cut, or the camera stands");
    assert_eq!(slide.next([2560, 1440], &view, 0.019f64.to_radians()), 0);
}

/// The movement the engine writes for a point that stands still in the world, in its own unit: `scale` of them are pixels, from where the point is to
/// where it was.
fn written(earlier: &View, now: &View, point: [f64; 3], wide: f64, scale: f32) -> f64 {
    (seen(earlier, point)[0] - seen(now, point)[0]) * wide / f64::from(scale)
}

#[test]
fn movements_lead_from_where_a_point_is_shown_to_where_it_was_shown() {
    // The engine's movements are parts of the picture towards where a point is going (its scale is less than nought), or pixels.
    for scale in [-2560.0, 2560.0, 1.0, -1.0, 0.0f32] {
        let unit = if scale == 0.0 { 1.0 } else { scale };
        let (earlier, now) = (test_view(AT, 0.0, 0.0), test_view([AT[0] + 0.1, AT[1], AT[2]], 0.01, 0.0));
        for [slid, before] in [[0.0, 0.0], [-0.02, -0.02], [-0.02, 0.0], [0.0, -0.0125], [0.01, -0.005]] {
            let words = guide_words([2560, 1440], [slid, before], scale).unwrap();
            assert_eq!(words[..2], [2560, 1440]);
            let [is, was, moved, texels] = [2, 3, 4, 5].map(|i| f64::from(f32::from_bits(words[i])));
            assert!((is - slid * 2560.0).abs() < 1e-4 && (was - before * 2560.0).abs() < 1e-4 && texels == f64::from(unit));
            let point = before_it(2.0, 1.0, 30.0);
            let shown = [slid_view(&earlier, before), slid_view(&now, slid)];
            let told = written(&earlier, &now, point, 2560.0, unit) + moved;
            assert!((told - written(&shown[0], &shown[1], point, 2560.0, unit)).abs() * f64::from(unit.abs()) < 1e-2, "scale {scale}, {slid} after {before}");
            // The cameras DLSS is given say the same of a point that stands still.
            let m = shown[1].to(&shown[0]);
            let at = seen(&shown[1], point);
            let depth = {
                let clip = |c: usize| {
                    let eye: [f64; 4] = std::array::from_fn(|j| (0..3).map(|i| point[i] * shown[1].from_world[i][j]).sum::<f64>() + shown[1].from_world[3][j]);
                    (0..4).map(|r| eye[r] * shown[1].to_clip[r][c]).sum::<f64>()
                };
                clip(2) / clip(3)
            };
            let clip = [2.0 * at[0] - 1.0, 1.0 - 2.0 * at[1], depth, 1.0];
            let by = |c: usize| (0..4).map(|r| clip[r] * m[r][c]).sum::<f64>();
            let was_at = 0.5 + 0.5 * by(0) / by(3);
            assert!((at[0] * 2560.0 + told * f64::from(unit) - was_at * 2560.0).abs() < 0.05, "scale {scale}: {told} for {}", (was_at - at[0]) * 2560.0);
        }
    }
    assert_eq!(guide_words([2560, 1440], [0.0, 0.0], f32::NAN), None);
}

/// As the program has it.
fn held(x: f64, by: f64, wide: f64) -> f64 {
    let eased = |away: f64, over: f64| {
        let t = (1.0 - away / (0.05 * wide).max(8.0 * over)).clamp(0.0, 1.0);
        over * t * t * (3.0 - 2.0 * t)
    };
    eased(x, by.max(0.0)) - eased(wide - x, (-by).max(0.0))
}

#[test]
fn the_stretch_covers_the_strip_and_no_more_than_a_fifth_is_added_to_anything() {
    for by in [-96.0, -31.0, -1.0, 1.0, 17.0, 96.0] {
        let from = |x: f64| x - by + held(x, by, 2560.0);
        let places: Vec<_> = (0..2560).map(|x| from(f64::from(x) + 0.5)).collect();
        assert!(places.iter().all(|&p| (0.0..=2560.0).contains(&p)), "{by}: nothing from beyond the picture");
        assert!(places.windows(2).all(|two| two[1] - two[0] > 0.8 && two[1] - two[0] < 1.0 + 1e-9), "{by}");
        // Up to the last pixel at the side that is uncovered; at the other side what went out of the picture is gone.
        let (uncovered, other) = if by > 0.0 { (places[0], 2560.0 - places[2559]) } else { (2560.0 - places[2559], places[0]) };
        assert!(uncovered < 1.0 && (other - f64::abs(by) - 0.5).abs() < 1e-9, "{by}: {uncovered} {other}");
        let touched = (0..2560).filter(|&x| held(f64::from(x) + 0.5, by, 2560.0) != 0.0).count() as f64;
        assert!(touched <= (0.05f64 * 2560.0).max(8.0 * by.abs()), "{by}: {touched} columns are stretched");
    }
}

#[test]
fn trouble_is_left_alone_longer_each_time_and_ends() {
    let (mut trouble, size, start) = (Trouble::default(), [2560, 1440], Instant::now());
    assert!(trouble.over(size, start));
    let rests: Vec<_> = (0..7).map(|_| trouble.fails(start).as_secs()).collect();
    assert_eq!(rests, [5, 10, 20, 40, 60, 60, 60]);
    assert!(!trouble.over(size, start + Duration::from_secs(59)) && trouble.over(size, start + Duration::from_secs(60)));
    assert!(!trouble.refuses(size) && !trouble.refuses(size) && trouble.refuses(size));
    let later = start + Duration::from_secs(99);
    assert!(!trouble.over(size, later) && trouble.over([1920, 1080], later));
}

const SIZE: [u32; 2] = [640, 48];
const PITCH: u32 = 640 * 4;

struct Bench {
    gpu: Gpu,
    buffer: ID3D12Resource,
}

impl Bench {
    fn get() -> Option<Bench> {
        let gpu = Gpu::get()?;
        let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(PITCH * SIZE[1]), D3D12_RESOURCE_FLAG_NONE);
        Some(Bench { gpu, buffer })
    }

    fn texture(&self, format: DXGI_FORMAT, value: impl Fn(u32, u32) -> u32) -> ID3D12Resource {
        let made = generate::texture(&self.gpu.device, &generate::plain(SIZE, format, D3D12_RESOURCE_FLAG_NONE)).unwrap();
        let rows: Vec<u8> = (0..SIZE[1]).flat_map(|y| (0..SIZE[0]).map(move |x| (x, y))).flat_map(|(x, y)| value(x, y).to_le_bytes()).collect();
        self.gpu.write_buffer(&self.buffer, 0, &rows);
        self.gpu.copy_rows(&made, &self.buffer, format, SIZE, PITCH, true);
        made
    }

    fn read(&self, texture: &ID3D12Resource, format: DXGI_FORMAT) -> Vec<u32> {
        self.gpu.copy_rows(texture, &self.buffer, format, SIZE, PITCH, false);
        self.gpu.read_buffer(&self.buffer, 0, u64::from(PITCH * SIZE[1])).chunks(4).map(|b| u32::from_le_bytes(b.try_into().unwrap())).collect()
    }
}

/// The turn to the right (radians) that slides a picture of [`SIZE`] by so many pixels to the right.
fn turn_for(pixels: f64) -> f64 {
    (-2.0 * pixels / f64::from(SIZE[0])).atan()
}

#[test]
fn the_card_slides_the_picture_and_stretches_it_to_its_edge() {
    let Some(bench) = Bench::get() else { return };
    let format = DXGI_FORMAT_R10G10B10A2_UNORM;
    // Red says the column, green the row, blue is a pattern that shows whether anything was made anew.
    let value = |x: u32, y: u32| x | y << 10 | ((x * 7 + y * 13) % 5 * 200) << 20 | 3 << 30;
    let picture = bench.texture(format, value);
    let view = test_view(AT, 0.0, 0.0);
    let mut slide = Slide::default();
    for pixels in [9, -9, 1, -24] {
        slide.still();
        let mut done = Err("not run".into());
        let mut keeps = Keeps::new();
        let of = Picture { texture: &picture, size: SIZE, format };
        bench.gpu.run(|l| done = slide.shows(&bench.gpu.device, l, of, &view, turn_for(f64::from(pixels)), &mut keeps));
        let (by, shown) = done.unwrap();
        assert_eq!(by, pixels);
        let shown = bench.read(&shown.unwrap(), format);
        let wide = f64::from(SIZE[0]);
        for y in [0, 20, SIZE[1] - 1] {
            let at = |x: u32| shown[(y * SIZE[0] + x) as usize];
            for x in 0..SIZE[0] {
                let (place, off) = (f64::from(x) + 0.5, held(f64::from(x) + 0.5, f64::from(pixels), wide));
                assert_eq!(at(x) >> 10 & 1023, y, "{pixels}: nothing goes up or down");
                if off == 0.0 {
                    assert_eq!(at(x), value((x as i32 - pixels) as u32, y), "{pixels}: column {x} is the picture's own");
                } else {
                    let red = f64::from(at(x) & 1023) + 0.5;
                    assert!((red - (place - f64::from(pixels) + off)).abs() < 1.1, "{pixels}: column {x} shows {red}");
                }
            }
            let edge = if pixels > 0 { at(0) & 1023 } else { SIZE[0] - 1 - (at(SIZE[0] - 1) & 1023) };
            assert!(edge <= 1, "{pixels}: the edge shows column {edge} from it");
        }
        assert_eq!(bench.read(&picture, format)[..8], (0..8).map(|x| value(x, 0)).collect::<Vec<_>>(), "the engine's own is as it was");
    }
    let mut none = Ok((1, None));
    bench.gpu.run(|l| none = slide.shows(&bench.gpu.device, l, Picture { texture: &picture, size: SIZE, format }, &view, 0.0, &mut Keeps::new()));
    assert!(matches!(none, Ok((0, None))));
    let said = bench.gpu.complaints();
    assert!(said.is_empty(), "{}", said.join(" | "));
}

fn half(bits: u32) -> f64 {
    let (sign, exponent, rest) = (if bits >> 15 & 1 == 1 { -1.0 } else { 1.0 }, (bits >> 10 & 31) as i32, f64::from(bits & 1023));
    sign * if exponent == 0 { rest * 2f64.powi(-24) } else { (1.0 + rest / 1024.0) * 2f64.powi(exponent - 15) }
}

#[test]
fn what_dlss_is_told_goes_along_with_the_picture() {
    let Some(bench) = Bench::get() else { return };
    let format = DXGI_FORMAT_R10G10B10A2_UNORM;
    let picture = bench.texture(format, |x, y| x | y << 10 | 3 << 30);
    // The depth says the column; everything moved by 4 pixels to the left (0.5 is 0x3800, as a half), and the engine writes that as a part of 8 pixels.
    let depth = bench.texture(DXGI_FORMAT_R32_FLOAT, |x, _| (x as f32).to_bits());
    let vectors = bench.texture(DXGI_FORMAT_R16G16_FLOAT, |_, _| 0x3800 | 0x3c00 << 16);
    let said = Said { render: SIZE, vectors_size: SIZE, vectors_scale: [8.0, 8.0], ..generate::tests::SAID_SMALL };
    let view = test_view(AT, 0.0, 0.0);
    let inputs = Inputs { copies: Arc::new(Copies::for_tests(depth, vectors)), said, view: Some(view), consumed: ConsumedInput::default() };
    let mut slide = Slide::default();
    let mut earlier = 0;
    for (pixels, reset) in [(0, true), (9, false), (9, false), (-12, false), (0, false)] {
        let mut done = Err("not run".into());
        let mut keeps = Keeps::new();
        let of = Picture { texture: &picture, size: SIZE, format };
        let shown = bench.read(&picture, format);
        bench.gpu.run(|l| done = slide.before_generated(&bench.gpu.device, l, of, &inputs, &view, reset, turn_for(f64::from(pixels)), &mut keeps));
        let (by, told) = done.unwrap();
        assert_eq!(by, pixels);
        assert!(told.field.is_none() && told.reads().count() == 2);
        assert!((shift_of(&view, &told.view) - f64::from(pixels) / f64::from(SIZE[0])).abs() < 1e-9);
        let [depth, vectors] = told.guides.as_ref().unwrap();
        let (depth, vectors) = (bench.read(depth, DXGI_FORMAT_R32_FLOAT), bench.read(vectors, DXGI_FORMAT_R16G16_FLOAT));
        let wide = f64::from(SIZE[0]);
        let row = 20 * SIZE[0] as usize;
        for x in 0..SIZE[0] as usize {
            let place = x as f64 + 0.5;
            let from = place - f64::from(pixels) + held(place, f64::from(pixels), wide);
            assert_eq!(f64::from(f32::from_bits(depth[row + x])), (from + 1e-6).floor().clamp(0.0, wide - 1.0), "{pixels}: the depth of column {x}");
            // Where the point was shown in the frame before: that one's own place, taken back through its stretch.
            let was = from + 4.0;
            let shown_then = place + half(vectors[row + x] & 0xffff) * 8.0;
            assert!((shown_then - f64::from(earlier) + held(shown_then, f64::from(earlier), wide) - was).abs() < 0.06, "{pixels} after {earlier}: column {x}");
            assert_eq!(vectors[row + x] >> 16, 0x3c00, "nothing changes up and down");
        }
        // The picture itself, in its place: one that did not slide is as it was.
        let now = bench.read(&picture, format);
        assert_eq!(now == shown, pixels == 0);
        assert_eq!(now[row + 320], shown[(row as i32 + 320 - pixels) as usize]);
        earlier = pixels;
    }
    let said = bench.gpu.complaints();
    assert!(said.is_empty(), "{}", said.join(" | "));
}

/// How far `slid` stands to the right of `view`, whose picture is 1 wide.
fn shift_of(view: &View, slid: &View) -> f64 {
    0.5 * (slid.to_clip[2][0] - view.to_clip[2][0]) / view.to_clip[2][3]
}

/// What NVIDIA's library makes between two slid pictures of a world that stands still is that world half way between the two slides. Only with
/// `HUSTLER_DLSSG=1` and `DARNER_DLSS_PATH` naming a folder with its model (the library stays for the whole process).
#[test]
fn dlss_puts_what_it_makes_half_way_between_two_slides() {
    use super::super::super::dlssg::{Feature, For, Work};
    use super::super::super::{dlss, nvidia_files};
    if std::env::var("HUSTLER_DLSSG").as_deref() != Ok("1") {
        return;
    }
    const SIZE: [u32; 2] = [1280, 720];
    const PITCH: u32 = 1280 * 4;
    let gpu = Gpu::get().unwrap();
    println!("{:?}", dlss::prepare(&gpu.device, &nvidia_files::folders()));
    let format = DXGI_FORMAT_R10G10B10A2_UNORM;
    let buffer = committed(&gpu.device, D3D12_HEAP_TYPE_DEFAULT, u64::from(PITCH * SIZE[1]), D3D12_RESOURCE_FLAG_NONE);
    // Poles of several widths before broad waves, whatever the row.
    let scene = |x: i32, y: i32| -> f64 {
        let (x, y) = (f64::from(x), f64::from(y));
        let waves = 500.0 + 180.0 * (x / 37.0).sin() + 120.0 * (y / 23.0 + x / 91.0).cos();
        if (x.rem_euclid(97.0)) < 5.0 || (x.rem_euclid(211.0)) < 14.0 { 40.0 } else { waves }
    };
    let drawn: Vec<u8> = (0..SIZE[1] as i32).flat_map(|y| (0..SIZE[0] as i32).map(move |x| (x, y))).flat_map(|(x, y)| (scene(x, y) as u32 * 0x10_0401 | 3 << 30).to_le_bytes()).collect();
    let fill = |to: &ID3D12Resource, format, rows: &[u8]| {
        gpu.write_buffer(&buffer, 0, rows);
        gpu.copy_rows(to, &buffer, format, SIZE, PITCH, true);
    };
    let plain = |format, flags| generate::texture(&gpu.device, &generate::plain(SIZE, format, flags)).unwrap();
    let (depth, vectors) = (plain(DXGI_FORMAT_R32_FLOAT, D3D12_RESOURCE_FLAG_NONE), plain(DXGI_FORMAT_R16G16_FLOAT, D3D12_RESOURCE_FLAG_NONE));
    fill(&depth, DXGI_FORMAT_R32_FLOAT, &0.01f32.to_le_bytes().repeat(1280 * 720));
    fill(&vectors, DXGI_FORMAT_R16G16_FLOAT, &[0; 4].repeat(1280 * 720));
    let picture = plain(format, D3D12_RESOURCE_FLAG_NONE);
    let made = [plain(format, D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS)];
    let view = test_view(AT, 0.0, 0.0);
    // (The engine's own scale: its movements are parts of the picture, the other way round.)
    let said = Said { render: SIZE, vectors_size: SIZE, vectors_scale: [-1280.0, -720.0], ..generate::tests::SAID_SMALL };
    let inputs = Inputs { copies: Arc::new(Copies::for_tests(depth, vectors)), said, view: Some(view), consumed: ConsumedInput::default() };
    let turn_for = |pixels: i32| (-2.0 * f64::from(pixels) / 1280.0).atan();
    // How far what was made is from the scene slid by `pixels`, in the middle of the picture.
    let off = |pixels: i32| {
        gpu.copy_rows(&made[0], &buffer, format, SIZE, PITCH, false);
        let rows = gpu.read_buffer(&buffer, 0, u64::from(PITCH * SIZE[1]));
        move |by: i32| -> f64 {
            let of = |x: i32, y: i32| {
                let at = (y * 1280 + x) as usize * 4;
                f64::from(u32::from_le_bytes(rows[at..at + 4].try_into().unwrap()) & 1023)
            };
            (60..660).step_by(7).flat_map(|y| (300..980).map(move |x| (x, y))).map(|(x, y)| (of(x, y) - scene(x - pixels - by, y)).abs()).sum::<f64>() / (680.0 * 86.0)
        }
    };
    for told_of_it in [true, false] {
        let mut feature = None;
        let made_for = For { size: SIZE, format, render: SIZE };
        gpu.run(|l| feature = Some(Feature::new(l, made_for).unwrap()));
        let feature = feature.unwrap();
        let (mut slide, mut earlier) = (Slide::default(), None);
        let slides = [0, 24, 48, 20, -12, -40, -8, 30];
        for (n, two) in std::iter::once([0, 0]).chain(slides.windows(2).map(|two| [two[0], two[1]])).enumerate() {
            fill(&picture, format, &drawn);
            let mut keeps = Keeps::new();
            let mut done = Ok(());
            let reset = earlier.is_none();
            gpu.run(|l| {
                let of = Picture { texture: &picture, size: SIZE, format };
                let (by, told) = slide.before_generated(&gpu.device, l, of, &inputs, &view, reset, turn_for(two[1]), &mut keeps).unwrap();
                assert_eq!(by, two[1]);
                let field = told_of_it.then_some(&told);
                let reads: Vec<_> = [&picture, &inputs.copies.depth, &inputs.copies.vectors].into_iter().chain(told.reads()).collect();
                let before = earlier.as_ref().unwrap_or(&view);
                let work = Work { feature: &feature, picture: &picture, into: &made, inputs: &inputs, view: &view, earlier: before, reset, bright: false, field };
                // SAFETY: an open list; all textures are at home and stay.
                unsafe {
                    turn(l, &reads, Lie::Home, Lie::Read);
                    turn(l, &[&made[0]], Lie::Home, Lie::Written);
                    done = work.record(l);
                    turn(l, &[&made[0]], Lie::Written, Lie::Home);
                    turn(l, &reads, Lie::Read, Lie::Home);
                }
                earlier = Some(if told_of_it { told.view } else { view });
                keeps.push(Box::new(told.guides));
            });
            done.unwrap();
            if n == 0 {
                continue;
            }
            let middle = (two[0] + two[1]) / 2;
            let from = off(middle);
            let best = (-40..=40).min_by(|&a, &b| from(a).total_cmp(&from(b))).unwrap();
            println!("told: {told_of_it}, from {} to {}: {:.1} off half way, best {best} pixels beside that ({:.1})", two[0], two[1], from(0), from(best));
            if told_of_it {
                assert!(best.abs() <= 1, "from {} to {}: {best} pixels beside the middle", two[0], two[1]);
            }
        }
    }
}
