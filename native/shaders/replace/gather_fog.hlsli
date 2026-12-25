// CS_Gather_Classified_N_..._Wrapped: the volumetric fog, cloud and local light march of one tile class.
// The title compiles one source into many programs. GATHER_CLASS (N) is a set of features:
//   1 clustered local lights        2 cloud layers (coverage, noise, their own march towards the sun)
// One group is one 8x4 tile and one 32-lane wave: a light's number is the same in every lane.
//
// SPDX-License-Identifier: GPL-3.0-or-later
// Built on Tequila's gather_classified.hlsli (the restructured march, the lights summed on their own, the clouds' light as a sum with
// one factor) and on an idea of Coroq's fog_march.hlsli (the light of mist and clouds is worked out only where there are some).
// Own to this version, measured on an RTX 5070 Ti:
// - The shadow cascades are boxes and a step's points lie on its ray: where the ray enters and leaves each box is worked out once, and
//   a point's cascade is a comparison of distances. The clouds' shadow and the shadow map's place are linear along the ray too.
// - The shadow's taps go to memory two or three at a time.
// - SHADOW_FIRST (class 0): the shadow is added up first; where it lets nothing of the sun through, the four looks for the sun's light
//   in the air are not taken: they would be multiplied by zero.
// - AHEAD (clouds): few groups run and the longest rays decide the time, so every look of a step is taken without a branch around it, and
//   the next step's looks are under way while this one's light is worked out.
// - The march towards the sun ends where less than a hundredth is left: from there on its result is zero in any case.
// Results are the pack's to the last place of the formats; the slices are written by several pixels of a 3x3 cell when they are equally
// far, there the last one wins, as in the title's own program, and which one that is changes from run to run.

#ifndef GATHER_CLASS
#error GATHER_CLASS is 0, 1, 2 or 3
#endif
#define AHEAD (GATHER_CLASS & 2)
#define SHADOW_FIRST (GATHER_CLASS == 0)
#if GATHER_CLASS == 0
#define TAPS_AT_ONCE 3u
#else
#define TAPS_AT_ONCE 2u
#endif
#if AHEAD
#define WHERE(c)
#else
#define WHERE(c) [branch] if (c)
#endif
#define GATHER_LIGHTS (GATHER_CLASS & 1)
#define GATHER_CLOUDS (GATHER_CLASS & 2)
#if GATHER_CLASS == 0
#define REG(a, b, c, d) a
#elif GATHER_CLASS == 1
#define REG(a, b, c, d) b
#elif GATHER_CLASS == 2
#define REG(a, b, c, d) c
#else
#define REG(a, b, c, d) d
#endif
#define FLOAT_MAX 3.402823466e+38f

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };           // [1].y table 1, .w group base, [2].x raw view biases
cbuffer Medium   : register(REG(b129,b130,b128,b129), space1) { float4 M[214]; };       // 0/101
cbuffer Shadow   : register(REG(b128,b129,b129,b130), space1) { float4 S[36]; };        // 1/19
cbuffer Atmo     : register(REG(b130,b131,b130,b131), space1) { float4 A[15]; };        // 0/99
cbuffer Frame    : register(REG(b132,b128,b132,b128), space1) { float4 G[4096]; };    // 0/100
cbuffer Cam      : register(REG(b131,b132,b131,b132), space1) { float4 C[30]; };        // 1/20

ByteAddressBuffer sceneBuf : register(t128, space1);                // 0/9
ByteAddressBuffer skyBuf   : register(t129, space1);                // 0/8
ByteAddressBuffer expBuf   : register(t130, space1);                // 0/6
ByteAddressBuffer camBuf   : register(REG(t132,t133,t132,t133), space1); // 1/2
ByteAddressBuffer lightBuf : register(t131, space1);                // 0/11
ByteAddressBuffer sunBuf   : register(REG(t133,t132,t133,t132), space1); // 1/0
ByteAddressBuffer slotTables : register(t252, space1);

Texture3D<float4>      cellNoise     : register(REG(t2,t1,t4,t1), space2);        // 0/43
Texture3D<float4>      warpNoise     : register(REG(t6,t8,t0,t2), space2);        // 0/24
Texture2D<float4>      shadowMap     : register(REG(t0,t2,t1,t3), space2);        // 0/20
Texture2D<float4>      shadowColour  : register(REG(t1,t4,t3,t6), space2);        // 0/42
Texture2D<float4>      shadowDepth2  : register(REG(t3,t5,t5,t7), space2);        // 0/50
Texture2D<float4>      tileDepth     : register(REG(t4,t6,t6,t8), space2);       // 1/5
Texture2D<float4>      phaseLut      : register(REG(t5,t7,t7,t9), space2);       // 0/34
Texture2D<float4>      heightMap     : register(REG(t7,t9,t8,t10), space2);       // 0/25
Texture2DArray<float4> skyLightHigh  : register(REG(t8,t10,t9,t11), space2);       // 0/31
Texture3D<float4>      stepLimit     : register(REG(t9,t11,t10,t12), space2);       // 0/35
Texture2DArray<float4> skyLightLow   : register(REG(t10,t12,t11,t13), space2);       // 0/36
Texture3D<float4>      volumeMie     : register(REG(t11,t13,t12,t14), space2);       // 0/40
Texture3D<float4>      froxelDepth   : register(REG(t12,t14,t13,t15), space2);       // 0/53
Texture2D<float4>      cloudShadow   : register(REG(t13,t15,t14,t16), space2);       // 0/64
Texture2D<float4>      fogColour     : register(REG(t14,t16,t15,t17), space2);       // 0/66
Texture2D<float4>      shadowRange   : register(REG(t15,t17,t16,t18), space2);       // 0/67
Texture3D<float4>      ambientVolume : register(REG(t16,t18,t17,t19), space2);       // 0/79
Texture3D<float4>      volumeExt     : register(REG(t17,t19,t18,t20), space2);       // 0/80
Texture3D<float4>      volumeMulti   : register(REG(t18,t20,t19,t21), space2);       // 0/83
Texture3D<float4>      volumeRay     : register(REG(t19,t21,t20,t22), space2);       // 0/87
Texture1D<float4>      sunTint       : register(REG(t20,t22,t21,t23), space2);       // 0/89
Texture3D<float4>      volumeScat    : register(REG(t21,t23,t22,t24), space2);       // 0/92
Texture2D<float4>      waterColour   : register(REG(t22,t24,t24,t26), space2);       // 0/19
Texture2D<uint4>       tileMask      : register(REG(t23,t26,t25,t28), space2);       // 0/71
Texture2DArray<float4> blueNoise     : register(REG(t24,t27,t26,t29), space2);       // 0/75
Buffer<float4>         tileList      : register(REG(t25,t28,t27,t30), space2);       // 1/1
Texture2D<float4>      fullDepth     : register(REG(t26,t29,t28,t31), space2);       // 1/4
Texture2D<float4>      nearDepth     : register(REG(t27,t30,t29,t32), space2);       // 1/6
Texture2D<float4>      halfDepth     : register(REG(t28,t31,t30,t33), space2);       // 1/8
#if GATHER_LIGHTS
Buffer<float4>         lightColours  : register(REG(t90,t0,t92,t0), space2);        // 0/5
Texture3D<uint4>       clusters      : register(REG(t90,t3,t92,t5), space2);        // 0/58
Texture2D<float4>      rayRange      : register(REG(t90,t25,t92,t27), space2);       // 0/54
#endif
#if GATHER_CLOUDS
Texture3D<float4>      coverage      : register(REG(t90,t91,t2,t4), space2);        // 0/26
Texture3D<float4>      cloudAmbient  : register(REG(t90,t91,t23,t25), space2);       // 0/97
#endif

RWTexture3D<float4> sliceT      : register(u0, space2);             // 1/11
RWTexture3D<float4> sliceL      : register(u1, space2);             // 1/12
RWTexture2D<float4> rwBloom     : register(u2, space2);             // 1/13
RWTexture2D<float4> rwDensity   : register(u3, space2);             // 1/18
RWTexture2D<float4> rwHalfT     : register(u4, space2);             // 1/9
RWTexture2D<float4> rwT         : register(u5, space2);             // 1/10
RWTexture2D<float4> rwHalfL     : register(u6, space2);             // 1/14
RWTexture2D<float4> rwMotion    : register(u7, space2);             // 1/15

SamplerState           sLinear : register(s0, space0);
SamplerState           sVolume : register(s1, space0);
#if GATHER_CLOUDS
SamplerState           sCover  : register(s2, space0);
SamplerState           sWarp   : register(s3, space0);
SamplerState           sNoise  : register(s4, space0);
SamplerState           sMap    : register(s5, space0);
SamplerState           sShadow : register(s6, space0);
SamplerComparisonState sCmp    : register(s7, space0);
#else
SamplerState           sWarp   : register(s2, space0);
SamplerState           sMap    : register(s3, space0);
SamplerState           sNoise  : register(s4, space0);
SamplerState           sShadow : register(s5, space0);
SamplerComparisonState sCmp    : register(s6, space0);
#endif

// The console's table: four frame offsets (integers), then the detail noise's (floats); everything past 32 is the same.
static const uint codeWords[33] = {
    0u, 2u, 1u, 3u, 0u, 0u, 0u, 1056964608u, 0u, 0u, 0u, 1056964608u, 0u, 0u, 0u, 1056964608u, 1056964608u,
    1056964608u, 0u, 1056964608u, 0u, 1056964608u, 0u, 1056964608u, 1056964608u, 1056964608u, 1056964608u, 1056964608u,
    0u, 0u, 0u, 3212902400u, 3214868480u
};

