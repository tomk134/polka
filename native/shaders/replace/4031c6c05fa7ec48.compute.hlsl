// 4031c6c05fa7ec48, CS_TemporalResolveOpaque_FrameStatistics: the opaque reflections, steadied with the frames before. By the list of 16x16 tiles, an 8x8
// block a group: mean and spread of the 5x5 around (in Y, Co, Cg of the squeezed colour), the history by the reflecting surface's own place in the frame before
// (or, where that does not fit, by its motion), held to the spread; then the count of the frames gone in, and the list of the 8x8 blocks still to be filtered.
//
// Colour, frame info and counter come out as the translation's, bit for bit. The translation gives its threads their places by an atomic, in order of arrival, and has six barriers;
// here the places are the group's own, there is one barrier, and the last wave through writes the list. What hangs on nothing is asked for first.

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
cbuffer Pass : register(b128, space1) { float4 pass_[49]; };
cbuffer View : register(b129, space1) { float4 view_[30]; };

ByteAddressBuffer exposure  : register(t128, space1);
ByteAddressBuffer camera    : register(t129, space1);
ByteAddressBuffer expBefore : register(t130, space1);
ByteAddressBuffer tableList : register(t252, space1);

Texture2D<float4> depthTex      : register(t0, space2);
Texture2D<float4> lightTex      : register(t1, space2);
Texture2D<float4> historyTex    : register(t2, space2);
Texture2D<float4> infoBeforeTex : register(t3, space2);    // whole numbers read as they are: 3 bits kind, 3 bits frames, 7 bits spread
Texture2D<float4> depthBeforeTex: register(t4, space2);
Texture2D<uint4>  kindTex       : register(t5, space2);
Texture2D<float4> motionTex     : register(t6, space2);
Texture2D<float4> toneTex       : register(t7, space2);
Buffer<float4>    tileList      : register(t8, space2);
Texture2D<float4> distanceTex   : register(t9, space2);
Texture2D<uint4>  maskTex       : register(t10, space2);
Texture2D<float4> extraTex      : register(t11, space2);
Texture2D<float4> surfaceTex    : register(t12, space2);

RWByteAddressBuffer counter : register(u0, space2);
RWBuffer<float4> blockList  : register(u1, space2);
RWTexture2D<float4> infoOut : register(u2, space2);

SamplerState pointClamp  : register(s0, space0);
SamplerState linearClamp : register(s1, space0);

groupshared float4 cell[144];      // Y, Co, Cg, 1; nothing where the colour is black; [12 * x + y]
groupshared uint waves;            // how many waves are through, and in bit 16 whether one of them found something to filter

// a * b, 0 where a is. The zero test also keeps the driver from drawing the product into its neighbours, which would round it another way.
float zmul(float a, float b) { precise float r = a == 0.0f ? 0.0f : a * b; return r; }
float4 zmul_all(float4 a, float b) { precise float4 r = select(a == 0.0f, 0.0f, a * b); return r; }
float3 zmul3(float3 a, float b) { precise float3 r = select(a == 0.0f, 0.0f, a * b); return r; }

// Y, Co, Cg of a texel, squeezed by its brightness
float3 squeezed(float3 light, float scale, float tone)
{
    precise float g = scale * light.y, r = scale * light.x, b = scale * light.z;
    precise float rb = scale * (light.z + light.x), co = scale * ((light.x - light.z) * 0.5f);
    precise float w = 1.0f / mad(mad(0.0720999986f, b, mad(0.212500006f, r, 0.715399981f * g)), tone, 1.0f);
    precise float gw = zmul(g, w);
    precise float3 c = float3(mad(0.25f, zmul(rb, w), 0.5f * gw), zmul(co, w), mad(-0.25f, zmul(b, w), mad(gw, 0.5f, -(0.25f * zmul(r, w)))));
    return c;
}

struct Way { float4 strict, loose; float4 info; bool fits; };

