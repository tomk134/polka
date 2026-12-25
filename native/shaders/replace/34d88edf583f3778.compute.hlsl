// CS_GeneratePrecisionVolumeDistanceField (34d88edf583f3778), written by hand for 32-lane waves.
// For every cell of a 2x2x16 block: the distance along the view ray to the next of the 15 slices behind it that holds any of the
// precision volume's fog, or the constant "nothing near" where the cell lies behind the scene or no such slice follows.
// Each cell knows its column's slices as bits instead of walking over them; a block that lies behind the scene as a whole, or has no fog in
// reach, is filled without looking further. `precise`: the bits are the original's only without a fused multiply-add.
cbuffer Frame : register(b128, space1) { float4 frame[4096]; }
Texture3D<float> fog : register(t0, space2);
Texture2D<float> sceneDepth : register(t1, space2);
RWTexture3D<float> distanceField : register(u0, space2);

#define SCALE frame[155].w
#define STEP frame[156].z
#define FAR frame[157].x
#define NOTHING frame[65].w

float power(uint z) { precise float p = exp2(SCALE * (STEP * float(z))) - 1.0; return p; }

void put(uint2 at, uint z, uint bits, float here, bool behind)
{
    // bits: from bit 0 on the slices z+1 .. z+15
    float value = NOTHING;
    bits &= 0x7fff;
    if (bits != 0 && !behind) {
        precise float there = FAR * power(z + 1 + firstbitlow(bits));
        precise float apart = there - here;
        if (there != -1.0) value = apart;
    }
    distanceField[uint3(at, z)] = value;
}

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID, uint lane : SV_GroupIndex)
{
    // four columns, of each eight lanes: lane k of a column reads four of its 32 slices and writes two of its 16
    uint column = lane & 3, k = lane >> 2;
    uint2 at = group.xy * 2 + uint2(column & 1, column >> 1);
    uint first = group.z * 16, z = first + 2 * k;
    float depth = sceneDepth.Load(int3(at, 0));
    precise float here0 = FAR * power(z), here1 = FAR * power(z + 1);
    bool behind0 = here0 > depth, behind1 = here1 > depth;
    if (!WaveActiveAllTrue(behind0 && behind1)) {
        uint4 zs = first + 4 * k + uint4(0, 1, 2, 3);
        uint own = 0;
        own |= fog.Load(int4(at, zs.x, 0)) > 0 ? 1u : 0u;
        own |= fog.Load(int4(at, zs.y, 0)) > 0 ? 2u : 0u;
        own |= fog.Load(int4(at, zs.z, 0)) > 0 ? 4u : 0u;
        own |= fog.Load(int4(at, zs.w, 0)) > 0 ? 8u : 0u;
        if (WaveActiveAnyTrue(own != 0)) {
            own <<= 4 * k;
            uint4 all = WaveActiveBitOr(uint4(column == 0 ? own : 0, column == 1 ? own : 0, column == 2 ? own : 0, column == 3 ? own : 0));
            uint bits = all[column] >> 1 >> (2 * k);
            put(at, z, bits, here0, behind0);
            put(at, z + 1, bits >> 1, here1, behind1);
            return;
        }
    }
    distanceField[uint3(at, z)] = NOTHING;
    distanceField[uint3(at, z + 1)] = NOTHING;
}
