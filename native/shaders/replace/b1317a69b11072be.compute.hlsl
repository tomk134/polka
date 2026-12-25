// b1317a69b11072be, compute (256 x 1 x 1): a list of tiles sorted by the upper byte of each entry. Offsets are the console
// program's.
//
// From nerofrizzy's program for Whiskey, as VODKA has it (a3afc7a9), and recompdev's reads in eights for Tequila (8917faa), read here against
// the console's code. One group: thread t takes the elements t, t + 256, .. below the count (x of table 1 +0x40 at the user-data dword 6). It
// counts them by their upper byte in group memory (0x70-0xcc), makes sums of what comes before each of the 256 (0xdc-0x1e8), and puts each
// element at the place its count then gives (0x210-0x274): from the buffer of table 1 +0 to that of table 1 +0x20, x in all four. Which of two
// elements with the same byte comes first is open on the console as well.
//
// The console's 0 is a place in group memory that the first group's thread alone starts the sums at (0x170), and another group's elements would
// go to the same places: there is one group, and one that is not the first ends here.
//
// - Each thread asks for eight elements at a time: the group is alone on the card, and with one read under way in each thread it stood waiting for
//   reads. (An index behind the count reads the last element, which is then not used.)
// - The sums need no wave: 16 threads sum 16 counts each, then each thread adds the blocks before its own.
// - The translation opens its lists of views and waits for all memory; here the waits are for group memory, as nothing but it is shared before the
//   last of them. Its walks end after 4096 rounds, these at the count.
//
// Bindings: the translation's (user data b0 space0, dword 5 table 1, dword 6 where the count is, dword 10 the part's first group). With
// DARNER_PACK_TABLES (the native renderer's pack) the views are at the registers that `b1317a69b11072be.compute.tabled` names.

#include "view_heap_layout.hlsli"

cbuffer UserData : register(b0, space0)
{
    uint4 ud[3];
};

#ifdef DARNER_PACK_TABLES
Buffer<float4> source : register(t0, space2);
RWBuffer<float4> target : register(u0, space2);
RWBuffer<float4> counts : register(u1, space2);
#else
ByteAddressBuffer table_lists : register(t252, space1);

uint slot(uint at)
{
    return min(table_lists.Load(((ud[1].y + at) >> 5u) << 2u), NULL_SLOT);
}
#endif

static const uint LAST = 134217727u;
static const uint THREADS = 256u;
static const uint AT_ONCE = 8u;

groupshared uint places[256];
groupshared uint blocks[16];

[numthreads(256, 1, 1)]
void main(uint3 group : SV_GroupID, uint t : SV_GroupIndex)
{
    if (group.x + ud[2].z != 0u)
    {
        return;
    }
#ifndef DARNER_PACK_TABLES
    RWBuffer<float4> counts = ResourceDescriptorHeap[slot(64u)];
#endif
    const uint count = asuint(counts[min(ud[1].z, LAST)].x);
    if (count == 0u)
    {
        return;
    }
#ifndef DARNER_PACK_TABLES
    Buffer<float4> source = ResourceDescriptorHeap[slot(0u)];
    RWBuffer<float4> target = ResourceDescriptorHeap[slot(32u)];
#endif

    places[t] = 0u;
    GroupMemoryBarrierWithGroupSync();

    uint i;
    uint k;
    for (i = t; i < count; i += THREADS * AT_ONCE)
    {
        uint read[AT_ONCE];
        [unroll]
        for (k = 0u; k < AT_ONCE; ++k)
        {
            read[k] = asuint(source[min(min(i + THREADS * k, count - 1u), LAST)].x);
        }
        [unroll]
        for (k = 0u; k < AT_ONCE; ++k)
        {
            if (i + THREADS * k < count)
            {
                InterlockedAdd(places[read[k] >> 24u], 1u);
            }
        }
    }
    GroupMemoryBarrierWithGroupSync();

    if (t < 16u)
    {
        uint sum = 0u;
        [unroll]
        for (uint j = 0u; j < 16u; ++j)
        {
            const uint own = places[(t << 4u) + j];
            places[(t << 4u) + j] = sum;
            sum += own;
        }
        blocks[t] = sum;
    }
    GroupMemoryBarrierWithGroupSync();

    uint before = 0u;
    [loop]
    for (uint b = 0u; b < (t >> 4u); ++b)
    {
        before += blocks[b];
    }
    places[t] += before;
    GroupMemoryBarrierWithGroupSync();

    for (i = t; i < count; i += THREADS * AT_ONCE)
    {
        float read[AT_ONCE];
        [unroll]
        for (k = 0u; k < AT_ONCE; ++k)
        {
            read[k] = source[min(min(i + THREADS * k, count - 1u), LAST)].x;
        }
        [unroll]
        for (k = 0u; k < AT_ONCE; ++k)
        {
            if (i + THREADS * k < count)
            {
                uint place;
                InterlockedAdd(places[asuint(read[k]) >> 24u], 1u, place);
                target[min(place, LAST)] = read[k].xxxx;
            }
        }
    }
}
