// fd8393c7f4e0e3da, CS_RayPrePass_Opaque: for each pixel of the tiles on the list, the reflection ray's half vector (visible normals of GGX, up to four
// tries), its pdf, the pixel's depth, whether a ray goes out at all, and the counts of rays for each part of the screen.
// Written by hand from the console program's listing. Names after Tequila's sister program 7168dd781ca7efb9 (CS_RayPrePass_Opaque_SSR), GPL-3.0.
// What the console does over 64 lanes with shared memory and barriers needs no exchange here: two waves of 32, one sum each.
// `precise`, mad and times() stand where the rounding decides whether a pixel gets a ray: do not tidy them up.
cbuffer UserData : register(b0) { uint4 ud[3]; }
cbuffer C128 : register(b128, space1) { uint4 cbPass[4096]; }
cbuffer C129 : register(b129, space1) { uint4 cbWorld[4096]; }
cbuffer C130 : register(b130, space1) { uint4 cbCamera[4096]; }
cbuffer C131 : register(b131, space1) { uint4 cbDecal[4096]; }
ByteAddressBuffer view : register(t128, space1);
ByteAddressBuffer scene : register(t129, space1);
ByteAddressBuffer frames : register(t0, space2);
Texture2D<float4> deviceDepth : register(t1, space2);
Texture2D<float4> signedDepth : register(t2, space2);
Buffer<float4> samples : register(t3, space2);
Texture2D<float4> waterFar : register(t4, space2);
Texture2D<float4> waterNear : register(t5, space2);
Buffer<float4> surfaceBits : register(t6, space2);
Texture2D<float4> detailNormal : register(t7, space2);
Texture2D<uint4> surfaceClass : register(t8, space2);
Texture2D<uint4> waterMask : register(t9, space2);
Texture2D<float4> gMaterial : register(t10, space2);
Texture2D<float4> gDetailUv : register(t11, space2);
Texture2D<float4> gCoat : register(t12, space2);
Texture2D<float4> gFlags : register(t13, space2);
Texture2D<uint4> countMask : register(t14, space2);
Texture2D<float4> gNormal : register(t15, space2);
Texture2D<float4> gExtra : register(t16, space2);
Buffer<float4> tiles : register(t17, space2);
Texture2D<uint4> stencil : register(t18, space2);
Texture2D<float4> rayNormal : register(t19, space2);
RWByteAddressBuffer tileCounters : register(u0, space2);
RWByteAddressBuffer missCounter : register(u1, space2);
RWBuffer<float4> missDistance : register(u2, space2);
RWTexture2D<float4> outQueue : register(u3, space2);
RWTexture2D<float4> outRay : register(u4, space2);
RWTexture2D<float4> outMiss : register(u5, space2);
RWTexture2D<float4> outDepth : register(u6, space2);
RWTexture2D<float4> outPdf : register(u7, space2);
SamplerState wrapLinear : register(s0);

// A product the compilers leave as it stands (the console's own, not to be merged with what is around it).
float  times(float a, float b)  { return mad(a, b, -0.0); }
float3 times(float3 a, float b) { return mad(a, b, -0.0); }
float inverse(float x) { return 1.0 / x; }
float over(float a, float x) { return times(a, 1.0 / x); }
float overExact(float a, float x) { precise float r = a * (1.0 / x); return r; }

static const float TINY = 1.17549435e-38;

// 24 bits of three bytes: two numbers of 12 bits, an octahedron. z is what is left.
float3 octPlane(float x, float y)
{
    float z = 1.0 - (abs(x) + abs(y));
    float t = saturate(-z);
    return float3(x + (0.0 <= x ? -t : t), y + (0.0 <= y ? -t : t), z);
}
float3 oct24(float3 bytes)
{
    uint3 b = uint3(255.0 * bytes);
    uint lo = (b.y << 8) | b.x;
    uint hi = ((b.z << 16) | lo) >> 12;
    const float k = asfloat(0x3a000801);
    return octPlane(mad(float(lo & 4095), k, -1.0), mad(float(hi & 4095), k, -1.0));
}
// The console's order: x*x + (y*y), then z.
float len2(float3 v) { return mad(v.z, v.z, mad(v.x, v.x, v.y * v.y)); }
float dotYXZ(float3 a, float3 b) { return mad(a.z, b.z, mad(a.x, b.x, a.y * b.y)); }

