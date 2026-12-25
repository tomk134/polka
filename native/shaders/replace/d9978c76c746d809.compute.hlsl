// d9978c76c746d809 CS_ReconstructRaymarchClassifiedFull: brings the half-resolution fog (transmittance, light) to full resolution over time, and
// with it the fog in front of what is see-through ("alpha" below). Its sister without the latter is 982f3cccd5c04294.
// Written anew for wide NVIDIA cards; the names of what is bound and much of the sky's arithmetic were learned from the readable version of the
// project Tequila (GPL-3.0). The order of every addition that reaches the history is the original's, so that nothing drifts.
cbuffer User : register(b0, space0) { uint4 user[3]; };
cbuffer View : register(b128, space1) { float4 view[186]; };
cbuffer Reproject : register(b129, space1) { float4 shadowTo[36]; };
cbuffer Origin : register(b130, space1) { float4 origin[13]; };
cbuffer Lights : register(b131, space1) { float4 lightDir[11]; };
cbuffer Layers : register(b132, space1) { float4 layerAt[2]; };
ByteAddressBuffer rays : register(t129, space1);
ByteAddressBuffer exposures : register(t128, space1);
ByteAddressBuffer weather : register(t130, space1);
ByteAddressBuffer sun : register(t131, space1);
ByteAddressBuffer ambient : register(t132, space1);
ByteAddressBuffer keyLight : register(t133, space1);
ByteAddressBuffer ratio : register(t134, space1);
ByteAddressBuffer slots : register(t252, space1);
Texture2D<float4> oldT : register(t3, space2);
Texture2D<float4> motion : register(t4, space2);
Texture2D<float4> oldR : register(t5, space2);
Texture2D<float4> halfDepth : register(t6, space2);
Texture2D<float4> halfT : register(t7, space2);
Texture2D<float4> halfR : register(t8, space2);
Texture2DArray<float4> skySH : register(t9, space2);
Texture2D<float4> glowMap : register(t10, space2);
Texture2D<float4> oldDepth : register(t11, space2);
Texture2D<float4> clouds : register(t14, space2);
Texture2DArray<float4> noise : register(t15, space2);
Texture1D<float4> sunFade : register(t16, space2);
Texture2D<float4> farB : register(t17, space2);
Texture2D<float4> farA : register(t18, space2);
Texture2D<float4> hemi : register(t19, space2);
Texture2D<float4> brdf : register(t20, space2);
Texture2D<float4> nearA : register(t21, space2);
Texture2D<float4> cloudShadow : register(t22, space2);
Texture2D<float4> nearB : register(t23, space2);
Texture2D<float4> halfAlphaT : register(t0, space2);
Texture2D<float4> halfAlphaR : register(t1, space2);
Texture2D<float4> halfAlphaDepth : register(t2, space2);   // not a number: nothing see-through here
Texture2D<float4> oldAlphaT : register(t12, space2);
Texture2D<float4> oldAlphaR : register(t13, space2);
Texture2D<float4> alphaDepth : register(t25, space2);
Buffer<float4> tiles : register(t24, space2);
Texture2D<float4> fullDepth : register(t26, space2);
RWTexture2D<float4> outT : register(u0, space2);
RWTexture2D<float4> outRSky : register(u2, space2);
RWTexture2D<float4> outAlphaRPacked : register(u1, space2);
RWTexture2D<float4> outAlphaT : register(u3, space2);
RWTexture2D<float4> outAlphaR : register(u4, space2);
RWTexture2D<float4> outRSkyPacked : register(u5, space2);
RWTexture2D<float4> outR : register(u6, space2);
RWTexture2D<float4> outRPacked : register(u7, space2);
SamplerState pointClamp : register(s0);
SamplerState linearWrap : register(s2);
SamplerState linearClamp : register(s3);
SamplerState linearClamp3 : register(s1);

// The 8x8 half-resolution cells around the tile. Which of its four pixels a cell's ray went through is in two signs: of its depth (right), of 1 / depth (lower).
groupshared float4 cellT[64];   // transmittance, depth (0: not in the picture)
groupshared float4 cellR[64];   // light with exposure, 1 / depth
groupshared uint cellW[64];     // weight of the motion (a 16-bit float) above; below: 1 = in the picture
groupshared float2 cellM[64];
groupshared float4 cellAT[64];  // the same of the see-through: transmittance, depth
groupshared float3 cellAR[64];  // light with exposure
groupshared float2 parts[64];   // 1 / (1 + n * n), 1 / (1 + 2 * n)

static const float E = asfloat(0xbfb8aa3bu);
static const float LITTLE = asfloat(0x358637bdu);

struct Sums { float3 r, t, rr, tt, gr, gt; float n, g; };
void tap(inout Sums s, int c, float ax, float ay, float2 at, float d, float k, float farFrom)
{
    float4 T = cellT[c], R = cellR[c];
    float ex = (at.x - (T.w < 0.0f ? 1.0f : 0.0f)) - ax, ey = (at.y - (R.w < 0.0f ? 1.0f : 0.0f)) - ay;
    float pd = abs(T.w), r2 = mad(ey, ey, ex * ex);
    float2 of = parts[uint(r2)]; float b = of.x, bb = of.y;
    precise float rel = abs(pd - d) * abs(R.w);
    precise float a = saturate(mad(-k, rel, 1.0f)); precise float ab = a * b;
    precise float g = mad(a, b, s.g); precise float3 gr = mad(ab, R.xyz, s.gr), gt = mad(ab, T.xyz, s.gt);
    float m = rel < 0.5f || farFrom < pd ? bb : 0.0f;
    precise float3 r1 = R.xyz * R.xyz, t1 = T.xyz * T.xyz;
    precise float n = m + s.n; precise float3 r = mad(m, R.xyz, s.r), t = mad(m, T.xyz, s.t), rr = mad(r1, m, s.rr), tt = mad(t1, m, s.tt);
    s.g = g; s.gr = gr; s.gt = gt; s.n = n; s.r = r; s.t = t; s.rr = rr; s.tt = tt;
}
#define TAP(x, y) tap(s, own + ((y) * 8 + (x)), float(2 * (x)), float(2 * (y)), half2, d, k, farFrom);
static const int taps[2][25] = {
#define O(x, y) ((y) * 8 + (x))
    { O(-1,-2),O(1,-2),O(-2,-1),O(-1,-1),O(0,-1),O(1,-1),O(2,-1),O(-1,0),O(0,0),O(1,0),O(-2,1),O(-1,1),O(0,1),O(1,1),O(2,1),O(-1,2),O(1,2),
      O(-2,-2),O(0,-2),O(2,-2),O(-2,0),O(2,0),O(-2,2),O(0,2),O(2,2) },
    { O(-2,-2),O(0,-2),O(2,-2),O(-1,-1),O(0,-1),O(1,-1),O(-2,0),O(-1,0),O(0,0),O(1,0),O(2,0),O(-1,1),O(0,1),O(1,1),O(-2,2),O(0,2),O(2,2),
      O(-1,-2),O(1,-2),O(-2,-1),O(2,-1),O(-2,1),O(2,1),O(-1,2),O(1,2) } };
