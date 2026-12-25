// CS_DownsampleFarDistanceTargetDepth (4e65e4280be47b4b), written by hand.
// Halves the depth buffer (nearest and farthest of the 4x4 texels round the pixel in a checkerboard, as distance), the depth handed on
// from the frame before, and the largest component of the motion of the 2x2 texels under the pixel.
// The original gathers all 4x4 texels, of three textures, for every pixel. Neighbours share them: here each 2x2 texels are gathered once for
// the group (10x10 of them, with the border), and every pixel takes its four from there.
cbuffer User : register(b0, space0) { uint4 user[2]; }
cbuffer Frame : register(b128, space1) { float4 frame[4096]; }
cbuffer View : register(b129, space1) { float4 view_[4096]; }
ByteAddressBuffer target : register(t128, space1);
Texture2D<float> before : register(t0, space2);
Texture2D<float2> second : register(t1, space2);
Texture2D<float> sceneDepth : register(t2, space2);
Texture2D<float4> motion : register(t3, space2);
RWTexture2D<float> outBefore : register(u0, space2);
RWTexture2D<float> outMotion : register(u1, space2);
RWTexture2D<float> outDepth : register(u2, space2);
SamplerState nearestClamp : register(s0, space0);

float least(float4 v) { return min(min(min(v.x, v.y), v.z), v.w); }
float most(float4 v) { return max(max(max(v.x, v.y), v.z), v.w); }
float over(float a, float b) { return a == 0.0 ? 0.0 : a * rcp(b); }
float none(float v) { return (v < 0.0 || v > 0.0) ? v : asfloat(0xffffffffu); }

float depthOf(float2 uv, bool far) { float4 d = sceneDepth.GatherRed(nearestClamp, uv); return far ? most(d) : least(d); }
float beforeOf(float2 uv) { return max(none(most(before.GatherRed(nearestClamp, uv))), none(most(second.GatherGreen(nearestClamp, uv)))); }

// How far the ray of a pixel without depth runs to the sphere round the planet
float sphere(float2 uv, uint shift)
{
    float3 r0 = target.Load<float3>(16 + shift), r1 = target.Load<float3>(28 + shift), r2 = target.Load<float3>(40 + shift);
    float R = frame[145].w, z = view_[12].z;
    float ny = mad(uv.y, -2.0, 1.0), nx = mad(uv.x, 2.0, -1.0);
    float dx = mad(r0.x, nx, mad(ny, r0.y, r0.z)), dy = mad(r1.x, nx, mad(ny, r1.y, r1.z)), dz = mad(r2.x, nx, mad(ny, r2.y, r2.z));
    float a = mad(dz, dz, mad(dx, dx, dy * dy));
    float h = ((R + 1.0) + max(z, 0.0)) - z;
    float b = mad(h, dz, h * dz);
    float c = mad(h, h, -(R * R));
    float root = mad(b, b, (-4.0 * a) * c);
    bool misses = 0.0 > root || a == 0.0;
    root = sqrt(root);
    float t0 = misses ? -1.0 : over(-b - root, a + a), t1 = misses ? -1.0 : over(root - b, a + a);
    return (0.0 > t0 && 0.0 > t1) ? R + R : min(min(R + R, t0), t1);
}

groupshared float sharedDepth[100];
groupshared float sharedBefore[100];

#define BLOCK(at) (uint((at).y) * 10 + uint((at).x))

// block b covers the texels 2b and 2b + 1 of either axis; the ones off the edge repeat the edge's texels, their number counts as 0
void gather(int2 b, float2 perBlock, uint at, bool wantBefore)
{
    float2 uv = (float2(b) + 0.5) * perBlock;
    uint2 n = uint2(max(b, 0));
    sharedDepth[at] = depthOf(uv, (n.x ^ n.y) & 1);
    if (wantBefore) sharedBefore[at] = beforeOf(uv);
}

[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 id : SV_GroupThreadID, uint i : SV_GroupIndex)
{
    uint shift = (user[1].z << 2) & 12;
    float2 nearPlane = target.Load<float2>(8 + shift), halfSize = target.Load<float2>(68 + shift) * 0.5;
    float2 texel = frame[27].xy, plane = frame[26].zw, perBlock = rcp(halfSize);
    bool wantBefore = plane.x != 0.0;
    uint2 at = group.xy * 8 + id.xy;
    float2 uv = texel * (float2(at) + 0.5);
    // The corner between the four blocks: a pixel's middle lies half way between two, and rounding in the last bit says which of them it is.
    int2 e = int2(round(halfSize * uv)), origin = int2(round(halfSize * (texel * (float2(group.xy * 8) + 0.5)))) - 1;
    float speed = max(max(most(motion.GatherRed(nearestClamp, uv)), most(motion.GatherGreen(nearestClamp, uv))), most(motion.GatherBlue(nearestClamp, uv)));
    float d0, d1, d2, d3, old = 0.0;
    if (all(halfSize * texel <= 1.0001)) {
        gather(origin + int2(id.xy) + 1, perBlock, BLOCK(id.xy + 1), wantBefore);
        if (i < 36) {       // the border
            uint2 b = i < 20 ? uint2(i % 10, i < 10 ? 0 : 9) : uint2(i < 28 ? 0 : 9, (i - 20) % 8 + 1);
            gather(origin + int2(b), perBlock, BLOCK(b), wantBefore);
        }
        GroupMemoryBarrierWithGroupSync();
        uint n = min(BLOCK(e - 1 - origin), 88u);
        d0 = sharedDepth[n]; d1 = sharedDepth[n + 1]; d2 = sharedDepth[n + 10]; d3 = sharedDepth[n + 11];
        if (wantBefore) old = max(max(sharedBefore[n], sharedBefore[n + 1]), max(sharedBefore[n + 10], sharedBefore[n + 11]));
    } else {
        float2 lo = (float2(e) - 0.5) * perBlock, hi = (float2(e) + 0.5) * perBlock;
        uint2 l = uint2(max(e - 1, 0)), h = uint2(e);
        d0 = depthOf(lo, (l.x ^ l.y) & 1); d1 = depthOf(float2(hi.x, lo.y), (h.x ^ l.y) & 1);
        d2 = depthOf(float2(lo.x, hi.y), (l.x ^ h.y) & 1); d3 = depthOf(hi, (h.x ^ h.y) & 1);
        if (wantBefore) old = max(max(beforeOf(lo), beforeOf(float2(hi.x, lo.y))), max(beforeOf(float2(lo.x, hi.y)), beforeOf(hi)));
    }
    float depth = ((at.x ^ at.y) & 1) ? max(max(d0, d1), max(d2, d3)) : min(min(d0, d1), min(d2, d3));
    if (depth == 0.0) depth = sphere(uv, shift);
    else depth = over(nearPlane.x, (nearPlane.y + 1.0) - depth);
    outDepth[at] = depth;
    outBefore[at] = wantBefore ? plane.x * rcp((plane.y + 1.0) - old) : 0.0;
    outMotion[at] = speed;
}
