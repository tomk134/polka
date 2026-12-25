// 34fb51b8a0312e82, compute: CS_ScreenProbes_TemporalResolve_ReflectiveCaustics. Blends the bounced light of this frame
// (diffuse, reflections, translucent, and a half-size 6-5-5 picture) with that of the frames before.
//
// Same results as the version before it (but for a few diffuse or translucent texels in 100 million, by one step), in
// less time. That one is Suspect's (GPL-3.0; from Vodka by skuza, bindings by
// nerofrizzy, SETTLE from PengVIn, the sign test of the reflections from Darner); the shortcuts for what cannot count
// follow Tequila's (GPL-3.0). What is new:
// - `around` (beside moving things each pixel looks at 49 places): the 14x10 places a group needs are fetched once into
//   group memory, not 49 times a pixel; so is the light from before, where the pixels of the group were close together.
// - The light from before is fetched along with depth, normals and counts, not after them; all of this frame at the start.
// - The half-size shade is not fetched where the count comes out as 1 anyway; reflections not where nothing is blended.
// - `around` comes last, when little else has to be kept.
// The order of some sums and products matters for the last bit (this is history): leave it.
#ifndef DARNER_PACK_TABLES
#error only for the pack: registers as in 34fb51b8a0312e82.compute.tabled
#endif

cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer Rooted0 : register(b128, space1) { uint4 cbMain[33]; };
cbuffer Rooted1 : register(b129, space1) { uint4 cbTonemap[43]; };
cbuffer Rooted2 : register(b130, space1) { uint4 cbTile[158]; };
cbuffer Rooted3 : register(b131, space1) { uint4 cbPrevVP[30]; };
ByteAddressBuffer camBuf     : register(t128, space1);
ByteAddressBuffer prevExpBuf : register(t129, space1);
ByteAddressBuffer expBuf     : register(t130, space1);
ByteAddressBuffer t_tables   : register(t252, space1);
Texture2D<float4> prevSpecTex    : register(t0, space2);
Texture2D<float4> prevDiffTex    : register(t1, space2);
Texture2D<float4> prevTransTex   : register(t2, space2);
Texture2D<float4> expLutTex      : register(t3, space2);
Texture2D<float4> halfDepthAoTex : register(t4, space2);
Texture2D<float4> prevNormTex    : register(t5, space2);
Texture2D<uint4>  tileMaskTex    : register(t6, space2);
Texture2D<uint4>  gbufMatTex     : register(t7, space2);
Texture2D<float4> mvTex          : register(t8, space2);
Texture2D<float4> depthTex       : register(t9, space2);
Texture2D<float4> prevDepthTex   : register(t10, space2);
Texture2D<float4> gbufNormTex    : register(t11, space2);
Texture2D<float4> curTransTex    : register(t12, space2);
Texture2D<float4> prevMetaTex    : register(t13, space2);
Texture2D<uint4>  gbufRoughTex   : register(t14, space2);
Texture2D<uint4>  giFlagsTex     : register(t15, space2);
Texture2D<uint4>  prevHalfTex    : register(t16, space2);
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
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);

uint begins_early(uint k) { return ((ud[1].z >> (2u * k)) & 3u) << 2u; }
// The three outputs past the eight registers: their slots are in the list of table 1.
uint list_slot(uint entry) { return min(t_tables.Load(((ud[1].y + (entry << 5u)) >> 5u) << 2u) & 0x0fffffffu, 999999u); }

static const float3 LUMA_WEIGHTS = float3(0.212500006f, 0.715399981f, 0.0720999986f);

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
float3 tonemap_fwd(float3 c, float s) { return c / mad(s, dot(c, LUMA_WEIGHTS), 1.0f); }
float3 tonemap_inv(float3 c, float s) { return c / mad(-dot(c, LUMA_WEIGHTS), s, 1.0f); }
float3 weigh_rgb(float4 w, float4 gR, float4 gG, float4 gB)
{
    bool4 pos = (w > 0.0f);
    return float3(dot(select(pos, gR, 0.0f), w), dot(select(pos, gG, 0.0f), w), dot(select(pos, gB, 0.0f), w));
}

struct View { float4 cam8; float4 cam24; float3 cam40; float4 screen; };

float3 position_at(View v, int2 at, float device)
{
    float2 uv  = ((float2)at + 0.5f) * v.screen.zw;
    float2 ndc = float2(mad(uv.x, 2.0f, -1.0f), mad(uv.y, -2.0f, 1.0f));
    float3 ray = float3(
        mad(v.cam8.z,  ndc.x, mad(v.cam8.w,  ndc.y, v.cam24.x)),
        mad(v.cam24.y, ndc.x, mad(v.cam24.z, ndc.y, v.cam24.w)),
        mad(v.cam40.x, ndc.x, mad(v.cam40.y, ndc.y, v.cam40.z)));
    return ray * (v.cam8.x / ((v.cam8.y + 1.0f) - device));
}

