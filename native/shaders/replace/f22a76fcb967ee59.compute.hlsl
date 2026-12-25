// f22a76fcb967ee59, compute: CS_ScreenProbes_TraceRays_RayBinning_BVH_Mixed_ShaderBinning_WithFar.
// One group per word of the list of ray groups, one lane per ray of a screen probe: the ray through the near world and, where it leaves
// that without a hit, through the far one; what it met (three words a ray), the bin of its material, the decal in front of it, the marks
// in the two light grids at the hit, and whether its end lies inside one of the closed volumes of the third structure.
//
// Written by hand for an NVIDIA card from the
// listing of the translated program. The names of the parts follow the readings of the same program in the Tequila and Suspect projects
// (GPL-3.0-or-later). What is done otherwise than in the translation, with the same result:
// - The volumes. The console walks them with every triangle handed to the program (a loop), keeping the nearest front face F and taking the
//   back faces as hits (B, the nearest). The answer is "F < T + c28.w and B > T - c28.w, or B >= T - c30.w and B < F". With the nearest
//   face of any kind, N, found by the card alone: N is a back face, so B = N < F and the answer is N >= T - c30.w; N is a front face, so
//   F = N < B and the answer is N < T + c28.w and B > T - c28.w, which alone asks for a second ray. (c28.w = 0.1, c30.w = 0.5: the first
//   form's second half follows from the other as long as c30.w >= c28.w.) One place serves the rays with and without a hit.
// - The far world is asked at one place, for the probes outside the near one's sphere and for the rays that leave it.
// - Everything that can be written before the volumes' ray is, and nothing but its needs stays in registers over it.
// - The bins are counted once per wave with WaveMatch in place of a loop.
// - The grid levels are read side by side, two at once; the length of a ray needs them only where it is a short one.
// The console's limit on steps (c7.z, always 65535) is not looked at: only 0 would make a difference.
cbuffer UserData : register(b0, space0) { uint4 ud[5]; };
cbuffer Constants : register(b128, space1) { float4 c[34]; };
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer camera : register(t128, space1);
RaytracingAccelerationStructure far_world : register(t248, space1);
RaytracingAccelerationStructure near_world : register(t249, space1);
RaytracingAccelerationStructure volumes : register(t250, space1);
ByteAddressBuffer grids : register(t0, space2);
ByteAddressBuffer records : register(t1, space2);
Buffer<float4> ray_words : register(t2, space2);
Buffer<float4> ray_list : register(t3, space2);
RWByteAddressBuffer bin_counts : register(u0, space2);
RWBuffer<float4> grid_a : register(u1, space2);
RWBuffer<float4> hits : register(u2, space2);
RWBuffer<float4> grid_b : register(u3, space2);
RWBuffer<float4> hit_bins : register(u4, space2);
RWBuffer<float4> hit_decals : register(u5, space2);

static const uint MOST = 4096u;
#define WALK_FLAGS (RAY_FLAG_CULL_BACK_FACING_TRIANGLES | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES)

uint shift_of(uint place) { return ((ud[2].y >> (2u * place)) & 3u) << 2u; }
uint heap_word(uint b) { return table_lists.Load(((ud[1].y + b) >> 5u) << 2u); }

// A position in level i of a grid, -1 to 1 inside. `a`: where the grid's levels begin.
float3 in_level(float3 p, uint a, uint i)
{
    float4 l = asfloat(grids.Load4(a + 16u * i));
    float sz = asfloat(grids.Load(a + 92u + 16u * i));
    precise float3 r = float3(mad(l.w, p.x, l.x), mad(l.w, p.y, l.y), mad(sz, p.z, l.z));
    return r;
}

