//! The normals of the concrete road (`by_hash::ROAD`), read with gradients of their own.
use super::super::{Attr, Bin, FxHashMap, Module, Op, V};

impl Module {
    /// The road material reads the normals of its four layers each in a branch of its own, all at one of the same two parallax-corrected
    /// coordinate pairs. Neighbouring pixels can leave out different layers, so the gradient such a read makes for itself can take a pixel
    /// that never made the coordinates: a steep normal on a single pixel, which flashes under headlights. Here the gradients of both pairs
    /// are made where the pairs join, above every branch, and each read takes those of the pair it selects.
    ///
    /// The lowering marks the reads by what stands as their level clamp, which they have none of: how much longer the gradients are to be
    /// (`Lower::road_scale`). That lives on with the read through every pass before this one, and goes here in any case. Whether the four
    /// were as expected; if not, they read as they always did.
    ///
    /// To be called after every pass that moves or merges a value, so that the gradients stay at the join they are made in. Adapted from
    /// rison1337's work for VODKA (#1566).
    pub(crate) fn road_normal_gradients(&mut self) -> bool {
        let Some(&sample) = self.func_ids.get("dx.op.sample.f32") else { return false };
        let reached = self.reached();
        let mut joins = FxHashMap::default();
        let mut reads = Vec::new();
        for (block, b) in self.blocks.iter().enumerate().filter(|(b, _)| reached[*b]) {
            joins.extend(b.phis.iter().map(|&id| (V::Inst(id), block)));
            for (at, &id) in b.body.iter().enumerate() {
                if let Op::Call(f, args) = &self.insts[id as usize].op
                    && let (true, &[.., x, y, _, _, _, _, _, scale]) = (*f == sample, args.as_slice())
                    && !self.undef_value(scale)
                {
                    reads.push((block, at, id, [x, y], scale));
                }
            }
        }
        let float = self.float();
        let undef = self.undef(float);
        for &(_, _, id, ..) in &reads {
            if let Op::Call(_, args) = &mut self.insts[id as usize].op {
                *args.last_mut().expect("the clamp") = undef;
            }
        }

        let mut sites = Vec::new();
        for (block, at, id, [x, y], scale) in reads {
            let (Some(&Op::Select(cond, u, s)), Some(&Op::Select(other, v, t))) = (self.op_of(x), self.op_of(y)) else { return false };
            let uv = [u, v, s, t];
            let Some(&join) = joins.get(&u) else { return false };
            if cond != other || uv.iter().any(|x| joins.get(x) != Some(&join)) {
                return false;
            }
            sites.push((block, at, id, cond, join, uv, scale));
        }
        let &[(.., join, uv, _), _, _, _] = sites.as_slice() else { return false };
        let idom = self.dominator_tree().idom;
        if !sites.iter().all(|&(block, .., j, pairs, _)| j == join && pairs == uv && block != join && Self::dominates(&idom, join, block)) {
            return false;
        }

        // At the end of the join's body: below its phis, above its branch. (Along x and along y, both fine.)
        let gradients = [85, 86].map(|fine| uv.map(|x| self.emit_dx_op(join, "unary.f32", Attr::ReadNone, float, fine, &[x])));
        // From the last read of a block to its first: `at` stays right.
        for &(block, at, id, cond, _, _, scale) in sites.iter().rev() {
            let rest = self.blocks[block].body.split_off(at);
            let axes = gradients.map(|[u, v, s, t]| {
                let [x, y] = [(u, s), (v, t)].map(|(of, or)| {
                    let one = self.select(block, cond, of, or);
                    self.bin(block, Bin::Mul, one, scale)
                });
                [x, y, undef]
            });
            let Op::Call(_, args) = &self.insts[id as usize].op else { unreachable!() };
            // The same arguments, with the gradients before the level clamp.
            let mut args = args[1..].to_vec();
            args.splice(9..9, axes.into_iter().flatten());
            let ret = self.insts[id as usize].ty;
            let V::Inst(read) = self.emit_dx_op(block, "sampleGrad.f32", Attr::ReadOnly, ret, 63, &args) else { unreachable!() };
            // The read keeps its number: what extracts from it stands.
            self.blocks[block].body.pop();
            self.insts[id as usize].op = self.insts[read as usize].op.clone();
            self.blocks[block].body.extend(rest);
        }
        // (The validator refuses a declaration nothing calls.)
        self.drop_unused_functions();
        true
    }
}

