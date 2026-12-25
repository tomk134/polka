//! Words that come over the picture by themselves for a few seconds: an achievement, a picture taken.
use std::collections::VecDeque;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use super::page::*;
use super::{Event, lock, tell};

/// How long each is seen.
const STAYS: Duration = Duration::from_secs(6);
/// How long what a key just did is seen.
const BRIEF: Duration = Duration::from_millis(1800);
/// So many may wait; what comes then is only in the log.
const MOST: usize = 16;

/// What one says: a line in small letters, and what it is about.
#[derive(Clone, PartialEq, Eq, Debug)]
pub(super) struct Notice {
    /// (Nothing: only the text, and for a shorter time.)
    head: String,
    text: String,
}

static WAITING: Mutex<VecDeque<Notice>> = Mutex::new(VecDeque::new());
static AT_ONCE: Mutex<Option<Notice>> = Mutex::new(None);

/// Shows it as soon as those before it have been seen. From any thread; it does not wait.
pub(crate) fn show(head: impl Into<String>, text: impl Into<String>) {
    let notice = Notice { head: head.into(), text: text.into() };
    tracing::info!("notice: {}: {}", notice.head, notice.text);
    let mut waiting = lock(&WAITING);
    if waiting.len() < MOST {
        waiting.push_back(notice);
        drop(waiting);
        tell(Event::Changed);
    }
}

/// Shows what a key just did, at once and in the place of what is seen: that comes again afterwards, unless it was one of these.
pub(crate) fn brief(text: &str) {
    tracing::info!("notice: {text}");
    *lock(&AT_ONCE) = Some(Notice { head: String::new(), text: text.into() });
    tell(Event::Changed);
}

/// The player sent away what is seen (F11, as in VODKA).
static SENT_AWAY: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

pub(crate) fn dismiss() {
    SENT_AWAY.store(true, std::sync::atomic::Ordering::Relaxed);
    tell(Event::Changed);
}

/// The one that is seen, and until when.
#[derive(Default)]
pub(super) struct Notices {
    now: Option<(Notice, Instant)>,
}

impl Notices {
    pub(super) fn until(&self) -> Option<Instant> {
        self.now.as_ref().map(|&(_, until)| until)
    }

    /// Goes on to the next one when it is time. Whether another is seen now, or none any more.
    pub(super) fn turn(&mut self, now: Instant) -> bool {
        let at_once = lock(&AT_ONCE).take();
        let mut waiting = lock(&WAITING);
        if SENT_AWAY.swap(false, std::sync::atomic::Ordering::Relaxed) && at_once.is_none() && self.now.is_some() {
            self.now = waiting.pop_front().map(|notice| (notice, now + STAYS));
            return true;
        }
        if let Some(brief) = at_once {
            self.interrupt(brief, &mut waiting, now);
            return true;
        }
        self.turn_with(&mut waiting, now)
    }

    fn interrupt(&mut self, brief: Notice, waiting: &mut VecDeque<Notice>, now: Instant) {
        if let Some((seen, until)) = self.now.replace((brief, now + BRIEF))
            && !seen.head.is_empty()
            && now < until
        {
            waiting.push_front(seen);
        }
    }

    fn turn_with(&mut self, waiting: &mut VecDeque<Notice>, now: Instant) -> bool {
        if self.until().is_some_and(|until| now < until) {
            return false;
        }
        let before = self.now.take().is_some();
        self.now = waiting.pop_front().map(|notice| (notice, now + STAYS));
        before || self.now.is_some()
    }

