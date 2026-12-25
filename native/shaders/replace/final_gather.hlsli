// CS_FinalGather: the light every pixel gets from the probes on the screen's grid. Two programs of the pack from one source:
//   2dc364df5d3278b8  CS_FinalGather_0_1_1_0, the tiles with plain surfaces;
//   940c2635dc1312f4  CS_FinalGather_1_1_1_0 (THROUGH = 1), the tiles where light may come through a surface (skin, leaves, cloth).
// Written again by hand for speed; the same result but for the last bit. What the pack's program does was read from Tequila's
// version of it (GPL-3.0, with thanks) and from the pack's own code.
//
// Where the time goes is the look at some ten probes a pixel, so there:
// - a probe's distance from the pixel's plane is linear in its pixel and its depth: one mad for each instead of a ray and a position;
//   that weight and the one by distance on the grid are one power of two;
// - no branches by pixel: a wave of 32 nearly always has some pixel that needs the work;
// - a cell's next probe is asked for before the present one is worked on, and the first ones of the four cells together;
// - the four kept probes: the one with the least weight always sits in x, so there is nothing to search;
// - the nearest probe, needed only where no probe counts at all (some 1 % of the pixels), is looked for only there;
// - no divisions, few whole numbers and conversions, few values alive across the loops.
// After it: SH along one direction with the factors taken out once, the chosen probe's data asked for together, the second normal
// decoded only where it is another one, the mips' edges from the number's own exponent.
#ifndef THROUGH
#define THROUGH 0
#endif
#define U(x) WaveReadLaneFirst(x)       // one value for all of a wave

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer CbMain : register(b128, space1) { uint4 cb_main[32]; };
cbuffer CbTile : register(b129, space1) { uint4 cb_tile[181]; };
cbuffer CbCam : register(b130, space1) { uint4 cb_cam[13]; };
ByteAddressBuffer gi_buf : register(t128, space1);
ByteAddressBuffer env_buf : register(t129, space1);
ByteAddressBuffer exp_buf : register(t130, space1);
ByteAddressBuffer cam_buf : register(t131, space1);
#if THROUGH
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer probe_buf : register(t0, space2);
ByteAddressBuffer sh_buf : register(t1, space2);
ByteAddressBuffer profile_buf : register(t2, space2);
Texture2D<float4> bent_tex : register(t3, space2);
Buffer<float4> probe_through : register(t4, space2);
Texture2D<float4> atlas_tex : register(t5, space2);
Texture2D<float4> depth_tex : register(t6, space2);
Texture2D<float4> alt_depth_tex : register(t7, space2);
Buffer<float4> probe_age : register(t9, space2);
Buffer<float4> noise_buf : register(t10, space2);
Texture2D<float4> height_tex : register(t11, space2);
Texture2D<uint4> tile_mask : register(t12, space2);
Texture2D<uint4> material_tex : register(t13, space2);
Texture2D<float4> kind_tex : register(t14, space2);
Texture2D<float4> thick_tex : register(t15, space2);
Texture2D<float4> sky_tex : register(t16, space2);
Texture2D<float4> thin_tex : register(t17, space2);
Texture2D<float4> height_mask : register(t18, space2);
Texture2D<float4> profile_tex : register(t19, space2);
Buffer<float4> probe_color : register(t20, space2);
Buffer<float4> tile_list : register(t21, space2);
Texture2D<float4> normal_tex : register(t22, space2);
Texture2D<uint4> flags_tex : register(t23, space2);
#else
ByteAddressBuffer probe_buf : register(t0, space2);
ByteAddressBuffer sh_buf : register(t1, space2);
Texture2D<float4> bent_tex : register(t2, space2);
Texture2D<float4> atlas_tex : register(t3, space2);
Texture2D<float4> depth_tex : register(t4, space2);
Texture2D<float4> alt_depth_tex : register(t5, space2);
Buffer<float4> probe_age : register(t6, space2);
Buffer<float4> noise_buf : register(t7, space2);
Texture2D<float4> height_tex : register(t8, space2);
Texture2D<uint4> tile_mask : register(t9, space2);
Texture2D<uint4> material_tex : register(t10, space2);
Texture2D<float4> sky_tex : register(t11, space2);
Texture2D<float4> height_mask : register(t12, space2);
Buffer<float4> probe_color : register(t13, space2);
Buffer<float4> tile_list : register(t14, space2);
Texture2D<float4> normal_tex : register(t15, space2);
Texture2D<uint4> flags_tex : register(t16, space2);
Texture2D<float4> spec_normal_tex : register(t17, space2);
#endif
RWTexture2D<float4> out_diffuse : register(u0, space2);
RWTexture2D<float4> out_diffuse_packed : register(u1, space2);
RWTexture2D<float4> out_spec1 : register(u2, space2);
RWTexture2D<float4> out_meta : register(u3, space2);
RWTexture2D<float4> out_spec2 : register(u4, space2);
RWTexture2D<float4> out_half : register(u5, space2);
SamplerState s_clamp : register(s0, space0);
SamplerState s_sky : register(s1, space0);

