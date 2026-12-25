// 9d1d228b02e56a96, compute: CS_GenerateRayBinOffsets for the rays that are left of a pass.
//
// The program of Tequila (GPL-3.0), here with its views at the registers of our pack (binds.txt).
//
// CS_GenerateRayBinOffsets, the body of 2809db6c31de483d and 9d1d228b02e56a96 (compute). The two differ in where
// their views and numbers lie: each takes them from its tables and calls bin_offsets.
//
// What it does. The rays of a pass are sorted by tile and, inside a tile, into 8 classes: a bin is
// tile * 8 + class. In: the rays of each bin. Out:
// - per bin the rays of the tile's bins before it, in all four components;
// - the list of chunks of up to 32 rays that the traced pass takes one group each from. A bin of n rays has
//   (n + 31) / 32 chunks; chunk c of it holds the place of its first ray, (tile's first place + rays of the
//   tile's bins before + c * 32) & 0x7ffffff, and the last one of a bin also n << 27, so the rays of a last
//   chunk that is not full;
// - the number of chunks, added to a counter, which is also where a group's chunks begin in the list.
// The order of the chunks: class by class, inside a class tile by tile.
//
// Why this file exists. The console does 64 tiles a group, one a lane, and each lane writes its bin's chunks one
// after the other: for each of the 8 classes as many rounds as the fullest bin of the 64 has chunks. A dispatch
// is one or two such groups. On the host that is one wave a group, alone on the card for all its rounds: 67 us
// for 2809db6c31de483d and 27, 4 and 30 us for the three dispatches of 9d1d228b02e56a96 in a native 4K frame on
// an RTX 4080. Here a group has 1024 threads and shares its chunks out among all of them.
//
// The same values at the same places as the console's code. One thing is this file's own: the counter is added
// to once a group, not once a class. A group's chunks were in one piece per class, with those of other groups
// between them in no fixed order; now they are in one piece. With one group in the dispatch nothing differs.
// No wave operation is used, so the size of the host's waves does not matter.

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
cbuffer Numbers : register(b128, space1) { uint4 numbers[4096]; };
Buffer<float4> rays : register(t0, space2);
RWByteAddressBuffer counter : register(u0, space2);
RWBuffer<float4> chunks : register(u1, space2);
RWBuffer<float4> before : register(u2, space2);

// The user-data dword whose upper bits hold where the counter lies in its view.
static const uint2 COUNTER_SHIFT = uint2(2u, 3u);

static const uint MAX_ELEMENT = 134217727u;

static const uint THREADS = 1024u;
static const uint GROUP_TILES = 64u;
static const uint CLASSES = 8u;
static const uint BINS = GROUP_TILES * CLASSES;
static const uint BLOCK = 32u;

// The bins in the order of their chunks: class * 64 + the tile's place in the group.
groupshared uint g_rays[BINS];        // the rays of the bin
groupshared uint g_place[BINS];       // the place of its first ray
groupshared uint g_start[BINS + 1u];  // its first chunk, counted from the group's first; the last: all chunks
groupshared uint g_sum[BINS / BLOCK]; // the chunks of 32 bins
groupshared uint g_base;              // the group's first chunk in the list

void bin_offsets(uint group, uint t, uint tiles, uint tile_rays)
{
    uint first_tile = group * GROUP_TILES;
    if (first_tile >= tiles)
        return;

    if (t < GROUP_TILES)
    {
        uint tile = first_tile + t;
        bool live = tile < tiles;
        uint n[CLASSES];
        uint c;
        [unroll]
        for (c = 0u; c < CLASSES; ++c)
            n[c] = live ? asuint(rays[min(tile * CLASSES + c, MAX_ELEMENT)].x) : 0u;
        uint sum = 0u;
        [unroll]
        for (c = 0u; c < CLASSES; ++c)
        {
            if (live)
                before[min(tile * CLASSES + c, MAX_ELEMENT)] = asfloat(sum.xxxx);
            g_rays[c * GROUP_TILES + t] = n[c];
            g_place[c * GROUP_TILES + t] = tile * tile_rays + sum;
            sum += n[c];
        }
    }
    GroupMemoryBarrierWithGroupSync();

    if (t < BINS / BLOCK)
    {
        uint sum = 0u;
        [unroll]
        for (uint i = 0u; i < BLOCK; ++i)
        {
            g_start[t * BLOCK + i] = sum;
            sum += (g_rays[t * BLOCK + i] + 31u) >> 5u;
        }
        g_sum[t] = sum;
    }
    GroupMemoryBarrierWithGroupSync();

    if (t <= BINS)
    {
        uint sum = 0u;
        for (uint b = 0u; b < t / BLOCK; ++b)
            sum += g_sum[b];
        if (t < BINS)
        {
            g_start[t] += sum;
        }
        else
        {
            uint base = 0u;
            if (sum != 0u)
            {
                counter.InterlockedAdd((ud[COUNTER_SHIFT.x][COUNTER_SHIFT.y] >> 28u) & 12u, sum, base);
            }
            g_start[BINS] = sum;
            g_base = base;
        }
    }
    GroupMemoryBarrierWithGroupSync();

    // Each thread writes a run of chunks that follow each other. The bound (4.2 million chunks a group) and the
    // one on the bin below are for counts that make no sense, as the limit of the translation's loops.
    uint all = g_start[BINS];
    uint run = min((all + THREADS - 1u) / THREADS, 4096u);
    uint i = t * run;
    uint end = min(i + run, all);
    if (i >= end)
        return;
    // The last bin that begins at or before the first of them: bins without rays begin where the next one does.
    uint bin = 0u;
    [unroll]
    for (uint s = BINS / 2u; s != 0u; s >>= 1u)
        if (g_start[bin + s] <= i)
            bin += s;
    uint start = g_start[bin];
    uint next = g_start[bin + 1u];
    uint place = g_place[bin];
    uint count = g_rays[bin];
    uint base = g_base;
    [loop]
    for (; i < end; ++i)
    {
        [loop]
        while (i >= next && bin < BINS - 1u)
        {
            ++bin;
            start = next;
            next = g_start[bin + 1u];
            place = g_place[bin];
            count = g_rays[bin];
        }
        uint v = ((i - start) * 32u + place) & 0x7ffffffu;
        if (i + 1u == next)
            v |= count << 27u;
        chunks[min(base + i, MAX_ELEMENT)] = asfloat(v.xxxx);
    }
}

[numthreads(1024, 1, 1)]
void main(uint3 gid : SV_GroupID, uint t : SV_GroupIndex)
{
    const uint tiles = numbers[min(ud[1].z + 49u, 4095u)].z;
    const uint side = numbers[11].y;
    bin_offsets(gid.x + ud[2].z, t, tiles, side * side);
}
