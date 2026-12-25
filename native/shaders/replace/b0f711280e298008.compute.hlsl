// b0f711280e298008 CS_RTDistantLODLightShadow: shadows of far lights at half size, one value a pixel.
// Written by hand for an NVIDIA card. The names of the steps and the four host rays were learned from
// project Tequila's readable version of the program (GPL-3.0).
// What it does: for a tile of 8 x 4 half-size pixels it finds the lights whose box touches the tile, weighs them for
// every pixel, takes the strongest two, and looks for something in front of them: six steps through the depth
// picture, then a ray through the near structure (t248), then one through the far structure (t249).
// The arithmetic is `precise` and in the order of the console's, so that the bits stay (the console's program allows no
// rearranging; without that word half of the shadow values come out a little other, a few from light to dark).
// What is faster: loads that wait for nothing go out together; of a tile's lights every pixel runs through its own only;
// no steps and no rays for a light too small to cast a shadow, no rays where the steps already found darkness.
#define NULL_SLOT 999999u

ByteAddressBuffer lists : register(t252, space1);
ByteAddressBuffer shifts : register(t253, space1);
cbuffer UserData : register(b0, space0) { uint4 ud[3]; };
RaytracingAccelerationStructure nearScene : register(t248, space1);
RaytracingAccelerationStructure farScene : register(t249, space1);
SamplerState pointClamp : register(s0, space0);

struct Raw { uint slot; uint at; };
ByteAddressBuffer raw(uint slot) { ByteAddressBuffer b = ResourceDescriptorHeap[slot]; return b; }
Raw rawOf(uint entry)
{
    Raw r;
    r.slot = min(entry, NULL_SLOT);
    r.at = shifts.Load(min(entry, 2097151u) << 2);
    return r;
}
Texture2D<float4> tex(uint slot) { Texture2D<float4> t = ResourceDescriptorHeap[slot]; return t; }

// acos as the console computes it
precise float arc(precise float c)
{
    precise float a = abs(c);
    precise float s = sqrt(1.0f - a);
    precise float p = mad(a, mad(a, mad(a, -0.0187292993068695068359375f, 0.074261002242565155029296875f), -0.212114393711090087890625f), 1.570728778839111328125f);
    precise float below = mad(-s, p, 3.1415927410125732421875f);
    precise float above = s * p;
    return 0.0f <= c ? above : below;
}

// a normal out of 2 x 12 bits (octahedron), not yet of length one; w: what makes it so
precise float4 normalOf(float3 t)
{
    uint3 b = uint3(255.0f * t);
    uint n = b.x | (b.y << 8) | (b.z << 16);
    precise float x = mad(0.0004884005174972116947174072265625f, float(n & 4095u), -1.0f);
    precise float y = mad(0.0004884005174972116947174072265625f, float((n >> 12) & 4095u), -1.0f);
    precise float z = (1.0f - abs(x)) - abs(y);
    precise float f = saturate(-z);
    x = (0.0f <= x ? -f : f) + x;
    y = (0.0f <= y ? -f : f) + y;
    precise float yy = y * y;
    return float4(x, y, z, rsqrt(mad(z, z, mad(x, x, yy))));
}

precise float dotN(precise float3 n, precise float3 v)
{
    precise float y = n.y * v.y;
    return mad(n.z, v.z, mad(n.x, v.x, y));
}

typedef RayQuery<RAY_FLAG_ACCEPT_FIRST_HIT_AND_END_SEARCH | RAY_FLAG_CULL_FRONT_FACING_TRIANGLES | RAY_FLAG_SKIP_PROCEDURAL_PRIMITIVES> Query;

// the record a ray hits, or -1
int cast(RaytracingAccelerationStructure scene, uint flags, precise float3 from, precise float tmin, precise float3 dir, precise float tmax)
{
    tmin = tmin > 0.0f ? tmin : 0.0f;
    [branch] if (!(tmin <= tmax)) return -1;
    RayDesc r = { from, tmin, dir, tmax };
    Query q;
    q.TraceRayInline(scene, flags, 0xc0u, r);
    // the first candidate that is committed ends the search: two rounds at most
    for (uint n = 0; n < 65535u && q.Proceed(); n++) q.CommitNonOpaqueTriangleHit();
    if (q.CommittedStatus() != COMMITTED_TRIANGLE_HIT) return -1;
    return int(q.CommittedGeometryIndex() + (16383u & q.CommittedInstanceContributionToHitGroupIndex()));
}

