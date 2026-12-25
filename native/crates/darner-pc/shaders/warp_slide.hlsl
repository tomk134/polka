// Frame Warp's slide (src/render/warp/slide.rs): the picture as it is, whole pixels further to the right or to the left, and the frame's depth and
// movements gone with it for DLSS frame generation. Nothing turns, nothing bends, and no line goes up or down. The strip that a slide uncovers holds
// no picture: what is near that edge is stretched over it, up to its own last pixel.
//
//   dxc -T cs_6_0 -E picture -Fo warp_slide_picture.dxil warp_slide.hlsl
//   dxc -T cs_6_0 -E guides -Fo warp_slide_guides.dxil warp_slide.hlsl
//
// From Polka's framewarp/margin.rs and framewarp/guides.rs (GPL-3.0-or-later).
cbuffer Slide : register(b0) {
    // Of the picture, or of the part of the depth and the movements that is used.
    int2 size;
    // How far it went to the right, in its texels.
    float slid;
    // How far the frame before it did.
    float before;
    // What each movement gets for the difference, in the movements' own unit.
    float moved;
    // Texels to one of that unit.
    float unit;
};

// How much of a strip `over` wide is taken back `away` from its edge: all of it there, none eight times its width away (a twentieth of the picture at
// least), so that nothing is stretched by more than a fifth.
float eased(float away, float over, float wide) {
    float t = saturate(1.0 - away / max(0.05 * wide, 8.0 * over));
    return over * t * t * (3.0 - 2.0 * t);
}

// What that adds to the place the shown `x` is read from, `x - by`.
float held(float x, float by, float wide) {
    return eased(x, max(0.0, by), wide) - eased(wide - x, max(0.0, -by), wide);
}

Texture2D<float4> picture_in : register(t0);
RWTexture2D<float4> picture_out : register(u0);

// Between two pixels of a row, by a Catmull-Rom filter that stays within them, so that no edge rings.
float4 between(float x, int y) {
    float base = floor(x - 0.5);
    float f = x - 0.5 - base;
    float4 w = float4(f * (-0.5 + f * (1.0 - 0.5 * f)), 1.0 + f * f * (-2.5 + 1.5 * f), f * (0.5 + f * (2.0 - 1.5 * f)), f * f * (-0.5 + 0.5 * f));
    int4 at = clamp(int(base) + int4(-1, 0, 1, 2), 0, size.x - 1);
    float4 b = picture_in.Load(int3(at.y, y, 0));
    float4 c = picture_in.Load(int3(at.z, y, 0));
    float4 sum = picture_in.Load(int3(at.x, y, 0)) * w.x + b * w.y + c * w.z + picture_in.Load(int3(at.w, y, 0)) * w.w;
    return clamp(sum, min(b, c), max(b, c));
}

[numthreads(8, 8, 1)]
void picture(uint3 id : SV_DispatchThreadID) {
    int2 at = int2(id.xy);
    if (any(at >= size))
        return;
    float x = float(at.x) + 0.5;
    float off = held(x, slid, float(size.x));
    // (The slide is whole pixels: beyond the stretch each pixel is one of the picture's, untouched.)
    picture_out[at] = abs(off) < 0.01 ? picture_in.Load(int3(at.x - int(slid), at.y, 0)) : between(x - slid + off, at.y);
}

Texture2D<float> depth_in : register(t0);
Texture2D<float2> vectors_in : register(t1);
RWTexture2D<float> depth_out : register(u0);
RWTexture2D<float2> vectors_out : register(u1);

[numthreads(8, 8, 1)]
void guides(uint3 id : SV_DispatchThreadID) {
    int2 at = int2(id.xy);
    if (any(at >= size))
        return;
    float wide = float(size.x);
    float x = float(at.x) + 0.5;
    float now = held(x, slid, wide);
    // The nearest texel: a blend of two depths or movements belongs to neither.
    int3 from = int3(clamp(int(floor(x - slid + now)), 0, size.x - 1), at.y, 0);
    float2 v = vectors_in.Load(from);
    // Where the point stood in the picture shown before, which was stretched for its own slide. Each round leaves a fifth of the error at the most.
    float was = x - slid + now + v.x * unit + before;
    float then = was;
    for (uint i = 0; i < 4; i++)
        then = was - held(then, before, wide);
    float off = now - held(then, before, wide);
    depth_out[at] = depth_in.Load(from);
    vectors_out[at] = v + float2(moved + off / unit, 0.0);
}
