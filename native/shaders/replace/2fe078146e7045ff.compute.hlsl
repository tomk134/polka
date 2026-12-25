// 2fe078146e7045ff CS_Primary_Shade: shades what the first diffuse rays hit. One wave of 32 is one probe and its 32 rays.
// Out of the listing by script, then by hand: the probe cache lookups (both side by side, their loads asked for together), the light loop
// (every ray walks its own lights), the bounce lights, and the haze along the ray (one run in place of three copies).
// Not to be compiled precise. Every loop has a counter that ends it.
cbuffer C0 : register(b0, space0) { uint4 b0[3]; };
cbuffer C128 : register(b128, space1) { uint4 b128[4096]; };
cbuffer C129 : register(b129, space1) { uint4 b129[4096]; };
cbuffer C130 : register(b130, space1) { uint4 b130[4096]; };
cbuffer C131 : register(b131, space1) { uint4 b131[4096]; };
cbuffer C132 : register(b132, space1) { uint4 b132[4096]; };
cbuffer C133 : register(b133, space1) { uint4 b133[4096]; };
cbuffer C134 : register(b134, space1) { uint4 b134[4096]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);
SamplerComparisonState s4 : register(s4, space0);
SamplerState s5 : register(s5, space0);
SamplerState s6 : register(s6, space0);
ByteAddressBuffer t0 : register(t0, space2);
ByteAddressBuffer t1 : register(t1, space2);
ByteAddressBuffer t2 : register(t2, space2);
ByteAddressBuffer t3 : register(t3, space2);
ByteAddressBuffer t4 : register(t4, space2);
ByteAddressBuffer t5 : register(t5, space2);
ByteAddressBuffer t6 : register(t6, space2);
Buffer<float4> t7 : register(t7, space2);
Texture2D<float4> t8 : register(t8, space2);
Buffer<float4> t9 : register(t9, space2);
Texture3D<uint4> t10 : register(t10, space2);
Buffer<float4> t11 : register(t11, space2);
Texture2D<float4> t12 : register(t12, space2);
Buffer<float4> t13 : register(t13, space2);
Texture2D<float4> t14 : register(t14, space2);
Texture2DArray<float4> t15 : register(t15, space2);
Texture2D<float4> t16 : register(t16, space2);
Texture2D<float4> t17 : register(t17, space2);
Texture2D<float4> t18 : register(t18, space2);
Texture1D<float4> t19 : register(t19, space2);
TextureCube<float4> t20 : register(t20, space2);
TextureCube<float4> t21 : register(t21, space2);
Texture2D<float4> t22 : register(t22, space2);
Texture2DArray<float4> t23 : register(t23, space2);
Texture2D<float4> t24 : register(t24, space2);
Buffer<float4> t25 : register(t25, space2);
Texture2D<float4> t26 : register(t26, space2);
TextureCube<float4> t27 : register(t27, space2);
Texture2D<float4> t28 : register(t28, space2);
Texture2D<float4> t29 : register(t29, space2);
Texture2D<float4> t30 : register(t30, space2);
Texture2D<float4> t31 : register(t31, space2);
Buffer<float4> t32 : register(t32, space2);
Texture2D<float4> t33 : register(t33, space2);
Texture2D<float4> t34 : register(t34, space2);
Texture2D<float4> t35 : register(t35, space2);
Texture2D<float4> t36 : register(t36, space2);
Texture2D<float4> t37 : register(t37, space2);
Texture2D<float4> t38 : register(t38, space2);
Texture2D<float4> t39 : register(t39, space2);
Texture2D<float4> t40 : register(t40, space2);
Texture2D<float4> t41 : register(t41, space2);
Texture2D<float4> t42 : register(t42, space2);
Buffer<float4> t43 : register(t43, space2);
Texture2D<float4> t44 : register(t44, space2);
Texture2DArray<float4> t45 : register(t45, space2);
ByteAddressBuffer t128r : register(t128, space1);
ByteAddressBuffer t129r : register(t129, space1);
ByteAddressBuffer t130r : register(t130, space1);
ByteAddressBuffer t131r : register(t131, space1);
ByteAddressBuffer t132r : register(t132, space1);
ByteAddressBuffer t133r : register(t133, space1);
ByteAddressBuffer t252r : register(t252, space1);
RWByteAddressBuffer u0 : register(u0, space2);

// ---- the irradiance cache: a clipmap of grids of probes. An entry (t9): bits 0-16 the probe, 17-28 the room it
// belongs to, 29 empty, 31 of every room. A point takes one of the eight probes around it; when that one does not
// see it, or lies behind its surface, the first of the eight that does.
#ifndef P
#define P
#endif
static const float LEAST = 0.01f;
struct Grid { uint2 n; uint first; uint3 at; float4 a; float b; };  // cells across and up; where the level begins; the lower corner; the level's offsets and sizes
struct Around { float3 lo, hi; };                                   // middles of the lower and upper cells, axis by axis

uint cacheRow(Grid g, uint i) {
  uint3 c = min(g.at + uint3(i >> 2u, (i >> 1u) & 1u, i & 1u), uint3(g.n.x, g.n.x, g.n.y) - 1u);
  return (((g.n.y * c.y) + c.z) + ((g.n.y * c.x) * g.n.x)) + g.first;
}
Around cacheAround(Grid g) {
  uint3 lo = min(g.at, uint3(g.n.x, g.n.x, g.n.y) - 1u), hi = min(g.at + 1u, uint3(g.n.x, g.n.x, g.n.y) - 1u);
  float w = 1.0f / float(g.n.x), h = 1.0f / float(g.n.y);
  Around r;
  r.lo.x = mad(g.a.w, mad((0.5f + float(lo.x)) * w, 2.0f, -1.0f), g.a.x);
  r.hi.x = mad(g.a.w, mad((0.5f + float(hi.x)) * w, 2.0f, -1.0f), g.a.x);
  r.lo.y = mad(g.a.w, mad((0.5f + float(lo.y)) * w, 2.0f, -1.0f), g.a.y);
  r.hi.y = mad(g.a.w, mad((0.5f + float(hi.y)) * w, 2.0f, -1.0f), g.a.y);
  r.lo.z = mad(g.b, mad((0.5f + float(lo.z)) * h, 2.0f, -1.0f), g.a.z);
  r.hi.z = mad(g.b, mad((0.5f + float(hi.z)) * h, 2.0f, -1.0f), g.a.z);
  return r;
}
float3 cachePlace(Around r, uint i) { return select(bool3((i & 4u) != 0u, (i & 2u) != 0u, (i & 1u) != 0u), r.hi, r.lo); }
// a direction on the octahedral map of a probe's depths
float2 cacheOct(float3 d, float r) {
  float x = select(d.x == 0.0f, 0.0f, d.x * -r), y = select(d.y == 0.0f, 0.0f, d.y * -r), z = select(d.z == 0.0f, 0.0f, d.z * r);
  float ax = abs(x), ay = abs(y);
  float t = min(ax, ay) * (1.0f / ((5.421011e-20f) + max(ax, ay)));
  float p = mad(mad(mad(mad(mad(t, -0.025139097f, 0.041903883f), t, 0.08817707f), t, -0.24733374f), t, 0.0061572017f), t, 0.63622653f);
  float s = sqrt(1.0f - abs(z));
  float a = select(ax < ay, mad(-p, t, 0.99999595f), mad(p, t, 4.0675855e-06f));
  float u = mad(s, -a, s);
  float ox = select(z > 0.0f, mad(-a, s, 1.0f), u), oy = select(z > 0.0f, 1.0f - u, a * s);
  return asfloat(asuint(float2(ox, oy)) ^ (asuint(float2(x, y)) & 0x80000000u));
}
float cacheSharp(float w) { return select(w < 0.2f, (24.999998f * (w * w)) * w, w); }
float below1(float x) { return select(x >= 1.0f, 0.99999994f, x); }
// how much of the point p (its surface looks along n) a probe d away sees; its depths blended first (sees), or compared one by one (lit)
// the four depths of a probe around a direction, and how far between them it lies
struct Depths { float4 g; float fx, fy; };
Depths cacheDepths(uint e, float3 d, float r, float2 texel) {
  float2 o = cacheOct(d, r); Depths q;
  q.g = t14.GatherRed(s1, float2(texel.x * (mad(4.0f, o.x, 4.0f + (float(((e & 127u) * 10u) | 1u)))), texel.y * (mad(4.0f, o.y, 4.0f + (float((((e & 0x1ffffu) >> 7u) * 10u) | 1u))))));
  q.fx = below1(frac(mad(o.x, 4.0f, 3.5f))); q.fy = below1(frac(mad(o.y, 4.0f, 3.5f)));
  return q;
}
float cacheSees(Depths q, float d2, float most) {
  float x = min(abs(q.g.x), most), w = min(abs(q.g.w), most);
  float up = mad((min(abs(q.g.z), most)) - w, q.fx, w), down = mad((min(abs(q.g.y), most)) - x, q.fx, x);
  return select(mad(down - up, q.fy, up) >= sqrt(d2), 1.0f, 0.0f);
}
float cacheLit(Depths q, float d2) {
  float4 k = select(abs(q.g) >= sqrt(d2), 1.0f, 0.0f);
  float up = mad(k.z - k.w, q.fx, k.w), down = mad(q.fx, k.y - k.x, k.x);
  return mad(down - up, q.fy, up);
}
// The eight entries around a point, asked for together, and which of the probes may count at all: there, of the room,
// and in front of the surface: a weight of 0.01 asks for a cosine of 0.0737 (25 c^3).
struct Eight { uint4 a, b; };
Eight cacheEight(Grid g) {
  uint3 top = uint3(g.n.x, g.n.x, g.n.y) - 1u, lo = min(g.at, top), hi = min(g.at + 1u, top);
  uint x0 = ((g.n.y * lo.x) * g.n.x) + g.first, x1 = ((g.n.y * hi.x) * g.n.x) + g.first, y0 = g.n.y * lo.y, y1 = g.n.y * hi.y;
  Eight r;
  r.a.x = asuint(t9.Load((x0 + y0) + lo.z).x); r.a.y = asuint(t9.Load((x0 + y0) + hi.z).x); r.a.z = asuint(t9.Load((x0 + y1) + lo.z).x); r.a.w = asuint(t9.Load((x0 + y1) + hi.z).x);
  r.b.x = asuint(t9.Load((x1 + y0) + lo.z).x); r.b.y = asuint(t9.Load((x1 + y0) + hi.z).x); r.b.z = asuint(t9.Load((x1 + y1) + lo.z).x); r.b.w = asuint(t9.Load((x1 + y1) + hi.z).x);
  return r;
}
uint cacheOne(Eight r, uint k) { uint4 h = select((k & 4u) != 0u, r.b, r.a); uint2 q = select((k & 2u) != 0u, h.zw, h.xy); return select((k & 1u) != 0u, q.y, q.x); }
uint4 cacheGood(uint4 e, uint room) {
  uint4 r = select(e >> 31u == 0u, (e >> 17u) & 4095u, 8189u);
  bool4 mine = room == 8190u, any_ = and(r != 0u, r != 8189u), same = r == room;
  bool4 there = and(((e >> 29u) & 1u) == 0u, e != 0xffffffffu);
  return select(and(there, or(mine, select((bool4)(room == 8191u), any_, same))), 1u, 0u);
}
uint cacheMay(Eight v, Around r, float3 p, float3 n, uint room) {
  float3 a = r.lo - p, b = r.hi - p, an = a * n, bn = b * n, aa = a * a, bb = b * b;
  float4 cy = float4(an.y + an.z, an.y + bn.z, bn.y + an.z, bn.y + bn.z), ly = float4(aa.y + aa.z, aa.y + bb.z, bb.y + aa.z, bb.y + bb.z);
  float4 ca = an.x + cy, cb = bn.x + cy, la = aa.x + ly, lb = bb.x + ly;
  uint4 ga = cacheGood(v.a, room), gb = cacheGood(v.b, room);
  uint4 fa = select(and(ca > 0.0f, ca * ca > 0.0049f * la), ga, 0u), fb = select(and(cb > 0.0f, cb * cb > 0.0049f * lb), gb, 0u);
  return ((fa.x | (fa.y << 1u)) | ((fa.z << 2u) | (fa.w << 3u))) | ((((fb.x << 4u) | (fb.y << 5u)) | ((fb.z << 6u) | (fb.w << 7u))));
}
// the finest level that holds the point: all five asked for together. at: where it lies in that level, from -1 to 1
uint cacheLevel(uint base, uint last, float3 p, out float3 at) {
  float4 a[5]; float b[5];
  [unroll] for (uint i = 0u; i < 5u; i++) { a[i] = asfloat(t2.Load4(base + 1588u + i * 16u)); b[i] = asfloat(t2.Load(base + 1680u + i * 16u)); }
  uint l = 0u; bool on = true;
  at = float3(mad(a[0].w, p.x, a[0].x), mad(a[0].w, p.y, a[0].y), mad(b[0], p.z, a[0].z));
  [unroll] for (uint k = 1u; k < 5u; k++) {
    on = and(on, and(last >= k, or(or(abs(at.x) >= 1.0f, abs(at.y) >= 1.0f), abs(at.z) >= 1.0f)));
    at = select((bool3)on, float3(mad(a[k].w, p.x, a[k].x), mad(a[k].w, p.y, a[k].y), mad(b[k], p.z, a[k].z)), at);
    l = select(on, k, l);
  }
  return l;
}
// light of a probe towards n: nine terms, the root of the exposed value (the caller squares it)
struct Terms { float x, y, z, zx, yx, xz2, xz, zz; };
struct SH { uint4 a, b, c; uint2 d; };
SH cacheFetch(uint e, uint shift) { uint at = (e & 0x1ffffu) * 56u + shift; SH h; h.a = t4.Load4(at); h.b = t4.Load4(at + 16u); h.c = t4.Load4(at + 32u); h.d = t4.Load2(at + 48u); return h; }
float3 cacheLight(SH h, Terms k, float lift) {
  uint4 a = h.a, b = h.b, c = h.c; uint2 d = h.d;
  float3 v = float3(
    mad(f16tof32(b.x), k.z, mad(f16tof32(a.z), k.y, mad(f16tof32(a.y >> 16u), k.x, f16tof32(a.x) * 0.88622755f))),
    mad(f16tof32(b.x >> 16u), k.z, mad(f16tof32(a.w >> 16u), k.x, mad(f16tof32(a.z >> 16u), k.y, f16tof32(a.x >> 16u) * 0.88622755f))),
    mad(f16tof32(b.y >> 16u), k.x, mad(f16tof32(b.y), k.z, mad(f16tof32(a.w), k.y, f16tof32(a.y) * 0.88622755f))));
  v = float3(
    mad(f16tof32(c.z), k.yx, mad(f16tof32(c.x), k.xz, mad(f16tof32(b.w >> 16u), k.xz2, mad(f16tof32(b.z), k.zx, v.x)))),
    mad(f16tof32(c.z >> 16u), k.yx, mad(f16tof32(c.y >> 16u), k.xz2, mad(f16tof32(c.x >> 16u), k.xz, mad(f16tof32(b.z >> 16u), k.zx, v.y)))),
    mad(f16tof32(c.w >> 16u), k.xz2, mad(f16tof32(c.w), k.yx, mad(f16tof32(c.y), k.xz, mad(f16tof32(b.w), k.zx, v.z)))));
  return float3(
    exp2((log2(lift * (max(0.0f, mad(f16tof32(d.x), k.zz, v.x))))) * 0.5f),
    exp2((log2(lift * (max(0.0f, mad(f16tof32(d.x >> 16u), k.zz, v.y))))) * 0.5f),
    exp2((log2(lift * (max(0.0f, mad(f16tof32(d.y), k.zz, v.z))))) * 0.5f));
}
// ---- the lights that bounce (92 bytes each): how strong one is at p
struct Bounce { uint4 a; uint3 b; uint4 c, d; };
Bounce bounceLoad(uint at) { Bounce r; r.a = t5.Load4(at); r.b = t5.Load3(at + 16u); r.c = t5.Load4(at + 44u); r.d = t5.Load4(at + 64u); return r; }
float bounceWeight(Bounce l, float3 p) {
  float y = asfloat(l.a.y) - p.y, x = asfloat(l.a.x) - p.x, z = asfloat(l.a.z) - p.z;
  float d2 = mad(z, z, mad(x, x, y * y)), r = rsqrt(max(d2, 1.1754944e-38f)), reach = abs(asfloat(l.a.w));
  float c = mad((-0.0f) - asfloat(l.b.z), z * r, mad(asfloat(l.b.x), (-0.0f) - (x * r), (-0.0f) - (asfloat(l.b.y) * (y * r))));
  float s = saturate((saturate(c) - asfloat(l.c.x)) * asfloat(l.c.z)), n = (-0.0f) - s, s2 = s * s;
  float f = select(d2 == 0.0f, 0.0f, (1.0f / (reach * reach)) * d2), g = saturate(mad((-0.0f) - f, f, 1.0f));
  bool cut = or(or(asfloat(l.d.z) > 0.0f, asfloat(l.d.z) < 0.0f), or(or(asfloat(l.d.y) > 0.0f, asfloat(l.d.y) < 0.0f), or(asfloat(l.d.x) > 0.0f, asfloat(l.d.x) < 0.0f)));
  float k = saturate((mad((-0.0f) - asfloat(l.d.z), z, mad(asfloat(l.d.x), (-0.0f) - x, (-0.0f) - (asfloat(l.d.y) * y)))) + asfloat(l.d.w));
  return (((g * g) * s) * (mad(s2 * s2, mad(n, s, mad(n, s, 3.0f)), mad(s, n, s)))) * select(cut, k * k, 1.0f);
}

[WaveSize(32)] [numthreads(32, 1, 1)]
void main(uint3 groupId : SV_GroupID, uint laneInGroup : SV_GroupIndex) {
  bool go12735 = false, go23081 = false, go23381 = false, go4992 = false, go5021 = false, go7424 = false;
  P uint v536, v537, v539, v540, v544, v24567, v24568, v24661, v24662, v24663, v24664, v24665;
  P uint v24666, v24667;
  P float v538, v541, v542, v543, v545, v546, v547, v548, v24569;
  // 0
  P uint v1 = groupId.x;
  uint4 L4 = b0[1u];
  P uint v6 = v1 + L4.w;
  P uint v7 = laneInGroup;
  P uint v8 = WaveReadLaneFirst(v7);
  P uint v10 = WaveGetLaneIndex();
  P uint v12 = v10 & 7u;
  P uint v14 = (((v8 & 0xffffffe0u) + v10) >> 3u) & 3u;
  uint4 L18 = b0[2u];
  P uint v21 = (L18.x >> 24u) & 12u;
  P uint v22 = min(v21, 0x7fffffc0u);
  P uint v23 = 0x7fffffc0u - v22;
  uint2 L25 = t2.Load2(v21 + 1032u);
  float lift = asfloat(t128r.Load(((L18.x << 2u) & 12u) + 8u)); float2 probeTexel = asfloat(t2.Load2(v21 + 1748u));
  P uint v30 = v21 + 1416u;
  uint L31 = t2.Load(v30);
  uint4 L36 = b134[12u];
  uint4 L42 = b132[0u];
  uint4 L45 = b132[1u];
  P uint v50 = (L31 * L31) >> 5u;
  P float v54 = 1.0f / float(L25.x);
  P float v55 = 1.0f / float(L31);
  P uint v56 = v6 / v50;
  P uint v58 = v6 - (v56 * v50);
  P uint v59 = L31 >> 3u;
  P float4 L63 = t43.Load(min(v56, 0x7ffffffu));
  P uint v68 = v58 / v59;
  P uint v72 = ((v58 - (v68 * v59)) << 3u) + v12;
  P uint v76 = (v68 << 2u) + v14;
  P uint v82 = ((((L31 * v72) + v76) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
  P uint v84 = WaveReadLaneFirst(asuint(L63.x));
  P uint v85 = WaveReadLaneFirst(asuint(L63.y));
  P uint v86 = v84 >> 29u;
  P uint v87 = v84 & 0xfffffffu;
  P float4 L93 = t32.Load(min((v86 * L45.x) + v87, 0x7ffffffu));
  P uint v96 = WaveReadLaneFirst(asuint(L93.x));
  P uint v98 = (v96 >> 17u) & 4095u;
  P bool v99 = v98 != 0u;
  P uint v103 = v87 / L25.y;
  P uint v110 = v86 << 4u;
  uint4 L115 = t2.Load4((v110 + 1040u) + v21);
  uint L122 = t2.Load((v110 + 1132u) + v21);
  P float v129 = mad(asfloat(L115.w), mad((0.5f + (float(v87 / (L25.y * L25.x)))) * v54, 2.0f, -1.0f), asfloat(L115.x));
  P float v130 = mad(asfloat(L115.w), mad((0.5f + float(v103 % L25.x)) * v54, 2.0f, -1.0f), asfloat(L115.y));
  P float v131 = mad(asfloat(L122), mad((0.5f + (float(v87 - (v103 * L25.y)))) * (1.0f / float(L25.y)), 2.0f, -1.0f), asfloat(L115.z));
  P uint v152 = (((asuint(floor(((-0.25f) + v130) - asfloat(L36.y)))) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
  P uint v157 = ((v152 & 0xffffffu) * (v82 & 0xffffffu)) + ((((asuint(floor(((-0.25f) + v129) - asfloat(L36.x)))) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
  P uint v159 = (((asuint(floor(((-0.25f) + v131) - asfloat(L36.z)))) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
  P uint v160 = v157 & 0xffffffu;
  P uint v163 = (v160 * (v159 & 0xffffffu)) + v152;
  P uint v165 = v163 & 0xffffffu;
  P uint v167 = (v160 * v165) + v159;
  P uint v172 = (v165 * (v167 & 0xffffffu)) + v82;
  P uint v173 = (v163 >> 12u) ^ v163;
  P uint v182 = (((v173 & 0xffffffu) * (((v172 >> 12u) ^ v172) & 0xffffffu)) + ((v157 >> 12u) ^ v157)) & 0xffffffu;
  P float v192 = mad(asfloat(L42.z), mad(5.9604645e-08f, float(v182), -0.5f), 0.5f + float(v72));
  P float v193 = mad(asfloat(L42.z), mad(5.9604645e-08f, float(((v182 * (((v167 >> 12u) ^ v167) & 0xffffffu)) + v173) & 0xffffffu), -0.5f), 0.5f + float(v76));
  P float v200 = mad(select(v192 == 0.0f, 0.0f, v192 * v55), 2.0f, -1.0f);
  P float v202 = mad(select(v193 == 0.0f, 0.0f, v193 * v55), 2.0f, -1.0f);
  P float v208 = (1.0f - abs(v200)) - abs(v202);
  P float v211 = 1.0f - abs(v208);
  P float v221 = select(or(v211 > 0.0f, v211 < 0.0f), 0.7853982f * (mad((asfloat(asuint(v202) & 0x7fffffffu)) - (asfloat(asuint(v200) & 0x7fffffffu)), 1.0f / v211, 1.0f)), 0.0f);
  P uint v224 = v85 >> 7u;
  P uint v226 = v85 & 127u;
  P float v227 = (-0.0f) - v211;
  P float v228 = mad(v227, v211, 1.0f);
  P uint v232 = (((L31 * v85) * L31) + v72) + (L31 * v76);
  P uint v233 = L31 + 2u;
  P uint v244 = (v232 << 2u) + (v232 << 1u);
  P float4 L250 = t25.Load(min(v244, 0x7ffffffu));
  P float4 L256 = t25.Load(min(v244 | 1u, 0x7ffffffu));
  P float4 L260 = t25.Load(min(v244 + 2u, 0x7ffffffu));
  P float4 L265 = t25.Load(min(v244 + 3u, 0x7ffffffu));
  P float4 L270 = t44.Load(int3((v72 + (v233 * v226)) + 1u, (v76 + (v233 * v224)) + 1u, 0u));
  P float4 L273 = t25.Load(min(v244 + 4u, 0x7ffffffu));
  P float4 L277 = t25.Load(min(v244 + 5u, 0x7ffffffu));
  P float v283 = mad(v221, 0.15915494f, (-0.0f) - trunc(0.15915494f * v221));
  P float v287 = (v283 - round(v283)) * 6.2831855f;
  P float v288 = sin(v287);
  P float v290 = cos(v287);
  P float v295 = (sqrt(mad(v227, v211, 2.0f))) * v211;
  P uint v301 = (asuint(L256.x) << 8u) | asuint(L250.x);
  P uint v309 = (asuint(L260.x) << 16u) | v301;
  P float v310 = (select(v202 < 0.0f, (-0.0f) - abs(v288), asfloat(asuint(v288) & 0x7fffffffu))) * v295;
  P float v315 = select(v208 < 0.0f, (-0.0f) - abs(v228), asfloat(asuint(v228) & 0x7fffffffu));
  P float v317 = (select(v200 < 0.0f, (-0.0f) - abs(v290), asfloat(asuint(v290) & 0x7fffffffu))) * v295;
  P uint v320 = (asuint(L265.x) << 24u) | v309;
  bool f1_ = (asuint(L250.x) & 1u) == 0u;
  P float v506 = mad(0.06451613f, float((v301 >> 11u) & 31u), -1.0f);
  P float v507 = mad(0.06451613f, float((v301 >> 6u) & 31u), -1.0f);
  P float v513 = (1.0f - abs(v506)) - abs(v507);
  P float v515 = saturate((-0.0f) - v513);
  P float v516 = (-0.0f) - v515;
  P float v520 = select(v506 >= 0.0f, v516, v515) + v506;
  P float v521 = select(v507 >= 0.0f, v516, v515) + v507;
  P float v526 = rsqrt(max(mad(v513, v513, mad(v520, v520, v521 * v521)), 1.1754944e-38f));
  uint L455 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
  uint L458 = t2.Load(v21 + 1828u);
  P float v466 = asfloat(L458) * (asfloat(L455) * (f16tof32((v320 >> 17u) & 32736u)));
  P float v468 = asfloat(L458) * (asfloat(L455) * (f16tof32((v309 >> 7u) & 32736u)));
  P float v469 = asfloat(L458) * (asfloat(L455) * (f16tof32((v301 << 3u) & 32736u)));
  P uint v482 = select(or(or(or(v469 > 0.0f, v469 < 0.0f), or(v468 > 0.0f, v468 < 0.0f)), or(v466 > 0.0f, v466 < 0.0f)), 0xffffffffu, 0u);
  v536 = select(f1_, uint(0u), asuint(v469));
  v537 = select(f1_, uint(0u), asuint(v466));
  v538 = select(f1_, float(0.0f), v468);
  v539 = select(f1_, select(asint(v320) < 0, 0xffffffffu, 0u), v482);
  v540 = select(f1_, (asuint(L250.x) >> 1u) & 1u, uint(0u));
  v541 = select(f1_, 0.032258064f * (float((v320 >> 26u) & 31u)), float(0.0f));
  v542 = select(f1_, 0.032258064f * (float((v320 >> 21u) & 31u)), float(0.0f));
  v543 = select(f1_, 0.032258064f * (float((v309 >> 16u) & 31u)), float(0.0f));
  v544 = select(f1_, (asuint(L250.x) >> 2u) & 1u, uint(0u));
  v545 = select(f1_, v526 * v513, float(0.0f));
  v546 = select(f1_, v521 * v526, float(0.0f));
  v547 = select(f1_, v520 * v526, float(0.0f));
  v548 = select(f1_, 0.14285715f * (float((asuint(L250.x) >> 3u) & 7u)), float(0.0f));
  // 535
  P float v552 = max(0.0f, L270.x);
  P uint v554 = ((asuint(L277.x) << 6u) & 8128u) | (asuint(L273.x) & 63u);
  P bool v556 = v554 != 8189u;
  P bool v557 = v554 != 0u;
  P bool v558 = ((asuint(L273.x) >> 6u) & 1u) == 1u;
  P bool v559 = and(v557, v556);
  P float v560 = select(v559, 1.0f, 0.0f);
  P bool v561 = v539 == 0xffffffffu;
  [branch] if (v561) {
    P uint v587, v641, v18570, v18573, v18574;
    P float v640, v18567, v18568, v18569, v18571, v18572, v18575, v18576, v18577, v18578, v18579, v18580;
    P float v18581, v18582;
    P bool v18583;
    // 563
    uint L567 = t252r.Load(((L4.y + 96u) >> 5u) << 2u);
    Buffer<uint4> H572 = ResourceDescriptorHeap[L567 & 0xfffffffu];
    uint4 L574 = H572.Load(min(v85, 0x7ffffffu));
    P float v577 = f16tof32(L574.x & 65535u);
    P bool c563 = or(v577 > (-1e+03f), v577 < (-1e+03f));
    bool f2_ = c563;
    uint4 L583 = b132[19u];
    v587 = select(f2_, asuint(v577), L583.w);
    // 586
    uint L589 = t2.Load(v21 + 2028u);
    P float v592 = v131 - asfloat(L36.z);
    P bool v596 = or(asfloat(v587) > (-1e+03f), asfloat(v587) < (-1e+03f));
    P bool v597 = v592 < asfloat(v587);
    P bool v598 = L589 != 0u;
    P bool v599 = and(v597, v596);
    P bool v600 = select(v598, v599, true);
    Texture2D<float4> H603 = ResourceDescriptorHeap[L589 & 0x7ffffffu];
    [branch] if (v600) {
      // 638
      v640 = 1.0f;
      v641 = 0u;
    } else {
      // 604
      P float v605 = v130 - asfloat(L36.y);
      uint4 L608 = b129[33u];
      uint4 L611 = b129[34u];
      uint4 L614 = b129[179u];
      P float4 L624 = H603.SampleLevel(s0, float2(mad(asfloat(L608.x), v129 - asfloat(L36.x), asfloat(L611.x)), mad((-0.0f) - v605, asfloat(L608.y), 1.0f - asfloat(L611.y))), 0.0f);
      P uint v629 = asuint((1.0f / asfloat(L614.x)) * 2.0f);
      P uint v630 = v629 & 0x7fffffffu;
      v640 = saturate((asfloat(select(v630 == 0x7f800000u, v630, v629))) * (asfloat(L614.x) + (v592 - L624.x)));
      v641 = asuint(v605);
    }
    // the haze along the ray, once for the rays that hit and those that miss
    float3 hazeT = 1.0f, hazeS = 0.0f;
    [branch] if ((b132[5u].y & 32u) != 0u) {
      bool misses = !(v552 < 1e+04f);
      bool hazeUnder = select(misses, v315 < 0.0f, (select(select(v597, v596, and(v596, v558)), max(0.0f, asfloat(v587) - (mad(v552, v315, v131) - asfloat(L36.z))), 0.0f)) > 0.0f);
      float hazeFar = select(misses, asfloat(b129[145u].w) + asfloat(b129[145u].w), v552), hazeUp = select(misses, (asfloat(L36.z) + asfloat(v587)) - v131, asfloat(v587) - v592);
      float hazeReach = max(0.0001f, select(hazeUp == 0.0f, 0.0f, hazeUp * (select(or(v315 > 0.0f, v315 < 0.0f), 1.0f / v315, 0.0f))));
      P float v8222 = v129 - asfloat(L36.x), v8223 = v130 - asfloat(L36.y);
      P float v10328, v10329, v10330, v10331, v10332, v10333;
      // 8232
      P float hazeOut = sqrt(mad(v131, v131, mad(v129, v129, v130 * v130)));
      uint4 L8237 = b129[183u];
      P float v8250 = (saturate(mad(hazeOut, asfloat(L8237.z), asfloat(L8237.w)))) * (saturate(mad(hazeFar, asfloat(L8237.x), asfloat(L8237.y))));
      P bool c8232 = or(v8250 == 0.0f, and(hazeUnder, v599));
      [branch] if (c8232) {
        // 10326
        v10328 = 1.0f;
        v10329 = 0.0f;
        v10330 = 1.0f;
        v10331 = 0.0f;
        v10332 = 1.0f;
        v10333 = 0.0f;
      } else {
        P float v8266, v8267, v8268, v8269, v8343, v8344, v10320, v10321, v10322, v10323, v10324, v10325;
        // 8254
        P bool v8257 = !v599;
        bool f3_ = v8257;
        v8266 = select(f3_, select(and(hazeUnder, true), hazeReach, hazeFar), hazeFar);
        v8267 = select(f3_, v131, mad(hazeReach, v315, v131));
        v8268 = select(f3_, v129, mad(hazeReach, v317, v129));
        v8269 = select(f3_, v130, mad(hazeReach, v310, v130));
        // 8265
        P float v8272 = mad(v315, v315, mad(v317, v317, v310 * v310));
        P float v8273 = 4.0f * v8272;
        uint2 L8276 = t2.Load2(v21 + 600u);
        uint4 L8279 = b129[62u];
        uint4 L8283 = b129[145u];
        P float v8286 = v8223 - asfloat(L8276.y);
        P float v8287 = v8222 - asfloat(L8276.x);
        P float v8289 = asfloat(L8283.z) + v592;
        P float v8291 = asfloat(L8279.x) + asfloat(L8283.z);
        P float v8296 = select(misses, mad(v8287, v8287, mad(v8286, v8286, v8289 * v8289)), mad(v8289, v8289, mad(v8287, v8287, v8286 * v8286)));
        P float v8298 = (mad(v8289, v315, mad(v8287, v317, v8286 * v310))) * 2.0f;
        P float v8305 = mad(v8298, v8298, (-0.0f) - (v8273 * (mad((-0.0f) - v8291, v8291, v8296))));
        P float v8310 = saturate(((sqrt(v8296) - asfloat(L8283.z)) - asfloat(L8279.x)) * asfloat(L8279.z));
        P bool v8311 = select(hazeUnder, v8257, true);
        P bool v8312 = select(v8272 == 0.0f, false, v8311);
        P bool v8313 = select(v8305 < 0.0f, false, v8312);
        P float v8314 = sqrt(v8305);
        P float v8316 = 1.0f / (v8272 + v8272);
        P float v8318 = ((-0.0f) - v8298) - v8314;
        P float v8319 = v8314 - v8298;
        P float v8323 = select(v8313, select(v8318 == 0.0f, 0.0f, v8318 * v8316), -1.0f);
        P float v8327 = select(v8313, select(v8319 == 0.0f, 0.0f, v8319 * v8316), -1.0f);
        P bool v8329 = v8310 > 0.0f;
        P bool c8265 = and(v8310 <= 0.0f, v8311);
        bool f4_ = c8265;
        P float v8332 = min(v8323, v8327);
        v8343 = select(f4_, max(v8323, v8327), float(0.0f));
        v8344 = select(f4_, asfloat(L8283.w) + asfloat(L8283.w), select(and(v8332 < 0.0f, true), asfloat(L8283.w) + asfloat(L8283.w), v8332));
        // 8342
        P bool v8345 = and(v8329, true);
        P float v8348 = min(select(v8345, v8266, v8343), v8266);
        P float v8349 = select(v8345, min(v8344, v8266), 0.0f);
        [branch] if (!(v8349 < v8348)) {
          // 10318
          v10320 = 1.0f;
          v10321 = 0.0f;
          v10322 = 1.0f;
          v10323 = 0.0f;
          v10324 = 1.0f;
          v10325 = 0.0f;
        } else {
          P float v8456, v8666, v8667, v8668, v8669, v8670, v8671, v8672, v8673, v8777, v9134, v9135;
          P float v9136, v9137, v9138, v9139, v9140, v9141, v9142, v9143, v9144, v9145, v9146, v9148;
          P float v9409, v9410, v9411, v10303, v10304, v10305, v10306, v10307, v10308;
          P uint v8457, v9147;
          // 8352
          P float v8353 = v8269 - asfloat(L36.y);
          P float v8354 = v8268 - asfloat(L36.x);
          P float v8355 = v8267 - asfloat(L36.z);
          P float v8357 = asfloat(L8279.y) + asfloat(L8283.z);
          P float v8358 = v8353 - asfloat(L8276.y);
          P float v8359 = v8354 - asfloat(L8276.x);
          P float v8360 = asfloat(L8283.z) + v8355;
          P float v8367 = (mad(v8360, v315, mad(v8359, v317, v8358 * v310))) * 2.0f;
          P float v8372 = mad(v8367, v8367, (-0.0f) - (v8273 * (mad((-0.0f) - v8357, v8357, mad(v8360, v8360, mad(v8359, v8359, v8358 * v8358))))));
          P bool v8374 = select(v8372 < 0.0f, false, v8312);
          P float v8375 = sqrt(v8372);
          P float v8377 = ((-0.0f) - v8367) - v8375;
          P float v8378 = v8375 - v8367;
          P float v8382 = select(v8374, select(v8377 == 0.0f, 0.0f, v8377 * v8316), -1.0f);
          P float v8386 = select(v8374, select(v8378 == 0.0f, 0.0f, v8378 * v8316), -1.0f);
          uint4 L8387 = b131[2u];
          P float v8394 = mad(0.001f, v8353, (-0.0f) - asfloat(L8387.z));
          P float v8400 = mad(0.001f, v8354, (-0.0f) - asfloat(L8387.y));
          P float v8404 = asfloat(L8387.x) + (mad(0.001f, v8355, (-0.0f) - asfloat(L8387.w)));
          P float v8408 = (mad(v8404, v315, mad(v8400, v317, v8394 * v310))) * 2.0f;
          P float v8413 = (-0.0f) - (v8273 * (mad((-0.0f) - asfloat(L8387.x), asfloat(L8387.x), mad(v8404, v8404, mad(v8400, v8400, v8394 * v8394)))));
          P float v8414 = mad(v8408, v8408, v8413);
          P bool v8416 = select(v8414 < 0.0f, false, v8312);
          P float v8417 = sqrt(v8414);
          P float v8418 = select(v8416, v8316, v8414);
          P float v8421 = ((-0.0f) - v8408) - v8417;
          P float v8422 = v8417 - v8408;
          P bool v8425 = v8418 == 0.0f;
          P float v8434 = (1e+03f) * (select(v8416, select(or(v8421 == 0.0f, v8425), 0.0f, v8421 * v8316), -1.0f));
          P float v8435 = (1e+03f) * (select(v8416, select(or(v8422 == 0.0f, v8425), 0.0f, v8422 * v8316), -1.0f));
          P bool v8438 = and(v8435 > 0.0f, v8434 > 0.0f);
          [branch] if (!v8438) {
            // 8454
            v8456 = v8435;
            v8457 = asuint(v8418);
          } else {
            // 8440
            uint L8444 = t132r.Load(((L18.x >> 6u) & 12u) + 56u);
            P bool v8446 = asfloat(L8444) < v8348;
            P bool v8447 = and(v8446, v8311);
            v8456 = select(v8447, min(min(v8348, v8434), v8435), v8435);
            v8457 = select(select(v8446, false, v8311), 1u, select(v8447, 0u, asuint(v8418)));
          }
          // 8455
          P float v8469 = select(and((select(select(v8438, false, v8311), 1u, v8457)) != 0u, v8311), select(select(v8382 > 0.0f, true, and(v8386 > 0.0f, true)), min(v8348, max(v8382, v8386)), 0.0f), v8456);
          P float v8471 = rsqrt(max(v8272, 1.1754944e-38f));
          uint4 L8472 = b129[73u];
          uint4 L8476 = b129[128u];
          uint4 L8478 = b131[11u];
          uint4 L8482 = b131[12u];
          uint4 L8484 = b131[14u];
          P float v8489 = min(asfloat(L8476.z), v8469);
          P float v8490 = v8489 - v8349;
          P float v8498 = min(max(1e-06f, v8490 * (1.0f / (max(1.0f, round(0.005f * v8490))))), max(0.01f, v8490));
          P float v8500 = min(mad(0.5f, v8498, v8349), v8489);
          P float v8501 = mad(v8500, v310, v8353);
          P float v8502 = mad(v8500, v317, v8354);
          P float v8503 = mad(v8500, v315, v8355);
          P float v8504 = v8501 - asfloat(L8276.y);
          P float v8505 = v8502 - asfloat(L8276.x);
          P float v8506 = asfloat(L8283.z) + v8503;
          P float v8516 = saturate(asfloat(L8484.x) * v8349);
          P float v8520 = sqrt(mad(v8506, v8506, mad(v8505, v8505, v8504 * v8504)));
          P float v8526 = asfloat(L8478.w) * (asfloat(L8478.z) - v8516);
          P float v8528 = min(max(mad(asfloat(L8472.z), v8471 * v315, mad(asfloat(L8472.x), v8471 * v317, asfloat(L8472.y) * (v8471 * v310))), -1.0f), 1.0f);
          P float v8529 = v8520 - asfloat(L8283.z);
          P bool v8530 = asfloat(L8478.z) > v8516;
          P float v8533 = asfloat(L8478.z) * v8516;
          P float v8538 = select(and(v8530, v8311), select(v8533 == 0.0f, 0.0f, v8533 * (1.0f / (v8526 + v8516))), v8526);
          P float v8543 = 1.0f - asfloat(L8478.z);
          P float v8556 = saturate(select(select(v8530, false, v8311), mad(((-1.0f) + v8516) * v8543, 1.0f / ((1.000001f - v8516) - v8538), 1.0f), v8538));
          P float v8557 = exp2((log2(saturate(0.00025f * v8529))) * 0.5f);
          P uint v8558 = L18.x & 12u;
          uint L8560 = t129r.Load(v8558 + 1756u);
          P float4 L8562 = t17.SampleLevel(s2, float2(v8557, 0.375f), 0.0f);
          P float4 L8566 = t17.SampleLevel(s2, float2(v8557, 0.125f), 0.0f);
          P float4 L8570 = t17.SampleLevel(s2, float2(v8557, 0.625f), 0.0f);
          P float v8575 = asfloat(L8478.y) + (-1.0f);
          uint4 L8577 = b129[72u];
          P float v8583 = asfloat(L8482.y) - asfloat(L8482.x);
          P float v8585 = (mad(v8583, saturate(mad(v8520, asfloat(L8484.y), asfloat(L8484.z))), asfloat(L8482.x))) * mad(v8575, v8556, 1.0f);
          P float v8586 = L8562.z * v8585;
          P float v8587 = L8562.y * v8585;
          P float v8588 = L8562.x * v8585;
          P float v8589 = L8566.z * v8585;
          P float v8590 = L8566.y * v8585;
          P float v8591 = L8570.z * v8585;
          P float v8593 = max(max(v8588, v8587), v8586);
          P float v8594 = L8570.y * v8585;
          P float v8595 = L8570.x * v8585;
          P float v8596 = L8566.x * v8585;
          P float v8598 = asfloat(L8577.x) * v8593;
          P bool c8455 = !(asfloat(L8560) > v8503);
          bool f6_ = c8455;
          uint4 L8602 = b129[33u];
          uint4 L8605 = b129[34u];
          uint4 L8616 = b129[167u];
          uint4 L8618 = b129[179u];
          P float4 L8620 = t22.SampleLevel(s0, float2(mad(asfloat(L8602.x), v8502, asfloat(L8605.x)), mad((-0.0f) - asfloat(L8602.y), v8501, 1.0f - asfloat(L8605.y))), 0.0f);
          P float v8627 = L8620.x - v8503;
          P float v8634 = (saturate(select(v8627 == 0.0f, 0.0f, v8627 * (1.0f / ((1e-07f) + asfloat(L8616.w)))))) * L8620.z;
          P float v8637 = select(and(v8503 < (L8620.y - asfloat(L8618.x)), true), 0.0f, 1.0f);
          P bool c8601 = !(v8634 > 0.0f);
          bool f5_ = c8601;
          uint4 L8641 = b129[51u];
          uint4 L8645 = b129[57u];
          P float v8650 = asfloat(L8641.x) * v8634;
          P float v8652 = asfloat(L8641.y) * v8634;
          P float v8654 = asfloat(L8641.z) * v8634;
          v8666 = select(f6_, v8595, select(f5_, v8595, mad(asfloat(L8645.x), v8634, v8595)));
          v8667 = select(f6_, v8591, select(f5_, v8591, mad(asfloat(L8645.z), v8634, v8591)));
          v8668 = select(f6_, v8594, select(f5_, v8594, mad(asfloat(L8645.y), v8634, v8594)));
          v8669 = select(f6_, float(1.0f), v8637);
          v8670 = select(f6_, float(0.0f), select(f5_, float(0.0f), v8650));
          v8671 = select(f6_, float(0.0f), select(f5_, float(0.0f), v8652));
          v8672 = select(f6_, float(0.0f), select(f5_, float(0.0f), v8654));
          v8673 = select(f6_, float(0.0f), select(f5_, float(0.0f), max(max(v8650, v8652), v8654)));
          // 8665
          P float v8674 = 1.0f / asfloat(L8279.x);
          P float v8675 = (-0.0f) - v8529;
          P float v8680 = saturate(select(v8675 == 0.0f, 0.0f, v8675 * v8674) + 1.0f);
          uint4 L8681 = b129[50u];
          uint4 L8685 = b129[132u];
          uint4 L8688 = b129[63u];
          uint4 L8690 = b129[66u];
          uint4 L8694 = b129[67u];
          uint4 L8698 = b129[56u];
          P float v8715 = saturate((((-0.0f) - (v8529 - asfloat(L8694.x))) * asfloat(L8694.y)) + 1.0f);
          P float4 L8716 = t24.SampleLevel(s6, float2(mad(mad(asfloat(L8685.z), v8680, v8502), asfloat(L8688.x), 0.5f), mad(mad(asfloat(L8685.w), v8680, v8501), asfloat(L8688.x), 0.5f)), 0.0f);
          P float v8724 = saturate((((-0.0f) - (v8529 - asfloat(L8690.x))) * asfloat(L8690.y)) + 1.0f);
          P float v8732 = mad(asfloat(L8694.z), (v8715 * v8715) * v8715, asfloat(L8690.z) * ((v8724 * v8724) * v8724));
          P float v8739 = mad(asfloat(L8681.x), v8732, v8670);
          P float v8740 = mad(asfloat(L8681.y), v8732, v8671);
          P float v8741 = mad(asfloat(L8681.z), v8732, v8672);
          P float v8743 = mad(asfloat(L8698.x), v8732, v8666);
          P float v8747 = mad(asfloat(L8698.y), v8732, v8668);
          P float v8749 = mad(asfloat(L8698.z), v8732, v8667);
          P float v8750 = (max(max(asfloat(L8681.x) * v8732, asfloat(L8681.y) * v8732), asfloat(L8681.z) * v8732)) + v8673;
          P bool c8665 = !or(L8716.x > 0.0f, L8716.x < 0.0f);
          bool f7_ = c8665;
          uint4 L8759 = b129[131u];
          uint4 L8761 = b129[169u];
          P float v8765 = (saturate((v8529 - asfloat(L8279.x)) * asfloat(L8279.z))) - ((-0.05f) + asfloat(L8759.w));
          v8777 = select(f7_, float(0.0f), asfloat(L8761.w) * ((saturate((select(((-0.0f) - v8765) == 0.0f, 0.0f, (-2e+01f) * v8765)) + 1.0f)) * L8716.x));
          // 8776
          P float v8778 = asfloat(L36.x) + v8502;
          P float v8779 = asfloat(L36.y) + v8501;
          P float v8780 = asfloat(L36.z) + v8503;
          uint4 L8781 = b128[1442u];
          uint4 L8784 = b129[52u];
          uint4 L8788 = b129[58u];
          P float v8800 = 1.0f / (asfloat(L8781.y) * 0.5f);
          P float v8802 = mad(asfloat(L8788.z), v8777, v8749);
          P float v8804 = mad(asfloat(L8788.y), v8777, v8747);
          P float v8808 = mad(asfloat(L8788.x), v8777, v8743);
          P float v8809 = mad(asfloat(L8784.z), v8777, v8741);
          P float v8810 = mad(asfloat(L8784.y), v8777, v8740);
          P float v8811 = v8750 + (max(max(asfloat(L8784.x) * v8777, asfloat(L8784.y) * v8777), asfloat(L8784.z) * v8777));
          P float v8817 = select(v8778 == 0.0f, 0.0f, v8778 * v8800);
          P float v8822 = v8811 + v8593;
          P float v8824 = saturate(mad(select(v8779 == 0.0f, 0.0f, v8779 * v8800), 0.5f, 0.5f));
          P float v8826 = saturate(mad(v8817, 0.5f, 0.5f));
          P float v8828 = saturate(mad(select(v8780 == 0.0f, 0.0f, v8780 * v8800), 0.5f, 0.5f));
          P float v8829 = mad(asfloat(L8784.x), v8777, v8739);
          P float v8834 = mad(asfloat(L8577.y), v8811, v8598);
          P bool c8776 = !(and(v8828 > 0.0f, and(v8826 > 0.0f, v8824 > 0.0f)));
          [branch] if (c8776) {
            // 9132
            v9134 = v8808;
            v9135 = v8802;
            v9136 = v8804;
            v9137 = v8586;
            v9138 = v8587;
            v9139 = v8588;
            v9140 = v8829;
            v9141 = v8810;
            v9142 = v8809;
            v9143 = v8834;
            v9144 = v8822;
            v9145 = 0.0f;
            v9146 = v8822;
            v9147 = asuint(v8817);
            v9148 = v8811;
          } else {
            // 8838
            P bool c8838 = !(and(v8828 < 1.0f, and(v8824 < 1.0f, v8826 < 1.0f)));
            [branch] if (c8838) {
              // 9131
              v9134 = v8808;
              v9135 = v8802;
              v9136 = v8804;
              v9137 = v8586;
              v9138 = v8587;
              v9139 = v8588;
              v9140 = v8829;
              v9141 = v8810;
              v9142 = v8809;
              v9143 = v8834;
              v9144 = v8822;
              v9145 = 0.0f;
              v9146 = v8822;
              v9147 = asuint(v8817);
              v9148 = v8811;
            } else {
              P uint v8865, v9126;
              P float v8866, v8867, v8868, v8869, v8870, v8871, v8872, v8873, v8874, v8875, v8876, v8877;
              P float v8878, v8879, v9113, v9114, v9115, v9116, v9117, v9118, v9119, v9120, v9121, v9122;
              P float v9123, v9124, v9125, v9127;
              // 8845
              P float v8850 = asfloat(L8781.x) + (-1.0f);
              P uint v8861 = uint(min(v8850, float(uint(asfloat(L8781.x) * v8826))));
              P uint v8862 = uint(min(v8850, float(uint(asfloat(L8781.x) * v8824))));
              P uint v8863 = uint((min(v8850, float(uint(asfloat(L8781.x) * v8828)))) * 2.0f);
              v8865 = 0u;
              v8866 = v8808;
              v8867 = v8802;
              v8868 = v8804;
              v8869 = v8586;
              v8870 = v8587;
              v8871 = v8588;
              v8872 = v8829;
              v8873 = v8810;
              v8874 = v8809;
              v8875 = v8834;
              v8876 = v8822;
              v8877 = 0.0f;
              v8878 = v8822;
              v8879 = v8811;
              [loop] for (;;) {
                // 8864
                uint4 L8881 = t10.Load(int4(v8861, v8862, v8865 + v8863, 0u));
                P uint v8883 = WaveActiveBitOr(L8881.x);
                [branch] if (v8883 == 0u) {
                  // 9111
                  v9113 = v8866;
                  v9114 = v8867;
                  v9115 = v8868;
                  v9116 = v8869;
                  v9117 = v8870;
                  v9118 = v8871;
                  v9119 = v8872;
                  v9120 = v8873;
                  v9121 = v8874;
                  v9122 = v8875;
                  v9123 = v8876;
                  v9124 = v8877;
                  v9125 = v8878;
                  v9126 = L8881.x;
                  v9127 = v8879;
                } else {
                  P uint v8888, v8902;
                  P float v8889, v8890, v8891, v8892, v8893, v8894, v8895, v8896, v8897, v8898, v8899, v8900;
                  P float v8901, v9083, v9084, v9085, v9086, v9087, v9088, v9089, v9097, v9098, v9099, v9101;
                  P float v9102, v9103, v9106;
                  // 8885
                  P uint v8886 = v8865 << 5u;
                  v8888 = 0u;
                  v8889 = v8866;
                  v8890 = v8867;
                  v8891 = v8868;
                  v8892 = v8869;
                  v8893 = v8870;
                  v8894 = v8871;
                  v8895 = v8872;
                  v8896 = v8873;
                  v8897 = v8874;
                  v8898 = v8875;
                  v8899 = v8876;
                  v8900 = v8877;
                  v8901 = v8878;
                  v8902 = v8883;
                  [loop] for (;;) {
                    P float v9036, v9037, v9038, v9090, v9091, v9092, v9093, v9094;
                    // 8887
                    P uint v8903 = firstbitlow(v8902);
                    P uint v8904 = v8903 + v8886;
                    P uint v8906 = 1u << (v8903 & 31u);
                    P uint v8908 = v8904 * 9u;
                    P float4 L8911 = t7.Load(min((v8904 << 1u) | 1u, 0x7ffffffu));
                    P uint v8915 = v8908 + 1448u;
                    P uint v8916 = v8915 << 4u;
                    uint4 L8918 = b128[v8915 & 0xfffffffu];
                    uint4 L8922 = b128[(v8916 + 4u) >> 4u];
                    uint4 L8927 = b128[(v8916 + 16u) >> 4u];
                    uint4 L8933 = b128[(v8916 + 32u) >> 4u];
                    uint4 L8939 = b128[(v8916 + 48u) >> 4u];
                    P uint v8944 = v8908 + 1443u;
                    P uint v8945 = v8944 << 4u;
                    uint4 L8947 = b128[v8944 & 0xfffffffu];
                    uint4 L8951 = b128[(v8945 + 4u) >> 4u];
                    uint4 L8956 = b128[(v8945 + 16u) >> 4u];
                    P float v8963 = v8778 - asfloat(L8947.x);
                    P float v8965 = v8779 - asfloat(L8951.y);
                    P float v8967 = v8780 - asfloat(L8951.z);
                    P float v8985 = mad(asfloat(L8933.z), v8967, mad(asfloat(L8927.z), v8965, asfloat(L8922.z) * v8963));
                    P float v8987 = mad(asfloat(L8933.y), v8967, mad(asfloat(L8927.y), v8965, asfloat(L8922.y) * v8963));
                    P float v8989 = mad(asfloat(L8933.x), v8967, mad(asfloat(L8927.x), v8965, asfloat(L8918.x) * v8963));
                    P float v8993 = mad((-0.0f) - asfloat(L8939.z), v8987, mad(asfloat(L8939.y), v8985, 1.0f));
                    P float v8996 = asfloat(select(or(asfloat(L8939.z) < 0.0f, asfloat(L8939.z) > 0.0f), L8939.z, 0x38d1b717u));
                    P float v9001 = (sqrt(mad(4.0f * v8987, v8996, v8993 * v8993))) - v8993;
                    P float v9004 = select(v9001 == 0.0f, 0.0f, v9001 * (1.0f / (v8996 + v8996)));
                    P float v9011 = select(v8985 == 0.0f, 0.0f, v8985 * (1.0f / (mad(v9004, asfloat(L8939.z), 1.0f))));
                    P float v9017 = select(v8989 == 0.0f, 0.0f, v8989 * (1.0f / (mad(asfloat(L8939.x), v9011, mad(v9004, asfloat(L8939.w), 1.0f)))));
                    bool f8_ = ((L8956.w >> 2u) & 1u) != 1u;
                    P float v9034 = select((sqrt(mad(v9017, v9017, mad(v9011, v9011, v9004 * v9004)))) < 1.0f, 1.0f, 0.0f);
                    v9036 = select(f8_, v9034, select(abs(v9011) < 1.0f, 1.0f, 0.0f));
                    v9037 = select(f8_, v9034, select(abs(v9004) < 1.0f, 1.0f, 0.0f));
                    v9038 = select(f8_, v9034, select(abs(v9017) < 1.0f, 1.0f, 0.0f));
                    // 9035
                    uint4 L9046 = b128[(((v8908 + 1447u) << 4u) | 12u) >> 4u];
                    P float v9053 = (((0.003921569f * v9038) * v9037) * v9036) * float(L9046.w & 255u);
                    P float v9054 = v9053 * L8911.y;
                    P float v9055 = float((L8956.w >> 8u) & 31u);
                    P float v9056 = v9053 * L8911.x;
                    P float v9057 = v9053 * L8911.z;
                    P uint v9058 = v8906 ^ v8902;
                    bool f9_ = (L8956.w & 3u) == 0u;
                    P float v9061 = 1.0f - v9053;
                    P float v9071 = (-0.0f) - v9053;
                    v9083 = select(f9_, v8892, v9061 * v8892);
                    v9084 = select(f9_, v8893, v9061 * v8893);
                    v9085 = select(f9_, v8894, v9061 * v8894);
                    v9086 = select(f9_, v8895, mad(v9071, v8895, v8895));
                    v9087 = select(f9_, v8896, mad(v9071, v8896, v8896));
                    v9088 = select(f9_, v8897, mad(v9071, v8897, v8897));
                    v9089 = select(f9_, v9056, (v9056 - v8889) * v9053);
                    v9090 = select(f9_, v9057, (v9057 - v8890) * v9053);
                    v9091 = select(f9_, v9054, (v9054 - v8891) * v9053);
                    v9092 = select(f9_, float(0.0f), (0.0f - v8901) * v9053);
                    v9093 = select(f9_, float(0.0f), (0.0f - v8898) * v9053);
                    v9094 = select(f9_, float(0.0f), (0.0f - v8899) * v9053);
                    // 9082
                    v9097 = v8901 + v9092;
                    v9098 = v8898 + v9093;
                    v9099 = v8890 + v9090;
                    v9101 = v8891 + v9091;
                    v9102 = v8889 + v9089;
                    v9103 = v9094 + v8899;
                    v9106 = mad(mad(0.032258064f * ((-1.0f) + v8900), v9055, 1.0f - v8900), v9053, v8900);
                    [branch] if (v8902 == v8906) {
                      break;
                    } else {
                      // 9107
                      P uint v9108 = v8888 + 1u;
                      [branch] if (v9108 < 4096u) {
                        v8888 = v9108;
                        v8889 = v9102;
                        v8890 = v9099;
                        v8891 = v9101;
                        v8892 = v9083;
                        v8893 = v9084;
                        v8894 = v9085;
                        v8895 = v9086;
                        v8896 = v9087;
                        v8897 = v9088;
                        v8898 = v9098;
                        v8899 = v9103;
                        v8900 = v9106;
                        v8901 = v9097;
                        v8902 = v9058;
                      } else {
                        return;
                      }
                    }
                  }
                  // 9110
                  v9113 = v9102;
                  v9114 = v9099;
                  v9115 = v9101;
                  v9116 = v9083;
                  v9117 = v9084;
                  v9118 = v9085;
                  v9119 = v9086;
                  v9120 = v9087;
                  v9121 = v9088;
                  v9122 = v9098;
                  v9123 = v9103;
                  v9124 = v9106;
                  v9125 = v9097;
                  v9126 = 0u;
                  v9127 = v9089;
                }
                // 9112
                P uint v9128 = v8865 + 1u;
                [branch] if (v9128 == 2u) {
                  break;
                } else {
                  v8865 = v9128;
                  v8866 = v9113;
                  v8867 = v9114;
                  v8868 = v9115;
                  v8869 = v9116;
                  v8870 = v9117;
                  v8871 = v9118;
                  v8872 = v9119;
                  v8873 = v9120;
                  v8874 = v9121;
                  v8875 = v9122;
                  v8876 = v9123;
                  v8877 = v9124;
                  v8878 = v9125;
                  v8879 = v9127;
                }
              }
              // 9130
              v9134 = v9113;
              v9135 = v9114;
              v9136 = v9115;
              v9137 = v9116;
              v9138 = v9117;
              v9139 = v9118;
              v9140 = v9119;
              v9141 = v9120;
              v9142 = v9121;
              v9143 = v9122;
              v9144 = v9123;
              v9145 = v9124;
              v9146 = v9125;
              v9147 = v9126;
              v9148 = v9127;
            }
          }
          // 9133
          P float v9150 = 1.0f / v9144;
          P float v9156 = select(v9146 == 0.0f, 0.0f, v9150 * v9146);
          P bool v9157 = and(v9144 > 0.0f, true);
          P float v9158 = select(v9157, select(v9143 == 0.0f, 0.0f, v9150 * v9143), v9143);
          P bool c9133 = !(v9145 == 0.0f);
          [branch] if (c9133) {
            // 9407
            v9409 = 0.0f;
            v9410 = 0.0f;
            v9411 = 0.0f;
          } else {
            P float v9232, v9233, v9235;
            P uint v9234;
            // 9161
            uint4 L9162 = b130[33u];
            uint4 L9167 = b130[34u];
            uint4 L9172 = b130[35u];
            P float v9196 = asfloat(L9162.w) + (mad(asfloat(L9162.z), v8780, mad(asfloat(L9162.y), v8779, asfloat(L9162.x) * v8778)));
            P float v9198 = asfloat(L9167.w) + (mad(asfloat(L9167.z), v8780, mad(asfloat(L9167.y), v8779, asfloat(L9167.x) * v8778)));
            P float v9200 = asfloat(L9172.w) + (mad(asfloat(L9172.z), v8780, mad(asfloat(L9172.y), v8779, asfloat(L9172.x) * v8778)));
            P float v9201 = mad(v9196, 2.0f, -1.0f);
            P float v9203 = mad(v9198, 2.0f, -1.0f);
            P bool v9206 = abs(v9201) > 1.0f;
            P bool v9208 = abs(v9203) > 1.0f;
            P uint v9209 = asuint(v9201) & 0x7fffffffu;
            P uint v9210 = asuint(v9203) & 0x7fffffffu;
            P bool v9212 = select(v9208, v8311, and(v9206, v8311));
            P float v9213 = select(v9212, 0.0f, v9203);
            P float v9214 = select(v9212, 1.0f, v9196);
            P uint v9215 = select(v9212, 0u, v9147);
            P float v9216 = select(v9212, 0.0f, v9148);
            bool f10_ = or(v9208, v9206);
            P float4 L9219 = t18.SampleLevel(s2, float2(v9214, v9198), 1.0f);
            v9232 = select(f10_, v9214, saturate((1e+01f) * ((-0.9f) + (max(asfloat(v9209), asfloat(v9210))))));
            v9233 = select(f10_, v9213, L9219.x);
            v9234 = select(f10_, v9215, asuint(L9219.y));
            v9235 = select(f10_, v9216, L9219.z);
            // 9231
            uint4 L9242 = b129[68u];
            uint4 L9246 = b129[69u];
            P float v9252 = saturate((exp2((-1.442695f) * (min(v9235, max(0.0f, mad(asfloat(v9234), v9200, (-0.0f) - v9233)))))) + asfloat(L9242.y));
            P float v9255 = mad(asfloat(L9242.z) - v9252, v9232, v9252);
            P float4 L9260 = t19.SampleLevel(s2, exp2(0.25f * log2(0.000125f * v8503)), 0.0f);
            uint L9267 = t130r.Load(((L18.x >> 2u) & 12u) + 240u);
            uint3 L9270 = t2.Load3(v21 + 1996u);
            P float v9274 = mad(asfloat(L9270.z), v8778, asfloat(L9270.x));
            P float v9275 = mad(asfloat(L9270.z), v8779, asfloat(L9270.y));
            P float4 L9276 = t15.SampleLevel(s2, float3(v9274, v9275, 0.0f), 0.0f);
            uint L9283 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
            P float4 L9285 = t23.SampleLevel(s2, float3(v9274, v9275, 0.0f), 0.0f);
            uint4 L9289 = b129[134u];
            P float v9293 = saturate(asfloat(L9289.w) * v8503);
            uint4 L9294 = b129[148u];
            uint4 L9312 = b129[161u];
            P float v9317 = select(v9157, v9156, 1.0f);
            P float v9322 = asfloat(L9312.z) * v8669;
            uint4 L9323 = b129[162u];
            P float v9325 = ((mad(asfloat(L9283) * (0.88622755f * (L9285.x - L9276.x)), v9293, asfloat(L9283) * (0.88622755f * L9276.x))) * v9317) * v9322;
            P float v9326 = ((mad(asfloat(L9283) * (0.88622755f * (L9285.y - L9276.y)), v9293, asfloat(L9283) * (0.88622755f * L9276.y))) * v9317) * v9322;
            P float v9327 = ((mad(asfloat(L9283) * (0.88622755f * (L9285.z - L9276.z)), v9293, asfloat(L9283) * (0.88622755f * L9276.z))) * v9317) * v9322;
            P float v9336 = (saturate((mad(asfloat(L9294.z), max(max(v9140, v9141), v9142), -1.0f)) * (-2.0f))) * v9158;
            P float v9339 = mad((-0.0f) - v9336, v9336, 1.0f);
            P float v9348 = select(v9339 == 0.0f, 0.0f, v9339 * (1.0f / (exp2(1.5f * (log2(mad((-0.0f) - (v8528 + v8528), v9336, mad(v9336, v9336, 1.0f))))))));
            P float v9349 = v9255 * v8669;
            P float v9350 = 0.07957747f * v9348;
            P float v9366 = mad(mad(asfloat(L9267) * ((asfloat(L9246.x) * v9349) * L9260.x), v9350, v9325), v9140, (asfloat(L9323.w) * v9139) * v9325);
            P float v9372 = saturate(1.3333334f * ((-0.25f) + v9255));
            P float v9373 = mad(mad(asfloat(L9267) * ((asfloat(L9246.y) * v9349) * L9260.y), v9350, v9326), v9141, (asfloat(L9323.w) * v9138) * v9326);
            P float v9374 = v8596 * v9372;
            P float v9375 = v8590 * v9372;
            P float v9376 = v8589 * v9372;
            uint L9380 = t129r.Load(v8558 + 1224u);
            P float v9382 = mad(mad(asfloat(L9267) * ((asfloat(L9246.z) * v9349) * L9260.z), v9350, v9327), v9142, (asfloat(L9323.w) * v9137) * v9327);
            uint4 L9398 = b130[3u];
            P float v9403 = select(and(and(L9398.w == 0u, true), v9157), v9156, 1.0f);
            v9409 = mad((max(min(v9376, 0.0f), min(max(v9376, 0.0f), asfloat(L9380)))) * v8669, v9403, v9382);
            v9410 = mad((max(min(v9375, 0.0f), min(max(v9375, 0.0f), asfloat(L9380)))) * v8669, v9403, v9373);
            v9411 = mad((max(min(v9374, 0.0f), min(max(v9374, 0.0f), asfloat(L9380)))) * v8669, v9403, v9366);
          }
          // 9408
          P float v9412 = (-1.442695f) * v8498;
          P float v9420 = exp2(v9412 * v9134);
          P float v9421 = exp2(v9412 * v9136);
          P float v9422 = exp2(v9412 * v9135);
          P float v9431 = (-2e+02f) + (v8348 - v8349);
          P float v9433 = ((1.0f - v9422) * v9409) * (1.0f / max(1e-06f, v9135));
          P float v9434 = ((1.0f - v9420) * v9411) * (1.0f / max(1e-06f, v9134));
          P float v9435 = ((1.0f - v9421) * v9410) * (1.0f / max(1e-06f, v9136));
          P float v9436 = (2e+02f) + v8349;
          P bool c9408 = !(v9431 > 0.0f);
          [branch] if (c9408) {
            // 10301
            v10303 = v9433;
            v10304 = v9422;
            v10305 = v9421;
            v10306 = v9420;
            v10307 = v9435;
            v10308 = v9434;
          } else {
            P float v9579, v9580, v9581, v9582, v9583, v9584, v9585, v9586, v9653, v9985, v9986, v9987;
            P float v9988, v9989, v9990, v9991, v9992, v9993, v9994, v9995, v9996, v9997, v10258, v10259;
            P float v10260;
            // 9439
            P float v9442 = min(v9431, max(0.01f, v8489 - v9436));
            P float v9445 = saturate(asfloat(L8484.x) * v9436);
            P float v9446 = min(mad(0.5f, v9442, v9436), v8489);
            P float v9447 = mad(v9446, v310, v8353);
            P float v9448 = mad(v9446, v317, v8354);
            P float v9449 = mad(v9446, v315, v8355);
            P float v9450 = v9447 - asfloat(L8276.y);
            P float v9451 = v9448 - asfloat(L8276.x);
            P float v9452 = asfloat(L8283.z) + v9449;
            P float v9456 = sqrt(mad(v9452, v9452, mad(v9451, v9451, v9450 * v9450)));
            P float v9458 = asfloat(L8478.w) * (asfloat(L8478.z) - v9445);
            P float v9459 = v9456 - asfloat(L8283.z);
            P bool v9460 = asfloat(L8478.z) > v9445;
            P float v9463 = asfloat(L8478.z) * v9445;
            P float v9468 = select(and(v9460, v8311), select(v9463 == 0.0f, 0.0f, v9463 * (1.0f / (v9458 + v9445))), v9445);
            P float v9483 = saturate(select(select(v9460, false, v8311), mad(((-1.0f) + v9468) * v8543, 1.0f / ((1.000001f - v9468) - v9458), 1.0f), v9468));
            P float v9485 = exp2((log2(saturate(0.00025f * v9459))) * 0.5f);
            P float4 L9487 = t17.SampleLevel(s2, float2(v9485, 0.375f), 0.0f);
            P float4 L9491 = t17.SampleLevel(s2, float2(v9485, 0.125f), 0.0f);
            P float4 L9495 = t17.SampleLevel(s2, float2(v9485, 0.625f), 0.0f);
            P float v9499 = (mad(v8583, saturate(mad(v9456, asfloat(L8484.y), asfloat(L8484.z))), asfloat(L8482.x))) * mad(v8575, v9483, 1.0f);
            P float v9500 = L9487.z * v9499;
            P float v9501 = L9487.y * v9499;
            P float v9502 = L9487.x * v9499;
            P float v9503 = L9495.z * v9499;
            P float v9504 = L9495.y * v9499;
            P float v9506 = max(max(v9502, v9501), v9500);
            P float v9507 = L9495.x * v9499;
            P float v9508 = L9491.z * v9499;
            P float v9509 = L9491.y * v9499;
            P float v9510 = L9491.x * v9499;
            P float v9511 = asfloat(L8577.x) * v9506;
            P bool c9439 = !(asfloat(L8560) > v9449);
            bool f12_ = c9439;
            uint4 L9515 = b129[33u];
            uint4 L9518 = b129[34u];
            uint4 L9529 = b129[167u];
            uint4 L9531 = b129[179u];
            P float4 L9533 = t22.SampleLevel(s0, float2(mad(asfloat(L9515.x), v9448, asfloat(L9518.x)), mad((-0.0f) - asfloat(L9515.y), v9447, 1.0f - asfloat(L9518.y))), 0.0f);
            P float v9540 = L9533.x - v9449;
            P float v9548 = (saturate(select(v9540 == 0.0f, 0.0f, v9540 * (1.0f / ((1e-07f) + asfloat(L9529.w)))))) * L9533.z;
            P float v9550 = select(and(v9449 < (L9533.y - asfloat(L9531.x)), true), 0.0f, 1.0f);
            P bool c9514 = !(v9548 > 0.0f);
            bool f11_ = c9514;
            uint4 L9554 = b129[51u];
            uint4 L9558 = b129[57u];
            P float v9563 = asfloat(L9554.x) * v9548;
            P float v9565 = asfloat(L9554.y) * v9548;
            P float v9567 = asfloat(L9554.z) * v9548;
            v9579 = select(f12_, v9503, select(f11_, v9503, mad(asfloat(L9558.z), v9548, v9503)));
            v9580 = select(f12_, v9504, select(f11_, v9504, mad(asfloat(L9558.y), v9548, v9504)));
            v9581 = select(f12_, v9507, select(f11_, v9507, mad(asfloat(L9558.x), v9548, v9507)));
            v9582 = select(f12_, float(0.0f), select(f11_, float(0.0f), v9563));
            v9583 = select(f12_, float(0.0f), select(f11_, float(0.0f), v9565));
            v9584 = select(f12_, float(0.0f), select(f11_, float(0.0f), v9567));
            v9585 = select(f12_, float(1.0f), v9550);
            v9586 = select(f12_, float(0.0f), select(f11_, float(0.0f), max(max(v9563, v9565), v9567)));
            // 9578
            P float v9587 = (-0.0f) - v9459;
            P float v9592 = saturate(select(v9587 == 0.0f, 0.0f, v9587 * v8674) + 1.0f);
            P float4 L9597 = t24.SampleLevel(s6, float2(mad(mad(asfloat(L8685.z), v9592, v9448), asfloat(L8688.x), 0.5f), mad(mad(asfloat(L8685.w), v9592, v9447), asfloat(L8688.x), 0.5f)), 0.0f);
            P float v9603 = saturate((((-0.0f) - (v9459 - asfloat(L8690.x))) * asfloat(L8690.y)) + 1.0f);
            P float v9611 = saturate((((-0.0f) - (v9459 - asfloat(L8694.x))) * asfloat(L8694.y)) + 1.0f);
            P float v9614 = mad(asfloat(L8694.z), (v9611 * v9611) * v9611, asfloat(L8690.z) * ((v9603 * v9603) * v9603));
            P float v9618 = mad(asfloat(L8681.x), v9614, v9582);
            P float v9619 = mad(asfloat(L8681.y), v9614, v9583);
            P float v9620 = mad(asfloat(L8681.z), v9614, v9584);
            P float v9621 = mad(asfloat(L8698.x), v9614, v9581);
            P float v9624 = mad(asfloat(L8698.y), v9614, v9580);
            P float v9625 = mad(asfloat(L8698.z), v9614, v9579);
            P float v9626 = (max(max(asfloat(L8681.x) * v9614, asfloat(L8681.y) * v9614), asfloat(L8681.z) * v9614)) + v9586;
            P bool c9578 = !or(L9597.x > 0.0f, L9597.x < 0.0f);
            bool f13_ = c9578;
            uint4 L9635 = b129[131u];
            uint4 L9637 = b129[169u];
            P float v9641 = (saturate((v9459 - asfloat(L8279.x)) * asfloat(L8279.z))) - ((-0.05f) + asfloat(L9635.w));
            v9653 = select(f13_, float(0.0f), asfloat(L9637.w) * ((saturate((select(((-0.0f) - v9641) == 0.0f, 0.0f, (-2e+01f) * v9641)) + 1.0f)) * L9597.x));
            // 9652
            P float v9657 = asfloat(L36.x) + v9448;
            P float v9658 = asfloat(L36.y) + v9447;
            P float v9659 = asfloat(L36.z) + v9449;
            P float v9671 = v9626 + (max(max(asfloat(L8784.x) * v9653, asfloat(L8784.y) * v9653), asfloat(L8784.z) * v9653));
            P float v9672 = mad(asfloat(L8788.z), v9653, v9625);
            P float v9674 = saturate(mad(select(v9658 == 0.0f, 0.0f, v9658 * v8800), 0.5f, 0.5f));
            P float v9676 = saturate(mad(select(v9657 == 0.0f, 0.0f, v9657 * v8800), 0.5f, 0.5f));
            P float v9678 = saturate(mad(select(v9659 == 0.0f, 0.0f, v9659 * v8800), 0.5f, 0.5f));
            P float v9679 = v9671 + v9506;
            P float v9680 = mad(asfloat(L8577.y), v9671, v9511);
            P float v9684 = mad(asfloat(L8788.y), v9653, v9624);
            P float v9685 = mad(asfloat(L8788.x), v9653, v9621);
            P float v9686 = mad(asfloat(L8784.z), v9653, v9620);
            P float v9687 = mad(asfloat(L8784.y), v9653, v9619);
            P float v9688 = mad(asfloat(L8784.x), v9653, v9618);
            P bool c9652 = !(and(v9678 > 0.0f, and(v9676 > 0.0f, v9674 > 0.0f)));
            [branch] if (c9652) {
              // 9983
              v9985 = v9672;
              v9986 = v9684;
              v9987 = v9685;
              v9988 = v9688;
              v9989 = v9687;
              v9990 = v9686;
              v9991 = v9500;
              v9992 = v9501;
              v9993 = v9502;
              v9994 = v9680;
              v9995 = v9679;
              v9996 = 0.0f;
              v9997 = v9679;
            } else {
              // 9692
              P bool c9692 = !(and(v9678 < 1.0f, and(v9674 < 1.0f, v9676 < 1.0f)));
              [branch] if (c9692) {
                // 9982
                v9985 = v9672;
                v9986 = v9684;
                v9987 = v9685;
                v9988 = v9688;
                v9989 = v9687;
                v9990 = v9686;
                v9991 = v9500;
                v9992 = v9501;
                v9993 = v9502;
                v9994 = v9680;
                v9995 = v9679;
                v9996 = 0.0f;
                v9997 = v9679;
              } else {
                P uint v9719;
                P float v9720, v9721, v9722, v9723, v9724, v9725, v9726, v9727, v9728, v9729, v9730, v9731;
                P float v9732, v9966, v9967, v9968, v9969, v9970, v9971, v9972, v9973, v9974, v9975, v9976;
                P float v9977, v9978;
                // 9699
                P float v9704 = asfloat(L8781.x) + (-1.0f);
                P uint v9715 = uint(min(v9704, float(uint(asfloat(L8781.x) * v9676))));
                P uint v9716 = uint(min(v9704, float(uint(asfloat(L8781.x) * v9674))));
                P uint v9717 = uint((min(v9704, float(uint(asfloat(L8781.x) * v9678)))) * 2.0f);
                v9719 = 0u;
                v9720 = v9672;
                v9721 = v9684;
                v9722 = v9685;
                v9723 = v9688;
                v9724 = v9687;
                v9725 = v9686;
                v9726 = v9500;
                v9727 = v9501;
                v9728 = v9502;
                v9729 = v9680;
                v9730 = v9679;
                v9731 = 0.0f;
                v9732 = v9679;
                [loop] for (;;) {
                  // 9718
                  uint4 L9734 = t10.Load(int4(v9715, v9716, v9719 + v9717, 0u));
                  P uint v9736 = WaveActiveBitOr(L9734.x);
                  [branch] if (v9736 == 0u) {
                    // 9964
                    v9966 = v9720;
                    v9967 = v9721;
                    v9968 = v9722;
                    v9969 = v9723;
                    v9970 = v9724;
                    v9971 = v9725;
                    v9972 = v9726;
                    v9973 = v9727;
                    v9974 = v9728;
                    v9975 = v9729;
                    v9976 = v9730;
                    v9977 = v9731;
                    v9978 = v9732;
                  } else {
                    P uint v9741, v9755;
                    P float v9742, v9743, v9744, v9745, v9746, v9747, v9748, v9749, v9750, v9751, v9752, v9753;
                    P float v9754, v9936, v9937, v9938, v9939, v9940, v9941, v9950, v9951, v9952, v9954, v9955;
                    P float v9956, v9959;
                    // 9738
                    P uint v9739 = v9719 << 5u;
                    v9741 = 0u;
                    v9742 = v9720;
                    v9743 = v9721;
                    v9744 = v9722;
                    v9745 = v9723;
                    v9746 = v9724;
                    v9747 = v9725;
                    v9748 = v9726;
                    v9749 = v9727;
                    v9750 = v9728;
                    v9751 = v9729;
                    v9752 = v9730;
                    v9753 = v9731;
                    v9754 = v9732;
                    v9755 = v9736;
                    [loop] for (;;) {
                      P float v9889, v9890, v9891, v9942, v9943, v9944, v9945, v9946, v9947;
                      // 9740
                      P uint v9756 = firstbitlow(v9755);
                      P uint v9757 = v9756 + v9739;
                      P uint v9759 = v9757 * 9u;
                      P float4 L9762 = t7.Load(min((v9757 << 1u) | 1u, 0x7ffffffu));
                      P uint v9766 = v9759 + 1443u;
                      P uint v9767 = v9766 << 4u;
                      P uint v9768 = v9759 + 1448u;
                      uint4 L9770 = b128[v9766 & 0xfffffffu];
                      uint4 L9774 = b128[(v9767 + 4u) >> 4u];
                      uint4 L9779 = b128[(v9767 + 16u) >> 4u];
                      P uint v9781 = v9768 << 4u;
                      uint4 L9783 = b128[v9768 & 0xfffffffu];
                      uint4 L9787 = b128[(v9781 + 4u) >> 4u];
                      uint4 L9792 = b128[(v9781 + 16u) >> 4u];
                      uint4 L9798 = b128[(v9781 + 32u) >> 4u];
                      uint4 L9804 = b128[(v9781 + 48u) >> 4u];
                      P float v9810 = v9657 - asfloat(L9770.x);
                      P float v9812 = v9658 - asfloat(L9774.y);
                      P float v9814 = v9659 - asfloat(L9774.z);
                      P float v9836 = mad(asfloat(L9798.z), v9814, mad(asfloat(L9792.z), v9812, asfloat(L9787.z) * v9810));
                      P float v9838 = mad(asfloat(L9798.y), v9814, mad(asfloat(L9792.y), v9812, asfloat(L9787.y) * v9810));
                      P float v9840 = mad(asfloat(L9798.x), v9814, mad(asfloat(L9792.x), v9812, asfloat(L9783.x) * v9810));
                      P uint v9841 = 1u << (v9756 & 31u);
                      P float v9846 = mad((-0.0f) - asfloat(L9804.z), v9838, mad(asfloat(L9804.y), v9836, 1.0f));
                      P float v9849 = asfloat(select(or(asfloat(L9804.z) < 0.0f, asfloat(L9804.z) > 0.0f), L9804.z, 0x38d1b717u));
                      P float v9854 = (sqrt(mad(4.0f * v9838, v9849, v9846 * v9846))) - v9846;
                      P float v9857 = select(v9854 == 0.0f, 0.0f, v9854 * (1.0f / (v9849 + v9849)));
                      P float v9864 = select(v9836 == 0.0f, 0.0f, v9836 * (1.0f / (mad(v9857, asfloat(L9804.z), 1.0f))));
                      P float v9870 = select(v9840 == 0.0f, 0.0f, v9840 * (1.0f / (mad(asfloat(L9804.x), v9864, mad(v9857, asfloat(L9804.w), 1.0f)))));
                      bool f14_ = ((L9779.w >> 2u) & 1u) != 1u;
                      P float v9887 = select((sqrt(mad(v9870, v9870, mad(v9864, v9864, v9857 * v9857)))) < 1.0f, 1.0f, 0.0f);
                      v9889 = select(f14_, v9887, select(abs(v9864) < 1.0f, 1.0f, 0.0f));
                      v9890 = select(f14_, v9887, select(abs(v9857) < 1.0f, 1.0f, 0.0f));
                      v9891 = select(f14_, v9887, select(abs(v9870) < 1.0f, 1.0f, 0.0f));
                      // 9888
                      uint4 L9899 = b128[(((v9759 + 1447u) << 4u) | 12u) >> 4u];
                      P float v9906 = (((0.003921569f * v9891) * v9890) * v9889) * float(L9899.w & 255u);
                      P float v9907 = v9906 * L9762.y;
                      P float v9908 = float((L9779.w >> 8u) & 31u);
                      P float v9909 = v9906 * L9762.x;
                      P float v9910 = v9906 * L9762.z;
                      P uint v9911 = v9841 ^ v9755;
                      bool f15_ = (L9779.w & 3u) == 0u;
                      P float v9914 = 1.0f - v9906;
                      P float v9924 = (-0.0f) - v9906;
                      v9936 = select(f15_, v9745, mad(v9924, v9745, v9745));
                      v9937 = select(f15_, v9746, mad(v9924, v9746, v9746));
                      v9938 = select(f15_, v9747, mad(v9924, v9747, v9747));
                      v9939 = select(f15_, v9748, v9914 * v9748);
                      v9940 = select(f15_, v9749, v9914 * v9749);
                      v9941 = select(f15_, v9750, v9914 * v9750);
                      v9942 = select(f15_, v9909, (v9909 - v9744) * v9906);
                      v9943 = select(f15_, v9910, (v9910 - v9742) * v9906);
                      v9944 = select(f15_, v9907, (v9907 - v9743) * v9906);
                      v9945 = select(f15_, float(0.0f), (0.0f - v9754) * v9906);
                      v9946 = select(f15_, float(0.0f), (0.0f - v9751) * v9906);
                      v9947 = select(f15_, float(0.0f), (0.0f - v9752) * v9906);
                      // 9935
                      v9950 = v9754 + v9945;
                      v9951 = v9751 + v9946;
                      v9952 = v9742 + v9943;
                      v9954 = v9743 + v9944;
                      v9955 = v9744 + v9942;
                      v9956 = v9947 + v9752;
                      v9959 = mad(mad(0.032258064f * ((-1.0f) + v9753), v9908, 1.0f - v9753), v9906, v9753);
                      [branch] if (v9755 == v9841) {
                        break;
                      } else {
                        // 9960
                        P uint v9961 = v9741 + 1u;
                        [branch] if (v9961 < 4096u) {
                          v9741 = v9961;
                          v9742 = v9952;
                          v9743 = v9954;
                          v9744 = v9955;
                          v9745 = v9936;
                          v9746 = v9937;
                          v9747 = v9938;
                          v9748 = v9939;
                          v9749 = v9940;
                          v9750 = v9941;
                          v9751 = v9951;
                          v9752 = v9956;
                          v9753 = v9959;
                          v9754 = v9950;
                          v9755 = v9911;
                        } else {
                          return;
                        }
                      }
                    }
                    // 9963
                    v9966 = v9952;
                    v9967 = v9954;
                    v9968 = v9955;
                    v9969 = v9936;
                    v9970 = v9937;
                    v9971 = v9938;
                    v9972 = v9939;
                    v9973 = v9940;
                    v9974 = v9941;
                    v9975 = v9951;
                    v9976 = v9956;
                    v9977 = v9959;
                    v9978 = v9950;
                  }
                  // 9965
                  P uint v9979 = v9719 + 1u;
                  [branch] if (v9979 == 2u) {
                    break;
                  } else {
                    v9719 = v9979;
                    v9720 = v9966;
                    v9721 = v9967;
                    v9722 = v9968;
                    v9723 = v9969;
                    v9724 = v9970;
                    v9725 = v9971;
                    v9726 = v9972;
                    v9727 = v9973;
                    v9728 = v9974;
                    v9729 = v9975;
                    v9730 = v9976;
                    v9731 = v9977;
                    v9732 = v9978;
                  }
                }
                // 9981
                v9985 = v9966;
                v9986 = v9967;
                v9987 = v9968;
                v9988 = v9969;
                v9989 = v9970;
                v9990 = v9971;
                v9991 = v9972;
                v9992 = v9973;
                v9993 = v9974;
                v9994 = v9975;
                v9995 = v9976;
                v9996 = v9977;
                v9997 = v9978;
              }
            }
            // 9984
            P float v9999 = 1.0f / v9995;
            P float v10005 = select(v9997 == 0.0f, 0.0f, v9999 * v9997);
            P bool v10006 = and(v9995 > 0.0f, true);
            P float v10007 = select(v10006, select(v9994 == 0.0f, 0.0f, v9999 * v9994), v9994);
            P bool c9984 = !(v9996 == 0.0f);
            [branch] if (c9984) {
              // 10256
              v10258 = 0.0f;
              v10259 = 0.0f;
              v10260 = 0.0f;
            } else {
              P uint v10081;
              P float v10082, v10083, v10084;
              // 10010
              uint4 L10011 = b130[33u];
              uint4 L10016 = b130[34u];
              uint4 L10021 = b130[35u];
              P float v10043 = mad(asfloat(L10021.z), v9659, mad(asfloat(L10021.y), v9658, asfloat(L10021.x) * v9657));
              P float v10045 = asfloat(L10011.w) + (mad(asfloat(L10011.z), v9659, mad(asfloat(L10011.y), v9658, asfloat(L10011.x) * v9657)));
              P float v10047 = asfloat(L10016.w) + (mad(asfloat(L10016.z), v9659, mad(asfloat(L10016.y), v9658, asfloat(L10016.x) * v9657)));
              P float v10049 = asfloat(L10021.w) + v10043;
              P float v10050 = mad(v10045, 2.0f, -1.0f);
              P float v10052 = mad(v10047, 2.0f, -1.0f);
              P bool v10055 = abs(v10050) > 1.0f;
              P bool v10057 = abs(v10052) > 1.0f;
              P uint v10059 = asuint(v10052) & 0x7fffffffu;
              P bool v10061 = select(v10057, v8311, and(v10055, v8311));
              P float v10062 = select(v10061, 0.0f, v10045);
              P uint v10063 = select(v10061, 0x3f800000u, asuint(v10050) & 0x7fffffffu);
              P float v10064 = select(v10061, 0.0f, v10047);
              P float v10065 = select(v10061, 0.0f, v10043);
              bool f16_ = or(v10057, v10055);
              P float4 L10075 = t18.SampleLevel(s2, float2(v10062, v10064), 1.0f);
              v10081 = select(f16_, v10063, asuint(saturate((1e+01f) * ((-0.9f) + (max(asfloat(v10063), asfloat(v10059)))))));
              v10082 = select(f16_, v10062, L10075.x);
              v10083 = select(f16_, v10064, L10075.y);
              v10084 = select(f16_, v10065, L10075.z);
              // 10080
              uint L10098 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
              uint3 L10101 = t2.Load3(v21 + 1996u);
              uint4 L10105 = b129[134u];
              uint4 L10108 = b129[148u];
              uint4 L10110 = b129[161u];
              uint4 L10112 = b129[162u];
              uint4 L10114 = b130[3u];
              uint4 L10116 = b129[68u];
              uint4 L10119 = b129[69u];
              P float4 L10123 = t19.SampleLevel(s2, exp2(0.25f * log2(0.000125f * v9449)), 0.0f);
              uint L10130 = t129r.Load(v8558 + 1224u);
              P float v10132 = mad(asfloat(L10101.z), v9657, asfloat(L10101.x));
              P float v10133 = mad(asfloat(L10101.z), v9658, asfloat(L10101.y));
              P float v10136 = saturate(asfloat(L10105.w) * v9449);
              P float v10140 = asfloat(L10110.z) * v9585;
              P float4 L10143 = t15.SampleLevel(s2, float3(v10132, v10133, 0.0f), 0.0f);
              P float4 L10147 = t23.SampleLevel(s2, float3(v10132, v10133, 0.0f), 0.0f);
              uint L10157 = t130r.Load(((L18.x >> 2u) & 12u) + 240u);
              P float v10161 = (saturate((mad(asfloat(L10108.z), max(max(v9988, v9989), v9990), -1.0f)) * (-2.0f))) * v10007;
              P float v10164 = saturate((exp2((-1.442695f) * (min(v10084, max(0.0f, mad(v10083, v10049, (-0.0f) - v10082)))))) + asfloat(L10116.y));
              P float v10171 = mad((-0.0f) - v10161, v10161, 1.0f);
              P float v10175 = mad(asfloat(L10116.z) - v10164, asfloat(v10081), v10164);
              P float v10177 = v10175 * v9585;
              P float v10182 = saturate(1.3333334f * ((-0.25f) + v10175));
              P float v10188 = v9510 * v10182;
              P float v10189 = v9509 * v10182;
              P float v10190 = v9508 * v10182;
              P float v10210 = select(v10171 == 0.0f, 0.0f, v10171 * (1.0f / (exp2(1.5f * (log2(mad((-0.0f) - (v8528 + v8528), v10161, mad(v10161, v10161, 1.0f))))))));
              P float v10211 = 0.07957747f * v10210;
              P float v10236 = select(v10006, v10005, 1.0f);
              P float v10237 = (mad(asfloat(L10098) * (0.88622755f * (L10147.y - L10143.y)), v10136, asfloat(L10098) * (0.88622755f * L10143.y))) * v10236;
              P float v10238 = (mad(asfloat(L10098) * (0.88622755f * (L10147.x - L10143.x)), v10136, asfloat(L10098) * (0.88622755f * L10143.x))) * v10236;
              P float v10239 = (mad(asfloat(L10098) * (0.88622755f * (L10147.z - L10143.z)), v10136, asfloat(L10098) * (0.88622755f * L10143.z))) * v10236;
              P float v10240 = v10237 * v10140;
              P float v10241 = v10238 * v10140;
              P float v10242 = v10239 * v10140;
              P float v10249 = mad(mad(asfloat(L10157) * ((asfloat(L10119.y) * v10177) * L10123.y), v10211, v10240), v9989, (asfloat(L10112.w) * v9992) * v10240);
              P float v10250 = mad(mad(asfloat(L10157) * ((asfloat(L10119.x) * v10177) * L10123.x), v10211, v10241), v9988, (asfloat(L10112.w) * v9993) * v10241);
              P float v10251 = mad(mad(asfloat(L10157) * ((asfloat(L10119.z) * v10177) * L10123.z), v10211, v10242), v9990, (asfloat(L10112.w) * v9991) * v10242);
              P float v10252 = select(and(and(L10114.w == 0u, true), v10006), v10005, 1.0f);
              v10258 = mad((max(min(v10190, 0.0f), min(max(v10190, 0.0f), asfloat(L10130)))) * v9585, v10252, v10251);
              v10259 = mad((max(min(v10189, 0.0f), min(max(v10189, 0.0f), asfloat(L10130)))) * v9585, v10252, v10249);
              v10260 = mad((max(min(v10188, 0.0f), min(max(v10188, 0.0f), asfloat(L10130)))) * v9585, v10252, v10250);
            }
            // 10257
            P float v10261 = (-1.442695f) * v9442;
            P float v10269 = exp2(v10261 * v9987);
            P float v10270 = exp2(v10261 * v9986);
            P float v10271 = exp2(v10261 * v9985);
            v10303 = mad(((1.0f - v10271) * v10258) * (1.0f / max(1e-06f, v9985)), v9422, v9433);
            v10304 = select(or(v10271 == 0.0f, v9422 == 0.0f), 0.0f, v10271 * v9422);
            v10305 = select(or(v10270 == 0.0f, v9421 == 0.0f), 0.0f, v10270 * v9421);
            v10306 = select(or(v10269 == 0.0f, v9420 == 0.0f), 0.0f, v10269 * v9420);
            v10307 = mad(((1.0f - v10270) * v10259) * (1.0f / max(1e-06f, v9986)), v9421, v9435);
            v10308 = mad(((1.0f - v10269) * v10260) * (1.0f / max(1e-06f, v9987)), v9420, v9434);
          }
          // 10302
          v10320 = mad((-1.0f) + v10304, v8250, 1.0f);
          v10321 = v10308 * v8250;
          v10322 = mad((-1.0f) + v10305, v8250, 1.0f);
          v10323 = v10303 * v8250;
          v10324 = mad((-1.0f) + v10306, v8250, 1.0f);
          v10325 = v10307 * v8250;
        }
        // 10319
        v10328 = v10320;
        v10329 = v10321;
        v10330 = v10322;
        v10331 = v10323;
        v10332 = v10324;
        v10333 = v10325;
      }
      hazeT = float3(v10332, v10330, v10328); hazeS = float3(v10329, v10333, v10331);
    }
    // 639
    P bool c639 = v552 < (1e+04f);
    [branch] if (c639) {
      P uint v687, v711, v712, v713, v1638, v1639, v1645, v1646, v1647, v1648, v1649, v1650;
      P uint v1651, v1652, v13324, v13325, v18530, v18532, v18533, v18563, v18564;
      P float v710, v1640, v1641, v1642, v1643, v1644, v13326, v13327, v13328, v13329, v13330, v18527;
      P float v18528, v18529, v18531, v18534, v18535, v18536, v18537, v18538, v18539, v18540, v18541, v18565;
      // 644
      P float v646 = mad(v552, v315, v131);
      P bool v647 = v540 != 0u;
      P float v648 = mad(v552, v317, v129);
      P float v649 = mad(v552, v310, v130);
      P float v650 = (-0.0f) - v317;
      P float v653 = v646 - asfloat(L36.z);
      P float v654 = (-0.0f) - v315;
      P uint v658 = asuint(0.0f - v317);
      P uint v661 = asuint(min(max(mad(v654, v545, mad(v650, v547, (-0.0f) - (v310 * v546))), 0.0001f), 1.0f));
      P float v662 = max(0.0f, asfloat(v587) - v653);
      P uint v664 = asuint(0.0f - v310);
      P float v665 = 0.0f - v315;
      uint4 L667 = b132[5u];
      P float v669 = v648 - asfloat(L36.x);
      P float v670 = v649 - asfloat(L36.y);
      P bool v672 = select(v597, v596, and(v596, v558));
      bool f17_ = (L667.y & 0x100000u) == 0u;
      uint4 L676 = b132[6u];
      uint4 L678 = b132[33u];
      v687 = select(f17_, uint(0u), asuint(max(asfloat(L678.y), asfloat(L676.y) * v552)));
      // 686
      P bool c686 = v548 > 0.0f;
      bool f18_ = c686;
      P float v691 = saturate(v548);
      P float v693 = 0.2f * v691;
      P float v695 = saturate(v691 + v691);
      P float v702 = exp2((1.0f / max(0.0001f, v693)) * mad(v695 * v695, 0.09137069f, -0.09617967f));
      v710 = select(f18_, select(v693 > 0.0f, (0.25f * v702) * mad(v702, v702, 3.0f), 0.0f), float(0.0f));
      v711 = select(f18_, asuint(mad(-0.6f, v695, 1.0f)), uint(0u));
      v712 = select(f18_, uint(16u), uint(0u));
      v713 = select(f18_, asuint(v691), uint(0u));
      // 709
      uint4 L714 = b132[3u];
      P uint v719 = asuint((1.0f / asfloat(L714.x)) * 2.0f);
      P float v720 = mad(-0.5f, asfloat(L714.x), v552);
      P uint v721 = v719 & 0x7fffffffu;
      P uint v723 = select(v721 == 0x7f800000u, v721, v719);
      P bool v724 = v544 != 0u;
      P uint v730 = asuint(saturate((((-0.0f) - asfloat(v723)) * v720) + 1.0f));
      P bool v731 = select(v724, v559, true);
      [branch] if (v731) {
        // 1636
        v1638 = v723;
        v1639 = v721;
        v1640 = v720;
        v1641 = v545;
        v1642 = v546;
        v1643 = v547;
        v1644 = v710;
        v1645 = v711;
        v1646 = v712;
        v1647 = v658;
        v1648 = v664;
        v1649 = v713;
        v1650 = v687;
        v1651 = v730;
        v1652 = v661;
      } else {
        P uint v832, v833, v834, v835, v836, v1600, v1601, v1602, v1603, v1604, v1606, v846;
        P uint v847, v848;
        P float v1598, v1599, v1605;
        // 732
        P float v733 = abs(v317);
        P float v734 = abs(v310);
        P uint v739 = ((asuint(v315) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
        P uint v743 = ((asuint(v310) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
        P float v754 = sqrt(1.0f - abs(v315));
        P float v755 = min(v733, v734) * (1.0f / ((5.421011e-20f) + max(v733, v734)));
        P uint v757 = v739 & 0xffffffu;
        P uint v759 = ((v743 & 0xffffffu) * v757) + (((asuint(v317) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
        P uint v761 = v759 & 0xffffffu;
        P uint v763 = (v761 * v757) + v743;
        uint L766 = t2.Load(v21 + 1000u);
        P uint v771 = (v761 * (v763 & 0xffffffu)) + v739;
        uint L775 = t2.Load(v21 + 1680u);
        P uint v779 = (v763 >> 12u) ^ v763;
        P uint v781 = (v771 >> 12u) ^ v771;
        P float v782 = mad(mad(mad(mad(mad(v755, -0.025139097f, 0.041903883f), v755, 0.08817707f), v755, -0.24733374f), v755, 0.0061572017f), v755, 0.63622653f);
        P uint v784 = v781 & 0xffffffu;
        P uint v786 = ((v779 & 0xffffffu) * v784) + ((v759 >> 12u) ^ v759);
        uint4 L787 = b132[2u];
        uint4 L790 = t2.Load4(v21 + 1588u);
        P uint v798 = v786 & 0xffffffu;
        P uint v801 = ((v798 * v784) + v779) & 0xffffffu;
        P bool v804 = v315 < 0.0f;
        P float v805 = select(v733 < v734, mad((-0.0f) - v782, v755, 0.99999595f), mad(v782, v755, 4.0675855e-06f));
        P float v806 = (-0.0f) - v805;
        P float v809 = mad(v754, v806, v754);
        P float v812 = mad(asfloat(L766), v317, v648);
        P float v813 = mad(asfloat(L766), v315, v646);
        P float v814 = mad(asfloat(L766), v310, v649);
        P float v818 = mad(asfloat(L787.y), 1.0f - v542, v542);
        P float v821 = asfloat(L787.y) * (1.0f - v541);
        P float v822 = float(((v798 * v801) + v781) & 0xffffffu);
        P float v827 = (5.9604645e-08f) * float(v801);
        P uint v829 = asuint(v805 * v754);
        P uint v830 = (select(v804, asuint(mad(v806, v754, 1.0f)), asuint(v809))) ^ (asuint(v317) & 0x80000000u);
        v832 = 0u;
        v833 = 0u;
        v834 = asuint(mad(asfloat(L790.w), v814, asfloat(L790.y)));
        v835 = asuint(mad(asfloat(L775), v813, asfloat(L790.z)));
        v836 = asuint(mad(asfloat(L790.w), v812, asfloat(L790.x)));
        { float3 lp; v833 = cacheLevel(v21, t2.Load(v21 + 1840u) - 1u, float3(v812, v814, v813), lp); v836 = asuint(lp.x); v834 = asuint(lp.y); v835 = asuint(lp.z); } v846 = v836 & 0x7fffffffu; v847 = v834 & 0x7fffffffu; v848 = v835 & 0x7fffffffu;
        // 864
        P float v879 = v821 + v541;
        uint2 L883 = t2.Load2(v21 + 1420u);
        uint L889 = t2.Load(v21 + 1840u);
        P float v892 = float(L883.x);
        P float v893 = float(L883.y);
        P float v898 = max(0.0f, mad(v892, mad(asfloat(v834), 0.5f, 0.5f), -0.5f));
        P float v899 = max(0.0f, mad(v892, mad(asfloat(v836), 0.5f, 0.5f), -0.5f));
        P float v900 = max(0.0f, mad(v893, mad(asfloat(v835), 0.5f, 0.5f), -0.5f));
        P float v901 = frac(v898);
        P float v903 = select(v901 >= 1.0f, 0.99999994f, v901);
        P float v904 = frac(v899);
        P float v906 = select(v904 >= 1.0f, 0.99999994f, v904);
        P float v907 = floor(v898);
        P bool v909 = v827 < v903;
        P bool v910 = ((5.9604645e-08f) * float(v786 & 0xffffffu)) < v906;
        P float v911 = frac(v900);
        P float v913 = select(v911 >= 1.0f, 0.99999994f, v911);
        P uint v914 = select(v910, 1u, 0u);
        P bool v915 = ((5.9604645e-08f) * v822) < v913;
        P uint v918 = v914 ^ 1u;
        P float v921 = (select(v909, 1.0f, 0.0f) - v903) * v310;
        P float v923 = select(v915, 1.0f, 0.0f) - v913;
        P uint v927 = select((mad(v923, v315, mad(select(v910, 1.0f, 0.0f) - v906, v317, v921))) < 0.0f, v918, v914);
        P uint v931 = select(v909, 1u, 0u);
        P uint v933 = v931 ^ 1u;
        P bool v934 = (mad(v923, v315, mad(float(v927) - v906, v317, v921))) < 0.0f;
        P uint v935 = select(v934, v933, v931);
        P uint v936 = select(v934, v914, v927);
        P bool v944 = (mad(v923, v315, mad(float(v936) - v906, v317, (float(v935) - v903) * v310))) < 0.0f;
        P uint v945 = select(v944, v931, v935);
        P uint v946 = select(v944, v914, v936);
        P bool v948 = select(v944, !v915, v915);
        P bool v959 = (mad(select(v948, 1.0f, 0.0f) - v913, v315, mad(float(v946) - v906, v317, (float(v945) - v903) * v310))) < 0.0f;
        P uint v960 = select(v915, 1u, 0u);
        P uint v961 = select(v959, v933, v945);
        P uint v962 = select(v959, v918, v946);
        P uint v963 = select(v959, v960, select(v948, 1u, 0u));
        P uint v964 = v960 ^ 1u;
        P bool v975 = (mad(float(v963) - v913, v315, mad(float(v962) - v906, v317, (float(v961) - v903) * v310))) < 0.0f;
        P uint v976 = select(v975, v931, v961);
        P uint v977 = select(v975, v918, v962);
        P uint v978 = select(v975, v964, v963);
        P uint v987 = uint(float(v833));
        P float v988 = mad(asfloat(L787.y), 1.0f - v543, v543);
        P uint v991 = (select(v804, asuint(1.0f - v809), v829)) ^ (asuint(v310) & 0x80000000u);
        P float v993 = floor(v899);
        P float v995 = floor(v900);
        P bool v996 = (mad(float(v978) - v913, v315, mad((float(asint(v977))) - v906, v317, (float(v976) - v903) * v310))) < 0.0f;
        P uint v997 = select(v996, v933, v976);
        P uint v998 = select(v996, v914, v977);
        P uint v999 = select(v996, v964, v978);
        P bool c864 = !((select((L889 - 1u) == v987, max(max(asfloat(v846), asfloat(v847)), asfloat(v848)), 0.0f)) < 1.0f);
        [branch] if (c864) {
          // 1596
          v1598 = 0.0f;
          v1599 = 0.0f;
          v1600 = asuint(v993);
          v1601 = v830;
          v1602 = v991;
          v1603 = v987;
          v1604 = asuint(v907);
          v1605 = 0.0f;
          v1606 = v914;
        } else {
          P uint v1268, v1272, v1582, v1583, v1584, v1585, v1589;
          P float v1269, v1270, v1271, v1273, v1586, v1587, v1588, v1590;
          // 1003
          P uint v1004 = asuint(int(v993));
          P uint v1005 = asuint(int(v907));
          P uint v1007 = L883.x - 1u;
          P uint v1008 = asuint(int(v995));
          P uint v1009 = v998 + v1004;
          P uint v1010 = v997 + v1005;
          P uint v1011 = L883.y - 1u;
          P uint v1013 = select(asint(v1009) < 0, v1009, 0u);
          P uint v1015 = select(asint(v1009) > 0, v1009, 0u);
          P uint v1017 = select(asint(v1015) < asint(v1007), v1015, v1007);
          P uint v1019 = select(asint(v1013) > asint(v1017), v1013, v1017);
          P uint v1021 = select(asint(v1010) < 0, v1010, 0u);
          P uint v1023 = select(asint(v1010) > 0, v1010, 0u);
          P uint v1025 = select(asint(v1023) < asint(v1007), v1023, v1007);
          P uint v1027 = select(asint(v1021) > asint(v1025), v1021, v1025);
          P uint v1029 = v999 + v1008;
          P uint v1033 = select(asint(v1029) < 0, v1029, 0u);
          P uint v1035 = select(asint(v1029) > 0, v1029, 0u);
          P uint v1037 = select(asint(v1035) < asint(v1011), v1035, v1011);
          P uint v1039 = select(asint(v1033) > asint(v1037), v1033, v1037);
          P uint v1040 = ((L883.x * v987) * L883.x) * L883.y;
          P float4 L1046 = t9.Load(min((((L883.y * v1027) + v1039) + ((L883.y * v1019) * L883.x)) + v1040, 0x7ffffffu));
          P uint v1049 = asuint(L1046.x) >> 29u;
          bool f20_ = or((v1049 & 1u) == 1u, asuint(L1046.x) == 0xffffffffu);
          P uint v1249;
          P uint v1055 = v987 << 4u;
          P float v1057 = 1.0f / v892;
          uint4 L1073 = t2.Load4(min(v1055 + 1428u, v23) + v22);
          uint L1081 = t2.Load(min(v1055 + 1520u, v23) + v22);
          uint L1087 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
          uint2 L1090 = t2.Load2(v21 + 1748u);
          P float v1093 = mad(asfloat(L1073.w), mad((0.5f + float(v1027)) * v1057, 2.0f, -1.0f), asfloat(L1073.y));
          P float v1095 = mad(asfloat(L1073.w), mad((0.5f + float(v1019)) * v1057, 2.0f, -1.0f), asfloat(L1073.x));
          P float v1096 = v1093 - v814;
          P float v1097 = mad(asfloat(L1081), mad((0.5f + float(v1039)) * (1.0f / v893), 2.0f, -1.0f), asfloat(L1073.z));
          P float v1098 = v1095 - v812;
          P float v1099 = v1093 - v649;
          P float v1100 = v1095 - v648;
          P float v1102 = v1097 - v813;
          P float v1103 = v1097 - v646;
          P float v1105 = mad(v1102, v1102, mad(v1098, v1098, v1096 * v1096));
          P float v1106 = rsqrt(v1105);
          P float v1107 = sqrt(v1105);
          P float v1108 = (-0.0f) - v1106;
          P float v1111 = select(v1096 == 0.0f, 0.0f, v1096 * v1108);
          P float v1115 = select(v1098 == 0.0f, 0.0f, v1098 * v1108);
          P float v1119 = select(v1102 == 0.0f, 0.0f, v1102 * v1106);
          P float v1120 = abs(v1115);
          P float v1121 = abs(v1111);
          P float v1129 = min(v1120, v1121) * (1.0f / ((5.421011e-20f) + max(v1120, v1121)));
          P float v1136 = mad(mad(mad(mad(mad(v1129, -0.025139097f, 0.041903883f), v1129, 0.08817707f), v1129, -0.24733374f), v1129, 0.0061572017f), v1129, 0.63622653f);
          P float v1137 = sqrt(1.0f - abs(v1119));
          P bool v1147 = v1119 > (-0.0f);
          P float v1148 = select(v1120 < v1121, mad((-0.0f) - v1136, v1129, 0.99999595f), mad(v1136, v1129, 4.0675855e-06f));
          P float v1149 = (-0.0f) - v1148;
          P float v1150 = mad(v1137, v1149, v1137);
          P float v1160 = float(((asuint(L1046.x) & 127u) * 10u) | 1u);
          P float v1161 = float((((asuint(L1046.x) >> 7u) & 1023u) * 10u) | 1u);
          P uint v1169 = select((v1049 & 4u) == 0u, (asuint(L1046.x) >> 17u) & 4095u, 8189u);
          P float v1170 = asfloat((select(v1147, asuint(mad(v1149, v1137, 1.0f)), asuint(v1150))) ^ (asuint(v1115) & 0x80000000u));
          P float v1172 = asfloat((select(v1147, asuint(1.0f - v1150), asuint(v1148 * v1137))) ^ (asuint(v1111) & 0x80000000u));
          P float4 L1180 = t14.GatherRed(s1, float2(asfloat(L1090.x) * mad(4.0f, v1170, 4.0f + v1160), asfloat(L1090.y) * mad(4.0f, v1172, 4.0f + v1161)));
          P float v1193 = rsqrt(max(mad(v1103, v1103, mad(v1100, v1100, v1099 * v1099)), 1.1754944e-38f));
          P float4 L1194 = t12.SampleLevel(s1, float2(asfloat(L1090.x) * ((mad(asfloat(v830), 4.0f, 4.0f)) + v1160), asfloat(L1090.y) * ((mad(asfloat(v991), 4.0f, 4.0f)) + v1161)), 0.0f);
          P float v1211 = frac(mad(v1170, 4.0f, 3.5f));
          P float v1213 = select(v1211 >= 1.0f, 0.99999994f, v1211);
          P float v1216 = select(abs(L1180.x) >= v1107, 1.0f, 0.0f);
          P float v1219 = select(abs(L1180.w) >= v1107, 1.0f, 0.0f);
          P float v1222 = mad((select(abs(L1180.z) >= v1107, 1.0f, 0.0f)) - v1219, v1213, v1219);
          P float v1224 = frac(mad(v1172, 4.0f, 3.5f));
          P float v1229 = asfloat(L1087) * L1194.x;
          P float v1230 = mad((mad(v1213, (select(abs(L1180.y) >= v1107, 1.0f, 0.0f)) - v1216, v1216)) - v1222, select(v1224 >= 1.0f, 0.99999994f, v1224), v1222);
          P float v1231 = max(0.0f, mad(v1193 * v1103, v315, mad(v1193 * v1100, v317, (v1193 * v1099) * v310)));
          P float v1233 = asfloat(L1087) * L1194.z;
          P float v1235 = asfloat(L1087) * L1194.y;
          P float v1236 = max(0.0f, v1230) * v1231;
          P bool v1237 = v554 == 8191u;
          bool f19_ = !v1237;
          P float v1255 = asfloat(select(v1237, v1249, select(v1249 == v554, 0x3f800000u, 0u)));
          P float v1259 = select(and(v554 == 8190u, !v1237), v1236, select(v1237, v1255, v1236 * v1255));
          P float v1263 = (24.999998f * (v1259 * v1259)) * v1259;
          v1268 = select(f20_, asuint(L1046.x), asuint(v1263));
          v1269 = select(f20_, float(0.0f), v1229);
          v1270 = select(f20_, float(0.0f), v1235);
          v1271 = select(f20_, float(0.0f), v1233);
          v1272 = select(f20_, v1019, asuint(v1231));
          v1273 = select(f20_, float(0.0f), select(v1259 < 0.2f, v1263, v1259));
          v1249 = select(f20_, v1249, select(f19_, v1169, asuint(select(or(and(v1169 != 8189u, v1169 != 0u), v1236 == 0.0f), 0.0f, v1236))));
          // 1267
          P bool c1267 = !(v1273 < 0.01f);
          [branch] if (c1267) {
            // 1580
            v1582 = v830;
            v1583 = v991;
            v1584 = v987;
            v1585 = v1268;
            v1586 = v1269;
            v1587 = v1270;
            v1588 = v1271;
            v1589 = v1272;
            v1590 = v1273;
          } else {
            P uint v1289, v1290, v1294, v1569;
            P float v1291, v1292, v1293, v1295, v1566, v1567, v1568, v1570;
            // 1276
            P uint v1277 = v987 << 4u;
            P float v1279 = mad(asfloat(v830), 4.0f, 4.0f);
            P float v1282 = mad(asfloat(v991), 4.0f, 4.0f);
            P bool v1284 = v554 == 8191u;
            P bool v1285 = v554 == 8190u;
            P uint v1286 = v1277 + 1428u;
            P uint v1287 = v1277 + 1508u;
            v1289 = 0u;
            v1290 = 0u;
            v1291 = v1269;
            v1292 = v1270;
            v1293 = v1271;
            v1294 = v1272;
            v1295 = v1273;
            [loop] for (;;) {
              // 1288
              P uint v1296 = v1290 >> 2u;
              P uint v1298 = (v1290 >> 1u) & 1u;
              P uint v1299 = v1290 & 1u;
              P bool v1300 = v1296 != v998;
              P bool v1301 = v1298 != v997;
              P bool v1302 = v1299 != v999;
              [branch] if (!(or(or(v1302, v1301), v1300))) {
                // 1564
                v1566 = v1291;
                v1567 = v1292;
                v1568 = v1293;
                v1569 = v1294;
                v1570 = v1295;
              } else {
                // 1306
                P uint v1307 = v1296 + v1004;
                P uint v1308 = v1298 + v1005;
                P uint v1310 = select(asint(v1307) < 0, v1307, 0u);
                P uint v1312 = select(asint(v1307) > 0, v1307, 0u);
                P uint v1314 = select(asint(v1312) < asint(v1007), v1312, v1007);
                P uint v1316 = select(asint(v1310) > asint(v1314), v1310, v1314);
                P uint v1318 = select(asint(v1308) < 0, v1308, 0u);
                P uint v1320 = select(asint(v1308) > 0, v1308, 0u);
                P uint v1322 = select(asint(v1320) < asint(v1007), v1320, v1007);
                P uint v1324 = select(asint(v1318) > asint(v1322), v1318, v1322);
                P uint v1325 = v1299 + v1008;
                P uint v1329 = select(asint(v1325) < 0, v1325, 0u);
                P uint v1331 = select(asint(v1325) > 0, v1325, 0u);
                P uint v1333 = select(asint(v1331) < asint(v1011), v1331, v1011);
                P uint v1335 = select(asint(v1329) > asint(v1333), v1329, v1333);
                P float4 L1341 = t9.Load(min((((L883.y * v1324) + v1335) + ((L883.y * v1316) * L883.x)) + v1040, 0x7ffffffu));
                P uint v1344 = asuint(L1341.x) >> 29u;
                bool f22_ = or((v1344 & 1u) == 1u, asuint(L1341.x) == 0xffffffffu);
                P uint v1547;
                P float v1351 = 1.0f / v892;
                uint4 L1371 = t2.Load4(min(v1286, v23) + v22);
                uint L1379 = t2.Load(min(v1277 + 1520u, v23) + v22);
                uint L1388 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                uint2 L1391 = t2.Load2(v21 + 1748u);
                P float v1394 = float(((asuint(L1341.x) & 127u) * 10u) | 1u);
                P float v1395 = float((((asuint(L1341.x) >> 7u) & 1023u) * 10u) | 1u);
                P float4 L1403 = t12.SampleLevel(s1, float2(asfloat(L1391.x) * (v1279 + v1394), asfloat(L1391.y) * (v1282 + v1395)), 0.0f);
                P float v1407 = mad(asfloat(L1371.w), mad((0.5f + float(v1324)) * v1351, 2.0f, -1.0f), asfloat(L1371.y));
                P float v1408 = mad(asfloat(L1371.w), mad((0.5f + float(v1316)) * v1351, 2.0f, -1.0f), asfloat(L1371.x));
                P float v1409 = mad(asfloat(L1379), mad((0.5f + float(v1335)) * (1.0f / v893), 2.0f, -1.0f), asfloat(L1371.z));
                P float v1410 = v1407 - v814;
                P float v1411 = v1408 - v812;
                P float v1412 = v1409 - v813;
                P float v1413 = v1409 - v646;
                P float v1416 = mad(v1412, v1412, mad(v1411, v1411, v1410 * v1410));
                P float v1417 = rsqrt(v1416);
                P float v1418 = sqrt(v1416);
                P float v1419 = asfloat(L1388) * L1403.x;
                P float v1420 = asfloat(L1388) * L1403.y;
                P float v1421 = (-0.0f) - v1417;
                P float v1424 = select(v1411 == 0.0f, 0.0f, v1411 * v1421);
                P float v1428 = select(v1410 == 0.0f, 0.0f, v1410 * v1421);
                P float v1432 = select(v1412 == 0.0f, 0.0f, v1412 * v1417);
                P float v1433 = asfloat(L1388) * L1403.z;
                P float v1434 = abs(v1424);
                P float v1435 = abs(v1428);
                P float v1440 = min(v1434, v1435) * (1.0f / ((5.421011e-20f) + max(v1434, v1435)));
                P float v1450 = mad(mad(mad(mad(mad(v1440, -0.025139097f, 0.041903883f), v1440, 0.08817707f), v1440, -0.24733374f), v1440, 0.0061572017f), v1440, 0.63622653f);
                P float v1451 = sqrt(1.0f - abs(v1432));
                P bool v1456 = or(v1302, or(v1301, v1300));
                P float v1459 = select(and(v1434 < v1435, v1456), mad((-0.0f) - v1450, v1440, 0.99999595f), mad(v1450, v1440, 4.0675855e-06f));
                P float v1460 = (-0.0f) - v1459;
                P float v1461 = mad(v1451, v1460, v1451);
                P bool v1469 = and(v1432 > (-0.0f), v1456);
                P float v1474 = asfloat((select(v1469, asuint(mad(v1460, v1451, 1.0f)), asuint(v1461))) ^ (asuint(v1424) & 0x80000000u));
                P float v1476 = asfloat((select(v1469, asuint(1.0f - v1461), asuint(v1459 * v1451))) ^ (asuint(v1428) & 0x80000000u));
                P float v1479 = v1407 - v649;
                P float v1480 = v1408 - v648;
                P float4 L1484 = t14.GatherRed(s1, float2(asfloat(L1391.x) * mad(4.0f, v1474, 4.0f + v1394), asfloat(L1391.y) * mad(4.0f, v1476, 4.0f + v1395)));
                P float v1492 = rsqrt(max(mad(v1413, v1413, mad(v1480, v1480, v1479 * v1479)), 1.1754944e-38f));
                P float v1506 = select(and(abs(L1484.x) >= v1418, v1456), 1.0f, 0.0f);
                P float v1511 = frac(mad(v1474, 4.0f, 3.5f));
                P float v1513 = select(v1511 >= 1.0f, 0.99999994f, v1511);
                P float v1520 = select(and(abs(L1484.w) >= v1418, v1456), 1.0f, 0.0f);
                P float v1523 = mad((select(and(abs(L1484.z) >= v1418, v1456), 1.0f, 0.0f)) - v1520, v1513, v1520);
                P float v1524 = frac(mad(v1476, 4.0f, 3.5f));
                P float v1529 = mad((mad(v1513, (select(and(abs(L1484.y) >= v1418, v1456), 1.0f, 0.0f)) - v1506, v1506)) - v1523, select(v1524 >= 1.0f, 0.99999994f, v1524), v1523);
                P uint v1531 = select(and((v1344 & 4u) == 0u, v1456), (asuint(L1341.x) >> 17u) & 4095u, 8189u);
                P float v1533 = max(0.0f, v1529) * (max(0.0f, mad(v1492 * v1413, v315, mad(v1492 * v1480, v317, (v1492 * v1479) * v310))));
                P bool v1534 = !v1284;
                bool f21_ = !and(v1456, v1284);
                P float v1551 = asfloat(select(v1284, v1547, select(v1547 == v554, 0x3f800000u, 0u)));
                P float v1555 = select(and(v1534, v1285), v1533, select(v1284, v1551, v1533 * v1551));
                P float v1559 = (24.999998f * (v1555 * v1555)) * v1555;
                v1566 = select(f22_, float(0.0f), v1419);
                v1567 = select(f22_, float(0.0f), v1420);
                v1568 = select(f22_, float(0.0f), v1433);
                v1569 = select(f22_, v1344, asuint(v1559));
                v1570 = select(f22_, float(0.0f), select(and(v1555 < 0.2f, v1456), v1559, v1555));
                v1547 = select(f22_, v1547, select(f21_, v1531, asuint(select(or(and(v1531 != 8189u, v1531 != 0u), v1533 == 0.0f), 0.0f, v1533))));
              }
              // 1565
              P uint v1571 = v1290 + 1u;
              P bool c1565 = !or(v1571 > 7u, v1570 >= 0.01f);
              [branch] if (c1565) {
                // 1577
                P uint v1578 = v1289 + 1u;
                [branch] if (v1578 < 4096u) {
                  v1289 = v1578;
                  v1290 = v1571;
                  v1291 = v1566;
                  v1292 = v1567;
                  v1293 = v1568;
                  v1294 = v1569;
                  v1295 = v1570;
                } else {
                  return;
                }
              } else {
                break;
              }
            }
            // 1576
            v1582 = asuint(v1279);
            v1583 = asuint(v1282);
            v1584 = v1286;
            v1585 = v1287;
            v1586 = v1566;
            v1587 = v1567;
            v1588 = v1568;
            v1589 = v1569;
            v1590 = v1570;
          }
          // 1581
          P float v1592 = select(v1590 > 0.01f, 1.0f, 0.0f);
          v1598 = v1592 * v1588;
          v1599 = v1592 * v1587;
          v1600 = v1040;
          v1601 = v1582;
          v1602 = v1583;
          v1603 = v1584;
          v1604 = v1585;
          v1605 = v1592 * v1586;
          v1606 = v1589;
        }
        // 1597
        v1638 = asuint(v1598 * v879);
        v1639 = asuint(v1605 * v988);
        v1640 = v1599 * v818;
        v1641 = v892;
        v1642 = v893;
        v1643 = v879;
        v1644 = v988;
        v1645 = v998;
        v1646 = v997;
        v1647 = v1600;
        v1648 = v1601;
        v1649 = v1602;
        v1650 = v1603;
        v1651 = v1604;
        v1652 = v1606;
      }
      // 1637
      P bool v1653 = !v556;
      P bool v1654 = !v559;
      P bool v1655 = and(v724, v1654);
      [branch] if (v1655) {
        // 13322
        v13324 = v1638;
        v13325 = v1639;
        v13326 = v1640;
        v13327 = v541;
        v13328 = v542;
        v13329 = v543;
        v13330 = v1641;
      } else {
        P float v1754, v2808, v2809, v2810, v2811, v2812, v2813, v2814, v2945, v2946, v2947, v4314;
        P float v4315, v4316, v4317, v4318, v4319, v4320, v4321, v4322, v4323, v8073, v8074, v8075;
        P float v8203, v8204, v8205, v8206, v13266, v13267, v13268, v13269, v13270;
        P uint v1771, v1772, v1773, v1774, v1775, v13264, v13265, v1785, v1786, v1787;
        // 1656
        P float v1657 = v1642 - v310;
        P float v1658 = v1643 - v317;
        P float v1659 = v1641 - v315;
        P float v1663 = rsqrt(mad(v1659, v1659, mad(v1658, v1658, v1657 * v1657)));
        P float v1667 = min(mad(saturate(v552 * 4.0f), 0.2f, 0.05f), v552);
        P float v1670 = mad(v1667 * v1658, v1663, v648);
        P float v1672 = mad(v1667 * v1657, v1663, v649);
        P float v1673 = mad(v1667 * v1659, v1663, v646);
        P uint v1679 = ((v1648 & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
        P uint v1682 = ((asuint(v665) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
        P uint v1684 = v1682 & 0xffffffu;
        P uint v1686 = ((v1679 & 0xffffffu) * v1684) + (((v1647 & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
        P uint v1688 = v1686 & 0xffffffu;
        P uint v1690 = (v1688 * v1684) + v1679;
        P uint v1695 = (v1688 * (v1690 & 0xffffffu)) + v1682;
        P uint v1696 = (v1690 >> 12u) ^ v1690;
        P uint v1698 = (v1695 >> 12u) ^ v1695;
        P uint v1700 = v1698 & 0xffffffu;
        P uint v1703 = (((v1696 & 0xffffffu) * v1700) + ((v1686 >> 12u) ^ v1686)) & 0xffffffu;
        P uint v1706 = ((v1703 * v1700) + v1696) & 0xffffffu;
        P float v1711 = (5.9604645e-08f) * (float(((v1703 * v1706) + v1698) & 0xffffffu));
        P float v1713 = (5.9604645e-08f) * float(v1706);
        P float v1715 = (5.9604645e-08f) * float(v1703);
        P bool v1717 = and(v597, and(v596, v559));
        [branch] if (select(v724, select(v598, v1717, v559), v600)) {
          // 1752
          v1754 = 1.0f;
        } else {
          // 1720
          uint4 L1721 = b129[33u];
          uint4 L1724 = b129[34u];
          P float4 L1735 = H603.SampleLevel(s0, float2(mad(asfloat(L1721.x), v669, asfloat(L1724.x)), mad((-0.0f) - v670, asfloat(L1721.y), 1.0f - asfloat(L1724.y))), 0.0f);
          uint4 L1737 = b129[179u];
          P uint v1742 = asuint((1.0f / asfloat(L1737.x)) * 2.0f);
          P uint v1743 = v1742 & 0x7fffffffu;
          v1754 = saturate((asfloat(select(and(v1743 == 0x7f800000u, true), v1743, v1742))) * (asfloat(L1737.x) + (v653 - L1735.x)));
        }
        // 1753
        uint4 L1756 = t2.Load4(v21 + 1588u);
        uint L1762 = t2.Load(v21 + 1680u);
        v1771 = 0u;
        v1772 = 0u;
        v1773 = asuint(mad(asfloat(L1756.w), v1670, asfloat(L1756.x)));
        v1774 = asuint(mad(asfloat(L1762), v1673, asfloat(L1756.z)));
        v1775 = asuint(mad(asfloat(L1756.w), v1672, asfloat(L1756.y)));
        { float3 lp; v1772 = cacheLevel(v21, t2.Load(v21 + 1840u) - 1u, float3(v1670, v1672, v1673), lp); v1773 = asuint(lp.x); v1775 = asuint(lp.y); v1774 = asuint(lp.z); } v1785 = v1773 & 0x7fffffffu; v1786 = v1775 & 0x7fffffffu; v1787 = v1774 & 0x7fffffffu;
        // 1803
        uint2 L1814 = t2.Load2(v21 + 1420u);
        uint L1820 = t2.Load(v21 + 1840u);
        P float v1823 = float(L1814.x);
        P float v1824 = float(L1814.y);
        P uint v1827 = L1820 - 1u;
        P float v1828 = max(0.0f, mad(v1823, mad(asfloat(v1775), 0.5f, 0.5f), -0.5f));
        P float v1829 = max(0.0f, mad(v1823, mad(asfloat(v1773), 0.5f, 0.5f), -0.5f));
        P float v1831 = frac(v1828);
        P float v1833 = select(v1831 >= 1.0f, 0.99999994f, v1831);
        P float v1834 = floor(v1828);
        P float v1835 = max(0.0f, mad(v1824, mad(asfloat(v1774), 0.5f, 0.5f), -0.5f));
        P float v1836 = frac(v1829);
        P float v1838 = select(v1836 >= 1.0f, 0.99999994f, v1836);
        P float v1840 = floor(v1829);
        P float v1841 = frac(v1835);
        P float v1843 = select(v1841 >= 1.0f, 0.99999994f, v1841);
        P bool v1845 = and(v1713 < v1833, true);
        P float v1846 = floor(v1835);
        P bool v1847 = v1711 < v1843;
        P bool v1848 = and(v1715 < v1838, true);
        P uint v1851 = select(v1848, 1u, 0u);
        P bool v1852 = and(v1847, true);
        P float v1855 = (select(v1845, 1.0f, 0.0f) - v1833) * v1642;
        P uint v1856 = v1851 ^ 1u;
        P float v1858 = select(v1852, 1.0f, 0.0f) - v1843;
        P uint v1863 = select(and((mad(v1858, v1641, mad(select(v1848, 1.0f, 0.0f) - v1838, v1643, v1855))) < 0.0f, true), v1856, v1851);
        P uint v1867 = select(v1845, 1u, 0u);
        P uint v1869 = v1867 ^ 1u;
        P bool v1871 = and((mad(v1858, v1641, mad(float(v1863) - v1838, v1643, v1855))) < 0.0f, true);
        P uint v1872 = select(v1871, v1869, v1867);
        P uint v1873 = select(v1871, v1851, v1863);
        P bool v1881 = (mad(v1858, v1641, mad(float(v1873) - v1838, v1643, (float(v1872) - v1833) * v1642))) < 0.0f;
        P bool v1882 = and(v1881, true);
        P uint v1883 = select(v1882, v1867, v1872);
        P uint v1884 = select(v1882, v1851, v1873);
        P bool v1886 = select(v1881, select(v1847, false, true), v1852);
        P bool v1897 = (mad(select(v1886, 1.0f, 0.0f) - v1843, v1641, mad(float(v1884) - v1838, v1643, (float(v1883) - v1833) * v1642))) < 0.0f;
        P uint v1898 = select(v1852, 1u, 0u);
        P bool v1899 = and(v1897, true);
        P uint v1900 = select(v1899, v1869, v1883);
        P uint v1901 = select(v1899, v1856, v1884);
        P uint v1902 = select(v1899, v1898, select(v1886, 1u, 0u));
        P uint v1911 = v1898 ^ 1u;
        P bool v1914 = and((mad(float(v1902) - v1843, v1641, mad(float(v1901) - v1838, v1643, (float(v1900) - v1833) * v1642))) < 0.0f, true);
        P uint v1915 = select(v1914, v1867, v1900);
        P uint v1916 = select(v1914, v1856, v1901);
        P uint v1917 = select(v1914, v1911, v1902);
        P uint v1923 = uint(float(v1772));
        P bool v1931 = and((mad(float(v1917) - v1843, v1641, mad((float(asint(v1916))) - v1838, v1643, (float(v1915) - v1833) * v1642))) < 0.0f, true);
        P uint v1932 = select(v1931, v1911, v1917);
        P uint v1933 = select(v1931, v1869, v1915);
        P uint v1934 = select(v1931, v1851, v1916);
        P float v1935 = select(and(v1827 == v1923, true), max(max(asfloat(v1785), asfloat(v1786)), asfloat(v1787)), 0.0f);
        P uint v2988, v2989, v2990, v2991, v2992, v3002, v3003, v3004;
        P float v4032, v4033, v4034, v4035, v4036, v4037, v4038, v4172, v4173, v4174;
        // 2973
        P float v2977 = mad(0.25f, v317 - v1643, v648);
        P float v2978 = mad(0.25f, v310 - v1642, v649);
        P float v2979 = 0.0f - v1641;
        P float v2980 = mad(0.25f, v315 - v1641, v646);
        v2988 = 0u;
        v2989 = 0u;
        v2990 = asuint(mad(asfloat(L1756.w), v2977, asfloat(L1756.x)));
        v2991 = asuint(mad(asfloat(L1756.w), v2978, asfloat(L1756.y)));
        v2992 = asuint(mad(asfloat(L1762), v2980, asfloat(L1756.z)));
        { float3 lp; v2989 = cacheLevel(v21, v1827, float3(v2977, v2978, v2980), lp); v2990 = asuint(lp.x); v2991 = asuint(lp.y); v2992 = asuint(lp.z); } v3002 = v2990 & 0x7fffffffu; v3003 = v2991 & 0x7fffffffu; v3004 = v2992 & 0x7fffffffu;
        // 3010
        P uint v3014 = select(v647, 8190u, v554);
        P uint v3016 = uint(float(v2989));
        P float v3026 = max(0.0f, mad(v1823, mad(asfloat(v2990), 0.5f, 0.5f), -0.5f));
        P float v3027 = max(0.0f, mad(v1823, mad(asfloat(v2991), 0.5f, 0.5f), -0.5f));
        P float v3028 = max(0.0f, mad(v1824, mad(asfloat(v2992), 0.5f, 0.5f), -0.5f));
        P float v3030 = floor(v3026);
        P float v3031 = frac(v3026);
        P float v3033 = select(v3031 >= 1.0f, 0.99999994f, v3031);
        P float v3034 = floor(v3027);
        P float v3035 = frac(v3027);
        P float v3037 = select(v3035 >= 1.0f, 0.99999994f, v3035);
        P float v3038 = floor(v3028);
        P float v3039 = frac(v3028);
        P float v3041 = select(v3039 >= 1.0f, 0.99999994f, v3039);
        P bool v3044 = v1711 < v3041;
        P bool v3045 = and(v1715 < v3033, true);
        P uint v3046 = select(v3045, 1u, 0u);
        P bool v3047 = and(v1713 < v3037, true);
        P uint v3048 = select(v3047, 1u, 0u);
        P bool v3049 = and(v3044, true);
        P uint v3052 = select(v3049, 1u, 0u);
        P float v3054 = select(v3047, 1.0f, 0.0f) - v3037;
        P float v3056 = select(v3049, 1.0f, 0.0f) - v3041;
        P float v3058 = (-0.0f) - v1642;
        P uint v3063 = v3046 ^ 1u;
        P uint v3065 = select(and((mad(v3056, v2979, mad(v3054, v3058, (-0.0f) - ((select(v3045, 1.0f, 0.0f) - v3033) * v1643)))) < 0.0f, true), v3063, v3046);
        P uint v3073 = v3048 ^ 1u;
        P bool v3074 = and((mad(v3056, v2979, mad(v3054, v3058, (-0.0f) - ((float(v3065) - v3033) * v1643)))) < 0.0f, true);
        P uint v3075 = select(v3074, v3046, v3065);
        P uint v3076 = select(v3074, v3073, v3048);
        P bool v3085 = (mad(v3056, v2979, mad(float(v3076) - v3037, v3058, (-0.0f) - ((float(v3075) - v3033) * v1643)))) < 0.0f;
        P bool v3086 = and(v3085, true);
        P uint v3087 = select(v3086, v3046, v3075);
        P uint v3088 = select(v3086, v3048, v3076);
        P bool v3090 = select(v3085, select(v3044, false, true), v3049);
        P float v3101 = mad(select(v3090, 1.0f, 0.0f) - v3041, v2979, mad(float(v3088) - v3037, v3058, (-0.0f) - ((float(v3087) - v3033) * v1643)));
        P bool v3103 = and(v3101 < 0.0f, true);
        P uint v3104 = select(v3103, v3063, v3087);
        P uint v3105 = select(v3103, v3073, v3088);
        P uint v3106 = select(v3103, v3052, select(v3090, 1u, 0u));
        P uint v3107 = v3052 ^ 1u;
        P bool v3119 = and((mad(float(v3106) - v3041, v2979, mad(float(v3105) - v3037, v3058, (-0.0f) - ((float(v3104) - v3033) * v1643)))) < 0.0f, true);
        P uint v3120 = select(v3119, v3063, v3104);
        P uint v3121 = select(v3119, v3048, v3105);
        P uint v3122 = select(v3119, v3107, v3106);
        P bool v3133 = (mad(float(v3122) - v3041, v2979, mad(float(v3121) - v3037, v3058, (-0.0f) - (((float(asint(v3120))) - v3033) * v1643)))) < 0.0f;
        P bool v3134 = and(v3133, true);
        P uint v3135 = select(v3134, v3046, v3120);
        P uint v3136 = select(v3134, v3073, v3121);
        P uint v3137 = select(v3134, v3107, v3122);
        P float v3138 = select(and(v1827 == v3016, true), max(max(asfloat(v3002), asfloat(v3003)), asfloat(v3004)), 0.0f);
        bool wantB = v1935 < 1.0f, wantC = and(and((L667.y & 4u) != 0u, v1646 != 0u), and(asfloat(t2.Load(v21 + 2012u)) < asfloat(v1649), v3138 < 1.0f));
        v2808 = 0.0f; v2809 = 0.0f; v2810 = 0.0f; v2811 = 0.0f; v2812 = 0.0f; v2813 = 0.0f; v2814 = 0.0f;
        v4032 = 0.0f; v4033 = 0.0f; v4034 = 0.0f; v4035 = 0.0f; v4036 = 0.0f; v4037 = 0.0f; v4038 = 0.0f;
        [branch] if (or(wantB, wantC)) {
          uint atB = v21 + (v1923 << 4u), atC = v21 + (v3016 << 4u);
          Grid gb, gc;
          gb.n = L1814; gb.first = ((L1814.x * L1814.x) * L1814.y) * v1923; gb.at = uint3(asuint(int(v1840)), asuint(int(v1834)), asuint(int(v1846)));
          gc.n = L1814; gc.first = ((L1814.x * L1814.x) * L1814.y) * v3016; gc.at = uint3(asuint(int(v3030)), asuint(int(v3034)), asuint(int(v3038)));
          gb.a = asfloat(t2.Load4(atB + 1428u)); gb.b = asfloat(t2.Load(atB + 1520u)); gc.a = asfloat(t2.Load4(atC + 1428u)); gc.b = asfloat(t2.Load(atC + 1520u));
          Eight eb = cacheEight(gb), ec = cacheEight(gc);
          Around ab = cacheAround(gb), ac = cacheAround(gc);
          uint ownB = ((v1934 << 2u) | (v1933 << 1u)) | v1932, ownC = ((v3135 << 2u) | (v3136 << 1u)) | v3137;
          uint pickB = select(ownB == 7u, 6u, 7u), pickC = select(ownC == 7u, 6u, 7u), eB = 0u, eC = 0u;
          float wB = 0.0f, wC = 0.0f;
          float3 pB = float3(v1670, v1672, v1673), n = float3(v1643, v1642, v1641), pC = float3(v2977, v2978, v2980), eye = float3(v648, v649, v646);
          float most = 3.4641016f * gb.a.w; most = select(most == 0.0f, 0.0f, most * (1.0f / v1823));
          uint mayB = select(wantB, cacheMay(eb, ab, pB, n, v554), 0u), mayC = select(wantC, cacheMay(ec, ac, eye, -n, v3014), 0u);
          uint kB = select(((mayB >> ownB) & 1u) != 0u, ownB, firstbitlow(mayB)), kC = select(((mayC >> ownC) & 1u) != 0u, ownC, firstbitlow(mayC));  // -1: none
          [loop] for (uint i = 0u; i < 8u && (mayB | mayC) != 0u; i++) {
            uint fB = cacheOne(eb, kB & 7u), fC = cacheOne(ec, kC & 7u);
            float3 b = cachePlace(ab, kB) - pB, at = cachePlace(ac, kC), d = at - pC, c = at - eye;
            float b2 = mad(b.z, b.z, mad(b.x, b.x, b.y * b.y)), r = rsqrt(b2), d2 = mad(d.z, d.z, mad(d.x, d.x, d.y * d.y)), q = rsqrt(max(mad(c.z, c.z, mad(c.x, c.x, c.y * c.y)), 1.1754944e-38f));
            Depths dB = cacheDepths(fB, b, r, probeTexel), dC = cacheDepths(fC, d, rsqrt(d2), probeTexel);
            float tB = cacheSharp(cacheSees(dB, b2, most) * max(0.0f, mad(select(b.z == 0.0f, 0.0f, b.z * r), n.z, mad(select(b.x == 0.0f, 0.0f, r * b.x), n.x, select(b.y == 0.0f, 0.0f, r * b.y) * n.y))));
            float tC = cacheSharp((max(0.001f, cacheLit(dC, d2)) * (max(0.0f, mad(q * c.z, v2979, mad((-0.0f) - v1643, q * c.x, v3058 * (q * c.y)))))));
            bool hitB = and(mayB != 0u, tB >= 0.01f), hitC = and(mayC != 0u, tC >= 0.01f);
            wB = select(hitB, tB, wB); eB = select(hitB, fB, eB); pickB = select(hitB, kB, pickB);
            wC = select(hitC, tC, wC); eC = select(hitC, fC, eC); pickC = select(hitC, kC, pickC);
            mayB = select(hitB, 0u, mayB & ~(1u << (kB & 7u))); mayC = select(hitC, 0u, mayC & ~(1u << (kC & 7u)));
            kB = firstbitlow(mayB); kC = firstbitlow(mayC);
          }
          float thereB = t11.Load(cacheRow(gb, pickB)).x, thereC = t11.Load(cacheRow(gc, pickC)).x;
          Terms k; k.x = 1.0233277f * n.x; k.y = 1.0233277f * n.y; k.z = 1.0233277f * n.z;
          float z = 0.8580852f * n.x; k.zx = z * n.z; k.yx = z * n.y; k.xz = (0.8580852f * n.y) * n.z;
          k.xz2 = 0.4290426f * (mad(n.x, n.x, (-0.0f) - (n.y * n.y))); k.zz = mad(n.z * n.z, 0.7431249f, -0.24770829f);
          Terms m; m.x = (-1.0233277f) * v1643; m.y = (-1.0233277f) * v1642; m.z = (-1.0233277f) * v1641;
          m.zx = ((-0.8580852f) * v1643) * v2979; m.yx = (0.8580852f * v1643) * v1642; m.xz = ((-0.8580852f) * v1642) * v2979;
          m.xz2 = 0.4290426f * (mad(v1643, v1643, (-0.0f) - (v1642 * v1642))); m.zz = 0.7853982f * (mad((-0.946176f) * v1641, v2979, -0.315392f));
          SH hB = cacheFetch(eB, (L18.x >> 20u) & 12u), hC = cacheFetch(eC, (L18.x >> 20u) & 12u);
          float3 cB = cacheLight(hB, k, lift), cC = cacheLight(hC, m, lift);
          bool litB = wB > 0.01f, litC = wC > 0.01f;
          v2811 = select(and(wantB, thereB > 0.0f), 1.0f, 0.0f); v4033 = select(and(wantC, thereC > 0.0f), 1.0f, 0.0f);
          v2808 = select(litB, 1.0f, 0.0f); v2810 = select(litB, cB.x, 0.0f); v2812 = select(litB, cB.y, 0.0f); v2813 = select(litB, cB.z, 0.0f);
          v2809 = select(and(litB, thereB < 1.0f), 1.0f, 0.0f); v2814 = v2809 * v2811;
          v4032 = select(litC, 1.0f, 0.0f); v4038 = select(litC, cC.x, 0.0f); v4037 = select(litC, cC.y, 0.0f); v4036 = select(litC, cC.z, 0.0f);
          v4034 = select(and(litC, thereC < 1.0f), 1.0f, 0.0f); v4035 = v4034 * v4033;
        }
        // 2807
        P float v2816 = v2810 * v2810;
        P float v2817 = v2812 * v2812;
        P float v2818 = v2813 * v2813;
        P bool v2822 = and(v2809 == 0.0f, true);
        P float v2828 = saturate(19.999996f * ((-0.95f) + v1935));
        P bool v2831 = v1754 == 0.0f;
        P float v2833 = select(and(v1935 > 1.0f, v2822), (v1754 * select(v556, 1.0f, 0.0f)) * v2828, select(v2822, 0.0f, select(and(v2808 == 0.0f, true), v2811, v2814)));
        P bool c2807 = or(!(v2828 > 0.0f), or(v724, or(v599, v557)));
        bool f23_ = c2807;
        P float v2839 = 1.0233277f * v1641;
        uint L2843 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
        uint3 L2846 = t2.Load3(v21 + 1996u);
        P float v2850 = mad(asfloat(L2846.z), v1670, asfloat(L2846.x));
        P float v2851 = mad(asfloat(L2846.z), v1672, asfloat(L2846.y));
        P float4 L2852 = t15.SampleLevel(s2, float3(v2850, v2851, 0.0f), 0.0f);
        P float4 L2857 = t15.SampleLevel(s2, float3(v2850, v2851, 1.0f), 0.0f);
        P float4 L2862 = t15.SampleLevel(s2, float3(v2850, v2851, 2.0f), 0.0f);
        P float4 L2867 = t15.SampleLevel(s2, float3(v2850, v2851, 3.0f), 0.0f);
        P float4 L2872 = t15.SampleLevel(s2, float3(v2850, v2851, 4.0f), 0.0f);
        P float4 L2877 = t15.SampleLevel(s2, float3(v2850, v2851, 5.0f), 0.0f);
        P float4 L2882 = t15.SampleLevel(s2, float3(v2850, v2851, 6.0f), 0.0f);
        P float v2886 = 1.0233277f * v1643;
        P float v2887 = 1.0233277f * v1642;
        P float v2895 = 0.8580852f * v1643;
        P float v2901 = v2895 * v1641;
        P float v2906 = 0.4290426f * (mad(v1643, v1643, (-0.0f) - (v1642 * v1642)));
        P float v2910 = (0.8580852f * v1642) * v1641;
        P float v2911 = v2895 * v1642;
        P float v2912 = mad(L2867.w, v2906, mad(L2867.x, v2901, mad(L2862.x, v2839, mad(L2857.x, v2887, mad(0.88622755f, L2852.x, L2852.w * v2886)))));
        P float v2914 = mad(L2872.y, v2910, mad(L2867.y, v2901, mad(L2862.y, v2839, mad(L2857.w, v2886, mad(L2857.y, v2887, 0.88622755f * L2852.y)))));
        P float v2915 = mad(L2872.z, v2910, mad(L2867.z, v2901, mad(L2862.w, v2886, mad(L2862.z, v2839, mad(L2857.z, v2887, 0.88622755f * L2852.z)))));
        P float v2917 = mad(v1641 * v1641, 0.7431249f, -0.24770829f);
        P float v2930 = v1754 * (1.0f - v560);
        P float v2935 = mad(v2930, max(0.0f, asfloat(L2843) * (mad(L2882.x, v2917, mad(L2877.x, v2911, mad(L2872.x, v2910, v2912))))), (-0.0f) - v2816);
        P float v2937 = mad(v2930, max(0.0f, asfloat(L2843) * (mad(L2882.y, v2917, mad(L2877.y, v2911, mad(L2872.w, v2906, v2914))))), (-0.0f) - v2817);
        P float v2939 = mad(v2930, max(0.0f, asfloat(L2843) * (mad(L2882.z, v2917, mad(L2877.w, v2906, mad(L2877.z, v2911, v2915))))), (-0.0f) - v2818);
        v2945 = select(f23_, v2818, mad(v2939, v2828, v2818));
        v2946 = select(f23_, v2816, mad(v2935, v2828, v2816));
        v2947 = select(f23_, v2817, mad(v2937, v2828, v2817));
        // 2944
        P float v2948 = 0.31830987f * v2946;
        P float v2949 = 0.31830987f * v2947;
        P float v2950 = 0.31830987f * v2945;
        [branch] if ((L667.y & 4u) == 0u) {
          // 4312
          v4314 = 0.0f;
          v4315 = 0.0f;
          v4316 = 0.0f;
          v4317 = 0.0f;
          v4318 = 1.0f;
          v4319 = 0.0f;
          v4320 = 0.0f;
          v4321 = 1.0f;
          v4322 = 1.0f;
          v4323 = 0.0f;
        } else {
          P float v4206, v4207, v4208, v4209;
          // 2953
          P float4 L2955 = t40.SampleLevel(s1, float2(asfloat(v1652), 0.5f), 0.0f);
          P float v2960 = L2955.z * v2948;
          P float v2961 = L2955.z * v2949;
          P float v2962 = L2955.z * v2950;
          P float v2963 = 0.04f * (L2955.y - L2955.x);
          [branch] if (!(v1646 != 0u)) {
            // 4204
            v4206 = v2962;
            v4207 = v2961;
            v4208 = v2960;
            v4209 = 0.0f;
          } else {
            // 2966
            uint L2968 = t2.Load(v21 + 2012u);
            P bool c2966 = !(asfloat(L2968) < asfloat(v1649));
            [branch] if (c2966) {
              // 4203
              v4206 = v2962;
              v4207 = v2961;
              v4208 = v2960;
              v4209 = 0.0f;
            } else {
              // 4031
              P float v4040 = v4038 * v4038;
              P float v4041 = v4037 * v4037;
              P float v4042 = v4036 * v4036;
              P bool v4046 = and(v4034 == 0.0f, true);
              P float v4053 = saturate(19.999996f * ((-0.95f) + v3138));
              P float v4057 = select(and(v3138 > 1.0f, v4046), (v1754 * select(v3014 != 8189u, 1.0f, 0.0f)) * v4053, select(v4046, 0.0f, select(and(v4032 == 0.0f, true), v4033, v4035)));
              P bool c4031 = or(!(v4053 > 0.0f), or(v3014 != 0u, or(v724, or(v599, v559))));
              [branch] if (c4031) {
                // 4170
                v4172 = v4042;
                v4173 = v4041;
                v4174 = v4040;
              } else {
                // 4064
                P float v4065 = (-1.0233277f) * v1642;
                P float v4066 = (-1.0233277f) * v1641;
                uint L4070 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                uint3 L4073 = t2.Load3(v21 + 1996u);
                P float v4077 = mad(asfloat(L4073.z), v648, asfloat(L4073.x));
                P float v4078 = mad(asfloat(L4073.z), v649, asfloat(L4073.y));
                P float4 L4079 = t15.SampleLevel(s2, float3(v4077, v4078, 0.0f), 0.0f);
                P float4 L4084 = t15.SampleLevel(s2, float3(v4077, v4078, 1.0f), 0.0f);
                P float4 L4089 = t15.SampleLevel(s2, float3(v4077, v4078, 2.0f), 0.0f);
                P float4 L4094 = t15.SampleLevel(s2, float3(v4077, v4078, 3.0f), 0.0f);
                P float4 L4099 = t15.SampleLevel(s2, float3(v4077, v4078, 4.0f), 0.0f);
                P float4 L4104 = t15.SampleLevel(s2, float3(v4077, v4078, 5.0f), 0.0f);
                P float4 L4109 = t15.SampleLevel(s2, float3(v4077, v4078, 6.0f), 0.0f);
                P float v4113 = (-1.0233277f) * v1643;
                P float v4127 = ((-0.8580852f) * v1643) * v2979;
                P float v4132 = 0.4290426f * (mad(v1643, v1643, (-0.0f) - (v1642 * v1642)));
                P float v4136 = ((-0.8580852f) * v1642) * v2979;
                P float v4138 = mad(L4094.w, v4132, mad(L4094.x, v4127, mad(L4089.x, v4066, mad(L4084.x, v4065, mad(0.88622755f, L4079.x, L4079.w * v4113)))));
                P float v4139 = mad(L4099.y, v4136, mad(L4094.y, v4127, mad(L4089.y, v4066, mad(L4084.w, v4113, mad(L4084.y, v4065, 0.88622755f * L4079.y)))));
                P float v4140 = (0.8580852f * v1643) * v1642;
                P float v4141 = mad(L4099.z, v4136, mad(L4094.z, v4127, mad(L4089.w, v4113, mad(L4089.z, v4066, mad(L4084.z, v4065, 0.88622755f * L4079.z)))));
                P float v4150 = 0.7853982f * (mad((-0.946176f) * v1641, v2979, -0.315392f));
                P float v4157 = select(v2831, 0.0f, v1754);
                P float v4162 = mad(v4157, max(0.0f, asfloat(L4070) * (mad(L4109.x, v4150, mad(L4104.x, v4140, mad(L4099.x, v4136, v4138))))), (-0.0f) - v4040);
                P float v4164 = mad(v4157, max(0.0f, asfloat(L4070) * (mad(L4109.y, v4150, mad(L4104.y, v4140, mad(L4099.w, v4132, v4139))))), (-0.0f) - v4041);
                P float v4166 = mad(v4157, max(0.0f, asfloat(L4070) * (mad(L4109.z, v4150, mad(L4104.w, v4132, mad(L4104.z, v4140, v4141))))), (-0.0f) - v4042);
                v4172 = mad(v4166, v4053, v4042);
                v4173 = mad(v4164, v4053, v4041);
                v4174 = mad(v4162, v4053, v4040);
              }
              // 4171
              P float v4175 = 0.07599088f * v1644;
              v4206 = mad(v4175, v4172, v2962);
              v4207 = mad(v4175, v4173, v2961);
              v4208 = mad(v4175, v4174, v2960);
              v4209 = v4057;
            }
          }
          // 4205
          P uint v4213 = L18.x & 12u;
          uint2 L4215 = t129r.Load2(v4213 + 1772u);
          uint L4219 = t129r.Load(v4213 + 1744u);
          uint3 L4222 = t129r.Load3(v4213 + 1756u);
          uint L4227 = t2.Load(v21 + 1768u);
          uint3 L4230 = t2.Load3(v21 + 1944u);
          P float v4236 = mad(asfloat(L4222.y), v669, asfloat(L4215.x));
          P float v4238 = mad(asfloat(L4222.z), v670, asfloat(L4215.y));
          P uint v4240 = asuint(1.0f / asfloat(L4230.z));
          P float4 L4243 = t33.SampleLevel(s2, float2(v4236, v4238), 0.0f);
          P float4 L4245 = t42.SampleLevel(s2, float2(v4236, v4238), 0.0f);
          uint4 L4248 = t2.Load4(v21 + 1960u);
          uint4 L4254 = t2.Load4(v21 + 1976u);
          P uint v4260 = v4240 & 0x7fffffffu;
          P float v4262 = (1.0f - v560) - (saturate(mad(asfloat(L4230.x), sqrt(mad(v646, v646, mad(v648, v648, v649 * v649))), asfloat(L4230.y))));
          P float v4265 = max(0.0f, v4262);
          P float v4268 = mad(asfloat(L4248.w) - asfloat(L4248.x), v4265, asfloat(L4248.x));
          P float v4275 = mad(asfloat(L4254.x) - asfloat(L4248.y), v4265, asfloat(L4248.y));
          P float v4276 = mad(asfloat(L4254.y) - asfloat(L4248.z), v4265, asfloat(L4248.z));
          P float v4278 = mad((-0.0f) - asfloat(L4230.z), L4245.x, (mad((-0.0f) - (asfloat(L4222.x) - asfloat(L4219)), L4243.x, v653 - asfloat(L4219))) - asfloat(L4254.w));
          P float v4286 = saturate(select(v4278 == 0.0f, 0.0f, (asfloat(select(and(v4260 == 0x7f800000u, true), v4260, v4240))) * v4278));
          P float v4289 = saturate(L4245.x * asfloat(L4254.z));
          P float v4293 = 1.0f - v2963;
          P float v4302 = asfloat(L4227) * (mad(mad(1.0f - v4268, v4286, (-1.0f) + v4268), v4289, 1.0f));
          P float v4303 = asfloat(L4227) * (mad(mad(1.0f - v4275, v4286, (-1.0f) + v4275), v4289, 1.0f));
          P float v4304 = asfloat(L4227) * (mad(mad(1.0f - v4276, v4286, (-1.0f) + v4276), v4289, 1.0f));
          v4314 = (v2950 * v2963) * v4304;
          v4315 = (v2948 * v2963) * v4302;
          v4316 = (v2949 * v2963) * v4303;
          v4317 = (v4206 * v4293) * v4304;
          v4318 = v4304;
          v4319 = (v4207 * v4293) * v4303;
          v4320 = (v4208 * v4293) * v4302;
          v4321 = v4303;
          v4322 = v4302;
          v4323 = v4209;
        }
        // 4313
        [branch] if ((L667.y & 1u) == 0u) {
          // 8071
          v8073 = v4317;
          v8074 = v4319;
          v8075 = v4320;
        } else {
          P uint v4395, v4415, v4416, v5163, v5164, v5165, v5166, v5167, v5168, v5199, v5200, v5201;
          P uint v5202, v5203, v5204, v5250, v5251, v5252, v5253, v5254, v5255, v5306, v5330, v5331;
          P uint v5332, v5333;
          P float v5022, v5023, v5024, v5025, v5473, v5474, v5475, v7632, v7633, v7634;
          // 4326
          uint3 L4328 = t2.Load3(v21 + 1756u);
          uint3 L4333 = t2.Load3(v21 + 1784u);
          P float v4337 = v648 - asfloat(L4328.x);
          P float v4339 = v649 - asfloat(L4328.y);
          P float v4341 = v646 - asfloat(L4328.z);
          P float v4350 = max(max(asfloat(asuint(v4337) & 0x7fffffffu), asfloat(asuint(v4339) & 0x7fffffffu)), asfloat(asuint(v4341) & 0x7fffffffu));
          P uint v4354 = uint(log2(asfloat(L4333.z) * v4350));
          P bool v4357 = v4354 > 5u;
          P float v4359 = (0.03125f * asfloat(L4333.x)) * (float(1u << (v4354 & 31u)));
          bool f24_ = !(v4354 < 6u);
          P float v4363 = 1.0f / v4359;
          uint L4377 = t2.Load(v21 + 1772u);
          P float v4380 = float(asint(L4377));
          P uint v4390 = (((L4377 * v4354) + (uint(v4380 * (mad(select(v4337 == 0.0f, 0.0f, v4337 * v4363), 0.5f, 0.5f))))) * L4377) + (uint(v4380 * (mad(select(v4339 == 0.0f, 0.0f, v4339 * v4363), 0.5f, 0.5f))));
          v4395 = select(f24_, 0xffffffffu, (v4390 * L4377) + (uint(v4380 * (mad(select(v4341 == 0.0f, 0.0f, v4341 * v4363), 0.5f, 0.5f)))));
          // 4394
          bool f25_ = !(v4395 != 0xffffffffu);
          P float4 L4401 = t13.Load(min(v4395 << 3u, 0x7ffffffu));
          v4415 = select(f25_, uint(1u), select(or(((asuint(L4401.x) >> 7u) & 1u) == 1u, v1654), 1u, 0u));
          v4416 = select(f25_, uint(0u), select(and((asuint(L4401.x) & 0xffffff7fu) != 0u, true), 1u, 0u));
          // 4414
          P bool v4417 = v4415 != 0u;
          [branch] if (!v4417) {
            // 5020
            v5022 = 1.0f;
            v5023 = 1.0f;
            v5024 = 1.0f;
            v5025 = 1.0f;
          } else {
            P uint v4439;
            P float v4510, v4511, v4512, v4513, v4993, v4994, v4995, v4996;
            // 4419
            P bool v4422 = !(asfloat(v1649) > 0.0f);
            bool f26_ = v4422;
            uint3 L4427 = t131r.Load3(((L18.x >> 4u) & 12u) + 272u);
            P uint v4436 = select(and((mad(asfloat(L4427.z), v1641, mad(asfloat(L4427.x), v1643, asfloat(L4427.y) * v1642))) > 0.0f, true), 0xffffffffu, 0u);
            v4439 = select(f26_, uint(0u), v4436);
            // 4438
            P bool v4441 = and(v4439 == 0xffffffffu, true);
            P float v4442 = select(v4441, v4323, v2833);
            uint4 L4443 = b130[33u];
            uint4 L4448 = b130[34u];
            uint4 L4453 = b130[35u];
            uint2 L4465 = t2.Load2(v21 + 580u);
            P float v4481 = asfloat(L4443.w) + (mad(asfloat(L4443.z), v646, mad(asfloat(L4443.y), v649, asfloat(L4443.x) * v648)));
            P float v4483 = asfloat(L4448.w) + (mad(asfloat(L4448.z), v646, mad(asfloat(L4448.y), v649, asfloat(L4448.x) * v648)));
            P float v4485 = asfloat(L4453.w) + (mad(asfloat(L4453.z), v646, mad(asfloat(L4453.y), v649, asfloat(L4453.x) * v648)));
            P float v4486 = mad(v4481, 2.0f, -1.0f);
            P float v4488 = mad(v4483, 2.0f, -1.0f);
            P uint v4494 = asuint(v4486) & 0x7fffffffu;
            P uint v4495 = asuint(v4488) & 0x7fffffffu;
            P bool c4438 = or(abs(v4488) > 1.0f, abs(v4486) > 1.0f);
            bool f27_ = c4438;
            P float4 L4498 = t18.SampleLevel(s2, float2(v4481, v4483), 1.0f);
            v4510 = select(f27_, float(1.0f), saturate((1e+01f) * ((-0.9f) + (max(asfloat(v4494), asfloat(v4495))))));
            v4511 = select(f27_, float(0.0f), L4498.x);
            v4512 = select(f27_, float(0.0f), L4498.y);
            v4513 = select(f27_, float(0.0f), L4498.z);
            // 4509
            uint4 L4520 = b130[3u];
            P float v4523 = saturate((exp2((-1.442695f) * (min(v4513, max(0.0f, mad(v4512, v4485, (-0.0f) - v4511)))))) + asfloat(L4465.y));
            P float v4525 = mad(asfloat(L4465.x) - v4523, v4510, v4523);
            [branch] if (L4520.w == 0u) {
              // 4990
            } else {
              // 4527
              P uint v4528 = L18.x & 12u;
              uint L4530 = t129r.Load(v4528 + 1804u);
              [branch] if (select(((L667.y >> 28u) & 1u) == 1u, true, and((L4530 & 32u) == 0u, true))) {
                // 4989
              } else {
                P uint v4615, v4616, v4705, v4822, v4902, v4903;
                P float v4948, v4949, v4950, v4963, v4988;
                // 4540
                P float v4548 = sqrt(mad(v646, v646, mad(v648, v648, v649 * v649)));
                uint4 L4552 = b130[23u];
                uint3 L4557 = t131r.Load3(((L18.x >> 4u) & 12u) + 272u);
                P float v4564 = asfloat(L42.w) * saturate(0.25f * v4548);
                P bool v4565 = and(v554 == 8189u, true);
                P float v4570 = mad((-0.0f) - asfloat(L4557.z), v4564, mad(v4564, select(v4441, (-0.0f) - v1641, v1641), v646));
                P float v4572 = mad((-0.0f) - asfloat(L4557.y), v4564, mad(v4564, select(v4441, (-0.0f) - v1642, v1642), v649));
                P float v4574 = mad((-0.0f) - asfloat(L4557.x), v4564, mad(v4564, select(v4441, (-0.0f) - v1643, v1643), v648));
                P float v4576 = asfloat(L4552.z) * 0.5f;
                [branch] if (v4422) {
                  // 4613
                  v4615 = 0u;
                  v4616 = 0u;
                } else {
                  // 4577
                  uint L4581 = t133r.Load(((L18.x >> 8u) & 12u) + 12u);
                  uint L4590 = t252r.Load(((L4.x + 192u) >> 5u) << 2u);
                  P bool v4594 = (L4590 >> 31u) != 0u;
                  ByteAddressBuffer H4599 = ResourceDescriptorHeap[select(v4594, 0x9423fu, L4590 & 0xfffffffu)];
                  uint L4605 = H4599.Load(min((((L4581 >> 16u) << 5u) | 24u) + (select(v4594, L4590 << 4u, (L4590 >> 26u) & 12u)), 0x7fffffc0u));
                  v4615 = select((L4605 & 0x300000u) == 0x200000u, 1u, 0u);
                  v4616 = (L4605 >> 20u) & 1u;
                }
                // 4614
                P bool v4617 = v4616 != 0u;
                P float v4618 = 0.5f - v4576;
                uint4 L4619 = b130[0u];
                uint4 L4623 = b130[1u];
                uint4 L4627 = b130[2u];
                uint4 L4631 = b130[9u];
                uint4 L4635 = b130[10u];
                uint4 L4639 = b130[11u];
                uint4 L4643 = b130[12u];
                uint4 L4647 = b130[13u];
                uint4 L4651 = b130[14u];
                uint4 L4655 = b130[15u];
                uint4 L4659 = b130[16u];
                P float v4676 = mad(asfloat(L4627.x), v4570, mad(asfloat(L4623.x), v4572, asfloat(L4619.x) * v4574));
                P float v4678 = mad(asfloat(L4627.y), v4570, mad(asfloat(L4623.y), v4572, asfloat(L4619.y) * v4574));
                P float v4680 = mad(asfloat(L4627.z), v4570, mad(asfloat(L4623.z), v4572, asfloat(L4619.z) * v4574));
                P float v4683 = mad(asfloat(L4631.x), v4676, asfloat(L4647.x));
                P float v4686 = mad(asfloat(L4631.y), v4678, asfloat(L4647.y));
                P bool v4687 = v4615 != 0u;
                P float v4690 = mad(asfloat(L4631.z), v4680, asfloat(L4647.z));
                P float v4693 = max(abs(v4683), abs(v4686));
                bool f28_ = !(v4693 < v4618);
                uint L4698 = t129r.Load(v4528 + 1324u);
                v4705 = select(f28_, uint(8u), select(L4698 == 0x3f800000u, 9u, 8u));
                // 4704
                P float v4709 = mad(asfloat(L4635.x), v4676, asfloat(L4651.x));
                P float v4712 = mad(asfloat(L4635.y), v4678, asfloat(L4651.y));
                uint4 L4713 = b130[40u];
                P float v4720 = mad(asfloat(L4639.x), v4676, asfloat(L4655.x));
                P float v4723 = mad(asfloat(L4639.y), v4678, asfloat(L4655.y));
                P float v4726 = mad(asfloat(L4643.y), v4678, asfloat(L4659.y));
                P float v4729 = max(abs(v4709), abs(v4712));
                P float v4732 = mad(asfloat(L4635.z), v4680, asfloat(L4651.z));
                P float v4735 = mad(asfloat(L4639.z), v4680, asfloat(L4655.z));
                P uint v4738 = select(and(v4729 < v4618, true), v4705 | 2u, v4705);
                P float v4741 = mad(asfloat(L4643.x), v4676, asfloat(L4659.x));
                P float v4744 = max(abs(v4720), abs(v4723));
                P float v4750 = mad(asfloat(L4643.z), v4680, asfloat(L4659.z));
                P float v4753 = max(abs(v4741), abs(v4726));
                P uint v4755 = select(and(v4744 < v4618, true), v4738 | 4u, v4738);
                [branch] if (L4713.w == 0u) {
                  // 4820
                  v4822 = v4755;
                } else {
                  P uint v4816;
                  // 4756
                  uint4 L4757 = b130[37u];
                  uint4 L4762 = b130[38u];
                  uint4 L4767 = b130[39u];
                  P float v4793 = asfloat(L4713.z) + (mad(asfloat(L4767.z), v4570, mad(asfloat(L4762.z), v4572, asfloat(L4757.z) * v4574)));
                  P float v4795 = asfloat(L4713.w) + (mad(asfloat(L4767.w), v4570, mad(asfloat(L4762.w), v4572, asfloat(L4757.w) * v4574)));
                  P bool v4797 = (abs(asfloat(L4713.x) + (mad(asfloat(L4767.x), v4570, mad(asfloat(L4762.x), v4572, asfloat(L4757.x) * v4574))))) < v4795;
                  bool f29_ = !v4797;
                  P bool v4810 = (abs(asfloat(L4713.y) + (mad(asfloat(L4767.y), v4570, mad(asfloat(L4762.y), v4572, asfloat(L4757.y) * v4574))))) < v4795;
                  v4816 = select(f29_, uint(0u), select(and(v4810, and(v4793 >= 0.0f, true)), 0xffffffffu, 0u));
                  // 4815
                  v4822 = select(and(v4816 == 0xffffffffu, true), v4755, 8u);
                }
                // 4821
                P uint v4823 = firstbitlow(v4822);
                P bool v4826 = v4823 == 3u;
                P bool v4827 = v4823 == 0u;
                P bool v4828 = and(v4823 == 1u, true);
                P float v4831 = float(asint(v4823));
                P bool v4835 = and(v4823 == 2u, true);
                P bool v4840 = and(v4826, true);
                P float v4843 = select(v4840, v4750, select(v4835, v4735, select(v4828, v4732, v4690)));
                P float v4844 = (0.5f + v4831) + (select(v4840, v4726, select(v4835, v4723, select(v4828, v4712, v4686))));
                P float v4845 = 0.5f + (select(v4840, v4741, select(v4835, v4720, select(v4828, v4709, v4683))));
                P float v4846 = 0.25f * v4844;
                P bool v4848 = and(v4831 == (asfloat(L4520.w) + (-1.0f)), true);
                P bool v4854 = and((select(v4848, select(v4840, v4753, select(v4835, v4744, select(v4828, v4729, v4693))), v4844)) > 0.5f, v4848);
                P float v4857 = mad(asfloat(L4557.z), v1641, mad(asfloat(L4557.x), v1643, asfloat(L4557.y) * v1642));
                uint4 L4858 = b130[17u];
                uint4 L4863 = b130[18u];
                uint4 L4868 = b130[19u];
                P uint v4879 = select(v4840, L4863.w, select(v4835, L4863.z, select(v4828, L4863.y, L4863.x)));
                P uint v4880 = select(v4840, L4858.w, select(v4835, L4858.z, select(v4828, L4858.y, L4858.x)));
                P uint v4881 = select(v4840, L4868.w, select(v4835, L4868.z, select(v4828, L4868.y, L4868.x)));
                bool f30_ = select(v724, v1654, !v557);
                uint4 L4885 = b130[20u];
                P float v4893 = asfloat(select(v4840, L4885.w, select(v4835, L4885.z, select(v4828, L4885.y, L4885.x))));
                v4902 = select(f30_, v4880, asuint(v4893 * asfloat(v4880)));
                v4903 = select(f30_, v4879, asuint(v4893 * asfloat(v4879)));
                // 4901
                P float v4905 = saturate(v4857 + 1.0f);
                P float v4907 = select(v4565, 0.25f, 1.0f);
                P float v4910 = asfloat(v4902) * v4907;
                uint4 L4911 = b130[21u];
                P bool v4924 = and(v4857 > 0.0f, and(v4827, and(v4687, true)));
                P float v4926 = 1.0f - abs(v4857);
                P float v4933 = (-0.0f) - (min(mad(asfloat(v4903) * v4907, select(v4905 == 0.0f, 0.0f, v4905 * (1.0f / asfloat(L4911.x))), v4910), asfloat(v4881)));
                P float v4934 = mad(v4933, select(v4924, mad(v4926, 7.0f, 2.25f), 0.25f), v4843 - (select(v4924, mad(7.0f, v4926, 2.0f) * v4910, v4910)));
                P float4 L4935 = t37.SampleLevel(s3, float2(v4845, v4846), 0.0f);
                P float4 L4937 = t34.SampleCmpLevelZero(s4, float2(v4845, v4846), v4934);
                [branch] if (!(L4935.x < v4934)) {
                  // 4946
                  v4948 = 1.0f;
                  v4949 = 1.0f;
                  v4950 = 1.0f;
                } else {
                  // 4941
                  P float4 L4942 = t35.SampleLevel(s2, float2(v4845, v4846), 0.0f);
                  v4948 = L4942.x;
                  v4949 = L4942.y;
                  v4950 = L4942.z;
                }
                // 4947
                bool f31_ = !v4617;
                P float v4954 = saturate(5.0f * v4857);
                v4963 = select(f31_, L4937.x, (saturate(mad((-0.0f) - (v4954 * v4954), mad(-2.0f, v4954, 3.0f), 1.0f))) * L4937.x);
                // 4962
                bool f33_ = v4854;
                P uint v4974;
                bool f32_ = !v4826;
                uint4 L4967 = b130[28u];
                P float v4984 = mad(min(1.0f, mad(select(and(v4548 > 16.0f, true), 1.0f, 0.0f), v560, select(and(v4974 == 0xffffffffu, true), 1.0f, 0.0f))), v4442 - v4963, v4963);
                v4988 = select(f33_, v4442, min(v4963, v4984));
                v4974 = select(f33_, v4974, select(f32_, uint(0u), select((L4967.z & 1u) == 1u, 0xffffffffu, 0u)));
                // 4987
                v4993 = v4988;
                v4994 = v4948;
                v4995 = v4949;
                v4996 = v4950;
                go4992 = true;
              }
            }
            bool f34_ = !(go4992);
            v4993 = select(f34_, v4442, v4993);
            v4994 = select(f34_, float(1.0f), v4994);
            v4995 = select(f34_, float(1.0f), v4995);
            v4996 = select(f34_, float(1.0f), v4996);
            // 4992
            go4992 = false;
            P float v5000 = (v4525 * v1754) * v4993;
            [branch] if ((L667.y & 2048u) == 0u) {
              // 5018
            } else {
              // 5001
              uint L5006 = t129r.Load((L18.x & 12u) + 1804u);
              P float v5013 = select(and(((L667.y >> 7u) & 1u) == 1u, true), v5000, v5000 * (1.0f - v560));
              bool f35_ = (L5006 & 64u) == 0u;
              v5022 = select(f35_, v5022, v4994);
              v5023 = select(f35_, v5023, v4995);
              v5024 = select(f35_, v5024, v4996);
              v5025 = select(f35_, v5025, v5013);
              go5021 = select(f35_, go5021, bool(true));
            }
            bool f36_ = !(go5021);
            v5022 = select(f36_, v4994, v5022);
            v5023 = select(f36_, v4995, v5023);
            v5024 = select(f36_, v4996, v5024);
            v5025 = select(f36_, float(0.0f), v5025);
          }
          // 5021
          go5021 = false;
          P float v5031 = asfloat(L4333.y) * asfloat(v1651);
          P bool v5034 = and(((L667.y >> 1u) & 1u) == 1u, and(v4416 != 0u, true));
          uint L5036 = t2.Load(v21 + 1808u);
          uint4 L5038 = b129[115u];
          uint4 L5043 = b129[116u];
          P float v5048 = asfloat(L5036) * (select(and(v4417, true), 1.0f, 0.0f));
          bool f37_ = (L5038.w & 8u) == 0u;
          uint4 L5052 = b133[0u];
          uint4 L5057 = b133[1u];
          P float v5065 = v669 - asfloat(L5057.x);
          P float v5069 = v669 - asfloat(L5052.x);
          P float v5080 = select(v5065 == 0.0f, 0.0f, v5065 * (1.0f / asfloat(L5057.z)));
          P float v5086 = mad((-0.0f) - (v670 - asfloat(L5057.y)), 1.0f / asfloat(L5057.w), 1.0f);
          P float v5089 = select(v5069 == 0.0f, 0.0f, v5069 * (1.0f / asfloat(L5052.z)));
          P float v5091 = mad((-0.0f) - (v670 - asfloat(L5052.y)), 1.0f / asfloat(L5052.w), 1.0f);
          P float4 L5092 = t30.SampleLevel(s2, float2(v5080, v5086), 0.0f);
          P float4 L5097 = t29.SampleLevel(s2, float2(v5089, v5091), 0.0f);
          P float4 L5102 = t31.SampleLevel(s2, float2(v5080, v5086), 0.0f);
          P float4 L5107 = t28.SampleLevel(s2, float2(v5089, v5091), 0.0f);
          P float v5116 = abs((mad(-0.5f, asfloat(L5057.z), v669)) - asfloat(L5057.x));
          P float v5121 = abs((mad(-0.5f, asfloat(L5057.w), v670)) - asfloat(L5057.y));
          P float v5126 = max(saturate(select(v5116 == 0.0f, 0.0f, v5116 * (1.0f / (asfloat(L5057.z) * 0.5f)))), saturate(select(v5121 == 0.0f, 0.0f, v5121 * (1.0f / (asfloat(L5057.w) * 0.5f)))));
          P float v5129 = saturate(5.0000005f * ((-0.8f) + v5126));
          P float v5132 = (v5129 * v5129) * mad(-2.0f, v5129, 3.0f);
          P float v5144 = mad(v5132, L5097.w - L5092.w, L5092.w);
          P float v5146 = mad(v5132, L5107.w - L5102.w, L5102.w);
          v5163 = select(f37_, L5038.z, asuint(mad(v5132, L5097.z - L5092.z, L5092.z) * v5144));
          v5164 = select(f37_, L5038.x, asuint(mad(v5132, L5097.x - L5092.x, L5092.x) * v5144));
          v5165 = select(f37_, L5038.y, asuint(mad(v5132, L5097.y - L5092.y, L5092.y) * v5144));
          v5166 = select(f37_, L5043.z, asuint(mad(v5132, L5107.z - L5102.z, L5102.z) * v5146));
          v5167 = select(f37_, L5043.y, asuint(mad(v5132, L5107.y - L5102.y, L5102.y) * v5146));
          v5168 = select(f37_, L5043.x, asuint(mad(v5132, L5107.x - L5102.x, L5102.x) * v5146));
          // 5162
          P uint v5169 = L667.y & 2u;
          bool f38_ = (L5038.w & 40u) != 40u;
          v5199 = select(f38_, v5163, asuint(asfloat(L5038.z) * asfloat(v5163)));
          v5200 = select(f38_, v5164, asuint(asfloat(L5038.x) * asfloat(v5164)));
          v5201 = select(f38_, v5165, asuint(asfloat(L5038.y) * asfloat(v5165)));
          v5202 = select(f38_, v5166, asuint(asfloat(L5043.z) * asfloat(v5166)));
          v5203 = select(f38_, v5167, asuint(asfloat(L5043.y) * asfloat(v5167)));
          v5204 = select(f38_, v5168, asuint(asfloat(L5043.x) * asfloat(v5168)));
          // 5198
          bool f39_ = (L5038.w & 16u) == 0u;
          uint4 L5208 = b129[112u];
          uint4 L5213 = b129[113u];
          v5250 = select(f39_, v5199, asuint(mad(asfloat(L5208.w), asfloat(L5208.z) - asfloat(v5199), asfloat(v5199))));
          v5251 = select(f39_, v5200, asuint(mad(asfloat(L5208.w), asfloat(L5208.x) - asfloat(v5200), asfloat(v5200))));
          v5252 = select(f39_, v5201, asuint(mad(asfloat(L5208.w), asfloat(L5208.y) - asfloat(v5201), asfloat(v5201))));
          v5253 = select(f39_, v5202, asuint(mad(asfloat(L5208.w), asfloat(L5213.z) - asfloat(v5202), asfloat(v5202))));
          v5254 = select(f39_, v5203, asuint(mad(asfloat(L5208.w), asfloat(L5213.y) - asfloat(v5203), asfloat(v5203))));
          v5255 = select(f39_, v5204, asuint(mad(asfloat(L5208.w), asfloat(L5213.x) - asfloat(v5204), asfloat(v5204))));
          // 5249
          P float v5261 = max(asfloat(v5255), asfloat(v5251));
          P float v5264 = max(asfloat(v5254), asfloat(v5252));
          P float v5267 = max(asfloat(v5253), asfloat(v5250));
          P uint v5272 = select(and(asfloat(v1649) > 0.0f, true), asuint(max(asfloat(v1650), 0.5f * v552)), v1650);
          bool f40_ = v4357;
          P float v5274 = 1.0f / v4359;
          uint L5288 = t2.Load(v21 + 1772u);
          P float v5291 = float(asint(L5288));
          P uint v5301 = (((L5288 * v4354) + (uint(v5291 * (mad(select(v4337 == 0.0f, 0.0f, v4337 * v5274), 0.5f, 0.5f))))) * L5288) + (uint(v5291 * (mad(select(v4339 == 0.0f, 0.0f, v4339 * v5274), 0.5f, 0.5f))));
          v5306 = select(f40_, 0xffffffffu, (v5301 * L5288) + (uint(v5291 * (mad(select(v4341 == 0.0f, 0.0f, v4341 * v5274), 0.5f, 0.5f)))));
          uint lightWord[7] = { 0u, 0u, 0u, 0u, 0u, 0u, 0u };
          // 5305
          P bool v5307 = v5306 != 0xffffffffu;
          P bool v5309 = and(v5307, true);
          P uint v5310 = select(v5309, v5306 << 3u, 0xffffffffu);
          [branch] if (!v5307) {
            // 5328
            v5330 = 0u;
            v5331 = 0u;
            v5332 = 1u;
            v5333 = 0u;
          } else {
            // 5312
            P float4 L5314 = t13.Load(min(v5310, 0x7ffffffu));
            { [unroll] for (uint q = 0u; q < 7u; q++) lightWord[q] = ((asuint(L5314.x) >> q) & 1u) != 0u ? asuint(t13.Load(v5310 + 1u + q).x) : 0u; }
            v5330 = asuint(L5314.x) & 0xffffff00u;
            v5331 = asuint(L5314.x) & 255u;
            v5332 = select(or(((asuint(L5314.x) >> 7u) & 1u) == 1u, v1654), 1u, 0u);
            v5333 = select(and((asuint(L5314.x) & 0xffffff7fu) != 0u, v5309), 1u, 0u);
          }
          // 5329
          P bool c5329 = !and(v5048 > 0.0f, v5332 != 0u);
          [branch] if (c5329) {
            // 5471
            v5473 = 0.0f;
            v5474 = 0.0f;
            v5475 = 0.0f;
          } else {
            P float v5454, v5455, v5456;
            // 5338
            P uint v5343 = (L18.x >> 4u) & 12u;
            uint3 L5345 = t131r.Load3(v5343 + 288u);
            uint3 L5351 = t131r.Load3(v5343 + 316u);
            P float4 L5355 = t19.SampleLevel(s2, exp2(0.25f * log2(0.000125f * v653)), 0.0f);
            uint3 L5360 = t131r.Load3(v5343 + 328u);
            uint L5367 = t130r.Load(((L18.x >> 2u) & 12u) + 180u);
            P float v5373 = (-0.0f) - asfloat(L5345.z);
            P float v5374 = mad(v5373, v1641, mad((-0.0f) - asfloat(L5345.x), v1643, (-0.0f) - (asfloat(L5345.y) * v1642)));
            P float v5376 = sqrt(abs(v5374));
            P float4 L5390 = t8.SampleLevel(s2, float2(mad(select(and(v5374 < 0.0f, true), (-0.0f) - v5376, v5376), 0.5f, 0.5f), 1.0f), 0.0f);
            P float v5406 = ((asfloat(L5351.x) * (asfloat(L5367) * ((v5022 * v5025) * v5048))) * L5355.x) * (mad(asfloat(L5360.x) + (-1.0f), v560, 1.0f));
            P float v5407 = ((asfloat(L5351.y) * (asfloat(L5367) * ((v5023 * v5025) * v5048))) * L5355.y) * (mad(asfloat(L5360.y) + (-1.0f), v560, 1.0f));
            P float v5408 = ((asfloat(L5351.z) * (asfloat(L5367) * ((v5024 * v5025) * v5048))) * L5355.z) * (mad(asfloat(L5360.z) + (-1.0f), v560, 1.0f));
            P float v5409 = select(v672, v662, 0.0f);
            P bool c5338 = !(v5409 > 0.0f);
            [branch] if (c5338) {
              // 5452
              v5454 = v5406;
              v5455 = v5408;
              v5456 = v5407;
            } else {
              // 5412
              P bool c5412 = !(or(v5408 > 0.0f, or(v5407 > 0.0f, v5406 > 0.0f)));
              [branch] if (c5412) {
                // 5451
                v5454 = v5406;
                v5455 = v5408;
                v5456 = v5407;
              } else {
                // 5419
                P float v5420 = max(0.0001f, v5373);
                P float v5426 = 1.0f - min(v5420, 1.0f);
                P float v5427 = v5426 * v5426;
                P float v5429 = max(0.0f, (1.0f / v5420) * v5409);
                P float v5437 = mad((v5427 * v5427) * v5426, -0.98f, 0.98f);
                v5454 = (select(v5406 == 0.0f, 0.0f, (exp2(((-1.442695f) * v5261) * v5429)) * v5406)) * v5437;
                v5455 = (select(v5408 == 0.0f, 0.0f, (exp2(((-1.442695f) * v5267) * v5429)) * v5408)) * v5437;
                v5456 = (select(v5407 == 0.0f, 0.0f, (exp2(((-1.442695f) * v5264) * v5429)) * v5407)) * v5437;
              }
            }
            // 5453
            P bool v5463 = and(v1644 > 0.0f, and(v1646 == 16u, true));
            P float v5467 = mad(select(v5463, 0.31830987f * asfloat(v1645), 0.31830987f), L5390.x, select(v5463, 0.95492953f * v1644, 0.0f) * L5390.y);
            v5473 = v5467 * v5455;
            v5474 = v5467 * v5456;
            v5475 = v5467 * v5454;
          }
          // 5472
          P float v5477 = select(v5034, v5031, 0.0f);
          P bool c5472 = !and(v5477 > 0.0f, v5333 != 0u);
          [branch] if (c5472) {
            // 7630
            v7632 = v5473;
            v7633 = v5474;
            v7634 = v5475;
          } else {
            // 5481, by hand. The listing walks the lights any lane of the wave has, one after the other, with a chain of a dozen
            // loads for each; here each lane walks its own, and what a light needs is asked for in three goes.
            bool v5482 = v1646 == 16u;
            bool v5483 = v1644 > 0.0f;
            float v5484 = (-1.442695f) * v5261;
            float v5485 = (-1.442695f) * v5264;
            bool v5486 = v554 == 8190u;
            float v5487 = 1.0f - v560;
            float v5489 = (5e-05f) * asfloat(v5272);
            bool v5490 = v1646 != 0u;
            float v5491 = 0.25f * asfloat(v5272);
            float v5492 = select(v672, v662, 0.0f);
            bool v5493 = v5492 > 0.0f;
            float v5494 = (-1.442695f) * v5267;
            float v5495 = 0.95492953f * v1644;
            float v5497 = 0.31830987f * asfloat(v1645);
            bool v7598 = and(v5483, v5482);
            float sheen0 = select(v7598, v5497, 0.31830987f), sheen1 = select(v7598, v5495, 0.0f);
            v7632 = v5473; v7633 = v5474; v7634 = v5475;
            uint bits = v5330, word = 0u, full = 0u;
            [unroll] for (uint q = 0u; q < 7u; q++) full |= lightWord[q] != 0u ? 1u << q : 0u;
            uint v5544 = (L18.x >> 28u) & 12u, v6190 = (L18.x >> 26u) & 12u, colours = (L18.x >> 22u) & 12u;
            uint3 shadowMove = t2.Load3(v21 + 220u);
            [loop] for (uint turn = 0u; turn < 256u; turn++) {
              if (bits == 0u) {
                if (full == 0u) break;
                word = firstbitlow(full) + 1u; full &= full - 1u;
                bits = word == 1u ? lightWord[0] : word == 2u ? lightWord[1] : word == 3u ? lightWord[2] : word == 4u ? lightWord[3] : word == 5u ? lightWord[4] : word == 6u ? lightWord[5] : lightWord[6];
              }
              uint v5541 = (((word << 5u) - 8u) + firstbitlow(bits)) << 9u, at = v5541 + v5544;
              bits &= bits - 1u;
              uint4 h0 = t0.Load4(at), h16 = t0.Load4(at + 16u), h32 = t0.Load4(at + 32u), h48 = t0.Load4(at + 48u), h64 = t0.Load4(at + 64u), h80 = t0.Load4(at + 80u), L5576 = t0.Load4(at + 96u), h112 = t0.Load4(at + 112u), d0 = t0.Load4(at + 160u);
              // is there any light at all: switched off, or of another room and its shadow map does not cover that
              uint record = (h16.x >> 9u) & 511u, room = L5576.z >> 16u;
              bool other = room != v554;
              bool strange = !v5486 && (room != 8189u && room != 8191u && room != 0u ? other : other && v556);
              if (((h16.z & 0x20000u) | ((L5576.w >> 24u) & 1u)) != 0u) continue;
              if (strange && (record == 511u || ((L5576.w >> 25u) & 1u) != 0u || (0.003921569f * float(L5576.x >> 24u)) <= 0.99f)) continue;
              uint v6166 = h16.z >> 30u;
              bool v6167 = v6166 != 0u;
              // 5539
              uint3 L5549 = h0.xyz;
              uint3 L5556 = h16.xyz;
              uint4 L5564 = h32;
              P float v5585 = f16tof32(L5556.y >> 16u);
              P float v5587 = asfloat(L5549.y) - v649;
              P float v5588 = asfloat(L5549.x) - v648;
              P float v5589 = asfloat(L5549.z) - v646;
              P float v5591 = f16tof32(L5556.y);
              P float v5597 = f16tof32(L5564.w >> 16u);
              P float v5600 = f16tof32(L5556.z);
              P float v5604 = f16tof32(L5564.w & 65535u);
              P float v5606 = rsqrt(max(mad(v5600, v5600, mad(v5591, v5591, v5585 * v5585)), 1.1754944e-38f));
              P float v5607 = mad(v5589, v5589, mad(v5588, v5588, v5587 * v5587));
              P float v5608 = sqrt(v5607);
              P float v5609 = v5606 * v5591;
              P float v5610 = v5606 * v5585;
              P float v5611 = v5606 * v5600;
              P float v5613 = f16tof32(L5564.x >> 16u);
              P float v5615 = f16tof32(L5564.x);
              P float v5617 = f16tof32(L5564.y);
              P float v5620 = rsqrt(max(mad(v5617, v5617, mad(v5615, v5615, v5613 * v5613)), 1.1754944e-38f));
              P float v5621 = v5620 * v5613;
              P float v5622 = v5620 * v5615;
              P float v5623 = v5620 * v5617;
              P float v5626 = mad(v5623, v5610, (-0.0f) - (v5621 * v5611));
              P float v5629 = mad(v5622, v5611, (-0.0f) - (v5623 * v5609));
              P float v5632 = mad(v5621, v5609, (-0.0f) - (v5622 * v5610));
              P float v5634 = rsqrt(max(v5607, 1.1754944e-38f));
              P float v5635 = v5634 * v5588;
              P float v5636 = v5634 * v5587;
              P float v5637 = v5634 * v5589;
              // the second go: the colour, the shadow map's record, the planes of the doorways it shines through
              uint4 L7453 = t3.Load4(((h16.x & 511u) << 4u) + colours);
              uint r = record * 136u + v6190;  // 511: none, what comes back is not used
              uint2 s0_ = t1.Load2(r); uint4 s16 = t1.Load4(r + 16u), s32 = t1.Load4(r + 32u), s48 = t1.Load4(r + 48u); uint3 s92 = t1.Load3(r + 92u);
              float gate = select(((h16.z >> 20u) & 1u) == 1u, v560, 1.0f);
              gate = select(((h16.z >> 21u) & 1u) == 1u, gate * v5487, gate);
              [branch] if ((h16.z & 0x1000000u) != 0u) {
                uint planes = h48.w >> 24u; float open = 1.0f;
                [branch] if (planes != 0u) {
                  float nx = (-0.0f) - v5588, ny = (-0.0f) - v5587, nz = (-0.0f) - v5589;
                  float4 d[7];
                  [branch] if (planes > 1u) { [unroll] for (uint i = 0u; i < 7u; i++) d[i] = asfloat(t0.Load4(at + 192u + (i << 5u))); }
                  else { [unroll] for (uint i = 0u; i < 7u; i++) d[i] = 0.0f; }
                  float o = saturate((mad(nz, asfloat(d0.z), mad(nx, asfloat(d0.x), ny * asfloat(d0.y)))) + asfloat(d0.w));
                  open = o * o;
                  [unroll] for (uint i = 0u; i < 7u; i++) { float o2 = saturate((mad(nz, d[i].z, mad(nx, d[i].x, ny * d[i].y))) + d[i].w); open = i + 1u < planes ? (o2 * o2) * open : open; }
                }
                gate = (select(((h16.z >> 27u) & 1u) == 1u, 1.0f - open, open)) * gate;
              }
              if (strange && ((s0_.x >> 7u) & 1u) == 0u) continue;
              float v6159 = ((f16tof32((h16.x >> 17u) & 32736u)) * gate) * (saturate((1.0f / max(0.0001f, v5489)) * f16tof32(h32.w)));
              [branch] if (or(v6159 > 0.0f, v6159 < 0.0f)) {
                bool v6196 = and((mad(v1641, v5637, mad(v1643, v5635, v1642 * v5636))) <= 0.0f, v5490);
                float v7590 = 0.0f, v7591 = 0.0f, v7592 = 0.0f, v7593 = 0.0f, v7594 = 0.0f, v7595 = 0.0f;
                // 6400
                P float v6407 = mad(v5589, v5611, mad(v5588, v5609, v5587 * v5610));
                P float v6408 = mad(v1641, v5637, mad(v1643, v5635, v1642 * v5636));
                uint4 L6411 = h80;
                uint L6419 = h16.x;
                uint4 L6422 = h32;
                uint4 L6425 = h48;
                uint4 L6432 = h64;
                uint3 L6437 = h112.xyz;
                P float v6448 = 0.0f - v6407;
                P uint v6449 = L6411.x >> 16u;
                P uint v6450 = L6425.x & 0xffffffu;
                P bool v6451 = v6450 != 0u;
                P float v6453 = f16tof32(L6425.w & 65535u);
                P float v6454 = f16tof32(L6422.w);
                P float v6455 = v6454 * v6454;
                P uint v6456 = L6432.w & 0xffffffu;
                P bool v6457 = v6456 != 0u;
                P float v6459 = f16tof32(L6437.z & 65535u);
                P float v6462 = float((L6419 >> 18u) & 15u);
                P uint v6464 = L6437.y >> 16u;
                P float v6465 = f16tof32(L6437.z >> 16u);
                Texture2D<float4> H6469 = ResourceDescriptorHeap[NonUniformResourceIndex(v6450)];
                Texture2D<float4> H6470 = ResourceDescriptorHeap[NonUniformResourceIndex(v6456)];
                float v7425, v7426, v7427, v7428, v7429, v7430, v7431, v7432, v7433, v7434, v7507, v7508, v7509, v7560, v7561, v7562, v6940, v6941, v6942, v6943, v6944, v6945, v6946, v6947, v6948, v6949;
                float dim = 0.003921569f * float(L5576.x >> 24u), v6392 = 1.0f;
                float v6518, v6522 = 0.0f, v6532, v6533, v6547, v6551, v6552, v6557, v6558, v6559, near;
                bool spot = v6166 == 1u, shines = true;
                float v6473 = float(h64.x >> 24u), v6481 = 0.003921569f * v6473;
                float v6483 = mad(v5610, v6481, v5587), v6484 = mad(v5609, v6481, v5588), v6485 = mad(v5611, v6481, v5589), v6489 = v5610 * v5636;
                float v6511 = mad(-0.003921569f, v6473, v6448);
                if (spot) {
                  float v6475 = mad(v5610, v6407, (-0.0f) - v5587), v6477 = mad(v5609, v6407, (-0.0f) - v5588), v6480 = mad(v5611, v6407, (-0.0f) - v5589), v6493 = f16tof32(h64.y >> 16u);
                  v6518 = saturate((max(0.0f, v6448 + ((-0.0f) - f16tof32(h80.w >> 16u)))) * f16tof32(h80.w));
                  v6522 = select(v6455 == 0.0f, 0.0f, v6455 * (1.0f / ((v6455 + v5491) + (mad(v6485, v6485, mad(v6484, v6484, v6483 * v6483))))));
                  v6532 = (mad((v6518 * v6518) * (f16tof32(h64.y) + ((-0.0f) - v6493)), mad(v6518, -2.0f, 3.0f), v6493)) * (sqrt(mad(v6480, v6480, mad(v6477, v6477, v6475 * v6475))));
                  v6533 = saturate(v6532);
                  v6547 = f16tof32(h0.w) * v5607;
                  v6551 = mad(saturate(mad((-0.0f) - v5611, v5637, mad(v5609, (-0.0f) - v5635, (-0.0f) - v6489))), f16tof32(h16.w), f16tof32(h16.w >> 16u));
                  v6552 = saturate(v6551);
                  v6557 = saturate(mad((-0.0f) - v6547, v6547, 1.0f));
                  v6558 = v6552 * v6552; v6559 = (-0.0f) - v6552;
                  near = saturate(mad(v6453, v5607, asfloat(h48.z)));
                  shines = v6557 > 0.0f && v6552 > 0.0f && near > 0.0f && v6522 > 0.0f;
                }
                [branch] if (shines) {
                  // the third go: the shadow map, what the surface does with light from there, the pictures the light throws
                  float v6506 = sqrt(abs(v6408));
                  float4 L6535 = t8.SampleLevel(s2, float2(mad(select(v6408 < 0.0f, (-0.0f) - v6506, v6506), 0.5f, 0.5f), sqrt(saturate(mad(0.01010101f, rsqrt(v6522), -0.01010101f)))), 0.0f);
                  [branch] if (record != 511u) {
                    float v6384;
                    [branch] if ((s0_.x & 3u) == 3u) {
                      float v6345 = asfloat(shadowMove.y) + (asfloat(s48.z) + v649);
                      float v6346 = asfloat(shadowMove.x) + (asfloat(s48.y) + v648);
                      float v6347 = asfloat(shadowMove.z) + (asfloat(s48.w) + v646);
                      float v6362 = mad(asfloat(s16.z), v6347, mad(asfloat(s16.x), v6346, asfloat(s16.y) * v6345));
                      float v6363 = 1.0f / (mad(asfloat(s48.x), v6347, mad(asfloat(s32.z), v6346, asfloat(s32.w) * v6345)));
                      float v6364 = mad(asfloat(s32.y), v6347, mad(asfloat(s16.w), v6346, asfloat(s32.x) * v6345));
                      float v6377 = mad(asfloat(s92.x), (sqrt(mad(v6347, v6347, mad(v6346, v6346, v6345 * v6345)))) - select(v6196, 0.075f, 0.0f), (-0.0f) - asfloat(s92.z));
                      Texture2D<float4> H6380 = ResourceDescriptorHeap[NonUniformResourceIndex(s0_.y & 0x7ffffffu)];
                      v6384 = H6380.SampleCmpLevelZero(s4, float2(mad(select(v6362 == 0.0f, 0.0f, v6362 * v6363), -0.5f, 0.5f), mad(select(v6364 == 0.0f, 0.0f, v6364 * v6363), 0.5f, 0.5f)), v6377).x;
                    } else {
                      // 6199
                      uint4 L6202 = s48;
                      uint3 L6208 = shadowMove;
                      uint4 L6214 = s16;
                      uint4 L6221 = s32;
                      P float v6229 = asfloat(L6208.y) + (asfloat(L6202.z) + v649);
                      P float v6230 = asfloat(L6208.x) + (asfloat(L6202.y) + v648);
                      P float v6231 = asfloat(L6208.z) + (asfloat(L6202.w) + v646);
                      P float v6239 = mad(asfloat(L6214.z), v6231, mad(asfloat(L6214.x), v6230, asfloat(L6214.y) * v6229));
                      P float v6240 = mad(asfloat(L6221.y), v6231, mad(asfloat(L6214.w), v6230, asfloat(L6221.x) * v6229));
                      P float v6241 = mad(asfloat(L6202.x), v6231, mad(asfloat(L6221.z), v6230, asfloat(L6221.w) * v6229));
                      uint L6243 = s0_.y;
                      uint3 L6249 = s92;
                      P float v6255 = mad(v6241, v6241, mad(v6240, v6240, v6239 * v6239));
                      P float v6257 = rsqrt(max(v6255, 1.1754944e-38f));
                      P float v6260 = ((-0.0f) - v6241) * v6257;
                      P float v6262 = ((-0.0f) - v6240) * v6257;
                      P float v6264 = ((-0.0f) - v6239) * v6257;
                      P float v6267 = abs(v6264);
                      P float v6268 = abs(v6262);
                      P float v6269 = abs(v6260);
                      P bool v6272 = and(v6269 >= v6267, v6269 >= v6268);
                      P bool v6273 = v6268 >= v6267;
                      P bool v6274 = v6260 < 0.0f;
                      P bool v6275 = v6262 < 0.0f;
                      P bool v6276 = v6264 < 0.0f;
                      P float v6286 = (-0.0f) - v6260;
                      P float v6291 = (-0.0f) - v6262;
                      P float v6299 = 1.0f / (abs((select(v6272, v6260, select(v6273, v6262, v6264))) * 2.0f));
                      P uint v6300 = (uint(select(v6272, select(v6274, 5.0f, 4.0f), select(v6273, select(v6275, 3.0f, 2.0f), select(v6276, 1.0f, 0.0f))))) >> ((s0_.x >> 6u) & 1u);
                      P float v6303 = mad(v6299, select(v6272, select(v6274, (-0.0f) - v6264, v6264), select(v6273, v6264, select(v6276, v6260, v6286))), 0.5f);
                      Texture2DArray<float4> H6306 = ResourceDescriptorHeap[NonUniformResourceIndex(s0_.y & 0x7ffffffu)];
                      P float4 L6307 = H6306.SampleCmpLevelZero(s4, float3(v6303, mad(v6299, select(v6272, v6291, select(v6273, select(v6275, v6286, v6260), v6291)), 0.5f), float(v6300)), mad(asfloat(L6249.x), sqrt(v6255) - select(v6196, 0.075f, 0.0f), (-0.0f) - asfloat(L6249.z)));
                      v6384 = L6307.x;
                    }
                    v6392 = mad(dim, (-1.0f) + v6384, 1.0f);
                  }
                  [branch] if (spot) {
                    float3 thrown = 1.0f, cloud = 1.0f;
                    [branch] if (v6451) {
                      uint L6593 = h32.z;
                      float v6599 = f16tof32(L6593);
                      float v6600 = v6599 * (mad(v5632, v5637, mad(v5626, v5635, v5629 * v5636)));
                      float v6601 = (mad(v5623, v5637, mad(v5622, v5635, v5621 * v5636))) * v6599;
                      float v6604 = 1.0f / (f16tof32(L6593 >> 16u) * (mad(v5611, v5637, mad(v5609, v5635, v6489))));
                      thrown = H6469.SampleLevel(s0, float2(mad(f16tof32(L6437.x) * 0.5f, select(v6600 == 0.0f, 0.0f, v6600 * v6604), 0.5f), mad(mad(f16tof32(L6437.x >> 16u), -0.5f, -0.0f), select(v6601 == 0.0f, 0.0f, v6601 * v6604), 0.5f)), 0.0f).xyz;
                    }
                    [branch] if (v6457) {
                      float v6626 = (-0.0f) - v6484, v6632 = (-0.0f) - v6485, v6635 = 1.0f / (1.0f + v6511);
                      cloud = H6470.SampleLevel(s1, float2(mad((mad(v6632, v5632, mad(v6626, v5626, (-0.0f) - (v6483 * v5629)))) * f16tof32(L6437.y), v6635, v6459), mad((-0.0f) - ((mad(v6632, v5623, mad(v6626, v5622, (-0.0f) - (v6483 * v5621)))) * f16tof32(v6464)), v6635, v6465)), v6462 * (saturate(f16tof32(L6411.x) * v6511))).xyz;
                    }
                    float v6395 = (mad(dim, (-1.0f) + v6392, 1.0f)) * v6159;
                    float v6573 = ((((v6557 * v6557) * v6395) * near) * v6552) * (mad(v6558 * v6558, mad(v6559, v6552, mad(v6559, v6552, 3.0f)), mad(v6552, v6559, v6552)));
                    float v6575 = (asfloat(L6411.z) * v6522) * (v6573 * (mad((-0.0f) - (v6533 * v6533), mad(v6533, -2.0f, 3.0f), 1.0f)));
                    v7425 = v5607; v7426 = v6575; v7427 = v6575 * L6535.x; v7428 = v6575 * L6535.y;
                    v7429 = thrown.x; v7430 = thrown.y; v7431 = thrown.z; v7432 = cloud.x; v7433 = cloud.y; v7434 = cloud.z;
                  } else {
                    float v6395 = (mad(dim, (-1.0f) + v6392, 1.0f)) * v6159;
                    // 6651
                    TextureCube<float4> H6652 = ResourceDescriptorHeap[NonUniformResourceIndex(v6450)];
                    [branch] if (v6167) {
                      // 6766
                      [branch] if (v6166 != 2u) {
                        P float v7415, v7416, v7417, v7418, v7419, v7420, v7421, v7422, v7423;
                        // 7023
                        P bool c7023 = v6407 < (-0.0f);
                        [branch] if (c7023) {
                          P float v7389, v7390, v7391;
                          // 7026
                          P float v7035 = (-0.0f) - v5588;
                          P float v7043 = (-0.0f) - v5589;
                          P float v7044 = mad(v7043, v5623, mad(v7035, v5622, (-0.0f) - (v5587 * v5621)));
                          P float v7045 = mad(v7043, v5632, mad(v7035, v5626, (-0.0f) - (v5587 * v5629)));
                          P float v7047 = mad((-0.0f) - v5629, v5597, mad(v5604, (-0.0f) - v5621, v5587));
                          P float v7048 = mad(v5629, v5597, mad(v5621, v5604, v5587));
                          P float v7050 = mad((-0.0f) - v5626, v5597, mad(v5604, (-0.0f) - v5622, v5588));
                          P bool v7051 = v7044 >= 0.0f;
                          P float v7052 = (-0.0f) - v7045;
                          P float v7053 = (-0.0f) - v5587;
                          P bool v7055 = v7045 >= 0.0f;
                          uint4 L7057 = h0;
                          uint4 L7060 = h16;
                          uint4 L7063 = h32;
                          uint3 L7068 = h48.xyz;
                          P float v7074 = mad((-0.0f) - v5632, v5597, mad(v5604, (-0.0f) - v5623, v5589));
                          P float v7075 = mad(v5626, v5597, mad(v5622, v5604, v5588));
                          P float v7076 = mad(v5632, v5597, mad(v5623, v5604, v5589));
                          P float v7077 = (-0.0f) - (select(v7051, v5604, (-0.0f) - v5604));
                          P float v7078 = mad(v7077, v5621, mad(v7052, v5629, v7053));
                          P float v7079 = (-0.0f) - v7044;
                          P float v7085 = mad(v7077, v5622, mad(v7052, v5626, v7035));
                          P float v7086 = mad(v7077, v5623, mad(v7052, v5632, v7043));
                          P float v7089 = (-0.0f) - (select(v7055, v5597, (-0.0f) - v5597));
                          P float v7090 = mad(v7089, v5626, mad(v7079, v5622, v7035));
                          P float v7091 = mad(v7089, v5629, mad(v7079, v5621, v7053));
                          P float v7092 = mad(v7089, v5632, mad(v7079, v5623, v7043));
                          P float v7096 = f16tof32(L7063.w >> 16u);
                          P float v7103 = mad(v5621, v5604, (-0.0f) - (v5629 * v7096));
                          P float v7105 = mad(v5622, v5604, (-0.0f) - (v5626 * v7096));
                          P float v7106 = v7103 + v5587;
                          P float v7108 = mad(v5623, v5604, (-0.0f) - (v5632 * v7096));
                          P float v7111 = v7105 + v5588;
                          P float v7114 = rsqrt(max(mad(v7076, v7076, mad(v7075, v7075, v7048 * v7048)), 1.1754944e-38f));
                          P float v7117 = v7108 + v5589;
                          P float v7120 = rsqrt(max(mad(v7086, v7086, mad(v7085, v7085, v7078 * v7078)), 1.1754944e-38f));
                          P float v7123 = v5587 - v7103;
                          P float v7125 = v7114 * v7075;
                          P float v7127 = rsqrt(max(mad(v7074, v7074, mad(v7050, v7050, v7047 * v7047)), 1.1754944e-38f));
                          P float v7128 = v7114 * v7048;
                          P float v7129 = v7114 * v7076;
                          P float v7130 = v5588 - v7105;
                          P float v7133 = rsqrt(max(mad(v7092, v7092, mad(v7090, v7090, v7091 * v7091)), 1.1754944e-38f));
                          P float v7137 = v5589 - v7108;
                          P float v7139 = rsqrt(max(mad(v7117, v7117, mad(v7111, v7111, v7106 * v7106)), 1.1754944e-38f));
                          P float v7140 = v7127 * v7050;
                          P float v7143 = v7127 * v7074;
                          P float v7149 = v7139 * v7117;
                          P float v7150 = v7139 * v7111;
                          P float v7151 = v7139 * v7106;
                          P float v7153 = rsqrt(max(mad(v7137, v7137, mad(v7130, v7130, v7123 * v7123)), 1.1754944e-38f));
                          P float v7154 = v7127 * v7047;
                          P float v7159 = mad(v7120 * v7086, v5623, mad(v7120 * v7085, v5622, (v7120 * v7078) * v5621));
                          P float v7161 = mad(v7150, v7143, (-0.0f) - (v7149 * v7140));
                          P float v7163 = mad(v7125, v7149, (-0.0f) - (v7129 * v7150));
                          P float v7166 = v7153 * v7137;
                          P float v7168 = mad(v7149, v7154, (-0.0f) - (v7151 * v7143));
                          P float v7171 = mad(v7129, v7151, (-0.0f) - (v7128 * v7149));
                          P float v7175 = mad(v7151, v7140, (-0.0f) - (v7150 * v7154));
                          P float v7177 = v7153 * v7123;
                          P float v7178 = v7153 * v7130;
                          P float v7181 = mad(v7128, v7150, (-0.0f) - (v7125 * v7151));
                          P float v7189 = mad(v7178, v7129, (-0.0f) - (v7166 * v7125));
                          P float v7191 = rsqrt(max(mad(v7175, v7175, mad(v7168, v7168, v7161 * v7161)), 1.1754944e-38f));
                          P float v7195 = mad(v7166, v7140, (-0.0f) - (v7178 * v7143));
                          P float v7197 = mad(v7166, v7128, (-0.0f) - (v7177 * v7129));
                          P float v7199 = rsqrt(max(mad(v7181, v7181, mad(v7171, v7171, v7163 * v7163)), 1.1754944e-38f));
                          P float v7203 = mad(v7177, v7125, (-0.0f) - (v7178 * v7128));
                          P float v7205 = mad(v7177, v7143, (-0.0f) - (v7166 * v7154));
                          P float v7209 = mad(v7178, v7154, (-0.0f) - (v7177 * v7140));
                          P float v7210 = v7191 * v7161;
                          P float v7211 = v7191 * v7168;
                          P float v7213 = v7199 * v7163;
                          P float v7215 = v7191 * v7175;
                          P float v7216 = v7199 * v7171;
                          P float v7220 = rsqrt(max(mad(v7203, v7203, mad(v7197, v7197, v7189 * v7189)), 1.1754944e-38f));
                          P float v7221 = mad(v7133 * v7092, v5632, mad(v7133 * v7090, v5626, (v7133 * v7091) * v5629));
                          P float v7222 = v7199 * v7181;
                          P float v7227 = rsqrt(max(mad(v7209, v7209, mad(v7205, v7205, v7195 * v7195)), 1.1754944e-38f));
                          P float v7231 = mad(v7215, v7222, mad(v7211, v7216, v7210 * v7213));
                          P float v7232 = v7220 * v7189;
                          P float v7233 = v7220 * v7197;
                          P float v7234 = v7220 * v7203;
                          P float v7236 = abs(v7231);
                          P float v7239 = v7227 * v7195;
                          P float v7240 = v7227 * v7205;
                          P float v7241 = v7227 * v7209;
                          P float v7248 = mad(v7222, v7234, mad(v7216, v7233, v7213 * v7232));
                          P float v7251 = sqrt(1.0f - v7236);
                          P float v7253 = abs(v7248);
                          P float v7255 = mad(v7234, v7241, mad(v7233, v7240, v7232 * v7239));
                          P float v7256 = mad(v7241, v7215, mad(v7240, v7211, v7239 * v7210));
                          P float v7258 = mad(mad(mad(mad(mad(-0.0043601324f, v7236, 0.019467467f), v7236, -0.045130268f), v7236, 0.08797309f), v7236, -0.21453293f), v7236, 1.5707964f);
                          P float v7260 = abs(v7255);
                          P float v7262 = abs(v7256);
                          P float v7264 = sqrt(1.0f - v7253);
                          P float v7277 = mad(mad(mad(mad(mad(-0.0043601324f, v7253, 0.019467467f), v7253, -0.045130268f), v7253, 0.08797309f), v7253, -0.21453293f), v7253, 1.5707964f);
                          P float v7278 = sqrt(1.0f - v7260);
                          P float v7282 = f16tof32(L7057.w) * v5607;
                          P float v7288 = mad(mad(mad(mad(mad(-0.0043601324f, v7260, 0.019467467f), v7260, -0.045130268f), v7260, 0.08797309f), v7260, -0.21453293f), v7260, 1.5707964f);
                          P float v7292 = sqrt(1.0f - v7262);
                          P float v7305 = saturate(mad(select(v7051, (-0.0f) - v7159, v7159), f16tof32(L7060.w), f16tof32(L7060.w >> 16u)));
                          P float v7309 = mad(v1641, v7143, mad(v1643, v7140, v1642 * v7154));
                          P float v7310 = mad(v1641, v7149, mad(v1643, v7150, v1642 * v7151));
                          P float v7314 = mad(mad(mad(mad(mad(-0.0043601324f, v7262, 0.019467467f), v7262, -0.045130268f), v7262, 0.08797309f), v7262, -0.21453293f), v7262, 1.5707964f);
                          P float v7319 = saturate(mad(select(v7055, (-0.0f) - v7221, v7221), f16tof32(L7063.z), f16tof32(L7063.z >> 16u)));
                          P float v7321 = mad(v1641, v7129, mad(v1643, v7125, v1642 * v7128));
                          P float v7323 = ((-6.2831855f) + (select(v7231 < (-0.0f), v7258 * v7251, mad((-0.0f) - v7258, v7251, 3.1415927f)))) + (select(v7248 < (-0.0f), v7277 * v7264, mad((-0.0f) - v7277, v7264, 3.1415927f)));
                          P float v7332 = mad(v1641, v7166, mad(v1643, v7178, v1642 * v7177));
                          P float v7339 = ((saturate(mad((-0.0f) - v7282, v7282, 1.0f))) * v7305) * v7319;
                          P float v7346 = (v7323 + (select(v7255 < (-0.0f), v7288 * v7278, mad((-0.0f) - v7288, v7278, 3.1415927f)))) + (select(v7256 < (-0.0f), v7314 * v7292, mad((-0.0f) - v7314, v7292, 3.1415927f)));
                          P float v7348 = (((asfloat(L6411.z) * v6395) * (saturate(mad(v6453, v5607, asfloat(L7068.z))))) * mad(-2.0f, v7305, 3.0f)) * mad(v7319, -2.0f, 3.0f);
                          P float v7360 = (v7348 * (v7339 * v7339)) * max(0.0f, v7346);
                          P float v7362 = (((saturate((-0.0f) - v7310)) + (saturate((-0.0f) - v7309))) + (saturate((-0.0f) - v7321))) + (saturate((-0.0f) - v7332));
                          P float v7365 = (0.039788734f * v7360) * (mad(4.0f, saturate(v6408), ((saturate(v7310) + saturate(v7309)) + saturate(v7321)) + saturate(v7332)));
                          P float v7366 = (0.07957747f * v7360) * v7362;
                          [branch] if (v6451) {
                            // 7368
                            P float v7375 = (1.0f / (1.0f - v6407)) * 0.5f;
                            P float4 L7384 = H6469.SampleLevel(s2, float2(mad((v7045 * f16tof32(v6449)) * f16tof32(L6437.x), v7375, 0.5f), mad((-0.0f) - ((v7044 * f16tof32(L6411.x)) * f16tof32(L6437.x >> 16u)), v7375, 0.5f)), 0.0f);
                            v7389 = L7384.x;
                            v7390 = L7384.y;
                            v7391 = L7384.z;
                          } else {
                            // 7367
                            v7389 = 1.0f;
                            v7390 = 1.0f;
                            v7391 = 1.0f;
                          }
                          // 7388
                          [branch] if (v6457) {
                            // 7393
                            P float v7401 = 1.0f / (1.0f - v6407);
                            P float4 L7410 = H6470.SampleLevel(s1, float2(mad(v7045 * f16tof32(L6437.y), v7401, v6459), mad((-0.0f) - (v7044 * f16tof32(v6464)), v7401, v6465)), v6462 * (saturate(((-0.5f) * v6407) * (f16tof32(v6449) + f16tof32(L6411.x)))));
                            v7415 = v7360;
                            v7416 = v7365;
                            v7417 = v7366;
                            v7418 = v7389;
                            v7419 = v7390;
                            v7420 = v7391;
                            v7421 = L7410.x;
                            v7422 = L7410.y;
                            v7423 = L7410.z;
                          } else {
                            // 7392
                            v7415 = v7360;
                            v7416 = v7365;
                            v7417 = v7366;
                            v7418 = v7389;
                            v7419 = v7390;
                            v7420 = v7391;
                            v7421 = 1.0f;
                            v7422 = 1.0f;
                            v7423 = 1.0f;
                          }
                        } else {
                          // 7025
                          v7415 = 0.0f;
                          v7416 = 0.0f;
                          v7417 = 0.0f;
                          v7418 = 1.0f;
                          v7419 = 1.0f;
                          v7420 = 1.0f;
                          v7421 = 1.0f;
                          v7422 = 1.0f;
                          v7423 = 1.0f;
                        }
                        // 7414
                        v7425 = v5607;
                        v7426 = v7415;
                        v7427 = v7416;
                        v7428 = v7417;
                        v7429 = v7418;
                        v7430 = v7419;
                        v7431 = v7420;
                        v7432 = v7421;
                        v7433 = v7422;
                        v7434 = v7423;
                        go7424 = true;
                      } else {
                        // 6768
                        uint4 L6770 = h0;
                        uint4 L6776 = h32;
                        uint3 L6779 = h48.xyz;
                        P float v6784 = f16tof32(L6776.w >> 16u);
                        P float v6785 = v6784 * v5610;
                        P float v6786 = (-0.0f) - (0.5f * v5597);
                        P float v6787 = mad(v5610, v6786, asfloat(L6770.y));
                        P float v6788 = v6784 * v5609;
                        P float v6789 = v6784 * v5611;
                        P float v6790 = mad(v5609, v6786, asfloat(L6770.x));
                        P float v6793 = mad(v5611, v6786, asfloat(L6770.z));
                        P float v6801 = mad(v646 - v6793, v6789, mad(v648 - v6790, v6788, (v649 - v6787) * v6785));
                        P float v6805 = saturate(select(v6801 == 0.0f, 0.0f, v6801 * (1.0f / (mad(v6789, v6789, mad(v6788, v6788, v6785 * v6785))))));
                        P float v6806 = mad(v6805, v6785, v6787);
                        P float v6807 = mad(v6805, v6788, v6790);
                        P float v6808 = mad(v6805, v6789, v6793);
                        P float v6809 = v6806 - v649;
                        P float v6810 = v6807 - v648;
                        P float v6811 = v6808 - v646;
                        P float v6816 = mad(v6811, v6811, mad(v6810, v6810, v6809 * v6809));
                        P float v6818 = rsqrt(max(v6816, 1.1754944e-38f));
                        P float v6829 = select(v6455 == 0.0f, 0.0f, v6455 * (1.0f / (v6816 + v5491)));
                        P float v6833 = mad(v1641, v6811 * v6818, mad(v1643, v6810 * v6818, v1642 * (v6809 * v6818)));
                        P float v6835 = 0.003921569f * float(L6779.x >> 24u);
                        P float v6838 = sqrt(abs(v6833));
                        P float v6839 = mad(asfloat(L6770.y) - v6806, v6835, v6809);
                        P float v6840 = mad(asfloat(L6770.x) - v6807, v6835, v6810);
                        P float4 L6849 = t8.SampleLevel(s2, float2(mad(select(v6833 < 0.0f, (-0.0f) - v6838, v6838), 0.5f, 0.5f), sqrt(saturate(mad(0.01010101f, rsqrt(v6829), -0.01010101f)))), 0.0f);
                        P float v6853 = v6816 * f16tof32(L6770.w);
                        P float v6856 = saturate(mad((-0.0f) - v6853, v6853, 1.0f));
                        P float v6864 = mad(asfloat(L6770.z) - v6808, v6835, v6811);
                        P float v6867 = (asfloat(L6411.z) * v6829) * (((v6856 * v6856) * v6395) * (saturate(mad(v6816, v6453, asfloat(L6779.z)))));
                        P float v6868 = mad(v5632, v6864, mad(v5626, v6840, v5629 * v6839));
                        P float v6871 = mad((-0.0f) - v5623, v6864, (-0.0f) - mad(v5622, v6840, v5621 * v6839));
                        P float v6872 = mad(v5611, v6864, mad(v5609, v6840, v5610 * v6839));
                        P float v6873 = v6867 * L6849.y;
                        P float v6874 = v6867 * L6849.x;
                        [branch] if (v6451) {
                          // 6876
                          P float v6877 = abs(v6868);
                          P float v6878 = abs(v6871);
                          P float v6879 = abs(v6872);
                          P bool v6882 = and(v6879 >= v6877, v6879 >= v6878);
                          P bool v6883 = v6878 >= v6877;
                          P bool v6887 = v6872 < 0.0f;
                          P bool v6888 = v6868 < 0.0f;
                          P float v6890 = (-0.0f) - v6872;
                          P bool v6895 = v6871 < 0.0f;
                          P float v6896 = (-0.0f) - v6871;
                          P float v6901 = 1.0f / (abs((select(v6882, v6872, select(v6883, v6871, v6868))) * 2.0f));
                          P float v6908 = ((select(v6882, select(v6887, (-0.0f) - v6868, v6868), select(v6883, v6868, select(v6888, v6872, v6890)))) * v6901) + 1.5f;
                          P float v6911 = mad(v6908, 2.0f, -3.0f);
                          P float v6912 = mad(((select(v6882, v6896, select(v6883, select(v6895, v6890, v6872), v6896))) * v6901) + 1.5f, 2.0f, -3.0f);
                          P float v6913 = (-0.0f) - v6911;
                          P float v6914 = (-0.0f) - v6912;
                          P uint v6915 = uint(select(v6882, select(v6887, 5.0f, 4.0f), select(v6883, select(v6895, 3.0f, 2.0f), select(v6888, 1.0f, 0.0f))));
                          P bool v6916 = v6915 == 1u;
                          P bool v6918 = v6915 == 2u;
                          P bool v6919 = v6915 == 3u;
                          P bool v6921 = v6915 == 4u;
                          P bool v6924 = v6915 == 5u;
                          P float4 L6935 = H6652.SampleLevel(s2, float3(select(v6924, v6913, select(or(v6921, or(v6919, v6918)), v6911, select(v6916, -1.0f, 1.0f))), select(or(v6924, v6921), v6914, select(v6919, -1.0f, select(v6918, 1.0f, v6914))), select(v6924, -1.0f, select(v6921, 1.0f, select(v6919, v6914, select(v6918, v6912, select(v6916, v6911, v6913)))))), 0.0f);
                          v6940 = v6816;
                          v6941 = v6872;
                          v6942 = v6868;
                          v6943 = v6871;
                          v6944 = v6867;
                          v6945 = v6874;
                          v6946 = v6873;
                          v6947 = L6935.x;
                          v6948 = L6935.y;
                          v6949 = L6935.z;
                        } else {
                          // 6875
                          v6940 = v6816;
                          v6941 = v6872;
                          v6942 = v6868;
                          v6943 = v6871;
                          v6944 = v6867;
                          v6945 = v6874;
                          v6946 = v6873;
                          v6947 = 1.0f;
                          v6948 = 1.0f;
                          v6949 = 1.0f;
                        }
                      }
                    } else {
                      // 6653
                      P float v6656 = sqrt(abs(v6408));
                      P float v6665 = select(v6455 == 0.0f, 0.0f, (1.0f / (v5607 + v5491)) * v6455);
                      P float4 L6672 = t8.SampleLevel(s2, float2(mad(select(v6408 < 0.0f, (-0.0f) - v6656, v6656), 0.5f, 0.5f), sqrt(saturate(mad(0.01010101f, rsqrt(v6665), -0.01010101f)))), 0.0f);
                      uint4 L6675 = h0;
                      uint3 L6678 = h48.xyz;
                      P float v6682 = mad(v5632, v5637, mad(v5626, v5635, v5629 * v5636));
                      P float v6684 = f16tof32(L6675.w) * v5607;
                      P float v6689 = saturate(mad((-0.0f) - v6684, v6684, 1.0f));
                      P float v6695 = (asfloat(L6411.z) * v6665) * (((v6689 * v6689) * v6395) * (saturate(mad(v6453, v5607, asfloat(L6678.z)))));
                      P float v6698 = mad((-0.0f) - v5623, v5637, (-0.0f) - mad(v5622, v5635, v5621 * v5636));
                      P float v6699 = mad(v5611, v5637, mad(v5609, v5635, v5610 * v5636));
                      P float v6700 = v6695 * L6672.y;
                      P float v6701 = v6695 * L6672.x;
                      [branch] if (v6451) {
                        // 6703
                        P float v6704 = abs(v6682);
                        P float v6705 = abs(v6698);
                        P float v6706 = abs(v6699);
                        P bool v6709 = and(v6706 >= v6704, v6706 >= v6705);
                        P bool v6710 = v6705 >= v6704;
                        P bool v6714 = v6699 < 0.0f;
                        P bool v6715 = v6682 < 0.0f;
                        P float v6717 = (-0.0f) - v6699;
                        P bool v6722 = v6698 < 0.0f;
                        P float v6723 = (-0.0f) - v6698;
                        P float v6728 = 1.0f / (abs((select(v6709, v6699, select(v6710, v6698, v6682))) * 2.0f));
                        P float v6735 = ((select(v6709, select(v6714, (-0.0f) - v6682, v6682), select(v6710, v6682, select(v6715, v6699, v6717)))) * v6728) + 1.5f;
                        P float v6738 = mad(v6735, 2.0f, -3.0f);
                        P float v6739 = mad(((select(v6709, v6723, select(v6710, select(v6722, v6717, v6699), v6723))) * v6728) + 1.5f, 2.0f, -3.0f);
                        P float v6740 = (-0.0f) - v6738;
                        P float v6741 = (-0.0f) - v6739;
                        P uint v6742 = uint(select(v6709, select(v6714, 5.0f, 4.0f), select(v6710, select(v6722, 3.0f, 2.0f), select(v6715, 1.0f, 0.0f))));
                        P bool v6743 = v6742 == 1u;
                        P bool v6745 = v6742 == 2u;
                        P bool v6746 = v6742 == 3u;
                        P bool v6748 = v6742 == 4u;
                        P bool v6751 = v6742 == 5u;
                        P float4 L6762 = H6652.SampleLevel(s2, float3(select(v6751, v6740, select(or(v6748, or(v6746, v6745)), v6738, select(v6743, -1.0f, 1.0f))), select(or(v6751, v6748), v6741, select(v6746, -1.0f, select(v6745, 1.0f, v6741))), select(v6751, -1.0f, select(v6748, 1.0f, select(v6746, v6741, select(v6745, v6739, select(v6743, v6738, v6740)))))), 0.0f);
                        v6940 = v5607;
                        v6941 = v6699;
                        v6942 = v6682;
                        v6943 = v6698;
                        v6944 = v6695;
                        v6945 = v6701;
                        v6946 = v6700;
                        v6947 = L6762.x;
                        v6948 = L6762.y;
                        v6949 = L6762.z;
                      } else {
                        // 6702
                        v6940 = v5607;
                        v6941 = v6699;
                        v6942 = v6682;
                        v6943 = v6698;
                        v6944 = v6695;
                        v6945 = v6701;
                        v6946 = v6700;
                        v6947 = 1.0f;
                        v6948 = 1.0f;
                        v6949 = 1.0f;
                      }
                    }
                    [branch] if (!(go7424)) {
                      // 6939
                      [branch] if (v6457) {
                        // 6951
                        P float v6953 = abs(v6942);
                        P float v6954 = abs(v6943);
                        P float v6955 = abs(v6941);
                        P bool v6958 = and(v6955 >= v6953, v6955 >= v6954);
                        P bool v6959 = v6954 >= v6953;
                        P bool v6963 = v6941 < 0.0f;
                        P bool v6964 = v6942 < 0.0f;
                        P float v6966 = (-0.0f) - v6941;
                        P bool v6971 = v6943 < 0.0f;
                        P float v6972 = (-0.0f) - v6943;
                        P float v6977 = 1.0f / (abs((select(v6958, v6941, select(v6959, v6943, v6942))) * 2.0f));
                        P float v6984 = ((select(v6958, select(v6963, (-0.0f) - v6942, v6942), select(v6959, v6942, select(v6964, v6941, v6966)))) * v6977) + 1.5f;
                        uint L6989 = h32.w;
                        TextureCube<float4> H6994 = ResourceDescriptorHeap[NonUniformResourceIndex(v6456)];
                        P float v6995 = mad(v6984, 2.0f, -3.0f);
                        P float v6996 = mad(((select(v6958, v6972, select(v6959, select(v6971, v6966, v6941), v6972))) * v6977) + 1.5f, 2.0f, -3.0f);
                        P float v6997 = (-0.0f) - v6995;
                        P float v6998 = (-0.0f) - v6996;
                        P uint v6999 = uint(select(v6958, select(v6963, 5.0f, 4.0f), select(v6959, select(v6971, 3.0f, 2.0f), select(v6964, 1.0f, 0.0f))));
                        P bool v7000 = v6999 == 1u;
                        P bool v7002 = v6999 == 2u;
                        P bool v7003 = v6999 == 3u;
                        P bool v7005 = v6999 == 4u;
                        P bool v7008 = v6999 == 5u;
                        P float4 L7019 = H6994.SampleLevel(s5, float3(select(v7008, v6997, select(or(v7005, or(v7003, v7002)), v6995, select(v7000, -1.0f, 1.0f))), select(or(v7008, v7005), v6998, select(v7003, -1.0f, select(v7002, 1.0f, v6998))), select(v7008, -1.0f, select(v7005, 1.0f, select(v7003, v6998, select(v7002, v6996, select(v7000, v6995, v6997)))))), (4e+01f) * f16tof32(L6989));
                        v7425 = v6940;
                        v7426 = v6944;
                        v7427 = v6945;
                        v7428 = v6946;
                        v7429 = v6947;
                        v7430 = v6948;
                        v7431 = v6949;
                        v7432 = L7019.x;
                        v7433 = L7019.y;
                        v7434 = L7019.z;
                      } else {
                        // 6950
                        v7425 = v6940;
                        v7426 = v6944;
                        v7427 = v6945;
                        v7428 = v6946;
                        v7429 = v6947;
                        v7430 = v6948;
                        v7431 = v6949;
                        v7432 = 1.0f;
                        v7433 = 1.0f;
                        v7434 = 1.0f;
                      }
                    }
                  }
                  [branch] if (v7426 > 0.0f) {
                    // 7424
                    go7424 = false;
                    P float v7441 = 0.003921569f * (float((L6411.y >> 9u) & 255u));
                    P float v7442 = mad((-1.0f) + v7432, v7441, 1.0f);
                    P float v7443 = mad((-1.0f) + v7433, v7441, 1.0f);
                    P float v7444 = mad((-1.0f) + v7434, v7441, 1.0f);
                    uint L7445 = h16.x;
                    P float v7458 = asfloat(L7453.x) * asfloat(L7453.w);
                    P float v7459 = asfloat(L7453.y) * asfloat(L7453.w);
                    P float v7460 = asfloat(L7453.z) * asfloat(L7453.w);
                    [branch] if (v6451) {
                      P float v7485, v7486, v7487;
                      // 7462
                      P uint v7463 = L6432.x & 0xffffffu;
                      bool f41_ = v7463 == 0u;
                      P float v7466 = 1.0f - v7430;
                      v7485 = select(f41_, v7429, (saturate(mad(0.003921569f, float(L6432.x & 255u), v7466))) * v7429);
                      v7486 = select(f41_, v7430, (saturate(mad(0.003921569f, float((v7463 >> 8u) & 255u), v7466))) * v7429);
                      v7487 = select(f41_, v7431, (saturate(mad(0.003921569f, float(v7463 >> 16u), v7466))) * v7429);
                      // 7484
                      uint L7494 = h48.y;
                      P float v7499 = saturate(mad(f16tof32(L7494), v7425, asfloat(L5576.y)));
                      v7507 = mad(v7499, 1.0f - v7485, v7485) * v7458;
                      v7508 = mad(v7499, 1.0f - v7486, v7486) * v7459;
                      v7509 = mad(v7499, 1.0f - v7487, v7487) * v7460;
                    } else {
                      // 7461
                      v7507 = v7458;
                      v7508 = v7459;
                      v7509 = v7460;
                    }
                    // 7506
                    uint L7510 = h16.z;
                    P bool v7515 = ((L7510 >> 18u) & 1u) == 1u;
                    P bool v7516 = and(v5493, true);
                    P float v7522 = select(v7516, min(max(0.1f, (1.0f / max(0.0001f, v5637)) * v5492), v5608), v5608);
                    P bool v7523 = or(v7515, v7516);
                    P float v7528 = select(v7523, exp2(v5484 * v7522), 1.0f);
                    P float v7530 = select(v7523, exp2(v5485 * v7522), 1.0f);
                    P float v7532 = select(v7523, exp2(v5494 * v7522), 1.0f);
                    [branch] if (select(v7515, v7516, !v5493)) {
                      // 7558
                      v7560 = v7528;
                      v7561 = v7532;
                      v7562 = v7530;
                    } else {
                      P float v7550;
                      // 7535
                      P float v7538 = max(0.0f, select(v7515, -1.0f, 1.0f) * v5637);
                      bool f42_ = select(v7515, false, v7516);
                      P float v7544 = 1.0f - v7538;
                      P float v7545 = v7544 * v7544;
                      v7550 = select(f42_, mad((v7545 * v7545) * v7544, -0.98f, 0.98f), (v7538 * v7538) * v7538);
                      // 7549
                      P bool v7552 = v7550 == 0.0f;
                      v7560 = select(v7552, 0.0f, v7550 * v7528);
                      v7561 = select(v7552, 0.0f, v7550 * v7532);
                      v7562 = select(v7552, 0.0f, v7550 * v7530);
                    }
                    // 7559
                    P float v7566 = select(v7507 == 0.0f, 0.0f, v7560 * v7507);
                    P float v7569 = select(v7509 == 0.0f, 0.0f, v7561 * v7509);
                    P float v7572 = select(v7508 == 0.0f, 0.0f, v7562 * v7508);
                    uint L7582 = h48.w;
                    v7590 = select(v6457, v7569 * v7444, v7569);
                    v7591 = v7426;
                    v7592 = v7427;
                    v7593 = select(v6457, v7572 * v7443, v7572);
                    v7594 = select(v6457, v7566 * v7442, v7566);
                    v7595 = (0.003921569f * v7428) * (float((L7582 >> 16u) & 255u));
                    float v7604 = mad(sheen0, v7592, sheen1 * v7595);
                    v7632 = mad(v7604, v7590 * v5477, v7632); v7633 = mad(v7604, v7593 * v5477, v7633); v7634 = mad(v7604, v7594 * v5477, v7634);
                  }
                }
              }
            }
          }
          // 7631
          P float v7635 = v7634 + v4320;
          P float v7636 = v7633 + v4319;
          P float v7637 = v7632 + v4317;
          [branch] if (v5169 == 0u) {
            // 8070
            v8073 = v7637;
            v8074 = v7636;
            v8075 = v7635;
          } else {
            P float v8067, v8068, v8069;
            // 7639
            uint L7642 = t129r.Load((L18.x & 12u) + 1804u);
            [branch] if (select(((L7642 >> 4u) & 1u) == 1u, or(v724, v559), true)) {
              // 8065
              v8067 = v7637;
              v8068 = v7636;
              v8069 = v7635;
            } else {
              // 7650
              P float v7666 = ceil(0.0625f * (mad(-16.0f, float(asint(asuint(int((-0.0625f) * asfloat(L36.x))))), ((-8.0f) + v648) - asfloat(L36.x))));
              P float v7667 = ceil(0.0625f * (mad(-16.0f, float(asint(asuint(int((-0.0625f) * asfloat(L36.y))))), ((-8.0f) + v649) - asfloat(L36.y))));
              P uint v7672 = (asuint(int(v7666))) + 15u;
              P uint v7673 = (asuint(int(v7667))) + 15u;
              P uint v7674 = (asuint(int(ceil(0.0625f * v653)))) + 1u;
              [branch] if (!(asint((v7673 | v7672) | v7674) > -1)) {
                // 8064
                v8067 = v7637;
                v8068 = v7636;
                v8069 = v7635;
              } else {
                // 7679
                [branch] if (!(and(asint(v7674) < 15, and(asint(v7673) < 30, asint(v7672) < 30)))) {
                  // 8063
                  v8067 = v7637;
                  v8068 = v7636;
                  v8069 = v7635;
                } else {
                  P uint v7826;
                  P float v7827;
                  // 7686
                  P uint v7691 = (((v7673 * 30u) + v7672) + (v7674 * 900u)) * 20u;
                  P uint v7695 = min((L18.x >> 16u) & 12u, 0x7fffffc0u);
                  P uint v7696 = 0x7fffffc0u - v7695;
                  uint L7699 = t6.Load(min(v7691 + 16u, v7696) + v7695);
                  uint4 cell = t6.Load4(min(v7691, v7696) + v7695);
                  v7826 = 0xffffffffu; v7827 = 0.0f;
                  float strongest = 0.0f; uint v7725 = (L18.x >> 18u) & 12u;
                  [loop] for (uint i = 0u; i < L7699 && i < 4096u; i += 2u) {
                    uint w = select((i & 4u) != 0u, select((i & 2u) != 0u, cell.w, cell.z), select((i & 2u) != 0u, cell.y, cell.x));
                    [branch] if (i > 7u) w = t6.Load(min(v7691 + (i << 1u), v7696) + v7695);
                    Bounce p = bounceLoad((w & 2047u) * 92u + v7725), q = bounceLoad(((w >> 16u) & 2047u) * 92u + v7725);
                    float a = bounceWeight(p, float3(v648, v649, v646)), b = bounceWeight(q, float3(v648, v649, v646)), as = a * asfloat(p.c.w), bs = b * asfloat(q.c.w);
                    bool x = as > strongest;
                    v7826 = select(x, w & 2047u, v7826); v7827 = select(x, a, v7827); strongest = max(as, strongest);
                    bool y = and(i + 1u < L7699, bs > strongest);
                    v7826 = select(y, (w >> 16u) & 2047u, v7826); v7827 = select(y, b, v7827); strongest = select(y, bs, strongest);
                  }
                  // 7825
                  [branch] if (!(v7826 != 0xffffffffu)) {
                    // 8062
                    v8067 = v7637;
                    v8068 = v7636;
                    v8069 = v7635;
                  } else {
                    P float v8056, v8057, v8058;
                    // 7830
                    P uint v7831 = v7826 * 92u;
                    P uint v7835 = min((L18.x >> 18u) & 12u, 0x7fffffc0u);
                    P uint v7836 = 0x7fffffc0u - v7835;
                    uint at5 = min(v7831, v7836) + v7835; uint4 r0 = t5.Load4(at5), r16 = t5.Load4(at5 + 16u), r32 = t5.Load4(at5 + 32u), r48 = t5.Load4(at5 + 48u); uint3 r80 = t5.Load3(at5 + 80u); uint2 L7839 = r80.yz;
                    P bool c7830 = !or(v7827 > 0.0f, v7827 < 0.0f);
                    [branch] if (c7830) {
                      // 8054
                      v8056 = 0.0f;
                      v8057 = 0.0f;
                      v8058 = 0.0f;
                    } else {
                      P float v7997, v7998, v7999, v8034, v8035, v8036;
                      // 7848
                      uint3 L7851 = r0.xyz;
                      uint L7858 = r16.w;
                      uint L7864 = r48.z;
                      uint L7869 = r80.x;
                      P float v7872 = asfloat(L7851.y) - v649;
                      P float v7873 = asfloat(L7851.x) - v648;
                      P float v7874 = asfloat(L7851.z) - v646;
                      P float v7878 = max(1e-05f, min(5.0f, asfloat(v5272)));
                      P float v7880 = v7878 * v7878;
                      P float v7881 = mad(v7874, v7874, mad(v7873, v7873, v7872 * v7872));
                      P float v7884 = rsqrt(max(v7881, 1.1754944e-38f));
                      P float v7887 = v7884 * v7872;
                      P float v7888 = v7884 * v7873;
                      P float v7889 = v7884 * v7874;
                      P float v7894 = select(v7880 == 0.0f, 0.0f, v7880 * (1.0f / (mad(v7878, v7878, v7881 + asfloat(v5272)))));
                      P float v7895 = mad(v1641, v7889, mad(v1643, v7888, v1642 * v7887));
                      P float v7899 = sqrt(abs(v7895));
                      P float4 L7910 = t8.SampleLevel(s2, float2(mad(select(and(v7895 < 0.0f, v1654), (-0.0f) - v7899, v7899), 0.5f, 0.5f), sqrt(saturate(mad(rsqrt(v7894), 0.01010101f, -0.01010101f)))), 0.0f);
                      P float v7917 = 0.003921569f * (float((L7869 >> 8u) & 255u));
                      P float v7923 = (select(v7827 == 0.0f, 0.0f, (1.0f / v7880) * v7827)) * v7894;
                      P float v7924 = asfloat(L7864) * v5031;
                      P float v7925 = 0.003921569f * (float((L7869 >> 16u) & 255u));
                      P float v7926 = 0.003921569f * float(L7869 & 255u);
                      P float v7927 = v7923 * L7910.y;
                      P float v7928 = v7923 * L7910.x;
                      P uint v7929 = L7858 & 255u;
                      [branch] if (!(v7929 != 255u)) {
                        // 7995
                        v7997 = v7925;
                        v7998 = v7917;
                        v7999 = v7926;
                      } else {
                        // 7932
                        uint3 L7937 = r16.xyz;
                        uint3 L7944 = r32.xyz;
                        uint L7951 = r32.w;
                        uint L7956 = r48.x;
                        P float v7971 = mad(mad(asfloat(L7944.z), asfloat(L7937.y), (-0.0f) - (asfloat(L7944.y) * asfloat(L7937.z))), v7888, (mad(asfloat(L7944.x), asfloat(L7937.z), (-0.0f) - (asfloat(L7944.z) * asfloat(L7937.x)))) * v7887);
                        P float v7976 = asfloat(L7951) * (mad(asfloat(L7944.z), v7889, mad(asfloat(L7944.x), v7888, asfloat(L7944.y) * v7887)));
                        P float v7977 = (mad(mad(asfloat(L7944.y), asfloat(L7937.x), (-0.0f) - (asfloat(L7944.x) * asfloat(L7937.y))), v7889, v7971)) * asfloat(L7951);
                        P float v7979 = 1.0f / ((mad(asfloat(L7937.z), v7889, mad(asfloat(L7937.x), v7888, asfloat(L7937.y) * v7887))) * asfloat(L7956));
                        P float4 L7988 = t45.SampleLevel(s2, float3(mad(select(v7977 == 0.0f, 0.0f, v7977 * v7979), 0.5f, 0.5f), mad(select(v7976 == 0.0f, 0.0f, v7976 * v7979), -0.5f, 0.5f), float(v7929)), 0.0f);
                        v7997 = L7988.z * v7925;
                        v7998 = L7988.y * v7917;
                        v7999 = L7988.x * v7926;
                      }
                      // 7996
                      [branch] if (!((L7839.x | L7839.y) != 0u)) {
                        // 8032
                        v8034 = v7997;
                        v8035 = v7998;
                        v8036 = v7999;
                      } else {
                        // 8003
                        P uint v8004 = QuadReadLaneAt(L7839.x, 0u);
                        P uint v8005 = QuadReadLaneAt(L7839.x, 1u);
                        P uint v8006 = QuadReadLaneAt(L7839.x, 2u);
                        P uint v8007 = QuadReadLaneAt(L7839.y, 0u);
                        P uint v8008 = QuadReadLaneAt(L7839.y, 1u);
                        P uint v8009 = QuadReadLaneAt(L7839.y, 2u);
                        P float v8016 = asfloat(v8005) - asfloat(v8004);
                        P float v8017 = asfloat(v8006) - asfloat(v8004);
                        P float v8018 = asfloat(v8008) - asfloat(v8007);
                        P float v8019 = asfloat(v8009) - asfloat(v8007);
                        P float4 L8020 = t41.SampleGrad(s6, float2(asfloat(L7839.x), asfloat(L7839.y)), float2(v8016, v8018), float2(v8017, v8019));
                        P float4 L8024 = t36.SampleGrad(s6, float2(asfloat(L7839.x), asfloat(L7839.y)), float2(v8016, v8018), float2(v8017, v8019));
                        v8034 = (L8020.z * v7997) * L8024.x;
                        v8035 = (L8020.y * v7998) * L8024.x;
                        v8036 = (L8020.x * v7999) * L8024.x;
                      }
                      // 8033
                      P bool v8043 = and(v1646 == 16u, and(v1644 > 0.0f, v1654));
                      P float v8048 = mad(select(v8043, 0.31830987f * asfloat(v1645), 0.31830987f), v7928, select(v8043, 0.95492953f * v1644, 0.0f) * v7927);
                      v8056 = (v8034 * v7924) * v8048;
                      v8057 = (v8035 * v7924) * v8048;
                      v8058 = (v8036 * v7924) * v8048;
                    }
                    // 8055
                    v8067 = v8056 + v7637;
                    v8068 = v8057 + v7636;
                    v8069 = v8058 + v7635;
                  }
                }
              }
            }
            // 8066
            v8073 = v8067;
            v8074 = v8068;
            v8075 = v8069;
          }
        }
        // 8072
        P float v8080 = sqrt(mad(v646, v646, mad(v648, v648, v649 * v649)));
        uint4 L8082 = t2.Load4(v21 + 1896u);
        uint L8088 = t2.Load(v21 + 1864u);
        uint3 L8091 = t2.Load3(v21 + 2016u);
        P float v8100 = (saturate(mad(v8080, asfloat(L8082.z), asfloat(L8082.w)))) * (saturate(mad(v8080, asfloat(L8082.x), asfloat(L8082.y))));
        P float v8101 = v8100 * v560;
        P float v8102 = mad(asfloat(L8091.x), v8101, v8075);
        P float v8103 = mad(asfloat(L8091.y), v8101, v8074);
        P float v8104 = mad(asfloat(L8091.z), v8101, v8073);
        P bool c8072 = !(and(asfloat(L8088) > 0.0f, v554 == 0u));
        [branch] if (c8072) {
          // 8201
          v8203 = v1641;
          v8204 = v8104;
          v8205 = v8103;
          v8206 = v8102;
        } else {
          P float v8188;
          // 8107
          P float v8108 = asfloat(L8088) * v8100;
          P float v8109 = saturate(v1641);
          uint4 L8110 = b129[139u];
          uint4 L8115 = b129[141u];
          P float4 L8126 = t39.SampleLevel(s0, float2(mad(asfloat(L8110.z), v669, asfloat(L8110.x)), mad(asfloat(L8110.w), v670, asfloat(L8110.y))), 0.0f);
          uint L8131 = t2.Load(v21 + 1868u);
          uint2 L8134 = t2.Load2(v21 + 1888u);
          uint4 L8137 = b129[180u];
          uint3 L8143 = t129r.Load3((L18.x & 12u) + 1276u);
          P float v8155 = exp2(select(asfloat(L8131) == 0.0f, 0.0f, asfloat(L8131) * (log2(saturate(mad(v653, asfloat(L8134.x), asfloat(L8134.y)))))));
          P float v8158 = select(v8109 == 0.0f, 0.0f, v8109 * v8155);
          P float v8160 = mad(L8126.z, v8108, asfloat(L8137.w));
          P float v8162 = mad(L8126.y, v8108, asfloat(L8137.z));
          P float v8164 = mad(L8126.x, v8108, asfloat(L8137.y));
          P bool c8107 = and(asfloat(L8115.z) == (-1.0f), true);
          bool f43_ = c8107;
          P float v8168 = v670 - asfloat(L8115.y);
          P float v8170 = v669 - asfloat(L8115.x);
          P float v8178 = mad(asfloat(L8115.z), sqrt(mad(v8170, v8170, v8168 * v8168)), (-0.0f) - asfloat(L8115.w));
          P float v8182 = saturate(select(v8178 == 0.0f, 0.0f, v8178 * (1.0f / (1.0f - asfloat(L8115.w)))));
          v8188 = select(f43_, float(1.0f), mad(v8182 * v8182, mad(-2.0f, v8182, 3.0f), 0.0001f));
          // 8187
          P float v8192 = asfloat(L8143.y) * (v8162 * v4321);
          v8203 = v8192;
          v8204 = mad((asfloat(L8143.z) * (v8160 * v4318)) * v8158, v8188, v8104);
          v8205 = mad(v8192 * v8158, v8188, v8103);
          v8206 = mad((asfloat(L8143.x) * (v8164 * v4322)) * v8158, v8188, v8102);
        }
        // 8202
        P float v8207 = mad(v8206, v543, v4315);
        P float v8209 = mad(v8205, v542, v4316);
        P float v8210 = mad(v8204, v541, v4314);
        [branch] if ((L667.y & 0x400020u) == 0u) {
          // 13262
          v13264 = asuint(v8210);
          v13265 = asuint(v8207);
          v13266 = v8209;
          v13267 = v541;
          v13268 = v542;
          v13269 = v543;
          v13270 = v8203;
        } else {
          P float v10503, v10504, v10505, v10506, v10507, v10508, v13239, v13240, v13241, v13242, v13243, v13244;
          // 8214
          P bool v8216 = v315 > 0.0f;
          P float v8219 = asfloat(v587) - v592;
          P bool v8221 = select(v672, v662, 0.0f) > 0.0f;
          P float v8222 = v129 - asfloat(L36.x);
          P float v8223 = v130 - asfloat(L36.y);
          P float v8231 = max(0.0001f, select(v8219 == 0.0f, 0.0f, v8219 * (select(and(or(v8216, v315 < 0.0f), true), 1.0f / v315, 0.0f))));
          [branch] if ((L667.y & 32u) == 0u) {
            // 10501
            v10503 = 0.0f;
            v10504 = 1.0f;
            v10505 = 1.0f;
            v10506 = 1.0f;
            v10507 = 0.0f;
            v10508 = 0.0f;
          } else {
            P float v10328, v10329, v10330, v10331, v10332, v10333, v10486, v10487, v10488, v10489, v10490, v10491;
            // 8232
            P float v8236 = sqrt(mad(v131, v131, mad(v129, v129, v130 * v130)));
            v10328 = hazeT.z;
            v10329 = hazeS.x;
            v10330 = hazeT.y;
            v10331 = hazeS.z;
            v10332 = hazeT.x;
            v10333 = hazeS.y;
            // 10327
            uint4 L10334 = b129[161u];
            P float v10341 = max(0.05f, saturate(mad(v552, asfloat(L10334.x), asfloat(L10334.y))));
            P float v10342 = v10341 * v10332;
            P float v10343 = v10341 * v10330;
            P float v10344 = v10341 * v10328;
            uint4 L10345 = b129[135u];
            P bool c10327 = and(v8236 >= (abs(asfloat(L10345.x))), true);
            [branch] if (c10327) {
              // 10484
              v10486 = v10344;
              v10487 = v10329;
              v10488 = v10343;
              v10489 = v10331;
              v10490 = v10342;
              v10491 = v10333;
            } else {
              P float v10478, v10479, v10480, v10481, v10482, v10483;
              // 10351
              P float v10352 = abs(v317);
              P float v10353 = abs(v310);
              P float v10354 = abs(v315);
              P bool v10357 = and(v10354 >= v10352, v10354 >= v10353);
              P bool v10358 = v10353 >= v10352;
              P bool v10362 = v315 < 0.0f;
              P bool v10363 = v317 < 0.0f;
              P bool v10368 = v310 < 0.0f;
              P float v10369 = (-0.0f) - v310;
              P float v10374 = 1.0f / (abs((select(v10357, v315, select(v10358, v310, v317))) * 2.0f));
              P float v10384 = mad(((select(v10357, select(v10362, v650, v317), select(v10358, v317, select(v10363, v315, v654)))) * v10374) + 1.5f, 2.0f, -3.0f);
              P float v10385 = mad(((select(v10357, v10369, select(v10358, select(v10368, v654, v315), v10369))) * v10374) + 1.5f, 2.0f, -3.0f);
              P float v10386 = (-0.0f) - v10384;
              P float v10387 = (-0.0f) - v10385;
              P uint v10388 = uint(select(v10357, select(v10362, 5.0f, 4.0f), select(v10358, select(v10368, 3.0f, 2.0f), select(v10363, 1.0f, 0.0f))));
              P bool v10389 = v10388 == 1u;
              P bool v10391 = v10388 == 2u;
              P bool v10392 = v10388 == 3u;
              P bool v10394 = v10388 == 4u;
              P bool v10397 = v10388 == 5u;
              P float v10398 = select(v10397, v10386, select(or(v10394, or(v10392, v10391)), v10384, select(v10389, -1.0f, 1.0f)));
              P float v10402 = select(or(v10397, v10394), v10387, select(v10392, -1.0f, select(v10391, 1.0f, v10387)));
              P float v10407 = select(v10397, -1.0f, select(v10394, 1.0f, select(v10392, v10387, select(v10391, v10385, select(v10389, v10384, v10386)))));
              P float4 L10408 = t20.SampleLevel(s2, float3(v10398, v10402, v10407), 0.0f);
              uint2 L10413 = t2.Load2(v21 + 600u);
              uint4 L10416 = b129[145u];
              uint4 L10418 = b129[62u];
              P float v10421 = v8223 - asfloat(L10413.y);
              P float v10422 = v670 - asfloat(L10413.y);
              P float v10423 = v8222 - asfloat(L10413.x);
              P float v10424 = v669 - asfloat(L10413.x);
              P float v10426 = asfloat(L10416.z) + v592;
              P float v10429 = asfloat(L10416.z) + v653;
              uint L10433 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
              P float v10447 = (((sqrt(mad(v10426, v10426, mad(v10423, v10423, v10421 * v10421)))) - asfloat(L10416.z)) - asfloat(L10418.x)) * asfloat(L10418.z);
              P float v10449 = (((sqrt(mad(v10429, v10429, mad(v10424, v10424, v10422 * v10422)))) - asfloat(L10416.z)) - asfloat(L10418.x)) * asfloat(L10418.z);
              P bool v10451 = saturate(v10447) > 0.0f;
              P float v10453 = asfloat(L10433) * L10408.x;
              P float v10454 = asfloat(L10433) * L10408.y;
              P float v10455 = asfloat(L10433) * L10408.z;
              P bool c10351 = select(saturate(v10449) > 0.0f, v10451, !v10451);
              bool f44_ = c10351;
              P float4 L10459 = t21.SampleLevel(s2, float3(v10398, v10402, v10407), 0.0f);
              P bool v10471 = and(v10451, true);
              v10478 = select(f44_, v10344, L10459.z * v10344);
              v10479 = select(f44_, v10329, select(v10471, mad(L10459.x, v10329, v10453), mad(v10453, v10342, v10329)));
              v10480 = select(f44_, v10343, L10459.y * v10343);
              v10481 = select(f44_, v10331, select(v10471, mad(L10459.z, v10331, v10455), mad(v10455, v10344, v10331)));
              v10482 = select(f44_, v10342, L10459.x * v10342);
              v10483 = select(f44_, v10333, select(v10471, mad(L10459.y, v10333, v10454), mad(v10454, v10343, v10333)));
              // 10477
              v10486 = v10478;
              v10487 = v10479;
              v10488 = v10480;
              v10489 = v10481;
              v10490 = v10482;
              v10491 = v10483;
            }
            // 10485
            v10503 = v10489 * v1754;
            v10504 = mad((-1.0f) + v10490, v1754, 1.0f);
            v10505 = mad((-1.0f) + v10486, v1754, 1.0f);
            v10506 = mad((-1.0f) + v10488, v1754, 1.0f);
            v10507 = v10487 * v1754;
            v10508 = v10491 * v1754;
          }
          // 10502
          P bool v10512 = !v599;
          P bool v10515 = select(v724, !and(v599, v559), v10512);
          [branch] if (select(((L667.y >> 22u) & 1u) == 1u, select(v8221, false, v10515), true)) {
            // 13237
            v13239 = 0.0f;
            v13240 = 1.0f;
            v13241 = 1.0f;
            v13242 = 1.0f;
            v13243 = 0.0f;
            v13244 = 0.0f;
          } else {
            P float v10534, v10535, v11289, v11290, v11291, v11292, v11294, v11295, v11296, v11297, v11298, v11299;
            P float v11908, v11909, v11910, v12791, v12792, v12793, v12861, v12862, v12863, v12864, v13194, v13195;
            P float v13196;
            P uint v10666, v10667, v10668, v10669, v10670, v10671, v10701, v10702, v10703, v10704, v10705, v10706;
            P uint v10752, v10753, v10754, v10755, v10756, v10757, v10864, v10865, v10866, v10867, v10868, v11293;
            P uint v10878, v10879, v10880;
            // 10518
            P bool v10521 = and(v8221, select(v724, select(v599, false, v559), v10512));
            bool f45_ = v10521;
            v10534 = select(f45_, select(true, v8231, 0.0f), float(0.0f));
            v10535 = select(f45_, select(true, max(0.0001f, v552 - v8231), 0.0f), select(and(v8216, select(v8221, true, select(v724, v1717, v599))), min(v552, v8231), v552));
            // 10533
            P float v10536 = mad(v10534, v317, v8222);
            P float v10537 = mad(v10534, v310, v8223);
            P float v10538 = mad(v10534, v315, v592);
            uint4 L10539 = b129[115u];
            uint4 L10544 = b129[116u];
            uint4 L10548 = b129[117u];
            bool f46_ = (L10539.w & 8u) == 0u;
            uint4 L10555 = b133[0u];
            uint4 L10560 = b133[1u];
            P float v10568 = v10536 - asfloat(L10560.x);
            P float v10572 = v10536 - asfloat(L10555.x);
            P float v10583 = select(v10568 == 0.0f, 0.0f, v10568 * (1.0f / asfloat(L10560.z)));
            P float v10589 = mad((-0.0f) - (v10537 - asfloat(L10560.y)), 1.0f / asfloat(L10560.w), 1.0f);
            P float v10592 = select(v10572 == 0.0f, 0.0f, v10572 * (1.0f / asfloat(L10555.z)));
            P float v10594 = mad((-0.0f) - (v10537 - asfloat(L10555.y)), 1.0f / asfloat(L10555.w), 1.0f);
            P float4 L10595 = t30.SampleLevel(s2, float2(v10583, v10589), 0.0f);
            P float4 L10600 = t29.SampleLevel(s2, float2(v10592, v10594), 0.0f);
            P float4 L10605 = t31.SampleLevel(s2, float2(v10583, v10589), 0.0f);
            P float4 L10610 = t28.SampleLevel(s2, float2(v10592, v10594), 0.0f);
            P float v10619 = abs((mad(-0.5f, asfloat(L10560.z), v10536)) - asfloat(L10560.x));
            P float v10624 = abs((mad(-0.5f, asfloat(L10560.w), v10537)) - asfloat(L10560.y));
            P float v10629 = max(saturate(select(v10619 == 0.0f, 0.0f, v10619 * (1.0f / (asfloat(L10560.z) * 0.5f)))), saturate(select(v10624 == 0.0f, 0.0f, v10624 * (1.0f / (asfloat(L10560.w) * 0.5f)))));
            P float v10632 = saturate(5.0000005f * ((-0.8f) + v10629));
            P float v10635 = (v10632 * v10632) * mad(-2.0f, v10632, 3.0f);
            P float v10646 = mad(v10635, L10600.w - L10595.w, L10595.w);
            P float v10649 = mad(v10635, L10610.w - L10605.w, L10605.w);
            v10666 = select(f46_, L10539.z, asuint(mad(v10635, L10600.z - L10595.z, L10595.z) * v10646));
            v10667 = select(f46_, L10539.y, asuint(mad(v10635, L10600.y - L10595.y, L10595.y) * v10646));
            v10668 = select(f46_, L10539.x, asuint(mad(v10635, L10600.x - L10595.x, L10595.x) * v10646));
            v10669 = select(f46_, L10544.y, asuint(mad(v10635, L10610.y - L10605.y, L10605.y) * v10649));
            v10670 = select(f46_, L10544.z, asuint(mad(v10635, L10610.z - L10605.z, L10605.z) * v10649));
            v10671 = select(f46_, L10544.x, asuint(mad(v10635, L10610.x - L10605.x, L10605.x) * v10649));
            // 10665
            bool f47_ = (L10539.w & 40u) != 40u;
            v10701 = select(f47_, v10666, asuint(asfloat(L10539.z) * asfloat(v10666)));
            v10702 = select(f47_, v10667, asuint(asfloat(L10539.y) * asfloat(v10667)));
            v10703 = select(f47_, v10668, asuint(asfloat(L10539.x) * asfloat(v10668)));
            v10704 = select(f47_, v10669, asuint(asfloat(L10544.y) * asfloat(v10669)));
            v10705 = select(f47_, v10670, asuint(asfloat(L10544.z) * asfloat(v10670)));
            v10706 = select(f47_, v10671, asuint(asfloat(L10544.x) * asfloat(v10671)));
            // 10700
            bool f48_ = (L10539.w & 16u) == 0u;
            uint4 L10710 = b129[112u];
            uint4 L10715 = b129[113u];
            v10752 = select(f48_, v10701, asuint(mad(asfloat(L10710.w), asfloat(L10710.z) - asfloat(v10701), asfloat(v10701))));
            v10753 = select(f48_, v10702, asuint(mad(asfloat(L10710.w), asfloat(L10710.y) - asfloat(v10702), asfloat(v10702))));
            v10754 = select(f48_, v10703, asuint(mad(asfloat(L10710.w), asfloat(L10710.x) - asfloat(v10703), asfloat(v10703))));
            v10755 = select(f48_, v10704, asuint(mad(asfloat(L10710.w), asfloat(L10715.y) - asfloat(v10704), asfloat(v10704))));
            v10756 = select(f48_, v10705, asuint(mad(asfloat(L10710.w), asfloat(L10715.z) - asfloat(v10705), asfloat(v10705))));
            v10757 = select(f48_, v10706, asuint(mad(asfloat(L10710.w), asfloat(L10715.x) - asfloat(v10706), asfloat(v10706))));
            // 10751
            P float v10761 = max(asfloat(v10755), asfloat(v10753));
            P float v10762 = select(v599, -1.0f, 1.0f);
            P float v10765 = mad(v317, v317, v310 * v310);
            P float v10766 = mad((-2.0f) * v10762, v315 * v10762, v315);
            P float v10767 = asfloat(L36.y) + v10537;
            P float v10769 = asfloat(L36.z) + v10538;
            P float v10772 = v10766 + select(v599, -0.3f, 0.3f);
            P uint v10775 = ((asuint(v10767) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
            P uint v10778 = ((asuint(v10769) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
            P float v10781 = rsqrt(max(mad(v10772, v10772, v10765), 1.1754944e-38f));
            P float v10782 = v10781 * v317;
            P float v10784 = v10781 * v310;
            P float v10786 = v10781 * v10772;
            P float v10787 = abs(v10782);
            P float v10788 = abs(v10784);
            P float v10794 = asfloat(L36.x) + v10536;
            P float v10799 = min(v10787, v10788) * (1.0f / ((5.421011e-20f) + max(v10787, v10788)));
            P uint v10801 = v10778 & 0xffffffu;
            P uint v10803 = ((v10775 & 0xffffffu) * v10801) + (((asuint(v10794) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
            P uint v10805 = v10803 & 0xffffffu;
            P uint v10807 = (v10805 * v10801) + v10775;
            P uint v10812 = (v10805 * (v10807 & 0xffffffu)) + v10778;
            P float v10817 = mad(mad(mad(mad(v10799, -0.025139097f, 0.041903883f), v10799, 0.08817707f), v10799, -0.24733374f), v10799, 0.0061572017f);
            P uint v10818 = (v10807 >> 12u) ^ v10807;
            P uint v10819 = (v10812 >> 12u) ^ v10812;
            P float v10823 = mad(v10817, v10799, 0.63622653f);
            P uint v10825 = v10819 & 0xffffffu;
            P uint v10827 = ((v10818 & 0xffffffu) * v10825) + ((v10803 >> 12u) ^ v10803);
            P float v10828 = sqrt(1.0f - abs(v10786));
            P uint v10834 = v10827 & 0xffffffu;
            P bool v10837 = select(v724, v1717, v599);
            P bool v10838 = select(v8221, true, v10837);
            P uint v10841 = ((v10834 * v10825) + v10818) & 0xffffffu;
            P float v10846 = select(and(v10787 < v10788, v10838), mad((-0.0f) - v10823, v10799, 0.99999595f), mad(v10823, v10799, 4.0675855e-06f));
            P float v10847 = (-0.0f) - v10846;
            P float v10848 = mad(v10828, v10847, v10828);
            P bool v10854 = and(v10786 < 0.0f, v10838);
            P float v10856 = float(((v10834 * v10841) + v10819) & 0xffffffu);
            P float v10857 = (5.9604645e-08f) * float(v10841);
            P uint v10859 = asuint(v10846 * v10828);
            P uint v10862 = (select(v10854, asuint(mad(v10847, v10828, 1.0f)), asuint(v10848))) ^ (asuint(v10782) & 0x80000000u);
            v10864 = 0u;
            v10865 = 0u;
            v10866 = asuint(mad(asfloat(L1756.w), v10794, asfloat(L1756.x)));
            v10867 = asuint(mad(asfloat(L1756.w), v10767, asfloat(L1756.y)));
            v10868 = asuint(mad(asfloat(L1762), v10769, asfloat(L1756.z)));
            [loop] for (;;) {
              // 10863
              v10878 = v10866 & 0x7fffffffu;
              v10879 = v10867 & 0x7fffffffu;
              v10880 = v10868 & 0x7fffffffu;
              P bool v10884 = or(v1827 <= v10865, and(and((abs(asfloat(v10868))) < 1.0f, (abs(asfloat(v10867))) < 1.0f), (abs(asfloat(v10866))) < 1.0f));
              [branch] if (!v10884) {
                // 13213
                P uint v13214 = v10865 + 1u;
                P uint v13215 = v13214 << 4u;
                uint4 L13220 = t2.Load4(min(v13215 + 1588u, v23) + v22);
                uint L13227 = t2.Load(min(v13215 + 1680u, v23) + v22);
                P uint v13235 = v10864 + 1u;
                [branch] if (v13235 < 4096u) {
                  v10864 = v13235;
                  v10865 = v13214;
                  v10866 = asuint(mad(asfloat(L13220.w), v10794, asfloat(L13220.x)));
                  v10867 = asuint(mad(asfloat(L13220.w), v10767, asfloat(L13220.y)));
                  v10868 = asuint(mad(asfloat(L13227), v10769, asfloat(L13220.z)));
                } else {
                  return;
                }
              } else {
                break;
              }
            }
            // 10886
            P float v10897 = max(asfloat(v10757), asfloat(v10754));
            P uint v10898 = (select(v10854, asuint(1.0f - v10848), v10859)) ^ (asuint(v10784) & 0x80000000u);
            P uint v10902 = uint(float(v10865));
            P float v10913 = max(0.0f, mad(v1823, mad(asfloat(v10866), 0.5f, 0.5f), -0.5f));
            P float v10914 = max(0.0f, mad(v1824, mad(asfloat(v10868), 0.5f, 0.5f), -0.5f));
            P float v10915 = max(0.0f, mad(v1823, mad(asfloat(v10867), 0.5f, 0.5f), -0.5f));
            P float v10919 = max(asfloat(v10756), asfloat(v10752));
            P float v10920 = floor(v10913);
            P float v10921 = floor(v10914);
            P float v10922 = frac(v10914);
            P float v10924 = select(v10922 >= 1.0f, 0.99999994f, v10922);
            P float v10925 = floor(v10915);
            P float v10926 = frac(v10915);
            P float v10929 = frac(v10913);
            P bool v10932 = ((5.9604645e-08f) * v10856) < v10924;
            P bool v10935 = and(v10932, v10838);
            P uint v10936 = select(v10935, 1u, 0u);
            P uint v10938 = select(and(v10857 < select(v10926 >= 1.0f, 0.99999994f, v10926), v10838), 1u, 0u);
            P uint v10940 = select(and(((5.9604645e-08f) * float(v10827 & 0xffffffu)) < select(v10929 >= 1.0f, 0.99999994f, v10929), v10838), 1u, 0u);
            P uint v10943 = v10938 ^ 1u;
            P bool v10948 = select(((select(v10935, 1.0f, 0.0f) - v10924) * v10762) < 0.0f, select(v10932, false, v10838), v10935);
            P bool v10954 = and(((select(v10948, 1.0f, 0.0f) - v10924) * v10762) < 0.0f, v10838);
            P uint v10955 = select(v10954, v10936, select(v10948, 1u, 0u));
            P uint v10956 = v10936 ^ 1u;
            P bool v10961 = ((float(v10955) - v10924) * v10762) < 0.0f;
            P bool v10962 = and(v10961, v10838);
            P uint v10966 = select(v10962, v10956, v10955);
            P bool v10971 = and(((float(v10966) - v10924) * v10762) < 0.0f, v10838);
            P uint v10972 = select(v10971, v10943, select(v10962, v10938, select(v10954, v10943, v10938)));
            P uint v10973 = select(v10971, v10940, select(select(v10961, v10838, v10954), v10940 ^ 1u, v10940));
            P uint v10974 = select(v10971, v10956, v10966);
            P float v10975 = select(and(v1827 == v10902, v10838), max(max(asfloat(v10878), asfloat(v10879)), asfloat(v10880)), 0.0f);
            P bool v10976 = v10975 < 1.0f;
            [branch] if (!v10976) {
              // 11287
              v11289 = 0.0f;
              v11290 = 0.0f;
              v11291 = 0.0f;
              v11292 = 0.0f;
              v11293 = 0u;
              v11294 = 0.0f;
              v11295 = 0.0f;
              v11296 = 0.0f;
              v11297 = 0.0f;
              v11298 = 0.0f;
              v11299 = 0.0f;
            } else {
              P uint v11094, v11264;
              P float v11095, v11096, v11097, v11098, v11099, v11100, v11101, v11102, v11263, v11265, v11266, v11267;
              P float v11268, v11269, v11270, v11271, v11272, v11273;
              // 10978
              P uint v10979 = asuint(int(v10920));
              P uint v10980 = asuint(int(v10925));
              P uint v10981 = L1814.x - 1u;
              P uint v10982 = asuint(int(v10921));
              P uint v10983 = v10973 + v10979;
              P uint v10984 = v10972 + v10980;
              P uint v10986 = v10974 + v10982;
              P uint v10987 = L1814.y - 1u;
              P uint v10989 = select(asint(v10983) < 0, v10983, 0u);
              P uint v10991 = select(asint(v10983) > 0, v10983, 0u);
              P uint v10993 = select(asint(v10991) < asint(v10981), v10991, v10981);
              P uint v10997 = select(asint(v10984) < 0, v10984, 0u);
              P uint v10999 = select(asint(v10984) > 0, v10984, 0u);
              P uint v11001 = select(asint(v10999) < asint(v10981), v10999, v10981);
              P uint v11006 = select(asint(v10986) < 0, v10986, 0u);
              P uint v11008 = select(asint(v10986) > 0, v10986, 0u);
              P uint v11010 = select(asint(v11008) < asint(v10987), v11008, v10987);
              P uint v11015 = ((L1814.x * L1814.x) * L1814.y) * v10902;
              P uint v11017 = (L1814.y * (select(asint(v10997) > asint(v11001), v10997, v11001))) + (select(asint(v11006) > asint(v11010), v11006, v11010));
              P uint v11020 = min((v11017 + ((L1814.y * (select(asint(v10989) > asint(v10993), v10989, v10993))) * L1814.x)) + v11015, 0x7ffffffu);
              P float4 L11021 = t9.Load(v11020);
              P float4 L11024 = t11.Load(v11020);
              P uint v11027 = (asuint(L11021.x) >> 29u) & 1u;
              P uint v11032 = asuint(L11021.x) & 0x1ffffu;
              P float v11034 = select(and(L11024.x > 0.0f, v10838), 1.0f, 0.0f);
              P float v11038 = select(and(v11027 == 0u, and(L11024.x < 1.0f, v10838)), 1.0f, 0.0f);
              bool f49_ = or(v11027 == 1u, asuint(L11021.x) == 0xffffffffu);
              uint L11056 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
              uint2 L11059 = t2.Load2(v21 + 1748u);
              uint2 L11068 = t4.Load2((v11032 * 56u) + ((L18.x >> 20u) & 12u));
              P float4 L11075 = t12.SampleLevel(s1, float2(asfloat(L11059.x) * ((mad(asfloat(v10862), 4.0f, 4.0f)) + (float(((asuint(L11021.x) & 127u) * 10u) | 1u))), asfloat(L11059.y) * ((mad(asfloat(v10898), 4.0f, 4.0f)) + (float(((v11032 >> 7u) * 10u) | 1u)))), 0.0f);
              v11094 = select(f49_, uint(0u), v11032);
              v11095 = select(f49_, float(0.0f), float(1.0f));
              v11096 = select(f49_, float(0.0f), v11034);
              v11097 = select(f49_, float(0.0f), asfloat(L11056) * (f16tof32(L11068.y) * 0.88622755f));
              v11098 = select(f49_, float(0.0f), asfloat(L11056) * (f16tof32(L11068.x >> 16u) * 0.88622755f));
              v11099 = select(f49_, float(0.0f), asfloat(L11056) * L11075.z);
              v11100 = select(f49_, float(0.0f), asfloat(L11056) * L11075.y);
              v11101 = select(f49_, float(0.0f), asfloat(L11056) * L11075.x);
              v11102 = select(f49_, float(0.0f), asfloat(L11056) * (f16tof32(L11068.x) * 0.88622755f));
              // 11093
              P bool c11093 = !(v11095 < 0.01f);
              [branch] if (c11093) {
                // 11261
                v11263 = v11034;
                v11264 = v11094;
                v11265 = v11038;
                v11266 = v11095;
                v11267 = v11096;
                v11268 = v11097;
                v11269 = v11098;
                v11270 = v11099;
                v11271 = v11100;
                v11272 = v11101;
                v11273 = v11102;
              } else {
                P uint v11111, v11112, v11114, v11242;
                P float v11113, v11115, v11116, v11117, v11118, v11119, v11120, v11121, v11122, v11123, v11241, v11243;
                P float v11244, v11245, v11246, v11247, v11248, v11249, v11250, v11251;
                // 11105
                P float v11107 = mad(asfloat(v10862), 4.0f, 4.0f);
                P float v11109 = mad(asfloat(v10898), 4.0f, 4.0f);
                v11111 = 0u;
                v11112 = 0u;
                v11113 = v11034;
                v11114 = v11094;
                v11115 = v11038;
                v11116 = v11095;
                v11117 = v11096;
                v11118 = v11097;
                v11119 = v11098;
                v11120 = v11099;
                v11121 = v11100;
                v11122 = v11101;
                v11123 = v11102;
                [loop] for (;;) {
                  // 11110
                  P uint v11124 = v11112 >> 2u;
                  P uint v11126 = (v11112 >> 1u) & 1u;
                  P uint v11127 = v11112 & 1u;
                  P bool v11128 = v11124 != v10973;
                  P bool v11129 = v11126 != v10972;
                  P bool v11130 = v11127 != v10974;
                  bool f51_ = !(or(or(v11130, v11129), v11128));
                  P uint v11135 = v11124 + v10979;
                  P uint v11136 = v11126 + v10980;
                  P uint v11137 = v11127 + v10982;
                  P uint v11139 = select(asint(v11135) < 0, v11135, 0u);
                  P uint v11141 = select(asint(v11135) > 0, v11135, 0u);
                  P uint v11143 = select(asint(v11141) < asint(v10981), v11141, v10981);
                  P uint v11147 = select(asint(v11136) < 0, v11136, 0u);
                  P uint v11149 = select(asint(v11136) > 0, v11136, 0u);
                  P uint v11151 = select(asint(v11149) < asint(v10981), v11149, v10981);
                  P uint v11155 = select(asint(v11137) < 0, v11137, 0u);
                  P uint v11157 = select(asint(v11137) > 0, v11137, 0u);
                  P uint v11159 = select(asint(v11157) < asint(v10987), v11157, v10987);
                  P uint v11165 = (L1814.y * (select(asint(v11147) > asint(v11151), v11147, v11151))) + (select(asint(v11155) > asint(v11159), v11155, v11159));
                  P uint v11168 = min((v11165 + ((L1814.y * (select(asint(v11139) > asint(v11143), v11139, v11143))) * L1814.x)) + v11015, 0x7ffffffu);
                  P float4 L11169 = t9.Load(v11168);
                  P float4 L11172 = t11.Load(v11168);
                  P uint v11175 = (asuint(L11169.x) >> 29u) & 1u;
                  P uint v11180 = asuint(L11169.x) & 0x1ffffu;
                  P bool v11182 = or(v11130, or(v11129, v11128));
                  P float v11184 = select(and(L11172.x > 0.0f, v11182), 1.0f, 0.0f);
                  P float v11188 = select(and(v11175 == 0u, and(L11172.x < 1.0f, v11182)), 1.0f, 0.0f);
                  bool f50_ = or(v11175 == 1u, asuint(L11169.x) == 0xffffffffu);
                  uint2 L11203 = t4.Load2((v11180 * 56u) + ((L18.x >> 20u) & 12u));
                  uint L11211 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                  uint2 L11214 = t2.Load2(v21 + 1748u);
                  P float4 L11221 = t12.SampleLevel(s1, float2(asfloat(L11214.x) * (v11107 + (float(((asuint(L11169.x) & 127u) * 10u) | 1u))), asfloat(L11214.y) * (v11109 + (float(((v11180 >> 7u) * 10u) | 1u)))), 0.0f);
                  v11241 = select(f51_, v11113, v11184);
                  v11242 = select(f51_, v11114, select(f50_, uint(0u), v11180));
                  v11243 = select(f51_, v11115, v11188);
                  v11244 = select(f51_, v11116, select(f50_, float(0.0f), float(1.0f)));
                  v11245 = select(f51_, v11117, select(f50_, float(0.0f), v11184));
                  v11246 = select(f51_, v11118, select(f50_, float(0.0f), asfloat(L11211) * (f16tof32(L11203.y) * 0.88622755f)));
                  v11247 = select(f51_, v11119, select(f50_, float(0.0f), asfloat(L11211) * (f16tof32(L11203.x >> 16u) * 0.88622755f)));
                  v11248 = select(f51_, v11120, select(f50_, float(0.0f), asfloat(L11211) * L11221.z));
                  v11249 = select(f51_, v11121, select(f50_, float(0.0f), asfloat(L11211) * L11221.y));
                  v11250 = select(f51_, v11122, select(f50_, float(0.0f), asfloat(L11211) * L11221.x));
                  v11251 = select(f51_, v11123, select(f50_, float(0.0f), asfloat(L11211) * (f16tof32(L11203.x) * 0.88622755f)));
                  // 11240
                  P uint v11252 = v11112 + 1u;
                  P bool c11240 = !or(v11252 > 7u, v11244 >= 0.01f);
                  [branch] if (c11240) {
                    // 11258
                    P uint v11259 = v11111 + 1u;
                    [branch] if (v11259 < 4096u) {
                      v11111 = v11259;
                      v11112 = v11252;
                      v11113 = v11241;
                      v11114 = v11242;
                      v11115 = v11243;
                      v11116 = v11244;
                      v11117 = v11245;
                      v11118 = v11246;
                      v11119 = v11247;
                      v11120 = v11248;
                      v11121 = v11249;
                      v11122 = v11250;
                      v11123 = v11251;
                    } else {
                      return;
                    }
                  } else {
                    break;
                  }
                }
                // 11257
                v11263 = v11241;
                v11264 = v11242;
                v11265 = v11243;
                v11266 = v11244;
                v11267 = v11245;
                v11268 = v11246;
                v11269 = v11247;
                v11270 = v11248;
                v11271 = v11249;
                v11272 = v11250;
                v11273 = v11251;
              }
              // 11262
              P float v11276 = select(and(v11266 > 0.01f, v10838), 1.0f, 0.0f);
              P float v11280 = select(and(v11265 > 0.01f, v10838), 1.0f, 0.0f);
              v11289 = v11276 * v11268;
              v11290 = v11276 * v11269;
              v11291 = v11276 * v11273;
              v11292 = v11263;
              v11293 = v11264;
              v11294 = v11276 * v11270;
              v11295 = v11276 * v11271;
              v11296 = v11276 * v11272;
              v11297 = v11280 * v11267;
              v11298 = v11276;
              v11299 = v11280;
            }
            // 11288
            P bool v11304 = and(v11299 == 0.0f, v10838);
            P float v11311 = select(and(v10975 > 1.0f, v11304), saturate(19.999996f * ((-0.95f) + v10975)), select(v11304, 0.0f, select(and(v11298 == 0.0f, v10838), v11292, v11297)));
            [branch] if (v10837) {
              // 11906
              v11908 = 0.0f;
              v11909 = 0.0f;
              v11910 = 0.0f;
            } else {
              P float v11346, v11893, v11894, v11895;
              // 11312
              P bool v11313 = and(v8221, true);
              P bool v11314 = and(v10976, v11313);
              P bool v11315 = WaveActiveAnyTrue(v11314);
              bool f52_ = v11315;
              P uint v11317 = v11293 >> 7u;
              uint2 L11330 = t2.Load2(v21 + 1748u);
              P float4 L11339 = t14.SampleLevel(s2, float2(asfloat(L11330.x) * ((mad(asfloat(v10862), 4.0f, 4.0f)) + (float(((v11293 & 127u) * 10u) | 1u))), asfloat(L11330.y) * ((mad(asfloat(v10898), 4.0f, 4.0f)) + (float(((v11317 << 3u) + (v11317 << 1u)) | 1u)))), 0.0f);
              v11346 = select(f52_, select(v11314, saturate(0.001f * ((-1e+03f) + L11339.x)), 1.0f), float(1.0f));
              // 11345
              P bool v11348 = and(v11346 < 1.0f, true);
              P float v11349 = 1.0f - v11346;
              P float v11351 = select(v11348, v11349 * v11296, 0.0f);
              P float v11353 = select(v11348, v11349 * v11295, 0.0f);
              P float v11355 = select(v11348, v11349 * v11294, 0.0f);
              P bool c11345 = !(v11346 > 0.0f);
              [branch] if (c11345) {
                // 11891
                v11893 = v11351;
                v11894 = v11355;
                v11895 = v11353;
              } else {
                P float v11499, v11500, v11502, v11884, v11886;
                P uint v11501, v11885;
                // 11358
                uint4 L11359 = b129[145u];
                uint4 L11361 = b129[62u];
                P float v11365 = asfloat(L11359.z) + v10538;
                P float v11366 = v11365 * v11365;
                P bool v11367 = v10766 < 0.0f;
                [branch] if (!v11367) {
                  // 11497
                  v11499 = v10766;
                  v11500 = v11366;
                  v11501 = v10898;
                  v11502 = v11292;
                } else {
                  P float v11493, v11494, v11496;
                  P uint v11495;
                  // 11369
                  P float v11370 = (-0.0f) - v10766;
                  P float v11372 = max(0.0f, v10538);
                  P float v11375 = select(v11372 == 0.0f, 0.0f, v11372 * (1.0f / v11370));
                  P uint v11377 = L18.x & 12u;
                  uint2 L11379 = t129r.Load2(v11377 + 1772u);
                  uint2 L11383 = t129r.Load2(v11377 + 1760u);
                  uint2 L11389 = t2.Load2(v21 + 600u);
                  P float4 L11393 = t26.SampleLevel(s2, float2(mad(asfloat(L11383.x), mad(v11375, v317, v10536), asfloat(L11379.x)), mad(asfloat(L11383.y), mad(v11375, v310, v10537), asfloat(L11379.y))), 0.0f);
                  P float v11397 = v10537 - asfloat(L11389.y);
                  P float v11398 = v10536 - asfloat(L11389.x);
                  uint L11402 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                  P float v11411 = (((sqrt(mad(v11398, v11398, mad(v11397, v11397, v11366)))) - asfloat(L11359.z)) - asfloat(L11361.x)) * asfloat(L11361.z);
                  P float v11413 = asfloat(L11402) * L11393.x;
                  P float v11414 = asfloat(L11402) * L11393.y;
                  P float v11416 = asfloat(L11402) * L11393.z;
                  P bool c11369 = !(saturate(v11411) > 0.0f);
                  [branch] if (c11369) {
                    // 11491
                    v11493 = v10766;
                    v11494 = v11413;
                    v11495 = asuint(v11414);
                    v11496 = v11416;
                  } else {
                    // 11419
                    P float v11420 = abs(v317);
                    P float v11421 = abs(v310);
                    P float v11422 = abs(v10766);
                    P bool v11425 = and(v11422 >= v11420, v11422 >= v11421);
                    P bool v11426 = v11421 >= v11420;
                    P bool v11430 = v310 < 0.0f;
                    P float v11431 = (-0.0f) - v310;
                    P bool v11435 = v10766 < 0.0f;
                    P bool v11436 = v317 < 0.0f;
                    P float v11442 = 1.0f / (abs((select(v11425, v10766, select(v11426, v310, v317))) * 2.0f));
                    P float v11452 = mad(((select(v11425, select(v11435, v650, v317), select(v11426, v317, select(v11436, v10766, v11370)))) * v11442) + 1.5f, 2.0f, -3.0f);
                    P float v11453 = mad(((select(v11425, v11431, select(v11426, select(v11430, v11370, v10766), v11431))) * v11442) + 1.5f, 2.0f, -3.0f);
                    P float v11454 = (-0.0f) - v11452;
                    P float v11455 = (-0.0f) - v11453;
                    P uint v11456 = uint(select(v11425, select(v11435, 5.0f, 4.0f), select(v11426, select(v11430, 3.0f, 2.0f), select(v11436, 1.0f, 0.0f))));
                    P bool v11457 = v11456 == 1u;
                    P bool v11459 = v11456 == 2u;
                    P bool v11460 = v11456 == 3u;
                    P bool v11462 = v11456 == 4u;
                    P bool v11465 = v11456 == 5u;
                    P float v11466 = select(v11465, v11454, select(or(v11462, or(v11460, v11459)), v11452, select(v11457, -1.0f, 1.0f)));
                    P float v11470 = select(or(v11465, v11462), v11455, select(v11460, -1.0f, select(v11459, 1.0f, v11455)));
                    P float v11475 = select(v11465, -1.0f, select(v11462, 1.0f, select(v11460, v11455, select(v11459, v11453, select(v11457, v11452, v11454)))));
                    P float4 L11476 = t20.SampleLevel(s2, float3(v11466, v11470, v11475), 0.0f);
                    P float4 L11480 = t21.SampleLevel(s2, float3(v11466, v11470, v11475), 0.0f);
                    P float v11487 = mad(L11480.x, v11413, asfloat(L11402) * L11476.x);
                    v11493 = v11487;
                    v11494 = v11487;
                    v11495 = asuint(mad(L11480.y, v11414, asfloat(L11402) * L11476.y));
                    v11496 = mad(L11480.z, v11416, asfloat(L11402) * L11476.z);
                  }
                  // 11492
                  v11499 = v11493;
                  v11500 = v11494;
                  v11501 = v11495;
                  v11502 = v11496;
                }
                // 11498
                [branch] if (v11367) {
                  // 11882
                  v11884 = v11500;
                  v11885 = v11501;
                  v11886 = v11502;
                } else {
                  P float v11766, v11767, v11768, v11854, v11855, v11856;
                  // 11503
                  uint2 L11505 = t2.Load2(v21 + 600u);
                  P float v11508 = v10537 - asfloat(L11505.y);
                  P float v11509 = v10536 - asfloat(L11505.x);
                  P float v11519 = sqrt(mad(v10769, v10769, mad(v10794, v10794, v10767 * v10767)));
                  P float v11521 = (((sqrt(mad(v11509, v11509, mad(v11508, v11508, v11500)))) - asfloat(L11359.z)) - asfloat(L11361.x)) * asfloat(L11361.z);
                  P float v11528 = select(and(saturate(v11521) <= 0.0f, true), saturate(0.02f * ((-1e+02f) + v11519)), 0.0f);
                  P bool c11503 = !(v11528 > 0.0f);
                  [branch] if (c11503) {
                    // 11764
                    v11766 = 0.0f;
                    v11767 = 0.0f;
                    v11768 = 0.0f;
                  } else {
                    P float v11758, v11759, v11760;
                    // 11531
                    uint4 L11532 = b129[173u];
                    uint4 L11534 = b129[174u];
                    P float v11536 = float(L11532.w);
                    P float v11538 = 1.0f / v11536;
                    P float v11542 = asfloat(L11534.x) * mad(v11538, 0.5f, 1.0f);
                    P bool c11531 = or(abs(v10767) > v11542, abs(v10794) > v11542);
                    [branch] if (c11531) {
                      // 11756
                      v11758 = 0.0f;
                      v11759 = 0.0f;
                      v11760 = 0.0f;
                    } else {
                      P uint v11582;
                      // 11548
                      bool f53_ = (((asuint(v11536) >> 23u) & 255u) - 1u) <= 250u;
                      P uint v11555 = (asuint(v11536) & 0x7fffffu) | 0x800000u;
                      P float v11566 = (float(asint(v11555 * ((asuint(v11538) & 0x7fffffu) | 0x800000u)))) * (((asfloat(asuint(v11538) & 0x7fffffffu)) * (asfloat(asuint(v11536) & 0x7f800000u))) * (1.1920929e-07f));
                      P uint v11569 = asuint(v11538) - (asuint(int(round(v11566))));
                      P uint v11573 = (v11555 * ((v11569 & 0x7fffffu) | 0x800000u)) << 1u;
                      v11582 = select(f53_, (v11569 - (select(asint(v11573) > asint(v11555), 1u, 0u))) + (select(asint(v11573) < asint(0u - v11555), 1u, 0u)), asuint(v11538));
                      // 11581
                      P float v11589 = 1.0f / asfloat(L11534.x);
                      P uint v11593 = uint((4.2949668e+09f) * asfloat(v11582));
                      P float v11596 = mad(v11536, mad(v10536, v11589, 1.0f), -0.5f);
                      P float v11597 = mad(v11536, mad(v10537, v11589, 1.0f), -0.5f);
                      P uint v11599 = asuint(int(v11596));
                      P uint v11600 = asuint(int(v11597));
                      P float v11606 = frac(v11596);
                      P float v11608 = select(v11606 >= 1.0f, 0.99999994f, v11606);
                      P uint v11610 = v11599 + 1u;
                      uint64_t v11612 = uint64_t(v11593 + (uint((uint64_t(v11593) * (uint64_t((0u - L11532.w) * v11593))) >> 32ull)));
                      P uint v11620 = v11600 + 1u;
                      uint4 L11621 = b129[177u];
                      P float v11633 = frac(v11597);
                      P float v11635 = select(v11633 >= 1.0f, 0.99999994f, v11633);
                      P float v11636 = 1.0f - v11608;
                      P float v11638 = 1.0f - v11635;
                      P uint v11639 = v11600 - ((uint((uint64_t(v11600) * v11612) >> 32ull)) * L11532.w);
                      P uint v11640 = v11599 - ((uint((uint64_t(v11599) * v11612) >> 32ull)) * L11532.w);
                      P float v11642 = 1.0f / ((abs(v317) + v11499) + abs(v310));
                      P uint v11643 = v11610 - ((uint((uint64_t(v11610) * v11612) >> 32ull)) * L11532.w);
                      P uint v11650 = v11620 - ((uint((uint64_t(v11620) * v11612) >> 32ull)) * L11532.w);
                      P uint v11652 = select(and(L11532.w <= v11639, v11313), v11639 - L11532.w, v11639);
                      P uint v11655 = select(and(L11532.w <= v11640, v11313), v11640 - L11532.w, v11640);
                      P float v11658 = float(L11621.x);
                      P uint v11662 = select(and(L11532.w <= v11643, v11313), v11643 - L11532.w, v11643);
                      P uint v11670 = select(and(L11532.w <= v11650, v11313), v11650 - L11532.w, v11650);
                      P float v11674 = (mad((v317 - v310) * 0.5f, v11642, 0.5f)) * v11658;
                      P float v11677 = (-0.5f) + v11658;
                      P float v11678 = (mad((v310 + v317) * 0.5f, v11642, 0.5f)) * v11658;
                      P float v11681 = 1.0f / float(L11621.x * L11532.w);
                      P float v11685 = max(min(v11674, 0.5f), min(max(v11674, 0.5f), v11677));
                      P float v11690 = max(min(v11678, 0.5f), min(max(v11678, 0.5f), v11677));
                      P float v11696 = mad(v11658, float(asint(select(and(L11532.w <= v11652, v11313), v11652 - L11532.w, v11652))), v11685);
                      P float v11698 = mad(v11658, float(asint(select(and(L11532.w <= v11655, v11313), v11655 - L11532.w, v11655))), v11690);
                      P float v11701 = mad(v11658, float(asint(select(and(L11532.w <= v11662, v11313), v11662 - L11532.w, v11662))), v11690);
                      P float v11704 = select(v11698 == 0.0f, 0.0f, v11698 * v11681);
                      P float v11707 = select(v11696 == 0.0f, 0.0f, v11696 * v11681);
                      P float v11709 = v11638 * v11636;
                      P float v11712 = select(v11701 == 0.0f, 0.0f, v11701 * v11681);
                      uint L11716 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                      P float v11718 = v11638 * v11608;
                      P float v11719 = mad(v11658, float(asint(select(and(L11532.w <= v11670, v11313), v11670 - L11532.w, v11670))), v11685);
                      P float4 L11720 = t16.SampleLevel(s2, float2(v11704, v11707), 0.0f);
                      P float4 L11724 = t16.SampleLevel(s2, float2(v11712, v11707), 0.0f);
                      P float v11730 = select(v11719 == 0.0f, 0.0f, v11719 * v11681);
                      P float4 L11731 = t16.SampleLevel(s2, float2(v11704, v11730), 0.0f);
                      P float4 L11735 = t16.SampleLevel(s2, float2(v11712, v11730), 0.0f);
                      P float v11742 = v11636 * v11635;
                      P float v11746 = v11635 * v11608;
                      v11758 = asfloat(L11716) * (mad(L11735.z, v11746, mad(L11731.z, v11742, mad(L11724.z, v11718, L11720.z * v11709))));
                      v11759 = asfloat(L11716) * (mad(L11735.x, v11746, mad(L11731.x, v11742, mad(L11724.x, v11718, L11720.x * v11709))));
                      v11760 = asfloat(L11716) * (mad(L11735.y, v11746, mad(L11731.y, v11742, mad(L11724.y, v11718, L11720.y * v11709))));
                    }
                    // 11757
                    v11766 = v11758 * v11528;
                    v11767 = v11760 * v11528;
                    v11768 = v11759 * v11528;
                  }
                  // 11765
                  P float v11775 = select(and(v11766 == 0.0f, and(v11767 == 0.0f, and(v11768 == 0.0f, v11313))), 0.0f, v11528);
                  P bool c11765 = !(v11775 < 1.0f);
                  [branch] if (c11765) {
                    // 11852
                    v11854 = v11766;
                    v11855 = v11767;
                    v11856 = v11768;
                  } else {
                    // 11778
                    P float v11779 = abs(v317);
                    P float v11780 = abs(v310);
                    P float v11781 = abs(v11499);
                    P bool v11784 = and(v11781 >= v11779, v11781 >= v11780);
                    P bool v11785 = v11780 >= v11779;
                    P bool v11789 = v310 < 0.0f;
                    P float v11790 = (-0.0f) - v310;
                    P float v11791 = (-0.0f) - v11499;
                    P bool v11795 = v11499 < 0.0f;
                    P bool v11796 = v317 < 0.0f;
                    P float v11802 = 1.0f / (abs((select(v11784, v11499, select(v11785, v310, v317))) * 2.0f));
                    uint L11815 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                    P float v11817 = mad(((select(v11784, select(v11795, v650, v317), select(v11785, v317, select(v11796, v11499, v11791)))) * v11802) + 1.5f, 2.0f, -3.0f);
                    P float v11818 = mad(((select(v11784, v11790, select(v11785, select(v11789, v11791, v11499), v11790))) * v11802) + 1.5f, 2.0f, -3.0f);
                    P float v11819 = (-0.0f) - v11817;
                    P float v11820 = (-0.0f) - v11818;
                    P uint v11821 = uint(select(v11784, select(v11795, 5.0f, 4.0f), select(v11785, select(v11789, 3.0f, 2.0f), select(v11796, 1.0f, 0.0f))));
                    P bool v11822 = v11821 == 1u;
                    P bool v11824 = v11821 == 2u;
                    P bool v11825 = v11821 == 3u;
                    P bool v11827 = v11821 == 4u;
                    P bool v11830 = v11821 == 5u;
                    P float v11840 = select(v11830, -1.0f, select(v11827, 1.0f, select(v11825, v11820, select(v11824, v11818, select(v11822, v11817, v11819)))));
                    P float4 L11841 = t27.SampleLevel(s2, float3(select(v11830, v11819, select(or(v11827, or(v11825, v11824)), v11817, select(v11822, -1.0f, 1.0f))), select(or(v11830, v11827), v11820, select(v11825, -1.0f, select(v11824, 1.0f, v11820))), v11840), 0.0f);
                    P float v11845 = 1.0f - v11775;
                    v11854 = mad(asfloat(L11815), L11841.z * v11845, v11766);
                    v11855 = mad(asfloat(L11815), L11841.y * v11845, v11767);
                    v11856 = mad(asfloat(L11815), L11841.x * v11845, v11768);
                  }
                  // 11853
                  uint4 L11858 = t2.Load4(v21 + 1820u);
                  P uint v11863 = asuint(1.0f / asfloat(L11858.y));
                  P uint v11864 = v11863 & 0x7fffffffu;
                  P float v11874 = mad(saturate(select(v11519 == 0.0f, 0.0f, (asfloat(select(and(v11864 == 0x7f800000u, v11313), v11864, v11863))) * v11519)), 1.0f - asfloat(L11858.x), asfloat(L11858.x));
                  v11884 = asfloat(L11858.w) * (v11874 * v11856);
                  v11885 = asuint(asfloat(L11858.w) * (v11874 * v11855));
                  v11886 = asfloat(L11858.w) * (v11874 * v11854);
                }
                // 11883
                v11893 = mad(v11884, v11346, v11351);
                v11894 = mad(v11886, v11346, v11355);
                v11895 = mad(asfloat(v11885), v11346, v11353);
              }
              // 11892
              P float v11902 = saturate(0.05f * ((-2e+01f) + (sqrt(mad(v10769, v10769, mad(v10794, v10794, v10767 * v10767))))));
              v11908 = v11902 * v11893;
              v11909 = v11902 * v11894;
              v11910 = v11902 * v11895;
            }
            // 11907
            [branch] if (v10521) {
              // 12789
              v12791 = 0.0f;
              v12792 = 0.0f;
              v12793 = 0.0f;
            } else {
              P uint v11982, v12001, v12002, v12003;
              P float v12786, v12787, v12788;
              // 11911
              uint3 L11913 = t2.Load3(v21 + 1756u);
              uint3 L11918 = t2.Load3(v21 + 1784u);
              P float v11921 = v10794 - asfloat(L11913.x);
              P float v11923 = v10767 - asfloat(L11913.y);
              P float v11925 = v10769 - asfloat(L11913.z);
              P float v11935 = max(max(asfloat(asuint(v11921) & 0x7fffffffu), asfloat(asuint(v11923) & 0x7fffffffu)), asfloat(asuint(v11925) & 0x7fffffffu));
              P float v11941 = sqrt(mad(v10769, v10769, mad(v10794, v10794, v10767 * v10767)));
              P uint v11942 = uint(log2(asfloat(L11918.z) * v11935));
              P float v11946 = (0.03125f * asfloat(L11918.x)) * (float(1u << (v11942 & 31u)));
              bool f54_ = !(v11942 < 6u);
              P float v11950 = 1.0f / v11946;
              uint L11964 = t2.Load(v21 + 1772u);
              P float v11967 = float(asint(L11964));
              P uint v11977 = (((L11964 * v11942) + (uint(v11967 * (mad(select(v11921 == 0.0f, 0.0f, v11921 * v11950), 0.5f, 0.5f))))) * L11964) + (uint(v11967 * (mad(select(v11923 == 0.0f, 0.0f, v11923 * v11950), 0.5f, 0.5f))));
              v11982 = select(f54_, 0xffffffffu, (v11977 * L11964) + (uint(v11967 * (mad(select(v11925 == 0.0f, 0.0f, v11925 * v11950), 0.5f, 0.5f)))));
              // 11981
              P bool v11983 = v11982 != 0xffffffffu;
              P bool v11985 = and(v11983, v10838);
              P uint v11986 = select(v11985, v11982 << 3u, 0xffffffffu);
              [branch] if (!v11983) {
                // 11999
                v12001 = 0u;
                v12002 = 0u;
                v12003 = 0u;
              } else {
                // 11988
                P float4 L11990 = t13.Load(min(v11986, 0x7ffffffu));
                v12001 = asuint(L11990.x) & 0xffffff00u;
                v12002 = asuint(L11990.x) & 255u;
                v12003 = select(and((asuint(L11990.x) & 0xffffff7fu) != 0u, v11985), 1u, 0u);
              }
              // 12000
              [branch] if (!(v12003 != 0u)) {
                // 12784
                v12786 = 0.0f;
                v12787 = 0.0f;
                v12788 = 0.0f;
              } else {
                P uint v12010;
                P float v12011, v12012, v12013, v12778, v12779, v12780;
                // 12006
                P float v12007 = (5e-06f) * v11941;
                P float v12008 = 0.025f * v11941;
                v12010 = 0u;
                v12011 = 0.0f;
                v12012 = 0.0f;
                v12013 = 0.0f;
                [loop] for (;;) {
                  P uint v12032;
                  // 12009
                  [branch] if (v12010 == 0u) {
                    // 12030
                    v12032 = v12001;
                  } else {
                    P uint v12029;
                    // 12015
                    [branch] if (((1u << ((v12010 - 1u) & 31u)) & v12002) != 0u) {
                      // 12022
                      P float4 L12025 = t13.Load(min(v12010 + v11986, 0x7ffffffu));
                      v12029 = asuint(L12025.x);
                    } else {
                      // 12021
                      v12029 = 0u;
                    }
                    // 12028
                    v12032 = v12029;
                  }
                  // 12031
                  P uint v12033 = WaveActiveBitOr(v12032);
                  [branch] if (v12033 == 0u) {
                    // 12776
                    v12778 = v12011;
                    v12779 = v12012;
                    v12780 = v12013;
                  } else {
                    P uint v12039, v12043;
                    P float v12040, v12041, v12042, v12767, v12768, v12769;
                    // 12035
                    P uint v12037 = (v12010 << 5u) - 8u;
                    v12039 = 0u;
                    v12040 = v12011;
                    v12041 = v12012;
                    v12042 = v12013;
                    v12043 = v12033;
                    [loop] for (;;) {
                      // 12038
                      P uint v12044 = firstbitlow(v12043);
                      P uint v12046 = 1u << (v12044 & 31u);
                      [branch] if ((v12046 & v12032) != 0u) {
                        P float v12217, v12754, v12755, v12756, v12757;
                        // 12050
                        P uint v12052 = (v12037 + v12044) << 9u;
                        P uint v12054 = (L18.x >> 28u) & 12u;
                        P uint v12055 = min(v12054, 0x7fffffc0u);
                        P uint v12056 = 0x7fffffc0u - v12055;
                        P uint v12058 = min(v12052 + v12054, 0x7fffffc0u);
                        uint3 L12059 = t0.Load3(v12058);
                        P uint v12065 = min((v12052 + 16u) + v12054, 0x7fffffc0u);
                        uint3 L12066 = t0.Load3(v12065);
                        uint4 L12074 = t0.Load4(min(v12052 | 32u, v12056) + v12055);
                        P float v12084 = f16tof32(L12066.y >> 16u);
                        P float v12086 = asfloat(L12059.y) - v10767;
                        P float v12087 = asfloat(L12059.x) - v10794;
                        P float v12089 = f16tof32(L12074.x >> 16u);
                        P float v12091 = asfloat(L12059.z) - v10769;
                        P float v12092 = f16tof32(L12066.y);
                        P float v12096 = f16tof32(L12074.x);
                        P float v12099 = f16tof32(L12074.w & 65535u);
                        P float v12100 = f16tof32(L12066.z);
                        P float v12103 = f16tof32(L12074.w >> 16u);
                        P float v12104 = f16tof32(L12074.y);
                        P float v12109 = rsqrt(max(mad(v12100, v12100, mad(v12092, v12092, v12084 * v12084)), 1.1754944e-38f));
                        P float v12110 = mad(v12091, v12091, mad(v12087, v12087, v12086 * v12086));
                        P float v12112 = rsqrt(max(mad(v12104, v12104, mad(v12096, v12096, v12089 * v12089)), 1.1754944e-38f));
                        P float v12114 = rsqrt(max(v12110, 1.1754944e-38f));
                        P float v12115 = v12109 * v12092;
                        P float v12116 = v12109 * v12084;
                        P float v12117 = v12109 * v12100;
                        P float v12118 = v12112 * v12089;
                        P float v12119 = v12112 * v12096;
                        P float v12120 = v12112 * v12104;
                        P float v12124 = v12114 * v12087;
                        P float v12125 = v12114 * v12086;
                        P float v12126 = v12114 * v12091;
                        P float v12128 = mad(v12120, v12116, (-0.0f) - (v12118 * v12117));
                        P float v12130 = mad(v12119, v12117, (-0.0f) - (v12120 * v12115));
                        P float v12132 = mad(v12118, v12115, (-0.0f) - (v12119 * v12116));
                        [branch] if ((L12066.z & 0x20000u) != 0u) {
                          // 12215
                          v12217 = 0.0f;
                        } else {
                          P float v12201;
                          // 12133
                          P uint v12136 = min((v12052 + 24u) + v12054, 0x7fffffc0u);
                          uint L12137 = t0.Load(v12136);
                          P float v12143 = select(((L12137 >> 20u) & 1u) == 1u, 0.0f, 1.0f);
                          [branch] if ((L12137 & 0x1000000u) == 0u) {
                            // 12199
                            v12201 = v12143;
                          } else {
                            P float v12189;
                            // 12146
                            uint L12150 = t0.Load(min((v12052 + 60u) + v12054, 0x7fffffc0u));
                            [branch] if (L12150 < 0x1000000u) {
                              // 12187
                              v12189 = 1.0f;
                            } else {
                              P uint v12157, v12158;
                              P float v12159, v12182;
                              // 12154
                              P uint v12155 = L12150 >> 24u;
                              v12157 = 0u;
                              v12158 = 0u;
                              v12159 = 1.0f;
                              [loop] for (;;) {
                                // 12156
                                P uint v12161 = v12158 + 1u;
                                uint4 L12168 = t0.Load4((min(v12052 + (((v12158 << 5u) | 16u) + 144u), v12056)) + v12055);
                                P float v12178 = mad((-0.0f) - v12091, asfloat(L12168.z), mad((-0.0f) - v12087, asfloat(L12168.x), ((-0.0f) - v12086) * asfloat(L12168.y)));
                                P float v12180 = saturate(v12178 + asfloat(L12168.w));
                                v12182 = (v12180 * v12180) * v12159;
                                P uint v12183 = v12157 + 1u;
                                [branch] if (or(v12161 >= v12155, v12183 >= 4096u)) {
                                  break;
                                } else {
                                  v12157 = v12183;
                                  v12158 = v12161;
                                  v12159 = v12182;
                                }
                              }
                              // 12186
                              v12189 = v12182;
                            }
                            // 12188
                            uint L12191 = t0.Load(v12136);
                            v12201 = v12143 * (select(((L12191 >> 27u) & 1u) == 1u, 1.0f - v12189, v12189));
                          }
                          // 12200
                          uint L12203 = t0.Load(v12065);
                          v12217 = ((f16tof32((L12203 >> 17u) & 32736u)) * v12201) * (saturate((1.0f / max(0.0001f, v12007)) * f16tof32(L12074.w)));
                        }
                        // 12216
                        uint L12221 = t0.Load(min((v12052 + 24u) + v12054, 0x7fffffc0u));
                        P uint v12224 = L12221 >> 30u;
                        P bool v12225 = v12224 != 0u;
                        P bool c12216 = or(v12217 > 0.0f, v12217 < 0.0f);
                        [branch] if (c12216) {
                          P float v12430, v12431, v12736;
                          // 12230
                          P float v12234 = f16tof32(L12074.w);
                          P float v12235 = v12234 * v12234;
                          P float v12238 = mad(v12091, v12117, mad(v12087, v12115, v12086 * v12116));
                          uint2 L12241 = t0.Load2(min((v12052 + 56u) + v12054, 0x7fffffc0u));
                          uint2 L12247 = t0.Load2(min((v12052 + 88u) + v12054, 0x7fffffc0u));
                          P float v12252 = f16tof32(L12241.y & 65535u);
                          [branch] if (v12224 != 1u) {
                            // 12349
                            [branch] if (v12225) {
                              // 12374
                              [branch] if (v12224 != 2u) {
                                P float v12734;
                                // 12434
                                P bool c12434 = v12238 < (-0.0f);
                                [branch] if (c12434) {
                                  // 12437
                                  P float v12444 = (-0.0f) - v12087;
                                  P float v12454 = (-0.0f) - v12091;
                                  P float v12455 = mad(v12454, v12120, mad(v12444, v12119, (-0.0f) - (v12086 * v12118)));
                                  P float v12456 = mad(v12454, v12132, mad(v12444, v12128, (-0.0f) - (v12086 * v12130)));
                                  P bool v12461 = v12455 >= 0.0f;
                                  P float v12462 = (-0.0f) - v12456;
                                  P float v12463 = (-0.0f) - v12086;
                                  P float v12468 = mad(v12118, v12099, (-0.0f) - (v12130 * v12103));
                                  P float v12472 = mad(v12119, v12099, (-0.0f) - (v12128 * v12103));
                                  P float v12474 = mad(v12120, v12099, (-0.0f) - (v12132 * v12103));
                                  P float v12476 = v12468 + v12086;
                                  P float v12477 = (-0.0f) - (select(v12461, v12099, (-0.0f) - v12099));
                                  P float v12478 = mad(v12477, v12118, mad(v12462, v12130, v12463));
                                  P float v12479 = mad(v12477, v12119, mad(v12462, v12128, v12444));
                                  P float v12481 = mad((-0.0f) - v12130, v12103, mad(v12099, (-0.0f) - v12118, v12086));
                                  P float v12482 = mad(v12477, v12120, mad(v12462, v12132, v12454));
                                  P float v12483 = v12472 + v12087;
                                  P float v12487 = mad((-0.0f) - v12128, v12103, mad(v12099, (-0.0f) - v12119, v12087));
                                  P float v12490 = mad((-0.0f) - v12132, v12103, mad(v12099, (-0.0f) - v12120, v12091));
                                  P float v12492 = v12474 + v12091;
                                  P bool v12495 = v12456 >= 0.0f;
                                  P float v12497 = mad(v12130, v12103, mad(v12118, v12099, v12086));
                                  P float v12498 = v12087 - v12472;
                                  P float v12499 = v12086 - v12468;
                                  P float v12500 = mad(v12128, v12103, mad(v12119, v12099, v12087));
                                  P float v12502 = rsqrt(max(mad(v12482, v12482, mad(v12479, v12479, v12478 * v12478)), 1.1754944e-38f));
                                  P float v12503 = mad(v12132, v12103, mad(v12120, v12099, v12091));
                                  P float v12504 = (-0.0f) - v12455;
                                  P float v12513 = (-0.0f) - (select(v12495, v12103, (-0.0f) - v12103));
                                  P float v12514 = mad(v12513, v12130, mad(v12504, v12118, v12463));
                                  P float v12517 = mad(v12513, v12128, mad(v12504, v12119, v12444));
                                  P float v12518 = mad(v12513, v12132, mad(v12504, v12120, v12454));
                                  P float v12522 = rsqrt(max(mad(v12492, v12492, mad(v12483, v12483, v12476 * v12476)), 1.1754944e-38f));
                                  P float v12524 = v12091 - v12474;
                                  P float v12528 = rsqrt(max(mad(v12490, v12490, mad(v12487, v12487, v12481 * v12481)), 1.1754944e-38f));
                                  uint4 L12530 = t0.Load4(v12058);
                                  uint4 L12533 = t0.Load4(v12065);
                                  P float v12537 = mad(v12502 * v12482, v12120, mad(v12502 * v12479, v12119, (v12502 * v12478) * v12118));
                                  P float v12538 = v12522 * v12492;
                                  P float v12540 = rsqrt(max(mad(v12503, v12503, mad(v12500, v12500, v12497 * v12497)), 1.1754944e-38f));
                                  P float v12541 = v12522 * v12476;
                                  P float v12542 = v12522 * v12483;
                                  P float v12544 = v12528 * v12487;
                                  P float v12545 = v12528 * v12490;
                                  P float v12547 = v12528 * v12481;
                                  P float v12549 = rsqrt(max(mad(v12518, v12518, mad(v12517, v12517, v12514 * v12514)), 1.1754944e-38f));
                                  P float v12554 = v12540 * v12503;
                                  P float v12556 = mad(v12542, v12545, (-0.0f) - (v12538 * v12544));
                                  P float v12558 = mad(v12538, v12547, (-0.0f) - (v12541 * v12545));
                                  P float v12560 = v12540 * v12500;
                                  P float v12561 = v12540 * v12497;
                                  P float v12565 = rsqrt(max(mad(v12524, v12524, mad(v12498, v12498, v12499 * v12499)), 1.1754944e-38f));
                                  P float v12567 = mad(v12541, v12544, (-0.0f) - (v12542 * v12547));
                                  P float v12571 = mad(v12560, v12538, (-0.0f) - (v12554 * v12542));
                                  P float v12575 = mad(v12554, v12541, (-0.0f) - (v12561 * v12538));
                                  P float v12579 = v12565 * v12524;
                                  P float v12580 = v12565 * v12499;
                                  P float v12582 = rsqrt(max(mad(v12567, v12567, mad(v12558, v12558, v12556 * v12556)), 1.1754944e-38f));
                                  P float v12583 = v12565 * v12498;
                                  P float v12585 = mad(v12561, v12542, (-0.0f) - (v12560 * v12541));
                                  P float v12593 = v12582 * v12558;
                                  P float v12595 = mad(v12583, v12554, (-0.0f) - (v12579 * v12560));
                                  P float v12597 = mad(v12579, v12561, (-0.0f) - (v12580 * v12554));
                                  P float v12600 = rsqrt(max(mad(v12585, v12585, mad(v12575, v12575, v12571 * v12571)), 1.1754944e-38f));
                                  P float v12604 = mad(v12580, v12545, (-0.0f) - (v12579 * v12547));
                                  P float v12606 = mad(v12579, v12544, (-0.0f) - (v12583 * v12545));
                                  P float v12609 = mad(v12580, v12560, (-0.0f) - (v12583 * v12561));
                                  P float v12611 = v12582 * v12556;
                                  P float v12613 = v12600 * v12571;
                                  P float v12615 = mad(v12583, v12547, (-0.0f) - (v12580 * v12544));
                                  P float v12617 = v12600 * v12575;
                                  P float v12622 = rsqrt(max(mad(v12609, v12609, mad(v12597, v12597, v12595 * v12595)), 1.1754944e-38f));
                                  P float v12623 = v12582 * v12567;
                                  P float v12625 = v12600 * v12585;
                                  P float v12630 = rsqrt(max(mad(v12615, v12615, mad(v12604, v12604, v12606 * v12606)), 1.1754944e-38f));
                                  P float v12631 = mad(v12549 * v12518, v12132, mad(v12549 * v12517, v12128, (v12549 * v12514) * v12130));
                                  P float v12632 = mad(v12623, v12625, mad(v12593, v12617, v12611 * v12613));
                                  P float v12633 = v12622 * v12595;
                                  P float v12634 = v12622 * v12597;
                                  P float v12635 = v12622 * v12609;
                                  P float v12638 = abs(v12632);
                                  P float v12642 = v12630 * v12606;
                                  P float v12643 = v12630 * v12604;
                                  P float v12646 = v12630 * v12615;
                                  P float v12650 = mad(v12625, v12635, mad(v12617, v12634, v12613 * v12633));
                                  P float v12651 = sqrt(1.0f - v12638);
                                  P float v12654 = mad(mad(mad(mad(-0.0043601324f, v12638, 0.019467467f), v12638, -0.045130268f), v12638, 0.08797309f), v12638, -0.21453293f);
                                  P float v12655 = abs(v12650);
                                  P float v12658 = mad(v12635, v12646, mad(v12634, v12643, v12633 * v12642));
                                  P float v12659 = mad(v12646, v12623, mad(v12643, v12593, v12642 * v12611));
                                  P float v12660 = mad(v12654, v12638, 1.5707964f);
                                  P float v12663 = f16tof32(L12530.w) * v12110;
                                  P float v12664 = abs(v12658);
                                  P float v12666 = abs(v12659);
                                  P float v12675 = mad(mad(mad(mad(-0.0043601324f, v12655, 0.019467467f), v12655, -0.045130268f), v12655, 0.08797309f), v12655, -0.21453293f);
                                  P float v12678 = sqrt(1.0f - v12655);
                                  P float v12679 = mad(v12675, v12655, 1.5707964f);
                                  P float v12681 = mad(mad(mad(mad(-0.0043601324f, v12664, 0.019467467f), v12664, -0.045130268f), v12664, 0.08797309f), v12664, -0.21453293f);
                                  P float v12682 = sqrt(1.0f - v12664);
                                  P float v12686 = mad(v12681, v12664, 1.5707964f);
                                  P float v12690 = sqrt(1.0f - v12666);
                                  P float v12691 = mad(mad(mad(mad(-0.0043601324f, v12666, 0.019467467f), v12666, -0.045130268f), v12666, 0.08797309f), v12666, -0.21453293f);
                                  P float v12701 = mad(v12691, v12666, 1.5707964f);
                                  P float v12706 = saturate(mad(select(v12461, (-0.0f) - v12537, v12537), f16tof32(L12533.w), f16tof32(L12533.w >> 16u)));
                                  P float v12711 = saturate(mad(select(v12495, (-0.0f) - v12631, v12631), f16tof32(L12074.z), f16tof32(L12074.z >> 16u)));
                                  P float v12713 = ((-6.2831855f) + (select(v12632 < (-0.0f), v12660 * v12651, mad((-0.0f) - v12660, v12651, 3.1415927f)))) + (select(v12650 < (-0.0f), v12679 * v12678, mad((-0.0f) - v12679, v12678, 3.1415927f)));
                                  P float v12725 = ((saturate(mad((-0.0f) - v12663, v12663, 1.0f))) * v12706) * v12711;
                                  P float v12726 = (((asfloat(L12247.x) * v12217) * (saturate(mad(v12110, v12252, asfloat(L12241.x))))) * mad(-2.0f, v12706, 3.0f)) * mad(v12711, -2.0f, 3.0f);
                                  P float v12728 = (v12713 + (select(v12658 < (-0.0f), v12686 * v12682, mad((-0.0f) - v12686, v12682, 3.1415927f)))) + (select(v12659 < (-0.0f), v12701 * v12690, mad((-0.0f) - v12701, v12690, 3.1415927f)));
                                  v12734 = (v12726 * (v12725 * v12725)) * max(0.0f, v12728);
                                } else {
                                  // 12436
                                  v12734 = 0.0f;
                                }
                                // 12733
                                v12736 = v12734;
                                go12735 = true;
                              } else {
                                // 12376
                                uint4 L12377 = t0.Load4(v12058);
                                P float v12384 = v12103 * v12116;
                                P float v12385 = v12103 * v12115;
                                P float v12386 = v12103 * v12117;
                                P float v12390 = (-0.0f) - (0.5f * v12103);
                                P float v12391 = mad(v12116, v12390, asfloat(L12377.y));
                                P float v12392 = mad(v12115, v12390, asfloat(L12377.x));
                                P float v12393 = mad(v12117, v12390, asfloat(L12377.z));
                                P float v12402 = mad(v10769 - v12393, v12386, mad(v10794 - v12392, v12385, (v10767 - v12391) * v12384));
                                P float v12406 = saturate(select(v12402 == 0.0f, 0.0f, v12402 * (1.0f / (mad(v12386, v12386, mad(v12385, v12385, v12384 * v12384))))));
                                P float v12407 = mad(v12406, v12384, v12391 - v10767);
                                P float v12409 = mad(v12406, v12385, v12392 - v10794);
                                P float v12411 = mad(v12406, v12386, v12393 - v10769);
                                P float v12413 = mad(v12411, v12411, mad(v12409, v12409, v12407 * v12407));
                                P float v12415 = v12413 * f16tof32(L12377.w);
                                P float v12421 = saturate(mad((-0.0f) - v12415, v12415, 1.0f));
                                v12430 = ((v12421 * v12421) * v12217) * (saturate(mad(v12252, v12413, asfloat(L12241.x))));
                                v12431 = select(v12235 == 0.0f, 0.0f, v12235 * (1.0f / (v12413 + v12008)));
                              }
                            } else {
                              // 12350
                              uint L12355 = t0.Load(min((v12052 + 12u) + v12054, 0x7fffffc0u));
                              P float v12366 = f16tof32(L12355) * v12110;
                              P float v12369 = saturate(mad((-0.0f) - v12366, v12366, 1.0f));
                              P float v12373 = (asfloat(L12247.x) * (select(v12235 == 0.0f, 0.0f, (1.0f / (v12110 + v12008)) * v12235))) * (((v12369 * v12369) * v12217) * (saturate(mad(v12110, v12252, asfloat(L12241.x)))));
                              v12736 = v12373;
                              go12735 = true;
                            }
                          } else {
                            // 12253
                            uint4 L12254 = t0.Load4(v12058);
                            uint4 L12257 = t0.Load4(v12065);
                            P float v12264 = mad(v12115, v12238, (-0.0f) - v12087);
                            P float v12267 = mad(v12117, v12238, (-0.0f) - v12091);
                            P float v12270 = f16tof32(L12254.w) * v12110;
                            P float v12272 = mad(v12116, v12238, (-0.0f) - v12086);
                            P float v12275 = saturate(mad((-0.0f) - v12270, v12270, 1.0f));
                            uint2 L12286 = t0.Load2(min((v12052 + 64u) + v12054, 0x7fffffc0u));
                            P float v12300 = mad(saturate(mad((-0.0f) - v12117, v12126, mad(v12115, (-0.0f) - v12124, (-0.0f) - (v12116 * v12125)))), f16tof32(L12257.w), f16tof32(L12257.w >> 16u));
                            P float v12301 = saturate(v12300);
                            P float v12302 = v12301 * v12301;
                            P float v12303 = (-0.0f) - v12301;
                            P float v12310 = f16tof32(L12286.y >> 16u);
                            P float v12316 = 0.003921569f * float(L12286.x >> 24u);
                            P float v12322 = mad(v12316, v12116, v12086);
                            P float v12323 = mad(v12316, v12115, v12087);
                            P float v12324 = mad(v12316, v12117, v12091);
                            P float v12325 = ((((v12275 * v12275) * v12217) * (saturate(mad(v12110, v12252, asfloat(L12241.x))))) * v12301) * (mad(v12302 * v12302, mad(v12303, v12301, mad(v12303, v12301, 3.0f)), mad(v12301, v12303, v12301)));
                            P float v12330 = saturate((max(0.0f, ((-0.0f) - v12238) + ((-0.0f) - f16tof32(L12247.y >> 16u)))) * f16tof32(L12247.y));
                            P float v12339 = (mad((v12330 * v12330) * (f16tof32(L12286.y) + ((-0.0f) - v12310)), mad(v12330, -2.0f, 3.0f), v12310)) * (sqrt(mad(v12267, v12267, mad(v12264, v12264, v12272 * v12272))));
                            P float v12340 = saturate(v12339);
                            P float v12345 = select(v12235 == 0.0f, 0.0f, v12235 * (1.0f / ((v12235 + v12008) + (mad(v12324, v12324, mad(v12323, v12323, v12322 * v12322))))));
                            v12430 = v12325 * (mad((-0.0f) - (v12340 * v12340), mad(v12340, -2.0f, 3.0f), 1.0f));
                            v12431 = v12345;
                          }
                          bool f55_ = !(go12735);
                          v12736 = select(f55_, (asfloat(L12247.x) * v12431) * v12430, v12736);
                          // 12735
                          go12735 = false;
                          uint L12737 = t0.Load(v12065);
                          uint4 L12745 = t3.Load4(((L12737 & 511u) << 4u) + ((L18.x >> 22u) & 12u));
                          v12754 = v12736;
                          v12755 = asfloat(L12745.z) * asfloat(L12745.w);
                          v12756 = asfloat(L12745.y) * asfloat(L12745.w);
                          v12757 = asfloat(L12745.x) * asfloat(L12745.w);
                        } else {
                          // 12229
                          v12754 = 0.0f;
                          v12755 = 0.0f;
                          v12756 = 0.0f;
                          v12757 = 0.0f;
                        }
                        // 12753
                        P bool v12758 = v12754 > 0.0f;
                        P float v12759 = 0.07957747f * v12754;
                        v12767 = select(v12758, mad(v12759, v12755, v12040), v12040);
                        v12768 = select(v12758, mad(v12759, v12756, v12041), v12041);
                        v12769 = select(v12758, mad(v12759, v12757, v12042), v12042);
                      } else {
                        // 12049
                        v12767 = v12040;
                        v12768 = v12041;
                        v12769 = v12042;
                      }
                      // 12766
                      P uint v12770 = v12046 ^ v12043;
                      [branch] if (v12043 == v12046) {
                        break;
                      } else {
                        // 12772
                        P uint v12773 = v12039 + 1u;
                        [branch] if (v12773 < 4096u) {
                          v12039 = v12773;
                          v12040 = v12767;
                          v12041 = v12768;
                          v12042 = v12769;
                          v12043 = v12770;
                        } else {
                          return;
                        }
                      }
                    }
                    // 12775
                    v12778 = v12767;
                    v12779 = v12768;
                    v12780 = v12769;
                  }
                  // 12777
                  P uint v12781 = v12010 + 1u;
                  [branch] if (v12781 == 8u) {
                    break;
                  } else {
                    v12010 = v12781;
                    v12011 = v12778;
                    v12012 = v12779;
                    v12013 = v12780;
                  }
                }
                // 12783
                v12786 = v12778;
                v12787 = v12779;
                v12788 = v12780;
              }
              // 12785
              v12791 = v12786;
              v12792 = v12787;
              v12793 = v12788;
            }
            // 12790
            uint4 L12794 = b130[33u];
            uint4 L12799 = b130[34u];
            uint4 L12804 = b130[35u];
            uint2 L12816 = t2.Load2(v21 + 580u);
            P float v12832 = asfloat(L12794.w) + (mad(asfloat(L12794.z), v10538, mad(asfloat(L12794.y), v10537, asfloat(L12794.x) * v10536)));
            P float v12834 = asfloat(L12799.w) + (mad(asfloat(L12799.z), v10538, mad(asfloat(L12799.y), v10537, asfloat(L12799.x) * v10536)));
            P float v12836 = asfloat(L12804.w) + (mad(asfloat(L12804.z), v10538, mad(asfloat(L12804.y), v10537, asfloat(L12804.x) * v10536)));
            P float v12837 = mad(v12832, 2.0f, -1.0f);
            P float v12839 = mad(v12834, 2.0f, -1.0f);
            P uint v12845 = asuint(v12837) & 0x7fffffffu;
            P uint v12846 = asuint(v12839) & 0x7fffffffu;
            P bool c12790 = or(abs(v12839) > 1.0f, abs(v12837) > 1.0f);
            bool f56_ = c12790;
            P float4 L12849 = t18.SampleLevel(s2, float2(v12832, v12834), 1.0f);
            v12861 = select(f56_, float(1.0f), saturate((1e+01f) * ((-0.9f) + (max(asfloat(v12845), asfloat(v12846))))));
            v12862 = select(f56_, float(0.0f), L12849.x);
            v12863 = select(f56_, float(0.0f), L12849.y);
            v12864 = select(f56_, float(0.0f), L12849.z);
            // 12860
            P float v12872 = (-1.442695f) * v10897;
            P float v12876 = min(1.5e+02f, v10535);
            P float v12877 = 1.0f - v315;
            P float v12879 = rsqrt(max(mad(v315, v315, v10765), 1.1754944e-38f));
            P float v12881 = (-1.442695f) * v10761;
            P float v12882 = (-1.442695f) * v10919;
            P float v12887 = max(0.0f, asfloat(v587) - v10538);
            uint3 L12890 = t2.Load3(v21 + 236u);
            P float v12898 = asfloat(L10548.x) * 0.5f;
            P float4 L12900 = t19.SampleLevel(s2, exp2(0.25f * (log2((-0.000125f) * asfloat(L36.z)))), 0.0f);
            P float v12909 = asfloat(L10548.y) * 0.5f;
            P float v12910 = asfloat(L10548.z) * 0.5f;
            P float v12911 = 0.25f * asfloat(L10548.z);
            P float v12912 = 0.25f * asfloat(L10548.x);
            P float v12913 = 0.25f * asfloat(L10548.y);
            P float v12928 = saturate((exp2((-1.442695f) * (min(v12864, max(0.0f, mad(v12863, v12836, (-0.0f) - v12862)))))) + asfloat(L12816.y));
            uint3 L12935 = t131r.Load3(((L18.x >> 4u) & 12u) + 300u);
            P float v12943 = mad(mad(asfloat(L12890.z), v12879 * v315, mad(asfloat(L12890.x), v12879 * v317, asfloat(L12890.y) * (v12879 * v310))), -2.0f, -0.0f);
            P float v12956 = mad((-0.0f) - v12898, v12898, 1.0f);
            P float v12958 = mad((-0.0f) - v12909, v12909, 1.0f);
            uint L12962 = t130r.Load(((L18.x >> 2u) & 12u) + 84u);
            P float v12965 = mad((-0.0f) - v12910, v12910, 1.0f);
            P float v12981 = 1.0f / (max(0.0001f, asfloat(L12890.z)));
            P float v12987 = mad(v665, v12981, 1.0f);
            P float v12990 = v12887 * v12981;
            P float v12992 = mad((-0.0f) - asfloat(L10548.x), asfloat(L10548.x), 1.0f);
            P float v12994 = mad((-0.0f) - asfloat(L10548.y), asfloat(L10548.y), 1.0f);
            P float v12995 = (mad(asfloat(L12816.x) - v12928, v12861, v12928)) * v11311;
            P float v12996 = v12876 * v12877;
            P float v13000 = v12987 * v12876;
            P float v13010 = 1.0f - exp2(v12872 * v12996);
            P float v13014 = select(v13010 == 0.0f, 0.0f, exp2(v12872 * v12887) * v13010);
            P float v13021 = 1.0f - exp2(v12881 * v12996);
            P float v13025 = select(v13021 == 0.0f, 0.0f, exp2(v12881 * v12887) * v13021);
            P float v13031 = 1.0f - exp2(v12872 * v13000);
            P float v13036 = v12992 * (1.0f / (exp2(1.5f * (log2(mad(v12943, asfloat(L10548.x), mad(asfloat(L10548.x), asfloat(L10548.x), 1.0f)))))));
            P float v13042 = select(v13031 == 0.0f, 0.0f, exp2(v12872 * v12990) * v13031);
            P float v13045 = v12994 * (1.0f / (exp2(1.5f * (log2(mad(v12943, asfloat(L10548.y), mad(asfloat(L10548.y), asfloat(L10548.y), 1.0f)))))));
            P float v13049 = mad((-0.0f) - v12912, v12912, 1.0f);
            P float v13050 = mad(0.039788734f, select(v12956 == 0.0f, 0.0f, v12956 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12898, mad(v12898, v12898, 1.0f)))))))), 0.07957747f * select(v12992 == 0.0f, 0.0f, v13036));
            P float v13056 = mad(0.039788734f, select(v12958 == 0.0f, 0.0f, v12958 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12909, mad(v12909, v12909, 1.0f)))))))), 0.07957747f * select(v12994 == 0.0f, 0.0f, v13045));
            P float v13061 = mad((-0.0f) - asfloat(L10548.z), asfloat(L10548.z), 1.0f);
            P float v13065 = v13061 * (1.0f / (exp2(1.5f * (log2(mad(v12943, asfloat(L10548.z), mad(asfloat(L10548.z), asfloat(L10548.z), 1.0f)))))));
            P float v13070 = 1.0f - exp2(v12881 * v13000);
            P float v13076 = mad((-0.0f) - v12913, v12913, 1.0f);
            P float v13078 = mad((-0.0f) - v12911, v12911, 1.0f);
            P float v13083 = mad(0.039788734f, select(v12965 == 0.0f, 0.0f, v12965 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12910, mad(v12910, v12910, 1.0f)))))))), 0.07957747f * select(v13061 == 0.0f, 0.0f, v13065));
            P float v13085 = 1.0f - exp2(v12882 * v13000);
            P float v13086 = mad(0.019894367f, select(v13049 == 0.0f, 0.0f, v13049 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12912, mad(v12912, v12912, 1.0f)))))))), v13050);
            P float v13095 = mad(0.019894367f, select(v13076 == 0.0f, 0.0f, v13076 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12913, mad(v12913, v12913, 1.0f)))))))), v13056);
            P float v13099 = select(v13070 == 0.0f, 0.0f, exp2(v12881 * v12990) * v13070);
            P float v13100 = mad(0.019894367f, select(v13078 == 0.0f, 0.0f, v13078 * (1.0f / (exp2(1.5f * (log2(mad(v12943, v12911, mad(v12911, v12911, 1.0f)))))))), v13083);
            P float v13101 = 1.0f / v12987;
            P float v13104 = select(v13085 == 0.0f, 0.0f, exp2(v12882 * v12990) * v13085);
            P float v13105 = exp2(v12872 * v12876);
            P float v13106 = 1.0f - exp2(v12882 * v12996);
            P float v13107 = exp2(v12881 * v12876);
            P float v13112 = exp2(v12882 * v12876);
            P float v13118 = 1.0f / v12877;
            P float v13141 = select(v13106 == 0.0f, 0.0f, exp2(v12882 * v12887) * v13106);
            P float v13146 = (((asfloat(L12962) * (asfloat(L12935.z) * v12995)) * L12900.z) * v13100) * (saturate(select(v13104 == 0.0f, 0.0f, v13104 * v13101)));
            P float v13147 = (((asfloat(L12962) * (asfloat(L12935.x) * v12995)) * L12900.x) * v13086) * (saturate(select(v13042 == 0.0f, 0.0f, v13042 * v13101)));
            P float v13148 = (((asfloat(L12962) * (asfloat(L12935.y) * v12995)) * L12900.y) * v13095) * (saturate(select(v13099 == 0.0f, 0.0f, v13099 * v13101)));
            P float v13160 = mad(0.044328015f * v11289, saturate(select(v13141 == 0.0f, 0.0f, v13141 * v13118)), mad(saturate(1.0f - v13112), v12791, v13146));
            P float v13161 = mad(0.044328015f * v11291, saturate(select(v13014 == 0.0f, 0.0f, v13014 * v13118)), mad(saturate(1.0f - v13105), v12793, v13147));
            P float v13162 = mad(0.044328015f * v11290, saturate(select(v13025 == 0.0f, 0.0f, v13025 * v13118)), mad(saturate(1.0f - v13107), v12792, v13148));
            P float v13163 = v13160 * (select(asfloat(v10752) == 0.0f, 0.0f, asfloat(v10752) * (1.0f / v10919)));
            P float v13164 = v13161 * (select(asfloat(v10754) == 0.0f, 0.0f, asfloat(v10754) * (1.0f / v10897)));
            P float v13165 = v13162 * (select(asfloat(v10753) == 0.0f, 0.0f, asfloat(v10753) * (1.0f / v10761)));
            bool f57_ = or(v8221, v10515);
            P float v13169 = v665 * ((-0.0f) - v10762);
            P float v13172 = mad(-1.3225f, mad((-0.0f) - v13169, v13169, 1.0f), 1.0f);
            P float v13179 = select(and(v13172 >= 0.0f, v10837), mad(-1.15f, v315, (mad(1.15f, v13169, sqrt(v13172))) * v10762), 0.0f);
            P float v13184 = select(and(or(v13179 > 0.0f, v13179 < 0.0f), v10837), 1.0f, 0.0f);
            P bool v13186 = v13184 == 0.0f;
            v13194 = select(f57_, v13105, select(v13186, 0.0f, v13184 * v13105));
            v13195 = select(f57_, v13107, select(v13186, 0.0f, v13184 * v13107));
            v13196 = select(f57_, v13112, select(v13186, 0.0f, v13184 * v13112));
            // 13193
            bool f58_ = v10837;
            P float v13200 = 1.0f - max(0.0001f, v10762 * v665);
            P float v13201 = v13200 * v13200;
            P float v13203 = (v13201 * v13201) * v13200;
            P float v13204 = mad(v13203, 0.98f, 0.02f);
            P float v13205 = mad(-0.98f, v13203, 0.98f);
            v13239 = select(f58_, v13163, mad(v13205, v13163, v13204 * v11909));
            v13240 = v13194;
            v13241 = v13195;
            v13242 = v13196;
            v13243 = select(f58_, v13165, mad(v13205, v13165, v13204 * v11910));
            v13244 = select(f58_, v13164, mad(v13205, v13164, v13204 * v11908));
          }
          // 13238
          P float v13245 = mad(v13240, v10507, v13244);
          P float v13249 = mad(v13244, v10504, v10507);
          P float v13250 = mad(v13239, v10505, v10503);
          P float v13257 = mad(v10505 * v8210, v13242, select(v599, mad(v13242, v10503, v13239), v13250));
          v13264 = asuint(v13257);
          v13265 = asuint(mad(v10504 * v8207, v13240, select(v599, v13245, v13249)));
          v13266 = mad(v10506 * v8209, v13241, select(v599, mad(v13241, v10508, v13243), mad(v13243, v10506, v10508)));
          v13267 = v13245;
          v13268 = v13257;
          v13269 = v13250;
          v13270 = v13249;
        }
        // 13263
        P bool v13271 = !v99;
        bool f59_ = select(v724, and(v557, and(v556, v13271)), v13271);
        P float v13276 = 1.0f - v560;
        uint3 L13280 = t131r.Load3(((L18.x >> 4u) & 12u) + 328u);
        P float v13287 = mad(asfloat(L13280.x) + (-1.0f), v13276, 1.0f);
        P float v13288 = mad(asfloat(L13280.y) + (-1.0f), v13276, 1.0f);
        P float v13289 = mad(asfloat(L13280.z) + (-1.0f), v13276, 1.0f);
        v13324 = select(f59_, v13264, asuint(v13289 * asfloat(v13264)));
        v13325 = select(f59_, v13265, asuint(v13287 * asfloat(v13265)));
        v13326 = select(f59_, v13266, v13288 * v13266);
        v13327 = select(f59_, v13267, v13289);
        v13328 = select(f59_, v13268, v13287);
        v13329 = select(f59_, v13269, v13288);
        v13330 = v13270;
      }
      // 13323
      [branch] if (or((L667.y & 0x400020u) == 0u, v731)) {
        // 18525
        v18527 = v315;
        v18528 = v310;
        v18529 = v317;
        v18530 = v587;
        v18531 = v592;
        v18532 = v13324;
        v18533 = v13325;
        v18534 = v13326;
        v18535 = v131;
        v18536 = v129;
        v18537 = v130;
        v18538 = v13327;
        v18539 = v13328;
        v18540 = v13329;
        v18541 = v13330;
      } else {
        P float v13373, v15639, v15640, v15641, v15642, v15643, v15644, v18496, v18497, v18498, v18499, v18500;
        P float v18501, v18502, v18503, v18504;
        // 13334
        P float v13335 = select(v672, v662, 0.0f);
        P bool c13334 = !(and(!(v13335 > 0.0f), v598));
        [branch] if (c13334) {
          // 13371
          v13373 = 1.0f;
        } else {
          // 13339
          uint4 L13340 = b129[33u];
          uint4 L13343 = b129[34u];
          uint4 L13351 = b129[179u];
          P float4 L13356 = H603.SampleLevel(s0, float2(mad(asfloat(L13340.x), v669, asfloat(L13343.x)), mad((-0.0f) - v670, asfloat(L13340.y), 1.0f - asfloat(L13343.y))), 0.0f);
          P uint v13361 = asuint((1.0f / asfloat(L13351.x)) * 2.0f);
          P uint v13362 = v13361 & 0x7fffffffu;
          P float v13370 = saturate((asfloat(select(and(v13362 == 0x7f800000u, v1654), v13362, v13361))) * (asfloat(L13351.x) + (v653 - L13356.x)));
          v13373 = v13370;
        }
        // 13372
        P bool v13375 = v315 > 0.0f;
        P float v13378 = asfloat(v587) - v592;
        P bool v13379 = v13335 > 0.0f;
        P float v13380 = v129 - asfloat(L36.x);
        P float v13381 = v130 - asfloat(L36.y);
        P float v13389 = max(0.0001f, select(v13378 == 0.0f, 0.0f, v13378 * (select(and(or(v13375, v315 < 0.0f), v1655), 1.0f / v315, 0.0f))));
        [branch] if ((L667.y & 32u) == 0u) {
          // 15637
          v15639 = 0.0f;
          v15640 = 1.0f;
          v15641 = 1.0f;
          v15642 = 1.0f;
          v15643 = 0.0f;
          v15644 = 0.0f;
        } else {
          P float v15464, v15465, v15466, v15467, v15468, v15469, v15622, v15623, v15624, v15625, v15626, v15627;
          // 13390
          P float v13394 = sqrt(mad(v131, v131, mad(v129, v129, v130 * v130)));
          v15464 = hazeT.z;
          v15465 = hazeT.y;
          v15466 = hazeS.z;
          v15467 = hazeT.x;
          v15468 = hazeS.y;
          v15469 = hazeS.x;
          // 15463
          uint4 L15470 = b129[161u];
          P float v15477 = max(0.05f, saturate(mad(v552, asfloat(L15470.x), asfloat(L15470.y))));
          P float v15478 = v15477 * v15467;
          P float v15479 = v15477 * v15465;
          P float v15480 = v15477 * v15464;
          uint4 L15481 = b129[135u];
          P bool c15463 = and(v13394 >= (abs(asfloat(L15481.x))), v1654);
          [branch] if (c15463) {
            // 15620
            v15622 = v15480;
            v15623 = v15479;
            v15624 = v15466;
            v15625 = v15478;
            v15626 = v15468;
            v15627 = v15469;
          } else {
            P float v15614, v15615, v15616, v15617, v15618, v15619;
            // 15487
            P float v15488 = abs(v317);
            P float v15489 = abs(v310);
            P float v15490 = abs(v315);
            P bool v15493 = and(v15490 >= v15488, v15490 >= v15489);
            P bool v15494 = v15489 >= v15488;
            P bool v15498 = v315 < 0.0f;
            P bool v15499 = v317 < 0.0f;
            P bool v15504 = v310 < 0.0f;
            P float v15505 = (-0.0f) - v310;
            P float v15510 = 1.0f / (abs((select(v15493, v315, select(v15494, v310, v317))) * 2.0f));
            P float v15520 = mad(((select(v15493, select(v15498, v650, v317), select(v15494, v317, select(v15499, v315, v654)))) * v15510) + 1.5f, 2.0f, -3.0f);
            P float v15521 = mad(((select(v15493, v15505, select(v15494, select(v15504, v654, v315), v15505))) * v15510) + 1.5f, 2.0f, -3.0f);
            P float v15522 = (-0.0f) - v15520;
            P float v15523 = (-0.0f) - v15521;
            P uint v15524 = uint(select(v15493, select(v15498, 5.0f, 4.0f), select(v15494, select(v15504, 3.0f, 2.0f), select(v15499, 1.0f, 0.0f))));
            P bool v15525 = v15524 == 1u;
            P bool v15527 = v15524 == 2u;
            P bool v15528 = v15524 == 3u;
            P bool v15530 = v15524 == 4u;
            P bool v15533 = v15524 == 5u;
            P float v15534 = select(v15533, v15522, select(or(v15530, or(v15528, v15527)), v15520, select(v15525, -1.0f, 1.0f)));
            P float v15538 = select(or(v15533, v15530), v15523, select(v15528, -1.0f, select(v15527, 1.0f, v15523)));
            P float v15543 = select(v15533, -1.0f, select(v15530, 1.0f, select(v15528, v15523, select(v15527, v15521, select(v15525, v15520, v15522)))));
            P float4 L15544 = t20.SampleLevel(s2, float3(v15534, v15538, v15543), 0.0f);
            uint2 L15549 = t2.Load2(v21 + 600u);
            uint4 L15552 = b129[145u];
            uint4 L15554 = b129[62u];
            P float v15557 = v13381 - asfloat(L15549.y);
            P float v15558 = v670 - asfloat(L15549.y);
            P float v15559 = v13380 - asfloat(L15549.x);
            P float v15560 = v669 - asfloat(L15549.x);
            P float v15562 = asfloat(L15552.z) + v592;
            P float v15565 = asfloat(L15552.z) + v653;
            uint L15569 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
            P float v15583 = (((sqrt(mad(v15562, v15562, mad(v15559, v15559, v15557 * v15557)))) - asfloat(L15552.z)) - asfloat(L15554.x)) * asfloat(L15554.z);
            P float v15585 = (((sqrt(mad(v15565, v15565, mad(v15560, v15560, v15558 * v15558)))) - asfloat(L15552.z)) - asfloat(L15554.x)) * asfloat(L15554.z);
            P bool v15587 = saturate(v15583) > 0.0f;
            P float v15589 = asfloat(L15569) * L15544.x;
            P float v15590 = asfloat(L15569) * L15544.y;
            P float v15591 = asfloat(L15569) * L15544.z;
            P bool c15487 = select(saturate(v15585) > 0.0f, v15587, !v15587);
            bool f60_ = c15487;
            P float4 L15595 = t21.SampleLevel(s2, float3(v15534, v15538, v15543), 0.0f);
            P bool v15607 = and(v15587, v1655);
            v15614 = select(f60_, v15480, L15595.z * v15480);
            v15615 = select(f60_, v15479, L15595.y * v15479);
            v15616 = select(f60_, v15466, select(v15607, mad(L15595.z, v15466, v15591), mad(v15591, v15480, v15466)));
            v15617 = select(f60_, v15478, L15595.x * v15478);
            v15618 = select(f60_, v15468, select(v15607, mad(L15595.y, v15468, v15590), mad(v15590, v15479, v15468)));
            v15619 = select(f60_, v15469, select(v15607, mad(L15595.x, v15469, v15589), mad(v15589, v15478, v15469)));
            // 15613
            v15622 = v15614;
            v15623 = v15615;
            v15624 = v15616;
            v15625 = v15617;
            v15626 = v15618;
            v15627 = v15619;
          }
          // 15621
          v15639 = v15624 * v13373;
          v15640 = mad((-1.0f) + v15625, v13373, 1.0f);
          v15641 = mad((-1.0f) + v15622, v13373, 1.0f);
          v15642 = mad((-1.0f) + v15623, v13373, 1.0f);
          v15643 = v15627 * v13373;
          v15644 = v15626 * v13373;
        }
        // 15638
        P bool v15648 = !v599;
        [branch] if (!(and(((L667.y >> 22u) & 1u) == 1u, or(v13379, v599)))) {
          // 18494
          v18496 = v317;
          v18497 = 0.0f;
          v18498 = 1.0f;
          v18499 = 1.0f;
          v18500 = 1.0f;
          v18501 = 0.0f;
          v18502 = v13381;
          v18503 = v13373;
          v18504 = 0.0f;
        } else {
          P float v15668, v15669, v16459, v16460, v16461, v16462, v16464, v16465, v16466, v16467, v16468, v16469;
          P float v17083, v17084, v17085, v18050, v18051, v18052, v18120, v18121, v18122, v18123, v18450, v18451;
          P float v18452, v18453;
          P uint v15800, v15801, v15802, v15803, v15804, v15805, v15835, v15836, v15837, v15838, v15839, v15840;
          P uint v15886, v15887, v15888, v15889, v15890, v15891, v16008, v16009, v16010, v16011, v16012, v16463;
          P uint v16022, v16023, v16024;
          // 15652
          P bool v15654 = and(v13379, !v599);
          bool f61_ = v15654;
          v15668 = select(f61_, select(v1655, v13389, 0.0f), float(0.0f));
          v15669 = select(f61_, select(v1655, max(0.0001f, v552 - v13389), 0.0f), select(and(v13375, select(v13379, v1654, and(v597, and(v596, v1654)))), min(v552, v13389), v552));
          // 15667
          P float v15670 = mad(v15668, v317, v13380);
          P float v15671 = mad(v15668, v310, v13381);
          P float v15672 = mad(v15668, v315, v592);
          uint4 L15673 = b129[115u];
          uint4 L15678 = b129[116u];
          uint4 L15682 = b129[117u];
          [branch] if ((L15673.w & 8u) == 0u) {
            // 15798
            v15800 = L15673.z;
            v15801 = L15673.y;
            v15802 = L15673.x;
            v15803 = L15678.y;
            v15804 = L15678.z;
            v15805 = L15678.x;
          } else {
            // 15688
            uint4 L15689 = b133[0u];
            uint4 L15694 = b133[1u];
            P float v15702 = v15670 - asfloat(L15694.x);
            P float v15706 = v15670 - asfloat(L15689.x);
            P float v15715 = select(v15702 == 0.0f, 0.0f, v15702 * (1.0f / asfloat(L15694.z)));
            P float v15719 = mad((-0.0f) - (v15671 - asfloat(L15694.y)), 1.0f / asfloat(L15694.w), 1.0f);
            P float v15722 = select(v15706 == 0.0f, 0.0f, v15706 * (1.0f / asfloat(L15689.z)));
            P float v15725 = mad((-0.0f) - (v15671 - asfloat(L15689.y)), 1.0f / asfloat(L15689.w), 1.0f);
            P float4 L15726 = t30.SampleLevel(s2, float2(v15715, v15719), 0.0f);
            P float4 L15733 = t29.SampleLevel(s2, float2(v15722, v15725), 0.0f);
            P float4 L15738 = t31.SampleLevel(s2, float2(v15715, v15719), 0.0f);
            P float4 L15743 = t28.SampleLevel(s2, float2(v15722, v15725), 0.0f);
            P float v15753 = abs((mad(-0.5f, asfloat(L15694.z), v15670)) - asfloat(L15694.x));
            P float v15758 = abs((mad(-0.5f, asfloat(L15694.w), v15671)) - asfloat(L15694.y));
            P float v15763 = max(saturate(select(v15753 == 0.0f, 0.0f, v15753 * (1.0f / (asfloat(L15694.z) * 0.5f)))), saturate(select(v15758 == 0.0f, 0.0f, v15758 * (1.0f / (asfloat(L15694.w) * 0.5f)))));
            P float v15766 = saturate(5.0000005f * ((-0.8f) + v15763));
            P float v15769 = (v15766 * v15766) * mad(-2.0f, v15766, 3.0f);
            P float v15781 = mad(v15769, L15733.w - L15726.w, L15726.w);
            P float v15784 = mad(v15769, L15743.w - L15738.w, L15738.w);
            v15800 = asuint(mad(v15769, L15733.z - L15726.z, L15726.z) * v15781);
            v15801 = asuint(mad(v15769, L15733.y - L15726.y, L15726.y) * v15781);
            v15802 = asuint(mad(v15769, L15733.x - L15726.x, L15726.x) * v15781);
            v15803 = asuint(mad(v15769, L15743.y - L15738.y, L15738.y) * v15784);
            v15804 = asuint(mad(v15769, L15743.z - L15738.z, L15738.z) * v15784);
            v15805 = asuint(mad(v15769, L15743.x - L15738.x, L15738.x) * v15784);
          }
          // 15799
          bool f62_ = (L15673.w & 40u) != 40u;
          v15835 = select(f62_, v15800, asuint(asfloat(L15673.z) * asfloat(v15800)));
          v15836 = select(f62_, v15801, asuint(asfloat(L15673.y) * asfloat(v15801)));
          v15837 = select(f62_, v15802, asuint(asfloat(L15673.x) * asfloat(v15802)));
          v15838 = select(f62_, v15803, asuint(asfloat(L15678.y) * asfloat(v15803)));
          v15839 = select(f62_, v15804, asuint(asfloat(L15678.z) * asfloat(v15804)));
          v15840 = select(f62_, v15805, asuint(asfloat(L15678.x) * asfloat(v15805)));
          // 15834
          bool f63_ = (L15673.w & 16u) == 0u;
          uint4 L15844 = b129[112u];
          uint4 L15849 = b129[113u];
          v15886 = select(f63_, v15835, asuint(mad(asfloat(L15844.w), asfloat(L15844.z) - asfloat(v15835), asfloat(v15835))));
          v15887 = select(f63_, v15836, asuint(mad(asfloat(L15844.w), asfloat(L15844.y) - asfloat(v15836), asfloat(v15836))));
          v15888 = select(f63_, v15837, asuint(mad(asfloat(L15844.w), asfloat(L15844.x) - asfloat(v15837), asfloat(v15837))));
          v15889 = select(f63_, v15838, asuint(mad(asfloat(L15844.w), asfloat(L15849.y) - asfloat(v15838), asfloat(v15838))));
          v15890 = select(f63_, v15839, asuint(mad(asfloat(L15844.w), asfloat(L15849.z) - asfloat(v15839), asfloat(v15839))));
          v15891 = select(f63_, v15840, asuint(mad(asfloat(L15844.w), asfloat(L15849.x) - asfloat(v15840), asfloat(v15840))));
          // 15885
          P float v15893 = select(v599, -1.0f, 1.0f);
          P float v15896 = mad(v317, v317, v310 * v310);
          P float v15899 = max(asfloat(v15889), asfloat(v15887));
          P float v15900 = mad((-2.0f) * v15893, v315 * v15893, v315);
          P float v15901 = asfloat(L36.y) + v15671;
          P float v15903 = asfloat(L36.z) + v15672;
          P float v15906 = v15900 + select(v599, -0.3f, 0.3f);
          P uint v15909 = ((asuint(v15901) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
          P uint v15912 = ((asuint(v15903) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
          uint4 L15915 = t2.Load4(v21 + 1588u);
          P float v15921 = rsqrt(max(mad(v15906, v15906, v15896), 1.1754944e-38f));
          P float v15922 = v15921 * v317;
          P float v15924 = v15921 * v310;
          P float v15926 = v15921 * v15906;
          P float v15927 = abs(v15922);
          P float v15928 = abs(v15924);
          P float v15934 = asfloat(L36.x) + v15670;
          P float v15939 = min(v15927, v15928) * (1.0f / ((5.421011e-20f) + max(v15927, v15928)));
          P uint v15941 = v15912 & 0xffffffu;
          P uint v15943 = ((v15909 & 0xffffffu) * v15941) + (((asuint(v15934) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
          P uint v15945 = v15943 & 0xffffffu;
          P uint v15947 = (v15945 * v15941) + v15909;
          uint L15950 = t2.Load(v21 + 1680u);
          P uint v15955 = (v15945 * (v15947 & 0xffffffu)) + v15912;
          P float v15960 = mad(mad(mad(mad(v15939, -0.025139097f, 0.041903883f), v15939, 0.08817707f), v15939, -0.24733374f), v15939, 0.0061572017f);
          P uint v15961 = (v15947 >> 12u) ^ v15947;
          P uint v15962 = (v15955 >> 12u) ^ v15955;
          P float v15967 = mad(v15960, v15939, 0.63622653f);
          P uint v15971 = v15962 & 0xffffffu;
          P uint v15973 = ((v15961 & 0xffffffu) * v15971) + ((v15943 >> 12u) ^ v15943);
          P float v15974 = sqrt(1.0f - abs(v15926));
          P uint v15980 = v15973 & 0xffffffu;
          P bool v15984 = and(v597, and(v596, v1654));
          P bool v15985 = select(v13379, v1655, v15984);
          P uint v15987 = ((v15980 * v15971) + v15961) & 0xffffffu;
          P float v15992 = select(and(v15927 < v15928, v15985), mad((-0.0f) - v15967, v15939, 0.99999595f), mad(v15967, v15939, 4.0675855e-06f));
          P float v15993 = (-0.0f) - v15992;
          P float v15994 = mad(v15974, v15993, v15974);
          P uint v16001 = asuint(v15992 * v15974);
          P bool v16002 = and(v15926 < 0.0f, v15985);
          P float v16004 = float(((v15980 * v15987) + v15962) & 0xffffffu);
          P float v16005 = (5.9604645e-08f) * float(v15987);
          P uint v16006 = (select(v16002, asuint(mad(v15993, v15974, 1.0f)), asuint(v15994))) ^ (asuint(v15922) & 0x80000000u);
          v16008 = 0u;
          v16009 = 0u;
          v16010 = asuint(mad(asfloat(L15915.w), v15934, asfloat(L15915.x)));
          v16011 = asuint(mad(asfloat(L15915.w), v15901, asfloat(L15915.y)));
          v16012 = asuint(mad(asfloat(L15950), v15903, asfloat(L15915.z)));
          [loop] for (;;) {
            P uint v16038;
            // 16007
            v16022 = v16010 & 0x7fffffffu;
            v16023 = v16011 & 0x7fffffffu;
            v16024 = v16012 & 0x7fffffffu;
            P bool c16007 = !(or(or((abs(asfloat(v16012))) >= 1.0f, (abs(asfloat(v16011))) >= 1.0f), (abs(asfloat(v16010))) >= 1.0f));
            bool f64_ = c16007;
            uint L16030 = t2.Load(v21 + 1840u);
            v16038 = select(f64_, uint(0u), select((L16030 - 1u) > v16009, 0xffffffffu, 0u));
            // 16037
            [branch] if (v16038 == 0xffffffffu) {
              // 18470
              P uint v18471 = v16009 + 1u;
              P uint v18472 = v18471 << 4u;
              uint4 L18477 = t2.Load4(min(v18472 + 1588u, v23) + v22);
              uint L18484 = t2.Load(min(v18472 + 1680u, v23) + v22);
              P uint v18492 = v16008 + 1u;
              [branch] if (v18492 < 4096u) {
                v16008 = v18492;
                v16009 = v18471;
                v16010 = asuint(mad(asfloat(L18477.w), v15934, asfloat(L18477.x)));
                v16011 = asuint(mad(asfloat(L18477.w), v15901, asfloat(L18477.y)));
                v16012 = asuint(mad(asfloat(L18484), v15903, asfloat(L18477.z)));
              } else {
                return;
              }
            } else {
              break;
            }
          }
          // 16040
          P float v16059 = max(asfloat(v15890), asfloat(v15886));
          P float v16062 = max(asfloat(v15891), asfloat(v15888));
          P uint v16064 = (select(v16002, asuint(1.0f - v15994), v16001)) ^ (asuint(v15924) & 0x80000000u);
          uint2 L16066 = t2.Load2(v21 + 1420u);
          uint L16072 = t2.Load(v21 + 1840u);
          P float v16078 = max(0.0f, mad(float(L16066.y), mad(asfloat(v16012), 0.5f, 0.5f), -0.5f));
          P float v16079 = frac(v16078);
          P float v16081 = select(v16079 >= 1.0f, 0.99999994f, v16079);
          P float v16082 = floor(v16078);
          P bool v16083 = ((5.9604645e-08f) * v16004) < v16081;
          P bool v16084 = and(v16083, v15985);
          P uint v16085 = select(v16084, 1u, 0u);
          P uint v16088 = v16085 ^ 1u;
          P bool v16092 = select(((select(v16084, 1.0f, 0.0f) - v16081) * v15893) < 0.0f, select(v16083, false, v15985), v16084);
          P float v16098 = float(L16066.x);
          P bool v16099 = and(((select(v16092, 1.0f, 0.0f) - v16081) * v15893) < 0.0f, v15985);
          P uint v16100 = select(v16099, v16085, select(v16092, 1u, 0u));
          P float v16104 = max(0.0f, mad(v16098, mad(asfloat(v16011), 0.5f, 0.5f), -0.5f));
          P float v16105 = max(0.0f, mad(v16098, mad(asfloat(v16010), 0.5f, 0.5f), -0.5f));
          P float v16107 = frac(v16104);
          P float v16110 = floor(v16104);
          P float v16113 = frac(v16105);
          P float v16116 = floor(v16105);
          P uint v16118 = select(and(v16005 < select(v16107 >= 1.0f, 0.99999994f, v16107), v15985), 1u, 0u);
          P bool v16120 = ((float(v16100) - v16081) * v15893) < 0.0f;
          P uint v16121 = v16118 ^ 1u;
          P uint v16123 = select(and(((5.9604645e-08f) * float(v15973 & 0xffffffu)) < select(v16113 >= 1.0f, 0.99999994f, v16113), v15985), 1u, 0u);
          P bool v16124 = and(v16120, v15985);
          P uint v16125 = select(v16124, v16088, v16100);
          P uint v16131 = uint(float(v16009));
          P bool v16138 = and(((float(v16125) - v16081) * v15893) < 0.0f, v15985);
          P uint v16139 = select(v16138, v16088, v16125);
          P uint v16140 = select(v16138, v16121, select(v16124, v16118, select(v16099, v16121, v16118)));
          P uint v16141 = select(v16138, v16123, select(select(v16120, v15985, v16099), v16123 ^ 1u, v16123));
          P float v16142 = select(and((L16072 - 1u) == v16131, v15985), max(max(asfloat(v16022), asfloat(v16023)), asfloat(v16024)), 0.0f);
          P bool v16143 = v16142 < 1.0f;
          [branch] if (!v16143) {
            // 16457
            v16459 = 0.0f;
            v16460 = 0.0f;
            v16461 = 0.0f;
            v16462 = 0.0f;
            v16463 = 0u;
            v16464 = 0.0f;
            v16465 = 0.0f;
            v16466 = 0.0f;
            v16467 = 0.0f;
            v16468 = 0.0f;
            v16469 = 0.0f;
          } else {
            P uint v16261, v16430;
            P float v16262, v16263, v16264, v16265, v16266, v16267, v16268, v16269, v16431, v16432, v16433, v16434;
            P float v16435, v16436, v16437, v16438, v16439, v16440;
            // 16145
            P uint v16146 = asuint(int(v16116));
            P uint v16147 = asuint(int(v16110));
            P uint v16148 = L16066.x - 1u;
            P uint v16149 = asuint(int(v16082));
            P uint v16150 = v16141 + v16146;
            P uint v16151 = v16140 + v16147;
            P uint v16153 = v16139 + v16149;
            P uint v16154 = L16066.y - 1u;
            P uint v16156 = select(asint(v16150) < 0, v16150, 0u);
            P uint v16158 = select(asint(v16150) > 0, v16150, 0u);
            P uint v16160 = select(asint(v16158) < asint(v16148), v16158, v16148);
            P uint v16164 = select(asint(v16151) < 0, v16151, 0u);
            P uint v16166 = select(asint(v16151) > 0, v16151, 0u);
            P uint v16168 = select(asint(v16166) < asint(v16148), v16166, v16148);
            P uint v16173 = select(asint(v16153) < 0, v16153, 0u);
            P uint v16175 = select(asint(v16153) > 0, v16153, 0u);
            P uint v16177 = select(asint(v16175) < asint(v16154), v16175, v16154);
            P uint v16182 = ((L16066.x * L16066.x) * L16066.y) * v16131;
            P uint v16184 = (L16066.y * (select(asint(v16164) > asint(v16168), v16164, v16168))) + (select(asint(v16173) > asint(v16177), v16173, v16177));
            P uint v16187 = min((v16184 + ((L16066.y * (select(asint(v16156) > asint(v16160), v16156, v16160))) * L16066.x)) + v16182, 0x7ffffffu);
            P float4 L16188 = t9.Load(v16187);
            P float4 L16191 = t11.Load(v16187);
            P uint v16194 = (asuint(L16188.x) >> 29u) & 1u;
            P uint v16199 = asuint(L16188.x) & 0x1ffffu;
            P float v16201 = select(and(L16191.x > 0.0f, v15985), 1.0f, 0.0f);
            P float v16205 = select(and(v16194 == 0u, and(L16191.x < 1.0f, v15985)), 1.0f, 0.0f);
            [branch] if (or(v16194 == 1u, asuint(L16188.x) == 0xffffffffu)) {
              // 16259
              v16261 = 0u;
              v16262 = 0.0f;
              v16263 = 0.0f;
              v16264 = 0.0f;
              v16265 = 0.0f;
              v16266 = 0.0f;
              v16267 = 0.0f;
              v16268 = 0.0f;
              v16269 = 0.0f;
            } else {
              // 16207
              uint L16223 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
              uint2 L16226 = t2.Load2(v21 + 1748u);
              uint2 L16235 = t4.Load2((v16199 * 56u) + ((L18.x >> 20u) & 12u));
              P float4 L16242 = t12.SampleLevel(s1, float2(asfloat(L16226.x) * ((mad(asfloat(v16006), 4.0f, 4.0f)) + (float(((asuint(L16188.x) & 127u) * 10u) | 1u))), asfloat(L16226.y) * ((mad(asfloat(v16064), 4.0f, 4.0f)) + (float(((v16199 >> 7u) * 10u) | 1u)))), 0.0f);
              v16261 = v16199;
              v16262 = 1.0f;
              v16263 = v16201;
              v16264 = asfloat(L16223) * (f16tof32(L16235.y) * 0.88622755f);
              v16265 = asfloat(L16223) * L16242.z;
              v16266 = asfloat(L16223) * (f16tof32(L16235.x >> 16u) * 0.88622755f);
              v16267 = asfloat(L16223) * L16242.y;
              v16268 = asfloat(L16223) * L16242.x;
              v16269 = asfloat(L16223) * (f16tof32(L16235.x) * 0.88622755f);
            }
            // 16260
            P bool c16260 = !(v16262 < 0.01f);
            [branch] if (c16260) {
              // 16428
              v16430 = v16261;
              v16431 = v16201;
              v16432 = v16205;
              v16433 = v16262;
              v16434 = v16263;
              v16435 = v16264;
              v16436 = v16265;
              v16437 = v16266;
              v16438 = v16267;
              v16439 = v16268;
              v16440 = v16269;
            } else {
              P uint v16278, v16279, v16280, v16408;
              P float v16281, v16282, v16283, v16284, v16285, v16286, v16287, v16288, v16289, v16290, v16409, v16410;
              P float v16411, v16412, v16413, v16414, v16415, v16416, v16417, v16418;
              // 16272
              P float v16274 = mad(asfloat(v16006), 4.0f, 4.0f);
              P float v16276 = mad(asfloat(v16064), 4.0f, 4.0f);
              v16278 = 0u;
              v16279 = 0u;
              v16280 = v16261;
              v16281 = v16201;
              v16282 = v16205;
              v16283 = v16262;
              v16284 = v16263;
              v16285 = v16264;
              v16286 = v16265;
              v16287 = v16266;
              v16288 = v16267;
              v16289 = v16268;
              v16290 = v16269;
              [loop] for (;;) {
                // 16277
                P uint v16291 = v16279 >> 2u;
                P uint v16293 = (v16279 >> 1u) & 1u;
                P uint v16294 = v16279 & 1u;
                P bool v16295 = v16291 != v16141;
                P bool v16296 = v16293 != v16140;
                P bool v16297 = v16294 != v16139;
                [branch] if (!(or(or(v16297, v16296), v16295))) {
                  // 16406
                  v16408 = v16280;
                  v16409 = v16281;
                  v16410 = v16282;
                  v16411 = v16283;
                  v16412 = v16284;
                  v16413 = v16285;
                  v16414 = v16286;
                  v16415 = v16287;
                  v16416 = v16288;
                  v16417 = v16289;
                  v16418 = v16290;
                } else {
                  // 16301
                  P uint v16302 = v16291 + v16146;
                  P uint v16303 = v16293 + v16147;
                  P uint v16304 = v16294 + v16149;
                  P uint v16306 = select(asint(v16302) < 0, v16302, 0u);
                  P uint v16308 = select(asint(v16302) > 0, v16302, 0u);
                  P uint v16310 = select(asint(v16308) < asint(v16148), v16308, v16148);
                  P uint v16314 = select(asint(v16303) < 0, v16303, 0u);
                  P uint v16316 = select(asint(v16303) > 0, v16303, 0u);
                  P uint v16318 = select(asint(v16316) < asint(v16148), v16316, v16148);
                  P uint v16322 = select(asint(v16304) < 0, v16304, 0u);
                  P uint v16324 = select(asint(v16304) > 0, v16304, 0u);
                  P uint v16326 = select(asint(v16324) < asint(v16154), v16324, v16154);
                  P uint v16332 = (L16066.y * (select(asint(v16314) > asint(v16318), v16314, v16318))) + (select(asint(v16322) > asint(v16326), v16322, v16326));
                  P uint v16335 = min((v16332 + ((L16066.y * (select(asint(v16306) > asint(v16310), v16306, v16310))) * L16066.x)) + v16182, 0x7ffffffu);
                  P float4 L16336 = t9.Load(v16335);
                  P float4 L16339 = t11.Load(v16335);
                  P uint v16342 = (asuint(L16336.x) >> 29u) & 1u;
                  P uint v16347 = asuint(L16336.x) & 0x1ffffu;
                  P bool v16350 = or(v16297, or(v16296, v16295));
                  P float v16352 = select(and(L16339.x > 0.0f, v16350), 1.0f, 0.0f);
                  P float v16355 = select(and(v16342 == 0u, and(L16339.x < 1.0f, v16350)), 1.0f, 0.0f);
                  [branch] if (or(v16342 == 1u, asuint(L16336.x) == 0xffffffffu)) {
                    // 16405
                    v16408 = 0u;
                    v16409 = v16352;
                    v16410 = v16355;
                    v16411 = 0.0f;
                    v16412 = 0.0f;
                    v16413 = 0.0f;
                    v16414 = 0.0f;
                    v16415 = 0.0f;
                    v16416 = 0.0f;
                    v16417 = 0.0f;
                    v16418 = 0.0f;
                  } else {
                    // 16357
                    uint2 L16370 = t4.Load2((v16347 * 56u) + ((L18.x >> 20u) & 12u));
                    uint L16378 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                    uint2 L16381 = t2.Load2(v21 + 1748u);
                    P float4 L16388 = t12.SampleLevel(s1, float2(asfloat(L16381.x) * (v16274 + (float(((asuint(L16336.x) & 127u) * 10u) | 1u))), asfloat(L16381.y) * (v16276 + (float(((v16347 >> 7u) * 10u) | 1u)))), 0.0f);
                    v16408 = v16347;
                    v16409 = v16352;
                    v16410 = v16355;
                    v16411 = 1.0f;
                    v16412 = v16352;
                    v16413 = asfloat(L16378) * (f16tof32(L16370.y) * 0.88622755f);
                    v16414 = asfloat(L16378) * L16388.z;
                    v16415 = asfloat(L16378) * (f16tof32(L16370.x >> 16u) * 0.88622755f);
                    v16416 = asfloat(L16378) * L16388.y;
                    v16417 = asfloat(L16378) * L16388.x;
                    v16418 = asfloat(L16378) * (f16tof32(L16370.x) * 0.88622755f);
                  }
                }
                // 16407
                P uint v16419 = v16279 + 1u;
                P bool c16407 = !or(v16419 > 7u, v16411 >= 0.01f);
                [branch] if (c16407) {
                  // 16425
                  P uint v16426 = v16278 + 1u;
                  [branch] if (v16426 < 4096u) {
                    v16278 = v16426;
                    v16279 = v16419;
                    v16280 = v16408;
                    v16281 = v16409;
                    v16282 = v16410;
                    v16283 = v16411;
                    v16284 = v16412;
                    v16285 = v16413;
                    v16286 = v16414;
                    v16287 = v16415;
                    v16288 = v16416;
                    v16289 = v16417;
                    v16290 = v16418;
                  } else {
                    return;
                  }
                } else {
                  break;
                }
              }
              // 16424
              v16430 = v16408;
              v16431 = v16409;
              v16432 = v16410;
              v16433 = v16411;
              v16434 = v16412;
              v16435 = v16413;
              v16436 = v16414;
              v16437 = v16415;
              v16438 = v16416;
              v16439 = v16417;
              v16440 = v16418;
            }
            // 16429
            P float v16443 = select(and(v16433 > 0.01f, v15985), 1.0f, 0.0f);
            P float v16449 = select(and(v16432 > 0.01f, v15985), 1.0f, 0.0f);
            v16459 = 0.044328015f * (v16440 * v16443);
            v16460 = 0.044328015f * (v16437 * v16443);
            v16461 = 0.044328015f * (v16435 * v16443);
            v16462 = v16443;
            v16463 = v16430;
            v16464 = v16431;
            v16465 = v16443 * v16439;
            v16466 = v16443 * v16438;
            v16467 = v16443 * v16436;
            v16468 = v16449 * v16434;
            v16469 = v16449;
          }
          // 16458
          P bool v16475 = and(v16469 == 0.0f, select(v13379, v1654, v15984));
          P float v16482 = select(and(v16142 > 1.0f, v16475), saturate(19.999996f * ((-0.95f) + v16142)), select(v16475, 0.0f, select(and(v16462 == 0.0f, v15985), v16464, v16468)));
          [branch] if (v15984) {
            // 17081
            v17083 = 0.0f;
            v17084 = 0.0f;
            v17085 = 0.0f;
          } else {
            P float v16517, v17068, v17069, v17070;
            // 16483
            P bool v16484 = and(v13379, v1655);
            P bool v16485 = and(v16143, v16484);
            P bool v16486 = WaveActiveAnyTrue(v16485);
            [branch] if (v16486) {
              // 16487
              P uint v16488 = v16463 >> 7u;
              uint2 L16501 = t2.Load2(v21 + 1748u);
              P float4 L16510 = t14.SampleLevel(s2, float2(asfloat(L16501.x) * ((mad(asfloat(v16006), 4.0f, 4.0f)) + (float(((v16463 & 127u) * 10u) | 1u))), asfloat(L16501.y) * ((mad(asfloat(v16064), 4.0f, 4.0f)) + (float(((v16488 << 3u) + (v16488 << 1u)) | 1u)))), 0.0f);
              v16517 = select(v16485, saturate(0.001f * ((-1e+03f) + L16510.x)), 1.0f);
            } else {
              v16517 = 1.0f;
            }
            // 16516
            P bool v16519 = and(v16517 < 1.0f, v1654);
            P float v16520 = 1.0f - v16517;
            P float v16522 = select(v16519, v16520 * v16465, 0.0f);
            P float v16524 = select(v16519, v16520 * v16466, 0.0f);
            P float v16526 = select(v16519, v16520 * v16467, 0.0f);
            P bool c16516 = !(v16517 > 0.0f);
            [branch] if (c16516) {
              // 17066
              v17068 = v16522;
              v17069 = v16526;
              v17070 = v16524;
            } else {
              P float v16672, v16673, v17058;
              P uint v16674, v16675, v17059, v17060;
              // 16529
              uint4 L16530 = b129[145u];
              uint4 L16532 = b129[62u];
              P float v16536 = asfloat(L16530.z) + v15672;
              P float v16537 = v16536 * v16536;
              P bool v16538 = v15900 < 0.0f;
              [branch] if (!v16538) {
                // 16670
                v16672 = v15900;
                v16673 = v16537;
                v16674 = v16064;
                v16675 = v16463;
              } else {
                P float v16666, v16667;
                P uint v16668, v16669;
                // 16540
                P float v16541 = (-0.0f) - v15900;
                P float v16543 = max(0.0f, v15672);
                P float v16546 = select(v16543 == 0.0f, 0.0f, v16543 * (1.0f / v16541));
                P uint v16548 = L18.x & 12u;
                uint2 L16550 = t129r.Load2(v16548 + 1772u);
                uint2 L16554 = t129r.Load2(v16548 + 1760u);
                uint2 L16560 = t2.Load2(v21 + 600u);
                P float4 L16564 = t26.SampleLevel(s2, float2(mad(asfloat(L16554.x), mad(v16546, v317, v15670), asfloat(L16550.x)), mad(asfloat(L16554.y), mad(v16546, v310, v15671), asfloat(L16550.y))), 0.0f);
                P float v16568 = v15671 - asfloat(L16560.y);
                P float v16569 = v15670 - asfloat(L16560.x);
                uint L16573 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                P float v16582 = (((sqrt(mad(v16569, v16569, mad(v16568, v16568, v16537)))) - asfloat(L16530.z)) - asfloat(L16532.x)) * asfloat(L16532.z);
                P float v16584 = asfloat(L16573) * L16564.x;
                P float v16585 = asfloat(L16573) * L16564.y;
                P float v16587 = asfloat(L16573) * L16564.z;
                P bool c16540 = !(saturate(v16582) > 0.0f);
                [branch] if (c16540) {
                  // 16664
                  v16666 = v15900;
                  v16667 = v16584;
                  v16668 = asuint(v16585);
                  v16669 = asuint(v16587);
                } else {
                  // 16591
                  P float v16592 = abs(v317);
                  P float v16593 = abs(v310);
                  P float v16594 = abs(v15900);
                  P bool v16597 = and(v16594 >= v16592, v16594 >= v16593);
                  P bool v16598 = v16593 >= v16592;
                  P bool v16602 = v310 < 0.0f;
                  P float v16603 = (-0.0f) - v310;
                  P bool v16607 = v15900 < 0.0f;
                  P bool v16608 = v317 < 0.0f;
                  P float v16614 = 1.0f / (abs((select(v16597, v15900, select(v16598, v310, v317))) * 2.0f));
                  P float v16624 = mad(((select(v16597, select(v16607, v650, v317), select(v16598, v317, select(v16608, v15900, v16541)))) * v16614) + 1.5f, 2.0f, -3.0f);
                  P float v16625 = mad(((select(v16597, v16603, select(v16598, select(v16602, v16541, v15900), v16603))) * v16614) + 1.5f, 2.0f, -3.0f);
                  P float v16626 = (-0.0f) - v16624;
                  P float v16627 = (-0.0f) - v16625;
                  P uint v16628 = uint(select(v16597, select(v16607, 5.0f, 4.0f), select(v16598, select(v16602, 3.0f, 2.0f), select(v16608, 1.0f, 0.0f))));
                  P bool v16629 = v16628 == 1u;
                  P bool v16631 = v16628 == 2u;
                  P bool v16632 = v16628 == 3u;
                  P bool v16634 = v16628 == 4u;
                  P bool v16637 = v16628 == 5u;
                  P float v16638 = select(v16637, v16626, select(or(v16634, or(v16632, v16631)), v16624, select(v16629, -1.0f, 1.0f)));
                  P float v16642 = select(or(v16637, v16634), v16627, select(v16632, -1.0f, select(v16631, 1.0f, v16627)));
                  P float v16647 = select(v16637, -1.0f, select(v16634, 1.0f, select(v16632, v16627, select(v16631, v16625, select(v16629, v16624, v16626)))));
                  P float4 L16648 = t20.SampleLevel(s2, float3(v16638, v16642, v16647), 0.0f);
                  P float4 L16652 = t21.SampleLevel(s2, float3(v16638, v16642, v16647), 0.0f);
                  P float v16659 = mad(L16652.x, v16584, asfloat(L16573) * L16648.x);
                  v16666 = v16659;
                  v16667 = v16659;
                  v16668 = asuint(mad(L16652.y, v16585, asfloat(L16573) * L16648.y));
                  v16669 = asuint(mad(L16652.z, v16587, asfloat(L16573) * L16648.z));
                }
                // 16665
                v16672 = v16666;
                v16673 = v16667;
                v16674 = v16668;
                v16675 = v16669;
              }
              // 16671
              [branch] if (v16538) {
                // 17056
                v17058 = v16673;
                v17059 = v16674;
                v17060 = v16675;
              } else {
                P float v16939, v16940, v16941, v17027, v17028, v17029;
                // 16676
                uint2 L16678 = t2.Load2(v21 + 600u);
                P float v16681 = v15671 - asfloat(L16678.y);
                P float v16682 = v15670 - asfloat(L16678.x);
                P float v16692 = sqrt(mad(v15903, v15903, mad(v15934, v15934, v15901 * v15901)));
                P float v16694 = (((sqrt(mad(v16682, v16682, mad(v16681, v16681, v16673)))) - asfloat(L16530.z)) - asfloat(L16532.x)) * asfloat(L16532.z);
                P float v16701 = select(and(saturate(v16694) <= 0.0f, v1654), saturate(0.02f * ((-1e+02f) + v16692)), 0.0f);
                P bool c16676 = !(v16701 > 0.0f);
                [branch] if (c16676) {
                  // 16937
                  v16939 = 0.0f;
                  v16940 = 0.0f;
                  v16941 = 0.0f;
                } else {
                  P float v16931, v16932, v16933;
                  // 16704
                  uint4 L16705 = b129[173u];
                  uint4 L16707 = b129[174u];
                  P float v16709 = float(L16705.w);
                  P float v16711 = 1.0f / v16709;
                  P float v16715 = asfloat(L16707.x) * mad(v16711, 0.5f, 1.0f);
                  P bool c16704 = or(abs(v15901) > v16715, abs(v15934) > v16715);
                  [branch] if (c16704) {
                    // 16929
                    v16931 = 0.0f;
                    v16932 = 0.0f;
                    v16933 = 0.0f;
                  } else {
                    P uint v16755;
                    // 16721
                    bool f65_ = (((asuint(v16709) >> 23u) & 255u) - 1u) <= 250u;
                    P uint v16728 = (asuint(v16709) & 0x7fffffu) | 0x800000u;
                    P float v16739 = (float(asint(v16728 * ((asuint(v16711) & 0x7fffffu) | 0x800000u)))) * (((asfloat(asuint(v16711) & 0x7fffffffu)) * (asfloat(asuint(v16709) & 0x7f800000u))) * (1.1920929e-07f));
                    P uint v16742 = asuint(v16711) - (asuint(int(round(v16739))));
                    P uint v16746 = (v16728 * ((v16742 & 0x7fffffu) | 0x800000u)) << 1u;
                    v16755 = select(f65_, (v16742 - (select(asint(v16746) > asint(v16728), 1u, 0u))) + (select(asint(v16746) < asint(0u - v16728), 1u, 0u)), asuint(v16711));
                    // 16754
                    P float v16762 = 1.0f / asfloat(L16707.x);
                    P uint v16766 = uint((4.2949668e+09f) * asfloat(v16755));
                    P float v16769 = mad(v16709, mad(v15670, v16762, 1.0f), -0.5f);
                    P float v16770 = mad(v16709, mad(v15671, v16762, 1.0f), -0.5f);
                    P uint v16772 = asuint(int(v16769));
                    P uint v16773 = asuint(int(v16770));
                    P float v16779 = frac(v16769);
                    P float v16781 = select(v16779 >= 1.0f, 0.99999994f, v16779);
                    P uint v16783 = v16772 + 1u;
                    uint64_t v16785 = uint64_t(v16766 + (uint((uint64_t(v16766) * (uint64_t((0u - L16705.w) * v16766))) >> 32ull)));
                    P uint v16793 = v16773 + 1u;
                    uint4 L16794 = b129[177u];
                    P float v16806 = frac(v16770);
                    P float v16808 = select(v16806 >= 1.0f, 0.99999994f, v16806);
                    P float v16809 = 1.0f - v16781;
                    P float v16811 = 1.0f - v16808;
                    P uint v16812 = v16773 - ((uint((uint64_t(v16773) * v16785) >> 32ull)) * L16705.w);
                    P uint v16813 = v16772 - ((uint((uint64_t(v16772) * v16785) >> 32ull)) * L16705.w);
                    P float v16815 = 1.0f / ((abs(v317) + v16672) + abs(v310));
                    P uint v16816 = v16783 - ((uint((uint64_t(v16783) * v16785) >> 32ull)) * L16705.w);
                    P uint v16823 = v16793 - ((uint((uint64_t(v16793) * v16785) >> 32ull)) * L16705.w);
                    P uint v16825 = select(and(L16705.w <= v16812, v16484), v16812 - L16705.w, v16812);
                    P uint v16828 = select(and(L16705.w <= v16813, v16484), v16813 - L16705.w, v16813);
                    P float v16831 = float(L16794.x);
                    P uint v16835 = select(and(L16705.w <= v16816, v16484), v16816 - L16705.w, v16816);
                    P uint v16843 = select(and(L16705.w <= v16823, v16484), v16823 - L16705.w, v16823);
                    P float v16844 = (mad((v317 - v310) * 0.5f, v16815, 0.5f)) * v16831;
                    P float v16847 = (-0.5f) + v16831;
                    P float v16850 = (mad((v310 + v317) * 0.5f, v16815, 0.5f)) * v16831;
                    P float v16857 = max(min(v16844, 0.5f), min(max(v16844, 0.5f), v16847));
                    P float v16862 = max(min(v16850, 0.5f), min(max(v16850, 0.5f), v16847));
                    P float v16866 = 1.0f / float(L16794.x * L16705.w);
                    P float v16869 = mad(v16831, float(asint(select(and(L16705.w <= v16828, v16484), v16828 - L16705.w, v16828))), v16862);
                    P float v16871 = mad(v16831, float(asint(select(and(L16705.w <= v16825, v16484), v16825 - L16705.w, v16825))), v16857);
                    P float v16872 = v16811 * v16809;
                    uint L16878 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                    P float v16880 = mad(v16831, float(asint(select(and(L16705.w <= v16835, v16484), v16835 - L16705.w, v16835))), v16862);
                    P float v16883 = select(v16869 == 0.0f, 0.0f, v16869 * v16866);
                    P float v16886 = select(v16871 == 0.0f, 0.0f, v16871 * v16866);
                    P float v16888 = v16811 * v16781;
                    P float v16891 = select(v16880 == 0.0f, 0.0f, v16880 * v16866);
                    P float v16892 = mad(v16831, float(asint(select(and(L16705.w <= v16843, v16484), v16843 - L16705.w, v16843))), v16857);
                    P float4 L16893 = t16.SampleLevel(s2, float2(v16883, v16886), 0.0f);
                    P float4 L16897 = t16.SampleLevel(s2, float2(v16891, v16886), 0.0f);
                    P float v16903 = select(v16892 == 0.0f, 0.0f, v16892 * v16866);
                    P float4 L16904 = t16.SampleLevel(s2, float2(v16883, v16903), 0.0f);
                    P float4 L16908 = t16.SampleLevel(s2, float2(v16891, v16903), 0.0f);
                    P float v16915 = v16809 * v16808;
                    P float v16919 = v16808 * v16781;
                    v16931 = asfloat(L16878) * (mad(L16908.z, v16919, mad(L16904.z, v16915, mad(L16897.z, v16888, L16893.z * v16872))));
                    v16932 = asfloat(L16878) * (mad(L16908.x, v16919, mad(L16904.x, v16915, mad(L16897.x, v16888, L16893.x * v16872))));
                    v16933 = asfloat(L16878) * (mad(L16908.y, v16919, mad(L16904.y, v16915, mad(L16897.y, v16888, L16893.y * v16872))));
                  }
                  // 16930
                  v16939 = v16931 * v16701;
                  v16940 = v16933 * v16701;
                  v16941 = v16932 * v16701;
                }
                // 16938
                P float v16948 = select(and(v16939 == 0.0f, and(v16940 == 0.0f, and(v16941 == 0.0f, v16484))), 0.0f, v16701);
                P bool c16938 = !(v16948 < 1.0f);
                [branch] if (c16938) {
                  // 17025
                  v17027 = v16939;
                  v17028 = v16940;
                  v17029 = v16941;
                } else {
                  // 16951
                  P float v16952 = abs(v317);
                  P float v16953 = abs(v310);
                  P float v16954 = abs(v16672);
                  P bool v16957 = and(v16954 >= v16952, v16954 >= v16953);
                  P bool v16958 = v16953 >= v16952;
                  P bool v16962 = v310 < 0.0f;
                  P float v16963 = (-0.0f) - v310;
                  P float v16964 = (-0.0f) - v16672;
                  P bool v16968 = v16672 < 0.0f;
                  P bool v16969 = v317 < 0.0f;
                  P float v16975 = 1.0f / (abs((select(v16957, v16672, select(v16958, v310, v317))) * 2.0f));
                  uint L16988 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                  P float v16990 = mad(((select(v16957, select(v16968, v650, v317), select(v16958, v317, select(v16969, v16672, v16964)))) * v16975) + 1.5f, 2.0f, -3.0f);
                  P float v16991 = mad(((select(v16957, v16963, select(v16958, select(v16962, v16964, v16672), v16963))) * v16975) + 1.5f, 2.0f, -3.0f);
                  P float v16992 = (-0.0f) - v16990;
                  P float v16993 = (-0.0f) - v16991;
                  P uint v16994 = uint(select(v16957, select(v16968, 5.0f, 4.0f), select(v16958, select(v16962, 3.0f, 2.0f), select(v16969, 1.0f, 0.0f))));
                  P bool v16995 = v16994 == 1u;
                  P bool v16997 = v16994 == 2u;
                  P bool v16998 = v16994 == 3u;
                  P bool v17000 = v16994 == 4u;
                  P bool v17003 = v16994 == 5u;
                  P float v17013 = select(v17003, -1.0f, select(v17000, 1.0f, select(v16998, v16993, select(v16997, v16991, select(v16995, v16990, v16992)))));
                  P float4 L17014 = t27.SampleLevel(s2, float3(select(v17003, v16992, select(or(v17000, or(v16998, v16997)), v16990, select(v16995, -1.0f, 1.0f))), select(or(v17003, v17000), v16993, select(v16998, -1.0f, select(v16997, 1.0f, v16993))), v17013), 0.0f);
                  P float v17018 = 1.0f - v16948;
                  v17027 = mad(asfloat(L16988), L17014.z * v17018, v16939);
                  v17028 = mad(asfloat(L16988), L17014.y * v17018, v16940);
                  v17029 = mad(asfloat(L16988), L17014.x * v17018, v16941);
                }
                // 17026
                uint4 L17031 = t2.Load4(v21 + 1820u);
                P uint v17036 = asuint(1.0f / asfloat(L17031.y));
                P uint v17037 = v17036 & 0x7fffffffu;
                P float v17047 = mad(saturate(select(v16692 == 0.0f, 0.0f, (asfloat(select(and(v17037 == 0x7f800000u, v16484), v17037, v17036))) * v16692)), 1.0f - asfloat(L17031.x), asfloat(L17031.x));
                v17058 = asfloat(L17031.w) * (v17047 * v17029);
                v17059 = asuint(asfloat(L17031.w) * (v17047 * v17028));
                v17060 = asuint(asfloat(L17031.w) * (v17047 * v17027));
              }
              // 17057
              v17068 = mad(v17058, v16517, v16522);
              v17069 = mad(asfloat(v17060), v16517, v16526);
              v17070 = mad(asfloat(v17059), v16517, v16524);
            }
            // 17067
            P float v17077 = saturate(0.05f * ((-2e+01f) + (sqrt(mad(v15903, v15903, mad(v15934, v15934, v15901 * v15901))))));
            v17083 = v17077 * v17068;
            v17084 = v17077 * v17069;
            v17085 = v17077 * v17070;
          }
          // 17082
          [branch] if (v15654) {
            // 18048
            v18050 = 0.0f;
            v18051 = 0.0f;
            v18052 = 0.0f;
          } else {
            P uint v17157, v17176, v17177, v17178;
            P float v18045, v18046, v18047;
            // 17086
            uint3 L17088 = t2.Load3(v21 + 1756u);
            uint3 L17093 = t2.Load3(v21 + 1784u);
            P float v17096 = v15934 - asfloat(L17088.x);
            P float v17098 = v15901 - asfloat(L17088.y);
            P float v17100 = v15903 - asfloat(L17088.z);
            P float v17110 = max(max(asfloat(asuint(v17096) & 0x7fffffffu), asfloat(asuint(v17098) & 0x7fffffffu)), asfloat(asuint(v17100) & 0x7fffffffu));
            P float v17116 = sqrt(mad(v15903, v15903, mad(v15934, v15934, v15901 * v15901)));
            P uint v17117 = uint(log2(asfloat(L17093.z) * v17110));
            P float v17121 = (0.03125f * asfloat(L17093.x)) * (float(1u << (v17117 & 31u)));
            bool f66_ = !(v17117 < 6u);
            P float v17125 = 1.0f / v17121;
            uint L17139 = t2.Load(v21 + 1772u);
            P float v17142 = float(asint(L17139));
            P uint v17152 = (((L17139 * v17117) + (uint(v17142 * (mad(select(v17096 == 0.0f, 0.0f, v17096 * v17125), 0.5f, 0.5f))))) * L17139) + (uint(v17142 * (mad(select(v17098 == 0.0f, 0.0f, v17098 * v17125), 0.5f, 0.5f))));
            v17157 = select(f66_, 0xffffffffu, (v17152 * L17139) + (uint(v17142 * (mad(select(v17100 == 0.0f, 0.0f, v17100 * v17125), 0.5f, 0.5f)))));
            // 17156
            P bool v17158 = v17157 != 0xffffffffu;
            P bool v17160 = and(v17158, v15985);
            P uint v17161 = select(v17160, v17157 << 3u, 0xffffffffu);
            [branch] if (!v17158) {
              // 17174
              v17176 = 0xffffffffu;
              v17177 = 0u;
              v17178 = 0u;
            } else {
              // 17163
              P float4 L17165 = t13.Load(min(v17161, 0x7ffffffu));
              v17176 = select(and((asuint(L17165.x) & 0xffffff7fu) == 0u, v17160), 0xffffffffu, 0u);
              v17177 = asuint(L17165.x) & 0xffffff00u;
              v17178 = asuint(L17165.x) & 255u;
            }
            // 17175
            [branch] if (v17176 == 0xffffffffu) {
              // 18043
              v18045 = 0.0f;
              v18046 = 0.0f;
              v18047 = 0.0f;
            } else {
              P uint v17184;
              P float v17185, v17186, v17187, v18037, v18038, v18039;
              // 17180
              P float v17181 = (5e-06f) * v17116;
              P float v17182 = 0.025f * v17116;
              v17184 = 0u;
              v17185 = 0.0f;
              v17186 = 0.0f;
              v17187 = 0.0f;
              [loop] for (;;) {
                P uint v17206;
                // 17183
                [branch] if (v17184 == 0u) {
                  // 17204
                  v17206 = v17177;
                } else {
                  P uint v17203;
                  // 17189
                  [branch] if (((1u << ((v17184 - 1u) & 31u)) & v17178) != 0u) {
                    // 17196
                    P float4 L17199 = t13.Load(min(v17184 + v17161, 0x7ffffffu));
                    v17203 = asuint(L17199.x);
                  } else {
                    // 17195
                    v17203 = 0u;
                  }
                  // 17202
                  v17206 = v17203;
                }
                // 17205
                P uint v17207 = WaveActiveBitOr(v17206);
                [branch] if (v17207 == 0u) {
                  // 18035
                  v18037 = v17185;
                  v18038 = v17186;
                  v18039 = v17187;
                } else {
                  P uint v17213, v17217;
                  P float v17214, v17215, v17216, v18026, v18027, v18028;
                  // 17209
                  P uint v17211 = (v17184 << 5u) - 8u;
                  v17213 = 0u;
                  v17214 = v17185;
                  v17215 = v17186;
                  v17216 = v17187;
                  v17217 = v17207;
                  [loop] for (;;) {
                    // 17212
                    P uint v17218 = firstbitlow(v17217);
                    P uint v17220 = 1u << (v17218 & 31u);
                    [branch] if ((v17220 & v17206) != 0u) {
                      P float v17484, v18013, v18014, v18015, v18016;
                      // 17224
                      P uint v17226 = (v17211 + v17218) << 9u;
                      P uint v17228 = (L18.x >> 28u) & 12u;
                      P uint v17229 = min(v17228, 0x7fffffc0u);
                      P uint v17230 = 0x7fffffc0u - v17229;
                      P uint v17232 = min(v17226 + v17228, 0x7fffffc0u);
                      uint3 L17233 = t0.Load3(v17232);
                      P uint v17239 = min((v17226 + 16u) + v17228, 0x7fffffc0u);
                      uint3 L17240 = t0.Load3(v17239);
                      uint4 L17248 = t0.Load4(min(v17226 | 32u, v17230) + v17229);
                      uint2 L17260 = t0.Load2(min(v17226 | 56u, v17230) + v17229);
                      P float v17265 = f16tof32(L17240.y >> 16u);
                      P float v17267 = asfloat(L17233.y) - v15901;
                      P float v17268 = asfloat(L17233.x) - v15934;
                      P float v17270 = f16tof32(L17248.x >> 16u);
                      P float v17272 = asfloat(L17233.z) - v15903;
                      P float v17273 = f16tof32(L17240.y);
                      P float v17277 = f16tof32(L17248.x);
                      P float v17280 = f16tof32(L17248.w & 65535u);
                      P float v17281 = f16tof32(L17240.z);
                      P float v17284 = f16tof32(L17248.w >> 16u);
                      P float v17285 = f16tof32(L17248.y);
                      P float v17290 = rsqrt(max(mad(v17281, v17281, mad(v17273, v17273, v17265 * v17265)), 1.1754944e-38f));
                      P float v17291 = mad(v17272, v17272, mad(v17268, v17268, v17267 * v17267));
                      P float v17293 = rsqrt(max(mad(v17285, v17285, mad(v17277, v17277, v17270 * v17270)), 1.1754944e-38f));
                      P float v17295 = rsqrt(max(v17291, 1.1754944e-38f));
                      P float v17296 = v17290 * v17273;
                      P float v17297 = v17290 * v17265;
                      P float v17298 = v17290 * v17281;
                      P float v17299 = v17293 * v17270;
                      P float v17300 = v17293 * v17277;
                      P float v17301 = v17293 * v17285;
                      P float v17305 = v17295 * v17268;
                      P float v17306 = v17295 * v17267;
                      P float v17307 = v17295 * v17272;
                      P float v17309 = mad(v17301, v17297, (-0.0f) - (v17299 * v17298));
                      P float v17311 = mad(v17300, v17298, (-0.0f) - (v17301 * v17296));
                      P float v17313 = mad(v17299, v17296, (-0.0f) - (v17300 * v17297));
                      [branch] if ((L17240.z & 0x20000u) != 0u) {
                        // 17482
                        v17484 = 0.0f;
                      } else {
                        P float v17468;
                        // 17314
                        P uint v17317 = min((v17226 + 24u) + v17228, 0x7fffffc0u);
                        uint L17318 = t0.Load(v17317);
                        P float v17324 = select(((L17318 >> 20u) & 1u) == 1u, 0.0f, 1.0f);
                        [branch] if ((L17318 & 0x1000000u) == 0u) {
                          // 17466
                          v17468 = v17324;
                        } else {
                          P float v17456;
                          // 17327
                          P uint v17328 = L17260.y >> 24u;
                          [branch] if (v17328 == 0u) {
                            // 17454
                            v17456 = 1.0f;
                          } else {
                            // 17330
                            uint4 L17335 = t0.Load4(min((v17226 + 160u) + v17228, 0x7fffffc0u));
                            P float v17340 = (-0.0f) - v17267;
                            P float v17342 = (-0.0f) - v17268;
                            P float v17344 = (-0.0f) - v17272;
                            P float v17347 = saturate((mad(v17344, asfloat(L17335.z), mad(v17342, asfloat(L17335.x), v17340 * asfloat(L17335.y)))) + asfloat(L17335.w));
                            P float v17348 = v17347 * v17347;
                            [branch] if (v17328 == 1u) {
                              // 17453
                              v17456 = v17348;
                            } else {
                              P uint v17407, v17408;
                              P float v17409, v17448;
                              // 17349
                              uint4 L17359 = t0.Load4(min(v17226 | 192u, v17230) + v17229);
                              uint4 L17366 = t0.Load4(min(v17226 | 224u, v17230) + v17229);
                              uint4 L17373 = t0.Load4(min(v17226 | 256u, v17230) + v17229);
                              uint4 L17380 = t0.Load4(min(v17226 | 288u, v17230) + v17229);
                              uint4 L17387 = t0.Load4(min(v17226 | 320u, v17230) + v17229);
                              uint4 L17394 = t0.Load4(min(v17226 | 352u, v17230) + v17229);
                              uint4 L17401 = t0.Load4(min(v17226 | 384u, v17230) + v17229);
                              v17407 = 0u;
                              v17408 = 1u;
                              v17409 = v17348;
                              [loop] for (;;) {
                                // 17406
                                P bool v17410 = v17408 == 2u;
                                P bool v17415 = v17408 == 3u;
                                P bool v17420 = v17408 == 4u;
                                P float v17421 = select(v17420, asfloat(L17380.x), select(v17415, asfloat(L17373.x), select(v17410, asfloat(L17366.x), asfloat(L17359.x))));
                                P float v17422 = select(v17420, asfloat(L17380.w), select(v17415, asfloat(L17373.w), select(v17410, asfloat(L17366.w), asfloat(L17359.w))));
                                P float v17423 = select(v17420, asfloat(L17380.z), select(v17415, asfloat(L17373.z), select(v17410, asfloat(L17366.z), asfloat(L17359.z))));
                                P float v17424 = select(v17420, asfloat(L17380.y), select(v17415, asfloat(L17373.y), select(v17410, asfloat(L17366.y), asfloat(L17359.y))));
                                P bool v17425 = v17408 == 5u;
                                P bool v17430 = v17408 == 6u;
                                P bool v17435 = v17408 == 7u;
                                P float v17438 = v17340 * (select(v17435, asfloat(L17401.y), select(v17430, asfloat(L17394.y), select(v17425, asfloat(L17387.y), v17424))));
                                P uint v17441 = v17408 + 1u;
                                P float v17442 = mad(v17342, select(v17435, asfloat(L17401.x), select(v17430, asfloat(L17394.x), select(v17425, asfloat(L17387.x), v17421))), v17438);
                                P float v17444 = mad(v17344, select(v17435, asfloat(L17401.z), select(v17430, asfloat(L17394.z), select(v17425, asfloat(L17387.z), v17423))), v17442);
                                P float v17445 = v17444 + (select(v17435, asfloat(L17401.w), select(v17430, asfloat(L17394.w), select(v17425, asfloat(L17387.w), v17422))));
                                P float v17446 = saturate(v17445);
                                v17448 = (v17446 * v17446) * v17409;
                                P uint v17449 = v17407 + 1u;
                                [branch] if (or(v17441 == v17328, v17449 >= 4096u)) {
                                  break;
                                } else {
                                  v17407 = v17449;
                                  v17408 = v17441;
                                  v17409 = v17448;
                                }
                              }
                              // 17452
                              v17456 = v17448;
                            }
                          }
                          // 17455
                          uint L17458 = t0.Load(v17317);
                          v17468 = v17324 * (select(((L17458 >> 27u) & 1u) == 1u, 1.0f - v17456, v17456));
                        }
                        // 17467
                        uint L17470 = t0.Load(v17239);
                        v17484 = ((f16tof32((L17470 >> 17u) & 32736u)) * v17468) * (saturate((1.0f / max(0.0001f, v17181)) * f16tof32(L17248.w)));
                      }
                      // 17483
                      uint L17488 = t0.Load(min((v17226 + 24u) + v17228, 0x7fffffc0u));
                      P uint v17491 = L17488 >> 30u;
                      P bool v17492 = v17491 != 0u;
                      P bool c17483 = or(v17484 > 0.0f, v17484 < 0.0f);
                      [branch] if (c17483) {
                        P float v17995;
                        // 17497
                        P float v17500 = f16tof32(L17248.w);
                        P float v17501 = v17500 * v17500;
                        P float v17503 = f16tof32(L17260.y & 65535u);
                        P float v17506 = mad(v17272, v17298, mad(v17268, v17296, v17267 * v17297));
                        uint2 L17509 = t0.Load2(min((v17226 + 88u) + v17228, 0x7fffffc0u));
                        [branch] if (v17491 != 1u) {
                          // 17611
                          [branch] if (v17492) {
                            // 17636
                            [branch] if (v17491 != 2u) {
                              P float v17993;
                              // 17693
                              P bool c17693 = v17506 < (-0.0f);
                              [branch] if (c17693) {
                                // 17696
                                P float v17703 = (-0.0f) - v17268;
                                P float v17713 = (-0.0f) - v17272;
                                P float v17714 = mad(v17713, v17301, mad(v17703, v17300, (-0.0f) - (v17267 * v17299)));
                                P float v17715 = mad(v17713, v17313, mad(v17703, v17309, (-0.0f) - (v17267 * v17311)));
                                P bool v17720 = v17714 >= 0.0f;
                                P float v17721 = (-0.0f) - v17715;
                                P float v17722 = (-0.0f) - v17267;
                                P float v17727 = mad(v17299, v17280, (-0.0f) - (v17311 * v17284));
                                P float v17731 = mad(v17300, v17280, (-0.0f) - (v17309 * v17284));
                                P float v17733 = mad(v17301, v17280, (-0.0f) - (v17313 * v17284));
                                P float v17735 = v17727 + v17267;
                                P float v17736 = (-0.0f) - (select(v17720, v17280, (-0.0f) - v17280));
                                P float v17737 = mad(v17736, v17299, mad(v17721, v17311, v17722));
                                P float v17738 = mad(v17736, v17300, mad(v17721, v17309, v17703));
                                P float v17740 = mad((-0.0f) - v17311, v17284, mad(v17280, (-0.0f) - v17299, v17267));
                                P float v17741 = mad(v17736, v17301, mad(v17721, v17313, v17713));
                                P float v17742 = v17731 + v17268;
                                P float v17746 = mad((-0.0f) - v17309, v17284, mad(v17280, (-0.0f) - v17300, v17268));
                                P float v17749 = mad((-0.0f) - v17313, v17284, mad(v17280, (-0.0f) - v17301, v17272));
                                P float v17751 = mad(v17311, v17284, mad(v17299, v17280, v17267));
                                P bool v17752 = v17715 >= 0.0f;
                                P float v17754 = v17733 + v17272;
                                P float v17757 = v17268 - v17731;
                                P float v17758 = v17267 - v17727;
                                P float v17759 = mad(v17309, v17284, mad(v17300, v17280, v17268));
                                P float v17761 = rsqrt(max(mad(v17741, v17741, mad(v17738, v17738, v17737 * v17737)), 1.1754944e-38f));
                                P float v17763 = mad(v17313, v17284, mad(v17301, v17280, v17272));
                                P float v17764 = (-0.0f) - v17714;
                                P float v17775 = (-0.0f) - (select(v17752, v17284, (-0.0f) - v17284));
                                P float v17776 = mad(v17775, v17311, mad(v17764, v17299, v17722));
                                P float v17777 = mad(v17775, v17309, mad(v17764, v17300, v17703));
                                P float v17778 = mad(v17775, v17313, mad(v17764, v17301, v17713));
                                P float v17782 = rsqrt(max(mad(v17754, v17754, mad(v17742, v17742, v17735 * v17735)), 1.1754944e-38f));
                                P float v17784 = v17272 - v17733;
                                P float v17788 = rsqrt(max(mad(v17749, v17749, mad(v17746, v17746, v17740 * v17740)), 1.1754944e-38f));
                                uint4 L17789 = t0.Load4(v17232);
                                uint4 L17792 = t0.Load4(v17239);
                                P float v17796 = mad(v17761 * v17741, v17301, mad(v17761 * v17738, v17300, (v17761 * v17737) * v17299));
                                P float v17799 = rsqrt(max(mad(v17763, v17763, mad(v17759, v17759, v17751 * v17751)), 1.1754944e-38f));
                                P float v17800 = v17782 * v17754;
                                P float v17801 = v17782 * v17735;
                                P float v17802 = v17782 * v17742;
                                P float v17804 = v17788 * v17746;
                                P float v17805 = v17788 * v17749;
                                P float v17807 = v17788 * v17740;
                                P float v17809 = rsqrt(max(mad(v17778, v17778, mad(v17777, v17777, v17776 * v17776)), 1.1754944e-38f));
                                P float v17814 = v17799 * v17763;
                                P float v17816 = mad(v17802, v17805, (-0.0f) - (v17800 * v17804));
                                P float v17818 = mad(v17800, v17807, (-0.0f) - (v17801 * v17805));
                                P float v17820 = v17799 * v17759;
                                P float v17821 = v17799 * v17751;
                                P float v17825 = rsqrt(max(mad(v17784, v17784, mad(v17757, v17757, v17758 * v17758)), 1.1754944e-38f));
                                P float v17827 = mad(v17801, v17804, (-0.0f) - (v17802 * v17807));
                                P float v17831 = mad(v17820, v17800, (-0.0f) - (v17814 * v17802));
                                P float v17835 = mad(v17814, v17801, (-0.0f) - (v17821 * v17800));
                                P float v17839 = v17825 * v17784;
                                P float v17840 = v17825 * v17758;
                                P float v17842 = rsqrt(max(mad(v17827, v17827, mad(v17818, v17818, v17816 * v17816)), 1.1754944e-38f));
                                P float v17843 = v17825 * v17757;
                                P float v17845 = mad(v17821, v17802, (-0.0f) - (v17820 * v17801));
                                P float v17853 = v17842 * v17818;
                                P float v17855 = mad(v17843, v17814, (-0.0f) - (v17839 * v17820));
                                P float v17857 = mad(v17839, v17821, (-0.0f) - (v17840 * v17814));
                                P float v17860 = rsqrt(max(mad(v17845, v17845, mad(v17835, v17835, v17831 * v17831)), 1.1754944e-38f));
                                P float v17864 = mad(v17840, v17805, (-0.0f) - (v17839 * v17807));
                                P float v17866 = mad(v17839, v17804, (-0.0f) - (v17843 * v17805));
                                P float v17869 = mad(v17840, v17820, (-0.0f) - (v17843 * v17821));
                                P float v17871 = v17842 * v17816;
                                P float v17873 = v17860 * v17831;
                                P float v17875 = mad(v17843, v17807, (-0.0f) - (v17840 * v17804));
                                P float v17877 = v17860 * v17835;
                                P float v17882 = rsqrt(max(mad(v17869, v17869, mad(v17857, v17857, v17855 * v17855)), 1.1754944e-38f));
                                P float v17883 = v17842 * v17827;
                                P float v17885 = v17860 * v17845;
                                P float v17890 = rsqrt(max(mad(v17875, v17875, mad(v17864, v17864, v17866 * v17866)), 1.1754944e-38f));
                                P float v17891 = mad(v17809 * v17778, v17313, mad(v17809 * v17777, v17309, (v17809 * v17776) * v17311));
                                P float v17892 = mad(v17883, v17885, mad(v17853, v17877, v17871 * v17873));
                                P float v17893 = v17882 * v17855;
                                P float v17894 = v17882 * v17857;
                                P float v17895 = v17882 * v17869;
                                P float v17898 = abs(v17892);
                                P float v17902 = v17890 * v17866;
                                P float v17903 = v17890 * v17864;
                                P float v17906 = v17890 * v17875;
                                P float v17910 = mad(v17885, v17895, mad(v17877, v17894, v17873 * v17893));
                                P float v17911 = sqrt(1.0f - v17898);
                                P float v17914 = mad(mad(mad(mad(-0.0043601324f, v17898, 0.019467467f), v17898, -0.045130268f), v17898, 0.08797309f), v17898, -0.21453293f);
                                P float v17915 = abs(v17910);
                                P float v17918 = mad(v17895, v17906, mad(v17894, v17903, v17893 * v17902));
                                P float v17919 = mad(v17906, v17883, mad(v17903, v17853, v17902 * v17871));
                                P float v17920 = mad(v17914, v17898, 1.5707964f);
                                P float v17923 = f16tof32(L17789.w) * v17291;
                                P float v17924 = abs(v17918);
                                P float v17926 = abs(v17919);
                                P float v17935 = mad(mad(mad(mad(-0.0043601324f, v17915, 0.019467467f), v17915, -0.045130268f), v17915, 0.08797309f), v17915, -0.21453293f);
                                P float v17938 = sqrt(1.0f - v17915);
                                P float v17939 = mad(v17935, v17915, 1.5707964f);
                                P float v17941 = mad(mad(mad(mad(-0.0043601324f, v17924, 0.019467467f), v17924, -0.045130268f), v17924, 0.08797309f), v17924, -0.21453293f);
                                P float v17942 = sqrt(1.0f - v17924);
                                P float v17948 = mad(v17941, v17924, 1.5707964f);
                                P float v17952 = sqrt(1.0f - v17926);
                                P float v17953 = mad(mad(mad(mad(-0.0043601324f, v17926, 0.019467467f), v17926, -0.045130268f), v17926, 0.08797309f), v17926, -0.21453293f);
                                P float v17958 = saturate(mad(select(v17720, (-0.0f) - v17796, v17796), f16tof32(L17792.w), f16tof32(L17792.w >> 16u)));
                                P float v17965 = mad(v17953, v17926, 1.5707964f);
                                P float v17970 = saturate(mad(select(v17752, (-0.0f) - v17891, v17891), f16tof32(L17248.z), f16tof32(L17248.z >> 16u)));
                                P float v17974 = ((-6.2831855f) + (select(v17892 < (-0.0f), v17920 * v17911, mad((-0.0f) - v17920, v17911, 3.1415927f)))) + (select(v17910 < (-0.0f), v17939 * v17938, mad((-0.0f) - v17939, v17938, 3.1415927f)));
                                P float v17984 = ((saturate(mad((-0.0f) - v17923, v17923, 1.0f))) * v17958) * v17970;
                                P float v17985 = (((asfloat(L17509.x) * v17484) * (saturate(mad(v17503, v17291, asfloat(L17260.x))))) * mad(-2.0f, v17958, 3.0f)) * mad(v17970, -2.0f, 3.0f);
                                P float v17987 = (v17974 + (select(v17918 < (-0.0f), v17948 * v17942, mad((-0.0f) - v17948, v17942, 3.1415927f)))) + (select(v17919 < (-0.0f), v17965 * v17952, mad((-0.0f) - v17965, v17952, 3.1415927f)));
                                v17993 = (v17985 * (v17984 * v17984)) * max(0.0f, v17987);
                              } else {
                                // 17695
                                v17993 = 0.0f;
                              }
                              // 17992
                              v17995 = v17993;
                            } else {
                              // 17638
                              uint4 L17639 = t0.Load4(v17232);
                              P float v17646 = v17284 * v17297;
                              P float v17647 = v17284 * v17296;
                              P float v17648 = v17284 * v17298;
                              P float v17652 = (-0.0f) - (0.5f * v17284);
                              P float v17653 = mad(v17297, v17652, asfloat(L17639.y));
                              P float v17654 = mad(v17296, v17652, asfloat(L17639.x));
                              P float v17655 = mad(v17298, v17652, asfloat(L17639.z));
                              P float v17664 = mad(v15903 - v17655, v17648, mad(v15934 - v17654, v17647, (v15901 - v17653) * v17646));
                              P float v17668 = saturate(select(v17664 == 0.0f, 0.0f, v17664 * (1.0f / (mad(v17648, v17648, mad(v17647, v17647, v17646 * v17646))))));
                              P float v17669 = mad(v17668, v17646, v17653 - v15901);
                              P float v17671 = mad(v17668, v17647, v17654 - v15934);
                              P float v17673 = mad(v17668, v17648, v17655 - v15903);
                              P float v17675 = mad(v17673, v17673, mad(v17671, v17671, v17669 * v17669));
                              P float v17677 = v17675 * f16tof32(L17639.w);
                              P float v17683 = saturate(mad((-0.0f) - v17677, v17677, 1.0f));
                              P float v17692 = (asfloat(L17509.x) * (select(v17501 == 0.0f, 0.0f, v17501 * (1.0f / (v17675 + v17182))))) * (((v17683 * v17683) * v17484) * (saturate(mad(v17675, v17503, asfloat(L17260.x)))));
                              v17995 = v17692;
                            }
                          } else {
                            // 17612
                            uint L17617 = t0.Load(min((v17226 + 12u) + v17228, 0x7fffffc0u));
                            P float v17628 = f16tof32(L17617) * v17291;
                            P float v17631 = saturate(mad((-0.0f) - v17628, v17628, 1.0f));
                            P float v17635 = (asfloat(L17509.x) * (select(v17501 == 0.0f, 0.0f, (1.0f / (v17291 + v17182)) * v17501))) * (((v17631 * v17631) * v17484) * (saturate(mad(v17503, v17291, asfloat(L17260.x)))));
                            v17995 = v17635;
                          }
                        } else {
                          // 17513
                          P float v17517 = mad(v17297, v17506, (-0.0f) - v17267);
                          P float v17519 = mad(v17296, v17506, (-0.0f) - v17268);
                          P float v17527 = mad(v17298, v17506, (-0.0f) - v17272);
                          P float v17536 = saturate((max(0.0f, ((-0.0f) - v17506) + ((-0.0f) - f16tof32(L17509.y >> 16u)))) * f16tof32(L17509.y));
                          uint2 L17543 = t0.Load2(min((v17226 + 64u) + v17228, 0x7fffffc0u));
                          uint4 L17548 = t0.Load4(v17232);
                          uint4 L17551 = t0.Load4(v17239);
                          P float v17560 = f16tof32(L17543.y >> 16u);
                          P float v17566 = mad(saturate(mad((-0.0f) - v17298, v17307, mad(v17296, (-0.0f) - v17305, (-0.0f) - (v17297 * v17306)))), f16tof32(L17551.w), f16tof32(L17551.w >> 16u));
                          P float v17567 = saturate(v17566);
                          P float v17568 = 0.003921569f * float(L17543.x >> 24u);
                          P float v17572 = f16tof32(L17548.w) * v17291;
                          P float v17574 = mad(v17297, v17568, v17267);
                          P float v17575 = mad(v17296, v17568, v17268);
                          P float v17578 = saturate(mad((-0.0f) - v17572, v17572, 1.0f));
                          P float v17579 = mad(v17298, v17568, v17272);
                          P float v17580 = v17567 * v17567;
                          P float v17586 = (-0.0f) - v17567;
                          P float v17590 = (mad((v17536 * v17536) * (f16tof32(L17543.y) + ((-0.0f) - v17560)), mad(v17536, -2.0f, 3.0f), v17560)) * (sqrt(mad(v17527, v17527, mad(v17519, v17519, v17517 * v17517))));
                          P float v17591 = saturate(v17590);
                          P float v17602 = ((((v17578 * v17578) * v17484) * (saturate(mad(v17503, v17291, asfloat(L17260.x))))) * v17567) * (mad(v17580 * v17580, mad(v17586, v17567, mad(v17586, v17567, 3.0f)), mad(v17567, v17586, v17567)));
                          P float v17607 = select(v17501 == 0.0f, 0.0f, v17501 * (1.0f / ((v17501 + v17182) + (mad(v17579, v17579, mad(v17575, v17575, v17574 * v17574))))));
                          v17995 = (asfloat(L17509.x) * v17607) * (v17602 * (mad((-0.0f) - (v17591 * v17591), mad(v17591, -2.0f, 3.0f), 1.0f)));
                        }
                        // 17994
                        uint L17996 = t0.Load(v17239);
                        uint4 L18004 = t3.Load4(((L17996 & 511u) << 4u) + ((L18.x >> 22u) & 12u));
                        v18013 = v17995;
                        v18014 = asfloat(L18004.z) * asfloat(L18004.w);
                        v18015 = asfloat(L18004.y) * asfloat(L18004.w);
                        v18016 = asfloat(L18004.x) * asfloat(L18004.w);
                      } else {
                        // 17496
                        v18013 = 0.0f;
                        v18014 = 0.0f;
                        v18015 = 0.0f;
                        v18016 = 0.0f;
                      }
                      // 18012
                      P bool v18017 = v18013 > 0.0f;
                      P float v18018 = 0.07957747f * v18013;
                      v18026 = select(v18017, mad(v18018, v18014, v17214), v17214);
                      v18027 = select(v18017, mad(v18018, v18015, v17215), v17215);
                      v18028 = select(v18017, mad(v18018, v18016, v17216), v17216);
                    } else {
                      // 17223
                      v18026 = v17214;
                      v18027 = v17215;
                      v18028 = v17216;
                    }
                    // 18025
                    P uint v18029 = v17220 ^ v17217;
                    [branch] if (v17217 == v17220) {
                      break;
                    } else {
                      // 18031
                      P uint v18032 = v17213 + 1u;
                      [branch] if (v18032 < 4096u) {
                        v17213 = v18032;
                        v17214 = v18026;
                        v17215 = v18027;
                        v17216 = v18028;
                        v17217 = v18029;
                      } else {
                        return;
                      }
                    }
                  }
                  // 18034
                  v18037 = v18026;
                  v18038 = v18027;
                  v18039 = v18028;
                }
                // 18036
                P uint v18040 = v17184 + 1u;
                [branch] if (v18040 == 8u) {
                  break;
                } else {
                  v17184 = v18040;
                  v17185 = v18037;
                  v17186 = v18038;
                  v17187 = v18039;
                }
              }
              // 18042
              v18045 = v18037;
              v18046 = v18038;
              v18047 = v18039;
            }
            // 18044
            v18050 = v18045;
            v18051 = v18046;
            v18052 = v18047;
          }
          // 18049
          uint4 L18053 = b130[33u];
          uint4 L18058 = b130[34u];
          uint4 L18063 = b130[35u];
          uint2 L18075 = t2.Load2(v21 + 580u);
          P float v18091 = asfloat(L18053.w) + (mad(asfloat(L18053.z), v15672, mad(asfloat(L18053.y), v15671, asfloat(L18053.x) * v15670)));
          P float v18093 = asfloat(L18058.w) + (mad(asfloat(L18058.z), v15672, mad(asfloat(L18058.y), v15671, asfloat(L18058.x) * v15670)));
          P float v18095 = asfloat(L18063.w) + (mad(asfloat(L18063.z), v15672, mad(asfloat(L18063.y), v15671, asfloat(L18063.x) * v15670)));
          P float v18096 = mad(v18091, 2.0f, -1.0f);
          P float v18098 = mad(v18093, 2.0f, -1.0f);
          P uint v18104 = asuint(v18096) & 0x7fffffffu;
          P uint v18105 = asuint(v18098) & 0x7fffffffu;
          P bool c18049 = or(abs(v18098) > 1.0f, abs(v18096) > 1.0f);
          [branch] if (c18049) {
            // 18118
            v18120 = 1.0f;
            v18121 = 0.0f;
            v18122 = 0.0f;
            v18123 = 0.0f;
          } else {
            // 18107
            P float4 L18108 = t18.SampleLevel(s2, float2(v18091, v18093), 1.0f);
            v18120 = saturate((1e+01f) * ((-0.9f) + (max(asfloat(v18104), asfloat(v18105)))));
            v18121 = L18108.x;
            v18122 = L18108.y;
            v18123 = L18108.z;
          }
          // 18119
          P float v18132 = rsqrt(max(mad(v315, v315, v15896), 1.1754944e-38f));
          P float v18134 = max(0.0f, asfloat(v587) - v15672);
          P float v18137 = (-1.442695f) * v16062;
          P float v18143 = min(1.5e+02f, v15669);
          P float v18144 = 1.0f - v315;
          P float v18145 = (-1.442695f) * v15899;
          P float v18146 = (-1.442695f) * v16059;
          uint3 L18152 = t2.Load3(v21 + 236u);
          P float4 L18156 = t19.SampleLevel(s2, exp2(0.25f * (log2((-0.000125f) * asfloat(L36.z)))), 0.0f);
          P float v18162 = asfloat(L15682.x) * 0.5f;
          P float v18164 = asfloat(L15682.y) * 0.5f;
          P float v18171 = asfloat(L15682.z) * 0.5f;
          P float v18172 = 0.25f * asfloat(L15682.x);
          P float v18173 = 0.25f * asfloat(L15682.y);
          P float v18174 = 0.25f * asfloat(L15682.z);
          P float v18176 = saturate((exp2((-1.442695f) * (min(v18123, max(0.0f, mad(v18122, v18095, (-0.0f) - v18121)))))) + asfloat(L18075.y));
          P float v18182 = mad((-0.0f) - asfloat(L15682.x), asfloat(L15682.x), 1.0f);
          uint3 L18187 = t131r.Load3(((L18.x >> 4u) & 12u) + 300u);
          uint L18194 = t130r.Load(((L18.x >> 2u) & 12u) + 84u);
          P float v18203 = 1.0f / (max(0.0001f, asfloat(L18152.z)));
          P float v18208 = mad(mad(asfloat(L18152.z), v18132 * v315, mad(asfloat(L18152.x), v18132 * v317, asfloat(L18152.y) * (v18132 * v310))), -2.0f, -0.0f);
          P float v18222 = mad((-0.0f) - asfloat(L15682.y), asfloat(L15682.y), 1.0f);
          P float v18224 = mad((-0.0f) - v18162, v18162, 1.0f);
          P float v18226 = mad((-0.0f) - v18164, v18164, 1.0f);
          P float v18230 = mad((-0.0f) - v18172, v18172, 1.0f);
          P float v18232 = mad((-0.0f) - v18173, v18173, 1.0f);
          P float v18233 = (mad(asfloat(L18075.x) - v18176, v18120, v18176)) * v16482;
          P float v18237 = mad((-0.0f) - v18171, v18171, 1.0f);
          P float v18248 = mad(v665, v18203, 1.0f);
          P float v18249 = v18134 * v18203;
          P float v18252 = v18248 * v18143;
          P float v18262 = v18222 * (1.0f / (exp2(1.5f * (log2(mad(v18208, asfloat(L15682.y), mad(asfloat(L15682.y), asfloat(L15682.y), 1.0f)))))));
          P float v18267 = v18182 * (1.0f / (exp2(1.5f * (log2(mad(v18208, asfloat(L15682.x), mad(asfloat(L15682.x), asfloat(L15682.x), 1.0f)))))));
          P float v18271 = mad((-0.0f) - asfloat(L15682.z), asfloat(L15682.z), 1.0f);
          P float v18281 = v18143 * v18144;
          P float v18288 = mad((-0.0f) - v18174, v18174, 1.0f);
          P float v18292 = mad(0.039788734f, select(v18226 == 0.0f, 0.0f, v18226 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18164, mad(v18164, v18164, 1.0f)))))))), 0.07957747f * select(v18222 == 0.0f, 0.0f, v18262));
          P float v18294 = mad(0.039788734f, select(v18224 == 0.0f, 0.0f, v18224 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18162, mad(v18162, v18162, 1.0f)))))))), 0.07957747f * select(v18182 == 0.0f, 0.0f, v18267));
          P float v18297 = v18271 * (1.0f / (exp2(1.5f * (log2(mad(v18208, asfloat(L15682.z), mad(asfloat(L15682.z), asfloat(L15682.z), 1.0f)))))));
          P float v18313 = mad(0.019894367f, select(v18230 == 0.0f, 0.0f, v18230 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18172, mad(v18172, v18172, 1.0f)))))))), v18294);
          P float v18320 = mad(0.019894367f, select(v18232 == 0.0f, 0.0f, v18232 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18173, mad(v18173, v18173, 1.0f)))))))), v18292);
          P float v18328 = 1.0f - exp2(v18137 * v18252);
          P float v18329 = mad(0.039788734f, select(v18237 == 0.0f, 0.0f, v18237 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18171, mad(v18171, v18171, 1.0f)))))))), 0.07957747f * select(v18271 == 0.0f, 0.0f, v18297));
          P float v18332 = 1.0f - exp2(v18145 * v18252);
          P float v18333 = mad(0.019894367f, select(v18288 == 0.0f, 0.0f, v18288 * (1.0f / (exp2(1.5f * (log2(mad(v18208, v18174, mad(v18174, v18174, 1.0f)))))))), v18329);
          P float v18335 = 1.0f - exp2(v18145 * v18281);
          P float v18337 = 1.0f - exp2(v18146 * v18252);
          P float v18344 = select(v18328 == 0.0f, 0.0f, exp2(v18137 * v18249) * v18328);
          P float v18348 = select(v18335 == 0.0f, 0.0f, exp2(v18145 * v18134) * v18335);
          P float v18354 = select(v18337 == 0.0f, 0.0f, exp2(v18146 * v18249) * v18337);
          P float v18355 = 1.0f / v18248;
          P float v18358 = select(v18332 == 0.0f, 0.0f, exp2(v18145 * v18249) * v18332);
          P float v18360 = 1.0f - exp2(v18146 * v18281);
          P float v18361 = exp2(v18137 * v18143);
          P float v18369 = saturate(select(v18354 == 0.0f, 0.0f, v18354 * v18355));
          P float v18370 = exp2(v18145 * v18143);
          P float v18371 = 1.0f - exp2(v18137 * v18281);
          P float v18375 = exp2(v18146 * v18143);
          P float v18381 = select(v18371 == 0.0f, 0.0f, exp2(v18137 * v18134) * v18371);
          P float v18382 = 1.0f / v18144;
          P float v18401 = select(v18360 == 0.0f, 0.0f, exp2(v18146 * v18134) * v18360);
          P float v18402 = (((asfloat(L18194) * (asfloat(L18187.x) * v18233)) * L18156.x) * v18313) * (saturate(select(v18344 == 0.0f, 0.0f, v18344 * v18355)));
          P float v18403 = (((asfloat(L18194) * (asfloat(L18187.y) * v18233)) * L18156.y) * v18320) * (saturate(select(v18358 == 0.0f, 0.0f, v18358 * v18355)));
          P float v18418 = mad(saturate(select(v18401 == 0.0f, 0.0f, v18401 * v18382)), v16461, mad(saturate(1.0f - v18375), v18050, (((asfloat(L18194) * (asfloat(L18187.z) * v18233)) * L18156.z) * v18333) * v18369));
          P float v18419 = (mad(saturate(select(v18381 == 0.0f, 0.0f, v18381 * v18382)), v16459, mad(saturate(1.0f - v18361), v18052, v18402))) * (select(asfloat(v15888) == 0.0f, 0.0f, asfloat(v15888) * (1.0f / v16062)));
          P float v18420 = (mad(saturate(select(v18348 == 0.0f, 0.0f, v18348 * v18382)), v16460, mad(saturate(1.0f - v18370), v18051, v18403))) * (select(asfloat(v15887) == 0.0f, 0.0f, asfloat(v15887) * (1.0f / v15899)));
          P float v18421 = v18418 * (select(asfloat(v15886) == 0.0f, 0.0f, asfloat(v15886) * (1.0f / v16059)));
          bool f67_ = or(v13379, v15648);
          P float v18425 = v665 * ((-0.0f) - v15893);
          P float v18428 = mad(-1.3225f, mad((-0.0f) - v18425, v18425, 1.0f), 1.0f);
          P float v18435 = select(and(v18428 >= 0.0f, v15984), mad(-1.15f, v315, (mad(1.15f, v18425, sqrt(v18428))) * v15893), 0.0f);
          P float v18440 = select(and(or(v18435 > 0.0f, v18435 < 0.0f), v15984), 1.0f, 0.0f);
          P bool v18442 = v18440 == 0.0f;
          v18450 = select(f67_, v18418, v18428);
          v18451 = select(f67_, v18361, select(v18442, 0.0f, v18440 * v18361));
          v18452 = select(f67_, v18370, select(v18442, 0.0f, v18440 * v18370));
          v18453 = select(f67_, v18375, select(v18442, 0.0f, v18440 * v18375));
          // 18449
          bool f68_ = v15984;
          P float v18457 = 1.0f - max(0.0001f, v15893 * v665);
          P float v18458 = v18457 * v18457;
          P float v18460 = (v18458 * v18458) * v18457;
          P float v18461 = mad(v18460, 0.98f, 0.02f);
          P float v18462 = mad(-0.98f, v18460, 0.98f);
          P float v18466 = mad(v18462, v18421, v18461 * v17084);
          v18496 = select(f68_, v18450, v18466);
          v18497 = select(f68_, v18421, v18466);
          v18498 = v18451;
          v18499 = v18452;
          v18500 = v18453;
          v18501 = select(f68_, v18419, mad(v18462, v18419, v18461 * v17083));
          v18502 = v18369;
          v18503 = v18348;
          v18504 = select(f68_, v18420, mad(v18462, v18420, v18461 * v17085));
        }
        // 18495
        P float v18506 = mad(v18499, v15644, v18504);
        P float v18509 = mad(v18497, v15641, v15639);
        P float v18511 = v15642 * v13326;
        P float v18515 = v15641 * asfloat(v13324);
        P float v18518 = mad(v15640 * asfloat(v13325), v18498, select(v599, mad(v18498, v15643, v18501), mad(v18501, v15640, v15643)));
        P float v18523 = mad(v18515, v18500, select(v599, mad(v18500, v15639, v18497), v18509));
        v18527 = v18518;
        v18528 = v18506;
        v18529 = v18496;
        v18530 = asuint(v18515);
        v18531 = v18511;
        v18532 = asuint(v18523);
        v18533 = asuint(v18518);
        v18534 = mad(v18511, v18499, select(v599, v18506, mad(v18504, v15642, v15644)));
        v18535 = v18499;
        v18536 = v18500;
        v18537 = v18501;
        v18538 = v18502;
        v18539 = v18523;
        v18540 = v18509;
        v18541 = v18503;
      }
      // 18526
      bool f69_ = (L667.y & 64u) == 0u;
      P bool v18557 = or(or(asfloat(v536) > 0.0f, asfloat(v536) < 0.0f), or(or(v538 > 0.0f, v538 < 0.0f), or(asfloat(v537) > 0.0f, asfloat(v537) < 0.0f)));
      v18563 = select(f69_, v18532, select(v18557, v536, v18532));
      v18564 = select(f69_, v18533, select(v18557, v537, v18533));
      v18565 = select(f69_, v18534, select(v18557, v538, v18534));
      // 18562
      v18567 = v18527;
      v18568 = v18528;
      v18569 = v18529;
      v18570 = v18530;
      v18571 = v18531;
      v18572 = v665;
      v18573 = v18563;
      v18574 = v18564;
      v18575 = v18565;
      v18576 = v18535;
      v18577 = v18536;
      v18578 = v18537;
      v18579 = v18538;
      v18580 = v18539;
      v18581 = v18540;
      v18582 = v18541;
      v18583 = true;
    } else {
      // 643
      v18567 = v315;
      v18568 = v310;
      v18569 = v317;
      v18570 = v587;
      v18571 = v592;
      v18572 = v640;
      v18573 = 0u;
      v18574 = v641;
      v18575 = 0.0f;
      v18576 = v131;
      v18577 = v129;
      v18578 = v130;
      v18579 = v541;
      v18580 = v542;
      v18581 = v543;
      v18582 = v545;
      v18583 = false;
    }
    // 18566
    [branch] if (v18583) {
      // 24565
      v24567 = v18573;
      v24568 = v18574;
      v24569 = v18575;
    } else {
      P uint v18728, v18729, v19109, v19110, v24018, v24019;
      P float v18730, v18731, v19111, v19112, v24020, v24021, v24554, v24555, v24556;
      // 18584
      P float v18585 = v18577 - asfloat(L36.x);
      P float v18586 = v18578 - asfloat(L36.y);
      P bool v18587 = v18567 < 0.0f;
      uint4 L18588 = b129[145u];
      uint4 L18591 = b129[62u];
      P uint v18595 = v21 + 1820u;
      uint L18596 = t2.Load(v18595);
      P float v18599 = asfloat(L18588.z) + v18571;
      P float v18600 = v18599 * v18599;
      [branch] if (v18587) {
        // 18602
        P float v18603 = (-0.0f) - v18567;
        P float v18605 = max(0.0f, v18571);
        P float v18608 = select(v18605 == 0.0f, 0.0f, v18605 * (1.0f / v18603));
        P uint v18610 = L18.x & 12u;
        uint2 L18612 = t129r.Load2(v18610 + 1772u);
        uint2 L18616 = t129r.Load2(v18610 + 1760u);
        uint2 L18622 = t2.Load2(v21 + 600u);
        P float4 L18626 = t26.SampleLevel(s2, float2(mad(asfloat(L18616.x), mad(v18608, v18569, v18585), asfloat(L18612.x)), mad(asfloat(L18616.y), mad(v18608, v18568, v18586), asfloat(L18612.y))), 0.0f);
        P float v18630 = v18586 - asfloat(L18622.y);
        P float v18631 = v18585 - asfloat(L18622.x);
        uint L18635 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
        P float v18644 = (((sqrt(mad(v18631, v18631, mad(v18630, v18630, v18600)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
        P float v18647 = asfloat(L18635) * L18626.x;
        P float v18649 = asfloat(L18635) * L18626.y;
        P float v18651 = asfloat(L18635) * L18626.z;
        P bool c18602 = saturate(v18644) <= 0.0f;
        [branch] if (c18602) {
          // 18726
          v18728 = asuint(v18647);
          v18729 = asuint(v18649);
          v18730 = v18651;
          v18731 = v18582;
        } else {
          // 18652
          P float v18653 = abs(v18569);
          P float v18654 = abs(v18568);
          P float v18655 = abs(v18567);
          P bool v18658 = and(v18655 >= v18653, v18655 >= v18654);
          P bool v18659 = v18654 >= v18653;
          P bool v18663 = v18568 < 0.0f;
          P float v18664 = (-0.0f) - v18568;
          P float v18669 = 1.0f / (abs((select(v18658, v18567, select(v18659, v18568, v18569))) * 2.0f));
          P bool v18670 = v18567 < 0.0f;
          P bool v18671 = v18569 < 0.0f;
          P float v18682 = (select(v18658, select(v18670, (-0.0f) - v18569, v18569), select(v18659, v18569, select(v18671, v18567, v18603)))) * v18669;
          P float v18686 = mad(v18682 + 1.5f, 2.0f, -3.0f);
          P float v18687 = mad(((select(v18658, v18664, select(v18659, select(v18663, v18603, v18567), v18664))) * v18669) + 1.5f, 2.0f, -3.0f);
          P float v18688 = (-0.0f) - v18686;
          P float v18689 = (-0.0f) - v18687;
          P uint v18690 = uint(select(v18658, select(v18670, 5.0f, 4.0f), select(v18659, select(v18663, 3.0f, 2.0f), select(v18671, 1.0f, 0.0f))));
          P bool v18691 = v18690 == 1u;
          P bool v18693 = v18690 == 2u;
          P bool v18694 = v18690 == 3u;
          P bool v18696 = v18690 == 4u;
          P bool v18699 = v18690 == 5u;
          P float v18700 = select(v18699, v18688, select(or(v18696, or(v18694, v18693)), v18686, select(v18691, -1.0f, 1.0f)));
          P float v18704 = select(or(v18699, v18696), v18689, select(v18694, -1.0f, select(v18693, 1.0f, v18689)));
          P float v18709 = select(v18699, -1.0f, select(v18696, 1.0f, select(v18694, v18689, select(v18693, v18687, select(v18691, v18686, v18688)))));
          P float4 L18710 = t20.SampleLevel(s2, float3(v18700, v18704, v18709), 0.0f);
          P float4 L18714 = t21.SampleLevel(s2, float3(v18700, v18704, v18709), 0.0f);
          v18728 = asuint(mad(L18714.x, v18647, asfloat(L18635) * L18710.x));
          v18729 = asuint(mad(L18714.y, v18649, asfloat(L18635) * L18710.y));
          v18730 = mad(L18714.z, v18651, asfloat(L18635) * L18710.z);
          v18731 = L18714.y;
        }
      } else {
        // 18601
        v18728 = v18573;
        v18729 = v18574;
        v18730 = v18575;
        v18731 = v18582;
      }
      // 18727
      [branch] if (v18587) {
        // 19107
        v19109 = v18728;
        v19110 = v18729;
        v19111 = v18730;
        v19112 = v18731;
      } else {
        P float v18759, v18991, v18992, v18993, v18994, v19079, v19080, v19081, v19082;
        // 18732
        uint2 L18737 = t2.Load2(v21 + 600u);
        P float v18740 = v18586 - asfloat(L18737.y);
        P float v18741 = v18585 - asfloat(L18737.x);
        P float v18749 = (((sqrt(mad(v18741, v18741, mad(v18740, v18740, v18600)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
        P float v18751 = sqrt(mad(v18576, v18576, mad(v18578, v18578, v18577 * v18577)));
        P bool c18732 = saturate(v18749) > 0.0f;
        bool f70_ = c18732;
        v18759 = select(f70_, float(0.0f), saturate(0.02f * ((-1e+02f) + v18751)));
        // 18758
        P bool c18758 = v18759 <= 0.0f;
        [branch] if (c18758) {
          // 18989
          v18991 = 0.0f;
          v18992 = 0.0f;
          v18993 = 0.0f;
          v18994 = v18731;
        } else {
          P float v18982, v18983, v18984, v18985;
          // 18761
          uint4 L18762 = b129[173u];
          uint4 L18764 = b129[174u];
          P float v18766 = float(L18762.w);
          P float v18768 = 1.0f / v18766;
          P float v18772 = asfloat(L18764.x) * mad(v18768, 0.5f, 1.0f);
          P bool c18761 = or(abs(v18578) > v18772, abs(v18577) > v18772);
          [branch] if (c18761) {
            // 18980
            v18982 = 0.0f;
            v18983 = 0.0f;
            v18984 = v18772;
            v18985 = 0.0f;
          } else {
            P uint v18812;
            // 18778
            bool f71_ = (((asuint(v18766) >> 23u) & 255u) - 1u) <= 250u;
            P uint v18785 = (asuint(v18766) & 0x7fffffu) | 0x800000u;
            P float v18796 = (float(asint(v18785 * ((asuint(v18768) & 0x7fffffu) | 0x800000u)))) * (((asfloat(asuint(v18768) & 0x7fffffffu)) * (asfloat(asuint(v18766) & 0x7f800000u))) * (1.1920929e-07f));
            P uint v18799 = asuint(v18768) - (asuint(int(round(v18796))));
            P uint v18803 = (v18785 * ((v18799 & 0x7fffffu) | 0x800000u)) << 1u;
            v18812 = select(f71_, (v18799 - (select(asint(v18803) > asint(v18785), 1u, 0u))) + (select(asint(v18803) < asint(0u - v18785), 1u, 0u)), asuint(v18768));
            // 18811
            P float v18815 = 1.0f / asfloat(L18764.x);
            P uint v18818 = uint((4.2949668e+09f) * asfloat(v18812));
            P float v18819 = mad(v18766, mad(v18585, v18815, 1.0f), -0.5f);
            uint4 L18821 = b129[177u];
            P float v18827 = mad(v18766, mad(v18586, v18815, 1.0f), -0.5f);
            P float v18833 = frac(v18819);
            P float v18835 = select(v18833 >= 1.0f, 0.99999994f, v18833);
            P uint v18836 = WaveReadLaneFirst(asuint(int(v18819)));
            P float v18841 = frac(v18827);
            P float v18843 = select(v18841 >= 1.0f, 0.99999994f, v18841);
            uint64_t v18845 = uint64_t(v18818 + (uint((uint64_t(v18818) * (uint64_t((0u - L18762.w) * v18818))) >> 32ull)));
            P uint v18850 = WaveReadLaneFirst(asuint(int(v18827)));
            P uint v18851 = v18836 - ((uint((uint64_t(v18836) * v18845) >> 32ull)) * L18762.w);
            P uint v18860 = select(L18762.w <= v18851, v18851 - L18762.w, v18851);
            P uint v18867 = v18850 - ((uint((uint64_t(v18850) * v18845) >> 32ull)) * L18762.w);
            P float v18868 = float(L18821.x);
            P float v18871 = 1.0f / ((abs(v18569) + v18567) + abs(v18568));
            P uint v18872 = select(L18762.w <= v18867, v18867 - L18762.w, v18867);
            P float v18876 = (-0.5f) + v18868;
            P uint v18878 = v18836 + 1u;
            P uint v18887 = v18878 - ((uint((uint64_t(v18878) * v18845) >> 32ull)) * L18762.w);
            P float v18890 = (mad((v18569 - v18568) * 0.5f, v18871, 0.5f)) * v18868;
            P uint v18891 = select(L18762.w <= v18887, v18887 - L18762.w, v18887);
            P float v18892 = (mad((v18568 + v18569) * 0.5f, v18871, 0.5f)) * v18868;
            P uint v18897 = v18850 + 1u;
            P float v18906 = max(min(v18890, 0.5f), min(max(v18890, 0.5f), v18876));
            P uint v18907 = v18897 - ((uint((uint64_t(v18897) * v18845) >> 32ull)) * L18762.w);
            P float v18912 = max(min(v18892, 0.5f), min(max(v18892, 0.5f), v18876));
            P float v18913 = 1.0f / float(L18821.x * L18762.w);
            P float v18916 = mad(v18868, float(asint(select(L18762.w <= v18872, v18872 - L18762.w, v18872))), v18906);
            P uint v18917 = select(L18762.w <= v18907, v18907 - L18762.w, v18907);
            P float v18918 = mad(v18868, float(asint(select(L18762.w <= v18860, v18860 - L18762.w, v18860))), v18912);
            P float v18923 = mad(v18868, float(asint(select(L18762.w <= v18891, v18891 - L18762.w, v18891))), v18912);
            P float v18927 = select(v18918 == 0.0f, 0.0f, v18918 * v18913);
            P float v18930 = select(v18916 == 0.0f, 0.0f, v18916 * v18913);
            P float v18933 = select(v18923 == 0.0f, 0.0f, v18923 * v18913);
            P float v18934 = mad(v18868, float(asint(select(L18762.w <= v18917, v18917 - L18762.w, v18917))), v18906);
            P float4 L18935 = t16.SampleLevel(s2, float2(v18927, v18930), 0.0f);
            uint L18942 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
            P float4 L18944 = t16.SampleLevel(s2, float2(v18933, v18930), 0.0f);
            P float v18950 = select(v18934 == 0.0f, 0.0f, v18934 * v18913);
            P float4 L18951 = t16.SampleLevel(s2, float2(v18927, v18950), 0.0f);
            P float4 L18955 = t16.SampleLevel(s2, float2(v18933, v18950), 0.0f);
            P float v18959 = 1.0f - v18843;
            P float v18960 = 1.0f - v18835;
            P float v18961 = v18959 * v18960;
            P float v18962 = v18959 * v18835;
            P float v18963 = v18960 * v18843;
            P float v18964 = v18843 * v18835;
            v18982 = asfloat(L18942) * (mad(L18955.x, v18964, mad(L18951.x, v18963, mad(L18944.x, v18962, L18935.x * v18961))));
            v18983 = asfloat(L18942) * (mad(L18955.z, v18964, mad(L18951.z, v18963, mad(L18944.z, v18962, L18935.z * v18961))));
            v18984 = L18951.x;
            v18985 = asfloat(L18942) * (mad(L18955.y, v18964, mad(L18951.y, v18963, mad(L18944.y, v18962, L18935.y * v18961))));
          }
          // 18981
          v18991 = v18983 * v18759;
          v18992 = v18985 * v18759;
          v18993 = v18982 * v18759;
          v18994 = v18984;
        }
        // 18990
        P float v19000 = select(and(v18991 == 0.0f, and(v18992 == 0.0f, v18993 == 0.0f)), 0.0f, v18759);
        P bool c18990 = v19000 < 1.0f;
        bool f72_ = c18990;
        P float v19004 = abs(v18569);
        P float v19005 = abs(v18568);
        P float v19006 = abs(v18567);
        P bool v19009 = and(v19006 >= v19004, v19006 >= v19005);
        P bool v19010 = v19005 >= v19004;
        P bool v19014 = v18568 < 0.0f;
        P float v19015 = (-0.0f) - v18568;
        P float v19016 = (-0.0f) - v18567;
        P bool v19020 = v18567 < 0.0f;
        P bool v19021 = v18569 < 0.0f;
        P float v19033 = 1.0f / (abs((select(v19009, v18567, select(v19010, v18568, v18569))) * 2.0f));
        P float v19034 = 1.0f - v19000;
        P float v19035 = (select(v19009, select(v19020, (-0.0f) - v18569, v18569), select(v19010, v18569, select(v19021, v18567, v19016)))) * v19033;
        uint L19042 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
        P float v19044 = mad(v19035 + 1.5f, 2.0f, -3.0f);
        P float v19045 = mad(((select(v19009, v19015, select(v19010, select(v19014, v19016, v18567), v19015))) * v19033) + 1.5f, 2.0f, -3.0f);
        P float v19046 = (-0.0f) - v19044;
        P float v19047 = (-0.0f) - v19045;
        P uint v19048 = uint(select(v19009, select(v19020, 5.0f, 4.0f), select(v19010, select(v19014, 3.0f, 2.0f), select(v19021, 1.0f, 0.0f))));
        P bool v19049 = v19048 == 1u;
        P bool v19051 = v19048 == 2u;
        P bool v19052 = v19048 == 3u;
        P bool v19054 = v19048 == 4u;
        P bool v19057 = v19048 == 5u;
        P float v19067 = select(v19057, -1.0f, select(v19054, 1.0f, select(v19052, v19047, select(v19051, v19045, select(v19049, v19044, v19046)))));
        P float4 L19068 = t27.SampleLevel(s2, float3(select(v19057, v19046, select(or(v19054, or(v19052, v19051)), v19044, select(v19049, -1.0f, 1.0f))), select(or(v19057, v19054), v19047, select(v19052, -1.0f, select(v19051, 1.0f, v19047))), v19067), 0.0f);
        v19079 = select(f72_, mad(asfloat(L19042), L19068.z * v19034, v18991), v18991);
        v19080 = select(f72_, mad(asfloat(L19042), L19068.y * v19034, v18992), v18992);
        v19081 = select(f72_, mad(asfloat(L19042), L19068.x * v19034, v18993), v18993);
        v19082 = select(f72_, L19068.y, v18994);
        // 19078
        uint3 L19085 = t2.Load3(v21 + 1824u);
        P uint v19089 = asuint(1.0f / asfloat(L19085.x));
        P uint v19090 = v19089 & 0x7fffffffu;
        P float v19098 = mad(saturate(select(v18751 == 0.0f, 0.0f, (asfloat(select(v19090 == 0x7f800000u, v19090, v19089))) * v18751)), 1.0f - asfloat(L18596), asfloat(L18596));
        v19109 = asuint(asfloat(L19085.z) * (v19098 * v19081));
        v19110 = asuint(asfloat(L19085.z) * (v19098 * v19080));
        v19111 = asfloat(L19085.z) * (v19098 * v19079);
        v19112 = v19082;
      }
      // 19108
      uint4 L19113 = b132[5u];
      [branch] if ((L19113.y & 0x400020u) == 0u) {
        // 24016
        v24018 = v19109;
        v24019 = v19110;
        v24020 = v19111;
        v24021 = v19112;
      } else {
        P float v21188, v21189, v21190, v21191, v21192, v21193, v23878, v23879, v23880, v23881, v23882, v23883;
        P float v24003, v24004, v24005, v24006, v24007, v24008;
        // 19117
        P bool v19121 = v18567 > 0.0f;
        P float v19124 = asfloat(L18588.w) + asfloat(L18588.w);
        P float v19126 = (asfloat(L36.z) + asfloat(v18570)) - v18576;
        P float v19132 = max(0.0001f, select(v19126 == 0.0f, 0.0f, v19126 * (select(or(v19121, v18587), 1.0f / v18567, 0.0f))));
        [branch] if ((L19113.y & 32u) == 0u) {
          // 21186
          v21188 = 1.0f;
          v21189 = 0.0f;
          v21190 = 1.0f;
          v21191 = 1.0f;
          v21192 = 0.0f;
          v21193 = 0.0f;
        } else {
          P float v21166, v21167, v21168, v21169, v21170, v21171;
          // 19133
          v21166 = hazeT.z;
          v21167 = hazeS.z;
          v21168 = hazeT.y;
          v21169 = hazeT.x;
          v21170 = hazeS.y;
          v21171 = hazeS.x;
          // 21165
          P bool c21165 = v19124 >= (1e+04f);
          bool f73_ = c21165;
          uint4 L21174 = b129[161u];
          P float v21181 = max(0.05f, saturate(mad(v19124, asfloat(L21174.x), asfloat(L21174.y))));
          v21188 = select(f73_, v21166, v21181 * v21166);
          v21189 = v21167;
          v21190 = select(f73_, v21168, v21181 * v21168);
          v21191 = select(f73_, v21169, v21181 * v21169);
          v21192 = v21170;
          v21193 = v21171;
        }
        // 21187
        P bool v21197 = !v599;
        [branch] if (!(and(((L19113.y >> 22u) & 1u) == 1u, or(v18587, v599)))) {
          // 23876
          v23878 = 0.0f;
          v23879 = 1.0f;
          v23880 = 1.0f;
          v23881 = 1.0f;
          v23882 = 0.0f;
          v23883 = 0.0f;
        } else {
          P float v21210, v21211, v21985, v21986, v21987, v21988, v21990, v21991, v21992, v21993, v21994, v21995;
          P float v22593, v22594, v22595, v23433, v23434, v23435, v23503, v23504, v23505, v23506, v23832, v23833;
          P float v23834;
          P uint v21342, v21343, v21344, v21345, v21346, v21347, v21377, v21378, v21379, v21380, v21381, v21382;
          P uint v21428, v21429, v21430, v21431, v21432, v21433, v21545, v21546, v21547, v21548, v21549, v21989;
          P uint v21559, v21560, v21561;
          // 21201
          P bool v21202 = and(v18587, v21197);
          bool f74_ = v21202;
          v21210 = select(f74_, v19132, float(0.0f));
          v21211 = select(f74_, max(0.0001f, v19124 - v19132), select(v19121, min(v19124, v19132), v19124));
          // 21209
          P float v21212 = mad(v21210, v18569, v18585);
          P float v21213 = mad(v21210, v18568, v18586);
          P float v21214 = mad(v21210, v18567, v18571);
          uint4 L21215 = b129[115u];
          uint4 L21220 = b129[116u];
          uint4 L21224 = b129[117u];
          bool f75_ = (L21215.w & 8u) == 0u;
          uint4 L21231 = b133[0u];
          uint4 L21236 = b133[1u];
          P float v21244 = v21212 - asfloat(L21236.x);
          P float v21248 = v21212 - asfloat(L21231.x);
          P float v21257 = select(v21244 == 0.0f, 0.0f, v21244 * (1.0f / asfloat(L21236.z)));
          P float v21261 = mad((-0.0f) - (v21213 - asfloat(L21236.y)), 1.0f / asfloat(L21236.w), 1.0f);
          P float v21264 = select(v21248 == 0.0f, 0.0f, v21248 * (1.0f / asfloat(L21231.z)));
          P float v21266 = mad((-0.0f) - (v21213 - asfloat(L21231.y)), 1.0f / asfloat(L21231.w), 1.0f);
          P float4 L21267 = t30.SampleLevel(s2, float2(v21257, v21261), 0.0f);
          P float4 L21272 = t29.SampleLevel(s2, float2(v21264, v21266), 0.0f);
          P float4 L21277 = t31.SampleLevel(s2, float2(v21257, v21261), 0.0f);
          P float4 L21282 = t28.SampleLevel(s2, float2(v21264, v21266), 0.0f);
          P float v21295 = abs((mad(-0.5f, asfloat(L21236.z), v21212)) - asfloat(L21236.x));
          P float v21300 = abs((mad(-0.5f, asfloat(L21236.w), v21213)) - asfloat(L21236.y));
          P float v21305 = max(saturate(select(v21295 == 0.0f, 0.0f, v21295 * (1.0f / (asfloat(L21236.z) * 0.5f)))), saturate(select(v21300 == 0.0f, 0.0f, v21300 * (1.0f / (asfloat(L21236.w) * 0.5f)))));
          P float v21308 = saturate(5.0000005f * ((-0.8f) + v21305));
          P float v21311 = (v21308 * v21308) * mad(-2.0f, v21308, 3.0f);
          P float v21322 = mad(v21311, L21272.w - L21267.w, L21267.w);
          P float v21326 = mad(v21311, L21282.w - L21277.w, L21277.w);
          v21342 = select(f75_, L21215.z, asuint(mad(v21311, L21272.z - L21267.z, L21267.z) * v21322));
          v21343 = select(f75_, L21215.y, asuint(mad(v21311, L21272.y - L21267.y, L21267.y) * v21322));
          v21344 = select(f75_, L21215.x, asuint(mad(v21311, L21272.x - L21267.x, L21267.x) * v21322));
          v21345 = select(f75_, L21220.y, asuint(mad(v21311, L21282.y - L21277.y, L21277.y) * v21326));
          v21346 = select(f75_, L21220.z, asuint(mad(v21311, L21282.z - L21277.z, L21277.z) * v21326));
          v21347 = select(f75_, L21220.x, asuint(mad(v21311, L21282.x - L21277.x, L21277.x) * v21326));
          // 21341
          bool f76_ = (L21215.w & 40u) != 40u;
          v21377 = select(f76_, v21342, asuint(asfloat(L21215.z) * asfloat(v21342)));
          v21378 = select(f76_, v21343, asuint(asfloat(L21215.y) * asfloat(v21343)));
          v21379 = select(f76_, v21344, asuint(asfloat(L21215.x) * asfloat(v21344)));
          v21380 = select(f76_, v21345, asuint(asfloat(L21220.y) * asfloat(v21345)));
          v21381 = select(f76_, v21346, asuint(asfloat(L21220.z) * asfloat(v21346)));
          v21382 = select(f76_, v21347, asuint(asfloat(L21220.x) * asfloat(v21347)));
          // 21376
          bool f77_ = (L21215.w & 16u) == 0u;
          uint4 L21386 = b129[112u];
          uint4 L21391 = b129[113u];
          v21428 = select(f77_, v21377, asuint(mad(asfloat(L21386.w), asfloat(L21386.z) - asfloat(v21377), asfloat(v21377))));
          v21429 = select(f77_, v21378, asuint(mad(asfloat(L21386.w), asfloat(L21386.y) - asfloat(v21378), asfloat(v21378))));
          v21430 = select(f77_, v21379, asuint(mad(asfloat(L21386.w), asfloat(L21386.x) - asfloat(v21379), asfloat(v21379))));
          v21431 = select(f77_, v21380, asuint(mad(asfloat(L21386.w), asfloat(L21391.y) - asfloat(v21380), asfloat(v21380))));
          v21432 = select(f77_, v21381, asuint(mad(asfloat(L21386.w), asfloat(L21391.z) - asfloat(v21381), asfloat(v21381))));
          v21433 = select(f77_, v21382, asuint(mad(asfloat(L21386.w), asfloat(L21391.x) - asfloat(v21382), asfloat(v21382))));
          // 21427
          P float v21435 = select(v599, -1.0f, 1.0f);
          P float v21438 = mad(v18569, v18569, v18568 * v18568);
          P float v21441 = max(asfloat(v21431), asfloat(v21429));
          P float v21442 = mad((-2.0f) * v21435, v18567 * v21435, v18567);
          P float v21443 = asfloat(L36.y) + v21213;
          P float v21445 = asfloat(L36.z) + v21214;
          P float v21448 = v21442 + select(v599, -0.3f, 0.3f);
          P uint v21451 = ((asuint(v21443) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
          P uint v21454 = ((asuint(v21445) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
          uint4 L21457 = t2.Load4(v21 + 1588u);
          P float v21463 = rsqrt(max(mad(v21448, v21448, v21438), 1.1754944e-38f));
          P float v21464 = v21463 * v18569;
          P float v21466 = v21463 * v18568;
          P float v21468 = v21463 * v21448;
          P float v21469 = abs(v21464);
          P float v21470 = abs(v21466);
          P float v21476 = asfloat(L36.x) + v21212;
          P float v21481 = min(v21469, v21470) * (1.0f / ((5.421011e-20f) + max(v21469, v21470)));
          P uint v21483 = v21454 & 0xffffffu;
          P uint v21485 = ((v21451 & 0xffffffu) * v21483) + (((asuint(v21476) & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu);
          P uint v21487 = v21485 & 0xffffffu;
          P uint v21489 = (v21487 * v21483) + v21451;
          uint L21492 = t2.Load(v21 + 1680u);
          P uint v21497 = (v21487 * (v21489 & 0xffffffu)) + v21454;
          P float v21502 = mad(mad(mad(mad(v21481, -0.025139097f, 0.041903883f), v21481, 0.08817707f), v21481, -0.24733374f), v21481, 0.0061572017f);
          P uint v21503 = (v21489 >> 12u) ^ v21489;
          P uint v21504 = (v21497 >> 12u) ^ v21497;
          P float v21509 = mad(v21502, v21481, 0.63622653f);
          P uint v21513 = v21504 & 0xffffffu;
          P uint v21515 = ((v21503 & 0xffffffu) * v21513) + ((v21485 >> 12u) ^ v21485);
          P float v21516 = sqrt(1.0f - abs(v21468));
          P uint v21522 = v21515 & 0xffffffu;
          P uint v21525 = ((v21522 * v21513) + v21503) & 0xffffffu;
          P bool v21528 = v21468 < 0.0f;
          P float v21530 = select(v21469 < v21470, mad((-0.0f) - v21509, v21481, 0.99999595f), mad(v21509, v21481, 4.0675855e-06f));
          P float v21531 = (-0.0f) - v21530;
          P float v21532 = mad(v21516, v21531, v21516);
          P uint v21539 = asuint(v21530 * v21516);
          P float v21541 = float(((v21522 * v21525) + v21504) & 0xffffffu);
          P float v21542 = (5.9604645e-08f) * float(v21525);
          P uint v21543 = (select(v21528, asuint(mad(v21531, v21516, 1.0f)), asuint(v21532))) ^ (asuint(v21464) & 0x80000000u);
          v21545 = 0u;
          v21546 = 0u;
          v21547 = asuint(mad(asfloat(L21457.w), v21476, asfloat(L21457.x)));
          v21548 = asuint(mad(asfloat(L21457.w), v21443, asfloat(L21457.y)));
          v21549 = asuint(mad(asfloat(L21492), v21445, asfloat(L21457.z)));
          [loop] for (;;) {
            P uint v21575;
            // 21544
            v21559 = v21547 & 0x7fffffffu;
            v21560 = v21548 & 0x7fffffffu;
            v21561 = v21549 & 0x7fffffffu;
            P bool c21544 = !(or(or((abs(asfloat(v21549))) >= 1.0f, (abs(asfloat(v21548))) >= 1.0f), (abs(asfloat(v21547))) >= 1.0f));
            bool f78_ = c21544;
            uint L21567 = t2.Load(v21 + 1840u);
            v21575 = select(f78_, uint(0u), select((L21567 - 1u) > v21546, 0xffffffffu, 0u));
            // 21574
            [branch] if (v21575 == 0xffffffffu) {
              // 23851
              P uint v23852 = v21546 + 1u;
              P uint v23853 = v23852 << 4u;
              uint4 L23858 = t2.Load4(min(v23853 + 1588u, v23) + v22);
              uint L23865 = t2.Load(min(v23853 + 1680u, v23) + v22);
              P uint v23873 = v21545 + 1u;
              [branch] if (v23873 < 4096u) {
                v21545 = v23873;
                v21546 = v23852;
                v21547 = asuint(mad(asfloat(L23858.w), v21476, asfloat(L23858.x)));
                v21548 = asuint(mad(asfloat(L23858.w), v21443, asfloat(L23858.y)));
                v21549 = asuint(mad(asfloat(L23865), v21445, asfloat(L23858.z)));
              } else {
                return;
              }
            } else {
              break;
            }
          }
          // 21577
          P float v21596 = max(asfloat(v21432), asfloat(v21428));
          P float v21599 = max(asfloat(v21433), asfloat(v21430));
          P uint v21601 = (select(v21528, asuint(1.0f - v21532), v21539)) ^ (asuint(v21466) & 0x80000000u);
          uint2 L21603 = t2.Load2(v21 + 1420u);
          uint L21609 = t2.Load(v21 + 1840u);
          P float v21615 = max(0.0f, mad(float(L21603.y), mad(asfloat(v21549), 0.5f, 0.5f), -0.5f));
          P float v21616 = frac(v21615);
          P float v21618 = select(v21616 >= 1.0f, 0.99999994f, v21616);
          P float v21619 = floor(v21615);
          P bool v21620 = ((5.9604645e-08f) * v21541) < v21618;
          P uint v21621 = select(v21620, 1u, 0u);
          P uint v21624 = v21621 ^ 1u;
          P bool v21628 = select(((select(v21620, 1.0f, 0.0f) - v21618) * v21435) < 0.0f, !v21620, v21620);
          P bool v21633 = ((select(v21628, 1.0f, 0.0f) - v21618) * v21435) < 0.0f;
          P float v21634 = float(L21603.x);
          P uint v21635 = select(v21633, v21621, select(v21628, 1u, 0u));
          P float v21639 = max(0.0f, mad(v21634, mad(asfloat(v21548), 0.5f, 0.5f), -0.5f));
          P float v21640 = max(0.0f, mad(v21634, mad(asfloat(v21547), 0.5f, 0.5f), -0.5f));
          P float v21642 = frac(v21639);
          P float v21645 = floor(v21639);
          P float v21648 = frac(v21640);
          P float v21651 = floor(v21640);
          P uint v21652 = select(v21542 < select(v21642 >= 1.0f, 0.99999994f, v21642), 1u, 0u);
          P bool v21654 = ((float(v21635) - v21618) * v21435) < 0.0f;
          P uint v21655 = v21652 ^ 1u;
          P uint v21656 = select(((5.9604645e-08f) * float(v21515 & 0xffffffu)) < select(v21648 >= 1.0f, 0.99999994f, v21648), 1u, 0u);
          P uint v21657 = select(v21654, v21624, v21635);
          P uint v21663 = uint(float(v21546));
          P bool v21667 = ((float(v21657) - v21618) * v21435) < 0.0f;
          P uint v21669 = select(v21667, v21624, v21657);
          P uint v21670 = select(v21667, v21655, select(v21654, v21652, select(v21633, v21655, v21652)));
          P uint v21671 = select(v21667, v21656, select(or(v21654, v21633), v21656 ^ 1u, v21656));
          P float v21672 = select((L21609 - 1u) == v21663, max(max(asfloat(v21559), asfloat(v21560)), asfloat(v21561)), 0.0f);
          P bool v21673 = v21672 < 1.0f;
          [branch] if (!v21673) {
            // 21983
            v21985 = 0.0f;
            v21986 = 0.0f;
            v21987 = 0.0f;
            v21988 = 0.0f;
            v21989 = 0u;
            v21990 = 0.0f;
            v21991 = 0.0f;
            v21992 = 0.0f;
            v21993 = 0.0f;
            v21994 = 0.0f;
            v21995 = 0.0f;
          } else {
            P uint v21789, v21958;
            P float v21790, v21791, v21792, v21793, v21794, v21795, v21796, v21797, v21959, v21960, v21961, v21962;
            P float v21963, v21964, v21965, v21966, v21967, v21968;
            // 21675
            P uint v21676 = asuint(int(v21651));
            P uint v21677 = asuint(int(v21645));
            P uint v21678 = L21603.x - 1u;
            P uint v21679 = asuint(int(v21619));
            P uint v21680 = v21671 + v21676;
            P uint v21681 = v21670 + v21677;
            P uint v21683 = v21669 + v21679;
            P uint v21684 = L21603.y - 1u;
            P uint v21686 = select(asint(v21680) < 0, v21680, 0u);
            P uint v21688 = select(asint(v21680) > 0, v21680, 0u);
            P uint v21690 = select(asint(v21688) < asint(v21678), v21688, v21678);
            P uint v21694 = select(asint(v21681) < 0, v21681, 0u);
            P uint v21696 = select(asint(v21681) > 0, v21681, 0u);
            P uint v21698 = select(asint(v21696) < asint(v21678), v21696, v21678);
            P uint v21703 = select(asint(v21683) < 0, v21683, 0u);
            P uint v21705 = select(asint(v21683) > 0, v21683, 0u);
            P uint v21707 = select(asint(v21705) < asint(v21684), v21705, v21684);
            P uint v21712 = ((L21603.x * L21603.x) * L21603.y) * v21663;
            P uint v21714 = (L21603.y * (select(asint(v21694) > asint(v21698), v21694, v21698))) + (select(asint(v21703) > asint(v21707), v21703, v21707));
            P uint v21717 = min((v21714 + ((L21603.y * (select(asint(v21686) > asint(v21690), v21686, v21690))) * L21603.x)) + v21712, 0x7ffffffu);
            P float4 L21718 = t9.Load(v21717);
            P float4 L21721 = t11.Load(v21717);
            P uint v21724 = (asuint(L21718.x) >> 29u) & 1u;
            P uint v21729 = asuint(L21718.x) & 0x1ffffu;
            P float v21730 = select(L21721.x > 0.0f, 1.0f, 0.0f);
            P float v21733 = select(and(v21724 == 0u, L21721.x < 1.0f), 1.0f, 0.0f);
            bool f79_ = or(v21724 == 1u, asuint(L21718.x) == 0xffffffffu);
            uint L21751 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
            uint2 L21754 = t2.Load2(v21 + 1748u);
            uint2 L21763 = t4.Load2((v21729 * 56u) + ((L18.x >> 20u) & 12u));
            P float4 L21770 = t12.SampleLevel(s1, float2(asfloat(L21754.x) * ((mad(asfloat(v21543), 4.0f, 4.0f)) + (float(((asuint(L21718.x) & 127u) * 10u) | 1u))), asfloat(L21754.y) * ((mad(asfloat(v21601), 4.0f, 4.0f)) + (float(((v21729 >> 7u) * 10u) | 1u)))), 0.0f);
            v21789 = select(f79_, uint(0u), v21729);
            v21790 = select(f79_, float(0.0f), float(1.0f));
            v21791 = select(f79_, float(0.0f), v21730);
            v21792 = select(f79_, float(0.0f), asfloat(L21751) * (f16tof32(L21763.y) * 0.88622755f));
            v21793 = select(f79_, float(0.0f), asfloat(L21751) * L21770.z);
            v21794 = select(f79_, float(0.0f), asfloat(L21751) * (f16tof32(L21763.x >> 16u) * 0.88622755f));
            v21795 = select(f79_, float(0.0f), asfloat(L21751) * L21770.y);
            v21796 = select(f79_, float(0.0f), asfloat(L21751) * L21770.x);
            v21797 = select(f79_, float(0.0f), asfloat(L21751) * (f16tof32(L21763.x) * 0.88622755f));
            // 21788
            P bool c21788 = !(v21790 < 0.01f);
            [branch] if (c21788) {
              // 21956
              v21958 = v21789;
              v21959 = v21730;
              v21960 = v21733;
              v21961 = v21790;
              v21962 = v21791;
              v21963 = v21792;
              v21964 = v21793;
              v21965 = v21794;
              v21966 = v21795;
              v21967 = v21796;
              v21968 = v21797;
            } else {
              P uint v21806, v21807, v21808, v21936;
              P float v21809, v21810, v21811, v21812, v21813, v21814, v21815, v21816, v21817, v21818, v21937, v21938;
              P float v21939, v21940, v21941, v21942, v21943, v21944, v21945, v21946;
              // 21800
              P float v21802 = mad(asfloat(v21543), 4.0f, 4.0f);
              P float v21804 = mad(asfloat(v21601), 4.0f, 4.0f);
              v21806 = 0u;
              v21807 = 0u;
              v21808 = v21789;
              v21809 = v21730;
              v21810 = v21733;
              v21811 = v21790;
              v21812 = v21791;
              v21813 = v21792;
              v21814 = v21793;
              v21815 = v21794;
              v21816 = v21795;
              v21817 = v21796;
              v21818 = v21797;
              [loop] for (;;) {
                // 21805
                P uint v21819 = v21807 >> 2u;
                P uint v21821 = (v21807 >> 1u) & 1u;
                P uint v21822 = v21807 & 1u;
                P bool v21823 = v21819 != v21671;
                P bool v21824 = v21821 != v21670;
                P bool v21825 = v21822 != v21669;
                bool f81_ = !(or(or(v21825, v21824), v21823));
                P uint v21830 = v21819 + v21676;
                P uint v21831 = v21821 + v21677;
                P uint v21832 = v21822 + v21679;
                P uint v21834 = select(asint(v21830) < 0, v21830, 0u);
                P uint v21836 = select(asint(v21830) > 0, v21830, 0u);
                P uint v21838 = select(asint(v21836) < asint(v21678), v21836, v21678);
                P uint v21842 = select(asint(v21831) < 0, v21831, 0u);
                P uint v21844 = select(asint(v21831) > 0, v21831, 0u);
                P uint v21846 = select(asint(v21844) < asint(v21678), v21844, v21678);
                P uint v21850 = select(asint(v21832) < 0, v21832, 0u);
                P uint v21852 = select(asint(v21832) > 0, v21832, 0u);
                P uint v21854 = select(asint(v21852) < asint(v21684), v21852, v21684);
                P uint v21860 = (L21603.y * (select(asint(v21842) > asint(v21846), v21842, v21846))) + (select(asint(v21850) > asint(v21854), v21850, v21854));
                P uint v21863 = min((v21860 + ((L21603.y * (select(asint(v21834) > asint(v21838), v21834, v21838))) * L21603.x)) + v21712, 0x7ffffffu);
                P float4 L21864 = t9.Load(v21863);
                P float4 L21867 = t11.Load(v21863);
                P uint v21870 = (asuint(L21864.x) >> 29u) & 1u;
                P uint v21875 = asuint(L21864.x) & 0x1ffffu;
                P bool v21878 = or(v21825, or(v21824, v21823));
                P float v21880 = select(and(L21867.x > 0.0f, v21878), 1.0f, 0.0f);
                P float v21883 = select(and(v21870 == 0u, and(L21867.x < 1.0f, v21878)), 1.0f, 0.0f);
                bool f80_ = or(v21870 == 1u, asuint(L21864.x) == 0xffffffffu);
                uint2 L21898 = t4.Load2((v21875 * 56u) + ((L18.x >> 20u) & 12u));
                uint L21906 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                uint2 L21909 = t2.Load2(v21 + 1748u);
                P float4 L21916 = t12.SampleLevel(s1, float2(asfloat(L21909.x) * (v21802 + (float(((asuint(L21864.x) & 127u) * 10u) | 1u))), asfloat(L21909.y) * (v21804 + (float(((v21875 >> 7u) * 10u) | 1u)))), 0.0f);
                v21936 = select(f81_, v21808, select(f80_, uint(0u), v21875));
                v21937 = select(f81_, v21809, v21880);
                v21938 = select(f81_, v21810, v21883);
                v21939 = select(f81_, v21811, select(f80_, float(0.0f), float(1.0f)));
                v21940 = select(f81_, v21812, select(f80_, float(0.0f), v21880));
                v21941 = select(f81_, v21813, select(f80_, float(0.0f), asfloat(L21906) * (f16tof32(L21898.y) * 0.88622755f)));
                v21942 = select(f81_, v21814, select(f80_, float(0.0f), asfloat(L21906) * L21916.z));
                v21943 = select(f81_, v21815, select(f80_, float(0.0f), asfloat(L21906) * (f16tof32(L21898.x >> 16u) * 0.88622755f)));
                v21944 = select(f81_, v21816, select(f80_, float(0.0f), asfloat(L21906) * L21916.y));
                v21945 = select(f81_, v21817, select(f80_, float(0.0f), asfloat(L21906) * L21916.x));
                v21946 = select(f81_, v21818, select(f80_, float(0.0f), asfloat(L21906) * (f16tof32(L21898.x) * 0.88622755f)));
                // 21935
                P uint v21947 = v21807 + 1u;
                P bool c21935 = !or(v21947 > 7u, v21939 >= 0.01f);
                [branch] if (c21935) {
                  // 21953
                  P uint v21954 = v21806 + 1u;
                  [branch] if (v21954 < 4096u) {
                    v21806 = v21954;
                    v21807 = v21947;
                    v21808 = v21936;
                    v21809 = v21937;
                    v21810 = v21938;
                    v21811 = v21939;
                    v21812 = v21940;
                    v21813 = v21941;
                    v21814 = v21942;
                    v21815 = v21943;
                    v21816 = v21944;
                    v21817 = v21945;
                    v21818 = v21946;
                  } else {
                    return;
                  }
                } else {
                  break;
                }
              }
              // 21952
              v21958 = v21936;
              v21959 = v21937;
              v21960 = v21938;
              v21961 = v21939;
              v21962 = v21940;
              v21963 = v21941;
              v21964 = v21942;
              v21965 = v21943;
              v21966 = v21944;
              v21967 = v21945;
              v21968 = v21946;
            }
            // 21957
            P float v21970 = select(v21961 > 0.01f, 1.0f, 0.0f);
            P float v21975 = select(v21960 > 0.01f, 1.0f, 0.0f);
            v21985 = 0.044328015f * (v21970 * v21968);
            v21986 = 0.044328015f * (v21970 * v21965);
            v21987 = 0.044328015f * (v21970 * v21963);
            v21988 = v21970;
            v21989 = v21958;
            v21990 = v21959;
            v21991 = v21970 * v21967;
            v21992 = v21970 * v21966;
            v21993 = v21970 * v21964;
            v21994 = v21975 * v21962;
            v21995 = v21975;
          }
          // 21984
          P bool v21998 = v21995 == 0.0f;
          P float v22005 = select(and(v21672 > 1.0f, v21998), saturate(19.999996f * ((-0.95f) + v21672)), select(v21998, 0.0f, select(v21988 == 0.0f, v21990, v21994)));
          [branch] if (v599) {
            // 22591
            v22593 = 0.0f;
            v22594 = 0.0f;
            v22595 = 0.0f;
          } else {
            P float v22039, v22578, v22579, v22580;
            // 22006
            P bool v22007 = and(v21673, v18587);
            P bool v22008 = WaveActiveAnyTrue(v22007);
            bool f82_ = v22008;
            P uint v22010 = v21989 >> 7u;
            uint2 L22023 = t2.Load2(v21 + 1748u);
            P float4 L22032 = t14.SampleLevel(s2, float2(asfloat(L22023.x) * ((mad(asfloat(v21543), 4.0f, 4.0f)) + (float(((v21989 & 127u) * 10u) | 1u))), asfloat(L22023.y) * ((mad(asfloat(v21601), 4.0f, 4.0f)) + (float(((v22010 << 3u) + (v22010 << 1u)) | 1u)))), 0.0f);
            v22039 = select(f82_, select(v22007, saturate(0.001f * ((-1e+03f) + L22032.x)), 1.0f), float(1.0f));
            // 22038
            P bool v22040 = v22039 < 1.0f;
            P float v22041 = 1.0f - v22039;
            P float v22043 = select(v22040, v22041 * v21991, 0.0f);
            P float v22045 = select(v22040, v22041 * v21992, 0.0f);
            P float v22047 = select(v22040, v22041 * v21993, 0.0f);
            P bool c22038 = v22039 > 0.0f;
            [branch] if (c22038) {
              P float v22186, v22187, v22569;
              P uint v22188, v22189, v22570, v22571;
              // 22050
              P float v22051 = asfloat(L18588.z) + v21214;
              P float v22052 = v22051 * v22051;
              P bool v22053 = v21442 < 0.0f;
              [branch] if (v22053) {
                P float v22181, v22182;
                P uint v22183, v22184;
                // 22055
                P float v22056 = (-0.0f) - v21442;
                P float v22058 = max(0.0f, v21214);
                P float v22061 = select(v22058 == 0.0f, 0.0f, v22058 * (1.0f / v22056));
                P uint v22063 = L18.x & 12u;
                uint2 L22065 = t129r.Load2(v22063 + 1772u);
                uint2 L22069 = t129r.Load2(v22063 + 1760u);
                uint2 L22075 = t2.Load2(v21 + 600u);
                P float4 L22079 = t26.SampleLevel(s2, float2(mad(asfloat(L22069.x), mad(v22061, v18569, v21212), asfloat(L22065.x)), mad(asfloat(L22069.y), mad(v22061, v18568, v21213), asfloat(L22065.y))), 0.0f);
                P float v22083 = v21213 - asfloat(L22075.y);
                P float v22084 = v21212 - asfloat(L22075.x);
                uint L22088 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                P float v22097 = (((sqrt(mad(v22084, v22084, mad(v22083, v22083, v22052)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
                P float v22099 = asfloat(L22088) * L22079.x;
                P float v22100 = asfloat(L22088) * L22079.y;
                P float v22102 = asfloat(L22088) * L22079.z;
                P bool c22055 = saturate(v22097) > 0.0f;
                [branch] if (c22055) {
                  // 22106
                  P float v22107 = abs(v18569);
                  P float v22108 = abs(v18568);
                  P float v22109 = abs(v21442);
                  P bool v22112 = and(v22109 >= v22107, v22109 >= v22108);
                  P bool v22113 = v22108 >= v22107;
                  P bool v22117 = v18568 < 0.0f;
                  P float v22118 = (-0.0f) - v18568;
                  P bool v22122 = v21442 < 0.0f;
                  P bool v22123 = v18569 < 0.0f;
                  P float v22130 = 1.0f / (abs((select(v22112, v21442, select(v22113, v18568, v18569))) * 2.0f));
                  P float v22136 = (select(v22112, select(v22122, (-0.0f) - v18569, v18569), select(v22113, v18569, select(v22123, v21442, v22056)))) * v22130;
                  P float v22140 = mad(v22136 + 1.5f, 2.0f, -3.0f);
                  P float v22141 = mad(((select(v22112, v22118, select(v22113, select(v22117, v22056, v21442), v22118))) * v22130) + 1.5f, 2.0f, -3.0f);
                  P float v22142 = (-0.0f) - v22140;
                  P float v22143 = (-0.0f) - v22141;
                  P uint v22144 = uint(select(v22112, select(v22122, 5.0f, 4.0f), select(v22113, select(v22117, 3.0f, 2.0f), select(v22123, 1.0f, 0.0f))));
                  P bool v22145 = v22144 == 1u;
                  P bool v22147 = v22144 == 2u;
                  P bool v22148 = v22144 == 3u;
                  P bool v22150 = v22144 == 4u;
                  P bool v22153 = v22144 == 5u;
                  P float v22154 = select(v22153, v22142, select(or(v22150, or(v22148, v22147)), v22140, select(v22145, -1.0f, 1.0f)));
                  P float v22158 = select(or(v22153, v22150), v22143, select(v22148, -1.0f, select(v22147, 1.0f, v22143)));
                  P float v22163 = select(v22153, -1.0f, select(v22150, 1.0f, select(v22148, v22143, select(v22147, v22141, select(v22145, v22140, v22142)))));
                  P float4 L22164 = t20.SampleLevel(s2, float3(v22154, v22158, v22163), 0.0f);
                  P float4 L22168 = t21.SampleLevel(s2, float3(v22154, v22158, v22163), 0.0f);
                  P float v22175 = mad(L22168.x, v22099, asfloat(L22088) * L22164.x);
                  v22181 = v22175;
                  v22182 = v22175;
                  v22183 = asuint(mad(L22168.y, v22100, asfloat(L22088) * L22164.y));
                  v22184 = asuint(mad(L22168.z, v22102, asfloat(L22088) * L22164.z));
                } else {
                  // 22105
                  v22181 = v21442;
                  v22182 = v22099;
                  v22183 = asuint(v22100);
                  v22184 = asuint(v22102);
                }
                // 22180
                v22186 = v22181;
                v22187 = v22182;
                v22188 = v22183;
                v22189 = v22184;
              } else {
                // 22054
                v22186 = v21442;
                v22187 = v22052;
                v22188 = v21601;
                v22189 = v21989;
              }
              // 22185
              [branch] if (v22053) {
                // 22567
                v22569 = v22187;
                v22570 = v22188;
                v22571 = v22189;
              } else {
                P float v22451, v22452, v22453, v22539, v22540, v22541;
                // 22190
                uint2 L22192 = t2.Load2(v21 + 600u);
                P float v22195 = v21213 - asfloat(L22192.y);
                P float v22196 = v21212 - asfloat(L22192.x);
                P float v22206 = sqrt(mad(v21445, v21445, mad(v21476, v21476, v21443 * v21443)));
                P float v22208 = (((sqrt(mad(v22196, v22196, mad(v22195, v22195, v22187)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
                P float v22214 = select(saturate(v22208) <= 0.0f, saturate(0.02f * ((-1e+02f) + v22206)), 0.0f);
                P bool c22190 = v22214 > 0.0f;
                [branch] if (c22190) {
                  P float v22444, v22445, v22446;
                  // 22217
                  uint4 L22218 = b129[173u];
                  uint4 L22220 = b129[174u];
                  P float v22222 = float(L22218.w);
                  P float v22224 = 1.0f / v22222;
                  P float v22228 = asfloat(L22220.x) * mad(v22224, 0.5f, 1.0f);
                  P bool c22217 = or(abs(v21443) > v22228, abs(v21476) > v22228);
                  [branch] if (c22217) {
                    // 22442
                    v22444 = 0.0f;
                    v22445 = 0.0f;
                    v22446 = 0.0f;
                  } else {
                    P uint v22268;
                    // 22234
                    bool f83_ = (((asuint(v22222) >> 23u) & 255u) - 1u) <= 250u;
                    P uint v22241 = (asuint(v22222) & 0x7fffffu) | 0x800000u;
                    P float v22252 = (float(asint(v22241 * ((asuint(v22224) & 0x7fffffu) | 0x800000u)))) * (((asfloat(asuint(v22224) & 0x7fffffffu)) * (asfloat(asuint(v22222) & 0x7f800000u))) * (1.1920929e-07f));
                    P uint v22255 = asuint(v22224) - (asuint(int(round(v22252))));
                    P uint v22259 = (v22241 * ((v22255 & 0x7fffffu) | 0x800000u)) << 1u;
                    v22268 = select(f83_, (v22255 - (select(asint(v22259) > asint(v22241), 1u, 0u))) + (select(asint(v22259) < asint(0u - v22241), 1u, 0u)), asuint(v22224));
                    // 22267
                    P float v22275 = 1.0f / asfloat(L22220.x);
                    P uint v22279 = uint((4.2949668e+09f) * asfloat(v22268));
                    P float v22282 = mad(v22222, mad(v21212, v22275, 1.0f), -0.5f);
                    P float v22283 = mad(v22222, mad(v21213, v22275, 1.0f), -0.5f);
                    P uint v22285 = asuint(int(v22282));
                    P uint v22286 = asuint(int(v22283));
                    P float v22292 = frac(v22282);
                    P float v22294 = select(v22292 >= 1.0f, 0.99999994f, v22292);
                    P uint v22296 = v22285 + 1u;
                    uint64_t v22298 = uint64_t(v22279 + (uint((uint64_t(v22279) * (uint64_t((0u - L22218.w) * v22279))) >> 32ull)));
                    P uint v22306 = v22286 + 1u;
                    uint4 L22307 = b129[177u];
                    P float v22319 = frac(v22283);
                    P float v22321 = select(v22319 >= 1.0f, 0.99999994f, v22319);
                    P float v22322 = 1.0f - v22294;
                    P float v22324 = 1.0f - v22321;
                    P uint v22325 = v22286 - ((uint((uint64_t(v22286) * v22298) >> 32ull)) * L22218.w);
                    P uint v22326 = v22285 - ((uint((uint64_t(v22285) * v22298) >> 32ull)) * L22218.w);
                    P float v22328 = 1.0f / ((abs(v18569) + v22186) + abs(v18568));
                    P uint v22329 = v22296 - ((uint((uint64_t(v22296) * v22298) >> 32ull)) * L22218.w);
                    P uint v22336 = v22306 - ((uint((uint64_t(v22306) * v22298) >> 32ull)) * L22218.w);
                    P uint v22338 = select(and(L22218.w <= v22325, v18587), v22325 - L22218.w, v22325);
                    P uint v22341 = select(and(L22218.w <= v22326, v18587), v22326 - L22218.w, v22326);
                    P float v22344 = float(L22307.x);
                    P uint v22348 = select(and(L22218.w <= v22329, v18587), v22329 - L22218.w, v22329);
                    P uint v22356 = select(and(L22218.w <= v22336, v18587), v22336 - L22218.w, v22336);
                    P float v22357 = (mad((v18569 - v18568) * 0.5f, v22328, 0.5f)) * v22344;
                    P float v22360 = (-0.5f) + v22344;
                    P float v22363 = (mad((v18568 + v18569) * 0.5f, v22328, 0.5f)) * v22344;
                    P float v22370 = max(min(v22357, 0.5f), min(max(v22357, 0.5f), v22360));
                    P float v22375 = max(min(v22363, 0.5f), min(max(v22363, 0.5f), v22360));
                    P float v22379 = 1.0f / float(L22307.x * L22218.w);
                    P float v22382 = mad(v22344, float(asint(select(and(L22218.w <= v22341, v18587), v22341 - L22218.w, v22341))), v22375);
                    P float v22384 = mad(v22344, float(asint(select(and(L22218.w <= v22338, v18587), v22338 - L22218.w, v22338))), v22370);
                    P float v22385 = v22324 * v22322;
                    uint L22391 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                    P float v22393 = mad(v22344, float(asint(select(and(L22218.w <= v22348, v18587), v22348 - L22218.w, v22348))), v22375);
                    P float v22396 = select(v22382 == 0.0f, 0.0f, v22382 * v22379);
                    P float v22399 = select(v22384 == 0.0f, 0.0f, v22384 * v22379);
                    P float v22401 = v22324 * v22294;
                    P float v22404 = select(v22393 == 0.0f, 0.0f, v22393 * v22379);
                    P float v22405 = mad(v22344, float(asint(select(and(L22218.w <= v22356, v18587), v22356 - L22218.w, v22356))), v22370);
                    P float4 L22406 = t16.SampleLevel(s2, float2(v22396, v22399), 0.0f);
                    P float4 L22410 = t16.SampleLevel(s2, float2(v22404, v22399), 0.0f);
                    P float v22416 = select(v22405 == 0.0f, 0.0f, v22405 * v22379);
                    P float4 L22417 = t16.SampleLevel(s2, float2(v22396, v22416), 0.0f);
                    P float4 L22421 = t16.SampleLevel(s2, float2(v22404, v22416), 0.0f);
                    P float v22428 = v22322 * v22321;
                    P float v22432 = v22321 * v22294;
                    v22444 = asfloat(L22391) * (mad(L22421.z, v22432, mad(L22417.z, v22428, mad(L22410.z, v22401, L22406.z * v22385))));
                    v22445 = asfloat(L22391) * (mad(L22421.x, v22432, mad(L22417.x, v22428, mad(L22410.x, v22401, L22406.x * v22385))));
                    v22446 = asfloat(L22391) * (mad(L22421.y, v22432, mad(L22417.y, v22428, mad(L22410.y, v22401, L22406.y * v22385))));
                  }
                  // 22443
                  v22451 = v22444 * v22214;
                  v22452 = v22446 * v22214;
                  v22453 = v22445 * v22214;
                } else {
                  // 22216
                  v22451 = 0.0f;
                  v22452 = 0.0f;
                  v22453 = 0.0f;
                }
                // 22450
                P float v22460 = select(and(v22451 == 0.0f, and(v22452 == 0.0f, and(v22453 == 0.0f, v18587))), 0.0f, v22214);
                P bool c22450 = v22460 < 1.0f;
                bool f84_ = c22450;
                P float v22464 = abs(v18569);
                P float v22465 = abs(v18568);
                P float v22466 = abs(v22186);
                P bool v22469 = and(v22466 >= v22464, v22466 >= v22465);
                P bool v22470 = v22465 >= v22464;
                P bool v22474 = v18568 < 0.0f;
                P float v22475 = (-0.0f) - v18568;
                P float v22476 = (-0.0f) - v22186;
                P bool v22480 = v22186 < 0.0f;
                P bool v22481 = v18569 < 0.0f;
                P float v22488 = 1.0f / (abs((select(v22469, v22186, select(v22470, v18568, v18569))) * 2.0f));
                P float v22494 = (select(v22469, select(v22480, (-0.0f) - v18569, v18569), select(v22470, v18569, select(v22481, v22186, v22476)))) * v22488;
                uint L22501 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
                P float v22503 = mad(v22494 + 1.5f, 2.0f, -3.0f);
                P float v22504 = mad(((select(v22469, v22475, select(v22470, select(v22474, v22476, v22186), v22475))) * v22488) + 1.5f, 2.0f, -3.0f);
                P float v22505 = (-0.0f) - v22503;
                P float v22506 = (-0.0f) - v22504;
                P uint v22507 = uint(select(v22469, select(v22480, 5.0f, 4.0f), select(v22470, select(v22474, 3.0f, 2.0f), select(v22481, 1.0f, 0.0f))));
                P bool v22508 = v22507 == 1u;
                P bool v22510 = v22507 == 2u;
                P bool v22511 = v22507 == 3u;
                P bool v22513 = v22507 == 4u;
                P bool v22516 = v22507 == 5u;
                P float v22526 = select(v22516, -1.0f, select(v22513, 1.0f, select(v22511, v22506, select(v22510, v22504, select(v22508, v22503, v22505)))));
                P float4 L22527 = t27.SampleLevel(s2, float3(select(v22516, v22505, select(or(v22513, or(v22511, v22510)), v22503, select(v22508, -1.0f, 1.0f))), select(or(v22516, v22513), v22506, select(v22511, -1.0f, select(v22510, 1.0f, v22506))), v22526), 0.0f);
                P float v22531 = 1.0f - v22460;
                v22539 = select(f84_, mad(asfloat(L22501), L22527.z * v22531, v22451), v22451);
                v22540 = select(f84_, mad(asfloat(L22501), L22527.y * v22531, v22452), v22452);
                v22541 = select(f84_, mad(asfloat(L22501), L22527.x * v22531, v22453), v22453);
                // 22538
                uint4 L22542 = t2.Load4(v18595);
                P uint v22547 = asuint(1.0f / asfloat(L22542.y));
                P uint v22548 = v22547 & 0x7fffffffu;
                P float v22558 = mad(saturate(select(v22206 == 0.0f, 0.0f, (asfloat(select(and(v22548 == 0x7f800000u, v18587), v22548, v22547))) * v22206)), 1.0f - asfloat(L22542.x), asfloat(L22542.x));
                v22569 = asfloat(L22542.w) * (v22558 * v22541);
                v22570 = asuint(asfloat(L22542.w) * (v22558 * v22540));
                v22571 = asuint(asfloat(L22542.w) * (v22558 * v22539));
              }
              // 22568
              v22578 = mad(v22569, v22039, v22043);
              v22579 = mad(asfloat(v22571), v22039, v22047);
              v22580 = mad(asfloat(v22570), v22039, v22045);
            } else {
              // 22049
              v22578 = v22043;
              v22579 = v22047;
              v22580 = v22045;
            }
            // 22577
            P float v22587 = saturate(0.05f * ((-2e+01f) + (sqrt(mad(v21445, v21445, mad(v21476, v21476, v21443 * v21443))))));
            v22593 = v22587 * v22578;
            v22594 = v22587 * v22579;
            v22595 = v22587 * v22580;
          }
          // 22592
          [branch] if (v21202) {
            // 23431
            v23433 = 0.0f;
            v23434 = 0.0f;
            v23435 = 0.0f;
          } else {
            P uint v22666, v22682, v22683, v22684;
            P float v23428, v23429, v23430;
            // 22596
            uint3 L22598 = t2.Load3(v21 + 1756u);
            uint3 L22603 = t2.Load3(v21 + 1784u);
            P float v22606 = v21476 - asfloat(L22598.x);
            P float v22608 = v21443 - asfloat(L22598.y);
            P float v22610 = v21445 - asfloat(L22598.z);
            P float v22620 = max(max(asfloat(asuint(v22606) & 0x7fffffffu), asfloat(asuint(v22608) & 0x7fffffffu)), asfloat(asuint(v22610) & 0x7fffffffu));
            P float v22626 = sqrt(mad(v21445, v21445, mad(v21476, v21476, v21443 * v21443)));
            P uint v22627 = uint(log2(asfloat(L22603.z) * v22620));
            P float v22631 = (0.03125f * asfloat(L22603.x)) * (float(1u << (v22627 & 31u)));
            bool f85_ = v22627 < 6u;
            P float v22635 = 1.0f / v22631;
            uint L22649 = t2.Load(v21 + 1772u);
            P float v22652 = float(asint(L22649));
            P uint v22662 = (((L22649 * v22627) + (uint(v22652 * (mad(select(v22606 == 0.0f, 0.0f, v22606 * v22635), 0.5f, 0.5f))))) * L22649) + (uint(v22652 * (mad(select(v22608 == 0.0f, 0.0f, v22608 * v22635), 0.5f, 0.5f))));
            v22666 = select(f85_, (v22662 * L22649) + (uint(v22652 * (mad(select(v22610 == 0.0f, 0.0f, v22610 * v22635), 0.5f, 0.5f)))), 0xffffffffu);
            // 22665
            P bool v22667 = v22666 != 0xffffffffu;
            P uint v22669 = select(v22667, v22666 << 3u, 0xffffffffu);
            [branch] if (v22667) {
              // 22671
              P float4 L22673 = t13.Load(min(v22669, 0x7ffffffu));
              v22682 = asuint(L22673.x) & 0xffffff00u;
              v22683 = asuint(L22673.x) & 255u;
              v22684 = select((asuint(L22673.x) & 0xffffff7fu) != 0u, 1u, 0u);
            } else {
              // 22670
              v22682 = 0u;
              v22683 = 0u;
              v22684 = 0u;
            }
            // 22681
            [branch] if (v22684 != 0u) {
              P uint v22691;
              P float v22692, v22693, v22694, v23421, v23422, v23423;
              // 22687
              P float v22688 = (5e-06f) * v22626;
              P float v22689 = 0.025f * v22626;
              v22691 = 0u;
              v22692 = 0.0f;
              v22693 = 0.0f;
              v22694 = 0.0f;
              [loop] for (;;) {
                P uint v22713;
                // 22690
                [branch] if (v22691 == 0u) {
                  // 22711
                  v22713 = v22682;
                } else {
                  P uint v22710;
                  // 22696
                  [branch] if (((1u << ((v22691 - 1u) & 31u)) & v22683) != 0u) {
                    // 22703
                    P float4 L22706 = t13.Load(min(v22691 + v22669, 0x7ffffffu));
                    v22710 = asuint(L22706.x);
                  } else {
                    // 22702
                    v22710 = 0u;
                  }
                  // 22709
                  v22713 = v22710;
                }
                // 22712
                P uint v22714 = WaveActiveBitOr(v22713);
                [branch] if (v22714 == 0u) {
                  // 23419
                  v23421 = v22692;
                  v23422 = v22693;
                  v23423 = v22694;
                } else {
                  P uint v22720, v22724;
                  P float v22721, v22722, v22723, v23410, v23411, v23412;
                  // 22716
                  P uint v22718 = (v22691 << 5u) - 8u;
                  v22720 = 0u;
                  v22721 = v22692;
                  v22722 = v22693;
                  v22723 = v22694;
                  v22724 = v22714;
                  [loop] for (;;) {
                    // 22719
                    P uint v22725 = firstbitlow(v22724);
                    P uint v22727 = 1u << (v22725 & 31u);
                    [branch] if ((v22727 & v22713) != 0u) {
                      P float v22892, v23397, v23398, v23399, v23400;
                      // 22731
                      P uint v22733 = (v22718 + v22725) << 9u;
                      P uint v22736 = (L18.x >> 28u) & 12u;
                      P uint v22737 = min(v22736, 0x7fffffc0u);
                      P uint v22738 = 0x7fffffc0u - v22737;
                      uint4 L22741 = t0.Load4(min(v22733 + v22736, 0x7fffffc0u));
                      uint4 L22750 = t0.Load4(min((v22733 + 16u) + v22736, 0x7fffffc0u));
                      uint4 L22761 = t0.Load4(min(v22733 | 32u, v22738) + v22737);
                      P float v22771 = f16tof32(L22750.y >> 16u);
                      P float v22774 = f16tof32(L22761.x >> 16u);
                      P float v22776 = asfloat(L22741.y) - v21443;
                      P float v22777 = asfloat(L22741.x) - v21476;
                      P float v22778 = asfloat(L22741.z) - v21445;
                      P float v22779 = f16tof32(L22750.y);
                      P float v22781 = f16tof32(L22761.x);
                      P float v22786 = f16tof32(L22761.w & 65535u);
                      P float v22787 = f16tof32(L22750.z);
                      P float v22789 = f16tof32(L22761.y);
                      P float v22792 = f16tof32(L22761.w >> 16u);
                      P float v22796 = rsqrt(max(mad(v22787, v22787, mad(v22779, v22779, v22771 * v22771)), 1.1754944e-38f));
                      P float v22797 = mad(v22778, v22778, mad(v22777, v22777, v22776 * v22776));
                      P float v22799 = rsqrt(max(mad(v22789, v22789, mad(v22781, v22781, v22774 * v22774)), 1.1754944e-38f));
                      P float v22801 = rsqrt(max(v22797, 1.1754944e-38f));
                      P float v22802 = v22796 * v22779;
                      P float v22803 = v22796 * v22771;
                      P float v22804 = v22796 * v22787;
                      P float v22805 = v22799 * v22774;
                      P float v22806 = v22799 * v22781;
                      P float v22807 = v22799 * v22789;
                      P float v22811 = v22801 * v22777;
                      P float v22812 = v22801 * v22776;
                      P float v22813 = v22801 * v22778;
                      P float v22815 = mad(v22807, v22803, (-0.0f) - (v22805 * v22804));
                      P float v22817 = mad(v22806, v22804, (-0.0f) - (v22807 * v22802));
                      P float v22819 = mad(v22805, v22802, (-0.0f) - (v22806 * v22803));
                      [branch] if ((L22750.z & 0x20000u) != 0u) {
                        // 22890
                        v22892 = 0.0f;
                      } else {
                        P float v22879;
                        // 22820
                        P float v22824 = select(((L22750.z >> 20u) & 1u) == 1u, 0.0f, 1.0f);
                        [branch] if ((L22750.z & 0x1000000u) == 0u) {
                          // 22877
                          v22879 = v22824;
                        } else {
                          P float v22870;
                          // 22827
                          uint L22831 = t0.Load(min((v22733 + 60u) + v22736, 0x7fffffc0u));
                          [branch] if (L22831 < 0x1000000u) {
                            // 22868
                            v22870 = 1.0f;
                          } else {
                            P uint v22838, v22839;
                            P float v22840, v22863;
                            // 22835
                            P uint v22836 = L22831 >> 24u;
                            v22838 = 0u;
                            v22839 = 0u;
                            v22840 = 1.0f;
                            [loop] for (;;) {
                              // 22837
                              P uint v22842 = v22839 + 1u;
                              uint4 L22849 = t0.Load4((min(v22733 + (((v22839 << 5u) | 16u) + 144u), v22738)) + v22737);
                              P float v22859 = mad((-0.0f) - v22778, asfloat(L22849.z), mad((-0.0f) - v22777, asfloat(L22849.x), ((-0.0f) - v22776) * asfloat(L22849.y)));
                              P float v22861 = saturate(v22859 + asfloat(L22849.w));
                              v22863 = (v22861 * v22861) * v22840;
                              P uint v22864 = v22838 + 1u;
                              [branch] if (or(v22842 >= v22836, v22864 >= 4096u)) {
                                break;
                              } else {
                                v22838 = v22864;
                                v22839 = v22842;
                                v22840 = v22863;
                              }
                            }
                            // 22867
                            v22870 = v22863;
                          }
                          // 22869
                          v22879 = v22824 * (select(((L22750.z >> 27u) & 1u) == 1u, 1.0f - v22870, v22870));
                        }
                        // 22878
                        v22892 = ((f16tof32((L22750.x >> 17u) & 32736u)) * v22879) * (saturate((1.0f / max(0.0001f, v22688)) * f16tof32(L22761.w)));
                      }
                      // 22891
                      P uint v22893 = L22750.z >> 30u;
                      P bool v22894 = v22893 != 0u;
                      P bool c22891 = or(v22892 > 0.0f, v22892 < 0.0f);
                      [branch] if (c22891) {
                        P float v23077, v23078, v23079, v23082, v23083, v23382;
                        // 22899
                        P float v22903 = f16tof32(L22761.w);
                        P float v22904 = v22903 * v22903;
                        P float v22907 = mad(v22778, v22804, mad(v22777, v22802, v22776 * v22803));
                        uint2 L22910 = t0.Load2(min((v22733 + 56u) + v22736, 0x7fffffc0u));
                        uint2 L22916 = t0.Load2(min((v22733 + 88u) + v22736, 0x7fffffc0u));
                        P float v22921 = f16tof32(L22910.y & 65535u);
                        [branch] if (v22893 != 1u) {
                          // 23011
                          [branch] if (v22894) {
                            // 23028
                            [branch] if (v22893 != 2u) {
                              P float v23380;
                              // 23086
                              P bool c23086 = v22907 < (-0.0f);
                              [branch] if (c23086) {
                                // 23089
                                P float v23093 = f16tof32(L22741.w) * v22797;
                                P float v23097 = (-0.0f) - v22777;
                                P float v23106 = mad(v22805, v22786, (-0.0f) - (v22817 * v22792));
                                P float v23107 = (-0.0f) - v22778;
                                P float v23108 = mad(v23107, v22807, mad(v23097, v22806, (-0.0f) - (v22776 * v22805)));
                                P float v23109 = mad(v23107, v22819, mad(v23097, v22815, (-0.0f) - (v22776 * v22817)));
                                P float v23114 = mad((-0.0f) - v22817, v22792, mad(v22786, (-0.0f) - v22805, v22776));
                                P bool v23115 = v23108 >= 0.0f;
                                P float v23116 = (-0.0f) - v23109;
                                P float v23117 = (-0.0f) - v22776;
                                P float v23125 = mad(v22806, v22786, (-0.0f) - (v22815 * v22792));
                                P float v23130 = (-0.0f) - (select(v23115, v22786, (-0.0f) - v22786));
                                P float v23131 = mad(v23130, v22805, mad(v23116, v22817, v23117));
                                P float v23132 = mad(v23130, v22806, mad(v23116, v22815, v23097));
                                P float v23133 = mad(v23130, v22807, mad(v23116, v22819, v23107));
                                P float v23134 = v23106 + v22776;
                                P float v23136 = mad(v22807, v22786, (-0.0f) - (v22819 * v22792));
                                P float v23138 = v23125 + v22777;
                                P float v23140 = mad((-0.0f) - v22815, v22792, mad(v22786, (-0.0f) - v22806, v22777));
                                P float v23144 = mad(v22817, v22792, mad(v22805, v22786, v22776));
                                P bool v23145 = v23109 >= 0.0f;
                                P float v23147 = mad((-0.0f) - v22819, v22792, mad(v22786, (-0.0f) - v22807, v22778));
                                P float v23150 = mad(v22815, v22792, mad(v22806, v22786, v22777));
                                P float v23152 = v23136 + v22778;
                                P float v23155 = rsqrt(max(mad(v23133, v23133, mad(v23132, v23132, v23131 * v23131)), 1.1754944e-38f));
                                P float v23156 = mad(v22819, v22792, mad(v22807, v22786, v22778));
                                P float v23158 = (-0.0f) - v23108;
                                P float v23162 = v22777 - v23125;
                                P float v23168 = v22778 - v23136;
                                P float v23170 = rsqrt(max(mad(v23156, v23156, mad(v23150, v23150, v23144 * v23144)), 1.1754944e-38f));
                                P float v23173 = v22776 - v23106;
                                P float v23177 = rsqrt(max(mad(v23147, v23147, mad(v23140, v23140, v23114 * v23114)), 1.1754944e-38f));
                                P float v23183 = (-0.0f) - (select(v23145, v22792, (-0.0f) - v22792));
                                P float v23184 = mad(v23183, v22817, mad(v23158, v22805, v23117));
                                P float v23186 = rsqrt(max(mad(v23152, v23152, mad(v23138, v23138, v23134 * v23134)), 1.1754944e-38f));
                                P float v23187 = v23170 * v23156;
                                P float v23188 = mad(v23155 * v23133, v22807, mad(v23155 * v23132, v22806, (v23155 * v23131) * v22805));
                                P float v23189 = v23170 * v23150;
                                P float v23190 = mad(v23183, v22815, mad(v23158, v22806, v23097));
                                P float v23191 = v23177 * v23140;
                                P float v23193 = v23177 * v23147;
                                P float v23194 = mad(v23183, v22819, mad(v23158, v22807, v23107));
                                P float v23196 = v23186 * v23152;
                                P float v23198 = v23186 * v23134;
                                P float v23199 = v23186 * v23138;
                                P float v23200 = v23177 * v23114;
                                P float v23204 = v23170 * v23144;
                                P float v23207 = mad(v23199, v23193, (-0.0f) - (v23196 * v23191));
                                P float v23209 = rsqrt(max(mad(v23168, v23168, mad(v23162, v23162, v23173 * v23173)), 1.1754944e-38f));
                                P float v23214 = mad(v23196, v23200, (-0.0f) - (v23198 * v23193));
                                P float v23217 = mad(v23189, v23196, (-0.0f) - (v23187 * v23199));
                                P float v23220 = mad(v23198, v23191, (-0.0f) - (v23199 * v23200));
                                P float v23222 = mad(v23187, v23198, (-0.0f) - (v23204 * v23196));
                                P float v23227 = rsqrt(max(mad(v23194, v23194, mad(v23190, v23190, v23184 * v23184)), 1.1754944e-38f));
                                P float v23228 = v23209 * v23168;
                                P float v23232 = mad(v23204, v23199, (-0.0f) - (v23189 * v23198));
                                P float v23233 = v23209 * v23173;
                                P float v23234 = v23209 * v23162;
                                P float v23236 = rsqrt(max(mad(v23220, v23220, mad(v23214, v23214, v23207 * v23207)), 1.1754944e-38f));
                                P float v23243 = mad(v23234, v23187, (-0.0f) - (v23228 * v23189));
                                P float v23245 = rsqrt(max(mad(v23232, v23232, mad(v23222, v23222, v23217 * v23217)), 1.1754944e-38f));
                                P float v23248 = v23236 * v23214;
                                P float v23250 = mad(v23228, v23204, (-0.0f) - (v23233 * v23187));
                                P float v23254 = mad(v23228, v23191, (-0.0f) - (v23234 * v23193));
                                P float v23256 = mad(v23233, v23193, (-0.0f) - (v23228 * v23200));
                                P float v23257 = v23236 * v23207;
                                P float v23259 = mad(v23233, v23189, (-0.0f) - (v23234 * v23204));
                                P float v23263 = v23245 * v23217;
                                P float v23266 = mad(v23234, v23200, (-0.0f) - (v23233 * v23191));
                                P float v23269 = v23245 * v23222;
                                P float v23271 = v23236 * v23220;
                                P float v23273 = rsqrt(max(mad(v23259, v23259, mad(v23250, v23250, v23243 * v23243)), 1.1754944e-38f));
                                P float v23276 = v23245 * v23232;
                                P float v23280 = rsqrt(max(mad(v23266, v23266, mad(v23256, v23256, v23254 * v23254)), 1.1754944e-38f));
                                P float v23283 = mad(v23271, v23276, mad(v23248, v23269, v23257 * v23263));
                                P float v23284 = v23273 * v23243;
                                P float v23285 = mad(v23227 * v23194, v22819, mad(v23227 * v23190, v22815, (v23227 * v23184) * v22817));
                                P float v23286 = v23273 * v23250;
                                P float v23287 = v23273 * v23259;
                                P float v23288 = abs(v23283);
                                P float v23291 = v23280 * v23254;
                                P float v23292 = v23280 * v23256;
                                P float v23298 = v23280 * v23266;
                                P float v23300 = mad(v23276, v23287, mad(v23269, v23286, v23263 * v23284));
                                P float v23303 = sqrt(1.0f - v23288);
                                P float v23304 = mad(mad(mad(mad(-0.0043601324f, v23288, 0.019467467f), v23288, -0.045130268f), v23288, 0.08797309f), v23288, -0.21453293f);
                                P float v23305 = abs(v23300);
                                P float v23307 = mad(v23287, v23298, mad(v23286, v23292, v23284 * v23291));
                                P float v23308 = mad(v23298, v23271, mad(v23292, v23248, v23291 * v23257));
                                P float v23311 = mad(v23304, v23288, 1.5707964f);
                                P float v23313 = abs(v23307);
                                P float v23315 = abs(v23308);
                                P float v23327 = mad(mad(mad(mad(-0.0043601324f, v23305, 0.019467467f), v23305, -0.045130268f), v23305, 0.08797309f), v23305, -0.21453293f);
                                P float v23328 = sqrt(1.0f - v23305);
                                P float v23330 = mad(mad(mad(mad(-0.0043601324f, v23313, 0.019467467f), v23313, -0.045130268f), v23313, 0.08797309f), v23313, -0.21453293f);
                                P float v23331 = mad(v23327, v23305, 1.5707964f);
                                P float v23332 = sqrt(1.0f - v23313);
                                P float v23335 = mad(v23330, v23313, 1.5707964f);
                                P float v23340 = saturate(mad(select(v23115, (-0.0f) - v23188, v23188), f16tof32(L22750.w), f16tof32(L22750.w >> 16u)));
                                P float v23344 = sqrt(1.0f - v23315);
                                P float v23345 = mad(mad(mad(mad(-0.0043601324f, v23315, 0.019467467f), v23315, -0.045130268f), v23315, 0.08797309f), v23315, -0.21453293f);
                                P float v23352 = mad(v23345, v23315, 1.5707964f);
                                P float v23357 = saturate(mad(select(v23145, (-0.0f) - v23285, v23285), f16tof32(L22761.z), f16tof32(L22761.z >> 16u)));
                                P float v23359 = ((-6.2831855f) + (select(v23283 < (-0.0f), v23311 * v23303, mad((-0.0f) - v23311, v23303, 3.1415927f)))) + (select(v23300 < (-0.0f), v23331 * v23328, mad((-0.0f) - v23331, v23328, 3.1415927f)));
                                P float v23371 = ((saturate(mad((-0.0f) - v23093, v23093, 1.0f))) * v23340) * v23357;
                                P float v23372 = (((asfloat(L22916.x) * v22892) * (saturate(mad(v22797, v22921, asfloat(L22910.x))))) * mad(-2.0f, v23340, 3.0f)) * mad(v23357, -2.0f, 3.0f);
                                P float v23374 = (v23359 + (select(v23307 < (-0.0f), v23335 * v23332, mad((-0.0f) - v23335, v23332, 3.1415927f)))) + (select(v23308 < (-0.0f), v23352 * v23344, mad((-0.0f) - v23352, v23344, 3.1415927f)));
                                v23380 = (v23372 * (v23371 * v23371)) * max(0.0f, v23374);
                              } else {
                                // 23088
                                v23380 = 0.0f;
                              }
                              // 23379
                              v23382 = v23380;
                              go23381 = true;
                            } else {
                              // 23030
                              P float v23032 = v22792 * v22803;
                              P float v23033 = v22792 * v22802;
                              P float v23034 = v22792 * v22804;
                              P float v23035 = (-0.0f) - (0.5f * v22792);
                              P float v23036 = mad(v22803, v23035, asfloat(L22741.y));
                              P float v23038 = mad(v22802, v23035, asfloat(L22741.x));
                              P float v23039 = mad(v22804, v23035, asfloat(L22741.z));
                              P float v23051 = mad(v21445 - v23039, v23034, mad(v21476 - v23038, v23033, (v21443 - v23036) * v23032));
                              P float v23055 = saturate(select(v23051 == 0.0f, 0.0f, v23051 * (1.0f / (mad(v23034, v23034, mad(v23033, v23033, v23032 * v23032))))));
                              P float v23056 = mad(v23055, v23032, v23036 - v21443);
                              P float v23057 = mad(v23055, v23033, v23038 - v21476);
                              P float v23058 = mad(v23055, v23034, v23039 - v21445);
                              P float v23061 = mad(v23058, v23058, mad(v23057, v23057, v23056 * v23056));
                              P float v23063 = v23061 * f16tof32(L22741.w);
                              P float v23069 = saturate(mad((-0.0f) - v23063, v23063, 1.0f));
                              v23077 = (v23069 * v23069) * v22892;
                              v23078 = select(v22904 == 0.0f, 0.0f, v22904 * (1.0f / (v23061 + v22689)));
                              v23079 = saturate(mad(v22921, v23061, asfloat(L22910.x)));
                            }
                          } else {
                            // 23012
                            P float v23014 = f16tof32(L22741.w) * v22797;
                            P float v23020 = saturate(mad((-0.0f) - v23014, v23014, 1.0f));
                            v23082 = ((v23020 * v23020) * v22892) * (saturate(mad(v22797, v22921, asfloat(L22910.x))));
                            v23083 = select(v22904 == 0.0f, 0.0f, (1.0f / (v22797 + v22689)) * v22904);
                            go23081 = true;
                          }
                        } else {
                          // 22922
                          P float v22926 = mad(v22803, v22907, (-0.0f) - v22776);
                          P float v22933 = mad(v22802, v22907, (-0.0f) - v22777);
                          P float v22935 = f16tof32(L22741.w) * v22797;
                          P float v22943 = mad(v22804, v22907, (-0.0f) - v22778);
                          P float v22946 = saturate(mad((-0.0f) - v22935, v22935, 1.0f));
                          P float v22950 = saturate((max(0.0f, ((-0.0f) - v22907) + ((-0.0f) - f16tof32(L22916.y >> 16u)))) * f16tof32(L22916.y));
                          uint2 L22961 = t0.Load2(min((v22733 + 64u) + v22736, 0x7fffffc0u));
                          P float v22969 = mad(saturate(mad((-0.0f) - v22804, v22813, mad(v22802, (-0.0f) - v22811, (-0.0f) - (v22803 * v22812)))), f16tof32(L22750.w), f16tof32(L22750.w >> 16u));
                          P float v22970 = saturate(v22969);
                          P float v22978 = f16tof32(L22961.y >> 16u);
                          P float v22981 = 0.003921569f * float(L22961.x >> 24u);
                          P float v22983 = mad(v22981, v22803, v22776);
                          P float v22984 = mad(v22981, v22802, v22777);
                          P float v22985 = mad(v22981, v22804, v22778);
                          P float v22986 = (-0.0f) - v22970;
                          P float v22993 = v22970 * v22970;
                          P float v22999 = (mad((v22950 * v22950) * (f16tof32(L22961.y) + ((-0.0f) - v22978)), mad(v22950, -2.0f, 3.0f), v22978)) * (sqrt(mad(v22943, v22943, mad(v22933, v22933, v22926 * v22926))));
                          P float v23000 = saturate(v22999);
                          P float v23005 = ((((v22946 * v22946) * v22892) * (saturate(mad(v22797, v22921, asfloat(L22910.x))))) * v22970) * (mad(v22993 * v22993, mad(v22986, v22970, mad(v22986, v22970, 3.0f)), mad(v22970, v22986, v22970)));
                          P float v23010 = select(v22904 == 0.0f, 0.0f, v22904 * (1.0f / ((v22904 + v22689) + (mad(v22985, v22985, mad(v22984, v22984, v22983 * v22983))))));
                          v23077 = v23005;
                          v23078 = v23010;
                          v23079 = mad((-0.0f) - (v23000 * v23000), mad(v23000, -2.0f, 3.0f), 1.0f);
                        }
                        bool f86_ = !(go23381 | go23081);
                        v23082 = select(f86_, v23077 * v23079, v23082);
                        v23083 = select(f86_, v23078, v23083);
                        bool f87_ = !(go23381);
                        go23081 = select(f87_, bool(false), go23081);
                        v23382 = select(f87_, (asfloat(L22916.x) * v23083) * v23082, v23382);
                        // 23381
                        go23381 = false;
                        uint4 L23388 = t3.Load4(((L22750.x & 511u) << 4u) + ((L18.x >> 22u) & 12u));
                        v23397 = v23382;
                        v23398 = asfloat(L23388.z) * asfloat(L23388.w);
                        v23399 = asfloat(L23388.y) * asfloat(L23388.w);
                        v23400 = asfloat(L23388.x) * asfloat(L23388.w);
                      } else {
                        // 22898
                        v23397 = 0.0f;
                        v23398 = 0.0f;
                        v23399 = 0.0f;
                        v23400 = 0.0f;
                      }
                      // 23396
                      P bool v23401 = v23397 > 0.0f;
                      P float v23402 = 0.07957747f * v23397;
                      v23410 = select(v23401, mad(v23402, v23398, v22721), v22721);
                      v23411 = select(v23401, mad(v23402, v23399, v22722), v22722);
                      v23412 = select(v23401, mad(v23402, v23400, v22723), v22723);
                    } else {
                      // 22730
                      v23410 = v22721;
                      v23411 = v22722;
                      v23412 = v22723;
                    }
                    // 23409
                    P uint v23413 = v22727 ^ v22724;
                    [branch] if (v22724 == v22727) {
                      break;
                    } else {
                      // 23415
                      P uint v23416 = v22720 + 1u;
                      [branch] if (v23416 < 4096u) {
                        v22720 = v23416;
                        v22721 = v23410;
                        v22722 = v23411;
                        v22723 = v23412;
                        v22724 = v23413;
                      } else {
                        return;
                      }
                    }
                  }
                  // 23418
                  v23421 = v23410;
                  v23422 = v23411;
                  v23423 = v23412;
                }
                // 23420
                P uint v23424 = v22691 + 1u;
                [branch] if (v23424 == 8u) {
                  break;
                } else {
                  v22691 = v23424;
                  v22692 = v23421;
                  v22693 = v23422;
                  v22694 = v23423;
                }
              }
              // 23426
              v23428 = v23421;
              v23429 = v23422;
              v23430 = v23423;
            } else {
              // 22686
              v23428 = 0.0f;
              v23429 = 0.0f;
              v23430 = 0.0f;
            }
            // 23427
            v23433 = v23428;
            v23434 = v23429;
            v23435 = v23430;
          }
          // 23432
          uint4 L23436 = b130[33u];
          uint4 L23441 = b130[34u];
          uint4 L23446 = b130[35u];
          uint2 L23458 = t2.Load2(v21 + 580u);
          P float v23474 = asfloat(L23436.w) + (mad(asfloat(L23436.z), v21214, mad(asfloat(L23436.y), v21213, asfloat(L23436.x) * v21212)));
          P float v23476 = asfloat(L23441.w) + (mad(asfloat(L23441.z), v21214, mad(asfloat(L23441.y), v21213, asfloat(L23441.x) * v21212)));
          P float v23478 = asfloat(L23446.w) + (mad(asfloat(L23446.z), v21214, mad(asfloat(L23446.y), v21213, asfloat(L23446.x) * v21212)));
          P float v23479 = mad(v23474, 2.0f, -1.0f);
          P float v23481 = mad(v23476, 2.0f, -1.0f);
          P uint v23487 = asuint(v23479) & 0x7fffffffu;
          P uint v23488 = asuint(v23481) & 0x7fffffffu;
          P bool c23432 = or(abs(v23481) > 1.0f, abs(v23479) > 1.0f);
          bool f88_ = c23432;
          P float4 L23491 = t18.SampleLevel(s2, float2(v23474, v23476), 1.0f);
          v23503 = select(f88_, float(1.0f), saturate((1e+01f) * ((-0.9f) + (max(asfloat(v23487), asfloat(v23488))))));
          v23504 = select(f88_, float(0.0f), L23491.x);
          v23505 = select(f88_, float(0.0f), L23491.y);
          v23506 = select(f88_, float(0.0f), L23491.z);
          // 23502
          P float v23514 = (-1.442695f) * v21441;
          P float v23519 = (-1.442695f) * v21599;
          P float v23521 = rsqrt(max(mad(v18567, v18567, v21438), 1.1754944e-38f));
          P float v23522 = min(1.5e+02f, v21211);
          P float v23523 = max(0.0f, asfloat(v18570) - v21214);
          P float v23524 = 1.0f - v18567;
          P float v23529 = (-1.442695f) * v21596;
          uint3 L23531 = t2.Load3(v21 + 236u);
          P float v23539 = asfloat(L21224.x) * 0.5f;
          P float v23541 = asfloat(L21224.y) * 0.5f;
          P float4 L23542 = t19.SampleLevel(s2, exp2(0.25f * (log2((-0.000125f) * asfloat(L36.z)))), 0.0f);
          P float v23552 = asfloat(L21224.z) * 0.5f;
          P float v23554 = 0.25f * asfloat(L21224.x);
          P float v23555 = 0.25f * asfloat(L21224.y);
          P float v23556 = 0.25f * asfloat(L21224.z);
          uint3 L23565 = t131r.Load3(((L18.x >> 4u) & 12u) + 300u);
          P float v23570 = saturate((exp2((-1.442695f) * (min(v23506, max(0.0f, mad(v23505, v23478, (-0.0f) - v23504)))))) + asfloat(L23458.y));
          uint L23574 = t130r.Load(((L18.x >> 2u) & 12u) + 84u);
          P float v23586 = mad(mad(asfloat(L23531.z), v23521 * v18567, mad(asfloat(L23531.x), v23521 * v18569, asfloat(L23531.y) * (v23521 * v18568))), -2.0f, -0.0f);
          P float v23599 = mad((-0.0f) - asfloat(L21224.x), asfloat(L21224.x), 1.0f);
          P float v23601 = mad((-0.0f) - v23539, v23539, 1.0f);
          P float v23603 = mad((-0.0f) - v23541, v23541, 1.0f);
          P float v23604 = (mad(asfloat(L23458.x) - v23570, v23503, v23570)) * v22005;
          P float v23608 = mad((-0.0f) - asfloat(L21224.y), asfloat(L21224.y), 1.0f);
          P float v23610 = mad((-0.0f) - v23552, v23552, 1.0f);
          P float v23612 = mad((-0.0f) - v23554, v23554, 1.0f);
          P float v23616 = mad((-0.0f) - v23555, v23555, 1.0f);
          P float v23631 = 1.0f / (max(0.0001f, asfloat(L23531.z)));
          P float v23633 = v23599 * (1.0f / (exp2(1.5f * (log2(mad(v23586, asfloat(L21224.x), mad(asfloat(L21224.x), asfloat(L21224.x), 1.0f)))))));
          P float v23637 = mad((-0.0f) - asfloat(L21224.z), asfloat(L21224.z), 1.0f);
          P float v23639 = (-0.0f) - v18567;
          P float v23640 = mad(v23639, v23631, 1.0f);
          P float v23641 = v23523 * v23631;
          P float v23658 = v23522 * v23524;
          P float v23660 = mad((-0.0f) - v23556, v23556, 1.0f);
          P float v23661 = mad(0.039788734f, select(v23601 == 0.0f, 0.0f, v23601 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23539, mad(v23539, v23539, 1.0f)))))))), 0.07957747f * select(v23599 == 0.0f, 0.0f, v23633));
          P float v23664 = v23640 * v23522;
          P float v23670 = v23608 * (1.0f / (exp2(1.5f * (log2(mad(v23586, asfloat(L21224.y), mad(asfloat(L21224.y), asfloat(L21224.y), 1.0f)))))));
          P float v23682 = mad(0.039788734f, select(v23603 == 0.0f, 0.0f, v23603 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23541, mad(v23541, v23541, 1.0f)))))))), 0.07957747f * select(v23608 == 0.0f, 0.0f, v23670));
          P float v23684 = v23637 * (1.0f / (exp2(1.5f * (log2(mad(v23586, asfloat(L21224.z), mad(asfloat(L21224.z), asfloat(L21224.z), 1.0f)))))));
          P float v23694 = mad(0.039788734f, select(v23610 == 0.0f, 0.0f, v23610 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23552, mad(v23552, v23552, 1.0f)))))))), 0.07957747f * select(v23637 == 0.0f, 0.0f, v23684));
          P float v23696 = 1.0f - exp2(v23519 * v23658);
          P float v23709 = select(v23696 == 0.0f, 0.0f, exp2(v23519 * v23523) * v23696);
          P float v23711 = mad(0.019894367f, select(v23612 == 0.0f, 0.0f, v23612 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23554, mad(v23554, v23554, 1.0f)))))))), v23661);
          P float v23719 = 1.0f - exp2(v23519 * v23664);
          P float v23722 = mad(0.019894367f, select(v23660 == 0.0f, 0.0f, v23660 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23556, mad(v23556, v23556, 1.0f)))))))), v23694);
          P float v23726 = select(v23719 == 0.0f, 0.0f, exp2(v23519 * v23641) * v23719);
          P float v23728 = 1.0f - exp2(v23514 * v23658);
          P float v23733 = 1.0f / v23524;
          P float v23734 = 1.0f - exp2(v23514 * v23664);
          P float v23735 = mad(0.019894367f, select(v23616 == 0.0f, 0.0f, v23616 * (1.0f / (exp2(1.5f * (log2(mad(v23586, v23555, mad(v23555, v23555, 1.0f)))))))), v23682);
          P float v23739 = select(v23734 == 0.0f, 0.0f, exp2(v23514 * v23641) * v23734);
          P float v23743 = select(v23728 == 0.0f, 0.0f, exp2(v23514 * v23523) * v23728);
          P float v23749 = 1.0f / v23640;
          P float v23750 = 1.0f - exp2(v23529 * v23664);
          P float v23751 = exp2(v23514 * v23522);
          P float v23754 = select(v23750 == 0.0f, 0.0f, exp2(v23529 * v23641) * v23750);
          P float v23755 = 1.0f - exp2(v23529 * v23658);
          P float v23765 = exp2(v23519 * v23522);
          P float v23768 = exp2(v23529 * v23522);
          P float v23771 = select(v23755 == 0.0f, 0.0f, exp2(v23529 * v23523) * v23755);
          P float v23790 = (((asfloat(L23574) * (asfloat(L23565.x) * v23604)) * L23542.x) * v23711) * (saturate(select(v23726 == 0.0f, 0.0f, v23726 * v23749)));
          P float v23791 = (((asfloat(L23574) * (asfloat(L23565.y) * v23604)) * L23542.y) * v23735) * (saturate(select(v23739 == 0.0f, 0.0f, v23739 * v23749)));
          P float v23792 = (((asfloat(L23574) * (asfloat(L23565.z) * v23604)) * L23542.z) * v23722) * (saturate(select(v23754 == 0.0f, 0.0f, v23754 * v23749)));
          P float v23803 = (mad(v21985, saturate(select(v23709 == 0.0f, 0.0f, v23709 * v23733)), mad(saturate(1.0f - v23765), v23435, v23790))) * (select(asfloat(v21430) == 0.0f, 0.0f, asfloat(v21430) * (1.0f / v21599)));
          P float v23804 = (mad(v21986, saturate(select(v23743 == 0.0f, 0.0f, v23743 * v23733)), mad(saturate(1.0f - v23751), v23434, v23791))) * (select(asfloat(v21429) == 0.0f, 0.0f, asfloat(v21429) * (1.0f / v21441)));
          P float v23805 = (mad(v21987, saturate(select(v23771 == 0.0f, 0.0f, v23771 * v23733)), mad(saturate(1.0f - v23768), v23433, v23792))) * (select(asfloat(v21428) == 0.0f, 0.0f, asfloat(v21428) * (1.0f / v21596)));
          bool f89_ = or(v18587, v21197);
          P float v23809 = v23639 * ((-0.0f) - v21435);
          P float v23812 = mad(-1.3225f, mad((-0.0f) - v23809, v23809, 1.0f), 1.0f);
          P float v23818 = select(v23812 >= 0.0f, mad(-1.15f, v18567, (mad(1.15f, v23809, sqrt(v23812))) * v21435), 0.0f);
          P float v23822 = select(or(v23818 > 0.0f, v23818 < 0.0f), 1.0f, 0.0f);
          P bool v23824 = v23822 == 0.0f;
          v23832 = select(f89_, v23768, select(v23824, 0.0f, v23822 * v23768));
          v23833 = select(f89_, v23751, select(v23824, 0.0f, v23822 * v23751));
          v23834 = select(f89_, v23765, select(v23824, 0.0f, v23822 * v23765));
          // 23831
          bool f90_ = v599;
          P float v23838 = 1.0f - max(0.0001f, v23639 * v21435);
          P float v23839 = v23838 * v23838;
          P float v23841 = (v23839 * v23839) * v23838;
          P float v23842 = mad(v23841, 0.98f, 0.02f);
          P float v23843 = mad(-0.98f, v23841, 0.98f);
          v23878 = select(f90_, v23805, mad(v23843, v23805, v23842 * v22594));
          v23879 = v23832;
          v23880 = v23833;
          v23881 = v23834;
          v23882 = select(f90_, v23803, mad(v23843, v23803, v23842 * v22593));
          v23883 = select(f90_, v23804, mad(v23843, v23804, v23842 * v22595));
        }
        // 23877
        P float v23886 = mad(v23879, v21189, v23878);
        P float v23892 = select(v21190 == 0.0f, 0.0f, v23880 * v21190);
        P float v23895 = select(v21188 == 0.0f, 0.0f, v23879 * v21188);
        P float v23896 = select(v599, v23886, mad(v23878, v21188, v21189));
        P float v23897 = select(v599, mad(v23881, v21193, v23882), mad(v23882, v21191, v21193));
        P float v23898 = select(v599, mad(v23880, v21192, v23883), mad(v23883, v21190, v21192));
        P float v23901 = select(v21191 == 0.0f, 0.0f, v23881 * v21191);
        [branch] if (v18587) {
          // 23903
          uint2 L23905 = t2.Load2(v21 + 600u);
          P float v23908 = v18586 - asfloat(L23905.y);
          P float v23909 = v18585 - asfloat(L23905.x);
          P float v23917 = (((sqrt(mad(v23909, v23909, mad(v23908, v23908, v18600)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
          P bool c23903 = saturate(v23917) <= 0.0f;
          [branch] if (c23903) {
            // 24001
            v24003 = v23897;
            v24004 = v23901;
            v24005 = v23892;
            v24006 = v23898;
            v24007 = v23896;
            v24008 = v23895;
          } else {
            // 23920
            P float v23921 = abs(v18569);
            P float v23922 = abs(v18568);
            P float v23923 = abs(v18567);
            P bool v23926 = and(v23923 >= v23921, v23923 >= v23922);
            P bool v23927 = v23922 >= v23921;
            P bool v23931 = v18568 < 0.0f;
            P float v23932 = (-0.0f) - v18568;
            P float v23933 = (-0.0f) - v18567;
            P float v23938 = 1.0f / (abs((select(v23926, v18567, select(v23927, v18568, v18569))) * 2.0f));
            P bool v23939 = v18567 < 0.0f;
            P bool v23940 = v18569 < 0.0f;
            P float v23951 = (select(v23926, select(v23939, (-0.0f) - v18569, v18569), select(v23927, v18569, select(v23940, v18567, v23933)))) * v23938;
            uint L23958 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
            P float v23960 = mad(v23951 + 1.5f, 2.0f, -3.0f);
            P float v23961 = mad(((select(v23926, v23932, select(v23927, select(v23931, v23933, v18567), v23932))) * v23938) + 1.5f, 2.0f, -3.0f);
            P float v23962 = (-0.0f) - v23960;
            P float v23963 = (-0.0f) - v23961;
            P uint v23964 = uint(select(v23926, select(v23939, 5.0f, 4.0f), select(v23927, select(v23931, 3.0f, 2.0f), select(v23940, 1.0f, 0.0f))));
            P bool v23965 = v23964 == 1u;
            P bool v23967 = v23964 == 2u;
            P bool v23968 = v23964 == 3u;
            P bool v23970 = v23964 == 4u;
            P bool v23973 = v23964 == 5u;
            P float v23974 = select(v23973, v23962, select(or(v23970, or(v23968, v23967)), v23960, select(v23965, -1.0f, 1.0f)));
            P float v23978 = select(or(v23973, v23970), v23963, select(v23968, -1.0f, select(v23967, 1.0f, v23963)));
            P float v23983 = select(v23973, -1.0f, select(v23970, 1.0f, select(v23968, v23963, select(v23967, v23961, select(v23965, v23960, v23962)))));
            P float4 L23984 = t20.SampleLevel(s2, float3(v23974, v23978, v23983), 0.0f);
            P float4 L23988 = t21.SampleLevel(s2, float3(v23974, v23978, v23983), 0.0f);
            v24003 = mad(L23988.x, v23897, asfloat(L23958) * L23984.x);
            v24004 = L23988.x * v23901;
            v24005 = L23988.y * v23892;
            v24006 = mad(L23988.y, v23898, asfloat(L23958) * L23984.y);
            v24007 = mad(L23988.z, v23896, asfloat(L23958) * L23984.z);
            v24008 = L23988.z * v23895;
          }
        } else {
          // 23902
          v24003 = v23897;
          v24004 = v23901;
          v24005 = v23892;
          v24006 = v23898;
          v24007 = v23896;
          v24008 = v23895;
        }
        // 24002
        v24018 = asuint(mad(v24004, asfloat(v19109), v24003));
        v24019 = asuint(mad(v24005, asfloat(v19110), v24006));
        v24020 = mad(v24008, v19111, v24007);
        v24021 = v23886;
      }
      // 24017
      uint3 L24025 = t131r.Load3(((L18.x >> 4u) & 12u) + 328u);
      P float v24032 = select(v99, 1.0f, 0.0f);
      P float v24037 = (mad(asfloat(L24025.x) + (-1.0f), v24032, 1.0f)) * asfloat(v24018);
      P float v24039 = (mad(asfloat(L24025.y) + (-1.0f), v24032, 1.0f)) * asfloat(v24019);
      P float v24040 = (mad(asfloat(L24025.z) + (-1.0f), v24032, 1.0f)) * v24020;
      [branch] if (select(v18587, v599, true)) {
        // 24552
        v24554 = v24040;
        v24555 = v24037;
        v24556 = v24039;
      } else {
        P float v24173, v24174, v24175, v24176, v24535, v24536, v24537;
        // 24042
        P float v24043 = (1e+04f) - asfloat(L36.z);
        P float v24044 = (1e+04f) - asfloat(L36.x);
        P float v24045 = (1e+04f) - asfloat(L36.y);
        P float v24046 = asfloat(L18588.z) + v24043;
        P float v24047 = v24046 * v24046;
        P bool v24048 = v18567 > (-0.0f);
        [branch] if (!v24048) {
          // 24171
          v24173 = v18569;
          v24174 = v24047;
          v24175 = v24044;
          v24176 = v24021;
        } else {
          // 24050
          P float v24052 = max(0.0f, v24043);
          P float v24055 = select(v24052 == 0.0f, 0.0f, v24052 * (1.0f / v18567));
          P uint v24057 = L18.x & 12u;
          uint2 L24059 = t129r.Load2(v24057 + 1772u);
          uint2 L24063 = t129r.Load2(v24057 + 1760u);
          uint2 L24069 = t2.Load2(v21 + 600u);
          P float4 L24073 = t26.SampleLevel(s2, float2(mad(asfloat(L24063.x), mad(v24055, v18569, v24044), asfloat(L24059.x)), mad(asfloat(L24063.y), mad(v24055, v18568, v24045), asfloat(L24059.y))), 0.0f);
          P float v24077 = v24045 - asfloat(L24069.y);
          P float v24078 = v24044 - asfloat(L24069.x);
          uint L24082 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
          P float v24091 = (((sqrt(mad(v24078, v24078, mad(v24077, v24077, v24047)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
          P float v24094 = asfloat(L24082) * L24073.x;
          P float v24095 = asfloat(L24082) * L24073.y;
          P float v24096 = asfloat(L24082) * L24073.z;
          P bool c24050 = saturate(v24091) <= 0.0f;
          [branch] if (c24050) {
            // 24170
            v24173 = v18569;
            v24174 = v24094;
            v24175 = v24096;
            v24176 = v24095;
          } else {
            // 24097
            P float v24098 = (-0.0f) - v18567;
            P float v24099 = abs(v18569);
            P float v24100 = abs(v18568);
            P float v24101 = abs(v18567);
            P bool v24104 = and(v24101 >= v24099, v24101 >= v24100);
            P bool v24105 = v24100 >= v24099;
            P bool v24109 = v18568 < 0.0f;
            P float v24110 = (-0.0f) - v18568;
            P float v24115 = 1.0f / (abs((select(v24104, v24098, select(v24105, v18568, v18569))) * 2.0f));
            P bool v24116 = v24098 < 0.0f;
            P bool v24117 = v18569 < 0.0f;
            P float v24128 = (select(v24104, select(v24116, (-0.0f) - v18569, v18569), select(v24105, v18569, select(v24117, v24098, v18567)))) * v24115;
            P float v24132 = mad(v24128 + 1.5f, 2.0f, -3.0f);
            P float v24133 = mad(((select(v24104, v24110, select(v24105, select(v24109, v18567, v24098), v24110))) * v24115) + 1.5f, 2.0f, -3.0f);
            P float v24134 = (-0.0f) - v24132;
            P float v24135 = (-0.0f) - v24133;
            P uint v24136 = uint(select(v24104, select(v24116, 5.0f, 4.0f), select(v24105, select(v24109, 3.0f, 2.0f), select(v24117, 1.0f, 0.0f))));
            P bool v24137 = v24136 == 1u;
            P bool v24139 = v24136 == 2u;
            P bool v24140 = v24136 == 3u;
            P bool v24142 = v24136 == 4u;
            P bool v24145 = v24136 == 5u;
            P float v24146 = select(v24145, v24134, select(or(v24142, or(v24140, v24139)), v24132, select(v24137, -1.0f, 1.0f)));
            P float v24150 = select(or(v24145, v24142), v24135, select(v24140, -1.0f, select(v24139, 1.0f, v24135)));
            P float v24155 = select(v24145, -1.0f, select(v24142, 1.0f, select(v24140, v24135, select(v24139, v24133, select(v24137, v24132, v24134)))));
            P float4 L24156 = t20.SampleLevel(s2, float3(v24146, v24150, v24155), 0.0f);
            P float4 L24160 = t21.SampleLevel(s2, float3(v24146, v24150, v24155), 0.0f);
            P float v24167 = mad(L24160.x, v24094, asfloat(L24082) * L24156.x);
            v24173 = v24167;
            v24174 = v24167;
            v24175 = mad(L24160.z, v24096, asfloat(L24082) * L24156.z);
            v24176 = mad(L24160.y, v24095, asfloat(L24082) * L24156.y);
          }
        }
        // 24172
        [branch] if (v24048) {
          // 24533
          v24535 = v24174;
          v24536 = v24175;
          v24537 = v24176;
        } else {
          P float v24421, v24422, v24423, v24510, v24511, v24512;
          // 24177
          uint2 L24179 = t2.Load2(v21 + 600u);
          P float v24182 = v24045 - asfloat(L24179.y);
          P float v24183 = v24175 - asfloat(L24179.x);
          P float v24191 = (((sqrt(mad(v24183, v24183, mad(v24182, v24182, v24174)))) - asfloat(L18588.z)) - asfloat(L18591.x)) * asfloat(L18591.z);
          P bool v24193 = saturate(v24191) > 0.0f;
          P float v24194 = select(v24193, 0.0f, 1.0f);
          P bool c24177 = v24194 <= 0.0f;
          [branch] if (c24177) {
            // 24419
            v24421 = 0.0f;
            v24422 = 0.0f;
            v24423 = 0.0f;
          } else {
            P float v24413, v24414, v24415;
            // 24196
            uint4 L24197 = b129[173u];
            uint4 L24199 = b129[174u];
            P float v24201 = float(L24197.w);
            P float v24203 = 1.0f / v24201;
            P bool c24196 = (asfloat(L24199.x) * mad(v24203, 0.5f, 1.0f)) < (1e+04f);
            [branch] if (c24196) {
              // 24411
              v24413 = 0.0f;
              v24414 = 0.0f;
              v24415 = 0.0f;
            } else {
              P uint v24243;
              // 24209
              bool f91_ = (((asuint(v24201) >> 23u) & 255u) - 1u) <= 250u;
              P uint v24216 = (asuint(v24201) & 0x7fffffu) | 0x800000u;
              P float v24227 = (float(asint(v24216 * ((asuint(v24203) & 0x7fffffu) | 0x800000u)))) * (((asfloat(asuint(v24203) & 0x7fffffffu)) * (asfloat(asuint(v24201) & 0x7f800000u))) * (1.1920929e-07f));
              P uint v24230 = asuint(v24203) - (asuint(int(round(v24227))));
              P uint v24234 = (v24216 * ((v24230 & 0x7fffffu) | 0x800000u)) << 1u;
              v24243 = select(f91_, (v24230 - (select(asint(v24234) > asint(v24216), 1u, 0u))) + (select(asint(v24234) < asint(0u - v24216), 1u, 0u)), asuint(v24203));
              // 24242
              P float v24246 = 1.0f / asfloat(L24199.x);
              P uint v24249 = uint((4.2949668e+09f) * asfloat(v24243));
              P float v24251 = mad(v24201, mad(v24175, v24246, 1.0f), -0.5f);
              P float v24252 = mad(v24201, mad(v24045, v24246, 1.0f), -0.5f);
              P uint v24257 = asuint(int(v24252));
              P uint v24263 = WaveReadLaneFirst(asuint(int(v24251)));
              P float v24267 = frac(v24251);
              P float v24269 = select(v24267 >= 1.0f, 0.99999994f, v24267);
              P float v24270 = frac(v24252);
              P float v24272 = select(v24270 >= 1.0f, 0.99999994f, v24270);
              uint64_t v24274 = uint64_t(v24249 + (uint((uint64_t(v24249) * (uint64_t((0u - L24197.w) * v24249))) >> 32ull)));
              P float v24279 = 1.0f - v24269;
              P uint v24280 = v24263 - ((uint((uint64_t(v24263) * v24274) >> 32ull)) * L24197.w);
              P uint v24286 = select(L24197.w <= v24280, v24280 - L24197.w, v24280);
              P uint v24295 = v24257 - ((uint((uint64_t(v24257) * v24274) >> 32ull)) * L24197.w);
              uint4 L24296 = b129[177u];
              P uint v24302 = select(L24197.w <= v24295, v24295 - L24197.w, v24295);
              P float v24306 = 1.0f / ((abs(v24173) + ((-0.0f) - v18567)) + abs(v18568));
              P uint v24308 = v24263 + 1u;
              P uint v24314 = v24308 - ((uint((uint64_t(v24308) * v24274) >> 32ull)) * L24197.w);
              P uint v24318 = select(L24197.w <= v24314, v24314 - L24197.w, v24314);
              P float v24319 = float(L24296.x);
              P uint v24325 = v24257 + 1u;
              P float v24330 = (mad((v18568 + v24173) * 0.5f, v24306, 0.5f)) * v24319;
              P float v24331 = (mad((v24173 - v18568) * 0.5f, v24306, 0.5f)) * v24319;
              P float v24332 = (-0.5f) + v24319;
              P uint v24336 = v24325 - ((uint((uint64_t(v24325) * v24274) >> 32ull)) * L24197.w);
              P float v24340 = max(min(v24331, 0.5f), min(max(v24331, 0.5f), v24332));
              P float v24344 = max(min(v24330, 0.5f), min(max(v24330, 0.5f), v24332));
              P float v24345 = 1.0f / float(L24296.x * L24197.w);
              P float v24348 = mad(v24319, float(asint(select(L24197.w <= v24302, v24302 - L24197.w, v24302))), v24340);
              P uint v24349 = select(L24197.w <= v24336, v24336 - L24197.w, v24336);
              P float v24350 = mad(v24319, float(asint(select(L24197.w <= v24286, v24286 - L24197.w, v24286))), v24344);
              P float v24355 = mad(v24319, float(asint(select(L24197.w <= v24318, v24318 - L24197.w, v24318))), v24344);
              P float v24359 = select(v24350 == 0.0f, 0.0f, v24350 * v24345);
              P float v24362 = select(v24348 == 0.0f, 0.0f, v24348 * v24345);
              P float v24363 = mad(v24319, float(asint(select(L24197.w <= v24349, v24349 - L24197.w, v24349))), v24340);
              P float v24366 = select(v24355 == 0.0f, 0.0f, v24355 * v24345);
              P float4 L24367 = t16.SampleLevel(s2, float2(v24359, v24362), 0.0f);
              P float v24371 = 1.0f - v24272;
              uint L24375 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
              P float v24379 = select(v24363 == 0.0f, 0.0f, v24363 * v24345);
              P float4 L24380 = t16.SampleLevel(s2, float2(v24366, v24362), 0.0f);
              P float v24384 = v24371 * v24279;
              P float v24385 = v24371 * v24269;
              P float4 L24386 = t16.SampleLevel(s2, float2(v24359, v24379), 0.0f);
              P float4 L24390 = t16.SampleLevel(s2, float2(v24366, v24379), 0.0f);
              P float v24394 = v24279 * v24272;
              P float v24401 = v24272 * v24269;
              v24413 = asfloat(L24375) * (mad(L24390.x, v24401, mad(L24386.x, v24394, mad(L24380.x, v24385, L24367.x * v24384))));
              v24414 = asfloat(L24375) * (mad(L24390.z, v24401, mad(L24386.z, v24394, mad(L24380.z, v24385, L24367.z * v24384))));
              v24415 = asfloat(L24375) * (mad(L24390.y, v24401, mad(L24386.y, v24394, mad(L24380.y, v24385, L24367.y * v24384))));
            }
            // 24412
            v24421 = v24414 * v24194;
            v24422 = v24415 * v24194;
            v24423 = v24413 * v24194;
          }
          // 24420
          P float v24430 = select(or(and(v24421 == 0.0f, and(v24422 == 0.0f, v24423 == 0.0f)), v24193), 0.0f, 1.0f);
          P bool c24420 = !(v24430 < 1.0f);
          bool f92_ = c24420;
          P float v24434 = (-0.0f) - v18567;
          P float v24435 = abs(v24173);
          P float v24436 = abs(v18568);
          P float v24437 = abs(v18567);
          P bool v24440 = and(v24437 >= v24435, v24437 >= v24436);
          P bool v24441 = v24436 >= v24435;
          P bool v24445 = v18568 < 0.0f;
          P float v24446 = (-0.0f) - v18568;
          P bool v24450 = v24434 < 0.0f;
          P bool v24451 = v24173 < 0.0f;
          P float v24463 = 1.0f / (abs((select(v24440, v24434, select(v24441, v18568, v24173))) * 2.0f));
          P float v24464 = 1.0f - v24430;
          P float v24465 = (select(v24440, select(v24450, (-0.0f) - v24173, v24173), select(v24441, v24173, select(v24451, v24434, v18567)))) * v24463;
          uint L24472 = t128r.Load(((L18.x << 2u) & 12u) + 8u);
          P float v24474 = mad(v24465 + 1.5f, 2.0f, -3.0f);
          P float v24475 = mad(((select(v24440, v24446, select(v24441, select(v24445, v18567, v24434), v24446))) * v24463) + 1.5f, 2.0f, -3.0f);
          P float v24476 = (-0.0f) - v24474;
          P float v24477 = (-0.0f) - v24475;
          P uint v24478 = uint(select(v24440, select(v24450, 5.0f, 4.0f), select(v24441, select(v24445, 3.0f, 2.0f), select(v24451, 1.0f, 0.0f))));
          P bool v24479 = v24478 == 1u;
          P bool v24481 = v24478 == 2u;
          P bool v24482 = v24478 == 3u;
          P bool v24484 = v24478 == 4u;
          P bool v24487 = v24478 == 5u;
          P float v24497 = select(v24487, -1.0f, select(v24484, 1.0f, select(v24482, v24477, select(v24481, v24475, select(v24479, v24474, v24476)))));
          P float4 L24498 = t27.SampleLevel(s2, float3(select(v24487, v24476, select(or(v24484, or(v24482, v24481)), v24474, select(v24479, -1.0f, 1.0f))), select(or(v24487, v24484), v24477, select(v24482, -1.0f, select(v24481, 1.0f, v24477))), v24497), 0.0f);
          v24510 = select(f92_, v24421, mad(asfloat(L24472), L24498.z * v24464, v24421));
          v24511 = select(f92_, v24422, mad(asfloat(L24472), L24498.y * v24464, v24422));
          v24512 = select(f92_, v24423, mad(asfloat(L24472), L24498.x * v24464, v24423));
          // 24509
          uint3 L24515 = t2.Load3(v21 + 1824u);
          P uint v24519 = asuint(1.0f / asfloat(L24515.x));
          P uint v24520 = v24519 & 0x7fffffffu;
          P float v24526 = mad(saturate(17320.508f * (asfloat(select(v24520 == 0x7f800000u, v24520, v24519)))), 1.0f - asfloat(L18596), asfloat(L18596));
          v24535 = asfloat(L24515.z) * (v24526 * v24512);
          v24536 = asfloat(L24515.z) * (v24526 * v24510);
          v24537 = asfloat(L24515.z) * (v24526 * v24511);
        }
        // 24534
        P float v24543 = 1.0f - (min(max((-0.0f) - v18567, 0.0001f), 1.0f));
        P float v24544 = v24543 * v24543;
        P float v24548 = mad((v24544 * v24544) * v24543, 0.98f, 0.02f);
        v24554 = mad(v24548, v24536 - v24040, v24040);
        v24555 = mad(v24548, v24535 - v24037, v24037);
        v24556 = mad(v24548, v24537 - v24039, v24039);
      }
      // 24553
      v24567 = asuint((v18572 * v18579) * v24554);
      v24568 = asuint((v18572 * v18581) * v24555);
      v24569 = (v18572 * v18580) * v24556;
    }
  } else {
    // 562
    v24567 = 0u;
    v24568 = 0u;
    v24569 = 0.0f;
  }
  // 24566
  P uint v24571 = (v12 << 2u) + v14;
  P uint v24574 = (v24571 << 3u) + (v24571 << 2u);
  uint L24578 = t128r.Load(((L18.x << 2u) & 12u) + 12u);
  uint4 L24580 = b132[19u];
  P float v24582 = asfloat(L24578) * v24569;
  P float v24585 = asfloat(L24578) * asfloat(v24568);
  P float v24588 = asfloat(L24578) * asfloat(v24567);
  [branch] if (L24580.z == 0u) {
    // 24646
    uint L24647 = t2.Load(v30);
    uint L24657 = t252r.Load(((L4.y + 416u) >> 5u) << 2u);
    v24661 = (L24647 * v226) + v72;
    v24662 = (L24647 * v224) + v76;
    v24663 = asuint(v24585);
    v24664 = asuint(v24582);
    v24665 = asuint(v24588);
    v24666 = 0u;
    v24667 = L24657;
  } else {
    // 24605
    P float v24607 = min(max(v24582, 0.0f), 65408.0f);
    P float v24609 = min(max(v24585, 0.0f), 65408.0f);
    P float v24611 = min(max(v24588, 0.0f), 65408.0f);
    uint L24615 = t2.Load(v30);
    P uint v24620 = ((asuint(max(max(max(1.5258789e-05f, v24609), v24607), v24611))) + 0x7804000u) & 0x7f800000u;
    P uint v24634 = (((asuint(asfloat(v24620) + v24611)) << 18u) | ((v24620 << 4u) + 0x10000000u)) | ((asuint(asfloat(v24620) + v24607)) << 9u);
    P uint v24635 = v24634 | ((asuint(asfloat(v24620) + v24609)) & 511u);
    uint L24643 = t252r.Load(((L4.y + 448u) >> 5u) << 2u);
    v24661 = (L24615 * v226) + v72;
    v24662 = (L24615 * v224) + v76;
    v24663 = v24635;
    v24664 = v24635;
    v24665 = v24635;
    v24666 = v24635;
    v24667 = L24643;
  }
  // 24660
  RWTexture2D<float4> H24674 = ResourceDescriptorHeap[v24667 & 0xfffffffu];
  H24674[uint2(v24661, v24662)] = float4(asfloat(v24663), asfloat(v24664), asfloat(v24665), asfloat(v24666));
  [branch] if (v561) {
    // 24676
    P float4 L24677 = t38.Load(int3(0u, 0u, 0u));
    P uint v24693 = uint((mad(0.0721f, L24677.x * asfloat(v536), mad(0.2125f, L24677.x * asfloat(v537), 0.7154f * (L24677.x * v538)))) > 0.25f);
    P uint v24694 = (select(v98 != v554, 1u, 0u) + ((asuint(L277.x) >> 7u) & 1u)) + v24693;
    [branch] if (v24694 != 0u) {
      // 24697
      P uint v24698 = v85 << 2u;
      u0.InterlockedAdd(min(max(v24698, v24698 + ((L18.x >> 14u) & 12u)), 0x7fffffc0u), v24694);
      return;
    } else {
      // 24696
      return;
    }
  } else {
    // 24675
    return;
  }
}
