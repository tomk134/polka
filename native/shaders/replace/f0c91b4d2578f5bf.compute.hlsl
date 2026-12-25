// f0c91b4d2578f5bf, compute: CS_GenerateMaterialMasks
// For each pixel, out of the G-buffer: the class of its material, the normal and roughness its reflections go by, those of its diffuse light,
// whether and by which lobe it is traced, and for each 2x2 of pixels which of them are plain. Later passes read all of it, so it is the same bit for bit.
//
// Written after the hand version of Vodka (skuza, GPL-3.0-or-later; bindings by nerofrizzy, Whiskey) as it stands in this project, and with an eye on
// Tequila's (GPL-3.0). What is new against that one:
// - Most pixels are plain (no coat, tangent, second lobe, foliage, eye, car; near nine of ten where it was counted). They read 6 textures instead of 9 and skip the rest.
// - Everything every pixel needs is read at once in front of the first branch; the 2x2 mask needs only that, so it is made before the material is unpacked.
// - The depth under the water was only ever asked whether it is above 0, which is what the water mask says: its three textures and constants are gone.
// - Rough pixels are traced by their roughness alone: the camera's rows, the view direction and the lots with the normal only where that has not decided it.
// - A dry pixel needs neither the wetness' scale nor the wet normal. Tangents, the second lobe's colour and the albedo are made only where they are used.
// - Normals go to the end as the 24 bits that are written, so little is alive over the branches; a normal that is written twice is packed once.
// - The last test sits behind a question to the whole wave (WaveActiveAnyTrue): without it the program is slower, though the test is seldom needed.

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
cbuffer Rooted0 : register(b128, space1) { uint4 cb5504_d_rows[47]; };
uint4 cb5504_d(uint i) { return cb5504_d_rows[i]; }
cbuffer Rooted1 : register(b129, space1) { uint4 cb5568_d_rows[6]; };
uint4 cb5568_d(uint i) { return cb5568_d_rows[i]; }
cbuffer Rooted2 : register(b130, space1) { uint4 cbTile_d_rows[158]; };
uint4 cbTile_d(uint i) { return cbTile_d_rows[i]; }
cbuffer Rooted3 : register(b131, space1) { uint4 cb5696_d_rows[4]; };
uint4 cb5696_d(uint i) { return cb5696_d_rows[i]; }
ByteAddressBuffer envBuf : register(t128, space1);
ByteAddressBuffer camBuf : register(t129, space1);
ByteAddressBuffer matBuf : register(t130, space1);
ByteAddressBuffer eyeBuf : register(t0, space2);
ByteAddressBuffer b1 : register(t1, space2);
ByteAddressBuffer b2 : register(t2, space2);
ByteAddressBuffer b0 : register(t3, space2);
Buffer<float4> bitBuf : register(t4, space2);
Texture2D<float4> eyeMicroTex : register(t5, space2);
Texture2D<uint4> tileMaskTex : register(t6, space2);
Texture2D<uint4> gbMetaTex : register(t7, space2);
Texture2D<uint4> waterMaskTex : register(t8, space2);
Texture2D<float4> gb0Tex : register(t9, space2);
Texture2D<float4> gbSpecTex : register(t11, space2);
Texture2D<float4> gb1Tex : register(t12, space2);
Texture2D<float4> depthTex : register(t13, space2);
Texture2D<float4> gbAuxTex : register(t15, space2);
Texture2D<uint4> waterMask2Tex : register(t16, space2);
Texture2D<float4> gbNormTex : register(t17, space2);
Texture2D<float4> gbExtTex : register(t18, space2);
RWTexture2D<float4> uavTab1_64 : register(u0, space2); // the class of the material
RWTexture2D<float4> uavTab1_192 : register(u1, space2); // lobe, whether there is a second one, traced or not
RWTexture2D<float4> uavTab1_32 : register(u2, space2); // per 2x2: which are plain
RWTexture2D<float4> uavTab1_96 : register(u3, space2); // normal and roughness for reflections
RWTexture2D<float4> uavTab1_128 : register(u4, space2); // 0 where there is nothing
RWTexture2D<float4> uavTab1_160 : register(u5, space2); // normal and roughness for diffuse light
RWTexture2D<float4> uavTab1_224 : register(u6, space2); // 0 where there is nothing
uint begins_early(uint k) { return ((ud[2].z >> (2u * k)) & 3u) << 2u; }
#define envBuf_shift begins_early(0u)
#define camBuf_shift begins_early(1u)
#define matBuf_shift begins_early(2u)
#define eyeBuf_shift begins_early(15u)
#define b1_shift begins_early(14u)
#define b2_shift begins_early(13u)
#define b0_shift begins_early(12u)

SamplerState s0 : register(s0, space0);

static const uint RAW_MAX_OFFSET = 2147483584u;
static const uint BUF_MAX_INDEX  = 134217727u;

static const uint MAT_FLAGS[32] = {
    0u, 1u, 4u, 2u, 64u, 16u, 128u, 8u,
    4096u, 512u, 16384u, 32768u, 98304u, 5u, 32769u, 98305u,
    3u, 4097u, 12u, 44u, 10u, 1058u, 1570u, 576u,
    32832u, 33280u, 135168u, 135184u, 262144u, 8224u, 0u, 0u
};

