// 2f03a2df10503cef, compute: CS_DepthProcessingHBO. One group per tile of 16 x 16 pixels, a thread per 2 x 2 of them.
// From the depth, the flags, the material and two channels of the surface it makes
// - the depth with the surface's displacement in it, its sign set for materials 5 (of kind 3) and 6 (table 1 +0x140),
// - the smallest depth of 2 x 2 (+0x60) and of 4 x 4 (+0xa0), the largest distance of 2 x 2 (+0x120),
// - for the tile: the nearest and farthest distance (+0x40), the farthest one of what is not sky (+0xe0), where the
//   nearest and the farthest pixel lie (+0x100), which kinds of pixels it has (+0x80), and for 2 x 2 tiles the work the
//   later passes have there (+0xc0),
// - a 2 in each voxel around the camera next to the thread's place whose middle faces the camera (table 0 +0x1520).
//
// Written by hand after the translation of the console's code and Tequila's version of the program (GPL-3.0; its names and
// its reading of the program); GPL-3.0. Every value it writes is the translation's, bit for bit.
//
// What made the translation slow on an RTX 5070 Ti, and what is here instead:
// - The card joins what the lanes of ONE store write next to each other; a store by one lane costs what one by 32 costs.
//   The four taps of a lane go out in four stores of whole 4 x 8 blocks (the lanes of a row swap them), not in four
//   stores with a gap at every second pixel. The voxels of a wave go out eight a store, once, not eight stores a thread.
// - Its waves of 64 were made of 32 lanes with 22 barriers. Here each of the two waves takes its own minimum, maximum and
//   OR, one barrier, and the first lane puts the two together. The work mask needs none: each wave ORs its own.
// - The more textures the threads write side by side, the dearer each: the tile's four are written directly behind the
//   depth, before the surface is looked at.
// - The kinds of the tile's pixels are a set of 16 bits, read out once a tile, not eight tests a pixel.
// - The direction to a voxel is not made a unit vector for the sign of a product, but next to 0 (see there).
//
// The tables' views come from the lists (t252): the build binds none of them at a register for this program.

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };   // 4: table 0, 5: table 1
SamplerState point_clamp : register(s0, space0);
SamplerState linear_clamp : register(s1, space0);
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