float max3(float3 v) { return max(max(v.x, v.y), v.z); }
// dxc regroups plain products and sums. These two stay as they are written, at the same cost: what decides the steps'
// lengths keeps the program's own rounding, or the last bits add up from step to step.
float mulAsIs(float a, float b) { return mad(a, b, 0.0f); }
float addAsIs(float a, float b) { return mad(-a, -1.0f, b); }      // (dxc makes a plain sum of a factor of 1)

// Finite, so that a zero times it is zero.
float rcpFinite(float x) { return clamp(1.0f / x, -FLOAT_MAX, FLOAT_MAX); }
float dot3(float3 a, float3 b) { return mad(a.z, b.z, mad(a.x, b.x, a.y * b.y)); }
// A constant's row by a point: x first, as the console adds them.
float row3(float3 r, float3 p) { return mad(r.z, p.z, mad(r.y, p.y, r.x * p.x)); }
// The square of a distance of the planet's size, whose last bits move the end of a ray by a thousandth of its length:
// the programs with lights add up rounded products, the others fuse them, and so does this.
float farSquare(float3 v)
{
#if GATHER_LIGHTS
    return (v.z * v.z) + ((v.y * v.y) + (v.x * v.x));
#else
    return mad(v.z, v.z, mad(v.y, v.y, v.x * v.x));
#endif
}
// x^-1.5
float invPow15(float x) { return 1.0f / exp2(1.5f * log2(x)); }

float3 toShadow(float3 p) { return mad(S[2].xyz, p.z, mad(S[1].xyz, p.y, S[0].xyz * p.x)); }
float tapShadow(float3 uvz) { return shadowMap.SampleCmpLevelZero(sCmp, uvz.xy, uvz.z); }

#if GATHER_CLOUDS
// One cloud layer's density from its coverage c: rows r .. r + 4 of the medium. n1, n2, n3: the three noises, -1..1.
#define CLOUD_LAYER(r, c, best) \
    [branch] if (0.0f < (c)) \
    { \
        float4 prof = mad(M[r + 1] - M[r], saturate(mad(h01, M[r + 2].w, M[r + 2].z)), M[r]); \
        float d = mad(mad(M[r + 4].x, n1.y, M[r + 3].x * n1.x), prof.x, mad(M[r + 4].y, n2.y, M[r + 3].y * n2.x) * prof.y); \
        d = mad(M[r + 4].w - M[r + 3].w, (c), M[r + 3].w) + mad(mad(M[r + 4].z, n3.y, M[r + 3].z * n3.x), prof.z, d); \
        d = max(0.0f, mulAsIs(prof.w, saturate(M[r + 2].x * (c))) * d); \
        best = max(best, mad(M[149].w - M[149].z, saturate(mad(abs((c) - d), M[149].y, M[149].x)), M[149].z) * d); \
    }
// The same with two noises, for the march towards the light: row r + 6 scales it.
#define CLOUD_LAYER_LIT(r, c, best) \
    [branch] if (0.0f < (c)) \
    { \
        float s = saturate(mad(lh, M[r + 2].w, M[r + 2].z)); \
        float d = mad(mad(M[r + 4].y, n2.y, M[r + 3].y * n2.x), mad(M[r + 1].y - M[r].y, s, M[r].y), mad(M[r + 4].w - M[r + 3].w, (c), M[r + 3].w)); \
        d = (mad(M[r + 1].w - M[r].w, s, M[r].w) * saturate(M[r + 2].x * (c))) * mad(mad(M[r + 4].x, n1.y, M[r + 3].x * n1.x), mad(M[r + 1].x - M[r].x, s, M[r].x), d); \
        d = max(0.0f, d); \
        best = max(best, mad(M[149].w - M[149].z, saturate(mad(abs(mad(-d, M[r + 6].x, (c))), M[149].y, M[149].x)), M[149].z) * (M[r + 6].x * d)); \
    }

// Density of the layers at a point of the march towards the light, from fetches that are already under way.
float litDensity(float lh, float4 cov, float2 n1, float2 n2)
{
    float best = 0.0f;
    if (1.0f > lh && 0.0f < lh)
    {
        cov = saturate(32.0f * lh) * cov;
        n1 = mad(n1, 2.0f, -1.0f);
        n2 = mad(n2, 2.0f, -1.0f);
        CLOUD_LAYER_LIT(186, cov.x, best)
        CLOUD_LAYER_LIT(193, cov.y, best)
        CLOUD_LAYER_LIT(200, cov.z, best)
        CLOUD_LAYER_LIT(207, cov.w, best)
    }
    return saturate(best);
}

#endif

// ---- what all steps of a ray share
static float3 gRay, gRayS, gRayCs, gExposure, gSkyMap, gLutSun, gMaskedSun, gSunDir, gDetailA, gDetailB;
static float4 gSunLight, gIn, gOut;
static float2 gUv, gPlanet, gAmbientDepth, gClusterRange;
static uint2 gLowPx;
static float gRayLen, gJitter, gAcross, gAmbientStep, gRcpStepEnd, gRcpFogLod, gRcpRing, gSkyScale, gGroundLift, gHazeLimit, gRegionTop, gRcpRegion;
static float gMinus2Cos, gPhaseRay, gPhaseMie, gPhaseSky, gPhaseCloud, gLutRow, gSunFog, gCamWater, gClusterScale;
static bool gNoShadow;

// How far a step reaches and what it looked up at its place.
struct Step
{
    float t, dt, tNext, tLook, tp;
    float3 p;
    float radius, h01;
    // for the medium
    float3 vScat, vExt;
    float2 warpR;
    float warpAmount, farNext, gridZ, stepHint, froxelEnd;
    float4 cov;
    float2 warpC;
    uint clusterRow, lightWords;
    // for the light
    float3 vRay, vMie, vMulti, skyHigh, skyLow, volumeAmbient, cover, fogTint, cs;
    float ambientAt;
    float4 taps;
    float3 mid, sun;
    float2 range;
    float tinted, sunShare;
};

struct Medium
{
    float3 keep, loss, ext, extAir, extCloud;
    float density, forward, litShare, masked, cloud, stepNext, room;
    float3 share;
    bool dry, inWater, glows;
};

// The shadow map's cascades are boxes, and all a ray asks them about lies on it: where the ray goes into each box and
// where it comes out is worked out once (gIn, gOut), and a point's cascade is a comparison of distances.
void cascadesOfRay(bool first)
{
    float limit = 0.5f - (S[23].z + S[23].z);
    bool zEdge = asuint(S[28].y) != 0u;
    [unroll] for (uint i = 0u; i < 4u; i++)
    {
        float3 rcpAlong = 1.0f / (S[9u + i].xyz * gRayS);
        float side = i < 3u ? limit : 0.5f;
        float3 half3 = float3(side, side, zEdge ? 0.4f + side * 0.19999998f : 1e+30f);
        float3 centre = S[13u + i].xyz - float3(0.0f, 0.0f, 0.5f);
        float3 a = (-half3 - centre) * rcpAlong, b = (half3 - centre) * rcpAlong;
        float3 lo = min(a, b), hi = max(a, b);
        gIn[i] = max(max(lo.x, lo.y), lo.z);
        gOut[i] = min(min(hi.x, hi.y), hi.z);
    }
    if (!first)
    {
        gOut.x = -FLOAT_MAX;
    }
}

uint cascadeAt(float s)
{
    uint id = s > gIn.z && s < gOut.z ? 2u : 3u;
    id = s > gIn.y && s < gOut.y ? 1u : id;
    return s > gIn.x && s < gOut.x ? 0u : id;
}

// The point of the ray at distance s in the atlas; whether the cascade has an answer for it.
float3 atlasAt(uint id, float s)
{
    float3 q = mad(s, S[9u + id].xyz * gRayS, S[13u + id].xyz);
    return float3(0.5f + q.x, 0.25f * ((0.5f + float(id)) + q.y), q.z);
}
bool answers(uint id, float s, float z) { return 0.0f <= z && 1.0f >= z && (id < 3u || (s >= gIn.w && s <= gOut.w)); }

