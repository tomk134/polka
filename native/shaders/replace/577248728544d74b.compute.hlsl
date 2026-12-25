// 577248728544d74b, CS_ApplyCombinedDeferred: lays the half-size fog over the full picture. Each lane is one pixel of an 8x8 tile. It reads the fog's
// transmittance (t2), light (t3) and depth (t4) at four jittered points, keeps those whose depth fits the pixel, else looks at the 3x3 texels around it,
// else takes the fog volumes (t6, t8), applies the exposure and an optional height fog for marked materials, and writes u0: rgb = old * T + I, a = old.a * max(T) + luma(I).
//
// Written after the version of the project Tequila (GPL-3.0-or-later), whose reading of the console's program (names, the one pass for its two copies, the mask
// fetched once per column) is kept. This file: GPL-3.0-or-later.
// What costs time here is the texture unit (a fetch of the light, shared-exponent, takes twice as long as one of T or depth; a gather as long as one of the light) and
// waves that wait for a few pixels. So, other than there:
// - All that depends on nothing is asked for first; the eight colour fetches go out together, without waiting for the four depths, and are weighed with 0 or 1.
// - The search over the neighbours (about 1 pixel in 100, but in many waves) was up to nine rounds of fetch, wait, fetch, wait: now one round of four gathers for all
//   nine depths and one for the colours of the first four that fit, in the same order.
// - The products follow the order of the translation (mean, then exposure x, then y), so the last bits are the same.
// - Left out, as they cannot change anything here: max(1e-5, depth) in the test (a view depth is never under the near plane), the clamp of frac() under 1 (its input is never negative).

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };        // [1].x table 0, [1].z the shifts of the raw views
cbuffer Cb0e101 : register(b128, space1) { float4 cbM[185]; };   // table 0 entry 101
cbuffer Cb1e7 : register(b129, space1) { float4 cbS[13]; };      // table 1 entry 7

ByteAddressBuffer rawView  : register(t128, space1);   // table 1 entry 0: the view: depth terms @8, rays @16/28/40, far limit @56, one over the size @76
ByteAddressBuffer rawExpo  : register(t129, space1);   // table 0 entry 6: exposure
ByteAddressBuffer rawFroxel: register(t130, space1);   // table 0 entry 8: slices of the fog volumes (@576, @592)
ByteAddressBuffer rawFrame : register(t131, space1);   // table 0 entry 9: mask size @900, frame @1520
ByteAddressBuffer matFlags : register(t0, space2);     // table 0 entry 1
ByteAddressBuffer matIndex : register(t1, space2);     // table 0 entry 16
Texture2D<float4> lowT     : register(t2, space2);     // table 1 entry 3: half-size transmittance (a: how far to jitter)
Texture2D<float4> lowI     : register(t3, space2);     // table 1 entry 2: half-size light
Texture2D<float4> lowZ     : register(t4, space2);     // table 1 entry 4: half-size view depth
Texture2DArray<float4> noise : register(t5, space2);   // table 0 entry 75: 64x64
Texture3D<float4> volT     : register(t6, space2);     // table 0 entry 38
Texture2D<float4> gbufId   : register(t7, space2);     // table 0 entry 69: material in zw
Texture3D<float4> volI     : register(t8, space2);     // table 0 entry 78
Texture2D<uint4>  tileMask : register(t9, space2);     // table 0 entry 71: one bit a pixel, 16 rows a texel
Texture2D<float4> depthA   : register(t10, space2);    // table 1 entry 1
Texture2D<float4> depthB   : register(t11, space2);    // table 1 entry 5
RWTexture2D<float4> target : register(u0, space2);     // table 1 entry 6
ByteAddressBuffer tables : register(t252, space1);
SamplerState linearClamp : register(s0, space0);
SamplerState pointClamp : register(s1, space0);

static const float LUM_R = asfloat(0x3e59999au), LUM_G = asfloat(0x3f372474u), LUM_B = asfloat(0x3d93a92au);

