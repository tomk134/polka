// cf7a9d328289d2a8, compute: CS_SkyRadianceCache_Camera_Gather.
// The light of the sky around the camera, on the six sides of a cube, and what the air lets through: a ray for each texel is marched through air, haze and clouds.
// Written by hand from the translation of the console's program; the names are guesses from what the values do.
// The console marches each ray step by step, one thread a ray: few rays with up to some hundred steps each, every step several textures
// one behind the other, so the card waits for the longest ray and is nearly empty. No step needs what the steps before it found, only
// where it begins: here K threads take K steps of a ray at the same time, and one thread puts them together in the console's order.
// mul1, one_less and mad stand where the bits depend on them.
#ifndef K
#define K 6
#endif
cbuffer User : register(b0) { uint4 user[2]; };
cbuffer C128 : register(b128, space1) { float4 Frame[1024]; };
cbuffer C129 : register(b129, space1) { float4 Air[1024]; };
cbuffer C130 : register(b130, space1) { float4 Shadow[1024]; };
cbuffer C131 : register(b131, space1) { float4 Camera[1024]; };
ByteAddressBuffer RawExposure : register(t128, space1);
ByteAddressBuffer RawView : register(t129, space1);
ByteAddressBuffer RawCap : register(t130, space1);
ByteAddressBuffer RawSun : register(t131, space1);
ByteAddressBuffer RawReach : register(t132, space1);
Texture3D CloudNoise : register(t0, space2);
Texture3D Weather : register(t1, space2);
Texture2D MultiScatter : register(t2, space2);
Texture2DArray SkyAbove : register(t3, space2);
Texture2DArray SkyBelow : register(t4, space2);
Texture2D Transmittance : register(t5, space2);
Texture2D CloudShadow : register(t6, space2);
Texture3D CloudAmbient : register(t7, space2);
Texture1D SunByHeight : register(t8, space2);
RWTexture2DArray<float4> LightPacked : register(u0, space2);
RWTexture2DArray<float4> Light : register(u1, space2);
RWTexture2DArray<float4> Through : register(u2, space2);
SamplerState ClampLut : register(s0);
SamplerState ClampZ : register(s1);
SamplerState Wrap : register(s2);
SamplerState ClampPoint : register(s3);

// A product, and a difference to one, rounded by themselves (mad keeps the compiler from regrouping them): where the console's translation has them so.
float mul1(float a, float b) { return mad(a, b, -0.0); }
float3 mul1(float3 a, float3 b) { return mad(a, b, -0.0); }
float3 one_less(float3 x) { return mad(x, -1.0, 1.0); }
static const float MIN_NORMAL = asfloat(0x00800000u);
static const float KM = asfloat(0x3A83126Fu);        // 0.001
static const float NEG_LOG2E = asfloat(0xBFB8AA3Bu); // -1.442695
static const float LUT_SCALE = asfloat(0x3F783E10u); // 0.96949..

// The reciprocal the console's program rounds by hand (whole-number remainder), for a count of steps.
float exact_rcp(float x) {
    uint xi = asuint(x);
    float r = 1.0 / x;
    uint ri = asuint(r);
    if (((xi >> 23) & 255u) - 1u > 250u) return r;
    uint m = (xi & 0x7FFFFFu) | 0x800000u;
    float scale = asfloat(ri & 0x7FFFFFFFu) * asfloat(xi & 0x7F800000u) * asfloat(0x34000000u);
    int whole = int(round(float(int(m * ((ri & 0x7FFFFFu) | 0x800000u))) * scale));
    uint q = ri - uint(whole);
    int rest = int((m * ((q & 0x7FFFFFu) | 0x800000u)) << 1);
    q -= rest > int(m) ? 1u : 0u;
    q += rest < -int(m) ? 1u : 0u;
    return asfloat(q);
}

struct Ray {          // what a ray's steps share
    float3 from;      // metres; z over the ground
    float radius;     // the planet's
    float3 dir;
    float end;
    float jitter;
    float phase_cloud, phase_mie, phase_air;
    float2 middle;    // the planet's axis
};

struct Air_ {         // what all steps share, from the constants
    float3 sun;
    float rp, rt, rt2, rp2, thick_rcp, edge, edge_rcp;
    float h_air_rcp, h_mie_rcp;
    float raw_shadow, raw_cloud, raw_cap;
    float3 around;
};

