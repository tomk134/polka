// 6d7fe7745ab9c6d8, compute: CS_RaytraceVBuffer_RayBinning_ShaderBinning_Mixed_WithFar.
// Traces the reflection rays (near structure, then the far one), looks whether the hit is on the screen already, and sorts what is not into bins by material.
// Written anew by hand from the listing of the translated program. What the buffers mean was learned with the help of the hand versions
// of Tequila and Suspect/Darner (GPL-3.0); this file is under GPL-3.0 as well.
// - One loop over the two structures, words that belong together are loaded together, one addition for each bin of a wave (WaveMatch) in place of loops over lanes.
// - Wants (n1.13) are stored by one wave at a time for each bin, see "held".
ByteAddressBuffer slots : register(t252, space1);
ByteAddressBuffer shifts : register(t253, space1);
RaytracingAccelerationStructure scene_far : register(t248, space1);
RaytracingAccelerationStructure scene_near : register(t249, space1);
RaytracingAccelerationStructure scene_shell : register(t250, space1);
RWByteAddressBuffer rt_pool : register(u254, space1);
RWByteAddressBuffer rt_instances_far : register(u248, space1);
RWByteAddressBuffer rt_instances_near : register(u249, space1);
SamplerState s_trilinear : register(s0);
SamplerState s_point : register(s1);
cbuffer User : register(b0) { uint4 ud[5]; };

static uint t0_at, t1_at;
uint slot0(uint e) { return min(slots.Load(t0_at + e * 4), 999999u); }
uint slot1(uint e) { return min(slots.Load(t1_at + e * 4), 999999u); }

struct Raw
{
    uint slot, shift;
    uint Load(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b.Load(at + shift); }
    uint2 Load2(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b.Load2(at + shift); }
    uint3 Load3(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b.Load3(at + shift); }
    uint4 Load4(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b.Load4(at + shift); }
    uint LoadN(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[NonUniformResourceIndex(slot)]; return b.Load(at + shift); }
    uint2 LoadN2(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[NonUniformResourceIndex(slot)]; return b.Load2(at + shift); }
    uint4 LoadN4(uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[NonUniformResourceIndex(slot)]; return b.Load4(at + shift); }
};
Raw raw(uint slot) { Raw r; r.slot = slot; r.shift = shifts.Load(slot * 4); return r; }

struct Rows
{
    uint slot, at;
    uint4 u(uint row) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b.Load4(at + row * 16); }
    float4 f(uint row) { return asfloat(u(row)); }
};
Rows rows(uint word)
{
    Rows r; bool h = int(word) < 0;
    r.slot = min(h ? 606783u : word, 999999u); r.at = h ? word << 4 : 0u; return r;
}

static uint mode;       // 0, 1 or 2
static Raw records;     // 116 bytes for each geometry of the structures

// The three corners of a triangle in the title's packed index buffer
uint3 corners(Raw ib, uint prim)
{
    uint2 head = ib.LoadN2(0);
    uint base = ((head.x << 4) & 2097136u) | 12u;
    uint t = ib.LoadN(min(base + (prim << 2), 2147483584u));
    uint2 block = ib.LoadN2(((t >> 19) << 2) | 12u);
    uint at = base + (head.y << 2) + (((block.y & 65535u) | ((block.x << 2) & 65536u)) << 1);
    uint3 a = at + (uint3(t << 1, t >> 6, t >> 13) & 254u);
    uint3 w = uint3(ib.LoadN(min(a.x & 2147483644u, 2147483584u)), ib.LoadN(min(a.y & 2147483644u, 2147483584u)), ib.LoadN(min(a.z & 2147483644u, 2147483584u)));
    return select((a & 2u) != 0u, w >> 16, w & 65535u);
}