// Everything a step looks up by its place alone, in one burst: first what the step's own thickness needs, then the light.
void issue(out Step k, float t, float dt, float tEnd)
{
    k = (Step)0;
    // ---- the step's length, the point it looks the medium up at, and that point's height
    dt = min(dt, max(0.01f, tEnd - t));
    float tNext = dt + t;
    float tLook = mad(dt, gJitter, t);
    float tp = min(tLook, tEnd);
    float3 p = mad(tp, gRay, -C[12].xyz);
    float3 pr = float3(p.xy - gPlanet, M[145].z + p.z);
    float radius = sqrt(dot3(pr, pr));
    float h01 = saturate(((radius - M[145].z) - M[62].x) * M[62].z);
    float3 froxel = float3(gUv, sqrt(M[128].w * tp));
    k.t = t; k.dt = dt; k.tNext = tNext; k.tLook = tLook; k.tp = tp; k.p = p; k.radius = radius; k.h01 = h01;

    k.vScat = volumeScat.SampleLevel(sVolume, froxel, 0.0f).xyz;
    k.vExt = volumeExt.SampleLevel(sVolume, froxel, 0.0f).xyz;
#if GATHER_CLOUDS
    k.cov = coverage.SampleLevel(sCover, float3(mad(M[63].x, p.xy, 0.5f), h01), 0.0f);
    k.warpC = warpNoise.SampleLevel(sWarp, mad(M[164].z, p, M[126].xyz), 0.0f).xy;
#endif
    k.warpAmount = M[123].w * saturate(mad(tp, M[164].x, M[164].y));
    k.warpR = 0.5f.xx;
    WHERE(gRegionTop > p.z)
    {
        k.warpR = warpNoise.SampleLevel(sWarp, mad(M[165].z, p, M[127].xyz), 0.0f).xy;
    }
#if GATHER_LIGHTS
    k.clusterRow = uint(32.0f * saturate((tp - gClusterRange.x) * gClusterScale)) * 6u;
    k.lightWords = clusters.Load(int4(gLowPx, k.clusterRow + 5u, 0)).x;
#endif
    // What limits the next step.
    k.farNext = saturate(tNext * gRcpStepEnd);
    float logNext = M[154].w * log2(mad(M[154].z, tNext, 1.0f));
    float3 grid = float3(asuint(M[155].xyz));
    k.gridZ = min(grid.z - 1.0f, floor(grid.z * logNext));
    k.stepHint = stepLimit.SampleLevel(sLinear, float3(gUv, logNext), 0.0f).x;
    k.froxelEnd = froxelDepth.Load(int4(int2(min(grid.xy - 1.0f, floor(grid.xy * gUv))), int(k.gridZ), 0)).x;

    // ---- the light around the point: near the camera the volume's, further on the sky's, for a stretch a blend of both
#if !SHADOW_FIRST
    k.vRay = volumeRay.SampleLevel(sVolume, froxel, 0.0f).xyz;
    k.vMie = volumeMie.SampleLevel(sVolume, froxel, 0.0f).xyz;
    k.vMulti = volumeMulti.SampleLevel(sVolume, froxel, 0.0f).xyz;
#endif
    k.ambientAt = gAmbientDepth.x * log2(mad(gAmbientDepth.y, tLook, 1.0f));
    WHERE(1.0f > k.ambientAt)
    {
        k.volumeAmbient = ambientVolume.SampleLevel(sLinear, float3(gUv, max(0.0f, k.ambientAt - gAmbientStep)), 0.0f).xyz;
    }
    WHERE(0.95f < k.ambientAt)
    {
        float3 skyAt3 = float3(mad(gSkyMap.z * tp, gRay.xy, gSkyMap.xy), 0.0f);
        k.skyHigh = skyLightHigh.SampleLevel(sLinear, skyAt3, 0.0f).xyz;
        k.skyLow = skyLightLow.SampleLevel(sLinear, skyAt3, 0.0f).xyz;
    }
    k.cs = mad(tp, gRayCs, float3(S[33].w, S[34].w, S[35].w));
#if !SHADOW_FIRST
    k.cover = cloudShadow.SampleLevel(sLinear, k.cs.xy, 1.0f).xyz;
#endif
    k.fogTint = fogColour.SampleLevel(sMap, mad(M[139].zw, p.xy, M[139].xy), max(0.0f, M[148].w + (1.0f + log2(p.z * gRcpFogLod)))).xyz;

    // ---- the sun's shadow: up to eight taps, evenly between the step's ends.
    // sunShare: 1 / taps; -1: no answer, the lit share stands for it; -2: too far away (nothing in the clouds' way).
    k.range = float2(-FLOAT_MAX, FLOAT_MAX);
    k.tinted = FLOAT_MAX;
    k.sunShare = -2.0f;
    [branch] if (!gNoShadow && M[160].z > tLook)
    {
        float taps = clamp(round(mad(mad(-gAcross, M[178].y - 2.0f, -1.0f), saturate(0.071428575f * (t - 16.0f)), mad(gAcross, M[178].y - 2.0f, 2.0f))), 1.0f, 64.0f);
        uint id = cascadeAt(tp);
        float3 mid = atlasAt(id, tp);
        k.mid = mid;
        k.tinted = shadowDepth2.SampleLevel(sShadow, mid.xy, 0.0f).x;
        [branch] if (1.0f < taps)
        {
            float rcpTaps = 1.0f / taps;
            float gap = rcpTaps * dt;
            float s = mad(gJitter, gap, t), last = mad(taps - 1.0f, gap, s);
            uint idA = cascadeAt(s), idB = cascadeAt(last);
            float3 a = atlasAt(idA, s), b = atlasAt(idB, last);
            k.taps.x = tapShadow(a);
            k.taps.y = tapShadow(b);
            k.sunShare = answers(idA, s, a.z) ? rcpTaps : -1.0f;
            float inner = taps - 1.0f;
            [branch] if (1.0f < inner)
            {
                bool same = idA == idB;
                float3 along = (S[9u + idA].xyz * gRayS) * (gap * float3(1.0f, 0.25f, 1.0f));
                [loop] for (float i = 1.0f; i < inner; i += TAPS_AT_ONCE)
                {
                    float4 lit = 0.0f.xxxx;
                    [unroll] for (uint j = 0u; j < TAPS_AT_ONCE; j++)
                    {
                        float n = i + float(j);
                        float3 at = mad(n, along, a);
                        [branch] if (!same)
                        {
                            float sn = mad(n, gap, s);
                            at = atlasAt(cascadeAt(sn), sn);
                        }
                        lit[j] = tapShadow(at);
                    }
                    k.taps.z += lit.x + ((i + 1.0f < inner ? lit.y : 0.0f) + ((i + 2.0f < inner ? lit.z : 0.0f) + (i + 3.0f < inner ? lit.w : 0.0f)));
                }
            }
        }
        else
        {
            k.range = shadowRange.SampleLevel(sShadow, mid.xy, 0.0f).xy;
            k.taps.x = tapShadow(mid);
            k.sunShare = answers(id, tp, mid.z) ? 1.0f : -1.0f;
        }
    }
}

#if GATHER_CLOUDS
// What the layers between a cloud and the sun let pass: four to eight points, further apart the further they are.
// All their fetches go out together; the points behind the one that lets nothing pass do not count.
float3 towardsSun(Step k, float3 before)
{
    int count = int(clamp((8.0f * saturate(mad(-0.0002f, k.tLook, 1.0f))) * sqrt(max3(before)), 4.0f, 8.0f));
    float rcpCount = 1.0f / float(count);
    float way[8], lh[8];
    float4 cov[8];
    float2 a1[8], a2[8];
    [unroll] for (int j = 0; j < 8; j++)
    {
        float x = (float(j) + 0.5f) * rcpCount;
        way[j] = 500.0f * (x * x);
        lh[j] = 0.0f; cov[j] = 0.0f.xxxx; a1[j] = 0.0f.xx; a2[j] = 0.0f.xx;
    }
    float3 through = 1.0f.xxx;
    // What is left counts from a hundredth on: behind that nothing changes any more.
#define DARK(v) (0.01f >= max3(v) || 0.0f == min(min(v.x, v.y), v.z))
    [unroll] for (int b = 0; b < 8; b += 4)
    {
        [branch] if (b < count && !DARK(through))
        {
            [unroll] for (int i = b; i < b + 4; i++)
            {
                float3 a = mad(M[74].xyz, way[i], k.p);
                float3 ar = float3(a.xy - gPlanet, M[145].z + a.z);
                lh[i] = saturate(((sqrt(dot3(ar, ar)) - M[145].z) - M[62].x) * M[62].z);
                cov[i] = coverage.SampleLevel(sCover, float3(mad(M[63].x, a.xy, 0.5f), lh[i]), 0.0f);
                a1[i] = warpNoise.SampleLevel(sNoise, mad(M[150].x, a, M[123].xyz), 2.0f).xy;
                a2[i] = warpNoise.SampleLevel(sNoise, mad(M[150].y, a, M[124].xyz), 2.0f).xy;
            }
            [unroll] for (int j = b; j < b + 4; j++)
            {
                float gap = way[j] - (j == 0 ? 0.0f : way[max(j, 1) - 1]);
                [branch] if (j < count && !DARK(through))
                {
                    through *= exp2((-1.442695f * gap) * (M[59].xyz * litDensity(lh[j], cov[j], a1[j], a2[j])));
                }
            }
        }
    }
    return through;
}
#endif

// How thick the air is at the point.
float airDensity(Step k)
{
    float far = saturate(A[14].x * k.tp);
    float bend = A[11].w * (A[11].z - far);
    float eased = A[11].z > far ? ((A[11].z * far) * rcpFinite(bend + far)) : mad((1.0f - A[11].z) * (far - 1.0f), 1.0f / ((1.000001f - far) - bend), 1.0f);
    return (0.0001f * mad(A[11].y - 1.0f, saturate(eased), 1.0f)) * mad(A[12].y - A[12].x, saturate(mad(k.radius, A[14].y, A[14].z)), A[12].x);
}

