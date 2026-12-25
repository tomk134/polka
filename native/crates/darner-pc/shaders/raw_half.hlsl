// c89f7bd38af4f529 (CS_SceneColorTemporalResolveDualOutputDOFAware) without the frame before: the scene's colour at half size as the engine makes it
// when the camera cuts, mean of the 3x3 around, and where the depth of field blurs only the blurred ones of the nine. Ray Reconstruction steadies what
// is made of it (src/render/raw.rs, POLKA_RAW_HALF); the two passes that tell where the frame before may not be used are not needed then.
//
//   dxc -T cs_6_6 -E main -HV 2021 -O3 -Qstrip_reflect -Qstrip_debug -DDARNER_PACK_TABLES -Fo raw_half.dxil raw_half.hlsl
//
// After shaders/replace/c89f7bd38af4f529.compute.hlsl, whose registers it takes.

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer Lens : register(b128, space1) { float4 lens[15]; };
cbuffer Pass : register(b129, space1) { float4 size; uint4 mode; };          // size: width, height, 1/width, 1/height; mode: x no history, z packed colour

ByteAddressBuffer focusBuf   : register(t128, space1);
ByteAddressBuffer exposure   : register(t129, space1);

Texture2D<float4> depthTex   : register(t0, space2);
Texture2D<float4> colourTex  : register(t1, space2);
Texture2D<float4> toneTex    : register(t3, space2);

RWTexture2D<float4> outA       : register(u0, space2);
RWTexture2D<float4> outB       : register(u1, space2);
RWTexture2D<float4> outPackedA : register(u2, space2);
RWTexture2D<float4> outPackedB : register(u3, space2);

SamplerState linearClamp : register(s0, space0);
SamplerState pointClamp  : register(s1, space0);

groupshared float4 cell[100];      // colour, weight; [10 * x + y]
groupshared float  blurred[100];   // 1 where the depth of field blurs

// a * b, 0 where a is. The zero test also keeps the driver from drawing the product into its neighbours, which would round it another way.
float  zmul(float a, float b)    { precise float  r = a == 0.0f ? 0.0f : a * b; return r; }
float2 zmul(float2 a, float2 b)  { precise float2 r = select(a == 0.0f, 0.0f, a * b); return r; }
float3 zmul(float3 a, float b)   { precise float3 r = select(a == 0.0f, 0.0f, a * b); return r; }
float4 zmul(float4 a, float b)   { precise float4 r = select(a == 0.0f, 0.0f, a * b); return r; }

// 1 where the circle of confusion is half a pixel or more
float blur_of(float depth, float3 focus, float gain)
{
    precise float z = 0.0f;
    if (lens[0].z != 0.0f) z = lens[0].z * (1.0f / (lens[0].w + (1.0f - depth)));
    precise float nearK = 1.0f / (lens[5].y - lens[5].x), farK = 1.0f / (lens[5].w - lens[5].z);
    precise float coc;
    const bool isNear = lens[5].y > z;
    if (asuint(lens[14].z) != 0u)
    {
        if (isNear) { precise float t = saturate(zmul(z - lens[5].x, nearK)); coc = lens[9].x * mad(t * t, mad(-2.0f, t, 3.0f), -1.0f); }
        else if (lens[5].z < z) { precise float t = saturate(zmul(z - lens[5].z, farK)); coc = (lens[9].y * (t * t)) * mad(-2.0f, t, 3.0f); }
        else coc = 0.0f;
    }
    else
    {
        precise float d = mad(1000.0f, z, -focus.z);
        precise float c = ((gain * lens[10].z) * zmul(d, 1.0f / (1000.0f * z))) * zmul(focus.x, 1.0f / (focus.z - focus.x));
        coc = lens[11].y * ((lens[13].w * min(max(c, -1.0f), 1.0f)) * 0.5f);
        if (lens[9].y > 0.0f || lens[9].x > 0.0f)
        {
            if (isNear) { precise float t = saturate(zmul(z - lens[5].x, nearK)); coc = min(coc, lens[9].x * mad(t * t, mad(-2.0f, t, 3.0f), -1.0f)); }
            else if (lens[5].z < z) { precise float t = saturate(zmul(z - lens[5].z, farK)); coc = max(coc, (lens[9].y * (t * t)) * mad(-2.0f, t, 3.0f)); }
        }
    }
    return abs(coc) < 0.5f ? 0.0f : 1.0f;
}

float4 weigh(float3 light, float scale, float tone)
{
    precise float3 c = scale * light;
    precise float w = 1.0f / mad(mad(0.0720999986f, c.z, mad(0.212500006f, c.x, 0.715399981f * c.y)), tone, 1.0f);
    return float4(c, w);
}