// A raw view and the byte in it where the console's begins: with the top bit set the word is a place in the heap's view.
struct Raw { uint slot; uint begin; };
Raw constants_of(uint e)
{
    bool placed = (e >> 31u) != 0u;
    Raw r; r.slot = placed ? HEAP_VIEW_SLOT : e; r.begin = placed ? e << 4u : 0u;
    return r;
}
Raw raw_of(uint e)
{
    Raw r; r.slot = HEAP_VIEW_SLOT; r.begin = e << 4u;
    [branch] if ((e >> 31u) == 0u) { r.slot = e; r.begin = view_shifts.Load(min(e, 2097151u) << 2u); }
    return r;
}
ByteAddressBuffer raw_view(Raw r) { ByteAddressBuffer b = ResourceDescriptorHeap[r.slot]; return b; }
Texture2D<float4> tex(uint i) { Texture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
RWTexture2D<float4> uav(uint i) { RWTexture2D<float4> t = ResourceDescriptorHeap[i]; return t; }
uint entry0(uint k) { return table_lists.Load(((ud[1].x + k * 32u) >> 5u) << 2u); }

float3 normalized(float3 v)
{
    float n = mad(v.z, v.z, mad(v.x, v.x, v.y * v.y));
    precise float inv = rsqrt(max(n, asfloat(0x00800000)));
    precise float3 r = v * inv;
    return r;
}
float largest(float4 v) { return max(max(v.x, v.y), max(v.z, v.w)); }
float smallest(float4 v) { return min(min(v.x, v.y), min(v.z, v.w)); }
uint any_of(uint4 v) { return v.x | v.y | v.z | v.w; }
bool beyond_one(float3 q) { return max(max(abs(q.x), abs(q.y)), abs(q.z)) > 1.0; }

struct Half { float3 range; uint nearest, farthest, kinds; };
groupshared Half halves[2];

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint id : SV_GroupIndex)
{
    uint lane = WaveGetLaneIndex(), in8 = lane & 7u;
    uint2 local = uint2(id & 7u, id >> 3u);
    uint2 xy = group.xy * 8u + local;
    uint2 pixel = xy * 2u;
    uint at1 = (ud[1].y >> 5u) << 2u;
    uint4 e0 = table_lists.Load4(at1), e4 = table_lists.Load4(at1 + 16u), e8 = table_lists.Load4(at1 + 32u);
    uint e12 = table_lists.Load(at1 + 48u);

    // The taps in a Gather's order: (0, 1), (1, 1), (1, 0), (0, 0).
    Raw r_proj = constants_of(e12);
    float4 projection = asfloat(raw_view(r_proj).Load4(r_proj.begin));
    float2 uv = float2(pixel + 1u) * projection.xy;
    Texture2D<float4> surface = tex(entry0(125u));
    float4 z = tex(entry0(110u)).GatherRed(point_clamp, uv);
    uint4 f = asuint(tex(entry0(54u)).GatherGreen(point_clamp, uv));
    // 255 * a is a whole number exactly (all 256 tried); with 2^23 added it stands in the low bits.
    uint4 mat = asuint(mad(tex(entry0(73u)).GatherAlpha(point_clamp, uv), 255.0, 8388608.0)) & 31u;
    float4 h = mad(surface.GatherRed(point_clamp, uv), 2.0, -1.0);
    Raw r_disp = raw_of(entry0(24u));
    float scale = asfloat(raw_view(r_disp).Load(r_disp.begin + 308u));
    Raw r_cam = raw_of(e0.x);
    ByteAddressBuffer camera = raw_view(r_cam);
    float4 c0 = asfloat(camera.Load4(r_cam.begin + 16u));
    float4 c1 = asfloat(camera.Load4(r_cam.begin + 32u));
    float2 c2 = asfloat(camera.Load2(r_cam.begin + 48u));
    float nearZ = projection.z;
    float k = projection.w + 1.0;

    // Materials 21, 22 and 29 of kinds 1 and 5 are special; the depth of kinds 0, 1, 2, 4 and 5 is moved but for those.
    uint4 kind = f & 7u;
    bool4 special = and((f & 3u) == 1u, ((0x20600000u >> mat) & 1u) != 0u);
    bool4 moved = and(and(z != 0.0, !special), ((0x37u >> kind) & 1u) != 0u);
    float4 denom = k - z;
    precise float4 quot = nearZ * rcp(denom);
    float4 d = nearZ == 0.0 ? 0.0 : quot;
    float4 delta = (asfloat(0x40384a12) * abs(h)) * h;
    float4 dist = select(moved, mad(-delta, scale, d), d);
    float4 corrected = mad(rcp(mad(scale * delta, -denom, nearZ)), -(nearZ * denom), k);
    float4 outZ = select(moved, corrected, z);
    bool4 flip = or(mat == 6u, and(mat == 5u, kind == 3u));
    float4 signedZ = select(flip, -outZ, outZ);

    // The taps of two neighbouring lanes fill a 4 x 2 block. Lane j of a row of eight writes texel j of the row's four
    // blocks, one a store: from lane 2 b + (j >> 2), its tap j & 3. Each lane turns its taps so that one swap a store does.
    float4 sent = (in8 & 2u) != 0u ? signedZ.yzwx : signedZ;
    sent = (in8 & 4u) != 0u ? sent.zwxy : sent;
    uint from = (lane & 24u) + (in8 >> 2u);
    float4 got = float4(WaveReadLaneAt(sent.x, from + ((in8 & 3u) << 1u)), WaveReadLaneAt(sent.w, from + (((in8 + 1u) & 3u) << 1u)),
                        WaveReadLaneAt(sent.z, from + (((in8 + 2u) & 3u) << 1u)), WaveReadLaneAt(sent.y, from + (((in8 + 3u) & 3u) << 1u)));
    got = (in8 & 1u) != 0u ? got.wxyz : got;
    got = (in8 & 2u) != 0u ? got.zwxy : got;
    uint2 to = uint2(group.x * 16u + ((in8 >> 1u) & 2u) + (((in8 + 1u) >> 1u) & 1u), pixel.y + (((in8 >> 1u) & 1u) ^ 1u));
    RWTexture2D<float4> signed_depth = uav(e8.z);
    signed_depth[to] = got.x;
    signed_depth[to + uint2(4, 0)] = got.y;
    signed_depth[to + uint2(8, 0)] = got.z;
    signed_depth[to + uint2(12, 0)] = got.w;

    float m = min(1e7, smallest(outZ));
    float lo = smallest(dist), hi = largest(dist);
    uav(e8.y)[xy] = hi;
    uav(e0.w)[xy] = m;
    uint bits = min(asuint(m), WaveReadLaneAt(asuint(m), lane ^ 1u));
    bits = min(bits, WaveReadLaneAt(bits, lane ^ 8u));
    [branch] if (((local.x | local.y) & 1u) == 0u) uav(e4.y)[xy >> 1u] = asfloat(min(bits, 0x7f7fffffu));

    // The tile. A pixel's word: its distance as half a float, then its y and x in the tile.
    uint4 packed = (f32tof16(dist) << 16u) + ((local.x << 9u) + (local.y << 1u) + uint4(1u, 257u, 256u, 0u));
    uint4 low = select(z == 0.0, 0xffffffffu, packed), high = select(z == 0.0, 0u, packed);
    Half t;
    t.range = float3(WaveActiveMin(lo), WaveActiveMax(hi), WaveActiveMax(largest(select(z == 0.0, 0.0, dist))));
    t.nearest = WaveActiveMin(min(min(low.x, low.y), min(low.z, low.w)));
    t.farthest = WaveActiveMax(max(max(high.x, high.y), max(high.z, high.w)));
    t.kinds = WaveActiveBitOr(any_of(1u << (f & 15u)) | (any(z != 0.0) ? 0x10000u : 0u));
    if ((id & 31u) == 0u) halves[id >> 5u] = t;
    GroupMemoryBarrierWithGroupSync();
    [branch] if (id == 0u)
    {
        Half p = halves[0], q = halves[1];
        uint both = p.kinds | q.kinds, kinds = both & 0xffffu;
        // Kinds 1 and 5 say 1, 7 says 2, flag 8 says 4, kind 3 says 8. High four bits: what any pixel says; low ones: what
        // all say, where kind 7 counts for 1, 4 and 8; or 2, if all are of kind 7.
        uint some = ((kinds & 0x2222u) != 0u ? 16u : 0u) | ((kinds & 0x8080u) != 0u ? 32u : 0u) | ((kinds & 0xff00u) != 0u ? 64u : 0u) | ((kinds & 0x0808u) != 0u ? 128u : 0u);
        uint all_say = ((kinds & ~0xa2a2u) == 0u ? 1u : 0u) | ((kinds & ~0xff80u) == 0u ? 4u : 0u) | ((kinds & ~0x8888u) == 0u ? 8u : 0u);
        all_say = (kinds & ~0x8080u) == 0u ? 2u : all_say;
        uint places = (min(p.nearest, q.nearest) << 16u) | (max(p.farthest, q.farthest) & 65535u);
        float farthest_seen = (both & 0x10000u) != 0u ? max(q.range.z, p.range.z) : asfloat(camera.Load(r_cam.begin + 56u));
        uav(e0.z)[group.xy] = float4(min(q.range.x, p.range.x), max(q.range.y, p.range.y), 0.0, 0.0);
        uav(e4.w)[group.xy] = farthest_seen;
        uav(e8.x)[group.xy] = asfloat(places);
        uav(e4.x)[group.xy] = asfloat(some | all_say);
    }

    float2 ndc = mad(uv, float2(2.0, -2.0), float2(-1.0, 1.0));
    float3 ray = mad(float3(c0.x, c0.w, c1.z), ndc.x, mad(ndc.y, float3(c0.y, c1.x, c1.w), float3(c0.z, c1.y, c2.x)));
    float3 pos = ray * (((xy.x ^ xy.y) & 1u) ? lo : hi);
    Raw r_scene = raw_of(entry0(22u));
    ByteAddressBuffer scene = raw_view(r_scene);
    uint base = r_scene.begin;

    uint work = 0u;
    [branch] if (any(z > 0.0))
    {
        float4 g = surface.GatherGreen(point_clamp, uv);
        uint3 params = scene.Load3(base + 524u);
        float inv = rcp(asfloat(0x3ef7c491) - f16tof32(scene.Load(base + 504u) >> 16u));
        float blend = 0.0;
        [branch] if ((f.x & 72u) == 0u && (params.z & 4096u) != 0u)
        {
            Raw r_origin = constants_of(e8.w);
            float2 origin = asfloat(raw_view(r_origin).Load2(r_origin.begin + 192u));
            float2 coord = mad(f16tof32(uint2(params.x >> 16u, params.x)), pos.xy - origin, f16tof32(uint2(params.y >> 16u, params.y)));
            float2 gb = tex(e0.y).SampleLevel(linear_clamp, coord, 0.0).yz;
            float weight = saturate((gb.x - 0.1) * asfloat(0x3f8e38e4));
            blend = kind.x == 4u ? weight * gb.y : weight;
        }
        work = (any_of(mat) != 0u ? 32u : 0u) | (any(special) ? 16u : 0u);
        bool4 seen = z > 0.0, valid = and(seen, !special);
        // With nothing blended in and no value below 0 the two ramps below are one and the strength is 0.
        [branch] if (blend == 0.0 && smallest(g) >= 0.0)
            work |= any(and(valid, saturate(inv * (saturate(g) - 0.02)) > 0.02)) ? 1u : 0u;
        else
        {
            float4 a = saturate(g);
            bool4 adjust = or((f & 72u) == 0u, (f & 79u) == 67u);
            float4 b = mad(-saturate(mad(-10.0, a, 1.0)), max(saturate(-g), blend), a);
            float4 before = saturate(inv * (a - 0.02));
            float4 after = select(adjust, saturate(inv * (saturate(b) - 0.02)), before);
            float4 below = saturate(-select(adjust, max(b, -1.0), g));
            float4 strength = saturate((below - 0.02) * asfloat(0x3f829cbc));
            work |= any(and(valid, after > 0.02)) ? 1u : 0u;
            work |= any(or(and(valid, strength > 0.02), and(seen, abs(before - after) > 0.001))) ? 4u : 0u;
        }
    }
    work = WaveActiveBitOr(work);
    [branch] if (lane == 0u && work != 0u)
    {
        RWTexture2D<uint> region = ResourceDescriptorHeap[e4.z];
        InterlockedOr(region[group.xy >> 1u], work);
    }

    // The voxels: the first level the place lies in.
    uint levels = min(scene.Load(base + 1836u) - 1u, 4095u);
    uint2 size = scene.Load2(base + 1032u);
    uint level = 0u;
    float4 row = asfloat(scene.Load4(base + 1200u));
    float3 at = mad(float3(row.ww, asfloat(scene.Load(base + 1292u))), pos, row.xyz);
    bool beyond = beyond_one(at);
    [loop] while (beyond && level < levels)
    {
        level++;
        row = asfloat(scene.Load4(base + 1200u + 16u * level));
        at = mad(float3(row.ww, asfloat(scene.Load(base + 1292u + 16u * level))), pos, row.xyz);
        beyond = beyond_one(at);
    }
    uint hits = 0u, first = 0u;
    [branch] if (!beyond)
    {
        float3 dim = float3(size.xxy);
        float3 uvw = mad(at, 0.5, 0.5);
        int3 cell = int3(mad(dim, uvw, -0.5));
        float3 offset = mad(-dim, uvw, 0.5);
        first = ((level * size.x + cell.x) * size.x + cell.y) * size.y + cell.z;
        // Whether a voxel's middle faces the camera is the sign of a product. The original makes it of unit vectors: that
        // sign can only differ from this one's next to 0, and there it is made as the original makes it.
        float3 p0 = (offset + float3(cell)) * ray, p1 = (offset + float3(cell + 1)) * ray;
        float4 pyz = float4(p0.y + p0.z, p0.y + p1.z, p1.y + p0.z, p1.y + p1.z);
        float4 f0 = p0.x + pyz, f1 = p1.x + pyz;
        float unsure = 2e-5 * (abs(ray.x) + abs(ray.y) + abs(ray.z));
        uint inside = (uint(cell.x) < size.x ? 0x0fu : 0u) | (uint(cell.x + 1) < size.x ? 0xf0u : 0u);
        inside &= (uint(cell.y) < size.x ? 0x33u : 0u) | (uint(cell.y + 1) < size.x ? 0xccu : 0u);
        inside &= (uint(cell.z) < size.y ? 0x55u : 0u) | (uint(cell.z + 1) < size.y ? 0xaau : 0u);
        hits = (any_of(select(f0 < -unsure, uint4(1u, 2u, 4u, 8u), 0u)) | any_of(select(f1 < -unsure, uint4(16u, 32u, 64u, 128u), 0u))) & inside;
        [branch] if (min(smallest(abs(f0)), smallest(abs(f1))) <= unsure)
        {
            float3 view = -normalized(ray);
            hits = 0u;
            [loop] for (uint i = 0u; i < 8u; ++i)
            {
                float3 dir = normalized(offset + float3(cell + int3(i >> 2u, (i >> 1u) & 1u, i & 1u)));
                hits |= saturate(mad(dir.z, view.z, mad(view.x, dir.x, view.y * dir.y))) > 0.0 ? 1u << i : 0u;
            }
            hits &= inside;
        }
    }
    // The lanes at the same eight voxels mark them together, a voxel a lane, in one store. At most 32 different places.
    RWBuffer<float4> voxels = ResourceDescriptorHeap[entry0(169u)];
    uint step_to = ((in8 >> 2u) * size.x + ((in8 >> 1u) & 1u)) * size.y + (in8 & 1u);
    [loop] for (uint turn = 0u; turn < 32u; ++turn)
    {
        uint left = WaveActiveBallot(hits != 0u).x;
        if (left == 0u) break;
        uint place = WaveReadLaneAt(first, firstbitlow(left));
        bool same = first == place;
        uint all_hits = WaveActiveBitOr(same ? hits : 0u);
        if (lane < 8u && ((all_hits >> in8) & 1u) != 0u) voxels[min(place + step_to, 0x07ffffffu)] = asfloat(2u);
        if (same) hits = 0u;
    }
}
