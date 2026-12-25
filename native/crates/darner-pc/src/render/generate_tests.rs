use super::*;

fn ms(n: u64) -> Duration {
    Duration::from_millis(n)
}

/// One that was shown: when (milliseconds), of which frame, which.
type Seen = (f64, usize, One);

/// What a card shows that is through with a frame `took` milliseconds after the one before, each with `each` generated ones: all that was shown, and how
/// many were left out. Every present holds the thread for `present` milliseconds.
fn shows(took: &[u64], each: u32, present: f64) -> (Vec<Seen>, u64) {
    let start = Instant::now();
    let mut pace = Pace::default();
    let mut ends = vec![1000.0];
    took.iter().for_each(|&t| ends.push(ends[ends.len() - 1] + t as f64));
    let (mut now, mut seen, mut given) = (990.0, Vec::new(), 0);
    while now < ends[ends.len() - 1] + 500.0 {
        // (The engine gives a frame to the card some time before that is through with it.)
        while given < ends.len() && ends[given] - 9.0 <= now {
            pace.frame(given, given as u64 + 1, each, each + 1);
            given += 1;
        }
        let at = start + Duration::from_secs_f64(now / 1000.0);
        pace.made(ends.iter().filter(|&&end| end <= now).count() as u64, at);
        now += 0.05;
        if let Next::Show { of, one, last } = pace.next(at) {
            assert_eq!(last, one == One::Real);
            seen.push((now, of, one));
            now += present;
        }
    }
    assert_eq!((pace.len(), pace.next(start + Duration::from_secs(1000))), (0, Next::Nothing));
    (seen, pace.left_out())
}

/// The shortest and the longest time from one of these to the next.
fn gaps(seen: &[Seen]) -> (f64, f64) {
    seen.windows(2).map(|w| w[1].0 - w[0].0).fold((f64::MAX, 0.0), |(least, most), gap| (gap.min(least), gap.max(most)))
}

/// Those of the frames from the `from`th on.
fn since(seen: &[Seen], from: usize) -> &[Seen] {
    &seen[seen.iter().position(|s| s.1 >= from).unwrap()..]
}

/// How long the frames from the `from`th on waited, in the middle, from when the card was through with them.
fn waited(seen: &[Seen], took: &[u64], from: usize) -> f64 {
    let end = |frame: usize| 1000.0 + took[..frame].iter().sum::<u64>() as f64;
    let firsts: Vec<_> = seen.iter().filter(|s| s.1 >= from && s.2 != One::Real).filter(|s| s.2 == One::Generated(0)).map(|s| s.0 - end(s.1)).collect();
    firsts.iter().sum::<f64>() / firsts.len() as f64
}

#[test]
fn a_frame_s_pictures_come_at_even_steps_and_its_own_last() {
    for each in 1..=3 {
        let (seen, left_out) = shows(&[24; 40], each, 0.0);
        assert_eq!((seen.len(), left_out), (41 * (each as usize + 1), 0));
        let order: Vec<_> = (0..each as usize).map(One::Generated).chain([One::Real]).collect();
        assert!(seen.chunks(order.len()).enumerate().all(|(n, frame)| frame.iter().map(|s| (s.1, s.2)).eq(order.iter().map(|&one| (n, one)))));
        let (least, most) = gaps(since(&seen, 10));
        let step = 24.0 / f64::from(each + 1);
        assert!(least > step - 0.4 && most < step + 0.4, "{each}: {least} to {most}");
        assert!(waited(&seen, &[24; 40], 10) < 1.5);
    }
}

#[test]
fn frames_that_are_long_and_short_in_turn_are_shown_evenly_and_whole() {
    // (As the log of 12-24 has them: 17 and 55 ms. The steps are those of the 36 ms a frame takes in the middle.)
    for (short, long) in [(17, 55), (13, 55), (10, 57), (28, 42)] {
        let took: Vec<_> = (0..80).map(|i| if i % 2 == 0 { long } else { short }).collect();
        let (seen, left_out) = shows(&took, 3, 0.0);
        assert_eq!((seen.len(), left_out), (81 * 4, 0), "{short} and {long}");
        let every = (short + long) as f64 / 2.0;
        let (least, most) = gaps(since(&seen, 16));
        assert!(least > every / 4.0 - 1.5 && most < every / 4.0 + 2.5, "{short} and {long}: {least} to {most}");
        let waited = waited(&seen, &took, 16);
        assert!(waited < every / 3.0 + 1.0, "{short} and {long}: {waited}");
    }
    // Two short ones to a long one is no reason to leave any out either.
    let took: Vec<_> = (0..90).map(|i| [17, 17, 55][i % 3]).collect();
    let (seen, left_out) = shows(&took, 3, 0.0);
    assert_eq!((seen.len(), left_out), (91 * 4, 0));
    let (least, most) = gaps(since(&seen, 16));
    assert!(least > 4.0 && most < 20.0, "{least} to {most}");
}