#[cfg(test)]
mod tests {
    use super::super::super::{Term, pred};
    use super::*;
    use crate::emit::shader::Shader;

    const SAMPLE: &str = "dx.op.sample.f32";
    const GRAD: &str = "dx.op.sampleGrad.f32";

    /// How a program differs from the road material.
    #[derive(Clone, Copy, Debug, PartialEq)]
    enum Shape {
        Road,
        /// One layer selects its two coordinates by different conditions.
        MixedSelect,
        /// One layer swaps the two coordinates.
        SwappedPair,
        /// One layer is read in the join itself, not below it.
        InJoin,
        Layers(usize),
    }

    struct Road {
        s: Shader,
        join: usize,
        uv: [V; 4],
        /// Block, read, the condition of its coordinates and its scale.
        sites: Vec<(usize, V, V, V)>,
    }

    /// Two coordinate pairs that join below a branch, then layers that are each read in a branch of their own, as the road material does.
    fn road(shape: Shape) -> Road {
        let mut s = Shader::new(true);
        let f32t = s.t.f32;
        s.samplers = 1;
        let entry = s.entry;
        let (zero, undef_i, undef) = (s.m.i32(0), s.m.undef(s.t.i32), s.m.undef(f32t));
        let input = [0, 1, 2, 3].map(|c| {
            let (col, id) = (s.m.i8(c), s.m.i32(0));
            s.op(entry, "loadInput.f32", Attr::ReadNone, f32t, 4, &[id, zero, col, undef_i])
        });
        let image = s.table_handle(crate::emit::shader::Class::Srv, 0, (2, 0x409));
        let sampler = s.sampler_handle(entry, 0);
        let k = |s: &mut Shader, x: f32| s.m.f32(x.to_bits());
        let (left, right, join) = (s.m.new_block(), s.m.new_block(), s.m.new_block());
        let half = k(&mut s, 0.5);
        let steep = s.m.cmp(entry, pred::OGT, input[2], half);
        s.m.terminate(entry, Term::CondBr(steep, left, right));
        let arms = [left, right].map(|b| {
            let uv = [0, 1, 2, 3].map(|n| {
                let by = k(&mut s, 0.25 * (n + 1 + b) as f32);
                s.m.bin(b, Bin::Mul, input[n % 2], by)
            });
            s.m.terminate(b, Term::Br(join));
            uv
        });
        let uv = [0, 1, 2, 3].map(|n| {
            let phi = s.m.phi(join, f32t);
            s.m.set_phi(phi, vec![(arms[0][n], left), (arms[1][n], right)]);
            phi
        });
        let layers = if let Shape::Layers(n) = shape { n } else { 4 };
        let (mut at, mut sites) = (join, Vec::new());
        for n in 0..layers {
            let odd = n + 1 == layers;
            let in_join = n == 0 && shape == Shape::InJoin;
            let (layer, next) = if in_join { (at, at) } else { (s.m.new_block(), s.m.new_block()) };
            let edge = k(&mut s, 0.1 * (n + 1) as f32);
            if !in_join {
                let weight = s.m.cmp(at, pred::OGT, input[3], edge);
                s.m.terminate(at, Term::CondBr(weight, layer, next));
            }
            let cond = s.m.cmp(layer, pred::OLT, input[2], edge);
            let other = if odd && shape == Shape::MixedSelect { s.m.cmp(layer, pred::OLT, input[3], edge) } else { cond };
            let mut xy = [s.m.select(layer, cond, uv[0], uv[2]), s.m.select(layer, other, uv[1], uv[3])];
            if odd && shape == Shape::SwappedPair {
                xy.swap(0, 1);
            }
            let scale = k(&mut s, 1.0 + n as f32);
            let read = s.op(layer, "sample.f32", Attr::ReadOnly, s.t.res_ret, 60, &[image, sampler, xy[0], xy[1], undef, undef, zero, zero, undef_i, scale]);
            sites.push((layer, read, cond, scale));
            if !in_join {
                s.m.terminate(layer, Term::Br(next));
                at = next;
            }
        }
        // (A read of nobody's: it has no mark and stays.)
        s.op(at, "sample.f32", Attr::ReadOnly, s.t.res_ret, 60, &[image, sampler, input[0], input[1], undef, undef, zero, zero, undef_i, undef]);
        s.m.terminate(at, Term::Ret);
        Road { s, join, uv, sites }
    }