    /// What is seen as VODKA's notice has it (`darner-overlay`, from VODKA's `larp-overlay`, GPL-3.0-or-later), at the top of the picture in the middle,
    /// as VODKA places it (`larp-gpu`'s `overlay/fit.rs`).
    pub(super) fn vodka_pane(&self, picture: [u32; 2]) -> Option<super::Pane> {
        let (notice, _) = self.now.as_ref()?;
        let (headline, detail) = if notice.head.is_empty() { (notice.text.clone(), String::new()) } else { (notice.head.clone(), notice.text.clone()) };
        let keys = vec![darner_overlay::KeyHint { keys: vec!["F11".to_owned()], action: "Dismiss".to_owned() }];
        let unit = picture[1] as f32 / 720.0;
        let scale = (0.64 * unit).max(11.0 / 13.5).min(picture[0] as f32 / 320.0);
        let pad = (13.0 * unit).round() as u32;
        let most = (picture[0].saturating_sub(2 * pad)) as f32 / scale;
        let drawn = darner_overlay::Notice::Warning { headline, detail, keys }.draw(&darner_overlay::Theme::EMBER, scale, most);
        let texels = drawn.pixels.iter().zip(&drawn.alpha).map(|(&[r, g, b], &a)| u32::from(a) << 24 | u32::from(r) << 16 | u32::from(g) << 8 | u32::from(b)).collect();
        Some(super::Pane { at: [picture[0].saturating_sub(drawn.width) / 2, pad.min(picture[1].saturating_sub(drawn.height))], size: [drawn.width, drawn.height], texels })
    }

    pub(super) fn page(&self) -> Option<Page> {
        const MARGIN: f32 = 1.0;
        let (notice, _) = self.now.as_ref()?;
        let letters = notice.text.chars().count().max(notice.head.chars().count()) as f32;
        let wide = (0.62 * letters + 2.0 * MARGIN).clamp(16.0, 44.0);
        let mut p = Page::wide(wide);
        p.more(0.5);
        if !notice.head.is_empty() {
            let y = p.more(1.4);
            p.words([MARGIN, y], [wide - 2.0 * MARGIN, 1.4], &*notice.head, How::of(VALUE).em(0.85).bold());
        }
        let y = p.more(1.7);
        p.words([MARGIN, y], [wide - 2.0 * MARGIN, 1.7], &*notice.text, How::of(TEXT).bold());
        p.more(0.5);
        p.fill([0.0, 0.0], [0.24, p.size[1]], ACCENT);
        Some(p)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn one_after_the_other_each_for_its_time() {
        let of = |text: &str| Notice { head: "head".into(), text: text.into() };
        let mut waiting = VecDeque::from([of("first"), of("second")]);
        let (mut notices, t) = (Notices::default(), Instant::now());
        assert!(notices.page().is_none());
        assert!(notices.turn_with(&mut waiting, t));
        assert_eq!(notices.page().unwrap().text(), ["head", "first"]);
        assert!(!notices.turn_with(&mut waiting, t + STAYS / 2));
        assert!(notices.turn_with(&mut waiting, t + STAYS));
        assert_eq!(notices.page().unwrap().text(), ["head", "second"]);
        assert!(notices.turn_with(&mut waiting, t + 2 * STAYS));
        assert!(notices.page().is_none() && !notices.turn_with(&mut waiting, t + 3 * STAYS));
    }

    #[test]
    fn what_a_key_did_is_seen_at_once_and_the_last_of_it_only() {
        let of = |head: &str, text: &str| Notice { head: head.into(), text: text.into() };
        let mut waiting = VecDeque::from([of("head", "first")]);
        let (mut notices, t) = (Notices::default(), Instant::now());
        notices.turn_with(&mut waiting, t);
        notices.interrupt(of("", "on"), &mut waiting, t + STAYS / 2);
        notices.interrupt(of("", "off"), &mut waiting, t + STAYS / 2);
        assert_eq!(notices.page().unwrap().text(), ["off"]);
        assert!(!notices.turn_with(&mut waiting, t + STAYS / 2 + BRIEF / 2));
        assert!(notices.turn_with(&mut waiting, t + STAYS / 2 + BRIEF));
        assert_eq!(notices.page().unwrap().text(), ["head", "first"]);
    }
}