uint pull(int own, int o, uint i) { uint c = uint(own + o); return (cellW[c] & 0xffff0000u) + ((31u - i) << 8) + c; }

float below1(float x) { return x >= 1.0f ? asfloat(0x3f7fffffu) : x; }

// One axis of the Catmull-Rom filter: the weights of the outer taps and of the pair in the middle, and where the three fall (texel, part).
struct Axis { float base, part, w0, w12, w3; float3 at, f, uv; };
Axis axis(float size, float p)
{
    Axis a; precise float inv = 1.0f / size;
    precise float q = mad(size, p, -0.5f), fl = floor(q), c = 0.5f + fl;
    precise float nc = -0.0f - c;
    precise float t = mad(size, p, nc), t2 = t * t, h = 0.5f * t;
    precise float nt = -0.0f - t, nh = -0.0f - h;
    precise float cub = mad(t, t, nt), t3 = t2 * t;
    precise float w0 = mad(t, t, mad(mad(t, t2, t), -0.5f, -0.0f)), w12 = mad(nh, cub, 1.0f) - w0, w3 = h * cub;
    a.w0 = w0; a.w12 = w12; a.w3 = w3;
    precise float w1 = 1.0f + mad(1.5f, t3, mad(-2.5f, t2, -0.0f));
    precise float over = 1.0f / w12;
    float3 to = float3(-0.5f + fl, mad(w12 - w1, over, c), 2.5f + fl);
    precise float3 u = to * inv; u = select(to == 0.0f, 0.0f, u);   // (kept from the original: without it the card's compiler shortens x / size * size)
    precise float3 g = mad(u, size, -0.5f);
    a.uv = u; a.at = floor(g); a.f = min(frac(g), asfloat(0x3f7fffffu));
    precise float part = q - fl; a.base = fl; a.part = part;
    return a;
}

// Four texels to one, those that do not belong left out. Order: right low, left low, right high, left high.
float share(float2 f, float4 m, out float4 n)
{
    precise float4 b = float4(f.y * f.x, (1.0f - f.x) * f.y, (1.0f - f.y) * f.x, (1.0f - f.y) * (1.0f - f.x)) * m;
    precise float sum = (b.x + b.y) + (b.z + b.w);
    bool any4 = 0.0f < sum;
    precise float r = any4 ? 1.0f / sum : 0.0f;
    precise float4 q = b * r; n = q;
    return any4 ? 1.0f : 0.0f;
}
float3 blend(float4 n, float3 pp, float3 mp, float3 pm, float3 mm) { precise float3 v = mad(pm, n.z, mad(mm, n.w, mad(mp, n.y, pp * n.x))); return v; }
float belongs(float pd, bool dim, float d, float tol, bool isFar, float nearEnd) { precise float off = abs(pd - d), most = tol * pd; return dim || off < most || (isFar && !(nearEnd >= pd)) ? 1.0f : 0.0f; }

float angle(float x, out float ahead)   // of the light: over its glow maps
{
    float a = abs(x), p = mad(a, mad(a, mad(a, asfloat(0xbc996e30u), asfloat(0x3d981627u)), asfloat(0xbe593484u)), asfloat(0x3fc90da4u));
    float s = sqrt(1.0f - a), pos = s * p; precise float ns = -0.0f - s;
    ahead = saturate(asfloat(0x403758b4u) * pos);
    return saturate(asfloat(0x3ff47645u) * (asfloat(0xbf060a92u) + (0.0f < x ? mad(ns, p, asfloat(0x40490fdbu)) : pos)));
}
float3 glow(float4 how, float v, float3 disc, float power)
{
    float3 g = 0;
    [branch] if (how.x > 0.0f) g = how.x * glowMap.SampleLevel(linearClamp, float2(0.3125f * how.y, v), 0.0f).xyz;
    if (how.z > 0.0f) g = mad(how.z * disc, power, g);
    return g;
}
void phases(float c, float g, out float one, out float two)
{
    float s = asfloat(0x3f2aaaabu) * g; precise float ng = -0.0f - g, ns = -0.0f - s;
    precise float p = 1.5f * log2(mad(g, -2.0f * c, mad(g, g, 1.0f))), q = 1.5f * log2(mad(g, mad(asfloat(0xbfaaaaabu), c, -0.0f), mad(s, s, 1.0f)));
    precise float ip = 1.0f / exp2(p), iq = 1.0f / exp2(q);
    precise float a = mad(ng, g, 1.0f) * ip, b = mad(ns, s, 1.0f) * iq;
    one = a; two = b;
}
float smithFit(float x)
{
    float n = mad(mad(x, asfloat(0x3e247cb7u), asfloat(0xbf00b4c0u)), x, asfloat(0x3ed3a062u));
    float m = mad(mad(x, asfloat(0x3f1921cdu), asfloat(0x3f50204fu)), x, asfloat(0x3fbb8ca8u)) * x;
    precise float r = 1.0f / m; precise float v = n * r;
    return asfloat(0x3fcccccdu) > x && n != 0.0f ? v : 0.0f;
}

