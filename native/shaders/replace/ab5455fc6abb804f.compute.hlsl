// ab5455fc6abb804f, compute: CS_ShadowRenderTiledCascadesAlpha. The sun's shadow in the tiles of 16 x 16 pixels that have casters
// which let light through in a colour: the four cascades with a search for the width of their edge, the colour of what lies in
// between, the cloud shadow, the traced shadow and the march through the depth picture. Writes the light's square root (u2), its
// colour (u1), and marks the tile (bit 14 of its second word in the list) where the edge was searched.
//
// Written by hand for wave size 32. The surface, the cloud, the traced shadow and the march are those of the sister program
// CS_ShadowRenderTiledMisc from Tequila (GPL-3.0); the cascades follow the names in Tequila's version of this program, the
// numbers and the order of the operations those of the console code: one angle a pixel and frame, not Tequila's average.
// What is laid out differently from the translation:
// - One thread a pixel (it carries two, and does the work of both sides of every branch that either takes).
// - The two copies of the whole program, for materials with and without the test against the sun's direction, are one.
// - A console wave (4 rows of the tile) searches for colour as soon as one of its pixels finds any at its own place. That is the
//   only thing the pixels tell each other: one word a console wave and copy, one barrier.
// - The haze's four pictures, which only widen the edge, are read where the edge has a width: not where the coarse picture of the
//   cascades already says there is none at the widest, and not where the search finds nothing in front.
// - The colour is read only at those of its six places where the search found a caster in front.

static const uint TITLE_LIMIT = 1000000u - 2u - (1u << 17u) - (1u << 18u);

cbuffer UserData : register(b0, space0) { uint4 ud[3]; };          // [1].w: first group of this part; [2].x: the raw views' byte shifts
cbuffer Cb128 : register(b128, space1) { uint4 cb128_d[40]; };     // camera, march settings
cbuffer Cb129 : register(b129, space1) { uint4 cb129_d[40]; };     // cascades, cloud shadow's projection
cbuffer Cb130 : register(b130, space1) { uint4 cb130_d[30]; };     // projection
cbuffer Cb131 : register(b131, space1) { uint4 cb131_d[120]; };    // haze
cbuffer Cb132 : register(b132, space1) { uint4 cb132_d[10]; };     // hair
cbuffer Cb133 : register(b133, space1) { uint4 cb133_d[34]; };     // the marched depth picture's place in the heap
cbuffer Cb134 : register(b134, space1) { uint4 cb134_d[2]; };      // the haze pictures' places in the world
cbuffer Cb135 : register(b135, space1) { uint4 cb135_d[1]; };      // which tile list

ByteAddressBuffer sizeBuf  : register(t128, space1);
ByteAddressBuffer frameBuf : register(t129, space1);
ByteAddressBuffer lightBuf : register(t130, space1);
ByteAddressBuffer cloudBuf : register(t131, space1);

ByteAddressBuffer      t0  : register(t0,  space2);
ByteAddressBuffer      t1  : register(t1,  space2);
ByteAddressBuffer      t2  : register(t2,  space2);     // a bit a pixel: the first cascade may be used
ByteAddressBuffer      t3  : register(t3,  space2);
ByteAddressBuffer      t4  : register(t4,  space2);     // where each tile list begins
Texture2D<float4>      t5  : register(t5,  space2);     // the cascades' depth, one below the other
Texture2D<float4>      t6  : register(t6,  space2);     // the depth of what lets light through
Texture2D<float4>      t7  : register(t7,  space2);     // its colour
Texture2D<uint4>       t8  : register(t8,  space2);     // traced shadow
Texture2D<float4>      t9  : register(t9,  space2);     // its depth, half size
Texture2D<float4>      t10 : register(t10, space2);     // depth
Texture2D<float4>      t11 : register(t11, space2);     // haze
Texture2D<float4>      t12 : register(t12, space2);     // haze
Texture2D<float4>      t13 : register(t13, space2);     // depth behind
Texture2D<float4>      t14 : register(t14, space2);     // haze
Texture2D<float4>      t15 : register(t15, space2);     // cloud shadow
Texture2D<float4>      t16 : register(t16, space2);     // nearest and farthest of the cascades' depth around
Texture2DArray<float4> t17 : register(t17, space2);     // noise
Texture2D<float4>      t18 : register(t18, space2);     // haze
Texture2D<float4>      t19 : register(t19, space2);     // how much of the search's width counts
Buffer<float4>         t20 : register(t20, space2);     // a bit a pixel
Texture2D<float4>      t21 : register(t21, space2);     // hair's waves
Texture2D<uint4>       t22 : register(t22, space2);     // .y: kind of surface
Texture2D<float4>      t23 : register(t23, space2);     // .w: material
Texture2D<float4>      t24 : register(t24, space2);
Texture2D<float4>      t25 : register(t25, space2);     // second normal
Texture2D<float4>      t26 : register(t26, space2);
Texture2D<float4>      t27 : register(t27, space2);     // normal in .yzw
Texture2D<float4>      t28 : register(t28, space2);

RWBuffer<float4>    u0 : register(u0, space2);          // tile list
RWTexture2D<float4> u1 : register(u1, space2);
RWTexture2D<float4> u2 : register(u2, space2);

SamplerState           s0 : register(s0, space0);       // linear, repeats
SamplerState           s1 : register(s1, space0);       // linear
SamplerState           s2 : register(s2, space0);       // nearest
SamplerComparisonState s3 : register(s3, space0);
SamplerState           s4 : register(s4, space0);       // nearest, 0 outside

groupshared uint gsColour;  // bit 2 * console wave + (material without the facing test): some pixel's place is not white
groupshared uint gsGoOn;    // the same bits: some pixel asks for the march's second part

static const uint MAT_FLAGS[32] = {
    0u, 1u, 4u, 2u, 64u, 16u, 128u, 8u,
    4096u, 512u, 16384u, 32768u, 98304u, 5u, 32769u, 98305u,
    3u, 4097u, 12u, 44u, 10u, 1058u, 1570u, 576u,
    32832u, 33280u, 135168u, 135184u, 262144u, 8224u, 0u, 0u
};

float4 row(uint4 v) { return asfloat(v); }

// The console's multiply that takes 0 times anything as 0.
float mulz(float a, float b) { return (a == 0.0f || b == 0.0f) ? 0.0f : a * b; }

float dotYxz(float3 a, float3 b) { return mad(a.z, b.z, mad(a.x, b.x, a.y * b.y)); }

// Unit length; the zero vector stays zero, as with the console's multiply.
float3 unit(float3 v)
{
    const float l = dotYxz(v, v);
    return v * (l > 0.0f ? rsqrt(l) : 0.0f);
}