[WaveSize(32)]
[numthreads(32, 1, 1)]
void main(uint3 group : SV_GroupID)
{
    uint lane = WaveGetLaneIndex();
    uint t0 = ud[1].x >> 3, t1 = ud[1].y >> 3;
    // Everything that waits for nothing first, then what waits for one thing: a wave here is slow by waiting, not by reckoning
    uint4 list1 = lists.Load4(t1 + 12);     // 3 boxes, 4 view, 5 depth, 6 the target
    uint lightEntry = lists.Load(t1);
    uint2 list0 = lists.Load3(t0 + 32).xz;  // 8 records behind the rays, 10 frame
    uint stencilEntry = lists.Load(t0 + 100), kindEntry = lists.Load(t0 + 120), fourthEntry = lists.Load(t0 + 136);
    uint normalEntry = lists.Load(t0 + 208), paramEntry = lists.Load(t0 + 280);

    uint2 pixel = uint2((group.x << 3) + (lane & 7), (group.y << 2) + (lane >> 3));
    uint2 even = pixel << 1;
    uint depthSlot = min(list1.z, NULL_SLOT);
    precise float4 z4;
    z4.x = tex(depthSlot).Load(int3(even, 0)).x;
    z4.y = tex(depthSlot).Load(int3(even + uint2(1, 0), 0)).x;
    z4.z = tex(depthSlot).Load(int3(even + uint2(0, 1), 0)).x;
    z4.w = tex(depthSlot).Load(int3(even + uint2(1, 1), 0)).x;
    Raw view = rawOf(list1.y), frameAt = rawOf(list0.y), lights = rawOf(lightEntry);
    bool inBlock = (paramEntry >> 31) != 0;
    uint paramSlot = min(inBlock ? 606783u : paramEntry, NULL_SLOT), paramAt = inBlock ? paramEntry << 4 : 0;
    precise float4 range = asfloat(raw(paramSlot).Load4(paramAt + 128));
    uint boxes = min(raw(paramSlot).Load(paramAt + 60), 131072u);
    precise float4 size = asfloat(raw(view.slot).Load4(view.at + 68));
    precise float4 v0 = asfloat(raw(view.slot).Load4(view.at + 8));
    precise float4 v1 = asfloat(raw(view.slot).Load4(view.at + 24));
    precise float3 v2 = asfloat(raw(view.slot).Load3(view.at + 40));
    uint frame = raw(frameAt.slot).Load(frameAt.at + 1520);

    uint2 at = even | uint2(frame & 1, ((frame + 1) >> 1) & 1);
    precise float2 uv = size.zw * (float2(at) + 0.5f);
    if (uv.x < 0.0f || uv.x >= 1.0f || uv.y < 0.0f || uv.y >= 1.0f) return;

    // The pixel of the four: this frame's, or the nearest where the four lie apart in depth
    uint which = z4.y > z4.x ? 1 : 0;
    precise float zNear = z4.y > z4.x ? z4.y : z4.x;
    which = z4.z > zNear ? 2 : which; zNear = z4.z > zNear ? z4.z : zNear;
    which = z4.w > zNear ? 3 : which; zNear = z4.w > zNear ? z4.w : zNear;
    precise float zFar = min(min(min(z4.x, z4.y), z4.z), z4.w);
    precise float inverseFar = 1.0f / abs(zFar);
    precise float apart = 1.0f - inverseFar * abs(zNear);
    bool flat = abs(apart) < 0.02500000037252902984619140625f;
    precise float z;
    if (flat)
        z = (at.y & 1) ? ((at.x & 1) ? z4.w : z4.z) : ((at.x & 1) ? z4.y : z4.x);
    else
    {
        at = even | uint2(which & 1, which >> 1);
        uv = size.zw * (float2(at) + 0.5f);
        z = zNear;
    }

    uint stencil = asuint(tex(min(stencilEntry, NULL_SLOT)).Load(int3(at, 0)).y);

    // Where the pixel lies, from the eye
    precise float sy = 1.0f - uv.y * 2.0f, sx = uv.x * 2.0f + -1.0f;
    precise float far = v0.x * (1.0f / ((v0.y + 1.0f) - z));
    far = abs(far);
    precise float3 P;
    P.y = far * ((sy * v1.z + sx * v1.y) + v1.w);
    P.x = far * ((sy * v0.w + sx * v0.z) + v1.x);
    P.z = far * ((sy * v2.y + sx * v2.x) + v2.z);
    precise float3 P0 = P + 0.0f;
    precise float distance = sqrt((P0.x * P0.x + P0.y * P0.y) + P0.z * P0.z);
    bool skip = z == 0.0f || (stencil & 8) != 0 || range.x > distance || range.y < distance;

    precise float result = 1.0f;
    if (WaveActiveAnyTrue(!skip))
    {
        precise float lo = WaveActiveMin(distance), hi = WaveActiveMax(distance);
        Buffer<float4> box = ResourceDescriptorHeap[min(list1.x, NULL_SLOT)];
        float2 tileAt = float2(group.xy << uint2(4, 3)), tileEnd = float2(16.0f, 8.0f) + tileAt;

        bool begun = false, seen = false, dark = true, through = false;
        precise float3 N = 0; precise float cone = 0;
        precise float sum = 0, w1 = asfloat(953267991u), w2 = asfloat(953267991u);
        uint i1 = ~0u, i2 = ~0u;

        for (uint block = 0; block < boxes; block += 128)
        {
            uint4 mine = block + lane + uint4(0, 32, 64, 96);
            float4 a[4], b[4];
            [unroll] for (uint n = 0; n < 4; n++) { a[n] = box.Load(mine[n] * 2); b[n] = box.Load(mine[n] * 2 + 1); }
            uint4 masks;
            [unroll] for (uint m = 0; m < 4; m++)
            {
                bool in_ = mine[m] < boxes && a[m].x < tileEnd.x && a[m].y < tileEnd.y && hi > a[m].z && b[m].x > tileAt.x && b[m].y > tileAt.y && lo < b[m].z;
                masks[m] = WaveActiveBallot(in_).x;
            }
            if (skip || all(masks == 0)) continue;

            [branch] if (!begun)
            {
                begun = true;
                Texture2D<float4> normals = tex(min(normalEntry, NULL_SLOT));
                uint kind = 31u & uint(255.0f * tex(min(kindEntry, NULL_SLOT)).Load(int3(at, 0)).w);
                // kinds light shines through: always, or where the fourth value of the third surface picture says so
                through = ((0x28000020u >> kind) & 1) != 0;
                [branch] if ((0x101c189cu >> kind) & 1)
                    through = 0.0f < tex(min(fourthEntry, NULL_SLOT)).Load(int3(at, 0)).w;

                precise float4 n0 = normalOf(normals.Load(int3(at, 0)).yzw);
                precise float4 n1 = normalOf(normals.Load(int3(at + uint2(1, 0), 0)).yzw);
                precise float4 n2 = normalOf(normals.Load(int3(at + uint2(0, 1), 0)).yzw);
                precise float4 n3 = normalOf(normals.Load(int3(at + uint2(1, 1), 0)).yzw);
                precise float4 e = normalOf(normals.Load(int3(at + uint2(2, 0), 0)).yzw);
                precise float4 w = normalOf(normals.Load(int3(at - uint2(2, 0), 0)).yzw);
                precise float4 n = normalOf(normals.Load(int3(at - uint2(0, 2), 0)).yzw);
                precise float4 s = normalOf(normals.Load(int3(at + uint2(0, 2), 0)).yzw);
                precise float3 first3 = n0.xyz * n0.w;
                precise float3 all = mad(n3.xyz, n3.w, mad(n2.xyz, n2.w, mad(n1.xyz, n1.w, first3)));
                precise float yy = all.y * all.y;
                precise float inverse = rsqrt(mad(all.z, all.z, mad(all.x, all.x, yy)));
                N = select(all == 0.0f, 0.0f, inverse * all);
                precise float3 wn = w.xyz * w.w, en = e.xyz * e.w, nn = n.xyz * n.w, sn = s.xyz * s.w;
                cone = arc(min(min(min(min(dotN(N, wn), 1.0f), dotN(N, en)), dotN(N, nn)), dotN(N, sn)));
            }

            for (uint m = 0; m < 4; m++)
            {
                uint first = block + m * 32, mask = masks[m], reached = 0;
                // Which of the tile's lights reach this pixel: four at a time (a little wider than they shine)
                for (uint n = 0; n < 8 && mask != 0; n++)
                {
                    uint4 bit;
                    bit.x = firstbitlow(mask); mask &= mask - 1;
                    bit.y = mask ? firstbitlow(mask) : bit.x; mask &= mask - 1;
                    bit.z = mask ? firstbitlow(mask) : bit.x; mask &= mask - 1;
                    bit.w = mask ? firstbitlow(mask) : bit.x; mask &= mask - 1;
                    float4 s0 = asfloat(raw(lights.slot).Load4(lights.at + (first + bit.x) * 92));
                    float4 s1 = asfloat(raw(lights.slot).Load4(lights.at + (first + bit.y) * 92));
                    float4 s2 = asfloat(raw(lights.slot).Load4(lights.at + (first + bit.z) * 92));
                    float4 s3 = asfloat(raw(lights.slot).Load4(lights.at + (first + bit.w) * 92));
                    s0.xyz -= P; s1.xyz -= P; s2.xyz -= P; s3.xyz -= P;
                    if (dot(s0.xyz, s0.xyz) <= s0.w * s0.w * 1.001f) reached |= 1u << bit.x;
                    if (dot(s1.xyz, s1.xyz) <= s1.w * s1.w * 1.001f) reached |= 1u << bit.y;
                    if (dot(s2.xyz, s2.xyz) <= s2.w * s2.w * 1.001f) reached |= 1u << bit.z;
                    if (dot(s3.xyz, s3.xyz) <= s3.w * s3.w * 1.001f) reached |= 1u << bit.w;
                }
                // Each pixel its own lights
                for (uint k = 0; k < 32 && reached != 0; k++)
                {
                    uint i = first + firstbitlow(reached);
                    reached &= reached - 1;
                    uint rec = lights.at + i * 92;
                    precise float4 l0 = asfloat(raw(lights.slot).Load4(rec));
                    precise float3 axis = asfloat(raw(lights.slot).Load3(rec + 16));
                    precise float4 l3 = asfloat(raw(lights.slot).Load4(rec + 44));     // 44 cone, 52 its slope, 56 strength
                    precise float4 plane = asfloat(raw(lights.slot).Load4(rec + 64));
                    uint colour = raw(lights.slot).Load(rec + 80);
                    precise float3 d = l0.xyz - P;
                    precise float dyy = d.y * d.y;
                    precise float d2 = mad(d.z, d.z, mad(d.x, d.x, dyy));
                    precise float rr = l0.w * l0.w;
                    precise float q = (1.0f / rr) * d2;
                    precise float att = saturate(mad(-q, q, 1.0f));
                    [branch] if (att == 0.0f) continue;

                    precise float inverse = rsqrt(d2);
                    precise float3 L = select(d == 0.0f, 0.0f, inverse * d);

                    precise float spot = 1.0f;
                    if (any(axis != 0.0f))
                    {
                        precise float ay = axis.y * L.y;
                        precise float c = saturate(mad(-axis.z, L.z, mad(axis.x, -L.x, -ay))) - l3.x;
                        precise float x = saturate(c * l3.z);
                        precise float x2 = x * x;
                        precise float x4 = x2 * x2;
                        spot = mad(x4, mad(-x, x, mad(-x, x, 3.0f)), mad(x, -x, x)) * x;
                    }
                    precise float cut = 1.0f;
                    if (any(plane.xyz != 0.0f))
                    {
                        precise float py = plane.y * d.y;
                        precise float c = saturate(mad(-plane.z, d.z, mad(plane.x, -d.x, -py)) + plane.w);
                        cut = c * c;
                    }
                    precise float a = ((att * att) * spot) * cut;
                    [branch] if (a == 0.0f) continue;

                    seen = true;
                    precise float facing = 1.0f;
                    if (!through)
                    {
                        precise float ang = max(0.0f, arc(dotN(N, L)) - cone);
                        precise float turn = ang * 0.15915493667125701904296875f;
                        turn = turn - round(turn);
                        facing = saturate(abs(turn) == 0.25f ? 0.0f : cos(turn * 6.283185482025146484375f));
                    }
                    precise float strength = 0.0039215688593685626983642578125f * l3.w;
                    precise float3 rgb = strength * float3(colour & 255, (colour >> 8) & 255, (colour >> 16) & 255);
                    precise float green = 0.7153999805450439453125f * rgb.y;
                    precise float luma = mad(0.07209999859333038330078125f, rgb.z, mad(0.2125000059604644775390625f, rgb.x, green));
                    // (nearer than half a millionth of a metre to a light the console takes another formula: left out)
                    precise float inv = 1.0f / (9.9999994396249292094580596312881e-11f + d2);
                    precise float fall = 0.999000012874603271484375f * min(0.99989998340606689453125f, 9.9999994396249292094580596312881e-11f * inv);
                    precise float bare = ((10000001024.0f * a) * fall) * luma;
                    precise float w = bare * facing;
                    dark = dark && facing == 0.0f && 0.0f < bare;

                    if (9.9999999747524270787835121154785e-07f < w)
                    {
                        sum += w;
                        if (w > w1) { w2 = w1; i2 = i1; w1 = w; i1 = i; }
                        else if (w > w2) { w2 = w; i2 = i; }
                    }
                }
            }
        }

        if (!skip && begun)
        {
            result = flat && dark && seen ? 0.0f : 1.0f;
            if (i1 != ~0u)
            {
                precise float4 p144 = asfloat(raw(paramSlot).Load4(paramAt + 144));
                precise float4 p160 = asfloat(raw(paramSlot).Load4(paramAt + 160));
                precise float4 m0 = asfloat(raw(paramSlot).Load4(paramAt + 64)), m1 = asfloat(raw(paramSlot).Load4(paramAt + 80));
                precise float4 m2 = asfloat(raw(paramSlot).Load4(paramAt + 96)), m3 = asfloat(raw(paramSlot).Load4(paramAt + 112));
                precise float far01 = 0.00999999977648258209228515625f * far;
                precise float2 seenBy = 1.0f;
                uint flags = 0x204u | ((3u & (frame ^ (pixel.x ^ pixel.y))) != 0 ? 32u : 160u);
                Raw records = rawOf(list0.x);

                for (uint k = 0; k < 2; k++)
                {
                    uint i = k == 0 ? i1 : i2;
                    if (i == ~0u) break;
                    uint rec = lights.at + i * 92;
                    precise float4 l0 = asfloat(raw(lights.slot).Load4(rec));
                    precise float4 l1 = asfloat(raw(lights.slot).Load4(rec + 16));
                    // How large the light looks from the eye: small ones cast no shadow at all
                    precise float ll = l0.y * l0.y;
                    precise float eye = sqrt(mad(l0.z, l0.z, mad(l0.x, l0.x, ll)));
                    precise float wide = abs(l0.w);
                    if (any(l1.xyz != 0.0f))
                    {
                        precise float ang = arc(asfloat(raw(lights.slot).Load(rec + 44)));
                        precise float turn = ang * 0.15915493667125701904296875f;
                        precise float f;
                        if (0.785398185253143310546875f < ang)
                        {
                            turn = turn - round(turn);
                            f = abs(turn) == 0.5f ? 0.0f : sin(turn * 6.283185482025146484375f);
                        }
                        else
                        {
                            turn = turn - round(turn);
                            f = (1.0f / (abs(turn) == 0.25f ? 0.0f : cos(turn * 6.283185482025146484375f))) * 0.5f;
                        }
                        wide = f * wide;
                    }
                    precise float sixth = 0.60000002384185791015625f * eye;
                    precise float s = saturate(40.0f * mad(wide, 1.0f / sixth, -p160.z));
                    precise float ss = s * s;
                    [branch] if (ss == 0.0f) continue;
                    precise float slope = -2.0f * s + 3.0f;

                    precise float3 d = l0.xyz - P;
                    precise float dyy = d.y * d.y;
                    precise float d2 = mad(d.z, d.z, mad(d.x, d.x, dyy));
                    precise float inverse = rsqrt(d2);
                    precise float3 L = select(d == 0.0f, 0.0f, inverse * d);
                    precise float steps = 50.0f >= l0.w ? (20.0f < l0.w ? 3.0f : 1.0f) : 5.0f;
                    precise float reach = mad(-steps, p144.w + p144.z, sqrt(d2));
                    precise float NL = dotN(N, L);

                    // Six steps through the depth picture
                    precise float near = 1.0f;
                    if (!through || 0.0f < NL)
                    {
                        precise float bias = mad(far01, p144.y, p144.x);
                        precise float len = clamp(reach - bias, 0.0f, 2.25f);
                        precise float3 A = mad(bias, N, P), B = mad(len, L, P);
                        precise float4 ax = m0 * A.x, bx = m0 * B.x;
                        precise float4 ca = mad(m2, A.z, mad(m1, A.y, ax)), cb = mad(m2, B.z, mad(m1, B.y, bx));
                        ca.xzw = m3.xzw + ca.xzw; ca.y = -m3.y - ca.y;
                        cb.xzw = m3.xzw + cb.xzw; cb.y = -m3.y - cb.y;
                        precise float ia = 1.0f / ca.w, ib = 1.0f / cb.w;
                        precise float2 from = ((ca.xy + ca.w) * 0.5f) * ia;
                        precise float2 along = mad((cb.xy + cb.w) * 0.5f, ib, -from);
                        precise float zFrom = ca.z * ia;
                        precise float zAlong = mad(cb.z, ib, -zFrom);
                        precise float ny = 0.005837149918079376220703125f * mad(size.y, uv.y, 5.588237762451171875f);
                        precise float j = frac(mad(0.067110560834407806396484375f, mad(size.x, uv.x, 5.588237762451171875f), ny));
                        j = j >= 1.0f ? 0.999999940395355224609375f : j;
                        j = frac(52.98291778564453125f * j);
                        j = j >= 1.0f ? 0.999999940395355224609375f : j;
                        precise float thick = max(abs(zAlong), mad(ca.z, ia, -zAlong));
                        precise float zc = mad(p160.y, thick, zFrom);
                        thick = p160.y * thick;
                        Texture2D<float4> depth = tex(depthSlot);
                        static const float less[6] = { 0.0f, 0.100000001490116119384765625f, 0.20000000298023223876953125f, 0.300000011920928955078125f, 0.4000000059604644775390625f, 0.5f };
                        [unroll] for (uint n = 0; n < 6; n++)
                        {
                            precise float t = 0.16666667163372039794921875f * (float(n) + j);
                            precise float off = mad(t, zAlong, zc) - abs(depth.SampleLevel(pointClamp, mad(t, along, from), 0.0f).x);
                            precise float lower = less[n] * near;
                            near = abs(off) < thick ? lower : near;
                        }
                    }

                    // Two rays: near structure, far structure
                    precise float open = 1.0f;
                    // (a value of 0 stays 0 whatever the rays say)
                    [branch] if (near != 0.0f)
                    {
                        precise float grazing = 1.0f / max(0.100000001490116119384765625f, abs(NL));
                        precise float f = saturate(0.01666666753590106964111328125f * (-140.0f + far));
                        precise float ff = f * f;
                        precise float more = mad(-5.0f * ff, -2.0f * f + 3.0f, 8.5f);
                        precise float start = mad(range.w, far01, range.z);
                        precise float end = reach - start;
                        precise float skipTo = mad(0.20000000298023223876953125f, grazing, start) + more;
                        int hit = cast(nearScene, flags, P0, start, L, end);
                        [branch] if (hit < 0) hit = cast(farScene, flags, P0, skipTo + start, L, end - skipTo);
                        [branch] if (hit >= 0)
                        {
                            open = (raw(records.slot).Load(records.at + uint(hit) * 116 + 4) & 16) ? 0.5f : 0.0f;
                        }
                    }
                    precise float less1 = -1.0f + open * near;
                    seenBy[k] = mad(ss * less1, slope, 1.0f);
                }

                precise float part = seenBy.x * w1, weight = w1, both = seenBy.x;
                if (i2 != ~0u)
                {
                    precise float second = seenBy.y * w2;
                    part = second + part;
                    weight = w1 + w2;
                    both = seenBy.y + seenBy.x;
                }
                precise float left = sum - weight;
                result = saturate(mad(left, both, part) * (1.0f / sum));
            }
        }
    }
    RWTexture2D<float4> target = ResourceDescriptorHeap[min(list1.w, NULL_SLOT)];
    target[pixel] = result.xxxx;
}
