// bad01f53f53248e5, compute: CS_MaterialTilesInitial, written by hand.
// One group is a tile of 16x16 pixels. For each pixel: the material class, whether it takes a ray (a bit of the ray mask, or its
// roughness) and whether it is handed to the next pass right away (its number is written to rayClass). For the tile: the classes in it,
// how many rays, one entry in one of two lists of tiles. For each 8x8 pixels: which of 32 depth slices are touched, and the first and
// last light of the depth bins its pixels are in.
//
// Against the translation:
// - 32 threads of 8 pixels (two of the console's quads) in place of 64 of 4: a tile is one wave, so its sums are plain wave operations,
//   and the console's wave of 64 needs no rebuilding: no group memory, no barriers (there were some sixty).
// - The material's flags are never looked up: `1 << material` against one constant for each question.
// - Constants and buffer words are read once, not again for each pixel; the third material texture and its table only for the
//   pixels that ask for them.

#ifdef DARNER_PACK_TABLES
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer C128 : register(b128, space1) { uint4 materialRows[4096]; };
cbuffer C129 : register(b129, space1) { float4 projection[6]; };
cbuffer C130 : register(b130, space1) { uint4 skipRows[158]; };
cbuffer C131 : register(b131, space1) { uint4 listRows[14]; };
cbuffer C132 : register(b132, space1) { float4 modeRows[9]; };
cbuffer C133 : register(b133, space1) { uint4 gridRows[18]; };
ByteAddressBuffer frame : register(t128, space1);
ByteAddressBuffer camera : register(t129, space1);
ByteAddressBuffer rough : register(t130, space1);
ByteAddressBuffer extra : register(t131, space1);
Buffer<uint2> depthBins : register(t0, space2);
Texture2D<uint> rayMask : register(t1, space2);
Buffer<uint> tileBits : register(t2, space2);
Texture2D<uint> skipTiles : register(t3, space2);
Texture2D<float4> gbMaterial : register(t4, space2);
Texture2D<float4> gbKind : register(t5, space2);
Texture2D<float2> tileDepth : register(t6, space2);
Texture2D<float4> gbSmooth : register(t7, space2);
Texture2D<float> depthTex : register(t8, space2);
Texture2D<uint> waterTiles : register(t9, space2);
RWByteAddressBuffer listCounts : register(u0, space2);
RWTexture2D<float> rayClass : register(u1, space2);
RWBuffer<uint> tileList : register(u2, space2);
RWTexture2D<uint> sliceBits : register(u3, space2);
RWTexture2D<uint> tileMaterials : register(u4, space2);
RWTexture2D<uint> firstLight : register(u5, space2);
RWTexture2D<uint> lastLight : register(u6, space2);
RWTexture2D<uint> tileClass : register(u7, space2);
SamplerState nearest : register(s0, space0);
// How early the raw views begin: two bits each.
#define FRAME_AT ((ud[1].z << 2) & 12u)
#define CAMERA_AT (ud[1].z & 12u)
#define ROUGH_AT ((ud[1].z >> 2) & 12u)
#define EXTRA_AT ((ud[1].z >> 4) & 12u)
#define COUNTS_AT ((ud[1].z >> 28) & 12u)
#endif

// Which materials (bit = material) have what the console's flag words say.
static const uint HAS_1024 = 0x00600000u;   // 21 22
static const uint HAS_4096 = 0x0c020100u;   // 8 17 26 27
static const uint HAS_131072 = 0x0c000000u; // 26 27
static const uint HAS_16 = 0x08000020u;     // 5 27
static const uint SPECIAL = 0x181c00a0u;    // 5 7 18 19 20 27 28

