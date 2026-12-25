//! Reads of a compute program made where they are first sure to be needed.
//!
//! The lowering leaves a read in the block the console's code has it in. A program of many short blocks so waits for one read, takes a branch
//! every lane takes some way through, and only then begins the next one, whose place it knew all along: the driver's compiler puts the reads of
//! one block beside each other, but does not carry them over a branch. Here a read, with the arithmetic of its address, goes up to the earliest
//! block that is never passed without coming to the read as well, so the same lanes read the same places as before, only sooner and together.
//!
//! What is not moved, and what a read is not moved over:
//! - a handle of the view heap, and whatever asks other lanes: both stay, and what depends on them stays below them;
//! - anything that writes (a store, an atomic, a barrier), for the read may be of what it wrote;
//! - into a loop, or out of the arm of a branch;
//! - out of a loop, if its view can be written: other lanes may be what the loop waits for.
//!
//! Tried first by hand in the game on `230256e20bfd61ab` (what the rays of reflections hit): 3 to 5 % less time than the same program without it.
use super::{Bin, Effect, FxHashMap, HashSet, Module, Op, Term, Tree, V, for_each_operand, pred, successors};

/// Values alive at once a program may have anyhow; above it, it may have a tenth more than before.
const ROOMY: usize = 72;
/// A loop's hard bound is at least this: the way out of a loop by it is not one a lane takes.
const BOUND: i64 = 256;

/// Where everything stands, and where it is to go.
struct Places<'m> {
    m: &'m Module,
    tree: Tree,
    /// Per instruction: its block (`usize::MAX`: not reached), and whether it may be moved.
    home: Vec<usize>,
    may: Vec<bool>,
    to: FxHashMap<u32, usize>,
}

impl Places<'_> {
    fn dominates(&self, a: usize, b: usize) -> bool {
        Module::lean_dominates(&self.tree.idom, a, b)
    }

    /// The lowest block that must be passed before instruction `i` can stand: that of its operands, or its own if it stays.
    fn earliest(&self, i: u32, known: &mut FxHashMap<u32, usize>) -> usize {
        if let Some(&b) = known.get(&i) {
            return b;
        }
        let mut at = self.home[i as usize];
        if self.may[i as usize] {
            at = 0;
            let mut of = Vec::new();
            for_each_operand(&self.m.insts[i as usize].op, |v| of.extend(if let V::Inst(o) = v { Some(o) } else { None }));
            for o in of {
                let b = self.earliest(o, known);
                if self.tree.depth[b] > self.tree.depth[at] {
                    at = b;
                }
            }
        }
        known.insert(i, at);
        at
    }

    /// Has `i` stand at the end of `block` or above it, with all it is made of.
    fn place(&mut self, i: u32, block: usize) {
        let now = self.to.get(&i).copied().unwrap_or(self.home[i as usize]);
        if self.dominates(now, block) {
            return;
        }
        let mut of = Vec::new();
        for_each_operand(&self.m.insts[i as usize].op, |v| of.extend(if let V::Inst(o) = v { Some(o) } else { None }));
        of.into_iter().for_each(|o| self.place(o, block));
        self.to.insert(i, block);
    }
}

