//! Typefaces for text the layer draws itself: the title's own, read from its
//! font movies as it loads them, else near ones that come with the layer.
//!
//! The title keeps its UI fonts in GFx movies, as `DefineCompactedFont` tags
//! (or Flash's `DefineFont2` and `3`). `prompts::hook` sees every movie the UI
//! runtime loads and shows it to [`note_movie`]; nothing of the title's fonts is
//! kept on disk or shipped. The settings menu takes those of the title's settings
//! screen by name, its letters set as far apart as there ([`Look`]). The compacted format is as JPEXS Free Flash
//! Decompiler documents it (`types/gfx/FontType.java` and others).

use std::collections::HashMap;
use std::sync::{Arc, Mutex, OnceLock, PoisonError};

use larp_formats::gfx::{Contour, Edge};

/// A point in ems, x right, y up from the baseline.
pub type Em = [f64; 2];

/// A character's outline and how far the pen moves after it.
#[derive(Clone, Debug, PartialEq)]
pub struct Glyph {
    pub contours: Vec<Contour<Em>>,
    pub advance: f64,
}

/// A typeface's outlines by character.
#[derive(Clone, Debug, Default)]
pub struct Typeface {
    pub name: String,
    pub glyphs: HashMap<char, Glyph>,
    pub kerning: HashMap<(char, char), f64>,
    /// Room added after each character, in ems.
    pub tracking: f64,
}

/// The box of a text's ink, in ems, and the share of it that is ink.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Ink {
    pub left: f64,
    pub right: f64,
    pub bottom: f64,
    pub top: f64,
    pub share: f64,
}

/// Points a curve is taken as, for its area.
const STEPS: u32 = 8;

/// The straight lines a contour is drawn as, closed.
pub fn lines(contour: &Contour<Em>, steps: u32, mut line: impl FnMut(Em, Em)) {
    let mut from = contour.start;
    for edge in &contour.edges {
        match *edge {
            Edge::Line(to) => {
                line(from, to);
                from = to;
            }
            Edge::Curve { control, to } => {
                let start = from;
                for i in 1..=steps {
                    let t = f64::from(i) / f64::from(steps);
                    let u = 1.0 - t;
                    let next = [0, 1].map(|n| u * u * start[n] + 2.0 * u * t * control[n] + t * t * to[n]);
                    line(from, next);
                    from = next;
                }
            }
        }
    }
    if from != contour.start {
        line(from, contour.start);
    }
}

impl Typeface {
    /// The glyph shown for `c`: a near one where the face lacks it.
    pub fn glyph(&self, c: char) -> Option<&Glyph> {
        self.glyphs.get(&c).or_else(|| match c {
            '…' | '×' | '·' | '–' | '—' | '’' => {
                let near = match c {
                    '…' | '·' => '.',
                    '×' => 'x',
                    '’' => '\'',
                    _ => '-',
                };
                self.glyphs.get(&near)
            }
            _ => c.to_uppercase().next().and_then(|c| self.glyphs.get(&c)),
        })
    }

    /// Each glyph of `text` and where its pen stands; returns the width, the
    /// room after the last character left out.
    pub fn lay<'a>(&'a self, text: &str, mut each: impl FnMut(char, &'a Glyph, f64)) -> f64 {
        let mut pen = 0.0;
        let mut before = None;
        for c in text.chars() {
            let Some(glyph) = self.glyph(c) else {
                pen += 0.3;
                before = None;
                continue;
            };
            if let Some(b) = before {
                pen += self.kerning.get(&(b, c)).copied().unwrap_or(0.0);
            }
            each(c, glyph, pen);
            pen += glyph.advance + self.tracking;
            before = Some(c);
        }
        (pen - if before.is_some() { self.tracking } else { 0.0 }).max(0.0)
    }