#[test]
fn a_hitch_is_one_gap_and_changes_nothing_behind_it() {
    let mut took = [30; 60];
    took[30] = 200;
    let (seen, left_out) = shows(&took, 3, 0.0);
    assert_eq!((seen.len(), left_out), (61 * 4, 0));
    let behind = since(&seen, 31);
    let (least, most) = gaps(behind);
    assert!(least > 7.0 && most < 8.5, "{least} to {most}");
    assert!(waited(&seen, &took, 31) < 2.5, "and nobody waits because of it");
    // Frames that were held up and come all at once are shown one after the other, and it is soon over.
    let mut took = [30; 60];
    (took[30], took[31], took[32]) = (200, 1, 1);
    let (seen, left_out) = shows(&took, 3, 0.0);
    assert!(left_out <= 6, "{left_out}");
    assert!(seen.iter().filter(|s| s.2 == One::Real).count() == 61, "the engine's own are all there");
    assert!(waited(&seen, &took, 45) < 10.5, "{}", waited(&seen, &took, 45));
}

#[test]
fn faster_and_slower_frames_have_their_step_soon() {
    for (before, after) in [(33, 16), (16, 33), (40, 25)] {
        let took: Vec<_> = (0..80).map(|i| if i < 40 { before } else { after }).collect();
        let (seen, left_out) = shows(&took, 3, 0.0);
        assert!(left_out <= 4, "{before} to {after}: {left_out}");
        let (least, most) = gaps(since(&seen, 60));
        let step = after as f64 / 4.0;
        assert!(least > step * 0.8 && most < step * 1.2, "{before} to {after}: {least} to {most}");
        assert!(waited(&seen, &took, 60) < after as f64 / 3.0 + 0.5);
    }
}

#[test]
fn only_what_is_more_than_a_step_late_is_left_out_and_never_the_engine_s_own() {
    let now = Instant::now();
    let mut pace = Pace::default();
    pace.frame('a', 1, 3, 4);
    assert_eq!((pace.next(now), pace.unmade()), (Next::Made(1), Some(1)));
    pace.made(0, now);
    assert_eq!(pace.next(now), Next::Made(1), "the card is not through with it");
    pace.made(1, now);
    let step = Lately::UNKNOWN / 4;
    let shown = |k| Next::Show { of: 'a', one: One::Generated(k), last: false };
    assert_eq!(pace.next(now), shown(0));
    assert_eq!(pace.next(now), Next::At(now + step));
    // The present of the first took long: the second is late, but not by a step; the third has less than one to itself then.
    let late = now + step + step * 3 / 4;
    assert_eq!(pace.next(late), shown(1));
    assert_eq!(pace.next(late), Next::At(late + step * 3 / 4));
    // More than a step: it is left out. The engine's own is shown however late it is.
    assert_eq!(pace.next(now + ms(500)), Next::Show { of: 'a', one: One::Real, last: true });
    assert_eq!((pace.next(now + ms(500)), pace.left_out(), pace.left_out()), (Next::Nothing, 1, 0));
}

#[test]
fn slow_presents_cost_generated_ones_and_no_time() {
    // (The driver holds a window nobody looks at to thirty presents a second.)
    let took = [40; 60];
    let (seen, left_out) = shows(&took, 3, 33.0);
    assert_eq!(seen.iter().filter(|s| s.2 == One::Real).count(), 61);
    assert!(left_out > 100, "{left_out}");
    let (end, last) = (1000.0 + 40.0 * 60.0, seen[seen.len() - 1].0);
    assert!(last < end + 200.0, "{last} for {end}");
}

#[test]
fn a_plain_frame_waits_only_for_those_before_it_and_a_hurry_for_nobody() {
    let now = Instant::now();
    let mut pace = Pace::default();
    pace.plain('m', 1);
    let own = |of| Next::Show { of, one: One::Real, last: true };
    assert_eq!((pace.unmade(), pace.next(now)), (None, own('m')), "whether the card has made it or not");
    let now = now + ms(50);
    pace.frame('a', 2, 3, 4);
    pace.plain('b', 3);
    pace.made(2, now);
    assert!(matches!(pace.next(now), Next::Show { of: 'a', one: One::Generated(0), .. }));
    assert!(matches!(pace.next(now), Next::At(_)), "in turn");
    pace.frame('c', 4, 2, 4);
    pace.hurry();
    assert_eq!([pace.next(now), pace.next(now), pace.next(now), pace.next(now)], [own('a'), own('b'), own('c'), Next::Nothing]);
    assert_eq!(pace.left_out(), 2 + 2);
}

