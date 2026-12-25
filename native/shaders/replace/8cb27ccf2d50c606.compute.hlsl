// 8cb27ccf2d50c606 CS_ScreenProbes_RadianceSpatialFilter, written by hand for wave-32 cards.
// One group is one probe: a tile of 8x8 directions. Each direction gathers what the probes of the last picture
// saw that way (2x2 cells around the probe, each with its list), then what the probes of this picture around it see
// (5x5 cells, its own with its list; 3x3 for the probes put in later), clamps the one by the other's spread and mixes them.
// The first texel writes the probe's summary (light, how much was clamped, age).
//
// Against the translation:
// - the lanes of a wave open and decode the cells side by side, one each, instead of every lane one after the other;
//   those outside the picture, sky and those too far in depth fall out before the walk, which goes over the rest in the same order;
// - two cells at a time, so that their fetches wait together;
// - sums that belong to the whole probe are kept out of the walks of the texels;
// - the neighbours for the clamp come from shared memory with a border of nothing, as half floats (exact for 9:9:9:5).
// The same bits: `precise` and mad() stand where the translation (and the driver under it) round once or twice.
//
// Built on the hand version of the project Tequila (GPL-3.0): names and the understanding of the steps. GPL-3.0.
cbuffer UserData : register(b0) { uint4 ud[2]; };
cbuffer Parameters : register(b128, space1) { uint4 P[34]; };
ByteAddressBuffer frame    : register(t130, space1);
ByteAddressBuffer grid     : register(t128, space1);
ByteAddressBuffer scaleB   : register(t131, space1);
ByteAddressBuffer exposure : register(t129, space1);
ByteAddressBuffer tables   : register(t252, space1);
ByteAddressBuffer tiles    : register(t0, space2);
ByteAddressBuffer lists    : register(t1, space2);
Texture2D<float4> radiance : register(t2, space2);
Texture2D<float4> hitDist  : register(t3, space2);
Buffer<float4> entryRgbe   : register(t4, space2);
Buffer<float4> entryAux    : register(t5, space2);
Buffer<float4> entryKey    : register(t6, space2);
Buffer<float4> tileRgbe    : register(t7, space2);
Texture2D<float4> probeRgb : register(t8, space2);
Texture2D<float4> probeDist: register(t9, space2);
Texture2D<float4> one      : register(t10, space2);
Texture2D<float4> jitter   : register(t11, space2);
RWBuffer<float4> tileState : register(u0, space2);
RWBuffer<float4> tilePack  : register(u1, space2);
RWBuffer<float4> tileCount : register(u2, space2);
SamplerState smp : register(s0, space0);

// The tile's own light with a border of nothing around it. Nine bits under a shared exponent fit into half floats exactly.
groupshared uint2 nbr[100];
groupshared uint clampedCount;
groupshared float4 sumA, sumA2, sumH, sumK;

#define K2_255 asfloat(0x3c008081u)
#define LUM_R asfloat(0x3e59999au)
#define LUM_G asfloat(0x3f372474u)
#define LUM_B asfloat(0x3d93a92au)
#define TINY asfloat(0x00800000u)

precise float3 lm(float3 a, float b) { return select(a == 0.0f, 0.0f, a * b); }
precise float lm(float a, float b) { return a == 0.0f ? 0.0f : a * b; }
precise float lum(float3 c) { return mad(LUM_B, c.z, mad(LUM_R, c.x, LUM_G * c.y)); }
precise float3 sq1(float3 x) { return select(1.0f < x, sqrt(x), x); }
precise float sq1(float x) { return 1.0f < x ? sqrt(x) : x; }

struct Turn { float4 a, b; };
Turn turnOf(uint z)
{
    Turn t;
    precise float n0 = mad(K2_255, float((z >> 8) & 255u), -1.0f);
    precise float n1 = mad(K2_255, float(z & 255u), -1.0f);
    precise float n2 = mad(K2_255, float((z >> 16) & 255u), -1.0f);
    precise float r = rsqrt(mad(n2, n2, mad(n1, n1, n0 * n0)));
    precise float ex = n0 * r, ew = n1 * r, ez = n2 * r;
    precise float sg = ez >= 0.0f ? 1.0f : -1.0f;
    precise float q = 1.0f / mad(n2, r, sg);
    precise float xq = ex * q, wq = ew * q, ws = ew * sg;
    precise float xw = xq * ew;
    t.a = float4(ex, ew, ez, ws);
    t.b = float4(mad(wq, ws, -1.0f), xw * sg, xw, mad(xq, ex, -sg));
    return t;
}