// The sky behind the fog: two layers of air, lit by sun and moon, over the clouds' share.
void sky(uint2 px, float3 dir, uint shifts, inout float3 R, inout float3 T)
{
    float down = max(0.0f, dir.z);
    uint2 n = px & 63u;
    uint s131 = (shifts >> 4) & 12u, s132 = (shifts >> 6) & 12u;
    float turn = asfloat(0x3f1e377au), f = float(sun.Load(1520u + s131) & 15u);
    float2 grain = float2(noise.Load(int4(n.x, n.y, 0, 0)).x, noise.Load(int4(n.y, n.x, 0, 0)).x);
    float2 j = mad(asfloat(0x3ac49ba6u), min(frac(mad(turn, f, grain)), asfloat(0x3f7fffffu)), asfloat(0xba449ba6u));
    float mip = 4.0f * saturate(asfloat(0x40a00001u) * (asfloat(0x3e4cccccu) - down));
    float2 eye = asfloat(weather.Load2(600u + ((shifts >> 2) & 12u)));
    float3 o = origin[12].xyz;
    precise float2 ne = -0.0f - eye, no = -0.0f - o.xy;
    float2 q = ne - o.xy; float qz = view[145].z - o.z;
    float b = mad(qz, dir.z, mad(q.x, dir.x, q.y * dir.y));
    float c = view[82].z - mad(qz, qz, mad(q.x, q.x, q.y * q.y));
    float t = sqrt(mad(b, b, c)) - b;
    float2 at = mad(t, dir.xy, no);
    float2 a = clouds.SampleLevel(linearWrap, mad(2.0f, mad(view[81].w, at, view[82].xy), j), mip).xy;
    float z = clouds.SampleLevel(linearWrap, mad(view[81].z, at, view[82].xy + j), mip).z;
    float m = saturate(mad(a.y * (1.0f - z), view[83].y, view[83].x * (a.x * z)));
    m = m * m;
    float3 A = lightDir[9].xyz, B = lightDir[10].xyz;
    float ca = mad(A.z, dir.z, mad(A.x, dir.x, A.y * dir.y)), cb = mad(B.z, dir.z, mad(B.x, dir.x, B.y * dir.y));
    float da, db, va = angle(ca, da), vb = angle(cb, db);
    float3 discA = 0, discB = 0;
    if (view[42].z > 0.0f || view[43].z > 0.0f) {
        discA = glowMap.SampleLevel(linearClamp, float2(0.0f < ca ? 0.4375f : 0.5625f, da), 0.0f).xyz;
        discB = glowMap.SampleLevel(linearClamp, float2(0.0f < cb ? 0.4375f : 0.5625f, db), 0.0f).xyz;
    }
    float pa = 0.0f < ca ? view[71].x : view[71].y, pb = 0.0f < cb ? view[71].x : view[71].y;
    float g = view[83].z, a1, a2, b1, b2;
    phases(ca, g, a1, a2); phases(cb, g, b1, b2);
    float phA = max(view[135].w, asfloat(0x3da2f983u) * mad(a2, m, a1)), phB = max(view[135].w, asfloat(0x3da2f983u) * mad(b2, m, b1));
    precise float fade = 0.25f * log2(asfloat(0x3903126fu) * view[84].w);
    float3 S = view[69].xyz * sunFade.SampleLevel(linearClamp, exp2(fade), 0.0f).xyz;
    float4 l0 = asfloat(sun.Load4(1240u + s131)), l1 = asfloat(sun.Load4(1256u + s131)); float l2 = asfloat(sun.Load(1272u + s131));
    float3 LA = l0.xyz * S, LB = float3(l1.z, l1.w, l2) * S; float wa = l0.w, wb = l1.x;
    float3 amb = asfloat(ambient.Load3(72u + s132)) * view[35].w;

    float3 thick = view[60].xyz * m;
    float3 light = mad(wb, LB * (phB + glow(view[42], vb, discB, pb)), mad(wa, LA * (phA + glow(view[42], va, discA, pa)), amb));
    float3 thru = exp2(E * thick);
    precise float3 lost = 1.0f - thru, per = 1.0f / max(LITTLE, thick);
    float3 add = (((view[54].xyz * m) * light) * lost) * per;
    precise float3 T1 = thru * T;
    R = mad(add, T, R);

    float ph = max(asfloat(0x3dcccccdu), asfloat(0x3da2f983u) * a1);
    precise float el = view[77].w * log2(1.0f - down);
    precise float hz = view[77].z * exp2(view[77].w == 0.0f ? 0.0f : el);
    float h = view[77].z == 0.0f ? 0.0f : hz;
    light = mad(wb, LB * (ph + glow(view[43], vb, discB, pb)), mad(wa, LA * (ph + glow(view[43], va, discA, pa)), amb));
    thick = view[61].xyz * h;
    thru = exp2(E * thick);
    precise float3 lost2 = 1.0f - thru, per2 = 1.0f / max(LITTLE, thick);
    add = ((view[55].xyz * (h * light)) * lost2) * per2;
    R = mad(add, T1, R);
    precise float3 T2 = thru * T1;
    T = T2;
}