/// An engine whose frames take the card `takes` milliseconds, and which begins one when the card is through with the last but one; those from the tenth to
/// the twentieth are a menu's. How long the longest wait for room in the line was, the most time from one frame that was given to the next, and what
/// was shown.
fn a_menu_comes_and_goes(takes: f64, strict: bool) -> (f64, f64, Vec<Seen>) {
    const FRAMES: usize = 30;
    let start = Instant::now();
    let mut pace = Pace::default();
    let (mut now, mut n, mut wants, mut free) = (0.0, 0, None::<f64>, 0.0);
    let (mut ends, mut given, mut seen) = (Vec::<f64>::new(), Vec::<f64>::new(), Vec::new());
    let mut longest = 0.0f64;
    while seen.iter().filter(|s: &&Seen| s.2 == One::Real).count() < FRAMES {
        let at = start + Duration::from_secs_f64(now / 1000.0);
        let timed = !(10..20).contains(&n);
        // (The lists go to the card, and then the frame to the line.)
        if n < FRAMES && wants.is_none() && now >= free && (n < 2 || ends[n - 2] <= now) {
            ends.push(ends.last().copied().unwrap_or(0.0).max(now) + takes);
            wants = Some(now);
        }
        if let Some(since) = wants
            && !pace.is_full(timed, false, 4, strict)
        {
            if timed { pace.frame(n, n as u64 + 1, 3, 4) } else { pace.plain(n, n as u64 + 1) }
            longest = longest.max(now - since);
            given.push(now);
            (wants, free, n) = (None, now + 2.0, n + 1);
        }
        pace.made(ends.iter().filter(|&&end| end <= now).count() as u64, at);
        if let Next::Show { of, one, .. } = pace.next(at) {
            seen.push((now, of, one));
        }
        now += 0.05;
        assert!(now < 60_000.0);
    }
    (longest, given.windows(2).skip(4).map(|w| w[1] - w[0]).fold(0.0, f64::max), seen)
}

#[test]
fn a_menu_s_first_frame_holds_nobody_up() {
    for takes in [16.0, 37.0] {
        let (before, gap_before, _) = a_menu_comes_and_goes(takes, true);
        let (now, gap, seen) = a_menu_comes_and_goes(takes, false);
        println!("frames of {takes} ms: the longest wait {before:.1} ms, now {now:.1}; the longest from frame to frame {gap_before:.1}, now {gap:.1}");
        assert!(before > takes * 0.7 && now < 1.0, "{before} {now}");
        assert!(gap < takes * 1.1, "{gap}");
        // All are shown in their order, and so are the generated ones.
        assert!(seen.windows(2).all(|w| w[0].1 <= w[1].1));
        assert_eq!(seen.len(), 30 + 20 * 3);
    }
}

#[test]
fn what_a_frame_takes_is_the_mean_without_hitches() {
    let usual = |all: &[u64]| {
        let mut lately = Lately::default();
        all.iter().for_each(|&t| lately.one(ms(t)));
        lately.usual().as_secs_f64() * 1000.0
    };
    assert_eq!(usual(&[]), 33.0);
    assert_eq!(usual(&[20]), 20.0);
    assert_eq!(usual(&[17, 55, 17, 55, 17, 55, 17, 55]), 36.0);
    assert_eq!(usual(&[55, 17, 55, 17, 55, 17, 55, 17, 55]), 36.0, "and at the next frame");
    assert_eq!(usual(&[500, 500, 500, 500, 20, 20, 20, 20, 20, 20, 300, 900]), 20.0);
    assert!((usual(&[17, 17, 55, 17, 17, 55, 17, 17]) - 29.0).abs() < 7.0);
}

#[test]
fn a_failure_is_a_pause_and_only_many_in_a_row_are_the_end() {
    let start = Instant::now();
    let at = |s: u64| start + Duration::from_secs(s);
    let left = |r: &Rest, now: Instant| r.until.map(|u| (u - now).as_secs());
    let first = Rest::after(None, "no memory".into(), start);
    assert_eq!((left(&first, start), first.times), (Some(5), 1));
    let second = Rest::after(Some(first), "no memory".into(), at(6));
    assert_eq!((left(&second, at(6)), second.times), (Some(30), 2));
    // A good while later it is the first again.
    let later = Rest::after(Some(second), "no memory".into(), at(6 + 30 + 61));
    assert_eq!((left(&later, at(97)), later.times), (Some(5), 1));
    let mut rest = Some(later);
    for i in 0..10 {
        rest = Some(Rest::after(rest, "no memory".into(), at(100 + i * 31)));
    }
    assert_eq!(rest.map(|r| r.until), Some(None));
}