struct Sums { float4 first; float n; };
void add(inout Sums s, uint i, bool masked)
{
    const float4 c = cell[i];
    precise float4 x = float4(zmul(c.rgb, c.w), c.w);
    if (masked)
    {
        const float m = blurred[i];
        precise float4 a = mad(x, m.xxxx, s.first);
        s.first = a; s.n += m;
    }
    else
    {
        precise float4 a = float4(mad(c.www, c.rgb, s.first.rgb), c.w + s.first.w);
        s.first = a;
    }
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 at : SV_GroupThreadID, uint index : SV_GroupIndex)
{
    const uint shifts = ud[1].z;
    const uint2 pixel = group.xy * 8u + at.xy;
    const uint own = (at.x + 1u) * 10u + at.y + 1u;
    precise float2 uv = size.zw * (0.5f + float2(pixel));

    // The 36 texels of the border shared out over the first 36 threads: 0..9 left, 10..19 right, 20..27 above, 28..35 below
    const uint2 h = index < 20u ? uint2(index < 10u ? 0u : 9u, index < 10u ? index : index - 10u) : uint2(1u + ((index - 20u) & 7u), index < 28u ? 0u : 9u);
    precise float2 huv = size.zw * (0.5f + float2(uint2(clamp(int2(group.xy * 8u + h) - 1, 0, int2(size.xy) - 1))));

    // Everything that can be asked for at once

    const float3 light = colourTex.SampleLevel(linearClamp, uv, 0.0f).rgb;
    const float depth = depthTex.SampleLevel(pointClamp, uv, 0.0f).x;

    float3 lightBorder = 0.0f; float depthBorder = 0.0f;
    if (index < 36u)
    {
        lightBorder = colourTex.SampleLevel(linearClamp, huv, 0.0f).rgb;
        depthBorder = depthTex.SampleLevel(pointClamp, huv, 0.0f).x;
    }
    const float tone = toneTex.Load(int3(0, 0, 0)).x;
    const float2 expo = asfloat(exposure.Load2(shifts & 12u));
    const float4 focus = asfloat(focusBuf.Load4((shifts << 2) & 12u));         // -, focal length, -, distance ...

    const float gain = asfloat(focusBuf.Load(((shifts << 2) & 12u) + 8u));
    const bool lensOn = !(focus.y >= focus.w);

    const float4 mine = weigh(light, expo.x, tone);
    const float myBlur = lensOn ? blur_of(depth, focus.yzw, gain) : 0.0f;
    cell[own] = mine;
    if (lensOn) blurred[own] = myBlur;
    if (index < 36u)
    {
        cell[h.x * 10u + h.y] = weigh(lightBorder, expo.x, tone);
        if (lensOn) blurred[h.x * 10u + h.y] = blur_of(depthBorder, focus.yzw, gain);
    }
    GroupMemoryBarrierWithGroupSync();

    // Mean of the nine; of the blurred among them if there are any
    bool masked = false;
    if (lensOn)
        masked = 0.0f < myBlur + blurred[own - 11u] + blurred[own - 10u] + blurred[own - 9u] + blurred[own - 1u] + blurred[own + 1u] + blurred[own + 9u] + blurred[own + 10u] + blurred[own + 11u];
    precise float4 here = float4(zmul(mine.rgb, mine.w), mine.w);
    if (masked) here = here * myBlur;
    Sums s;
    s.first = here; s.n = masked ? myBlur : 1.0f;
    [branch] if (masked)
    {
        add(s, own - 11u, true); add(s, own - 10u, true); add(s, own - 9u, true); add(s, own - 1u, true);
        add(s, own + 1u, true); add(s, own + 9u, true); add(s, own + 10u, true); add(s, own + 11u, true);
    }
    else
    {
        add(s, own - 11u, false); add(s, own - 10u, false); add(s, own - 9u, false); add(s, own - 1u, false);
        add(s, own + 1u, false); add(s, own + 9u, false); add(s, own + 10u, false); add(s, own + 11u, false);
        s.n = 9.0f;
    }

    precise float n = 1.0f / s.n;
    precise float4 mean = zmul(s.first, n);
    precise float back = 1.0f / mean.w;
    precise float3 colour = expo.y * zmul(mean.rgb, back);

    if (mode.z != 0u)
    {
        precise float3 c = min(max(colour, 0.0f), 65408.0f);
        const uint e = 0x7f800000u & (0x07804000u + asuint(max(max(max(1.52587891e-05f, c.x), c.y), c.z)));
        precise float3 m = asfloat(e) + c;
        const uint3 b = asuint(m);
        const float packed = asfloat((b.z << 18) | ((e << 4) + 0x10000000u) | (b.y << 9) | (b.x & 511u));
        outPackedA[pixel] = packed.xxxx;
        outPackedB[pixel] = packed.xxxx;
    }
    else
    {
        outA[pixel] = float4(colour, 0.0f);
        outB[pixel] = float4(colour, 0.0f);
    }
}