precise float2 octa(float x, float y, float z)
{
    precise float ax = abs(x), ay = abs(y);
    precise float t = min(ax, ay) * (1.0f / (asfloat(0x1f800000u) + max(ax, ay)));
    precise float q = mad(t, asfloat(0xbccdf082u), asfloat(0x3d2ba368u));
    q = mad(q, t, asfloat(0x3db4962eu));
    q = mad(q, t, asfloat(0xbe7d450eu));
    q = mad(q, t, asfloat(0x3bc9c25au));
    q = mad(q, t, asfloat(0x3f22dfbeu));
    precise float a = (ax < ay) ? mad(-q, t, asfloat(0x3f7fffbcu)) : mad(q, t, asfloat(0x36887c4bu));
    precise float s = sqrt(1.0f - abs(z));
    precise float m1 = mad(s, -a, s);
    precise float p = 0.0f > z ? mad(-a, s, 1.0f) : m1;
    precise float r = 0.0f > z ? 1.0f - m1 : a * s;
    precise float px = asfloat(asuint(p) ^ (asuint(x) & 0x80000000u));
    precise float py = asfloat(asuint(r) ^ (asuint(y) & 0x80000000u));
    return float2(mad(py + px, 4.0f, 4.0f), mad(px - py, 4.0f, 4.0f));
}

uint packRgbe(precise float3 c)
{
    c = min(max(c, 0.0f), 65408.0f);
    uint e = (asuint(max(max(max(asfloat(0x37800000u), c.x), c.y), c.z)) + 125845504u) & 0x7f800000u;
    precise float3 v = asfloat(e) + c;
    return (asuint(v.z) << 18) | ((e << 4) + 268435456u) | (asuint(v.y) << 9) | (asuint(v.x) & 511u);
}
float3 unpackRgbe(uint v) { return float3(float(v & 511u), float((v >> 9) & 511u), float((v >> 18) & 511u)); }
float rgbeScale(uint v) { return asfloat(((v >> 27) + 103u) << 23); }

// What the tile's threads share.
struct Tile
{
    uint3 rec, dims;
    float3 m0, m1, m2, wp;
    float2 scale, half, ndc;
    float depth, iz;
};
Tile tileOf(uint tile)
{
    Tile o;
    uint shifts = ud[1].w;
    uint tsh = (shifts >> 28) & 12u, fsh = ((shifts >> 2) & 12u);
    o.rec = tiles.Load3(min(tile * 12u, 2147483584u - tsh) + tsh);
    o.dims = grid.Load3(1796u + ((shifts & 3u) << 2));
    float4 f0 = frame.Load<float4>(16u + fsh), f1 = frame.Load<float4>(32u + fsh);
    float3 f2 = frame.Load<float3>(48u + fsh).xyz;
    o.scale = frame.Load<float2>(76u + fsh);
    o.m0 = f0.xyz; o.m1 = float3(f0.w, f1.xy); o.m2 = float3(f1.zw, f2.x);
    o.depth = asfloat(o.rec.y);
    o.half = 0.5f + float2(float(o.rec.x & 8191u), float((o.rec.x >> 13) & 8191u));
    precise float2 ndc = o.scale * o.half;
    precise float vx = mad(ndc.x, 2.0f, -1.0f), vy = mad(ndc.y, -2.0f, 1.0f);
    precise float3 wp = o.depth * float3(mad(o.m1.x, vx, mad(o.m1.y, vy, o.m1.z)), mad(o.m0.x, vx, mad(o.m0.y, vy, o.m0.z)), mad(o.m2.x, vx, mad(o.m2.y, vy, o.m2.z)));
    precise float iz = 1.0f / max(asfloat(0x3727c5acu), o.depth);
    o.ndc = ndc; o.wp = wp; o.iz = iz;
    return o;
}

