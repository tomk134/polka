// 34fb51b8a0312e82 (CS_ScreenProbes_TemporalResolve_ReflectiveCaustics) without the frames before: the bounced light of this frame alone, as the probes
// give it, for Ray Reconstruction to steady (src/render/raw.rs, POLKA_RAW_LIGHT). What the next frame and other passes read is written as ever: depth,
// normal, and that one frame has gone in.
//
//   dxc -T cs_6_6 -E main -HV 2021 -O3 -Qstrip_reflect -Qstrip_debug -DDARNER_PACK_TABLES -Fo raw_light.dxil raw_light.hlsl
//
// After shaders/replace/34fb51b8a0312e82.compute.hlsl, whose registers it takes: Suspect's (from Vodka by skuza, bindings by nerofrizzy) and Tequila's
// work, GPL-3.0.
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer Rooted0 : register(b128, space1) { uint4 cbMain[33]; };
cbuffer Rooted1 : register(b129, space1) { uint4 cbTonemap[43]; };
cbuffer Rooted2 : register(b130, space1) { uint4 cbTile[158]; };
ByteAddressBuffer camBuf     : register(t128, space1);
ByteAddressBuffer expBuf     : register(t130, space1);
ByteAddressBuffer t_tables   : register(t252, space1);
Texture2D<uint4>  tileMaskTex    : register(t6, space2);
Texture2D<uint4>  gbufMatTex     : register(t7, space2);
Texture2D<float4> depthTex       : register(t9, space2);
Texture2D<float4> gbufNormTex    : register(t11, space2);
Texture2D<float4> curTransTex    : register(t12, space2);
Texture2D<uint4>  gbufRoughTex   : register(t14, space2);
Texture2D<uint4>  giFlagsTex     : register(t15, space2);
Texture2D<float4> curSpecTex     : register(t17, space2);
Texture2D<uint4>  curHalfTex     : register(t18, space2);
Texture2D<float4> curDiffTex     : register(t19, space2);
RWTexture2D<float4> outTransP : register(u0, space2);
RWTexture2D<float4> outTransU : register(u1, space2);
RWTexture2D<float4> outDepth  : register(u2, space2);
RWTexture2D<float4> outNormal : register(u3, space2);
RWTexture2D<float4> outMeta   : register(u4, space2);
RWTexture2D<float4> outSpecP  : register(u5, space2);
RWTexture2D<float4> outSpec   : register(u6, space2);
RWTexture2D<float4> outSpecU  : register(u7, space2);

uint begins_early(uint k) { return ((ud[1].z >> (2u * k)) & 3u) << 2u; }
// The three outputs past the eight registers: their slots are in the list of table 1.
uint list_slot(uint entry) { return min(t_tables.Load(((ud[1].y + (entry << 5u)) >> 5u) << 2u) & 0x0fffffffu, 999999u); }

