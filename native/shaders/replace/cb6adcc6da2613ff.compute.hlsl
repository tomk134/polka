// cb6adcc6da2613ff, compute: CS_ScreenProbes_EvaluateRayRequests_RayBinning. 128 ray requests to a screen probe, 32 to a group (one wave). A ray that
// the probe still wants goes a few steps through the depth of the last frame; where it meets something seen there, its light is taken from the picture and
// the request is marked answered. What is left is counted by direction and tile (the bins the traced rays are sorted into).
// Written by hand from the console's program. The precise and mad are where the console's program has them: the lengths come out the same, but for about one in a million that is half a step off. All 32 requests of a group are of one probe, so the probe decides for the group, the counts of the
// bins are added once to a wave instead of once to a ray, and only a ray that met something pays for the tests of the meeting.
cbuffer User : register(b0, space0) { uint4 user0, user1; };
struct Words { uint4 v[64]; };
ConstantBuffer<Words> pass : register(b128, space1);
ConstantBuffer<Words> scene : register(b129, space1);
ByteAddressBuffer view : register(t128, space1);
ByteAddressBuffer light_scale : register(t129, space1);
ByteAddressBuffer counts : register(t130, space1);
ByteAddressBuffer flags : register(t131, space1);
ByteAddressBuffer last_scale : register(t132, space1);
ByteAddressBuffer materials : register(t0, space2);
ByteAddressBuffer instances : register(t1, space2);
ByteAddressBuffer probes : register(t2, space2);
Texture2D<float4> depth_half : register(t3, space2);
Texture2D<float4> surface : register(t4, space2);
Texture2D<float4> motion : register(t5, space2);
Texture2D<float4> gbuffer_a : register(t6, space2);
Texture2D<float4> depth_a : register(t7, space2);
Texture2D<float4> depth_b : register(t8, space2);
Texture2D<float4> gbuffer_b : register(t9, space2);
Buffer<float4> probe_rays : register(t10, space2);
Buffer<float4> ray_totals : register(t11, space2);
Texture2D<float4> last_depth : register(t12, space2);
Texture2D<float4> normals : register(t13, space2);
Texture2D<float4> last_light : register(t14, space2);
Texture2D<float4> depth_near : register(t15, space2);
RWByteAddressBuffer bins : register(u0, space2);
RWByteAddressBuffer probe_motion : register(u1, space2);
RWBuffer<float4> requests : register(u2, space2);
RWBuffer<float4> lengths : register(u3, space2);
RWBuffer<float4> lights : register(u4, space2);
SamplerState nearest : register(s0, space0);
SamplerState smooth_ : register(s1, space0);

#define SHIFTS user1.w