// The kinds of medium at the point, summed: what they take from the ray, and the weights of their light.
void medium(inout Step k, out Medium m, inout float budget)
{
    m = (Medium)0;
    float3 p = k.p;
    float h01 = k.h01, t = k.t, tp = k.tp;

    // ---- what depends on the first burst: the clouds' noise, the mist's floor
#if GATHER_CLOUDS
    float2 n1 = 0.5f.xx, n2 = 0.5f.xx, n3 = 0.5f.xx;
    float4 cov = k.cov;
    cov = M[178].x > h01 && 0.0f < h01 ? cov : 0.0f.xxxx;
    bool covered = 0.0f < cov.w || 0.0f < cov.z || 0.0f < cov.x || 0.0f < cov.y;
    cov *= saturate(32.0f * h01);
    [branch] if (covered)
    {
        float fromCam = k.tp * gRayLen;
        float push = mad(M[163].z, cov.z, mad(M[163].w, cov.w, mad(M[163].x, cov.x, M[163].y * cov.y)));
        push = mulAsIs(mulAsIs(push, rcpFinite(addAsIs(addAsIs(cov.x, cov.y), addAsIs(cov.z, cov.w)))), saturate(mad(fromCam, M[164].x, M[164].y)));
        float3 q = p + ((k.warpC - 0.5f) * push).xyx;
        n2 = warpNoise.SampleLevel(sNoise, mad(M[150].y, q, M[124].xyz), 0.0f).xy;
        n1 = warpNoise.SampleLevel(sNoise, mad(M[150].x, q, M[123].xyz), 0.0f).xy;
        [branch] if (fromCam < abs(M[128].y))
        {
            n3 = warpNoise.SampleLevel(sNoise, mad(M[150].z, q, M[125].xyz), 0.0f).xy;
        }
    }
#endif
    float3 floorAt = float3(0.0f, -FLOAT_MAX, 0.0f);
    float lifted = p.z;
    bool inRegion = gRegionTop > p.z;
    [branch] if (inRegion)
    {
        float2 warpR = (k.warpR - 0.5f) * k.warpAmount;
        lifted = warpR.x + p.z;
        floorAt = heightMap.SampleLevel(sMap, float2(mad(M[33].x, warpR.x + p.x, M[34].x), mad(warpR.y + p.y, -M[33].y, 1.0f - M[34].y)), 0.0f).xyz;
    }

#if SHADOW_FIRST
    // ---- the shadow, added up
    float3 sun = (k.sunShare < -1.0f ? 1.0f : 0.0f).xxx;
    [branch] if (0.0f < k.sunShare)
    {
        float lit = ((k.taps.x + k.taps.z) + k.taps.y) * k.sunShare;
        lit = k.mid.z >= k.range.x ? lit : 1.0f;
        sun = (k.mid.z <= k.range.y ? lit : 0.0f).xxx;
        [branch] if (k.tinted < k.mid.z)
        {
            sun *= shadowColour.SampleLevel(sLinear, k.mid.xy, 0.0f).xyz;
        }
    }

    k.sun = sun;
    // The air's own light is the sun's: where the shadow lets nothing of it through, nothing of this counts.
    [branch] if (!(0.0f < k.sunShare && 0.0f == sun.x && 0.0f == sun.y && 0.0f == sun.z && 1.0f == M[160].w))
    {
        float3 froxel = float3(gUv, sqrt(M[128].w * k.tp));
        k.vRay = volumeRay.SampleLevel(sVolume, froxel, 0.0f).xyz;
        k.vMie = volumeMie.SampleLevel(sVolume, froxel, 0.0f).xyz;
        k.vMulti = volumeMulti.SampleLevel(sVolume, froxel, 0.0f).xyz;
        k.cover = cloudShadow.SampleLevel(sLinear, k.cs.xy, 1.0f).xyz;
    }
#endif
    // ---- the next step's length as far as it does not depend on what the ray still lets pass:
    // short near the camera and where the medium is thick, never past the froxel
    m.stepNext = k.dt;
    m.room = FLOAT_MAX;
    [branch] if (1.0f > k.farNext)
    {
        float grown = mad(saturate(M[154].y * (exp2(M[154].x * k.tNext) - 1.0f)), mad(mad(k.farNext, M[153].y - 1.0f, 1.0f), M[153].x, -0.1f), 0.1f);
        float used = saturate(mad(-saturate(1.0f - budget), k.farNext, k.stepHint));
        m.stepNext = mad(M[153].z - 1.0f, used, 1.0f) * grown;
        m.room = k.froxelEnd - max(0.0f, mad(exp2(M[155].w * mulAsIs(M[156].z, k.gridZ)) - 1.0f, -M[157].x, k.tNext));
        budget = max(0.0f, budget - used);
    }

#if GATHER_LIGHTS
    // ---- the lights of the point's cluster. kept: what they leave of the medium; add...: what they put in its place.
    float kept = 1.0f, masked = 0.0f;
    float3 addExt = 0.0f.xxx, addLoss = 0.0f.xxx;
    float addTotal = 0.0f, addLit = 0.0f, addForward = 0.0f, addScale = 0.0f;
    float2 addShare = 0.0f.xx, addDetail = 0.0f.xx;
    uint words = WaveActiveBitOr(k.lightWords);
    [branch] if (words != 0u)
    {
        float3 pc = C[12].xyz + p;
        uint word = firstbitlow(words), lastWord = firstbithigh(words);
        uint ahead = clusters.Load(int4(gLowPx, k.clusterRow + word, 0)).x;
        [loop] for (; word <= lastWord; word++)
        {
            uint bits = ahead;
            [branch] if (word < lastWord)
            {
                ahead = clusters.Load(int4(gLowPx, k.clusterRow + word + 1u, 0)).x;    // under way during this word's lights
            }
            bits = WaveActiveBitOr(bits);
            [loop] while (bits != 0u)
            {
                uint light = firstbitlow(bits) + (word << 5u);
                bits &= bits - 1u;
                // The light's box: into its own axes, then the falloff along each of them (or by distance).
                uint row = light * 9u;
                float4 r7 = G[row + 7u], r8 = G[row + 8u], r9 = G[row + 9u], r10 = G[row + 10u];
                uint4 r2 = asuint(G[row + 2u]), r3 = asuint(G[row + 3u]), r4 = asuint(G[row + 4u]);
                uint r5w = asuint(G[row + 5u].w), level = asuint(G[row + 6u].w);
                float3 colour = lightColours.Load(light * 2u).xyz;
                float3 glow = lightColours.Load(light * 2u + 1u).xyz;
                float3 own3 = pc - asfloat(r2.xyz);
                own3 = float3(mad(r9.x, own3.z, mad(r8.x, own3.y, r7.x * own3.x)), mad(r9.y, own3.z, mad(r8.y, own3.y, r7.y * own3.x)),
                    mad(r9.z, own3.z, mad(r8.z, own3.y, r7.z * own3.x)));
                float slant = abs(r10.z) > 0.0f ? r10.z : 0.0001f;
                float half1 = mad(-r10.z, own3.y, mad(r10.y, own3.z, 1.0f));
                own3.y = (sqrt(mad(slant, 4.0f * own3.y, half1 * half1)) - half1) * (1.0f / (slant + slant));
                own3.z *= rcpFinite(mad(own3.y, r10.z, 1.0f));
                own3.x *= rcpFinite(mad(r10.x, own3.z, mad(own3.y, r10.w, 1.0f)));
                float3 away = (r3.w & 4u) == 0u ? sqrt(mad(own3.x, own3.x, mad(own3.z, own3.z, own3.y * own3.y))).xxx : abs(own3);
                float3 power = f16tof32(uint3(r2.w >> 16u, r2.w, r3.w >> 16u));
                float3 near3 = saturate(mad(float3(r7.w, r8.w, r9.w), -away, float3(r7.w, r8.w, r9.w)));
                near3 = saturate(exp2(power * max(log2(near3), -FLOAT_MAX * 1e-8f)));
                float amount = float(level & 255u) * mulAsIs(mulAsIs(0.003921569f * near3.x, near3.y), near3.z);
                float2 rough = f16tof32(uint2(r3.y, r3.y >> 16u));
                float grain = amount;
                [branch] if (!(10000.0f <= rough.y || 0.0f == rough.x))
                {
                    grain = cellNoise.SampleLevel(sNoise, float3(mad(f16tof32(r4.x >> 16u), own3.x, f16tof32(r4.x)),
                        mad(f16tof32(r4.w >> 16u), own3.y, f16tof32(r4.y >> 16u)), mad(f16tof32(r4.w), own3.z, f16tof32(r4.y))), 0.0f).x;
                    grain = saturate(mad(grain, rough.y, rough.x));
                    grain = saturate(min(1.0f / abs(grain), FLOAT_MAX) * ((amount - 1.0f) + grain));
                }

                // A record of a mode other than 0 takes the place of what was there by its amount, one of mode 0 adds.
                bool replaces = (r3.w & 3u) != 0u;
                float left = replaces ? 1.0f - amount : 1.0f;
                colour *= grain;
                float most = max3(colour);
                float scale = replaces ? amount : 1.0f;
                grain *= scale;
                kept *= left;
                addExt = mad(addExt, left, colour * scale);
                addLoss = mad(addLoss, left, glow * grain);
                most *= scale;
                addTotal = mad(addTotal, left, most);
                addLit = mad(addLit, left, f16tof32(r3.x) * most);
                addForward = mad(addForward, left, f16tof32(r3.z >> 16u) * most);
                addShare = mad(addShare, left, (0.003921569f * float2(r3.z & 255u, (r3.z >> 8u) & 255u)) * most);
                addDetail = mad(addDetail, left, f16tof32(uint2(r5w >> 16u, r5w)) * most);
                addScale = mad(addScale, left, f16tof32(r4.z) * most);
                float to = 0.032258064f * float((r3.w >> 3u) & 31u);
                masked = mad(mad(0.032258064f * float((r3.w >> 8u) & 31u), masked - to, to - masked), amount, masked);
            }
        }
    }
    m.masked = masked;
#endif

    // ---- the kinds of medium at the point, summed: ext (what lights up), loss (what dims), and weights by density
    float density = airDensity(k);
    m.density = density;
    float3 extAir = density * k.vExt;
    float3 loss = density * k.vScat;
    float airMax = max3(extAir);
    float3 ext = 0.0f.xxx;
    float3 share = 0.0f.xxx;            // of the phase table: amount, row; of the sun-facing table
    float2 detail = 0.0f.xx;
    float body = 0.0f;
    m.dry = true;
#if GATHER_CLOUDS
    float cloud = 0.0f;
    [branch] if (covered)
    {
        n1 = mad(n1, 2.0f, -1.0f);
        n2 = mad(n2, 2.0f, -1.0f);
        n3 = mad(n3, 2.0f, -1.0f);
        CLOUD_LAYER(186, cov.x, cloud)
        CLOUD_LAYER(193, cov.y, cloud)
        CLOUD_LAYER(200, cov.z, cloud)
        CLOUD_LAYER(207, cov.w, cloud)
        cloud = saturate(cloud);
    }
    float cloudMax = cloud * max3(M[53].xyz);
    loss = mad(M[59].xyz, cloud, loss);
    share = M[41].xyz * cloudMax;
    float3 extCloud = M[53].xyz * cloud;
#endif
    if (inRegion)
    {
        m.dry = !(p.z < (floorAt.y - M[179].x));
        m.inWater = gCamWater < t && lifted < floorAt.y && 0.0f < floorAt.y;
        float fill = max(0.0f, saturate((floorAt.x - lifted) * gRcpRegion) * floorAt.z);
        float most = max3(M[51].xyz) * fill;
        ext = M[51].xyz * fill;
        loss = mad(M[57].xyz, fill, loss);
        share = mad(M[39].xyz, most, share);
        detail = M[45].xy * most;
        body = most;
    }
    float total = body + airMax;
#if GATHER_CLOUDS
    total = body + (cloudMax + airMax);
#endif
    float forward = mad(M[72].y, body, M[72].x * airMax);
    float detailScale = M[32].w * body;
    m.litShare = 1.0f;
#if GATHER_LIGHTS
    addLit = mad(total, kept, addLit);
    total = mad(total, kept, addTotal);
    ext = mad(ext, kept, addExt);
    loss = mad(loss, kept, addLoss);
    extAir *= kept;
#if GATHER_CLOUDS
    extCloud *= kept;
#endif
    forward = mad(forward, kept, addForward);
    share = mad(share, kept, float3(addShare, 0.0f));
    detail = mad(detail, kept, addDetail);
    detailScale = mad(detailScale, kept, addScale);
    m.litShare = 0.0f < total ? addLit / total : 1.0f;
#endif
    // Air alone gives light by itself: all that comes now is about the mist, the clouds and the lights' own medium.
    m.glows = ext.x != 0.0f || ext.y != 0.0f || ext.z != 0.0f;
#if GATHER_CLOUDS
    m.glows = m.glows || 0.0f < cloud;
#endif
    [branch] if (m.glows)
    {
        // ---- shares of the whole
        float rcpTotal = 0.0f < total ? 1.0f / total : 1.0f;
        share *= rcpTotal;
        detail *= rcpTotal;
        detailScale *= rcpTotal;
        forward *= rcpTotal;

        // ---- the detail noise wears the medium down
        float worn = saturate(mad(M[31].x, t, M[31].y));
        [branch] if (1.0f > worn && abs(detail.x) > 0.0f && abs(detail.y) > 0.0f)
        {
            float3 at3 = float3(M[30].z * p.xy, M[30].w * p.z);
            float3 wind = M[32].xyz * detailScale;
            float noiseA = cellNoise.SampleLevel(sNoise, mad(gDetailA, detailScale, mad(at3, 4.0f, -(M[31].w * wind))), 0.0f).x;
            float noiseB = cellNoise.SampleLevel(sNoise, mad(gDetailB, detailScale, mad(at3, 4.0f, -((M[31].w - 1.0f) * wind))), 0.0f).x;
            float wear = saturate(mad(M[31].w, noiseB - noiseA, noiseA - detail.x) * (1.0f / detail.y));
            float slope = mad(-2.0f, wear, 3.0f);
            wear *= wear;
            wear = mad(mad(-wear, slope, 1.0f), worn, wear * slope);
            loss *= wear;
            ext *= wear;
        }
    }
    m.loss = loss;
    m.ext = ext;
    m.extAir = extAir;
    m.share = share;
    m.forward = forward;
#if GATHER_CLOUDS
    m.extCloud = extCloud;
    m.cloud = cloud;
#endif
    m.keep = exp2((-1.442695f * k.dt) * loss);
}

