//! What the lists under the card's clock gave the card to do ([`super::clock`]): how each dispatch of the engine's went, which bytes were copied and
//! cleared, and which structures for rays were built anew or brought up to date.
//!
//! It is counted in the frames the clock looks at, and only there; a list that never went to the card is in none of it. Work of our own beside the
//! engine's (what follows a dispatch, uploads of the game's files) is not counted.
use std::collections::HashMap;

/// Programs and textures a report names.
const NAMED: usize = 8;

/// What became of a dispatch of the engine's.
#[derive(Clone, Copy, Debug)]
pub(crate) enum Went {
    Plain,
    /// The card read the numbers of groups. (They may be noughts.)
    Indirect,
    /// The numbers of groups lie nowhere.
    Nowhere,
    NoPipeline,
    NoArguments,
    /// Nothing for rays to miss.
    NoRays,
    /// Ray Reconstruction does its work ([`super::raw`]).
    Steadied,
}

/// The names of those that were left out, from [`Went::Nowhere`] on.
const LEFT_OUT: [&str; 5] = ["without numbers of groups", "without a pipeline", "without arguments", "without rays", "left to Ray Reconstruction"];

/// How bytes got where they are.
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub(crate) enum Moved {
    Copied,
    FromProcessor,
    ForProcessor,
    /// The size of what was cleared. (The card may do that without writing as much.)
    Cleared,
}

const MOVES: [(Moved, &str); 4] =
    [(Moved::Copied, "copied"), (Moved::FromProcessor, "from the processor"), (Moved::ForProcessor, "for the processor"), (Moved::Cleared, "cleared")];

/// How a structure for rays was made.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) enum Made {
    First,
    /// Over another one, as the engine asked.
    Over,
    Updated,
    /// The engine asked for an update, and it was built: nothing was there, what was there was made of something else, or does not allow it.
    NothingThere,
    OtherShape,
    NotAllowed,
}

impl Made {
    /// `asked`: for an update; `there`: whether what is there has the same shape, and allows it.
    pub(crate) fn of(asked: bool, there: Option<(bool, bool)>) -> Made {
        match (asked, there) {
            (false, None) => Made::First,
            (false, Some(_)) => Made::Over,
            (true, None) => Made::NothingThere,
            (true, Some((false, _))) => Made::OtherShape,
            (true, Some((true, false))) => Made::NotAllowed,
            (true, Some((true, true))) => Made::Updated,
        }
    }
}

#[derive(Default)]
struct Program {
    went: [u64; 2 + LEFT_OUT.len()],
    /// Of those: by a program of ours in the place of the engine's.
    ours: u64,
}

#[derive(Default)]
pub(crate) struct Given {
    /// By the engine's object, as the clock knows them.
    programs: HashMap<u64, Program>,
    /// How often and how many bytes, by the texture they went into (0: a buffer).
    moved: HashMap<(Moved, u32), (u64, u64)>,
    /// How many, and their triangles or instances: those of triangles, those of instances.
    made: [[(u64, u64); 6]; 2],
}

impl Given {
    pub(crate) fn dispatch(&mut self, object: u64, went: Went, ours: bool) {
        let p = self.programs.entry(object).or_default();
        p.went[went as usize] += 1;
        p.ours += u64::from(ours);
    }

    pub(crate) fn moved(&mut self, how: Moved, into: u32, bytes: u64) {
        let m = self.moved.entry((how, into)).or_default();
        m.0 += 1;
        m.1 += bytes;
    }

    pub(crate) fn made(&mut self, how: Made, of_instances: bool, parts: u64) {
        let m = &mut self.made[usize::from(of_instances)][how as usize];
        m.0 += 1;
        m.1 += parts;
    }

    pub(super) fn join(&mut self, other: Given) {
        for (object, p) in other.programs {
            let to = self.programs.entry(object).or_default();
            to.went.iter_mut().zip(p.went).for_each(|(to, n)| *to += n);
            to.ours += p.ours;
        }
        for (key, (times, bytes)) in other.moved {
            let to = self.moved.entry(key).or_default();
            (to.0, to.1) = (to.0 + times, to.1 + bytes);
        }
        for (to, (times, parts)) in self.made.iter_mut().flatten().zip(other.made.into_iter().flatten()) {
            (to.0, to.1) = (to.0 + times, to.1 + parts);
        }
    }