// The light of a meeting and how far the picture has moved there. True: it was seen in the last frame too, and answers the request.
bool Meeting(float2 uv, float3 at, float line_depth, float3 dir, float2 raster, float2 texel, float3 ax, float3 ay, float3 az, float2 linear_z,
             uint kind, out uint light, out uint moved, out bool moved_counts)
{
    light = 0; moved = 0; moved_counts = false;
    float2 go = motion.SampleLevel(nearest, uv, 0).xy;
    float2 shift = texel * go, was = shift + uv;
    if (!(was.x <= 1 && was.y <= 1 && was.y >= 0 && was.x >= 0)) return false;
    float ny = mad(was.y, -2.0, 1.0), nx = mad(was.x, 2.0, -1.0);
    float4 four = abs(last_depth.GatherRed(nearest, was));
    float far = max(max(max(four.x, four.y), four.z), four.w);
    float3 r0 = asfloat(pass.v[21].xyz), r1 = asfloat(pass.v[22].xyz), r2 = asfloat(pass.v[23].xyz), r3 = asfloat(pass.v[24].xyz);
    float3 way = float3(mad(r0.x, nx, r0.y * ny) + r0.z, mad(r1.x, nx, r1.y * ny) + r1.z, mad(r2.x, nx, r2.y * ny) + r2.z);
    float3 off = mad(-far, way, at) + r3;
    float apart = sqrt(mad(off.z, off.z, mad(off.x, off.x, off.y * off.y)));
    float near = saturate(8.0 * (abs(far - line_depth) * (1.0 / max(asfloat(0x3727C5ACu), far))));
    if (!(min(saturate(apart), near) < 0.5) || pass.v[2].x == 0) return false;

    int2 px = int2(raster * uv);
    float3 raw = normals.Load(int3(px, 0)).xyz;
    uint3 b = uint3(255.0 * raw);
    uint lo = b.y << 8 | b.x, all = b.z << 16 | lo;
    float2 e = mad(float2(lo & 4095, all >> 12 & 4095) * asfloat(0x39800801u), 2.0, -1.0);
    float ex = 1.0 - abs(e.x), nz = ex - abs(e.y), fold = saturate(-nz);
    float2 n2 = e + select(e >= 0, -fold, fold);
    float inv = rsqrt(max(mad(nz, nz, mad(n2.x, n2.x, n2.y * n2.y)), asfloat(0x00800000u)));
    if (mad(nz * inv, dir.z, mad(n2.x * inv, dir.x, (n2.y * inv) * dir.y)) > 0) return false;

    float2 mid = 0.5 + float2(uint2(px));
    float before = asfloat(last_scale.Load(SHIFTS >> 6 & 12));
    float3 seen = last_light.SampleLevel(smooth_, was, 0).xyz;
    float vy = mad(-(texel.y + texel.y), mid.y, 1.0), vx = mad(texel.x + texel.x, mid.x, -1.0);
    float3 line_ = float3(mad(ax.x, vx, mad(ax.y, vy, ax.z)), mad(ay.x, vx, mad(ay.y, vy, ay.z)), mad(az.x, vx, mad(az.y, vy, az.z)));
    float here;
    if ((pass.v[20].y & 1) == 0) here = depth_a.Load(int3(px, 0)).x; else here = asfloat(asuint(depth_b.Load(int3(px, 0)).x) & 0x7fffffffu);
    uint s = asuint(surface.Load(int3(px, 0)).y), low = s & 7;
    float other = 0;
    if (flags.Load(1804 + (SHIFTS >> 4 & 12)) & 0x200000u)
    {
        if (low == 2) other = float(uint(255.0 * gbuffer_a.Load(int3(px, 0)).w) >> 7 & 1);
        else if (low == 0 || (s & 3) == 1)
        {
            uint2 id = uint2(255.0 * gbuffer_b.Load(int3(px, 0)).zw);
            uint material = instances.Load(min((id.y << 8 | id.x) * 48 + 12 + (SHIFTS >> 26 & 12), 2147483584u)) >> 16;
            other = float(materials.Load(material * 32 + 24 + (SHIFTS >> 28 & 12)) & 255) * asfloat(0x3B808081u);
        }
    }
    uint is = other <= 0 ? low : 2;
    if (kind != is)
    {
        float inv_here = linear_z.y + 1.0 - here;
        float d = linear_z.x == 0 ? 0 : linear_z.x * (1.0 / inv_here);
        float3 p = d * line_;
        float4 m0 = asfloat(scene.v[26]), m1 = asfloat(scene.v[27]), m2 = asfloat(scene.v[28]), m3 = asfloat(scene.v[29]);
        float3 c = mad(m2.xyw, p.z, mad(m1.xyw, p.y, m0.xyw * p.x)) + m3.xyw;
        float w = 1.0 / c.z;
        float2 clip = select(c.xy == 0, 0, c.xy * w);
        float2 step_ = mad(float2(-0.5, 0.5), clip, uv - 0.5) + shift;
        moved = uint(255.0 * saturate(16.0 * sqrt(mad(step_.y, step_.y, step_.x * step_.x)))); moved_counts = true;
    }
    float scale = asfloat(light_scale.Load(4 + (SHIFTS & 12)));
    float3 l = min(max(scale * (before * seen), 0.0), 65408.0);
    float top = max(max(max(asfloat(0x37800000u), l.x), l.y), l.z);
    uint e5 = (asuint(top) + 0x07804000u) & 0x7f800000u;
    uint3 q = asuint(asfloat(e5) + l);
    light = q.z << 18 | (e5 << 4) + 0x10000000u | q.y << 9 | (q.x & 511);
    return true;
}