uint raw_off_dyn(uint base_off, uint off)
{
    return min(max(off, base_off + off), RAW_MAX_OFFSET);
}

// normalize(v), and 0 for a zero vector as the console's multiply gives there, where normalize is NaN.
float3 normalize_or_zero(float3 v) { float3 n = normalize(v); return select(dot(v, v) == 0.0f, float3(0.0f, 0.0f, 0.0f), n); }

float3 decode_oct_snorm2(float2 e)
{
    float nz = 1.0f - abs(e.x) - abs(e.y);
    float t  = saturate(-nz);
    float2 xy = e + select(e >= 0.0f, -t, t);
    return normalize(float3(xy, nz));
}

float3 decode_oct24(float3 rgb)
{
    // (255 x a byte's value is the byte, exactly: the 12 bits of each half can be put together in floats, without a conversion.)
    float3 n8 = 255.0f * rgb;
    precise float high = trunc(n8.y * 0.0625f);
    float2 e = mad(0.000488400517f, float2(mad(mad(-16.0f, high, n8.y), 256.0f, n8.x), mad(n8.z, 16.0f, high)), -1.0f);
    return decode_oct_snorm2(e);
}

// The normal in 2 x 12 bits, and those as three bytes.
uint encode_oct24(float3 n)
{
    float invL1 = 1.0f / (abs(n.x) + abs(n.y) + abs(n.z));
    float2 p = n.xy * invL1;
    float t  = saturate(-n.z * invL1);
    float2 o = p + select(p >= 0.0f, t, -t);
    uint2 u  = uint2(mad(2047.5f, o, 2047.5f));
    return (u.y << 12u) | u.x;
}
float3 bytes_of(uint p24) { return float3(p24 & 255u, (p24 >> 8u) & 255u, (p24 >> 16u) & 255u) * 0.00392156886f; }

void build_onb(float3 n, out float s, out float b1x, out float b2x, out float b2y)
{
    s = (n.z >= 0.0f) ? 1.0f : -1.0f;
    float inv = 1.0f / (s + n.z);
    b1x = mad((s * n.x) * n.x, inv, -1.0f);
    b2x = (inv * n.y) * n.x;
    b2y = mad(inv * n.y, n.y, -s);
}

float3 rot_onb_1bit(float3 n, float v, bool swapBit)
{
    float s, b1x, b2x, b2y;
    build_onb(n, s, b1x, b2x, b2y);
    float a  = 0.707106769f * v;
    float b  = sqrt(mad(-a, a, 1.0f));
    float c0 = swapBit ? b : a;
    float c1 = swapBit ? a : b;
    return float3(
        mad(b2x, c1, b1x * c0),
        mad(b2y, c1, (c0 * s) * b2x),
        mad(c1, n.y, c0 * (s * n.x)));
}

float3 ts_hemi_oct_to_world(float3 n, float2 g)
{
    float s, b1x, b2x, b2y;
    build_onb(n, s, b1x, b2x, b2y);
    float2 uv = mad(g, 2.0f, -1.0f);
    float x = (uv.x + uv.y) * 0.5f;
    float y = (uv.x - uv.y) * 0.5f;
    float z = 1.0f - abs(x) - abs(y);
    float3 ts = normalize(float3(x, y, z));
    return float3(
        mad(b1x, ts.x, mad(b2x, ts.y, ts.z * n.x)),
        mad(ts.x * s, b2x, mad(b2y, ts.y, ts.z * n.y)),
        mad(ts.z, n.z, mad(ts.x, s * n.x, ts.y * n.y)));
}

void unpack_1bit_coat(float v, out float coatW, out float coatF0)
{
    uint q1 = (uint)mad(1.99218738f, v, 0.00392156886f);
    coatW  = saturate(2.00787401f * mad(-0.501960814f, (float)q1, v));
    coatF0 = (q1 != 0u) ? 0.0799999982f : 0.0399999991f;
}

float decode_srgb5(uint c)
{
    float cf = (float)c;
    float x  = 0.0322580636f * cf;
    return (x > 0.0404499993f)
        ? exp2(2.4000001f * log2(mad(cf, 0.0305763651f, 0.0521327034f)))
        : (0.00249675405f * cf);
}

float3 decode_rgb555_srgb(uint p16)
{
    return float3(
        decode_srgb5(p16 & 31u),
        decode_srgb5((p16 >> 5u) & 31u),
        decode_srgb5((p16 >> 10u) & 31u));
}

float eval_ign(float2 coord, float frameF)
{
    float2 p = mad(5.58823776f, frameF, coord);
    return frac(52.9829178f * frac(mad(0.0671105608f, p.x, 0.00583714992f * p.y)));
}

