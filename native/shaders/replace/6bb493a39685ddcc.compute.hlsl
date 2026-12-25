// 6bb493a39685ddcc, compute: CS_ScreenProbes_Inject. One group for a screen probe: the light its (up to 128) rays brought is spread over the probe's 8 x 8 directions
// (cosine lobe in an octahedron over the surface's half), with the distance of the nearest-by-angle ray; the first 32 rays also give how much is hidden near by, and what the
// ground fog layer lets through towards the sun.
// Written by hand from the console's program. What the layer's height field says of the ground under the probe is one value for the probe, so eight lanes look at the eight
// cells once instead of every ray at all of them in turn; the rays behind the first 32, which nothing of that needs, only bring their light; the lobe loop reads a ray's
// light only when the ray is inside the lobe. The angle in Around takes the console's own steps (whole turns taken off, though there are none): shorter forms, or precise,
// come out one step of the last bit off, and the lengths written here are read again in the next frame.
cbuffer User : register(b0, space0) { uint4 user0, user1, user2; };
struct Words { uint4 v[176]; };
ConstantBuffer<Words> sky : register(b128, space1);
ConstantBuffer<Words> pass : register(b129, space1);
ConstantBuffer<Words> scene : register(b130, space1);
ConstantBuffer<Words> haze : register(b131, space1);
ByteAddressBuffer light_view : register(t128, space1);
ByteAddressBuffer light_scale : register(t129, space1);
ByteAddressBuffer slots : register(t252, space1);
ByteAddressBuffer world : register(t0, space2);
ByteAddressBuffer probes : register(t1, space2);
Buffer<float4> cells : register(t2, space2);
Buffer<float4> requests : register(t3, space2);
Texture2D<float4> exposure : register(t4, space2);
RWBuffer<float4> out_sky : register(u0, space2);
RWBuffer<float4> out_hidden : register(u1, space2);
RWBuffer<float4> out_far : register(u2, space2);
RWTexture2D<float4> out_length : register(u3, space2);
RWTexture2D<float4> out_light : register(u4, space2);
RWTexture2D<float4> out_packed : register(u5, space2);
SamplerState nearest : register(s0, space0);
SamplerState smooth_ : register(s1, space0);
SamplerComparisonState compare_ : register(s2, space0);

groupshared float4 ray_way[128];
groupshared uint2 ray_light[128];
groupshared uint rays_all, hidden_all, sum_a, sum_b, sum_most;

#define F(x) asfloat(x##u)
uint Slot(uint table, uint entry) { return slots.Load(((table + entry * 32) >> 5) << 2); }
struct Raw { uint heap, at; };
Raw RawView(uint s) { Raw r; r.heap = int(s) < 0 ? 606783u : s & 0xfffffffu; r.at = int(s) < 0 ? s << 4 : s >> 26 & 12; return r; }

float3 Around(float2 o, out float up) // the octahedron with equal areas; the sphere's direction
{
    float h = 1.0 - abs(o.x) - abs(o.y), r = 1.0 - abs(h);
    float turn = F(0x3F490FDB) * mad(abs(o.y) - abs(o.x), 1.0 / r, 1.0);
    turn = r != 0 ? turn : 0;
    turn = mad(turn, F(0x3E22F983), -trunc(F(0x3E22F983) * turn)); turn = (turn - round(turn)) * F(0x40C90FDB);
    float ring = sqrt(mad(-r, r, 2.0)) * r; up = abs(mad(-r, r, 1.0));
    up = h < 0 ? -up : up;
    float3 way = float3((o.x < 0 ? -abs(cos(turn)) : abs(cos(turn))) * ring, (o.y < 0 ? -abs(sin(turn)) : abs(sin(turn))) * ring, up);
    return way;
}
uint Pack(float3 c)
{
    float3 l = min(max(c, 0.0), 65408.0);
    float top = max(max(max(F(0x37800000), l.x), l.y), l.z);
    uint e5 = (asuint(top) + 0x07804000u) & 0x7f800000u;
    uint3 q = asuint(asfloat(e5) + l);
    return q.z << 18 | (e5 << 4) + 0x10000000u | q.y << 9 | (q.x & 511);
}