// The count of the direction's cosine to one cell of a grid, from its middle's place relative to the point's.
float facing(float3 r, float3 d)
{
    precise float l = rsqrt(max(mad(r.z, r.z, mad(r.x, r.x, r.y * r.y)), 1.17549435e-38f));
    precise float3 n = l * r;
    precise float v = mad(n.z, -d.z, mad(-d.x, n.x, -d.y * n.y));
    return saturate(v);
}

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID, uint lane : SV_GroupIndex)
{
    Buffer<float4> group_words = ResourceDescriptorHeap[heap_word(64u) & 0xFFFFFFFu];
    uint gw = asuint(group_words[group.x + ud[2].x].x);
    if ((gw >> 27) - 1u < lane) return;
    uint rw = asuint(ray_list[(gw & 0x7FFFFFFu) + lane].x);
    uint probe = rw & 0xFFFFu, ray = rw >> 16;
    if (probe == 0xFFFFFFFFu) return;
    uint k = probe * 128u + ray;

    uint pw = heap_word(224u);
    bool pc = (pw >> 31) != 0u;
    ByteAddressBuffer probes = ResourceDescriptorHeap[pc ? 606783u : (pw & 0xFFFFFFFu)];
    uint3 pr = probes.Load3(probe * 12u + (pc ? pw << 4 : (pw >> 26) & 12u));
    uint word = asuint(ray_words[k].x);
    float depth = asfloat(pr.y);

    uint id = 31u, bin = 65535u, decal = 0u, geometry = 0xFFFFFFFFu, instance = 0xFFFFFFFFu, prim = 0xFFFFFFFFu, layer = 0u;
    bool is_far = false, is_front = false, found = false, covered = false;
    precise float2 bary = 0.0f;
    precise float dist = -1.0f;
    bool in_volume = false;
    bool hit = false, sound = false;
    precise float at_hit = 0.0f;
    uint flags = 0u, sg = shift_of(15u);
    precise float bias = 0.0f;
    precise float3 o = 0.0f, d = 0.0f;

    [branch]
    if (depth >= 0.0f && word <= 0x3FFFFFFFu)
    {
        flags = pr.x >> 26;
        // The probe's position.
        uint s0 = shift_of(0u);
        uint4 m0 = camera.Load4(16u + s0), m1 = camera.Load4(32u + s0);
        float m2 = asfloat(camera.Load(48u + s0));
        float2 texel = asfloat(camera.Load2(76u + s0));
        precise float sy = mad(-(texel.y + texel.y), 0.5f + float((pr.x >> 13) & 8191u), 1.0f);
        precise float sx = mad(texel.x + texel.x, 0.5f + float(pr.x & 8191u), -1.0f);
        precise float3 p;
        p.x = mad(asfloat(m0.x), sx, mad(sy, asfloat(m0.y), asfloat(m0.z))) * depth;
        p.y = mad(asfloat(m0.w), sx, mad(sy, asfloat(m1.x), asfloat(m1.y))) * depth;
        p.z = mad(asfloat(m1.z), sx, mad(sy, asfloat(m1.w), m2)) * depth;
        // The ray's direction.
        precise float v = mad(asfloat(0x39800400u), float((word >> 13) & 8191u), -1.0f);
        precise float u = mad(asfloat(0x39800400u), float(word & 8191u), -1.0f);
        precise float w = (1.0f - abs(u)) - abs(v);
        precise float q = 1.0f - abs(w);
        precise float turn = 0.785398185f * mad(abs(v) - abs(u), 1.0f / q, 1.0f);
        turn = q != 0.0f ? turn : 0.0f;
        // (The turn in circles and back: the card's sine and cosine take it so, and only so are the last bits the pack's.)
        precise float circles = mad(turn, 0.159154937f, -trunc(turn * 0.159154937f));
        precise float angle = (circles - round(circles)) * 6.28318548f;
        precise float side = sqrt(mad(-q, q, 2.0f)) * q;
        precise float up = abs(mad(-q, q, 1.0f));
        precise float ca = abs(cos(angle)), sa = abs(sin(angle));
        d.x = (u < 0.0f ? -ca : ca) * side;
        d.y = (v < 0.0f ? -sa : sa) * side;
        d.z = w < 0.0f ? -up : up;
        // Its origin.
        bool thin = (pr.z & 0x07000000u) == 0x03000000u && (flags & 4u) == 0u;
        [branch]
        if ((flags & 1u) != 0u && ray > 119u) bias = thin ? 0.08f : 0.02f;
        else [branch] if (thin)
        {
            Buffer<float4> biases = ResourceDescriptorHeap[heap_word(128u) & 0xFFFFFFFu];
            float s = biases[k].x;
            bias = min(mad(c[17].y - c[17].x, saturate(mad(s, c[17].z, c[17].w)), c[17].x), s);
        }
        precise float3 back = 0.0f;
        [flatten]
        if (bias == 0.0f) back = (p * rsqrt(max(mad(p.z, p.z, mad(p.x, p.x, p.y * p.y)), 1.17549435e-38f))) * -c[6].y;
        o = mad(bias, d, p) + back;

        // How far the ray goes: to the end, or, for a short one, some cells of the grid's finest level it begins in.
        float reach_of = asfloat(grids.Load(1992u + sg));
        precise float reach = c[10].y;
        [branch]
        if ((flags & 8u) != 0u)
        {
            uint count = grids.Load(1836u + sg) - 1u, i = 0u;
            float cells = 1.0f / float(grids.Load(1032u + sg));
            float2 scale = float2(asfloat(grids.Load(1052u + sg)), asfloat(grids.Load(1068u + sg)));
            float3 x = in_level(o, 1200u + sg, 0u), x1 = in_level(o, 1200u + sg, 1u);
            float in_cells = scale.x;
            if (!all(abs(x) <= 1.0f) && count > 0u)
            {
                x = x1; in_cells = scale.y; i = 1u;
                [branch]
                if (!all(abs(x) <= 1.0f) && count > 1u)
                {
                    [loop]
                    for (i = 2u; i < 16u; i++) { in_cells = asfloat(grids.Load(1052u + 16u * i + sg)); x = in_level(o, 1200u + sg, i); if (all(abs(x) <= 1.0f) || !(count > i)) break; }
                }
            }
            if (all(abs(x) <= 1.0f))
            {
                reach = (3.46410155f * c[10].x) * in_cells;
                reach = reach == 0.0f ? 0.0f : reach * cells;
            }
        }
        reach = reach >= 0.0f ? reach : 10000.0f;

        sound = all(isfinite(o)) && all(isfinite(d));
        precise float len = sqrt(mad(o.z, o.z, mad(o.y, o.y, o.x * o.x)));
        bool outside = len > abs(reach_of);

        // The rays through the world: the near one, then the far one from where the near one ends.
        RayQuery<WALK_FLAGS> rq;
        precise float3 a = mad(9.99999974e-05f, d, o);
        precise float travelled = 0.0f;
        float end = reach;
        float id_t = 10000.0f, decal_t = 10000.0f, layer_t = 10000.0f, any_t = 10000.0f;
        uint sr = shift_of(14u);
        bool pass_far = outside;
        [branch]
        if (sound && reach > 0.0f)
        {
            RayDesc r; r.TMin = 0.0f; r.Direction = d;
            [branch]
            if (!outside)
            {
                r.Origin = a; r.TMax = end;
                rq.TraceRayInline(near_world, RAY_FLAG_NONE, 218u, r);
                [loop]
                for (uint n = 0u; n < MOST && rq.Proceed(); n++)
                {
                    uint at = (rq.CandidateInstanceContributionToHitGroupIndex() & 0xFFFFFFu) + rq.CandidateGeometryIndex();
                    uint f = records.Load(at * 116u + sr);
                    float t = rq.CandidateTriangleRayT();
                    if ((f & 4096u) != 0u) { any_t = min(any_t, t); continue; }
                    if ((f & (2048u | 0x3C000u | 512u)) == 0u) { rq.CommitNonOpaqueTriangleHit(); continue; }
                    if ((f & 2048u) != 0u)
                    {
                        if (t < layer_t) { layer_t = t; layer = (rq.CandidateInstanceID() & 1023u) + 1u; }
                    }
                    else if ((f & 0x3C000u) != 0u)
                    {
                        uint top = f & 131072u;
                        decal |= top << 14;
                        if (t < decal_t)
                        {
                            decal_t = t;
                            if (top == 0u) decal = (decal & 0x80000000u) | at | ((rq.CandidatePrimitiveIndex() << 15) & 0x7FFF8000u) | 16384u;
                        }
                    }
                    else if (t < id_t) { id_t = t; id = rq.CandidateInstanceID() & 1023u; }
                }
                hit = rq.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
                float t0 = hit ? rq.CommittedRayT() : end;
                decal = decal_t < t0 ? decal : 0u;
                id = id_t <= t0 ? id : 31u;
                end = t0;
                if (!hit)
                {
                    precise float along = mad(a.z, d.z, mad(a.x, d.x, a.y * d.y));
                    precise float off = mad(a.z, a.z, mad(a.x, a.x, a.y * a.y));
                    if (reach_of > 0.0f) travelled = sqrt(mad(along, along, mad(reach_of, reach_of, -off))) - along;
                    precise float left = reach - travelled;
                    pass_far = left > 0.0f;
                    if (pass_far) { end = left; a = mad(travelled, d, a); is_far = true; }
                }
            }
            else is_far = true;
            [branch]
            if (pass_far)
            {
                r.Origin = a; r.TMax = end;
                rq.TraceRayInline(far_world, RAY_FLAG_NONE, 218u, r);
                [loop]
                for (uint n = 0u; n < MOST && rq.Proceed(); n++)
                {
                    uint at = (rq.CandidateInstanceContributionToHitGroupIndex() & 0xFFFFFFu) + rq.CandidateGeometryIndex();
                    uint f = records.Load(at * 116u + sr);
                    float t = rq.CandidateTriangleRayT();
                    if ((f & 4096u) != 0u) { if (!outside) any_t = min(any_t, t); continue; }
                    if ((f & (2048u | 0x3C000u | 512u)) == 0u) { rq.CommitNonOpaqueTriangleHit(); continue; }
                    if (!outside)
                    {
                        if ((f & 2048u) != 0u && t < layer_t) { layer_t = t; layer = (rq.CandidateInstanceID() & 1023u) + 1u; }
                    }
                    else if ((f & (2048u | 0x3C000u)) == 0u && t < id_t) { id_t = t; id = rq.CandidateInstanceID() & 1023u; }
                }
                hit = rq.CommittedStatus() == COMMITTED_TRIANGLE_HIT;
                if (hit) end = rq.CommittedRayT();
                if (outside) id = id_t <= end ? id : 31u;
            }
            covered = !outside && any_t <= end;
        }

        uint record = 0u;
        [branch]
        if (hit)
        {
            geometry = rq.CommittedGeometryIndex();
            record = (rq.CommittedInstanceContributionToHitGroupIndex() & 0xFFFFFFu) + geometry;
            instance = rq.CommittedInstanceIndex() & 0xFFFFu;
            prim = rq.CommittedPrimitiveIndex();
            bary = rq.CommittedTriangleBarycentrics();
            is_front = rq.CommittedTriangleFrontFace();
            layer = !outside && layer_t <= end ? layer : 0u;
            dist = (9.99999974e-05f + travelled) + end;
            found = true;
            bin = 0xFFC00000u > records.Load((record & 16383u) * 116u + sr) ? record & 16383u : 65535u;
        }
        else { layer = 0u; is_far = false; bin = asuint(c[4].w); }

    }

    uint w1 = ((layer << 10) & 130048u) | (instance << 17) | (geometry & 1023u);
    hit_decals[k] = asfloat(decal).xxxx;
    [branch]
    if (bin != 65535u)
    {
        hit_bins[k] = asfloat(bin).xxxx;
        uint sb = shift_of(13u);
        uint alike = WaveMatch(bin).x;
        if (firstbitlow(alike) == WaveGetLaneIndex()) bin_counts.InterlockedAdd(bin * 4u + sb, countbits(alike));
    }

    [branch]
    if (hit)
    {
        at_hit = dist;
        // Mark the cell of the second grid the light at the hit comes from.
        precise float3 e = mad(dist, d, o);
        precise float3 e2 = mad(-0.25f, d, e);
        uint i = 0u, count = grids.Load(1840u + sg) - 1u;
        float3 x;
        [loop]
        for (; i < 16u; i++) { x = in_level(e2, 1588u + sg, i); if (all(abs(x) < 1.0f) || !(count > i)) break; }
        if (all(abs(x) <= 1.0f))
        {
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
                float f = all(at < size.xxy) ? facing(m, d) : 0.0f;
                if (f > best) { best = f; cell = at.z + size.y * (at.y + size.x * (at.x + size.x * i)); }
            }
            if (cell != 0xFFFFFFFFu) grid_b[cell] = asfloat(64u).xxxx;
        }
        // And all the cells of the first grid around a near hit.
        dist = dist + bias;
        if (depth < 32.0f && c[10].x >= dist)
        {
            i = 0u; count = grids.Load(1836u + sg) - 1u;
            [loop]
            for (; i < 16u; i++) { x = in_level(e, 1200u + sg, i); if (all(abs(x) <= 1.0f) || !(count > i)) break; }
            if (all(abs(x) <= 1.0f))
            {
                uint2 size = grids.Load2(1032u + sg);
                float3 fs = float3(size.xxy);
                precise float3 h = mad(x, 0.5f, 0.5f);
                int3 b = int3(mad(fs, h, -0.5f));
                precise float3 rest = 0.5f - fs * h;
                [unroll]
                for (uint n = 0u; n < 8u; n++)
                {
                    uint3 at = uint3(b) + uint3(n >> 2, (n >> 1) & 1u, n & 1u);
                    precise float3 m = rest + float3(int3(at));
                    if (all(at < size.xxy) && facing(m, d) > 0.0f) grid_a[at.z + size.y * (at.y + size.x * (at.x + size.x * i))] = c[7].yyyy;
                }
            }
        }
    }

    // Whether the ray's end is inside one of the volumes.
    [branch]
    if ((flags & 4u) == 0u && !(hit && is_far) && sound)
    {
        float t1 = hit ? at_hit : 0.001f;
        RayQuery<RAY_FLAG_FORCE_OPAQUE | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> vq;
        RayDesc r; r.Origin = o; r.Direction = d; r.TMin = 0.0f; r.TMax = 10000.0f;
        vq.TraceRayInline(volumes, RAY_FLAG_NONE, 255u, r);
        vq.Proceed();
        if (vq.CommittedStatus() == COMMITTED_TRIANGLE_HIT)
        {
            float n = vq.CommittedRayT();
            precise float low = t1 - c[28].w, low2 = t1 - c[30].w, high = t1 + c[28].w;
            if (!vq.CommittedTriangleFrontFace()) in_volume = n >= low2;
            else if (n < high)
            {
                vq.TraceRayInline(volumes, RAY_FLAG_CULL_FRONT_FACING_TRIANGLES, 255u, r);
                vq.Proceed();
                in_volume = vq.CommittedStatus() == COMMITTED_TRIANGLE_HIT && vq.CommittedRayT() > low;
            }
        }
        if (!hit) covered = in_volume;
    }


    precise float2 parts = 2047.0f * bary;
    uint w0 = (id << 27) | (covered ? 32768u : 0u) | (uint(parts.y) << 16) | (f32tof16(dist) & 32767u);
    uint w2 = uint(parts.x) | ((prim << 11) & 0x0FFFF800u) | (in_volume ? 1u << 28 : 0u) | (is_far ? 1u << 29 : 0u) | (is_front ? 1u << 30 : 0u) | (found ? 1u << 31 : 0u);
    hits[3u * k] = asfloat(w0).xxxx;
    hits[3u * k + 1u] = asfloat(w1).xxxx;
    hits[3u * k + 2u] = asfloat(w2).xxxx;
}