// What the mist's and the clouds' light needs of the air's.
struct Air
{
    float3 source, sun, sunHere, around, aroundLit, fog;
    float aroundLen, shadeCs, open, csEdge, direct, under;
};

// The light the air alone sends along the ray.
Air airLight(Step k, Medium m)
{
    float3 p = k.p;

#if SHADOW_FIRST
    float3 sun = k.sun;
#else
    // ---- the shadow, added up
    float3 sun = (k.sunShare < -1.0f ? 1.0f : 0.0f).xxx;
    [branch] if (0.0f < k.sunShare)
    {
        float lit = ((k.taps.x + k.taps.z) + k.taps.y) * k.sunShare;
        lit = k.mid.z >= k.range.x ? lit : 1.0f;
        sun = (k.mid.z <= k.range.y ? lit : 0.0f).xxx;
        [branch] if (k.tinted < k.mid.z)
        {
            sun *= shadowColour.SampleLevel(sLinear, k.mid.xy, 0.0f).xyz;
        }
    }
#endif

    // ---- what of the sky's light the air scatters into the ray. Over the horizon the sun is up; under it, by how far.
    float sunUp = 1.0f;
    float3 km = float3(0.001f * p.xy, mad(0.001f, p.z, A[2].x));
    float mu = dot3(M[73].xyz, km);
    [branch] if (!(0.0f < mu))
    {
        float rk = sqrt(dot3(km, km));
        float lift = 0.05f + A[2].x >= rk ? (A[2].x + max(rk - A[2].x, gGroundLift)) * (1.0f / rk) : 1.0f;
        km *= lift;
        float3 off = mad(-(mu * lift), M[73].xyz, km);
        sunUp = saturate((1.0f - A[2].x) + sqrt(dot3(off, off)));
    }
    float3 haze = (M[162].xyz * mad(mad(k.vMie, gPhaseMie, k.vRay * gPhaseRay), sunUp, k.vMulti)) * m.density;

    // ---- the clouds' shadow at the point
    float csEdge = max(abs(mad(k.cs.x, 2.0f, -1.0f)), abs(mad(k.cs.y, 2.0f, -1.0f)));
    float3 cover = csEdge <= 1.0f ? k.cover : 0.0f.xxx;
    csEdge = csEdge <= 1.0f ? saturate(10.0f * (csEdge - 0.9f)) : 1.0f;
    float shadeCs = M[68].y + exp2(-1.442695f * min(cover.z, max(0.0f, mad(cover.y, k.cs.z, -cover.x))));
    float open = saturate(shadeCs);
    float direct = mad(M[68].z - open, csEdge, open);

    float fallback = saturate(mad(k.t, M[185].z, M[185].w)) * m.litShare;
    float3 sunHere = mad(M[160].w, (k.sunShare < 0.0f ? (gNoShadow ? fallback : m.litShare).xxx : sun) - fallback, fallback);
    float under = m.dry ? 1.0f : 0.0f;

    // ---- the light around the point: the sky's, and near the camera the volume's
    float3 around = 0.0f.xxx;
    if (0.95f < k.ambientAt)
    {
        around = mad(gSkyScale * (k.skyHigh - k.skyLow), saturate(M[134].w * p.z), gSkyScale * k.skyLow);
    }
    float aroundLen = sqrt(dot3(around, around));
    if (1.0f > k.ambientAt)
    {
        float3 volumeAmbient = max(0.0f.xxx, 0.88622755f * k.volumeAmbient);
        around = mad(mad(-gExposure.x, volumeAmbient, around), saturate(19.999996f * (k.ambientAt - 0.95f)), gExposure.x * volumeAmbient);
    }
    float3 aroundLit = (around * m.litShare) * (M[161].z * under);

    // ---- the fog's own colour: by place, height and distance
    float fogAmount = exp2(M[137].w * max(log2(saturate(1.0f - mad(M[137].z, p.z, M[137].y))), -FLOAT_MAX * 1e-8f));
    fogAmount *= mad(M[140].w - M[140].z, saturate(mad(k.tp * gRayLen, M[140].x, M[140].y)), M[140].z);
    if (M[141].z != -1.0f)
    {
        float2 ring = p.xy - M[141].xy;
        float in01 = saturate(mad(M[141].z, sqrt(mad(ring.x, ring.x, ring.y * ring.y)), -M[141].w) * gRcpRing);
        fogAmount *= mad(in01 * in01, mad(-2.0f, in01, 3.0f), 0.0001f);
    }
    float3 fog = mad(M[136].xyz, k.fogTint, M[180].yzw) * fogAmount;
    float3 hazeHere = min(max((haze * sunHere) * saturate(1.3333334f * (direct - 0.25f)), min(gHazeLimit, 0.0f)), max(gHazeLimit, 0.0f));
    if (gNoShadow)
    {
        fog *= m.litShare;
        hazeHere *= m.litShare;
    }
    float3 source = mad(hazeHere, under, mad(fog, under, M[162].w * aroundLit) * m.extAir);
    Air o;
    o.source = source; o.sun = sun; o.sunHere = sunHere; o.around = around; o.aroundLit = aroundLit; o.fog = fog;
    o.aroundLen = aroundLen; o.shadeCs = shadeCs; o.open = open; o.csEdge = csEdge; o.direct = direct; o.under = under;
    return o;
}