// The ground the layer lies on, over the probe: the best of the eight cells round it. One lane looks at one cell; every lane gets the answer. -1000: none.
float Ground(float3 at, float3 normal, uint table0, uint table1, uint shift)
{
    float4 m = asfloat(world.Load4(1200 + shift)); float mz = asfloat(world.Load(1292 + shift));
    uint many = world.Load(1836 + shift), step_ = 0;
    float3 p = m.xyz + float3(m.w, m.w, mz) * at;
    [loop] for (; step_ < 64; step_++)
    {
        if (all(abs(p) <= 1.0) || !(many - 1 > step_)) break;
        m = asfloat(world.Load4(1200 + (step_ + 1) * 16 + shift)); mz = asfloat(world.Load(1292 + (step_ + 1) * 16 + shift));
        p = m.xyz + float3(m.w, m.w, mz) * at;
    }
    if (many - 1 == step_ && max(max(abs(p.x), abs(p.y)), abs(p.z)) >= 1.0) return -1000.0;
    uint2 size = world.Load2(1032 + shift); int2 end = world.Load2(1420 + shift); uint2 tile = world.Load2(1360 + shift); uint wide = world.Load(1416 + shift);
    uint i = WaveGetLaneIndex() & 7;
    int3 c = int3(floor((0.5 + 0.5 * p) * float3(size.xxy) - 0.5)) + int3(i >> 2, i >> 1 & 1, i & 1);
    float weight = 0; uint found = 0;
    if ((c.x | c.y | c.z) >= 0 && c.x < end.x && c.y < end.x && c.z < end.y)
    {
        uint cell = asuint(cells[size.y * c.y + c.z + c.x * size.y * size.x + step_ * size.x * size.x * size.y].x);
        uint kind = int(cell) >= 0 ? cell >> 17 & 4095 : 8189;
        if ((cell >> 29 & 1) == 0 && cell != 0xffffffffu) 
        {
            found = cell & 131071;
            if (kind == 0 || kind == 8189)
            {
                float4 o = asfloat(world.Load4(1040 + step_ * 16 + shift)); float oz = asfloat(world.Load(1132 + step_ * 16 + shift));
                float inv = 1.0 / float(size.x);
                float3 q = float3((0.5 + float(c.x)) * inv, (0.5 + float(c.y)) * inv, (0.5 + float(c.z)) * (1.0 / float(size.y)));
                float3 d = o.xyz + float3(o.w, o.w, oz) * (q + q - 1.0) - at;
                float far2 = mad(d.z, d.z, mad(d.y, d.y, d.x * d.x)), far = sqrt(far2), over = 1.0 / far;
                float3 n = select(d == 0, 0, d * over);
                float a = max(abs(n.x), abs(n.y)), b = min(abs(n.x), abs(n.y)), t = b * (1.0 / (F(0x1F800000) + a));
                float turn = t * (F(0x3F22DFBE) + t * (F(0x3BC9C25A) + t * (F(0xBE7D450E) + t * (F(0x3DB4962E) + t * (F(0x3D2BA368) - F(0x3CCDF082) * t)))));
                float r = sqrt(1.0 - abs(n.z)), v = r * (abs(n.x) < abs(n.y) ? F(0x3F7FFFBC) - turn : F(0x36887C4B) + turn), u = r - v;
                float2 uv = n.z > 0 ? float2(1.0 - v, 1.0 - u) : float2(u, v);
                uv = asfloat(asuint(uv) ^ (asuint(0.0 - n.xy) & 0x80000000u));
                float2 in_ = float(wide) * (0.5 + 0.5 * uv), corner = float2((wide + 2) * uint2(cell & 127, cell >> 7 & 1023) + 1);
                Texture2D<float4> depths = ResourceDescriptorHeap[Slot(table0, 57) & 0xfffffffu];
                float4 g = depths.GatherRed(nearest, asfloat(tile) * (corner + in_));
                float4 seen = select(far <= max(0.0, g), 1.0, 0.0);
                float2 part = min(frac(in_ - 0.5), F(0x3F7FFFFF));
                float low = seen.w + part.x * (seen.z - seen.w), high = seen.x + part.x * (seen.y - seen.x);
                float3 e = d * rsqrt(max(far2, F(0x00800000)));
                float facing = max(0.0, normal.z * e.z + (normal.y * e.y + normal.x * e.x)), seen_ = max(0.0, low + part.y * (high - low));
                weight = facing * seen_;
                if (weight < F(0x3E4CCCCD)) weight = weight * (weight * weight * F(0x41C7FFFF));
            }
        }
    }
    float best = WaveActiveMax(weight);
    if (!(best > 0)) return -1000.0;
    uint lane = firstbitlow(WaveActiveBallot(weight == best && WaveGetLaneIndex() < 8).x) & 7;
    Buffer<uint4> heights = ResourceDescriptorHeap[Slot(table1, 2) & 0xfffffffu];
    return f16tof32(heights[WaveReadLaneAt(found, lane)].x & 65535);
}

