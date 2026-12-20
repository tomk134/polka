//! The picture the menu's new look is painted into: shapes and text as
//! outlines, smoothed at their edges, on the processor.

use std::collections::HashMap;

use larp_game::typeface::{self, Typeface};

pub(super) type Rgb = (u8, u8, u8);

/// `rgb` at `a`, 0 to 1.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(super) struct Ink(pub(super) Rgb, pub(super) f32);

pub(super) fn mix(a: u8, b: u8, t: f32) -> u8 {
    (f32::from(a) + (f32::from(b) - f32::from(a)) * t).round().clamp(0.0, 255.0) as u8
}

/// How much of each pixel of a box is covered: every line adds the area to
/// its right, the sums along a row give the cover (as font-rs draws).
struct Cover {
    x: i32,
    y: i32,
    w: usize,
    h: usize,
    sums: Vec<f32>,
}

impl Cover {
    fn new(x: i32, y: i32, w: usize, h: usize) -> Cover {
        Cover { x, y, w, h, sums: vec![0.0; w * h + 4] }
    }

    /// A line between two points of the picture.
    fn line(&mut self, a: [f32; 2], b: [f32; 2]) {
        let a = [a[0] - self.x as f32, a[1] - self.y as f32];
        let b = [b[0] - self.x as f32, b[1] - self.y as f32];
        if a[1] == b[1] {
            return;
        }
        let (dir, a, b) = if a[1] < b[1] { (1.0, a, b) } else { (-1.0, b, a) };
        let slope = (b[0] - a[0]) / (b[1] - a[1]);
        let mut x = if a[1] < 0.0 { a[0] - a[1] * slope } else { a[0] };
        let right = self.w as f32;
        for row in a[1].max(0.0) as usize..self.h.min(b[1].max(0.0).ceil() as usize) {
            let dy = ((row + 1) as f32).min(b[1]) - (row as f32).max(a[1]);
            let next = x + slope * dy;
            let d = dir * dy;
            let (x0, x1) = if x < next { (x, next) } else { (next, x) };
            let (x0, x1) = (x0.clamp(0.0, right - 0.001), x1.clamp(0.0, right - 0.001));
            x = next;
            let line = &mut self.sums[row * self.w..];
            let first = x0.floor();
            let at = first as usize;
            let last = x1.ceil();
            if last <= first + 1.0 {
                let middle = 0.5 * (x0 + x1) - first;
                line[at] += d - d * middle;
                if at + 1 < self.w {
                    line[at + 1] += d * middle;
                }
                continue;
            }
            let s = 1.0 / (x1 - x0);
            let from = x0 - first;
            let a0 = 0.5 * s * (1.0 - from) * (1.0 - from);
            let to = x1 - last + 1.0;
            let am = 0.5 * s * to * to;
            line[at] += d * a0;
            let end = last as usize;
            if end == at + 2 {
                line[at + 1] += d * (1.0 - a0 - am);
            } else {
                let a1 = s * (1.5 - from);
                line[at + 1] += d * (a1 - a0);
                for n in at + 2..end - 1 {
                    line[n] += d * s;
                }
                let a2 = a1 + (end - at - 3) as f32 * s;
                line[end - 1] += d * (1.0 - a2 - am);
            }
            if end < self.w {
                line[end] += d * am;
            }
        }
    }

    /// Each covered pixel: where it is and how much of it.
    fn each(&self, mut put: impl FnMut(i32, i32, f32)) {
        for row in 0..self.h {
            let mut sum = 0.0;
            for (n, v) in self.sums[row * self.w..][..self.w].iter().enumerate() {
                sum += v;
                let cover = sum.abs().min(1.0);
                if cover > 0.004 {
                    put(self.x + n as i32, self.y + row as i32, cover);
                }
            }
        }
    }
}

/// A glyph drawn at a size: its box from the pen, and how covered it is.
struct Mask {
    x: i32,
    y: i32,
    w: usize,
    cover: Vec<u8>,
}

pub(super) struct Canvas {
    pub(super) w: i32,
    pub(super) h: i32,
    pub(super) px: Vec<[u8; 4]>,
    /// By face, size, part of a pixel (a quarter) and character.
    glyphs: HashMap<(usize, u32, u8, char), Mask>,
}