// The light the point sends along the ray. before: what the ray still let pass in front of the step.
float3 wholeLight(Step k, Medium m, Air o, float3 before, out float3 extAll)
{
    float3 p = k.p, source = o.source, sun = o.sun, sunHere = o.sunHere, aroundLit = o.aroundLit, fog = o.fog;
    float aroundLen = o.aroundLen, shadeCs = o.shadeCs, open = o.open, csEdge = o.csEdge, direct = o.direct, under = o.under;
    extAll = m.extAir;

    // ---- the light the mist and the clouds send on
    [branch] if (m.glows)
    {
        float3 lut = phaseLut.SampleLevel(sLinear, float2(0.3125f * m.share.y, gLutRow), 0.0f).xyz;
        float3 tint = sunTint.SampleLevel(sLinear, sqrt(sqrt(0.000125f * p.z)), 0.0f).xyz;
#if GATHER_CLOUDS
        float3 cloudAround = cloudAmbient.SampleLevel(sCover, float3(mad(M[63].x, p.xy, 0.5f), k.h01), 0.0f).xyz;
        float3 through = 0.0f.xxx;
        [branch] if (0.0f < m.cloud)
        {
            through = towardsSun(k, before);
        }
#endif
        [branch] if (!(0.95f < k.ambientAt))
        {
            float3 skyAt3 = float3(mad(gSkyMap.z * k.tp, gRay.xy, gSkyMap.xy), 0.0f);
            float3 skyHigh = skyLightHigh.SampleLevel(sLinear, skyAt3, 0.0f).xyz;
            float3 skyLow = skyLightLow.SampleLevel(sLinear, skyAt3, 0.0f).xyz;
            float3 around = mad(gSkyScale * (skyHigh - skyLow), saturate(M[134].w * p.z), gSkyScale * skyLow);
            aroundLen = sqrt(dot3(around, around));
        }
        float facing = saturate((direct - 0.5f) * 2.0f);
        float g = saturate(-2.0f * mad(M[148].z, max3(m.ext), -1.0f)) * m.forward;
        float lobe = rsqrt(mad(gMinus2Cos, g, mad(g, g, 1.0f)));
        lobe = 0.07957747f * (mad(-g, g, 1.0f) * ((lobe * lobe) * lobe));
        float3 phase = lut * max(0.0f, m.share.x);
        if (0.0f < m.share.z)
        {
            phase = mad(gLutSun * m.share.z, saturate(1.25f * k.h01), phase);
        }

        float3 sunColour = M[69].xyz * tint;
        float3 skySun = gSunLight.xyz * (((under * gPhaseSky) * sunHere) * (aroundLen * m.litShare));
#if GATHER_LIGHTS
        float3 maskTint = mad(gMaskedSun, m.masked, 1.0f);
        sunColour *= maskTint;
        skySun *= maskTint;
#endif
        float3 lightHere = mad(gSunFog * ((sunHere * direct) * sunColour), mad(facing, phase, lobe), fog);
        source = mad(mad(lightHere, under, aroundLit + skySun * mad(0.5f, 1.0f - direct, direct)), m.ext, source);
#if GATHER_CLOUDS
        extAll += m.extCloud;
        if (0.0f < m.cloud)
        {
            // What the cloud sends on is lit * through + a rest: through is what the layers towards the sun let pass.
            // The clouds see the sun without the share of the lights' masks where it has no shadow map.
            float3 sunCloud = k.sunShare == -1.0f ? m.litShare.xxx : sun;
            float dense = max3(m.extCloud);
            float3 lights = saturate(mad(dense, M[130].xyz, M[131].xyz));
            float clear = saturate(1.1111112f * ((open - 0.1f) + (saturate(1.0f - shadeCs) * csEdge)));
            float3 around3 = lights.z * (gExposure.z * cloudAround);
            skySun *= 0.5f;
            float3 lit3 = mad((gSunLight.w * sunColour) * (mad(0.31830987f, lights.y, lights.x * gPhaseCloud) + facing * phase), clear * sunCloud,
                mad(0.25f * around3, mad(abs(M[69].w), mad(clear, sunCloud, -1.0f), 1.0f), skySun)) * m.extCloud;
            source = mad(mad(0.75f, around3, skySun), m.extCloud, source);
            source = mad(lit3, saturate(1.010101f * (through - 0.01f)), source);
        }
#endif
        extAll += m.ext;
    }
    return source;
}

uint tableSlot(uint entry) { return min(slotTables.Load(((ud[1].y >> 5u) + entry) << 2u) & 0x0fffffffu, 999999u); }