// What `around` looks at, once for the whole group: its pixels and three more on every side.
#define WX 14
#define WY 10
groupshared float g_far[WX * WY];          // how far away; below 0: no light there
// First the light of this frame there, then the light from before around where these pixels were: as the title holds it
// (9 bits a colour and one exponent), that is without loss in half floats.
#define OX 16
#define OY 13
groupshared uint g_light[WX * WY * 3];
uint2  to_half(float3 c) { return uint2(f32tof16(c.x) | (f32tof16(c.y) << 16u), f32tof16(c.z)); }
float3 from_half(uint2 h)  { return float3(f16tof32(h.x), f16tof32(h.x >> 16u), f16tof32(h.y)); }

// The same steps as position_at, those of a row and of a column apart.
float3 row_of(View v, int y)
{
    const float n = mad(((float)y + 0.5f) * v.screen.w, -2.0f, 1.0f);
    return float3(mad(v.cam8.w, n, v.cam24.x), mad(v.cam24.z, n, v.cam24.w), mad(v.cam40.y, n, v.cam40.z));
}
float column_of(View v, int x) { return mad(((float)x + 0.5f) * v.screen.z, 2.0f, -1.0f); }
float3 place(View v, float3 row, float column, float z)
{
    return float3(mad(v.cam8.z, column, row.x), mad(v.cam24.y, column, row.y), mad(v.cam40.x, column, row.z)) * z;
}

float weight_of(View v, float3 row, int x, float far, float3 position, float3 face, float depth)
{
    return saturate(2.0f - abs(dot(place(v, row, column_of(v, x), abs(far)) - position, face)) * 500.0f / depth);
}

