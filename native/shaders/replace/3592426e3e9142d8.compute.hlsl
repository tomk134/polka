// 3592426e3e9142d8, compute: CS_Primary_GatherVBuffer_WithFar. The rays of the light grid's probes, 8 x 4 of one probe a group: what
// each met (three words), its distance into the probe's picture, the material's bin, the decal, the water, and marks in the two grids.
// Every ray goes up to four ways: through the near world, on through the far one behind the near one's sphere, and, when that found
// nothing, once more from a little before its end with the longest reach. Every triangle on the way is handed to the program, which
// tells from the material's record whether it is a hit, only noted (a decal, a layer, water, a cover), or a back side that blocks.
//
// Written by hand for an NVIDIA card from the listing of the translated program. The meaning of the parts follows the readings of the
// same family of programs in the Tequila and Suspect projects (GPL-3.0-or-later). What is done otherwise than in the translation, with
// the same result:
// - The four ways are one loop with one ray query, every lane at its own pace: a step is a triangle or the next way's start. In the
//   translation they stand one behind the other, and all lanes wait at the end of each for the one with the most triangles; in so small
//   a dispatch that waiting is nearly all of the time.
// - The volumes around the hit: the console walks through every triangle; here the card alone gives the nearest one, N. A back side:
//   inside if N is not nearer than the hit less 0.1; a front side: inside if N is nearer than the hit and the nearest back side, asked
//   for only then, is behind the hit.
// - What is the same for a whole wave (the probe, its cell, the sizes) is read once, words side by side in one load.
// - Vertices, textures and palettes of a decal are read through descriptors that may differ between lanes, without a loop over them.
// Every loop has a hard end (MOST triangles a way), as in the translation.
cbuffer UserData : register(b0, space0) { uint4 ud[6]; };
cbuffer Constants : register(b128, space1) { float4 c[64]; };
cbuffer View : register(b129, space1) { float4 v[64]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer slot_shifts : register(t253, space1);
ByteAddressBuffer slot_strides : register(t255, space1);
RaytracingAccelerationStructure near_world : register(t248, space1);
RaytracingAccelerationStructure far_world : register(t249, space1);
RaytracingAccelerationStructure volumes : register(t250, space1);
ByteAddressBuffer records : register(t0, space2);
ByteAddressBuffer grids : register(t1, space2);
ByteAddressBuffer places : register(t2, space2);
ByteAddressBuffer materials : register(t3, space2);
ByteAddressBuffer rooms : register(t4, space2);
ByteAddressBuffer waters : register(t5, space2);
ByteAddressBuffer palettes : register(t6, space2);
ByteAddressBuffer kinds : register(t7, space2);
Buffer<float4> last_probes : register(t8, space2);
Texture2D<float4> last_depth : register(t9, space2);
Buffer<float4> probe_list : register(t10, space2);
RWByteAddressBuffer hit_counts : register(u0, space2);
RWByteAddressBuffer volume_counts : register(u1, space2);
RWByteAddressBuffer bin_counts : register(u2, space2);
RWTexture2D<float4> depth_out : register(u3, space2);
RWBuffer<float4> grid_a : register(u4, space2);
RWBuffer<float4> colours : register(u5, space2);
RWBuffer<float4> grid_b : register(u6, space2);
RWBuffer<float4> water_heights : register(u7, space2);
SamplerState edge : register(s0, space0);

static const uint MOST = 4096u;
#define SPECIAL (4096u | 2048u | 0x3C000u | 512u)

uint shift_of(uint at) { return (ud[3].y >> at) & 12u; }
uint heap_word(uint b) { return table_lists.Load(((ud[1].y + b) >> 5u) << 2u); }

float3 in_level(float3 p, uint a, uint i)
{
    float4 l = asfloat(grids.Load4(a + 16u * i));
    float sz = asfloat(grids.Load(a + 92u + 16u * i));
    precise float3 r = float3(mad(l.w, p.x, l.x), mad(l.w, p.y, l.y), mad(sz, p.z, l.z));
    return r;
}

float snorm16(uint x) { precise float r = max(float(int(x << 16) >> 16) * asfloat(0x38000100u), -1.0f); return r; }

float2 uv_at(ByteAddressBuffer b, uint at, bool whole, float scale)
{
    if (whole) return asfloat(b.Load2(at));
    uint w = b.Load(at);
    precise float2 r = float2(snorm16(w), snorm16(w >> 16)) * scale;
    return r;
}

// Marks the cell of the second grid (of the eight around p) that looks at the ray's origin most.
void mark_b(float3 p, float3 d, bool from_above, uint sg)
{
    uint i = 0u, count = grids.Load(1840u + sg) - 1u;
    float3 x;
    [loop]
    for (; i < 16u; i++) { x = in_level(p, 1588u + sg, i); if (all(abs(x) < 1.0f) || !(count > i)) break; }
    if (!all(abs(x) <= 1.0f)) return;
    uint2 size = grids.Load2(1420u + sg);
    float3 fs = float3(size.xxy);
    precise float3 h = mad(x, 0.5f, 0.5f);
    int3 b = int3(mad(fs, h, -0.5f));
    precise float3 rest = 0.5f - fs * h;
    float best = 0.0f; uint cell = 0xFFFFFFFFu;
    [unroll]
    for (uint n = 0u; n < 8u; n++)
    {
        uint3 at = uint3(b) + uint3(n >> 2, (n >> 1) & 1u, n & 1u);
        precise float3 m = rest + float3(int3(at));
        precise float l = rsqrt(max(mad(m.z, m.z, mad(m.x, m.x, m.y * m.y)), 1.17549435e-38f));
        precise float3 k = l * m;
        precise float f = from_above ? k.z : mad(k.z, -d.z, mad(-d.x, k.x, -d.y * k.y));
        f = all(at < size.xxy) ? saturate(f) : 0.0f;
        if (f > best) { best = f; cell = at.z + size.y * (at.y + size.x * (at.x + size.x * i)); }
    }
    if (cell != 0xFFFFFFFFu) grid_b[cell] = asfloat(64u).xxxx;
}

struct Tracks { float any_t, block, layer_t, decal_t, id_t; uint layer, decal, id; };
struct Answer { uint id, decal, layer, geometry, instance, prim, record; bool covered, is_far, is_front, found; float2 bary; float dist; };
#define QUERY RayQuery<RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES>

Tracks nothing()
{
    Tracks k;
    k.any_t = 10000.0f; k.block = 10000.0f; k.layer_t = 10000.0f; k.decal_t = 10000.0f; k.id_t = 10000.0f; k.layer = 0u; k.decal = 0u; k.id = 31u;
    return k;
}

// What a round of rays leaves; what it did not find stays as the round before left it.
void leave(inout Answer w, QUERY rq, Tracks k, bool hit, bool outside, bool on_far, float end, float travelled, float offset)
{
    if (k.id != 31u) w.id = k.id;
    if (k.decal != 0u) w.decal = k.decal;
    if (!outside && k.any_t <= end) w.covered = true;
    bool blocked = hit ? end > 9.99999974e-05f + k.block : k.block < 10000.0f;
    w.found = hit || blocked;
    precise float dist = offset + ((hit ? min(end, k.block) : k.block) + travelled);
    if (w.found) { w.geometry = 1023u; w.dist = dist; }
    if (hit)
    {
        w.bary = rq.CommittedTriangleBarycentrics();
        w.is_far = on_far;
        if (!blocked)
        {
            w.geometry = rq.CommittedGeometryIndex();
            w.record = (rq.CommittedInstanceContributionToHitGroupIndex() & 0xFFFFFFu) + w.geometry;
            w.instance = rq.CommittedInstanceIndex() & 65535u;
            w.prim = rq.CommittedPrimitiveIndex();
            w.is_front = rq.CommittedTriangleFrontFace();
            precise float whole = offset + (end + travelled);
            w.dist = whole;
            if (!outside && k.layer_t <= end && k.layer != 0u) w.layer = k.layer;
        }
    }
}

// How far it is from a, inside the sphere, to the sphere.
float to_sphere(precise float3 a, precise float3 d, float off, float edge_of)
{
    precise float along = mad(a.z, d.z, mad(a.x, d.x, a.y * d.y));
    precise float r = edge_of > 0.0f ? sqrt(mad(along, along, mad(edge_of, edge_of, -off))) - along : 0.0f;
    return r;
}

// The colour of the decal in front of nothing.
float3 decal_colour(uint decal)
{
    uint sr = shift_of(28u), b = (decal & 16383u) * 116u + sr;
    if ((records.Load(b) & 65536u) == 0u) return 1.0f;
    uint2 bufs = records.Load2(b + 12u) & 134217727u;
    uint2 more = records.Load2(b + 108u);
    uint tex = records.Load(b + 52u), pal = records.Load(b + 60u) & 134217727u;
    uint is = slot_shifts.Load(min(bufs.x, 2097151u) << 2), vs = slot_shifts.Load(min(bufs.y, 2097151u) << 2);
    ByteAddressBuffer ib = ResourceDescriptorHeap[NonUniformResourceIndex(bufs.x)];
    ByteAddressBuffer vb = ResourceDescriptorHeap[NonUniformResourceIndex(bufs.y)];
    uint2 h = ib.Load2(is);
    uint a = ((h.x << 4) & 2097136u) | 12u;
    uint m = ib.Load(a + ((decal >> 13) & 262140u) + is);
    uint2 n = ib.Load2(12u + ((m >> 17) & 32752u) + is);
    uint first = a + (h.y << 2) + ((((n.x << 2) & 65536u) | (n.y & 65535u)) << 1);
    uint3 p = first + (uint3(m << 1, m >> 6, m >> 13) & 254u);
    uint3 q = uint3(ib.Load((p.x & 2147483644u) + is), ib.Load((p.y & 2147483644u) + is), ib.Load((p.z & 2147483644u) + is));
    uint3 i = select(((p >> 1) & 1u) != 0u, q >> 16, q & 65535u);
    uint kind = materials.Load(more.x * 48u + shift_of(22u)) & 65535u;
    uint2 forms = uint2(vb.Load(vs + 12u), vb.Load(vs + 4u));
    float scale = asfloat(vb.Load(vs + 124u));
    bool whole = (forms.x & 15u) == 2u;
    uint3 u = ((forms.x >> 3) & 60u) * i + ((forms.x >> 7) & 33554428u) + vs;
    uint3 w = ((forms.y >> 3) & 60u) * i + ((forms.y >> 7) & 33554428u) + vs;
    precise float2 uv = ((uv_at(vb, u.x, whole, scale) + uv_at(vb, u.y, whole, scale)) + uv_at(vb, u.z, whole, scale));
    uv = 0.333333343f * uv;
    Texture2D<float4> t = ResourceDescriptorHeap[NonUniformResourceIndex(tex & 134217727u)];
    float3 s = t.SampleLevel(edge, uv, 0.0f).xyz;
    float row = asfloat(palettes.Load(kind * 8u + shift_of(16u)));
    if (row < 0.0f) row = f16tof32(more.y & 65535u);
    uint3 vc = (uint3(vb.Load(w.x), vb.Load(w.y), vb.Load(w.z)) >> 16) & 255u;
    Texture1D<float4> pt = ResourceDescriptorHeap[NonUniformResourceIndex(pal)];
    uint wide, levels;
    pt.GetDimensions(0u, wide, levels);
    wide = ((wide - 1u) & 65535u) + 1u;
    uint rows = wide >> ((8u - (wide & 7u)) & 31u), r = uint(row);
    r = (r >= rows ? rows - 1u : r) * (256u >> (wide & 7u));
    precise float3 sum = (pt.Load(int2(r + vc.x, 0)).xyz + pt.Load(int2(r + vc.y, 0)).xyz) + pt.Load(int2(r + vc.z, 0)).xyz;
    precise float3 out_ = (0.333333343f * s) * sum;
    return out_;
}

// Whether a hit with no volume around it counts as inside one after all, by what its instance or the material under it says.
bool marked_inside(uint b, uint instance, uint prim)
{
    if ((records.Load(b + 4u) & 1024u) == 0u) return false;
    uint nw = heap_word(160u);
    bool pc = (nw >> 31) != 0u;
    ByteAddressBuffer instances = ResourceDescriptorHeap[pc ? 606783u : (nw & 268435455u)];
    uint kind = (instances.Load((instance & 32767u) * 64u + 48u + (pc ? nw << 4 : (nw >> 26) & 12u)) >> 10) & 8191u;
    uint at = kind * 68u + shift_of(24u);
    int x = int(places.Load(at + 20u));
    uint y = places.Load(at + 48u);
    if (x < 0 || y == 0u) return 0.0f < asfloat(places.Load(at + 8u));
    y &= 134217727u;
    uint2 bufs = records.Load2(b + 12u) & 134217727u;
    uint is = slot_shifts.Load(min(bufs.x, 2097151u) << 2), vs = slot_shifts.Load(min(bufs.y, 2097151u) << 2), ys = slot_shifts.Load(min(y, 2097151u) << 2);
    uint stride = slot_strides.Load(min(y, 2097151u) << 2) & 1073741823u;
    ByteAddressBuffer ib = ResourceDescriptorHeap[NonUniformResourceIndex(bufs.x)];
    ByteAddressBuffer vb = ResourceDescriptorHeap[NonUniformResourceIndex(bufs.y)];
    ByteAddressBuffer yb = ResourceDescriptorHeap[NonUniformResourceIndex(y)];
    uint2 h = ib.Load2(is);
    uint a = ((h.x << 4) & 2097136u) | 12u;
    uint m = ib.Load((prim << 2) + a + is);
    uint2 n = ib.Load2(12u + ((m >> 17) & 32752u) + is);
    uint p = (h.y << 2) + a + ((m << 1) & 254u) + ((((n.x << 2) & 65536u) | (n.y & 65535u)) << 1);
    uint q = ib.Load((p & 2147483644u) + is);
    uint i = ((p >> 1) & 1u) != 0u ? q >> 16 : q & 65535u;
    uint form = vb.Load(vs + 4u);
    uint alpha = vb.Load(((form >> 3) & 60u) * i + ((form >> 7) & 33554428u) + vs) >> 24;
    uint room = materials.Load(uint(x) * 48u + 12u + shift_of(22u)) >> 16;
    uint e = yb.Load(alpha * stride + ys);
    uint e2 = yb.Load((stride << 8) + ys);
    uint r = rooms.Load(room * 32u + 24u + shift_of(20u));
    uint k = kinds.Load((e2 + (e < 256u ? e : 0u)) * 100u + 48u + shift_of(14u));
    return ((r >> 17) & (k >> 3) & 1u) != 0u;
}

uint mul24(uint x) { return (x & 16777215u) * 12616645u; }

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID, uint lane : SV_GroupIndex)
{
    uint sg = shift_of(26u);
    uint2 size = grids.Load2(1032u + sg);
    uint side = grids.Load(1416u + sg);
    float edge_of = asfloat(grids.Load(1992u + sg));
    uint per = (side * side) >> 5;
    uint g = group.x + ud[3].x;
    uint nth = g / per, part = g - nth * per;
    uint2 entry = WaveReadLaneFirst(asuint(probe_list[min(nth, 134217727u)].xy));
    uint pw = entry.x, probe = entry.y;
    uint row = part / (side >> 3);
    uint2 ray = uint2(((part - row * (side >> 3)) << 3) + (lane & 7u), (row << 2) + ((lane >> 3) & 3u));
    uint level = pw >> 29, in_grid = pw & 268435455u;
    uint line_ = in_grid / size.y;
    uint3 cell = uint3(in_grid / (size.x * size.y), line_ % size.x, in_grid - line_ * size.y);
    float4 lo = asfloat(grids.Load4(1040u + 16u * level + sg));
    float lz = asfloat(grids.Load(1132u + 16u * level + sg));
    precise float2 per_cell = 1.0f / float2(size);
    precise float3 at_cell = float3((0.5f + float2(cell.xy)) * per_cell.x, (0.5f + float(cell.z)) * per_cell.y);
    precise float3 mid = mad(at_cell, 2.0f, -1.0f);
    precise float3 o = float3(mad(lo.w, mid.x, lo.x), mad(lo.w, mid.y, lo.y), mad(lz, mid.z, lo.z));

    // Where in its share of the directions the ray goes: a hash of the place and the ray.
    precise float3 whole = floor((-0.25f + o) - v[12].xyz);
    uint a0 = 1013904223u + mul24(asuint(whole.x)), b0 = 1013904223u + mul24(asuint(whole.y)), c0 = 1013904223u + mul24(asuint(whole.z));
    uint d0 = mul24(side * ray.x + ray.y) + 1013904223u;
    a0 += (b0 & 16777215u) * (d0 & 16777215u);
    b0 += (a0 & 16777215u) * (c0 & 16777215u);
    c0 += (a0 & 16777215u) * (b0 & 16777215u);
    d0 += (b0 & 16777215u) * (c0 & 16777215u);
    a0 ^= a0 >> 12; b0 ^= b0 >> 12; c0 ^= c0 >> 12; d0 ^= d0 >> 12;
    a0 += (b0 & 16777215u) * (d0 & 16777215u);
    b0 += (a0 & 16777215u) * (c0 & 16777215u);
    precise float2 jitter = mad(asfloat(0x33800000u), float2(a0 & 16777215u, b0 & 16777215u), -0.5f);
    precise float2 on = mad(c[0].z, jitter, 0.5f + float2(ray)) * (1.0f / float(side));
    precise float2 uv = mad(on, 2.0f, -1.0f);
    precise float w = (1.0f - abs(uv.x)) - abs(uv.y);
    precise float q = 1.0f - abs(w);
    precise float turn = 0.785398185f * mad(abs(uv.y) - abs(uv.x), 1.0f / q, 1.0f);
    turn = q != 0.0f ? turn : 0.0f;
    precise float circles = mad(turn, 0.159154937f, -trunc(turn * 0.159154937f));
    precise float angle = (circles - round(circles)) * 6.28318548f;
    precise float flat_ = sqrt(mad(-q, q, 2.0f)) * q;
    precise float up = abs(mad(-q, q, 1.0f));
    precise float ca = abs(cos(angle)), sa = abs(sin(angle));
    precise float3 d;
    d.x = (uv.x < 0.0f ? -ca : ca) * flat_;
    d.y = (uv.y < 0.0f ? -sa : sa) * flat_;
    d.z = w < 0.0f ? -up : up;

    // How far the first ray goes: a little farther than the last one in this direction came, where the probe was there already.
    float farthest = c[4].x;
    precise float reach = min(20.0f, farthest);
    uint3 old = asuint(c[20u + level].xyz) + cell;
    if (int(old.x | old.y | old.z) >= 0 && all(old < size.xxy))
    {
        uint3 quarter = uint3(size.xxy) >> 2;
        bool inner = level != 0u && all(quarter < old) && all(quarter * 3u - 1u > old);
        if (!inner)
        {
            uint last = asuint(last_probes[min(old.z + size.y * (old.y + size.x * old.x) + asuint(c[1].x) * level, 134217727u)].x);
            if ((last & 536870912u) == 0u)
                reach = min(farthest, 1.10000002f * last_depth.Load(int3((side + 2u) * uint2(last & 127u, (last >> 7) & 1023u) + ray + 1u, 0)).x);
        }
    }
    reach = reach >= 0.0f ? reach : 10000.0f;

    uint sr = shift_of(28u);
    Answer w_;
    w_.id = 31u; w_.decal = 0u; w_.layer = 0u; w_.geometry = 0xFFFFFFFFu; w_.instance = 0xFFFFFFFFu; w_.prim = 0xFFFFFFFFu; w_.record = 0xFFFFFFFFu;
    w_.covered = false; w_.is_far = false; w_.is_front = false; w_.found = false; w_.bary = 0.0f; w_.dist = -1.0f;
    QUERY rq;
    bool bounded = int(pw) >= 0;
    float farther = farthest >= 0.0f ? farthest : 10000.0f;
    [branch]
    if (all(isfinite(o)))
    {
        // Two rounds of a ray through the near and the far world each, every lane at its own pace: one loop, a triangle or the next ray a step.
        precise float3 a = o;
        precise float off = mad(a.z, a.z, mad(a.x, a.x, a.y * a.y)), offset = 0.0f, travelled = 0.0f, end = reach;
        bool outside = !bounded && sqrt(off) > abs(edge_of), in_far = outside, second = false, start = true;
        Tracks k = nothing();
        [loop]
        for (uint n = 0u; n < 4u * MOST; n++)
        {
            [branch]
            if (start)
            {
                RayDesc r; r.Origin = mad(travelled, d, a); r.Direction = d; r.TMin = 0.0f; r.TMax = end;
                [branch]
                if (in_far) rq.TraceRayInline(far_world, RAY_FLAG_FORCE_NON_OPAQUE, 88u, r);
                else rq.TraceRayInline(near_world, RAY_FLAG_FORCE_NON_OPAQUE, 88u, r);
                start = false;
            }
            [branch]
            if (rq.Proceed())
            {
                uint at = (rq.CandidateInstanceContributionToHitGroupIndex() & 0xFFFFFFu) + rq.CandidateGeometryIndex();
                uint2 f = records.Load2(at * 116u + sr);
                float t = rq.CandidateTriangleRayT();
                bool front = rq.CandidateTriangleFrontFace();
                [branch]
                if ((f.x & SPECIAL) == 0u)
                {
                    if ((f.x & 256u) != 0u || front) rq.CommitNonOpaqueTriangleHit();
                    else if ((f.y & 4u) == 0u) k.block = min(k.block, t);
                }
                else if ((f.x & 4096u) != 0u) k.any_t = min(k.any_t, t);
                else if ((f.x & 2048u) != 0u) { if (t < k.layer_t) { k.layer_t = t; k.layer = (rq.CandidateInstanceID() & 1023u) + 1u; } }
                else if ((f.x & 0x3C000u) != 0u) { if (!in_far && (f.x & 131072u) == 0u && t < k.decal_t) { k.decal_t = t; k.decal = at | (rq.CandidatePrimitiveIndex() << 15) | 16384u; } }
                else if (in_far == outside && t < k.id_t) { k.id_t = t; k.id = rq.CandidateInstanceID() & 1023u; }
                continue;
            }
            bool hit = rq.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
            if (hit) end = rq.CommittedRayT();
            if (in_far == outside)
            {
                k.decal = k.decal_t < end ? k.decal : 0u;
                k.id = k.id_t <= end ? k.id : 31u;
            }
            if (!hit && !in_far && (second || !bounded))
            {
                travelled = to_sphere(a, d, off, edge_of);
                precise float left = end - travelled;
                if (left > 0.0f) { end = left; in_far = true; start = true; continue; }
            }
            leave(w_, rq, k, hit, outside, in_far, end, travelled, offset);
            if (w_.found || second) break;
            // The second round, from a little before the first one's end.
            second = true; start = true;
            offset = 0.899999976f * reach;
            a = mad(offset, d, o);
            off = mad(a.z, a.z, mad(a.x, a.x, a.y * a.y));
            travelled = 0.0f; end = farther;
            outside = sqrt(off) > abs(edge_of); in_far = outside;
            k = nothing();
        }
    }
    uint id = w_.id, decal = w_.decal, layer = w_.layer, geometry = w_.geometry, instance = w_.instance, prim = w_.prim, record = w_.record;
    bool covered = w_.covered, is_far = w_.is_far, is_front = w_.is_front, found = w_.found;
    precise float2 bary = w_.bary;
    precise float dist = w_.dist;

    // The water in front of the hit.
    [branch]
    if (id != 31u)
    {
        uint hw = waters.Load(id * 4u + shift_of(18u));
        precise float n = v[12].z + (f16tof32(hw & 65535u) - o.z);
        precise float s = n * (d.z != 0.0f ? 1.0f / d.z : 0.0f);
        s = max(9.99999974e-05f, n == 0.0f ? 0.0f : s);
        precise float3 e = mad(s, d, o);
        mark_b(e, d, true, sg);
        precise float2 m = 3.0f * round(0.333333343f * e.xy);
        precise float far2 = mad(e.z, e.z, mad(m.x, m.x, m.y * m.y));
        if (far2 < 400.0f)
        {
            precise float4 s4 = mad(v[24], e.z, mad(v[23], m.y, v[22] * m.x)) + v[25];
            precise float one = 1.0f / s4.w;
            precise float3 n3 = select(s4.xyz == 0.0f, 0.0f, s4.xyz * one);
            precise float2 on_screen = mad(n3.xy, float2(0.5f, -0.5f), 0.5f);
            if (0.0f < n3.z && all(saturate(on_screen) == on_screen))
            {
                uint i = 0u, count = grids.Load(1836u + sg) - 1u;
                float3 x;
                [loop]
                for (; i < 16u; i++) { x = in_level(float3(m, e.z), 1200u + sg, i); if (all(abs(x) <= 1.0f) || !(count > i)) break; }
                if (all(abs(x) <= 1.0f))
                {
                    int3 b = int3(mad(float3(size.xxy), mad(x, 0.5f, 0.5f), -0.5f));
                    [unroll]
                    for (uint n8 = 0u; n8 < 8u; n8++)
                    {
                        uint3 at = uint3(b) + uint3(n8 >> 2, (n8 >> 1) & 1u, n8 & 1u);
                        if (all(at < size.xxy)) grid_a[at.z + size.y * (at.y + size.x * (at.x + size.x * i))] = asfloat(2u).xxxx;
                    }
                }
            }
        }
        water_heights[probe] = asfloat(hw & 65535u).xxxx;
    }

    uint index = side * (side * probe + ray.y) + ray.x;
    uint counted = 1u;
    float shown = dist;
    bool in_volume = false;
    bool lit = found && geometry != 1023u;
    [branch]
    if (!lit)
    {
        precise float3 colour = 0.0f;
        if (found) { counted = 2u * side * side; shown = 0.0f; }
        else
        {
            counted = 0u; shown = 10000.0f;
            colour = 1.0f;
            [branch] if ((decal & 16384u) != 0u) colour = decal_colour(decal);
        }
        uint3 n5 = uint3(31.0f * max(0.0322580636f, colour));
        uint word = (n5.z << 10) | (n5.y << 5) | n5.x;
        uint at = index * 6u;
        colours[at] = 0.0f; colours[at + 1u] = 0.0f; colours[at + 4u] = 0.0f; colours[at + 5u] = 0.0f;
        colours[at + 2u] = asfloat(word & 255u).xxxx;
        colours[at + 3u] = asfloat(128u | ((word >> 8) & 127u)).xxxx;
    }
    else
    {
        RWBuffer<float4> hit_decals = ResourceDescriptorHeap[heap_word(448u) & 268435455u];
        hit_decals[index] = asfloat(decal).xxxx;
        uint b = (record & 16383u) * 116u + sr;
        if (0xFFC00000u > records.Load(b)) bin_counts.InterlockedAdd((record & 16383u) * 4u + shift_of(8u), 1u);
        [branch]
        if (!is_far)
        {
            RayQuery<RAY_FLAG_FORCE_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> vq;
            RayDesc r; r.Origin = o; r.Direction = d; r.TMin = 0.0f; r.TMax = 10000.0f;
            vq.TraceRayInline(volumes, RAY_FLAG_NONE, 255u, r);
            vq.Proceed();
            if (vq.CommittedStatus() == COMMITTED_TRIANGLE_HIT)
            {
                float n = vq.CommittedRayT();
                precise float low = -0.100000001f + dist;
                if (!vq.CommittedTriangleFrontFace()) in_volume = n >= low;
                else if (n < dist)
                {
                    vq.TraceRayInline(volumes, RAY_FLAG_CULL_FRONT_FACING_TRIANGLES, 255u, r);
                    vq.Proceed();
                    in_volume = vq.CommittedStatus() == COMMITTED_TRIANGLE_HIT && vq.CommittedRayT() > dist;
                }
            }
            [branch] if (!in_volume) in_volume = marked_inside(b, instance, prim);
            if (in_volume) volume_counts.InterlockedAdd(probe * 4u + shift_of(10u), 1u);
        }
    }
    uint sum = WaveActiveSum(counted);
    if (WaveIsFirstLane() && sum != 0u) hit_counts.InterlockedAdd(probe * 4u + shift_of(12u), sum);

    // The distance into the picture of the probe's directions, with a border one texel wide that goes on around the octahedron.
    uint2 corner = (side + 2u) * uint2(probe & 127u, probe >> 7);
    uint last_ = side - 1u;
    float4 s = shown.xxxx;
    depth_out[corner + 1u + ray] = s;
    if (ray.x == 0u)
    {
        depth_out[corner + uint2(0u, side - ray.y)] = s;
        if (ray.y == 0u) depth_out[corner + side + 1u] = s;
        if (ray.y == last_) depth_out[corner + uint2(side + 1u, 0u)] = s;
    }
    if (ray.y == 0u) depth_out[corner + uint2(side - ray.x, 0u)] = s;
    if (ray.x == last_)
    {
        depth_out[corner + uint2(side + 1u, side - ray.y)] = s;
        if (ray.y == last_) depth_out[corner] = s;
        if (ray.y == 0u) depth_out[corner + uint2(0u, side + 1u)] = s;
    }
    if (ray.y == last_) depth_out[corner + uint2(side - ray.x, side + 1u)] = s;

    [branch]
    if (found && is_front) { precise float3 e = mad(dist, d, o); mark_b(mad(-0.25f, d, e), d, false, sg); }

    RWBuffer<float4> hits = ResourceDescriptorHeap[heap_word(224u) & 268435455u];
    precise float2 parts = 2047.0f * bary;
    uint w0 = (id << 27) | (covered ? 32768u : 0u) | (uint(parts.y) << 16) | (f32tof16(dist) & 32767u);
    uint w1 = (instance << 17) | ((layer << 10) & 130048u) | (geometry & 1023u);
    uint w2 = uint(parts.x) | ((prim << 11) & 268433408u) | (in_volume ? 1u << 28 : 0u) | (is_far ? 1u << 29 : 0u) | (is_front ? 1u << 30 : 0u) | (found ? 1u << 31 : 0u);
    hits[3u * index] = asfloat(w0).xxxx;
    hits[3u * index + 1u] = asfloat(w1).xxxx;
    hits[3u * index + 2u] = asfloat(w2).xxxx;
}
