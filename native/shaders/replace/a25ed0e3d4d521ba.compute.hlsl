// a25ed0e3d4d521ba, compute (4 x 4 x 4): one step towards the pressure of a fluid on a grid. Offsets are the console
// program's.
//
// From nerofrizzy's program for Whiskey, as VODKA has it (a3afc7a9), read here against the console's code. A group takes a block of 4 x 4 x 4
// cells and the six faces around it (x of the texture of table 1 +0x40) into group memory: a cell in 6 x 6 x 6 dwords, 36 (x + 1) + 6 (y + 1) +
// z + 1 (0x70-0x148). A cell whose own value is no number is a wall and stays as it is (0x154). Every other takes the values of its six
// neighbours, its own for a neighbour that is none, and stores (their sum - h h d) / 6 in x, z and w of the texture of table 1 +0x20, with that
// texture's y as it was: d is y of the first texture, h the dword at +0xa8 of the constants of table 1 +0 (0x1d0-0x290).
//
// The console has one wave of 64 lanes and no barrier: a lane reads what the others wrote. The translation puts a barrier before each of the
// three writes and one before the reads, as it cannot know that the writes go to places of their own; here the last is the only one. The six are
// added in the console's order.
//
// Bindings: the translation's (user data b0 space0, dword 5 table 1). With DARNER_PACK_TABLES (the native renderer's pack) the views are at the
// registers that `a25ed0e3d4d521ba.compute.tabled` names, and dword 7 says how early the raw one begins, in dwords.

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0)
{
    uint4 ud[2];
};

#ifdef DARNER_PACK_TABLES
ByteAddressBuffer constants : register(t128, space1);
RWTexture3D<float4> source : register(u0, space2);
RWTexture3D<float4> target : register(u1, space2);

float spacing()
{
    return asfloat(constants.Load(168u + ((ud[1].w & 3u) << 2u)));
}
#else
ByteAddressBuffer table_lists : register(t252, space1);
ByteAddressBuffer view_shifts : register(t253, space1);

uint table_word(uint at)
{
    return table_lists.Load(((ud[1].y + at) >> 5u) << 2u);
}

float spacing()
{
    uint e = table_word(0u);
    bool in_heap = (e >> 31u) != 0u;
    uint shift = in_heap ? (e << 4u) : view_shifts.Load(min(e, 2097151u) << 2u);
    uint at = shift + 168u;
    ByteAddressBuffer constants = ResourceDescriptorHeap[min(in_heap ? HEAP_VIEW_SLOT : e, NULL_SLOT)];
    return asfloat(constants.Load(min((at < shift) ? 168u : at, 2147483584u)));
}
#endif

groupshared float cells[216];

[WaveSize(32)]
[numthreads(4, 4, 4)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID)
{
#ifndef DARNER_PACK_TABLES
    RWTexture3D<float4> source = ResourceDescriptorHeap[min(table_word(64u), NULL_SLOT)];
#endif
    const int3 first = int3(group << 2u) + 1;
    const int3 local = int3(thread);
    const int3 p = first + local;

    const float2 own = source[p].xy;
    const uint center = (thread.x + 1u) * 36u + (thread.y + 1u) * 6u + (thread.z + 1u);
    cells[center] = own.x;

    // The faces along x and y: 64 cells, one a thread.
    const int side = ((thread.y & 1u) != 0u) ? 4 : -1;
    const int3 face = (thread.y < 2u) ? int3(local.x, side, local.z) : int3((thread.y < 3u) ? -1 : 4, local.x, local.z);
    cells[uint(face.x + 1) * 36u + uint(face.y + 1) * 6u + uint(face.z + 1)] = source[first + face].x;

    // Those along z: 32.
    if (thread.z < 2u)
    {
        const int z = (thread.z == 0u) ? -1 : 4;
        cells[(thread.x + 1u) * 36u + (thread.y + 1u) * 6u + uint(z + 1)] = source[first + int3(local.x, local.y, z)].x;
    }

    GroupMemoryBarrierWithGroupSync();

    if (isnan(own.x))
    {
        return;
    }

#ifndef DARNER_PACK_TABLES
    RWTexture3D<float4> target = ResourceDescriptorHeap[min(table_word(32u), NULL_SLOT)];
#endif
    const float kept = target[p].y;
    const float h = spacing();

    const float xm = cells[center - 36u];
    const float xp = cells[center + 36u];
    const float ym = cells[center - 6u];
    const float yp = cells[center + 6u];
    const float zm = cells[center - 1u];
    const float zp = cells[center + 1u];
    float sum = (isnan(xp) ? own.x : xp) + (isnan(xm) ? own.x : xm);
    sum += isnan(yp) ? own.x : yp;
    sum += isnan(ym) ? own.x : ym;
    sum += isnan(zp) ? own.x : zp;
    sum += isnan(zm) ? own.x : zm;

    const float next = mad(-(h * h), own.y, sum) * 0.166666672f;
    target[p] = float4(next, kept, next, next);
}
