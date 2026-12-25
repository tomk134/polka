// What DLSS wants to know of a picture to take the noise out of its rays, made of the engine's own targets (src/render/rr.rs): from Darner, with
// what Polka's older layer adds: the water's surface, where mirrored things were a picture ago, the mask of pixels to trust less, a picture without
// broken numbers, and a pixel's surface for neural rendering. All in one pass, which reads each neighbourhood once.
//
//   dxc -T cs_6_0 -E main -Fo guides.dxil guides.hlsl
//
// EnvBRDFApprox2 is the one NVIDIA's guide for it gives (after Ray Tracing Gems, chapter 32).
cbuffer Constants : register(b0) {
    uint width;
    uint height;
    float nov;
    uint camera;
    float3 right;
    float scale_x;
    float3 up;
    float scale_y;
    float3 back;
    uint hit;
    float depth_scale;
    float depth_bias;
    // What a pixel is in the engine's numbers for movement, and the projection's scales a picture ago.
    float2 pixel_scale;
    float2 old_lens;
    uint flags;
    uint unused;
    // From the camera's axes now to those of a picture ago; w: how far it moved.
    float4 old_right;
    float4 old_up;
    float4 old_back;
};
// What there is besides the surfaces.
static const uint REACTIVE = 1u;
static const uint TRANSPARENCY = 2u;
// The picture may be written: broken numbers are taken out of it in its place.
static const uint IN_PLACE = 4u;
static const uint WATER = 8u;
// A camera of the picture before.
static const uint BEFORE = 16u;
// Neural rendering wants to know the surfaces.
static const uint SURFACE = 32u;

Texture2D<float4> albedo_in : register(t0);
Texture2D<float4> normals_in : register(t1);
Texture2D<float4> rough_in : register(t2);
Texture2D<float4> specular_in : register(t3);
Texture2D<float2> hit_in : register(t4);
Texture2D<uint> owner_in : register(t5);
Texture2D<float> depth_in : register(t6);
Texture2D<float4> picture_in : register(t7);
Texture2D<float> reactive_in : register(t8);
Texture2D<float> transparency_in : register(t9);
Texture2D<float2> motion_in : register(t10);
Texture2D<float4> water_in : register(t11);
Texture2D<float> water_depth_in : register(t12);
Texture2D<float2> water_hit_in : register(t13);
RWTexture2D<float4> albedo_out : register(u0);
RWTexture2D<float4> specular_out : register(u1);
RWTexture2D<float4> normals_out : register(u2);
RWTexture2D<float> hit_out : register(u3);
RWTexture2D<unorm float> mask_out : register(u4);
RWTexture2D<float2> motion_out : register(u5);
RWTexture2D<float4> picture : register(u6);
RWTexture2D<uint> surface_out : register(u7);

// Further than anything: what a ray that left the scene hit.
static const float FAR = 65504.0;
// Rougher surfaces than this mirror nothing whose movement could be told.
static const float MATTE = 0.65;

// Title G-buffer normal: x in the lower and y in the upper 12 bits of g | b << 8 | a << 16,
// each q / 2047.5 - 1, folded as an octahedron (its own programs write and read it so:
// shaders/replace/191ecaed66eea3b1, 17829ac71aab4e8d). The water's is packed alike.
float3 oct24(float3 gba) {
    uint3 b = (uint3)round(saturate(gba) * 255.0);
    uint p = b.x | (b.y << 8) | (b.z << 16);
    float2 e = float2((float)(p & 0xfff), (float)((p >> 12) & 0xfff)) / 2047.5 - 1.0;
    float3 n = float3(e, 1.0 - abs(e.x) - abs(e.y));
    float t = saturate(-n.z);
    n.x -= n.x >= 0.0 ? t : -t;
    n.y -= n.y >= 0.0 ? t : -t;
    return n;
}