#[test]
fn what_is_asked_for_is_what_the_card_offers_at_the_most() {
    assert_eq!(allowed((3, Generator::Dlss), &Ok(1)), Ok(1));
    assert_eq!(allowed((2, Generator::Dlss), &Ok(3)), Ok(2));
    let none = Err("an old card".to_owned());
    assert_eq!(allowed((0, Generator::Dlss), &none), Ok(0));
    assert_eq!(allowed((1, Generator::Dlss), &none), none);
    assert!(allowed((1, Generator::Later("FSR")), &Ok(3)).is_err());
}

const SAID: Said =
    Said { render: [64, 32], vectors_size: [64, 32], vectors_scale: [1.0; 2], jitter: [0.0; 2], reset: false, planes: [900.0, 0.2], fov: 1.0, inverted: true, vectors_jittered: false };

#[test]
fn inputs_reach_the_present_after_their_list_and_keep_a_reset() {
    let Some(gpu) = crate::render::testgpu::Gpu::get() else { return };
    let one = || texture(&gpu.device, &plain([64, 32], DXGI_FORMAT_R16G16_FLOAT, D3D12_RESOURCE_FLAG_NONE)).unwrap();
    let copies = Arc::new(Copies { depth: one(), vectors: one(), of: [(64, 32, 34); 2] });
    let inputs = |x: f32, reset| Inputs { copies: copies.clone(), said: Said { reset, jitter: [x, 0.0], ..SAID }, view: None, consumed: Default::default() };
    let mut way = Way { pending: Vec::new(), ran: None };
    let x = |i: &Option<Inputs>| i.as_ref().map(|i| (i.said.jitter[0], i.said.reset));
    way.recorded(10, inputs(1.0, true));
    way.recorded(11, inputs(2.0, false));
    way.ran(9);
    assert_eq!(x(&way.ran), None, "another list");
    way.ran(10);
    assert_eq!(x(&way.ran), Some((1.0, true)));
    way.ran(11);
    assert_eq!(x(&way.ran.take()), Some((2.0, true)), "nobody showed the first");
    way.ran(11);
    assert_eq!(x(&way.ran), None);
    (0..50).for_each(|n| way.recorded(n, inputs(0.0, false)));
    assert_eq!(way.pending.len(), 8);
}

fn camera_at(at: [f32; 3], yaw: f32) -> Camera {
    let (s, c) = yaw.sin_cos();
    Camera { matrix: [[c, 0.0, -s, 0.0], [0.0, 1.0, 0.0, 0.0], [s, 0.0, c, 0.0], [at[0], at[1], at[2], 1.0]], near: 0.2, far: 900.0, degrees: 60.0, aspect: 1.5 }
}

/// For whoever turns a picture.
pub(in super::super) const SAID_SMALL: Said = Said { render: [640, 360], vectors_size: [640, 360], ..SAID };

/// For whoever tries the window with it.
pub(in super::super) const SAID_LARGE: Said = Said { render: [1280, 720], vectors_size: [1280, 720], ..SAID };

pub(in super::super) fn view_at(x: f32) -> View {
    View::of(&camera_at([x, 0.0, 0.0], 0.0), [900.0, 0.2], 60f32.to_radians(), true).unwrap()
}

#[test]
fn a_point_is_where_the_other_camera_sees_it() {
    let fov = 60f32.to_radians();
    let view = |at, yaw| View::of(&camera_at(at, yaw), [900.0, 0.2], fov, true).unwrap();
    let (a, b) = (view([10.0, 2.0, 5.0], 0.1), view([10.5, 2.0, 4.0], 0.15));
    let through = |p: [f64; 4], m: &M4| -> [f64; 4] { std::array::from_fn(|j| (0..4).map(|i| p[i] * m[i][j]).sum()) };
    let flat = |p: [f64; 4]| [p[0] / p[3], p[1] / p[3], p[2] / p[3]];
    let sees = |v: &View, p| flat(through(through(p, &v.from_world), &v.to_clip));
    let point = [12.0, 3.0, -20.0, 1.0];
    let (from, want) = (sees(&a, point), sees(&b, point));
    assert!(from[2] > 0.0 && from[2] < 1.0);
    let got = flat(through([from[0], from[1], from[2], 1.0], &a.to(&b)));
    assert!(got.iter().zip(want).all(|(g, w)| (g - w).abs() < 1e-5), "{got:?} {want:?}");
    // Not the upscaler's camera, or none at all.
    assert!(View::of(&camera_at([0.0; 3], 0.0), [900.0, 0.1], fov, true).is_none());
    assert!(View::of(&camera_at([0.0; 3], 0.0), [900.0, 0.2], fov * 1.1, true).is_none());
    assert!(View::of(&camera_at([f32::NAN; 3], 0.0), [900.0, 0.2], fov, true).is_none());
}