static const float TINY = 1.17549435e-38f;

float3 decode_oct24(float3 rgb)
{
    float g = 255.0f * rgb.y;
    float gh = floor(g * 0.0625f);
    float2 e = float2(mad(rgb.x, 255.0f, mad(g, 256.0f, mad(gh, -4096.0f, -2047.5f))), mad(rgb.z, 4080.0f, gh - 2047.5f));
    float nz = 2047.5f - abs(e.x) - abs(e.y);
    float t = max(-nz, 0.0f);
    float2 xy = e + select(e >= 0.0f, -t, t);
    float3 n = float3(xy, nz);
    return n * rsqrt(dot(n, n));
}

// The three bytes of a probe's normal, less 127.5. Written into the fraction of a half (1024 + byte) or a float (32768 + byte):
// whole-number operations and conversions cost this card more than those on floats.
float3 normal_bytes(uint w)
{
    const uint t = (w & 0x00ff00ffu) | 0x64006400u;
    return float3(f16tof32(t), asfloat((w & 0xff00u) | 0x47000000u), f16tof32(t >> 16u)) - float3(1151.5f, 32895.5f, 1151.5f);
}
// Its pixel: two numbers of 13 bits, by way of 2^23 + number.
float2 probe_pixel(uint w)
{
    return asfloat(uint2(w & 8191u, (w >> 13u) & 8191u) | 0x4b000000u) - 8388608.0f;
}

uint pack_rgb9e5(float3 c)
{
    float m = max(1.52587891e-05f, max(c.x, max(c.y, c.z)));
    uint e = (asuint(m) + 125845504u) & 2139095040u;
    float bias = asfloat(e);
    return ((e << 4u) + 268435456u) | (asuint(bias + c.z) << 18u) | (asuint(bias + c.y) << 9u) | (asuint(bias + c.x) & 511u);
}

struct Record { uint4 u0, u1, u2; uint2 u3; };
Record sh_record(uint base, uint probe)
{
    uint o = probe * 56u + base;
    Record r;
    r.u0 = sh_buf.Load4(o);
    r.u1 = sh_buf.Load4(o + 16u);
    r.u2 = sh_buf.Load4(o + 32u);
    r.u3 = sh_buf.Load2(o + 48u);
    return r;
}
float3 probe_sh(Record r, float3 d, float3 e, float w0, float w2)
{
    uint4 u0 = r.u0, u1 = r.u1, u2 = r.u2; uint2 u3 = r.u3;
    float3 a;
    a.x = f16tof32(u0.x) * w0;
    a.y = f16tof32(u0.x >> 16u) * w0;
    a.z = f16tof32(u0.y) * w0;
    a.x = mad(f16tof32(u0.y >> 16u), e.x, a.x);
    a.y = mad(f16tof32(u0.w >> 16u), e.x, a.y);
    a.z = mad(f16tof32(u1.y >> 16u), e.x, a.z);
    a.x = mad(f16tof32(u0.z), e.y, a.x);
    a.y = mad(f16tof32(u0.z >> 16u), e.y, a.y);
    a.z = mad(f16tof32(u0.w), e.y, a.z);
    a.x = mad(f16tof32(u1.x), e.z, a.x);
    a.y = mad(f16tof32(u1.x >> 16u), e.z, a.y);
    a.z = mad(f16tof32(u1.y), e.z, a.z);
    float b4 = (d.x * d.z) * w2, b5 = (d.y * d.z) * w2, b6 = (d.x * d.y) * w2;
    float b7 = (0.5f * (d.x * d.x - d.y * d.y)) * w2;
    float b8 = mad(d.z * d.z, 0.866025448f, -0.288675159f) * w2;
    a.x = mad(f16tof32(u1.z), b4, a.x);
    a.y = mad(f16tof32(u1.z >> 16u), b4, a.y);
    a.z = mad(f16tof32(u1.w), b4, a.z);
    a.x = mad(f16tof32(u1.w >> 16u), b7, a.x);
    a.y = mad(f16tof32(u2.y >> 16u), b7, a.y);
    a.z = mad(f16tof32(u2.w >> 16u), b7, a.z);
    a.x = mad(f16tof32(u2.x), b5, a.x);
    a.y = mad(f16tof32(u2.x >> 16u), b5, a.y);
    a.z = mad(f16tof32(u2.y), b5, a.z);
    a.x = mad(f16tof32(u2.z), b6, a.x);
    a.y = mad(f16tof32(u2.z >> 16u), b6, a.y);
    a.z = mad(f16tof32(u2.w), b6, a.z);
    a.x = mad(f16tof32(u3.x), b8, a.x);
    a.y = mad(f16tof32(u3.x >> 16u), b8, a.y);
    a.z = mad(f16tof32(u3.y), b8, a.z);
    return max(0.0f, a);
}