impl Module {
    /// Moves reads up ([the head of this file](self)) and says how many. Nothing is moved if too much would then be alive at once.
    pub(crate) fn lean_early_reads(&mut self) -> usize {
        if self.blocks.is_empty() || self.blocks.len() > 4096 {
            return 0;
        }
        let effects = self.lean_effects();
        let tree = self.lean_dominator_tree();
        let after = self.never_passed_without(&tree);
        let loops = loops_of(&tree);
        let count = self.insts.len();
        let (mut home, mut may, mut reads) = (vec![usize::MAX; count], vec![false; count], Vec::new());
        // Per block: where its first and its last write stand.
        let mut writes = vec![None::<(usize, usize)>; self.blocks.len()];
        let mut waits = vec![0usize; self.blocks.len()];
        for &b in &tree.order {
            for &p in &self.blocks[b].phis {
                home[p as usize] = b;
            }
            for (at, &i) in self.blocks[b].body.iter().enumerate() {
                home[i as usize] = b;
                let mut write = false;
                match &self.insts[i as usize].op {
                    // (A whole number divided by 0 is nothing DXIL defines: it stays behind whatever asks for that.)
                    Op::Bin(Bin::UDiv | Bin::SDiv | Bin::URem, ..) => may[i as usize] = self.lean_int_bits(self.insts[i as usize].ty).is_none(),
                    Op::Bin(..) | Op::Cast(..) | Op::Cmp(..) | Op::Select(..) | Op::Extract(..) => may[i as usize] = true,
                    Op::Call(f, _) => {
                        let name = self.funcs[*f as usize].name.as_str();
                        match effects[*f as usize] {
                            Effect::Pure => may[i as usize] = !name.contains("andle"),
                            Effect::Reads => {
                                waits[b] += 1;
                                if ["rawBufferLoad", "bufferLoad", "textureLoad", "sampleLevel", "sampleCmpLevelZero", "textureGather"]
                                    .iter()
                                    .any(|n| name.strip_prefix("dx.op.").is_some_and(|x| x.split('.').next() == Some(n)))
                                {
                                    may[i as usize] = true;
                                    reads.push(i);
                                }
                            }
                            Effect::Lanes => {}
                            Effect::Writes => write = true,
                        }
                    }
                    // (The group's own memory is no resource, but its reads stay, and so do those of the program's own.)
                    Op::Store(..) | Op::AtomicRmw(..) | Op::CmpXchg(..) | Op::Load(..) | Op::Gep(..) | Op::Phi(..) => {}
                }
                if write {
                    writes[b] = Some((writes[b].map_or(at, |w| w.0), at));
                }
            }
        }
        let mut p = Places { m: self, tree, home, may, to: FxHashMap::default() };
        let mut known = FxHashMap::default();
        let mut moved = Vec::new();
        for &i in &reads {
            let b = p.home[i as usize];
            let first = p.earliest(i, &mut known);
            let at = |b: usize, i: u32| p.m.blocks[b].body.iter().position(|&x| x == i).unwrap_or(0);
            if first == b || writes[b].is_some_and(|w| w.0 < at(b, i)) {
                continue;
            }
            let still = matches!(&p.m.insts[i as usize].op, Op::Call(_, args) if args.get(1).is_some_and(|&view| p.m.read_only_view(view)));
            // Up the blocks every way to `b` passes, with all that lies on the ways between in `seen`.
            let mut seen = vec![false; p.m.blocks.len()];
            let (mut between, mut best, mut x) = (0, None, b);
            while x != first {
                x = p.tree.idom[x];
                if !Self::lean_dominates(&after, b, x) {
                    break;
                }
                let mut stack: Vec<usize> = if seen[b] { Vec::new() } else { p.tree.preds[b].clone() };
                stack.extend((0..seen.len()).filter(|&s| seen[s]).flat_map(|s| p.tree.preds[s].iter().copied()));
                let mut wrote = false;
                while let Some(s) = stack.pop() {
                    if s != x && !seen[s] {
                        seen[s] = true;
                        wrote |= writes[s].is_some();
                        between += waits[s];
                        stack.extend(&p.tree.preds[s]);
                    }
                }
                if wrote {
                    break;
                }
                if loops[x].iter().all(|l| loops[b].contains(l)) && (still || loops[x].len() == loops[b].len()) && between + waits[x] > 0 {
                    best = Some(x);
                }
            }
            if let Some(x) = best {
                p.place(i, x);
                moved.push((i, x));
            }
        }
        // What is taken out of a read goes with it, or nobody sees how much is alive.
        let lifted: FxHashMap<u32, usize> = moved.iter().copied().collect();
        for b in p.tree.order.clone() {
            for i in p.m.blocks[b].body.iter().copied() {
                if let Op::Extract(V::Inst(of), _) = p.m.insts[i as usize].op
                    && let Some(&x) = lifted.get(&of)
                {
                    p.place(i, x);
                }
            }
        }
        let to = p.to;
        if moved.is_empty() {
            return 0;
        }
        let before = self.lean_peak_live_scalars();
        let was: Vec<Vec<u32>> = self.blocks.iter().map(|b| b.body.clone()).collect();
        self.stand_at(&to, &writes);
        if self.lean_peak_live_scalars() > (before + before / 10).max(ROOMY) {
            self.blocks.iter_mut().zip(was).for_each(|(b, body)| b.body = body);
            return 0;
        }
        moved.len()
    }

