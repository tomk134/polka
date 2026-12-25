// 191ecaed66eea3b1, compute: CS_ShadowRenderTiledCascades. The sun's shadow, one group per tile of 16 x 16 pixels.
//
// A tile's word (table 0 +0x780, at the index table 1 +0x20 gives for the list, plus the group) holds x and y in tiles and
// 16 bits of flags. For each pixel: G-buffer, position, cascade, the edge in the shadow map averaged over two or four angles,
// the half-size far shadows, a march of 12 samples through the depth. Written: table 0 +0x7e0 the light's square root, +0x7c0 the
// colour, and bit 14 of the tile's flags where a wide penumbra was searched.
//
// Written anew for 32 lanes from the hand-made versions of jstBRA (larpcity/larp #5603) and ly05010419 (VODKA #939) in Tequila
// and Suspect, GPL-3.0; the names and the notes on the console's addresses are theirs. What is another way here:
// - No groupshared memory and no barrier unless the title asks for its short march (bit 5 of the march's flags): then only.
// - What cost the time was one wait after the other. So the fetches are asked for in batches, each as early as what it depends on
//   allows: table words, then constants, then pictures; the edge's 6 compares and 24 samples in one go; the march's 12 depths in one.
// - What is the same for the whole group is kept once a wave (WaveReadLaneFirst), not once a pixel.
// - What only the decals, the clouds, the haze, the march need is read where they are.
// - Where the coarse map of the cascades (least and greatest depth of 8 x 8 texels and their neighbours) already says that the edge
//   is all light, all shadow or narrow, neither the samples nor the haze that would only widen it are fetched.
// - Pixels beyond the last cascade's fade take no samples.
// - The materials' 27 flag words are the three questions asked of them.

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };   // ud[1].x table 0, .y table 1, .w the first group

ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

SamplerState samp_0 : register(s0, space0);               // linear, wrap
SamplerState samp_1 : register(s1, space0);               // linear, clamp
SamplerState samp_2 : register(s2, space0);               // point, clamp
SamplerComparisonState samp_3 : register(s3, space0);     // linear, clamp, compares
SamplerState samp_4 : register(s4, space0);               // point, border

#define P precise

groupshared uint wave_flags[8];

// ---------------------------------------------------------------------------------------------------
// The views.

struct View { uint slot; uint base; };

View constants_at(uint e)
{
    View v;
    bool placed = int(e) < 0;
    v.slot = min(placed ? HEAP_VIEW_SLOT : e, NULL_SLOT);
    v.base = placed ? e << 4u : 0u;
    return v;
}
View raw_view(uint e)
{
    View v;
    v.slot = min(e, NULL_SLOT);
    v.base = view_shifts.Load(min(e, 2097151u) << 2u);
    return v;
}
// The same for the whole group: kept once a wave.
View once(View v)
{
    v.slot = WaveReadLaneFirst(v.slot);
    v.base = WaveReadLaneFirst(v.base);
    return v;
}
uint   load1(View v, uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[v.slot]; return b.Load(v.base + at); }
uint2  load2(View v, uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[v.slot]; return b.Load2(v.base + at); }
uint3  load3(View v, uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[v.slot]; return b.Load3(v.base + at); }
uint4  load4(View v, uint at) { ByteAddressBuffer b = ResourceDescriptorHeap[v.slot]; return b.Load4(v.base + at); }
float  f1(View v, uint at) { return asfloat(load1(v, at)); }
float2 f2(View v, uint at) { return asfloat(load2(v, at)); }
float3 f3(View v, uint at) { return asfloat(load3(v, at)); }
float4 f4(View v, uint at) { return asfloat(load4(v, at)); }