// What a pixel knows about itself while it looks at probes.
struct Surface
{
    float3 n;
    float z, depth_scale;
    float2 grid_scale, grid_bias;
    float3 plane; float plane_bias;
    uint seed, probe_base;
};
struct Picked
{
    float sum;                          // of the weights
    int one;                            // the one probe drawn
    int4 id; float4 w;                  // the four kept, weights times 2^24; x is always the one with the least
    float least;                        // log2 of what a key has to beat, times 2^-24
};
struct Nearest { float num, den; int id; };

void weigh(Surface s, uint probe, uint word, float pz, float dz, float3 rn, float d, inout Picked k)
{
    float2 p = probe_pixel(word);
    float2 g = mad(s.grid_scale, p, s.grid_bias);
    float pl = mad(mad(s.plane.x, p.x, mad(s.plane.y, p.y, s.plane.z)), pz, s.plane_bias);
    float nd = d * rsqrt(dot(rn, rn));
    float w = ((nd * nd) * saturate(mad(s.depth_scale, dz, 1.0f))) * exp2(-mad(pl, pl, mad(g.x, g.x, g.y * g.y)));
    uint h = probe * 12616645u + s.seed;
    h = ((h ^ (h >> 12u)) & 16777215u) * 12616645u + 1289706101u;
    h = ((h ^ (h >> 12u)) & 16777215u) * 12616645u + 1640531513u;
    float u = (float)((h & 16777215u) ^ (h >> 12u));                // 24 bits, times 2^24
    k.sum = mad(w, 5.96046448e-08f, k.sum);
    k.one = select(u * k.sum < w, (int)probe, k.one);
    if (log2(u) > mad(w, k.least, 24.0f))
    {
        int id = (int)probe;
        bool a = w > k.w.y; float t = min(w, k.w.y); k.w.y = max(w, k.w.y); int i = select(a, k.id.y, id); k.id.y = select(a, id, k.id.y);
        a = t > k.w.z; w = min(t, k.w.z); k.w.z = max(t, k.w.z); id = select(a, k.id.z, i); k.id.z = select(a, i, k.id.z);
        a = w > k.w.w; k.w.x = min(w, k.w.w); k.w.w = max(w, k.w.w); k.id.x = select(a, k.id.w, id); k.id.w = select(a, id, k.id.w);
        k.least = mad(max(log2(k.w.x), -102.0f), 5.96046448e-08f, -1.43051147e-06f);
    }
}

void cell_probes(Surface s, uint probe, uint3 p, uint stride, int layers, inout Picked k)
{
    [loop] for (int left = layers; left > 0; --left)
    {
        float pz = asfloat(p.y);
        if (pz < 0.0f) break;
        const uint3 next = probe_buf.Load3((probe + stride) * 12u + s.probe_base);
        float dz = abs(pz - s.z);
        float3 rn = normal_bytes(p.z);
        weigh(s, probe, p.x, pz, dz, rn, max(dot(rn, s.n), 0.0f), k);
        if ((int)p.x >= 0) break;
        probe += stride;
        p = next;
    }
}

#if THROUGH
// The normal the first mirror image uses is in a slot no register has: table 1, entry 10, by way of the list of slots.
float4 spec_normal(uint2 pix)
{
    const uint slot = U(table_lists.Load(((ud[1].y + 320u) >> 5u) << 2u)) & 0xfffffffu;
    Texture2D<float4> t = ResourceDescriptorHeap[slot];
    return t.Load(int3(pix, 0));
}

// Whether light comes through the surface, and how thick that is. Marks: 16 it does; 32 by the other rule for the mirror image's
// shade; 64 by a profile, 128 by the first of the two.
uint light_through(uint surface, uint2 full, inout float thick)
{
    if (((surface & 3u) == 1u) | ((surface & 7u) == 4u)) return 0u;
    const float t = thick_tex.Load(int3(full, 0)).w, thin = thin_tex.Load(int3(full, 0)).y;
    const uint kind = (uint)(255.0f * kind_tex.Load(int3(full, 0)).w) & 31u, bit = 1u << kind;
    if ((bit & 0x181c18bcu) == 0u) return 0u;                           // 2, 3, 4, 5, 7, 11, 12, 18, 19, 20, 27, 28
    uint marks = (t > 0.0f) | ((bit & 0x181c00a0u) != 0u) ? ((surface & 7u) == 3u ? 48u : 16u) : 0u;
    [branch] if (kind == 19u)
    {
        thick = t;
        const uint2 id = uint2(255.0f * profile_tex.Load(int3(full, 0)).zw);
        marks |= (id.y << 8u) + id.x > 32767u ? 192u : 64u;
    }
    else thick = saturate((1.0f - thin) * (kind == 27u ? (float)(((uint)(255.0f * t) >> 4u) & 15u) * 0.0666666701f : t));
    return marks;
}

