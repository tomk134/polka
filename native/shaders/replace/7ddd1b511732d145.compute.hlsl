// CS_WorldSpaceFogVolumeClusters (7ddd1b511732d145), written by hand.
// For every cell of a grid of cubes round the camera: one bit for each of the (up to 64) fog volumes that may touch it.
// All that depends on the volume alone is worked out once per group, volume i by thread i, instead of once per cell; the group then only
// looks at the volumes that can reach its 4x4x4 cells at all.
cbuffer User : register(b0, space0) { uint4 user[2]; }
cbuffer Frame : register(b128, space1) { float4 frame[4096]; }
ByteAddressBuffer volumes : register(t0, space2);
RWTexture3D<float> clusters : register(u0, space2);

#define GRID 1442u
#define TABLE 1443u     // nine rows per volume

struct Slab { float3 axis; float half_; };
groupshared Slab slabs[64][3];
groupshared uint possible[2];

float over(float a, float b) { return a == 0.0 ? 0.0 : a * rcp(b); }
float3 unit(float3 v) { return v * rsqrt(max(mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)), asfloat(0x00800000u))); }
float along(float3 n, float3 p) { return mad(n.z, p.z, mad(n.x, p.x, n.y * p.y)); }

float2 reach(float3 n, float3 p[8])
{
    float lo = along(n, p[0]), hi = lo;
    [unroll] for (uint i = 1; i < 8; i++) { float d = along(n, p[i]); lo = min(lo, d); hi = max(hi, d); }
    return float2(lo, hi);
}

// The volumes that are no boxes (bit 2 of the flags not set): the nearest point of the cell, taken into the volume's bent space.
bool touchesBent(uint row, float3 cell, float size, float3 middle)
{
    float4 r0 = frame[row + 5], r1 = frame[row + 6], r2 = frame[row + 7], r3 = frame[row + 8];
    float3 d = middle - cell;
    float dd = mad(d.z, d.z, mad(d.x, d.x, d.y * d.y));
    float3 p = mad(d * rsqrt(max(dd, asfloat(0x00800000u))), min(size * 0.5, sqrt(dd)), cell) - middle;
    float x = mad(r2.x, p.z, mad(r1.x, p.y, r0.x * p.x));
    float y = mad(r2.y, p.z, mad(r1.y, p.y, r0.y * p.x));
    float z = mad(r2.z, p.z, mad(r1.z, p.y, r0.z * p.x));
    float k = (r3.z < 0.0 || r3.z > 0.0) ? r3.z : asfloat(953267991u);
    float b = mad(-r3.z, y, mad(r3.y, z, 1.0));
    float t = over(sqrt(mad(4.0 * y, k, b * b)) - b, k + k);
    z = over(z, mad(t, r3.z, 1.0));
    x = over(x, mad(r3.x, z, mad(t, r3.w, 1.0)));
    float far = sqrt(mad(x, x, mad(z, z, t * t)));
    return 0.0 < saturate(mad(r1.w, -far, r1.w)) * saturate(mad(r0.w, -far, r0.w)) * saturate(mad(r2.w, -far, r2.w));
}