    /// The ink of `text`; none for one without any.
    pub fn ink(&self, text: &str) -> Option<Ink> {
        let (mut x, mut y) = ([f64::MAX, f64::MIN], [f64::MAX, f64::MIN]);
        let mut area = 0.0;
        self.lay(text, |_, glyph, pen| {
            let mut own = 0.0;
            for contour in &glyph.contours {
                lines(contour, STEPS, |a, b| {
                    for p in [a, b] {
                        x = [x[0].min(p[0] + pen), x[1].max(p[0] + pen)];
                        y = [y[0].min(p[1]), y[1].max(p[1])];
                    }
                    own += (a[0] * b[1] - b[0] * a[1]) / 2.0;
                });
            }
            area += own.abs();
        });
        let (w, h) = (x[1] - x[0], y[1] - y[0]);
        (w > 0.0 && h > 0.0).then(|| Ink { left: x[0], right: x[1], bottom: y[0], top: y[1], share: area / (w * h) })
    }

    /// The height of a capital letter with its overshoot, in ems.
    pub fn capital(&self) -> f64 {
        self.ink("SO").map_or(0.7, |ink| ink.top - ink.bottom)
    }
}

/// How a text looks on the title's settings screen: as wide as so many times
/// its height, and how much of its box is ink.
struct Look {
    text: &'static str,
    wide: f64,
    #[cfg_attr(not(test), expect(dead_code, reason = "what the tests hold the layer's own faces to"))]
    share: f64,
}

/// Measured on pictures of the settings screen: its headings, its labels, the
/// words beside its buttons and those its help puts in bold.
const HEADING: Look = Look { text: "VERTICAL LOOK SENSITIVITY", wide: 445.0 / 35.0, share: 0.44 };
const LABEL: Look = Look { text: "Horizontal Look Sensitivity", wide: 422.0 / 32.0, share: 0.232 };
const BUTTON: Look = Look { text: "RESTORE DEFAULT", wide: 231.0 / 24.0, share: 0.56 };
const STRONG: Look = Look { text: "Lock-On:", wide: 145.0 / 25.0, share: 0.39 };

/// The tracking a match may need, in ems.
const TRACKING: [f64; 2] = [-0.04, 0.09];

impl Look {
    /// How far `face` is from this look, 0 the same; none if it cannot show it.
    #[cfg(test)]
    fn off(&self, face: &Typeface) -> Option<f64> {
        if !self.text.chars().all(|c| face.glyphs.contains_key(&c)) {
            return None;
        }
        let ink = face.ink(self.text)?;
        let wide = (ink.right - ink.left) / (ink.top - ink.bottom);
        // The box is wider where the letters stand further apart.
        let share = ink.share * wide / self.wide;
        Some(2.0 * (wide / self.wide).ln().abs() + (share / self.share).ln().abs())
    }

    /// `face` with its letters set as far apart as here.
    fn tracked(&self, face: &Typeface) -> Typeface {
        let mut face = face.clone();
        face.tracking = 0.0;
        if let Some(ink) = face.ink(self.text) {
            let missing = self.wide * (ink.top - ink.bottom) - (ink.right - ink.left);
            face.tracking = (missing / (self.text.chars().count() - 1) as f64).clamp(TRACKING[0], TRACKING[1]);
        }
        face
    }
}

/// The faces of the settings menu: headings, labels, words in bold, and those
/// beside its buttons.
#[derive(Debug)]
pub struct Faces {
    pub heading: Typeface,
    pub label: Typeface,
    pub strong: Typeface,
    pub button: Typeface,
}

/// The title's fonts seen so far, and how many [`FACES`] was made from.
static SEEN: Mutex<Vec<Arc<Typeface>>> = Mutex::new(Vec::new());
static FACES: Mutex<Option<(usize, Arc<Faces>)>> = Mutex::new(None);

/// The menu's faces as they are known now: the title's own once it has loaded
/// them, until then the layer's.
pub fn faces() -> Option<Arc<Faces>> {
    let seen = SEEN.lock().unwrap_or_else(PoisonError::into_inner).clone();
    let mut held = FACES.lock().unwrap_or_else(PoisonError::into_inner);
    if let Some((from, faces)) = held.as_ref()
        && *from == seen.len()
    {
        return Some(faces.clone());
    }
    let faces = choose(&seen)?;
    #[cfg(windows)]
    tracing::info!(
        seen = seen.len(),
        heading = faces.heading.name,
        label = faces.label.name,
        strong = faces.strong.name,
        button = faces.button.name,
        "menu fonts: chosen"
    );
    let faces = Arc::new(faces);
    *held = Some((seen.len(), faces.clone()));
    Some(faces)
}