[WaveSize(32)]
[numthreads(8, 4, 1)]
void main(uint3 gid : SV_GroupID, uint3 tid : SV_GroupThreadID)
{
    uint biases = ud[2].x;
    uint sceneAt = (biases & 3u) << 2u;
    uint skyAt = biases & 12u;
    uint expAt = (biases >> 2u) & 12u;
    uint lightAt = (biases >> 4u) & 12u;
    uint camAt = (biases >> (6u + 2u * GATHER_LIGHTS)) & 12u;
    uint sunAt = (biases >> (8u - 2u * GATHER_LIGHTS)) & 12u;

    // ---- what is the same for the whole group, in one burst, and one copy of it for the wave
    uint tile = asuint(tileList.Load(min(asuint(M[151].x) * asuint(M[151].y) * uint(GATHER_CLASS) + (gid.x + ud[1].w), 0x7ffffffu)).x);
    float4 cam0 = camBuf.Load<float4>(camAt);
    float4 cam16 = camBuf.Load<float4>(camAt + 16u);
    float4 cam32 = camBuf.Load<float4>(camAt + 32u);
    float4 cam48 = camBuf.Load<float4>(camAt + 48u);
    float2 cam68 = camBuf.Load<float2>(camAt + 68u);
    gExposure = expBuf.Load<float3>(expAt);
    uint2 maskSize = sceneBuf.Load2(sceneAt + 900u);
    gHazeLimit = sceneBuf.Load<float>(sceneAt + 1224u);
    uint cascadeMode = sceneBuf.Load(sceneAt + 1324u);
    gRegionTop = sceneBuf.Load<float>(sceneAt + 1756u);
    float sliceRcp = skyBuf.Load<float>(skyAt + 576u);
    float4 sliceScale = skyBuf.Load<float4>(skyAt + 592u);      // .zw: the planet's centre
    uint ambientSlices = skyBuf.Load(skyAt + 1012u);
    gAmbientDepth = skyBuf.Load<float2>(skyAt + 1024u);
    gSkyMap = skyBuf.Load<float3>(skyAt + 1996u);
    gSunLight = lightBuf.Load<float4>(lightAt + 144u);
    gSunFog = lightBuf.Load<float>(lightAt + 240u);
    gSunDir = sunBuf.Load<float3>(sunAt + 272u);
#if GATHER_LIGHTS
    gMaskedSun = sunBuf.Load<float3>(sunAt + 328u);
    gClusterRange = G[1].xy;
#endif
    float2 lowRes = G[0].zw;

    // ---- the tile, its pixel and the ray
    tile = WaveReadLaneFirst(tile);
    uint2 tileAt = uint2((tile << 3u) & 2040u, ((tile >> 8u) & 255u) << 2u);
    uint2 px = tileAt + tid.xy;
    uint2 cell = (px * 43691u) >> 17u;          // px / 3
    uint2 at = cell * 3u;
    float2 own = tileDepth.Load(int3(px, 0)).xy;
    float d0 = tileDepth.Load(int3(at, 0)).y;
    float d1 = tileDepth.Load(int3(at + uint2(1u, 0u), 0)).y;
    float d2 = tileDepth.Load(int3(at + uint2(2u, 0u), 0)).y;
    float d3 = tileDepth.Load(int3(at + uint2(0u, 1u), 0)).y;
    float d4 = tileDepth.Load(int3(at + uint2(1u, 1u), 0)).y;
    float d5 = tileDepth.Load(int3(at + uint2(2u, 1u), 0)).y;
    float d6 = tileDepth.Load(int3(at + uint2(0u, 2u), 0)).y;
    float d7 = tileDepth.Load(int3(at + uint2(1u, 2u), 0)).y;
    float d8 = tileDepth.Load(int3(at + uint2(2u, 2u), 0)).y;
    cam0 = WaveReadLaneFirst(cam0);
    cam16 = WaveReadLaneFirst(cam16);
    cam32 = WaveReadLaneFirst(cam32);
    cam48 = WaveReadLaneFirst(cam48);
    cam68 = WaveReadLaneFirst(cam68);
    gExposure = WaveReadLaneFirst(gExposure);
    maskSize = WaveReadLaneFirst(maskSize);
    sliceRcp = rcpFinite(WaveReadLaneFirst(sliceRcp));
    sliceScale = WaveReadLaneFirst(sliceScale);
    gPlanet = sliceScale.zw;
    float depth = own.y;
    // The farthest pixel of a 3x3 cell writes the cell's slices.
    bool writesSlices = depth == max(max(max(max(max(max(max(max(max(0.0f, d0), d1), d2), d3), d4), d5), d6), d7), d8);

    uint kind = uint(own.x);
    uint2 full = px << 1u;
    full.x |= (kind == 1u || kind == 2u) ? 1u : 0u;
    full.y |= (kind == 2u || kind == 3u) ? 1u : 0u;
    gUv = M[27].xy * (0.5f + float2(full));

    float2 ndc = float2(mad(gUv.x, 2.0f, -1.0f), mad(gUv.y, -2.0f, 1.0f));
    gRay = float3(mad(cam16.x, ndc.x, mad(ndc.y, cam16.y, cam16.z)), mad(cam16.w, ndc.x, mad(ndc.y, cam32.x, cam32.y)),
        mad(cam32.z, ndc.x, mad(ndc.y, cam32.w, cam48.x)));
    gCamWater = cam48.z;           // +56

    uint2 maskPx = uint2(cam68 * gUv);
    gLowPx = uint2(lowRes * gUv);
    uint maskBits = tileMask.Load(int3(min(maskSize.x - 1u, maskPx.x), min(maskSize.y - 1u, maskPx.y >> 4u), 0)).x;
    gJitter = blueNoise.Load(int4(full & 63u, 0, 0)).x;
    float nearLimit = nearDepth.Load(int3(gLowPx, 0)).x;
#if GATHER_LIGHTS
    float rangeFar = rayRange.Load(int3(gLowPx, 0)).y;
#endif
    // The half-resolution pixel's depth; NO_HALF: it has none, HALF_DONE: the ray has passed it.
    static const uint NO_HALF = 0xbf800000u, HALF_DONE = 0xc0000000u;
    float halfT = asfloat(NO_HALF);
    if ((asuint(M[150].w) & 512u) != 0u)
    {
        halfT = halfDepth.Load(int3(px, 0)).x;
        halfT = asuint(halfT) != 0xffffffffu ? halfT : asfloat(NO_HALF);
    }

    float t = 0.0f;
    [branch] if ((maskBits & (1u << (maskPx.y & 15u))) != 0u)
    {
        float4 around = fullDepth.GatherRed(sLinear, gUv);
        float nearest = min(min(min(around.x, around.y), around.z), around.w);
        if (0.0f < nearest)
        {
            t = max(0.0f, cam0.z * rcpFinite((cam0.w + 1.0f) - nearest));
        }
    }

    // ---- where the ray leaves the medium: its top and the ground of the planet (precise: see farSquare)
    float rr = dot3(gRay, gRay);
    bool noRay = 0.0f == rr;
    float inv2rr = rcpFinite(rr + rr);
    float3 toCentre = float3(-C[12].x - gPlanet.x, -C[12].y - gPlanet.y, M[145].z - C[12].z);
    float top = M[62].y + M[145].z;
    float b1 = mad(toCentre.z, gRay.z, mad(toCentre.x, gRay.x, toCentre.y * gRay.y)) * 2.0f;
    precise float q1 = mad(b1, b1, -((farSquare(toCentre) - (top * top)) * (4.0f * rr)));
    bool miss1 = 0.0f > q1 || noRay;
    float s1 = sqrt(q1);
    precise float near1 = miss1 ? -1.0f : ((-b1 - s1) * inv2rr);
    precise float far1 = miss1 ? -1.0f : ((s1 - b1) * inv2rr);
    float3 kmCentre = float3(-0.001f * C[12].x - A[2].y, -0.001f * C[12].y - A[2].z, A[2].x + (-0.001f * C[12].z - A[2].w));
    float b2 = mad(kmCentre.z, gRay.z, mad(kmCentre.x, gRay.x, kmCentre.y * gRay.y)) * 2.0f;
    precise float q2 = mad(b2, b2, -((farSquare(kmCentre) - (A[2].x * A[2].x)) * (4.0f * rr)));
    bool miss2 = 0.0f > q2 || noRay;
    float s2 = sqrt(q2);
    precise float ground = miss2 ? -1000.0f : (1000.0f * ((s2 - b2) * inv2rr));
    precise float groundNear = miss2 ? -1000.0f : (1000.0f * ((-b2 - s2) * inv2rr));
    float tEnd = (0.0f < near1 || 0.0f < far1) ? min(depth, max(near1, far1)) : 0.0f;
    if (0.0f < ground && 0.0f < groundNear && gCamWater < depth)
    {
        tEnd = min(min(depth, groundNear), ground);
    }
    tEnd = min(M[128].z, tEnd);

    gJitter = frac(0.25f * float(int(codeWords[min(uint(int(M[75].x)) & 0x3fffffffu, 32u)])) + gJitter);
    gJitter = gJitter >= 1.0f ? 0.99999994f : gJitter;

    // ---- the state of the march
    float dt = 0.1f, budget = M[145].y;
    float3 L = 0.0f.xxx, T = 1.0f.xxx;
    float weightSum = 0.0f, weightT = 0.0f, drift = 0.0f, densest = 0.0f;
    uint steps = tid.x | (tid.y << 3u);                         // bits 0..4 the lane's place in the tile, above them the steps
    uint slices = (cell.x << 8u) | (cell.y << 20u);             // bits 0..7 the next slice, above them the 3x3 cell
    bool inWater = false;
    float sliceMul = 68.0f * sliceScale.x;
    float rcpClear = WaveReadLaneFirst(rcpFinite(1.0f - M[65].z));

    [branch] if (M[65].z < 1.0f && t <= tEnd)
    {
        // ---- what the steps share: one burst of buffer reads, then the phase functions
        float invLen = rsqrt(max(rr, 1.1754944e-38f));
        float3 dir = invLen * gRay;
        float cosSun = min(max(mad(M[73].z, dir.z, mad(M[73].x, dir.x, M[73].y * dir.y)), -1.0f), 1.0f);
        bool towardsSun = 0.0f < cosSun;
        float absCos = abs(cosSun);
        float acosRoot = sqrt(1.0f - absCos);
        float acosPoly = mad(absCos, mad(absCos, mad(absCos, -0.0187293f, 0.074261f), -0.2121144f), 1.5707288f);
        float acosAbs = acosRoot * acosPoly;
        gLutSun = phaseLut.SampleLevel(sLinear, float2(towardsSun ? 0.4375f : 0.5625f, saturate(2.864789f * acosAbs)), 0.0f).xyz;

        gMinus2Cos = -(cosSun + cosSun);
        float cos2 = mad(cosSun, cosSun, 1.0f);
        gPhaseRay = 0.059683103f * cos2;
        float g2 = A[6].w * A[6].w;
        gPhaseMie = ((0.119366206f * (1.0f - g2)) * (1.0f / (2.0f + g2))) * cos2 * invPow15(mad(A[6].w, gMinus2Cos, 1.0f + g2));
        float f2 = M[160].x * M[160].x;
        gPhaseSky = M[160].y * (0.07957747f * ((1.0f - f2) * invPow15(mad(M[160].x, gMinus2Cos, 1.0f + f2))));
        gLutRow = saturate(1.9098593f * (-0.5235988f + (towardsSun ? mad(-acosRoot, acosPoly, 3.1415927f) : acosAbs)));
        gLutSun = (towardsSun ? M[71].x : M[71].y) * gLutSun;
#if GATHER_CLOUDS
        // The droplets' phase function: two lobes whose shape follows the droplet size.
        float dA = WaveReadLaneFirst(exp2(-0.61882097f - 3.1837249f * (1.0f / (3.91029f + M[126].w))));
        float dB = WaveReadLaneFirst(exp2(-0.1429086f * (1.0f / (-1.67154f + M[126].w))));
        float dC = WaveReadLaneFirst(exp2(5.229611f - 11.964097f * (1.0f / (5.52825f + M[126].w))));
        float dW = WaveReadLaneFirst(exp2(-0.96067333f - 0.8642969f * (1.0f / (-0.641583f + M[126].w))));
        float lobeA = ((0.07957747f * (1.0f - dA * dA)) * invPow15(mad(gMinus2Cos, dA, 1.0f + dA * dA))) * mad(cosSun * cosSun, dC, 1.0f);
        float lobeB = (0.07957747f * (1.0f - dB * dB)) * invPow15(mad(gMinus2Cos, dB, 1.0f + dB * dB));
        gPhaseCloud = mad(dW, mad(lobeA, 1.0f / mad(1.0f + (dA * dA + dA * dA), 0.33333334f * dC, 1.0f), -lobeB), lobeB);
#endif
#if GATHER_LIGHTS
        float cam52 = cam48.y;
        gClusterScale = rcpFinite(max(min(rangeFar, cam52), min(max(rangeFar, cam52), gClusterRange.y)) - gClusterRange.x);
#endif

        // More shadow taps along a step near the camera and across the light.
        gSunDir = WaveReadLaneFirst(gSunDir);
        float cosTaps = mad(dir.z, -gSunDir.z, mad(dir.x, -gSunDir.x, dir.y * -gSunDir.y));
        gAcross = saturate(1.0f - 0.31830987f * mad(mad(cosTaps * cosTaps, -0.698131f, -0.872664f), cosTaps, 1.5707964f));

        gAmbientStep = WaveReadLaneFirst(1.0f / float(ambientSlices));
        gAmbientDepth = WaveReadLaneFirst(gAmbientDepth);
        gSkyMap = WaveReadLaneFirst(gSkyMap);
        gSunLight = WaveReadLaneFirst(gSunLight);
        gSunFog = WaveReadLaneFirst(gSunFog);
        gHazeLimit = WaveReadLaneFirst(gHazeLimit);
        gRegionTop = WaveReadLaneFirst(gRegionTop);
        bool firstCascade = WaveReadLaneFirst(cascadeMode) == 0x3f800000u;
#if GATHER_LIGHTS
        gMaskedSun = WaveReadLaneFirst(gMaskedSun) - 1.0f;
#endif
        gNoShadow = asuint(S[3].w) == 0u;
        gRayLen = sqrt(rr);
        gRayS = toShadow(gRay);
        gRayCs = float3(row3(S[33].xyz, gRay), row3(S[34].xyz, gRay), row3(S[35].xyz, gRay));
        cascadesOfRay(firstCascade);
        gRcpStepEnd = WaveReadLaneFirst(rcpFinite(M[65].w));
        gRcpFogLod = WaveReadLaneFirst(rcpFinite(M[138].z));
        gRcpRing = WaveReadLaneFirst(rcpFinite(1.0f - M[141].w));
        gSkyScale = 0.88622755f * gExposure.z;
        gGroundLift = min(0.05f, A[5].x - A[2].x);
#if GATHER_CLOUDS
        bool driftOn = any(M[59].xyz != 0.0f);
#endif
        gRcpRegion = WaveReadLaneFirst(1.0f / (1e-07f + M[167].w));
        uint detailRow = asuint(M[31].z) * 3u;
        gDetailA = WaveReadLaneFirst(asfloat(uint3(codeWords[min((detailRow + 4u) & 0x3fffffffu, 32u)],
            codeWords[min((detailRow + 5u) & 0x3fffffffu, 32u)], codeWords[min((detailRow + 6u) & 0x3fffffffu, 32u)])));
        gDetailB = WaveReadLaneFirst(asfloat(uint3(codeWords[min((detailRow + 7u) & 0x3fffffffu, 32u)],
            codeWords[min((detailRow + 8u) & 0x3fffffffu, 32u)], codeWords[min((detailRow + 9u) & 0x3fffffffu, 32u)])));

        Step k;
        issue(k, t, dt, tEnd);
        [loop] for (;;)
        {
            Medium m;
            medium(k, m, budget);
            // ---- what the ray still lets pass behind this step, and how long the next one is
            float3 before3 = T;
            T *= m.keep;
            steps += 32u;
            t = k.tNext;
            inWater = m.inWater;
            bool last = steps >= (10000u << 5u) || inWater || t > tEnd || (M[65].z >= T.z && M[65].z >= T.y && M[65].z >= T.x);
            [branch] if (!last && steps >= (4096u << 5u))
            {
                return;
            }
            dt = max(0.1f, min(m.stepNext, mad(0.1f, 1.0f - max3(T), 1.0f) * m.room));
            Air air = airLight(k, m);
#if AHEAD
            // The next step's looks go out before the slow part of this one's light.
            Step old = k;
            issue(k, t, dt, tEnd);
#define K old
#else
#define K k
#endif
            float3 extAll;
            float3 source = wholeLight(K, m, air, before3, extAll);
            densest = K.tNext > nearLimit ? densest : max(densest, max3(extAll));

            // ---- along the ray: first to the half-resolution pixel's depth when it lies in this step, then to the step's end
            float3 rcpLoss = 1.0f / max(1e-06f, m.loss);
            [branch] if (halfT < K.tNext && K.t < halfT)
            {
                float3 keep = exp2((-1.442695f * (halfT - K.t)) * m.loss);
                uint2 here = tileAt + uint2(steps & 7u, (steps >> 3u) & 3u);
                rwHalfL[here] = float4(gExposure.y * mad(((1.0f - keep) * source) * rcpLoss, before3, L), 0.0f);
                rwHalfT[here] = float4(max(0.05f, saturate(mad(halfT, M[161].x, M[161].y))) * saturate((keep * before3 - M[65].z) * rcpClear), 0.0f);
                halfT = asfloat(HALF_DONE);
            }
            source = ((1.0f - m.keep) * source) * rcpLoss;
            L = mad(source, before3, L);
            float weight = max(1e-12f, max3(source));
            weightT = mad(weight, K.t, weightT);
            weightSum += weight;
#if GATHER_CLOUDS
            drift += driftOn && 0.0f < m.cloud * max3(M[53].xyz) ? weight : 0.0f;
#endif
            [branch] if (writesSlices)
            {
                uint slice = min(uint(int(sliceMul * log2(mad(saturate(K.tNext * sliceRcp), sliceScale.y, 1.0f)))), 255u);
                [loop] for (uint z = slices & 255u; z < slice; z++)
                {
                    sliceL[uint3((slices >> 8u) & 4095u, slices >> 20u, z)] = float4(L, 0.0f);
                    sliceT[uint3((slices >> 8u) & 4095u, slices >> 20u, z)] = float4(T, 1.0f);
                }
                slices = (slices & ~255u) | slice;
            }
            if (last)
            {
                break;
            }
#if !AHEAD
            issue(k, t, dt, tEnd);
#endif
        }
    }

    // ---- after the march: the slices behind the last one, the water's colour, and what the pixel keeps
    [branch] if (writesSlices)
    {
        uint endSlice = uint(int(sliceMul * log2(mad(saturate(tEnd * sliceRcp), sliceScale.y, 1.0f))));
        [loop] for (uint z = slices & 255u; z < 68u; z++)
        {
            sliceL[uint3((slices >> 8u) & 4095u, slices >> 20u, z)] = float4(L, 0.0f);
            sliceT[uint3((slices >> 8u) & 4095u, slices >> 20u, z)] = float4(T, int(z) > int(endSlice) ? 0.0f : 1.0f);
        }
    }

    float3 left = saturate((T - M[65].z) * rcpClear);
    drift = 0.0f < weightSum ? drift * (1.0f / weightSum) : 0.0f;
    [branch] if (inWater)
    {
        float2 waterScale = sceneBuf.Load<float2>(sceneAt + 1760u);
        float2 waterBias = sceneBuf.Load<float2>(sceneAt + 1772u);
        float3 water = gExposure.z * waterColour.SampleLevel(sLinear, mad(waterScale, mad(t, gRay.xy, -C[12].xy), waterBias), 0.0f).xyz;
        L = mad(water * left, max(0.05f, saturate(mad(t, M[161].x, M[161].y))), L);
        left = 0.0f.xxx;
        float weight = max3(water);
        weightSum += weight;
        weightT = mad(weight, t, weightT);
    }

    px = tileAt + uint2(steps & 7u, (steps >> 3u) & 3u);
    float3 lightOut = gExposure.y * L;
    [branch] if (asuint(halfT) != HALF_DONE)
    {
        // Without a depth of its own the half-resolution pixel is clear; with one the ray never reached, it is this one's.
        bool useHalf = asuint(halfT) != NO_HALF;
        rwHalfL[px] = float4(useHalf ? lightOut : 0.0f.xxx, 0.0f);
        rwHalfT[px] = float4((useHalf ? max(0.05f, saturate(mad(halfT, M[161].x, M[161].y))) : 0.05f)
            * (useHalf ? left : saturate((1.0f - M[65].z) * rcpClear).xxx), 0.0f);
    }
    if ((M[145].w + M[145].w) > depth)
    {
        left *= max(0.05f, saturate(mad(depth, M[161].x, M[161].y)));
    }

    // Where the light comes from on average, moved with the clouds, in the last frame's picture.
    bool weighed = 0.0f < weightSum;
    float mean = weighed ? weightT * (1.0f / weightSum) : weightT;
    float3 world = C[12].xyz + (mad(weighed ? mean : depth, gRay, -C[12].xyz) - M[122].xyz * drift);
    float3 clip = C[29].xyw + mad(C[28].xyw, world.z, mad(C[27].xyw, world.y, C[26].xyw * world.x));
    clip.xy *= rcpFinite(clip.z);
    RWTexture2D<float4> rwL = ResourceDescriptorHeap[tableSlot(16u)];
    RWTexture2D<float4> rwZero = ResourceDescriptorHeap[tableSlot(17u)];
    rwL[px] = float4(lightOut, 0.0f);
    rwT[px] = float4(left, 0.0f);
    rwMotion[px] = float4(mad(0.5f, clip.x, 0.5f - gUv.x), mad(-0.5f, clip.y, 0.5f - gUv.y), mean, weightSum * (1.0f / max(1.0f, float(steps >> 5u))));
    float4 before = rwDensity[px];
    rwDensity[px] = float4(max(1e-06f, densest), before.yzw);
    before = rwBloom[px];
    rwBloom[px] = float4(mad(before.x, max3(left), mad(0.0721f, lightOut.z, mad(0.2125f, lightOut.x, 0.7154f * lightOut.y))), before.yzw);
    rwZero[px] = 0.0f.xxxx;
}