impl Canvas {
    pub(super) fn new(w: u32, h: u32, px: Vec<[u8; 4]>) -> Canvas {
        debug_assert_eq!(px.len(), (w * h) as usize);
        Canvas { w: w as i32, h: h as i32, px, glyphs: HashMap::new() }
    }

    /// `ink` over a pixel, which becomes as solid as that much of it.
    pub(super) fn put(&mut self, x: i32, y: i32, Ink((r, g, b), a): Ink, cover: f32) {
        if x < 0 || y < 0 || x >= self.w || y >= self.h {
            return;
        }
        let a = (a * cover).clamp(0.0, 1.0);
        let p = &mut self.px[(y * self.w + x) as usize];
        // Its colour counts for as much as the pixel was solid.
        let old = f32::from(p[3]) / 255.0;
        let solid = a + old * (1.0 - a);
        if solid <= 0.0 {
            return;
        }
        let t = a / solid;
        *p = [mix(p[0], r, t), mix(p[1], g, t), mix(p[2], b, t), (solid * 255.0).round() as u8];
    }

    /// A shape by its signed distance (negative inside) over its box, its ink
    /// by the place.
    pub(super) fn shape(&mut self, [x0, y0, x1, y1]: [f32; 4], ink: impl Fn(f32, f32) -> Ink, d: impl Fn(f32, f32) -> f32) {
        for y in (y0.floor() as i32 - 1).max(0)..(y1.ceil() as i32 + 1).min(self.h) {
            for x in (x0.floor() as i32 - 1).max(0)..(x1.ceil() as i32 + 1).min(self.w) {
                let (px, py) = (x as f32 + 0.5, y as f32 + 0.5);
                let cover = (0.5 - d(px, py)).clamp(0.0, 1.0);
                if cover > 0.0 {
                    self.put(x, y, ink(px, py), cover);
                }
            }
        }
    }

    /// A box with corners of radius `r`.
    pub(super) fn round(&mut self, [x0, y0, x1, y1]: [f32; 4], r: f32, ink: Ink) {
        self.shape([x0, y0, x1, y1], |_, _| ink, rounded([x0, y0, x1, y1], r));
    }

    /// The line `t` wide around the inside of such a box.
    pub(super) fn ring(&mut self, [x0, y0, x1, y1]: [f32; 4], r: f32, t: f32, ink: Ink) {
        let d = rounded([x0, y0, x1, y1], r);
        self.shape([x0, y0, x1, y1], |_, _| ink, |x, y| {
            let d = d(x, y);
            d.max(-d - t)
        });
    }

    pub(super) fn rect(&mut self, at: [f32; 4], ink: Ink) {
        self.round(at, 0.0, ink);
    }

    /// A line with round ends.
    pub(super) fn line(&mut self, [ax, ay]: [f32; 2], [bx, by]: [f32; 2], t: f32, ink: Ink) {
        let (dx, dy) = (bx - ax, by - ay);
        let len2 = (dx * dx + dy * dy).max(1e-6);
        let r = t / 2.0;
        self.shape([ax.min(bx) - r, ay.min(by) - r, ax.max(bx) + r, ay.max(by) + r], |_, _| ink, |x, y| {
            let s = (((x - ax) * dx + (y - ay) * dy) / len2).clamp(0.0, 1.0);
            ((x - ax - s * dx).powi(2) + (y - ay - s * dy).powi(2)).sqrt() - r
        });
    }

    /// The inside of a closed line of points.
    pub(super) fn filled(&mut self, points: &[[f32; 2]], ink: Ink) {
        let bound = |n: usize, f: fn(f32, f32) -> f32, from: f32| points.iter().map(|p| p[n]).fold(from, f);
        let x0 = bound(0, f32::min, f32::MAX).floor().max(0.0) as i32;
        let y0 = bound(1, f32::min, f32::MAX).floor().max(0.0) as i32;
        let x1 = (bound(0, f32::max, f32::MIN).ceil() as i32 + 1).min(self.w);
        let y1 = (bound(1, f32::max, f32::MIN).ceil() as i32 + 1).min(self.h);
        if x1 <= x0 || y1 <= y0 {
            return;
        }
        let mut cover = Cover::new(x0, y0, (x1 - x0) as usize, (y1 - y0) as usize);
        for (n, &a) in points.iter().enumerate() {
            cover.line(a, points[(n + 1) % points.len()]);
        }
        cover.each(|x, y, c| self.put(x, y, ink, c));
    }