void around(View v, int2 pixel, int2 local, float3 light, float3 position, float depth, int2 before, bool old, int2 most, bool skips,
            inout float3 settled, out float3 mean, out float3 spread)
{
    mean   = light;
    spread = 0.0f;
    const int mid = (local.y + 3) * WX + local.x + 3;
    const float3 row = row_of(v, pixel.y);
    const float column = column_of(v, pixel.x);
    const int e = min(2, most.x - pixel.x), w = min(2, pixel.x), s = min(2, most.y - pixel.y), n = min(2, pixel.y);
    float3 sideE = place(v, row, column_of(v, pixel.x + e), abs(g_far[mid + e])) - position;
    float3 sideW = place(v, row, column_of(v, pixel.x - w), abs(g_far[mid - w])) - position;
    float3 sideS = place(v, row_of(v, pixel.y + s), column, abs(g_far[mid + s * WX])) - position;
    float3 sideN = place(v, row_of(v, pixel.y - n), column, abs(g_far[mid - n * WX])) - position;
    float3 a = select(dot(sideE, sideE) < dot(sideW, sideW), sideE, -sideW);
    float3 b = select(dot(sideS, sideS) < dot(sideN, sideN), sideS, -sideN);
    float3 face = cross(a, b);
    float len = dot(face, face);
    const bool flat = len > 0.0f;
    face *= rsqrt(len);

    float3 sum = light;
    float3 squares = light * light;
    float mass = 1.0f;
    if (flat)
    {
        [loop]
        for (int y = -3; y <= 3; ++y)
        {
            const float3 rowY = row_of(v, pixel.y + y);
            [unroll]
            for (int x = -3; x <= 3; ++x)
            {
                const int k = mid + y * WX + x;
                const float far = g_far[k];
                const float weight = weight_of(v, rowY, pixel.x + x, far, position, face, depth);
                if ((weight > 0.0f) & (far > 0.0f) & ((x | y) != 0))
                {
                    const float3 value = asfloat(uint3(g_light[k * 3], g_light[k * 3 + 1], g_light[k * 3 + 2]));
                    sum     += value * weight;
                    squares += value * value * weight;
                    mass    += weight;
                }
            }
        }
        mean   = sum / mass;
        spread = sqrt(max(squares / mass - mean * mean, 0.0f));
    }

    // All pixels of the wave that need it are here again: only now the memory may take the light from before.
    if (WaveActiveAnyTrue(old & flat))
    {
        const uint many = WaveActiveCountBits(true);
        const int2 low  = WaveActiveMin(old ? before : int2(100000, 100000)) - 3;
        const int2 high = WaveActiveMax(old ? before : int2(-100000, -100000)) + 3;
        const uint2 size = uint2(high - low + 1);
        const uint count = size.x * size.y;
        const bool together = all(size <= uint2(OX, OY)) && count <= many * 12u;   // else each fetches its own
        if (together)
        {
            const uint first = WavePrefixCountBits(true);
            GroupMemoryBarrier();
            [loop]
            for (uint pass = 0u; pass < 6u; ++pass)
            {
                const uint k = first + pass * 2u * many, k2 = k + many;
                if (k >= count)
                    break;
                const uint2 p  = uint2(k % size.x, k / size.x);
                const uint2 p2 = uint2(k2 % size.x, k2 / size.x);
                const float3 c  = prevDiffTex.Load(int3(low + int2(p), 0)).xyz;
                const float3 c2 = prevDiffTex.Load(int3(low + int2(p2), 0)).xyz;
                const uint2 h = to_half(c), h2 = to_half(c2);
                const uint o = (p.y * OX + p.x) * 2u, o2 = (p2.y * OX + p2.x) * 2u;
                g_light[o] = h.x;
                g_light[o + 1u] = h.y;
                if (k2 < count)
                {
                    g_light[o2] = h2.x;
                    g_light[o2 + 1u] = h2.y;
                }
            }
            GroupMemoryBarrier();
        }
        const bool ready = WaveActiveAllTrue(together);
        if (old & flat)
        {
            float3 oldSum = settled;
            float3 oldSquares = settled * settled;
            float oldMass = 1.0f;
            const int at = (before.y - low.y) * OX + before.x - low.x;
            [loop]
            for (int y = -3; y <= 3; ++y)
            {
                const float3 rowY = row_of(v, pixel.y + y);
                const int odd = y & 1;
                [unroll]
                for (int i = 0; i < 4; ++i)
                {
                    // Every second place: -3, -1, 1, 3 in the odd rows, -2, 0, 2 in the others, the pixel's own left out.
                    const int x = i * 2 - 2 - odd;
                    const float far = g_far[mid + y * WX + min(x, 3)];
                    const float weight = weight_of(v, rowY, pixel.x + x, far, position, face, depth);
                    const int2 then = before + int2(x, y);
                    if ((weight > 0.0f) & (far > 0.0f) & (x <= 3) & ((x | y) != 0) & all(then >= 0) & all(then <= most))
                    {
                        if (skips && tileMaskTex.Load(int3(then >> 4, 0)).x != 0u)
                            continue;
                        float3 value;
                        [branch]
                        if (ready)
                        {
                            const int o = (at + y * OX + x) * 2;
                            value = from_half(uint2(g_light[o], g_light[o + 1]));
                        }
                        else
                            value = prevDiffTex.Load(int3(then, 0)).xyz;
                        oldSum     += value * weight;
                        oldSquares += value * value * weight;
                        oldMass    += weight;
                    }
                }
            }
            oldSum /= oldMass;
            float3 loose = 0.4f * sqrt(max(oldSquares / oldMass - oldSum * oldSum, 0.0f));
            settled = clamp(settled, oldSum - loose, oldSum + loose);
        }
    }
}

int2 lookout(uint2 group, uint i)
{
    return int2(group) * int2(8, 4) + int2(4, 2) + int2((int)(i & 7u) * 26 - 91, (int)(i >> 3u) * 30 - 45);
}
float4 look_around(View v, float2 mvScale, int2 at)
{
    float4 found = 0.0f;
    if (all(at >= 0) & all(at < int2(v.screen.xy)))
    {
        float2 uv = ((float2)at + 0.5f) * v.screen.zw;
        float device = depthTex.Load(int3(at, 0)).x;
        float2 mv = mvTex.SampleLevel(s0, uv, 0.0f).xy;
        if (device != 0.0f)
        {
            found.xyz = position_at(v, at, device);
            float3 before = found.x * asfloat(cbPrevVP[26].xyw) + found.y * asfloat(cbPrevVP[27].xyw)
                          + found.z * asfloat(cbPrevVP[28].xyw) + asfloat(cbPrevVP[29].xyw);
            float2 still = float2(0.5f, -0.5f) * before.xy / before.z + 0.5f;
            float2 moved = mad(mvScale, mv, uv) - still;
            found.w = smoothstep(1.2f, 3.0f, length(moved * v.screen.xy));
        }
    }
    return found;
}