// The part of the light that comes through, times 3 / pi.
float3 profile_passes(uint marks, float thick, uint env_at, uint profile_at)
{
    float3 e;
    [branch] if ((marks & 64u) != 0u)
    {
        const uint2 both = U(env_buf.Load2(env_at + 1504u));
        const uint at = ((marks & 128u) != 0u ? both.x : both.y) * 48u + profile_at;
        const float3 reach = asfloat(profile_buf.Load3(at + 16u)) * 0.00100000005f;
        const float3 curve = asfloat(profile_buf.Load3(at + 36u));
        const float d = mad(curve.z - curve.y, exp2(curve.x * log2(1.0f - thick)), curve.y);
        e = exp2((-0.48089835f * d) / max(9.99999975e-05f, reach));
        if (!any(reach > 0.0f)) return 0.0f;
    }
    else
    {
        const float reach = 0.200000003f * thick, a = saturate(thick + thick);
        if (!(reach > 0.0f)) return 0.0f;
        e = exp2(mad(a * a, 0.0913706869f, -0.0961796716f) / max(9.99999975e-05f, reach));
    }
    return (0.238732412f * e) * mad(e, e, 3.0f);
}

// A probe's light from behind: three numbers of 9 bits with one exponent.
float3 behind(uint probe)
{
    const uint w = asuint(probe_through[min(probe, 134217727u)].x);
    return float3(w & 511u, (w >> 9u) & 511u, (w >> 18u) & 511u) * asfloat(((w >> 27u) + 103u) << 23u);
}
#else
float4 spec_normal(uint2 pix) { return spec_normal_tex.Load(int3(pix, 0)); }
#endif

