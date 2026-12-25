// CS_ScreenSpaceBentConesCheckerboard, 117143a278e9a631.
// Horizon-based occlusion with a bent normal on every other pixel (2 slices, 2 steps to both sides, 8 depth samples), the
// pixels between filled from their neighbours, and how much of the last frame to drop, averaged over 8x8 pixels.
//
// Built on Tequila's version (GPL-3.0): the split of the group into two waves of 32 that own one 8x8 cell each, and the
// order of the 32-bit arithmetic up to the depth samples, which decides which texel a sample hits. Different here:
// - One sine and cosine of the tilt and of each of the two arcs, 6 a slice instead of 15. The harmonics follow from the
//   addition theorems: 3 sin a + sin 3a = 6 sin a - 4 sin^3 a, 3 cos a + cos 3a = 4 cos^3 a.
// - The normal in a slice is never built: its length and its two products come from numbers known for the whole pixel.
// - Both slices are added up first, then turned to the eye together, by the short form of the rotation.
// - Everything that is read is asked for at once, the last frame's depths ahead of the slices and not behind the barrier.
// - The group memory holds direction and length, not their product, which every neighbour had to take apart again.
// - The blend of the radius over the distance is left out where there is nothing to blend.
cbuffer UserData : register(b0, space0) { uint4 ud[2]; };
cbuffer Occlusion : register(b128, space1) { float4 ao[17]; };
cbuffer Camera : register(b129, space1) { float4 view[11]; };
cbuffer Classification : register(b130, space1) { uint4 tile[158]; };
ByteAddressBuffer params : register(t128, space1);

Texture2D<float4> halfDepth : register(t0, space2);
Texture2D<float4> depth : register(t1, space2);
Buffer<float4> noise : register(t2, space2);
Texture2D<uint4> tileMask : register(t3, space2);
Texture2D<float4> motion : register(t4, space2);
Texture2D<float4> history : register(t5, space2);
Texture2D<float4> normals : register(t6, space2);
Texture2D<uint4> stencil : register(t7, space2);
RWTexture2D<float4> bentOut : register(u0, space2);
RWTexture2D<float4> confidenceOut : register(u1, space2);
SamplerState depthSampler : register(s0);
SamplerState historySampler : register(s1);

static const float HALF_PI = asfloat(0x3fc90fdb);
static const float TAU = asfloat(0x40c90fdb);
static const float INV_TAU = asfloat(0x3e22f983);
static const float MIN_NORMAL = asfloat(0x00800000);

float orderedDot(float3 a, float3 b)
{
    return mad(a.z, b.z, mad(a.y, b.y, a.x * b.x));
}

float roughInvSqrt(float x)
{
    return asfloat(0x5f3759dfu - (asuint(x) >> 1));
}

struct Search
{
    float2 center, invSize, projection;
    float3 origin, eye;
    float scale, bias, falloff;
};

struct Taps { float2 uv[4]; float4 inv; };

// Both steps to both sides of the pixel. Everything here is kept in the original's order: a bit decides which texel is hit.
Taps fetch(Search s, float2 axis, float2 radii)
{
    precise float2 a = round(radii.x * axis), b = round(radii.y * axis);
    precise Taps t;
    t.uv[0] = (s.center - a) * s.invSize;
    t.uv[1] = (s.center + a) * s.invSize;
    t.uv[2] = (s.center - b) * s.invSize;
    t.uv[3] = (s.center + b) * s.invSize;
    precise float4 d;
    d.x = halfDepth.SampleLevel(depthSampler, t.uv[0], 0).x;
    d.y = halfDepth.SampleLevel(depthSampler, t.uv[1], 0).x;
    d.z = halfDepth.SampleLevel(depthSampler, t.uv[2], 0).x;
    d.w = halfDepth.SampleLevel(depthSampler, t.uv[3], 0).x;
    d = s.bias - d;
    t.inv = 1.0f / d;
    return t;
}

float horizonTap(Search s, float2 uv, float inv, float horizon)
{
    precise float z = s.scale * inv;
    precise float2 ray = mad(s.projection + s.projection, uv, -s.projection);
    precise float3 delta = float3(mad(ray, z, -s.origin.xy), mad(s.scale, inv, -s.origin.z));
    float cosine = orderedDot(delta.yxz, s.eye.yxz);
    float r = roughInvSqrt(orderedDot(delta.yxz, delta.yxz));
    float fade = delta.z * s.falloff;
    return mad(mad(-r, cosine, horizon), saturate(fade * fade), r * cosine);
}

struct Facing { float toEye; float2 along, across; };