    /// For the log, per frame of so many. `names`: of the programs.
    pub(super) fn says(&self, frames: u64, names: &HashMap<u64, String>) -> String {
        let per = |n: u64| n as f64 / frames.max(1) as f64;
        let mib = |bytes: u64| per(bytes) / f64::from(1 << 20);
        let all = |i: usize| self.programs.values().map(|p| p.went[i]).sum::<u64>();
        let ours: u64 = self.programs.values().map(|p| p.ours).sum();
        let mut text = format!("what the card was given per frame: {:.1} dispatches and {:.1} indirect ones ({:.1} by programs of ours)", per(all(0)), per(all(1)), per(ours));
        for (i, why) in LEFT_OUT.iter().enumerate() {
            let mut of: Vec<_> = self.programs.iter().map(|(object, p)| (p.went[2 + i], *object)).filter(|p| p.0 != 0).collect();
            if of.is_empty() {
                continue;
            }
            of.sort_unstable_by_key(|&(n, object)| (std::cmp::Reverse(n), object));
            let named: Vec<String> =
                of.iter().take(NAMED).map(|&(n, object)| format!("{:.1} {}", per(n), names.get(&object).cloned().unwrap_or_else(|| format!("object {object:#x}")))).collect();
            text.push_str(&format!("; {:.1} {why} ({}{})", per(all(2 + i)), named.join(", "), if of.len() > NAMED { ", ..." } else { "" }));
        }
        for (how, name) in MOVES {
            let mut of: Vec<_> = self.moved.iter().filter(|((h, _), _)| *h == how).map(|((_, into), &(times, bytes))| (bytes, times, *into)).collect();
            of.sort_unstable_by_key(|&(bytes, _, into)| (std::cmp::Reverse(bytes), into));
            let (bytes, times) = of.iter().fold((0, 0), |sum, m| (sum.0 + m.0, sum.1 + m.1));
            text.push_str(&format!("; {name} {:.1}x {:.2} MiB", per(times), mib(bytes)));
            let named: Vec<String> = of
                .iter()
                .take(NAMED)
                .map(|&(bytes, times, into)| format!("{} {:.1}x {:.2}", if into == 0 { "buffers".into() } else { format!("tex{into}") }, per(times), mib(bytes)))
                .collect();
            if !named.is_empty() {
                text.push_str(&format!(" ({}{})", named.join(", "), if of.len() > NAMED { ", ..." } else { "" }));
            }
        }
        for (made, (name, parts)) in self.made.iter().zip([("structures", "triangles"), ("structures of instances", "instances")]) {
            let said = |how: Made| format!("{:.1} ({:.0} {parts})", per(made[how as usize].0), per(made[how as usize].1));
            text.push_str(&format!(
                "; {name}: {} new, {} built over others, {} brought up to date; built though an update was asked for: {} where nothing was, {} of another shape, {} that do not allow it",
                said(Made::First),
                said(Made::Over),
                said(Made::Updated),
                said(Made::NothingThere),
                said(Made::OtherShape),
                said(Made::NotAllowed),
            ));
        }
        text
    }

    /// How dispatches went, all programs together.
    #[cfg(test)]
    pub(super) fn went(&self) -> [u64; 7] {
        std::array::from_fn(|i| self.programs.values().map(|p| p.went[i]).sum())
    }

    /// How often bytes were moved so, and how many.
    #[cfg(test)]
    pub(super) fn moves(&self, how: Moved) -> (u64, u64) {
        self.moved.iter().filter(|((h, _), _)| *h == how).fold((0, 0), |sum, (_, m)| (sum.0 + m.0, sum.1 + m.1))
    }

    #[cfg(test)]
    pub(super) fn makes(&self, of_instances: bool) -> [(u64, u64); 6] {
        self.made[usize::from(of_instances)]
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn an_update_is_refused_for_one_reason() {
        let there = [None, Some((false, false)), Some((false, true)), Some((true, false)), Some((true, true))];
        assert_eq!(there.map(|t| Made::of(true, t)), [Made::NothingThere, Made::OtherShape, Made::OtherShape, Made::NotAllowed, Made::Updated]);
        assert_eq!(there.map(|t| Made::of(false, t)), [Made::First, Made::Over, Made::Over, Made::Over, Made::Over]);
    }

    #[test]
    fn two_lists_together_are_said_per_frame() {
        let (mut a, mut b) = (Given::default(), Given::default());
        for g in [&mut a, &mut b] {
            g.dispatch(1, Went::Plain, false);
            g.dispatch(1, Went::Indirect, true);
            g.dispatch(2, Went::NoPipeline, false);
            g.moved(Moved::Copied, 7, 1 << 20);
            g.moved(Moved::Copied, 0, 3 << 20);
            g.made(Made::Updated, false, 10);
        }
        b.made(Made::OtherShape, true, 4);
        a.join(b);
        assert_eq!((a.went(), a.moves(Moved::Copied), a.makes(false)[2]), ([2, 2, 0, 2, 0, 0, 0], (4, 8 << 20), (2, 20)));
        let line = a.says(2, &HashMap::from([(1, "cs=1".to_owned())]));
        for part in [
            "1.0 dispatches and 1.0 indirect ones (1.0 by programs of ours); 1.0 without a pipeline (1.0 object 0x2);",
            "copied 2.0x 4.00 MiB (buffers 1.0x 3.00, tex7 1.0x 1.00); from the processor 0.0x 0.00 MiB;",
            "structures: 0.0 (0 triangles) new, 0.0 (0 triangles) built over others, 1.0 (10 triangles) brought up to date",
            "0.5 (2 instances) of another shape",
        ] {
            assert!(line.contains(part), "{part} | {line}");
        }
    }
}