// Far ground and sea behind the fog's end.
void ground(float3 ray, float3 dir, float d, float nearEnd, uint shifts, float exposure, inout float3 R, inout float3 T)
{
    uint s130 = (shifts >> 2) & 12u, s132 = (shifts >> 6) & 12u, s133 = (shifts >> 8) & 12u;
    float3 o = origin[12].xyz;
    precise float2 no = -0.0f - o.xy;
    float2 X = ray.xy * d; precise float Z = ray.z * d;
    precise float inv = 1.0f / nearEnd; precise float inv2 = inv + inv;
    float2 at = mad(ray.xy, d, no);
    float3 uv = float3(mad(shadowTo[33].z, Z, mad(shadowTo[33].y, X.y, shadowTo[33].x * X.x)),
                       mad(shadowTo[34].z, Z, mad(shadowTo[34].y, X.y, shadowTo[34].x * X.x)),
                       mad(shadowTo[35].z, Z, mad(shadowTo[35].y, X.y, shadowTo[35].x * X.x)));
    uv.x = shadowTo[33].w + uv.x; uv.y = shadowTo[34].w + uv.y; uv.z = shadowTo[35].w + uv.z;
    float2 edge = abs(mad(uv.xy, 2.0f, -1.0f));
    float out1 = 1.0f; float3 sh = 0;
    if (!(edge.x > 1.0f || edge.y > 1.0f)) {
        out1 = saturate(10.0f * (asfloat(0xbf666666u) + max(edge.x, edge.y)));
        sh = cloudShadow.SampleLevel(linearClamp, uv.xy, 1.0f).xyz;
    }
    precise float3 nd = -0.0f - dir;
    float ndv = min(max(nd.z, asfloat(0x38d1b717u)), 1.0f), rough = view[146].w;
    float2 w580 = asfloat(weather.Load2(580u + s130));
    precise float nsx = -0.0f - sh.x;
    precise float lit0 = exp2(E * min(sh.z, max(0.0f, mad(sh.y, uv.z, nsx)))) + w580.y;
    float lit = saturate(lit0);
    lit = mad(w580.x - lit, out1, lit);
    float3 spec = 0, diff = 0;
    [branch] if (0.0f < lit) {
        float4 w264 = asfloat(weather.Load4(264u + s130)); float3 w1996 = asfloat(weather.Load3(1996u + s130)), n = asfloat(weather.Load3(236u + s130));
        float height = Z - o.z;
        float lit2 = max(asfloat(0x3a83126fu), lit), a2 = max(asfloat(0x3a83126fu), rough * rough), v2 = ndv * ndv;
        precise float invLit = 1.0f / lit2, na2 = -0.0f - a2;
        float2 suv = mad(w1996.z, X, w1996.xy);
        float4 L0 = skySH.SampleLevel(linearClamp, float3(suv, 0.0f), 0.0f), L1 = skySH.SampleLevel(linearClamp, float3(suv, 1.0f), 0.0f),
               L2 = skySH.SampleLevel(linearClamp, float3(suv, 2.0f), 0.0f), L3 = skySH.SampleLevel(linearClamp, float3(suv, 3.0f), 0.0f),
               L4 = skySH.SampleLevel(linearClamp, float3(suv, 4.0f), 0.0f), L5 = skySH.SampleLevel(linearClamp, float3(suv, 5.0f), 0.0f);
        float3 L6 = skySH.SampleLevel(linearClamp, float3(suv, 6.0f), 0.0f).xyz;
        precise float fade = 0.25f * log2(asfloat(0x3903126fu) * height);
        float3 F = sunFade.SampleLevel(linearClamp, exp2(fade), 0.0f).xyz;
        float strength = asfloat(ambient.Load(84u + s132)); float3 l = asfloat(keyLight.Load3(272u + s133)), color = asfloat(keyLight.Load3(300u + s133));
        float k1 = asfloat(0x3f82fc67u), k2 = asfloat(0x3f5bab79u), n2y = k2 * n.y, n2x = k2 * n.x;
        float3 sum = mad(k1 * n.z, L2.xyz, asfloat(0x3f62dfcfu) * L0.xyz);
        sum = mad(k1 * n.y, L1.xyz, sum);
        sum = mad(k1 * n.x, float3(L0.w, L1.w, L2.w), sum);
        sum = mad(n.z * n2y, L4.xyz, sum);
        sum = mad(n.z * n2x, L3.xyz, sum);
        sum = mad(n.x * n2y, L5.xyz, sum);
        sum = mad(mad(n.z * n.z, asfloat(0x3f3e3d6fu), asfloat(0xbe7da73eu)), L6, sum);
        precise float nyy = -0.0f - n.y * n.y;
        sum = mad(asfloat(0x3edbab79u) * mad(n.x, n.x, nyy), float3(L3.w, L4.w, L5.w), sum);
        float3 C = strength * color;
        precise float3 nC = -0.0f - C;
        float3 S = (w264.z * max(0.0f, exposure * sum)) * invLit, CF = C * F;
        float3 both = mad(w264.w * (1.0f - lit), mad(nC, F, S), CF) * lit;
        precise float3 hv = nd - l;
        float ih = rsqrt(max(mad(hv.z, hv.z, mad(hv.x, hv.x, hv.y * hv.y)), asfloat(0x800000u)));
        float3 h = ih * hv;
        precise float3 nl3 = -0.0f - l; precise float nly = -0.0f - l.y * h.y;
        float vh = saturate(mad(nl3.z, h.z, mad(nl3.x, h.x, nly))), nl = saturate(nl3.z), nh = saturate(h.z);
        float gate = mad(w264.x - w264.y, lit, w264.y), a, G1;
        if (!(0.0f < gate)) { G1 = sqrt(mad(v2, mad(na2, a2, 1.0f), a2 * a2)); a = a2; }
        else {
            float r = mad(gate, 1.0f - rough, rough); a = max(asfloat(0x3c23d70au), r * r);
            precise float ia = 1.0f / a; precise float tn = rsqrt(1.0f - v2) * ia;
            G1 = smithFit(ndv * tn);
        }
        precise float nnl = -0.0f - nl, ia = 1.0f / a;
        precise float iaa = 1.0f / max(asfloat(0x38d1b717u), a * a), inh = 1.0f / max(asfloat(0x38d1b717u), nh * nh);
        precise float tl = rsqrt(mad(nnl, nl, 1.0f)) * ia, ninh = -0.0f - inh;
        float ex = exp2(asfloat(0x3fb8aa3bu) * mad(iaa, ninh, iaa));
        float G = (1.0f + G1) + smithFit(nl * tl);
        precise float iG = 1.0f / max(asfloat(0x38d1b717u), ((4.0f * ndv) * nl) * G);
        float DD = (inh * inh) * ((asfloat(0x3ea2f983u) * nl) * iaa); precise float D = DD * ex;
        float u = 1.0f - vh, uu = u * u, fr = mad((uu * uu) * u, asfloat(0x3f7ae148u), asfloat(0x3ca3d70au));
        spec = (fr * both) * (D * iG); diff = asfloat(0x3da2f983u) * both;
    }
    float az = abs(dir.z), il = rsqrt(mad(az, az, mad(dir.x, dir.x, dir.y * dir.y)));
    float2 env = brdf.SampleLevel(linearClamp3, float2(ndv, rough), 0.0f).xy;
    precise float iz = 1.0f / mad(az, il, 1.0f); precise float pz = il * iz;
    precise float2 hp = dir.xy * pz;
    float3 refl = hemi.SampleLevel(linearWrap, mad(hp, 0.5f, 0.5f), 0.0f).xyz;
    uint flags = asuint(view[115].w);
    float fres = mad(asfloat(0x3f7ae148u), env.x, asfloat(0x3ca3d70au) * env.y);
    float3 mirror = mad(exposure, refl, spec);
    float3 c1 = view[115].xyz, c2 = view[116].xyz;
    [branch] if (flags & 8u) {
        float4 big = layerAt[0], near = layerAt[1];
        precise float4 ibig = 1.0f / big, inear = 1.0f / near;
        float2 pn = at - near.xy, pb = at - big.xy;
        float2 mid = mad(near.zw, -0.5f, at) - near.xy;
        precise float npn = -0.0f - pn.y, npb = -0.0f - pb.y;
        precise float un = pn.x * inear.z, ub = pb.x * ibig.z;
        float2 uvn = float2(un, mad(npn, inear.w, 1.0f)), uvb = float2(ub, mad(npb, ibig.w, 1.0f));
        float4 n1 = nearA.SampleLevel(linearClamp, uvn, 0.0f), b1 = farA.SampleLevel(linearClamp, uvb, 0.0f);
        float4 n2 = nearB.SampleLevel(linearClamp, uvn, 0.0f), b2 = farB.SampleLevel(linearClamp, uvb, 0.0f);
        precise float2 ih2 = 1.0f / (near.zw * 0.5f); precise float2 rim = abs(mid) * ih2;
        float e = saturate(asfloat(0x40a00001u) * (asfloat(0xbf4ccccdu) + max(saturate(rim.x), saturate(rim.y))));
        e = (e * e) * mad(-2.0f, e, 3.0f);
        float4 m1 = mad(e, b1 - n1, n1), m2 = mad(e, b2 - n2, n2);
        c1 = m1.xyz * m1.w; c2 = m2.xyz * m2.w;
    }
    if ((flags & 40u) == 40u) { c1 = view[115].xyz * c1; c2 = view[116].xyz * c2; }
    if (flags & 16u) { c1 = mad(view[112].w, view[112].xyz - c1, c1); c2 = mad(view[112].w, view[113].xyz - c2, c2); }
    precise float dn = inv * d; float s1 = saturate(dn), s2 = saturate(inv2 * mad(-0.5f, nearEnd, d));
    float3 amb = asfloat(ambient.Load3(72u + s132)), most = max(c2, c1);
    precise float3 lost = 1.0f - exp2(asfloat(0xc4b4563eu) * most), per = 1.0f / max(LITTLE, most);
    float kf = fres * s1, kd = (1.0f - fres) * s2;
    float3 L = mad(asfloat(0x3da2f983u), amb, diff);
    float3 body = float3((lost.x * c1.x) * L.x, (L.y * c1.y) * lost.y, (L.z * c1.z) * lost.z) * per;
    float dim = max(asfloat(0x3d4ccccdu), saturate(mad(d, view[161].x, view[161].y)));
    R = mad(mad(kd, body, kf * mirror) * T, dim, R);
    T = 0;
}