// What a ray through the layer brings: x how deep, y how dense, z the sun scattered to the probe.
float3 Layer(float3 at, float3 way, float far, float ground, uint table0, uint table1, uint shift)
{
    float base = asfloat(pass.v[12].z), high = max(0.0, at.z - ground - base), t = high == 0 ? 0 : 1.0 / abs(way.z) * high;
    t = max(F(0x38D1B717), t);
    if (!(t < far)) return 0;
    float3 sun = asfloat(world.Load3(236 + shift)), p = mad(t, way, at);
    Raw r = RawView(Slot(table0, 31)); ByteAddressBuffer more = ResourceDescriptorHeap[r.heap];
    float3 area = asfloat(more.Load3(836 + r.at));
    float inv = 1.0 / (area.z - area.x);
    float2 d = float2(p.x - area.x - asfloat(pass.v[12].x), p.y - area.y - asfloat(pass.v[12].y)), uv = d * inv;
    float dense = 0;
    if (uv.x >= 0 && uv.x <= 1 && uv.y >= 0 && uv.y <= 1)
    {
        Texture2D<float4> layer = ResourceDescriptorHeap[Slot(table0, 93) & 0xfffffffu];
        dense = saturate(asfloat(scene.v[118].x) * layer.SampleLevel(smooth_, uv, 0).z);
    }
    float3 result = float3(max(0.0, asfloat(scene.v[172].w) - high), dense, 0);
    if (!(dense > 0)) return result;
    // the sun through the clouds
    float4 s0 = asfloat(sky.v[33]), s1 = asfloat(sky.v[34]), s2 = asfloat(sky.v[35]);
    float3 c = float3(s0.w + mad(s0.z, p.z, mad(s0.y, p.y, s0.x * p.x)), s1.w + mad(s1.z, p.z, mad(s1.y, p.y, s1.x * p.x)), s2.w + mad(s2.z, p.z, mad(s2.y, p.y, s2.x * p.x)));
    float2 e = mad(c.xy, 2.0, -1.0), open = asfloat(world.Load2(580 + shift));
    float3 cloud = 0; float edge = 1;
    if (!(abs(e.x) > 1 || abs(e.y) > 1))
    {
        Texture2D<float4> clouds = ResourceDescriptorHeap[Slot(table0, 89) & 0xfffffffu];
        cloud = clouds.SampleLevel(smooth_, c.xy, 1).xyz; edge = saturate(10.0 * (max(abs(e.x), abs(e.y)) - F(0x3F666666)));
    }
    float lit = saturate(exp2(F(0xBFB8AA3B) * min(cloud.z, max(0.0, mad(cloud.y, c.z, -cloud.x)))) + open.y);
    lit = mad(open.x - lit, edge, lit);
    if (lit > 0)
    {
        if (sky.v[3].w == 0) lit = 0;
        else
        {
            float3 q = float3(mad(asfloat(sky.v[2].x), p.z, mad(asfloat(sky.v[1].x), p.y, asfloat(sky.v[0].x) * p.x)), mad(asfloat(sky.v[2].y), p.z, mad(asfloat(sky.v[1].y), p.y, asfloat(sky.v[0].y) * p.x)),
                              mad(asfloat(sky.v[2].z), p.z, mad(asfloat(sky.v[1].z), p.y, asfloat(sky.v[0].z) * p.x)));
            float half_ = 0.5 - asfloat(sky.v[4].z);
            float3 k[4]; k[0] = mad(asfloat(sky.v[9].xyz), q, asfloat(sky.v[13].xyz)); k[1] = mad(asfloat(sky.v[10].xyz), q, asfloat(sky.v[14].xyz));
            k[2] = mad(asfloat(sky.v[11].xyz), q, asfloat(sky.v[15].xyz)); k[3] = mad(asfloat(sky.v[12].xyz), q, asfloat(sky.v[16].xyz));
            uint i = 3; float3 at_ = k[3];
            if (half_ > max(abs(k[2].x), abs(k[2].y))) { i = 2; at_ = k[2]; }
            if (half_ > max(abs(k[1].x), abs(k[1].y))) { i = 1; at_ = k[1]; }
            if (half_ > max(abs(k[0].x), abs(k[0].y)) && more.Load(1324 + r.at) == 0x3f800000u) { i = 0; at_ = k[0]; }
            float b = saturate(asfloat(light_view.Load(280 + (user2.y << 2 & 12))) + 1.0), bias = b == 0 ? 0 : b * (1.0 / asfloat(sky.v[21].x));
            float near = asfloat(sky.v[17][i]), slope = min(mad(bias, asfloat(sky.v[18][i]), near), asfloat(sky.v[19][i]));
            Texture2D<float> shadow = ResourceDescriptorHeap[Slot(table0, 60) & 0xfffffffu];
            lit *= shadow.SampleCmpLevelZero(compare_, float2(0.5 + at_.x, 0.25 * (0.5 + float(i) + at_.y)), mad(-0.5, slope, at_.z - near));
        }
    }
    float g = asfloat(haze.v[29].w), along = mad(sun.z, -way.z, mad(sun.x, way.x, sun.y * way.y)), g2 = g * g;
    float phase = mad(g, mad(along, -2.0, 0.0), 1.0 + g2); phase = phase * phase * phase;
    result.z = (1.0 - g2) * asfloat(0x5f3759dfu - uint(asint(phase) >> 1)) * dense * lit;
    return result;
}