    /// Text from `x`, its capitals `cap` high with their middle at `mid`.
    /// Returns where it ends.
    pub(super) fn text(&mut self, x: f32, mid: f32, cap: f32, face: &Typeface, text: &str, ink: Ink) -> f32 {
        self.text_by(x, mid, cap, face, text, |_| ink)
    }

    /// [`Canvas::text`] with the ink of each character by its number.
    pub(super) fn text_by(&mut self, x: f32, mid: f32, cap: f32, face: &Typeface, text: &str, ink: impl Fn(usize) -> Ink) -> f32 {
        let em = cap / face.capital() as f32;
        let base = (mid + cap / 2.0).round() as i32;
        let id = std::ptr::from_ref(face).addr();
        let mut n = 0;
        let wide = face.lay(text, |c, glyph, pen| {
            let quarters = ((x + pen as f32 * em) * 4.0).round() as i32;
            let (left, part) = (quarters.div_euclid(4), quarters.rem_euclid(4));
            let key = (id, em.to_bits(), part as u8, c);
            let made = self.glyphs.remove(&key).unwrap_or_else(|| mask(glyph, em, part as f32 / 4.0));
            for (i, &cover) in made.cover.iter().enumerate() {
                if cover > 0 {
                    let (cx, cy) = ((i % made.w) as i32, (i / made.w) as i32);
                    self.put(left + made.x + cx, base + made.y + cy, ink(n), f32::from(cover) / 255.0);
                }
            }
            self.glyphs.insert(key, made);
            n += 1;
        });
        x + wide as f32 * em
    }

    pub(super) fn text_right(&mut self, right: f32, mid: f32, cap: f32, face: &Typeface, text: &str, ink: Ink) -> f32 {
        let x = right - width(face, cap, text);
        self.text(x, mid, cap, face, text, ink);
        x
    }

    pub(super) fn text_middle(&mut self, x: f32, mid: f32, cap: f32, face: &Typeface, text: &str, ink: Ink) {
        self.text(x - width(face, cap, text) / 2.0, mid, cap, face, text, ink);
    }

    /// Text with a dark line around it, as over a picture.
    pub(super) fn outlined(&mut self, x: f32, mid: f32, cap: f32, face: &Typeface, text: &str, ink: Ink, (around, t): (Ink, f32)) {
        let t = t.max(1.0);
        for n in 0..8 {
            let (sin, cos) = (std::f32::consts::FRAC_PI_4 * n as f32).sin_cos();
            self.text(x + cos * t, mid + sin * t, cap, face, text, around);
        }
        self.text(x, mid, cap, face, text, ink);
    }
}

/// How far a point is outside such a box with corners of radius `r`.
pub(super) fn rounded([x0, y0, x1, y1]: [f32; 4], r: f32) -> impl Fn(f32, f32) -> f32 {
    let (cx, cy) = ((x0 + x1) / 2.0, (y0 + y1) / 2.0);
    let (hx, hy) = ((x1 - x0) / 2.0, (y1 - y0) / 2.0);
    let r = r.min(hx).min(hy);
    move |x, y| {
        let (qx, qy) = ((x - cx).abs() - hx + r, (y - cy).abs() - hy + r);
        qx.max(0.0).hypot(qy.max(0.0)) + qx.max(qy).min(0.0) - r
    }
}

fn mask(glyph: &typeface::Glyph, em: f32, part: f32) -> Mask {
    let (mut x, mut y) = ([f64::MAX, f64::MIN], [f64::MAX, f64::MIN]);
    for p in glyph.contours.iter().flat_map(|c| c.points().chain([c.start])) {
        x = [x[0].min(p[0]), x[1].max(p[0])];
        y = [y[0].min(p[1]), y[1].max(p[1])];
    }
    if x[0] > x[1] {
        return Mask { x: 0, y: 0, w: 1, cover: Vec::new() };
    }
    let left = (x[0] as f32 * em + part).floor() as i32;
    let top = (-y[1] as f32 * em).floor() as i32;
    let w = ((x[1] as f32 * em + part).ceil() as i32 - left + 2).clamp(1, 4096) as usize;
    let h = ((-y[0] as f32 * em).ceil() as i32 - top + 1).clamp(1, 4096) as usize;
    let mut cover = Cover::new(left, top, w, h);
    let place = |p: typeface::Em| [p[0] as f32 * em + part, -p[1] as f32 * em];
    let steps = ((em / 8.0) as u32).clamp(4, 16);
    for contour in &glyph.contours {
        typeface::lines(contour, steps, |a, b| cover.line(place(a), place(b)));
    }
    let mut out = vec![0; w * h];
    cover.each(|px, py, c| out[(py - top) as usize * w + (px - left) as usize] = (c * 255.0).round() as u8);
    Mask { x: left, y: top, w, cover: out }
}