[WaveSize(32)]
[numthreads(8, 4, 1)]
void main(uint3 gid : SV_GroupID, uint2 gtid : SV_GroupThreadID)
{
    const uint shifts = ud[1].w;
    const uint gi_at = (shifts << 2u) & 12u, env_at = shifts & 12u, exp_at = (shifts >> 2u) & 12u, cam_at = (shifts >> 4u) & 12u;
    const uint probe_at = (shifts >> 28u) & 12u, sh_at = (shifts >> 26u) & 12u;

    const uint group = gid.x + ud[1].z;
    const float4 size = asfloat(U(cam_buf.Load4(cam_at + 68u)));
    const int layers = min(asint(cb_main[31].y), 4096);
    const bool checker = cb_main[31].z != 0u;
#if THROUGH
    // The second list begins where the first ends: one entry for each 16x16 tile of the screen.
    const uint2 tiles = (uint2(size.xy) + 15u) >> 4u;
    const uint tile = U(asuint(tile_list[min(tiles.x * tiles.y + (group >> (checker ? 2u : 3u)), 134217727u)].x));
#else
    const uint tile = U(asuint(tile_list[group >> (checker ? 2u : 3u)].x));
#endif
    uint2 pix;
    pix.x = (tile & 65535u) + ((group << 3u) & 8u) + gtid.x;
    uint ly = ((group & (checker ? 2u : 6u)) << 1u) + gtid.y;
    pix.y = (tile >> 16u) + (checker ? ((pix.x & 1u) + (ly << 1u)) : ly);

    const float4 screen = asfloat(cb_main[1]);
    if (((float)pix.x > screen.x - 1.0f) | ((float)pix.y > screen.y - 1.0f)) return;

    const float4 cam8 = asfloat(U(cam_buf.Load4(cam_at + 8u)));
    const float4 cam24 = asfloat(U(cam_buf.Load4(cam_at + 24u)));
    const float3 cam40 = asfloat(U(cam_buf.Load3(cam_at + 40u)));
    const uint3 grid = U(gi_buf.Load3(gi_at + 1796u));

    const float depth = depth_tex.Load(int3(pix, 0)).x;
    uint skip = 0u;
    [branch] if ((cb_tile[157].z != 0u) & (cb_tile[157].w != 0u)) skip = tile_mask.Load(int3(pix >> 4u, 0)).x;
    if ((depth == 0.0f) | (skip != 0u))
    {
        if (cb_main[2].w != 0u) out_diffuse_packed[pix] = 0.0f; else out_diffuse[pix] = 0.0f;
        return;
    }

    const float4 normal_rough = normal_tex.Load(int3(pix, 0));
    const uint noise = asuint(noise_buf[(pix.x & 127u) | ((pix.y << 7u) & 16256u) | ((cb_main[2].z << 14u) & 114688u)].x);
    const float2 at = size.xy * saturate((float2(pix) + 0.5f) * screen.zw);
    const uint2 full = uint2(at);
    const uint surface = material_tex.Load(int3(full, 0)).y;
    const bool alt = (cb_main[20].y & 1u) != 0u;
    const float full_depth = alt ? abs(alt_depth_tex.Load(int3(full, 0)).x) : depth_tex.Load(int3(full, 0)).x;

    const float depth_bias = cam8.y + 1.0f;
    const float z = cam8.x / (depth_bias - full_depth);
    const float inv_z = 1.0f / z;
    const float2 step2 = size.zw + size.zw;
    const float2 ndc = float2(mad(step2.x, (float)full.x + 0.5f, -1.0f), mad(-step2.y, (float)full.y + 0.5f, 1.0f));
    const float3 ray = float3(
        mad(cam8.z, ndc.x, mad(cam8.w, ndc.y, cam24.x)),
        mad(cam24.y, ndc.x, mad(cam24.z, ndc.y, cam24.w)),
        mad(cam40.x, ndc.x, mad(cam40.y, ndc.y, cam40.z)));
    const float3 n = decode_oct24(normal_rough.xyz);

    // A probe's distance from the pixel's plane, over the depth, times sqrt(500000), is linear in its pixel and depth.
    Surface s;
    s.n = n * 4096.0f; s.z = z;
    const float to_plane = 707.106781f * inv_z;
    const float nx = dot(float3(cam8.z, cam24.y, cam40.x), n), ny = dot(float3(cam8.w, cam24.z, cam40.y), n), n0 = dot(float3(cam24.x, cam24.w, cam40.z), n);
    s.plane_bias = -707.106781f * mad(nx, ndc.x, mad(ny, ndc.y, n0));
    s.plane = float3((nx * step2.x) * to_plane, (ny * -step2.y) * to_plane, mad(nx, size.z - 1.0f, mad(ny, 1.0f - size.w, n0)) * to_plane);

    const float cell = (float)grid.z;
    const float2 jitter = mad(float2(noise & 255u, (noise >> 8u) & 255u), 0.0078125f, -0.99609375f) * asfloat(cb_main[6].z);
    const uint2 jp = uint2(mad(cell, jitter, at));
    const float jd = alt ? abs(alt_depth_tex.Load(int3(jp, 0)).x) : depth_tex.Load(int3(jp, 0)).x;
    const float jz = cam8.x / (depth_bias - jd);
    const float jrel = mad(mad(s.plane.x, (float)jp.x, mad(s.plane.y, (float)jp.y, s.plane.z)), jz, s.plane_bias);
    const float2 gpos = mad(mad(exp2(-0.02f * (jrel * jrel)), 0.75f, 0.25f), jitter, at * (1.0f / cell));

    const float2 per_pixel = float2(grid.xy) * size.zw;
    s.grid_scale = 1.69864354f * per_pixel;                             // sqrt(2 / ln 2)
    s.grid_bias = 1.69864354f * mad(per_pixel, 0.5f, -gpos);
    const float inv_safe = 1.0f / max(9.99999975e-06f, z);
    s.depth_scale = -1.33333337f * inv_safe;
    s.seed = asuint(mad((float)((noise >> 16u) & 255u), 0.00390625f, 0.001953125f));
    // The number drawn for a probe starts as ((probe + noise) & 0xffffff) * 12616645 + 1013904223; the noise has its low 16 bits clear,
    // so with fewer than 65536 probes nothing is carried out of the 24 bits.
    s.seed = (s.seed & 16777215u) * 12616645u + 1013904223u;
    s.probe_base = probe_at;

    Picked k;
    k.sum = 0.0f; k.one = -1; k.id = -1; k.w = 0.0f; k.least = -7.51018524e-06f;
    Nearest f; f.num = 0.0f; f.den = 1.0f; f.id = -1;
    const uint stride = grid.x * grid.y;
    const int2 last = int2(grid.xy) - 1;
    const uint flags = flags_tex.Load(int3(pix, 0)).y;
    const float4 spec_rough = spec_normal(pix);
    const float rough1 = spec_rough.w;
    uint marks = (flags & 12u) | ((surface >> 3u) & 1u) | (all(spec_rough.xyz == normal_rough.xyz) ? 2u : 0u) | (((uint)(255.0f * normal_rough.w) & 127u) << 8u);
#if THROUGH
    float thick = 0.0f;
    marks |= light_through(surface, full, thick);
#endif
    if (layers > 0)
    {
        const int2 c0 = int2(gpos - 0.5f);
        const uint4 cx = uint4(clamp(c0.x, 0, last.x), clamp(c0.x, 0, last.x), clamp(c0.x + 1, 0, last.x), clamp(c0.x + 1, 0, last.x));
        const uint y0 = (uint)clamp(c0.y, 0, last.y) * grid.x, y1 = (uint)clamp(c0.y + 1, 0, last.y) * grid.x;
        const uint4 cells = cx + uint4(y0, y1, y0, y1);
        const uint3 q0 = probe_buf.Load3(cells.x * 12u + s.probe_base), q1 = probe_buf.Load3(cells.y * 12u + s.probe_base), q2 = probe_buf.Load3(cells.z * 12u + s.probe_base), q3 = probe_buf.Load3(cells.w * 12u + s.probe_base);
        cell_probes(s, cells.x, q0, stride, layers, k);
        cell_probes(s, cells.y, q1, stride, layers, k);
        cell_probes(s, cells.z, q2, stride, layers, k);
        cell_probes(s, cells.w, q3, stride, layers, k);
        [branch] if (k.sum == 0.0f)
        {
            // Nothing of the four cells counts: one cell more to the side, then one up or down; and the probe nearest in depth and
            // direction of all looked at, should these not count either.
            const float2 diff = (0.5f - gpos) + floor(gpos);
            const int2 side = int2(select(diff < 0.0f, -1, select(diff > 0.0f, 1, 0)));
            [loop] for (uint pass = 0u; pass < 6u; ++pass)
            {
                if (k.sum != 0.0f) break;
                int2 c = pass < 4u ? c0 + int2(pass >> 1u, pass & 1u) : int2(gpos) + (pass == 4u ? int2(side.x, 0) : int2(0, side.y));
                c = clamp(c, 0, last);
                uint probe = (uint)c.y * grid.x + (uint)c.x;
                [loop] for (int left = layers; left > 0; --left)
                {
                    uint3 p = probe_buf.Load3(probe * 12u + s.probe_base);
                    float pz = asfloat(p.y);
                    if (pz < 0.0f) break;
                    float dz = abs(pz - z);
                    float3 rn = normal_bytes(p.z);
                    float d = dot(rn, s.n);
                    float num = max(0.5f, d * (0.000244140625f * rsqrt(dot(rn, rn)))), den = dz + 1.0f;
                    if (num * f.den > f.num * den) { f.num = num; f.den = den; f.id = (int)probe; }
                    [branch] if ((pass >= 4u) & (d > 0.0f)) weigh(s, probe, p.x, pz, dz, rn, d, k);
                    if ((int)p.x >= 0) break;
                    probe += stride;
                }
            }
        }
    }
    const bool none = k.sum == 0.0f;
    const bool foliage = (marks & 1u) != 0u;
    const uint chosen = (uint)(none ? f.id : k.one);
    const uint chosen_at = min(chosen, 134217727u);
    const uint3 p = probe_buf.Load3(chosen * 12u + probe_at);
    const uint colour = asuint(probe_color[chosen_at].x);
    const uint age = asuint(probe_age[chosen_at].y);

    const bool even = ((pix.x | pix.y) & 1u) == 0u;
    // How open the surroundings are, and which way: the texel and its four neighbours, those that face the same way.
    const float3 b0 = mad(bent_tex.Load(int3(pix, 0)).xyz, 2.0f, -1.0f);
    float3 dir = b0; float len = sqrt(dot(b0, b0)), all = 1.0f;
    const float3 b1 = mad(bent_tex.Load(int3(pix, 0), int2(1, 0)).xyz, 2.0f, -1.0f);
    const float3 b2 = mad(bent_tex.Load(int3(pix, 0), int2(-1, 0)).xyz, 2.0f, -1.0f);
    const float3 b3 = mad(bent_tex.Load(int3(pix, 0), int2(0, 1)).xyz, 2.0f, -1.0f);
    const float3 b4 = mad(bent_tex.Load(int3(pix, 0), int2(0, -1)).xyz, 2.0f, -1.0f);
    float bw = select(dot(b1, n) > 0.0f, 0.800000012f, 0.0f); dir = mad(b1, bw, dir); len = mad(sqrt(dot(b1, b1)), bw, len); all += bw;
    bw = select(dot(b2, n) > 0.0f, 0.800000012f, 0.0f); dir = mad(b2, bw, dir); len = mad(sqrt(dot(b2, b2)), bw, len); all += bw;
    bw = select(dot(b3, n) > 0.0f, 0.800000012f, 0.0f); dir = mad(b3, bw, dir); len = mad(sqrt(dot(b3, b3)), bw, len); all += bw;
    bw = select(dot(b4, n) > 0.0f, 0.800000012f, 0.0f); dir = mad(b4, bw, dir); len = mad(sqrt(dot(b4, b4)), bw, len); all += bw;
    len /= all;
    dir *= rsqrt(max(dot(dir, dir), TINY));

    float3 sd = n;
    float ao = len, cone = -1.0f;
    if (len < 1.0f)
    {
        float t = saturate((0.0500000007f * asfloat(cb_cam[5].y) * size.y) / z);
        float e0 = asfloat(cb_main[14].x), e1 = foliage ? asfloat(cb_main[14].y) : asfloat(cb_main[31].w);
        ao = exp2(mad(e1 - e0, t, e0) * log2(max(len, TINY)));
        float ao_weight = asfloat(cb_main[13].w);
#if THROUGH
        if ((marks & 16u) != 0u) ao_weight = mad(asfloat(cb_main[15].z) - ao_weight, saturate(thick + thick), ao_weight);
#endif
        float blend = mad(ao_weight, ao - 1.0f, 1.0f);
        cone = saturate(1.0f - blend);
        if (blend > 0.0f)
        {
            float3 u = dir * (len / max(ao, TINY));
            sd = mad(n - u, blend, u);
            sd *= rsqrt(max(dot(sd, sd), TINY));
        }
    }
    const float open = saturate((1.17647052f * len) * dot(sd, n));
    const float aged = exp2(asfloat(cb_main[8].x) * log2(max(mad(-0.00392156886f, (float)age, 1.0f), TINY)));
    out_meta[pix] = float4(asfloat((none ? 128u : 0u) | ((uint)(7.0f * open) << 4u) | (uint)(15.0f * aged)), 0.0f, 0.0f, 0.0f);

    // The light of the kept probes that way. With none kept, that of the nearest: a weight of 1 for it gives the same.
    const float w0 = (0.866025404f * (1.0f + cone)) / mad(cone, cone + 1.0f, 1.0f);
    const float w2 = w0 * mad(2.90473751f * cone, cone, 0.968245837f);
    const float k1 = 1.02332675f * mad(-(cone * cone), cone, 1.0f);
    const float3 sk = sd * k1; const float w0k = w0 * k1, w2k = w2 * k1;
    float3 light = 0.0f; float sum = 0.0f;
    const uint4 ids = uint4(k.w.y == 0.0f ? chosen : (uint)k.id.y, (uint3)k.id.zwx);
    const float4 ws = float4(k.w.y == 0.0f ? 1.0f : k.w.y, k.w.zwx);
#define PROBE(c) { float3 l = probe_sh(sh_record(sh_at, ids.c), sd, sk, w0k, w2k); light = mad(min(l, sqrt(l)), ws.c, light); sum += ws.c; }
    PROBE(x)
    [branch] if (ws.y != 0.0f)
    {
        PROBE(y)
        [branch] if (ws.z != 0.0f)
        {
            PROBE(z)
            [branch] if (ws.w != 0.0f) PROBE(w)
        }
    }
    light *= 1.0f / sum;
    light = max(light, light * light);

    const float2 exposure = asfloat(U(exp_buf.Load2(exp_at)));
    light = light * 0.318309873f;
#if THROUGH
    [branch] if ((marks & 16u) != 0u)
    {
        const float3 passes = profile_passes(marks, thick, env_at, (shifts >> 24u) & 12u);
        // What the kept probes got from behind; a slot not in use has no weight.
        const float4 share = ws * (1.0f / sum);
        light = mad(mad(behind(ids.x), share.x, mad(behind(ids.y), share.y, mad(behind(ids.z), share.z, behind(ids.w) * share.w))), passes, light);
    }
#endif
    light *= exposure.x;

    const float3 pos = ray * z - asfloat(cb_cam[12].xyz);
    const float height_min = asfloat(U(env_buf.Load(env_at + 1744u)));
    const float3 height_a = asfloat(U(env_buf.Load3(env_at + 1756u)));
    const float2 height_b = asfloat(U(env_buf.Load2(env_at + 1772u)));
    const float2 height_uv = mad(height_a.yz, pos.xy, height_b);
    const float ground = height_tex.SampleLevel(s_clamp, height_uv, 0.0f).x;
    const float cover = height_mask.SampleLevel(s_clamp, height_uv, 0.0f).x;
    const float3 ambient = asfloat(U(gi_buf.Load3(gi_at + 2016u)));
    const float3 sky = asfloat(U(gi_buf.Load3(gi_at + 1860u)));
    const float4 g0 = asfloat(U(gi_buf.Load4(gi_at + 1944u)));
    const float4 g1 = asfloat(U(gi_buf.Load4(gi_at + 1960u)));
    const float4 g2 = asfloat(U(gi_buf.Load4(gi_at + 1976u)));

    const float far0 = saturate(mad(z, asfloat(cb_main[26].x), asfloat(cb_main[26].y)));
    const float far1 = saturate(mad(z, asfloat(cb_main[26].z), asfloat(cb_main[26].w)));
    const float fade = mad(far1 - far0, asfloat(cb_main[29].z), far0);
    light = mad(ambient, foliage ? fade : 0.0f, light);
    [branch] if (sky.x > 0.0f)
    {
        const float3 sky_tint = asfloat(U(env_buf.Load3(env_at + 1276u)));
        float h = saturate(mad(pos.z, asfloat(cb_main[27].x), asfloat(cb_main[27].y)));
        h = exp2(sky.z * log2(max(h, TINY)));
        const float3 l = sky_tex.SampleLevel(s_sky, mad(asfloat(cb_tile[139].zw), pos.xy, asfloat(cb_tile[139].xy)), asfloat(cb_tile[138].w) * saturate(1.0f - h)).xyz;
        const float up = 0.100000001f - n.z;
        const float3 add = (mad(l, sky.x * (fade * ao), asfloat(cb_tile[180].yzw)) * sky_tint) * mad(saturate(1.0f - up), h, saturate(up));
        const float4 circle = asfloat(cb_tile[141]);
        float round = 1.0f;
        if (circle.z != -1.0f)
        {
            float2 v = pos.xy - circle.xy;
            float t = saturate(mad(circle.z, sqrt(dot(v, v)), -circle.w) / (1.0f - circle.w));
            round = mad(t * t, mad(-2.0f, t, 3.0f), 9.99999975e-05f);
        }
        light = mad(add, round, light);
    }
    const float above = saturate(mad(mad(height_min - height_a.x, ground, pos.z - height_min) - g2.w, 1.0f / g0.z, -cover));
    const float mixed = max(0.0f, (foliage ? 0.0f : 1.0f) - saturate(mad(z, g0.x, g0.y)));
    const float3 tint = mad(mad(float3(g1.w, g2.xy) - g1.xyz, mixed, g1.xyz - 1.0f), saturate(cover * g0.w) * (1.0f - above), 1.0f);
    light = (light * tint) * exposure.y;
    if (cb_main[2].w != 0u) out_diffuse_packed[pix] = asfloat(pack_rgb9e5(min(max(light, 0.0f), 65408.0f)));
    else out_diffuse[pix] = float4(light, 0.0f);

    const uint lobes = marks & 12u;
    if ((marks & 4u) == 0u) out_spec1[pix] = 0.0f;
    if (even)
    {
        const float range = asfloat(cb_tile[172].w);
        const float2 q = float2(mad(step2.x, (float)(p.x & 8191u) + 0.5f, -1.0f), mad(-step2.y, (float)((p.x >> 13u) & 8191u) + 0.5f, 1.0f));
        const float dz = mad(-mad(cam40.x, q.x, mad(cam40.y, q.y, cam40.z)), asfloat(p.y), ray.z * z);
        const float t = saturate(mad(range, (float)(colour & 63u) * 0.0158730168f, dz) * (1.0f / range));
        // 31 * (v * float(1 / 31)), cut to a whole number, is one less for v = 17, 21, 25 and 29 (1xx01): both fields at once.
        const uint less = colour & (colour >> 4u) & ~(colour >> 1u) & 0x0840u;
        out_half[pix >> 1u] = asfloat((uint)(63.0f * t) | ((colour & 0xffc0u) - less));
    }
    if (lobes == 0u) return;

    const float3 view = ray * rsqrt(dot(ray, ray));
    const float2 atlas = asfloat(U(gi_buf.Load2(gi_at + 1812u)));
    float3 pn = normal_bytes(p.z);
    pn *= rsqrt(dot(pn, pn));
    const float sg = select(pn.z >= 0.0f, 1.0f, -1.0f);
    const float inv = 1.0f / (pn.z + sg);
    const float a = pn.y * inv, ab = a * pn.x;
    const float3 bx = float3(mad(pn.x * inv, sg * pn.x, -1.0f), sg * ab, sg * pn.x);
    const float3 by = float3(ab, mad(a, pn.y, -sg), pn.y);
    const float2 origin = float2((chosen << 3u) & 2040u, (chosen >> 5u) & 134217720u) * atlas;

    [loop]
    for (uint todo = lobes, turn = 0u; turn < 2u; todo = 8u, ++turn)
    {
        const bool first = todo != 8u;
        float3 sn = n; float rough;
        [branch] if (first)
        {
            rough = rough1;
            [branch] if ((marks & 2u) == 0u) sn = decode_oct24(spec_normal(pix).xyz);
        }
        else rough = (float)(marks >> 8u) * 0.00787401572f;

        const float3 r = mad(sn, -2.0f * dot(view, sn), view);
        const float3 l = float3(dot(r, bx), dot(r, by), dot(r, pn));
        const float ax = abs(l.x), ay = abs(l.y);
        const float t = min(ax, ay) / (max(ax, ay) + 5.42101086e-20f);
        float c = mad(t, -0.0251390971f, 0.0419038832f);
        c = mad(c, t, 0.08817707f);
        c = mad(c, t, -0.247333735f);
        c = mad(c, t, 0.00615720171f);
        c = mad(c, t, 0.636226535f);
        c = ax < ay ? mad(-c, t, 0.999995947f) : mad(c, t, 4.06758545e-06f);
        const float q = sqrt(1.0f - abs(l.z));
        const float v = q * c, u = mad(q, -c, q);
        const float eu = asfloat(asuint(l.z < 0.0f ? 1.0f - v : u) ^ (asuint(l.x) & 0x80000000u));
        const float ev = asfloat(asuint(l.z < 0.0f ? 1.0f - u : v) ^ (asuint(l.y) & 0x80000000u));
        const float2 uv = mad(float2(eu + ev, eu - ev), 4.0f, 4.0f);
        const float mip = log2(clamp((8.0f * asfloat(cb_main[16].y)) * max(0.00100000005f, rough * rough), 1.0f, 4.0f));
        const float m0 = floor(mip);
        const float i0 = asfloat(((uint)m0 << 23u) + 0x3f000000u), i1 = i0 + i0;
        const float3 t0 = atlas_tex.SampleLevel(s_clamp, mad(clamp(uv, i0, 8.0f - i0), atlas, origin), m0).xyz;
        const float3 t1 = atlas_tex.SampleLevel(s_clamp, mad(clamp(uv, i1, 8.0f - i1), atlas, origin), m0 + 1.0f).xyz;
        const float3 spec = mad(t1 - t0, mip - m0, t0);
        if (first)
        {
            const float e = exp2(max(-28.8539004f, -0.057707801f * z));
            const float th = saturate((1.0f - e) / (1.0f + e));
#if THROUGH
            const float2 so = asfloat((marks & 32u) != 0u ? cb_main[15].xy : cb_main[14].zw);
#else
            const float2 so = asfloat(cb_main[14].zw);
#endif
            const float o = max(so.x, so.y * (th * th));
            out_spec1[pix] = float4(spec * exp2(o * log2(max(open, TINY))), 0.0f);
        }
        else out_spec2[pix] = float4(spec, 0.0f);
        if (todo != 12u) break;
    }
}