// How much something small hides that a ray hit close by.
float Hidden(uint3 hit, float3 to, float far, float2 scale, uint table0, uint table1)
{
    Raw a = RawView(Slot(table1, (hit.z & 0x20000000u) != 0 ? 1 : 7)), b = RawView(Slot(table0, 19));
    ByteAddressBuffer objects = ResourceDescriptorHeap[a.heap], parts = ResourceDescriptorHeap[b.heap];
    uint part = (objects.Load((hit.y >> 17 << 6) + 52 + a.at) + (hit.y & 1023) & 16383) * 116 + b.at, kind = parts.Load(part);
    bool two = (kind & 7) == 2;
    if (!two && (kind & 3) != 1) return 0;
    uint box = parts.Load(part + 88);
    float over = rsqrt(mad(to.z, to.z, mad(to.x, to.x, to.y * to.y)));
    float3 s = float3(box & 510, box >> 9 & 510, box >> 18 & 510) * exp2(float(int(box >> 27) - 24));
    float size = sqrt(mad(s.z, s.z, mad(s.y, s.y, s.x * s.x))), near = two ? 2.0 : 1.0;
    float shows = saturate(32.0 * (scale.x * (asfloat(pass.v[5].y) * size) * (over * 0.5)) * scale.y);
    return saturate(-2.0 * (1.0 / near) * (far - near)) * shows;
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 id : SV_GroupThreadID, uint thread : SV_GroupIndex)
{
    uint probe = group.x + user2.x, shift = user2.y >> 28 & 12;
    uint3 what = probes.Load3(probe * 12 + (user2.y >> 26 & 12));
    float z = asfloat(what.y);
    if (z < 0) return;
    uint table0 = user1.x, table1 = user1.y;
    bool sorted_ = (what.x >> 26 & 1) != 0, all_ = (what.x >> 27 & 1) != 0;
    uint3 slot_low = slots.Load3(((table1 + 96) >> 5) << 2); uint2 slot_view = slots.Load2(((table1 + 224) >> 5) << 2); // entries 3, 4, 5 and 7, 8
    Buffer<float4> hits = ResourceDescriptorHeap[slot_low.x & 0xfffffffu], colours = ResourceDescriptorHeap[slot_low.y & 0xfffffffu], lengths = ResourceDescriptorHeap[slot_low.z & 0xfffffffu];
    Raw v = RawView(slot_view.y); ByteAddressBuffer view = ResourceDescriptorHeap[v.heap];
    uint two[2] = { asuint(requests[probe * 128 + thread].x), asuint(requests[probe * 128 + 64 + thread].x) };
    float4 va = asfloat(view.Load4(16 + v.at)), vb = asfloat(view.Load4(32 + v.at)); float vc = asfloat(view.Load(48 + v.at)); float3 vd = asfloat(view.Load3(72 + v.at));
    if (thread == 0)
    {
        Buffer<float4> hidden_before = ResourceDescriptorHeap[Slot(table1, 6) & 0xfffffffu];
        rays_all = 0; hidden_all = asuint(hidden_before[probe].x); sum_a = 0; sum_b = 0; sum_most = 0;
    }
    float3 normal = mad(float3(what.z & 255, what.z >> 8 & 255, what.z >> 16 & 255), F(0x3C008081), -1.0);
    float over_n = rsqrt(max(mad(normal.z, normal.z, mad(normal.y, normal.y, normal.x * normal.x)), F(0x00800000)));
    normal = normal * over_n;
    normal = WaveReadLaneFirst(normal); // the same in every lane; the driver joins nothing across it
    GroupMemoryBarrierWithGroupSync();

    uint rays = 0;
    [unroll] for (uint pass_ = 0; pass_ < 2; pass_++)
    {
        uint ray = thread + pass_ * 64, index = probe * 128 + ray, request = two[pass_];
        bool there = int(request) >= 0, early = there && ray < 32;
        rays += there ? 1 : 0;
        float3 way = 0; float far = 0; uint3 hit = 0; bool met = false;
        if (there)
        {
            uint c = asuint(colours[index].x); far = lengths[index].x;
            if (early)
            {
                hit = asuint(float3(hits[index * 3].x, hits[index * 3 + 1].x, hits[index * 3 + 2].x)); met = int(hit.z) < 0 && (hit.y & 1023) != 1023;
            }
            float up; way = Around(mad(F(0x39800400), float2(request & 8191, request >> 13 & 8191), -1.0), up);
            float3 light = float3(c & 511, c >> 9 & 511, c >> 18 & 511) * exp2(float(int(c >> 27) - 24));
            if (sorted_ && ray > 119) light *= saturate(10.0 * (F(0xBDCCCCCD) + far));
            light = min(65504.0, light);
            ray_way[ray] = float4(way, 0); ray_light[ray] = uint2(f32tof16(light.x) | f32tof16(light.y) << 16, f32tof16(light.z) | f32tof16(far) << 16);
        }
        else if (sorted_ && ray > 119) ray_light[ray] = 0; // the last eight of a sorted probe are read below whether they are there or not
        if (pass_ == 0 && WaveActiveAnyTrue(early))
        {
            float2 at2 = float2(what.x & 8191, what.x >> 13 & 8191);
            float2 texel = vd.yz; float3 ax = va.xyz, ay = float3(va.w, vb.xy), az = float3(vb.zw, vc);
            float nx = (0.5 + at2.x) * (texel.x + texel.x) - 1.0, ny = 1.0 - (0.5 + at2.y) * (texel.y + texel.y);
            float3 from = z * float3(ax.z + (ax.y * ny + ax.x * nx), ay.z + (ay.y * ny + ay.x * nx), az.z + (az.y * ny + az.x * nx));
            float ground = -1000.0;
            if (!all_ && WaveActiveAnyTrue(early && !met && way.z < 0)) ground = Ground(from, normal, table0, table1, shift);
            if (early)
            {
                if (met)
                {
                    float hides = 0;
                    uint kind = what.z >> 24;
                    if ((kind & 7) != 2 && (kind & 3) != 1) hides = Hidden(hit, mad(far, way, from), far, vd.xy, table0, table1);
                    if (hides > 0) { uint old; InterlockedAdd(hidden_all, uint(255.0 * hides), old); }
                    ground = -1000.0;
                    if (!all_ && way.z < 0 && hit.x >> 27 != 31)
                    {
                        Raw h = RawView(Slot(table0, 21)); ByteAddressBuffer grounds = ResourceDescriptorHeap[h.heap];
                        ground = f16tof32(grounds.Load((hit.x >> 27 << 2) + h.at) & 65535);
                    }
                }
                bool through = all_ || (way.z < 0 && (ground < -1000.0 || ground > -1000.0));
                if (all_) ground = from.z - asfloat(pass.v[12].z);
                if (through)
                {
                    float3 l = Layer(from, way, far, ground, table0, table1, shift); uint old;
                    uint3 n = uint3(255.0 * l);
                    if (n.x != 0) InterlockedMax(sum_most, n.x, old);
                    if (n.y != 0) InterlockedAdd(sum_a, n.y, old);
                    if (n.z != 0) InterlockedAdd(sum_b, n.z, old);
                }
            }
        }
    }
    rays = WaveActiveSum(rays);
    if (WaveIsFirstLane()) { uint old; InterlockedAdd(rays_all, rays, old); }
    GroupMemoryBarrierWithGroupSync();

    rays = rays_all;
    float4 light = 0; float3 far_light = 0;
    if (rays != 0)
    {
        uint many = sorted_ ? rays - 8 : rays;
        if (many != 0)
        {
            float2 t = mad(0.25, 0.5 + float2(id.xy), -1.0); float up;
            float3 l = Around(float2((t.y + t.x) * 0.5, (t.x - t.y) * 0.5), up);
            float side = normal.z >= 0 ? 1.0 : -1.0, over = 1.0 / (normal.z + side), px = normal.x * over, py = normal.y * over;
            float xs = normal.x * side, xy = normal.x * py;
            float3 way = float3(mad(normal.x, l.z, mad(xy, l.y, mad(xs, px, -1.0) * l.x)), mad(normal.y, l.z, mad(mad(normal.y, py, -side), l.y, xy * side * l.x)), mad(normal.z, l.z, mad(normal.y, l.y, xs * l.x)));
            float best = 0, sum = 0; uint nearest_ = 0xffffffffu;
            [loop] for (uint block = 0; block < many && block < 128; block += 32)
            {
                // which rays of these 32 are in the lobe, and which is the nearest
                uint inside = 0;
                [loop] for (uint i = 0; i < 32 && block + i < many; i += 4)
                {
                    float facing[4]; uint a;
                    [unroll] for (a = 0; a < 4; a++) { float3 w = ray_way[block + i + a].xyz; facing[a] = saturate(mad(way.z, w.z, mad(w.x, way.x, w.y * way.y))); }
                    [unroll] for (a = 0; a < 4; a++)
                    {
                        bool good = block + i + a < many;
                        bool more = facing[a] > best && good;
                        nearest_ = more ? block + i + a : nearest_; best = more ? facing[a] : best;
                        inside |= facing[a] > F(0x3F7C0000) && good ? 1u << (i + a) : 0;
                    }
                }
                [loop] for (uint b = 0; b < 32 && inside != 0; b++)
                {
                    uint n = block + firstbitlow(inside); inside &= inside - 1;
                    float3 w = ray_way[n].xyz; uint2 c = ray_light[n];
                    float weight = saturate(64.0 * (F(0xBF7C0000) + saturate(mad(way.z, w.z, mad(w.x, way.x, w.y * way.y)))));
                    light = mad(float4(f16tof32(c.x & 65535), f16tof32(c.x >> 16), f16tof32(c.y & 65535), f16tof32(c.y >> 16)), weight, light); sum += weight;
                }
            }
            if (sum > 0) {
                float over_ = 1.0 / sum; float4 mean = light * over_; light = mean; }
            else if (nearest_ != 0xffffffffu) { uint2 c = ray_light[nearest_]; light = float4(f16tof32(c.x & 65535), f16tof32(c.x >> 16), f16tof32(c.y & 65535), f16tof32(c.y >> 16)); }
        }
        if (sorted_ && thread == 0)
        {
            float scale = asfloat(light_scale.Load(user2.y & 12)), dim = F(0x3C23D70A) * exposure.Load(int3(0, 0, 0)).x, total = 0;
            [loop] for (uint i = 120; i < 128; i++)
            {
                uint2 c = ray_light[i]; float3 l = float3(f16tof32(c.x & 65535), f16tof32(c.x >> 16), f16tof32(c.y & 65535)), s = scale * l;
                float w = 1.0 / (1.0 + (F(0x3D93A92A) * s.z + (F(0x3F372474) * s.y + F(0x3E59999A) * s.x)) * dim);
                far_light += l * w; total += w;
            }
            if (total > 0) far_light *= 1.0 / total;
        }
    }
    uint2 texel_ = uint2((probe << 3 & 2040) + id.x, (probe >> 5 & 134217720) + id.y);
    if (haze.v[2].w != 0) out_packed[texel_] = asfloat(Pack(light.xyz)); else out_light[texel_] = float4(light.xyz, 0);
    out_length[texel_] = float4(light.w, 0, 0, 0);
    if (thread == 0)
    {
        out_hidden[probe] = float4(asfloat(uint(0.03125 * float(hidden_all))), 0, 0, 0);
        out_far[probe] = asfloat(Pack(far_light));
        float deep = F(0x3B808081) * float(sum_most);
        deep = deep == 0 ? 0 : deep * (1.0 / asfloat(scene.v[172].w));
        out_sky[probe] = asfloat(uint(31.0 * saturate(F(0x39008081) * float(sum_b))) << 6 | uint(63.0 * saturate(1.0 - deep)) | uint(31.0 * saturate(F(0x39008081) * float(sum_a))) << 11);
    }
}