pub(super) fn width(face: &Typeface, cap: f32, text: &str) -> f32 {
    face.lay(text, |_, _, _| {}) as f32 * cap / face.capital() as f32
}

/// `text` cut with "…" to fit `room`.
pub(super) fn fitted(face: &Typeface, cap: f32, text: &str, room: f32) -> String {
    if width(face, cap, text) <= room {
        return text.to_owned();
    }
    let chars: Vec<char> = text.chars().collect();
    (0..chars.len())
        .rev()
        .map(|n| chars[..n].iter().collect::<String>().trim_end().to_owned() + "…")
        .find(|cut| width(face, cap, cut) <= room)
        .unwrap_or_default()
}

/// `text` broken into lines no wider than `room`.
pub(super) fn wrap(face: &Typeface, cap: f32, text: &str, room: f32) -> Vec<String> {
    let mut lines: Vec<String> = Vec::new();
    for word in text.split_whitespace() {
        match lines.last_mut() {
            Some(line) if width(face, cap, &format!("{line} {word}")) <= room => {
                line.push(' ');
                line.push_str(word);
            }
            _ => lines.push(word.to_owned()),
        }
    }
    lines
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_filled_shape_covers_its_area_whichever_way_it_turns() {
        for turned in [false, true] {
            let mut points = vec![[2.25, 1.5], [12.5, 3.0], [9.0, 14.75], [3.0, 10.0]];
            if turned {
                points.reverse();
            }
            let area: f32 = points.iter().zip(points.iter().cycle().skip(1)).map(|(a, b)| a[0] * b[1] - b[0] * a[1]).sum::<f32>().abs() / 2.0;
            let mut c = Canvas::new(16, 16, vec![[0, 0, 0, 255]; 256]);
            c.filled(&points, Ink((255, 255, 255), 1.0));
            let drawn: f32 = c.px.iter().map(|p| f32::from(p[0]) / 255.0).sum();
            assert!((drawn - area).abs() < 0.5, "{drawn} {area}");
        }
        // Off every edge of the picture, no panic.
        let mut c = Canvas::new(16, 16, vec![[0; 4]; 256]);
        c.filled(&[[-40.0, -30.0], [60.0, 5.0], [7.0, 90.0]], Ink((1, 2, 3), 1.0));
        c.filled(&[[-40.0, -30.0], [-20.0, 5.0], [-7.0, 90.0]], Ink((1, 2, 3), 1.0));
    }

    #[test]
    fn a_see_through_pixel_takes_on_what_is_put_on_it() {
        let mut c = Canvas::new(2, 1, vec![[10, 20, 30, 0], [10, 20, 30, 255]]);
        c.put(0, 0, Ink((200, 100, 50), 0.5), 1.0);
        c.put(1, 0, Ink((210, 120, 30), 0.5), 1.0);
        assert_eq!(c.px, [[200, 100, 50, 128], [110, 70, 30, 255]]);
    }

    #[test]
    fn text_keeps_to_its_height_and_room() {
        let faces = typeface::boxes();
        let mut c = Canvas::new(200, 40, vec![[0; 4]; 8000]);
        let end = c.text(10.0, 20.0, 14.0, &faces.label, "SOS", Ink((255, 255, 255), 1.0));
        assert!((end - 10.0 - width(&faces.label, 14.0, "SOS")).abs() < 0.01);
        let rows: Vec<usize> = (0..40).filter(|y| c.px[y * 200..][..200].iter().any(|p| p[3] > 128)).collect();
        assert_eq!((rows[0], rows.len()), (13, 14));
        let cut = fitted(&faces.label, 14.0, "a long one", 60.0);
        assert!(cut.ends_with('…') && width(&faces.label, 14.0, &cut) <= 60.0);
        assert_eq!(wrap(&faces.label, 14.0, "aa bb cc", width(&faces.label, 14.0, "aa bb")), ["aa bb", "cc"]);
    }
}