// The bent direction (in the slice, twelve times too long, already weighted) and half the weighted visibility.
float4 integrate(Search s, Facing f, float2 axis, Taps t)
{
    // The normal n in the slice is -(N - P (P.N) r), P = axis x eye, r a rough 1 / |P|. P stands upright on the axis and on
    // the eye, so n.eye = -N.eye and n.axis = -N.axis for every slice, and only the length of n is left to find.
    float tangent = mad(axis.x, s.eye.x, axis.y * s.eye.y);
    float along = mad(axis.x, f.along.x, axis.y * f.along.y);
    float plane2 = mad(-tangent, tangent, 1);
    float r = roughInvSqrt(plane2);
    float len2 = max(mad(along * along, r * mad(r, plane2, -2), 1), 1e-10f);
    float invLen = rsqrt(len2);
    float len = len2 * invLen;
    float c = saturate(f.toEye * invLen);
    float side = mad(-tangent, f.toEye, mad(axis.x, f.across.x, axis.y * f.across.y));
    float p = mad(asfloat(0xbc996e30), c, asfloat(0x3d981627));
    p = mad(c, p, asfloat(0xbe593484));
    p = mad(c, p, asfloat(0x3fc90da4));
    float angle = sqrt(1 - c) * p;
    float tilt = side < 0 ? -angle : angle;
    float sn = sin(tilt), cs = cos(tilt);

    // The horizon a far sample falls back to is cos(tilt -+ pi/2).
    float left = max(max(horizonTap(s, t.uv[0], t.inv.x, sn), -1), horizonTap(s, t.uv[2], t.inv.z, sn));
    float right = max(max(horizonTap(s, t.uv[1], t.inv.y, -sn), -1), horizonTap(s, t.uv[3], t.inv.w, -sn));
    float2 h = float2(left, right);
    float2 poly = mad(asfloat(0xbf32b8b7), h * h, asfloat(0xbf5f66e8));
    float2 arc = mad(float2(-poly.x, poly.y), h, float2(-HALF_PI, HALF_PI) - tilt);
    arc = float2(max(-HALF_PI, arc.x), min(HALF_PI, arc.y));

    float2 S = sin(arc), C = cos(arc);
    float2 S2 = S * S;
    float sin2 = 2 * sn * cs, cos2 = mad(-2 * sn, sn, 1);
    float odd = mad(mad(-4, S2.x, 6), S.x, mad(-4, S2.y, 6) * S.y);
    float even = 4 * mad(C.x * C.x, C.x, C.y * C.y * C.y);
    float x = mad(6, S.x + S.y, mad(16, sn, -mad(sin2, even, cos2 * odd)));
    float z = mad(8, c, -mad(cos2, even, -sin2 * odd));
    float bends = mad(S.x, C.x, mad(S.y, C.y, mad(2, tilt, arc.x + arc.y)));
    float visibility = mad(sn, bends, mad(-cs, 1 - (S2.x + S2.y), c));
    float weight = mad(0.85f, len, 0.15f);
    return float4(x * weight * axis, -z * weight, visibility * weight);
}

// Turns the axis z onto the direction to the eye.
float3 rotateSlice(float3 v, float3 eye)
{
    float t = mad(eye.x, v.x, eye.y * v.y);
    return float3(mad(-eye.xy, mad(t, 1.0f / (1 - eye.z), v.z), v.xy), mad(-eye.z, v.z, t));
}

