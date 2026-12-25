// 11bbed94ee7a3243 CS_ReconstructSurfaces (TAA_Utilities): every pixel that moved leaves its depth where it was a frame ago,
// in up to four pixels; the largest value stays.
// Written by hand for an NVIDIA card; the arithmetic is that of project Tequila's version (GPL-3.0).
// Pixels beside each other mostly go to pixels beside each other, so that up to four of a wave leave a value in the same
// place. Here a wave gathers its values in a small picture of its own first and writes that one out: two atomic writes a
// wave in place of four.
#ifndef NULL_SLOT
#define NULL_SLOT 999999u
#endif
cbuffer UserData : register(b0) { uint4 ud[2]; };
cbuffer Parameters : register(b128, space1) { float4 viewport; uint copyDepth; };
ByteAddressBuffer tables : register(t252, space1);
Texture2D<float4> depth : register(t0, space2);
Texture2D<float4> velocity : register(t1, space2);

// 8 x 4 pixels reach 9 x 5; one more each way for those that drift apart
static const uint WIDE = 10, HIGH = 6;
groupshared uint small[2][64];

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint2 pixel : SV_DispatchThreadID, uint l : SV_GroupIndex)
{
    float2 v = velocity.Load(int3(pixel, 0)).xy;
    float2 uv = viewport.zw * v;
    // (-10000, "no motion known", is further than a fifth of the picture too)
    float speed = sqrt(mad(uv.x, uv.x, uv.y * uv.y));
    bool moves = !((abs(v.x) <= 0.01f && abs(v.y) <= 0.01f) || speed == 0 || speed > 0.2f);
    [branch] if (!WaveActiveAnyTrue(moves)) return;

    uint index = min(tables.Load((ud[1].y >> 3) + 8) & 0x0fffffffu, NULL_SLOT);
    float d = 0;
    if (moves) d = depth.Load(int3(pixel, 0)).x;
    if (copyDepth != 0)
    {
        if (moves) { RWTexture2D<float4> copy = ResourceDescriptorHeap[index]; copy[pixel] = d.xxxx; }
        return;
    }

    RWTexture2D<uint> dst = ResourceDescriptorHeap[index];
    uint2 size = uint2(ceil(viewport.xy));
    uint lane = WaveGetLaneIndex(), mine = WaveReadLaneFirst(l) >> 5;
    small[mine][lane] = 0; small[mine][lane + 32] = 0;
    GroupMemoryBarrier();

    uint bits = asuint(d);
    float2 pos = mad(viewport.xy, viewport.zw * ((float2(pixel) + 0.5f) + v), -0.5f);
    float2 whole = floor(pos);
    float2 f = frac(pos), g = 1 - f;
    int2 p = int2(whole);
    int2 base = WaveActiveMin(select(moves, p, 0x7fffffff));
    if (moves)
    {
        uint2 in_ = uint2(p - base);
        bool tl = g.y * g.x > 0.1f, tr = g.y * f.x > 0.1f, bl = f.y * g.x > 0.1f, br = f.y * f.x > 0.1f;
        [branch] if (in_.x < WIDE - 1 && in_.y < HIGH - 1)
        {
            uint at = in_.y * WIDE + in_.x;
            if (tl) InterlockedMax(small[mine][at], bits);
            if (tr) InterlockedMax(small[mine][at + 1], bits);
            if (bl) InterlockedMax(small[mine][at + WIDE], bits);
            if (br) InterlockedMax(small[mine][at + WIDE + 1], bits);
        }
        else
        {
            uint2 q = uint2(p);
            bool x0 = q.x < size.x, y0 = q.y < size.y, x1 = q.x + 1 < size.x, y1 = q.y + 1 < size.y;
            if (tl && x0 && y0) InterlockedMax(dst[q], bits);
            if (tr && x1 && y0) InterlockedMax(dst[q + uint2(1, 0)], bits);
            if (bl && x0 && y1) InterlockedMax(dst[q + uint2(0, 1)], bits);
            if (br && x1 && y1) InterlockedMax(dst[q + 1], bits);
        }
    }
    GroupMemoryBarrier();
    for (uint k = lane; k < WIDE * HIGH; k += 32)
    {
        uint most = small[mine][k];
        uint2 q = uint2(base) + uint2(k % WIDE, k / WIDE);
        if (most != 0 && q.x < size.x && q.y < size.y) InterlockedMax(dst[q], most);
    }
}