Texture2D<float4> tex(uint e) { Texture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2D<uint4> tex_uint(uint e) { Texture2D<uint4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Texture2DArray<float4> tex_array(uint e) { Texture2DArray<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
RWTexture2D<float4> rwtex(uint e) { RWTexture2D<float4> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
Buffer<uint> buf(uint e) { Buffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }
RWBuffer<uint> rwbuf(uint e) { RWBuffer<uint> r = ResourceDescriptorHeap[min(e, NULL_SLOT)]; return r; }

// ---------------------------------------------------------------------------------------------------
// Arithmetic. `precise` keeps the console's order; where it has a mad there is one here.

float legacy(float a, float b) { P float p = a * b; return (a == 0.0f || b == 0.0f) ? 0.0f : p; }
float fract_(float a) { P float r = frac(a); return min(r, asfloat(0x3f7fffffu)); }
// y^2 first, then x^2, then z^2.
float len2_yxz(float3 v) { P float r = mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)); return r; }
float3 normalize_yxz(float3 v)
{
    P float l = len2_yxz(v);
    P float inv = l == 0.0f ? 0.0f : rsqrt(l);
    P float3 r = v * inv;
    return r;
}
float dot_yxz(float3 a, float3 b) { P float r = mad(a.z, b.z, mad(a.x, b.x, a.y * b.y)); return r; }
float2 sincos_turns(float x)
{
    P float a = (x - round(x)) * 6.28318548f;
    P float2 r = float2(sin(a), cos(a));
    return r;
}

float3 decode_oct_normal(float3 rgb)
{
    P float3 s = 255.0f * rgb;
    uint3 b = uint3(s);
    uint all = (b.z << 16u) | (b.y << 8u) | b.x;
    P float2 o = mad(0.000488400517f, float2(all & 0xfffu, (all >> 12u) & 0xfffu), -1.0f);
    P float oz = 1.0f - abs(o.x) - abs(o.y);
    P float fold = saturate(-oz);
    P float3 n = float3(o + select(0.0f <= o, -fold, fold), oz);
    P float inv = rsqrt(len2_yxz(n));
    P float3 r = n * inv;
    return r;
}

// The upper four bits of a byte, 0 to 1.
float hi_nibble(float x) { P float r = 0.0666666701f * float((uint(255.0f * x) >> 4u) & 15u); return r; }

float cascade_edge(float3 p, bool use_z)
{
    P float m = max(abs(p.x), abs(p.y));
    P float e = 5.00000048f * max(-0.4f + abs(-0.5f + p.z), 0.0f);
    return use_z ? max(e, m) : m;
}

// ---------------------------------------------------------------------------------------------------
// The shadow map's edge.

// 12 samples in a spiral: (cos, sin, radius, weight of what is in the way).
static const float4 SPIRAL[12] = {
    float4(-0.965925813f,  0.258819073f, 0.0441941731f,  0.955805838f),
    float4( 0.707106888f, -0.707106650f, 0.0950907245f,  0.904909253f),
    float4(-0.258819163f,  0.965925813f, 0.1575180000f,  0.842481971f),
    float4(-0.258819431f, -0.965925694f, 0.2296396640f,  0.770360351f),
    float4( 0.707106769f,  0.707106829f, 0.3102931380f,  0.689706862f),
    float4(-0.965925694f, -0.258819491f, 0.3986558910f,  0.601344109f),
    float4( 0.965926290f, -0.258817255f, 0.4941058750f,  0.505894125f),
    float4(-0.707107067f,  0.707106531f, 0.5961512920f,  0.403848708f),
    float4( 0.258819818f, -0.965925634f, 0.7043905850f,  0.295609415f),
    float4( 0.258816000f,  0.965926647f, 0.8184875850f,  0.181512415f),
    float4(-0.707105637f, -0.707107961f, 0.9381555910f,  0.061844409f),
    float4( 0.965925753f,  0.258819222f, 1.0631464700f, -0.063146472f),
};
// The rings of the penumbra: (-inner, outer).
static const float2 RINGS[12] = {
    float2(-0.00097656250f, 0.00195312488f), float2(-0.00195312488f, 0.00904224627f), float2(-0.00904224627f, 0.02481191980f),
    float2(-0.02481191980f, 0.05273437500f), float2(-0.05273437500f, 0.09628183390f), float2(-0.09628183390f, 0.15892651700f),
    float2(-0.15892651700f, 0.24414061000f), float2(-0.24414061000f, 0.35539636000f), float2(-0.35539636000f, 0.49616611000f),
    float2(-0.49616611000f, 0.66992193500f), float2(-0.66992193500f, 0.88013589400f), float2(-0.88013589400f, 1.13028038000f),
};

struct ShadowEdge
{
    uint map;            // the cascades' depth (table 0 +0x360)
    float2 at;           // the receiver in it
    float2 texel;
    float pen_r;         // the search's radius in texels
    float z_mul;         // from a difference in depth to a penumbra
    float blend;
    float z_step;
    bool wide;           // the title searches here: neither cascade 3 nor a narrow penumbra
    bool away;           // the surface is turned away from the sun
};

float edge_compare(ShadowEdge e, float2 d, float z)
{
    P float2 uv = mad(e.texel, d, e.at);
    return tex(e.map).SampleCmpLevelZero(samp_3, uv, z);
}

// The title's three compares at an angle and half a turn on: how many are lit.
float2 three(ShadowEdge e, float s, float c, float2 z)
{
    P float2 d0 = float2(s + s, 0.5f * c);
    P float2 d1 = float2(-c, 0.25f * s);
    P float2 d2 = float2(0.5f * s, -0.125f * c);
    float a0 = edge_compare(e, d0, z.x), a1 = edge_compare(e, d1, z.x), a2 = edge_compare(e, d2, z.x);
    float b0 = edge_compare(e, -d0, z.y), b1 = edge_compare(e, -d1, z.y), b2 = edge_compare(e, -d2, z.y);
    P float2 r = float2(a0 + a1 + a2, b0 + b1 + b2);
    return r;
}

// The title's three compares and, for a wide penumbra, its search with 12 samples and their rings, at the angle s = sin, c = cos
// (light.x) and half a turn on (light.y). z: the depth to compare at each. All samples are asked for before the first is looked at.
// Returns whether the two hold more than light alone or shadow alone.
bool edge_pair(ShadowEdge e, float s, float c, float2 z, out float2 light)
{
    P float2 d0 = float2(s + s, 0.5f * c);
    P float2 d1 = float2(-c, 0.25f * s);
    P float2 d2 = float2(0.5f * s, -0.125f * c);
    float a0 = edge_compare(e, d0, z.x), a1 = edge_compare(e, d1, z.x), a2 = edge_compare(e, d2, z.x);
    float b0 = edge_compare(e, -d0, z.y), b1 = edge_compare(e, -d1, z.y), b2 = edge_compare(e, -d2, z.y);
    P float2 cmp_sum, l;
    [branch]
    if (!e.wide)
    {
        cmp_sum = float2(a0 + a1 + a2, b0 + b1 + b2);
        l = 0.333333343f * cmp_sum;
        light = l;
        return any(l != 0.0f) && any(cmp_sum != 3.0f);
    }

    P float r_scale = mad(e.blend, 0.5f, 0.5f) * 2.0f;
    P float2 sc = e.pen_r * float2(s, c);
    P float dz_scale = e.pen_r * r_scale * e.z_step;
    P float2 sxy = e.texel.x * sc;
    P float2 txy = sc * (0.25f * e.texel.y);
    uint k;
    P float2 sum_wd = 0.0f;
    P float2 sum_w = 0.0f;
    uint hits = 0u;
    float2 depth[12];
    [unroll]
    for (k = 0u; k < 12u; ++k)
    {
        float4 tap = SPIRAL[k];
        P float2 d = float2(mad(tap.y, sxy.y, tap.x * sxy.x), mad(tap.y, txy.x, -(tap.x * txy.y)));
        P float2 uv0 = mad(tap.z, d, e.at);
        P float2 uv1 = mad(-tap.z, d, e.at);
        depth[k] = float2(tex(e.map).SampleLevel(samp_2, uv0, 0.0f).x, tex(e.map).SampleLevel(samp_2, uv1, 0.0f).x);
    }
    [unroll]
    for (k = 0u; k < 12u; ++k)
    {
        float4 tap = SPIRAL[k];
        P float2 at_z = mad(-tap.z, dz_scale, z);
        bool2 hit = at_z > depth[k];
        sum_wd = select(hit, mad(tap.w, depth[k], sum_wd), sum_wd);
        sum_w = select(hit, sum_w + tap.w, sum_w);
        hits |= (hit.x ? 1u << k : 0u) | (hit.y ? 0x1000u << k : 0u);
    }
    cmp_sum = float2(a0 + a1 + a2, b0 + b1 + b2);
    l = 0.333333343f * cmp_sum;
    bool2 lit = or(!e.away, 0.0001f <= l);

    P float2 avg_z = mad(1.0f / max(0.000010f, sum_w), -sum_wd, z);
    P float2 pen = select(sum_w != 0.0f, avg_z * e.z_mul, 0.0f);
    P float inv_pen = 1.0f / e.pen_r;
    pen = max(0.031250f, saturate(pen * inv_pen));
    P float2 pen_r2 = pen * pen;
    P float2 acc = e.away ? (float2)asfloat(0x3a800000u) : 0.000325520843f * cmp_sum;
    [unroll]
    for (k = 0u; k < 12u; ++k)
    {
        P float2 ring = saturate(RINGS[k].x + min(RINGS[k].y, pen_r2));
        acc = select(bool2(hits & (1u << k), hits & (0x1000u << k)), acc, acc + ring);
    }

    P float2 vis = acc * (1.0f / pen_r2);
    P float2 visl = vis * l;
    vis = e.away ? visl : vis;
    P float2 vis2 = vis * vis;
    P float2 blend_k = saturate(3.0f * pen) * e.blend;
    P float2 l2 = mad(blend_k, mad(vis2, mad(vis, -2.0f, 3.0f), -vis2), vis2);
    light = select(lit, l2, 0.0f);
    return any(light != 0.0f) && (hits != 0u || any(cmp_sum != 3.0f));
}

// ---------------------------------------------------------------------------------------------------
// The march towards the sun through the depth.

struct March
{
    float3 pos, step;    // u, v, depth
    float t;             // the step's length, only for the test with a thickness
    float scale;
    float jitter;
    float one;           // the bias + 1
    float2 left;         // the light a sample leaves: a depth with its sign set, one without
    float2 bias;
    float thick;
    bool thick_test;
};

void march_next(inout March m)
{
    P float3 pos = m.pos + m.step;
    P float3 step = m.step * m.scale;
    m.pos = pos;
    m.step = step;
}

float march_hit(March m, float acc, float d, float z, float t, bool tail, bool plain_too)
{
    bool neg = 0.0f > d;
    float a = abs(d);
    bool hit;
    [branch]
    if (m.thick_test)
    {
        P float mid = mad(m.thick, t, z);
        P float w = m.thick * t;
        P float diff = mid - a;
        hit = abs(diff) < w;
    }
    else
    {
        P float reach = (neg ? m.bias.x : m.bias.y) * (m.one - a);
        P float ray = m.one - z;
        hit = ray < reach && !(a < z);
    }
    if (tail && !plain_too)
        hit = hit && neg;
    P float r = acc * (neg ? m.left.x : m.left.y);
    return hit ? r : acc;
}

[numthreads(256, 1, 1)]
void main(uint3 group_id : SV_GroupID, uint gi : SV_GroupIndex)
{
    // What is asked for early and what late is chosen so that one wait serves for many: the waits after one another, not the number
    // of fetches, are what this program's time was.
    const uint t0 = ud[1].x >> 5u, t1 = ud[1].y >> 5u;
#define T0(n, b) table_lists.Load##n((t0 + ((b) >> 5u)) << 2u)
#define T1(n, b) table_lists.Load##n((t1 + ((b) >> 5u)) << 2u)
    uint2 w1_0 = T1(2, 0x0u);
    uint w1_80 = T1(, 0x80u);
    uint4 w1_c0 = T1(4, 0xc0u);                 // +0xc0, +0xe0, +0x100, +0x120
    uint2 w0_120 = T0(2, 0x120u);
    uint4 w0_320 = T0(4, 0x320u);
    uint2 w0_3c0 = T0(2, 0x3c0u);
    uint2 w0_420 = T0(2, 0x420u);
    uint2 w0_4c0 = T0(2, 0x4c0u);
    uint3 w0_520 = T0(3, 0x520u);
    uint w0_5e0 = T0(, 0x5e0u);
    uint4 w0_680 = T0(4, 0x680u);
    uint4 w0_720 = T0(4, 0x720u);
    uint2 w0_7c0 = T0(2, 0x7c0u);
    uint3 w0_860 = T0(3, 0x860u);

    // All of it is the same for the whole group: kept once a wave, not once a pixel.
    w1_0 = WaveReadLaneFirst(w1_0);
    w1_80 = WaveReadLaneFirst(w1_80);
    w1_c0 = WaveReadLaneFirst(w1_c0);
    w0_120 = WaveReadLaneFirst(w0_120);
    w0_320 = WaveReadLaneFirst(w0_320);
    w0_3c0 = WaveReadLaneFirst(w0_3c0);
    w0_420 = WaveReadLaneFirst(w0_420);
    w0_4c0 = WaveReadLaneFirst(w0_4c0);
    w0_520 = WaveReadLaneFirst(w0_520);
    w0_5e0 = WaveReadLaneFirst(w0_5e0);
    w0_680 = WaveReadLaneFirst(w0_680);
    w0_720 = WaveReadLaneFirst(w0_720);
    w0_7c0 = WaveReadLaneFirst(w0_7c0);
    w0_860 = WaveReadLaneFirst(w0_860);

    View light_view = once(raw_view(w1_0.x));
    View index_view = once(raw_view(w1_0.y));
    View target_view = once(raw_view(w1_80));
    View frame_view = once(raw_view(w0_120.y));
    View cloud_view = once(raw_view(w0_120.x));
    View casc = once(constants_at(w1_c0.y));
    View c100 = once(constants_at(w1_c0.z));
    View cam = once(constants_at(w1_c0.w));
    View haze = once(constants_at(w0_860.x));

    // The tile, and the constants every pixel uses.
    uint list = (load1(constants_at(w1_c0.x), 0u) & 31u) << 3u;
    uint march_word = load1(cam, 252u);
    float4 target = f4(target_view, 68u);       // width, height, 1 / width, 1 / height
    float4 cam0 = f4(cam, 0u);
    float4 cam1 = f4(cam, 16u);
    float3 cam2 = f3(cam, 32u);
    float2 cam_jit = f2(cam, 64u);
    float2 to_view0 = f2(target_view, 8u);      // the projection's a and b
    float3 casc0 = f3(casc, 0u);
    float3 casc1 = f3(casc, 16u);
    float4 casc2 = f4(casc, 32u);
    float3 light_dir = f3(light_view, 272u);
    float slope = f1(frame_view, 308u);
    uint frame_id = load1(frame_view, 1520u);
    uint2 ji = load2(frame_view, 1532u);
    uint in_mask = load1(frame_view, 1324u);
    uint has_cascades = load1(casc, 60u);
    bool has_coarse = load1(cam, 292u) != 0u;
    uint cam_flags = load1(cam, 280u);
    uint haze_flags = load1(haze, 1852u);
    float lift = f1(cam, 88u);

    uint tile = rwbuf(w0_720.w)[min(load1(index_view, list) + group_id.x + ud[1].w, 134217727u)];

    march_word = WaveReadLaneFirst(march_word);
    target = WaveReadLaneFirst(target);
    light_dir = WaveReadLaneFirst(light_dir);
    slope = WaveReadLaneFirst(slope);
    frame_id = WaveReadLaneFirst(frame_id);
    ji = WaveReadLaneFirst(ji);
    in_mask = WaveReadLaneFirst(in_mask);
    has_cascades = WaveReadLaneFirst(has_cascades);
    has_coarse = WaveReadLaneFirst(has_coarse);
    cam_flags = WaveReadLaneFirst(cam_flags);
    haze_flags = WaveReadLaneFirst(haze_flags);
    lift = WaveReadLaneFirst(lift);
    tile = WaveReadLaneFirst(tile);
    uint tile_flags = tile >> 16u;
    bool short_march = (march_word & 0x20u) != 0u;

    // 8 x 4 pixels a wave; gi keeps its place in the console's wave (four rows of 16).
    uint2 in_tile = uint2((gi & 7u) | ((gi & 0x20u) >> 2u), ((gi >> 3u) & 3u) | ((gi >> 4u) & 0xcu));
    uint2 px = uint2(tile & 0xffu, (tile >> 8u) & 0xffu) * 16u + in_tile;
    float2 px_f = float2(px);
    bool inside = all(target.xy > px_f);

    int3 at = int3(px, 0);
    uint stencil = tex_uint(w0_320.x).Load(at).y;
    float4 gb_normal = tex(w0_680.x).Load(at);
    float gb_mat = tex(w0_3c0.x).Load(at).w;
    float3 gb560 = tex(w0_520.z).Load(at).xzw;
    float depth = tex(w0_520.y).Load(at).x;
    float gb440_w = tex(w0_420.y).Load(at).w;
    float noise = tex_array(w0_5e0).Load(int4(px & 63u, 0, 0)).x;
    uint stencil_lo = stencil & 7u;

    float light = 0.0f;
    float3 colour = 0.0f;
    bool mark = false;

    // Only the title's short march asks its neighbours: the console's wave of 64 goes on where one of its pixels saw something.
    if (short_march)
    {
        if (gi < 8u)
            wave_flags[gi] = 0u;
        GroupMemoryBarrierWithGroupSync();
    }
    // What it carries over its second barrier.
    March late = (March)0;
    float late_acc = -1.0f;
    float late_away = 0.0f, late_near = 0.0f;
    uint late_slot = 0u;

    if (inside)
    {
        [branch]
        if (stencil_lo != 7u)
        {
            float3 n = decode_oct_normal(gb_normal.yzw);
            uint mat = uint(255.0f * gb_mat) & 31u;
            uint mat_bit = 1u << mat;
            float wants6 = gb560.x;

            // The materials' flags (0x03e0..0x05ec), asked for what they are used for.
            const uint TAKES_SUB = 0x101c189cu;       // 2 3 4 7 11 12 18 19 20 28: lit through where gb440_w is not 0
            const uint DECALS = 0x20600000u;          // 21 22 29
            bool through = (mat_bit & 0x28600060u) != 0u;       // & 0x490: 5 6 21 22 27 29
            bool detail = (mat_bit & 0x20680000u) != 0u;        // & 0xc20: 19 21 22 29
            float sub = 0.0f;
            if ((mat_bit & TAKES_SUB) != 0u)
            {
                sub = gb440_w;
                through = 0.0f < sub;
            }
            if ((mat_bit & 0x60u) != 0u)
                sub = gb440_w;
            if (mat == 27u)
                sub = hi_nibble(gb440_w);
            [branch]
            if ((mat_bit & DECALS) != 0u)
            {
                // Overlay, wetness and hair normals (0x0a10..0x0fdc).
                uint lin = uint(mad(target.x, px_f.y, px_f.x));
                uint mask_bit = (1u << (lin & 31u)) & buf(T0(, 0xa0u)).Load(lin >> 5u);
                float4 gb480 = tex(T0(, 0x480u)).Load(at);
                float4 gb740 = tex(w0_720.y).Load(at);
                float2 gb440 = tex(w0_420.y).Load(at).yz;
                float3 over = decode_oct_normal(gb480.xyz);
                P float over_w = 1.0f - gb480.w;
                bool wants = ((uint(255.0f * wants6) >> 6u) & 1u) != 0u;
                float blend_w = 0.0f;
                bool apply = false;
                if (mat == 29u)
                {
                    bool set = mask_bit != 0u;
                    apply = wants && set;
                    if (set)
                    {
                        blend_w = over_w;
                        P float3 o = mad(over_w, over - n, n);
                        over = normalize_yxz(o);
                    }
                    sub = gb740.w;
                }
                else
                {
                    uint by = uint(255.0f * gb740.y), bx = uint(255.0f * gb740.x);
                    uint frame = ((by << 8u) & 0x700u) | bx;
                    float det_mask = (by & 8u) == 0u ? gb740.z : 0.0f;
                    float3 fn = float3(0.0f, 0.0f, 1.0f), ft = float3(1.0f, 0.0f, 0.0f), fb = 0.0f;
                    float3 pert = n;
                    View detail_view = constants_at(T0(, 0x840u));
                    if (frame != 0x7ffu)
                    {
                        View frames = raw_view(T0(, 0x1e0u));
                        float3 f0 = asfloat(load3(frames, frame * 32u));
                        fn = asfloat(load3(frames, frame * 32u + 12u));
                        P float3 t = mad(fn, -dot_yxz(f0, fn), f0);
                        ft = normalize_yxz(t);
                        P float3 b = mad(fn.zxy, f0.yzx, -(fn.yzx * f0.zxy));
                        fb = normalize_yxz(b);
                        if (1.0f > gb740.z)
                        {
                            float2 det = f2(detail_view, 56u);       // strength, frequency
                            P float2 det_uv = det.y * gb440;
                            float2 det_s = tex(T0(, 0x2c0u)).SampleLevel(samp_0, det_uv, 0.0f).xy;
                            P float2 dn = det.x * mad(det_s, 2.0f, -1.0f);
                            P float3 pp = mad(dn.x, ft, dn.y * fb);
                            P float3 rp = mad(pp, 1.0f - gb740.z, n);
                            pert = normalize_yxz(rp);
                        }
                    }
                    P float3 o = mad(over - pert, over_w, pert);
                    over = normalize_yxz(o);
                    if (frame != 0x7ffu && 0.0196078438f < det_mask)
                    {
                        P float2 u = mad(gb440, 2.0f, -1.0f);
                        float3 p = f3(detail_view, 80u);
                        P float mag = sqrt(mad(u.x, u.x, u.y * u.y));
                        P float pw = exp2(legacy(p.z, log2(saturate(p.x * mag))));
                        P float3 w = mad(fb, u.y, ft * u.x);
                        P float winv = rsqrt(len2_yxz(w));
                        P float3 d = mad(-w, winv, -fn);
                        P float3 bf = mad(-pw, p.y * d, mad(p.y, d, fn));
                        P float binv = rsqrt(len2_yxz(bf));
                        P float3 nm = mad(mad(bf, binv, -n), det_mask, n);
                        n = normalize_yxz(nm);
                    }
                    blend_w = over_w;
                    apply = wants;
                }
                if (apply)
                {
                    P float3 o = mad(blend_w, over - n, n);
                    n = normalize_yxz(o);
                }
            }

            // Towards the sun's light: below 0 the surface faces it.
            float n_l = dot_yxz(light_dir, n);
            P float facing = 0.01f + -n_l;
            [branch]
            if (through || 0.0f <= facing)
            {
                light = 1.0f;
                float2 casc80 = f2(casc, 80u);
                float3 radii = f3(casc, 96u);
                uint2 fades = load2(casc, 136u);
                float3 s0 = f3(casc, 144u);
                float3 s1 = f3(casc, 160u);
                float3 s2 = f3(casc, 176u);
                float3 o0 = f3(casc, 208u);
                float3 o1 = f3(casc, 224u);
                float3 o2 = f3(casc, 240u);
                float2 texel = f2(casc, 344u);
                bool use_z = load1(casc, 452u) != 0u;
                // The clouds' plane, asked for with them.
                bool cloudy = (tile_flags & 8u) != 0u;
                float2 cp = 0.0f;
                float4 cm0 = 0.0f, cm1 = 0.0f, cm2 = 0.0f;
                float3 cam_pos = 0.0f;
                [branch]
                if (cloudy)
                {
                    cp = f2(cloud_view, 580u);
                    cm0 = f4(casc, 528u);
                    cm1 = f4(casc, 544u);
                    cm2 = f4(casc, 560u);
                    cam_pos = f3(cam, 48u);
                }

                P float rough_bias = slope * (mad(gb560.x, asfloat(0x40b84a12u), -2.879521f) * abs(mad(gb560.x, 2.0f, -1.0f)));
                if ((mat_bit & DECALS) != 0u)
                    rough_bias = 0.0f;
                P float2 uv = target.zw * (0.5f + px_f);
                P float2 ndc = mad(uv, float2(2.0f, -2.0f), float2(-1.0f, 1.0f));
                P float rx = cam0.w * (cam_jit.x + ndc.x);
                P float ry = cam1.w * (cam_jit.y + ndc.y);
                P float3 ray = mad(cam1.xyz, ry, cam0.xyz * rx) - cam2;
                P float3 lray = mad(casc2.xyz, ray.z, mad(casc1, ray.y, casc0 * ray.x));
                P float denom = to_view0.y + 1.0f;
                P float lin_z = to_view0.x * (1.0f / (denom - abs(depth)));
                float z_eval = lin_z;
                [branch]
                if ((mat_bit & 0x01800010u) != 0u)                  // & 0x40: 4 23 24
                {
                    P float rough = 1.0f - gb_normal.x;
                    if (0.0f == rough)
                    {
                        P float z_alt = to_view0.x * (1.0f / (denom - tex(T0(, 0x4a0u)).Load(at).x));
                        z_eval = z_alt;
                    }
                }

                // The clouds' shadow (0x1100..0x124c).
                [branch]
                if (cloudy)
                {
                    P float3 world = mad(z_eval, ray, cam_pos);
                    P float3 cl = float3(
                        cm0.w + mad(cm0.z, world.z, mad(cm0.y, world.y, cm0.x * world.x)),
                        cm1.w + mad(cm1.z, world.z, mad(cm1.y, world.y, cm1.x * world.x)),
                        cm2.w + mad(cm2.z, world.z, mad(cm2.y, world.y, cm2.x * world.x)));
                    P float2 a = abs(mad(cl.xy, 2.0f, -1.0f));
                    float3 cs = tex(w0_4c0.y).SampleLevel(samp_1, cl.xy, 1.0f).xyz;
                    bool on = a.x <= 1.0f && a.y <= 1.0f;
                    P float edge = saturate(10.0f * (-0.9f + max(a.x, a.y)));
                    edge = on ? edge : 1.0f;
                    cs = on ? cs : 0.0f;
                    P float d = min(cs.z, max(mad(cs.y, cl.z, -cs.x), 0.0f));
                    P float vis = saturate(exp2(-1.442695f * d) + cp.y);
                    P float l = mad(cp.x - vis, edge, vis);
                    light = l;
                }

                P float3 lpos = z_eval * lray;
                float jitter = fract_(mad(0.618034f, float(frame_id & 0x3fu), noise));

                // Two bits of the thing the pixel belongs to.
                bool sub_lit = 0.0f < sub;
                bool ent0 = false, ent1 = false;
                [branch]
                if (sub_lit && stencil_lo == 0u)
                {
                    uint id = (uint(255.0f * gb560.z) << 8u) | uint(255.0f * gb560.y);
                    View kinds = raw_view(T0(, 0x60u)), things = raw_view(T0(, 0x260u));
                    uint word = load1(kinds, (load1(things, id * 48u + 12u) >> 16u) * 32u + 24u);
                    ent0 = (word & 0x100000u) != 0u;
                    ent1 = (word & 0x300000u) == 0x200000u;
                }

                // ---- The cascades (0x1380..0x2654) ----
                float fade = 0.0f;
                float sun = 0.0f;
                colour = 1.0f;
                bool turned = 0.0f < n_l;
                [branch]
                if (has_cascades != 0u)
                {
                    // How far the surface leans, for the depth's bias.
                    P float n_v = -dot_yxz(n, ray);
                    P float half_slope = slope * 0.5f;
                    P float lean = max(-half_slope, min(half_slope, n_v * rough_bias));
                    P float base = mat != 6u ? min(abs(rough_bias), half_slope) * 0.5f : 0.0f;
                    P float recv = mad(1.5f, abs(lean), base);

                    P float thr = mad(-casc2.w, jitter, 0.5f);
                    P float3 thr3 = mad(radii.xyz, -texel.x, thr);
                    P float3 p0 = mad(s0, lpos, o0), p1 = mad(s1, lpos, o1), p2 = mad(s2, lpos, o2);
                    float3 m = float3(cascade_edge(p0, use_z), cascade_edge(p1, use_z), cascade_edge(p2, use_z));
                    bool in0 = m.x < thr3.x;
                    [branch]
                    if (in_mask != 0x3f800000u)
                    {
                        uint bit = uint(target.x) * px.y + px.x;
                        in0 = in0 && (load1(raw_view(T0(, 0x220u)), (bit >> 5u) << 2u) & (1u << (bit & 31u))) != 0u;
                    }
                    bool in1 = m.y < thr3.y, in2 = m.z < thr3.z;
                    bool c0 = in0, c1 = !in0 && in1, c2 = !in0 && !in1 && in2, c3 = !(in0 || in1 || in2);

                    uint cas = c0 ? 0u : c1 ? 1u : c2 ? 2u : 3u;
                    float3 p = c0 ? p0 : c1 ? p1 : p2;
                    float z_scale = c0 ? s0.z : c1 ? s1.z : s2.z;

                    // The fade at the end of the cascades.
                    P float fade_add = 0.0f;
                    fade = 1.0f;
                    if (fades.x != 0u)
                    {
                        float mm = min(1.0f, min(min(m.x, m.y), m.z));
                        [branch]
                        if (int(asfloat(fades.y)) != 3)
                        {
                            P float3 p3 = mad(f3(casc, 192u), lpos, f3(casc, 256u));
                            mm = min(mm, cascade_edge(p3, use_z));
                        }
                        P float fa = saturate(mad(mm, asfloat(0x41855556u), -7.0f));
                        P float fb = saturate(mad(mm, asfloat(0x41855556u), -6.0f));
                        fade = fb;
                        fade_add = fa * fa;
                    }

                    // Beyond the fade the sum is light whatever the maps hold; cascade 3 has no wide penumbra to mark.
                    sun = 1.0f;
                    [branch]
                    if (!(c3 && fade_add >= 1.0f))
                    {
                        [branch]
                        if (c3)
                        {
                            float3 s3 = f3(casc, 192u);
                            P float3 p3 = mad(s3, lpos, f3(casc, 256u));
                            p = p3;
                            z_scale = s3.z;
                        }
                        float cas_f = float(cas);
                        P float2 sm = float2(0.5f + p.x, 0.25f * (0.5f + cas_f + p.y));
                        float col_d = tex(w0_420.x).SampleLevel(samp_2, sm, 0.0f).x;
                        float2 coarse = tex(has_coarse ? w0_520.x : w0_420.x).SampleLevel(samp_2, sm, 0.0f).xy;
                        float pen_mask = tex(w0_720.z).Load(at).x;
                        if ((stencil & 8u) != 0u)
                            pen_mask = 1.0f;
                        float b_lo = f1(casc, 272u + 4u * cas);
                        float b_hi = f1(casc, 288u + 4u * cas);
                        float b_mx = f1(casc, 304u + 4u * cas);
                        float pen_z = f1(casc, 112u + 4u * cas);
                        float map_width = f1(casc, 336u);
                        float mask_k = f1(casc, 88u);
                        // What the haze needs, should the penumbra be wide.
                        float3 haze_a = 0.0f, cam_at = 0.0f, eye = 0.0f;
                        float4 haze_b = 0.0f, lo = 0.0f, hi = 0.0f;
                        float haze_k = 0.0f;
                        [branch]
                        if ((haze_flags & 3u) != 0u)
                        {
                            View maps = constants_at(w0_860.z);
                            haze_a = f3(haze, 1840u);
                            haze_b = f4(haze, 1856u);                         // colour, the height it ends at
                            cam_at = f3(c100, 192u);
                            eye = f3(cam, 48u);
                            haze_k = f1(casc, 76u);
                            [branch]
                            if ((haze_flags & 8u) != 0u)
                            {
                                lo = f4(maps, 0u);
                                hi = f4(maps, 16u);
                            }
                        }

                        P float far_w = saturate(-0.05f * (-35.0f + z_eval));
                        P float inv_cas = 1.0f / mad(cas_f + cas_f, far_w, 1.0f);
                        P float slope_bias = min(mad(saturate(n_l + 1.0f) * (1.0f / map_width), b_hi, b_lo), b_mx);
                        P float sm_z = mad(-(inv_cas * recv), z_scale, p.z);
                        P float k_ang = 0.0f;
                        P float extra = b_lo;
                        if (c0 && ent1 && turned)
                        {
                            k_ang = mad(7.0f, 1.0f - abs(n_l), 2.0f);
                            extra = k_ang * b_lo;
                        }
                        P float sm_z0 = sm_z - extra;
                        sm_z = mad(-slope_bias, k_ang + jitter, sm_z0);

                        // The coarse map holds the least and the greatest depth of 8 x 8 texels and of the four fields beside them
                        // (more where the search is wider). Is the penumbra narrow whatever the haze makes of it?
                        P float above = sm_z - coarse.x;
                        float pen_r = c0 ? radii.x : c1 ? radii.y : radii.z;            // cascade 3 has no wide one
                        float pen_blend = 0.0f;
                        if (0.0f < pen_mask)
                        {
                            P float r = mad(mask_k + -1.0f, pen_mask, 1.0f) * pen_r;
                            pen_r = r;
                            pen_blend = pen_mask;
                        }
                        bool narrow = c3 || 2.0f > pen_r;
                        if (has_coarse)
                        {
                            P float widest = mad(casc80.y, 1.0f, casc80.x);
                            P float z_most = above * (max(widest, casc80.x) * pen_z);
                            P float z_least = above * (min(widest, casc80.x) * pen_z);
                            P float top = mad(0.5f, z_scale, coarse.y);
                            narrow = narrow || !(2.0f < max(z_most, z_least)) || sm_z > top;
                        }
                        float z_mul = 0.0f;
                        [branch]
                        if (!narrow)
                        {
                            // Haze and clouds make the penumbra wider (0x17dc..0x1b1c).
                            P float soft = saturate(1.33333337f * (1.0f - light));
                            P float3 world = mad(z_eval, ray, eye);
                            P float rel_z = world.z - cam_at.z;
                            [branch]
                            if ((haze_flags & 3u) != 0u && haze_b.w > rel_z)
                            {
                            P float3 a = haze_a, b = haze_b.xyz;
                            [branch]
                            if ((haze_flags & 8u) != 0u)
                            {
                                P float2 d = world.xy - cam_at.xy;
                                P float2 e = saturate(abs(mad(-0.5f, hi.zw, d) - hi.xy) * (1.0f / (hi.zw * 0.5f)));
                                P float f = saturate(5.00000048f * (-0.8f + max(e.x, e.y)));
                                f = (f * f) * (-2.0f * f + 3.0f);
                                P float2 at_hi = float2((d.x - hi.x) * (1.0f / hi.z), mad(-(d.y - hi.y), 1.0f / hi.w, 1.0f));
                                P float2 at_lo = float2((d.x - lo.x) * (1.0f / lo.z), mad(-(d.y - lo.y), 1.0f / lo.w, 1.0f));
                                float4 a_hi = tex(w0_4c0.x).SampleLevel(samp_1, at_hi, 0.0f);
                                float4 a_lo = tex(w0_320.w).SampleLevel(samp_1, at_lo, 0.0f);
                                float4 b_hi4 = tex(w0_720.x).SampleLevel(samp_1, at_hi, 0.0f);
                                float4 b_lo4 = tex(w0_320.y).SampleLevel(samp_1, at_lo, 0.0f);
                                P float4 a4 = mad(f, a_lo - a_hi, a_hi);
                                P float4 b4 = mad(f, b_lo4 - b_hi4, b_hi4);
                                a = a4.xyz * a4.w;
                                b = b4.xyz * b4.w;
                            }
                            if ((haze_flags & 0x28u) == 0x28u)
                            {
                                a = haze_a * a;
                                b = haze_b.xyz * b;
                            }
                            if ((haze_flags & 0x10u) != 0u)
                            {
                                float4 to_a = f4(haze, 1792u);
                                float3 to_b = f3(haze, 1808u);
                                a = mad(to_a.w, to_a.xyz - a, a);
                                b = mad(to_a.w, to_b - b, b);
                            }
                            P float3 ab = max(a, b);
                            P float sum = ab.y + ab.x + ab.z;
                            P float path = max((haze_b.w - rel_z) * (1.0f / max(0.0001f, -casc2.z)), 0.0f);
                            P float att = 1.0f - exp2(haze_k * ((-1.442695f * sum) * path));
                            soft = max(soft, att);
                            }
                            P float zm = mad(casc80.y, saturate(soft), casc80.x) * pen_z;
                            z_mul = zm;
                            P float dz = above * zm;
                            narrow = has_coarse && !(2.0f < dz);
                        }
                        mark = !narrow;
                        P float2 turn = sincos_turns(jitter);

                        P float3 tint = 1.0f;
                        [branch]
                        if (col_d < sm_z)
                            tint = tex(w0_3c0.y).SampleLevel(samp_1, sm, 0.0f).xyz;

                        // All in front of, or all behind, what the coarse map holds where the three samples reach: no need to take
                        // them. A step of the map's 16 bits stays for the comparison's rounding.
                        bool known = false;
                        float known_light = 0.0f;
                        [branch]
                        if (narrow && has_coarse && !c3)
                        {
                            const float STEP = 3.1e-5f;
                            float other = mad(-slope_bias, k_ang + fract_(jitter + 0.5f), sm_z0);
                            float z_hi = saturate(max(sm_z, other)) + STEP, z_lo = saturate(min(sm_z, other)) - STEP;
                            bool bright = z_hi <= coarse.x, dark = z_lo > coarse.y;
                            [branch]
                            if (bright || dark)
                            {
                                // Near a corner the field across it counts too.
                                float2 in_cell = frac(sm / (texel * float2(8.0f, 2.0f)));
                                float2 reach = (max(2.0f * abs(turn), abs(turn.yx)) + 0.6f) * 0.125f;
                                [branch]
                                if (all(min(in_cell, 1.0f - in_cell) < reach))
                                {
                                    float2 across = tex(w0_520.x).SampleLevel(samp_2, sm + select(in_cell < 0.5f, -1.0f, 1.0f) * texel * float2(4.0f, 1.0f), 0.0f).xy;
                                    bright = bright && z_hi <= across.x;
                                    dark = dark && z_lo > across.y;
                                }
                                known = bright || dark;
                                known_light = bright ? 1.0f : 0.0f;
                            }
                        }

                        // The title takes its few samples at one angle, another in each pixel and frame, and leaves the averaging to
                        // the frames that follow; a pixel a moving car has just left has none. So angles a quarter turn apart are
                        // averaged here: two where they find nothing but light or nothing but shadow, four otherwise.
                        ShadowEdge edge;
                        edge.map = w0_320.z;
                        edge.at = sm;
                        edge.texel = texel;
                        edge.pen_r = pen_r;
                        edge.z_mul = z_mul;
                        edge.blend = pen_blend;
                        edge.z_step = b_lo;
                        edge.wide = !narrow;
                        edge.away = turned;
                        P float shine = known_light;
                        [branch]
                        if (!known)
                        [loop]
                        for (uint q = 0u; q < 2u; ++q)
                        {
                            // The angle and the dither of the depth's bias are one number: turn both.
                            float2 bias_q = float2(fract_(jitter + 0.25f * q), fract_(jitter + (0.25f * q + 0.5f)));
                            P float2 z_q = mad(-slope_bias, k_ang + bias_q, sm_z0);
                            float2 light_q;
                            bool mixed = edge_pair(edge, q == 0u ? turn.x : turn.y, q == 0u ? turn.y : -turn.x, z_q, light_q);
                            P float mean_q = 0.5f * (light_q.x + light_q.y);
                            P float mean_2 = 0.5f * (shine + mean_q);
                            shine = q == 0u ? mean_q : mixed ? mean_2 : shine;
                            if (!mixed)
                                break;
                        }

                        P float sun_f = saturate(fade_add + shine);
                        P float3 colour_f = saturate(fade_add + tint);
                        sun = sun_f;
                        colour = colour_f;
                    }
                }

                [branch]
                if (ent0)
                {
                    P float t = saturate(5.0f * n_l);
                    P float dim = saturate(mad(-(t * t), -2.0f * t + 3.0f, 1.0f));
                    P float s = dim * sun;
                    sun = s;
                }
                P float lit = sun * light;
                light = 0.0001f < sun ? lit : sun;

                [branch]
                if (0.0001f < light)
                {
                    P float unfaded = 1.0f - fade;

                    // ---- The far shadows in half size (0x26cc..0x2ab0) ----
                    [branch]
                    if ((tile_flags & 0x2004u) != 0u)
                    {
                        uint w0_6e0 = w0_680.w;
                        float ao;
                        if ((cam_flags & 2u) == 0u)
                        {
                            P float2 jr = 0.333333343f * float2(ji + px);
                            float2 js = float2(fract_(jr.x), fract_(jr.y));
                            uint rem9 = (frame_id + uint(int(mad(9.0f, js.y, 3.0f * js.x)))) % 9u;
                            P float turn9 = rem9 != 0u ? 0.1f * float((0x18476352u >> ((rem9 - 1u) << 2u)) & 15u) : asfloat(0x3f666666u);
                            P float2 sc9 = sincos_turns(turn9 * 0.5f);
                            uint x_m = uint(mad(-1.05f, sc9.y, px_f.x)) >> 1u;
                            uint x_p = uint(mad( 1.05f, sc9.y, px_f.x)) >> 1u;
                            uint x_s = uint(mad( 1.05f, sc9.x, px_f.x)) >> 1u;
                            uint y_s = uint(mad( 1.05f, sc9.x, px_f.y)) >> 1u;
                            uint y_m = uint(mad(-1.05f, sc9.x, px_f.y)) >> 1u;
                            uint y_p = uint(mad( 1.05f, sc9.y, px_f.y)) >> 1u;
                            int3 i0 = int3(x_m, y_s, 0), i1 = int3(x_s, y_p, 0), i2 = int3(x_p, y_m, 0), i3 = int3(x_m, y_m, 0);

                            uint4 hs = uint4(tex_uint(w0_6e0).Load(i0).x, tex_uint(w0_6e0).Load(i1).x, tex_uint(w0_6e0).Load(i2).x, tex_uint(w0_6e0).Load(i3).x);
                            uint hc = tex_uint(w0_6e0).Load(int3(px >> 1u, 0)).x;
                            float4 hd = 1.0f;
                            hd = float4(tex(w0_680.y).Load(i0).x, tex(w0_680.y).Load(i1).x, tex(w0_680.y).Load(i2).x, tex(w0_680.y).Load(i3).x);

                            bool4 near = 0.075f > abs(mad(-abs(z_eval), 1.0f / abs(hd), 1.0f));
                            P float4 sv = 0.00392156886f * float4(hs & 0xffu);
                            sv = sv * sv;
                            P float cv = 0.00392156886f * float(hc & 0xffu);
                            cv = cv * cv;
                            P float4 w = select(near, 1.0f, 0.0f);
                            P float w_sum = w.x + w.y + w.z + w.w;
                            P float acc = mad(sv.w, w.w, mad(sv.z, w.z, mad(sv.x, w.x, sv.y * w.y)));
                            bool any13 = ((hs.x | hs.y | hs.z | hs.w | hc) & 0x2000u) != 0u;
                            P float val = 0.0f == w_sum ? (any13 ? 0.0f : cv) : acc * (1.0f / w_sum);
                            P float val_f = saturate(val + unfaded);
                            ao = any13 ? val : val_f;
                        }
                        else
                        {
                            P float cv = 0.00392156886f * float(tex_uint(w0_6e0).Load(at).x & 0xffu);
                            ao = saturate(cv * cv);
                        }
                        P float l = ao * light;
                        light = l;
                    }

                    // ---- The march (0x2ab0..0x46b0) ----
                    [branch]
                    if (0.0001f < light)
                    {
                        // The march's constants.
                        float4 c96 = f4(cam, 96u);
                        float c156 = f1(cam, 156u), c276 = f1(cam, 276u);
                        float march_bias = f1(cam, 60u);
                        bool wide_step = load1(cam, 296u) != 0u;
                        float4 vp0 = f4(cam, 496u);
                        float4 vp1 = f4(cam, 512u);
                        float4 vp2 = f4(cam, 528u);
                        float4 vp3 = f4(cam, 544u);
                        float2 z0 = f2(c100, 360u);
                        float2 z1 = f2(c100, 376u);
                        float2 z2 = f2(c100, 392u);
                        float2 z3 = f2(c100, 408u);
                        uint depth_slot = load1(constants_at(w0_860.y), 536u);
                        P float near_k = saturate(unfaded * -2.0f + 1.0f);
                        bool st_b3 = (stencil & 8u) != 0u;
                        bool far_out = 0.0f == near_k;
                        bool special = ((stencil & 3u) == 1u || st_b3) && far_out;

                        P float3 pos_v = lin_z * ray;
                        P float3 from = mad(c96.w, n * lin_z, pos_v);

                        // The march's length, bias and darkness: near ones, and others where the cascades fade.
                        P float bias_neg = c96.y, opac = c96.z, reach = c96.x, bias_b2;
                        [branch]
                        if (!far_out)
                        {
                            float3 c112 = f3(cam, 112u);
                            float2 c240 = f2(cam, 240u);
                            float4 c256 = f4(cam, 256u);
                            float c272 = f1(cam, 272u);
                            bias_neg = mad(c112.y, near_k, c96.y);
                            opac = mad(c112.z, near_k, c96.z);
                            bias_b2 = mad(c240.y, near_k, c240.x);
                            reach = mad(c112.x, near_k, c96.x);
                            P float t = saturate((lin_z - c256.x) * (1.0f / (c256.y - c256.x)));
                            t = (t * t) * (-2.0f * t + 3.0f);
                            opac = mad(c272 - opac, t, opac);
                            reach = mad(c256.w - reach, t, reach);
                            bias_b2 = mad(t, c256.z - bias_b2, bias_b2);
                        }
                        else
                        {
                            bias_b2 = f1(cam, special ? 248u : 240u);
                            [branch]
                            if (special)
                            {
                                float2 c180 = f2(cam, 180u);
                                bias_neg = c180.y;
                                opac = f1(cam, 152u);
                                reach = c180.x;
                            }
                        }

                        // Off the surface along the normal of the depth itself, where the G-buffer's leans away from it.
                        [branch]
                        if ((stencil & 0x40u) != 0u || special || (sub_lit && !detail && stencil_lo != 5u))
                        {
                            float4 to_view1 = f4(target_view, 24u);
                            float2 to_view2 = f2(target_view, 40u);
                            float2 to_view01 = f2(target_view, 16u);
                            float pm00 = to_view01.x, pm01 = to_view01.y, pm02 = to_view1.x, pm10 = to_view1.y, pm11 = to_view1.z, pm12 = to_view1.w;
                            float pm20 = to_view2.x, pm21 = to_view2.y, pm22 = f1(target_view, 48u);
                            P float2 last_f = target.xy + -1.0f;
                            int2 last = int2(last_f);
                            bool2 end = px_f == last_f;
                            int2 step_i = select(end, -1, 1);
                            bool flip = end.x != end.y;
                            int2 here = int2(px);
                            int2 nx = clamp(int2(here.x + step_i.x, here.y), 0, last);
                            int2 ny = clamp(int2(here.x, here.y + step_i.y), 0, last);
                            float d_nx = tex(w0_520.y).Load(int3(nx, 0)).x;
                            float d_ny = tex(w0_520.y).Load(int3(ny, 0)).x;
                            P float2 inv_2 = float2(target.z, target.w);
                            P float2 ndc0 = float2(mad((px_f.x + 0.5f) * 2.0f, inv_2.x, -1.0f), mad(-((px_f.y + 0.5f) * 2.0f), inv_2.y, 1.0f));
                            P float2 ndc1 = float2(mad(float(step_i.x) * 2.0f, inv_2.x, ndc0.x), mad(-(float(step_i.y) * 2.0f), inv_2.y, ndc0.y));
                            P float z_x = to_view0.x * (1.0f / (denom - abs(d_nx)));
                            P float z_y = to_view0.x * (1.0f / (denom - abs(d_ny)));
                            P float3 ex = float3(
                                mad(mad(pm00, ndc1.x, mad(pm01, ndc0.y, pm02)), z_x, -pos_v.x),
                                mad(mad(pm10, ndc1.x, mad(pm11, ndc0.y, pm12)), z_x, -pos_v.y),
                                mad(mad(pm20, ndc1.x, mad(ndc0.y, pm21, pm22)), z_x, -pos_v.z));
                            P float3 ey = float3(
                                mad(mad(pm00, ndc0.x, mad(pm01, ndc1.y, pm02)), z_y, -pos_v.x),
                                mad(mad(pm10, ndc0.x, mad(pm11, ndc1.y, pm12)), z_y, -pos_v.y),
                                mad(mad(pm20, ndc0.x, mad(ndc1.y, pm21, pm22)), z_y, -pos_v.z));
                            P float3 cr = mad(ey.yzx, ex.zxy, -(ey.zxy * ex.yzx));
                            P float cr2 = len2_yxz(cr);
                            P float cr_inv = cr2 == 0.0f ? 0.0f : flip ? -rsqrt(cr2) : rsqrt(cr2);
                            P float3 geo_n = normalize_yxz(cr * cr_inv);
                            P float gdot = dot_yxz(geo_n, n);
                            P float g2 = gdot * gdot;
                            P float off = saturate(mad(-g2, g2, 1.0f)) * mad(0.005f, jitter, asfloat(0x3ba3d70au));
                            from = mad(off, geo_n, from);
                        }

                        P float z_len = max(lin_z, special ? asfloat(0x3ecccccdu) : 2.5f) * reach;
                        P float len_far = min(special ? asfloat(0x3e4ccccdu) : 8.0f, z_len);
                        P float len_near = mad(mad(z_len, mad(0.65f, near_k, 1.0f), -8.0f), near_k, 8.0f);
                        float len = far_out ? len_far : len_near;
                        P float op = sqrt(opac);
                        bool b2 = (march_word & 4u) != 0u;
                        bool plain_too = !short_march && ((march_word & 0x10u) == 0u || (!far_out && near_k > jitter));

                        P float3 to = from - light_dir * len;
                        P float4 clip = vp3 + mad(vp2, to.z, mad(vp1, to.y, vp0 * to.x));
                        clip.y = -clip.y;
                        P float inv_w = 1.0f / clip.w;
                        P float2 end_h = (clip.xy + clip.w) * 0.5f;
                        P float end_z = clip.z * inv_w;
                        P float2 start = z3 + mad(z2, from.z, mad(z1, from.y, z0 * from.x));
                        P float inv_s = 1.0f / start.y;
                        P float start_z = start.x * inv_s;
                        P float inv_steps = 1.0f / (special ? 6.0f : 32.0f);
                        P float3 step = float3(mad(end_h, inv_w, -uv), mad(inv_s, -start.x, end_z)) * inv_steps;
                        P float2 pix = target.xy * step.xy;
                        P float pix_inv = rsqrt(mad(pix.x, pix.x, pix.y * pix.y));
                        P float3 pos = mad(step * (wide_step ? 2.0f : 1.0f), pix_inv, float3(uv, start_z));

                        March m;
                        m.pos = pos;
                        m.step = step;
                        m.t = inv_steps;
                        m.scale = special ? asfloat(0x3f933333u) : 1.25f;
                        m.jitter = jitter;
                        m.one = march_bias + 1.0f;
                        m.left = 1.0f - float2(op, !b2 ? op : st_b3 ? asfloat(0x3f666666u) : c276);
                        m.bias = float2(b2 ? bias_b2 : bias_neg, bias_neg);
                        m.thick_test = (march_word & 0x200u) != 0u;
                        P float dz_end = end_z - pos.z;
                        P float thick = max(abs(dz_end), pos.z - dz_end);
                        m.thick = thick;

                        Texture2D<float4> depths = tex(min(depth_slot & 0x7ffffffu, TITLE_LIMIT));
                        uint k;
                        float dk[12];
                        March w = m;
                        [unroll]
                        for (k = 0u; k < 12u; ++k)
                        {
                            if (k > 0u)
                                march_next(w);
                            P float2 a = mad(w.step.xy, jitter, w.pos.xy);
                            dk[k] = depths.SampleLevel(samp_4, a, 0.0f).x;
                        }
                        float ts = m.t;
                        float acc = 1.0f;
                        [unroll]
                        for (k = 0u; k < 4u; ++k)
                        {
                            if (k > 0u)
                            {
                                march_next(m);
                                P float tn = ts * m.scale;
                                ts = tn;
                            }
                            P float z = mad(m.step.z, jitter, m.pos.z);
                            acc = march_hit(m, acc, dk[k], z, ts, false, true);
                        }
                        m.t = ts;
                        float away = -0.0f > n_l ? 1.0f : 0.0f;
                        P float near = saturate((!special && (stencil_lo - 3u) > 1u ? c156 : asfloat(0x3c4ccccdu)) * lin_z);

                        [branch]
                        if (short_march)
                        {
                            P float2 e = m.pos.xy + m.step.xy;
                            P float2 probe = mad(end_h * inv_w - e, jitter, e);
                            uint slot = (through ? 4u : 0u) + (in_tile.y >> 2u);
                            if (0.0f > tex(w0_520.y).SampleLevel(samp_4, probe, 0.0f).x)
                                InterlockedOr(wave_flags[slot], 1u);
                            late = m;
                            late_acc = acc;
                            late_away = away;
                            late_near = near;
                            late_slot = slot;
                        }
                        else
                        {
                            [unroll]
                            for (k = 4u; k < 12u; ++k)
                            {
                                march_next(m);
                                P float tn = ts * m.scale;
                                ts = tn;
                                P float z = mad(m.step.z, jitter, m.pos.z);
                                acc = march_hit(m, acc, dk[k], z, ts, true, plain_too);
                            }
                            P float base = mad(-1.0f + acc, away, 1.0f);
                            P float vis = saturate(mad(acc - base, near, base));
                            P float l = vis * light;
                            light = l;
                        }
                    }
                }

                [branch]
                if (!short_march)
                {
                    P float l = mad(lift, 1.0f - light, light);
                    P float3 c = mad(lift, 1.0f - colour, colour);
                    light = l;
                    colour = c;
                }
                else if (late_acc < 0.0f)
                    late_acc = -2.0f;                    // no march, but the lift
            }
        }
    }

    // The short march goes on where the console's wave saw something, always with the depths that have their sign set only.
    if (short_march)
    {
        GroupMemoryBarrierWithGroupSync();
        if (late_acc != -1.0f)
        {
            if (late_acc >= 0.0f)
            {
                float acc = late_acc;
                if (acc != 0.0f && wave_flags[late_slot] != 0u)
                {
                    Texture2D<float4> depths = tex(min(load1(constants_at(w0_860.y), 536u) & 0x7ffffffu, TITLE_LIMIT));
                    float ts = late.t;
                    [loop]
                    for (uint k = 0u; k < 8u; ++k)
                    {
                        march_next(late);
                        P float tn = ts * late.scale;
                        ts = tn;
                        P float3 a = mad(late.step, late.jitter, late.pos);
                        acc = march_hit(late, acc, depths.SampleLevel(samp_4, a.xy, 0.0f).x, a.z, ts, true, false);
                    }
                }
                P float base = mad(-1.0f + acc, late_away, 1.0f);
                P float vis = saturate(mad(acc - base, late_near, base));
                P float l = vis * light;
                light = l;
            }
            P float l = mad(lift, 1.0f - light, light);
            P float3 c = mad(lift, 1.0f - colour, colour);
            light = l;
            colour = c;
        }
    }

    if (inside)
    {
        P float root = sqrt(light);
        rwtex(w0_7c0.y)[px] = root;
        rwtex(w0_7c0.x)[px] = colour.xyzx;
    }

    if (WaveActiveAnyTrue(mark) && WaveIsFirstLane())
    {
        uint2 tiles = (uint2(target.xy) + 15u) >> 4u;
        uint i = tiles.x * ((tile >> 8u) & 0xffu) + (tile & 0xffu) + ((tiles.y * tiles.x) << 1u);
        InterlockedOr(rwbuf(w0_720.w)[min(i, 134217727u)], 0x4000u);
    }
}