// The four texels of the frame before around a place, how much each counts: strict where the depth fits too, loose where only the kind does.
Way way_back(float2 at, float2 place, uint kind, float dist)
{
    precise float inv = 1.0f / max(9.99999975e-06f, dist);        // (here and not outside: beside its products the driver rounds them as in the original)
    Way w;
    const float4 d = depthBeforeTex.GatherRed(linearClamp, place);
    w.info = infoBeforeTex.GatherRed(pointClamp, place);
    precise float2 f = frac(at), g = 1.0f - f;
    const float4 same = select(((asuint(w.info) >> 13) & 7u) == kind, 1.0f, 0.0f);
    precise float4 share = float4(g.x * f.y, f.y * f.x, g.y * f.x, g.y * g.x) * same;
    precise float4 off = abs(d) - dist;
    precise float4 strict = saturate(mad(min(abs(off) * inv, abs(pass_[48].y + off) * inv), -6.66666651f, 1.0f)) * share;
    precise float4 loose = select(0.0f > d, 0.0f, 1.0f) * share;
    w.fits = any(0.0f < strict);
    precise float sumStrict = 1.0f / (((strict.y + strict.x) + strict.z) + strict.w);
    precise float sumLoose = 1.0f / (((loose.x + loose.y) + loose.z) + loose.w);
    if (w.fits) strict = zmul_all(strict, sumStrict);
    if (any(0.0f < loose)) loose = zmul_all(loose, sumLoose);
    w.strict = strict; w.loose = loose;
    return w;
}