// How nearly the point this texel sees, seen from the other probe, lies the same way: the cosine.
precise float seenFrom(float3 dir, float3 to, float hd)
{
    precise float3 g = mad(hd, dir, to);
    precise float r = rsqrt(max(mad(g.z, g.z, mad(g.y, g.y, g.x * g.x)), TINY));
    precise float3 u = g * r;
    return mad(u.z, dir.z, mad(u.y, dir.y, u.x * dir.x));
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 gid : SV_GroupID, uint3 gtid : SV_GroupThreadID, uint gi : SV_GroupIndex)
{
    uint tile = gid.x + ud[1].z;
    uint shifts = ud[1].w;
    uint tsh = (shifts >> 28) & 12u;
    uint tlim = 2147483584u - tsh;
    if (asfloat(tiles.Load(min(tile * 12u, tlim) + tsh + 4u)) < 0.0f)
        return;
    uint lane = WaveGetLaneIndex();
    bool leads = WaveReadLaneFirst(gi) == 0u;
    uint2 corner = uint2((tile << 3) & 2040u, (tile >> 5) & 134217720u);
    uint2 pixel = corner + gtid.xy;
    int count = asint(P[31].y);
    uint listLimit = min(uint(count), 4096u);

    precise float ownHit = hitDist.Load(int3(pixel, 0)).x;
    precise float3 dir;
    precise float A1 = 1.0f, Wsum;
    precise float3 S, M, V;
    precise float3 old = 0.0f;
    bool seen = false;
    uint age = 0u;
    {
        precise float3 c = radiance.Load(int3(pixel, 0)).xyz;
        uint place = gtid.y * 10u + gtid.x + 11u;
        nbr[place] = gi != 0u ? uint2(f32tof16(c.x) | f32tof16(c.y) << 16, f32tof16(c.z) | 0x3c000000u) : 0u;
        if (gi < 40u)
        {
            uint q = gi % 10u, side = gi / 10u;
            nbr[side == 0u ? q : side == 1u ? 90u + q : side == 2u ? q * 10u : q * 10u + 9u] = 0u;
        }
        if (gi == 0u)
            clampedCount = 0u;
    }

    // ---- first walk: the four cells of the last picture around the probe, each with its list ----
    {
        Tile T = tileOf(tile);
        Turn own = turnOf(T.rec.z);
        {
            precise float ox = mad(0.25f, float(gtid.x), -0.875f), oy = mad(0.25f, float(gtid.y), -0.875f);
            precise float ou = (ox + oy) * 0.5f, ov = (ox - oy) * 0.5f;
            precise float ring = max(abs(ox), abs(oy));
            precise float ang = asfloat(0x3f490fdbu) * mad(abs(ov) - abs(ou), 1.0f / ring, 1.0f);
            precise float dz = mad(-ring, ring, 1.0f);
            precise float rr = sqrt(mad(-ring, ring, 2.0f)) * ring;
            precise float rad = mad(ang, asfloat(0x3e22f983u), -0.0f) * asfloat(0x40c90fdbu);
            precise float dx = asfloat((asuint(cos(rad)) & 0x7fffffffu) | (asuint(ou) & 0x80000000u)) * rr;
            precise float dy = asfloat((asuint(sin(rad)) & 0x7fffffffu) | (asuint(ov) & 0x80000000u)) * rr;
            dir = float3(mad(own.a.x, dz, mad(dy, own.b.w, own.b.y * dx)),
                         mad(own.a.y, dz, mad(dy, own.b.z, dx * own.b.x)),
                         mad(own.a.z, dz, mad(own.a.x, dy, dx * own.a.w)));
        }
        precise float a393 = 0.0f, a395 = 0.0f, a394 = 0.0f, a391 = 0.0f, a392 = 0.0f, a387 = 0.0f;
        precise float3 a38 = 0.0f;
        precise float ownScale = scaleB.Load<float>((shifts >> 4) & 12u);
        if (count > 0)
        {
            precise float cut = asfloat(P[7].x);
            precise float fade = asfloat(asuint(1.0f / (1.0f - cut)) & (isinf(1.0f / (1.0f - cut)) ? 0x7fffffffu : 0xffffffffu));
            precise float2 WH = float2(T.dims.xy);
            precise float2 jit = jitter.Load(int3(T.rec.x & 8191u, (T.rec.x >> 13) & 8191u, 0)).xy;
            int2 c0 = int2(mad(WH, T.scale * (jit + T.half), -0.5f));
            uint lsh = (shifts >> 26) & 12u;
            // Every lane opens one entry. Lists of up to eight: all four at once, else 32 entries of one list at a time.
            uint sh = count <= 8 ? 3u : 5u;
            uint cellBase = 0u, kBase = 0u;
            [loop]
            for (uint guard = 0u; guard < 520u; ++guard)
            {
                uint slot = lane & ((1u << sh) - 1u);
                uint c = cellBase + (lane >> sh), k = kBase + slot;
                int2 at2 = int2(c >> 1, c & 1u) + c0;
                uint idx = T.dims.x * uint(at2.y) + uint(at2.x) + T.dims.x * T.dims.y * k;
                uint3 e = lists.Load3(min(idx * 12u, 2147483584u - lsh) + lsh);
                precise float ey = asfloat(e.y);
                bool live = c < 4u && k < listLimit && (at2.y | at2.x) >= 0 && uint(at2.x) < T.dims.x && uint(at2.y) < T.dims.y && !(ey < 0.0f);
                uint goesOn = WaveActiveBallot(live && (e.x >> 31) != 0u).x;
                uint before = ((1u << slot) - 1u) << (lane - slot);
                live = live && (goesOn & before) == before;
                bool last = (WaveActiveBallot(live).x & goesOn) >> 31 == 0u;

                precise float zb = asfloat(P[16].w) + ey;
                precise float2 h1 = 0.5f + float2(float(e.x & 8191u), float((e.x >> 13) & 8191u));
                precise float2 far = WH * mad(T.scale, -h1, T.ndc);
                precise float near = min(abs(ey - T.depth) * T.iz, abs(zb - T.depth) * T.iz);
                precise float wz = saturate(near * -4.0f + 1.0f);
                Turn t = turnOf(e.z);
                precise float nn = max(0.0f, mad(own.a.z, t.a.z, mad(own.a.y, t.a.y, own.a.x * t.a.x)));
                precise float w = 1.0f / mad(0.25f, mad(far.x, far.x, far.y * far.y), 1.0f) * wz;
                precise float2 n1 = T.scale * h1;
                precise float vX = mad(n1.x, 2.0f, -1.0f), vY = mad(n1.y, -2.0f, 1.0f);
                precise float3 c21 = asfloat(P[21].xyz), c22 = asfloat(P[22].xyz), c23 = asfloat(P[23].xyz);
                precise float3 to = float3(mad(mad(c22.x, vX, mad(c22.y, vY, c22.z)), zb, -T.wp.x),
                                           mad(mad(c21.x, vX, mad(c21.y, vY, c21.z)), zb, -T.wp.y),
                                           mad(mad(c23.x, vX, mad(c23.y, vY, c23.z)), zb, -T.wp.z));
                live = live && wz > 0.0f;
                uint at = min(idx, 134217727u);
                precise float key = 0.0f, aux = 0.0f;
                uint rgbe = 0u;
                bool first = false;
                if (live)
                {
                    key = float(asuint(entryKey[at].x));
                    aux = float(asuint(entryAux[at].x));
                    first = ((e.x >> 26) & 1u) != 0u && k == 0u;
                    if (first)
                        rgbe = asuint(entryRgbe[at].x);
                }
                precise float wn = live ? nn * wz : 0.0f;
                uint firsts = WaveActiveBallot(first).x;
                uint todo = WaveActiveBallot(live).x;
                // The age is a mean, rounded: any order of adding gives the same one, unless it falls on the edge between two.
                float2 part = WaveActiveSum(float2(aux * wn, wn));
                precise float edge = frac(part.x * (1.0f / part.y) + 0.5f);
                if (sh == 3u && edge > 1.0f / 256.0f && edge < 255.0f / 256.0f)
                {
                    a393 = part.x;
                    a395 = part.y;
                }
                else
                {
                    uint left = todo;
                    [loop]
                    for (uint g0 = 0u; g0 < 32u && left != 0u; ++g0)
                    {
                        uint i = firstbitlow(left);
                        left &= left - 1u;
                        precise float iwz = WaveReadLaneAt(wz, i), inn = WaveReadLaneAt(nn, i);
                        a395 = mad(inn, iwz, a395);
                        a393 = mad(WaveReadLaneAt(aux, i), inn * iwz, a393);
                    }
                }
                if (leads)
                {
                    uint left = todo;
                    [loop]
                    for (uint g1 = 0u; g1 < 32u && left != 0u; ++g1)
                    {
                        uint i = firstbitlow(left);
                        left &= left - 1u;
                        precise float iwz = WaveReadLaneAt(wz, i);
                        a391 = iwz + a391;
                        a392 = mad(WaveReadLaneAt(key, i), iwz, a392);
                        if ((firsts >> i) & 1u)
                        {
                            uint v = WaveReadLaneAt(rgbe, i);
                            precise float inn = WaveReadLaneAt(nn, i), iw = WaveReadLaneAt(w, i);
                            a387 = mad(iw, inn, a387);
                            a38 = mad((iw * inn) * rgbeScale(v), unpackRgbe(v), a38);
                        }
                    }
                }
                [loop]
                for (uint g2 = 0u; g2 < 32u && todo != 0u; ++g2)
                {
                    // Two entries at a time: their fetches wait together.
                    precise float w2[2]; precise float3 to2[2]; precise float pd[2]; uint2 at2[2]; uint n;
                    [unroll] for (n = 0u; n < 2u; ++n)
                    {
                        bool there = todo != 0u;
                        uint i = there ? firstbitlow(todo) : 0u;
                        todo &= todo - 1u;
                        precise float4 ta = WaveReadLaneAt(t.a, i), tb = WaveReadLaneAt(t.b, i);
                        to2[n] = WaveReadLaneAt(to, i);
                        uint iidx = WaveReadLaneAt(idx, i);
                        precise float iw = WaveReadLaneAt(w, i);
                        precise float uz = mad(ta.z, dir.z, mad(ta.x, dir.x, dir.y * ta.y));
                        precise float ux = mad(ta.w, dir.z, mad(tb.y, dir.x, dir.y * tb.x));
                        precise float uy = mad(ta.x, dir.z, mad(tb.w, dir.x, dir.y * tb.z));
                        w2[n] = 0.0f < uz && there ? iw : 0.0f;
                        at2[n] = uint2((iidx << 3) & 2040u, (iidx >> 5) & 134217720u) | min(7u, uint2(octa(ux, uy, uz)));
                    }
                    [unroll] for (n = 0u; n < 2u; ++n)
                        pd[n] = probeDist.Load(int3(at2[n], 0)).x;
                    [unroll] for (n = 0u; n < 2u; ++n)
                    {
                        precise float wv = w2[n] * saturate(lm(seenFrom(dir, to2[n], min(ownHit, pd[n])) - cut, fade));
                        if (wv > 0.0f)
                        {
                            a394 = wv + a394;
                            old = mad(wv, probeRgb.Load(int3(at2[n], 0)).xyz, old);
                        }
                    }
                }
                if (sh == 3u)
                    break;
                if (last)
                {
                    kBase = 0u;
                    if (++cellBase == 4u)
                        break;
                }
                else
                    kBase += 32u;
            }
        }
        seen = 0.0f < a394;
        if (seen)
            old = ownScale * lm(old, 1.0f / a394);
        if (0.0f < a395)
        {
            // The console divides whole steps: this makes the reciprocal the rightly rounded one.
            uint b = asuint(a395), inv = asuint(1.0f / a395);
            if (((b >> 23) & 255u) - 1u <= 250u)
            {
                uint mx = (b & 8388607u) | 8388608u, mr = (inv & 8388607u) | 8388608u;
                precise float sc = (asfloat(inv & 0x7fffffffu) * asfloat(b & 0x7f800000u)) * asfloat(0x34000000u);
                uint r = inv - uint(int(round(float(int(mx * mr)) * sc)));
                int rest = int(mx * ((r & 8388607u) | 8388608u)) << 1;
                inv = r - (rest > int(mx) ? 1u : 0u) + (rest < -int(mx) ? 1u : 0u);
            }
            age = uint(mad(a393, asfloat(inv), 0.5f));
        }
        if (gi == 0u)
        {
            sumK = float4(a391, a392, a387, 0.0f);
            sumH = float4(a38, 0.0f);
        }
    }
    precise float bright, light;
    {
        bright = asfloat(P[5].y) * one.Load(int3(0, 0, 0)).x;
        light = exposure.Load<float>(shifts & 12u);
        precise float3 o = light * radiance.Load(int3(pixel, 0)).xyz;
        Wsum = 1.0f / mad(lum(o), bright, 1.0f);
        S = o * Wsum;
        M = o;
        V = o * o;
    }

    // ---- second walk: the cells of this picture around the probe's, its own with its list ----
    if (count != 0)
    {
        Tile T = tileOf(tile);
        uint2 q0 = T.dims.z != 0u ? uint2(T.rec.x & 8191u, (T.rec.x >> 13) & 8191u) / T.dims.z : 0xffffffffu;
        uint layer = T.dims.x * T.dims.y;
        bool wide = layer > tile;
        uint pre = wide ? 12u : 4u;
        uint len = (T.rec.x >> 31) != 0u ? listLimit : 1u;
        uint all = pre + pre + len;
        bool ownFirst = ((T.rec.x >> 26) & 1u) != 0u;
        precise float2 reach = (age == 0u ? 0.0625f : 0.5f) * float2(T.dims.xy);
        precise float2 tsz = grid.Load<float2>(1812u + ((shifts & 3u) << 2));
        bool over = false;
        precise float A0 = 0.0f;
        precise float3 A = 0.0f, A2 = 0.0f;
        [loop]
        for (uint base = 0u; base < all && base < 4160u; base += 32u)
        {
            uint s = base + lane;
            bool chain = s >= pre && s < pre + len;
            uint k = chain ? s - pre : 0u;
            uint cell = s < pre ? s : chain ? pre : s - len + 1u;
            uint col = wide ? (cell * 13u) >> 6 : (cell * 11u) >> 5;
            int2 at2 = int2(uint2(col, cell - col * (wide ? 5u : 3u)) + q0 - (wide ? 2u : 1u));
            uint idx = T.dims.x * uint(at2.y) + uint(at2.x) + layer * k;
            uint3 e = tiles.Load3(min(idx * 12u, tlim) + tsh);
            precise float ey = asfloat(e.y);
            bool live = s < all && (at2.y | at2.x) >= 0 && uint(at2.x) < T.dims.x && uint(at2.y) < T.dims.y && !(ey < 0.0f);
            uint ends = WaveActiveBallot(chain && !live).x;
            live = live && !(chain && (over || (ends & ((1u << lane) - 1u)) != 0u));
            over = over || ends != 0u;

            precise float2 h1 = 0.5f + float2(float(e.x & 8191u), float((e.x >> 13) & 8191u));
            precise float2 far = reach * mad(h1, T.scale, -T.ndc);
            precise float wz = saturate((abs(ey - T.depth) * T.iz) * -4.0f + 1.0f);
            precise float w = wz * (1.0f / mad(far.x, far.x, mad(far.y, far.y, 1.0f)));
            Turn t = turnOf(e.z);
            precise float2 n1 = T.scale * h1;
            precise float vX = mad(n1.x, 2.0f, -1.0f), vY = mad(n1.y, -2.0f, 1.0f);
            precise float3 to = float3(mad(ey, mad(T.m1.x, vX, mad(T.m1.y, vY, T.m1.z)), -T.wp.x),
                                       mad(ey, mad(T.m0.x, vX, mad(T.m0.y, vY, T.m0.z)), -T.wp.y),
                                       mad(ey, mad(T.m2.x, vX, mad(T.m2.y, vY, T.m2.z)), -T.wp.z));
            live = live && wz > 0.0f;

            // The whole probe's light of this picture: only for the summary.
            if (ownFirst && leads)
            {
                bool counts = live && k == 0u && ((e.x >> 26) & 1u) != 0u;
                precise float nn = 0.0f;
                precise float3 c = 0.0f;
                if (counts)
                {
                    uint v = asuint(tileRgbe[min(idx, 134217727u)].x);
                    Turn own = turnOf(T.rec.z);
                    c = light * (unpackRgbe(v) * rgbeScale(v));
                    nn = saturate(mad(own.a.z, t.a.z, mad(t.a.y, own.a.y, t.a.x * own.a.x)));
                    c = c * (1.0f / mad(lum(c), bright, 1.0f));
                }
                uint left = WaveActiveBallot(counts).x;
                [loop]
                for (uint g3 = 0u; g3 < 32u && left != 0u; ++g3)
                {
                    uint i = firstbitlow(left);
                    left &= left - 1u;
                    precise float iw = WaveReadLaneAt(w, i), inn = WaveReadLaneAt(nn, i);
                    precise float3 ic = WaveReadLaneAt(c, i);
                    A0 = mad(iw, inn, A0);
                    A = mad(iw * inn, ic, A);
                    A2 = mad(iw * inn, ic * ic, A2);
                }
            }

            uint todo = WaveActiveBallot(live && idx != tile).x;
            [loop]
            for (uint g4 = 0u; g4 < 32u && todo != 0u; ++g4)
            {
                precise float2 et[2]; precise float wz2[2]; precise float w2[2]; precise float3 to2[2]; precise float pd[2]; uint2 ic[2]; precise float3 cc[2]; uint n;
                [unroll] for (n = 0u; n < 2u; ++n)
                {
                    bool there = todo != 0u;
                    uint i = there ? firstbitlow(todo) : 0u;
                    todo &= todo - 1u;
                    precise float4 ta = WaveReadLaneAt(t.a, i), tb = WaveReadLaneAt(t.b, i);
                    to2[n] = WaveReadLaneAt(to, i);
                    uint iidx = WaveReadLaneAt(idx, i);
                    precise float iwz = WaveReadLaneAt(wz, i), iw = WaveReadLaneAt(w, i);
                    precise float uz = mad(ta.z, dir.z, mad(ta.x, dir.x, dir.y * ta.y));
                    precise float ux = mad(ta.w, dir.z, mad(tb.y, dir.x, dir.y * tb.x));
                    precise float uy = mad(ta.x, dir.z, mad(tb.w, dir.x, dir.y * tb.z));
                    bool up = 0.0f < uz && there;
                    wz2[n] = up ? iwz : 0.0f;
                    w2[n] = up ? iw : 0.0f;
                    et[n] = octa(ux, uy, uz);
                    ic[n] = uint2((iidx << 3) & 2040u, (iidx >> 5) & 134217720u);
                }
                [unroll] for (n = 0u; n < 2u; ++n)
                {
                    cc[n] = radiance.SampleLevel(smp, tsz * (min(max(et[n], 0.5f), 7.5f) + float2(ic[n])), 0.0f).xyz;
                    pd[n] = hitDist.Load(int3(ic[n] + uint2(min(7.0f, et[n])), 0)).x;
                }
                [unroll] for (n = 0u; n < 2u; ++n)
                {
                    precise float3 c = light * cc[n];
                    // Where the pack's program adds first and multiplies then, the driver multiplies both parts: so does this.
                    precise float wo = w2[n] * saturate(mad(seenFrom(dir, to2[n], min(ownHit, pd[n])), asfloat(0x419ffffeu), asfloat(0x419ffffeu) * asfloat(0xbf733333u)));
                    precise float iv = 1.0f / mad(lum(c), bright, 1.0f);
                    A1 = wz2[n] + A1;
                    Wsum = mad(wo, iv, Wsum);
                    S = mad(wo * iv, c, S);
                    M = mad(wz2[n], c, M);
                    V = mad(c * c, wz2[n], V);
                }
            }
        }
        if (gi == 0u)
        {
            sumA = float4(A, A0);
            sumA2 = float4(A2, 0.0f);
        }
    }
    else if (gi == 0u)
        sumA = sumA2 = 0.0f;

    GroupMemoryBarrierWithGroupSync();

    precise float3 now = 0.0f < Wsum ? lm(S, 1.0f / Wsum) : S;
    precise float mixv = 0.0f;
    int frames = 1;
    bool clamped = false;
    if (P[2].x != 0u)
    {
        frames = int(min(asuint(P[28].z), age + 1u));
        mixv = min(asfloat(P[3].z), 1.0f - 1.0f / float(frames));
        if (seen)
        {
            // Mean and spread with the eight texels around in the tile (its first texel stays out).
            precise float n = A1;
            uint2 raw[9];
            uint place = gtid.y * 10u + gtid.x;
            [unroll] for (uint x = 0u; x < 3u; ++x)
                [unroll] for (uint y = 0u; y < 3u; ++y)
                    raw[x * 3u + y] = nbr[place + x + y * 10u];
            [unroll] for (uint m = 0u; m < 9u; ++m)
            {
                precise float3 c = float3(f16tof32(raw[m].x & 65535u), f16tof32(raw[m].x >> 16), f16tof32(raw[m].y & 65535u));
                precise float3 p = light * c;
                n = f16tof32(raw[m].y >> 16) + n;
                M = mad(light, c, M);
                V = mad(p, p, V);
            }
            precise float ic = 1.0f / n;
            precise float3 mean = M * ic;
            precise float3 sd = sqrt(abs(mad(-mean, mean, V * ic)));
            precise float3 lo = mad(M, ic, -sd), hi = mad(M, ic, sd);
            precise float3 held = max(min(old, lo), min(max(old, lo), hi));
            precise float3 c33 = asfloat(P[33].xyz);
            precise float ex = mad(c33.x, one.Load(int3(0, 0, 0)).x, c33.y);
            precise float d = abs(sq1(lum(ex * old)) - sq1(lum(ex * mean)));
            clamped = mad(-c33.z, sq1(max(asfloat(0x3c23d70au), lum(ex * sd))), d) > 0.0f;
            precise float3 h = mad(clamped ? 1.0f : 0.0f, held - old, old);
            precise float3 s0 = sq1(now);
            precise float3 f = mad(sq1(h) - s0, mixv, s0);
            now = select(1.0f < f, f * f, f);
        }
    }

    // ---- the texel ----
    precise float expoY = exposure.Load<float>((shifts & 12u) + 4u);
    precise float3 res = expoY * now;
    bool pack = P[2].w != 0u;
    uint4 word = pack ? packRgbe(res).xxxx : uint4(asuint(res), 0u);
    uint slot2 = tables.Load(((ud[1].y >> 5) << 2) + (pack ? 56u : 52u));
    RWTexture2D<float4> target = ResourceDescriptorHeap[slot2 & 268435455u];
    target[pixel] = asfloat(word);

    uint waveClamped = WaveActiveCountBits(clamped);
    if (WaveIsFirstLane())
        InterlockedAdd(clampedCount, waveClamped);
    GroupMemoryBarrierWithGroupSync();
    if (gi != 0u)
        return;

    // ---- the tile's summary ----
    precise float change = 0.0f;
    if (clampedCount != 0u)
    {
        precise float h = saturate(asfloat(0x3f8e38e4u) * (asfloat(0xbdcccccdu) + saturate(asfloat(P[29].y) * (float(clampedCount) * (1.0f / 64.0f)))));
        change = exp2(asfloat(0x3e19999au) * log2(h));
    }
    uint ti = min(tile, 134217727u);
    precise float4 st = tileState[ti];
    precise float moved = 0.0f;
    uint flags = tiles.Load(min(tile * 12u, tlim) + tsh + 8u) >> 24;
    precise float3 K = sumK.xyz;
    if (0.0f < K.x && (flags & 3u) != 1u && (flags & 7u) != 2u)
        moved = saturate(asfloat(P[30].y) * (asfloat(0x3b808081u) * abs(float(asuint(st.x)) - lm(K.y, 1.0f / K.x))));
    precise float3 A = sumA.xyz, sum = A;
    precise float inv0 = 1.0f / sumA.w;
    if (0.0f < sumA.w)
        sum = lm(A, inv0);
    if (0.0f < K.z)
    {
        precise float ownScale = scaleB.Load<float>((shifts >> 4) & 12u);
        precise float3 rgb = ownScale * lm(sumH.xyz, 1.0f / K.z);
        precise float iv = 1.0f / mad(lum(rgb), bright, 1.0f);
        precise float ic = 1.0f / (A1 + 3.0f);
        precise float3 mean = lm(A, ic);
        precise float3 sd = sqrt(abs(mad(-mean, mean, lm(sumA2.xyz, inv0))));
        precise float3 v = lm(rgb, iv);
        precise float3 lo = mad(A, ic, -sd), hi = mad(A, ic, sd);
        precise float3 held = max(min(v, lo), min(max(v, lo), hi));
        precise float b = lm(mixv, exp2(lm(asfloat(P[8].x), log2(1.0f - change))));
        precise float3 h = mad(b, held - sum, sum);
        sum = lm(h, 1.0f / mad(-lum(h), bright, 1.0f));
    }
    int left = int((1.0f - max(change, moved)) * float(frames));
    tileState[ti] = float4(st.x, asfloat((uint(15.0f * moved) << 4) | uint(15.0f * change)), st.z, st.w);
    tilePack[ti] = float4(asfloat(packRgbe(expoY * sum)), 0.0f, 0.0f, 0.0f);
    tileCount[ti] = asfloat(uint(max(left, 1))).xxxx;
}