/// The menu's faces out of the title's, by the names it gives those of its
/// settings screen. Where one is missing it is the layer's own, which also has
/// the characters the title's lacks.
fn choose(seen: &[Arc<Typeface>]) -> Option<Faces> {
    let pick = |look: &Look, name: &str, own: usize| {
        let own = own_faces().get(own)?;
        let Some(titles) = seen.iter().find(|face| face.name == name) else { return Some(look.tracked(own)) };
        let mut face = look.tracked(titles);
        for (&c, glyph) in &own.glyphs {
            face.glyphs.entry(c).or_insert_with(|| glyph.clone());
        }
        Some(face)
    };
    Some(Faces {
        heading: pick(&HEADING, "gta_art_deco_condensed_bold", 0)?,
        label: pick(&LABEL, "gta_art_deco_regular", 1)?,
        strong: pick(&STRONG, "gta_art_deco_bold", 2)?,
        button: pick(&BUTTON, "gta_art_deco_condensed_heavy", 3)?,
    })
}

/// The characters the menu shows.
fn shown() -> impl Iterator<Item = char> {
    (' '..='~').chain(['…', '×', '·', '–', '—', '’', 'ä', 'é', 'ö', 'ü'])
}

/// The layer's own faces for headings, labels, bold words and buttons: Barlow
/// Condensed and Albert Sans (SIL OFL 1.1), as `typeface/make.py` packs them.
fn own_faces() -> &'static [Typeface] {
    static OWN: OnceLock<Vec<Typeface>> = OnceLock::new();
    OWN.get_or_init(|| fonts(include_bytes!("typeface/fonts.gfx")))
}

/// The largest font movie read (one with Chinese, Japanese and Korean is tens
/// of megabytes), and the largest after unpacking.
const LARGEST_MOVIE: usize = 64 << 20;
const DEFINE_FONT_2: u16 = 48;
const DEFINE_FONT_3: u16 = 75;
const DEFINE_COMPACTED_FONT: u16 = 1005;

/// Whether [`note_movie`] reads a movie of `len` bytes.
pub const fn reads(len: usize) -> bool {
    len > 16 && len <= LARGEST_MOVIE
}

/// Reads the fonts of a movie the title loads, each distinct one once.
pub fn note_movie(movie: &[u8]) {
    let found = fonts(movie);
    if found.is_empty() {
        return;
    }
    let mut seen = SEEN.lock().unwrap_or_else(PoisonError::into_inner);
    for face in found {
        if seen.iter().any(|f| f.name == face.name && f.glyphs.len() == face.glyphs.len()) {
            continue;
        }
        #[cfg(windows)]
        tracing::info!(name = face.name, characters = face.glyphs.len(), "menu fonts: the title has loaded one");
        seen.push(Arc::new(face));
    }
}

/// The fonts a movie defines, those with Latin letters.
pub fn fonts(movie: &[u8]) -> Vec<Typeface> {
    let unpacked;
    let body = match movie.get(..8) {
        Some([b'G', b'F', b'X', ..] | [b'F', b'W', b'S', ..]) => &movie[8..],
        Some(&[b'C', b'F', b'X', _, a, b, c, d] | &[b'C', b'W', b'S', _, a, b, c, d]) => {
            let size = u32::from_le_bytes([a, b, c, d]) as usize;
            let Some(found) = size.checked_sub(8).filter(|s| *s <= LARGEST_MOVIE).and_then(|s| inflate(&movie[8..], s)) else {
                return Vec::new();
            };
            unpacked = found;
            &unpacked[..]
        }
        _ => return Vec::new(),
    };
    // The movie's rectangle (five bits' count, then four numbers of so many
    // bits), its rate and its count of frames.
    let Some(&first) = body.first() else { return Vec::new() };
    let mut at = (5 + usize::from(first >> 3) * 4).div_ceil(8) + 4;
    let mut found = Vec::new();
    while let Some(head) = body.get(at..at + 2) {
        let head = u16::from_le_bytes([head[0], head[1]]);
        at += 2;
        let mut len = usize::from(head & 63);
        if len == 63 {
            let Some(long) = body.get(at..at + 4) else { break };
            len = u32::from_le_bytes([long[0], long[1], long[2], long[3]]) as usize;
            at += 4;
        }
        let Some(tag) = at.checked_add(len).and_then(|end| body.get(at..end)) else { break };
        at += len;
        match head >> 6 {
            0 => break,
            DEFINE_COMPACTED_FONT => compacted(tag, &mut found),
            code @ (DEFINE_FONT_2 | DEFINE_FONT_3) => found.extend(flash(tag, code == DEFINE_FONT_3)),
            _ => {}
        }
    }
    found.retain(|face| ['A', 'O', 'S'].iter().all(|c| face.glyphs.get(c).is_some_and(|g| !g.contours.is_empty())));
    found
}