#define BATCH 4
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID, uint thread : SV_GroupIndex)
{
    uint index = (group.x + user1.z) * 32 + thread, probe = index >> 7, ray = index & 127;
    uint2 field = counts.Load2(1796 + (SHIFTS >> 2 & 12));
    if (field.x * field.y * pass.v[31].y <= probe) return;
    uint3 what = probes.Load3(probe * 12 + (SHIFTS >> 24 & 12));
    float z = asfloat(what.y);
    if (!(z >= 0)) return;

    uint request = asuint(requests[index].x);
    bool open = int(request) >= 0;
    if (!WaveActiveAnyTrue(open)) return;
    uint way = request >> 26 & 7;
    uint2 at = uint2(what.x, what.x >> 13) & 8191;
    bool stays = open;
    if (open)
    {
        uint has = asuint(probe_rays[probe].x), total = asuint(ray_totals[has >> 8].x);
        bool sorted_ = (what.x >> 26 & 1) != 0, late = ray > 119, body = ray > 31;
        float part = total != 0 ? float(has & 255) * (1.0 / float(total)) : 1.0;
        bool wanted = sorted_ ? !body || late : !body;
        if (!wanted) wanted = ray - 32 <= uint(part * float(min(pass.v[28].x, total)));
        uint answer = way << 26 | (request & 0x3ffffffu);
        float len = 0; uint light = 0, moved = 0; bool lit = false, moved_counts = false;
        if (!wanted) { answer |= 0x80000000u; stays = false; }
        else if (!(sorted_ && late))
        {
            uint views = SHIFTS << 2 & 12;
            float4 va = asfloat(view.Load4(8 + views)), vb = asfloat(view.Load4(24 + views)), vc = asfloat(view.Load4(40 + views)), vd = asfloat(view.Load4(68 + views));
            float2 linear_z = va.xy, raster = vd.xy, texel = vd.zw;
            float3 ax = float3(va.zw, vb.x), ay = vb.yzw, az = vc.xyz;
            float ny = mad(texel.y * (0.5 + float(at.y)), -2.0, 1.0), nx = mad(texel.x * (0.5 + float(at.x)), 2.0, -1.0);
            float3 from = z * (float3(ax.z, ay.z, az.z) + mad(float3(ax.x, ay.x, az.x), nx, float3(ax.y, ay.y, az.y) * ny));

            // the direction: the octahedron with equal areas
            float2 o = mad(asfloat(0x39000400u) * float2(request & 8191, request >> 13 & 8191), 2.0, -1.0);
            float h = 1.0 - (abs(o.x) + abs(o.y)), r = 1.0 - abs(h);
            precise float turn = asfloat(0x3F490FDBu) * ((abs(o.y) - abs(o.x)) * (1.0 / r) + 1.0);
            turn = asfloat(0x3E22F983u) * turn; turn = r != 0 ? turn * asfloat(0x40C90FDBu) : 0;
            float ring = r * sqrt(mad(-r, r, 2.0)), up = abs(mad(-r, r, 1.0));
            float3 dir = float3(ring * (o.x < 0 ? -abs(cos(turn)) : abs(cos(turn))), ring * (o.y < 0 ? -abs(sin(turn)) : abs(sin(turn))), h < 0 ? -up : up);
            float reach = min(min(z, asfloat(pass.v[10].z) * max(1.0, asfloat(pass.v[30].x) * z * (1.0 / asfloat(scene.v[5].y)))), asfloat(pass.v[10].w));
            float3 to = mad(dir, reach, from);

            // both ends on the picture of the last frame
            float4 m0 = asfloat(scene.v[22]), m1 = asfloat(scene.v[23]), m2 = asfloat(scene.v[24]), m3 = asfloat(scene.v[25]);
            float4 s = m3 + mad(m2, from.z, mad(m1, from.y, m0 * from.x)), t = m3 + mad(m2, to.z, mad(m1, to.y, m0 * to.x));
            precise float3 a = s.xyz * (1.0 / s.w), b = t.xyz * (1.0 / t.w);
            float3 d = b - a;
            float big = max(abs(d.x), abs(d.y));
            float cut = min(1.0, (1.0 - abs(big == abs(d.x) ? a.x : a.y)) * (1.0 / big));
            float3 dt = float3(0.5 * (d.x * cut), -0.5 * (d.y * cut), d.z * cut), t0 = float3(mad(a.x, 0.5, 0.5), mad(a.y, -0.5, 0.5), a.z);

            int steps = int(pass.v[19].w);
            precise float each = 1.0 / float(steps), thick = each * (asfloat(pass.v[19].z) * abs(dt.z));
            float end = 1, under = 0; bool met = false;
            if (steps > 1)
            {
                uint n = (pass.v[2].z & 0xffffffu) * 12616645u + 1013904223u, k = (n & 0xffffffu) * 3110692u + (ray * 12616645u + 1013904223u);
                uint f = (k & 0xffffffu) * 3110692u + n, g = (k & 0xffffffu) * (f & 0xffffffu) + 1026520868u;
                f ^= f >> 12; g ^= g >> 12; k ^= k >> 12;
                precise float t1 = asfloat(0x33800000u) * float(((f & 0xffffffu) * (g & 0xffffffu) + k) & 0xffffffu) * each + each;
                float before = 0;
                // several depths at a time: the reads do not wait for one another
                [loop] for (int i = 1; i < steps && i < 4096; i += BATCH)
                {
                    precise float ts[BATCH]; float over[BATCH]; int j;
                    ts[0] = t1; [unroll] for (j = 1; j < BATCH; j++) ts[j] = each + ts[j - 1];
                    [unroll] for (j = 0; j < BATCH; j++) over[j] = depth_half.SampleLevel(nearest, mad(dt.xy, ts[j], t0.xy), 0).x;
                    [unroll] for (j = 0; j < BATCH; j++) over[j] = mad(dt.z, ts[j], t0.z) - over[j];
                    [unroll] for (j = 0; j < BATCH; j++) if (!met && i + j < steps)
                    {
                        if (under == 0 && over[j] < 0) under = ts[j];
                        if (abs(thick + over[j]) < thick)
                        {
                            met = true;
                            precise float back = i + j == 1 ? -over[j] * (1.0 / max(asfloat(0x38D1B717u), -over[j])) : -over[j] * (1.0 / max(asfloat(0x38D1B717u), before - over[j]));
                            end = saturate(back) * -each + ts[j];
                        }
                        before = over[j];
                    }
                    if (met) break;
                    t1 = each + ts[BATCH - 1];
                }
            }
            end = saturate(end);
            float near_z = 0;
            if (met)
            {
                float4 four = depth_near.GatherRed(nearest, mad(dt.xy, end, t0.xy));
                near_z = min(min(min(four.x, four.y), four.z), four.w);
                met = abs(near_z - mad(dt.z, end, t0.z)) < thick;
            }
            if (!met && under > 0) end = max(0.0, -2.0 * each + under);
            float3 stop = mad(dt, end, t0);
            precise float line_depth = linear_z.x * (1.0 / (linear_z.y + 1.0 - (met ? near_z : stop.z)));
            if (met)
            {
                if (Meeting(stop.xy, from, line_depth, dir, raster, texel, ax, ay, az, linear_z, what.z >> 24, light, moved, moved_counts)) { answer |= 0x40000000u; stays = false; lit = true; }
            }
            else
            {
                float x = mad(stop.x, 2.0, -1.0), y = mad(1.0 - stop.y, 2.0, -1.0);
                float3 off = mad(float3(ax.x, ay.x, az.x), x, mad(float3(ax.y, ay.y, az.y), y, float3(ax.z, ay.z, az.z))) * line_depth - from;
                precise float len2 = sqrt(mad(off.z, off.z, mad(off.y, off.y, off.x * off.x))); len = len2;
            }
        }
        lengths[index] = len;
        if (lit) lights[index] = float4(asfloat(light), 0, 0, 0);
        if (moved_counts) { uint old; probe_motion.InterlockedMax(probe * 4 + (SHIFTS >> 20 & 12), moved, old); }
        if (answer != request) requests[index] = asfloat(answer);
    }
    // the bins: the wave counts its eight directions, the first eight lanes add them
    uint2 sums = WaveActiveSum(stays ? uint2(way < 4 ? 1u << way * 8 : 0, way < 4 ? 0 : 1u << (way - 4) * 8) : 0);
    uint lane = WaveGetLaneIndex();
    if (lane < 8)
    {
        uint n = (lane < 4 ? sums.x : sums.y) >> (lane & 3) * 8 & 255;
        if (n != 0)
        {
            uint2 tile = at / pass.v[4].z >> 4; uint old;
            bins.InterlockedAdd((((pass.v[9].x * tile.y + tile.x) * 8 | lane) << 2) + (SHIFTS >> 22 & 12), n, old);
        }
    }
}