Air_ air_constants(float raw_shadow, float raw_cloud, float raw_cap) {
    Air_ a;
    a.sun = Frame[73].xyz;
    a.rp = Air[2].x; a.rt = Air[5].x;
    a.rt2 = a.rt * a.rt; a.rp2 = a.rp * a.rp;
    a.thick_rcp = 1.0 / (a.rt - a.rp);
    float e = max(0.0, mad(a.rt, a.rt, -a.rp2));
    a.edge = sqrt(e); a.edge_rcp = rsqrt(e);
    a.h_air_rcp = 1.0 / -Air[3].x;
    a.h_mie_rcp = 1.0 / -Air[4].x;
    a.raw_shadow = raw_shadow; a.raw_cloud = raw_cloud; a.raw_cap = raw_cap;
    return a;
}

// One kind of cloud (four in the weather map): how much of it is left of `amount` after the noise.
// Its 7 rows of constants begin at 186 + 7 * kind.
float cloud_kind(uint kind, float amount, float height, float4 noise, bool light, float before) {
    if (!(0.0 < amount)) return before;
    uint r = 186u + 7u * kind;
    float4 low = Frame[r], high = Frame[r + 1u], shape = Frame[r + 2u], c = Frame[r + 3u], d = Frame[r + 4u];
    float h = saturate(mad(height, shape.w, shape.z));
    float fine = mad(d.y, noise.w, c.y * noise.z);
    float base = mad(d.w - c.w, amount, c.w);
    float coarse = mad(d.x, noise.y, c.x * noise.x);
    float sum = mad(fine, mad(high.y - low.y, h, low.y), base);
    float strength = mad(high.w - low.w, h, low.w) * saturate(shape.x * amount);
    sum = mad(coarse, mad(high.x - low.x, h, low.x), sum);
    float v = max(0.0, strength * sum);
    float off;
    if (light) { float thin = Frame[r + 6u].x; off = abs(mad(-v, thin, amount)); v = thin * v; }
    else off = abs(amount - v);
    float mix_ = mad(Frame[149].w - Frame[149].z, saturate(mad(off, Frame[149].y, Frame[149].x)), Frame[149].z);
    return max(before, mix_ * v);
}

float clouds(float3 p, float height, bool light) { // p.z: over the ground
    float2 uv = mad(Frame[63].x, p.xy, 0.5);
    float4 w = Weather.SampleLevel(ClampZ, float3(uv, height), 0);
    if (!any(w > 0.0)) return 0.0;
    float mip = light ? 2.0 : 0.0;
    float4 noise;
    noise.xy = CloudNoise.SampleLevel(Wrap, mad(Frame[150].x, p, Frame[123].xyz), mip).xy;
    noise.zw = CloudNoise.SampleLevel(Wrap, mad(Frame[150].y, p, Frame[124].xyz), mip).xy;
    noise = mad(noise, 2.0, -1.0);
    w *= saturate(32.0 * height);
    float v = 0.0;
    v = cloud_kind(0, w.x, height, noise, light, v);
    v = cloud_kind(1, w.y, height, noise, light, v);
    v = cloud_kind(2, w.z, height, noise, light, v);
    v = cloud_kind(3, w.w, height, noise, light, v);
    return saturate(v);
}