float3 decode_oct(float2 e, out float2 again)
{
    // In this order: where a normal lies on the edge of the square the last bit decides on which side of it.
    again = 0.0f;
    precise float far = abs(e.x) + abs(e.y);
    precise float nz = 1.0f - far;
    precise float t  = saturate(-nz);
    precise float2 xy = e + select(e >= 0.0f, -t, t);
    // The way back gives the same place, but for one on the edge of the square, that can come out on its other side.
    again = select((xy >= 0.0f) == (e >= 0.0f), e, -e) * 0.5f + 0.5f;
    return normalize(float3(xy, nz));
}
uint pack_rgb9e5(float3 rgb)
{
    float3 c = min(max(rgb, 0.0f), 65408.0f);
    float maxC = max(1.52587891e-05f, max(c.x, max(c.y, c.z)));
    uint e = (asuint(maxC) + 125845504u) & 2139095040u;
    float bias = asfloat(e);
    uint r = asuint(bias + c.x) & 511u;
    uint g = asuint(bias + c.y);
    uint b = asuint(bias + c.z);
    return ((e << 4u) + 268435456u) | (b << 18u) | (g << 9u) | r;
}
[WaveSize(32)]
[numthreads(8, 4, 1)]
void main(uint3 dtid : SV_DispatchThreadID)
{
    const uint2 pix = dtid.xy;
    const float4 screen = asfloat(cbMain[1]);
    const uint camBias = begins_early(0u);
    const bool inside = all(float2(pix) <= screen.xy - 1.0f);
    const bool packed = cbMain[2].w != 0u;
    const bool skips = all(cbTile[157].zw != 0u);

    const float depth = depthTex.Load(int3(pix, 0)).x;
    const float3 normRGB = gbufNormTex.Load(int3(pix, 0)).xyz;
    const uint roughWord = gbufRoughTex.Load(int3(pix, 0)).x;
    const uint matFlags = gbufMatTex.Load(int3(pix, 0)).y;
    const uint giFlags = giFlagsTex.Load(int3(pix, 0)).y;
    const float3 light = curDiffTex.Load(int3(pix, 0)).xyz;
    bool lit = inside & (depth != 0.0f);
    if (skips)
        lit = lit && tileMaskTex.Load(int3(pix >> 4u, 0)).x == 0u;

    if (!lit)
    {
        if (inside)
        {
            RWTexture2D<float4> outDiff = ResourceDescriptorHeap[list_slot(packed ? 23u : 22u)];
            outDiff[pix] = 0.0f;
            if (packed)
                outTransP[pix] = 0.0f;
            else
                outTransU[pix] = 0.0f;
            outDepth[pix]  = asfloat(camBuf.Load(camBias + 56u)).xxxx;
            outNormal[pix] = 0.0f;
        }
        return;
    }

    const float2 cam8 = asfloat(camBuf.Load2(camBias + 8u));
    const float linearZ = cam8.x / ((cam8.y + 1.0f) - depth);
    const float2 expCur = asfloat(expBuf.Load2(begins_early(2u)));

    const uint3 n8 = uint3(255.0f * normRGB);
    const uint n24 = n8.x | (n8.y << 8u) | (n8.z << 16u);
    float2 again;
    decode_oct(mad(0.000488400517f, float2(n24 & 4095u, (n24 >> 12u) & 4095u), -1.0f), again);

    const uint matId3 = matFlags & 7u;
    const uint surfaceClass = select((matFlags & 3u) == 1u, 1u, select(matId3 == 2u, 2u, select((matId3 == 3u) | ((matFlags & 64u) != 0u), 3u, 0u)));
    const bool hasSpec  = (giFlags & 4u) != 0u;
    const bool hasTrans = (giFlags & 8u) != 0u;
    const uint rough2Packed = (uint)(0.428571463f * (float)((roughWord >> 4u) & 7u));

    outNormal[pix] = float4(again, 0.0f, 0.0f);
    outDepth[pix]  = select(hasSpec, -linearZ, linearZ).xxxx;
    outMeta[pix]   = asfloat((surfaceClass << 6u) | (rough2Packed << 4u) | 1u).xxxx;

    const bool packedMirror = cbTonemap[42].x != 0u;
    if (hasSpec)
    {
        const float3 mirror = curSpecTex.Load(int3(pix, 0)).xyz * expCur.x * expCur.y;
        if (packedMirror)
            outSpecP[pix] = asfloat(pack_rgb9e5(mirror)).xxxx;
        else
            outSpecU[pix] = float4(mirror, 0.0f);
        outSpec[pix] = float4(mirror, 0.0f);
    }
    const float3 through = hasTrans ? curTransTex.Load(int3(pix, 0)).xyz * expCur.x * expCur.y : 0.0f;
    if (packedMirror)
        outTransP[pix] = select(hasTrans, asfloat(pack_rgb9e5(through)).xxxx, 0.0f);
    else
        outTransU[pix] = float4(through, 0.0f);

    if (((pix.x | pix.y) & 1u) == 0u)
    {
        const uint2 halfPix = pix >> 1u;
        RWTexture2D<float4> outHalf = ResourceDescriptorHeap[list_slot(26u)];
        outHalf[halfPix] = asfloat(curHalfTex.Load(int3(halfPix, 0)).x & 0xffffu).xxxx;
    }

    const float3 diffuse = light * expCur.x * expCur.y;
    RWTexture2D<float4> outDiff = ResourceDescriptorHeap[list_slot(packed ? 23u : 22u)];
    outDiff[pix] = packed ? asfloat(pack_rgb9e5(diffuse)).xxxx : float4(diffuse, 0.0f);
}