float legacy_mul(float a, float r) { precise float p = a * r; return a == 0.0f ? 0.0f : p; } // 0 * anything = 0

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint gi : SV_GroupIndex)
{
    // a wave is 8x4 pixels, its lanes in rows of eight
    const uint li = WaveGetLaneIndex();
    const uint lane = (WaveReadLaneFirst(gi) & 32u) | li;
    const uint x = (gid.x << 3) + (lane & 7u);
    const uint y = (gid.y << 3) + (lane >> 3);
    const uint sh = ud[1].z;
    const uint b131 = (sh >> 4) & 12u;
    const uint b128 = (sh & 3u) << 2;

    // everything that depends on nothing first
    const float2 scale = asfloat(rawView.Load2(76u + b128));
    const uint2 maskSize = rawFrame.Load2(900u + b131);
    const float frame = float(rawFrame.Load(1520u + b131) & 15u);
    const float thr = asfloat(rawView.Load(56u + b128));
    const float2 ex = asfloat(rawExpo.Load2(sh & 12u));
    const float d = depthA.Load(int3(x, y, 0)).x;
    const float4 o = target[uint2(x, y)];
    const float n0 = noise.Load(int4(x & 63u, y & 63u, 0, 0)).x;
    const float n1 = noise.Load(int4(y & 63u, x & 63u, 0, 0)).x;
    const float u = scale.x * (0.5f + float(x));
    const float v = scale.y * (0.5f + float(y));
    const float4 g = lowT.GatherAlpha(linearClamp, float2(u, v));

    // the wave's four rows lie in the same mask texels: one fetch for each column
    const uint mx0 = min(maskSize.x - 1u, x);
    const uint my0 = min(maskSize.y - 1u, gid.y >> 1);
    uint maskWord = 0u;
    if (li < 8u)
        maskWord = tileMask.Load(int3(mx0, my0, 0)).x;
    maskWord = WaveReadLaneAt(maskWord, li & 7u);
    const uint bit = 1u << (y & 15u);
    const bool isB = (maskWord & bit) != 0u;

    precise float Z0 = cbM[26].z * (1.0f / ((cbM[26].w + 1.0f) - d));
    const bool sky = 0.0f >= d;
    if (isB)
    {
        const float2 c = asfloat(rawView.Load2(8u + b128));
        const float d2 = depthB.Load(int3(x, y, 0)).x;
        precise float z2 = c.x * (1.0f / ((c.y + 1.0f) - d2));
        if (z2 > Z0)
            return; // T = 1, I = 0: the picture stays as it is
    }

    // how far to jitter: wide up close and where the fog's history is thin
    const float2 texel = cbM[27].xy;
    const float4 c79 = cbM[79];
    const float4 c80 = cbM[80];
    const float fade = mad(c80.x - c79.y, saturate(mad(Z0, c80.y, c80.z)), c79.y - c79.x);
    const float amp = mad(fade, saturate(1.0f - max(max(g.x, g.y), max(g.z, g.w))), c79.x);
    const float hx = texel.x * (frac(mad(0.618034005f, frame, n0)) * amp);
    const float hy = texel.y * (frac(mad(0.618034005f, frame, n1)) * amp);

    // the depth to compare with: the pixel's, or for the sky where its ray leaves the sphere of the air
    float Z = Z0;
    if (sky)
    {
        const float cw = cbM[145].w;
        const float rz = cbS[12].z;
        const float4 r16 = asfloat(rawView.Load4(16u + b128));
        const float4 r32 = asfloat(rawView.Load4(32u + b128));
        const float r48 = asfloat(rawView.Load(48u + b128));
        const float ny = mad(v, -2.0f, 1.0f);
        const float nx = mad(u, 2.0f, -1.0f);
        const float twoC = cw + cw;
        precise float rr = ((cw + 1.0f) + max(rz, 0.0f)) - rz;
        precise float q = mad(rr, rr, -(cw * cw));
        precise float dx = mad(r16.x, nx, mad(ny, r16.y, r16.z));
        precise float dy = mad(r32.z, nx, mad(ny, r32.w, r48));
        precise float bq = mad(rr, dy, rr * dy);
        precise float dz = mad(r16.w, nx, mad(ny, r32.x, r32.y));
        precise float a = mad(dy, dy, mad(dx, dx, dz * dz));
        precise float disc = mad(bq, bq, (-4.0f * a) * q);
        Z = twoC;
        if ((0.0f <= disc) && 0.0f < a)
        {
            precise float sq = sqrt(disc);
            precise float inv = 1.0f / (a + a);
            precise float t0 = legacy_mul(-bq - sq, inv);
            precise float t1 = legacy_mul(sq - bq, inv);
            if (!(0.0f > t1))
                Z = min(min(twoC, t0), t1);
        }
    }

    // four points, all fetches at once
    const float xl = mad(-0.5f, hx, u), xr = mad(0.5f, hx, u), yb = mad(0.5f, hy, v), yt = mad(-0.5f, hy, v);
    const float2 tp[4] = { float2(xl, yb), float2(xr, yb), float2(xr, yt), float2(xl, yt) };
    float dep[4];
    float3 tI[4], tT[4];
    [unroll] for (uint i = 0; i < 4u; ++i)
        dep[i] = lowZ.SampleLevel(pointClamp, tp[i], 0.0f).x;
    [unroll] for (uint i = 0; i < 4u; ++i)
    {
        tI[i] = lowI.SampleLevel(pointClamp, tp[i], 0.0f).xyz;
        tT[i] = lowT.SampleLevel(pointClamp, tp[i], 0.0f).xyz;
    }
    const float beyond = thr < Z ? thr : asfloat(0x7f800000u); // a pixel past the limit takes every point past it
    float count = 0.0f;
    float3 sumT = 0.0f, sumI = 0.0f;
    [unroll] for (uint i = 0; i < 4u; ++i)
    {
        const float s = dep[i];
        const float w = s > beyond || abs(s - Z) < 0.25f * s ? 1.0f : 0.0f;
        precise float3 aI = i == 0u ? tI[i] * w : mad(tI[i], w, sumI);
        precise float3 aT = i == 0u ? tT[i] * w : mad(tT[i], w, sumT);
        sumI = aI;
        sumT = aT;
        count += w;
    }

    if (count == 0.0f)
    {
        // The texel under the pixel and its eight neighbours, in the order (-1,1) (1,1) (1,-1) (-1,-1) (-1,0) (0,1) (1,0) (0,-1) (0,0); the first four that fit count.
        const float2 own = floor(float2(u, v) * cbM[27].zw);
        const float2 c0 = own * texel, c1 = (own + 1.0f) * texel;
        const float4 qa = lowZ.GatherRed(pointClamp, c0), qb = lowZ.GatherRed(pointClamp, float2(c1.x, c0.y));
        const float4 qc = lowZ.GatherRed(pointClamp, float2(c0.x, c1.y)), qd = lowZ.GatherRed(pointClamp, c1);
        const float4 a = float4(qc.x, qd.y, qb.z, qa.w), b = float4(qa.x, qc.y, qd.z, qa.z);
        const bool4 ha = abs(a - Z) < 0.25f * a, hb = abs(b - Z) < 0.25f * b;
        uint hits = dot(uint4(ha), uint4(1, 2, 4, 8)) | dot(uint4(hb), uint4(16, 32, 64, 128)) | (abs(qa.y - Z) < 0.25f * qa.y ? 256u : 0u);
        if (hits != 0u)
        {
            float3 cI[4], cT[4];
            float cw[4];
            [unroll] for (uint k = 0; k < 4u; ++k)
            {
                cw[k] = hits != 0u ? 1.0f : 0.0f;
                const uint shift = firstbitlow(hits | 256u) << 1;
                hits &= hits - 1u;
                const float2 p = mad(texel, float2(int(0xd7c40000u << shift) >> 30, int(0x5f130000u << shift) >> 30), float2(u, v));
                cI[k] = lowI.SampleLevel(pointClamp, p, 0.0f).xyz;
                cT[k] = lowT.SampleLevel(pointClamp, p, 0.0f).xyz;
            }
            [unroll] for (uint k = 0; k < 4u; ++k)
            {
                precise float3 aI = mad(cI[k], cw[k], sumI), aT = mad(cT[k], cw[k], sumT);
                sumI = aI;
                sumT = aT;
                count += cw[k];
            }
        }
    }

    float3 T, I;
    if (count != 0.0f)
    {
        const float rn = 1.0f / count;
        precise float3 aT = sumT * rn;
        precise float3 aI = ex.y * ((ex.x * rn) * sumI);
        T = aT;
        I = aI;
    }
    else
    {
        // nothing fits: the fog volumes at the depth's slice
        const uint b130 = (sh >> 2) & 12u;
        const float2 f592 = asfloat(rawFroxel.Load2(592u + b130));
        precise float w = 0.0f;
        if (!(f592.x == 0.0f))
        {
            precise float zr = 1.0f / asfloat(rawFroxel.Load(576u + b130));
            precise float zs = saturate(legacy_mul(Z, zr));
            w = f592.x * log2(mad(zs, f592.y, 1.0f));
        }
        const float3 vi = volI.SampleLevel(pointClamp, float3(u, v, w), 0.0f).xyz;
        T = volT.SampleLevel(pointClamp, float3(u, v, w), 0.0f).xyz;
        I = ex.y * (ex.x * (ex.y * vi));
    }

    // Height fog for materials whose flags ask for it, where the bit of table 0 entry 23 is the same as the tile mask's.
    const float4 c184 = cbM[184];
    if (!sky && c184.x > 0.0f)
    {
        const float2 idf = gbufId.Load(int3(x, y, 0)).zw;
        const uint id = (uint(255.0f * idf.y) << 8) | uint(255.0f * idf.x);
        if (65535u != id)
        {
            const uint bi = (sh >> 26) & 12u;
            const uint rec = matIndex.Load(min(id * 48u + 12u, 2147483584u - bi) + bi);
            const uint flags = matFlags.Load(((rec >> 16) << 5) + 4u + ((sh >> 28) & 12u));
            if ((flags & 0x8004u) == 4u)
            {
                const uint slot = tables.Load(((ud[1].x >> 5) << 2) + 92u) & 0x0fffffffu;
                uint bits;
                if (isB)
                {
                    Texture2D<uint4> m = ResourceDescriptorHeap[slot];
                    bits = m.Load(int3(mx0, my0, 0)).x;
                }
                else
                {
                    Texture2D<float4> m = ResourceDescriptorHeap[slot];
                    bits = asuint(m.Load(int3(mx0, my0, 0)).x);
                }
                if (((bits & bit) != 0u) == isB)
                {
                    precise float span = max(asfloat(0x38d1b717u), c184.w - c184.z);
                    precise float f = mad(c184.y - 1.0f, saturate((Z0 - c184.z) * (1.0f / span)), 1.0f);
                    const float keep = mad(-f, c184.x, 1.0f);
                    const float add = c184.x * f;
                    I = keep * I;
                    T = mad(add, 1.0f - T, T);
                }
            }
        }
    }

    const float lum = mad(LUM_B, I.z, mad(LUM_R, I.x, LUM_G * I.y));
    target[uint2(x, y)] = float4(mad(o.x, T.x, I.x), mad(o.y, T.y, I.y), mad(o.z, T.z, I.z), mad(o.w, max(max(T.x, T.y), T.z), lum));
}