fn inflate(packed: &[u8], size: usize) -> Option<Vec<u8>> {
    let mut out = vec![0; size];
    let mut state = zlib_rs::Inflate::new(true, 15);
    loop {
        let (read, written) = (state.total_in() as usize, state.total_out() as usize);
        let status = state.decompress(packed.get(read..)?, &mut out[written..], zlib_rs::InflateFlush::NoFlush).ok()?;
        if status == zlib_rs::Status::StreamEnd || state.total_out() as usize == size {
            return (state.total_out() as usize == size).then_some(out);
        }
        if (state.total_in() as usize, state.total_out() as usize) == (read, written) {
            return None;
        }
    }
}

/// Whether a font of so many characters is read whole; only the menu's are
/// kept of any.
fn wanted(code: u16) -> Option<char> {
    let c = char::from_u32(u32::from(code))?;
    shown().any(|s| s == c).then_some(c)
}

/// Bytes read one after the other.
struct Bytes<'a> {
    of: &'a [u8],
    at: usize,
}

impl Bytes<'_> {
    fn u8(&mut self) -> Option<u8> {
        let v = *self.of.get(self.at)?;
        self.at += 1;
        Some(v)
    }
    fn u16(&mut self) -> Option<u16> {
        Some(u16::from_le_bytes([self.u8()?, self.u8()?]))
    }
    fn i16(&mut self) -> Option<i16> {
        self.u16().map(u16::cast_signed)
    }
    fn u32(&mut self) -> Option<u32> {
        Some(u32::from(self.u16()?) | u32::from(self.u16()?) << 16)
    }
    /// 7 bits, or 15 where the lowest is set.
    fn u15(&mut self) -> Option<u32> {
        let low = u32::from(self.u8()?);
        Some(if low & 1 == 0 { low >> 1 } else { low >> 1 | u32::from(self.u8()?) << 7 })
    }
    fn i15(&mut self) -> Option<i32> {
        let low = self.u8()?;
        Some(if low & 1 == 0 {
            i32::from(low.cast_signed() >> 1)
        } else {
            i32::from(low >> 1) | i32::from(self.u8()?.cast_signed()) << 7
        })
    }
    /// 6, 14, 22 or 30 bits, as the two lowest say.
    fn u30(&mut self) -> Option<u32> {
        let low = self.u8()?;
        let mut v = u32::from(low);
        for i in 1..=u32::from(low & 3) {
            v |= u32::from(self.u8()?) << (8 * i);
        }
        Some(v >> 2)
    }
}

/// The fonts of a `DefineCompactedFont` tag.
fn compacted(tag: &[u8], found: &mut Vec<Typeface>) {
    let mut at = 2;
    while at < tag.len() {
        let Some((face, len)) = compacted_one(&tag[at..]) else { return };
        found.push(face);
        at += len;
    }
}