float3 EnvBRDFApprox2(float3 SpecularColor, float alpha, float NoV) {
    NoV = abs(NoV);
    float4 X;
    X.x = 1.f;
    X.y = NoV;
    X.z = NoV * NoV;
    X.w = NoV * X.z;
    float4 Y;
    Y.x = 1.f;
    Y.y = alpha;
    Y.z = alpha * alpha;
    Y.w = alpha * Y.z;
    float2x2 M1 = float2x2(0.99044f, -1.28514f, 1.29678f, -0.755907f);
    float3x3 M2 = float3x3(1.f, 2.92338f, 59.4188f, 20.3225f, -27.0302f, 222.592f, 121.563f, 626.13f, 316.627f);
    float2x2 M3 = float2x2(0.0365463f, 3.32707f, 9.0632f, -9.04756f);
    float3x3 M4 = float3x3(1.f, 3.59685f, -1.36772f, 9.04401f, -16.3174f, 9.22949f, 5.56589f, 19.7886f, -20.2123f);
    float bias = dot(mul(M1, X.xy), Y.xy) * rcp(dot(mul(M2, X.xyw), Y.xyw));
    float scale = dot(mul(M3, X.xy), Y.xy) * rcp(dot(mul(M4, X.xzw), Y.xyw));
    bias *= saturate(SpecularColor.g * 50);
    return mad(SpecularColor, max(0, scale), max(0, bias));
}

// How far a ray went, as the engine's trace writes it: a negative number is one that left the scene, nought one nobody sent.
float gone(float d) {
    if (!isfinite(d)) {
        return 0.0;
    }
    return d < 0.0 || d >= FAR ? FAR : d;
}

float3 view_ray(uint2 pixel) {
    float2 ndc = float2(((float)pixel.x + 0.5) / width * 2.0 - 1.0, 1.0 - ((float)pixel.y + 0.5) / height * 2.0);
    return normalize(ndc.x / scale_x * right + ndc.y / scale_y * up - back);
}

// ---- The picture ----

// Light without the numbers no light has: one of those stays in the library's history and spreads.
float3 clean(float3 c) {
    return float3(isfinite(c.r) && c.r > 0.0 ? min(c.r, 65000.0) : 0.0,
        isfinite(c.g) && c.g > 0.0 ? min(c.g, 65000.0) : 0.0,
        isfinite(c.b) && c.b > 0.0 ? min(c.b, 65000.0) : 0.0);
}

float4 picture_at(int2 at) {
    return (flags & IN_PLACE) != 0u ? picture[at] : picture_in[at];
}

float light_at(int2 at) {
    return dot(clean(picture_at(at).rgb), float3(0.2126, 0.7152, 0.0722));
}

// How far a pixel is a lone spark, from the 3x3 around it: a bright one among bright ones (a sunlit wall, what a car's paint mirrors) keeps
// the pictures before it.
float spark(int2 id, float here) {
    if (here <= 4.0) {
        return 0.0;
    }
    float sum = 0.0;
    float count = 0.0;
    for (int y = -1; y <= 1; ++y) {
        for (int x = -1; x <= 1; ++x) {
            int2 q = id + int2(x, y);
            if ((x == 0 && y == 0) || any(q < 0) || q.x >= int(width) || q.y >= int(height)) {
                continue;
            }
            sum += light_at(q);
            count += 1.0;
        }
    }
    float contrast = saturate((here / max(sum / max(count, 1.0), 0.25) - 2.5) / 1.5);
    return saturate((here - 4.0) / 12.0) * 0.85 * contrast;
}

// How much of a pixel's past is to be left out: what the engine says of it, or a spark; and what is seen through.
float mask_at(uint2 id, float see_through) {
    float4 own = picture_at(id);
    float3 good = clean(own.rgb);
    if ((flags & IN_PLACE) != 0u && any(good != own.rgb)) {
        picture[id] = float4(good, isfinite(own.a) ? own.a : 1.0);
    }
    float mask = (flags & REACTIVE) != 0u ? saturate(reactive_in[id]) : spark(id, dot(good, float3(0.2126, 0.7152, 0.0722)));
    return max(mask, see_through);
}

// ---- Surfaces ----