// The march's step at `t`, `step` long: the light it adds in front of what came before, and what it lets through.
void sky_step(Ray ray, Air_ a, float t, float step, out float3 light, out float3 through) {
    float s = min(mad(step, ray.jitter, t), ray.end);
    float3 at = mad(s, ray.dir, ray.from);
    float over = at.z;
    at.z = ray.radius + over;
    float2 rel = at.xy - ray.middle;
    float dist = sqrt(mad(at.z, at.z, mad(rel.x, rel.x, rel.y * rel.y)));
    float height = saturate((dist - ray.radius - Frame[62].x) * Frame[62].z);

    // in kilometres, the planet's middle at zero
    float3 k = float3(KM * at.x, KM * at.y, mad(KM, over, a.rp));
    float k2 = mad(k.z, k.z, mad(k.x, k.x, k.y * k.y));
    float kl = sqrt(k2);
    float3 up = mul1(k, rsqrt(max(k2, MIN_NORMAL)));
    float alt = kl - a.rp;
    alt = max(min(alt, asfloat(0x3D4CCCCDu)), min(max(alt, asfloat(0x3D4CCCCDu)), a.rt - a.rp));
    float3 q = k;
    if (kl <= asfloat(0x3D4CCCCDu) + a.rp) { q = mul1(a.rp + alt, up); kl = sqrt(mad(q.z, q.z, mad(q.x, q.x, q.y * q.y))); }
    float q2 = mad(q.z, q.z, mad(q.y, q.y, q.x * q.x));
    float3 qn = mul1(q, rsqrt(max(q2, MIN_NORMAL)));

    float v_ms = saturate(LUT_SCALE * (saturate(mul1(max(0.0, kl - a.rp), a.thick_rcp)) + 0.015625));
    float sun_up = mad(a.sun.z, up.z, mad(a.sun.x, up.x, a.sun.y * up.y));
    float u_ms0 = LUT_SCALE * (saturate(mad(sun_up, 0.5, 0.5)) + 0.015625);
    float mu = mad(a.sun.z, qn.z, mad(a.sun.x, qn.x, a.sun.y * qn.y));
    float ql = sqrt(q2);
    float far_ = max(0.0, mad(-mu, ql, sqrt(mad(q2, mad(mu, mu, -1.0), a.rt2))));
    float near_ = a.rt - ql;
    float rho = sqrt(max(0.0, q2 - a.rp2));
    float2 uv_t = float2(mul1(far_ - near_, 1.0 / (a.edge - near_ + rho)), mul1(rho, a.edge_rcp));
    float3 sun_through = Transmittance.SampleLevel(ClampLut, uv_t, 0).xyz;
    float3 multi = MultiScatter.SampleLevel(ClampLut, float2(saturate(u_ms0), v_ms), 0).xyz;

    // densities
    float e = mul1(asfloat(0x3FB8AA3Bu), alt);
    float air_d = exp2(mul1(e, a.h_air_rcp)), mie_d = exp2(mul1(e, a.h_mie_rcp));
    float3 air = mul1(Air[3].yzw, air_d);
    float3 mie = mul1(Air[4].yzw, mie_d);
    float ozone = saturate(Air[7].x > alt ? mad(Air[7].z, alt, Air[7].y) : mad(Air[8].x, alt, Air[7].w));
    float3 scatter = mul1(KM, mad(Air[4].yzw, mie_d, air));
    float3 extinct = mul1(KM, mad(Air[8].yzw, ozone, mad(Air[6].xyz + Air[4].yzw, mie_d, air)));
    if (Frame[69].w > 0.0) {
        float3 more = MultiScatter.SampleLevel(ClampLut, float2(saturate(Air[1].x + u_ms0), v_ms), 0).xyz;
        multi = mad(Air[0].w, more, multi);
    }
    float3 around = mul1(Air[0].y, mul1(multi, scatter));

    // the planet's shadow
    float along = mad(a.sun.z, q.z, mad(a.sun.x, q.x, a.sun.y * q.y));
    float3 off = mad(-along, a.sun, q);
    float lit = max(0.0 < along ? 1.0 : 0.0, saturate(1.0 - a.rp + sqrt(mad(off.z, off.z, mad(off.x, off.x, off.y * off.y)))));

    // haze by distance and by height
    float bias = Air[11].z;
    float u = saturate(Air[14].x * s);
    float gain = Air[11].w * (bias - u);
    float curve;
    if (bias > u) curve = mul1(bias * u, 1.0 / (gain + u));
    else curve = mad((u - 1.0) * (1.0 - bias), 1.0 / mad(gain, -1.0, asfloat(0x3F800008u) - u), 1.0);
    float haze = mad(Air[12].y - Air[12].x, saturate(mad(dist, Air[14].y, Air[14].z)), Air[12].x) * mad(Air[11].y - 1.0, saturate(curve), 1.0);

    float3 single = mul1(sun_through, mul1(KM, air * ray.phase_air + mie * ray.phase_mie));
    float3 sun_light = mul1(mul1(Frame[162].xyz, mad(single, lit, around)), haze);
    float3 scat = mul1(scatter, haze);
    float3 sigma = mul1(extinct, haze);
    float whole = max(max(scat.x, scat.y), scat.z);

    float cloud = 0.0;
    float3 cloud_scat = 0.0;
    float3 lp = float3(at.xy, over);
    if (0.0 < height && height < 1.0) {
        cloud = clouds(lp, height, false);
        cloud_scat = Frame[53].xyz * cloud;
        sigma = mad(Frame[59].xyz, cloud, sigma);
        whole = max(max(cloud_scat.x, cloud_scat.y), cloud_scat.z) + whole;
    }

    // the clouds' shadow map
    float3 c = Camera[12].xyz + lp;
    float3 sh;
    sh.x = Shadow[33].w + mad(Shadow[33].z, c.z, mad(Shadow[33].y, c.y, Shadow[33].x * c.x));
    sh.y = Shadow[34].w + mad(Shadow[34].z, c.z, mad(Shadow[34].y, c.y, Shadow[34].x * c.x));
    sh.z = Shadow[35].w + mad(Shadow[35].z, c.z, mad(Shadow[35].y, c.y, Shadow[35].x * c.x));
    float2 edge = abs(mad(sh.xy, 2.0, -1.0));
    float fade = 1.0, depth = 0.0;
    if (!(edge.x > 1.0 || edge.y > 1.0)) {
        float3 m = CloudShadow.SampleLevel(ClampPoint, sh.xy, 1.0).xyz;
        depth = min(m.z, max(0.0, mad(m.y, sh.z, -m.x)));
        fade = saturate(10.0 * (max(edge.x, edge.y) - 0.9));
    }
    float open = mad(exp2(NEG_LOG2E * depth), 1.0, Frame[68].y);
    float open1 = saturate(open);
    float open_fade = saturate(1.0 - open) * fade;

    float3 in_cloud = 0.0;
    if (0.0 < cloud) {
        float3 sun_color = mul1(a.raw_shadow, mul1(Frame[69].xyz, SunByHeight.SampleLevel(ClampPoint, exp2(mul1(0.25, log2(asfloat(0x3903126Fu) * over))), 0).xyz));
        float3 sky_color = a.raw_cloud * CloudAmbient.SampleLevel(ClampZ, float3(mad(Frame[63].x, at.xy, 0.5), height), 0).xyz;
        // four steps to the sun, at 500 m * ((i + 0.5) / 4)^2 (the console's count is 4 whatever the light left over is)
        float3 left = 1.0;
        float last = 0.0;
        for (uint i = 0; i < 4u; i++) {
            float w = (float(i) + 0.5) * 0.25;
            float far = mul1(500.0, w * w);
            float3 l = mad(Frame[74].xyz, far, lp);
            float2 r = l.xy - ray.middle;
            float up_ = ray.radius + l.z;
            float h = saturate((sqrt(mad(up_, up_, mad(r.x, r.x, r.y * r.y))) - ray.radius - Frame[62].x) * Frame[62].z);
            float d = 0.0;
            if (0.0 < h && h < 1.0) d = clouds(l, h, true);
            left = mul1(left, exp2(mul1(mul1(NEG_LOG2E, far - last), mul1(Frame[59].xyz, d))));
            last = far;
            if (left.x == 0.0 || left.y == 0.0 || left.z == 0.0) break;
        }
        float dense = max(max(cloud_scat.x, cloud_scat.y), cloud_scat.z);
        float sun_part = saturate(asfloat(0x3F8E38E4u) * (open1 - 0.1 + open_fade));
        left = saturate(asfloat(0x3F814AFDu) * (left - 0.01));
        float rim = mad(abs(Frame[69].w), sun_part - 1.0, 1.0);
        float direct = mad(asfloat(0x3EA2F983u), saturate(mad(dense, Frame[130].y, Frame[131].y)), mul1(saturate(mad(dense, Frame[130].x, Frame[131].x)), ray.phase_cloud));
        float ambient = saturate(mad(dense, Frame[130].z, Frame[131].z));
        float3 soft = mad(0.75, mad(-rim, left, 1.0), mul1(rim, left));
        in_cloud = mad(mul1(ambient, sky_color), soft, mul1(mul1(mul1(sun_color, left), direct), sun_part));
    }

    float shade = saturate(asfloat(0x3FAAAAABu) * (open1 - 0.25 + (Frame[68].z - open1) * fade));
    float3 seen = mul1(sun_light, shade);
    seen = max(min(seen, 0.0), min(max(seen, 0.0), a.raw_cap));
    through = exp2(mul1(mul1(NEG_LOG2E, step), sigma));
    float w0 = (0.0 < whole && asuint(Shadow[3].w) == 0u) ? mul1(whole, 1.0 / whole) : 1.0;
    float3 inside = mul1(in_cloud, cloud_scat);
    {
        float2 uv = mad(a.around.z, c.xy, a.around.xy);
        float3 below = SkyBelow.SampleLevel(ClampPoint, float3(uv, 0.0), 0).xyz, above = SkyAbove.SampleLevel(ClampPoint, float3(uv, 0.0), 0).xyz;
        float3 all = mad(mul1(a.raw_cloud, mul1(asfloat(0x3F62DFCFu), above - below)), saturate(Frame[134].w * over), mul1(a.raw_cloud, mul1(asfloat(0x3F62DFCFu), below)));
        inside = mad(in_cloud, cloud_scat, mul1(Frame[162].w, mul1(mul1(Frame[161].z, mul1(0.0 < whole ? mul1(whole, 1.0 / whole) : 1.0, scat)), all)));
    }
    light = mul1(mul1(mad(w0, seen, inside), one_less(through)), 1.0 / max(asfloat(0x358637BDu), sigma));
}