fn compacted_one(font: &[u8]) -> Option<(Typeface, usize)> {
    let end = font.iter().position(|&b| b == 0)?;
    let name = String::from_utf8_lossy(&font[..end]).into_owned();
    let mut r = Bytes { of: font, at: end + 1 };
    let _flags = r.u16()?;
    let em = f64::from(r.u16()?.max(1));
    let _metrics = [r.i16()?, r.i16()?, r.i16()?];
    let count = r.u32()? as usize;
    let outlines = r.u32()? as usize;
    r.at = r.at.checked_add(outlines)?;
    let mut face = Typeface { name, ..Default::default() };
    for _ in 0..count {
        let (code, advance, offset) = (r.u16()?, r.i16()?, r.u32()? as usize);
        if let Some(c) = wanted(code) {
            let contours = compacted_glyph(font, offset, em)?;
            face.glyphs.insert(c, Glyph { contours, advance: f64::from(advance) / em });
        }
    }
    for _ in 0..r.u30()? {
        let (a, b, by) = (r.u16()?, r.u16()?, r.i16()?);
        if let (Some(a), Some(b)) = (wanted(a), wanted(b)) {
            face.kerning.insert((a, b), f64::from(by) / em);
        }
    }
    Some((face, r.at))
}

fn compacted_glyph(font: &[u8], offset: usize, em: f64) -> Option<Vec<Contour<Em>>> {
    let place = |[x, y]: [i32; 2]| [f64::from(x) / em, -f64::from(y) / em];
    let mut r = Bytes { of: font, at: offset };
    for _ in 0..4 {
        r.i15()?;
    }
    let count = r.u15()?;
    let mut contours = Vec::new();
    for _ in 0..count {
        let mut at = [r.i15()?, r.i15()?];
        let start = at;
        let edges = r.u30()?;
        // The lowest bit: the edges are another contour's, at this place.
        let mut there = Bytes { of: font, at: (edges >> 1) as usize };
        let (from, count) = if edges & 1 != 0 {
            let count = there.u30()? >> 1;
            (&mut there, count)
        } else {
            (&mut r, edges >> 1)
        };
        let mut made = Vec::new();
        for _ in 0..count {
            made.push(compacted_edge(from, &mut at, place)?);
        }
        contours.push(Contour { start: place(start), edges: made });
    }
    Some(contours)
}

/// An edge: four bits of kind, then its numbers, the lowest bits first. A
/// curve's end is told from its control point.
fn compacted_edge(r: &mut Bytes, at: &mut [i32; 2], place: impl Fn([i32; 2]) -> Em) -> Option<Edge<Em>> {
    let mut bits = u128::from(r.u8()?);
    let kind = (bits & 15) as u32;
    let (numbers, each) = match kind {
        0 | 2 => (1, 12),
        1 | 3 => (1, 20),
        4..=7 => (2, 6 + (kind - 4) * 4),
        _ => (4, 5 + (kind - 8) * 2),
    };
    for i in 1..(4 + numbers * each).div_ceil(8) {
        bits |= u128::from(r.u8()?) << (8 * i);
    }
    let number = |i: u32| {
        let v = (bits >> (4 + i * each)) as u32 & ((1 << each) - 1);
        (v << (32 - each)).cast_signed() >> (32 - each)
    };
    let mut step = |by: [i32; 2]| {
        *at = [at[0].wrapping_add(by[0]), at[1].wrapping_add(by[1])];
        place(*at)
    };
    Some(match kind {
        0 | 1 => Edge::Line(step([number(0), 0])),
        2 | 3 => Edge::Line(step([0, number(0)])),
        4..=7 => Edge::Line(step([number(0), number(1)])),
        _ => Edge::Curve { control: step([number(0), number(1)]), to: step([number(2), number(3)]) },
    })
}

/// Bits read from the highest of each byte down, as Flash's shapes have them.
struct Bits<'a> {
    of: &'a [u8],
    at: usize,
}

impl Bits<'_> {
    fn take(&mut self, n: u32) -> Option<u32> {
        let mut v = 0;
        for _ in 0..n {
            let byte = *self.of.get(self.at / 8)?;
            v = v << 1 | u32::from(byte >> (7 - self.at % 8) & 1);
            self.at += 1;
        }
        Some(v)
    }
    fn signed(&mut self, n: u32) -> Option<i32> {
        let v = self.take(n)?;
        Some(if n == 0 { 0 } else { (v << (32 - n)).cast_signed() >> (32 - n) })
    }
}