// A pixel's surface for neural rendering (`neural.hlsl`, `surface_at`): the engine's material number in 5 bits, roughness in 8, reflectance in
// 6, how far it faces up in 6, and the square root of its albedo's light in 7.
uint packed(float number, float roughness, float3 reflectance, float upwards, float3 albedo) {
    float light = sqrt(saturate(dot(albedo, float3(0.2126, 0.7152, 0.0722))));
    float shine = saturate(max(reflectance.r, max(reflectance.g, reflectance.b)));
    return ((uint)round(saturate(number) * 255.0) & 31u) | ((uint)round(roughness * 255.0) << 5)
        | ((uint)round(shine * 63.0) << 13) | ((uint)round(saturate(upwards) * 63.0) << 19)
        | ((uint)round(light * 127.0) << 25);
}

// Whether water lies in front of what the surfaces' targets hold, which is the ground below it. The larger depth is the nearer.
bool water_at(int2 at, float behind, out float4 texel, out float depth) {
    texel = 0.0;
    depth = 0.0;
    if ((flags & WATER) == 0u) {
        return false;
    }
    texel = water_in[at];
    depth = water_depth_in[at];
    return any(texel.rgb) && ((uint)round(saturate(texel.a) * 255.0) & 63u) != 0u
        && depth > 0.0 && depth <= 1.0 && behind >= 0.0 && depth >= behind * 0.999;
}

float water_roughness(float4 texel) {
    return (float)((uint)round(saturate(texel.a) * 255.0) & 63u) / 63.0;
}

// How far the ray of a pixel of water went: one is sent for each pixel or for each four.
float water_hit(int2 at, bool around) {
    uint2 size;
    water_hit_in.GetDimensions(size.x, size.y);
    if (any(size == 0u)) {
        return 0.0;
    }
    int2 p = int2(uint2(at) * size / uint2(width, height));
    float d = gone(water_hit_in[p].x);
    if (d == 0.0 && around) {
        static const int2 offsets[8] = {
            int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1), int2(-1, -1), int2(1, -1), int2(-1, 1), int2(1, 1)
        };
        // (Beside the texture there is nought.)
        [loop] for (int i = 0; i < 8 && d == 0.0; ++i) {
            d = gone(water_hit_in[p + offsets[i]].x);
        }
    }
    return d;
}

// How far the ray of this very pixel went; nought if none was sent for it.
float own_hit(int2 at, bool full) {
    if (hit == 0u) {
        return 0.0;
    }
    int2 texel = full ? at : at / 2;
    uint of = owner_in[texel];
    if ((of & 0x20000000) != 0u || (!full && any(texel * 2 + int2((of >> uint2(24, 25)) & 1u) != at))) {
        return 0.0;
    }
    return gone(hit_in[texel].x);
}

groupshared uint tile_need_halo;
groupshared float sm_hit[144];
groupshared float sm_z[144];
groupshared float3 sm_n[144];
// Water has 2 added to it.
groupshared float sm_rough[144];

// ---- Where mirrored things were ----

// Of the distance behind the mirror one part of the camera's way counts: this. Of something endlessly far it is nought.
float nearness(float z, float along, float d) {
    return d >= FAR ? 0.0 : rcp(z + d * along);
}

// The mean over the neighbours that are of the same surface: a single ray's distance differs from pixel to pixel.
float mean_nearness(int2 local, float z, float3 n, float roughness, bool wet, float own, float along) {
    float sum = nearness(z, along, own);
    float count = 1.0;
    for (int y = -2; y <= 2; ++y) {
        for (int x = -2; x <= 2; ++x) {
            uint q = (uint)((local.y + y) * 12 + local.x + x);
            float d = sm_hit[q];
            float r = sm_rough[q];
            if ((x == 0 && y == 0) || !(d > 0.0) || (r >= 2.0) != wet || (wet ? r - 2.0 : r) >= MATTE) {
                continue;
            }
            if (dot(n, sm_n[q]) >= 0.95 && abs(sm_z[q] - z) <= 0.02 * z) {
                sum += nearness(z, along, d);
                count += 1.0;
            }
        }
    }
    return sum / count;
}