bool eval_planar_frustum(
    uint envBias,
    float farPlane, float nearPlane, float depth, float3 ray)
{
    if (asfloat(envBuf.Load(envBias + 352u)) != 1.0f)
    {
        return false;
    }
    float linZ = (farPlane * nearPlane) / mad(farPlane - nearPlane, depth, nearPlane);
    float3 pos = ray * linZ;

    float3 p0n = asfloat(envBuf.Load3(envBias + 524u));
    float  p0d = asfloat(envBuf.Load(envBias + 540u));
    if (abs(dot(pos, p0n) + p0d) > 0.100000001f)
    {
        return false;
    }

    [unroll]
    for (uint i = 0u; i < 4u; ++i)
    {
        float4 pl = asfloat(envBuf.Load4(envBias + 756u + i * 16u));
        if (dot(pos, pl.xyz) + pl.w <= 0.0f)
        {
            return false;
        }
    }
    return true;
}

// (The title squares first: x^2 (2 - x^2).)
float3 albedo(float3 c) { float3 q = c * c; return q * (2.0f - q); }

// The ray through the pixel, by the camera's rows.
float3 ray_of(float2 pCenter)
{
    float4 cam16 = asfloat(camBuf.Load4(camBuf_shift + 16u));
    float4 cam32 = asfloat(camBuf.Load4(camBuf_shift + 32u));
    float  cam48 = asfloat(camBuf.Load(camBuf_shift + 48u));
    float2 cam76 = asfloat(camBuf.Load2(camBuf_shift + 76u));
    float2 ndc = float2(
        mad(2.0f * pCenter.x, cam76.x, -1.0f),
        mad(-2.0f * pCenter.y, cam76.y, 1.0f));
    return float3(
        mad(cam16.x, ndc.x, mad(ndc.y, cam16.y, cam16.z)),
        mad(cam16.w, ndc.x, mad(ndc.y, cam32.x, cam32.y)),
        mad(cam32.z, ndc.x, mad(ndc.y, cam32.w, cam48)));
}

// The tangent of the materials that have one in the ext texture (the eye makes its own).
float3 tangent_of(int3 at, uint matId, float3 N)
{
    float2 e = gbExtTex.Load(at).xy;
    if (matId == 13u)
    {
        uint q2 = (uint)mad(3.98437476f, e.x, 0.00392156886f);
        return rot_onb_1bit(N, saturate(4.04761887f * mad(-0.250980407f, (float)q2, e.x)), (q2 & 1u) != 0u);
    }
    return rot_onb_1bit(N, e.x, (((uint)mad(1.99218738f, e.y, 0.00392156886f)) & 1u) != 0u);
}

// Is the colour under a smooth surface bright enough for a mirror? Asked of very few pixels, so it reads all it needs itself.
bool bright(float3 alb) { return saturate(2.70270276f * (max(alb.x, max(alb.y, alb.z)) - 0.0799999982f)) == 1.0f; }
float3 darkened(float3 alb)
{
    float3 sc = sqrt(alb);
    float3 t  = saturate(mad(2.32999992f, sc, -0.330000043f) / mad(-0.330000043f, sc, 2.32999992f));
    return t * t;
}
bool bright_plain(int3 at, float wetEff, bool under)
{
    float3 alb = albedo(gbSpecTex.Load(at).xyz);
    if (wetEff > 0.0f) alb = lerp(alb, darkened(alb), wetEff);
    if (under) alb = darkened(alb);
    return bright(alb);
}
bool bright_special(int3 at, uint matId, uint flags2, float wetEff, bool under, float auxInvY, float coatWEff, float coatF0Eff)
{
    float4 gbSpec = gbSpecTex.Load(at);
    float4 gbExt  = gbExtTex.Load(at);
    float3 alb    = albedo(gbSpec.xyz);
    if (matId == 6u) alb = (under ? 0.00583526213f : 0.0464609563f) * max(0.5f, saturate(21.5234489f * alb.x));
    else if ((matId == 21u) | (matId == 22u))
    {
        uint extG = (uint)(255.0f * gbExt.y);
        uint eyeIdx = ((extG << 8u) & 1792u) | (uint)(255.0f * gbExt.x);
        float irisMask = ((extG & 8u) == 0u) ? gbExt.z : 0.0f;
        alb = alb.rrr;
        if ((irisMask > 0.0196078438f) & (eyeIdx != 2047u))
        {
            float3 c = gb0Tex.Load(at).xyz;
            float lumMask = saturate(333.333344f * (dot(c, float3(0.212500006f, 0.715399981f, 0.0720999986f)) - 0.00200000009f));
            alb = lerp(alb, c, asfloat(cb5568_d(4).z) * irisMask) * lumMask;
        }
    }
    else if (matId == 19u) alb = alb.rrr;

    if ((flags2 & 12u) == 12u)
    {
        uint p16 = (((uint)(255.0f * gbExt.w)) << 8u) + (uint)(255.0f * gbExt.z);
        float3 sssEff = decode_rgb555_srgb(p16) * auxInvY;
        if (!under) sssEff *= (1.0f - wetEff);
        float3 c = saturate(25.0f * sssEff * alb);
        if (p16 > 32767u)
        {
            float lum = dot(c, float3(0.212500006f, 0.715399981f, 0.0720999986f));
            c = lerp(c, lum, asfloat(matBuf.Load(matBuf_shift + 320u)));
        }
        float w = auxInvY;
        if ((flags2 & 9248u) == 32u)
        {
            float s = saturate(33.3333359f * max(sssEff.x, max(sssEff.y, sssEff.z)));
            w = (s * s) * auxInvY * mad(-2.0f, s, 3.0f);
        }
        alb = lerp(alb, c, w);
    }
    if ((flags2 & 1u) != 0u)
    {
        float f  = sqrt(coatF0Eff);
        float k  = (1.0f + f) / (1.0f - f);
        float a  = 1.0f - k;
        float b  = 1.0f + k;
        float3 sc = sqrt(alb);
        float3 t  = saturate(mad(b, sc, a) / mad(a, sc, b));
        alb = lerp(alb, t * t, coatWEff);
    }
    if ((flags2 & 128u) == 0u)
    {
        if (wetEff > 0.0f) alb = lerp(alb, darkened(alb), ((flags2 & 1u) == 0u) ? wetEff : (wetEff * (1.0f - coatWEff)));
        if (under) alb = ((flags2 & 1u) == 0u) ? darkened(alb) : lerp(alb, darkened(alb), 1.0f - coatWEff);
    }
    return bright(alb);
}

