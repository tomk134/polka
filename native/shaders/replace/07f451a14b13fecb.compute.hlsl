// CS_ComputeMinMax: least and greatest depth of a shadow map. Mip 0 = least of 2x2, mip 1 = of 4x4, mip 2 = of 8x8, and least + greatest of 8x8.
cbuffer User : register(b0) { uint4 user[2]; };
ByteAddressBuffer Slots : register(t252, space1);
Texture2D<float4> Depth : register(t0, space2);
RWTexture2D<float4> Range : register(u0, space2);
RWTexture2D<float4> Mip2 : register(u1, space2);
RWTexture2D<float4> Mip1 : register(u2, space2);
SamplerState Point_ : register(s0);
[WaveSize(32)]
[numthreads(64, 1, 1)]
void main(uint3 group : SV_GroupID, uint i : SV_GroupIndex)
{
    // a wave takes 16x8 texels of mip 0 as four parts of 8x4: each write of the program covers one piece of 8x4 texels side by side
    uint lane = i & 31, h = lane >> 4;
    uint2 base = group.xy * 16 + uint2(0, i >> 5 << 3);
    uint2 in_ = uint2((lane & 1) | (lane >> 1 & 2) | (lane >> 2 & 4), (lane >> 1 & 1) | (lane >> 2 & 2)), j = uint2(lane & 1, lane >> 1 & 1);
    RWTexture2D<float4> Mip0 = ResourceDescriptorHeap[Slots.Load(((user[1].y + 96) >> 5) << 2) & 0xfffffff];
    uint2 size; Mip0.GetDimensions(size.x, size.y);
    size = uint2((size.x - 1 & 0xffff) + 1, (size.y - 1 & 0xffff) + 1);
    float4 low, high;
    [unroll] for (uint k = 0; k < 4; ++k)
    {
        uint2 q = base + in_ + uint2(8 * (k & 1), 4 * (k >> 1));
        float4 g = Depth.Gather(Point_, (float2(q) + .5) / float2(size));
        float2 a = min(g.xy, g.zw), b = max(g.xy, g.zw);
        low[k] = min(a.x, a.y); high[k] = max(b.x, b.y);
        Mip0[q] = low[k];
    }
    low = min(low, QuadReadAcrossX(low)); low = min(low, QuadReadAcrossY(low));
    float low1 = low[lane & 3];
    Mip1[(base >> 1) + j * uint2(4, 2) + (in_ >> 1)] = low1;
    high = max(high, QuadReadAcrossX(high)); high = max(high, QuadReadAcrossY(high));
    float2 r = float2(low1, -high[lane & 3]);
    r = min(r, WaveReadLaneAt(r, WaveGetLaneIndex() ^ 4)); r = min(r, WaveReadLaneAt(r, WaveGetLaneIndex() ^ 8));
    if ((lane & 12) == 0) { uint2 p = (base >> 2) + uint2(j.x * 2 + h, j.y); Range[p] = float4(r.x, -r.y, r.x, r.x); Mip2[p] = r.x; }
}