// How many pixels a point on `ray` came from, whose distance is one through `near`.
bool came_from(float3 ray, float near, float2 ndc, out float2 pixels) {
    float4 v = float4(ray, near);
    float3 then = float3(dot(old_right, v), dot(old_up, v), dot(old_back, v));
    pixels = 0.0;
    if (!(then.z < -0.0001)) {
        return false;
    }
    float2 ndc_then = then.xy * old_lens / -then.z;
    pixels = (ndc_then - ndc) * float2(0.5, -0.5) * float2(width, height);
    return all(isfinite(pixels));
}

// Where what a pixel mirrors was a picture ago, in the engine's numbers: the point behind a flat mirror. `surface`, how the surface moved, is
// the answer for rough ones, for what is seen through, and for mirrors that move themselves (a car's: the engine's number for them is not the
// camera's).
float2 mirrored(uint2 p, int2 local, float2 surface, float z, float3 n, float roughness, bool wet, float own, float see_through) {
    if ((flags & BEFORE) == 0u || roughness >= MATTE || !(own > 0.0) || !(z > 0.0) || !isfinite(z) || (!wet && see_through > 0.1)) {
        return surface;
    }
    float2 ndc = (float2(p) + 0.5) / float2(width, height) * float2(2, -2) + float2(-1, 1);
    float3 ray = float3(ndc / float2(scale_x, scale_y), -1.0);
    float as_surface = saturate((roughness - 0.45) / 0.20);
    float2 pixels;
    // (Over water the engine's number may be that of the ground below.)
    if (!wet) {
        if (!came_from(ray, rcp(z), ndc, pixels)) {
            return surface;
        }
        as_surface = max(as_surface, smoothstep(0.75, 1.25, length(pixels - surface * pixel_scale)));
        if (as_surface >= 1.0) {
            return surface;
        }
    }
    if (!came_from(ray, mean_nearness(local, z, n, roughness, wet, own, rsqrt(dot(ray, ray))), ndc, pixels)) {
        return surface;
    }
    float2 moved = pixels / pixel_scale;
    if (!all(isfinite(moved)) || any(abs(moved) > 65504.0)) {
        return surface;
    }
    return lerp(moved, surface, as_surface);
}