// A division as the console has it: times the reciprocal, not contracted with what is around it.
float4 over(float4 a, float4 b) { precise const float4 r = 1.0f / b; precise const float4 v = a * r; return v; }
[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID)
{
    const uint lane = WaveGetLaneIndex();
    // Eight lanes have 8x8 pixels, each of them 4x2.
    const uint2 pixel = group.xy * 16u + uint2(((lane >> 1) & 8u) | ((lane & 1u) << 2), ((lane & 8u)) | (lane & 6u));

    const float4 cam = asfloat(camera.Load4(CAMERA_AT + 68u)); // size, 1 / size
    const float2 planes = asfloat(camera.Load2(CAMERA_AT + 52u));
    const uint2 grid = frame.Load2(FRAME_AT + 1300u);          // slices, pixels in a light tile
    const uint2 maskSize = frame.Load2(FRAME_AT + 900u);
    const float2 every = asfloat(frame.Load2(FRAME_AT + 1608u));
    const bool all = every.x < asfloat(0x3f7fbe77u) || every.y > asfloat(0x3a83126fu);
    const uint2 lightTile = (grid.y & (grid.y - 1u)) == 0u ? pixel >> firstbithigh(grid.y) : pixel / grid.y;

    const float2 at0 = (float2(pixel >> 1) + 0.5f) * (cam.zw + cam.zw);
    const float2 at1 = (float2((pixel >> 1) + uint2(1u, 0u)) + 0.5f) * (cam.zw + cam.zw);
    float4 depth[2];
    depth[0] = abs(depthTex.Gather(nearest, at0));
    depth[1] = abs(depthTex.Gather(nearest, at1));

    const float range = planes.y - planes.x;
    const float product = planes.x * planes.y;

    // ---- the lights' depth slices and bins
    uint slices = 0u, first = 65535u, last = 0u;
    {
        const float reach = f16tof32(depthBins.Load(1024).x);
        const float farthest = tileDepth.Load(int3(lightTile, 0)).y;
        const float far = max(min(farthest, planes.x), min(max(farthest, planes.x), reach));
        const float count = float(grid.x);
        [unroll] for (uint q = 0u; q < 2u; ++q) {
            const float4 z = over(product, mad(range, depth[q], planes.x));
            const uint4 bin = min(uint4(1024.0f * saturate(over(z, reach))), 1023u);
            const uint4 slice = min(uint4(count * saturate(over(z, far))), grid.x - 1u);
            const uint4 bits = uint4(z <= reach) << slice;
            slices |= bits.x | bits.y | bits.z | bits.w;
            [unroll] for (uint i = 0u; i < 4u; ++i) {
                const uint2 lights = depthBins.Load(bin[i]);
                first = min(first, lights.x); last = max(last, lights.y);
            }
        }
    }

    // ---- the materials
    uint materials = 0u, sums = 0u; // sums: rays of the mask, rays by roughness (<< 10), pixels of special materials (<< 20)
    bool take = true;
    if (skipRows[157].z != 0u) take = skipTiles.Load(int3(group.xy, 0)) == 0u;
    if (take && (any(depth[0] > 0.0f) || any(depth[1] > 0.0f))) {
        const float gloss = over(1.0f, asfloat(0x3f010101u) - f16tof32(rough.Load(ROUGH_AT + 504u) >> 16)).x;
        const float2 at[2] = { at0, at1 };
        [unroll] for (uint q = 0u; q < 2u; ++q) {
            const bool4 valid = depth[q] > 0.0f;
            const uint4 id = uint4(255.0f * gbMaterial.GatherAlpha(nearest, at[q])); // the shift takes the low five bits
            const uint4 bit = select(valid, 1u << (id & 31u), 0u);
            const float4 rough4 = saturate(gloss * (1.0f - gbSmooth.GatherAlpha(nearest, at[q])));
            // The gathered pixels: (0,1) (1,1) (1,0) (0,0).
            const uint2 rows = uint2(rayMask.Load(int3(min(maskSize - 1u, uint2(pixel.x + 2u * q, group.y)), 0)),
                                     rayMask.Load(int3(min(maskSize - 1u, uint2(pixel.x + 2u * q + 1u, group.y)), 0))) >> (pixel.y & 14u);
            const bool4 masked = and(valid, (rows.xyyx & uint4(2u, 2u, 1u, 1u)) != 0u);
            const bool4 byRough = and(and(valid, !masked), or((bit & HAS_1024) != 0u, rough4 > 0.0f));
            sums += dot(uint4(masked), 1u) + (dot(uint4(byRough), 1u) << 10);

            bool4 now = and(valid, all);
            const bool4 ranged = (bit & HAS_4096) != 0u;
            if (!all && any(ranged)) {
                const float4 under = projection[5].y * (cam.y * mad(range, depth[q], planes.x));
                const float4 size = over(product, under);
                const float3 limits = asfloat(frame.Load3(FRAME_AT + 1640u));
                const bool4 inside = and(limits.x <= size, limits.z >= size);
                now = and(ranged, !inside);
                const bool4 ask = and(inside, (bit & HAS_131072) != 0u);
                if (any(ask)) {
                    bool dry = waterTiles.Load(int3(lightTile, 0)) == 0u;
                    if (dry) {
                        bool on = asfloat(frame.Load(FRAME_AT + 1624u)) == 1.0f || int(modeRows[8].w) == 0;
                        if (!on) {
                            const float4 e = asfloat(extra.Load4(EXTRA_AT + 300u));
                            on = asfloat(0x38d1b717u) > max(e.w, max(max(e.x, e.y), e.z));
                        }
                        if (!on && (gridRows[17].z & 1u) != 0u) {
                            const uint2 tiles = (uint2(cam.xy) + 15u) >> 4;
                            on = (tileBits.Load(tiles.x * group.y + group.x + ((tiles.x * tiles.y) << 1)) & 1u) == 0u;
                        }
                        dry = on;
                    }
                    if (dry) now = or(now, ask);
                    else {
                        now = or(now, and(ask, masked));
                        const bool4 smooth4 = and(and(ask, !masked), rough4 > asfloat(0x3e99999au));
                        if (any(smooth4)) {
                            uint4 kind = uint4(255.0f * gbKind.GatherAlpha(nearest, at[q]));
                            kind = select((bit & HAS_16) != 0u, kind & 15u, kind);
                            [unroll] for (uint i = 0u; i < 4u; ++i)
                                if (smooth4[i] && materialRows[kind[i] * 3u + 2u].y == 1u) now[i] = true;
                        }
                    }
                }
            }

            const bool4 plus = (bit & HAS_16) != 0u;
            const uint4 left = select(now, select(plus, 1u << 5, 1u), bit);
            materials |= left.x | left.y | left.z | left.w;
            sums += dot(uint4(and((bit & SPECIAL) != 0u, or(!now, plus))), 1u) << 20;
            if (any(now)) {
                const uint4 number = select(masked, 60u, select(byRough, 30u, all ? 90u : 0u)) + select(plus, 5u, 0u);
                const float4 value = asfloat(0x37800080u) * float4(number);
                const uint2 p = pixel + uint2(2u * q, 0u);
                if (now.x) rayClass[p + uint2(0u, 1u)] = value.x;
                if (now.y) rayClass[p + uint2(1u, 1u)] = value.y;
                if (now.z) rayClass[p + uint2(1u, 0u)] = value.z;
                if (now.w) rayClass[p] = value.w;
            }
        }
    }

    // ---- 8x8 pixels: eight lanes (the numbers of the lights have 16 bits)
    [unroll] for (uint step = 1u; step < 8u; step <<= 1) {
        slices |= WaveReadLaneAt(slices, lane ^ step);
        const uint other = WaveReadLaneAt((first << 16) | last, lane ^ step);
        first = min(first, other >> 16); last = max(last, other & 65535u);
    }
    if ((lane & 7u) == 0u) {
        const uint2 to = pixel >> 3;
        sliceBits[to] = slices; firstLight[to] = first; lastLight[to] = last;
    }

    // ---- the tile
    materials = WaveActiveBitOr(materials);
    sums = WaveActiveSum(sums);
    if (lane == 0u) {
        const uint byMask = sums & 1023u, byRoughness = (sums >> 10) & 1023u, list = (sums >> 20) != 0u ? 1u : 0u;
        tileMaterials[group.xy] = materials;
        tileClass[group.xy] = (byMask + byRoughness == 256u ? 0u : all ? 8u : 1u) | (byRoughness != 0u ? 2u : 0u) | (byMask != 0u ? 4u : 0u);
        const uint shift = listRows[13].w != 0u ? 2u : 3u;
        uint place;
        listCounts.InterlockedAdd(list * 32u + COUNTS_AT, 1u << shift, place);
        const uint2 tiles = (uint2(cam.xy) + 15u) >> 4;
        tileList[tiles.x * tiles.y * list + (place >> shift)] = (group.x << 4) | (group.y << 20);
    }
}