[WaveSize(32)]
[numthreads(8, 4, 1)]
void main(uint3 dtid : SV_DispatchThreadID, uint3 gid : SV_GroupID, uint gidx : SV_GroupIndex)
{
    const uint2 pix = dtid.xy;
    const float2 pixF = float2(pix);
    View v;
    v.screen = asfloat(cbMain[1]);
    const uint camBias = begins_early(0u);
    v.cam8  = asfloat(camBuf.Load4(camBias + 8u));
    v.cam24 = asfloat(camBuf.Load4(camBias + 24u));
    v.cam40 = asfloat(camBuf.Load3(camBias + 40u));
    const float2 mvScale = asfloat(camBuf.Load2(camBias + 76u));

    const float2 maxCoord = v.screen.xy - 1.0f;
    const int2 most = int2(v.screen.xy) - 1;
    const bool inside = !((pixF.x > maxCoord.x) | (pixF.y > maxCoord.y));
    const uint enableReproj = cbMain[2].x;
    const uint packFlag     = cbMain[2].w;
    const bool skips = all(cbTile[157].zw != 0u);

    float depth = depthTex.Load(int3(pix, 0)).x;
    const float2 uv = saturate((pixF + 0.5f) * v.screen.zw);
    const float2 mv = mvTex.SampleLevel(s0, uv, 0.0f).xy;
    const float3 normRGB   = gbufNormTex.Load(int3(pix, 0)).xyz;
    const uint   roughWord = gbufRoughTex.Load(int3(pix, 0)).x;
    const uint   matFlags  = gbufMatTex.Load(int3(pix, 0)).y;
    const uint   giFlags   = giFlagsTex.Load(int3(pix, 0)).y;
    float3 curDiff = curDiffTex.Load(int3(pix, 0)).xyz;
    bool lit = inside & (depth != 0.0f);
    if (skips)
        lit = lit && tileMaskTex.Load(int3(pix >> 4u, 0)).x == 0u;

    const float linearZ = v.cam8.x / ((v.cam8.y + 1.0f) - depth);
    const float2 ndc = float2(mad(uv.x, 2.0f, -1.0f), mad(uv.y, -2.0f, 1.0f));
    const float3 rayDir = float3(
        mad(v.cam8.z,  ndc.x, mad(v.cam8.w,  ndc.y, v.cam24.x)),
        mad(v.cam24.y, ndc.x, mad(v.cam24.z, ndc.y, v.cam24.w)),
        mad(v.cam40.x, ndc.x, mad(v.cam40.y, ndc.y, v.cam40.z)));
    const float3 pos = rayDir * linearZ;

    // How far the light is held to the neighbours'.
    float near = 0.0f;
    {
        const int2 at = lookout(gid.xy, gidx);
        const float4 found = look_around(v, mvScale, at);
        uint movers = WaveActiveBallot(found.w > 0.0f).x;
        if (movers != 0u)
        {
            float sum = 0.0f;
            [loop]
            for (uint n = 0u; (n < 32u) & (movers != 0u); ++n)
            {
                const uint i = firstbitlow(movers);
                movers &= movers - 1u;
                const float4 mover = WaveReadLaneAt(found, i);
                const float2 there = (float2)WaveReadLaneAt(at, i);
                sum += mover.w * (1.0f - smoothstep(60.0f, 110.0f, length(there - pixF)))
                               * (1.0f - smoothstep(3.0f, 5.0f, length(mover.xyz - pos)));
            }
            near = (1.0f - smoothstep(25.0f, 45.0f, linearZ)) * smoothstep(0.5f, 2.5f, sum);
        }
    }

    const float2 prevUV = mad(mvScale, mv, uv);
    const float2 prevPixF = mad(v.screen.xy, prevUV, -0.5f);
    const bool reprojInBounds = (enableReproj != 0u) &
        (abs(mad(prevUV.x, 2.0f, -1.0f)) < 1.0f) &
        (abs(mad(prevUV.y, -2.0f, 1.0f)) < 1.0f);
    near = select(lit, select(reprojInBounds, near, 1.0f), 0.0f);

    const float2 expCur = asfloat(expBuf.Load2(begins_early(2u)));

    if (WaveActiveAnyTrue(near > 0.0f))
    {
        const int2 corner = int2(gid.xy * uint2(8, 4)) - 3;
        // All fetches first, then what is made of them.
        float  devices[5];
        float3 values[5];
        [unroll]
        for (uint i = 0u; i < 5u; ++i)
        {
            const uint k = gidx + i * 32u;
            const int2 at = corner + int2(k % WX, k / WX);
            devices[i] = depthTex.Load(int3(at, 0)).x;
            values[i]  = curDiffTex.Load(int3(at, 0)).xyz;
        }
        [unroll]
        for (uint j = 0u; j < 5u; ++j)
        {
            const uint k = gidx + j * 32u;
            const int2 at = corner + int2(k % WX, k / WX);
            bool dark = any(at < 0) | any(at > most) | (devices[j] == 0.0f);
            if (skips)
                dark = dark || tileMaskTex.Load(int3(at >> 4, 0)).x != 0u;
            const float far = v.cam8.x / ((v.cam8.y + 1.0f) - devices[j]);
            if (k < WX * WY)
            {
                const uint3 light = asuint(values[j] * expCur.x);
                g_far[k] = select(dark, -far, far);
                g_light[k * 3u]      = light.x;
                g_light[k * 3u + 1u] = light.y;
                g_light[k * 3u + 2u] = light.z;
            }
        }
        GroupMemoryBarrierWithGroupSync();
    }

    if (!lit)
    {
        if (inside)
        {
            if (packFlag != 0u)
            {
                RWTexture2D<float4> outDiffP = ResourceDescriptorHeap[list_slot(23u)];
                outDiffP[pix] = 0.0f;
                outTransP[pix] = 0.0f;
            }
            else
            {
                RWTexture2D<float4> outDiffU = ResourceDescriptorHeap[list_slot(22u)];
                outDiffU[pix] = 0.0f;
                outTransU[pix] = 0.0f;
            }
            outDepth[pix]  = asfloat(camBuf.Load(camBias + 56u)).xxxx;
            outNormal[pix] = 0.0f;
        }
        return;
    }

    curDiff *= expCur.x;

    const uint3 n8 = uint3(255.0f * normRGB);
    const uint n24 = n8.x | (n8.y << 8u) | (n8.z << 16u);
    float2 again;
    const float3 N = decode_oct(mad(0.000488400517f, float2(n24 & 4095u, (n24 >> 12u) & 4095u), -1.0f), again);

    const uint roughBits3 = (roughWord >> 4u) & 7u;
    const uint matId3 = matFlags & 7u;
    const bool isMat1 = (matFlags & 3u) == 1u;
    const bool isMat1Or2 = isMat1 | (matId3 == 2u);
    const uint surfaceClass = select(isMat1, 1u, select(matId3 == 2u, 2u, select((matId3 == 3u) | ((matFlags & 64u) != 0u), 3u, 0u)));
    const bool hasSpec  = (giFlags & 4u) != 0u;
    const bool hasTrans = (giFlags & 8u) != 0u;

    outNormal[pix] = float4(again, 0.0f, 0.0f);
    outDepth[pix]  = select(hasSpec, -linearZ, linearZ).xxxx;

    float4 reprojW = 0.0f;
    float  blendFactor = 0.0f;
    float  specHistFactor = 1.0f;
    float  viewAlign = 0.0f;
    float  specBlend = 0.0f;
    int    effHistCount = 1;
    float  prevExp = 0.0f;
    bool4  prevProbe = false;
    float2 gatherUV = 0.0f;
    float4 dR = 0.0f, dG = 0.0f, dB = 0.0f;
    bool   hasHistory = false;
    float3 prevDiffRaw = 0.0f;

    if (reprojInBounds)
    {
        gatherUV = (floor(prevPixF) + 1.0f) * v.screen.zw;
        const float4 gPrevSigned = prevDepthTex.GatherRed(s0, gatherUV);
        const uint4  gPrevMeta   = asuint(prevMetaTex.GatherRed(s0, gatherUV));
        const float4 gPrevNormX  = prevNormTex.GatherRed(s0, gatherUV);
        const float4 gPrevNormY  = prevNormTex.GatherGreen(s0, gatherUV);
        dR = prevDiffTex.GatherRed(s1, gatherUV);
        dG = prevDiffTex.GatherGreen(s1, gatherUV);
        dB = prevDiffTex.GatherBlue(s1, gatherUV);
        const float4 gPrevDepth = abs(gPrevSigned);
        prevProbe = gPrevSigned < 0.0f;

        // How far the place moved on the screen beside what the camera did.
        const float3 clipXYW = pos.x * asfloat(cbPrevVP[26].xyw) + pos.y * asfloat(cbPrevVP[27].xyw) + pos.z * asfloat(cbPrevVP[28].xyw) + asfloat(cbPrevVP[29].xyw);
        const float2 clipNdc = clipXYW.xy / clipXYW.z;
        const float du = mad(-0.5f, clipNdc.x, prevUV.x - 0.5f);
        const float dv = prevUV.y - mad(clipNdc.y, -0.5f, 0.5f);
        const float uvDiff = sqrt(du * du + dv * dv);
        const float motionFactor = saturate(999.999939f * uvDiff);
        const float normalMotionTerm = saturate(250.0f * uvDiff);

        const float2 cbMain256 = asfloat(cbMain[16].zw);
        const float  depthRejScale = select(motionFactor > 0.5f, cbMain256.x, asfloat(cbMain[7].w));
        const float  normalRejParam = asfloat(cbMain[8].w);

        // Gather order: .w=(0,0), .z=(1,0), .x=(0,1), .y=(1,1).
        const int2 basePos = int2(prevPixF);
        const int2 maxCoordI = int2(maxCoord);
        const bool2 ok0 = and(basePos >= 0, basePos < maxCoordI);
        const bool2 ok1 = and(basePos + 1 >= 0, basePos + 1 < maxCoordI);
        const bool4 tapValid = and(bool4(ok0.x & ok1.y, ok1.x & ok1.y, ok1.x & ok0.y, ok0.x & ok0.y), (gPrevDepth != 0.0f));

        const float invSafeZ = 1.0f / max(9.99999975e-06f, linearZ);
        const float4 dz = gPrevDepth - linearZ;
        const float4 relDz = min(abs(dz), abs(dz + cbMain256.y)) * invSafeZ;
        const uint4  tapClass = gPrevMeta >> 6u;

        float4 disocc = select(tapClass == surfaceClass, saturate(relDz * depthRejScale), 1.0f);
        float accNormalConf = 0.0f;
        if (normalRejParam > 0.0f)
        {
            float4 ex = mad(gPrevNormX, 2.0f, -1.0f);
            float4 ey = mad(gPrevNormY, 2.0f, -1.0f);
            float4 nz = 1.0f - abs(ex) - abs(ey);
            float4 t  = saturate(-nz);
            float4 ox = ex + select(ex >= 0.0f, -t, t);
            float4 oy = ey + select(ey >= 0.0f, -t, t);
            float4 invL = rsqrt(ox * ox + oy * oy + nz * nz);
            float4 ndot = (ox * N.x + oy * N.y + nz * N.z) * invL;
            disocc = select(ndot < 0.75f, 1.0f, disocc);

            float normalMotionScale = normalRejParam * normalMotionTerm;
            float4 nConf = select(tapValid, saturate(100.0f * ((0.00999999978f - normalMotionScale) + ndot)), 0.0f);
            float maxNConf = max(max(nConf.x, nConf.y), max(nConf.z, nConf.w));
            accNormalConf = select((surfaceClass - 1u) < 2u, maxNConf, select(any(tapValid), 1.0f, 0.0f));
        }

        const float2 f = frac(prevPixF);
        const float2 omf = 1.0f - f;
        const float4 bilinW = float4(omf.x * f.y, f.x * f.y, f.x * omf.y, omf.x * omf.y);
        reprojW = select(tapValid, bilinW * (1.0f - disocc), 0.0f);

        const float wSum = reprojW.x + reprojW.y + reprojW.z + reprojW.w;
        if (wSum > 0.0f)
        {
            hasHistory = true;
            reprojW *= 1.0f / wSum;

            const float histSum = dot(reprojW, (float4)(gPrevMeta & 15u));
            const int histCount = (int)mad(histSum, 1.0f, 0.5f) + 1;

            const float4 depthPenalty = mad(-0.5f * saturate(64.0f * relDz), motionFactor, 1.0f);
            const float reprojConf = dot(reprojW, depthPenalty) * accNormalConf;

            const float rough4 = (float)(roughWord & 15u) * 0.0666666701f;
            const float2 cbMain400 = asfloat(cbMain[25].xy);
            const float roughMod4 = select(isMat1Or2 & (cbMain400.x > 0.0f), mad(cbMain400.y, 1.0f - rough4, rough4), rough4);
            specHistFactor = asfloat(cbMain[30].z) * roughMod4;

            float conf = reprojConf;
            if (((matFlags & 23u) != 3u) & (asfloat(cbMain[13].w) > 0.0f) & ((roughWord & 128u) == 0u) & (matId3 != 5u))
            {
                const float3 cbMain512 = asfloat(cbMain[32].xyz);
                const float2 cbMain176 = asfloat(cbMain[11].zw);
                const float rough3 = (float)roughBits3 * 0.142857149f;
                const float prevRough2 = dot(reprojW, (float4)((gPrevMeta >> 4u) & 3u) * 0.333333343f);
                float invDenom = 1.0f / (cbMain176.x - cbMain176.y);
                invDenom = select(isinf(invDenom), abs(invDenom), invDenom);
                const float ramp = (abs(rough3 - prevRough2) - cbMain176.y) * invDenom;
                conf = 0.0f;
                // All that follows can only lower it, and the count is a whole number from 1 to histCount.
                if ((histCount > 1) & (16.0f * reprojConf * specHistFactor >= 1.99f) & (ramp > 0.0f))
                {
                    const float4 gHalfZ  = halfDepthAoTex.GatherGreen(s1, uv);
                    const float4 gHalfAo = halfDepthAoTex.GatherRed(s1, uv);
                    const float2 halfF = frac(mad(cbMain512.xy, uv, -0.5f));
                    const float2 halfOmf = 1.0f - halfF;
                    const float invSafeZ2 = 1.0f / max(0.00100000005f, linearZ);
                    const float4 halfPass = select(abs(gHalfZ - linearZ) * invSafeZ2 < 0.0500000007f, 1.0f, 0.0f);
                    const float4 hw = halfPass * float4(halfF.y * halfOmf.x, halfF.x * halfF.y, halfF.x * halfOmf.y, halfOmf.x * halfOmf.y);
                    const float halfAo = select(any(hw > 0.0f), dot(gHalfAo, hw) / (hw.x + hw.y + hw.z + hw.w), 1.0f);
                    const float ao1 = saturate(halfAo);
                    const float ao2 = ao1 * ao1;
                    const float ao4 = ao2 * ao2;
                    // In here, or the compiler multiplies in another order, and the count is one less now and then.
                    const float roughRamp = saturate(ramp);
                    const float roughMod = mad(cbMain512.z, rough3 - 1.0f, 1.0f);
                    conf = (reprojConf * ao4) * roughRamp * roughMod;
                }
            }

            effHistCount = min((int)max(1.0f, 16.0f * conf * specHistFactor), histCount);
            const int clampedHist = min(select(isMat1Or2, asint(cbMain[8].z), asint(cbMain[8].y)), effHistCount);
            blendFactor = 1.0f - (1.0f / (float)clampedHist);

            if (blendFactor > 0.0f)
            {
                prevExp = asfloat(prevExpBuf.Load(begins_early(1u)));
                if (hasSpec | hasTrans)
                {
                    const float3 pr0 = asfloat(cbMain[21].xyz);
                    const float3 pr1 = asfloat(cbMain[22].xyz);
                    const float3 pr2 = asfloat(cbMain[23].xyz);
                    const float2 prevNdc = float2(mad(prevUV.x, 2.0f, -1.0f), mad(prevUV.y, -2.0f, 1.0f));
                    const float3 prevRay = float3(
                        mad(pr0.x, prevNdc.x, mad(pr0.y, prevNdc.y, pr0.z)),
                        mad(pr1.x, prevNdc.x, mad(pr1.y, prevNdc.y, pr1.z)),
                        mad(pr2.x, prevNdc.x, mad(pr2.y, prevNdc.y, pr2.z)));
                    const float maxPrevDepth = max(max(gPrevDepth.w, gPrevDepth.z), max(gPrevDepth.x, gPrevDepth.y));
                    const float3 prevDir = normalize(prevRay * -maxPrevDepth);
                    const float3 curDir  = normalize(pos);
                    viewAlign = saturate((-dot(curDir, prevDir) - 0.995000005f) * 200.000198f);
                    specBlend = (blendFactor * specHistFactor) * viewAlign;
                }
            }
        }
    }

    const bool blends = blendFactor > 0.0f;
    if (blends)
        prevDiffRaw = weigh_rgb(reprojW, dR, dG, dB);
    const uint rough2Packed = (uint)(0.428571463f * (float)roughBits3);
    outMeta[pix] = asfloat((surfaceClass << 6u) | (rough2Packed << 4u) | (uint)min(15, effHistCount)).xxxx;

    const uint packSpecFlag = cbTonemap[42].x;
    float3 transFinal = 0.0f;
    if (hasSpec | hasTrans)
    {
        const float tonemapScale = asfloat(cbTonemap[9].x) * expLutTex.Load(int3(0, 0, 0)).x;
        if (hasSpec)
        {
            const float3 curSpec = curSpecTex.Load(int3(pix, 0)).xyz * expCur.x;
            float3 tmSpec = tonemap_fwd(curSpec, tonemapScale);
            // Only what the probes gave (sign of the depth before) may be blended here.
            float4 specW = select(prevProbe, reprojW, 0.0f);
            const float specSum = specW.x + specW.y + specW.z + specW.w;
            if ((specBlend > 0.0f) & (specSum > 0.0f))
            {
                const float4 gR = prevSpecTex.GatherRed(s1, gatherUV);
                const float4 gG = prevSpecTex.GatherGreen(s1, gatherUV);
                const float4 gB = prevSpecTex.GatherBlue(s1, gatherUV);
                specW = select(all(prevProbe), specW, specW / specSum);
                const float3 prevSpec = weigh_rgb(specW, gR, gG, gB) * prevExp;
                tmSpec = lerp(tmSpec, tonemap_fwd(prevSpec, tonemapScale), specBlend);
            }
            const float3 specFinal = tonemap_inv(tmSpec, tonemapScale) * expCur.y;
            if (packSpecFlag != 0u)
                outSpecP[pix] = asfloat(pack_rgb9e5(specFinal)).xxxx;
            else
                outSpecU[pix] = float4(specFinal, 0.0f);
            outSpec[pix] = float4(specFinal, 0.0f);
        }
        if (hasTrans)
        {
            float3 transVal = curTransTex.Load(int3(pix, 0)).xyz * expCur.x;
            if (blends)
            {
                float4 gTR = prevTransTex.GatherRed(s1, gatherUV);
                float4 gTG = prevTransTex.GatherGreen(s1, gatherUV);
                float4 gTB = prevTransTex.GatherBlue(s1, gatherUV);
                float4 tw = select((gTR + gTG + gTB) > 0.0f, reprojW, 0.0f);
                float twSum = tw.x + tw.y + tw.z + tw.w;
                if (twSum > 0.0f)
                {
                    bool4 tp = tw > 0.0f;
                    float3 prevTransRaw = float3(dot(select(tp, gTR, 0.0f), tw), dot(select(tp, gTG, 0.0f), tw), dot(select(tp, gTB, 0.0f), tw)) / twSum;
                    if (any(prevTransRaw > 0.0f))
                    {
                        float3 tmTrans     = tonemap_fwd(transVal, tonemapScale);
                        float3 tmPrevTrans = tonemap_fwd(prevTransRaw * prevExp, tonemapScale);
                        tmTrans = lerp(tmTrans, tmPrevTrans, (blendFactor * specHistFactor) * viewAlign);
                        transVal = tonemap_inv(tmTrans, tonemapScale);
                    }
                }
            }
            transFinal = transVal * expCur.y;
        }
    }
    if (packSpecFlag != 0u)
        outTransP[pix] = select(hasTrans, asfloat(pack_rgb9e5(transFinal)).xxxx, 0.0f);
    else
        outTransU[pix] = float4(transFinal, 0.0f);

    if (((pix.x | pix.y) & 1u) == 0u)
    {
        const uint2 halfPix = pix >> 1u;
        const uint cur16 = curHalfTex.Load(int3(halfPix, 0)).x;
        float3 c = float3(
            saturate((float)(cur16 & 63u) * 0.0158730168f),
            saturate((float)((cur16 >> 6u) & 31u) * 0.0322580636f),
            saturate((float)((cur16 >> 11u) & 31u) * 0.0322580636f));
        if (blends)
        {
            const uint prev16 = prevHalfTex.Load(int3(uint2(round(prevPixF * 0.5f)), 0)).x;
            const float3 p = float3(
                saturate((float)(prev16 & 63u) * 0.0158730168f),
                saturate((float)((prev16 >> 6u) & 31u) * 0.0322580636f),
                saturate((float)((prev16 >> 11u) & 31u) * 0.0322580636f));
            c = lerp(c, p, blendFactor);
        }
        const uint packed16 = (uint)(63.0f * saturate(c.x)) | ((uint)(31.0f * saturate(c.y)) << 6u) | ((uint)(31.0f * saturate(c.z)) << 11u);
        RWTexture2D<float4> outHalf = ResourceDescriptorHeap[list_slot(26u)];
        outHalf[halfPix] = asfloat(packed16).xxxx;
    }

    float3 prevDiff = prevDiffRaw * prevExp;
    if (near > 0.0f)
    {
        float3 settled = prevDiffRaw;
        float3 mean;
        float3 spread;
        around(v, int2(pix), int2(pix - gid.xy * uint2(8, 4)), curDiff, pos, linearZ, int2(round(prevPixF)), blends, most, skips, settled, mean, spread);
        settled  = clamp(settled * prevExp, 0.5f * mean - 0.4f * spread, 2.0f * mean + 0.4f * spread);
        prevDiff = max(lerp(prevDiff, settled, near), 0.0f);
        curDiff  = lerp(curDiff, mean, near);
    }
    float3 diffOut = curDiff;
    if (hasHistory)
    {
        float3 prevComp = prevDiff;
        float3 curComp  = curDiff;
        [branch]
        if (any(max(prevDiff, curDiff) > 1.0f))
        {
            prevComp = select(prevDiff > 1.0f, sqrt(prevDiff), prevDiff);
            curComp  = select(curDiff  > 1.0f, sqrt(curDiff),  curDiff);
        }
        float3 blended  = lerp(curComp, prevComp, blendFactor);
        diffOut = select(blended > 1.0f, blended * blended, blended);
    }
    const float3 diffFinal = diffOut * expCur.y;
    if (packFlag != 0u)
    {
        RWTexture2D<float4> outDiffP = ResourceDescriptorHeap[list_slot(23u)];
        outDiffP[pix] = asfloat(pack_rgb9e5(diffFinal)).xxxx;
    }
    else
    {
        RWTexture2D<float4> outDiffU = ResourceDescriptorHeap[list_slot(22u)];
        outDiffU[pix] = float4(diffFinal, 0.0f);
    }
}