float3 decodeNormal(float3 c)
{
    const uint3 b = uint3(255.0f * c);
    const uint lo = (b.y << 8) | b.x;
    const uint hi = (b.z << 16) | lo;
    const float x = mad(asfloat(0x3a000801u), float(lo & 0xfffu), -1.0f);
    const float y = mad(asfloat(0x3a000801u), float((hi >> 12) & 0xfffu), -1.0f);
    const float z = (1.0f - abs(x)) - abs(y);
    const float t = saturate(-z);
    const float ny = (0.0f <= y ? -t : t) + y;
    const float nx = (0.0f <= x ? -t : t) + x;
    const float r = rsqrt(mad(z, z, mad(nx, nx, ny * ny)));
    return float3(nx * r, ny * r, r * z);
}

// The surface's normal from the depth picture: the pixel to the right and the one below (left and above at the picture's end).
float3 depthNormal(int2 px, float3 p, float4 size, float4 lens, uint bSize)
{
    const float4 m1 = asfloat(sizeBuf.Load4(0x18u + bSize));
    const float3 m2 = asfloat(sizeBuf.Load3(0x28u + bSize));
    const int2 end = int2(size.xy - 1.0f);
    const int sx = float(px.x) == size.x - 1.0f ? -1 : 1;
    const int sy = float(px.y) == size.y - 1.0f ? -1 : 1;
    const float dx = t10.Load(int3(clamp(px.x + sx, 0, end.x), clamp(px.y, 0, end.y), 0)).x;
    const float dy = t10.Load(int3(clamp(px.x, 0, end.x), clamp(px.y + sy, 0, end.y), 0)).x;
    const float nx = mad((float(px.x) + 0.5f) * 2.0f, size.z, -1.0f);
    const float ny = mad(-((float(px.y) + 0.5f) * 2.0f), size.w, 1.0f);
    const float ny2 = mad(-(float(sy) * 2.0f), size.w, ny);
    const float nx2 = mad(float(sx) * 2.0f, size.z, nx);
    const float farD = lens.y + 1.0f;
    const float zx = lens.x * rcp(farD - abs(dx));
    const float zy = lens.x * rcp(farD - abs(dy));
    // rows of the matrix from the picture to space: (lens.zw, m1.x), m1.yzw, m2
    const float3 a = float3(mad(mad(lens.z, nx2, mad(lens.w, ny, m1.x)), zx, -p.x),
                            mad(mad(m1.y, nx2, mad(m1.z, ny, m1.w)), zx, -p.y),
                            mad(mad(m2.x, nx2, mad(ny, m2.y, m2.z)), zx, -p.z));
    const float3 b = float3(mad(mad(lens.z, nx, mad(lens.w, ny2, m1.x)), zy, -p.x),
                            mad(mad(m1.y, nx, mad(m1.z, ny2, m1.w)), zy, -p.y),
                            mad(mad(m2.x, nx, mad(ny2, m2.y, m2.z)), zy, -p.z));
    const float3 c = float3(mad(b.y, a.z, -mulz(b.z, a.y)),
                            mad(b.z, a.x, -mulz(b.x, a.z)),
                            mad(b.x, a.y, -mulz(b.y, a.x)));
    const float r = rsqrt(dotYxz(c, c)) * (sx != sy ? -1.0f : 1.0f);
    const float3 g = float3(mulz(r, c.x), mulz(r, c.y), mulz(r, c.z));
    const float s = rsqrt(dotYxz(g, g));
    return float3(mulz(g.x, s), mulz(g.y, s), mulz(g.z, s));
}

// The march through the depth picture.
struct March
{
    float3 at;          // place in the picture and depth
    float3 by;          // the next step
    float t;            // its share of the ray
    float grow;         // each step is this much longer
    float jitter;
    float thick;
    float kPos, kNeg;   // how near a depth must be to stop the light: seen surfaces, and those marked by a negative depth
    float wPos, wNeg;   // how much light they stop
};

// What four samples s at depths z leave of the light.
float after4(float vis, float4 s, float4 z, float4 t, March m, float wPos, bool byThickness, float farM)
{
    const bool4 marked = 0.0f > s;
    const float4 d = abs(s);
    const float4 w = select(marked, m.wNeg, wPos);
    float4 f;
    [branch]
    if (byThickness)
    {
        f = select(abs(mad(m.thick, t, z) - d) < m.thick * t, 1.0f - w, 1.0f);
    }
    else
    {
        f = select(farM - z < select(marked, m.kNeg, m.kPos) * (farM - d), mad(select(d < z, 0.0f, -1.0f), w, 1.0f), 1.0f);
    }
    return vis * f.x * f.y * f.z * f.w;
}

// ---- The cascades' edge ----

// The search's 12 places: cos, sin, radius, weight; and the ring each stands for: its inner and outer edge.
static const float4 PLACES[12] = {
    float4(-0.965925813f,  0.258819073f, 0.0441941731f,  0.955805838f),
    float4( 0.707106888f, -0.707106650f, 0.0950907245f,  0.904909253f),
    float4(-0.258819163f,  0.965925813f, 0.1575180000f,  0.842481971f),
    float4(-0.258819431f, -0.965925694f, 0.2296396640f,  0.770360351f),
    float4( 0.707106769f,  0.707106829f, 0.3102931380f,  0.689706862f),
    float4(-0.965925694f, -0.258819491f, 0.3986558910f,  0.601344109f),
    float4( 0.965926290f, -0.258817255f, 0.4941058750f,  0.505894125f),
    float4(-0.707107067f,  0.707106531f, 0.5961512920f,  0.403848708f),
    float4( 0.258819818f, -0.965925634f, 0.7043905850f,  0.295609415f),
    float4( 0.258816000f,  0.965926647f, 0.8184875850f,  0.181512415f),
    float4(-0.707105637f, -0.707107961f, 0.9381555910f,  0.061844409f),
    float4( 0.965925753f,  0.258819222f, 1.0631464700f, -0.063146472f),
};
static const float2 RINGS[12] = {
    float2(0.00097656250f, 0.00195312488f), float2(0.00195312488f, 0.00904224627f), float2(0.00904224627f, 0.02481191980f),
    float2(0.02481191980f, 0.05273437500f), float2(0.05273437500f, 0.09628183390f), float2(0.09628183390f, 0.15892651700f),
    float2(0.15892651700f, 0.24414061000f), float2(0.24414061000f, 0.35539636000f), float2(0.35539636000f, 0.49616611000f),
    float2(0.49616611000f, 0.66992193500f), float2(0.66992193500f, 0.88013589400f), float2(0.88013589400f, 1.13028038000f),
};