// Alpha of a candidate
float alpha(uint rec, uint4 r0, uint prim, float2 bary, float t, float cone, bool fixed_lod)
{
    uint4 r68 = records.Load4(rec + 68);
    uint r52 = records.Load(rec + 52);
    uint uv_word = records.Load(rec + 16);
    uint3 v = corners(raw(min(r0.w & 134217727u, 606782u)), prim);
    if ((r0.y & 64u) != 0u) v = v.zyx;
    Raw ub = raw(min(uv_word & 134217727u, 606782u));
    uint fmt = ub.LoadN(12);
    uint stride = (fmt >> 3) & 60u;
    uint3 at = v * stride + ((fmt >> 7) & 33554428u);
    precise float2 a, b, c;
    if ((fmt & 15u) == 2u)
    {
        a = asfloat(ub.LoadN2(at.x)); b = asfloat(ub.LoadN2(at.y)); c = asfloat(ub.LoadN2(at.z));
    }
    else
    {
        float scale = asfloat(ub.LoadN(124));
        uint3 w = uint3(ub.LoadN(at.x), ub.LoadN(at.y), ub.LoadN(at.z));
        a = scale * max(float2(int2(w.x << 16, w.x) >> 16) / 32767.0, -1.0);
        b = scale * max(float2(int2(w.y << 16, w.y) >> 16) / 32767.0, -1.0);
        c = scale * max(float2(int2(w.z << 16, w.z) >> 16) / 32767.0, -1.0);
    }
    precise float2 uv = asfloat(r68.zw) + asfloat(r68.xy) * (bary.y * c + (((1.0 - bary.x) - bary.y) * a + bary.x * b));
    Texture2D<float4> tex = ResourceDescriptorHeap[NonUniformResourceIndex(min(r52 & 134217727u, 606782u))];
    float lod = 3.0;
    if (!fixed_lod)
    {
        uint w, h, l; tex.GetDimensions(0, w, h, l);
        precise float foot = cone * t;
        lod = min(max(0.0, log2(foot + foot) + 7.0), max(0.0, (log2(min(float(w), float(h))) + -1.0) + -5.0));
    }
    return tex.SampleLevel(s_trilinear, uv, lod).w;
}

precise float3 unoct(uint w)
{
    precise float2 e = ((float2(w & 4095u, (w >> 12) & 4095u) * 0.00024420025874860585) * 2.0) + -1.0;
    precise float z = (1.0 - abs(e.x)) - abs(e.y);
    float s = saturate(-z);
    e += select(e >= 0.0, -s, s);
    precise float r = rsqrt(z * z + (e.x * e.x + e.y * e.y));
    return float3(e, z) * r;
}

static const uint M = 0xffffff;
float noise(uint2 p, uint k)
{
    uint a0 = (p.x & M) * 12616645u + 1013904223u, b0 = (p.y & M) * 12616645u + 1013904223u, c0 = k * 12616645u + 1013904223u;
    uint a = (c0 & M) * (b0 & M) + a0, b = (a & M) * (c0 & M) + b0, c = (b & M) * (a & M) + c0;
    return float((((c >> 12) ^ (c & M)) * ((b >> 12) ^ (b & M)) + ((a >> 12) ^ a)) & M);
}

// Marks the light probe that lies nearest around a point, against direction d
void mark_probe(Raw cas, precise float3 p, precise float3 d)
{
    uint last = cas.Load(1840) - 1u, c = 0;
    precise float3 q;
    [loop] for (;; ++c)
    {
        float4 o = asfloat(cas.Load4(1588 + c * 16)); float sz = asfloat(cas.Load(1680 + c * 16));
        q = mad(float3(o.ww, sz), p, o.xyz);
        if (all(abs(q) < 1.0) || c >= last || c >= 64u) break;
    }
    if (any(abs(q) > 1.0)) return;
    uint2 n = cas.Load2(1420);
    float3 size = float3(n.xx, n.y);
    precise float3 h = mad(q, 0.5, 0.5);
    precise float3 f = h * size;
    int3 i0 = int3(mad(size, h, -0.5));
    precise float best = 0.0; int3 at = -1;
    [loop] for (uint k = 0; k < 8u; ++k)
    {
        int3 i = i0 + int3(k >> 2, (k >> 1) & 1u, k & 1u);
        if (any(uint3(i) >= n.xxy) || any(i < 0)) continue;
        precise float3 v = (0.5 - f) + float3(i);
        precise float r = rsqrt(mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)));
        precise float3 u = v * r;
        precise float w = min(max(mad(u.z, -d.z, mad(-d.x, u.x, -(d.y * u.y))), 0.0), 1.0);
        if (w > best) { at = i; best = w; }
    }
    if (at.x == -1) return;
    RWBuffer<uint> marks = ResourceDescriptorHeap[slot1(12)];
    marks[min(((at.x + n.x * c) * n.x + at.y) * n.y + at.z, 134217727u)] = 64u;
}