// The colour there: red, green, blue, squeezed; and its Y
float4 colour_back(float2 place, float4 strict, float scale, float tone, bool second)
{
    const float4 r = historyTex.GatherRed(linearClamp, place), g = historyTex.GatherGreen(linearClamp, place), b = historyTex.GatherBlue(linearClamp, place);
    precise float4 s = select(0.0f < (g + r) + b, 1.0f, 0.0f) * strict;
    precise float whole = (s.x + s.y) + (s.z + s.w);
    precise float3 c = mad(float3(r.z, g.z, b.z), s.z, mad(float3(r.w, g.w, b.w), s.w, mad(float3(r.x, g.x, b.x), s.x, float3(r.y, g.y, b.y) * s.y)));
    if (0.0f < whole) c = zmul3(c, 1.0f / whole);
    precise float3 e = scale * c;
    precise float w = 1.0f / mad(mad(0.0720999986f, e.z, mad(0.212500006f, e.x, 0.715399981f * e.y)), tone, 1.0f);
    precise float3 o = zmul3(e, w);
    precise float rb = second ? zmul(scale * (c.z + c.x), w) : o.z + o.x;
    return float4(o, rb);
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 at : SV_GroupThreadID, uint index : SV_GroupIndex)
{
    const uint number = group.x + ud[2].z, shifts = ud[2].w;
    const uint tile = asuint(tileList[min(number >> 2, 134217727u)].x);
    const uint2 block = uint2((tile & 65535u) + ((number << 3) & 8u), (tile >> 16) + ((number << 2) & 8u));
    const uint2 pixel = block + at.xy;
    const float2 size = pass_[3].xy;
    precise float2 uv = pass_[3].zw * (0.5f + float2(pixel));
    const bool first = index == 0u;
    if (first) waves = 0u;

    precise float tone = pass_[9].x * toneTex.Load(int3(0, 0, 0)).x;
    const float2 expo = asfloat(exposure.Load2((shifts << 2) & 12u));
    const uint mask = maskTex.Load(int3(pixel, 0)).y;
    const float farAway = distanceTex.Load(int3(pixel, 0)).x;          // below 0: something in front of it was there before
    const float depthHere = depthTex.Load(int3(pixel, 0)).x;
    const float3 lightHere = lightTex.Load(int3(pixel, 0)).rgb;
    const bool run = (mask & 4u) == 0u && (first || (mask != 0u && farAway != 0.0f));

    // The thread's own texel, and the border's 80 shared out
    float3 mine = squeezed((0.0f < depthHere || 0.0f > depthHere) ? lightHere : 0.0f, expo.x, tone);
    const bool mineCounts = any(0.0f < mine) || any(0.0f > mine);
    cell[(at.x + 2u) * 12u + at.y + 2u] = mineCounts ? float4(mine, 1.0f) : 0.0f;
    [unroll] for (uint k = 0u; k < 2u; ++k)
    {
        const uint i = index + 64u * k;
        if (i < 80u)
        {
            uint2 p;
            if (i < 48u) { p = uint2(i & 3u, i >> 2); p.x += p.x < 2u ? 0u : 8u; }
            else { p = uint2(2u + (i & 7u), (i - 48u) >> 3); p.y += p.y < 2u ? 0u : 8u; }
            const int3 q = int3(min(block + p - 2u, uint2(size) - 1u), 0);     // left of the picture and above it: the far edge, as the console has it
            const float d = depthTex.Load(q).x; const float3 l = lightTex.Load(q).rgb;
            const float3 c = squeezed((0.0f < d || 0.0f > d) ? l : 0.0f, expo.x, tone);
            cell[p.x * 12u + p.y] = (any(0.0f < c) || any(0.0f > c)) ? float4(c, 1.0f) : 0.0f;
        }
    }
    GroupMemoryBarrierWithGroupSync();

    bool toFilter = false;
    [branch] if (run)
    {
        // Mean and spread of the 25, the centre first; and the nine in the middle weighted
        const uint own = (at.x + 2u) * 12u + at.y + 2u;
        const float4 centre = cell[own];
        precise float4 sum = centre;
        precise float3 squares = centre.rgb * centre.rgb;
        precise float4 soft = centre;
        precise float k3 = 0.333333343f * pass_[9].y, k2 = pass_[9].y * 0.5f;
        [unroll] for (int x = -2; x <= 2; ++x) [unroll] for (int y = -2; y <= 2; ++y) if (x != 0 || y != 0)
        {
            const float4 c = cell[own + 12 * x + y];
            precise float4 s1 = c + sum; precise float3 s2 = mad(c.rgb, c.rgb, squares);
            sum = s1; squares = s2;
            if (abs(x) < 2 && abs(y) < 2)
            {
                const bool corner = x != 0 && y != 0;
                precise float4 s3 = float4(mad((corner ? k3 : k2).xxx, c.rgb, soft.rgb), corner ? mad(0.333333343f * c.w, pass_[9].y, soft.w) : mad(pass_[9].y, 0.5f * c.w, soft.w));
                soft = s3;
            }
        }
        precise float n = 1.0f / sum.w;
        precise float3 mean = zmul3(sum.rgb, n);
        precise float3 apart = abs(mad(n, squares, -(mean * mean)));
        precise float3 spread = select(apart == 0.0f, 0.0f, sqrt(apart));       // (the test keeps the driver from making one step, 1 / sqrt, of it and the division below: that rounds another way)
        if (0.0f < soft.w) { precise float3 t = zmul3(soft.rgb, 1.0f / soft.w); soft.rgb = t; }

        // Where this was in the frame before, by the camera's movement
        const uint cam = shifts & 12u;
        const float4 c0 = asfloat(camera.Load4(cam + 8u)), c1 = asfloat(camera.Load4(cam + 24u)); const float3 c2 = asfloat(camera.Load3(cam + 40u));
        const float4 surface = surfaceTex.Load(int3(pixel, 0));
        const uint kind = kindTex.Load(int3(pixel, 0)).y & 7u;
        const float dist = abs(farAway);
        precise float2 ndc = float2(mad(uv.x, 2.0f, -1.0f), mad(1.0f - uv.y, 2.0f, -1.0f));
        precise float3 pos = float3(mad(c0.z, ndc.x, mad(c0.w, ndc.y, c1.x)), mad(c1.y, ndc.x, mad(c1.z, ndc.y, c1.w)), mad(c2.x, ndc.x, mad(ndc.y, c2.y, c2.z))) * dist;
        precise float3 clip = view_[29].xyw + mad(view_[28].xyw, pos.z, mad(view_[27].xyw, pos.y, view_[26].xyw * pos.x));
        precise float overW = 1.0f / clip.z;
        precise float2 nb = float2(zmul(clip.x, overW), zmul(clip.y, overW));
        const float4 before = pass_[(ud[1].z + 3u) & 268435455u];
        precise float2 at1 = max(0.0f, mad(before.xy, float2(mad(nb.x, 0.5f, 0.5f), mad(nb.y, -0.5f, 0.5f)), -0.5f));
        precise float2 place = saturate(before.zw * (1.0f + floor(at1)));
        precise float lin = zmul(c0.x, 1.0f / ((c0.y + 1.0f) - (mask == 0u ? 0.0f : depthHere)));

        float4 old = 0.0f, loose = 0.0f, info = 0.0f; bool valid = false;
        [branch] if (!(abs(nb.y) > 1.0f || abs(nb.x) > 1.0f))
        {
            const Way w = way_back(at1, place, kind, lin);
            loose = w.loose; info = w.info; valid = w.fits;
            [branch] if (valid) old = colour_back(place, w.strict, asfloat(expBefore.Load((shifts >> 2) & 12u)), tone, false);
        }
        precise float invSpread = 1.0f / spread.x;
        precise float miss = abs(mad(0.25f, old.w, mad(old.y, 0.5f, -mean.x)));
        precise float trust = exp2(-10.0f * max(0.0f, zmul(miss, invSpread)));

        // Or by its motion, if that comes closer to what is around now
        [branch] if (0.5f > trust || !valid)
        {
            const float2 toBefore = asfloat(camera.Load2(cam + 76u)), motion = motionTex.Load(int3(pixel, 0)).xy;
            precise float2 uv2 = mad(toBefore, motion, uv);
            precise float2 at2 = max(0.0f, mad(uv2, before.xy, -0.5f));
            precise float2 place2 = saturate(before.zw * (1.0f + floor(at2)));
            precise float2 nb2 = mad(uv2, 2.0f, -1.0f);
            [branch] if (!(abs(nb2.x) > 1.0f || abs(nb2.y) > 1.0f))
            {
                const Way w = way_back(at2, place2, kind, lin);
                [branch] if (w.fits)
                {
                    const float4 old2 = colour_back(place2, w.strict, asfloat(expBefore.Load((shifts >> 2) & 12u)), tone, true);
                    precise float miss2 = abs(mad(0.25f, old2.w, mad(old2.y, 0.5f, -mean.x)));
                    precise float trust2 = exp2(-10.0f * max(0.0f, zmul(miss2, invSpread)));
                    if (trust2 > trust) { old = old2; loose = w.loose; info = w.info; valid = true; }
                }
            }
        }

        // Together
        precise float3 result = soft.rgb;
        precise float unsteady = (spread.x * tone) * saturate(200.0f * (-0.00999999978f + surface.w));
        uint frames = 1u;
        if (valid && asuint(pass_[39].y) != 0u)
        {
            const uint4 i = asuint(info);
            precise float3 h = float3(mad(0.25f, old.z + old.x, 0.5f * old.y), (old.x - old.z) * 0.5f, mad(-0.25f, old.z, mad(old.y, 0.5f, mad(-0.25f, old.x, -0.0f))));
            const uint4 lim = asuint(pass_[8]);
            precise float limLow = (float)(int)lim.x;
            const int most = min(31, (int)mad((float)(int)lim.y - limLow, saturate(8.0f * surface.w), limLow));
            const float4 gone = float4((i >> 10) & 7u), was = float4(i & 127u);
            precise float goneBy = mad(gone.w, loose.w, mad(gone.z, loose.z, mad(gone.x, loose.x, gone.y * loose.y)));
            precise float wasBy = mad(was.y, loose.y, mad(was.x, loose.x, mad(was.w, loose.w, was.z * loose.z)));
            precise float blend = mad(0.899999976f, mad(0.00787401572f, wasBy, -unsteady), unsteady);
            unsteady = blend;
            precise float3 held = h;
            if (asuint(pass_[10].x) != 0u)
            {
                precise float reach = mad(pass_[8].w - pass_[8].z, saturate(blend + blend), pass_[8].z);
                precise float3 low = mad(-reach, spread, mean), high = mad(reach, spread, mean);
                held = max(min(h, low), min(max(h, low), high));
            }
            const int next = 1 + (0.0f < goneBy ? (int)ceil(goneBy) : most);
            precise float near = saturate(-abs(held.x - h.x) * (1.0f / max(0.100000001f, spread.x)) + 1.0f) * (float)min(most, next);
            const int count = (int)max(1.0f, near);
            precise float k = (mineCounts && 0.0f > farAway) ? 1.0f - 1.0f / (float)count : ((mask >> 7) & 1u) != 0u ? 0.9f : 1.0f;
            result = mad(k, held - mine, mine);
            frames = (uint)count;
        }

        if (mask != 0u && 0.0f < dist)
        {
            precise float g = result.z + result.x, r = (result.y + result.x) - result.z, b = result.x - (result.y + result.z);       // (blue in this order: so the driver adds up the translation's)
            precise float w = 1.0f / mad(-mad(0.0720999986f, b, mad(0.212500006f, r, 0.715399981f * g)), tone, 1.0f);
            precise float3 c = expo.y * float3(zmul(r, w), zmul(g, w), zmul(b, w));
            float4 o = float4(c, 0.0f);
            const bool packed = asuint(pass_[42].x) != 0u;
            if (packed)
            {
                precise float3 v = min(max(c, 0.0f), 65408.0f);
                const uint e = 0x7f800000u & (0x07804000u + asuint(max(max(max(1.52587891e-05f, v.x), v.y), v.z)));
                precise float3 m = asfloat(e) + v;
                const uint3 u = asuint(m);
                o = asfloat((u.z << 18) | ((e << 4) + 0x10000000u) | (u.y << 9) | (u.x & 511u)).xxxx;
            }
            RWTexture2D<float4> colourOut = ResourceDescriptorHeap[tableList.Load(((ud[1].y + (packed ? 544u : 480u)) >> 5) << 2) & 0x0fffffffu];
            colourOut[pixel] = o;
            const uint word = (kind << 13) | (uint)(127.0f * saturate(unsteady)) | (min(7u, frames) << 10) | ((uint)(7.0f * saturate(extraTex.Load(int3(pixel, 0)).y)) << 7);
            infoOut[pixel] = asfloat(word).xxxx;
        }
        toFilter = pass_[40].y < unsteady;
    }

    // The wave that is through last puts the block on the list
    const bool some = WaveActiveAnyTrue(toFilter);
    if (WaveIsFirstLane())
    {
        uint was;
        InterlockedAdd(waves, some ? 0x10001u : 1u, was);
        if ((was & 0xffffu) == 1u)
        {
            const uint found = (some || was >= 0x10000u) ? 1u : 0u;
            if (found != 0u || asuint(pass_[40].z) == 0u)
            {
                uint slot;
                counter.InterlockedAdd((shifts >> 28) & 12u, 1u, slot);
                blockList[min(slot, 134217727u)] = asfloat((found << 24) | ((uint)(0.125f * size.x) * (block.y >> 3) + (block.x >> 3))).xxxx;
            }
        }
    }
}