// The colour's six places and rings.
static const float3 COLOUR_PLACES[6] = {
    float3(asfloat(0xbf000001u), asfloat(0xbf5db3d7u), 0.125f),
    float3(-1.0f,                asfloat(0xb4b5563du), asfloat(0x3e89b4c0u)),
    float3(asfloat(0xbf000004u), asfloat(0x3f5db3d5u), asfloat(0x3ee41c45u)),
    float3(asfloat(0x3f00000cu), asfloat(0x3f5db3d1u), asfloat(0x3f2646e1u)),
    float3(1.0f,                 asfloat(0x33800addu), asfloat(0x3f60ad1eu)),
    float3(asfloat(0x3f00000du), asfloat(0xbf5db3d0u), asfloat(0x3f905430u)),
};
static const float2 COLOUR_RINGS[6] = {
    float2(asfloat(0x3a800000u), asfloat(0x3c800000u)), float2(asfloat(0x3c800000u), asfloat(0x3d9425eau)),
    float2(asfloat(0x3d9425eau), asfloat(0x3e4b425eu)), float2(asfloat(0x3e4b425eu), asfloat(0x3ed7ffffu)),
    float2(asfloat(0x3ed7ffffu), asfloat(0x3f452f6au)), float2(asfloat(0x3f452f6au), asfloat(0x3fa2bda3u)),
};

float pick(uint4 v, uint i) { return asfloat(i == 0u ? v.x : i == 1u ? v.y : i == 2u ? v.z : v.w); }

// The search's circle in the picture: a place's offset from its cos and sin.
struct Circle
{
    float sx, sy;   // the picture's x: sin and cos of the pixel's angle, by the radius
    float tx, ty;   // its y
};
float2 around(Circle c, float2 cosSin)
{
    return float2(mad(cosSin.y, c.sy, cosSin.x * c.sx), mad(cosSin.y, c.tx, -(cosSin.x * c.ty)));
}

// How wide the edge is, as a share of the search's radius: from the mean depth of what is in front.
float width(float sumDepth, float sum, float z, float zMul, float radius)
{
    const float w = sum != 0.0f ? mad(-sumDepth, rcp(max(0.00001f, sum)), z) * zMul : 0.0f;
    return max(0.03125f, saturate(w * rcp(radius)));
}

// The light: the rings of the edge's disc that nothing in front covers.
float discLight(uint hits, float w, float lit3, bool away, float blend)
{
    const float w2 = w * w;
    float sum = away ? 0.0009765625f : 0.000325520843f * lit3;
    [unroll]
    for (uint k = 0u; k < 12u; ++k)
        sum += (hits & (1u << k)) != 0u ? 0.0f : saturate(min(RINGS[k].y, w2) - RINGS[k].x);
    float v = sum * rcp(w2);
    if (away)
        v *= 0.333333343f * lit3;
    const float v2 = v * v;
    return mad(mad(v2, mad(v, -2.0f, 3.0f), -v2), saturate(3.0f * w) * blend, v2);
}

// How thick the haze lies towards the sun, 0 to 1; it widens the edge.
float haze(float3 w, float widened)
{
    const uint how = cb131_d[115].w;
    const float4 b116 = asfloat(cb131_d[116]);
    const float3 eye = asfloat(cb130_d[12].xyz);
    const float height = w.z - eye.z;
    [branch]
    if ((how & 3u) != 0u && b116.w > height)
    {
        const float3 a115 = asfloat(cb131_d[115].xyz);
        float3 a = a115;
        float3 b = b116.xyz;
        [branch]
        if ((how & 8u) != 0u)
        {
            const float4 far = asfloat(cb134_d[0]);
            const float4 near = asfloat(cb134_d[1]);
            const float2 d = w.xy - eye.xy;
            const float2 m = saturate(abs(mad(-0.5f, near.zw, d) - near.xy) * rcp(near.zw * 0.5f));
            float f = saturate(5.00000048f * (max(m.x, m.y) - 0.8f));
            f = (f * f) * mad(-2.0f, f, 3.0f);
            const float2 n = float2((d.x - near.x) * rcp(near.z), mad(-(d.y - near.y), rcp(near.w), 1.0f));
            const float2 o = float2((d.x - far.x) * rcp(far.z), mad(-(d.y - far.y), rcp(far.w), 1.0f));
            const float4 a0 = t14.SampleLevel(s1, n, 0.0f);
            const float4 a1 = t12.SampleLevel(s1, o, 0.0f);
            const float4 b0 = t18.SampleLevel(s1, n, 0.0f);
            const float4 b1 = t11.SampleLevel(s1, o, 0.0f);
            const float4 am = mad(f, a1 - a0, a0);
            const float4 bm = mad(f, b1 - b0, b0);
            a = am.xyz * am.w;
            b = bm.xyz * bm.w;
        }
        if ((how & 0x28u) == 0x28u)
        {
            a *= a115;
            b *= b116.xyz;
        }
        if ((how & 16u) != 0u)
        {
            const float4 c = asfloat(cb131_d[112]);
            a = mad(c.w, c.xyz - a, a);
            b = mad(c.w, asfloat(cb131_d[113].xyz) - b, b);
        }
        const float3 m = max(a, b);
        precise const float path = max(0.0f, (b116.w - height) * rcp(max(0.0001f, -asfloat(cb129_d[2].z))));
        precise const float thick = asfloat(cb129_d[4].w) * ((-1.44269502f * ((m.y + m.x) + m.z)) * path);
        widened = max(widened, 1.0f - exp2(thick));
    }
    return saturate(widened);
}