[numthreads(4, 4, 4)]
void main(uint3 group : SV_GroupID, uint3 id : SV_DispatchThreadID, uint i : SV_GroupIndex)
{
    float4 grid = frame[GRID];
    uint count = min(uint(grid.z), 64u);
    float step = rcp(grid.x), size = grid.y == 0.0 ? 0.0 : grid.y * step;
    if (i < 2) possible[i] = 0;
    GroupMemoryBarrierWithGroupSync();
    if (i < count) {
        uint row = TABLE + 9 * i;
        float4 head = frame[row], flags = frame[row + 1];
        bool may = true;
        if (asuint(flags.w) & 4u) {
            uint at = i * 136 + ((user[1].z >> 28) & 12u);
            float3 K = volumes.Load<float3>(at), n0 = volumes.Load<float3>(at + 16), n1 = volumes.Load<float3>(at + 32);
            float4 A = volumes.Load<float4>(at + 48), B = volumes.Load<float4>(at + 64), D = volumes.Load<float4>(at + 80), h = volumes.Load<float4>(at + 96);
            float3 T = float3(A.w, B.w, D.w);
            float a1 = h.w + (h.x + 1.0), a2 = (h.x + 1.0) - h.w, a3 = h.w + (1.0 - h.x), a4 = (1.0 - h.x) - h.w;
            float b1 = h.y + 1.0, b2 = 1.0 - h.y, d1 = 1.0 - h.z, d2 = h.z + 1.0;
            float3 p[8];
            p[0] = (T + mad(D.xyz, d1, mad(a2, A.xyz, -(B.xyz * b1)))) - K;
            p[1] = (T + mad(D.xyz, d2, mad(B.xyz, b1, A.xyz * a1))) - K;
            p[2] = (T + mad(D.xyz, d1, mad(-b1, B.xyz, -(A.xyz * a2)))) - K;
            p[3] = (T + mad(D.xyz, d2, mad(b1, B.xyz, -(A.xyz * a1)))) - K;
            p[4] = (T + mad(-d2, D.xyz, mad(B.xyz, b2, A.xyz * a3))) - K;
            p[5] = (T + mad(-d2, D.xyz, mad(b2, B.xyz, -(A.xyz * a3)))) - K;
            p[6] = (T + mad(-d1, D.xyz, mad(a4, A.xyz, -(B.xyz * b2)))) - K;
            p[7] = (T + mad(-d1, D.xyz, mad(-b2, B.xyz, -(A.xyz * a4)))) - K;
            n0 = unit(n0); n1 = unit(n1);
            float3 c = float3(mad(n1.z, n0.y, -(n0.z * n1.y)), mad(n1.x, n0.z, -(n0.x * n1.z)), mad(n1.y, n0.x, -(n0.y * n1.x)));
            float3 n2 = unit(c);
            Slab s[3];
            float2 r = reach(n0, p); s[0].axis = n0; s[0].half_ = ((size + r.y) - r.x) * 0.5;
            r = reach(n1, p); s[1].axis = n1; s[1].half_ = ((size - r.x) + r.y) * 0.5;
            r = reach(n2, p); s[2].axis = n2; s[2].half_ = ((size - r.x) + r.y) * 0.5;
            // Can the group's block of cells reach it? With room to spare for rounding: what is let through is tested exactly below.
            float3 centre = grid.y * mad(float3(group) * 4.0 + 2.0, step, -0.5) - head.xyz;
            float room = 1e-4 * (abs(grid.y) + abs(centre.x) + abs(centre.y) + abs(centre.z)) + 1e-3, wide = abs(size) * 1.5;
            [unroll] for (uint k = 0; k < 3; k++) {
                float3 n = s[k].axis;
                if (abs(along(n, centre)) > s[k].half_ * 1.0001 + wide * (abs(n.x) + abs(n.y) + abs(n.z)) + room) may = false;
                slabs[i][k] = s[k];
            }
        }
        if (may) InterlockedOr(possible[i >> 5], 1u << (i & 31));
    }
    GroupMemoryBarrierWithGroupSync();
    float3 cell = grid.y * mad(float3(id) + 0.5, step, -0.5);
    uint2 hit = 0;
    [unroll] for (uint w = 0; w < 2; w++) {
        uint left = possible[w], mine = 0;
        [loop] for (uint turn = 0; turn < 32 && left != 0; turn++) {
            uint bit = firstbitlow(left), v = w * 32 + bit, row = TABLE + 9 * v;
            left &= left - 1;
            float3 middle = frame[row].xyz;
            bool on;
            if (asuint(frame[row + 1].w) & 4u) {
                float3 rel = cell - middle;
                on = abs(along(slabs[v][0].axis, rel)) <= slabs[v][0].half_;
                if (on) on = abs(along(slabs[v][1].axis, rel)) <= slabs[v][1].half_ && abs(along(slabs[v][2].axis, rel)) <= slabs[v][2].half_;
            } else on = touchesBent(row, cell, size, middle);
            if (on) mine |= 1u << bit;
        }
        hit[w] = mine;
    }
    clusters[uint3(id.xy, id.z * 2)] = asfloat(hit.x);
    clusters[uint3(id.xy, id.z * 2 + 1)] = asfloat(hit.y);
}