/// The font of a `DefineFont2` or `DefineFont3` tag.
fn flash(tag: &[u8], third: bool) -> Option<Typeface> {
    let em = if third { 20_480.0 } else { 1024.0 };
    let mut r = Bytes { of: tag, at: 2 };
    let flags = r.u8()?;
    let (layout, wide_offsets, wide_codes) = (flags & 0x80 != 0, flags & 0x08 != 0, flags & 0x04 != 0);
    let _language = r.u8()?;
    let len = usize::from(r.u8()?);
    let name = tag.get(r.at..r.at + len)?;
    r.at += len;
    let mut face =
        Typeface { name: String::from_utf8_lossy(name).trim_end_matches('\0').to_owned(), ..Default::default() };
    let count = usize::from(r.u16()?);
    let table = r.at;
    let offset = |r: &mut Bytes| if wide_offsets { r.u32() } else { r.u16().map(u32::from) }.map(|v| table + v as usize);
    let shapes = (0..count).map(|_| offset(&mut r)).collect::<Option<Vec<_>>>()?;
    if count == 0 {
        return None;
    }
    r.at = offset(&mut r)?;
    let code = |r: &mut Bytes| if wide_codes { r.u16() } else { r.u8().map(u16::from) };
    let codes = (0..count).map(|_| code(&mut r)).collect::<Option<Vec<_>>>()?;
    let mut advances = vec![0i16; count];
    if layout {
        r.at += 6;
        for advance in &mut advances {
            *advance = r.i16()?;
        }
    }
    for ((&code, &at), &advance) in codes.iter().zip(&shapes).zip(&advances) {
        if let Some(c) = wanted(code) {
            let contours = flash_shape(tag.get(at..)?, em)?;
            face.glyphs.insert(c, Glyph { contours, advance: f64::from(advance) / em });
        }
    }
    if layout {
        // Past each glyph's bounds to the pairs.
        let mut bits = Bits { of: tag, at: r.at * 8 };
        for _ in 0..count {
            let n = bits.take(5)?;
            bits.at = (bits.at + n as usize * 4).next_multiple_of(8);
        }
        r.at = bits.at / 8;
        for _ in 0..r.u16().unwrap_or(0) {
            let (Some(a), Some(b), Some(by)) = (code_of(&mut r, wide_codes), code_of(&mut r, wide_codes), r.i16()) else { break };
            if let (Some(a), Some(b)) = (wanted(a), wanted(b)) {
                face.kerning.insert((a, b), f64::from(by) / em);
            }
        }
    }
    // Without its advances a font cannot be set.
    (layout && face.glyphs.len() > 20).then_some(face)
}

fn code_of(r: &mut Bytes, wide: bool) -> Option<u16> {
    if wide { r.u16() } else { r.u8().map(u16::from) }
}

fn flash_shape(shape: &[u8], em: f64) -> Option<Vec<Contour<Em>>> {
    let place = |[x, y]: [i32; 2]| [f64::from(x) / em, -f64::from(y) / em];
    let mut bits = Bits { of: shape, at: 0 };
    let (fills, strokes) = (bits.take(4)?, bits.take(4)?);
    let mut contours: Vec<Contour<Em>> = Vec::new();
    let mut at = [0i32; 2];
    loop {
        if bits.take(1)? == 0 {
            let change = bits.take(5)?;
            if change == 0 {
                contours.retain(|c| !c.edges.is_empty());
                return Some(contours);
            }
            if change & 1 != 0 {
                let n = bits.take(5)?;
                at = [bits.signed(n)?, bits.signed(n)?];
                contours.push(Contour { start: place(at), edges: Vec::new() });
            }
            bits.take(if change & 2 != 0 { fills } else { 0 })?;
            bits.take(if change & 4 != 0 { fills } else { 0 })?;
            bits.take(if change & 8 != 0 { strokes } else { 0 })?;
            if change & 16 != 0 {
                return None;
            }
            continue;
        }
        let straight = bits.take(1)? == 1;
        let n = bits.take(4)? + 2;
        let mut step = |x: i32, y: i32| {
            at = [at[0].wrapping_add(x), at[1].wrapping_add(y)];
            place(at)
        };
        let edge = if straight {
            let (x, y) = if bits.take(1)? == 1 {
                (bits.signed(n)?, bits.signed(n)?)
            } else if bits.take(1)? == 1 {
                (0, bits.signed(n)?)
            } else {
                (bits.signed(n)?, 0)
            };
            Edge::Line(step(x, y))
        } else {
            let v = [bits.signed(n)?, bits.signed(n)?, bits.signed(n)?, bits.signed(n)?];
            Edge::Curve { control: step(v[0], v[1]), to: step(v[2], v[3]) }
        };
        if contours.is_empty() {
            contours.push(Contour { start: place([0, 0]), edges: Vec::new() });
        }
        contours.last_mut()?.edges.push(edge);
    }
}