[numthreads(256, 1, 1)]
void main(uint3 groupId : SV_GroupID, uint i : SV_GroupIndex)
{
    const uint sh = ud[2].x;
    const uint bSize = (sh & 3u) << 2;
    const uint bFrame = sh & 12u;
    const uint bLight = (sh >> 2) & 12u;
    const uint bCloud = (sh >> 4) & 12u;

    const uint tileAt = min(t4.Load(((cb135_d[0].x & 31u) << 3) + ((sh >> 20) & 12u)) + groupId.x + ud[1].w, 134217727u);
    const uint tile = asuint(u0.Load(tileAt).x);
    const uint tileFlags = tile >> 16;

    // 32 threads are 8 x 4 pixels, for the texture caches; 64 threads are four rows of the tile, the console's wave.
    const uint2 px = uint2(((tile & 255u) << 4) + ((i & 7u) | ((i >> 2) & 8u)),
                           (((tile >> 8) & 255u) << 4) + (((i >> 3) & 3u) | ((i >> 4) & 12u)));
    const int3 at0 = int3(px, 0);
    const float2 pxf = float2(px);

    const uint frame = frameBuf.Load(0x5f0u + bFrame);
    const float4 size = asfloat(sizeBuf.Load4(0x44u + bSize));     // width, height, 1 / width, 1 / height
    const float4 lens = asfloat(sizeBuf.Load4(0x08u + bSize));
    const float3 L = asfloat(lightBuf.Load3(0x110u + bLight));
    const bool inside = size.x > pxf.x && size.y > pxf.y;

    const bool twoPart = (cb128_d[15].w & 32u) != 0u;
    if (i == 0u)
    {
        gsColour = 0u;
        gsGoOn = 0u;
    }
    GroupMemoryBarrierWithGroupSync();

    const float farD = lens.y + 1.0f;
    const float farM = asfloat(cb128_d[3].w) + 1.0f;
    const bool byThickness = ((cb128_d[15].w >> 9) & 1u) != 0u;
    const bool cascades = cb129_d[3].w != 0u;
    const float2 uv = size.zw * (0.5f + pxf);

    float lit = 0.0f;
    float3 colour = 0.0f;
    bool seen = false;
    bool searched = false;
    uint slot = 0u;

    // the march's state over its barrier
    float vis = 1.0f;
    float fade = 0.0f;
    float front = 0.0f;
    bool march = false;
    bool lateSeen = false;      // seen surfaces stop light in the march's later samples too
    March m = (March)0;

    // the surface's, over the cascades' barrier
    float3 N = 0.0f;
    float3 dir = 0.0f;
    float Z = 0.0f;
    float Zs = 0.0f;
    float facing = 0.0f;
    float jitter = 0.0f;
    float cover = 1.0f;
    float side = 1.0f;
    uint state = 0u;
    uint flags = 0u;
    bool wrap = false;          // the surface has its own say about its far side

    // the cascade's
    float3 sm = 0.0f;           // place in the cascades' picture, and depth to compare
    float edgeFar = 0.0f;       // the farthest of the cascades' edges, for the fade at the end
    float zScale = 0.0f;
    uint cas = 0u;

    [branch]
    if (inside)
    {
        const float4 e52 = t27.Load(at0);
        const float mat = t23.Load(at0).w;
        const float4 e43 = t26.Load(at0);
        const float depth = t10.Load(at0).x;
        state = t22.Load(at0).y;
        const float4 e34 = t24.Load(at0);
        const float noise = t17.Load(int4(px & 63u, 0u, 0)).x;

        [branch]
        if ((state & 7u) != 7u)
        {
            Z = lens.x * rcp(farD - abs(depth));
            N = decodeNormal(e52.yzw);
            float mask = 1.0f - e52.x;

            const uint matId = uint(255.0f * mat) & 31u;
            flags = MAT_FLAGS[matId];
            [branch]
            if ((flags & 0x2400u) == 0u)
            {
                // materials 2 to 7, 11, 12, 18 to 20, 28; 27 by the upper four bits alone
                const bool some = matId == 27u ? (uint(255.0f * e34.w) & 0xf0u) != 0u : 0.0f < e34.w;
                wrap = some && ((0x181c18fcu >> matId) & 1u) != 0u;
                flags |= some && ((0x101c189cu >> matId) & 1u) != 0u ? 16u : 0u;
            }
            else
            {
                const uint bitAt = uint(mad(size.x, pxf.y, pxf.x));
                const bool on = (asuint(t20.Load(bitAt >> 5).x) & (1u << (bitAt & 31u))) != 0u;
                const float4 R = t28.Load(at0);
                bool blend = ((uint(255.0f * e43.x) >> 6) & 1u) != 0u;
                float3 n2 = 0.0f;
                float w2 = 0.0f;
                [branch]
                if (blend)
                {
                    const float4 q = t25.Load(at0);
                    n2 = decodeNormal(q.xyz);
                    w2 = 1.0f - q.w;
                }
                if ((flags & 0x2000u) == 0u)
                {
                    // hair: 21, 22
                    const uint ry = uint(255.0f * R.y);
                    const uint id = ((ry << 8) & 0x700u) | uint(255.0f * R.x);
                    const float bend = (ry & 8u) == 0u ? R.z : 0.0f;
                    const bool known = id != 0x7ffu;
                    const bool bent = known && asfloat(0x3ca0a0a1u) < bend;
                    float3 T1 = 0.0f;
                    float3 T = 0.0f;
                    float3 B = 0.0f;
                    [branch]
                    if (known && (blend || bent))
                    {
                        const uint rec = id * 32u + ((sh >> 26) & 12u);
                        const float3 T0 = asfloat(t1.Load3(rec));
                        T1 = asfloat(t1.Load3(rec + 12u));
                        T = unit(mad(T1, -dotYxz(T0, T1), T0));
                        B = unit(float3(mad(T1.z, T0.y, -(T1.y * T0.z)),
                                        mad(T1.x, T0.z, -(T1.z * T0.x)),
                                        mad(T1.y, T0.x, -(T1.x * T0.y))));
                    }
                    if (blend)
                    {
                        float3 base = N;
                        [branch]
                        if (known && 1.0f > R.z)
                        {
                            const float4 r3 = row(cb132_d[3]);
                            const float2 s = mad(t21.SampleLevel(s0, r3.w * e34.yz, 0.0f).xy, 2.0f, -1.0f) * r3.z;
                            base = unit(mad(mad(s.x, T, s.y * B), 1.0f - R.z, N));
                        }
                        n2 = unit(mad(n2 - base, w2, base));
                    }
                    [branch]
                    if (bent)
                    {
                        const float2 ab = mad(e34.yz, 2.0f, -1.0f);
                        const float4 r5 = row(cb132_d[5]);
                        const float bite = exp2(mulz(r5.z, log2(saturate(r5.x * sqrt(mad(ab.x, ab.x, ab.y * ab.y))))));
                        const float3 v = mad(B, ab.y, T * ab.x);
                        const float3 off = mad(-v, rsqrt(dotYxz(v, v)), -T1);
                        const float3 e = mad(-bite, r5.y * off, mad(r5.y, off, T1));
                        mask = asfloat(cb132_d[4].x);
                        N = unit(mad(mad(e, rsqrt(dotYxz(e, e)), -N), bend, N));
                    }
                    wrap = false;
                }
                else
                {
                    // 29
                    flags |= 16u;
                    wrap = 0.0f < R.w;
                    blend = blend && on;
                    if (blend)
                        n2 = unit(mad(w2, n2 - N, N));
                }
                if (blend)
                    N = unit(mad(w2, n2 - N, N));
            }

            facing = dotYxz(L, N);      // of the light's travel: a lit side is below 0
            const bool anySide = (flags & 0x490u) != 0u;
            seen = anySide || 0.0f <= 0.01f - facing;
            [branch]
            if (seen)
            {
                slot = ((i >> 6) << 1) | (anySide ? 1u : 0u);
                const float4 r0 = row(cb128_d[0]);
                const float4 r1 = row(cb128_d[1]);
                const float2 r4 = row(cb128_d[4]).xy;
                const float a = r0.w * (r4.x + mad(uv.x, 2.0f, -1.0f));
                const float b = r1.w * (r4.y + mad(uv.y, -2.0f, 1.0f));
                dir = mad(r1.xyz, b, r0.xyz * a) - row(cb128_d[2]).xyz;

                Zs = Z;
                [branch]
                if (mask == 0.0f && ((flags >> 6) & 1u) != 0u)
                    Zs = lens.x * rcp(farD - t13.Load(at0).x);

                [branch]
                if ((tileFlags & 8u) != 0u)
                {
                    const float4 r3 = row(cb128_d[3]);
                    const float2 k = asfloat(cloudBuf.Load2(0x244u + bCloud));
                    const float3 w = mad(Zs, dir, r3.xyz);
                    const float4 c0 = row(cb129_d[33]);
                    const float4 c1 = row(cb129_d[34]);
                    const float4 c2 = row(cb129_d[35]);
                    const float3 c = float3(c0.w + mad(c0.z, w.z, mad(c0.y, w.y, c0.x * w.x)),
                                            c1.w + mad(c1.z, w.z, mad(c1.y, w.y, c1.x * w.x)),
                                            c2.w + mad(c2.z, w.z, mad(c2.y, w.y, c2.x * w.x)));
                    const float2 s = abs(mad(c.xy, 2.0f, -1.0f));
                    float3 cloud = 0.0f;
                    float edge = 1.0f;
                    [branch]
                    if (s.x <= 1.0f && s.y <= 1.0f)
                    {
                        cloud = t15.SampleLevel(s1, c.xy, 1.0f).xyz;
                        edge = saturate(10.0f * (max(s.x, s.y) - 0.9f));
                    }
                    const float o = min(cloud.z, max(0.0f, mad(cloud.y, c.z, -cloud.x)));
                    const float through = saturate(exp2(asfloat(0xbfb8aa3bu) * o) + k.y);
                    cover = mad(k.x - through, edge, through);
                }

                jitter = frac(mad(asfloat(0x3f1e377au), float(frame & 63u), noise));

                bool deeper = false;
                [branch]
                if ((state & 7u) == 0u && wrap)
                {
                    const uint rec = (uint(255.0f * e43.w) << 8) | uint(255.0f * e43.z);
                    const uint skin = t3.Load(rec * 48u + 12u + ((sh >> 22) & 12u)) >> 16;
                    const uint how = t0.Load(skin * 32u + 24u + ((sh >> 28) & 12u));
                    if (((how >> 20) & 1u) != 0u)
                    {
                        const float q = saturate(5.0f * facing);
                        side = saturate(mad(-(q * q), mad(-2.0f, q, 3.0f), 1.0f));
                    }
                    deeper = (how & 0x300000u) == 0x200000u;
                }

                [branch]
                if (cascades)
                {
                    // Off the surface, by its slope and roughness.
                    const float slope = asfloat(frameBuf.Load(0x134u + bFrame));
                    const float half_ = 0.5f * slope;
                    precise const float rough = (flags & 0x2400u) == 0u ? slope * (mad(e43.x, asfloat(0x40b84a12u), -2.879521f) * abs(mad(e43.x, 2.0f, -1.0f))) : 0.0f;
                    const float tilt = mad(-N.z, dir.z, mad(N.x, -dir.x, -(N.y * dir.y))) * rough;
                    const float off = mad(1.5f, abs(max(min(tilt, -half_), min(max(tilt, -half_), half_))),
                                          matId != 6u ? min(abs(rough), half_) * 0.5f : 0.0f);

                    // The place in each of the four, and how near its edge: 0.5 is the edge.
                    const float3 c0 = asfloat(cb129_d[0].xyz);
                    const float3 c1 = asfloat(cb129_d[1].xyz);
                    const float4 c2 = asfloat(cb129_d[2]);
                    const float3 ray = mad(c2.xyz, dir.z, mad(c1, dir.y, c0 * dir.x)) * Zs;
                    const float3 p0 = mad(asfloat(cb129_d[9].xyz), ray, asfloat(cb129_d[13].xyz));
                    const float3 p1 = mad(asfloat(cb129_d[10].xyz), ray, asfloat(cb129_d[14].xyz));
                    const float3 p2 = mad(asfloat(cb129_d[11].xyz), ray, asfloat(cb129_d[15].xyz));
                    const float3 p3 = mad(asfloat(cb129_d[12].xyz), ray, asfloat(cb129_d[16].xyz));
                    float4 e = max(abs(float4(p0.x, p1.x, p2.x, p3.x)), abs(float4(p0.y, p1.y, p2.y, p3.y)));
                    if (cb129_d[28].y != 0u)
                        e = max(5.00000048f * max(0.0f, abs(float4(p0.z, p1.z, p2.z, p3.z) - 0.5f) - 0.400000006f), e);

                    const float4 c21 = asfloat(cb129_d[21]);
                    const float3 inner = mad(asfloat(cb129_d[6].xyz), -c21.z, mad(-c2.w, jitter, 0.5f));
                    bool first = e.x < inner.x;
                    [branch]
                    if (first && frameBuf.Load(0x52cu + bFrame) != 0x3f800000u)
                    {
                        const uint bit = uint(size.x) * px.y + px.x;
                        first = (t2.Load(((bit >> 5) << 2) + ((sh >> 24) & 12u)) & (1u << (bit & 31u))) != 0u;
                    }
                    cas = first ? 0u : e.y < inner.y ? 1u : e.z < inner.z ? 2u : 3u;
                    const float3 p = cas == 0u ? p0 : cas == 1u ? p1 : cas == 2u ? p2 : p3;
                    zScale = asfloat(cas == 0u ? cb129_d[9].z : cas == 1u ? cb129_d[10].z : cas == 2u ? cb129_d[11].z : cb129_d[12].z);
                    const float casF = float(cas);
                    precise const float down = 0.25f * ((0.5f + casF) + p.y);
                    sm.xy = float2(0.5f + p.x, down);

                    // The depth to compare: towards the sun by the slope, dithered.
                    const float step = pick(cb129_d[17], cas);
                    float away = jitter;
                    float extra = step;
                    if (deeper && cas == 0u && 0.0f < facing)
                    {
                        const float k = mad(7.0f, 1.0f - abs(facing), 2.0f);
                        away = k + jitter;
                        extra = k * step;
                    }
                    const float shift = min(mad(saturate(facing + 1.0f) * rcp(c21.x), pick(cb129_d[18], cas), step), pick(cb129_d[19], cas));
                    const float nearer = off * rcp(mad(casF + casF, saturate(-0.0500000007f * (Zs - 35.0f)), 1.0f));
                    sm.z = mad(-shift, away, mad(-nearer, zScale, p.z) - extra);

                    edgeFar = min(1.0f, min(min(e.x, e.y), e.z));
                    if (int(asfloat(cb129_d[8].w)) != 3)
                        edgeFar = min(edgeFar, e.w);

                    // Is there any colour here?
                    const uint bits = WaveActiveBitOr(any(t7.SampleLevel(s1, sm.xy, 0.0f).xyz != 1.0f) ? 1u << slot : 0u);
                    if (bits != 0u && WaveIsFirstLane())
                        InterlockedOr(gsColour, bits);
                }
            }
        }
    }

    GroupMemoryBarrierWithGroupSync();

    [branch]
    if (seen)
    {
        colour = 1.0f;
        float beyond = 1.0f;    // 1 outside the cascades
        float shadow = 0.0f;

        [branch]
        if (cascades)
        {
            const bool coloured = ((gsColour >> slot) & 1u) != 0u;
            const float4 c5 = asfloat(cb129_d[5]);
            const float4 c21 = asfloat(cb129_d[21]);

            float radius = pick(cb129_d[6], cas);
            float part = 1.0f;
            [branch]
            if ((state & 8u) == 0u)
                part = t19.Load(at0).x;
            float blend = 0.0f;
            if (0.0f < part)
            {
                radius = mad(c5.z - 1.0f, part, 1.0f) * radius;
                blend = part;
            }

            const float zMulCas = pick(cb129_d[7], cas);
            const float thin = saturate(1.33333337f * (1.0f - cover));
            const float3 world = mad(Zs, dir, row(cb128_d[3]).xyz);
            float zMul = 0.0f;
            bool known = false;         // zMul is

            // Where the coarse picture shows nothing in front, or all of it, three compares do.
            searched = coloured || !(cas == 3u || 2.0f > radius);
            [branch]
            if (searched && !coloured && cb128_d[18].y != 0u)
            {
                const float2 around_ = t16.SampleLevel(s2, sm.xy, 0.0f).xy;
                searched = !(sm.z > mad(0.5f, zScale, around_.y));
                // the haze widens the edge: at the most first
                [branch]
                if (searched && 2.0f < (sm.z - around_.x) * ((c5.y + c5.x) * zMulCas))
                {
                    zMul = mad(c5.y, haze(world, thin), c5.x) * zMulCas;
                    known = true;
                    searched = 2.0f < (sm.z - around_.x) * zMul;
                }
                else
                    searched = false;
            }

            float s, c;
            sincos((jitter - round(jitter)) * 6.28318548f, s, c);
            const float2 texel = c21.zw;
            const float2 a0 = mad(texel, float2(s + s, 0.5f * c), sm.xy);
            const float2 a1 = mad(texel, float2(-c, 0.25f * s), sm.xy);
            const float2 a2 = mad(texel, float2(0.5f * s, -0.125f * c), sm.xy);
            const float lit3 = (t5.SampleCmpLevelZero(s3, a0, sm.z) + t5.SampleCmpLevelZero(s3, a1, sm.z)) + t5.SampleCmpLevelZero(s3, a2, sm.z);
            const float third = 0.333333343f * lit3;
            const bool away = 0.0f < facing;

            float light = third;
            float3 tint = 1.0f;
            [branch]
            if (searched)
            {
                light = 0.0f;
                [branch]
                if (!away || 0.0001f <= third)
                {
                    Circle o;
                    const float rs = radius * s;
                    const float rc = radius * c;
                    const float down = 0.25f * texel.y;
                    o.sx = texel.x * rs;
                    o.sy = texel.x * rc;
                    o.tx = rs * down;
                    o.ty = rc * down;
                    const float lower = (radius * (mad(blend, 0.5f, 0.5f) * 2.0f)) * pick(cb129_d[17], cas);

                    float2 where[12];
                    uint k;
                    [unroll]
                    for (k = 0u; k < 12u; ++k)
                        where[k] = mad(PLACES[k].z, around(o, PLACES[k].xy), sm.xy);

                    float d[12];
                    [unroll]
                    for (k = 0u; k < 12u; ++k)
                        d[k] = t5.SampleLevel(s2, where[k], 0.0f).x;

                    float dc[12];
                    float covered = 0.0f;
                    [branch]
                    if (coloured)
                    {
                        [unroll]
                        for (k = 0u; k < 12u; ++k)
                            dc[k] = t6.SampleLevel(s2, where[k], 0.0f).x;
                        covered = t6.SampleLevel(s2, sm.xy, 0.0f).x;
                    }
                    else
                    {
                        [unroll]
                        for (k = 0u; k < 12u; ++k)
                            dc[k] = 0.0f;
                    }

                    uint hits = 0u;
                    float sum = 0.0f;
                    float sumDepth = 0.0f;
                    uint hitsC = 0u;
                    float sumC = 0.0f;
                    float sumDepthC = 0.0f;
                    [unroll]
                    for (k = 0u; k < 12u; ++k)
                    {
                        const float zk = mad(-PLACES[k].z, lower, sm.z);
                        const bool hit = zk > d[k];
                        const float w = hit ? PLACES[k].w : 0.0f;
                        hits |= hit ? 1u << k : 0u;
                        sum += w;
                        sumDepth = mad(w, d[k], sumDepth);
                    }
                    [branch]
                    if (coloured)
                    {
                        [unroll]
                        for (k = 0u; k < 12u; ++k)
                        {
                            const float zk = mad(-PLACES[k].z, lower, sm.z);
                            const bool hit = zk > dc[k];
                            const float w = hit ? PLACES[k].w : 0.0f;
                            hitsC |= hit ? 1u << k : 0u;
                            sumC += w;
                            sumDepthC = mad(w, dc[k], sumDepthC);
                        }
                    }

                    [branch]
                    if (!known && (hits | hitsC) != 0u)
                        zMul = mad(c5.y, haze(world, thin), c5.x) * zMulCas;

                    light = discLight(hits, width(sumDepth, sum, sm.z, zMul, radius), lit3, away, blend);

                    [branch]
                    if (coloured)
                    {
                        const float w = width(sumDepthC, sumC, sm.z, zMul, radius);
                        const float w2 = w * w;
                        float3 all = 0.0009765625f;
                        [branch]
                        if (sm.z > covered)
                        {
                            const float3 mean = (t7.SampleLevel(s1, a0, sm.z).xyz + t7.SampleLevel(s1, a1, sm.z).xyz) + t7.SampleLevel(s1, a2, sm.z).xyz;
                            all = 0.0009765625f * mad(mad(0.333333343f, mean, -1.0f), third, 1.0f);
                        }
                        [unroll]
                        for (k = 0u; k < 6u; ++k)
                        {
                            const float ring = saturate(min(COLOUR_RINGS[k].y, w2) - COLOUR_RINGS[k].x);
                            float3 here = ring;
                            [branch]
                            if ((hitsC & (1u << k)) != 0u && ring != 0.0f)
                                here = ring * t7.SampleLevel(s2, mad(COLOUR_PLACES[k].z, around(o, COLOUR_PLACES[k].xy), sm.xy), 0.0f).xyz;
                            all += here;
                        }
                        tint = all * rcp(w2);
                    }
                }
            }

            // Towards the end of the last cascade all is lit.
            float add = 0.0f;
            if (cb129_d[8].z != 0u)
            {
                const float f = saturate(mad(edgeFar, 16.6666679f, -7.0f));
                beyond = 1.0f - saturate(mad(edgeFar, 16.6666679f, -6.0f));
                add = f * f;
            }
            else
                beyond = 0.0f;
            colour = saturate(add + tint);
            shadow = saturate(add + 1.0f) * saturate(add + light);
        }

        shadow = side * shadow;
        cover = asfloat(0x38d1b717u) < shadow ? shadow * cover : shadow;

        [branch]
        if (asfloat(0x38d1b717u) < cover && (tileFlags & 0x2004u) != 0u)
        {
            float traced;
            [branch]
            if ((cb128_d[17].z & 2u) != 0u)
            {
                const float v = asfloat(0x3b808081u) * float(t8.Load(at0).x & 255u);
                traced = saturate(v * v);
            }
            else
            {
                // Four half-size pixels around, turned one of nine ways, those near in depth.
                const uint2 off = frameBuf.Load2(0x5fcu + bFrame);
                const float2 third = asfloat(0x3eaaaaabu) * float2(off + px);
                const uint n = (frame + uint(int(mad(9.0f, frac(third.y), 3.0f * frac(third.x))))) % 9u;
                // floor(1.05 * sin), floor(-1.05 * sin), floor(1.05 * cos), floor(-1.05 * cos) of
                // .45, .1, .25, .15, .3, .35, .2, .4, .05 turns
                const int sp = n == 2u ? 1 : 0;
                const int sm = -1 - sp;
                const int cp = -int((0xb1u >> n) & 1u);
                const int cm = -int((0x14au >> n) & 1u);
                const int2 p = int2(px);
                const int x1 = max(p.x + sp, 0) >> 1;
                const int x2 = max(p.x + cm, 0) >> 1;
                const int x3 = max(p.x + cp, 0) >> 1;
                const int y1 = max(p.y + sp, 0) >> 1;
                const int y2 = max(p.y + sm, 0) >> 1;
                const int y3 = max(p.y + cp, 0) >> 1;
                const float4 td = float4(t9.Load(int3(x2, y1, 0)).x, t9.Load(int3(x1, y3, 0)).x,
                                         t9.Load(int3(x3, y2, 0)).x, t9.Load(int3(x2, y2, 0)).x);
                const uint4 tv = uint4(t8.Load(int3(x2, y1, 0)).x, t8.Load(int3(x1, y3, 0)).x,
                                       t8.Load(int3(x3, y2, 0)).x, t8.Load(int3(x2, y2, 0)).x);
                const uint mid = t8.Load(int3(p >> 1, 0)).x;
                const float4 w = select(abs(mad(-abs(Zs), rcp(abs(td)), 1.0f)) < asfloat(0x3d99999au), 1.0f, 0.0f);
                float4 v = asfloat(0x3b808081u) * float4(tv & 255u);
                v = v * v;
                const float sum = mad(v.w, w.w, mad(v.z, w.z, mad(v.x, w.x, v.y * w.y)));
                const float weight = w.x + w.y + w.z + w.w;
                const bool held = ((tv.x | tv.y | tv.z | tv.w | mid) & 0x2000u) != 0u;
                const float c = asfloat(0x3b808081u) * float(mid & 255u);
                const float r = weight == 0.0f ? (held ? 0.0f : c * c) : sum * rcp(weight);
                traced = held ? r : saturate(r + beyond);
            }
            cover = traced * cover;
        }
        lit = cover;

        [branch]
        if (asfloat(0x38d1b717u) < cover)
        {
            const uint kind = state & 7u;
            Texture2D<float4> marched = ResourceDescriptorHeap[min(cb133_d[33].z & 0x7ffffffu, TITLE_LIMIT)];
            march = true;
            const float4 r6 = row(cb128_d[6]);
            const float4 r7 = row(cb128_d[7]);
            const float4 r9 = row(cb128_d[9]);
            const float4 r11 = row(cb128_d[11]);
            const float4 r15 = row(cb128_d[15]);
            const float4 r17 = row(cb128_d[17]);
            uint how = cb128_d[15].w;

            const float soft = saturate(mad(beyond, -2.0f, 1.0f));
            const bool plain = soft == 0.0f;
            const bool hard = ((state >> 3) & 1u) != 0u;
            const bool close = plain && ((state & 3u) == 1u || hard);
            m.kPos = close ? r11.z : mad(r7.y, soft, r6.y);
            float amount = close ? r9.z : mad(r7.z, soft, r6.z);
            float kFar = close ? r15.z : mad(r15.y, soft, r15.x);
            float reach = close ? r11.y : mad(r7.x, soft, r6.x);
            [branch]
            if (!plain)
            {
                const float4 r16 = row(cb128_d[16]);
                float s = saturate((Z - r16.x) * rcp(r16.y - r16.x));
                s = (s * s) * mad(-2.0f, s, 3.0f);
                kFar = mad(s, r16.z - kFar, kFar);
                reach = mad(r16.w - reach, s, reach);
                amount = mad(r17.x - amount, s, amount);
            }
            m.wNeg = sqrt(amount);
            m.grow = close ? 1.15f : 1.25f;
            m.jitter = jitter;

            // The start: off the surface a little.
            float3 P = Z * dir;
            const float3 lift = N * Z;
            [branch]
            if (((state >> 6) & 1u) != 0u || close || (wrap && (flags & 0xc20u) == 0u && kind != 5u))
            {
                const float3 g = depthNormal(int2(px), P, size, lens, bSize);
                float d = dotYxz(g, N);
                d = d * d;
                d = saturate(mad(-d, d, 1.0f)) * mad(asfloat(0x3ba3d70au), jitter, asfloat(0x3ba3d70au));
                P = mad(d, g, mad(r6.w, lift, P));
            }
            else
            {
                P = mad(r6.w, lift, P);
            }

            reach = max(Z, close ? 0.4f : 2.5f) * reach;
            if (plain)
            {
                reach = min(close ? 0.2f : 8.0f, reach);
            }
            else
            {
                reach = mad(mad(reach, mad(0.65f, soft, 1.0f), -8.0f), soft, 8.0f);
                how = soft > jitter ? how & ~16u : how;
            }
            lateSeen = !twoPart && (how & 16u) == 0u;
            const bool apart = ((how >> 2) & 1u) != 0u;
            m.wPos = apart ? (hard ? 0.9f : r17.y) : m.wNeg;
            m.kNeg = apart ? kFar : m.kPos;
            front = 0.0f > facing ? 1.0f : 0.0f;
            fade = saturate((kind - 3u > 1u && !close ? r9.w : 0.0125f) * Z);

            // Its start and end in the picture.
            const float4 v0 = row(cb128_d[31]);
            const float4 v1 = row(cb128_d[32]);
            const float4 v2 = row(cb128_d[33]);
            const float4 v3 = row(cb128_d[34]);
            const float3 E = P - L * reach;
            const float4 e = mad(v2, E.z, mad(v1, E.y, v0 * E.x));
            const float ew = v3.w + e.w;
            const float2 half2 = float2((v3.x + e.x) + ew, (-v3.y - e.y) + ew) * 0.5f;
            const float rw = rcp(ew);
            const float endZ = (v3.z + e.z) * rw;
            const float2 p0 = row(cb130_d[22]).zw;
            const float2 p1 = row(cb130_d[23]).zw;
            const float2 p2 = row(cb130_d[24]).zw;
            const float2 p3 = row(cb130_d[25]).zw;
            const float2 zw = p3 + mad(p2, P.z, mad(p1, P.y, p0 * P.x));
            const float r = rcp(zw.y);
            m.t = close ? 1.0f / 6.0f : 1.0f / 32.0f;
            m.by = float3(mad(half2, rw, -uv), mad(r, -zw.x, endZ)) * m.t;
            const float2 pix = size.xy * m.by.xy;
            const float ahead = rsqrt(mad(pix.x, pix.x, pix.y * pix.y));
            m.at = mad(m.by * (cb128_d[18].z != 0u ? 2.0f : 1.0f), ahead, float3(uv, zw.x * r));
            const float q = endZ - m.at.z;
            m.thick = max(abs(q), m.at.z - q);

            float2 where[4];
            float4 z;
            float4 t;
            [unroll]
            for (uint k = 0u; k < 4u; ++k)
            {
                const float3 c = mad(m.by, m.jitter, m.at);
                where[k] = c.xy;
                z[k] = c.z;
                t[k] = m.t;
                m.at += m.by;
                m.by *= m.grow;
                m.t *= m.grow;
            }
            const float4 s = float4(marched.SampleLevel(s4, where[0], 0.0f).x, marched.SampleLevel(s4, where[1], 0.0f).x,
                                    marched.SampleLevel(s4, where[2], 0.0f).x, marched.SampleLevel(s4, where[3], 0.0f).x);
            vis = after4(1.0f, s, z, t, m, m.wPos, byThickness, farM);

            [branch]
            if (twoPart)
            {
                const float2 goal = half2 * rw;
                const bool ask = 0.0f > t10.SampleLevel(s4, mad(goal - m.at.xy, m.jitter, m.at.xy), 0.0f).x;
                const uint bits = WaveActiveBitOr(ask ? 1u << slot : 0u);
                if (bits != 0u && WaveIsFirstLane())
                    InterlockedOr(gsGoOn, bits);
            }
        }
    }

    [branch]
    if (twoPart)
    {
        GroupMemoryBarrierWithGroupSync();
        if (((gsGoOn >> slot) & 1u) == 0u)
            m.t = -1.0f;    // no pixel of the wave asked
    }

    [branch]
    if (march)
    {
        Texture2D<float4> marched = ResourceDescriptorHeap[min(cb133_d[33].z & 0x7ffffffu, TITLE_LIMIT)];
        const float wPos = lateSeen ? m.wPos : 0.0f;
        [unroll]
        for (uint part = 0u; part < 2u; ++part)
        {
            [branch]
            if (vis != 0.0f && m.t > 0.0f)
            {
                float2 where[4];
                float4 z;
                float4 t;
                float3 last = 0.0f;
                [unroll]
                for (uint k = 0u; k < 4u; ++k)
                {
                    float3 c = mad(m.by, m.jitter, m.at);
                    // The console code goes from the 11th sample to the 12th in one step, which rounds in its own way.
                    if (part == 1u && k == 2u)
                        last = mad(m.grow * m.jitter, m.by, m.by) + m.at;
                    if (part == 1u && k == 3u && !twoPart)
                        c = last;
                    where[k] = c.xy;
                    z[k] = c.z;
                    t[k] = m.t;
                    m.at += m.by;
                    m.by *= m.grow;
                    m.t *= m.grow;
                }
                const float4 s = float4(marched.SampleLevel(s4, where[0], 0.0f).x, marched.SampleLevel(s4, where[1], 0.0f).x,
                                        marched.SampleLevel(s4, where[2], 0.0f).x, marched.SampleLevel(s4, where[3], 0.0f).x);
                vis = after4(vis, s, z, t, m, wPos, byThickness, farM);
            }
        }
        const float base = mad(vis - 1.0f, front, 1.0f);
        lit = saturate(mad(vis - base, fade, base)) * lit;
    }

    if (inside)
    {
        if (seen)
        {
            const float lift = asfloat(cb128_d[5].z);
            lit = mad(lift, 1.0f - lit, lit);
            colour = mad(lift, 1.0f - colour, colour);
        }
        u2[px] = sqrt(lit).xxxx;
        u1[px] = colour.xyzx;
    }

    if (WaveActiveAnyTrue(searched) && WaveIsFirstLane())
    {
        const uint2 tiles = (uint2(size.xy) + 15u) >> 4;
        const uint at = min((tiles.x * ((tile >> 8) & 255u) + (tile & 255u)) + ((tiles.y * tiles.x) << 1), 134217727u);
        u0[at] = asfloat(asuint(u0.Load(at).x) | 0x4000u).xxxx;
    }
}