uint materialFlags(uint id)
{
    static const uint table[32] = { 0, 1, 4, 2, 64, 16, 128, 8, 4096, 512, 16384, 32768, 98304, 5, 32769, 98305,
                                    3, 4097, 12, 44, 10, 1058, 1570, 576, 32832, 33280, 135168, 135184, 262144, 8224, 0, 0 };
    return table[id];
}

// The normal the surface is lit with (base, coat, decal frame, detail), asked only where the ray's side
// depends on it.
float3 shadingNormal(uint2 p, float viewWidth, uint surface)
{
    uint id = uint(255.0 * gMaterial.Load(int3(p, 0)).w) & 31;
    float3 base = oct24(gNormal.Load(int3(p, 0)).yzw);
    base = times(base, rsqrt(max(len2(base), TINY)));
    if (id == 6) {
        if ((surface & 7) == 5) return base;
        float2 zw = gExtra.Load(int3(p, 0)).zw;
        float3 o = octPlane(zw.x * 2.0 + -1.0, mad(zw.y, 2.0, -1.0));
        return times(o, rsqrt(len2(o)));
    }
    if (id != 21 && id != 22 && id != 29) return base;

    uint bitIndex = uint(mad(viewWidth, float(p.y), id == 29 ? float(p.x) : float(p.x)));
    uint bit = asuint(surfaceBits.Load(min(bitIndex >> 5, 134217727u)).x) & (1u << (bitIndex & 31));
    float4 coatTexel = gCoat.Load(int3(p, 0));
    float3 coat = oct24(coatTexel.xyz);
    coat = times(coat, rsqrt(len2(coat)));
    float k = 1.0 - coatTexel.w;
    bool flag = ((uint(255.0 * gFlags.Load(int3(p, 0)).x) >> 6) & 1) != 0;
    float3 from, to;
    if (id == 29) {
        if (bit == 0 || !flag) return base;
        to = (coat - base) * k + base;
        to = times(to, rsqrt(len2(to)));
        from = base;
    } else {
        float4 extra = gExtra.Load(int3(p, 0));
        uint e = uint(255.0 * extra.y);
        uint frame = ((e << 8) & 1792) | uint(255.0 * extra.x);
        float amount = (e & 8) == 0 ? extra.z : 0.0;
        float3 T = float3(1, 0, 0), B = float3(0, 1, 0), N = 0;
        float3 bumped = base;
        float4 uv = gDetailUv.Load(int3(p, 0));
        if (frame != 2047) {
            uint at = (frame << 5) + ((ud[2].w >> 28) & 12);
            float3 a = asfloat(frames.Load3(at));
            N = asfloat(frames.Load3(at + 12));
            float d = mad(a.z, N.z, mad(a.x, N.x, a.y * N.y));
            T = mad(-N, d, a);
            T = times(T, rsqrt(max(len2(T), TINY)));
            float bx = mad(a.y, N.z, -(a.z * N.y));
            float by = mad(a.z, N.x, -(a.x * N.z));
            float bz = mad(a.x, N.y, -(a.y * N.x));
            B = float3(bx, by, bz);
            B = times(B, rsqrt(len2(B)));
            if (extra.z < 1.0) {
                float2 scale = asfloat(cbDecal[3].zw);
                float2 s = detailNormal.SampleLevel(wrapLinear, scale.y * uv.yz, 0).xy;
                float2 w = scale.x * mad(s, 2.0, -1.0);
                float3 add = mad(T, w.x, B * w.y);
                bumped = mad(1.0 - extra.z, add, base);
                bumped = times(bumped, rsqrt(max(len2(bumped), TINY)));
            }
        }
        to = mad(k, coat - bumped, bumped);
        to = times(to, rsqrt(len2(to)));
        from = base;
        if (frame != 2047 && 0.0196078438 < amount) {
            float2 g = mad(uv.yz, 2.0, -1.0);
            float3 dir = mad(g.x, T, g.y * B);
            float reach = saturate(sqrt(mad(g.x, g.x, g.y * g.y)) * asfloat(cbDecal[5].x));
            float bend = asfloat(cbDecal[5].y);
            float3 e0 = mad(bend, times(dir, -rsqrt(len2(dir))) - N, N);
            float3 q = (N - e0) * exp2(asfloat(cbDecal[5].z) * log2(reach)) + e0;
            q = times(q, rsqrt(max(len2(q), TINY))) - base;
            from = mad(amount, q, base);
            from = times(from, rsqrt(len2(from)));
        }
        if (!flag) return from;
    }
    float3 n = mad(to - from, k, from);
    return times(n, rsqrt(len2(n)));
}

