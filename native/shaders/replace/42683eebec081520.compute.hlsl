// CS_InitDepthPyramidWithCpuOcclusion3x3: the first four levels of the depth pyramid. A texel = the least over 3x3 parts of it of the greater of
// the depth drawn there and the least of the CPU's coarse occlusion depths under that part.
cbuffer User : register(b0) { uint4 user[3]; };
ByteAddressBuffer Coarse : register(t128, space1); // size of the coarse depths; its two planes, their product with the projection
ByteAddressBuffer Sizes : register(t129, space1);  // size of the pyramid, of the depths
Texture2D<float4> CoarseDepth : register(t0, space2);
Texture2D<float4> Depth : register(t1, space2);
RWTexture2D<float4> Level2 : register(u0, space2);
RWTexture2D<float4> Level0 : register(u1, space2);
RWTexture2D<float4> Level3 : register(u2, space2);
RWTexture2D<float4> Level1 : register(u3, space2);
SamplerState Point_ : register(s0);
groupshared float half_[2];
float over(float a, float b) { precise float r = b == 0 ? 0 : a * (1 / b); return r; }
static float3 k;
float device(float z) { precise float t = mad(z, -k.z, k.x); precise float d = t - k.y; precise float r = t == 0 ? 0 : t * (1 / d); return r; }
float4 device(float4 z) { precise float4 t = mad(z, -k.z, k.x); precise float4 d = t - k.y; precise float4 r = select(t == 0, 0.f, t * (1 / d)); return r; }

// the least coarse depth under x.x..x.y, y.x..y.y, any size (the translation's own bound is 4096 a side)
float least(uint2 x, uint2 y)
{
    float m = 1; uint i = x.x;
    [loop] for (uint n = 0; n < 64 && i <= x.y; ++n, ++i) { uint j = y.x; [loop] for (uint o = 0; o < 64 && j <= y.y; ++o, ++j) m = min(m, device(CoarseDepth.Load(int3(i, j, 0)).x)); }
    return m;
}

float texel(uint2 p, float2 scale, float2 step_)
{
    float2 f = float2(p), inv = asfloat(user[2].xy);
    precise float2 at = f * asfloat(user[1].zw);
    // the nine depths
    float3 d0, d1, d2; // rows
    // SampleLevel as in the original, not gathers: one position in six lies on a texel's edge, and the card's rounding decides there
    [unroll] for (int i = 0; i < 3; ++i)
    {
        d0[i] = Depth.SampleLevel(Point_, mad(float2(i + .5, .5), inv, at), 0).x;
        d1[i] = Depth.SampleLevel(Point_, mad(float2(i + .5, 1.5), inv, at), 0).x;
        d2[i] = Depth.SampleLevel(Point_, mad(float2(i + .5, 2.5), inv, at), 0).x;
    }
    // the coarse texels under the parts
    precise float2 s0 = f * scale, s1 = mad(scale, f, step_), s2 = mad(step_, 2, s0), t1 = step_ + s1, t2 = step_ + s2;
    uint2 l0 = uint2(s0), h0 = uint2(s1), h1 = uint2(t1), l2 = uint2(s2), h2 = uint2(t2);
    [branch] if (all(h2 <= l0 + 1) && all(h1 <= l0 + 1) && all(l2 >= l0) && all(l2 <= h2) && all(h0 <= h1) && all(l0 <= h0))
    {
        float4 z = device(float4(CoarseDepth.Load(int3(l0, 0)).x, CoarseDepth.Load(int3(l0 + uint2(1, 0), 0)).x, CoarseDepth.Load(int3(l0 + uint2(0, 1), 0)).x, CoarseDepth.Load(int3(l0 + 1, 0)).x));
        z = min(z, 1);
        bool3 lowx = bool3(true, h0.x == l0.x, l2.x == l0.x), lowy = bool3(true, h0.y == l0.y, l2.y == l0.y);
        bool3 highx = uint3(h0.x, h1.x, h2.x) != l0.x, highy = uint3(h0.y, h1.y, h2.y) != l0.y;
        float3 r0 = min(select(lowx, z.x, 1.f), select(highx, z.y, 1.f)), r1 = min(select(lowx, z.z, 1.f), select(highx, z.w, 1.f));
        d0 = max(d0, min(select(lowy.x, r0, 1.f), select(highy.x, r1, 1.f)));
        d1 = max(d1, min(select(lowy.y, r0, 1.f), select(highy.y, r1, 1.f)));
        d2 = max(d2, min(select(lowy.z, r0, 1.f), select(highy.z, r1, 1.f)));
    }
    else
    {
        uint2 x[3] = { uint2(l0.x, h0.x), uint2(h0.x, h1.x), uint2(l2.x, h2.x) }, y[3] = { uint2(l0.y, h0.y), uint2(h0.y, h1.y), uint2(l2.y, h2.y) };
        [unroll] for (int i = 0; i < 3; ++i) { d0[i] = max(d0[i], least(x[i], y[0])); d1[i] = max(d1[i], least(x[i], y[1])); d2[i] = max(d2[i], least(x[i], y[2])); }
    }
    float3 m = min(min(d0, d1), d2);
    return min(min(m.x, m.y), m.z);
}

[numthreads(64, 1, 1)]
[WaveSize(32)]
void main(uint3 group : SV_GroupID, uint i : SV_GroupIndex)
{
    uint lane = WaveGetLaneIndex();
    uint2 size = Coarse.Load2((user[2].z << 2) & 12); uint4 to = Sizes.Load4(user[2].z & 12);
    k = asfloat(Coarse.Load3(((user[2].z << 2) & 12) + 8));
    float2 scale = float2(over(size.x, to.x), over(size.y, to.y)), step_ = float2(over(size.x, to.z), over(size.y, to.w));
    uint2 p = group.xy * 8 + uint2((i & 1) | (i >> 1 & 2) | (i >> 2 & 4), (i >> 1 & 1) | (i >> 2 & 2) | (i >> 3 & 4));
    float m = texel(p, scale, step_);
    Level0[p] = m;
    m = min(m, QuadReadAcrossX(m)); m = min(m, QuadReadAcrossY(m));
    if ((i & 3) == 0) Level1[p >> 1] = m;
    m = min(m, WaveReadLaneAt(m, lane ^ 4)); m = min(m, WaveReadLaneAt(m, lane ^ 8));
    if ((i & 15) == 0) Level2[p >> 2] = m;
    m = min(m, WaveReadLaneAt(m, lane ^ 16));
    if ((i & 31) == 0) half_[i >> 5] = m;
    GroupMemoryBarrierWithGroupSync();
    if (i == 0) Level3[group.xy] = min(half_[0], half_[1]);
}