// A triangle's normal in its own space from the renderer's copy of the positions; false when there is none
bool triangle_normal(uint copy, uint geometry, uint primitive, out precise float3 n)
{
    n = 0.0;
    if (copy == ~0u) return false;
    uint geometries = rt_pool.Load(copy);
    if (geometry >= geometries) return false;
    uint2 first = rt_pool.Load2(copy + 4u + 4u * geometry);
    if (primitive >= first.y - first.x) return false;
    uint at = copy + 8u + 4u * geometries + 36u * (first.x + primitive);
    precise float3 p0 = asfloat(rt_pool.Load3(at)), a = asfloat(rt_pool.Load3(at + 12)) - p0, b = asfloat(rt_pool.Load3(at + 24)) - p0;
    a *= rsqrt(a.x * a.x + a.y * a.y + a.z * a.z);
    b *= rsqrt(b.z * b.z + (b.x * b.x + b.y * b.y));
    precise float3 c = float3(a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x);
    n = c * rsqrt(c.z * c.z + (c.x * c.x + c.y * c.y));
    return true;
}

uint half_bits(uint f)
{
    uint m = f & 2147483647u, e = m >> 23;
    if (m > 2139095040u) return ((f >> 13) & 511u) | 32256u;
    if (m < 947912704u)
    {
        uint s = min(126u - e, 31u), v = e == 0u ? 0u : (f & 8388607u) | 8388608u, q = v >> s, g = (s + 31u) & 31u;
        return ((uint((((1u << g) + 16777215u) & v) != 0u) | (q & 1u)) & (v >> g)) + q;
    }
    uint r = m - 939520001u + ((f >> 13) & 1u);
    return m == 2139095040u || r > 260046847u ? 31744u : r >> 13;
}

float3 unpack9(uint w) { return float3(uint3(w, w >> 9, w >> 18) & 510u); }
float3 signs9(uint w) { return asfloat((uint3(w, w >> 9, w >> 18) << 31) | 1065353216u); }

#define NO_HEIGHT asfloat(3296329728u)