uint rgb9e5(float3 c)
{
    c = min(max(c, 0.0f), 65408.0f);
    uint e = 0x7f800000u & (125845504u + asuint(max(max(max(asfloat(0x37800000u), c.x), c.y), c.z)));
    float s = asfloat(e);
    return (asuint(s + c.z) << 18) | ((e << 4) + 268435456u) | (asuint(s + c.y) << 9) | (511u & asuint(s + c.x));
}

[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 lane : SV_GroupThreadID, uint index : SV_GroupIndex)
{
    uint shifts = user[2].x;
    uint tile = asuint(tiles.Load(min(group.x + user[1].w, 134217727u)).x);
    int2 corner = int2(tile >> 16, tile & 0xffffu);
    int2 px = corner * 8 + int2(lane.xy);
    float3 expo = asfloat(exposures.Load3((shifts & 3u) << 2));
    uint s128 = shifts & 12u;
    float nearEnd = asfloat(rays.Load(56u + s128));
    bool packed = (asuint(view[150].w) & 32u) != 0;
    uint slot = slots.Load(((user[1].y + 800u) >> 5) << 2) & 0x0fffffffu;   // has no register
    float grown = asfloat(ratio.Load((shifts >> 10) & 12u));

    int2 src = corner * 4 + int2(lane.xy) - 2;
    float4 cT = float4(0, 0, 0, 0), cR = float4(0, 0, 0, 1e30f); uint cW = 0; float2 cM = 0;
    float4 cAT = asfloat(0x7fc00000u); float3 cAR = 0;
    float d = fullDepth.Load(int3(px, 0)).x, z = alphaDepth.Load(int3(px, 0)).x;
    if (all(src >= 0) && all(float2(src) < view[28].zw)) {
        float2 dd = halfDepth.Load(int3(src, 0)).xy;
        float4 mv = motion.Load(int3(src, 0));
        uint go = uint(dd.x) & 3u; go ^= go >> 1;   // round the quad: 0,0 1,0 1,1 0,1
        cT = float4(halfT.Load(int3(src, 0)).xyz, asfloat(asuint(dd.y) | (go & 1u) << 31));
        precise float over = 1.0f / dd.y;
        cR = float4(expo.x * halfR.Load(int3(src, 0)).xyz, asfloat(asuint(over) | (go >> 1) << 31));
        cW = (f32tof16(max(mv.w, 0.0f)) << 16) | 1u; cM = mv.xy;
    }
    if (all(src >= 0) && all(float2(src) < view[28].zw)) {
        cAT = float4(halfAlphaT.Load(int3(src, 0)).xyz, halfAlphaDepth.Load(int3(src, 0)).x);
        precise float3 e = expo.x * halfAlphaR.Load(int3(src, 0)).xyz; cAR = e;
    }
    cellAT[index] = cAT; cellAR[index] = cAR;
    cellT[index] = cT; cellR[index] = cR; cellW[index] = cW; cellM[index] = cM;
    { float e = float(index); precise float b = 1.0f / mad(e, e, 1.0f), c = 1.0f / mad(e, 2.0f, 1.0f); parts[index] = float2(b, c); }
    GroupMemoryBarrierWithGroupSync();

    bool odd = (uint(view[24].x) & 1u) != 0;
    int2 bit = int2(lane.xy) & 1;
    int own = int((lane.y >> 1) + 2u) * 8 + int((lane.x >> 1) + 2u);
    float2 half2 = float2(bit);
    float k = view[79].z;
    bool isFar = nearEnd < d, mine = bit.x == int(asuint(cellT[own].w) >> 31) && bit.y == int(asuint(cellR[own].w) >> 31);
    float farFrom = isFar ? nearEnd : asfloat(0x7f800000u);
    Sums s = (Sums)0; uint key = 0;
    [branch] if (odd) { TAP(-2, -2) TAP(0, -2) TAP(2, -2) TAP(-1, -1) TAP(0, -1) TAP(1, -1) TAP(-2, 0) TAP(-1, 0) TAP(0, 0) TAP(1, 0) TAP(2, 0) TAP(-1, 1) TAP(0, 1) TAP(1, 1) TAP(-2, 2) TAP(0, 2) TAP(2, 2) }
    else { TAP(-1, -2) TAP(1, -2) TAP(-2, -1) TAP(-1, -1) TAP(0, -1) TAP(1, -1) TAP(2, -1) TAP(-1, 0) TAP(0, 0) TAP(1, 0) TAP(-2, 1) TAP(-1, 1) TAP(0, 1) TAP(1, 1) TAP(2, 1) TAP(-1, 2) TAP(1, 2) }
    // The strongest motion around is the same for the four pixels of a cell: each looks at a quarter of the places.
    {
        uint q = uint(bit.y * 2 + bit.x), row = odd ? 1 : 0;
        [unroll] for (uint i = 0; i < 4; i++) key = max(key, pull(own, taps[row][q + i * 4], q + i * 4));
        if (q == 0) key = max(key, pull(own, taps[row][16], 16));
        key = max(key, QuadReadAcrossX(key)); key = max(key, QuadReadAcrossY(key));
    }
    int count = 17;
    [branch] if (isFar && !mine && !(0.0f < s.g)) {
        [branch] if (odd) { TAP(-1, -2) TAP(1, -2) TAP(-2, -1) TAP(2, -1) TAP(-2, 1) TAP(2, 1) TAP(-1, 2) TAP(1, 2) }
        else { TAP(-2, -2) TAP(0, -2) TAP(2, -2) TAP(-2, 0) TAP(2, 0) TAP(-2, 2) TAP(0, 2) TAP(2, 2) }
        [loop] for (uint i = 17; i < 25; i++) key = max(key, pull(own, taps[odd ? 1 : 0][i], i));
        count = 25;
    }
    precise float3 R, T;
    [branch] if (0.0f < s.g && !mine) {
        precise float r = 1.0f / s.g; precise float3 a = s.gr * r, b = s.gt * r;
        R = a; T = b;
    } else {
        // The best single one.
        float top = 0.0f; R = 0; T = 0; int best = -1;
        float away = abs(abs(cellT[own].w) - d);
        if (mine && away < 0.9f) best = own;
        else [loop] for (int i = 0; i < count; i++) {
            int o = taps[odd ? 1 : 0][i], c = own + o; float pd = abs(cellT[c].w); uint w = (asuint(cellT[c].w) >> 31) | (asuint(cellR[c].w) >> 31) << 1;
            int oy = (o + 20) >> 3; oy -= 2; int ox = o - oy * 8;
            float ex = float(bit.x - 2 * ox - int(w & 1u)), ey = float(bit.y - 2 * oy - int((w >> 1) & 1u)), r2 = mad(ey, ey, ex * ex);
            precise float b = 1.0f / mad(r2, r2, 1.0f), e = 1.0f / (1.0f + abs(pd - d)); precise float score = b * e;
            if ((cellW[c] & 1u) != 0 && score > top) { top = score; best = c; }
        }
        if (best >= 0) { R = cellR[best].xyz; T = cellT[best].xyz; }
    }

    // The see-through: the nine cells around, by distance and depth, and the span of those that lie as deep.
    precise float3 AR = 0, AT = 0; float3 loR = asfloat(0x7f7fffffu), hiR = 0, loT = asfloat(0x7f7fffffu), hiT = 0; bool anyA;
    {
        z = isnan(z) ? 10000.0f : z;
        precise float3 sR = 0, sT = 0; precise float sum = 0; float top = 0;
        [unroll] for (int x = -1; x <= 1; x++) [unroll] for (int y = -1; y <= 1; y++) {
            int c = own + y * 8 + x; float4 t4 = cellAT[c]; float pd = t4.w;
            if (!isnan(pd)) {
                float3 r3 = cellAR[c], t3 = t4.xyz;
                precise float off = abs(pd - z), ip = 1.0f / pd; precise float rel = off * ip; rel = off == 0.0f ? 0.0f : rel;
                precise float w1 = 1.0f + sqrt(float(x * x + y * y)), w2 = w1 * w1; precise float w = 1.0f / (w2 * w2);
                precise float use = saturate(mad(-k, rel, 1.0f)) * w;
                precise float twice = 1.0f - mad(off, ip, rel);
                if (0.0f < twice) { loR = min(loR, r3); hiR = max(hiR, r3); loT = min(loT, t3); hiT = max(hiT, t3); }
                precise float io = 1.0f / (1.0f + off); precise float score = w * io;
                if (score > top) { top = score; AR = r3; AT = t3; }
                sR = mad(use, r3, sR); sT = mad(use, t3, sT); sum = use + sum;
            }
        }
        anyA = 0.0f < sum;
        if (anyA && !mine) { precise float r = 1.0f / sum; precise float3 a = sR * r, b = sT * r; AR = select(sR == 0.0f, 0.0f, a); AT = select(sT == 0.0f, 0.0f, b); }
    }

    // Where this was a frame ago: the strongest motion around.
    float2 move = (key >> 16) != 0 ? cellM[key & 63u] : 0.0f;
    precise float2 p0 = view[27].xy * (0.5f + float2(px)); precise float2 p = move + p0;
    bool past = 1.0f > p.x && 1.0f > p.y && 0.0f < p.x && 0.0f < p.y && 0.0f < s.n && !(view[29].w <= 0.0f);
    Axis ax = axis(view[27].z, p.x), ay = axis(view[27].w, p.y);
    float tol = view[79].w;
    precise float counted = 0.0f, whole = 0.0f; precise float3 hT = 0, hR = 0;
    float2 mid = float2(ax.part, ay.part);
    bool held = all(ax.at == ax.base + float3(-1, 0, 2)) && all(ay.at == ay.base + float3(-1, 0, 2));
    [branch] if (past && held) {
        int2 b = int2(ax.base, ay.base), last = int2(view[27].zw) - 1;
        precise float2 inv = 1.0f / view[27].zw;
        float2 lo = float2(ax.base, ay.base) * inv, hi = (float2(ax.base, ay.base) + 2.0f) * inv;
        float2 qa = lo, qb = float2(hi.x, lo.y), qc = float2(lo.x, hi.y), qd = hi;
#define FOUR(n, uv) float4 n##z = oldDepth.GatherRed(pointClamp, uv), n##r = oldT.GatherRed(pointClamp, uv), n##g = oldT.GatherGreen(pointClamp, uv), n##b = oldT.GatherBlue(pointClamp, uv); \
        bool4 n##d = n##r < asfloat(0x3d4ccccdu) & n##g < asfloat(0x3d4ccccdu) & n##b < asfloat(0x3d4ccccdu);
#define ONE(name, q, k) float3 T##name = float3(q##r.k, q##g.k, q##b.k); float m##name = belongs(q##z.k, q##d.k, d, tol, isFar, nearEnd);
#define OLD(x, y) oldR.Load(int3(clamp(b + int2(x, y), 0, last), 0)).xyz
        FOUR(qa, qa) FOUR(qb, qb) FOUR(qc, qc) FOUR(qd, qd)
        float4 al = oldT.GatherAlpha(pointClamp, (float2(ax.base, ay.base) + 1.0f) * inv);
        ONE(l0, qa, x) ONE(00, qa, y) ONE(0t, qa, z) ONE(10, qb, x) ONE(r0, qb, y) ONE(1t, qb, w)
        ONE(0b, qc, y) ONE(01, qc, z) ONE(l1, qc, w) ONE(1b, qd, x) ONE(r1, qd, z) ONE(11, qd, w)
        float4 m4 = float4(m11, m01, m10, m00), n;
        if (0.0f < share(mid, m4, n)) {
            counted = mad(3.0f, mad(al.z, n.z, mad(al.w, n.w, mad(al.x, n.y, al.y * n.x))), 1.0f);
            float3 R00 = OLD(0, 0), R10 = OLD(1, 0), R01 = OLD(0, 1), R11 = OLD(1, 1), R0t = OLD(0, -1), R1t = OLD(1, -1), Rl0 = OLD(-1, 0), Rl1 = OLD(-1, 1),
                   Rr0 = OLD(2, 0), Rr1 = OLD(2, 1), R0b = OLD(0, 2), R1b = OLD(1, 2);
            precise float w;
            w = ax.w12 * ay.w0 * share(float2(ax.f.y, ay.f.x), float4(m10, m00, m1t, m0t), n);
            hT = w * blend(n, T10, T00, T1t, T0t); hR = w * blend(n, R10, R00, R1t, R0t); whole = w;
            w = ay.w12 * ax.w0 * share(float2(ax.f.x, ay.f.y), float4(m01, ml1, m00, ml0), n);
            hT = mad(w, blend(n, T01, Tl1, T00, Tl0), hT); hR = mad(w, blend(n, R01, Rl1, R00, Rl0), hR); whole = w + whole;
            w = ay.w12 * ax.w12 * share(float2(ax.f.y, ay.f.y), m4, n);
            hT = mad(w, blend(n, T11, T01, T10, T00), hT); hR = mad(w, blend(n, R11, R01, R10, R00), hR); whole = whole + w;
            float3 Ts0 = 0, Ts1 = 0, Rs0 = 0, Rs1 = 0; float ms0 = 0, ms1 = 0;
            [branch] if (ax.f.z > 0.0f) {
                float2 qe = (float2(ax.base, ay.base) + float2(3, 1)) * inv; FOUR(qe, qe) ONE(e0, qe, z) ONE(e1, qe, y)
                Ts0 = Te0; Ts1 = Te1; ms0 = me0; ms1 = me1; Rs0 = OLD(3, 0); Rs1 = OLD(3, 1);
            }
            w = ay.w12 * ax.w3 * share(float2(ax.f.z, ay.f.y), float4(ms1, mr1, ms0, mr0), n);
            hT = mad(w, blend(n, Ts1, Tr1, Ts0, Tr0), hT); hR = mad(w, blend(n, Rs1, Rr1, Rs0, Rr0), hR); whole = whole + w;
            Ts0 = 0; Ts1 = 0; Rs0 = 0; Rs1 = 0; ms0 = 0; ms1 = 0;
            [branch] if (ay.f.z > 0.0f) {
                float2 qe = (float2(ax.base, ay.base) + float2(1, 3)) * inv; FOUR(qe, qe) ONE(e0, qe, x) ONE(e1, qe, y)
                Ts0 = Te0; Ts1 = Te1; ms0 = me0; ms1 = me1; Rs0 = OLD(0, 3); Rs1 = OLD(1, 3);
            }
            w = ax.w12 * ay.w3 * share(float2(ax.f.y, ay.f.z), float4(ms1, ms0, m1b, m0b), n);
            hT = mad(w, blend(n, Ts1, Ts0, T1b, T0b), hT); hR = mad(w, blend(n, Rs1, Rs0, R1b, R0b), hR); whole = whole + w;
        }
        past = false;
    }
    [branch] if (past) {
        // The motion differs too much within the tile: this pixel fetches its own.
        precise float2 inv = 1.0f / view[27].zw;
        [loop] for (int i = 0; i < 6; i++) {
            float2 at, f; precise float w = 0;
            if (i == 0) { at = float2(ax.base, ay.base); f = mid; }
            else if (i == 1) { at = float2(ax.at.y, ay.at.x); f = float2(ax.f.y, ay.f.x); w = ax.w12 * ay.w0; }
            else if (i == 2) { at = float2(ax.at.x, ay.at.y); f = float2(ax.f.x, ay.f.y); w = ay.w12 * ax.w0; }
            else if (i == 3) { at = float2(ax.at.y, ay.at.y); f = float2(ax.f.y, ay.f.y); w = ay.w12 * ax.w12; }
            else if (i == 4) { at = float2(ax.at.z, ay.at.y); f = float2(ax.f.z, ay.f.y); w = ay.w12 * ax.w3; }
            else { at = float2(ax.at.y, ay.at.z); f = float2(ax.f.y, ay.f.z); w = ax.w12 * ay.w3; }
            float2 uv = (1.0f + at) * inv; float4 n, m;
            float4 z = oldDepth.GatherRed(pointClamp, uv).yxzw, r = oldT.GatherRed(pointClamp, uv).yxzw, g = oldT.GatherGreen(pointClamp, uv).yxzw, b = oldT.GatherBlue(pointClamp, uv).yxzw;
            [unroll] for (int j = 0; j < 4; j++) m[j] = belongs(z[j], r[j] < asfloat(0x3d4ccccdu) && g[j] < asfloat(0x3d4ccccdu) && b[j] < asfloat(0x3d4ccccdu), d, tol, isFar, nearEnd);
            float ok = share(f, m, n);
            if (i == 0) {
                if (!(0.0f < ok)) break;
                float4 a = oldT.GatherAlpha(pointClamp, uv).yxzw;
                counted = mad(3.0f, mad(a.z, n.z, mad(a.w, n.w, mad(a.y, n.y, a.x * n.x))), 1.0f);
            } else {
                w = w * ok;
                hT = mad(w, blend(n, float3(r.x, g.x, b.x), float3(r.y, g.y, b.y), float3(r.z, g.z, b.z), float3(r.w, g.w, b.w)), hT); whole = whole + w;
                r = oldR.GatherRed(pointClamp, uv).yxzw; g = oldR.GatherGreen(pointClamp, uv).yxzw; b = oldR.GatherBlue(pointClamp, uv).yxzw;
                hR = mad(w, blend(n, float3(r.x, g.x, b.x), float3(r.y, g.y, b.y), float3(r.z, g.z, b.z), float3(r.w, g.w, b.w)), hR);
            }
        }
    }

    float kept = 0.0f;
    [branch] if (0.0f < counted) {
        if (abs(whole) > 0.0f) { precise float r = 1.0f / whole; precise float3 a = hR * r, b = hT * r; hR = a; hT = b; }
        precise float E1 = grown;
        hR = E1 * max(0.0f, hR); hT = max(0.0f, hT);
        precise float r = 1.0f / s.n;
        precise float3 mR = r * s.r, mT = r * s.t; precise float3 qR = -0.0f - mR * mR, qT = -0.0f - mT * mT;
        precise float3 dR = sqrt(abs(mad(r, s.rr, qR))), dT = sqrt(abs(mad(r, s.tt, qT)));
        precise float3 eR = -0.0f - (dR + dR), eT = -0.0f - (dT + dT);
        precise float3 lR = mad(r, s.r, eR), lT = mad(r, s.t, eT), uR = mad(2.0f, dR, mR), uT = mad(2.0f, dT, mT);
        precise float3 kR = max(min(hR, lR), min(max(hR, lR), uR)), kT = max(min(hT, lT), min(max(hT, lT), uT));
        precise float lumH = mad(asfloat(0x3d93a92au), hR.z, mad(asfloat(0x3e59999au), hR.x, asfloat(0x3f372474u) * hR.y));
        precise float lumK = mad(asfloat(0x3d93a92au), kR.z, mad(asfloat(0x3e59999au), kR.x, asfloat(0x3f372474u) * kR.y));
        precise float spread = mad(asfloat(0x3e13a92au), dR.z, mad(asfloat(0x3ed9999au), dR.x, asfloat(0x3fb72474u) * dR.y));
        precise float over = abs(lumH - lumK) - spread;
        precise float is = 1.0f / spread; precise float ov = is * over;
        float jump = over == 0.0f ? 0.0f : saturate(ov);
        int n = min(4, int(ceil(counted)) + (mine ? 1 : 0));
        precise float in1 = 1.0f / float(n); precise float take = 1.0f - in1;
        precise float al = mine ? take : 1.0f;
        al = mad(jump, asfloat(0x3e4ccccdu) - al, al);
        R = mad(kR - R, al, R); T = mad(kT - T, al, T);
        kept = asfloat(0x3eaaaaabu) * float(n - 1);
        [branch] if (anyA) {
            float2 a0 = float2(ax.uv.y, ay.uv.x), a1 = float2(ax.uv.x, ay.uv.y), a2 = float2(ax.uv.y, ay.uv.y), a3 = float2(ax.uv.z, ay.uv.y), a4 = float2(ax.uv.y, ay.uv.z);
            precise float w0 = ax.w12 * ay.w0, w1 = ay.w12 * ax.w0, w2 = ay.w12 * ax.w12, w3 = ay.w12 * ax.w3, w4 = ax.w12 * ay.w3;
            precise float norm = 1.0f / ((mad(ax.w12, ay.w3 + ay.w0, w1) + w2) + w3);
#define PAST(tex, uv) tex.SampleLevel(linearClamp3, uv, 0.0f).xyz
            float3 r0 = PAST(oldAlphaR, a0), t0 = PAST(oldAlphaT, a0), r1 = PAST(oldAlphaR, a1), t1 = PAST(oldAlphaT, a1), r2 = PAST(oldAlphaR, a2), t2 = PAST(oldAlphaT, a2),
                   r3 = PAST(oldAlphaR, a3), t3 = PAST(oldAlphaT, a3), r4 = PAST(oldAlphaR, a4), t4 = PAST(oldAlphaT, a4);
            precise float3 pR = mad(r4, w4, mad(r3, w3, mad(r2, w2, mad(r1, w1, r0 * w0)))), pT = mad(t4, w4, mad(t3, w3, mad(t2, w2, mad(t1, w1, t0 * w0))));
            precise float3 qR2 = pR * norm, qT2 = pT * norm;
            pR = E1 * max(0.0f, select(pR == 0.0f, 0.0f, qR2)); pT = max(0.0f, select(pT == 0.0f, 0.0f, qT2));
            precise float3 cR3 = max(min(pR, loR), min(max(pR, loR), hiR)), cT3 = max(min(pT, loT), min(max(pT, loT), hiT));
            AR = mad(cR3 - AR, al, AR); AT = mad(cT3 - AT, al, AT);
        }
    }

    float3 Rs = R, Ts = T;
    [branch] if (isFar && any(0.0f < T)) {
        float4 r1 = asfloat(rays.Load4(16u + s128)), r2 = asfloat(rays.Load4(32u + s128)); float3 r3 = asfloat(rays.Load3(48u + s128));
        float ny = mad(view[27].y * (0.5f + float(px.y)), -2.0f, 1.0f), nx = mad(view[27].x * (0.5f + float(px.x)), 2.0f, -1.0f);
        float3 ray = float3(mad(r1.x, nx, mad(ny, r1.y, r1.z)), mad(r1.w, nx, mad(ny, r2.x, r2.y)), mad(r2.z, nx, mad(ny, r2.w, r3.x)));
        float il = rsqrt(max(mad(ray.z, ray.z, mad(ray.x, ray.x, ray.y * ray.y)), asfloat(0x800000u)));
        [branch] if (d == view[145].w + view[145].w) sky(uint2(px), il * ray, shifts, Rs, Ts);
        else ground(ray, il * ray, d, nearEnd, shifts, expo.z, Rs, Ts);
    }

    R = expo.y * R; Rs = expo.y * Rs; AR = expo.y * AR;
    RWTexture2D<float4> outTSky = ResourceDescriptorHeap[slot];
    [branch] if (packed) { outRPacked[px] = asfloat(rgb9e5(R)); outRSkyPacked[px] = asfloat(rgb9e5(Rs)); outAlphaRPacked[px] = asfloat(rgb9e5(AR)); }
    else { outR[px] = float4(R, 0.0f); outRSky[px] = float4(Rs, 0.0f); outAlphaR[px] = float4(AR, 0.0f); }
    outT[px] = float4(T, kept); outTSky[px] = float4(Ts, kept); outAlphaT[px] = float4(AT, 0.0f);
}