// xyz the direction, w its length (the visibility)
float4 bentNormal(uint2 pixel, float2 invSize, float scale, float bias, float z, float invZ, uint4 bytes, uint bits)
{
    Search s;
    s.center = float2(pixel) + 0.5f;
    s.invSize = invSize;
    s.projection = 1.0f / float2(view[4].x, view[5].y);
    s.scale = scale;
    s.bias = bias;
    s.falloff = ao[15].w * invZ;
    s.origin = float3(mad(s.projection + s.projection, s.center * s.invSize, -s.projection) * z, z);
    s.eye = -s.origin * rsqrt(orderedDot(s.origin, s.origin));

    float material = (bytes.w & 128) ? ao[12].w : ao[12].z;
    precise float radius = ao[12].y * material;
    precise float base = max(min(radius, 1), min(max(radius, 1), ao[13].x));
    precise float more = mad(ao[12].y, material, -base);
    // Mostly the radius is inside its bounds and there is nothing to blend.
    [branch]
    if (more != 0)
    {
        precise float t = min(10, 0.02f * z);
        precise float pos = exp2(asfloat(0x3fb8aa3b) * t);
        precise float neg = exp2(asfloat(0xbfb8aa3b) * t);
        precise float blend = saturate((pos - neg) * (1.0f / (pos + neg)));
        base = mad(blend * blend, more, base);
    }

    precise float rotation = (bits & 255) + 0.5f;
    precise float jitter = (((bits >> 8) & 255) + 0.5f) / 512;
    precise float2 taps = float2(jitter, jitter + 0.5f);
    precise float2 radii = mad(taps * taps, base, 1.3f);
    precise float a = rotation * (TAU / 1024);
    precise float2 axisA = float2(cos(a), sin(a));
    precise float b = (mad(asfloat(0x3bc90fdb), rotation, HALF_PI) * INV_TAU) * TAU;
    precise float2 axisB = float2(cos(b), sin(b));
    Taps tapsA = fetch(s, axisA, radii);
    Taps tapsB = fetch(s, axisB, radii);

    uint packed = (bytes.z << 16) | (bytes.y << 8) | bytes.x;
    float2 oct = mad(asfloat(0x3a000801), float2(packed & 4095, (packed >> 12) & 4095), -1);
    float nz = 1 - (abs(oct.x) + abs(oct.y));
    float fold = saturate(-nz);
    oct += select(oct >= 0, -fold, fold);
    float3 n = float3(oct, nz);
    n *= rsqrt(orderedDot(n.yxz, n.yxz));
    float3 N = float3(orderedDot(view[8].xyz, n), orderedDot(view[9].xyz, n), orderedDot(view[10].xyz, n));
    Facing f;
    f.toEye = mad(s.eye.x, N.x, mad(-s.eye.y, N.y, -s.eye.z * N.z));
    f.along = float2(mad(s.eye.z, N.y, -s.eye.y * N.z), mad(s.eye.z, N.x, s.eye.x * N.z));
    f.across = float2(N.x, -N.y);

    float4 sum = integrate(s, f, axisA, tapsA) + integrate(s, f, axisB, tapsB);
    float3 dir = rotateSlice(sum.xyz, s.eye);
    float3 world = mad(-float3(view[0].z, view[1].z, view[2].z), dir.z,
                   mad(float3(view[0].x, view[1].x, view[2].x), dir.x,
                      -float3(view[0].y, view[1].y, view[2].y) * dir.y));
    return float4(world * rsqrt(max(orderedDot(world.yxz, world.yxz), MIN_NORMAL)), max(0.01f, 0.25f * sum.w));
}

// Bits, because a pixel without a surface holds no number on purpose: the original divides by its length of zero there,
// and the neighbours of the sky come out as zero from it.
struct Shared { uint4 a; uint4 b; };
groupshared Shared cones[64];

struct Filter
{
    float3 dir;
    float lengthSum, weight;
    float lo, hi;
};

float tapWeight(float z, float pairZ, float invZ)
{
    return saturate(mad(asfloat(0xc0d55555), abs(z - pairZ) * invZ, 1));
}

void addNeighbor(inout Filter f, uint i, float pairZ, float threshold)
{
    float4 a = asfloat(cones[i].a);
    float2 b = asfloat(cones[i].b.xy);
    float3 n = a.xyz; float len = a.w; float z = b.x, invZ = b.y;
    if (threshold > z)
    {
        float w = tapWeight(z, pairZ, invZ);
        f.dir = mad(w, n, f.dir);
        f.lengthSum = mad(len, w, f.lengthSum);
        f.weight = w + f.weight;
        f.lo = min(f.lo, len);
        f.hi = max(f.hi, len);
    }
}

// The mark the last frame left here (0 to 3), or -1 where nothing of it can be used.
float keptBefore(int2 ij, float4 depths, uint word, float2 screen, float z, float invZ, float threshold)
{
    float hi = max(max(max(depths.x, depths.y), depths.z), depths.w);
    float lo = min(min(min(depths.x, depths.y), depths.z), depths.w);
    float a = hi - z, b = lo - z;
    float err = min(max(abs(a), abs(b)), max(abs(ao[16].w + a), abs(ao[16].w + b))) * invZ;
    bool good = all(ij >= 0) & all(screen > float2(ij)) & (threshold > hi) & (err < 0.125f);
    return good ? float((word >> 4) & 3) : -1;
}