// The noise the ray's steps are shifted by, from whole numbers.
static const uint M24 = 0xFFFFFFu;
float ray_noise(uint4 v) {
    v = 12616645u * (v & M24) + 1013904223u;
    v.x += (v.y & M24) * (v.w & M24);
    v.y += (v.z & M24) * (v.x & M24);
    v.z += (v.x & M24) * (v.y & M24);
    v.w += (v.y & M24) * (v.z & M24);
    v ^= v >> 12;
    v.x += (v.y & M24) * (v.w & M24);
    return asfloat(0x33800000u) * float(v.x & M24);
}

// The phase functions of a ray whose cosine to the sun is `mu`.
void ray_phases(inout Ray ray, float mu) {
    float g = Frame[126].w, two = mu + mu;
    float a = exp2(mad(1.0 / (g + asfloat(0x407A4231u)), asfloat(0xC04BC226u), asfloat(0xBF1E6B0Du)));
    float b = exp2(mul1(asfloat(0xBE1256A2u), 1.0 / (g + asfloat(0xBFD5F506u))));
    float c = exp2(mad(1.0 / (g + asfloat(0x40B0E76Du)), asfloat(0xC13F6CF1u), asfloat(0x40A758F9u)));
    float d = exp2(mad(1.0 / (g + asfloat(0xBF243EC9u)), asfloat(0xBF5D4290u), asfloat(0xBF75EEB0u)));
    float mu2 = mu * mu;
    float pa = mul1(mul1(asfloat(0x3DA2F983u), mad(-a, a, 1.0)), 1.0 / exp2(mul1(1.5, log2(mad(-two, a, mad(a, a, 1.0))))));
    float pb = mul1(mul1(asfloat(0x3DA2F983u), mad(-b, b, 1.0)), 1.0 / exp2(mul1(1.5, log2(mad(-two, b, mad(b, b, 1.0))))));
    float down = 1.0 / mad(mul1(asfloat(0x3EAAAAABu), c), mad(mul1(a, a), 2.0, 1.0), 1.0);
    ray.phase_cloud = mad(mad(pa * mad(mu2, c, 1.0), down, -pb), d, pb);
    float m = Air[6].w;
    float side = mad(mu, mu, 1.0);
    ray.phase_air = asfloat(0x3D747645u) * side;
    ray.phase_mie = mul1(mul1(mul1(mul1(asfloat(0x3DF47645u), mad(-m, m, 1.0)), 1.0 / mad(m, m, 2.0)), side), 1.0 / exp2(mul1(1.5, log2(mad(-two, m, mad(m, m, 1.0))))));
}