[numthreads(8, 8, 1)]
void main(uint3 gid : SV_GroupID, uint3 gtid : SV_GroupThreadID, uint3 id : SV_DispatchThreadID) {
    uint corner = gtid.y * 8u + gtid.x;
    if (corner == 0u) {
        tile_need_halo = 0u;
    }
    GroupMemoryBarrierWithGroupSync();

    bool in_bounds = id.x < width && id.y < height;
    float4 normal_texel = 0.0;
    float4 albedo = 0.0;
    float3 specular = 0.0;
    bool is_unwritten = false;
    float3 n = float3(0.0, 0.0, 1.0);
    float length_squared = 0.0;
    float n_dot_v = nov;
    float depth_tol = 0.1;
    float z = 0.0;
    float roughness = 1.0;
    float hit_distance = 0.0;
    bool hit_valid = false;
    bool need_halo = false;
    float see_through = 0.0;
    float4 water = 0.0;
    bool wet = false;
    uint2 grid = uint2(0, 0);
    hit_in.GetDimensions(grid.x, grid.y);
    bool full = all(grid == uint2(width, height));

    if (in_bounds) {
        see_through = (flags & TRANSPARENCY) != 0u ? saturate(transparency_in[id.xy]) : 0.0;
        mask_out[id.xy] = mask_at(id.xy, see_through);
        normal_texel = normals_in[id.xy];
        albedo = albedo_in[id.xy];
        specular = specular_in[id.xy].rgb;
        float depth = depth_in[id.xy];
        float water_depth;
        wet = water_at(id.xy, depth, water, water_depth);
        // A texel no G-buffer shader wrote (the sky; the targets are cleared to zero): the values
        // NVIDIA asks for there, not what zero decodes to.
        is_unwritten = !any(normal_texel.rgb) && !any(albedo.rgb) && !any(specular);
        if (!is_unwritten) {
            n = oct24(normal_texel.gba);
            length_squared = dot(n, n);
            n = length_squared > 1e-12 ? n * rsqrt(length_squared) : float3(0.0, 0.0, 1.0);
            roughness = 1.0 - saturate(rough_in[id.xy].r);
            float3 x2 = specular * specular;
            specular = x2 * (2.0 - x2);
        }
        if ((flags & SURFACE) != 0u) {
            surface_out[id.xy] = is_unwritten ? 0u : packed(albedo.a, roughness, specular, n.z, albedo.rgb);
        }
        if (wet) {
            // Water has no colour of its own here: all of its light is mirrored or comes from below.
            n = normalize(oct24(water.rgb));
            roughness = water_roughness(water);
            albedo = 0.0;
            specular = 0.02;
            is_unwritten = false;
            depth = water_depth;
            hit_distance = water_hit(id.xy, true);
        }
        if (!is_unwritten) {
            // N·V: the pixel's view ray from the title's camera (its axes in world space, the view
            // looking down -z, and the projection's scales), which needs no depth; `nov` without it.
            if (camera != 0) {
                n_dot_v = saturate(dot(n, -view_ray(id.xy)));
            }
            depth_tol = 0.01 / max(n_dot_v, 0.1);
            z = depth_scale / (depth + depth_bias);
            hit_valid = !wet && hit != 0 && length_squared > 1e-12;
            if (hit_valid && full && isfinite(z) && z > 0.0) {
                bool traced = (owner_in[id.xy] & 0x20000000) == 0;
                if (traced) {
                    hit_distance = any(normal_texel.rgb) ? gone(hit_in[id.xy].x) : 0.0;
                    need_halo = hit_distance == 0.0;
                }
            }
        }
    }

    // (The neighbours are also asked how far what they mirror is.)
    bool with_neighbours = in_bounds && !is_unwritten && (flags & BEFORE) != 0u && roughness < MATTE && (wet || hit_valid);
    if (need_halo || with_neighbours) {
        tile_need_halo = 1u;
    }
    GroupMemoryBarrierWithGroupSync();

    // Tiles with a reflective pixel without a hit, or one whose neighbours are to be asked, cooperatively cache the 12x12 halo of traced
    // distances, linear depths, unit normals and roughness in groupshared memory.
    if (tile_need_halo != 0u) {
        int2 tile_base = int2(gid.xy) * 8 - 2;
        for (uint idx = corner; idx < 144u; idx += 64u) {
            uint ty = idx / 12u;
            uint tx = idx - ty * 12u;
            int2 at = tile_base + int2(tx, ty);
            float sh = 0.0;
            float sz = 0.0;
            float3 sn = 0.0;
            float sr = 1.0;
            if (at.x >= 0 && at.y >= 0 && at.x < int(width) && at.y < int(height)) {
                float depth = depth_in[at];
                float4 over;
                float over_depth;
                bool over_water = water_at(at, depth, over, over_depth);
                float d = over_water ? water_hit(at, false) : own_hit(at, full);
                if (d > 0.0) {
                    float oz = depth_scale / ((over_water ? over_depth : depth) + depth_bias);
                    float4 nt = normals_in[at];
                    if (isfinite(oz) && oz > 0.0 && (over_water || any(nt.rgb))) {
                        float3 on = oct24(over_water ? over.rgb : nt.gba);
                        float ol = dot(on, on);
                        if (ol > 1e-12) {
                            sh = d;
                            sz = oz;
                            sn = on * rsqrt(ol);
                            // (How smooth it is lies in the same texture as the way it faces.)
                            sr = over_water ? 2.0 + water_roughness(over) : 1.0 - saturate(nt.r);
                        }
                    }
                }
            }
            sm_hit[ty * 12u + tx] = sh;
            sm_z[ty * 12u + tx] = sz;
            sm_n[ty * 12u + tx] = sn;
            sm_rough[ty * 12u + tx] = sr;
        }
        GroupMemoryBarrierWithGroupSync();
    }

    if (!in_bounds) {
        return;
    }
    float2 surface = motion_in[id.xy];
    surface = all(isfinite(surface)) && all(abs(surface) <= 65504.0) ? surface : 0.0;
    if (is_unwritten) {
        albedo_out[id.xy] = float4(0.5, 0.5, 0.5, 1.0);
        specular_out[id.xy] = float4(0.0, 0.0, 0.0, 1.0);
        normals_out[id.xy] = float4(0.0, 0.0, 0.0, 0.0);
        hit_out[id.xy] = FAR;
        motion_out[id.xy] = surface;
        return;
    }

    int2 local = int2(gtid.xy) + int2(2, 2);
    if (need_halo) {
        const int2 offsets[24] = {
            int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1),
            int2(-1, -1), int2(-1, 1), int2(1, -1), int2(1, 1),
            int2(-2, 0), int2(2, 0), int2(0, -2), int2(0, 2),
            int2(-2, -1), int2(-2, 1), int2(2, -1), int2(2, 1),
            int2(-1, -2), int2(1, -2), int2(-1, 2), int2(1, 2),
            int2(-2, -2), int2(-2, 2), int2(2, -2), int2(2, 2)
        };
        float best = 32.0;
        [loop]
        for (uint i = 0u; i < 24u; ++i) {
            if (i == 8u && hit_distance > 0.0) {
                break;
            }
            int2 at = local + offsets[i];
            float sh = sm_hit[at.y * 12u + at.x];
            if (!(sh > 0.0) || sm_rough[at.y * 12u + at.x] >= 2.0) {
                continue;
            }
            float2 delta = float2(offsets[i]);
            float separation = dot(delta, delta);
            float oz = sm_z[at.y * 12u + at.x];
            if (separation >= best || abs(z - oz) > depth_tol * min(z, oz)) {
                continue;
            }
            if (dot(n, sm_n[at.y * 12u + at.x]) > 0.95) {
                hit_distance = sh;
                best = separation;
            }
        }
    } else if (hit_valid && !full && isfinite(z) && z > 0.0) {
        const int2 offsets[9] = {
            int2(0, 0),
            int2(-1, 0), int2(1, 0), int2(0, -1), int2(0, 1),
            int2(-1, -1), int2(-1, 1), int2(1, -1), int2(1, 1)
        };
        float best = 32.0;
        [loop]
        for (uint i = 0u; i < 9u; ++i) {
            int2 sample_pos = int2(id.xy / 2) + offsets[i];
            if (any(sample_pos < 0) || any(sample_pos >= int2(grid))) {
                continue;
            }
            float distance = gone(hit_in[sample_pos].x);
            uint packed_owner = owner_in[sample_pos];
            uint2 owner = uint2(sample_pos * 2) + ((packed_owner >> uint2(24, 25)) & 1);
            bool traced = (packed_owner & 0x20000000) == 0;
            if (!traced || any(owner >= uint2(width, height)) || distance == 0.0) {
                continue;
            }
            float2 delta = float2(owner) - float2(id.xy);
            float separation = dot(delta, delta);
            float owner_z = depth_scale / (depth_in[owner] + depth_bias);
            if (separation >= best || !isfinite(owner_z) || owner_z <= 0.0
                    || abs(z - owner_z) > depth_tol * min(z, owner_z)) {
                continue;
            }
            float4 owner_texel = normals_in[owner];
            float3 owner_n = oct24(owner_texel.gba);
            float owner_length = dot(owner_n, owner_n);
            if (any(owner_texel.rgb) && owner_length > 1e-12 && dot(n, owner_n) > 0.95 * sqrt(owner_length)) {
                hit_distance = distance;
                best = separation;
                if (i == 0u) {
                    break;
                }
            }
        }
    }
    hit_out[id.xy] = hit_distance;
    motion_out[id.xy] = with_neighbours ? mirrored(id.xy, local, surface, z, n, roughness, wet, hit_distance, see_through) : surface;
    specular = EnvBRDFApprox2(specular, roughness * roughness, n_dot_v);
    albedo_out[id.xy] = float4(albedo.rgb, 1.0);
    specular_out[id.xy] = float4(specular, 1.0);
    normals_out[id.xy] = float4(n, roughness);
}