float historyConfidence(float level, float lo, float hi)
{
    float clamped = min(max(level * (1.0f / 3), lo), hi);
    float diff = abs(mad(1.0f / 3, level, -clamped)) - ao[11].w;
    float r = 1.0f / (ao[11].z - ao[11].w);
    r = isinf(r) ? abs(r) : r;
    return diff == 0 ? 0 : saturate(diff * r);
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint index : SV_GroupIndex)
{
    // One wave holds thread zero: each wave takes one half of the group, whatever lane a thread sits in.
    uint column = WaveActiveAnyTrue(index == 0) ? 0 : 4;
    uint lane = WaveGetLaneIndex();
    uint x = column + (lane & 3);
    uint y = lane >> 2;
    uint2 pixel = group.xy * uint2(16, 8) + uint2(2 * x + (y & 1), y);
    uint2 pair = pixel ^ uint2(1, 0);

    uint shift = (ud[1].z & 3) << 2;
    float2 depthParams = asfloat(params.Load2(shift + 8));
    float scale = depthParams.x;
    float bias = depthParams.y + 1;
    float4 sizes = asfloat(params.Load4(shift + 68));
    float threshold = asfloat(params.Load(shift + 56));
    float4 screen = ao[1];
    uint2 flags = asuint(ao[2].xz);

    precise float2 at = sizes.xy * (screen.zw * float2(pixel));
    precise float atPair = sizes.x * (screen.z * float(pair.x));
    uint2 coord = uint2(at);
    float d = abs(depth.Load(int3(coord, 0)).x);
    float pairD = abs(depth.Load(int3(uint(atPair), coord.y, 0)).x);
    uint4 bytes = uint4(255 * normals.Load(int3(pixel, 0)));
    uint bits = asuint(noise.Load((pixel.x & 127) | ((pixel.y & 127) << 7) | ((flags.y & 7) << 14)).x);
    float2 moved = motion.Load(int3(pixel, 0)).xy;

    precise float z = scale * (1.0f / (bias - d));
    float invZ = 1.0f / max(1e-5f, z);
    float pairZ = scale * (1.0f / (bias - pairD));
    bool active = d != 0;
    if (active & all(tile[157].zw != 0))
        active = tileMask.Load(int3(coord >> 4, 0)).x == 0;

    float3 dir = 0;
    float len = 0;
    float level = -1;
    bool needHistory = WaveReadLaneFirst(active) && flags.x != 0;
    [branch]
    if (active)
    {
        float2 prev = (float2(pixel) + 0.5f) + moved;
        int2 ij = int2(prev);
        float4 depths = 0;
        uint word = 0;
        [branch]
        if (needHistory)
        {
            depths = abs(history.GatherRed(historySampler, sizes.zw * prev));
            word = stencil.Load(int3(ij, 0)).x;
        }
        float4 bent = bentNormal(pixel, screen.zw, scale, bias, z, invZ, bytes, bits);
        if (needHistory)
            level = keptBefore(ij, depths, word, screen.xy, z, invZ, threshold);
        dir = bent.xyz;
        len = bent.w;
    }

    uint i = x * 8 + y;
    cones[i].a = active ? asuint(float4(dir, len)) : uint4(0x7fc00000u.xxx, 0);
    cones[i].b.xy = uint2(asuint(z), asuint(invZ));
    GroupMemoryBarrierWithGroupSync();

    float3 other = 0;
    precise float confidence = 1;
    [branch]
    if (active)
    {
        uint adjacent = i + 8u - ((i & 1u) << 4);
        uint side = adjacent < 64u ? adjacent : i;
        uint3 around = uint3(side, i + uint(y < 7), i - uint(y > 0));
        Filter f = (Filter)0;
        f.lo = f.hi = len;
        if (threshold > z)
        {
            f.weight = tapWeight(z, pairZ, invZ);
            f.dir = f.weight * dir;
            f.lengthSum = len * f.weight;
        }
        [unroll]
        for (uint k = 0; k < 3; ++k) addNeighbor(f, around[k], pairZ, threshold);
        other = len * dir;
        if (f.weight > 0)
        {
            float l2 = orderedDot(f.dir.yxz, f.dir.yxz);
            other = l2 == 0 ? 0 : (f.lengthSum * (1.0f / f.weight) * rsqrt(l2)) * f.dir;
        }
        if (level >= 0)
            confidence = historyConfidence(level, f.lo, f.hi);
    }
    bentOut[pixel] = float4(mad(len * dir, 0.5f, 0.5f), 0);
    bentOut[pair] = float4(mad(other, 0.5f, 0.5f), 0);

    uint packed = select(active, 0xff0000u | uint(255 * confidence), 0u);
    uint sum = WaveActiveSum(packed);
    if (lane == 0)
    {
        if (active)
        {
            float count = float(sum >> 16) * (1.0f / 255);
            float total = float(sum & 65535) * (1.0f / 255);
            confidence = total * (1.0f / count);
        }
        confidenceOut[pixel >> 3] = float4(saturate(confidence), z, 0, 0);
    }
}