groupshared float3 step_light[64 * K];
groupshared float3 step_through[64 * K];
groupshared uint over_[64]; // the ray came to its end
groupshared uint alive; // the last round (from 1) after which a ray had to go on

float2 roots(float b, float a4, float c, float twice, bool flat_, bool other = false) { // of a quadratic, -1: none; `other`: rounded another way
    float d = other ? mad(-a4, c, b * b) : mad(b, b, -(a4 * c));
    float q = sqrt(d), r = 1.0 / twice;
    return (0.0 > d || flat_) ? -1.0 : mad(float2(-b - q, q - b), r, -0.0);
}

// The steps grow over the first Frame[65].w metres.
float next_size(float size, float t, float grow_rcp, float stride_len) {
    float f = saturate(t * grow_rcp);
    return max(0.1, 1.0 > f ? mad(3.0, f, 1.0) * stride_len : size);
}

[numthreads(8, 8, K)]
void main(uint3 group : SV_GroupID, uint3 thread : SV_GroupThreadID, uint index : SV_GroupIndex) {
    uint shifts = user[1].w;
    uint3 pixel = uint3(group.xy * 8u + thread.xy, group.z);
    uint slot = thread.z, ray_index = index & 63u;

    // the texel of this frame's share on a side of the cube around the camera
    uint4 share = asuint(Frame[175]);
    uint2 texel = share.zw + share.y * pixel.xy;
    float2 middle = asfloat(RawView.Load2(600u + (shifts & 12u)));
    float2 sq = (float2(texel) + 0.5) * (1.0 / float(share.x));
    sq = float2(mad(sq.x, 2.0, -1.0), mad(sq.y, -2.0, 1.0));
    float3 mx = Frame[pixel.z + 3u].xyz, my = Frame[pixel.z + 9u].xyz, mz = Frame[pixel.z + 15u].xyz;
    Ray ray;
    ray.dir = float3(mad(mx.x, sq.x, mad(mx.y, sq.y, mx.z)), mad(my.x, sq.x, mad(my.y, sq.y, my.z)), mad(mz.x, sq.x, mad(mz.y, sq.y, mz.z)));
    ray.dir = mul1(ray.dir, rsqrt(max(mad(ray.dir.z, ray.dir.z, mad(ray.dir.x, ray.dir.x, ray.dir.y * ray.dir.y)), MIN_NORMAL)));
    float radius = Frame[145].z;
    ray.from = Frame[176].xyz; ray.radius = radius;
    ray.middle = middle;

    // where the ray meets the clouds' lower and upper bound and the planet
    float2 rel = ray.from.xy - middle;
    float up = radius + ray.from.z;
    float r2 = mad(up, up, mad(rel.x, rel.x, rel.y * rel.y));
    float dd2 = mad(ray.dir.x, ray.dir.x, ray.dir.y * ray.dir.y);
    float dd = mad(ray.dir.z, ray.dir.z, dd2);
    float b = mad(up, ray.dir.z, mad(rel.x, ray.dir.x, rel.y * ray.dir.y)) * 2.0;
    float a4 = 4.0 * dd, twice = dd + dd;
    bool flat_ = 0.0 == dd;
    float low = Frame[62].x + radius, high = Frame[62].y + radius;
    float2 at_low = roots(b, a4, mad(low, -low, r2), twice, flat_);
    float2 at_high = roots(b, a4, mad(-high, high, r2), twice, flat_, true);
    float3 k = float3(mad(KM, ray.from.xy, -Air[2].yz), Air[2].x + mad(KM, ray.from.z, -Air[2].w));
    float kb = mad(k.z, ray.dir.z, mad(k.x, ray.dir.x, k.y * ray.dir.y)) * 2.0;
    float kc = mad(-Air[2].x, Air[2].x, mad(k.z, k.z, mad(k.x, k.x, k.y * k.y)));
    float2 at_ground = 1000.0 * roots(kb, a4, kc, twice, flat_);
    bool high_up = 0.0 < saturate((sqrt(r2) - radius - Frame[62].x) * Frame[62].z); // the camera is over the clouds' lower bound
    float low_first = min(at_low.x, at_low.y);
    float start = max(Frame[135].x, high_up ? 0.0 : max(at_low.x, at_low.y));
    float reach = high_up && 0.0 < low_first ? low_first : Frame[145].w + Frame[145].w;
    float stop = (at_high.x > 0.0 || at_high.y > 0.0) ? min(reach, max(at_high.x, at_high.y)) : 0.0;
    if (0.0 < at_ground.x && 0.0 < at_ground.y && !(asfloat(RawReach.Load(56u + ((shifts >> 6) & 12u))) >= reach))
        stop = min(min(reach, at_ground.x), at_ground.y);
    float least = Frame[65].z;
    ray.end = min(Frame[128].z, stop);
    bool go = start <= ray.end && least < 1.0;

    float3 light = 0.0, through = 1.0;
    float exposure = asfloat(RawExposure.Load(8u + ((shifts << 2) & 12u)));
    {
        float3 n = mul1(ray.dir, rsqrt(max(dd, MIN_NORMAL)));
        float stride_len = share.y != 1u ? mul1(150.0, 2.0 - saturate((ray.dir.z - 0.25) * 2.0)) : 50.0;
        float grow_rcp = 1.0 / Frame[65].w;
        float len = ray.end - start;
        float count = len * exact_rcp(stride_len);
        float size = max(asfloat(0x358637BDu), mul1(len, 1.0 / max(8.0, round(count))));
        ray_phases(ray, min(max(mad(Frame[73].z, n.z, mad(Frame[73].x, n.x, Frame[73].y * n.y)), -1.0), 1.0));
        ray.jitter = ray_noise(uint4(texel, pixel.z, asuint(Frame[176].w)));
        Air_ air = air_constants(asfloat(RawSun.Load(156u + ((shifts >> 4) & 12u))), exposure, asfloat(RawCap.Load(1224u + ((shifts >> 2) & 12u))));
        air.around = asfloat(RawView.Load3(1996u + (shifts & 12u)));

        float t = start;
        for (uint round_ = 1u; round_ <= 4096u / K; round_++) { // (the console ends after 4096 steps too)
            // this round's K steps of every ray: one each. (their places need the sums before them)
            float my_t = t, my_size = size, tt = t, ts = size;
            for (uint i = 0; i < K; i++) {
                ts = min(ts, max(0.01, ray.end - tt));
                if (i == slot) { my_t = tt; my_size = ts; }
                tt += ts;
                ts = next_size(ts, tt, grow_rcp, stride_len);
            }
            if (go && !(my_t > ray.end) && (round_ == 1u || over_[ray_index] == 0u)) {
                float3 l, h;
                sky_step(ray, air, my_t, my_size, l, h);
                step_light[index] = l; step_through[index] = h;
            }
            GroupMemoryBarrierWithGroupSync();
            if (slot == 0u && go) {
                for (uint i = 0; i < K; i++) {
                    size = min(size, max(0.01, ray.end - t));
                    t += size;
                    size = next_size(size, t, grow_rcp, stride_len);
                    float3 h = step_through[ray_index + 64u * i];
                    light = mad(step_light[ray_index + 64u * i], through, light);
                    through *= h;
                    if ((least >= through.x && least >= through.y && least >= through.z) || t > ray.end) { go = false; break; }
                }
                over_[ray_index] = go ? 0u : 1u;
                if (go) alive = round_;
            }
            GroupMemoryBarrierWithGroupSync();
            if (alive != round_) break;
            t = tt; size = ts;
        }
    }
    if (slot != 0u) return;

    // what is behind the air, as far as it can be seen
    float left_rcp = 1.0 / (1.0 - least);
    if (isinf(left_rcp)) left_rcp = abs(left_rcp);
    float3 seen = saturate((through - least) * left_rcp);
    k.z = Air[2].x - Air[2].w + KM * ray.from.z; // (the console adds in another order here)
    kb = mad(k.z, ray.dir.z, mad(k.x, ray.dir.x, k.y * ray.dir.y)) * 2.0;
    kc = mad(k.z, k.z, mad(k.x, k.x, k.y * k.y)) - Air[2].x * Air[2].x;
    float2 g = roots(kb, a4, kc, twice, flat_);
    bool ground = g.x < 0.0 ? 0.0 < g.y : g.y < 0.0 ? 0.0 < g.x : 0.0 < min(g.x, g.y);

    light *= asfloat(RawExposure.Load(12u + ((shifts << 2) & 12u)));
    if (asuint(Frame[150].w) & 32u) { // three numbers of 9 bits with one exponent
        float3 c = min(max(light, 0.0), 65408.0);
        uint e = (asuint(max(max(max(asfloat(0x37800000u), c.x), c.y), c.z)) + 125845504u) & 0x7F800000u;
        uint3 m = asuint(asfloat(e) + c);
        float whole = asfloat(((m.z << 18) | ((e << 4) + 0x10000000u)) | (m.y << 9) | (m.x & 511u));
        LightPacked[pixel] = float4(whole, 0.0, whole, whole);
    } else Light[pixel] = float4(light, 0.0);
    Through[pixel] = float4(seen, ground ? 1.0 : 0.0);
}