float depthAt(int2 q, int2 last, bool fromSigned)
{
    q = min(max(q, 0), last);
    return fromSigned ? abs(signedDepth.Load(int3(q, 0)).x) : deviceDepth.Load(int3(q, 0)).x;
}

[WaveSize(32)]
[numthreads(8, 8, 1)]
void main(uint3 group : SV_GroupID, uint3 local : SV_GroupThreadID)
{
    float2 size = asfloat(cbPass[0].xy);
    float2 full = asfloat(cbPass[3].xy);
    uint shifts = ud[2].w;
    uint g = group.x + ud[2].z;
    uint shiftView = (shifts << 2) & 12, shiftScene = shifts & 12;
    float4 m8 = asfloat(view.Load4(8 + shiftView));
    float4 m24 = asfloat(view.Load4(24 + shiftView));
    float3 m40 = asfloat(view.Load3(40 + shiftView));
    float4 viewSize = asfloat(view.Load4(68 + shiftView));
    uint2 maskSize = scene.Load2(900 + shiftScene);
    bool single = size.x < full.x;
    uint word = asuint(tiles[min(single ? g : g >> 2, 134217727u)].x);
    uint2 origin = uint2(word & 65535, word >> 16);
    if (!single) origin += uint2(g & 1, (g >> 1) & 1) * 8;
    uint2 px = origin + local.xy;
    bool inside = size.x > float(px.x) && size.y > float(px.y);
    uint2 p = px;
    uint jitterBits = 0;
    if (size.x != full.x) {
        const uint m = 1664525u, a0 = 1013904223u;
        p *= uint2(round(asfloat(cbPass[0].zw) * full));
        uint a = p.y * m + a0;
        uint b = (a + p.x) * m + a0;
        uint c = b * m + a;
        c ^= c >> 16;
        uint x = (b ^ (b >> 16)) + c * m;
        uint y = x * m + c;
        p += (uint2(x ^ (x >> 16), y ^ (y >> 16)) + cbPass[32].xy) & 1u;
        jitterBits = ((p.x - px.x * 2) + (p.y - px.y * 2) * 2) << 24;
    }

    uint rays = 0;
    bool miss = false;
    uint st = stencil.Load(int3(p, 0)).y;
    uint3 frameWord = cbPass[24].xyz;
    bool fromSigned = frameWord.z != 0;
    float4 nr = rayNormal.Load(int3(p, 0));
    float depth = fromSigned ? abs(signedDepth.Load(int3(p, 0)).x) : deviceDepth.Load(int3(p, 0)).x;
    uint surface = surfaceClass.Load(int3(p, 0)).y;
    uint2 maskAt = uint2(min(p.x, maskSize.x - 1), min(p.y >> 4, maskSize.y - 1));
    bool underWater = (waterMask.Load(int3(maskAt, 0)).x & (1u << (p.y & 15))) != 0;
    [branch] if (inside && (st == 0 || (st & 4) != 0)) {
        outRay[px] = asfloat(0xffffffffu);
        outQueue[px] = asfloat(65535u);
    }
    else if (inside) {

        float3 N = oct24(nr.xyz);
        N = times(N, rsqrt(max(len2(N), TINY)));
        float a = nr.w;
        float a2 = a * a;
        float alpha = max(0.00100000005, a2);
        bool rough = !(alpha <= 0.00100000005);

        float2 at = 0.5 + float2(p);
        float nx = mad(viewSize.z * at.x, 2.0, -1.0);
        float ny = mad(viewSize.w * at.y, -2.0, 1.0);
        float dz = m40.z + mad(m40.x, nx, m40.y * ny);
        float nearPlus = m8.y + 1.0;
        float overZ = overExact(m8.x, nearPlus - depth);
        float linearZ = m8.x == 0.0 ? 0.0 : overZ;

        float3 H = N;
        bool rejected = false;
        float pdf = asfloat(cbPass[30].w);
        [branch] if (rough) {
            // The way from the camera, and the normal's frame.
            float dx = m24.x + mad(m8.z, nx, m8.w * ny);
            float dy = m24.w + mad(m24.y, nx, m24.z * ny);
            float3 d = float3(dx, dy, dz);
            d = times(d, rsqrt(len2(d)));
            float s = 0.0 <= N.z ? 1.0 : -1.0;
            precise float q = 1.0 / (N.z + s);
            float xs = N.x * s;
            float yq = times(N.y, q);
            float xy = N.x * yq;
            float3 T1 = float3(times(q, N.x * xs) + -1.0, s * xy, xs);
            float3 T2 = float3(xy, mad(N.y, yq, -s), N.y);
            float vx = mad(-d.z, T1.z, mad(-d.y, T1.y, -d.x * T1.x));
            float vy = mad(-d.z, T2.z, mad(-d.y, T2.y, -d.x * T2.x));
            float vz = mad(-d.z, N.z, mad(-d.y, N.y, -d.x * N.x));

            // Visible normals of GGX, the cap that is bounded.
            float al = saturate(alpha);
            float al2 = al * al;
            float s1 = 1.0 + sqrt(mad(vx, vx, vy * vy));
            float s2 = s1 * s1;
            float s3 = mad(-al2, s2, s2);
            float ax = alpha * vx, ay = alpha * vy;
            float axy = mad(ax, ax, ay * ay);
            float vz2 = vz * vz;
            float rs = rsqrt(vz2 + axy);
            float3 Vh = times(float3(ax, ay, vz), rs);
            float kk = overExact(s3, mad(vz, vz * al2, s2));
            float slope = mad(-Vh.z, kk, -1.0);
            float reachU = 1.0 - asfloat(cbPass[31].x);
            int2 cycles = asint(cbPass[8].xy);
            float c0 = float(cycles.x);
            uint cycle = uint(int(mad(saturate(8.0 * a), float(cycles.y) - c0, c0)));
            uint phase = frameWord.x % cycle;
            uint cell = ((p.y & 127) << 7) | (p.x & 127);

            float3 Ht = 0, Ng;
            // The surface's own side, of the depths around: the neighbour whose line meets this depth better.
            int2 last = int2(viewSize.xy + -1.0);
            int2 c = int2(p);
            float l2 = depthAt(c + int2(-2, 0), last, fromSigned), l1 = depthAt(c + int2(-1, 0), last, fromSigned);
            float r1 = depthAt(c + int2(1, 0), last, fromSigned), r2 = depthAt(c + int2(2, 0), last, fromSigned);
            float t2 = depthAt(c + int2(0, -2), last, fromSigned), t1 = depthAt(c + int2(0, -1), last, fromSigned);
            float b1 = depthAt(c + int2(0, 1), last, fromSigned), b2 = depthAt(c + int2(0, 2), last, fromSigned);
            float fl = overExact(l2 * l1, mad(l2, 2.0, -l1)) + -depth;
            float fr = overExact(r1 * r2, mad(r2, 2.0, -r1)) + -depth;
            float ft = overExact(t2 * t1, mad(t2, 2.0, -t1)) + -depth;
            float fb = overExact(b1 * b2, mad(b2, 2.0, -b1)) + -depth;
            bool useL = abs(fl) < abs(fr), useT = abs(ft) < abs(fb);
            float3 row = float3(m8.w * ny, m24.z * ny, m40.y * ny);
            float3 col = float3(m8.z * nx, m24.y * nx, m40.x * nx);
            float3 plus = float3(m24.x, m24.w, m40.z);
            float3 P = (plus + (col + row)) * overZ;
            float hxn = mad(viewSize.z * (0.5 + float(useL ? c.x - 1 : c.x + 1)), 2.0, -1.0);
            float hw = overExact(m8.x, nearPlus - (useL ? l1 : r1));
            float3 h = plus + mad(float3(m8.z, m24.y, m40.x), hxn, row);
            h = useL ? mad(-h, hw, P) : mad(h, hw, -P);
            float vyn = mad(viewSize.w * (0.5 + float(useT ? c.y - 1 : c.y + 1)), -2.0, 1.0);
            float vw = overExact(m8.x, nearPlus - (useT ? t1 : b1));
            float3 v = plus + mad(float3(m8.w, m24.z, m40.y), vyn, col);
            v = useT ? mad(-v, vw, P) : mad(v, vw, -P);
            float3 n = float3(mad(h.y, v.z, -(h.z * v.y)), mad(h.z, v.x, -(h.x * v.z)), mad(h.x, v.y, -(h.y * v.x)));
            precise float3 side = n * rsqrt(max(len2(n), TINY));
            side = side * -rsqrt(mad(side.z, side.z, mad(side.y, side.y, side.x * side.x)));
            Ng = side;
            bool sure = false; // whether it is known that Ng counts
            [loop] for (uint k = 0; k < 4; ++k) {
                uint bits = asuint(samples[(((phase - k) << 14) & 114688) | cell].x);
                float u2 = 3.906250e-03 * (0.5 + float((bits >> 8) & 255));
                float u1 = 3.906250e-03 * (0.5 + float(bits & 255));
                float cz = mad(u1 * reachU, slope, 1.0);
                float turn = 0.159154937 * (6.28318548 * u2);
                float angle = (turn - round(turn)) * 6.28318548;
                float sz = sqrt(saturate(mad(-cz, cz, 1.0)));
                float hz = max(0.0, Vh.z + cz);
                float hy = alpha * mad(sz, sin(angle), Vh.y);
                float hx = alpha * mad(sz, cos(angle), Vh.x);
                Ht = float3(hx, hy, hz);
                Ht = times(Ht, rsqrt(max(mad(hz, hz, mad(hx, hx, hy * hy)), TINY)));
                H = mad(Ht.z, N, mad(Ht.y, T2, T1 * Ht.x));
                float t = mad(d.z, H.z, mad(d.x, H.x, d.y * H.y));
                t = t + t;
                float3 R = mad(-H, t, d);
                rejected = true;
                if (!(dotYXZ(N, R) < 0.0)) {
                    rejected = dotYXZ(Ng, R) < 0.0;
                    [branch] if (rejected && !sure) {
                        // Behind the surface as the depths have it. That counts only where the shading normal leaves the ray's.
                        float3 M = shadingNormal(p, viewSize.x, surface);
                        if (0.25 > mad(N.z, M.z, mad(N.x, M.x, N.y * M.y))) { Ng = N; rejected = false; }
                        sure = true;
                    }
                }
                if (!rejected) break;
            }

            if (rejected) pdf = min(pdf, 0.159154937);
            else {
                float cv = saturate(vz);
                float f = s3 == 0.0 ? 0.0 : over(s3, mad(vz2, al2, s2));
                float hv = saturate(mad(-d.z, H.z, mad(H.x, -d.x, H.y * -d.y)));
                float below = inverse((mad(f, cv, sqrt(mad(cv, cv, axy))) * 4.0) * hv);
                float w2 = alpha * alpha;
                float hy = Ht.y * alpha, hx = Ht.x * alpha, hz = Ht.z * w2;
                float D = w2 == 0.0 ? 0.0 : over(w2, mad(hz, hz, mad(hx, hx, hy * hy)));
                float top = (D * D) * ((0.636619747 * w2) * mad(vz, Ht.z, mad(vx, Ht.x, vy * Ht.y)));
                pdf = min(pdf, top == 0.0 ? 0.0 : times(top, below));
            }
        }

        miss = rejected && cbPass[43].x != 0 && cbPass[39].y != 0;

        // How far under the water's surface this pixel lies.
        float waterHeight = asfloat(cbWorld[147].x), cameraHeight = asfloat(cbCamera[12].z);
        float under = 0.0;
        [branch] if (underWater) {
            float wn = waterNear.Load(int3(p, 0)).x, wf = waterFar.Load(int3(p, 0)).x;
            float level = -1000.0;
            if (0.0 < wn || 0.0 < wf) {
                if (wf > wn) level = asfloat(scene.Load(880 + shiftScene));
                else level = mad(m8.x == 0.0 ? 0.0 : overExact(m8.x, nearPlus - wn), dz, -cameraHeight);
            }
            if (level == -1000.0) level = waterHeight != -1.0 ? waterHeight : asfloat(cbWorld[116].w);
            under = max((cameraHeight - linearZ * dz) + level, 9.99999975e-05);
        }

        uint mode;
        if (miss) mode = 0;
        else if ((cbPass[38].w & 1) == 0) mode = 1;
        else {
            mode = 2;
            if ((st & 128) != 0 && (st & 112) != 48) {
                const uint m = 12616645u, a0 = 1013904223u, w = 16777215u;
                uint hx = (p.x & w) * m + a0, hy = (p.y & w) * m + a0, hf = (frameWord.x & 7) * m + a0;
                hx = (hy & w) * (hf & w) + hx;
                hy = (hx & w) * (hf & w) + hy;
                hf = (hx & w) * (hy & w) + hf;
                hx ^= hx >> 12; hy ^= hy >> 12; hf ^= hf >> 12;
                float r = 5.96046448e-08 * float(((hy & w) * (hf & w) + hx) & w);
                if (saturate(40.0 * (-0.0250000004 + a)) < r) mode = 3;
            }
        }

        // The half vector (or the mirror's normal), 12 bits a side, and what kind of ray it is.
        float inv = inverse(abs(H.y) + abs(H.x) + abs(H.z));
        float fold = saturate(times(H.z, -inv));
        uint oy = uint(mad(2.047500e+03, mad(H.y, inv, 0.0 <= H.y ? fold : -fold), 2.047500e+03));
        uint ox = uint(mad(2.047500e+03, mad(H.x, inv, 0.0 <= H.x ? fold : -fold), 2.047500e+03));
        uint ray = (ox | jitterBits | (oy << 12)) & 0xc3ffffffu;
        if (0.0 < under && asfloat(cbWorld[177].y) != -1.0) ray |= 1u << 26;
        if ((ud[1].z == 0 ? 0.075000003 : 0.00999999978) >= a) ray |= 1u << 27;
        if ((surface >> 3) & 1) ray |= 1u << 28;
        if (mode >= 2 && (st & 128) != 0) ray |= 1u << 29;
        ray |= mode << 30;
        outRay[px] = asfloat(ray);
        outQueue[px] = asfloat(miss ? cbPass[47].x : 65535u);
        outPdf[px] = float4(miss ? 0.0 : -1.0, pdf, 0, 0);
        outDepth[px] = float4(linearZ, 0, 0, 0);

        if (mode >= 2) {
            rays = 1;
            if (cbPass[43].z == 0) {
                bool m14 = (countMask.Load(int3(maskAt, 0)).x & (1u << (p.y & 15))) != 0;
                rays = (m14 ? !(0.0 < under) : 0.0 < under) ? 8 : 1;
            }
            if ((st & 112) == 48) rays = max(rays, cbPass[43].w);
        }
        [branch] if (miss) {
            outMiss[px] = 0.0;
            float wn = waterNear.Load(int3(p, 0)).x, wf = waterFar.Load(int3(p, 0)).x;
            float ez = mad(m40.x, mad(at.x + at.x, viewSize.z, -1.0), mad(m40.y, mad(-(at.y + at.y), viewSize.w, 1.0), m40.z));
            float worldUnder = asfloat(cbWorld[177].y);
            float level = -1000.0;
            if (0.0 < wn || 0.0 < wf) {
                if (wf > wn) level = asfloat(scene.Load(880 + shiftScene));
                else level = mad(m8.x == 0.0 ? 0.0 : over(m8.x, nearPlus - wn), ez, -cameraHeight);
            }
            if (level == -1000.0 && 0.0 < under) level = (under + linearZ * dz) - cameraHeight;
            if (level == -1000.0 && worldUnder != -1.0) level = waterHeight;
            uint to = uint(3.0 * mad(size.x, float(px.y), float(px.x)));
            missDistance[min(to, 134217727u)] = level;
            missDistance[min(to + 1, 134217727u)] = 0.0;
        }
    }

    uint sum = WaveActiveSum(rays);
    uint misses = WaveActiveCountBits(miss);
    if (WaveIsFirstLane()) {
        uint tile = cbPass[11].y;
        uint of = (origin.y / tile) * cbPass[49].x + origin.x / tile;
        if (sum != 0) tileCounters.InterlockedAdd(min((of << 2) + ((shifts >> 26) & 12), 2147483584u), sum);
        if (misses != 0) missCounter.InterlockedAdd(min((cbPass[47].x << 2) + ((shifts >> 24) & 12), 2147483584u), misses);
    }
}