    /// The arguments of the call of `name` that `v` is.
    fn args_of<'a>(m: &'a Module, v: V, name: &str) -> Option<&'a [V]> {
        match m.op_of(v)? {
            Op::Call(f, args) if m.funcs[*f as usize].name == name => Some(args),
            _ => None,
        }
    }

    fn count(m: &Module, name: &str) -> usize {
        m.blocks.iter().flat_map(|b| &b.body).filter(|&&i| args_of(m, V::Inst(i), name).is_some()).count()
    }

    #[test]
    fn each_layer_takes_the_gradients_of_the_pair_it_selects() {
        let Road { mut s, join, uv, sites } = road(Shape::Road);
        let before: Vec<Vec<V>> = sites.iter().map(|r| args_of(&s.m, r.1, SAMPLE).expect("a read").to_vec()).collect();
        let body = s.m.blocks[join].body.clone();
        assert!(s.m.road_normal_gradients());
        let m = &s.m;
        // Eight derivatives at the end of the join, and nothing else moved there.
        assert_eq!((&m.blocks[join].body[..body.len()], m.blocks[join].body.len()), (&body[..], body.len() + 8));
        let gradients_of = |x: V| {
            [85, 86].map(|fine| {
                let made = |&v: &V| args_of(m, v, "dx.op.unary.f32").is_some_and(|a| m.int_value(a[0]) == Some(fine) && a[1] == x);
                m.blocks[join].body.iter().map(|&i| V::Inst(i)).find(made).expect("a gradient")
            })
        };
        let [du, dv, ds, dt] = uv.map(gradients_of);
        assert_eq!((count(m, SAMPLE), count(m, GRAD)), (1, 4));
        for (&(block, read, cond, scale), old) in sites.iter().zip(&before) {
            let V::Inst(id) = read else { unreachable!() };
            let at = m.blocks[block].body.iter().position(|&i| i == id).expect("the read in its branch");
            let args = args_of(m, read, GRAD).expect("a read with gradients");
            assert_eq!((args.len(), &args[1..10]), (17, &old[1..10]), "views, coordinates and offsets are as they were");
            assert!(m.undef_value(args[16]), "the mark is still there");
            for axis in 0..2 {
                let g = &args[10 + 3 * axis..13 + 3 * axis];
                for (x, yes, no) in [(g[0], du, ds), (g[1], dv, dt)] {
                    let V::Inst(i) = x else { panic!("a product") };
                    assert!(m.blocks[block].body[..at].contains(&i));
                    let Some(&Op::Bin(Bin::Mul, one, by)) = m.op_of(x) else { panic!("a product") };
                    let Some(&Op::Select(c, a, b)) = m.op_of(one) else { panic!("a select") };
                    assert_eq!((c, a, b, by), (cond, yes[axis], no[axis], scale));
                }
                assert!(m.undef_value(g[2]));
            }
        }
        // A second look finds nothing left to do.
        assert!(!s.m.road_normal_gradients());
    }

    #[test]
    fn other_shapes_read_as_ever_and_lose_the_mark() {
        for shape in [Shape::MixedSelect, Shape::SwappedPair, Shape::InJoin, Shape::Layers(3), Shape::Layers(5)] {
            let Road { mut s, sites, .. } = road(shape);
            assert!(!s.m.road_normal_gradients(), "{shape:?}");
            assert_eq!((count(&s.m, SAMPLE), count(&s.m, GRAD)), (sites.len() + 1, 0), "{shape:?}");
            assert!(sites.iter().all(|r| s.m.undef_value(args_of(&s.m, r.1, SAMPLE).expect("a read")[10])), "{shape:?}");
        }
    }
}