/// Kept for tests of what draws with a face: one whose letters are all boxes.
#[doc(hidden)]
pub fn boxes() -> Arc<Faces> {
    static MADE: OnceLock<Arc<Faces>> = OnceLock::new();
    MADE.get_or_init(|| {
        let face = |wide: f64| Typeface {
            name: "boxes".into(),
            glyphs: shown()
                .map(|c| {
                    let edges = vec![Edge::Line([0.05, 0.7]), Edge::Line([wide - 0.05, 0.7]), Edge::Line([wide - 0.05, 0.0])];
                    let contours = if c == ' ' { Vec::new() } else { vec![Contour { start: [0.05, 0.0], edges }] };
                    (c, Glyph { contours, advance: wide })
                })
                .collect(),
            ..Default::default()
        };
        Arc::new(Faces { heading: face(0.4), label: face(0.6), strong: face(0.62), button: face(0.5) })
    })
    .clone()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn tag(code: u16, body: &[u8]) -> Vec<u8> {
        [&(code << 6 | 63).to_le_bytes()[..], &(body.len() as u32).to_le_bytes(), body].concat()
    }

    fn movie(tags: &[u8]) -> Vec<u8> {
        let body = [&[0, 0, 24, 1, 0][..], tags, &[0, 0]].concat();
        [b"GFX\x0b".as_slice(), &(body.len() as u32 + 8).to_le_bytes(), &body].concat()
    }

    /// A compacted font of A, O and S, each one contour: a line of every
    /// kind's width and a curve; S takes O's edges.
    fn compacted_tag() -> Vec<u8> {
        let mut font = b"$T\0".to_vec();
        font.extend([0, 0, 0, 4, 0, 0, 0, 0, 0, 0]); // flags, 1024, metrics
        let head = font.len() + 8;
        let pack = |kind: u128, each: u32, numbers: &[i32]| {
            let mut v = kind;
            for (i, &n) in numbers.iter().enumerate() {
                v |= u128::from(n.cast_unsigned() & ((1 << each) - 1)) << (4 + i as u32 * each);
            }
            v.to_le_bytes()[..(4 + numbers.len() as u32 * each).div_ceil(8) as usize].to_vec()
        };
        let bounds = [0, 0, 0, 0];
        let mut a = [&bounds[..], &[1 << 1, 20 << 1, (-5i8 << 1) as u8, (5 << 1) << 2]].concat();
        a.extend(pack(0, 12, &[512]));
        a.extend(pack(3, 20, &[-40_000]));
        a.extend(pack(6, 14, &[-512, 700]));
        a.extend(pack(9, 7, &[-60, 10, 63, -64]));
        a.extend(pack(15, 19, &[100_000, -100_000, -1, 1]));
        let o = [&bounds[..], &[1 << 1, 0, 0, (1 << 1) << 2], &pack(4, 6, &[31, -32])].concat();
        let edges_of_o = head + a.len() + 7;
        let s = [&bounds[..], &[1 << 1, 2, 4], &((edges_of_o as u32) << 3 | 1 << 2 | 1).to_le_bytes()[..2]].concat();
        let at = [head, head + a.len(), head + a.len() + o.len()];
        let outlines = [a, o, s].concat();
        font.extend(3u32.to_le_bytes());
        font.extend((outlines.len() as u32).to_le_bytes());
        font.extend(outlines);
        for (c, at) in [b'A', b'O', b'S'].iter().zip(at) {
            font.extend([*c, 0]);
            font.extend(512i16.to_le_bytes());
            font.extend((at as u32).to_le_bytes());
        }
        font.push(1 << 2);
        font.extend([b'A', 0, b'O', 0]);
        font.extend((-102i16).to_le_bytes());
        tag(DEFINE_COMPACTED_FONT, &[&[1, 0][..], &font].concat())
    }

    #[test]
    fn a_compacted_font_is_read_edge_by_edge() {
        let found = fonts(&movie(&compacted_tag()));
        assert_eq!(found.len(), 1);
        let face = &found[0];
        assert_eq!((face.name.as_str(), face.glyphs.len()), ("$T", 3));
        assert_eq!(face.glyphs[&'A'].advance, 0.5);
        assert!((face.kerning[&('A', 'O')] + 102.0 / 1024.0).abs() < 1e-9);
        let at = |x: i32, y: i32| [f64::from(x) / 1024.0, -f64::from(y) / 1024.0];
        assert_eq!(
            face.glyphs[&'A'].contours,
            [Contour {
                start: at(20, -5),
                edges: vec![
                    Edge::Line(at(532, -5)),
                    Edge::Line(at(532, -40_005)),
                    Edge::Line(at(20, -39_305)),
                    Edge::Curve { control: at(-40, -39_295), to: at(23, -39_359) },
                    Edge::Curve { control: at(100_023, -139_359), to: at(100_022, -139_358) },
                ],
            }]
        );
        // S starts elsewhere and has O's edge.
        assert_eq!(face.glyphs[&'S'].contours, [Contour { start: at(1, 2), edges: vec![Edge::Line(at(32, -30))] }]);
    }

    #[test]
    fn the_layers_own_faces_look_like_the_settings_screen() {
        let own = own_faces();
        assert_eq!(own.len(), 4);
        for (face, look) in own.iter().zip([HEADING, LABEL, STRONG, BUTTON]) {
            println!("{} off {:?} tracking {}", face.name, look.off(face), look.tracked(face).tracking);
            assert_eq!(face.glyphs.len(), shown().count());
            assert!(look.off(face).unwrap() < 0.35);
            assert!(!face.kerning.is_empty());
        }
    }

    #[test]
    fn the_titles_faces_are_taken_by_name() {
        let named = |name: &str, drop: &str| {
            let mut face = own_faces()[0].clone();
            face.name = name.into();
            face.glyphs.retain(|&c, _| !drop.contains(c));
            Arc::new(face)
        };
        // One that looks the same comes first; the right one lacks a sign.
        let seen = [named("pricedown_italic", ""), named("gta_art_deco_currency_condensed_bold", "&"), named("gta_art_deco_condensed_bold", "&")];
        let faces = choose(&seen).unwrap();
        assert_eq!(faces.heading.name, "gta_art_deco_condensed_bold");
        assert!(faces.heading.glyphs.contains_key(&'&'));
        assert_eq!((faces.label.name.as_str(), faces.button.name.as_str()), ("Albert Sans", "Barlow Condensed Bold"));
    }

    #[test]
    fn a_cut_font_movie_is_no_panic() {
        let whole = movie(&compacted_tag());
        for end in 0..whole.len() {
            fonts(&whole[..end]);
        }
        for at in 8..whole.len() {
            let mut bent = whole.clone();
            bent[at] ^= 0xFF;
            fonts(&bent);
        }
        assert!(fonts(b"CFX\x0b\x20\0\0\0 not packed").is_empty());
    }

    /// A movie made from known fonts (`LARP_FONT_MOVIE`): all are read, and
    /// each look finds the one meant for it.
    #[test]
    fn a_movie_of_whole_fonts() {
        let Some(path) = std::env::var_os("LARP_FONT_MOVIE") else { return };
        let found: Vec<_> = fonts(&std::fs::read(path).unwrap()).into_iter().map(Arc::new).collect();
        assert_eq!(found.len(), 4);
        for face in &found {
            println!("{} {} {:?} {:?} {:?} cap {}", face.name, face.glyphs.len(), HEADING.off(face), LABEL.off(face), STRONG.off(face), face.capital());
            assert_eq!(face.glyphs.len(), 95);
            assert!((0.7..0.8).contains(&face.capital()));
        }
        let set = LABEL.tracked(&found[1]);
        println!("tracking {}", set.tracking);
    }
}