    /// Puts each instruction of `to` in its block: as soon as what it is made of is there, and behind the block's last write.
    fn stand_at(&mut self, to: &FxHashMap<u32, usize>, writes: &[Option<(usize, usize)>]) {
        let mut come: FxHashMap<usize, Vec<u32>> = FxHashMap::default();
        for (&i, &b) in to {
            come.entry(b).or_default().push(i);
        }
        for b in 0..self.blocks.len() {
            let body = std::mem::take(&mut self.blocks[b].body);
            let mut rest = come.remove(&b).unwrap_or_default();
            rest.sort_unstable();
            // What stands in this block and is not there yet.
            let mut absent: HashSet<u32> = body.iter().copied().filter(|i| !to.contains_key(i)).chain(rest.iter().copied()).collect();
            let from = writes[b].map_or(0, |w| w.1 + 1);
            let mut out = Vec::with_capacity(body.len() + rest.len());
            for at in 0..=body.len() {
                while at >= from && !rest.is_empty() {
                    let ready: Vec<u32> = rest
                        .iter()
                        .copied()
                        .filter(|&i| {
                            let mut all = true;
                            for_each_operand(&self.insts[i as usize].op, |v| all &= !matches!(v, V::Inst(o) if absent.contains(&o)));
                            all
                        })
                        .collect();
                    if ready.is_empty() {
                        break;
                    }
                    rest.retain(|i| !ready.contains(i));
                    ready.iter().for_each(|i| {
                        absent.remove(i);
                    });
                    out.extend(ready);
                }
                if let Some(&i) = body.get(at)
                    && !to.contains_key(&i)
                {
                    absent.remove(&i);
                    out.push(i);
                }
            }
            debug_assert!(rest.is_empty(), "block {b}");
            self.blocks[b].body = out;
        }
    }

    /// Per block: the next one that every way from it to the program's end passes (immediate postdominators; the entry of the tree is a block more
    /// than there are, the end). A loop's way out by its hard bound does not count.
    fn never_passed_without(&self, tree: &Tree) -> Vec<usize> {
        let n = self.blocks.len();
        let out = |b: usize| -> Vec<usize> {
            let term = self.blocks[b].term;
            if let Some(Term::CondBr(V::Inst(c), t, f)) = term
                && let Op::Cmp(pred::IULT, V::Inst(x), k) = self.insts[c as usize].op
                && self.int_value(k).is_some_and(|k| k >= BOUND)
                && let Op::Bin(Bin::Add, _, one) = self.insts[x as usize].op
                && self.int_value(one) == Some(1)
                && matches!(self.blocks[f].term, Some(Term::Ret))
                && self.blocks[f].body.is_empty()
            {
                return vec![t];
            }
            let to = successors(term);
            if to.is_empty() { vec![n] } else { to.to_vec() }
        };
        let mut ways = vec![Vec::new(); n + 1];
        for &b in &tree.order {
            for s in out(b) {
                ways[s].push(b);
            }
        }
        // Reverse postorder from the end, against the arrows.
        let (mut seen, mut post, mut stack) = (vec![false; n + 1], Vec::new(), vec![(n, 0usize)]);
        seen[n] = true;
        while let Some(top) = stack.last_mut() {
            let (b, k) = *top;
            top.1 += 1;
            match ways[b].get(k) {
                Some(&s) if !seen[s] => {
                    seen[s] = true;
                    stack.push((s, 0));
                }
                Some(_) => {}
                None => {
                    post.push(b);
                    stack.pop();
                }
            }
        }
        post.reverse();
        let mut number = vec![usize::MAX; n + 1];
        post.iter().enumerate().for_each(|(k, &b)| number[b] = k);
        let mut next = vec![usize::MAX; n + 1];
        next[n] = n;
        let mut changed = true;
        while changed {
            changed = false;
            for &b in &post[1..] {
                let mut new = usize::MAX;
                for s in out(b).into_iter().filter(|&s| next[s] != usize::MAX) {
                    if new == usize::MAX {
                        new = s;
                        continue;
                    }
                    let (mut x, mut y) = (s, new);
                    while x != y {
                        while number[x] > number[y] {
                            x = next[x];
                        }
                        while number[y] > number[x] {
                            y = next[y];
                        }
                    }
                    new = x;
                }
                if next[b] != new {
                    next[b] = new;
                    changed = true;
                }
            }
        }
        next
    }
}

/// Per block: the heads of the loops it is in.
fn loops_of(tree: &Tree) -> Vec<Vec<usize>> {
    let mut of = vec![Vec::new(); tree.preds.len()];
    for &head in &tree.order {
        let mut stack: Vec<usize> = tree.preds[head].iter().copied().filter(|&p| Module::lean_dominates(&tree.idom, head, p)).collect();
        if stack.is_empty() {
            continue;
        }
        of[head].push(head);
        while let Some(b) = stack.pop() {
            if of[b].last() != Some(&head) {
                of[b].push(head);
                stack.extend(&tree.preds[b]);
            }
        }
    }
    of
}