[WaveSize(32)] [numthreads(32, 1, 1)]
void main(uint lane : SV_GroupIndex, uint3 gid : SV_GroupID)
{
    t0_at = (ud[1].x >> 5) << 2; t1_at = (ud[1].y >> 5) << 2; mode = ud[1].z;
    uint bin_a = 65535u, bin_b = 65535u;
    Buffer<uint> tiles = ResourceDescriptorHeap[slot1(2)];
    uint tile = tiles[min(ud[3].x + gid.x, 134217727u)];
    [branch] if (((tile >> 27) - 1u) >= lane)
    {
        Buffer<uint> rays = ResourceDescriptorHeap[slot1(3)];
        uint packed = rays[min((tile & 134217727u) + lane, 134217727u)];
        uint2 px = uint2(packed & 65535u, packed >> 16), full = px;
        RWTexture2D<uint> ray_words = ResourceDescriptorHeap[slot1(20)];
        uint ray = ray_words[px];
        Rows view = rows(slots.Load(t0_at + 129 * 4));
        uint m = min(mode, 2u);
        float4 view_m = view.f(m), view_f = view.f(3 + m);
        if (view_m.x != view_f.x)
        {
            uint2 o = uint2(uint(round(view_m.z * view_f.x)) * px.x, uint(round(view_m.w * view_f.y)) * px.y);
            uint y0 = o.y * 1664525u + 1013904223u, x0 = (y0 + o.x) * 1664525u + 1013904223u;
            y0 = x0 * 1664525u + y0; y0 ^= y0 >> 16; x0 ^= x0 >> 16;
            x0 = y0 * 1664525u + x0; y0 = x0 * 1664525u + y0;
            uint2 j = view.u(32 + m).xy;
            full = uint2(((((x0 >> 16) ^ x0) + j.x) & 1u) + o.x, ((((y0 >> 16) ^ y0) + j.y) & 1u) + o.y);
        }
        [branch] if (ray != ~0u && (ray & 536870912u) == 0u && (ray >> 31) != 0u)
        {
            uint type = ray >> 30;
            Raw cam = raw(slot1(6)); Raw cas = raw(slot0(25)); records = raw(slot0(18));
            Texture2D<float> depths = ResourceDescriptorHeap[slot1(10)];
            float depth = depths.Load(int3(px, 0));
            uint4 row44 = view.u(44);
            float2 inv = asfloat(cam.Load2(76));   // 76 the width's, 80 the height's
            float4 c16 = asfloat(cam.Load4(16)), c32 = asfloat(cam.Load4(32)); float c48 = asfloat(cam.Load(48));
            precise float2 clip = float2(((float(full.x) + 0.5) * inv.x) * 2.0 + -1.0, 1.0 - ((float(full.y) + 0.5) * inv.y) * 2.0);
            precise float3 far_dir = float3((c16.y * clip.y + clip.x * c16.x) + c16.z, (c32.x * clip.y + clip.x * c16.w) + c32.y, (clip.y * c32.w + clip.x * c32.z) + c48);
            precise float3 N = unoct(ray);
            precise float3 V = far_dir * -rsqrt(far_dir.z * far_dir.z + (far_dir.y * far_dir.y + far_dir.x * far_dir.x));
            precise float nv = N.z * -V.z + (N.x * -V.x - N.y * V.y); nv = nv + nv;
            precise float3 D = -V - N * nv;
            precise float3 P = depth * far_dir; P = P - P * 0.0005000000237487257;

            bool alpha_bit = (ray & 134217728u) != 0u;
            uint counts = mode == 2u ? row44.w : mode == 1u ? row44.z : row44.y;
            uint2 lohi = uint2(counts & 255u, (counts >> 8) & 255u);
            if (alpha_bit && mode == 0u && type != 3u) lohi = uint2(lohi != 0u);
            precise float hi = lohi.y;
            uint budget = uint(ceil(hi + (float(lohi.x) - hi) * saturate(depth * (1.0 / f16tof32(counts >> 16)))));
            bool alpha_on = alpha_bit && budget != 0u && (((1u << (mode & 31u)) & 2147483647u) & view.u(38).z) != 0u;
            float cone = mode == 0u ? view.f(10).w : mode == 1u ? view.f(23).x : view.f(39).z;
            float radius = asfloat(cas.Load(1992));
            uint cap = min(view.u(26).w, 65536u);

            // What the queries find
            bool hit = false, capped = false, was_far = false, near = false;
            uint zone = 31u, decal = 0u, volume = 0u, bit15 = 0u;
            precise float T = 10000.0, start = 0.0;
            uint geom = 0, prim = 0, inst = 0, contrib = 0; bool front = false; float2 bary = 0.0;
            RayQuery<RAY_FLAG_CULL_BACK_FACING_TRIANGLES> rq;
            [branch] if (all(isfinite(P)) && all(isfinite(D)))
            {
                precise float pp = P.z * P.z + (P.y * P.y + P.x * P.x);
                near = !(sqrt(pp) > abs(radius));
                bool m2 = mode == 2u;
                float zone_t = 10000.0, decal_t = 10000.0, volume_t = 10000.0, mark_t = 10000.0;
                uint tests = 0, passes = 0;
                uint mask = m2 ? 197u : 213u;
                bool second = !near;
                RayDesc rd; rd.TMin = 0.0; rd.Direction = D; rd.Origin = P; rd.TMax = 10000.0;
                [loop] for (uint part = 0; part < 2u; ++part)
                {
                    if (part == 0u ? !near : !second) continue;
                    if (part == 0u) rq.TraceRayInline(scene_near, 0, mask, rd); else rq.TraceRayInline(scene_far, 0, mask, rd);
                    passes = 0; capped = false;
                    [loop] while (rq.Proceed())
                    {
                        if (++passes >= cap) { rq.Abort(); capped = true; break; }
                        float t = rq.CandidateTriangleRayT();
                        uint g = rq.CandidateGeometryIndex() & 0xffffffu, con = rq.CandidateInstanceContributionToHitGroupIndex();
                        uint rec = (g + (con & 16383u)) * 116u, idx = m2 ? g + (con & 0xffffffu) : g + (con & 16383u);
                        uint4 rw = records.Load4(min(idx * 116u, 2147483584u)); uint w = rw.x;
                        uint id = rq.CandidateInstanceID();
                        bool take = false;
                        if (m2 && (w & 4096u) != 0u) { if (near) mark_t = min(mark_t, t); }
                        else if (!m2 && (w & 512u) != 0u) { if ((!near || part == 0u) && t < zone_t) { zone_t = t; zone = id & 1023u; } }
                        else if ((w & 2048u) != 0u) { if (near && t < volume_t) { volume_t = t; volume = (id & 1023u) + 1u; } }
                        else if ((w & 245760u) != 0u)
                        {
                            if (part == 0u)
                            {
                                uint b = w & 131072u; decal |= b << 14;
                                if (t < decal_t) { decal_t = t; if (b == 0u) decal = idx | ((rq.CandidatePrimitiveIndex() << 15) & 2147450880u) | (decal & 2147483648u) | 16384u; }
                            }
                        }
                        else if ((w & 512u) != 0u) { if ((!near || part == 0u) && t < zone_t) { zone_t = t; zone = id & 1023u; } }
                        else
                        {
                            take = true;
                            [branch] if (alpha_on && tests < budget && (!m2 || (id & 8388608u) != 0u))
                            {
                                uint4 r0 = rw; if (m2) r0 = records.Load4(rec);
                                bool fixed_lod = m2 && (r0.x & 7u) == 3u;
                                float cut = m2 ? 0.1 : asfloat(records.Load(rec + 84));
                                float a = alpha(rec, r0, rq.CandidatePrimitiveIndex(), rq.CandidateTriangleBarycentrics(), t, cone, fixed_lod);
                                if (!(a >= cut)) { take = false; tests += fixed_lod ? budget : 1u; }
                            }
                        }
                        if (take) rq.CommitNonOpaqueTriangleHit();
                    }
                    hit = rq.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
                    if (hit) T = rq.CommittedRayT();
                    if (part == 0u)
                    {
                        decal = decal_t < T ? decal : 0u;
                        zone = zone_t <= T ? zone : 31u;
                        if (!hit)
                        {
                            if (radius > 0.0)
                            {
                                precise float b = D.z * P.z + (D.y * P.y + D.x * P.x);
                                start = sqrt(b * b - (pp - radius * radius)) - b;
                            }
                            precise float left = 10000.0 - start;
                            if (left > 0.0)
                            {
                                second = true; was_far = true; T = left; rd.TMax = left;
                                precise float3 o = P + D * start; rd.Origin = o;
                            }
                        }
                    }
                }
                if (!near) { zone = zone_t <= T ? zone : 31u; was_far = hit || capped; }
                else
                {
                    volume = volume_t <= T ? volume : 0u;
                    bit15 = m2 ? uint(mark_t <= T) : uint(T >= 10000.0);
                }
                if (hit) { bary = rq.CommittedTriangleBarycentrics(); }
            }
            bool any_hit = hit || capped, solid = hit && !capped, far_hit = any_hit && was_far;
            precise float dist = -1.0;
            bool visible = false, shell = false;
            float2 scr = 0.0;
            float eye_z = 0.0;
            uint rec_at = 0, want = 0;
            precise float3 H = 0.0;
            [branch] if (solid)
            {
                dist = start + T;
                H = P + D * dist;
                geom = rq.CommittedGeometryIndex() & 0xffffffu; inst = rq.CommittedInstanceIndex(); prim = rq.CommittedPrimitiveIndex(); front = rq.CommittedTriangleFrontFace();
                contrib = rq.CommittedInstanceContributionToHitGroupIndex() & 0xffffffu;
                uint rec = (geom + contrib) & 16383u; rec_at = rec * 116u;
                Rows frame = rows(slots.Load(t1_at + 21 * 4));
                eye_z = frame.f(12).z;
                uint flags24 = view.u(24).x;
                float n1 = noise(full, flags24 & 8u) * 5.960464477539063e-08;
                bool on = mode != 0u || view.f(47).w > n1;
                precise float w = 0.0;
                if (ud[2].y != 0u && on)
                {
                    float4 r0 = frame.f(22), r1 = frame.f(23), r2 = frame.f(24), r3 = frame.f(25);
                    precise float4 c = r3 + (H.z * r2 + (H.x * r0 + H.y * r1));
                    precise float inv_w = 1.0 / c.w;
                    precise float2 uv = float2(((inv_w * c.x) * 0.5) + 0.5, 0.5 - ((inv_w * c.y) * 0.5));
                    scr = uv; w = c.w;
                    visible = inv_w * c.z > 0.0 && all(saturate(uv) == uv);
                }
                [branch] if (visible)
                {
                    precise float2 edge = abs(scr * 2.0 + -1.0);
                    precise float lim = (noise(full, flags24 & 7u) * -5.960464477539063e-08) * 0.10000000149011612 + (1.0 - view_f.z * 2.0);
                    precise float dv = D.z * V.z + (D.x * V.x + D.y * V.y);
                    bool faces = dv > n1 * 0.009999999776482582;
                    Texture2D<float> depth_now = ResourceDescriptorHeap[slot0(94)];
                    Texture2D<float4> normals = ResourceDescriptorHeap[slot1(9)];
                    float2 c8 = asfloat(cam.Load2(8)), size = asfloat(cam.Load2(68));
                    float4 g = depth_now.Gather(s_point, scr);
                    float3 e = normals.Load(int3(int2(scr * size), 0)).xyz;
                    precise float l = c8.x * (1.0 / ((c8.y + 1.0) - min(min(min(g.x, g.y), g.z), g.w)));
                    visible = max(edge.x, edge.y) < lim && abs(w - l) < l * 0.10000000149011612;
                    if (visible && faces)
                    {
                        uint3 b = uint3(e * 255.0);
                        precise float3 n = unoct((b.y << 8) | b.x | (b.z << 16));
                        precise float back = (-(D.y * n.y) - D.x * n.x) - D.z * n.z;
                        visible = back > 0.0;
                    }
                    [branch] if (visible)
                    {
                        if (mode == 0u && view.u(42).z == 0u)
                        {
                            Texture2D<float2> moves = ResourceDescriptorHeap[slot0(66)];
                            precise float2 before = scr + moves.SampleLevel(s_point, scr, 0.0) * inv;
                            Texture2D<float> depth_before = ResourceDescriptorHeap[slot1(8)];
                            precise float4 b = abs(depth_before.Gather(s_point, before)) + view.f(48).y;
                            precise float4 r = abs(b - l) * (1.0 / max(9.999999747378752e-06, b));
                            visible = all(saturate(before) == before) && !(min(min(min(r.x, r.y), r.z), r.w) > 0.125);
                        }
                        [branch] if (visible)
                        {
                            precise float3 n;
                            visible = triangle_normal(near && !was_far ? rt_instances_near.Load(4u * inst) : rt_instances_far.Load(4u * inst), rq.CommittedGeometryIndex(), prim, n);
                            float3x4 o = rq.CommittedObjectToWorld3x4(); float s = front ? 1.0 : -1.0;
                            precise float3 g3 = float3(s * (o[0].z * n.z + (o[0].x * n.x + o[0].y * n.y)), s * (o[1].z * n.z + (o[1].x * n.x + o[1].y * n.y)), s * (o[2].z * n.z + (o[2].x * n.x + o[2].y * n.y)));
                            precise float f = g3.z * V.z + (g3.x * V.x + g3.y * V.y);
                            visible = visible && f >= 0.10000000149011612;
                        }
                    }
                }
                [branch] if (!visible)
                {
                    uint2 w01 = records.Load2(rec_at);
                    if (w01.x < 4290772992u)
                    {
                        if (ud[2].x == 0u) bin_b = rec;
                        else if (type == 3u && (row44.x & (1u << (mode & 31u))) != 0u) bin_b = rec;
                        else bin_a = rec;
                        if ((w01.y & 272u) == 0u && ((w01.y & 512u) != 0u || alpha_bit))
                        {
                            uint k = raw(slot1(far_hit ? 0u : 5u)).LoadN(((inst << 6) & 2097088u) | 48u);
                            if ((k & 1073741824u) != 0u || (w01.x & 1u) != 0u) want = ((k >> 10) & 8191u) + 1u;
                        }
                    }
                }
                else bin_b = view.u(47).x;
            }
            else bin_b = view.u(39).x;

            // Count the bins, one addition for each bin of the wave. The buffer that says which models' textures are wanted is read by the processor and
            // seems to lie behind the bus: stores to it were the largest single cost found here, and the same few models are wanted by thousands of waves.
            // So the wave that stores one marks the count of its bin with the model (above the bits a count needs) for as long as it runs, and waves
            // that meet the mark of their model leave the store to it. A mark is taken off again; what is left are the counts. (Marks begin at 16 << 18, above
            // any count of a picture's pixels up to 4194303; none is set on a count of 131072 or more, so that a count cannot grow into a mark.)
            uint held = 0, held_at = 0; Raw list;
            {
                bool second_list = bin_a == 65535u;
                uint bin = second_list ? bin_b : bin_a;
                uint same = WaveMatch(uint2(bin | (second_list ? 2147483648u : 0u), want)).x;
                [branch] if (bin != 65535u && firstbitlow(same) == WaveGetLaneIndex())
                {
                    list = raw(slot1(second_list ? 15u : 11u));
                    RWByteAddressBuffer to = ResourceDescriptorHeap[NonUniformResourceIndex(list.slot)];
                    uint at = min(bin << 2, 2147483584u) + list.shift, n = countbits(same), old;
                    if (want == 0u) to.InterlockedAdd(at, n);
                    else
                    {
                        to.InterlockedAdd(at, n, old);
                        uint tag = (want + 15u) << 18;
                        if ((old & 4294705152u) != tag)
                        {
                            uint k = want - 1u;
                            Raw wants = raw(slot1(13));
                            ByteAddressBuffer things = ResourceDescriptorHeap[slot0(1)];
                            RWByteAddressBuffer store = ResourceDescriptorHeap[wants.slot];
                            store.Store2(wants.shift + (k << 3), uint2(things.Load(k * 68u + 24u), view.u(48).z));
                            if (old < 131072u)
                            {
                                uint was; to.InterlockedCompareExchange(at, old + n, old + n + tag, was);
                                if (was == old + n) { held = tag; held_at = at; }
                            }
                        }
                    }
                }
            }

            [branch] if (solid)
            {
                if (mode != 2u && zone != 31u)
                {
                    uint z = raw(slot0(20)).Load(zone << 2);
                    float iz = D.z != 0.0 ? 1.0 / D.z : 0.0;
                    precise float up = eye_z + mad(f16tof32(z & 65535u), 1.0, -P.z);
                    precise float s = max(9.999999747378752e-05, (up == 0.0 || iz == 0.0) ? 0.0 : up * iz);
                    mark_probe(cas, mad(s, D, P), float3(0.0, 0.0, -1.0));
                }
                [branch] if (!visible)
                {
                    mark_probe(cas, H - D * 0.25, D);
                    [branch] if (!far_hit && (ray & 268435456u) == 0u && (mode != 2u || depth < 500.0))
                    {
                        RayQuery<RAY_FLAG_FORCE_NON_OPAQUE> sq;
                        RayDesc sd; sd.Origin = P; sd.Direction = D; sd.TMin = 0.0; sd.TMax = 10000.0;
                        sq.TraceRayInline(scene_shell, 0, 255u, sd);
                        float tf = 10000.0, tb = 10000.0; uint n = 0; bool full_up = false;
                        [loop] while (sq.Proceed())
                        {
                            if (++n >= cap) { sq.Abort(); full_up = true; break; }
                            if (sq.CandidateTriangleFrontFace()) tf = min(tf, sq.CandidateTriangleRayT());
                            else sq.CommitNonOpaqueTriangleHit();
                        }
                        bool b = sq.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
                        if (b) tb = sq.CommittedRayT();
                        if (b || full_up)
                        {
                            float2 e = view.f(45).xy;
                            precise float lo = dist - e.x, hi2 = dist + e.x, lo2 = dist - e.y;
                            shell = (hi2 > tf && lo < tb) || (tb < tf && tb >= lo2);
                        }
                    }
                }
                [branch] if (mode == 0u)
                {
                    uint rat = rec_at;
                    uint4 r0 = records.Load4(rat); uint4 r20 = records.Load4(rat + 20u); uint r88 = records.Load(rat + 88u);
                    precise float3 n = 0.0;
                    [branch] if ((r0.y & 304u) == 0u)
                    {
                        [branch] if ((r0.y & 8u) == 0u && r20.x != 0u)
                        {
                            uint is = min(r0.w & 134217727u, 606782u); uint3 v;
                            if (int(r20.y) < 0) v = corners(raw(is), prim);
                            else
                            {
                                Buffer<uint> ib = ResourceDescriptorHeap[NonUniformResourceIndex(is)];
                                uint at = (r20.y & 2147483647u) + prim * 3u;
                                v = uint3(ib[min(at, 134217727u)], ib[min(at + 1u, 134217727u)], ib[min(at + 2u, 134217727u)]);
                            }
                            Buffer<uint> vb = ResourceDescriptorHeap[NonUniformResourceIndex(min(r20.x & 134217727u, 606782u))];
                            uint3 at = min((v + r20.z) * r20.w + 1u, 134217727u);
                            uint3 a = uint3(vb[at.x], vb[at.y], vb[at.z]);
                            precise float3 k = float3((1.0 - bary.x) - bary.y, bary.x, bary.y) * exp2(float3(int3(a >> 27) + -24));
                            precise float3 n0 = (unpack9(a.x) * k.x) * signs9(a.x);
                            precise float3 n1b = mad(k.y * unpack9(a.y), signs9(a.y), n0);
                            n = mad(k.z * unpack9(a.z), signs9(a.z), n1b);
                        }
                        else n = exp2(float(int(r88 >> 27) + -24)) * (unpack9(r88) * signs9(r88));
                    }
                    precise float3 m3 = min(max(abs(n), 0.0), 65408.0);
                    uint e = (asuint(max(max(max(1.52587890625e-05, m3.x), m3.y), m3.z)) + 125845504u) & 2139095040u;
                    precise float3 q = m3 + asfloat(e); uint3 b = asuint(q);
                    uint word = (n.y >= 0.0 ? 0u : 512u) | (n.z >= 0.0 ? 0u : 262144u) | (n.x >= 0.0 ? 0u : 1u) | (b.x & 510u) | (((b.z << 18) | ((e << 4) + 268435456u) | (b.y << 9)) & 4294704128u);
                    RWTexture2D<uint> out_n = ResourceDescriptorHeap[slot1(17)];
                    out_n[px] = word;
                }
            }
            RWTexture2D<float2> dists = ResourceDescriptorHeap[slot1(18)];
            dists[px] = float2(dist, dists[px].y);
            uint pixel = uint(view_m.x) * px.y + px.x;
            RWBuffer<uint> hits = ResourceDescriptorHeap[slot1(16)];
            [branch] if (!visible)
            {
                uint t = half_bits(asuint(dist)) & 32767u;
                hits[pixel * 3u] = (uint(bary.y * 2047.0) << 16) | (zone << 27) | (bit15 << 15) | t;
                hits[pixel * 3u + 1u] = ((solid ? inst & 65535u : ~0u) << 17) | (solid ? geom & 1023u : 1023u) | ((solid ? volume << 10 : 0u) & 130048u);
                hits[pixel * 3u + 2u] = (solid && front ? 1073741824u : 0u) | (far_hit ? 536870912u : 0u) | (((solid ? prim : ~0u) << 11) & 268433408u) | (any_hit ? 2147483648u : 0u) | uint(bary.x * 2047.0) | (shell ? 268435456u : 0u);
                RWBuffer<uint> decals = ResourceDescriptorHeap[slot1(14)];
                decals[pixel] = decal;
            }
            else
            {
                float height = NO_HEIGHT;
                if (int(decal) >= 0)
                {
                    if (zone != 31u) height = f16tof32(raw(slot0(20)).Load(zone << 2) & 65535u);
                    else if ((ray & 67108864u) != 0u && scr.x != -1.0 && scr.y != -1.0)
                    {
                        uint2 at = uint2(scr * asfloat(cam.Load2(68)));
                        Rows water = rows(slots.Load(t0_at + 132 * 4));
                        height = water.f(177).y == -1.0 ? NO_HEIGHT : water.f(147).x;
                        Texture2D<float> w0 = ResourceDescriptorHeap[slot0(125)], w1 = ResourceDescriptorHeap[slot0(76)];
                        float a = w0.Load(int3(at, 0)), b = w1.Load(int3(at, 0));
                        if (a > 0.0 || b > 0.0)
                        {
                            if (b > a) height = asfloat(raw(slot0(28)).Load(880));
                            else
                            {
                                float2 c8 = asfloat(cam.Load2(8)); float3 c40 = asfloat(cam.Load3(40));
                                float i = 1.0 / ((c8.y + 1.0) - a);
                                precise float h = mad(c8.x * i, mad(c40.x, mad(scr.x, 2.0, -1.0), mad(mad(scr.y, -2.0, 1.0), c40.y, c40.z)), -eye_z);
                                height = h;
                            }
                        }
                    }
                }
                hits[pixel * 3u] = asuint(height);
                hits[pixel * 3u + 1u] = 0u;
            }
            RWTexture2D<uint> bins = ResourceDescriptorHeap[slot1(19)];
            if (bin_a != 65535u) bins[px] = bin_a | 32768u; else if (bin_b != 65535u) bins[px] = bin_b;
            if (held != 0u) { RWByteAddressBuffer to = ResourceDescriptorHeap[NonUniformResourceIndex(list.slot)]; to.InterlockedAdd(held_at, 0u - held); }
        }
    }
}