float rough_adjusted(uint lobe0, float wetRaw, float specRough0)
{
    return select((lobe0 == 3u) & (wetRaw < 0.5f), saturate(0.909090877f * (specRough0 + 0.100000001f)), specRough0);
}
float lots_of_lobe(uint2 pix) { return eval_ign(float2(pix), (float)((envBuf.Load(envBuf_shift + 1520u) + 18u) & 63u)); }

[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 gid : SV_GroupID, uint tid : SV_GroupIndex)
{
    // 8x8 in Morton order: four threads that follow each other are a 2x2 of pixels.
    const uint2 pix = (gid.xy << 3u) + uint2((tid & 1u) | ((tid >> 1u) & 2u) | ((tid >> 2u) & 4u),
                                             ((tid >> 1u) & 1u) | ((tid >> 2u) & 2u) | ((tid >> 3u) & 4u));
    const int3 at = int3(pix, 0);

    // All that every pixel needs is asked for at once.
    const float  depth   = depthTex.Load(at).x;
    const uint   matId   = ((uint)(255.0f * gb0Tex.Load(at).w)) & 31u;
    const uint   meta    = gbMetaTex.Load(at).y;
    const float  wetRaw  = 1.0f - gb1Tex.Load(at).w;
    const float4 gbNorm  = gbNormTex.Load(at);
    const uint2  maskDim = envBuf.Load2(envBuf_shift + 900u);
    const float2 env1608 = asfloat(envBuf.Load2(envBuf_shift + 1608u));
    const float3 env1588 = asfloat(envBuf.Load3(envBuf_shift + 1588u));

    bool skipped = false;
    if (cbTile_d(157).z != 0u) skipped = tileMaskTex.Load(int3(pix >> 4u, 0)).x != 0u;
    const bool active = (depth != 0.0f) & !skipped;
    if (!active)
    {
        uint2 clampedPix = uint2(min(float2(pix), asfloat(camBuf.Load2(camBuf_shift + 68u)) - 1.0f));
        uavTab1_64[pix] = 1.0f;
        uavTab1_224[clampedPix] = 0.0f;
        uavTab1_128[clampedPix] = 0.0f;
        uavTab1_192[pix] = 0.0f;
    }
    if (!WaveActiveAnyTrue(active)) return;

    const uint matFlags = MAT_FLAGS[matId];
    // What this pixel adds to the mask of its 2x2; bit 8: there is something to write. (No material changes the two flags later on.)
    uint quad = ((((matFlags >> 6u) & 2u) | ((matFlags >> 10u) & 1u)) ^ 1u) << (((pix.x & 1u) << 1u) | ((pix.y & 1u) << 2u));
    quad = active ? quad | (((meta & 3u) == 1u) ? 256u : 0u) : 0u;
    quad |= QuadReadAcrossX(quad);
    quad |= QuadReadAcrossY(quad);
    if (((quad & 256u) != 0u) & ((tid & 3u) == 0u)) uavTab1_32[pix >> 1u] = asfloat(quad & 255u);
    if (!active) return;

    const uint gbufType = meta & 7u;
    const bool isType2  = gbufType == 2u;
    // The materials that need more than the normal, the roughness and the wetness: coat, tangent, second lobe, foliage, eye, car.
    const bool special = (matFlags & (1u | 4u | 8u | 128u | 1024u | 8192u)) != 0u;

    // Is the pixel under water? One bit per pixel, 16 rows in a word.
    uint2 maskCoord = uint2(min(maskDim.x - 1u, pix.x), min(maskDim.y - 1u, pix.y >> 4u));
    const bool under = (waterMaskTex.Load(int3(maskCoord, 0)).x & (1u << (pix.y & 15u))) != 0u;

    // A dry pixel (all but a few without rain) has wetness 0 whatever the scale is.
    float wetScale = 0.0f;
    if ((wetRaw != 0.0f) | ((matFlags & 1024u) != 0u))
    {
        wetScale = 1.0f / (0.503921568f - f16tof32(matBuf.Load(matBuf_shift + 504u) >> 16u));
        wetScale = select(isinf(wetScale), abs(wetScale), wetScale);
    }
    float wetEff = saturate(wetScale * wetRaw);

    uint matClass = matId;
    if ((cb5696_d(3).w & 2u) != 0u)
    {
        bool envFlag = (env1608.x < 0.999000013f) | (env1608.y > 0.00100000005f);
        matClass += select(under, 60u, select((wetEff > 0.0f) | ((matFlags & 1024u) != 0u), 30u, select(envFlag, 90u, 0u)));
    }
    uavTab1_64[pix] = (float)(matClass & 255u) * 1.52590219e-05f;

    const float3 N = decode_oct24(gbNorm.yzw);
    const float  roughBias = asfloat(cb5504_d(26).x);
    float rough0 = 1.0f - gbNorm.x;

    // What goes on from the materials to the end: the lobe with its normal and roughness, the normals as they are written, a few bits.
    uint   flags2 = matFlags, lobe0 = 0u, codeSpec = encode_oct24(N), codeDiff = codeSpec, codeBent = 0u;
    uint   giWithout = 1u;
    float3 Nspec = N;
    float  specRough0, specRoughAdj, rMainOrCar = 0.0f;
    bool   hasSecLobe = false, bends = false;

    if (!special)
    {
        // The spec mask makes one more flag, which only type 4 asks for.
        if ((gbufType == 4u) & (matFlags != 0u) & (matFlags != 32832u) & ((matFlags & (4096u | 16912u)) == 0u))
        {
            if (gbSpecTex.Load(at).w > 0.0f) flags2 |= 16u;
        }
        if ((matFlags & 16384u) == 0u) rMainOrCar = lerp(saturate(env1588.x + saturate(roughBias + rough0)), env1588.y, env1588.z);
        float specR = rMainOrCar;
        if (wetEff > 0.0f)
        {
            hasSecLobe = lots_of_lobe(pix) < saturate(5.0f * wetEff);
            if (hasSecLobe & !isType2)
            {
                lobe0 = 3u;
                specR = mad(rMainOrCar, -(wetEff * wetEff), rMainOrCar);
                Nspec = decode_oct24(gb1Tex.Load(at).xyz);
                codeSpec = encode_oct24(Nspec);
            }
        }
        specRough0   = saturate(roughBias + specR);
        specRoughAdj = rough_adjusted(lobe0, wetRaw, specRough0);
        if (specRoughAdj < 0.0500000007f)
        {
            if (bright_plain(at, wetEff, under)) giWithout |= 128u;
        }
    }
    else
    {
        float4 gbSpec = gbSpecTex.Load(at);
        float4 gbAux  = gbAuxTex.Load(at);
        float4 gbExt  = gbExtTex.Load(at);
        float  auxInvY      = 1.0f - gbAux.y;
        float  wetRaw_out   = wetRaw;
        uint   flags        = matFlags;
        float3 Nbase        = N;
        float3 Nother       = N;    // the coat's, or the wet layer's where the material makes that itself
        float3 Ntangent     = 0.0f; // the eye's
        float  coatRough    = 0.0f;
        float  aniso        = 0.0f;
        float  coatW        = 0.0f;
        float  coatF0       = 0.0399999991f;
        float  sssRough     = 0.0f;
        float  carRough     = 0.0f;
        bool   sssAny       = false, wetMade = false;
        float3 Nwet         = N;
        // (Made here, in front of the branches: next to the sum it goes into, the driver draws the two together and the last bit is another.)
        if ((matFlags & 9216u) != 0u) Nwet = decode_oct24(gb1Tex.Load(at).xyz);

        if ((matId == 18u) | (matId == 19u))
        {
            // Hair: a tangent and a second lobe.
            uint q1 = (uint)mad(1.99218738f, gbExt.y, 0.00392156886f);
            aniso  = mad(saturate(2.00787401f * mad(-0.501960814f, (float)q1, gbExt.y)), 2.0f, -1.0f);
            sssAny = ((((((uint)(255.0f * gbExt.w)) << 8u) + (uint)(255.0f * gbExt.z)) & 32767u) != 0u);
            if (matId == 18u) sssRough = asfloat(matBuf.Load(matBuf_shift + 316u));
            else sssRough = gbSpec.y;
            if (gbSpec.w > 0.0f) flags |= 16u;
        }
        else if (matId == 7u)
        {
            sssAny   = any(gbExt.xyz > 0.0f);
            sssRough = gbExt.w;
            if (gbSpec.w > 0.0f) flags |= 16u;
        }
        else if (matId == 1u)
        {
            Nother = decode_oct24(gbExt.yzw);
            unpack_1bit_coat(gbSpec.w, coatW, coatF0);
            coatRough = gbExt.x;
        }
        else if (matId == 6u)
        {
            float3 Nfuzz = decode_oct_snorm2(mad(gbExt.zw, 2.0f, -1.0f));
            codeDiff = encode_oct24((gbufType == 5u) ? normalize(mad(0.99000001f, N, Nfuzz)) : Nfuzz);
        }
        else if (matId == 2u)
        {
            uint q1 = (uint)mad(1.99218738f, gbExt.y, 0.00392156886f);
            aniso = mad(saturate(2.00787401f * mad(-0.501960814f, (float)q1, gbExt.y)), 2.0f, -1.0f);
            if (gbSpec.w > 0.0f) flags |= 16u;
        }
        else if (matId == 20u)
        {
            sssAny = any(gb0Tex.Load(at).xyz > 0.0f) & (gbExt.w > 0.0f);
            if (gbSpec.w > 0.0f) flags |= 16u;
        }
        else if ((matFlags & 9216u) != 0u)
        {
            // The eye (21, 22) and the car (29).
            uint pixIdx = (uint)mad(asfloat(camBuf.Load(camBuf_shift + 68u)), (float)pix.y, (float)pix.x);
            uint pixBit = asuint(bitBuf[min(pixIdx >> 5u, BUF_MAX_INDEX)].x) & (1u << (pixIdx & 31u));
            uint blendFlag = 0u;
            float3 Ndiff = N;
            auxInvY = 1.0f - gbSpec.w;

            if ((matFlags & 8192u) == 0u)
            {
                uint extR = (uint)(255.0f * gbExt.x);
                uint extG = (uint)(255.0f * gbExt.y);
                uint eyeIdx = ((extG << 8u) & 1792u) | extR;
                blendFlag = (((uint)(255.0f * gbAux.x)) >> 6u) & 1u;
                float irisMask = ((extG & 8u) == 0u) ? gbExt.z : 0.0f;

                float3 eyeT = float3(1.0f, 0.0f, 0.0f);
                float3 eyeB = float3(0.0f, 1.0f, 0.0f);
                float3 eyeN = float3(0.0f, 0.0f, 1.0f);
                float3 Neye = N;
                float4 cb48 = asfloat(cb5568_d(3));
                if (eyeIdx != 2047u)
                {
                    uint eOff = eyeIdx * 32u;
                    float3 eye0 = asfloat(eyeBuf.Load3(raw_off_dyn(eyeBuf_shift, eOff)));
                    float3 eye1 = asfloat(eyeBuf.Load3(raw_off_dyn(eyeBuf_shift, eOff + 12u)));
                    eyeN = eye1;
                    eyeT = normalize_or_zero(eye0 - eye1 * dot(eye0, eye1));
                    eyeB = normalize_or_zero(cross(eye0, eye1));
                    if (gbExt.z < 1.0f)
                    {
                        float2 s = mad(eyeMicroTex.SampleLevel(s0, gbSpec.yz * cb48.w, 0.0f).xy, 2.0f, -1.0f);
                        float3 perturb = (cb48.z * s.x) * eyeT + (cb48.z * s.y) * eyeB;
                        Neye = normalize(mad(perturb, 1.0f - gbExt.z, N));
                    }
                }
                Nwet       = normalize(lerp(Neye, Nwet, wetRaw));
                wetMade    = true;
                wetRaw_out = lerp(cb48.x, cb48.y, wetRaw);
                coatW      = 1.0f;
                coatRough  = rough0;
                Nother     = Neye;

                if ((irisMask > 0.0196078438f) & (eyeIdx != 2047u))
                {
                    float4 cb64 = asfloat(cb5568_d(4));
                    float3 cb80 = asfloat(cb5568_d(5).xyz);
                    float2 dir2 = mad(gbSpec.yz, 2.0f, -1.0f);
                    float3 radial = normalize(eyeT * dir2.x + eyeB * dir2.y);
                    float rPow = exp2(cb80.z * log2(saturate(cb80.x * length(dir2))));
                    float3 w = cb80.y * (-radial - eyeN);
                    float3 irisN = normalize(mad(-rPow, w, w + eyeN));
                    float3 negRad = -radial;
                    Ntangent = normalize(negRad - irisN * dot(negRad, irisN));
                    flags    = matFlags | 2053u;
                    rough0   = cb64.x;
                    aniso    = cb64.y;
                    Nbase    = normalize(lerp(N, irisN, irisMask));
                    Ndiff    = Nbase;
                }
                else
                {
                    flags = matFlags | 1u;
                    Nbase = Neye;
                }
            }
            else
            {
                uint extRBit7 = ((uint)(255.0f * gbExt.x)) & 128u;
                blendFlag = ((extRBit7 | pixBit) != 0u) ? ((((uint)(255.0f * gbAux.x)) >> 6u) & 1u) : 0u;
                float carLerp = 0.0f;
                uint aux16 = ((uint)(255.0f * gbAux.z)) | (((uint)(255.0f * gbAux.w)) << 8u);
                if (((meta & 3u) == 1u) & (aux16 != 65535u))
                {
                    uint w0 = b0.Load(raw_off_dyn(b0_shift, aux16 * 48u + 28u)) >> 16u;
                    uint w1 = b1.Load(min(b1_shift + (w0 * 416u + 356u), RAW_MAX_OFFSET));
                    carLerp = asfloat(b2.Load(raw_off_dyn(b2_shift, w1 * 60u + 52u)));
                }
                carRough = lerp(rough0, gbExt.y, carLerp);
                flags    = matFlags | 16u;
                if (pixBit != 0u)
                {
                    wetRaw_out = asfloat(cb5568_d(3).y) * wetRaw;
                    Nwet       = normalize(lerp(N, Nwet, wetRaw));
                    wetMade    = true;
                }
            }
            if (wetMade & (blendFlag != 0u))
            {
                Nbase = normalize(lerp(Nbase, Nwet, wetRaw));
                Ndiff = normalize(lerp(Ndiff, Nwet, wetRaw));
            }
            codeDiff = encode_oct24(Ndiff);
        }
        else
        {
            // Coats over other things: 13 (with a tangent), 14, 15, 16, 17.
            if (matId != 14u) Nother = ts_hemi_oct_to_world(N, gbExt.zw);
            if ((matId == 15u) | (matId == 16u))
            {
                uint u8 = (uint)(255.0f * gbSpec.w);
                coatW     = (float)(u8 & 15u) * 0.0666666701f;
                coatRough = (float)((u8 >> 4u) & 15u) * 0.0666666701f;
                uint q1   = matId == 15u ? (uint)(255.0f * gbExt.y) : (uint)mad(1.99218738f, gbExt.y, 0.00392156886f);
                coatF0    = (q1 != 0u) ? 0.0799999982f : 0.0399999991f;
            }
            else
            {
                unpack_1bit_coat(gbSpec.w, coatW, coatF0);
                coatRough = matId == 14u ? gbExt.w : gbExt.y;
            }
            if (matId == 13u)
            {
                uint q2 = (uint)mad(3.98437476f, gbExt.x, 0.00392156886f);
                aniso = ((q2 >> 1u) & 1u) != 0u ? -0.800000012f : 0.800000012f;
            }
        }

        float r0 = saturate(roughBias + rough0);
        float r1 = saturate(roughBias + coatRough);
        float wetMask2 = saturate(wetScale * wetRaw_out);
        bool hasBit10 = ((flags >> 10u) & 1u) != 0u;
        bool hasBit3  = ((flags >> 3u) & 1u) != 0u;
        bool hasBit0  = (flags & 1u) != 0u;
        wetEff = hasBit10 ? (wetMask2 * auxInvY) : wetMask2;
        float coatWEff  = hasBit0 ? (coatW * auxInvY) : 0.0f;
        float coatF0Eff = hasBit0 ? coatF0 : 0.0399999991f;
        flags2 = ((auxInvY < 1.0f) && hasBit10) ? (flags & 522239u) : flags;

        float rBase = 0.0f, rSss = 0.0f;
        if ((flags2 & 16384u) == 0u)
        {
            rBase = r0;
            if ((flags2 & 8u) == 0u)
            {
                if ((flags2 & 9344u) == 0u) rBase = lerp(saturate(env1588.x + r0), env1588.y, env1588.z);
            }
            else
            {
                float rOther = sssRough;
                rSss = r0;
                if (((flags2 >> 1u) & 1u) != 0u)
                {
                    rSss   = asfloat(matBuf.Load(matBuf_shift + 312u));
                    rOther = r0;
                }
                if (!under)
                {
                    uint  p448 = matBuf.Load(matBuf_shift + 448u);
                    float p428 = asfloat(matBuf.Load(matBuf_shift + 428u));
                    float lo   = f16tof32(p448);
                    float hi   = f16tof32(p448 >> 16u);
                    float inv  = 1.0f / (hi - lo);
                    inv = select(isinf(inv), abs(inv), inv);
                    float t = saturate(inv * (wetEff - lo));
                    rOther  = 1.0f - min(0.899999976f, mad(p428, t, 1.0f - rOther));
                }
                rBase = lerp(rSss, rOther, auxInvY);
            }
        }
        float rMain = hasBit0 ? lerp(rBase, max(rBase, r1), coatWEff) : rBase;
        rMainOrCar = ((flags2 & 8192u) != 0u) ? carRough : rMain;

        // Which lobe the pixel follows this frame.
        const bool hasWet = wetEff > 0.0f;
        float lots = 0.0f;
        if (hasWet | (coatWEff > 0.0f)) lots = lots_of_lobe(pix);
        bool wetPick = hasWet & ((lots < saturate(5.0f * wetEff)) | hasBit10);
        int  lobeSec = select(wetPick, select(isType2, 3, 0), -1);
        uint lobePri = select(wetPick, select(isType2, 0u, 3u), 0u);
        bool coatPick = ((flags2 & 1025u) == 1u) & (coatWEff > 0.0f) & (lots < saturate(coatWEff + coatWEff));
        bool wetT2 = hasWet & isType2;
        lobePri = select(coatPick, select(wetT2, 3u, select(lobeSec == -1, 2u, lobePri)), lobePri);
        lobeSec = select(coatPick, select(wetT2, 2, select(lobeSec == -1, 0, 2)), lobeSec);
        bool hasSss = hasBit3 & sssAny & (auxInvY > 0.0f) & (under | (wetEff < 1.0f));
        lobe0      = select(hasSss & (lobeSec == -1), 1u, lobePri);
        hasSecLobe = (lobeSec != -1) | hasSss;

        // Its normal and roughness.
        float specR = select(lobe0 == 1u, rSss, select(lobe0 == 2u, r1, rMainOrCar));
        Nspec = select(lobe0 == 2u, Nother, Nbase);
        if (lobe0 == 3u)
        {
            Nspec = Nwet;
            if (!wetMade) Nspec = decode_oct24(gb1Tex.Load(at).xyz);
            specR = 0.0f;
            if (!hasBit10 & hasWet)
            {
                if ((flags2 & 128u) != 0u) specR = mad(-0.399999976f, wetEff, 1.0f);
                else if ((flags2 & 8192u) != 0u)
                {
                    float cw = asfloat(cb5568_d(2).x) * wetEff;
                    specR = lerp(rMain, asfloat(cb5568_d(1).w), saturate(cw * cw));
                }
                else specR = mad(rMain, -(wetEff * wetEff), rMain);
            }
        }
        if ((lobe0 >= 2u) | ((matFlags & 9216u) != 0u)) codeSpec = encode_oct24(Nspec);
        specRough0   = saturate(roughBias + specR);
        specRoughAdj = rough_adjusted(lobe0, wetRaw_out, specRough0);

        // Along a tangent the highlight's normal is bent, if the pixel takes part in the reflections.
        bends = (lobe0 == 0u) & ((flags2 & 4u) != 0u);
        if (bends)
        {
            float3 V = -normalize(ray_of(float2(pix) + 0.5f));
            float  anisoClamped = clamp(aniso, -0.949999988f, 0.949999988f) * auxInvY;
            float3 T = (matFlags & 1024u) != 0u ? Ntangent : tangent_of(at, matId, N);
            float3 A = (anisoClamped < 0.0f) ? T : normalize(cross(T, Nbase));
            float3 bent = cross(cross(A, V), A);
            float  r2 = specRough0 * specRough0;
            float  bendW = saturate(5.0f * (r2 * r2)) * abs(anisoClamped);
            codeBent = encode_oct24(normalize(lerp(Nspec, bent, bendW)));
            uint mTest = (ud[1].z == 1u) ? 30u : matId;
            giWithout = ((mTest == 2u) | (mTest == 30u)) ? 2u : ((mTest == 13u) ? 3u : 1u);
        }
        if ((specRoughAdj < 0.0500000007f) & ((lobe0 - 1u) > 1u))
        {
            if (bright_special(at, matId, flags2, wetEff, under, auxInvY, coatWEff, coatF0Eff)) giWithout |= 128u;
        }
    }

    // Does the pixel take part in the reflections? `open`: the drawing of lots has not decided it yet.
    bool rtFlag = true, open = false;
    float ign = 0.0f;
    const float2 pCenter = float2(pix) + 0.5f;
    if (cb5504_d(31).w != 0u)
    {
        if ((flags2 & 1024u) != 0u) rtFlag = false;
        else if (((flags2 & 128u) == 0u) & (lobe0 != 1u))
        {
            // The part that needs only the roughness comes first: it says yes for all that is rough.
            float4 cb256 = asfloat(cb5504_d(16));
            float2 c2 = (meta & 8u) != 0u ? cb256.xy : cb256.zw;
            ign  = eval_ign(pCenter, (float)((cb5504_d(24).x & 7u) + 4u));
            open = !(saturate(mad(c2.x, specRoughAdj, c2.y)) > ign);
            if (open && cb5504_d(43).z != 0u)
            {
                if ((gbufType == 3u) | ((gbufType == 4u) & ((flags2 & 16u) != 0u) & (specRoughAdj > 0.0f))) open = false;
                else if (under) open = (waterMask2Tex.Load(int3(maskCoord, 0)).x & (1u << (pix.y & 15u))) != 0u;
            }
        }
    }
    [branch] if (WaveActiveAnyTrue(open)) if (open) // (the wave's question keeps the driver from doing this for all)
    {
        float3 ray = ray_of(pCenter);
        bool within = false;
        if (gbufType == 6u)
        {
            float2 planes = asfloat(camBuf.Load2(camBuf_shift + 52u));
            within = eval_planar_frustum(envBuf_shift, planes.y, planes.x, depth, ray);
        }
        if (!within)
        {
            float4 cb736 = asfloat(cb5504_d(46));
            float2 rc = isType2 ? cb736.zw : cb736.xy;
            float4 rtCurve = asfloat((lobe0 == 3u) ? cb5504_d(12) : cb5504_d(19));
            float2 sc = (meta & 8u) != 0u ? rtCurve.xy : rtCurve.zw;
            rtFlag = saturate(mad(dot(-normalize(ray), Nspec) + specRoughAdj, sc.x, sc.y)) * saturate(mad(rc.x, specRoughAdj, rc.y)) > ign;
        }
    }

    uavTab1_96[pix]  = float4(bytes_of(rtFlag & bends ? codeBent : codeSpec), specRough0);
    uavTab1_160[pix] = float4(bytes_of(codeDiff), (float)(((uint)(127.0f * rMainOrCar)) | (flags2 & 128u)) * 0.00392156886f);
    uavTab1_192[pix] = asfloat((lobe0 << 4u) | (hasSecLobe ? 8u : 0u) | (rtFlag ? 4u : giWithout));
}
