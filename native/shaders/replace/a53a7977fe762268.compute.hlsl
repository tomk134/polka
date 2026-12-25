// CS_IrradianceCache_Shade (a53a7977fe762268), for a card with waves of 32.
// Turned back into HLSL from the listing of the pack's program (pack.ll) by a script (a53a7977fe762268/tools), so most names are the listing's own (v = value, p = value
// that comes from more than one side). Changed against the pack:
//  - the console's "any lane of the wave" branches are branches of each thread by itself, and what a thread does not need is not worked out
//  - the lamps: each thread goes through its own light bits, not through those of the whole wave (localLights, written by hand): reach, cone and side are tested first,
//    the rest of a lamp is only loaded when it can count
//  - the counter in u1: one addition per wave and one barrier in place of the exchanges between all threads
ByteAddressBuffer r128 : register(t128, space1);
ByteAddressBuffer r129 : register(t129, space1);
ByteAddressBuffer r130 : register(t130, space1);
ByteAddressBuffer r131 : register(t131, space1);
ByteAddressBuffer r132 : register(t132, space1);
ByteAddressBuffer r133 : register(t133, space1);
ByteAddressBuffer r252 : register(t252, space1);
ByteAddressBuffer t0 : register(t0, space2);
ByteAddressBuffer t1 : register(t1, space2);
ByteAddressBuffer t2 : register(t2, space2);
ByteAddressBuffer t3 : register(t3, space2);
ByteAddressBuffer t4 : register(t4, space2);
ByteAddressBuffer t5 : register(t5, space2);
ByteAddressBuffer t6 : register(t6, space2);
Buffer<float4> t7 : register(t7, space2);
Texture2D<float4> t8 : register(t8, space2);
Texture3D<uint4> t9 : register(t9, space2);
Buffer<float4> t10 : register(t10, space2);
Buffer<float4> t11 : register(t11, space2);
Texture2D<float4> t12 : register(t12, space2);
Texture2DArray<float4> t13 : register(t13, space2);
Buffer<float4> t14 : register(t14, space2);
Buffer<float4> t15 : register(t15, space2);
Texture2D<float4> t16 : register(t16, space2);
Texture2D<float4> t17 : register(t17, space2);
Texture2D<float4> t18 : register(t18, space2);
Texture2D<float4> t19 : register(t19, space2);
Texture2D<float4> t20 : register(t20, space2);
Texture1D<float4> t21 : register(t21, space2);
Texture2D<float4> t22 : register(t22, space2);
Texture2DArray<float4> t23 : register(t23, space2);
Texture2D<float4> t24 : register(t24, space2);
Buffer<float4> t25 : register(t25, space2);
TextureCube<float4> t26 : register(t26, space2);
TextureCube<float4> t27 : register(t27, space2);
Texture2D<float4> t28 : register(t28, space2);
Texture2D<float4> t29 : register(t29, space2);
Texture2D<float4> t30 : register(t30, space2);
Texture2D<float4> t31 : register(t31, space2);
Texture2D<float4> t32 : register(t32, space2);
TextureCube<float4> t33 : register(t33, space2);
Texture2D<float4> t34 : register(t34, space2);
Texture2D<float4> t35 : register(t35, space2);
Texture2D<float4> t36 : register(t36, space2);
Texture2D<float4> t37 : register(t37, space2);
Texture2D<float4> t38 : register(t38, space2);
Texture2D<float4> t39 : register(t39, space2);
Texture2D<float4> t40 : register(t40, space2);
Texture2D<float4> t41 : register(t41, space2);
Texture2D<float4> t42 : register(t42, space2);
Texture2D<float4> t43 : register(t43, space2);
Buffer<float4> t44 : register(t44, space2);
Texture2D<float4> t45 : register(t45, space2);
Texture2DArray<float4> t46 : register(t46, space2);
RWTexture2D<float4> u0 : register(u0, space2);
RWBuffer<float4> u1 : register(u1, space2);
cbuffer c_b0 : register(b0, space0) { uint4 b0[3]; };
cbuffer c_b128 : register(b128, space1) { uint4 b128[4096]; };
cbuffer c_b129 : register(b129, space1) { uint4 b129[4096]; };
cbuffer c_b130 : register(b130, space1) { uint4 b130[4096]; };
cbuffer c_b131 : register(b131, space1) { uint4 b131[4096]; };
cbuffer c_b132 : register(b132, space1) { uint4 b132[4096]; };
cbuffer c_b133 : register(b133, space1) { uint4 b133[4096]; };
cbuffer c_b134 : register(b134, space1) { uint4 b134[4096]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
SamplerState s2 : register(s2, space0);
SamplerState s3 : register(s3, space0);
SamplerComparisonState s4 : register(s4, space0);
SamplerState s5 : register(s5, space0);
SamplerState s6 : register(s6, space0);
groupshared uint lds[1];

// The local lights of the hit's cell of the light grid, one light a turn (every lane its own): each light's words loaded once, and what is out of reach, outside its
// cone or behind it is left before its planes, its shadow and its pictures are fetched (its light is exactly 0).
void localLights(uint4 v4, float3 at, float3 n, uint v545, uint v554, uint v8117, float v824, float p874, uint p875, float p876, float3 thick, float much, uint p8188, uint p8189, uint v8167,
                 inout float p8431, inout float p8432, inout float p8433) {
    const float v766 = at.x, v768 = at.y, v762 = at.z, p538 = n.x, p537 = n.y, p536 = n.z; const uint v171 = (v4.y >> 24u) & 12u; const bool v551 = 8189u != v545, v1984 = false;
    const float v8393 = (-1.442695) * thick.y, v8414 = (-1.442695) * thick.x, v8417 = (-1.442695) * thick.z, v8399 = 1.0 - asfloat(v554), v8404 = (5e-05f) * asfloat(v8117), v8409 = 0.25 * asfloat(v8117);
    const bool v8388 = 16u == p875, v8390 = 0.0 < p874, v8397 = 8190u == v545, v8408 = 0u != p875, v8413 = 0.0 < v824; const float v8421 = 0.95492953 * p874, v8426 = 0.31830987 * p876;
    // one light a turn: the first word says which of the seven others hold bits
    uint word = p8188, others = p8189 & 0x7fu, base = 0xfffffff8u;
    [loop] for (uint turn = 0u; turn < 264u; turn++) {
        [branch] if (word == 0u) {
            if (others == 0u) break;
            uint w = firstbitlow(others) + 1u; others &= others - 1u;
            word = asuint(t10[min(w + v8167, 0x7ffffffu)].x); base = (w << 5u) - 8u;
            if (word == 0u) continue;
        }
        uint bit = firstbitlow(word); word &= word - 1u;
        uint v8533 = (base + bit) << 9u, v8536 = (v4.y >> 28u) & 12u, v8550 = v8533 + v8536;
        float4 A = t0.Load<float4>(v8550), B = t0.Load<float4>(v8550 + 16u), v8541 = t0.Load<float4>(v8550 + 32u);
        [branch] if ((asuint(B.z) & 131072u) != 0u) continue;
        uint v9213 = asuint(B.z) >> 30u;
        float v8570 = A.y - v768;
        float v8572 = A.x - v766;
        float v8574 = A.z - v762;
        float v8593 = mad(v8574, v8574, mad(v8572, v8572, v8570 * v8570));
        float v8568 = f16tof32(asuint(B.y) >> 16u);
        float v8577 = f16tof32(asuint(B.y));
        float v8585 = f16tof32(asuint(B.z));
        float v8595 = rsqrt(max(mad(v8585, v8585, mad(v8577, v8577, v8568 * v8568)), 1.1754944e-38f));
        float v8599 = rsqrt(max(v8593, 1.1754944e-38f));
        float v8601 = v8595 * v8585;
        float v8603 = v8595 * v8577;
        float v8605 = v8595 * v8568;
        float v8617 = v8599 * v8574;
        float v8618 = v8599 * v8570;
        float v8620 = v8599 * v8572;
        // out of reach, outside its cone, behind it: its light is 0 whatever else it has
        float reach = f16tof32(asuint(A.w)) * v8593;
        bool none = and(v9213 != 2u, saturate(mad(-reach, reach, 1.0)) == 0.0);
        none = or(none, and(v9213 == 1u, saturate(mad(saturate(mad(-v8601, v8617, mad(v8603, -v8620, -(v8605 * v8618)))), f16tof32(asuint(B.w)), f16tof32(asuint(B.w) >> 16u))) == 0.0));
        none = or(none, and(v9213 == 3u, !((-0.0) > mad(v8574, v8601, mad(v8572, v8603, v8570 * v8605)))));
        [branch] if (none) continue;
        float4 D = t0.Load<float4>(v8550 + 48u), E = t0.Load<float4>(v8550 + 96u);
        [branch] if (((asuint(E.w) >> 24u) & 1u) != 0u) continue;
        uint v8840 = asuint(E.z) >> 16u;
        bool v8847 = and(v8840 != 8189u, and(v8840 != 8191u, v8840 != 0u));
        uint v9225 = (asuint(B.x) >> 9u) & 511u;
        [branch] if (and(!v8397, and(v8840 != v545, or(v8847, v551)))) { // the light's room is not this one's: only what comes through
            if (select(511u == v9225, select(v8847, true, v551), ((asuint(E.w) >> 25u) & 1u) != 0u)) continue;
            if (0.99 >= (0.003921569 * ((float)(asuint(E.x) >> 24u)))) continue;
            float v8881 = t1.Load<float>((v9225 * 136u) + ((v4.y >> 26u) & 12u));
            if (((asuint(v8881) >> 7u) & 1u) == 0u) continue;
        }
        uint v8703 = select((1u & (asuint(B.z) >> 20u)) == 1u, v554, 0x3f800000u);
        float p8819 = asfloat(select((1u & (asuint(B.z) >> 21u)) == 1u, asuint(asfloat(v8703) * v8399), v8703));
        [branch] if ((asuint(B.z) & 0x1000000u) != 0u) {
            float p8805 = 1.0;
            uint planes = asuint(D.w) >> 24u;
            [loop] for (uint k = 0u; k < planes; k++) {
                float4 q = t0.Load<float4>(v8550 + 160u + 32u * (k < 8u ? k : 0u));
                float in_ = saturate(mad(-v8574, q.z, mad(-v8572, q.x, -v8570 * q.y)) + q.w);
                p8805 = (in_ * in_) * p8805;
            }
            p8819 = select((1u & (asuint(B.z) >> 27u)) == 1u, 1.0 - p8805, p8805) * p8819;
        }
        float p9205 = (f16tof32(32736u & (asuint(B.x) >> 17u)) * p8819) * saturate((1.0 / max(0.0001, v8404)) * f16tof32(asuint(v8541.w)));
        [branch] if (!or(0.0 < p9205, 0.0 > p9205)) continue;
        float p9442 = 1.0;
        [branch] if (v9225 != 511u) {
            float p9428;
            uint v9231 = v9225 * 136u;
            uint v9236 = (v4.y >> 26u) & 12u;
            uint v9237 = v9231 + v9236;
            float v9238 = t1.Load<float>(v9237);
            bool v9241 = and(0.0 >= mad(p536, v8617, mad(p538, v8620, p537 * v8618)), v8408);
            [branch] if ((asuint(v9238) & 3u) == 3u) { // 9229
                float4 v9358 = t1.Load<float4>((v9231 + 48u) + v9236);
                float3 v9364 = t2.Load<float3>(220u + v171);
                float4 v9369 = t1.Load<float4>((v9231 + 16u) + v9236);
                float4 v9376 = t1.Load<float4>((v9231 + 32u) + v9236);
                float v9385 = t1.Load<float>((v9231 + 4u) + v9236);
                float v9389 = v9364.y + (v9358.z + v768);
                float v9390 = v9364.x + (v9358.y + v766);
                float v9391 = v9364.z + (v9358.w + v762);
                float3 v9401 = t1.Load<float3>((v9231 + 92u) + v9236);
                float v9406 = 1.0 / mad(v9358.x, v9391, mad(v9376.z, v9390, v9376.w * v9389));
                float v9407 = mad(v9369.z, v9391, mad(v9369.x, v9390, v9369.y * v9389));
                float v9408 = mad(v9376.y, v9391, mad(v9369.w, v9390, v9376.x * v9389));
                Texture2D<float4> h9424 = ResourceDescriptorHeap[NonUniformResourceIndex(asuint(v9385) & 0x7ffffffu)];
                float v9425 = h9424.SampleCmpLevelZero(s4, float2(mad(select(v9407 == 0.0, 0.0, v9407 * v9406), -0.5, 0.5), mad(select(v9408 == 0.0, 0.0, v9408 * v9406), 0.5, 0.5)), mad(v9401.x, sqrt(mad(v9391, v9391, mad(v9390, v9390, v9389 * v9389))) - select(v9241, 0.075, 0.0), -v9401.z));
                p9428 = v9425;
            } else {
                float3 v9248 = t1.Load<float3>(v9237 + 92u);
                float4 v9251 = t1.Load<float4>((v9231 + 48u) + v9236);
                float3 v9258 = t2.Load<float3>(220u + v171);
                float4 v9264 = t1.Load<float4>((v9231 + 16u) + v9236);
                float4 v9271 = t1.Load<float4>((v9231 + 32u) + v9236);
                float v9279 = v9258.y + (v9251.z + v768);
                float v9280 = v9258.x + (v9251.y + v766);
                float v9281 = v9258.z + (v9251.w + v762);
                float v9290 = mad(v9264.z, v9281, mad(v9264.x, v9280, v9264.y * v9279));
                float v9291 = mad(v9271.y, v9281, mad(v9264.w, v9280, v9271.x * v9279));
                float v9292 = mad(v9251.x, v9281, mad(v9271.z, v9280, v9271.w * v9279));
                float v9295 = mad(v9292, v9292, mad(v9291, v9291, v9290 * v9290));
                float v9297 = rsqrt(max(v9295, 1.1754944e-38f));
                float v9300 = (-v9290) * v9297;
                float v9302 = (-v9291) * v9297;
                float v9304 = (-v9292) * v9297;
                float v9307 = abs(v9300);
                float v9308 = abs(v9302);
                float v9309 = abs(v9304);
                bool v9312 = and(v9309 >= v9307, v9309 >= v9308);
                bool v9313 = v9308 >= v9307;
                bool v9314 = v9304 < 0.0;
                bool v9315 = v9302 < 0.0;
                bool v9316 = v9300 < 0.0;
                float v9325 = -v9302;
                float v9326 = -v9304;
                float v9333 = t1.Load<float>((v9231 + 4u) + v9236);
                float v9338 = 1.0 / abs(select(v9312, v9304, select(v9313, v9302, v9300)) * 2.0);
                Texture2DArray<float4> h9350 = ResourceDescriptorHeap[NonUniformResourceIndex(asuint(v9333) & 0x7ffffffu)];
                float v9351 = h9350.SampleCmpLevelZero(s4, float3(mad(v9338, select(v9312, select(v9314, -v9300, v9300), select(v9313, v9300, select(v9316, v9304, v9326))), 0.5), mad(v9338, select(v9312, v9325, select(v9313, select(v9315, v9326, v9304), v9325)), 0.5), (float)(((uint)select(v9312, select(v9314, 5.0, 4.0), select(v9313, select(v9315, 3.0, 2.0), select(v9316, 1.0, 0.0)))) >> ((asuint(v9238) >> 6u) & 1u))), mad(v9248.x, sqrt(v9295) - select(v9241, 0.075, 0.0), -v9248.z));
                p9428 = v9351;
            }
            float v9434 = E.x;
            p9442 = mad(0.003921569 * ((-1.0) + p9428), (float)(asuint(v9434) >> 24u), 1.0);
        }
        float2 v9447 = E.xy;
        float v9454 = mad(0.003921569 * ((-1.0) + p9442), (float)(asuint(v9447.x) >> 24u), 1.0) * p9205;
        [branch] if (!or(0.0 < v9454, 0.0 > v9454)) continue;
        float v8565 = f16tof32(asuint(v8541.x) >> 16u);
        float v8575 = f16tof32(asuint(v8541.x));
        float v8583 = f16tof32(asuint(v8541.y));
        float v8589 = f16tof32(asuint(v8541.w) & 65535u);
        float v8591 = rsqrt(max(mad(v8583, v8583, mad(v8575, v8575, v8565 * v8565)), 1.1754944e-38f));
        float v8592 = f16tof32(asuint(v8541.w) >> 16u);
        float v8596 = v8591 * v8575;
        float v8597 = v8591 * v8583;
        float v8600 = v8591 * v8565;
        float v8607 = sqrt(v8593);
        float v8612 = mad(v8597, v8605, -(v8600 * v8601));
        float v8614 = mad(v8596, v8601, -(v8597 * v8603));
        float v8616 = mad(v8600, v8603, -(v8596 * v8605));
        float p10707, p10708, p10709, p10710, p10711; uint p10705;
        float p10522, p10523, p10525, p10526, p10527, p10528, p10529, p10530, p10531, p10532, p10603, p10604, p10605, p10660, p10661, p10662;
        float v9465 = f16tof32(asuint(v8541.w));
        float v9466 = v9465 * v9465;
        float v9469 = mad(v8574, v8601, mad(v8572, v8603, v8570 * v8605));
        float v9470 = mad(p536, v8617, mad(p538, v8620, p537 * v8618));
        float v9471 = 0.0 - v9469;
        float4 v9474 = D;
        float4 v9484 = t0.Load<float4>(min((v8533 + 80u) + v8536, 0x7fffffc0u));
        uint v9492 = asuint(v9474.x) & 0xffffffu;
        bool v9493 = v9492 != 0u;
        uint v9494 = asuint(v9484.x) >> 16u;
        float v9496 = f16tof32(asuint(v9474.w) & 65535u);
        float4 v9499 = t0.Load<float4>(min(v8550 + 64u, 0x7fffffc0u));
        uint v9502 = asuint(v9499.w) & 0xffffffu;
        bool v9503 = v9502 != 0u;
        float v9508 = B.x;
        float3 v9514 = t0.Load<float3>(min((v8533 + 112u) + v8536, 0x7fffffc0u));
        float v9523 = (float)((asuint(v9508) >> 18u) & 15u);
        float v9526 = f16tof32(asuint(v9514.z) & 65535u);
        float v9527 = f16tof32(asuint(v9514.z) >> 16u);
        uint v9528 = asuint(v9514.y) >> 16u;
        [branch] if (v9213 != 1u) { // 9460
            float v10087, v10088, v10089, v10090, v10093, v10094, v10095, v10096, v10099, v10105, v10107, v10108, v10109, v10111, v10112, v10113;
            float v10114, v10115, v10116, p10074, p10075, p10076, p10077, p10078, p10079, p10080, p10082, p10083, p10084, p10085, p10086;
            uint4 v10091;
            uint v10097;
            bool v10098, v10100, v10101, v10102, v10103, v10104, v10106, v10110;
            float4 v10117;
            [branch] if (v9213 != 0u) { // 9711
                [branch] if (v9213 != 2u) { // 9867
                    float p10511, p10513, p10514, p10515, p10516, p10517, p10518, p10519, p10520;
                    [branch] if ((-0.0) > v9469) { // 10121
                        float p10483, p10484, p10485;
                        float v10130 = -v8572;
                        float v10141 = -v8574;
                        float v10142 = mad(v10141, v8597, mad(v10130, v8596, -(v8570 * v8600)));
                        float v10143 = mad(v10141, v8616, mad(v10130, v8612, -(v8570 * v8614)));
                        float v10145 = mad(v8597, v8589, -(v8616 * v8592));
                        bool v10148 = 0.0 <= v10142;
                        float v10149 = -v10143;
                        float v10150 = -v8570;
                        float v10155 = mad(v8596, v8589, -(v8612 * v8592));
                        float v10159 = mad(v8600, v8589, -(v8614 * v8592));
                        float v10162 = mad(-v8614, v8592, mad(v8589, -v8600, v8570));
                        float v10163 = -select(v10148, v8589, -v8589);
                        float v10164 = mad(v10163, v8600, mad(v10149, v8614, v10150));
                        float v10165 = mad(v10163, v8596, mad(v10149, v8612, v10130));
                        float v10166 = mad(v10163, v8597, mad(v10149, v8616, v10141));
                        float v10167 = v10159 + v8570;
                        float v10170 = mad(-v8612, v8592, mad(v8589, -v8596, v8572));
                        float v10172 = -v10142;
                        float v10175 = v10145 + v8574;
                        float v10176 = v8574 - v10145;
                        float v10177 = v10155 + v8572;
                        float v10181 = mad(-v8616, v8592, mad(v8589, -v8597, v8574));
                        float v10183 = mad(v8614, v8592, mad(v8600, v8589, v8570));
                        float v10186 = rsqrt(max(mad(v10166, v10166, mad(v10165, v10165, v10164 * v10164)), 1.1754944e-38f));
                        bool v10187 = 0.0 <= v10143;
                        float v10191 = mad(v8612, v8592, mad(v8596, v8589, v8572));
                        float v10194 = rsqrt(max(mad(v10181, v10181, mad(v10170, v10170, v10162 * v10162)), 1.1754944e-38f));
                        float v10195 = mad(v8616, v8592, mad(v8597, v8589, v8574));
                        float v10202 = -select(v10187, v8592, -v8592);
                        float v10203 = mad(v10202, v8614, mad(v10172, v8600, v10150));
                        float v10205 = v8570 - v10159;
                        float v10206 = mad(v10202, v8612, mad(v10172, v8596, v10130));
                        float v10211 = rsqrt(max(mad(v10175, v10175, mad(v10177, v10177, v10167 * v10167)), 1.1754944e-38f));
                        float v10212 = v10194 * v10170;
                        float v10213 = mad(v10202, v8616, mad(v10172, v8597, v10141));
                        float v10215 = v10194 * v10181;
                        float v10217 = rsqrt(max(mad(v10195, v10195, mad(v10191, v10191, v10183 * v10183)), 1.1754944e-38f));
                        float v10218 = v8572 - v10155;
                        float v10221 = v10194 * v10162;
                        float v10222 = v10211 * v10175;
                        float v10223 = v10211 * v10167;
                        float v10224 = v10211 * v10177;
                        float v10230 = rsqrt(max(mad(v10213, v10213, mad(v10206, v10206, v10203 * v10203)), 1.1754944e-38f));
                        float v10232 = v10217 * v10195;
                        float v10234 = mad(v10224, v10215, -(v10222 * v10212));
                        float v10237 = mad(v10222, v10221, -(v10223 * v10215));
                        float v10238 = v10217 * v10191;
                        float v10239 = v10217 * v10183;
                        float v10242 = rsqrt(max(mad(v10176, v10176, mad(v10218, v10218, v10205 * v10205)), 1.1754944e-38f));
                        float v10245 = mad(v10223, v10212, -(v10224 * v10221));
                        float v10248 = mad(v10186 * v10166, v8597, mad(v10186 * v10165, v8596, (v10186 * v10164) * v8600));
                        float v10250 = mad(v10238, v10222, -(v10232 * v10224));
                        float v10255 = v10242 * v10176;
                        float v10257 = mad(v10232, v10223, -(v10239 * v10222));
                        float v10260 = rsqrt(max(mad(v10245, v10245, mad(v10237, v10237, v10234 * v10234)), 1.1754944e-38f));
                        float v10263 = v10242 * v10205;
                        float v10264 = v10242 * v10218;
                        float v10267 = mad(v10239, v10224, -(v10238 * v10223));
                        float v10271 = v10260 * v10237;
                        float v10274 = mad(v10264, v10232, -(v10255 * v10238));
                        float v10277 = mad(v10255, v10239, -(v10263 * v10232));
                        float v10280 = rsqrt(max(mad(v10267, v10267, mad(v10257, v10257, v10250 * v10250)), 1.1754944e-38f));
                        float v10284 = mad(v10263, v10238, -(v10264 * v10239));
                        float v10287 = mad(v10263, v10215, -(v10255 * v10221));
                        float v10289 = mad(v10255, v10212, -(v10264 * v10215));
                        float v10291 = v10260 * v10234;
                        float v10293 = mad(v10264, v10221, -(v10263 * v10212));
                        float v10294 = v10280 * v10250;
                        float v10297 = v10260 * v10245;
                        float v10298 = v10280 * v10257;
                        float v10302 = rsqrt(max(mad(v10284, v10284, mad(v10277, v10277, v10274 * v10274)), 1.1754944e-38f));
                        float v10303 = mad(v10230 * v10213, v8616, mad(v10230 * v10206, v8612, (v10230 * v10203) * v8614));
                        float v10304 = v10280 * v10267;
                        float v10309 = mad(v10297, v10304, mad(v10271, v10298, v10291 * v10294));
                        float v10311 = rsqrt(max(mad(v10293, v10293, mad(v10287, v10287, v10289 * v10289)), 1.1754944e-38f));
                        float v10312 = v10302 * v10274;
                        float v10313 = v10302 * v10277;
                        float v10314 = v10302 * v10284;
                        float v10315 = abs(v10309);
                        float v10323 = v10311 * v10289;
                        float v10325 = v10311 * v10287;
                        float v10329 = mad(v10304, v10314, mad(v10298, v10313, v10294 * v10312));
                        float v10331 = v10311 * v10293;
                        float v10332 = sqrt(1.0 - v10315);
                        float v10334 = abs(v10329);
                        float4 v10338 = A;
                        float4 v10341 = B;
                        float v10344 = mad(v10314, v10331, mad(v10313, v10325, v10312 * v10323));
                        float v10346 = mad(v10331, v10297, mad(v10325, v10271, v10323 * v10291));
                        float v10348 = mad(mad(mad(mad(mad(-0.0043601324, v10315, 0.019467467), v10315, -0.045130268), v10315, 0.08797309), v10315, -0.21453293), v10315, 1.5707964);
                        float v10349 = abs(v10344);
                        float v10352 = abs(v10346);
                        float v10354 = sqrt(1.0 - v10334);
                        float v10362 = mad(mad(mad(mad(mad(-0.0043601324, v10334, 0.019467467), v10334, -0.045130268), v10334, 0.08797309), v10334, -0.21453293), v10334, 1.5707964);
                        float v10366 = sqrt(1.0 - v10349);
                        float v10375 = f16tof32(asuint(v10338.w)) * v8593;
                        float v10376 = mad(mad(mad(mad(mad(-0.0043601324, v10349, 0.019467467), v10349, -0.045130268), v10349, 0.08797309), v10349, -0.21453293), v10349, 1.5707964);
                        float v10385 = sqrt(1.0 - v10352);
                        float v10395 = mad(mad(mad(mad(mad(-0.0043601324, v10352, 0.019467467), v10352, -0.045130268), v10352, 0.08797309), v10352, -0.21453293), v10352, 1.5707964);
                        float v10396 = mad(p536, v10222, mad(p538, v10224, p537 * v10223));
                        float v10401 = saturate(mad(select(v10148, -v10248, v10248), f16tof32(asuint(v10341.w)), f16tof32(asuint(v10341.w) >> 16u)));
                        float v10405 = mad(p536, v10215, mad(p538, v10212, p537 * v10221));
                        float v10410 = saturate(mad(select(v10187, -v10303, v10303), f16tof32(asuint(v8541.z)), f16tof32(asuint(v8541.z) >> 16u)));
                        float v10421 = mad(p536, v10232, mad(p538, v10238, p537 * v10239));
                        float v10423 = mad(p536, v10255, mad(p538, v10264, p537 * v10263));
                        float v10426 = (saturate(mad(-v10375, v10375, 1.0)) * v10401) * v10410;
                        float v10450 = (((((v9484.z * v9454) * saturate(mad(v8593, v9496, v9474.z))) * mad(-2.0, v10401, 3.0)) * mad(v10410, -2.0, 3.0)) * (v10426 * v10426)) * max(0.0, ((((-6.2831855) + select((-0.0) > v10309, v10348 * v10332, mad(-v10348, v10332, 3.1415927))) + select((-0.0) > v10329, v10362 * v10354, mad(-v10362, v10354, 3.1415927))) + select((-0.0) > v10344, v10376 * v10366, mad(-v10376, v10366, 3.1415927))) + select((-0.0) > v10346, v10395 * v10385, mad(-v10395, v10385, 3.1415927)));
                        float v10458 = (0.039788734 * v10450) * mad(4.0, saturate(v9470), ((saturate(v10396) + saturate(v10405)) + saturate(v10421)) + saturate(v10423));
                        [branch] if (v9493) { // 10124
                            float v10467 = (1.0 / (1.0 - v9469)) * 0.5;
                            Texture2D<float4> h10477 = ResourceDescriptorHeap[NonUniformResourceIndex(v9492)];
                            float4 v10478 = h10477.SampleLevel(s2, float2(mad((v10143 * f16tof32(v9494)) * f16tof32(asuint(v9514.x)), v10467, 0.5), mad(-((v10142 * f16tof32(asuint(v9484.x))) * f16tof32(asuint(v9514.x) >> 16u)), v10467, 0.5)), 0.0);
                            p10483 = v10478.x; p10484 = v10478.y; p10485 = v10478.z;
                        }
                        [branch] if (v9503) { // 10482
                            float v10495 = 1.0 / (1.0 - v9469);
                            Texture2D<float4> h10505 = ResourceDescriptorHeap[NonUniformResourceIndex(v9502)];
                            float4 v10506 = h10505.SampleLevel(s1, float2(mad(v10143 * f16tof32(asuint(v9514.y)), v10495, v9526), mad(-(v10142 * f16tof32(v9528)), v10495, v9527)), saturate(((-0.5) * v9469) * (f16tof32(v9494) + f16tof32(asuint(v9484.x)))) * v9523);
                            p10511 = (0.07957747 * v10450) * (((saturate(-v10396) + saturate(-v10405)) + saturate(-v10421)) + saturate(-v10423)); p10513 = v10450; p10514 = v10458; p10515 = p10483;
                            p10516 = p10484; p10517 = p10485; p10518 = v10506.x; p10519 = v10506.y; p10520 = v10506.z;
                        } else {
                            p10511 = (0.07957747 * v10450) * (((saturate(-v10396) + saturate(-v10405)) + saturate(-v10421)) + saturate(-v10423)); p10513 = v10450; p10514 = v10458; p10515 = p10483;
                            p10516 = p10484; p10517 = p10485;
                        }
                    } else {
                        p10511 = 0.0; p10513 = 0.0; p10514 = 0.0; p10515 = 1.0; p10516 = 1.0; p10517 = 1.0; p10518 = 1.0; p10519 = 1.0; p10520 = 1.0;
                    }
                    p10522 = v8593; p10523 = p10511; p10525 = p10513; p10526 = p10514; p10527 = p10515; p10528 = p10516; p10529 = p10517; p10530 = p10518; p10531 = p10519; p10532 = p10520;
                } else {
                    float p10037, p10038, p10039;
                    float v9870 = v8592 * v8605;
                    float v9872 = v8592 * v8603;
                    float v9873 = v8592 * v8601;
                    float4 v9877 = A;
                    float v9884 = -(0.5 * v8592);
                    float v9885 = mad(v8605, v9884, v9877.y);
                    float v9886 = mad(v8603, v9884, v9877.x);
                    float v9887 = mad(v8601, v9884, v9877.z);
                    float v9893 = mad(v762 - v9887, v9873, mad(v766 - v9886, v9872, (v768 - v9885) * v9870));
                    float v9897 = saturate(select(v9893 == 0.0, 0.0, v9893 * (1.0 / mad(v9873, v9873, mad(v9872, v9872, v9870 * v9870)))));
                    float v9898 = mad(v9897, v9870, v9885);
                    float v9899 = mad(v9897, v9872, v9886);
                    float v9900 = mad(v9897, v9873, v9887);
                    float v9901 = v9898 - v768;
                    float v9902 = v9899 - v766;
                    float v9903 = v9900 - v762;
                    float v9908 = mad(v9903, v9903, mad(v9902, v9902, v9901 * v9901));
                    float v9910 = rsqrt(max(v9908, 1.1754944e-38f));
                    float v9919 = select(v9466 == 0.0, 0.0, v9466 * (1.0 / (v9908 + v8409)));
                    float v9924 = mad(p536, v9903 * v9910, mad(p538, v9902 * v9910, p537 * (v9901 * v9910)));
                    float v9925 = 0.003921569 * ((float)(asuint(v9474.x) >> 24u));
                    float v9927 = sqrt(abs(v9924));
                    float v9931 = mad(v9925, v9877.y - v9898, v9901);
                    float v9936 = mad(v9925, v9877.x - v9899, v9902);
                    float v9938 = mad(v9925, v9877.z - v9900, v9903);
                    float4 v9943 = t8.SampleLevel(s2, float2(mad(select(0.0 > v9924, -v9927, v9927), 0.5, 0.5), sqrt(saturate(mad(0.01010101, rsqrt(v9919), -0.01010101)))), 0.0);
                    float v9947 = v9908 * f16tof32(asuint(v9877.w));
                    float v9950 = saturate(mad(-v9947, v9947, 1.0));
                    float v9962 = mad(-v8597, v9938, -mad(v8596, v9936, v8600 * v9931));
                    float v9963 = (v9484.z * v9919) * (((v9950 * v9950) * v9454) * saturate(mad(v9496, v9908, v9474.z)));
                    float v9965 = mad(v8616, v9938, mad(v8612, v9936, v8614 * v9931));
                    float v9966 = mad(v8601, v9938, mad(v8603, v9936, v8605 * v9931));
                    float v9967 = v9963 * v9943.x;
                    [branch] if (v9493) { // 9869
                        float v9972 = abs(v9965);
                        float v9973 = abs(v9962);
                        float v9974 = abs(v9966);
                        bool v9977 = and(v9974 >= v9972, v9974 >= v9973);
                        bool v9978 = v9973 >= v9972;
                        bool v9982 = v9966 < 0.0;
                        bool v9983 = v9965 < 0.0;
                        float v9985 = -v9966;
                        bool v9990 = v9962 < 0.0;
                        float v9991 = -v9962;
                        float v9996 = 1.0 / abs(select(v9977, v9966, select(v9978, v9962, v9965)) * 2.0);
                        TextureCube<float4> h10007 = ResourceDescriptorHeap[NonUniformResourceIndex(v9492)];
                        float v10008 = mad((select(v9977, select(v9982, -v9965, v9965), select(v9978, v9965, select(v9983, v9966, v9985))) * v9996) + 1.5, 2.0, -3.0);
                        float v10009 = mad((select(v9977, v9991, select(v9978, select(v9990, v9985, v9966), v9991)) * v9996) + 1.5, 2.0, -3.0);
                        float v10010 = -v10008;
                        float v10011 = -v10009;
                        uint v10012 = (uint)select(v9977, select(v9982, 5.0, 4.0), select(v9978, select(v9990, 3.0, 2.0), select(v9983, 1.0, 0.0)));
                        bool v10013 = v10012 == 1u;
                        bool v10015 = v10012 == 2u;
                        bool v10016 = v10012 == 3u;
                        bool v10018 = v10012 == 4u;
                        bool v10021 = v10012 == 5u;
                        float4 v10032 = h10007.SampleLevel(s2, float3(select(v10021, v10010, select(or(v10018, or(v10016, v10015)), v10008, select(v10013, -1.0, 1.0))), select(or(v10021, v10018), v10011, select(v10016, -1.0, select(v10015, 1.0, v10011))), select(v10021, -1.0, select(v10018, 1.0, select(v10016, v10011, select(v10015, v10009, select(v10013, v10008, v10010)))))), 0.0);
                        p10037 = v10032.x; p10038 = v10032.y; p10039 = v10032.z;
                    }
                    [branch] if (v9503) { // 10036
                        float v10042 = abs(v9965);
                        float v10043 = abs(v9962);
                        float v10044 = abs(v9966);
                        bool v10047 = and(v10044 >= v10042, v10044 >= v10043);
                        bool v10048 = v10043 >= v10042;
                        bool v10052 = v9966 < 0.0;
                        bool v10053 = v9965 < 0.0;
                        float v10055 = -v9966;
                        bool v10060 = v9962 < 0.0;
                        float v10061 = -v9962;
                        p10074 = v9908; p10075 = select(v10047, select(v10052, 5.0, 4.0), select(v10048, select(v10060, 3.0, 2.0), select(v10053, 1.0, 0.0)));
                        p10076 = 1.0 / abs(select(v10047, v9966, select(v10048, v9962, v9965)) * 2.0);
                        p10077 = select(v10047, select(v10052, -v9965, v9965), select(v10048, v9965, select(v10053, v9966, v10055))); p10078 = v9963 * v9943.y;
                        p10079 = select(v10047, v10061, select(v10048, select(v10060, v10055, v9966), v10061)); p10080 = 40.0 * v9465; p10082 = v9963; p10083 = v9967; p10084 = p10037;
                        p10085 = p10038; p10086 = p10039;
                        v10087 = p10077 * p10076;
                        v10088 = v10087 + 1.5;
                        v10089 = p10079 * p10076;
                        v10090 = v10089 + 1.5;
                        TextureCube<float4> h10092 = ResourceDescriptorHeap[NonUniformResourceIndex(v9502)];
                        v10093 = mad(v10088, 2.0, -3.0);
                        v10094 = mad(v10090, 2.0, -3.0);
                        v10095 = -v10093;
                        v10096 = -v10094;
                        v10097 = (uint)p10075;
                        v10098 = v10097 == 1u;
                        v10099 = select(v10098, -1.0, 1.0);
                        v10100 = v10097 == 2u;
                        v10101 = v10097 == 3u;
                        v10102 = or(v10101, v10100);
                        v10103 = v10097 == 4u;
                        v10104 = or(v10103, v10102);
                        v10105 = select(v10104, v10093, v10099);
                        v10106 = v10097 == 5u;
                        v10107 = select(v10106, v10095, v10105);
                        v10108 = select(v10100, 1.0, v10096);
                        v10109 = select(v10101, -1.0, v10108);
                        v10110 = or(v10106, v10103);
                        v10111 = select(v10110, v10096, v10109);
                        v10112 = select(v10098, v10093, v10095);
                        v10113 = select(v10100, v10094, v10112);
                        v10114 = select(v10101, v10096, v10113);
                        v10115 = select(v10103, 1.0, v10114);
                        v10116 = select(v10106, -1.0, v10115);
                        v10117 = h10092.SampleLevel(s5, float3(v10107, v10111, v10116), p10080);
                        p10522 = p10074; p10523 = p10078; p10525 = p10082; p10526 = p10083; p10527 = p10084; p10528 = p10085; p10529 = p10086; p10530 = v10117.x; p10531 = v10117.y;
                        p10532 = v10117.z;
                    } else {
                        p10522 = v9908; p10523 = v9963 * v9943.y; p10525 = v9963; p10526 = v9967; p10527 = p10037; p10528 = p10038; p10529 = p10039;
                    }
                }
            } else {
                float p9831, p9832, p9833;
                float v9717 = sqrt(abs(v9470));
                float v9718 = mad(v8601, v8617, mad(v8603, v8620, v8605 * v8618));
                float v9730 = mad(v8616, v8617, mad(v8612, v8620, v8614 * v8618));
                float v9733 = mad(-v8597, v8617, -mad(v8596, v8620, v8600 * v8618));
                float v9736 = select(v9466 == 0.0, 0.0, (1.0 / (v8593 + v8409)) * v9466);
                float v9744 = A.w;
                float4 v9748 = t8.SampleLevel(s2, float2(mad(select(0.0 > v9470, -v9717, v9717), 0.5, 0.5), sqrt(saturate(mad(0.01010101, rsqrt(v9736), -0.01010101)))), 0.0);
                float v9752 = f16tof32(asuint(v9744)) * v8593;
                float v9755 = saturate(mad(-v9752, v9752, 1.0));
                float v9759 = (v9484.z * v9736) * (((v9755 * v9755) * v9454) * saturate(mad(v8593, v9496, v9474.z)));
                float v9761 = v9759 * v9748.x;
                [branch] if (v9493) { // 9712
                    float v9766 = abs(v9730);
                    float v9767 = abs(v9733);
                    float v9768 = abs(v9718);
                    bool v9771 = and(v9768 >= v9766, v9768 >= v9767);
                    bool v9772 = v9767 >= v9766;
                    bool v9776 = v9718 < 0.0;
                    bool v9777 = v9730 < 0.0;
                    float v9779 = -v9718;
                    bool v9784 = v9733 < 0.0;
                    float v9785 = -v9733;
                    float v9790 = 1.0 / abs(select(v9771, v9718, select(v9772, v9733, v9730)) * 2.0);
                    TextureCube<float4> h9801 = ResourceDescriptorHeap[NonUniformResourceIndex(v9492)];
                    float v9802 = mad((select(v9771, select(v9776, -v9730, v9730), select(v9772, v9730, select(v9777, v9718, v9779))) * v9790) + 1.5, 2.0, -3.0);
                    float v9803 = mad((select(v9771, v9785, select(v9772, select(v9784, v9779, v9718), v9785)) * v9790) + 1.5, 2.0, -3.0);
                    float v9804 = -v9802;
                    float v9805 = -v9803;
                    uint v9806 = (uint)select(v9771, select(v9776, 5.0, 4.0), select(v9772, select(v9784, 3.0, 2.0), select(v9777, 1.0, 0.0)));
                    bool v9807 = v9806 == 1u;
                    bool v9809 = v9806 == 2u;
                    bool v9810 = v9806 == 3u;
                    bool v9812 = v9806 == 4u;
                    bool v9815 = v9806 == 5u;
                    float4 v9826 = h9801.SampleLevel(s2, float3(select(v9815, v9804, select(or(v9812, or(v9810, v9809)), v9802, select(v9807, -1.0, 1.0))), select(or(v9815, v9812), v9805, select(v9810, -1.0, select(v9809, 1.0, v9805))), select(v9815, -1.0, select(v9812, 1.0, select(v9810, v9805, select(v9809, v9803, select(v9807, v9802, v9804)))))), 0.0);
                    p9831 = v9826.x; p9832 = v9826.y; p9833 = v9826.z;
                }
                [branch] if (v9503) { // 9830
                    float v9836 = abs(v9730);
                    float v9837 = abs(v9733);
                    float v9838 = abs(v9718);
                    bool v9841 = and(v9838 >= v9836, v9838 >= v9837);
                    bool v9842 = v9837 >= v9836;
                    bool v9846 = v9718 < 0.0;
                    bool v9847 = v9730 < 0.0;
                    float v9849 = -v9718;
                    bool v9854 = v9733 < 0.0;
                    float v9855 = -v9733;
                    p10074 = v8593; p10075 = select(v9841, select(v9846, 5.0, 4.0), select(v9842, select(v9854, 3.0, 2.0), select(v9847, 1.0, 0.0)));
                    p10076 = 1.0 / abs(select(v9841, v9718, select(v9842, v9733, v9730)) * 2.0);
                    p10077 = select(v9841, select(v9846, -v9730, v9730), select(v9842, v9730, select(v9847, v9718, v9849))); p10078 = v9759 * v9748.y;
                    p10079 = select(v9841, v9855, select(v9842, select(v9854, v9849, v9718), v9855)); p10080 = 40.0 * v9465; p10082 = v9759; p10083 = v9761; p10084 = p9831; p10085 = p9832;
                    p10086 = p9833;
                    v10087 = p10077 * p10076;
                    v10088 = v10087 + 1.5;
                    v10089 = p10079 * p10076;
                    v10090 = v10089 + 1.5;
                    TextureCube<float4> h10092 = ResourceDescriptorHeap[NonUniformResourceIndex(v9502)];
                    v10093 = mad(v10088, 2.0, -3.0);
                    v10094 = mad(v10090, 2.0, -3.0);
                    v10095 = -v10093;
                    v10096 = -v10094;
                    v10097 = (uint)p10075;
                    v10098 = v10097 == 1u;
                    v10099 = select(v10098, -1.0, 1.0);
                    v10100 = v10097 == 2u;
                    v10101 = v10097 == 3u;
                    v10102 = or(v10101, v10100);
                    v10103 = v10097 == 4u;
                    v10104 = or(v10103, v10102);
                    v10105 = select(v10104, v10093, v10099);
                    v10106 = v10097 == 5u;
                    v10107 = select(v10106, v10095, v10105);
                    v10108 = select(v10100, 1.0, v10096);
                    v10109 = select(v10101, -1.0, v10108);
                    v10110 = or(v10106, v10103);
                    v10111 = select(v10110, v10096, v10109);
                    v10112 = select(v10098, v10093, v10095);
                    v10113 = select(v10100, v10094, v10112);
                    v10114 = select(v10101, v10096, v10113);
                    v10115 = select(v10103, 1.0, v10114);
                    v10116 = select(v10106, -1.0, v10115);
                    v10117 = h10092.SampleLevel(s5, float3(v10107, v10111, v10116), p10080);
                    p10522 = p10074; p10523 = p10078; p10525 = p10082; p10526 = p10083; p10527 = p10084; p10528 = p10085; p10529 = p10086; p10530 = v10117.x; p10531 = v10117.y;
                    p10532 = v10117.z;
                } else {
                    p10522 = v8593; p10523 = v9759 * v9748.y; p10525 = v9759; p10526 = v9761; p10527 = p9831; p10528 = p9832; p10529 = p9833;
                }
            }
        } else {
            float p9677, p9678, p9679;
            float v9532 = (float)(asuint(v9499.x) >> 24u);
            float v9534 = mad(v8605, v9469, -v8570);
            float v9536 = mad(v8603, v9469, -v8572);
            float v9539 = mad(v8601, v9469, -v8574);
            float v9540 = 0.003921569 * v9532;
            float v9542 = mad(v9540, v8605, v8570);
            float v9543 = mad(v9540, v8603, v8572);
            float v9544 = mad(v9540, v8601, v8574);
            float v9556 = sqrt(abs(v9470));
            float v9562 = f16tof32(asuint(v9499.y) >> 16u);
            float v9568 = select(v9466 == 0.0, 0.0, v9466 * (1.0 / ((v9466 + v8409) + mad(v9544, v9544, mad(v9543, v9543, v9542 * v9542)))));
            float4 v9575 = t8.SampleLevel(s2, float2(mad(select(0.0 > v9470, -v9556, v9556), 0.5, 0.5), sqrt(saturate(mad(0.01010101, rsqrt(v9568), -0.01010101)))), 0.0);
            float4 v9578 = A;
            float4 v9581 = B;
            float v9588 = mad(-0.003921569, v9532, v9471);
            float v9590 = v8605 * v8618;
            float v9593 = saturate(max(0.0, v9471 + (-f16tof32(asuint(v9484.w) >> 16u))) * f16tof32(asuint(v9484.w)));
            float v9602 = f16tof32(asuint(v9578.w)) * v8593;
            float v9608 = saturate(mad(saturate(mad(-v8601, v8617, mad(v8603, -v8620, -v9590))), f16tof32(asuint(v9581.w)), f16tof32(asuint(v9581.w) >> 16u)));
            float v9611 = saturate(mad(-v9602, v9602, 1.0));
            float v9613 = -v9608;
            float v9615 = v9608 * v9608;
            float v9618 = saturate(mad((v9593 * v9593) * (f16tof32(asuint(v9499.y)) + (-v9562)), mad(v9593, -2.0, 3.0), v9562) * sqrt(mad(v9539, v9539, mad(v9536, v9536, v9534 * v9534))));
            float v9633 = (v9484.z * v9568) * ((((((v9611 * v9611) * v9454) * saturate(mad(v8593, v9496, v9474.z))) * v9608) * mad(v9615 * v9615, mad(v9613, v9608, mad(v9613, v9608, 3.0)), mad(v9608, v9613, v9608))) * mad(-(v9618 * v9618), mad(v9618, -2.0, 3.0), 1.0));
            float v9637 = v9633 * v9575.x;
            [branch] if (v9493) { // 9530
                float v9656 = 1.0 / (f16tof32(asuint(v8541.z) >> 16u) * mad(v8601, v8617, mad(v8603, v8620, v9590)));
                float v9657 = f16tof32(asuint(v8541.z));
                float v9658 = v9657 * mad(v8616, v8617, mad(v8612, v8620, v8614 * v8618));
                float v9659 = mad(v8597, v8617, mad(v8596, v8620, v8600 * v8618)) * v9657;
                Texture2D<float4> h9670 = ResourceDescriptorHeap[NonUniformResourceIndex(v9492)];
                float4 v9671 = h9670.SampleLevel(s0, float2(mad(f16tof32(asuint(v9514.x)) * 0.5, select(v9658 == 0.0, 0.0, v9658 * v9656), 0.5), mad(mad(f16tof32(asuint(v9514.x) >> 16u), -0.5, -0.0), select(v9659 == 0.0, 0.0, v9659 * v9656), 0.5)), 0.0);
                p9677 = v9671.x; p9678 = v9671.y; p9679 = v9671.z;
            }
            [branch] if (v9503) { // 9675
                float v9684 = -v9543;
                float v9690 = -v9544;
                float v9693 = 1.0 / (1.0 + v9588);
                Texture2D<float4> h9706 = ResourceDescriptorHeap[NonUniformResourceIndex(v9502)];
                float4 v9707 = h9706.SampleLevel(s1, float2(mad(mad(v9690, v8616, mad(v9684, v8612, -(v9542 * v8614))) * f16tof32(asuint(v9514.y)), v9693, v9526), mad(-(mad(v9690, v8597, mad(v9684, v8596, -(v9542 * v8600))) * f16tof32(v9528)), v9693, v9527)), saturate(f16tof32(asuint(v9484.x)) * v9588) * v9523);
                p10522 = v8593; p10523 = v9633 * v9575.y; p10525 = v9633; p10526 = v9637; p10527 = p9677; p10528 = p9678; p10529 = p9679; p10530 = v9707.x; p10531 = v9707.y;
                p10532 = v9707.z;
            } else {
                p10522 = v8593; p10523 = v9633 * v9575.y; p10525 = v9633; p10526 = v9637; p10527 = p9677; p10528 = p9678; p10529 = p9679;
            }
        }
        float v10538 = 0.003921569 * ((float)((asuint(v9484.y) >> 9u) & 255u));
        float v10543 = B.x;
        float4 v10551 = t3.Load<float4>(((asuint(v10543) & 511u) << 4u) + ((v4.y >> 22u) & 12u));
        float v10556 = v10551.x * v10551.w;
        float v10558 = v10551.y * v10551.w;
        float v10559 = v10551.z * v10551.w;
        [branch] if (v9493) { // 10521
            float p10586, p10587, p10588;
            uint v10562 = asuint(v9499.x) & 0xffffffu;
            [branch] if (v10562 == 0u) { // 10561
                p10586 = p10527; p10587 = p10528; p10588 = p10529;
            } else {
                float v10565 = 1.0 - p10528;
                p10586 = saturate(mad(0.003921569, (float)(asuint(v9499.x) & 255u), v10565)) * p10527;
                p10587 = saturate(mad(0.003921569, (float)((v10562 >> 8u) & 255u), v10565)) * p10527; p10588 = saturate(mad(0.003921569, (float)(v10562 >> 16u), v10565)) * p10527;
            }
            float v10591 = saturate(mad(f16tof32(asuint(v9474.y)), p10522, v9447.y));
            p10603 = mad(v10591, 1.0 - p10588, p10588) * v10559; p10604 = mad(v10591, 1.0 - p10587, p10587) * v10558; p10605 = mad(v10591, 1.0 - p10586, p10586) * v10556;
        } else {
            p10603 = v10559; p10604 = v10558; p10605 = v10556;
        }
        float v10607 = B.z;
        bool v10612 = (1u & (asuint(v10607) >> 18u)) == 1u;
        float v10618 = select(v8413, min(max(0.1, (1.0 / max(0.0001, v8617)) * v824), v8607), v8607);
        bool v10619 = or(v10612, v8413);
        float v10624 = select(v10619, exp2(v8393 * v10618), 1.0);
        float v10627 = select(v10619, exp2(v8414 * v10618), 1.0);
        float v10630 = select(v10619, exp2(v8417 * v10618), 1.0);
        [branch] if (select(v10612, v8413, select(v8413, v1984, true))) { // 10602
            p10660 = v10630; p10661 = v10624; p10662 = v10627;
        } else {
            float p10648;
            float v10636 = max(0.0, select(v10612, -1.0, 1.0) * v8617);
            [branch] if (select(v10612, false, v8413)) { // 10633
                float v10642 = 1.0 - v10636;
                float v10643 = v10642 * v10642;
                p10648 = mad((v10643 * v10643) * v10642, -0.98, 0.98);
            } else {
                p10648 = (v10636 * v10636) * v10636;
            }
            bool v10650 = p10648 == 0.0;
            p10660 = select(v10650, 0.0, p10648 * v10630); p10661 = select(v10650, 0.0, p10648 * v10624); p10662 = select(v10650, 0.0, p10648 * v10627);
        }
        float v10666 = select(p10604 == 0.0, 0.0, p10661 * p10604);
        float v10671 = select(p10605 == 0.0, 0.0, p10662 * p10605);
        float v10674 = select(p10603 == 0.0, 0.0, p10660 * p10603);
        p10705 = select(v9503, asuint(v10674 * mad(v10538, (-1.0) + p10532, 1.0)), asuint(v10674)); p10707 = p10525; p10708 = p10526;
        p10709 = select(v9503, v10666 * mad(v10538, (-1.0) + p10531, 1.0), v10666); p10710 = select(v9503, v10671 * mad(v10538, (-1.0) + p10530, 1.0), v10671);
        p10711 = (0.003921569 * p10523) * ((float)((asuint(v9474.w) >> 16u) & 255u));
        [branch] if (0.0 < p10707) {
            bool v10714 = and(v8390, v8388);
            float v10727 = mad(select(v10714, v8426, 0.31830987), p10708, select(v10714, v8421, 0.0) * p10711);
            p8431 = mad(v10727, asfloat(p10705) * much, p8431); p8432 = mad(v10727, p10709 * much, p8432); p8433 = mad(v10727, p10710 * much, p8433);
        }
    }
}

[WaveSize(32)] [numthreads(64, 1, 1)] void main(uint3 gid : SV_GroupID, uint gi : SV_GroupIndex) {
    uint p527, p531, p535, p581;
    float p528, p529, p530, p532, p533, p534, p536, p537, p538, p539, p583, p28554, p28555, p28556;
    uint v1 = gid.x;
    uint4 v4 = b0[2u];
    uint v14 = gi;
    uint v15 = gi;
    uint4 v16 = b0[1u];
    bool v18 = 0u == gi;
    [branch] if (v18) { // 0
        lds[0u] = 0u;
    }
    GroupMemoryBarrierWithGroupSync();
    uint v171 = (v4.y >> 24u) & 12u;
    uint v172 = min(v171, 0x7fffffc0u);
    uint v173 = 0x7fffffc0u - v172;
    uint v174 = 1420u + v171;
    float2 v175 = t2.Load<float2>(v174);
    float4 v181 = t44[min(v1 + v4.x, 0x7ffffffu)];
    uint v186 = v15 >> 3u;
    uint v187 = v14 & 7u;
    uint v189 = (v15 * 0xc083c5u) + 0x3c6ef35fu;
    uint4 v194 = b134[12u];
    uint4 v198 = b132[0u];
    uint4 v201 = b132[1u];
    float v207 = 1.0 / ((float)asuint(v175.x));
    uint v208 = asuint(v181.x) >> 29u;
    uint v209 = asuint(v181.x) & 0xfffffffu;
    float4 v213 = t14[min((v208 * v201.y) + v209, 0x7ffffffu)];
    uint v217 = (asuint(v213.x) >> 17u) & 4095u;
    bool v218 = v217 != 0u;
    uint v220 = (asuint(v181.y) & 127u) * 10u;
    uint v223 = v220 | 1u;
    uint v226 = v209 / asuint(v175.y);
    uint v233 = v208 << 4u;
    float4 v238 = t2.Load<float4>((v233 + 1428u) + v171);
    float v245 = t2.Load<float>((v233 + 1520u) + v171);
    float v252 = mad(v238.w, mad((0.5 + ((float)(v209 / (asuint(v175.y) * asuint(v175.x))))) * v207, 2.0, -1.0), v238.x);
    float v254 = mad(v238.w, mad((0.5 + ((float)(v226 % asuint(v175.x)))) * v207, 2.0, -1.0), v238.y);
    float v256 = mad(v245, mad((0.5 + ((float)(v209 - (v226 * asuint(v175.y))))) * (1.0 / ((float)asuint(v175.y))), 2.0, -1.0), v238.z);
    uint v278 = 0x3c6ef35fu + ((asuint(floor(((-0.25) + v254) - asfloat(v194.y))) & 0xffffffu) * 0xc083c5u);
    uint v283 = ((v278 & 0xffffffu) * (v189 & 0xffffffu)) + (0x3c6ef35fu + ((asuint(floor(((-0.25) + v252) - asfloat(v194.x))) & 0xffffffu) * 0xc083c5u));
    uint v285 = (asuint(v181.y) >> 7u) * 10u;
    uint v286 = 0x3c6ef35fu + ((asuint(floor(((-0.25) + v256) - asfloat(v194.z))) & 0xffffffu) * 0xc083c5u);
    uint v287 = v283 & 0xffffffu;
    uint v290 = (v287 * (v286 & 0xffffffu)) + v278;
    uint v292 = v290 & 0xffffffu;
    uint v294 = (v287 * v292) + v286;
    uint v299 = (v292 * (v294 & 0xffffffu)) + v189;
    uint v300 = (v290 >> 12u) ^ v290;
    uint v309 = (((v300 & 0xffffffu) * (((v299 >> 12u) ^ v299) & 0xffffffu)) + ((v283 >> 12u) ^ v283)) & 0xffffffu;
    float v321 = mad(0.25, mad(asfloat(v198.z), mad(5.9604645e-08f, (float)v309, -0.5), 0.5 + ((float)v187)), -1.0);
    float v323 = mad(0.25, mad(asfloat(v198.z), mad(5.9604645e-08f, (float)(0xffffffu & ((v309 * (((v294 >> 12u) ^ v294) & 0xffffffu)) + v300)), -0.5), 0.5 + ((float)v186)), -1.0);
    float v329 = (1.0 - abs(v321)) - abs(v323);
    float v332 = 1.0 - abs(v329);
    float v342 = select(or(0.0 < v332, 0.0 > v332), 0.7853982 * mad(asfloat(0x7fffffffu & asuint(v323)) - asfloat(0x7fffffffu & asuint(v321)), 1.0 / v332, 1.0), 0.0);
    uint v344 = (asuint(v181.y) << 6u) + v15;
    uint v345 = v285 | 1u;
    uint v349 = (v344 << 2u) + (v344 << 1u);
    uint v350 = v345 + v186;
    float4 v353 = t25[min(v349, 0x7ffffffu)];
    float4 v359 = t25[min(1u | v349, 0x7ffffffu)];
    uint v362 = v223 + v187;
    float4 v364 = t25[min(2u + v349, 0x7ffffffu)];
    float4 v370 = t25[min(3u + v349, 0x7ffffffu)];
    float4 v373 = t45.Load(uint3(v362, v350, 0u));
    float4 v377 = t25[min(4u + v349, 0x7ffffffu)];
    float4 v381 = t25[min(5u + v349, 0x7ffffffu)];
    float v387 = mad(v342, 0.15915494, -trunc(0.15915494 * v342));
    float v388 = -v332;
    float v392 = (v387 - round(v387)) * 6.2831855;
    float v393 = cos(v392);
    float v395 = sin(v392);
    float v405 = sqrt(mad(v388, v332, 2.0)) * v332;
    float v406 = mad(v388, v332, 1.0);
    float v413 = select(0.0 > v321, -abs(v393), asfloat(0x7fffffffu & asuint(v393))) * v405;
    float v415 = select(0.0 > v323, -abs(v395), asfloat(0x7fffffffu & asuint(v395))) * v405;
    uint v418 = (asuint(v359.x) << 8u) | asuint(v353.x);
    uint v421 = (asuint(v364.x) << 16u) | v418;
    float v425 = select(0.0 > v329, -abs(v406), asfloat(0x7fffffffu & asuint(v406)));
    uint v430 = (asuint(v370.x) << 24u) | v421;
    [branch] if (0u == (1u & asuint(v353.x))) { // 169
        float v492 = mad(0.06451613, (float)((v418 >> 11u) & 31u), -1.0);
        float v493 = mad(0.06451613, (float)((v418 >> 6u) & 31u), -1.0);
        float v499 = (1.0 - abs(v492)) - abs(v493);
        float v501 = saturate(-v499);
        float v502 = -v501;
        float v506 = select(0.0 <= v492, v502, v501) + v492;
        float v507 = select(0.0 <= v493, v502, v501) + v493;
        float v512 = rsqrt(max(mad(v499, v499, mad(v506, v506, v507 * v507)), 1.1754944e-38f));
        p527 = select((int)0u > (int)v430, 0xffffffffu, 0u); p528 = 0.0; p529 = 0.0; p530 = 0.0; p531 = (asuint(v353.x) >> 1u) & 1u;
        p532 = 0.032258064 * ((float)((v430 >> 26u) & 31u)); p533 = 0.032258064 * ((float)((v430 >> 21u) & 31u)); p534 = 0.032258064 * ((float)((v421 >> 16u) & 31u));
        p535 = (asuint(v353.x) >> 2u) & 1u; p536 = v512 * v499; p537 = v507 * v512; p538 = v506 * v512; p539 = 0.14285715 * ((float)((asuint(v353.x) >> 3u) & 7u));
    } else {
        float v442 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
        float v445 = t2.Load<float>(1828u + v171);
        float v453 = v445 * (v442 * f16tof32(32736u & (v430 >> 17u)));
        float v454 = v445 * (v442 * f16tof32(32736u & (v421 >> 7u)));
        float v455 = v445 * (v442 * f16tof32(32736u & (v418 << 3u)));
        p527 = select(or(or(or(0.0 < v455, 0.0 > v455), or(0.0 < v454, 0.0 > v454)), or(0.0 < v453, 0.0 > v453)), 0xffffffffu, 0u); p528 = v455; p529 = v454; p530 = v453;
        p531 = 0u; p532 = 0.0; p533 = 0.0; p534 = 0.0; p535 = 0u; p536 = 0.0; p537 = 0.0; p538 = 0.0; p539 = 0.0;
    }
    bool v543 = 0xffffffffu == p527;
    uint v545 = ((asuint(v381.x) << 6u) & 8128u) | (63u & asuint(v377.x));
    float v548 = max(0.0, asfloat(0x7fffffffu & asuint(v373.x)));
    bool v550 = 0u != v545;
    bool v551 = 8189u != v545;
    bool v553 = and(v551, v550);
    uint v554 = select(v553, 0x3f800000u, 0u);
    float4 v560 = t39.Load(uint3(0u, 0u, 0u));
    float v563 = v560.x * p530;
    // both waves tell how much their rays found changed, and whether thread 0 hit; the second to come writes
    uint told = WaveActiveSum(select(v543, ((select(v217 != v545, 1u, 0u) + ((asuint(v381.x) >> 7u) & 1u)) + ((uint)(0.25 < mad(0.0721, v560.x * p528, mad(0.2125, v563, 0.7154 * (v560.x * p529)))))) + select(v18, 0x100000u, 0u), 0u)) + 0x1000000u;
    [branch] if (WaveIsFirstLane()) {
        uint before; InterlockedAdd(lds[0u], told, before);
        [branch] if ((before >> 24u) == 1u) {
            uint both = before + told;
            float changed = asfloat(select((both & 0x100000u) != 0u, (uint)(255.0 * saturate(0.0625 * ((float)(both & 0xfffffu)))), 0u));
            u1[min(asuint(v181.y), 0x7ffffffu)] = changed.xxxx;
        }
    }
    [branch] if (!v543) {
        p28554 = 0.0; p28555 = 0.0; p28556 = 0.0;
    } else {
        float p620, p632, p702, p703, p23042, p23043, p23044, p28549, p28550, p28551;
        bool v599 = 10000.0 > v548;
        [branch] if (false) { // 598
            p620 = v563;
        } else {
            float v607 = r252.Load<float>(((v16.y + 96u) >> 5u) << 2u);
            Buffer<uint4> h612 = ResourceDescriptorHeap[asuint(v607) & 0xfffffffu];
            uint4 v614 = h612[min(asuint(v181.y), 0x7ffffffu)];
            p620 = f16tof32(v614.x & 65535u);
        }
        [branch] if (and(or((-1000.0) < p620, (-1000.0) > p620), true)) { // 619
            p632 = p620;
        } else {
            uint4 v627 = b132[19u];
            p632 = asfloat(select(false, asuint(p620), v627.w));
        }
        float v633 = v256 - asfloat(v194.z);
        float v635 = select(false, select(v543, 0.0, asfloat(0xffffffffu)), v633);
        float v637 = t2.Load<float>(2028u + v171);
        bool v643 = or((-1000.0) < p632, (-1000.0) > p632);
        bool v645 = v635 < p632;
        bool v646 = asuint(v637) != 0u;
        bool v648 = and(v645, and(v643, true));
        Texture2D<float4> h652 = ResourceDescriptorHeap[asuint(v637) & 0x7ffffffu];
        [branch] if (select(v646, v648, true)) { // 631
            p702 = 1.0;
        } else {
            float p698;
            uint4 v656 = b129[179u];
            uint v663 = 0x7fffffffu & asuint(select(false, 0.0, (1.0 / asfloat(v656.x)) * 2.0));
            [branch] if (!false) { // 653
                uint4 v672 = b129[33u];
                uint4 v675 = b129[34u];
                float4 v689 = h652.SampleLevel(s0, float2(mad(asfloat(v672.x), v252 - asfloat(v194.x), asfloat(v675.x)), mad(-(v254 - asfloat(v194.y)), asfloat(v672.y), 1.0 - asfloat(v675.y))), 0.0);
                p698 = saturate(asfloat(select(v663 == 0x7f800000u, v663, asuint(select(false, 0.0, (1.0 / asfloat(v656.x)) * 2.0)))) * (asfloat(v656.x) + (v635 - v689.x)));
            }
            p702 = p698; p703 = select(false, 0.0, (1.0 / asfloat(v656.x)) * 2.0);
        }
        uint4 v705 = b132[5u];
        uint4 v717 = b132[34u];
        bool v707 = (int)v705.y < (int)0u;
        uint p747 = select(or(v707, v717.x == 0u), v705.y & 0xfffffffbu, v705.y);
        [branch] if (select(v599, false, true)) { // 746
            p23042 = 0.0; p23043 = 0.0; p23044 = 0.0;
        } else {
            float p843, p874, p876, p877, p17343, p17344, p17345, p22953, p22954, p22955, p23019, p23020, p23021;
            uint p875;
            bool v761 = v415 == 0.0;
            float v762 = mad(v548, v425, v256);
            float v766 = mad(v548, v413, v252);
            float v768 = mad(v548, v415, v254);
            float v771 = -v413;
            float v775 = v762 - asfloat(v194.z);
            float v780 = v766 - asfloat(v194.x);
            float v784 = -v425;
            float v790 = v768 - asfloat(v194.y);
            float v807 = 0.0 - v425;
            float v824 = select(and(v643, select(v645, true, 1u == (1u & (asuint(v377.x) >> 6u)))), max(0.0, p632 - v775), 0.0);
            [branch] if ((v705.y & 0x100000u) == 0u) { // 757
                p843 = 0.0;
            } else {
                uint4 v828 = b132[6u];
                uint4 v830 = b132[33u];
                p843 = max(asfloat(v830.y), asfloat(v828.y) * v548);
            }
            [branch] if (select(0.0 < p539, false, true)) { // 841
                p874 = 0.0; p875 = 0u; p876 = 0.0; p877 = 0.0;
            } else {
                float v847 = saturate(p539);
                float v849 = 0.2 * v847;
                float v851 = saturate(v847 + v847);
                float v859 = exp2((1.0 / max(0.0001, v849)) * mad(v851 * v851, 0.09137069, -0.09617967));
                p874 = select(0.0 < v849, (0.25 * v859) * mad(v859, v859, 3.0), 0.0); p875 = 16u; p876 = mad(-0.6, v851, 1.0); p877 = v847;
            }
            uint4 v879 = b132[3u];
            uint v887 = 0x7fffffffu & asuint((1.0 / asfloat(v879.y)) * 2.0);
            bool v890 = 0u != p535;
            [branch] if (select(v543, false, true)) { // 870
                p17343 = 0.0; p17344 = 0.0; p17345 = 0.0;
            } else {
                float p1946, p1947, p1948;
                [branch] if (!select(v890, v553, true)) { // 907
                    [branch] if (v707) { // 912
                        p1946 = 0.0; p1947 = 0.0; p1948 = 0.0;
                    } else {
                        uint4 v914 = b132[34u];
                        [branch] if (v914.x != 0u) { // 913
                            p1946 = 0.0; p1947 = 0.0; p1948 = 0.0;
                        } else {
                            float v1023, p1018, p1019, p1021, p1022, p1888, p1889, p1896;
                            uint p1017, p1020, p1049;
                            float v918 = abs(v413);
                            float v919 = abs(v415);
                            uint v924 = (0xc083c5u * (asuint(v415) & 0xffffffu)) + 0x3c6ef35fu;
                            uint v928 = (0xc083c5u * (asuint(v425) & 0xffffffu)) + 0x3c6ef35fu;
                            bool v934 = 0.0 > v425;
                            float v937 = sqrt(1.0 - abs(v425));
                            float v938 = min(v918, v919) * (1.0 / ((5.421011e-20f) + max(v918, v919)));
                            uint4 v942 = b132[2u];
                            uint v946 = v928 & 0xffffffu;
                            uint v948 = ((v924 & 0xffffffu) * v946) + ((0xc083c5u * (asuint(v413) & 0xffffffu)) + 0x3c6ef35fu);
                            float v951 = t2.Load<float>(1000u + v171);
                            float v954 = t2.Load<float>(1600u + v171);
                            uint v957 = v948 & 0xffffffu;
                            uint v959 = (v957 * v946) + v924;
                            float4 v962 = t2.Load<float4>(1668u + v171);
                            uint v970 = (v957 * (v959 & 0xffffffu)) + v928;
                            uint v975 = (v959 >> 12u) ^ v959;
                            float v979 = mad(mad(mad(mad(mad(v938, -0.025139097, 0.041903883), v938, 0.08817707), v938, -0.24733374), v938, 0.0061572017), v938, 0.63622653);
                            uint v980 = (v970 >> 12u) ^ v970;
                            uint v985 = v980 & 0xffffffu;
                            uint v987 = ((v975 & 0xffffffu) * v985) + ((v948 >> 12u) ^ v948);
                            uint v988 = v987 & 0xffffffu;
                            float v991 = mad(v951, v415, v768);
                            float v992 = select(v918 < v919, mad(-v979, v938, 0.99999595), mad(v979, v938, 4.0675855e-06f));
                            float v993 = -v992;
                            float v994 = mad(v937, v993, v937);
                            uint v998 = ((v988 * v985) + v975) & 0xffffffu;
                            float v1001 = mad(v951, v413, v766);
                            float v1007 = mad(v951, v425, v762);
                            uint v1009 = select(v934, asuint(mad(v993, v937, 1.0)), asuint(v994)) ^ (0x80000000u & asuint(v413));
                            p1017 = 0u; p1018 = v962.z; p1019 = v962.w; p1020 = 0u; p1021 = mad(v954, v991, v962.y); p1022 = mad(v954, v1001, v962.x);
                            [loop] while (true) { // 1016
                                v1023 = mad(p1019, v1007, p1018);
                                [branch] if (or(or(abs(v1023) >= 1.0, abs(p1021) >= 1.0), abs(p1022) >= 1.0)) { // 1016
                                    float v1041 = t2.Load<float>(1840u + v171);
                                    p1049 = select((asuint(v1041) + 0xffffffffu) > p1020, 0xffffffffu, 0u);
                                } else {
                                    p1049 = 0u;
                                }
                                [branch] if (0xffffffffu == p1049) { // 1048
                                    uint v1920 = p1020 + 1u;
                                    uint v1921 = v1920 << 4u;
                                    float v1926 = t2.Load<float>(min(v1921 + 1600u, v173) + v172);
                                    float4 v1930 = t2.Load<float4>(min(v1921 + 1668u, v173) + v172);
                                    uint v1939 = p1017 + 1u;
                                    [branch] if (v1939 < 4096u) { // 1919
                                        p1017 = v1939; p1018 = v1930.z; p1019 = v1930.w; p1020 = v1920; p1021 = mad(v1926, v991, v1930.y); p1022 = mad(v1926, v1001, v1930.x);
                                    } else {
                                        return;
                                    }
                                } else {
                                    break;
                                }
                            }
                            float2 v1071 = t2.Load<float2>(v174);
                            float v1077 = t2.Load<float>(1840u + v171);
                            float v1080 = (float)asuint(v1071.x);
                            float v1082 = (float)asuint(v1071.y);
                            float v1088 = max(0.0, mad(v1080, mad(p1021, 0.5, 0.5), -0.5));
                            float v1089 = max(0.0, mad(v1080, mad(p1022, 0.5, 0.5), -0.5));
                            float v1091 = max(0.0, mad(v1082, mad(v1023, 0.5, 0.5), -0.5));
                            float v1093 = frac(v1088);
                            float v1095 = select(v1093 >= 1.0, 0.99999994, v1093);
                            float v1096 = frac(v1089);
                            float v1098 = select(v1096 >= 1.0, 0.99999994, v1096);
                            bool v1101 = ((5.9604645e-08f) * ((float)v998)) < v1095;
                            bool v1102 = ((5.9604645e-08f) * ((float)(0xffffffu & v987))) < v1098;
                            float v1103 = frac(v1091);
                            float v1105 = select(v1103 >= 1.0, 0.99999994, v1103);
                            uint v1106 = select(v1102, 1u, 0u);
                            bool v1107 = ((5.9604645e-08f) * ((float)(0xffffffu & ((v988 * v998) + v980)))) < v1105;
                            uint v1110 = 1u ^ v1106;
                            float v1113 = (select(v1101, 1.0, 0.0) - v1095) * v415;
                            float v1115 = select(v1107, 1.0, 0.0) - v1105;
                            uint v1119 = select(0.0 > mad(v1115, v425, mad(select(v1102, 1.0, 0.0) - v1098, v413, v1113)), v1110, v1106);
                            uint v1123 = select(v1101, 1u, 0u);
                            uint v1125 = 1u ^ v1123;
                            bool v1126 = 0.0 > mad(v1115, v425, mad(((float)v1119) - v1098, v413, v1113));
                            uint v1127 = select(v1126, v1125, v1123);
                            uint v1128 = select(v1126, v1106, v1119);
                            bool v1136 = 0.0 > mad(v1115, v425, mad(((float)v1128) - v1098, v413, (((float)v1127) - v1095) * v415));
                            uint v1137 = select(v1136, v1123, v1127);
                            uint v1138 = select(v1136, v1106, v1128);
                            bool v1140 = select(v1136, !v1107, v1107);
                            bool v1151 = 0.0 > mad(select(v1140, 1.0, 0.0) - v1105, v425, mad(((float)v1138) - v1098, v413, (((float)v1137) - v1095) * v415));
                            uint v1152 = select(v1107, 1u, 0u);
                            uint v1153 = select(v1151, v1125, v1137);
                            uint v1154 = select(v1151, v1110, v1138);
                            uint v1155 = select(v1151, v1152, select(v1140, 1u, 0u));
                            uint v1156 = 1u ^ v1152;
                            bool v1167 = 0.0 > mad(((float)v1155) - v1105, v425, mad(((float)v1154) - v1098, v413, (((float)v1153) - v1095) * v415));
                            uint v1168 = select(v1167, v1123, v1153);
                            uint v1169 = select(v1167, v1110, v1154);
                            uint v1170 = select(v1167, v1156, v1155);
                            uint v1185 = (uint)((float)p1020);
                            uint v1186 = select(v934, asuint(1.0 - v994), asuint(v992 * v937)) ^ (0x80000000u & asuint(v415));
                            bool v1192 = 0.0 > mad(((float)v1170) - v1105, v425, mad(((float)(int)v1169) - v1098, v413, (((float)v1168) - v1095) * v415));
                            uint v1196 = select(v1192, v1125, v1168);
                            uint v1197 = select(v1192, v1106, v1169);
                            uint v1198 = select(v1192, v1156, v1170);
                            [branch] if (1.0 > select((asuint(v1077) + 0xffffffffu) == v1185, max(max(asfloat(0x7fffffffu & asuint(p1022)), asfloat(0x7fffffffu & asuint(p1021))), asfloat(0x7fffffffu & asuint(v1023))), 0.0)) { // 1051
                                float p1487, p1488, p1489, p1857, p1858, p1859;
                                uint p1492, p1862;
                                uint v1203 = (uint)(int)floor(v1089);
                                uint v1204 = (uint)(int)floor(v1088);
                                uint v1206 = asuint(v1071.x) + 0xffffffffu;
                                uint v1207 = (uint)(int)floor(v1091);
                                uint v1208 = v1197 + v1203;
                                uint v1209 = v1196 + v1204;
                                uint v1210 = asuint(v1071.y) + 0xffffffffu;
                                uint v1212 = select((int)v1208 < (int)0u, v1208, 0u);
                                uint v1214 = select((int)v1208 > (int)0u, v1208, 0u);
                                uint v1216 = select((int)v1214 < (int)v1206, v1214, v1206);
                                uint v1218 = select((int)v1212 > (int)v1216, v1212, v1216);
                                uint v1220 = select((int)v1209 < (int)0u, v1209, 0u);
                                uint v1222 = select((int)v1209 > (int)0u, v1209, 0u);
                                uint v1224 = select((int)v1222 < (int)v1206, v1222, v1206);
                                uint v1226 = select((int)v1220 > (int)v1224, v1220, v1224);
                                uint v1228 = v1198 + v1207;
                                uint v1232 = select((int)v1228 < (int)0u, v1228, 0u);
                                uint v1234 = select((int)v1228 > (int)0u, v1228, 0u);
                                uint v1236 = select((int)v1234 < (int)v1210, v1234, v1210);
                                uint v1238 = select((int)v1232 > (int)v1236, v1232, v1236);
                                uint v1239 = ((asuint(v1071.x) * v1185) * asuint(v1071.x)) * asuint(v1071.y);
                                float4 v1245 = t11[min((((asuint(v1071.y) * v1226) + v1238) + ((asuint(v1071.y) * v1218) * asuint(v1071.x))) + v1239, 0x7ffffffu)];
                                uint v1248 = asuint(v1245.x) >> 29u;
                                [branch] if (or(1u == (1u & v1248), 0xffffffffu == asuint(v1245.x))) { // 1202
                                    p1487 = 0.0; p1488 = 0.0; p1489 = 0.0; p1492 = 0u;
                                } else {
                                    float p1465;
                                    uint v1254 = v1185 << 4u;
                                    float v1256 = 1.0 / v1080;
                                    float4 v1271 = t2.Load<float4>(min(1508u + v1254, v173) + v172);
                                    float v1279 = t2.Load<float>(min(1440u + v1254, v173) + v172);
                                    float v1283 = mad(v1279, mad((0.5 + ((float)v1226)) * v1256, 2.0, -1.0), v1271.y);
                                    float v1284 = mad(v1279, mad((0.5 + ((float)v1218)) * v1256, 2.0, -1.0), v1271.x);
                                    float v1286 = v1283 - v991;
                                    float v1287 = v1284 - v1001;
                                    float v1288 = mad(v1271.w, mad((0.5 + ((float)v1238)) * (1.0 / v1082), 2.0, -1.0), v1271.z);
                                    float v1289 = v1283 - v768;
                                    float v1290 = v1284 - v766;
                                    float v1292 = v1288 - v1007;
                                    float v1293 = v1288 - v762;
                                    float v1296 = mad(v1292, v1292, mad(v1287, v1287, v1286 * v1286));
                                    float v1297 = rsqrt(v1296);
                                    float v1298 = sqrt(v1296);
                                    float v1299 = -v1297;
                                    float v1302 = select(v1286 == 0.0, 0.0, v1286 * v1299);
                                    float v1306 = select(v1287 == 0.0, 0.0, v1287 * v1299);
                                    float v1310 = select(v1292 == 0.0, 0.0, v1292 * v1297);
                                    float v1311 = abs(v1306);
                                    float v1312 = abs(v1302);
                                    float v1320 = min(v1311, v1312) * (1.0 / ((5.421011e-20f) + max(v1311, v1312)));
                                    float v1325 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                    float2 v1328 = t2.Load<float2>(1748u + v171);
                                    float v1336 = mad(mad(mad(mad(mad(v1320, -0.025139097, 0.041903883), v1320, 0.08817707), v1320, -0.24733374), v1320, 0.0061572017), v1320, 0.63622653);
                                    float v1337 = sqrt(1.0 - abs(v1310));
                                    bool v1347 = (-0.0) < v1310;
                                    float v1348 = select(v1311 < v1312, mad(-v1336, v1320, 0.99999595), mad(v1336, v1320, 4.0675855e-06f));
                                    float v1349 = -v1348;
                                    float v1350 = mad(v1337, v1349, v1337);
                                    float v1360 = (float)(1u | (10u * (127u & asuint(v1245.x))));
                                    float v1361 = (float)(1u | (10u * ((asuint(v1245.x) >> 7u) & 1023u)));
                                    uint v1369 = select(0u == (4u & v1248), (asuint(v1245.x) >> 17u) & 4095u, 8189u);
                                    float4 v1380 = t12.GatherRed(s1, float2(v1328.x * mad(4.0, asfloat(select(v1347, asuint(mad(v1349, v1337, 1.0)), asuint(v1350)) ^ (0x80000000u & asuint(v1306))), 4.0 + v1360), v1328.y * mad(4.0, asfloat(select(v1347, asuint(1.0 - v1350), asuint(v1348 * v1337)) ^ (0x80000000u & asuint(v1302))), 4.0 + v1361)));
                                    float v1392 = rsqrt(mad(v1293, v1293, mad(v1290, v1290, v1289 * v1289)));
                                    float4 v1394 = t18.SampleLevel(s1, float2(v1328.x * (mad(asfloat(v1009), 4.0, 4.0) + v1360), v1328.y * (mad(asfloat(v1186), 4.0, 4.0) + v1361)), 0.0);
                                    float v1417 = frac(mad(asfloat(select(v1347, asuint(mad(v1349, v1337, 1.0)), asuint(v1350)) ^ (0x80000000u & asuint(v1306))), 4.0, 3.5));
                                    float v1419 = select(v1417 >= 1.0, 0.99999994, v1417);
                                    float v1423 = select(abs(v1380.x) >= v1298, 1.0, 0.0);
                                    float v1426 = select(abs(v1380.w) >= v1298, 1.0, 0.0);
                                    float v1430 = mad(select(abs(v1380.z) >= v1298, 1.0, 0.0) - v1426, v1419, v1426);
                                    float v1434 = frac(mad(asfloat(select(v1347, asuint(1.0 - v1350), asuint(v1348 * v1337)) ^ (0x80000000u & asuint(v1302))), 4.0, 3.5));
                                    float v1451 = max(0.0, mad(mad(v1419, select(abs(v1380.y) >= v1298, 1.0, 0.0) - v1423, v1423) - v1430, select(v1434 >= 1.0, 0.99999994, v1434), v1430)) * max(0.0, mad(select(v1293 == 0.0, 0.0, v1392 * v1293), v425, mad(select(v1290 == 0.0, 0.0, v1392 * v1290), v413, select(v1289 == 0.0, 0.0, v1392 * v1289) * v415)));
                                    bool v1453 = 8191u == v545;
                                    [branch] if (v1453) { // 1253
                                        p1465 = select(or(and(8189u != v1369, 0u != v1369), v1451 == 0.0), 0.0, v1451);
                                    } else {
                                        p1465 = asfloat(v1369);
                                    }
                                    float v1473 = select(v1453, asfloat(select(v1453, asuint(p1465), select(asuint(p1465) == v545, 0x3f800000u, 0u))), v1451 * asfloat(select(v1453, asuint(p1465), select(asuint(p1465) == v545, 0x3f800000u, 0u))));
                                    bool v1475 = and(8190u == v545, !v1453);
                                    float v1477 = select(v1475, v1451, v1473);
                                    p1487 = v1325 * v1394.z; p1488 = v1325 * v1394.y; p1489 = v1325 * v1394.x;
                                    p1492 = select(0.2 > v1477, asuint((24.999998 * (v1477 * v1477)) * v1477), select(v1475, asuint(v1451), asuint(v1473)));
                                }
                                [branch] if (0.01 > asfloat(p1492)) { // 1485
                                    uint p1517, p1518, p1524, p1830;
                                    float p1519, p1520, p1521, p1825, p1826, p1827;
                                    uint v1505 = v1185 << 4u;
                                    float v1507 = mad(asfloat(v1009), 4.0, 4.0);
                                    float v1510 = mad(asfloat(v1186), 4.0, 4.0);
                                    bool v1512 = 8191u == v545;
                                    bool v1513 = 8190u == v545;
                                    uint v1515 = 1508u + v1505;
                                    p1517 = 0u; p1518 = 0u; p1519 = p1487; p1520 = p1488; p1521 = p1489; p1524 = p1492;
                                    [loop] while (true) { // 1516
                                        uint v1535 = p1518 >> 2u;
                                        uint v1537 = (p1518 >> 1u) & 1u;
                                        uint v1538 = p1518 & 1u;
                                        [branch] if (or(or(v1538 != v1198, v1537 != v1196), v1535 != v1197)) { // 1516
                                            uint v1546 = v1535 + v1203;
                                            uint v1547 = v1537 + v1204;
                                            uint v1549 = select((int)v1546 < (int)0u, v1546, 0u);
                                            uint v1551 = select((int)v1546 > (int)0u, v1546, 0u);
                                            uint v1553 = select((int)v1551 < (int)v1206, v1551, v1206);
                                            uint v1555 = select((int)v1549 > (int)v1553, v1549, v1553);
                                            uint v1557 = select((int)v1547 < (int)0u, v1547, 0u);
                                            uint v1559 = select((int)v1547 > (int)0u, v1547, 0u);
                                            uint v1561 = select((int)v1559 < (int)v1206, v1559, v1206);
                                            uint v1563 = select((int)v1557 > (int)v1561, v1557, v1561);
                                            uint v1564 = v1538 + v1207;
                                            uint v1568 = select((int)v1564 < (int)0u, v1564, 0u);
                                            uint v1570 = select((int)v1564 > (int)0u, v1564, 0u);
                                            uint v1572 = select((int)v1570 < (int)v1210, v1570, v1210);
                                            uint v1574 = select((int)v1568 > (int)v1572, v1568, v1572);
                                            float4 v1580 = t11[min((((asuint(v1071.y) * v1563) + v1574) + ((asuint(v1071.y) * v1555) * asuint(v1071.x))) + v1239, 0x7ffffffu)];
                                            uint v1583 = asuint(v1580.x) >> 29u;
                                            [branch] if (or(1u == (1u & v1583), 0xffffffffu == asuint(v1580.x))) { // 1545
                                                p1825 = 0.0; p1826 = 0.0; p1827 = 0.0; p1830 = 0u;
                                            } else {
                                                float p1804;
                                                float v1590 = 1.0 / v1080;
                                                float4 v1604 = t2.Load<float4>(min(v1515, v173) + v172);
                                                float v1612 = t2.Load<float>(min(v1505 + 1440u, v173) + v172);
                                                float v1617 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                                float2 v1620 = t2.Load<float2>(1748u + v171);
                                                float v1624 = mad(v1604.w, mad((0.5 + ((float)v1574)) * (1.0 / v1082), 2.0, -1.0), v1604.z);
                                                float v1625 = mad(v1612, mad((0.5 + ((float)v1563)) * v1590, 2.0, -1.0), v1604.y);
                                                float v1626 = mad(v1612, mad((0.5 + ((float)v1555)) * v1590, 2.0, -1.0), v1604.x);
                                                float v1628 = v1624 - v1007;
                                                float v1629 = v1625 - v991;
                                                float v1630 = v1626 - v1001;
                                                float v1631 = v1625 - v768;
                                                float v1632 = v1626 - v766;
                                                float v1633 = v1624 - v762;
                                                float v1637 = mad(v1628, v1628, mad(v1630, v1630, v1629 * v1629));
                                                float v1638 = rsqrt(v1637);
                                                float v1639 = sqrt(v1637);
                                                float v1640 = -v1638;
                                                float v1643 = select(v1629 == 0.0, 0.0, v1629 * v1640);
                                                float v1647 = select(v1630 == 0.0, 0.0, v1630 * v1640);
                                                float v1651 = select(v1628 == 0.0, 0.0, v1628 * v1638);
                                                float v1652 = abs(v1647);
                                                float v1653 = abs(v1643);
                                                float v1658 = min(v1652, v1653) * (1.0 / ((5.421011e-20f) + max(v1652, v1653)));
                                                float v1668 = mad(mad(mad(mad(mad(v1658, -0.025139097, 0.041903883), v1658, 0.08817707), v1658, -0.24733374), v1658, 0.0061572017), v1658, 0.63622653);
                                                float v1669 = sqrt(1.0 - abs(v1651));
                                                bool v1680 = (-0.0) < v1651;
                                                float v1681 = select(v1652 < v1653, mad(-v1668, v1658, 0.99999595), mad(v1668, v1658, 4.0675855e-06f));
                                                float v1682 = -v1681;
                                                float v1683 = mad(v1669, v1682, v1669);
                                                float v1693 = (float)(1u | (10u * (127u & asuint(v1580.x))));
                                                float v1694 = (float)(1u | (10u * ((asuint(v1580.x) >> 7u) & 1023u)));
                                                float4 v1713 = t12.GatherRed(s1, float2(v1620.x * mad(4.0, asfloat(select(v1680, asuint(mad(v1682, v1669, 1.0)), asuint(v1683)) ^ (0x80000000u & asuint(v1647))), 4.0 + v1693), v1620.y * mad(4.0, asfloat(select(v1680, asuint(1.0 - v1683), asuint(v1681 * v1669)) ^ (0x80000000u & asuint(v1643))), 4.0 + v1694)));
                                                float v1721 = rsqrt(mad(v1633, v1633, mad(v1632, v1632, v1631 * v1631)));
                                                float4 v1723 = t18.SampleLevel(s1, float2(v1620.x * (v1507 + v1693), v1620.y * (v1510 + v1694)), 0.0);
                                                float v1738 = frac(mad(asfloat(select(v1680, asuint(1.0 - v1683), asuint(v1681 * v1669)) ^ (0x80000000u & asuint(v1643))), 4.0, 3.5));
                                                float v1754 = frac(mad(asfloat(select(v1680, asuint(mad(v1682, v1669, 1.0)), asuint(v1683)) ^ (0x80000000u & asuint(v1647))), 4.0, 3.5));
                                                float v1756 = select(v1754 >= 1.0, 0.99999994, v1754);
                                                float v1758 = select(abs(v1713.x) >= v1639, 1.0, 0.0);
                                                float v1762 = select(abs(v1713.w) >= v1639, 1.0, 0.0);
                                                float v1767 = mad(select(abs(v1713.z) >= v1639, 1.0, 0.0) - v1762, v1756, v1762);
                                                float v1785 = max(0.0, mad(mad(v1756, select(abs(v1713.y) >= v1639, 1.0, 0.0) - v1758, v1758) - v1767, select(v1738 >= 1.0, 0.99999994, v1738), v1767)) * max(0.0, mad(select(v1633 == 0.0, 0.0, v1721 * v1633), v425, mad(select(v1632 == 0.0, 0.0, v1721 * v1632), v413, select(v1631 == 0.0, 0.0, v1721 * v1631) * v415)));
                                                uint v1788 = select(0u == (4u & v1583), (asuint(v1580.x) >> 17u) & 4095u, 8189u);
                                                [branch] if (v1512) { // 1588
                                                    p1804 = select(or(and(8189u != v1788, 0u != v1788), v1785 == 0.0), 0.0, v1785);
                                                } else {
                                                    p1804 = asfloat(v1788);
                                                }
                                                float v1810 = select(v1512, asfloat(select(v1512, asuint(p1804), select(asuint(p1804) == v545, 0x3f800000u, 0u))), v1785 * asfloat(select(v1512, asuint(p1804), select(asuint(p1804) == v545, 0x3f800000u, 0u))));
                                                bool v1812 = and(!v1512, v1513);
                                                float v1814 = select(v1812, v1785, v1810);
                                                p1825 = v1617 * v1723.z; p1826 = v1617 * v1723.y; p1827 = v1617 * v1723.x;
                                                p1830 = select(0.2 > v1814, asuint((24.999998 * (v1814 * v1814)) * v1814), select(v1812, asuint(v1785), asuint(v1810)));
                                            }
                                        } else {
                                            p1825 = p1519; p1826 = p1520; p1827 = p1521; p1830 = p1524;
                                        }
                                        uint v1841 = p1518 + 1u;
                                        [branch] if (or(v1841 > 7u, 0.01 <= asfloat(p1830))) { // 1824
                                            break;
                                        } else {
                                            uint v1849 = p1517 + 1u;
                                            [branch] if (v1849 < 4096u) { // 1848
                                                p1517 = v1849; p1518 = v1841; p1519 = p1825; p1520 = p1826; p1521 = p1827; p1524 = p1830;
                                            } else {
                                                return;
                                            }
                                        }
                                    }
                                    p1857 = p1825; p1858 = p1826; p1859 = p1827; p1862 = p1830;
                                } else {
                                    p1857 = p1487; p1858 = p1488; p1859 = p1489; p1862 = p1492;
                                }
                                float v1876 = select(0.01 < asfloat(p1862), 1.0, 0.0);
                                p1888 = v1876 * p1857; p1889 = v1876 * p1858; p1896 = v1876 * p1859;
                            } else {
                                p1888 = 0.0; p1889 = 0.0; p1896 = 0.0;
                            }
                            p1946 = p1888 * ((asfloat(v942.y) * (1.0 - p532)) + p532); p1947 = p1889 * mad(asfloat(v942.y), 1.0 - p533, p533); p1948 = p1896 * mad(asfloat(v942.y), 1.0 - p534, p534);
                        }
                    }
                }
                bool v1983 = !v553;
                bool v1984 = and(v890, v1983);
                [branch] if (v1984) { // 1944
                    p17343 = p1946; p17344 = p1947; p17345 = p1948;
                } else {
                    float p2134, p2217, p2218, p2219, p3407, p3411, p3413, p3582, p3583, p3584, p3622, p3623, p3624, p4481, p6891, p6892;
                    float p6893, p6894, p6895, p6896, p6897, p6898, p6899, p6909, p11432, p11433, p11434, p11635, p11636, p11637, p17184, p17185;
                    float p17186, p17277, p17278, p17279;
                    uint p2211, p2212, p2255, p3620, p3621, p4477, p4478, p4479;
                    bool p2222, p3630;
                    float v2001 = p537 - v415;
                    float v2003 = p538 - v413;
                    float v2005 = p536 - v425;
                    float v2010 = rsqrt(mad(v2005, v2005, mad(v2003, v2003, v2001 * v2001)));
                    float v2015 = min(mad(saturate(v548 * 4.0), 0.2, 0.05), v548);
                    uint v2024 = (0xc083c5u * (asuint(0.0 - v415) & 0xffffffu)) + 0x3c6ef35fu;
                    uint v2027 = (0xc083c5u * (asuint(v807) & 0xffffffu)) + 0x3c6ef35fu;
                    float v2029 = mad(v2015 * v2003, v2010, v766);
                    float v2031 = mad(v2015 * v2005, v2010, v762);
                    uint v2034 = v2027 & 0xffffffu;
                    uint v2036 = ((v2024 & 0xffffffu) * v2034) + ((0xc083c5u * (asuint(0.0 - v413) & 0xffffffu)) + 0x3c6ef35fu);
                    float v2037 = mad(v2015 * v2001, v2010, v768);
                    uint v2040 = v2036 & 0xffffffu;
                    uint v2042 = (v2040 * v2034) + v2024;
                    uint v2047 = (v2040 * (v2042 & 0xffffffu)) + v2027;
                    uint v2048 = (v2042 >> 12u) ^ v2042;
                    uint v2050 = (v2047 >> 12u) ^ v2047;
                    uint v2052 = v2050 & 0xffffffu;
                    uint v2056 = (((v2048 & 0xffffffu) * v2052) + ((v2036 >> 12u) ^ v2036)) & 0xffffffu;
                    uint v2060 = ((v2056 * v2052) + v2048) & 0xffffffu;
                    float v2065 = (5.9604645e-08f) * ((float)(0xffffffu & ((v2056 * v2060) + v2050)));
                    float v2069 = (5.9604645e-08f) * ((float)v2060);
                    float v2076 = (5.9604645e-08f) * ((float)v2056);
                    bool v2082 = and(v645, v643);
                    bool v2085 = and(v645, v643);
                    [branch] if (select(v890, select(v646, v2085, true), select(v646, v2082, true))) { // 1995
                        p2134 = 1.0;
                    } else {
                        uint4 v2091 = b129[179u];
                        uint v2098 = 0x7fffffffu & asuint((1.0 / asfloat(v2091.x)) * 2.0);
                        uint4 v2105 = b129[33u];
                        uint4 v2108 = b129[34u];
                        float4 v2121 = h652.SampleLevel(s0, float2(mad(asfloat(v2105.x), v780, asfloat(v2108.x)), mad(-v790, asfloat(v2105.y), 1.0 - asfloat(v2108.y))), 0.0);
                        p2134 = saturate(asfloat(select(v2098 == 0x7f800000u, v2098, asuint((1.0 / asfloat(v2091.x)) * 2.0))) * (asfloat(v2091.x) + (v775 - v2121.x)));
                    }
                    float4 v2155 = t2.Load<float4>(1588u + v171);
                    float4 v2162 = t2.Load<float4>(1668u + v171);
                    p2211 = 0u; p2212 = 0u; p2217 = mad(v2155.w, v2029, v2162.x); p2218 = mad(v2162.w, v2031, v2162.z); p2219 = mad(v2155.w, v2037, v2162.y); p2222 = true;
                    [loop] while (true) { // 2210
                        [branch] if (or(abs(p2218) >= 1.0, or(abs(p2219) >= 1.0, abs(p2217) >= 1.0))) { // 2210
                            float v2247 = t2.Load<float>(1840u + v171);
                            p2255 = select((asuint(v2247) + 0xffffffffu) > p2212, 0xffffffffu, 0u);
                        } else {
                            p2255 = 0u;
                        }
                        bool v2256 = 0xffffffffu == p2255;
                        [branch] if (and(p2222, v2256)) { // 2254
                            uint v17309 = p2212 + 1u;
                            uint v17310 = v17309 << 4u;
                            float v17315 = t2.Load<float>(min(v17310 + 1600u, v173) + v172);
                            float4 v17319 = t2.Load<float4>(min(v17310 + 1668u, v173) + v172);
                            uint v17334 = p2211 + 1u;
                            [branch] if (v17334 < 4096u) { // 17308
                                p2211 = v17334; p2212 = v17309; p2217 = mad(v17315, v2029, v17319.x); p2218 = mad(v17319.w, v2031, v17319.z); p2219 = mad(v17315, v2037, v17319.y); p2222 = v2256;
                            } else {
                                return;
                            }
                        } else {
                            break;
                        }
                    }
                    float2 v2270 = t2.Load<float2>(v174);
                    float v2276 = t2.Load<float>(1840u + v171);
                    float v2279 = (float)asuint(v2270.x);
                    float v2283 = (float)asuint(v2270.y);
                    float v2286 = max(0.0, mad(v2279, mad(p2219, 0.5, 0.5), -0.5));
                    float v2288 = max(0.0, mad(v2279, mad(p2217, 0.5, 0.5), -0.5));
                    uint v2290 = asuint(v2276) + 0xffffffffu;
                    float v2291 = max(0.0, mad(v2283, mad(p2218, 0.5, 0.5), -0.5));
                    float v2293 = frac(v2286);
                    float v2295 = select(v2293 >= 1.0, 0.99999994, v2293);
                    float v2296 = frac(v2288);
                    float v2298 = select(v2296 >= 1.0, 0.99999994, v2296);
                    float v2306 = frac(v2291);
                    float v2308 = select(v2306 >= 1.0, 0.99999994, v2306);
                    bool v2310 = v2069 < v2295;
                    bool v2311 = v2076 < v2298;
                    bool v2315 = v2065 < v2308;
                    uint v2320 = select(v2311, 1u, 0u);
                    uint v2326 = 1u ^ v2320;
                    float v2328 = select(v2315, 1.0, 0.0) - v2308;
                    float v2329 = (asfloat(select(v2310, 0x3f800000u, 0u)) - v2295) * p537;
                    uint v2333 = select(0.0 > mad(v2328, p536, mad(select(v2311, 1.0, 0.0) - v2298, p538, v2329)), v2326, v2320);
                    uint v2337 = select(v2310, 1u, 0u);
                    uint v2340 = 1u ^ v2337;
                    bool v2342 = 0.0 > mad(v2328, p536, mad(((float)v2333) - v2298, p538, v2329));
                    uint v2344 = select(v2342, v2340, v2337);
                    uint v2345 = select(v2342, v2320, v2333);
                    bool v2354 = 0.0 > mad(v2328, p536, mad(((float)v2345) - v2298, p538, (((float)v2344) - v2295) * p537));
                    uint v2355 = select(v2354, v2337, v2344);
                    uint v2356 = select(v2354, v2320, v2345);
                    bool v2358 = select(v2354, select(v2315, false, true), v2315);
                    bool v2370 = 0.0 > mad(select(v2358, 1.0, 0.0) - v2308, p536, mad(((float)v2356) - v2298, p538, (((float)v2355) - v2295) * p537));
                    uint v2371 = select(v2315, 1u, 0u);
                    uint v2372 = select(v2370, v2340, v2355);
                    uint v2373 = select(v2370, v2326, v2356);
                    uint v2374 = select(v2370, v2371, select(v2358, 1u, 0u));
                    uint v2375 = 1u ^ v2371;
                    bool v2392 = 0.0 > mad(((float)v2374) - v2308, p536, mad(((float)v2373) - v2298, p538, (((float)v2372) - v2295) * p537));
                    uint v2393 = select(v2392, v2337, v2372);
                    uint v2395 = select(v2392, v2326, v2373);
                    uint v2396 = select(v2392, v2375, v2374);
                    uint v2406 = (uint)((float)p2212);
                    bool v2422 = 0.0 > mad(((float)v2396) - v2308, p536, mad(((float)(int)v2395) - v2298, p538, (((float)(v2393 & 255u)) - v2295) * p537));
                    uint v2428 = select(v2422, v2375, v2396);
                    uint v2430 = select(v2422, v2340, v2393);
                    uint v2432 = select(v2422, v2320, v2395);
                    [branch] if (select(1.0 > asfloat(select(v2290 == v2406, asuint(max(max(asfloat(0x7fffffffu & asuint(p2217)), asfloat(0x7fffffffu & asuint(p2219))), asfloat(0x7fffffffu & asuint(p2218)))), 0u)), v1984, true)) { // 2259
                        p3407 = 0.0; p3411 = 0.0; p3413 = 0.0;
                    } else {
                        float p2876, p2877, p2878, p3367, p3368, p3369;
                        uint p2884, p3375;
                        uint v2438 = (uint)(int)floor(v2288);
                        uint v2439 = (uint)(int)floor(v2286);
                        uint v2441 = asuint(v2270.x) + 0xffffffffu;
                        uint v2442 = v2432 + v2438;
                        uint v2443 = v2430 + v2439;
                        uint v2444 = asuint(v2270.y) + 0xffffffffu;
                        uint v2446 = select((int)v2442 < (int)0u, v2442, 0u);
                        uint v2448 = select((int)v2442 > (int)0u, v2442, 0u);
                        uint v2450 = select((int)v2448 < (int)v2441, v2448, v2441);
                        uint v2452 = select((int)v2446 > (int)v2450, v2446, v2450);
                        uint v2453 = (uint)(int)floor(v2291);
                        uint v2455 = select((int)v2443 < (int)0u, v2443, 0u);
                        uint v2457 = select((int)v2443 > (int)0u, v2443, 0u);
                        uint v2459 = select((int)v2457 < (int)v2441, v2457, v2441);
                        uint v2461 = select((int)v2455 > (int)v2459, v2455, v2459);
                        uint v2464 = v2428 + v2453;
                        uint v2467 = select((int)v2464 < (int)0u, v2464, 0u);
                        uint v2469 = select((int)v2464 > (int)0u, v2464, 0u);
                        uint v2471 = select((int)v2469 < (int)v2444, v2469, v2444);
                        uint v2473 = select((int)v2467 > (int)v2471, v2467, v2471);
                        uint v2474 = ((asuint(v2270.x) * v2406) * asuint(v2270.x)) * asuint(v2270.y);
                        float4 v2480 = t11[min((((asuint(v2270.y) * v2461) + v2473) + ((asuint(v2270.y) * v2452) * asuint(v2270.x))) + v2474, 0x7ffffffu)];
                        uint v2483 = asuint(v2480.x) >> 29u;
                        [branch] if (or(1u == (1u & v2483), 0xffffffffu == asuint(v2480.x))) { // 2437
                            p2876 = 0.0; p2877 = 0.0; p2878 = 0.0; p2884 = 0u;
                        } else {
                            float p2842;
                            uint v2490 = v2406 << 4u;
                            float v2492 = 1.0 / v2279;
                            float v2503 = 1.0233277 * p536;
                            float v2504 = 0.8580852 * p538;
                            float4 v2510 = t2.Load<float4>(min(1508u + v2490, v173) + v172);
                            float v2518 = t2.Load<float>(min(1440u + v2490, v173) + v172);
                            uint v2521 = (131071u & asuint(v2480.x)) * 56u;
                            uint v2524 = (v4.y >> 20u) & 12u;
                            float2 v2526 = t4.Load<float2>((v2521 + 48u) + v2524);
                            float4 v2533 = t4.Load<float4>((v2521 + 32u) + v2524);
                            float v2547 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                            float v2554 = mad(v2518, mad((0.5 + ((float)v2461)) * v2492, 2.0, -1.0), v2510.y) - v2037;
                            float v2555 = mad(v2518, mad((0.5 + ((float)v2452)) * v2492, 2.0, -1.0), v2510.x) - v2029;
                            float v2558 = mad(v2510.w, mad((0.5 + ((float)v2473)) * (1.0 / v2283), 2.0, -1.0), v2510.z) - v2031;
                            float v2560 = mad(v2558, v2558, mad(v2555, v2555, v2554 * v2554));
                            float v2561 = rsqrt(v2560);
                            float v2562 = -v2561;
                            bool v2564 = v2554 == 0.0;
                            float v2565 = select(v2564, 0.0, v2554 * v2562);
                            bool v2568 = v2555 == 0.0;
                            float v2569 = select(v2568, 0.0, v2555 * v2562);
                            float v2573 = select(v2558 == 0.0, 0.0, v2558 * v2561);
                            float v2574 = abs(v2569);
                            float v2575 = abs(v2565);
                            float v2583 = min(v2574, v2575) * (1.0 / ((5.421011e-20f) + max(v2574, v2575)));
                            float2 v2586 = t2.Load<float2>(1748u + v171);
                            float v2594 = mad(mad(mad(mad(mad(v2583, -0.025139097, 0.041903883), v2583, 0.08817707), v2583, -0.24733374), v2583, 0.0061572017), v2583, 0.63622653);
                            float v2595 = sqrt(1.0 - abs(v2573));
                            float4 v2600 = t4.Load<float4>(v2521 + v2524);
                            bool v2612 = (-0.0) < v2573;
                            float v2613 = select(v2574 < v2575, mad(-v2594, v2583, 0.99999595), mad(v2594, v2583, 4.0675855e-06f));
                            float v2614 = -v2613;
                            float v2615 = mad(v2595, v2614, v2595);
                            float4 v2621 = t4.Load<float4>((v2521 + 16u) + v2524);
                            float v2652 = frac(mad(asfloat(select(v2612, asuint(1.0 - v2615), asuint(v2613 * v2595)) ^ (0x80000000u & asuint(v2565))), 4.0, 3.5));
                            float4 v2655 = t12.GatherRed(s1, float2(v2586.x * mad(4.0, asfloat(select(v2612, asuint(mad(v2614, v2595, 1.0)), asuint(v2615)) ^ (0x80000000u & asuint(v2569))), 4.0 + ((float)(1u | (10u * (127u & asuint(v2480.x)))))), v2586.y * mad(4.0, asfloat(select(v2612, asuint(1.0 - v2615), asuint(v2613 * v2595)) ^ (0x80000000u & asuint(v2565))), 4.0 + ((float)(1u | (10u * ((131071u & asuint(v2480.x)) >> 7u)))))));
                            float v2666 = 1.0233277 * p537;
                            float v2667 = 1.0233277 * p538;
                            float v2702 = v2504 * p536;
                            float v2712 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                            float v2720 = (0.8580852 * p537) * p536;
                            float v2721 = 3.4641016 * v2518;
                            float v2725 = v2504 * p537;
                            float v2737 = select(v2721 == 0.0, 0.0, v2721 * v2492);
                            float v2739 = mad(p536 * p536, 0.7431249, -0.24770829);
                            float v2755 = min(abs(v2655.w), v2737);
                            float v2761 = min(abs(v2655.x), v2737);
                            float v2769 = frac(mad(asfloat(select(v2612, asuint(mad(v2614, v2595, 1.0)), asuint(v2615)) ^ (0x80000000u & asuint(v2569))), 4.0, 3.5));
                            float v2771 = select(v2769 >= 1.0, 0.99999994, v2769);
                            float v2779 = mad(min(abs(v2655.z), v2737) - v2755, v2771, v2755);
                            uint v2815 = select(0u == (4u & v2483), (asuint(v2480.x) >> 17u) & 4095u, 8189u);
                            float v2818 = select(mad(mad(min(abs(v2655.y), v2737) - v2761, v2771, v2761) - v2779, select(v2652 >= 1.0, 0.99999994, v2652), v2779) >= sqrt(v2560), 1.0, 0.0) * max(0.0, mad(v2573, p536, mad(select(v2568, 0.0, v2561 * v2555), p538, select(v2564, 0.0, v2561 * v2554) * p537)));
                            bool v2822 = 8191u == v545;
                            [branch] if (v2822) { // 2489
                                p2842 = select(select(and(8189u != v2815, 0u != v2815), false, select(v890, v553, true)), v2818 * (1.0 - asfloat(v554)), v2818 * asfloat(v554));
                            } else {
                                p2842 = asfloat(v2815);
                            }
                            bool v2845 = select(v2822, false, select(v890, v553, true));
                            float v2853 = select(v2845, v2818 * asfloat(select(v2845, select(asuint(p2842) == v545, 0x3f800000u, 0u), asuint(p2842))), asfloat(select(v2845, select(asuint(p2842) == v545, 0x3f800000u, 0u), asuint(p2842))));
                            bool v2856 = and(v2845, 8190u == v545);
                            float v2858 = select(v2856, v2818, v2853);
                            p2876 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2526.y)), v2739, mad(f16tof32(asuint(v2533.w) >> 16u), v2712, mad(f16tof32(asuint(v2533.w)), v2725, mad(f16tof32(asuint(v2533.y)), v2720, mad(f16tof32(asuint(v2621.w)), v2702, mad(f16tof32(asuint(v2621.y) >> 16u), v2667, mad(f16tof32(asuint(v2621.y)), v2503, mad(f16tof32(asuint(v2600.w)), v2666, f16tof32(asuint(v2600.y)) * 0.88622755)))))))))) * 0.5);
                            p2877 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2526.x) >> 16u), v2739, mad(f16tof32(asuint(v2533.z) >> 16u), v2725, mad(f16tof32(asuint(v2533.y) >> 16u), v2712, mad(f16tof32(asuint(v2533.x) >> 16u), v2720, mad(f16tof32(asuint(v2621.z) >> 16u), v2702, mad(f16tof32(asuint(v2621.x) >> 16u), v2503, mad(f16tof32(asuint(v2600.w) >> 16u), v2667, mad(f16tof32(asuint(v2600.z) >> 16u), v2666, f16tof32(asuint(v2600.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                            p2878 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2526.x)), v2739, mad(f16tof32(asuint(v2533.z)), v2725, mad(f16tof32(asuint(v2533.x)), v2720, mad(f16tof32(asuint(v2621.w) >> 16u), v2712, mad(f16tof32(asuint(v2621.z)), v2702, mad(f16tof32(asuint(v2621.x)), v2503, mad(f16tof32(asuint(v2600.z)), v2666, mad(f16tof32(asuint(v2600.y) >> 16u), v2667, f16tof32(asuint(v2600.x)) * 0.88622755)))))))))) * 0.5);
                            p2884 = select(0.2 > v2858, asuint((24.999998 * (v2858 * v2858)) * v2858), select(v2856, asuint(v2818), asuint(v2853)));
                        }
                        [branch] if (0.01 > asfloat(p2884)) { // 2867
                            uint p2924, p2925, p2934, p3343;
                            float p2926, p2927, p2928, p3335, p3336, p3337;
                            float v2891 = 0.8580852 * p538;
                            uint v2893 = v2406 << 4u;
                            float v2896 = v2891 * p536;
                            float v2898 = mad(p536 * p536, 0.7431249, -0.24770829);
                            float v2901 = 1.0233277 * p537;
                            float v2902 = 1.0233277 * p536;
                            float v2904 = 1.0233277 * p538;
                            float v2905 = (0.8580852 * p537) * p536;
                            float v2907 = v2891 * p537;
                            float v2909 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                            uint v2917 = 1508u + v2893;
                            bool v2918 = 8191u == v545;
                            bool v2919 = 8190u == v545;
                            float v2921 = 1.0 - asfloat(v554);
                            p2924 = 0u; p2925 = 0u; p2926 = p2876; p2927 = p2877; p2928 = p2878; p2934 = p2884;
                            [loop] while (true) { // 2923
                                uint v2935 = p2925 >> 2u;
                                uint v2937 = (p2925 >> 1u) & 1u;
                                uint v2938 = p2925 & 1u;
                                [branch] if (or(or(v2938 != v2428, v2937 != v2430), v2935 != v2432)) { // 2923
                                    uint v2946 = v2935 + v2438;
                                    uint v2947 = v2937 + v2439;
                                    uint v2949 = select((int)v2946 < (int)0u, v2946, 0u);
                                    uint v2951 = select((int)v2946 > (int)0u, v2946, 0u);
                                    uint v2953 = select((int)v2951 < (int)v2441, v2951, v2441);
                                    uint v2955 = select((int)v2949 > (int)v2953, v2949, v2953);
                                    uint v2957 = select((int)v2947 < (int)0u, v2947, 0u);
                                    uint v2959 = select((int)v2947 > (int)0u, v2947, 0u);
                                    uint v2961 = select((int)v2959 < (int)v2441, v2959, v2441);
                                    uint v2963 = select((int)v2957 > (int)v2961, v2957, v2961);
                                    uint v2964 = v2938 + v2453;
                                    uint v2968 = select((int)v2964 < (int)0u, v2964, 0u);
                                    uint v2970 = select((int)v2964 > (int)0u, v2964, 0u);
                                    uint v2972 = select((int)v2970 < (int)v2444, v2970, v2444);
                                    uint v2974 = select((int)v2968 > (int)v2972, v2968, v2972);
                                    float4 v2980 = t11[min((((asuint(v2270.y) * v2963) + v2974) + ((asuint(v2270.y) * v2955) * asuint(v2270.x))) + v2474, 0x7ffffffu)];
                                    uint v2983 = asuint(v2980.x) >> 29u;
                                    uint v2985 = 131071u & asuint(v2980.x);
                                    [branch] if (or(1u == (1u & v2983), 0xffffffffu == asuint(v2980.x))) { // 2945
                                        p3335 = 0.0; p3336 = 0.0; p3337 = 0.0; p3343 = 0u;
                                    } else {
                                        float p3313;
                                        float v2991 = 1.0 / v2279;
                                        float4 v3009 = t2.Load<float4>(min(v2917, v173) + v172);
                                        float v3017 = t2.Load<float>(min(v2893 + 1440u, v173) + v172);
                                        float v3022 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                        float2 v3025 = t2.Load<float2>(1748u + v171);
                                        float v3031 = mad(v3017, mad((0.5 + ((float)v2963)) * v2991, 2.0, -1.0), v3009.y) - v2037;
                                        float v3032 = mad(v3017, mad((0.5 + ((float)v2955)) * v2991, 2.0, -1.0), v3009.x) - v2029;
                                        float v3035 = mad(v3009.w, mad((0.5 + ((float)v2974)) * (1.0 / v2283), 2.0, -1.0), v3009.z) - v2031;
                                        float v3037 = mad(v3035, v3035, mad(v3032, v3032, v3031 * v3031));
                                        float v3038 = rsqrt(v3037);
                                        float v3039 = -v3038;
                                        bool v3041 = v3031 == 0.0;
                                        float v3042 = select(v3041, 0.0, v3031 * v3039);
                                        bool v3045 = v3032 == 0.0;
                                        float v3046 = select(v3045, 0.0, v3032 * v3039);
                                        float v3050 = select(v3035 == 0.0, 0.0, v3035 * v3038);
                                        float v3051 = abs(v3046);
                                        float v3052 = abs(v3042);
                                        float v3057 = min(v3051, v3052) * (1.0 / ((5.421011e-20f) + max(v3051, v3052)));
                                        float v3067 = mad(mad(mad(mad(mad(v3057, -0.025139097, 0.041903883), v3057, 0.08817707), v3057, -0.24733374), v3057, 0.0061572017), v3057, 0.63622653);
                                        float v3068 = sqrt(1.0 - abs(v3050));
                                        uint v3072 = v2985 * 56u;
                                        uint v3074 = (v4.y >> 20u) & 12u;
                                        float4 v3076 = t4.Load<float4>(v3072 + v3074);
                                        bool v3090 = (-0.0) < v3050;
                                        float v3091 = select(v3051 < v3052, mad(-v3067, v3057, 0.99999595), mad(v3067, v3057, 4.0675855e-06f));
                                        float v3092 = -v3091;
                                        float v3093 = mad(v3068, v3092, v3068);
                                        float4 v3105 = t4.Load<float4>((v3072 + 16u) + v3074);
                                        float4 v3125 = t4.Load<float4>((v3072 + 32u) + v3074);
                                        float4 v3142 = t12.GatherRed(s1, float2(v3025.x * mad(4.0, asfloat(select(v3090, asuint(mad(v3092, v3068, 1.0)), asuint(v3093)) ^ (0x80000000u & asuint(v3046))), 4.0 + ((float)(1u | (10u * (127u & asuint(v2980.x)))))), v3025.y * mad(4.0, asfloat(select(v3090, asuint(1.0 - v3093), asuint(v3091 * v3068)) ^ (0x80000000u & asuint(v3042))), 4.0 + ((float)(1u | (10u * (v2985 >> 7u)))))));
                                        float2 v3149 = t4.Load<float2>((v3072 + 48u) + v3074);
                                        float v3180 = 3.4641016 * v3017;
                                        float v3191 = select(v3180 == 0.0, 0.0, v3180 * v2991);
                                        float v3223 = min(abs(v3142.w), v3191);
                                        float v3232 = min(abs(v3142.x), v3191);
                                        float v3240 = frac(mad(asfloat(select(v3090, asuint(mad(v3092, v3068, 1.0)), asuint(v3093)) ^ (0x80000000u & asuint(v3046))), 4.0, 3.5));
                                        float v3242 = select(v3240 >= 1.0, 0.99999994, v3240);
                                        float v3250 = mad(min(abs(v3142.z), v3191) - v3223, v3242, v3223);
                                        float v3255 = frac(mad(asfloat(select(v3090, asuint(1.0 - v3093), asuint(v3091 * v3068)) ^ (0x80000000u & asuint(v3042))), 4.0, 3.5));
                                        uint v3286 = select(0u == (4u & v2983), (asuint(v2980.x) >> 17u) & 4095u, 8189u);
                                        float v3289 = select(mad(mad(min(abs(v3142.y), v3191) - v3232, v3242, v3232) - v3250, select(v3255 >= 1.0, 0.99999994, v3255), v3250) >= sqrt(v3037), 1.0, 0.0) * max(0.0, mad(v3050, p536, mad(select(v3045, 0.0, v3038 * v3032), p538, select(v3041, 0.0, v3038 * v3031) * p537)));
                                        [branch] if (v2918) { // 2989
                                            p3313 = select(select(and(8189u != v3286, 0u != v3286), false, select(v890, v553, true)), v3289 * v2921, v3289 * asfloat(v554));
                                        } else {
                                            p3313 = asfloat(v3286);
                                        }
                                        float v3319 = select(v2918, asfloat(select(v2918, asuint(p3313), select(asuint(p3313) == v545, 0x3f800000u, 0u))), v3289 * asfloat(select(v2918, asuint(p3313), select(asuint(p3313) == v545, 0x3f800000u, 0u))));
                                        bool v3322 = and(!v2918, v2919);
                                        float v3324 = select(v3322, v3289, v3319);
                                        p3335 = exp2(log2(v3022 * max(0.0, mad(f16tof32(asuint(v3149.y)), v2898, mad(f16tof32(asuint(v3125.w) >> 16u), v2909, mad(f16tof32(asuint(v3125.w)), v2907, mad(f16tof32(asuint(v3125.y)), v2905, mad(f16tof32(asuint(v3105.w)), v2896, mad(f16tof32(asuint(v3105.y) >> 16u), v2904, mad(f16tof32(asuint(v3105.y)), v2902, mad(f16tof32(asuint(v3076.w)), v2901, f16tof32(asuint(v3076.y)) * 0.88622755)))))))))) * 0.5);
                                        p3336 = exp2(log2(v3022 * max(0.0, mad(f16tof32(asuint(v3149.x) >> 16u), v2898, mad(f16tof32(asuint(v3125.z) >> 16u), v2907, mad(f16tof32(asuint(v3125.y) >> 16u), v2909, mad(f16tof32(asuint(v3125.x) >> 16u), v2905, mad(f16tof32(asuint(v3105.z) >> 16u), v2896, mad(f16tof32(asuint(v3105.x) >> 16u), v2902, mad(f16tof32(asuint(v3076.w) >> 16u), v2904, mad(f16tof32(asuint(v3076.z) >> 16u), v2901, f16tof32(asuint(v3076.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                        p3337 = exp2(log2(v3022 * max(0.0, mad(f16tof32(asuint(v3149.x)), v2898, mad(f16tof32(asuint(v3125.z)), v2907, mad(f16tof32(asuint(v3125.x)), v2905, mad(f16tof32(asuint(v3105.w) >> 16u), v2909, mad(f16tof32(asuint(v3105.z)), v2896, mad(f16tof32(asuint(v3105.x)), v2902, mad(f16tof32(asuint(v3076.z)), v2901, mad(f16tof32(asuint(v3076.y) >> 16u), v2904, f16tof32(asuint(v3076.x)) * 0.88622755)))))))))) * 0.5);
                                        p3343 = select(0.2 > v3324, asuint((24.999998 * (v3324 * v3324)) * v3324), select(v3322, asuint(v3289), asuint(v3319)));
                                    }
                                } else {
                                    p3335 = p2926; p3336 = p2927; p3337 = p2928; p3343 = p2934;
                                }
                                uint v3344 = p2925 + 1u;
                                [branch] if (or(v3344 > 7u, 0.01 <= asfloat(p3343))) { // 3334
                                    break;
                                } else {
                                    uint v3352 = p2924 + 1u;
                                    [branch] if (v3352 < 4096u) { // 3351
                                        p2924 = v3352; p2925 = v3344; p2926 = p3335; p2927 = p3336; p2928 = p3337; p2934 = p3343;
                                    } else {
                                        return;
                                    }
                                }
                            }
                            p3367 = p3335; p3368 = p3336; p3369 = p3337; p3375 = p3343;
                        } else {
                            p3367 = p2876; p3368 = p2877; p3369 = p2878; p3375 = p2884;
                        }
                        float v3379 = select(0.01 < asfloat(p3375), 1.0, 0.0);
                        bool v3382 = v3379 == 0.0;
                        p3407 = select(v3382, 0.0, v3379 * p3369); p3411 = select(v3382, 0.0, v3379 * p3368); p3413 = select(v3382, 0.0, v3379 * p3367);
                    }
                    float v3431 = p3407 * p3407;
                    float v3435 = p3411 * p3411;
                    float v3438 = p3413 * p3413;
                    float v3441 = saturate(19.999996 * ((-0.95) + asfloat(select(v2290 == v2406, asuint(max(max(asfloat(0x7fffffffu & asuint(p2217)), asfloat(0x7fffffffu & asuint(p2219))), asfloat(0x7fffffffu & asuint(p2218)))), 0u))));
                    bool v3447 = and(v645, v643);
                    [branch] if (or(!(0.0 < v3441), or(v3447, v550))) { // 3402
                        p3582 = v3431; p3583 = v3438; p3584 = v3435;
                    } else {
                        float v3453 = 1.0233277 * p538;
                        float v3454 = 1.0233277 * p537;
                        float v3455 = 1.0233277 * p536;
                        float v3459 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                        float3 v3462 = t2.Load<float3>(1996u + v171);
                        float v3466 = mad(v3462.z, v2029, v3462.x);
                        float v3467 = mad(v3462.z, v2037, v3462.y);
                        float4 v3468 = t13.SampleLevel(s2, float3(v3466, v3467, 0.0), 0.0);
                        float4 v3473 = t13.SampleLevel(s2, float3(v3466, v3467, 1.0), 0.0);
                        float4 v3479 = t13.SampleLevel(s2, float3(v3466, v3467, 2.0), 0.0);
                        float4 v3487 = t13.SampleLevel(s2, float3(v3466, v3467, 3.0), 0.0);
                        float4 v3496 = t13.SampleLevel(s2, float3(v3466, v3467, 4.0), 0.0);
                        float4 v3504 = t13.SampleLevel(s2, float3(v3466, v3467, 5.0), 0.0);
                        float4 v3509 = t13.SampleLevel(s2, float3(v3466, v3467, 6.0), 0.0);
                        float v3520 = 0.8580852 * p538;
                        float v3527 = v3520 * p536;
                        float v3531 = (0.8580852 * p537) * p536;
                        float v3533 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                        float v3537 = v3520 * p537;
                        float v3543 = mad(p536 * p536, 0.7431249, -0.24770829);
                        float v3563 = p2134 * (1.0 - asfloat(v554));
                        p3582 = mad(mad(v3563, max(0.0, v3459 * mad(v3509.x, v3543, mad(v3504.x, v3537, mad(v3496.x, v3531, mad(v3487.w, v3533, mad(v3487.x, v3527, mad(v3479.x, v3455, mad(v3473.x, v3454, mad(0.88622755, v3468.x, v3468.w * v3453))))))))), -v3431), v3441, v3431);
                        p3583 = mad(mad(v3563, max(0.0, v3459 * mad(v3509.z, v3543, mad(v3504.w, v3533, mad(v3504.z, v3537, mad(v3496.z, v3531, mad(v3487.z, v3527, mad(v3479.w, v3453, mad(v3479.z, v3455, mad(v3473.z, v3454, 0.88622755 * v3468.z))))))))), -v3438), v3441, v3438);
                        p3584 = mad(mad(v3563, max(0.0, v3459 * mad(v3509.y, v3543, mad(v3504.y, v3537, mad(v3496.w, v3533, mad(v3496.y, v3531, mad(v3487.y, v3527, mad(v3479.y, v3455, mad(v3473.w, v3453, mad(v3473.y, v3454, 0.88622755 * v3468.y))))))))), -v3435), v3441, v3435);
                    }
                    float v3607 = 0.31830987 * p3584;
                    p3620 = 0u; p3621 = 0u; p3622 = v2155.x + (v2155.w * v2029); p3623 = v2155.y + (v2155.w * v2037); p3624 = v2155.z + (v2162.w * v2031); p3630 = true;
                    [loop] while (true) { // 3619
                        bool v3652 = !or(v2290 <= p3621, and(abs(p3624) < 1.0, and(abs(p3623) < 1.0, abs(p3622) < 1.0)));
                        [branch] if (and(p3630, v3652)) { // 3619
                            uint v17281 = p3621 + 1u;
                            uint v17282 = v17281 << 4u;
                            float4 v17287 = t2.Load<float4>(min(v17282 + 1588u, v173) + v172);
                            float v17294 = t2.Load<float>(min(v17282 + 1680u, v173) + v172);
                            uint v17306 = p3620 + 1u;
                            [branch] if (v17306 < 4096u) { // 17280
                                p3620 = v17306; p3621 = v17281; p3622 = mad(v17287.w, v2029, v17287.x); p3623 = mad(v17287.w, v2037, v17287.y); p3624 = mad(v17294, v2031, v17287.z); p3630 = v3652;
                            } else {
                                return;
                            }
                        } else {
                            break;
                        }
                    }
                    float v3656 = 0.31830987 * p3582;
                    float v3664 = 0.31830987 * p3583;
                    uint v3668 = (uint)((float)p3621);
                    float v3677 = max(0.0, mad(v2279, mad(p3623, 0.5, 0.5), -0.5));
                    float v3680 = max(0.0, mad(v2279, mad(p3622, 0.5, 0.5), -0.5));
                    float v3684 = frac(v3677);
                    float v3686 = select(v3684 >= 1.0, 0.99999994, v3684);
                    float v3687 = max(0.0, mad(v2283, mad(p3624, 0.5, 0.5), -0.5));
                    float v3688 = select(v2290 == v3668, max(max(asfloat(0x7fffffffu & asuint(p3622)), asfloat(0x7fffffffu & asuint(p3623))), asfloat(0x7fffffffu & asuint(p3624))), 0.0);
                    float v3693 = frac(v3680);
                    float v3695 = select(v3693 >= 1.0, 0.99999994, v3693);
                    bool v3696 = v2069 < v3686;
                    float v3700 = frac(v3687);
                    float v3702 = select(v3700 >= 1.0, 0.99999994, v3700);
                    bool v3703 = v2076 < v3695;
                    uint v3704 = select(v3696, 1u, 0u);
                    bool v3705 = v2065 < v3702;
                    uint v3708 = select(v3703, 1u, 0u);
                    uint v3709 = select(v3705, 1u, 0u);
                    float v3712 = (select(v3696, 1.0, 0.0) - v3686) * p537;
                    float v3714 = select(v3705, 1.0, 0.0) - v3702;
                    uint v3718 = 1u ^ v3708;
                    uint v3719 = select(0.0 > mad(v3714, p536, mad(select(v3703, 1.0, 0.0) - v3695, p538, v3712)), v3718, v3708);
                    bool v3725 = 0.0 > mad(v3714, p536, mad(((float)v3719) - v3695, p538, v3712));
                    uint v3726 = 1u ^ v3704;
                    uint v3728 = select(v3725, v3708, v3719);
                    uint v3729 = select(v3725, v3726, v3704);
                    bool v3740 = 0.0 > mad(v3714, p536, mad(((float)v3728) - v3695, p538, (((float)(v3729 & 255u)) - v3686) * p537));
                    uint v3741 = select(v3740, v3708, v3728);
                    uint v3742 = select(v3740, v3704, v3729);
                    bool v3744 = select(v3740, select(v3705, false, true), v3705);
                    bool v3757 = 0.0 > mad(select(v3744, 1.0, 0.0) - v3702, p536, mad(((float)v3741) - v3695, p538, (((float)(v3742 & 255u)) - v3686) * p537));
                    uint v3758 = select(v3757, v3726, v3742);
                    uint v3759 = select(v3757, v3718, v3741);
                    uint v3760 = select(v3757, v3709, select(v3744, 1u, 0u));
                    uint v3761 = 1u ^ v3709;
                    bool v3776 = 0.0 > mad(((float)v3760) - v3702, p536, mad(((float)v3759) - v3695, p538, (((float)(v3758 & 255u)) - v3686) * p537));
                    uint v3777 = select(v3776, v3704, v3758);
                    uint v3778 = select(v3776, v3718, v3759);
                    uint v3779 = select(v3776, v3761, v3760);
                    bool v3805 = 0.0 > mad(((float)(v3779 & 255u)) - v3702, p536, mad(((float)(int)v3778) - v3695, p538, (((float)(v3777 & 255u)) - v3686) * p537));
                    uint v3806 = select(v3805, v3761, v3779);
                    uint v3809 = select(v3805, v3708, v3778);
                    uint v3811 = select(v3805, v3726, v3777);
                    [branch] if (select(1.0 > v3688, v1984, true)) { // 3654
                        p4477 = 0u; p4478 = 0u; p4479 = 0u; p4481 = 0.0;
                    } else {
                        float p4098, p4445;
                        uint p4102, p4103, p4444, p4450, p4451;
                        uint v3819 = (uint)(int)floor(v3680);
                        uint v3820 = (uint)(int)floor(v3677);
                        uint v3821 = asuint(v2270.x) + 0xffffffffu;
                        uint v3822 = (uint)(int)floor(v3687);
                        uint v3823 = v3809 + v3819;
                        uint v3824 = v3811 + v3820;
                        uint v3826 = asuint(v2270.y) + 0xffffffffu;
                        uint v3829 = select((int)v3823 < (int)0u, v3823, 0u);
                        uint v3831 = select((int)v3823 > (int)0u, v3823, 0u);
                        uint v3833 = select((int)v3831 < (int)v3821, v3831, v3821);
                        uint v3835 = select((int)v3829 > (int)v3833, v3829, v3833);
                        uint v3837 = select((int)v3824 < (int)0u, v3824, 0u);
                        uint v3839 = select((int)v3824 > (int)0u, v3824, 0u);
                        uint v3841 = select((int)v3839 < (int)v3821, v3839, v3821);
                        uint v3843 = select((int)v3837 > (int)v3841, v3837, v3841);
                        uint v3844 = v3806 + v3822;
                        uint v3848 = select((int)v3844 < (int)0u, v3844, 0u);
                        uint v3850 = select((int)v3844 > (int)0u, v3844, 0u);
                        uint v3852 = select((int)v3850 < (int)v3826, v3850, v3826);
                        uint v3854 = select((int)v3848 > (int)v3852, v3848, v3852);
                        uint v3855 = ((asuint(v2270.x) * asuint(v2270.x)) * asuint(v2270.y)) * v3668;
                        uint v3860 = min((((asuint(v2270.y) * v3843) + v3854) + ((asuint(v2270.y) * v3835) * asuint(v2270.x))) + v3855, 0x7ffffffu);
                        float4 v3861 = t14[v3860];
                        float4 v3864 = t15[v3860];
                        uint v3866 = asuint(v3861.x) >> 29u;
                        uint v3867 = v3866 & 1u;
                        uint v3873 = select(0.0 < v3864.x, 0x3f800000u, 0u);
                        float v3877 = select(and(0u == v3867, 1.0 > v3864.x), 1.0, 0.0);
                        [branch] if (or(1u == v3867, 0xffffffffu == asuint(v3861.x))) { // 3818
                            p4098 = v3877; p4102 = 0u; p4103 = 0u;
                        } else {
                            float p4070;
                            uint v3880 = v3668 << 4u;
                            float v3882 = 1.0 / v2279;
                            float4 v3898 = t2.Load<float4>(min(1428u + v3880, v173) + v172);
                            float v3906 = t2.Load<float>(min(1520u + v3880, v173) + v172);
                            float v3912 = 3.4641016 * v3898.w;
                            float v3913 = mad(v3898.w, mad((0.5 + ((float)v3843)) * v3882, 2.0, -1.0), v3898.y) - v2037;
                            float v3915 = mad(v3898.w, mad((0.5 + ((float)v3835)) * v3882, 2.0, -1.0), v3898.x) - v2029;
                            float v3918 = select(v3912 == 0.0, 0.0, v3912 * v3882);
                            float v3920 = mad(v3906, mad((0.5 + ((float)v3854)) * (1.0 / v2283), 2.0, -1.0), v3898.z) - v2031;
                            float v3922 = mad(v3920, v3920, mad(v3915, v3915, v3913 * v3913));
                            float v3924 = rsqrt(v3922);
                            float v3926 = -v3924;
                            bool v3928 = v3913 == 0.0;
                            float v3929 = select(v3928, 0.0, v3913 * v3926);
                            bool v3932 = v3915 == 0.0;
                            float v3933 = select(v3932, 0.0, v3915 * v3926);
                            float v3937 = select(v3920 == 0.0, 0.0, v3920 * v3924);
                            float v3941 = abs(v3933);
                            float v3942 = abs(v3929);
                            float v3951 = min(v3941, v3942) * (1.0 / ((5.421011e-20f) + max(v3941, v3942)));
                            float2 v3954 = t2.Load<float2>(1748u + v171);
                            float v3962 = mad(mad(mad(mad(mad(v3951, -0.025139097, 0.041903883), v3951, 0.08817707), v3951, -0.24733374), v3951, 0.0061572017), v3951, 0.63622653);
                            float v3963 = sqrt(1.0 - abs(v3937));
                            bool v3974 = (-0.0) < v3937;
                            float v3975 = select(v3941 < v3942, mad(-v3962, v3951, 0.99999595), mad(v3962, v3951, 4.0675855e-06f));
                            float v3976 = -v3975;
                            float v3977 = mad(v3963, v3976, v3963);
                            float4 v4004 = t17.GatherRed(s1, float2(v3954.x * mad(4.0, asfloat(select(v3974, asuint(mad(v3976, v3963, 1.0)), asuint(v3977)) ^ (0x80000000u & asuint(v3933))), 4.0 + ((float)(1u | (10u * (127u & asuint(v3861.x)))))), v3954.y * mad(4.0, asfloat(select(v3974, asuint(1.0 - v3977), asuint(v3975 * v3963)) ^ (0x80000000u & asuint(v3929))), 4.0 + ((float)(1u | (10u * ((asuint(v3861.x) >> 7u) & 1023u)))))));
                            float v4010 = min(abs(v4004.w), v3918);
                            float v4016 = min(abs(v4004.x), v3918);
                            float v4017 = frac(mad(asfloat(select(v3974, asuint(mad(v3976, v3963, 1.0)), asuint(v3977)) ^ (0x80000000u & asuint(v3933))), 4.0, 3.5));
                            float v4019 = select(v4017 >= 1.0, 0.99999994, v4017);
                            float v4025 = mad(min(abs(v4004.z), v3918) - v4010, v4019, v4010);
                            float v4030 = frac(mad(asfloat(select(v3974, asuint(1.0 - v3977), asuint(v3975 * v3963)) ^ (0x80000000u & asuint(v3929))), 4.0, 3.5));
                            uint v4047 = select(0u == (4u & v3866), (asuint(v3861.x) >> 17u) & 4095u, 8189u);
                            float v4048 = select(mad(mad(min(abs(v4004.y), v3918) - v4016, v4019, v4016) - v4025, select(v4030 >= 1.0, 0.99999994, v4030), v4025) >= sqrt(v3922), 1.0, 0.0) * max(0.0, mad(v3937, p536, mad(select(v3932, 0.0, v3924 * v3915), p538, select(v3928, 0.0, v3924 * v3913) * p537)));
                            bool v4050 = 8191u == v545;
                            [branch] if (v4050) { // 3879
                                p4070 = select(select(and(8189u != v4047, 0u != v4047), false, select(v890, v553, true)), v4048 * (1.0 - asfloat(v554)), v4048 * asfloat(v554));
                            } else {
                                p4070 = asfloat(v4047);
                            }
                            bool v4073 = select(v4050, false, select(v890, v553, true));
                            float v4081 = select(v4073, v4048 * asfloat(select(v4073, select(asuint(p4070) == v545, 0x3f800000u, 0u), asuint(p4070))), asfloat(select(v4073, select(asuint(p4070) == v545, 0x3f800000u, 0u), asuint(p4070))));
                            bool v4084 = and(v4073, 8190u == v545);
                            float v4086 = select(v4084, v4048, v4081);
                            uint v4093 = select(0.2 > v4086, asuint((24.999998 * (v4086 * v4086)) * v4086), select(v4084, asuint(v4048), asuint(v4081)));
                            p4098 = asfloat(v4093) * v3877; p4102 = v4093; p4103 = v3873;
                        }
                        [branch] if (0.01 > asfloat(p4102)) { // 4097
                            uint p4125, p4126, p4127, p4131, p4132, p4417, p4421, p4422;
                            float p4128, p4418;
                            uint v4117 = v3668 << 4u;
                            bool v4118 = 8191u == v545;
                            bool v4119 = 8190u == v545;
                            float v4121 = 1.0 - asfloat(v554);
                            uint v4123 = 1428u + v4117;
                            p4125 = 0u; p4126 = 0u; p4127 = v3873; p4128 = p4098; p4131 = p4102; p4132 = p4103;
                            [loop] while (true) { // 4124
                                uint v4142 = p4126 >> 2u;
                                uint v4144 = (p4126 >> 1u) & 1u;
                                uint v4145 = p4126 & 1u;
                                [branch] if (or(or(v4145 != v3806, v4144 != v3811), v4142 != v3809)) { // 4124
                                    uint v4153 = v4142 + v3819;
                                    uint v4154 = v4144 + v3820;
                                    uint v4156 = select((int)v4153 < (int)0u, v4153, 0u);
                                    uint v4158 = select((int)v4153 > (int)0u, v4153, 0u);
                                    uint v4160 = select((int)v4158 < (int)v3821, v4158, v3821);
                                    uint v4162 = select((int)v4156 > (int)v4160, v4156, v4160);
                                    uint v4164 = select((int)v4154 < (int)0u, v4154, 0u);
                                    uint v4166 = select((int)v4154 > (int)0u, v4154, 0u);
                                    uint v4168 = select((int)v4166 < (int)v3821, v4166, v3821);
                                    uint v4170 = select((int)v4164 > (int)v4168, v4164, v4168);
                                    uint v4171 = v4145 + v3822;
                                    uint v4175 = select((int)v4171 < (int)0u, v4171, 0u);
                                    uint v4177 = select((int)v4171 > (int)0u, v4171, 0u);
                                    uint v4179 = select((int)v4177 < (int)v3826, v4177, v3826);
                                    uint v4181 = select((int)v4175 > (int)v4179, v4175, v4179);
                                    uint v4186 = min((((asuint(v2270.y) * v4170) + v4181) + ((asuint(v2270.y) * v4162) * asuint(v2270.x))) + v3855, 0x7ffffffu);
                                    float4 v4187 = t14[v4186];
                                    float4 v4190 = t15[v4186];
                                    uint v4192 = asuint(v4187.x) >> 29u;
                                    uint v4193 = v4192 & 1u;
                                    uint v4201 = select(0.0 < v4190.x, 0x3f800000u, 0u);
                                    float v4205 = select(and(0u == v4193, 1.0 > v4190.x), 1.0, 0.0);
                                    [branch] if (or(1u == v4193, 0xffffffffu == asuint(v4187.x))) { // 4152
                                        p4417 = v4201; p4418 = v4205; p4421 = 0u; p4422 = 0u;
                                    } else {
                                        float p4393;
                                        float v4209 = 1.0 / v2279;
                                        float4 v4224 = t2.Load<float4>(min(v4123, v173) + v172);
                                        float v4232 = t2.Load<float>(min(v4117 + 1520u, v173) + v172);
                                        float2 v4236 = t2.Load<float2>(1748u + v171);
                                        float v4243 = 3.4641016 * v4224.w;
                                        float v4244 = mad(v4224.w, mad((0.5 + ((float)v4170)) * v4209, 2.0, -1.0), v4224.y) - v2037;
                                        float v4245 = mad(v4224.w, mad((0.5 + ((float)v4162)) * v4209, 2.0, -1.0), v4224.x) - v2029;
                                        float v4246 = mad(v4232, mad((0.5 + ((float)v4181)) * (1.0 / v2283), 2.0, -1.0), v4224.z) - v2031;
                                        float v4249 = select(v4243 == 0.0, 0.0, v4243 * v4209);
                                        float v4252 = mad(v4246, v4246, mad(v4245, v4245, v4244 * v4244));
                                        float v4254 = rsqrt(v4252);
                                        float v4256 = -v4254;
                                        bool v4258 = v4244 == 0.0;
                                        float v4259 = select(v4258, 0.0, v4244 * v4256);
                                        bool v4262 = v4245 == 0.0;
                                        float v4263 = select(v4262, 0.0, v4245 * v4256);
                                        float v4267 = select(v4246 == 0.0, 0.0, v4246 * v4254);
                                        float v4270 = abs(v4263);
                                        float v4271 = abs(v4259);
                                        float v4277 = min(v4270, v4271) * (1.0 / ((5.421011e-20f) + max(v4270, v4271)));
                                        float v4287 = mad(mad(mad(mad(mad(v4277, -0.025139097, 0.041903883), v4277, 0.08817707), v4277, -0.24733374), v4277, 0.0061572017), v4277, 0.63622653);
                                        float v4288 = sqrt(1.0 - abs(v4267));
                                        bool v4299 = (-0.0) < v4267;
                                        float v4300 = select(v4270 < v4271, mad(-v4287, v4277, 0.99999595), mad(v4287, v4277, 4.0675855e-06f));
                                        float v4301 = -v4300;
                                        float v4302 = mad(v4288, v4301, v4288);
                                        float4 v4328 = t17.GatherRed(s1, float2(v4236.x * mad(4.0, asfloat(select(v4299, asuint(mad(v4301, v4288, 1.0)), asuint(v4302)) ^ (0x80000000u & asuint(v4263))), 4.0 + ((float)(1u | (10u * (127u & asuint(v4187.x)))))), v4236.y * mad(4.0, asfloat(select(v4299, asuint(1.0 - v4302), asuint(v4300 * v4288)) ^ (0x80000000u & asuint(v4259))), 4.0 + ((float)(1u | (10u * ((asuint(v4187.x) >> 7u) & 1023u)))))));
                                        float v4334 = min(abs(v4328.w), v4249);
                                        float v4340 = min(abs(v4328.x), v4249);
                                        float v4341 = frac(mad(asfloat(select(v4299, asuint(mad(v4301, v4288, 1.0)), asuint(v4302)) ^ (0x80000000u & asuint(v4263))), 4.0, 3.5));
                                        float v4343 = select(v4341 >= 1.0, 0.99999994, v4341);
                                        float v4349 = mad(min(abs(v4328.z), v4249) - v4334, v4343, v4334);
                                        float v4355 = frac(mad(asfloat(select(v4299, asuint(1.0 - v4302), asuint(v4300 * v4288)) ^ (0x80000000u & asuint(v4259))), 4.0, 3.5));
                                        uint v4371 = select(0u == (4u & v4192), (asuint(v4187.x) >> 17u) & 4095u, 8189u);
                                        float v4372 = select(mad(mad(min(abs(v4328.y), v4249) - v4340, v4343, v4340) - v4349, select(v4355 >= 1.0, 0.99999994, v4355), v4349) >= sqrt(v4252), 1.0, 0.0) * max(0.0, mad(v4267, p536, mad(select(v4262, 0.0, v4254 * v4245), p538, select(v4258, 0.0, v4254 * v4244) * p537)));
                                        [branch] if (v4118) { // 4207
                                            p4393 = select(select(and(8189u != v4371, 0u != v4371), false, select(v890, v553, true)), v4372 * v4121, v4372 * asfloat(v554));
                                        } else {
                                            p4393 = asfloat(v4371);
                                        }
                                        float v4399 = select(v4118, asfloat(select(v4118, asuint(p4393), select(asuint(p4393) == v545, 0x3f800000u, 0u))), v4372 * asfloat(select(v4118, asuint(p4393), select(asuint(p4393) == v545, 0x3f800000u, 0u))));
                                        bool v4402 = and(!v4118, v4119);
                                        float v4404 = select(v4402, v4372, v4399);
                                        uint v4411 = select(0.2 > v4404, asuint((24.999998 * (v4404 * v4404)) * v4404), select(v4402, asuint(v4372), asuint(v4399)));
                                        p4417 = v4201; p4418 = asfloat(v4411) * v4205; p4421 = v4411; p4422 = v4201;
                                    }
                                } else {
                                    p4417 = p4127; p4418 = p4128; p4421 = p4131; p4422 = p4132;
                                }
                                uint v4432 = p4126 + 1u;
                                [branch] if (or(v4432 > 7u, 0.01 <= asfloat(p4421))) { // 4416
                                    break;
                                } else {
                                    uint v4440 = p4125 + 1u;
                                    [branch] if (v4440 < 4096u) { // 4439
                                        p4125 = v4440; p4126 = v4432; p4127 = p4417; p4128 = p4418; p4131 = p4421; p4132 = p4422;
                                    } else {
                                        return;
                                    }
                                }
                            }
                            p4444 = p4417; p4445 = p4418; p4450 = p4421; p4451 = p4422;
                        } else {
                            p4444 = v3873; p4445 = p4098; p4450 = p4102; p4451 = p4103;
                        }
                        bool v4461 = 0.01 < p4445;
                        p4477 = select(v4461, 0x3f800000u, 0u); p4478 = p4444; p4479 = select(0.01 < asfloat(p4450), 0x3f800000u, 0u); p4481 = select(v4461, 1.0, 0.0) * asfloat(p4451);
                    }
                    bool v4501 = 0.0 == asfloat(p4477);
                    [branch] if ((p747 & 4u) == 0u) { // 4473
                        p6891 = 0.0; p6892 = 0.0; p6893 = 0.0; p6894 = 0.0; p6895 = 0.0; p6896 = 1.0; p6897 = 0.0; p6898 = 1.0; p6899 = 1.0; p6909 = 0.0;
                    } else {
                        float p6694, p6695, p6696, p6708;
                        float4 v4533 = t41.SampleLevel(s1, float2(min(max(mad(v784, p536, mad(v771, p538, -(v415 * p537))), 0.0001), 1.0), 0.5), 0.0);
                        bool v4539 = v4533.z == 0.0;
                        float v4542 = select(or(v4539, v3656 == 0.0), 0.0, v4533.z * v3656);
                        float v4547 = select(or(v4539, v3607 == 0.0), 0.0, v4533.z * v3607);
                        float v4552 = select(or(v4539, v3664 == 0.0), 0.0, v4533.z * v3664);
                        float v4554 = 0.04 * (v4533.y - v4533.x);
                        [branch] if (select(0u != p875, v1984, true)) { // 4530
                            p6694 = v4552; p6695 = v4547; p6696 = v4542; p6708 = 0.0;
                        } else {
                            float v4559 = t2.Load<float>(2012u + v171);
                            [branch] if (v4559 < p877) { // 4557
                                uint p4583, p4584, p5783, p5784, p6602, p6603, p6604;
                                float p4585, p4586, p4587, p5632, p5633, p5634, p5765, p5766, p5767, p5785, p5786, p5787, p6606;
                                float v4568 = mad(0.25, v413 - p538, v766);
                                float v4569 = 0.0 - p536;
                                float v4571 = mad(0.25, v415 - p537, v768);
                                float v4572 = mad(0.25, v425 - p536, v762);
                                p4583 = 0u; p4584 = 0u; p4585 = mad(v2155.w, v4568, v2162.x); p4586 = mad(v2155.w, v4571, v2162.y); p4587 = mad(v2162.w, v4572, v2162.z);
                                [loop] while (true) { // 4582
                                    [branch] if (or(v2290 <= p4584, and(and(abs(p4587) < 1.0, abs(p4586) < 1.0), abs(p4585) < 1.0))) { // 4582
                                        break;
                                    } else {
                                        uint v6668 = p4584 + 1u;
                                        uint v6669 = v6668 << 4u;
                                        float v6674 = t2.Load<float>(min(v6669 + 1600u, v173) + v172);
                                        float4 v6678 = t2.Load<float4>(min(v6669 + 1668u, v173) + v172);
                                        uint v6689 = p4583 + 1u;
                                        [branch] if (v6689 < 4096u) { // 6667
                                            p4583 = v6689; p4584 = v6668; p4585 = mad(v6674, v4568, v6678.x); p4586 = mad(v6674, v4571, v6678.y); p4587 = mad(v6678.w, v4572, v6678.z);
                                        } else {
                                            return;
                                        }
                                    }
                                }
                                uint v4611 = select(0u != p531, 8190u, v545);
                                uint v4612 = (uint)((float)p4584);
                                float v4622 = max(0.0, mad(v2279, mad(p4585, 0.5, 0.5), -0.5));
                                float v4623 = max(0.0, mad(v2279, mad(p4586, 0.5, 0.5), -0.5));
                                float v4624 = max(0.0, mad(v2283, mad(p4587, 0.5, 0.5), -0.5));
                                float v4627 = frac(v4622);
                                float v4629 = select(v4627 >= 1.0, 0.99999994, v4627);
                                float v4631 = frac(v4623);
                                float v4633 = select(v4631 >= 1.0, 0.99999994, v4631);
                                float v4635 = frac(v4624);
                                float v4637 = select(v4635 >= 1.0, 0.99999994, v4635);
                                bool v4638 = v2076 < v4629;
                                bool v4639 = v2069 < v4633;
                                bool v4640 = v2065 < v4637;
                                uint v4642 = select(v4638, 1u, 0u);
                                uint v4644 = select(v4639, 1u, 0u);
                                uint v4648 = select(v4640, 1u, 0u);
                                float v4650 = select(v4639, 1.0, 0.0) - v4633;
                                float v4652 = select(v4640, 1.0, 0.0) - v4637;
                                float v4654 = -p537;
                                uint v4659 = 1u ^ v4642;
                                uint v4661 = select(0.0 > mad(v4652, v4569, mad(v4650, v4654, -((select(v4638, 1.0, 0.0) - v4629) * p538))), v4659, v4642);
                                bool v4668 = 0.0 > mad(v4652, v4569, mad(v4650, v4654, -((((float)v4661) - v4629) * p538)));
                                uint v4669 = 1u ^ v4644;
                                uint v4671 = select(v4668, v4642, v4661);
                                uint v4672 = select(v4668, v4669, v4644);
                                bool v4681 = 0.0 > mad(v4652, v4569, mad(((float)v4672) - v4633, v4654, -((((float)v4671) - v4629) * p538)));
                                uint v4683 = select(v4681, v4642, v4671);
                                uint v4684 = select(v4681, v4644, v4672);
                                bool v4686 = select(v4681, select(v4640, false, true), v4640);
                                bool v4698 = 0.0 > mad(select(v4686, 1.0, 0.0) - v4637, v4569, mad(((float)v4684) - v4633, v4654, -((((float)v4683) - v4629) * p538)));
                                uint v4700 = select(v4698, v4659, v4683);
                                uint v4701 = select(v4698, v4669, v4684);
                                uint v4702 = select(v4698, v4648, select(v4686, 1u, 0u));
                                uint v4703 = 1u ^ v4648;
                                bool v4714 = 0.0 > mad(((float)v4702) - v4637, v4569, mad(((float)v4701) - v4633, v4654, -((((float)v4700) - v4629) * p538)));
                                uint v4716 = select(v4714, v4659, v4700);
                                uint v4717 = select(v4714, v4644, v4701);
                                uint v4718 = select(v4714, v4703, v4702);
                                bool v4732 = 0.0 > mad(((float)v4718) - v4637, v4569, mad(((float)v4717) - v4633, v4654, -((((float)(int)v4716) - v4629) * p538)));
                                uint v4734 = select(v4732, v4642, v4716);
                                uint v4735 = select(v4732, v4669, v4717);
                                uint v4736 = select(v4732, v4703, v4718);
                                float v4737 = select(v2290 == v4612, max(max(asfloat(0x7fffffffu & asuint(p4585)), asfloat(0x7fffffffu & asuint(p4586))), asfloat(0x7fffffffu & asuint(p4587))), 0.0);
                                [branch] if (1.0 > v4737) { // 4605
                                    float p5156, p5157, p5158, p5611, p5612, p5613;
                                    uint p5163, p5618;
                                    uint v4741 = (uint)(int)floor(v4622);
                                    uint v4742 = (uint)(int)floor(v4623);
                                    uint v4744 = asuint(v2270.x) + 0xffffffffu;
                                    uint v4745 = (uint)(int)floor(v4624);
                                    uint v4746 = v4734 + v4741;
                                    uint v4747 = v4735 + v4742;
                                    uint v4748 = asuint(v2270.y) + 0xffffffffu;
                                    uint v4750 = select((int)v4746 < (int)0u, v4746, 0u);
                                    uint v4752 = select((int)v4746 > (int)0u, v4746, 0u);
                                    uint v4754 = select((int)v4752 < (int)v4744, v4752, v4744);
                                    uint v4756 = select((int)v4750 > (int)v4754, v4750, v4754);
                                    uint v4758 = select((int)v4747 < (int)0u, v4747, 0u);
                                    uint v4760 = select((int)v4747 > (int)0u, v4747, 0u);
                                    uint v4762 = select((int)v4760 < (int)v4744, v4760, v4744);
                                    uint v4764 = select((int)v4758 > (int)v4762, v4758, v4762);
                                    uint v4766 = v4736 + v4745;
                                    uint v4770 = select((int)v4766 < (int)0u, v4766, 0u);
                                    uint v4772 = select((int)v4766 > (int)0u, v4766, 0u);
                                    uint v4774 = select((int)v4772 < (int)v4748, v4772, v4748);
                                    uint v4776 = select((int)v4770 > (int)v4774, v4770, v4774);
                                    uint v4777 = ((asuint(v2270.x) * v4612) * asuint(v2270.x)) * asuint(v2270.y);
                                    float4 v4783 = t11[min((((asuint(v2270.y) * v4764) + v4776) + ((asuint(v2270.y) * v4756) * asuint(v2270.x))) + v4777, 0x7ffffffu)];
                                    uint v4786 = asuint(v4783.x) >> 29u;
                                    uint v4788 = 131071u & asuint(v4783.x);
                                    [branch] if (or(1u == (1u & v4786), 0xffffffffu == asuint(v4783.x))) { // 4740
                                        p5156 = 0.0; p5157 = 0.0; p5158 = 0.0; p5163 = 0u;
                                    } else {
                                        float p5130;
                                        uint v4793 = v4612 << 4u;
                                        float v4795 = 1.0 / v2279;
                                        float v4805 = (-1.0233277) * p536;
                                        float4 v4813 = t2.Load<float4>(min(1508u + v4793, v173) + v172);
                                        float v4821 = t2.Load<float>(min(1440u + v4793, v173) + v172);
                                        uint v4823 = v4788 * 56u;
                                        uint v4826 = (v4.y >> 20u) & 12u;
                                        float2 v4828 = t4.Load<float2>((v4823 + 48u) + v4826);
                                        float4 v4835 = t4.Load<float4>((v4823 + 32u) + v4826);
                                        float v4850 = mad(v4821, mad((0.5 + ((float)v4764)) * v4795, 2.0, -1.0), v4813.y);
                                        float v4852 = mad(v4821, mad((0.5 + ((float)v4756)) * v4795, 2.0, -1.0), v4813.x);
                                        float v4853 = v4850 - v4571;
                                        float v4854 = mad(v4813.w, mad((0.5 + ((float)v4776)) * (1.0 / v2283), 2.0, -1.0), v4813.z);
                                        float v4855 = v4852 - v4568;
                                        float v4856 = v4850 - v768;
                                        float v4857 = v4852 - v766;
                                        float v4859 = v4854 - v4572;
                                        float v4860 = v4854 - v762;
                                        float v4862 = mad(v4859, v4859, mad(v4855, v4855, v4853 * v4853));
                                        float v4863 = rsqrt(v4862);
                                        float v4864 = sqrt(v4862);
                                        float v4865 = -v4863;
                                        float v4868 = select(v4853 == 0.0, 0.0, v4853 * v4865);
                                        float v4872 = select(v4855 == 0.0, 0.0, v4855 * v4865);
                                        float v4876 = select(v4859 == 0.0, 0.0, v4859 * v4863);
                                        float v4877 = abs(v4872);
                                        float v4878 = abs(v4868);
                                        float v4887 = sqrt(1.0 - abs(v4876));
                                        float v4889 = min(v4877, v4878) * (1.0 / ((5.421011e-20f) + max(v4877, v4878)));
                                        float v4894 = mad(mad(mad(mad(mad(v4889, -0.025139097, 0.041903883), v4889, 0.08817707), v4889, -0.24733374), v4889, 0.0061572017), v4889, 0.63622653);
                                        float4 v4896 = t4.Load<float4>(v4823 + v4826);
                                        float4 v4913 = t4.Load<float4>((v4823 + 16u) + v4826);
                                        float v4925 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                        float2 v4928 = t2.Load<float2>(1748u + v171);
                                        float v4931 = select(v4877 < v4878, mad(-v4894, v4889, 0.99999595), mad(v4894, v4889, 4.0675855e-06f));
                                        float v4932 = -v4931;
                                        float v4933 = mad(v4887, v4932, v4887);
                                        bool v4936 = (-0.0) < v4876;
                                        float v4949 = (-1.0233277) * p538;
                                        uint v4959 = select(0u == (4u & v4786), (asuint(v4783.x) >> 17u) & 4095u, 8189u);
                                        float v4962 = (-1.0233277) * p537;
                                        float v4963 = frac(mad(asfloat(select(v4936, asuint(mad(v4932, v4887, 1.0)), asuint(v4933)) ^ (0x80000000u & asuint(v4872))), 4.0, 3.5));
                                        float v4965 = select(v4963 >= 1.0, 0.99999994, v4963);
                                        float4 v4966 = t12.GatherRed(s1, float2(v4928.x * mad(4.0, asfloat(select(v4936, asuint(mad(v4932, v4887, 1.0)), asuint(v4933)) ^ (0x80000000u & asuint(v4872))), 4.0 + ((float)(1u | (10u * (127u & asuint(v4783.x)))))), v4928.y * mad(4.0, asfloat(select(v4936, asuint(1.0 - v4933), asuint(v4931 * v4887)) ^ (0x80000000u & asuint(v4868))), 4.0 + ((float)(1u | (10u * (v4788 >> 7u)))))));
                                        float v4996 = ((-0.8580852) * p538) * v4569;
                                        float v5007 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                                        float v5013 = ((-0.8580852) * p537) * v4569;
                                        float v5025 = (0.8580852 * p538) * p537;
                                        float v5037 = 0.7853982 * mad((-0.946176) * p536, v4569, -0.315392);
                                        float v5044 = rsqrt(max(mad(v4860, v4860, mad(v4857, v4857, v4856 * v4856)), 1.1754944e-38f));
                                        float v5072 = select(abs(v4966.x) >= v4864, 1.0, 0.0);
                                        float v5075 = select(abs(v4966.w) >= v4864, 1.0, 0.0);
                                        float v5083 = mad(select(abs(v4966.z) >= v4864, 1.0, 0.0) - v5075, v4965, v5075);
                                        float v5090 = frac(mad(asfloat(select(v4936, asuint(1.0 - v4933), asuint(v4931 * v4887)) ^ (0x80000000u & asuint(v4868))), 4.0, 3.5));
                                        float v5106 = max(0.001, mad(mad(v4965, select(abs(v4966.y) >= v4864, 1.0, 0.0) - v5072, v5072) - v5083, select(v5090 >= 1.0, 0.99999994, v5090), v5083)) * max(0.0, mad(v5044 * v4860, v4569, mad(-p538, v5044 * v4857, v4654 * (v5044 * v4856))));
                                        bool v5110 = 8191u == v4611;
                                        [branch] if (v5110) { // 4792
                                            p5130 = select(select(and(8189u != v4959, 0u != v4959), false, select(v890, v553, true)), v5106 * (1.0 - asfloat(v554)), v5106 * asfloat(v554));
                                        } else {
                                            p5130 = asfloat(v4959);
                                        }
                                        bool v5133 = select(v5110, false, select(v890, v553, true));
                                        float v5141 = select(v5133, v5106 * asfloat(select(v5133, select(asuint(p5130) == v4611, 0x3f800000u, 0u), asuint(p5130))), asfloat(select(v5133, select(asuint(p5130) == v4611, 0x3f800000u, 0u), asuint(p5130))));
                                        bool v5144 = and(v5133, 8190u == v4611);
                                        float v5146 = select(v5144, v5106, v5141);
                                        p5156 = exp2(log2(v4925 * max(0.0, mad(f16tof32(asuint(v4828.x)), v5037, mad(f16tof32(asuint(v4835.z)), v5025, mad(f16tof32(asuint(v4835.x)), v5013, mad(f16tof32(asuint(v4913.w) >> 16u), v5007, mad(f16tof32(asuint(v4913.z)), v4996, mad(f16tof32(asuint(v4913.x)), v4805, mad(f16tof32(asuint(v4896.z)), v4962, mad(f16tof32(asuint(v4896.y) >> 16u), v4949, f16tof32(asuint(v4896.x)) * 0.88622755)))))))))) * 0.5);
                                        p5157 = exp2(log2(v4925 * max(0.0, mad(f16tof32(asuint(v4828.x) >> 16u), v5037, mad(f16tof32(asuint(v4835.z) >> 16u), v5025, mad(f16tof32(asuint(v4835.y) >> 16u), v5007, mad(f16tof32(asuint(v4835.x) >> 16u), v5013, mad(f16tof32(asuint(v4913.z) >> 16u), v4996, mad(f16tof32(asuint(v4913.x) >> 16u), v4805, mad(f16tof32(asuint(v4896.w) >> 16u), v4949, mad(f16tof32(asuint(v4896.z) >> 16u), v4962, f16tof32(asuint(v4896.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                        p5158 = exp2(log2(v4925 * max(0.0, mad(f16tof32(asuint(v4828.y)), v5037, mad(f16tof32(asuint(v4835.w) >> 16u), v5007, mad(f16tof32(asuint(v4835.w)), v5025, mad(f16tof32(asuint(v4835.y)), v5013, mad(f16tof32(asuint(v4913.w)), v4996, mad(f16tof32(asuint(v4913.y) >> 16u), v4949, mad(f16tof32(asuint(v4913.y)), v4805, mad(f16tof32(asuint(v4896.w)), v4962, f16tof32(asuint(v4896.y)) * 0.88622755)))))))))) * 0.5);
                                        p5163 = select(0.2 > v5146, asuint((24.999998 * (v5146 * v5146)) * v5146), select(v5144, asuint(v5106), asuint(v5141)));
                                    }
                                    [branch] if (0.01 > asfloat(p5163)) { // 5155
                                        uint p5195, p5196, p5200, p5598;
                                        float p5197, p5198, p5199, p5595, p5596, p5597;
                                        uint v5172 = v4612 << 4u;
                                        float v5177 = ((-0.8580852) * p537) * v4569;
                                        float v5178 = (-1.0233277) * p537;
                                        float v5179 = (-1.0233277) * p536;
                                        float v5181 = (-1.0233277) * p538;
                                        float v5183 = (0.8580852 * p538) * p537;
                                        float v5185 = ((-0.8580852) * p538) * v4569;
                                        float v5187 = 0.7853982 * mad((-0.946176) * p536, v4569, -0.315392);
                                        float v5188 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                                        uint v5189 = 1508u + v5172;
                                        bool v5190 = 8191u == v4611;
                                        bool v5191 = 8190u == v4611;
                                        float v5193 = 1.0 - asfloat(v554);
                                        p5195 = 0u; p5196 = 0u; p5197 = p5156; p5198 = p5157; p5199 = p5158; p5200 = p5163;
                                        [loop] while (true) { // 5194
                                            uint v5201 = p5196 >> 2u;
                                            uint v5203 = (p5196 >> 1u) & 1u;
                                            uint v5204 = p5196 & 1u;
                                            [branch] if (or(or(v5204 != v4736, v5203 != v4735), v5201 != v4734)) { // 5194
                                                uint v5212 = v5201 + v4741;
                                                uint v5213 = v5203 + v4742;
                                                uint v5215 = select((int)v5212 < (int)0u, v5212, 0u);
                                                uint v5217 = select((int)v5212 > (int)0u, v5212, 0u);
                                                uint v5219 = select((int)v5217 < (int)v4744, v5217, v4744);
                                                uint v5221 = select((int)v5215 > (int)v5219, v5215, v5219);
                                                uint v5223 = select((int)v5213 < (int)0u, v5213, 0u);
                                                uint v5225 = select((int)v5213 > (int)0u, v5213, 0u);
                                                uint v5227 = select((int)v5225 < (int)v4744, v5225, v4744);
                                                uint v5229 = select((int)v5223 > (int)v5227, v5223, v5227);
                                                uint v5230 = v5204 + v4745;
                                                uint v5234 = select((int)v5230 < (int)0u, v5230, 0u);
                                                uint v5236 = select((int)v5230 > (int)0u, v5230, 0u);
                                                uint v5238 = select((int)v5236 < (int)v4748, v5236, v4748);
                                                uint v5240 = select((int)v5234 > (int)v5238, v5234, v5238);
                                                float4 v5246 = t11[min((((asuint(v2270.y) * v5229) + v5240) + ((asuint(v2270.y) * v5221) * asuint(v2270.x))) + v4777, 0x7ffffffu)];
                                                uint v5249 = asuint(v5246.x) >> 29u;
                                                uint v5251 = 131071u & asuint(v5246.x);
                                                [branch] if (or(1u == (1u & v5249), 0xffffffffu == asuint(v5246.x))) { // 5211
                                                    p5595 = 0.0; p5596 = 0.0; p5597 = 0.0; p5598 = 0u;
                                                } else {
                                                    float p5573;
                                                    uint v5269 = select(0u == (4u & v5249), (asuint(v5246.x) >> 17u) & 4095u, 8189u);
                                                    float2 v5273 = t2.Load<float2>(1748u + v171);
                                                    uint v5276 = v5251 * 56u;
                                                    uint v5278 = (v4.y >> 20u) & 12u;
                                                    float4 v5280 = t4.Load<float4>(v5276 + v5278);
                                                    float4 v5291 = t4.Load<float4>((v5276 + 16u) + v5278);
                                                    float4 v5302 = t4.Load<float4>((v5276 + 32u) + v5278);
                                                    float2 v5313 = t4.Load<float2>((v5276 + 48u) + v5278);
                                                    float v5349 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                                    float v5404 = 1.0 / v2279;
                                                    float v5416 = t2.Load<float>(min(v5172 + 1440u, v173) + v172);
                                                    float4 v5420 = t2.Load<float4>(min(v5189, v173) + v172);
                                                    float v5425 = mad(v5416, mad((0.5 + ((float)v5229)) * v5404, 2.0, -1.0), v5420.y);
                                                    float v5426 = mad(v5416, mad((0.5 + ((float)v5221)) * v5404, 2.0, -1.0), v5420.x);
                                                    float v5427 = mad(v5420.w, mad((0.5 + ((float)v5240)) * (1.0 / v2283), 2.0, -1.0), v5420.z);
                                                    float v5428 = v5425 - v4571;
                                                    float v5429 = v5426 - v4568;
                                                    float v5430 = v5427 - v4572;
                                                    float v5431 = v5425 - v768;
                                                    float v5432 = v5426 - v766;
                                                    float v5434 = v5427 - v762;
                                                    float v5436 = mad(v5430, v5430, mad(v5429, v5429, v5428 * v5428));
                                                    float v5437 = rsqrt(v5436);
                                                    float v5438 = sqrt(v5436);
                                                    float v5439 = -v5437;
                                                    float v5442 = select(v5429 == 0.0, 0.0, v5429 * v5439);
                                                    float v5446 = select(v5428 == 0.0, 0.0, v5428 * v5439);
                                                    float v5450 = select(v5430 == 0.0, 0.0, v5430 * v5437);
                                                    float v5451 = abs(v5442);
                                                    float v5452 = abs(v5446);
                                                    float v5458 = sqrt(1.0 - abs(v5450));
                                                    float v5460 = min(v5451, v5452) * (1.0 / ((5.421011e-20f) + max(v5451, v5452)));
                                                    float v5468 = mad(mad(mad(mad(mad(v5460, -0.025139097, 0.041903883), v5460, 0.08817707), v5460, -0.24733374), v5460, 0.0061572017), v5460, 0.63622653);
                                                    bool v5473 = (-0.0) < v5450;
                                                    float v5474 = select(v5451 < v5452, mad(-v5468, v5460, 0.99999595), mad(v5468, v5460, 4.0675855e-06f));
                                                    float v5477 = -v5474;
                                                    float v5478 = mad(v5458, v5477, v5458);
                                                    float v5495 = rsqrt(max(mad(v5434, v5434, mad(v5432, v5432, v5431 * v5431)), 1.1754944e-38f));
                                                    float v5515 = frac(mad(asfloat(select(v5473, asuint(mad(v5477, v5458, 1.0)), asuint(v5478)) ^ (0x80000000u & asuint(v5442))), 4.0, 3.5));
                                                    float v5517 = select(v5515 >= 1.0, 0.99999994, v5515);
                                                    float v5519 = frac(mad(asfloat(select(v5473, asuint(1.0 - v5478), asuint(v5474 * v5458)) ^ (0x80000000u & asuint(v5446))), 4.0, 3.5));
                                                    float4 v5524 = t12.GatherRed(s1, float2(v5273.x * mad(4.0, asfloat(select(v5473, asuint(mad(v5477, v5458, 1.0)), asuint(v5478)) ^ (0x80000000u & asuint(v5442))), 4.0 + ((float)(1u | (10u * (127u & asuint(v5246.x)))))), v5273.y * mad(4.0, asfloat(select(v5473, asuint(1.0 - v5478), asuint(v5474 * v5458)) ^ (0x80000000u & asuint(v5446))), 4.0 + ((float)(1u | (10u * (v5251 >> 7u)))))));
                                                    float v5538 = select(abs(v5524.x) >= v5438, 1.0, 0.0);
                                                    float v5546 = select(abs(v5524.w) >= v5438, 1.0, 0.0);
                                                    float v5548 = mad(select(abs(v5524.z) >= v5438, 1.0, 0.0) - v5546, v5517, v5546);
                                                    float v5552 = max(0.001, mad(mad(v5517, select(abs(v5524.y) >= v5438, 1.0, 0.0) - v5538, v5538) - v5548, select(v5519 >= 1.0, 0.99999994, v5519), v5548)) * max(0.0, mad(v5495 * v5434, v4569, mad(-p538, v5495 * v5432, v4654 * (v5495 * v5431))));
                                                    [branch] if (v5190) { // 5255
                                                        p5573 = select(select(and(8189u != v5269, 0u != v5269), false, select(v890, v553, true)), v5552 * v5193, v5552 * asfloat(v554));
                                                    } else {
                                                        p5573 = asfloat(v5269);
                                                    }
                                                    float v5579 = select(v5190, asfloat(select(v5190, asuint(p5573), select(asuint(p5573) == v4611, 0x3f800000u, 0u))), v5552 * asfloat(select(v5190, asuint(p5573), select(asuint(p5573) == v4611, 0x3f800000u, 0u))));
                                                    bool v5582 = and(!v5190, v5191);
                                                    float v5584 = select(v5582, v5552, v5579);
                                                    p5595 = exp2(log2(v5349 * max(0.0, mad(f16tof32(asuint(v5313.x)), v5187, mad(f16tof32(asuint(v5302.z)), v5183, mad(f16tof32(asuint(v5302.x)), v5177, mad(f16tof32(asuint(v5291.w) >> 16u), v5188, mad(f16tof32(asuint(v5291.z)), v5185, mad(f16tof32(asuint(v5291.x)), v5179, mad(f16tof32(asuint(v5280.z)), v5178, mad(f16tof32(asuint(v5280.y) >> 16u), v5181, f16tof32(asuint(v5280.x)) * 0.88622755)))))))))) * 0.5);
                                                    p5596 = exp2(log2(v5349 * max(0.0, mad(f16tof32(asuint(v5313.x) >> 16u), v5187, mad(f16tof32(asuint(v5302.z) >> 16u), v5183, mad(f16tof32(asuint(v5302.y) >> 16u), v5188, mad(f16tof32(asuint(v5302.x) >> 16u), v5177, mad(f16tof32(asuint(v5291.z) >> 16u), v5185, mad(f16tof32(asuint(v5291.x) >> 16u), v5179, mad(f16tof32(asuint(v5280.w) >> 16u), v5181, mad(f16tof32(asuint(v5280.z) >> 16u), v5178, f16tof32(asuint(v5280.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                                    p5597 = exp2(log2(v5349 * max(0.0, mad(f16tof32(asuint(v5313.y)), v5187, mad(f16tof32(asuint(v5302.w) >> 16u), v5188, mad(f16tof32(asuint(v5302.w)), v5183, mad(f16tof32(asuint(v5302.y)), v5177, mad(f16tof32(asuint(v5291.w)), v5185, mad(f16tof32(asuint(v5291.y) >> 16u), v5181, mad(f16tof32(asuint(v5291.y)), v5179, mad(f16tof32(asuint(v5280.w)), v5178, f16tof32(asuint(v5280.y)) * 0.88622755)))))))))) * 0.5);
                                                    p5598 = select(0.2 > v5584, asuint((24.999998 * (v5584 * v5584)) * v5584), select(v5582, asuint(v5552), asuint(v5579)));
                                                }
                                            } else {
                                                p5595 = p5197; p5596 = p5198; p5597 = p5199; p5598 = p5200;
                                            }
                                            uint v5599 = p5196 + 1u;
                                            [branch] if (or(v5599 > 7u, 0.01 <= asfloat(p5598))) { // 5594
                                                break;
                                            } else {
                                                uint v5607 = p5195 + 1u;
                                                [branch] if (v5607 < 4096u) { // 5606
                                                    p5195 = v5607; p5196 = v5599; p5197 = p5595; p5198 = p5596; p5199 = p5597; p5200 = p5598;
                                                } else {
                                                    return;
                                                }
                                            }
                                        }
                                        p5611 = p5595; p5612 = p5596; p5613 = p5597; p5618 = p5598;
                                    } else {
                                        p5611 = p5156; p5612 = p5157; p5613 = p5158; p5618 = p5163;
                                    }
                                    float v5622 = select(0.01 < asfloat(p5618), 1.0, 0.0);
                                    bool v5624 = v5622 == 0.0;
                                    p5632 = select(v5624, 0.0, v5622 * p5613); p5633 = select(v5624, 0.0, v5622 * p5612); p5634 = select(v5624, 0.0, v5622 * p5611);
                                } else {
                                    p5632 = 0.0; p5633 = 0.0; p5634 = 0.0;
                                }
                                float v5640 = p5634 * p5634;
                                float v5641 = p5633 * p5633;
                                float v5642 = p5632 * p5632;
                                float v5644 = saturate(19.999996 * ((-0.95) + v4737));
                                [branch] if (or(0u != v4611, or(!(0.0 < v5644), or(v3447, v553)))) { // 5631
                                    p5765 = v5640; p5766 = v5641; p5767 = v5642;
                                } else {
                                    float v5652 = (-1.0233277) * p538;
                                    float v5653 = (-1.0233277) * p537;
                                    float v5654 = (-1.0233277) * p536;
                                    float v5658 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                    float3 v5661 = t2.Load<float3>(1996u + v171);
                                    float v5665 = mad(v5661.z, v766, v5661.x);
                                    float v5666 = mad(v5661.z, v768, v5661.y);
                                    float4 v5667 = t13.SampleLevel(s2, float3(v5665, v5666, 0.0), 0.0);
                                    float4 v5672 = t13.SampleLevel(s2, float3(v5665, v5666, 1.0), 0.0);
                                    float4 v5677 = t13.SampleLevel(s2, float3(v5665, v5666, 2.0), 0.0);
                                    float4 v5685 = t13.SampleLevel(s2, float3(v5665, v5666, 3.0), 0.0);
                                    float4 v5691 = t13.SampleLevel(s2, float3(v5665, v5666, 4.0), 0.0);
                                    float4 v5696 = t13.SampleLevel(s2, float3(v5665, v5666, 5.0), 0.0);
                                    float4 v5701 = t13.SampleLevel(s2, float3(v5665, v5666, 6.0), 0.0);
                                    float v5718 = ((-0.8580852) * p538) * v4569;
                                    float v5724 = ((-0.8580852) * p537) * v4569;
                                    float v5725 = 0.4290426 * mad(p538, p538, -(p537 * p537));
                                    float v5729 = (0.8580852 * p538) * p537;
                                    float v5738 = 0.7853982 * mad((-0.946176) * p536, v4569, -0.315392);
                                    float v5747 = p2134 * (1.0 - asfloat(v554));
                                    p5765 = mad(mad(v5747, max(0.0, v5658 * mad(v5701.x, v5738, mad(v5696.x, v5729, mad(v5691.x, v5724, mad(v5685.w, v5725, mad(v5685.x, v5718, mad(v5677.x, v5654, mad(v5672.x, v5653, mad(0.88622755, v5667.x, v5667.w * v5652))))))))), -v5640), v5644, v5640);
                                    p5766 = mad(mad(v5747, max(0.0, v5658 * mad(v5701.y, v5738, mad(v5696.y, v5729, mad(v5691.w, v5725, mad(v5691.y, v5724, mad(v5685.y, v5718, mad(v5677.y, v5654, mad(v5672.w, v5652, mad(v5672.y, v5653, 0.88622755 * v5667.y))))))))), -v5641), v5644, v5641);
                                    p5767 = mad(mad(v5747, max(0.0, v5658 * mad(v5701.z, v5738, mad(v5696.w, v5725, mad(v5696.z, v5729, mad(v5691.z, v5724, mad(v5685.z, v5718, mad(v5677.w, v5652, mad(v5677.z, v5654, mad(v5672.z, v5653, 0.88622755 * v5667.z))))))))), -v5642), v5644, v5642);
                                }
                                float v5773 = 0.07599088 * p874;
                                p5783 = 0u; p5784 = 0u; p5785 = v2155.z + (v2162.w * v4572); p5786 = v2155.y + (v2155.w * v4571); p5787 = v2155.x + (v2155.w * v4568);
                                [loop] while (true) { // 5782
                                    [branch] if (or(v2290 <= p5784, and(and(abs(p5785) < 1.0, abs(p5786) < 1.0), abs(p5787) < 1.0))) { // 5782
                                        break;
                                    } else {
                                        uint v6644 = p5784 + 1u;
                                        uint v6645 = v6644 << 4u;
                                        float4 v6650 = t2.Load<float4>(min(v6645 + 1588u, v173) + v172);
                                        float v6657 = t2.Load<float>(min(v6645 + 1680u, v173) + v172);
                                        uint v6665 = p5783 + 1u;
                                        [branch] if (v6665 < 4096u) { // 6643
                                            p5783 = v6665; p5784 = v6644; p5785 = mad(v6657, v4572, v6650.z); p5786 = mad(v6650.w, v4571, v6650.y); p5787 = mad(v6650.w, v4568, v6650.x);
                                        } else {
                                            return;
                                        }
                                    }
                                }
                                uint v5815 = (uint)((float)p5784);
                                float v5821 = max(0.0, mad(v2279, mad(p5786, 0.5, 0.5), -0.5));
                                float v5822 = max(0.0, mad(v2283, mad(p5785, 0.5, 0.5), -0.5));
                                float v5823 = max(0.0, mad(v2279, mad(p5787, 0.5, 0.5), -0.5));
                                float v5827 = frac(v5821);
                                float v5829 = select(v5827 >= 1.0, 0.99999994, v5827);
                                float v5832 = frac(v5823);
                                float v5834 = select(v5832 >= 1.0, 0.99999994, v5832);
                                float v5836 = frac(v5822);
                                float v5838 = select(v5836 >= 1.0, 0.99999994, v5836);
                                bool v5839 = v2069 < v5829;
                                bool v5841 = v2076 < v5834;
                                bool v5842 = v2065 < v5838;
                                uint v5844 = select(v5839, 1u, 0u);
                                uint v5846 = select(v5841, 1u, 0u);
                                uint v5850 = select(v5842, 1u, 0u);
                                float v5854 = select(v5842, 1.0, 0.0) - v5838;
                                float v5855 = v4654 * (select(v5839, 1.0, 0.0) - v5829);
                                float v5856 = -p538;
                                uint v5860 = 1u ^ v5846;
                                uint v5862 = select(0.0 > mad(v5854, v4569, mad(select(v5841, 1.0, 0.0) - v5834, v5856, v5855)), v5860, v5846);
                                bool v5867 = 0.0 > mad(v5854, v4569, mad(v5856, ((float)v5862) - v5834, v5855));
                                uint v5868 = 1u ^ v5844;
                                uint v5870 = select(v5867, v5846, v5862);
                                uint v5871 = select(v5867, v5868, v5844);
                                bool v5879 = 0.0 > mad(v5854, v4569, mad(v5856, ((float)v5870) - v5834, v4654 * (((float)v5871) - v5829)));
                                uint v5881 = select(v5879, v5846, v5870);
                                uint v5882 = select(v5879, v5844, v5871);
                                bool v5884 = select(v5879, select(v5842, false, true), v5842);
                                bool v5895 = 0.0 > mad(select(v5884, 1.0, 0.0) - v5838, v4569, mad(v5856, ((float)v5881) - v5834, v4654 * (((float)v5882) - v5829)));
                                uint v5897 = select(v5895, v5868, v5882);
                                uint v5898 = select(v5895, v5860, v5881);
                                uint v5899 = select(v5895, v5850, select(v5884, 1u, 0u));
                                uint v5900 = 1u ^ v5850;
                                bool v5912 = 0.0 > mad(((float)v5899) - v5838, v4569, mad(v5856, ((float)v5898) - v5834, v4654 * (((float)v5897) - v5829)));
                                uint v5914 = select(v5912, v5844, v5897);
                                uint v5915 = select(v5912, v5860, v5898);
                                uint v5916 = select(v5912, v5900, v5899);
                                bool v5929 = 0.0 > mad(((float)v5916) - v5838, v4569, mad(v5856, ((float)(int)v5915) - v5834, v4654 * (((float)v5914) - v5829)));
                                uint v5931 = select(v5929, v5846, v5915);
                                uint v5932 = select(v5929, v5868, v5914);
                                uint v5933 = select(v5929, v5900, v5916);
                                float v5934 = select(v2290 == v5815, max(max(asfloat(0x7fffffffu & asuint(p5787)), asfloat(0x7fffffffu & asuint(p5786))), asfloat(0x7fffffffu & asuint(p5785))), 0.0);
                                [branch] if (1.0 > v5934) { // 5805
                                    float p6229, p6574;
                                    uint p6233, p6234, p6573, p6579, p6580;
                                    uint v5938 = (uint)(int)floor(v5823);
                                    uint v5939 = (uint)(int)floor(v5821);
                                    uint v5940 = asuint(v2270.x) + 0xffffffffu;
                                    uint v5941 = (uint)(int)floor(v5822);
                                    uint v5942 = v5931 + v5938;
                                    uint v5943 = v5932 + v5939;
                                    uint v5945 = asuint(v2270.y) + 0xffffffffu;
                                    uint v5948 = select((int)v5942 < (int)0u, v5942, 0u);
                                    uint v5950 = select((int)v5942 > (int)0u, v5942, 0u);
                                    uint v5952 = select((int)v5950 < (int)v5940, v5950, v5940);
                                    uint v5954 = select((int)v5948 > (int)v5952, v5948, v5952);
                                    uint v5956 = select((int)v5943 < (int)0u, v5943, 0u);
                                    uint v5958 = select((int)v5943 > (int)0u, v5943, 0u);
                                    uint v5960 = select((int)v5958 < (int)v5940, v5958, v5940);
                                    uint v5962 = select((int)v5956 > (int)v5960, v5956, v5960);
                                    uint v5963 = v5933 + v5941;
                                    uint v5967 = select((int)v5963 < (int)0u, v5963, 0u);
                                    uint v5969 = select((int)v5963 > (int)0u, v5963, 0u);
                                    uint v5971 = select((int)v5969 < (int)v5945, v5969, v5945);
                                    uint v5973 = select((int)v5967 > (int)v5971, v5967, v5971);
                                    uint v5974 = ((asuint(v2270.x) * asuint(v2270.x)) * asuint(v2270.y)) * v5815;
                                    uint v5979 = min((((asuint(v2270.y) * v5962) + v5973) + ((asuint(v2270.y) * v5954) * asuint(v2270.x))) + v5974, 0x7ffffffu);
                                    float4 v5980 = t14[v5979];
                                    float4 v5983 = t15[v5979];
                                    uint v5985 = asuint(v5980.x) >> 29u;
                                    uint v5986 = v5985 & 1u;
                                    uint v5992 = select(0.0 < v5983.x, 0x3f800000u, 0u);
                                    float v5996 = select(and(0u == v5986, 1.0 > v5983.x), 1.0, 0.0);
                                    [branch] if (or(1u == v5986, 0xffffffffu == asuint(v5980.x))) { // 5937
                                        p6229 = v5996; p6233 = 0u; p6234 = 0u;
                                    } else {
                                        float p6201;
                                        uint v5999 = v5815 << 4u;
                                        float v6001 = 1.0 / v2279;
                                        float4 v6017 = t2.Load<float4>(min(1428u + v5999, v173) + v172);
                                        float v6025 = t2.Load<float>(min(1520u + v5999, v173) + v172);
                                        float2 v6029 = t2.Load<float2>(1748u + v171);
                                        float v6032 = mad(v6017.w, mad((0.5 + ((float)v5962)) * v6001, 2.0, -1.0), v6017.y);
                                        float v6034 = mad(v6017.w, mad((0.5 + ((float)v5954)) * v6001, 2.0, -1.0), v6017.x);
                                        float v6035 = v6032 - v4571;
                                        float v6036 = mad(v6025, mad((0.5 + ((float)v5973)) * (1.0 / v2283), 2.0, -1.0), v6017.z);
                                        float v6037 = v6034 - v4568;
                                        float v6038 = v6032 - v768;
                                        float v6039 = v6034 - v766;
                                        float v6041 = v6036 - v4572;
                                        float v6042 = v6036 - v762;
                                        float v6045 = mad(v6041, v6041, mad(v6037, v6037, v6035 * v6035));
                                        float v6046 = rsqrt(v6045);
                                        float v6047 = sqrt(v6045);
                                        float v6048 = -v6046;
                                        float v6051 = select(v6035 == 0.0, 0.0, v6035 * v6048);
                                        float v6055 = select(v6037 == 0.0, 0.0, v6037 * v6048);
                                        float v6059 = select(v6041 == 0.0, 0.0, v6041 * v6046);
                                        float v6060 = abs(v6055);
                                        float v6061 = abs(v6051);
                                        float v6069 = min(v6060, v6061) * (1.0 / ((5.421011e-20f) + max(v6060, v6061)));
                                        float v6076 = mad(mad(mad(mad(mad(v6069, -0.025139097, 0.041903883), v6069, 0.08817707), v6069, -0.24733374), v6069, 0.0061572017), v6069, 0.63622653);
                                        float v6077 = sqrt(1.0 - abs(v6059));
                                        bool v6088 = (-0.0) < v6059;
                                        float v6089 = select(v6060 < v6061, mad(-v6076, v6069, 0.99999595), mad(v6076, v6069, 4.0675855e-06f));
                                        float v6090 = -v6089;
                                        float v6091 = mad(v6077, v6090, v6077);
                                        uint v6112 = select(0u == (4u & v5985), (asuint(v5980.x) >> 17u) & 4095u, 8189u);
                                        float4 v6122 = t17.GatherRed(s1, float2(v6029.x * mad(4.0, asfloat(select(v6088, asuint(mad(v6090, v6077, 1.0)), asuint(v6091)) ^ (0x80000000u & asuint(v6055))), 4.0 + ((float)(1u | (10u * (127u & asuint(v5980.x)))))), v6029.y * mad(4.0, asfloat(select(v6088, asuint(1.0 - v6091), asuint(v6089 * v6077)) ^ (0x80000000u & asuint(v6051))), 4.0 + ((float)(1u | (10u * ((asuint(v5980.x) >> 7u) & 1023u)))))));
                                        float v6129 = rsqrt(mad(v6042, v6042, mad(v6039, v6039, v6038 * v6038)));
                                        float v6153 = frac(mad(asfloat(select(v6088, asuint(mad(v6090, v6077, 1.0)), asuint(v6091)) ^ (0x80000000u & asuint(v6055))), 4.0, 3.5));
                                        float v6155 = select(v6153 >= 1.0, 0.99999994, v6153);
                                        float v6157 = select(abs(v6122.x) >= v6047, 1.0, 0.0);
                                        float v6160 = select(abs(v6122.w) >= v6047, 1.0, 0.0);
                                        float v6164 = mad(select(abs(v6122.z) >= v6047, 1.0, 0.0) - v6160, v6155, v6160);
                                        float v6168 = frac(mad(asfloat(select(v6088, asuint(1.0 - v6091), asuint(v6089 * v6077)) ^ (0x80000000u & asuint(v6051))), 4.0, 3.5));
                                        float v6179 = max(0.001, mad(mad(v6155, select(abs(v6122.y) >= v6047, 1.0, 0.0) - v6157, v6157) - v6164, select(v6168 >= 1.0, 0.99999994, v6168), v6164)) * max(0.0, mad(select(v6042 == 0.0, 0.0, v6129 * v6042), v4569, mad(v5856, select(v6039 == 0.0, 0.0, v6129 * v6039), v4654 * select(v6038 == 0.0, 0.0, v6129 * v6038))));
                                        bool v6181 = 8191u == v4611;
                                        [branch] if (v6181) { // 5998
                                            p6201 = select(select(and(8189u != v6112, 0u != v6112), false, select(v890, v553, true)), v6179 * (1.0 - asfloat(v554)), v6179 * asfloat(v554));
                                        } else {
                                            p6201 = asfloat(v6112);
                                        }
                                        bool v6204 = select(v6181, false, select(v890, v553, true));
                                        float v6212 = select(v6204, v6179 * asfloat(select(v6204, select(asuint(p6201) == v4611, 0x3f800000u, 0u), asuint(p6201))), asfloat(select(v6204, select(asuint(p6201) == v4611, 0x3f800000u, 0u), asuint(p6201))));
                                        bool v6215 = and(v6204, 8190u == v4611);
                                        float v6217 = select(v6215, v6179, v6212);
                                        uint v6224 = select(0.2 > v6217, asuint((24.999998 * (v6217 * v6217)) * v6217), select(v6215, asuint(v6179), asuint(v6212)));
                                        p6229 = asfloat(v6224) * v5996; p6233 = v6224; p6234 = v5992;
                                    }
                                    [branch] if (0.01 > asfloat(p6233)) { // 6228
                                        uint p6253, p6254, p6255, p6259, p6260, p6549, p6553, p6554;
                                        float p6256, p6550;
                                        uint v6245 = v5815 << 4u;
                                        bool v6246 = 8191u == v4611;
                                        bool v6247 = 8190u == v4611;
                                        float v6249 = 1.0 - asfloat(v554);
                                        uint v6251 = 1428u + v6245;
                                        p6253 = 0u; p6254 = 0u; p6255 = v5992; p6256 = p6229; p6259 = p6233; p6260 = p6234;
                                        [loop] while (true) { // 6252
                                            uint v6267 = p6254 >> 2u;
                                            uint v6269 = (p6254 >> 1u) & 1u;
                                            uint v6270 = p6254 & 1u;
                                            [branch] if (or(or(v6270 != v5933, v6269 != v5932), v6267 != v5931)) { // 6252
                                                uint v6278 = v6267 + v5938;
                                                uint v6279 = v6269 + v5939;
                                                uint v6281 = select((int)v6278 < (int)0u, v6278, 0u);
                                                uint v6283 = select((int)v6278 > (int)0u, v6278, 0u);
                                                uint v6285 = select((int)v6283 < (int)v5940, v6283, v5940);
                                                uint v6287 = select((int)v6281 > (int)v6285, v6281, v6285);
                                                uint v6289 = select((int)v6279 < (int)0u, v6279, 0u);
                                                uint v6291 = select((int)v6279 > (int)0u, v6279, 0u);
                                                uint v6293 = select((int)v6291 < (int)v5940, v6291, v5940);
                                                uint v6295 = select((int)v6289 > (int)v6293, v6289, v6293);
                                                uint v6296 = v6270 + v5941;
                                                uint v6300 = select((int)v6296 < (int)0u, v6296, 0u);
                                                uint v6302 = select((int)v6296 > (int)0u, v6296, 0u);
                                                uint v6304 = select((int)v6302 < (int)v5945, v6302, v5945);
                                                uint v6306 = select((int)v6300 > (int)v6304, v6300, v6304);
                                                uint v6311 = min((((asuint(v2270.y) * v6295) + v6306) + ((asuint(v2270.y) * v6287) * asuint(v2270.x))) + v5974, 0x7ffffffu);
                                                float4 v6312 = t14[v6311];
                                                float4 v6315 = t15[v6311];
                                                uint v6317 = asuint(v6312.x) >> 29u;
                                                uint v6318 = v6317 & 1u;
                                                uint v6326 = select(0.0 < v6315.x, 0x3f800000u, 0u);
                                                float v6330 = select(and(0u == v6318, 1.0 > v6315.x), 1.0, 0.0);
                                                [branch] if (or(1u == v6318, 0xffffffffu == asuint(v6312.x))) { // 6277
                                                    p6549 = v6326; p6550 = v6330; p6553 = 0u; p6554 = 0u;
                                                } else {
                                                    float p6525;
                                                    float v6334 = 1.0 / v2279;
                                                    float4 v6349 = t2.Load<float4>(min(v6251, v173) + v172);
                                                    float v6357 = t2.Load<float>(min(v6245 + 1520u, v173) + v172);
                                                    float2 v6361 = t2.Load<float2>(1748u + v171);
                                                    float v6365 = mad(v6349.w, mad((0.5 + ((float)v6295)) * v6334, 2.0, -1.0), v6349.y);
                                                    float v6366 = mad(v6349.w, mad((0.5 + ((float)v6287)) * v6334, 2.0, -1.0), v6349.x);
                                                    float v6367 = mad(v6357, mad((0.5 + ((float)v6306)) * (1.0 / v2283), 2.0, -1.0), v6349.z);
                                                    float v6368 = v6365 - v4571;
                                                    float v6369 = v6366 - v4568;
                                                    float v6370 = v6367 - v4572;
                                                    float v6371 = v6365 - v768;
                                                    float v6372 = v6366 - v766;
                                                    float v6374 = v6367 - v762;
                                                    float v6377 = mad(v6370, v6370, mad(v6369, v6369, v6368 * v6368));
                                                    float v6378 = rsqrt(v6377);
                                                    float v6379 = sqrt(v6377);
                                                    float v6380 = -v6378;
                                                    float v6383 = select(v6368 == 0.0, 0.0, v6368 * v6380);
                                                    float v6387 = select(v6369 == 0.0, 0.0, v6369 * v6380);
                                                    float v6391 = select(v6370 == 0.0, 0.0, v6370 * v6378);
                                                    float v6392 = abs(v6387);
                                                    float v6393 = abs(v6383);
                                                    float v6398 = min(v6392, v6393) * (1.0 / ((5.421011e-20f) + max(v6392, v6393)));
                                                    float v6408 = mad(mad(mad(mad(mad(v6398, -0.025139097, 0.041903883), v6398, 0.08817707), v6398, -0.24733374), v6398, 0.0061572017), v6398, 0.63622653);
                                                    float v6409 = sqrt(1.0 - abs(v6391));
                                                    bool v6420 = (-0.0) < v6391;
                                                    float v6421 = select(v6392 < v6393, mad(-v6408, v6398, 0.99999595), mad(v6408, v6398, 4.0675855e-06f));
                                                    float v6422 = -v6421;
                                                    float v6423 = mad(v6409, v6422, v6409);
                                                    float4 v6450 = t17.GatherRed(s1, float2(v6361.x * mad(4.0, asfloat(select(v6420, asuint(mad(v6422, v6409, 1.0)), asuint(v6423)) ^ (0x80000000u & asuint(v6387))), 4.0 + ((float)(1u | (10u * (127u & asuint(v6312.x)))))), v6361.y * mad(4.0, asfloat(select(v6420, asuint(1.0 - v6423), asuint(v6421 * v6409)) ^ (0x80000000u & asuint(v6383))), 4.0 + ((float)(1u | (10u * ((asuint(v6312.x) >> 7u) & 1023u)))))));
                                                    float v6458 = rsqrt(max(mad(v6374, v6374, mad(v6372, v6372, v6371 * v6371)), 1.1754944e-38f));
                                                    float v6477 = frac(mad(asfloat(select(v6420, asuint(mad(v6422, v6409, 1.0)), asuint(v6423)) ^ (0x80000000u & asuint(v6387))), 4.0, 3.5));
                                                    float v6479 = select(v6477 >= 1.0, 0.99999994, v6477);
                                                    float v6482 = select(abs(v6450.x) >= v6379, 1.0, 0.0);
                                                    float v6485 = select(abs(v6450.w) >= v6379, 1.0, 0.0);
                                                    uint v6488 = select(0u == (4u & v6317), (asuint(v6312.x) >> 17u) & 4095u, 8189u);
                                                    float v6491 = mad(select(abs(v6450.z) >= v6379, 1.0, 0.0) - v6485, v6479, v6485);
                                                    float v6493 = frac(mad(asfloat(select(v6420, asuint(1.0 - v6423), asuint(v6421 * v6409)) ^ (0x80000000u & asuint(v6383))), 4.0, 3.5));
                                                    float v6504 = max(0.001, mad(mad(v6479, select(abs(v6450.y) >= v6379, 1.0, 0.0) - v6482, v6482) - v6491, select(v6493 >= 1.0, 0.99999994, v6493), v6491)) * max(0.0, mad(v6458 * v6374, v4569, mad(v5856, v6458 * v6372, v4654 * (v6458 * v6371))));
                                                    [branch] if (v6246) { // 6332
                                                        p6525 = select(select(and(8189u != v6488, 0u != v6488), false, select(v890, v553, true)), v6504 * v6249, v6504 * asfloat(v554));
                                                    } else {
                                                        p6525 = asfloat(v6488);
                                                    }
                                                    float v6531 = select(v6246, asfloat(select(v6246, asuint(p6525), select(asuint(p6525) == v4611, 0x3f800000u, 0u))), v6504 * asfloat(select(v6246, asuint(p6525), select(asuint(p6525) == v4611, 0x3f800000u, 0u))));
                                                    bool v6534 = and(!v6246, v6247);
                                                    float v6536 = select(v6534, v6504, v6531);
                                                    uint v6543 = select(0.2 > v6536, asuint((24.999998 * (v6536 * v6536)) * v6536), select(v6534, asuint(v6504), asuint(v6531)));
                                                    p6549 = v6326; p6550 = asfloat(v6543) * v6330; p6553 = v6543; p6554 = v6326;
                                                }
                                            } else {
                                                p6549 = p6255; p6550 = p6256; p6553 = p6259; p6554 = p6260;
                                            }
                                            uint v6561 = p6254 + 1u;
                                            [branch] if (or(v6561 > 7u, 0.01 <= asfloat(p6553))) { // 6548
                                                break;
                                            } else {
                                                uint v6569 = p6253 + 1u;
                                                [branch] if (v6569 < 4096u) { // 6568
                                                    p6253 = v6569; p6254 = v6561; p6255 = p6549; p6256 = p6550; p6259 = p6553; p6260 = p6554;
                                                } else {
                                                    return;
                                                }
                                            }
                                        }
                                        p6573 = p6549; p6574 = p6550; p6579 = p6553; p6580 = p6554;
                                    } else {
                                        p6573 = v5992; p6574 = p6229; p6579 = p6233; p6580 = p6234;
                                    }
                                    bool v6587 = 0.01 < p6574;
                                    p6602 = select(v6587, 0x3f800000u, 0u); p6603 = p6573; p6604 = select(0.01 < asfloat(p6579), 0x3f800000u, 0u); p6606 = select(v6587, 1.0, 0.0) * asfloat(p6580);
                                } else {
                                    p6602 = 0u; p6603 = 0u; p6604 = 0u; p6606 = 0.0;
                                }
                                bool v6623 = 0.0 == asfloat(p6602);
                                p6694 = (v5773 * p5767) + v4552; p6695 = mad(v5773, p5766, v4547); p6696 = mad(v5773, p5765, v4542);
                                p6708 = select(and(1.0 < v5934, v6623), (p2134 * select(8189u != v4611, 1.0, 0.0)) * saturate(19.999996 * ((-0.95) + v5934)), asfloat(select(v6623, 0u, select(0.0 == asfloat(p6604), p6603, asuint(p6606)))));
                            } else {
                                p6694 = v4552; p6695 = v4547; p6696 = v4542; p6708 = 0.0;
                            }
                        }
                        uint v6732 = v4.y & 12u;
                        float2 v6734 = r129.Load<float2>(1772u + v6732);
                        float v6738 = r129.Load<float>(1744u + v6732);
                        float3 v6741 = r129.Load<float3>(1756u + v6732);
                        float v6746 = mad(v6741.y, v780, v6734.x);
                        float v6750 = mad(v6741.z, v790, v6734.y);
                        float4 v6754 = t34.SampleLevel(s2, float2(v6746, v6750), 0.0);
                        float4 v6757 = t43.SampleLevel(s2, float2(v6746, v6750), 0.0);
                        float3 v6761 = t2.Load<float3>(1944u + v171);
                        float4 v6766 = t2.Load<float4>(1960u + v171);
                        float4 v6772 = t2.Load<float4>(1976u + v171);
                        uint v6789 = 0x7fffffffu & asuint(1.0 / v6761.z);
                        float v6791 = max(0.0, (1.0 - asfloat(v554)) - saturate(mad(v6761.x, sqrt(mad(v762, v762, mad(v766, v766, v768 * v768))), v6761.y)));
                        float v6799 = mad(v6772.x - v6766.y, v6791, v6766.y);
                        float v6800 = mad(v6772.y - v6766.z, v6791, v6766.z);
                        float v6801 = mad(v6766.w - v6766.x, v6791, v6766.x);
                        float v6803 = mad(-v6761.z, v6757.x, mad(-(v6741.x - v6738), v6754.x, v775 - v6738) - v6772.w);
                        float v6816 = saturate(select(v6803 == 0.0, 0.0, asfloat(select(v6789 == 0x7f800000u, v6789, asuint(1.0 / v6761.z))) * v6803));
                        float v6826 = 1.0 - v4554;
                        float v6828 = saturate(v6757.x * v6772.z);
                        float v6836 = p6696 * v6826;
                        float v6837 = p6695 * v6826;
                        float v6838 = p6694 * v6826;
                        float v6839 = v3656 * v4554;
                        float v6842 = mad(mad(1.0 - v6801, v6816, (-1.0) + v6801), v6828, 1.0);
                        float v6845 = v3607 * v4554;
                        float v6848 = mad(mad(1.0 - v6800, v6816, (-1.0) + v6800), v6828, 1.0);
                        float v6851 = v3664 * v4554;
                        float v6852 = mad(mad(1.0 - v6799, v6816, (-1.0) + v6799), v6828, 1.0);
                        bool v6857 = v6842 == 0.0;
                        bool v6863 = v6848 == 0.0;
                        bool v6875 = v6852 == 0.0;
                        p6891 = select(or(v6851 == 0.0, v6863), 0.0, v6851 * v6848); p6892 = select(or(v6845 == 0.0, v6875), 0.0, v6845 * v6852);
                        p6893 = select(or(v6839 == 0.0, v6857), 0.0, v6839 * v6842); p6894 = select(or(v6838 == 0.0, v6863), 0.0, v6838 * v6848);
                        p6895 = select(or(v6837 == 0.0, v6875), 0.0, v6837 * v6852); p6896 = v6848; p6897 = select(or(v6836 == 0.0, v6857), 0.0, v6836 * v6842); p6898 = v6852; p6899 = v6842;
                        p6909 = p6708;
                    }
                    [branch] if ((p747 & 1u) == 0u) { // 6890
                        p11432 = p6894; p11433 = p6895; p11434 = p6897;
                    } else {
                        uint p7012, p7036, p7037, p7712, p8154, p8188, p8189, p8191, p8192;
                        float p7715, p7716, p7717, p7950, p7951, p7952, p7953, p7954, p7955, p8005, p8006, p8007, p8008, p8009, p8010, p8080;
                        float p8081, p8082, p8083, p8084, p8085, p8364, p8365, p8366, p10797, p10798, p10799;
                        float3 v6931 = t2.Load<float3>(1756u + v171);
                        float3 v6936 = t2.Load<float3>(1784u + v171);
                        float v6940 = v766 - v6931.x;
                        float v6944 = v768 - v6931.y;
                        float v6948 = v762 - v6931.z;
                        uint v6965 = (uint)log2(v6936.z * max(max(asfloat(0x7fffffffu & asuint(v6940)), asfloat(0x7fffffffu & asuint(v6944))), asfloat(0x7fffffffu & asuint(v6948))));
                        float v6971 = (0.03125 * v6936.x) * ((float)(1u << (v6965 & 31u)));
                        [branch] if (select(6u > v6965, v1984, true)) { // 6928
                            p7012 = 0xffffffffu;
                        } else {
                            float v6977 = 1.0 / v6971;
                            float v6992 = t2.Load<float>(1772u + v171);
                            float v6995 = (float)(int)asuint(v6992);
                            p7012 = (((((asuint(v6992) * v6965) + ((uint)(v6995 * mad(select(v6940 == 0.0, 0.0, v6940 * v6977), 0.5, 0.5)))) * asuint(v6992)) + ((uint)(v6995 * mad(select(v6944 == 0.0, 0.0, v6944 * v6977), 0.5, 0.5)))) * asuint(v6992)) + ((uint)(v6995 * mad(select(v6948 == 0.0, 0.0, v6948 * v6977), 0.5, 0.5)));
                        }
                        [branch] if (select(0xffffffffu != p7012, v1984, true)) { // 7009
                            p7036 = 1u; p7037 = 0u;
                        } else {
                            float4 v7022 = t10[min(p7012 << 3u, 0x7ffffffu)];
                            p7036 = select(or(1u == (1u & (asuint(v7022.x) >> 7u)), v1983), 1u, 0u); p7037 = select(0u != (0xffffff7fu & asuint(v7022.x)), 1u, 0u);
                        }
                        bool v7042 = 0u != p7036;
                        [branch] if (select(v7042, v1984, true)) { // 7035
                            p7712 = 0x3f800000u; p7715 = 1.0; p7716 = 1.0; p7717 = 1.0;
                        } else {
                            uint p7064;
                            float p7138, p7139, p7140, p7141, p7659, p7661, p7662, p7663;
                            bool v7046 = 0.0 < p877;
                            [branch] if (v7046) { // 7044
                                float3 v7052 = r131.Load<float3>(272u + ((v4.y >> 4u) & 12u));
                                p7064 = select(0.0 < mad(v7052.z, p536, mad(v7052.x, p538, v7052.y * p537)), 0xffffffffu, 0u);
                            } else {
                                p7064 = 0u;
                            }
                            bool v7065 = 0xffffffffu == p7064;
                            uint v7067 = select(v7065, asuint(p6909), asuint(select(and(1.0 < v3688, v4501), (p2134 * select(v551, 1.0, 0.0)) * saturate(19.999996 * ((-0.95) + v3688)), asfloat(select(v4501, 0u, select(0.0 == asfloat(p4479), p4478, asuint(p4481)))))));
                            uint4 v7068 = b130[33u];
                            uint4 v7073 = b130[34u];
                            uint4 v7078 = b130[35u];
                            float2 v7090 = t2.Load<float2>(580u + v171);
                            float v7106 = asfloat(v7068.w) + mad(asfloat(v7068.z), v762, mad(asfloat(v7068.y), v768, asfloat(v7068.x) * v766));
                            float v7108 = asfloat(v7073.w) + mad(asfloat(v7073.z), v762, mad(asfloat(v7073.y), v768, asfloat(v7073.x) * v766));
                            float v7112 = mad(v7106, 2.0, -1.0);
                            float v7114 = mad(v7108, 2.0, -1.0);
                            [branch] if (or(abs(v7114) > 1.0, abs(v7112) > 1.0)) { // 7063
                                p7138 = 1.0; p7139 = 0.0; p7140 = 0.0; p7141 = 0.0;
                            } else {
                                float4 v7124 = t20.SampleLevel(s2, float2(v7106, v7108), 1.0);
                                p7138 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v7112)), asfloat(0x7fffffffu & asuint(v7114))))); p7139 = v7124.x; p7140 = v7124.y; p7141 = v7124.z;
                            }
                            uint4 v7150 = b130[3u];
                            float v7153 = saturate(exp2((-1.442695) * min(p7141, max(0.0, mad(p7140, asfloat(v7078.w) + mad(asfloat(v7078.z), v762, mad(asfloat(v7078.y), v768, asfloat(v7078.x) * v766)), -p7139)))) + v7090.y);
                            [branch] if (v7150.w == 0u) { // 7137
                                p7659 = asfloat(v7067); p7661 = 1.0; p7662 = 1.0; p7663 = 1.0;
                            } else {
                                uint v7159 = v4.y & 12u;
                                float v7161 = r129.Load<float>(1804u + v7159);
                                [branch] if (select((1u & (p747 >> 28u)) == 1u, select(v890, v553, true), (asuint(v7161) & 32u) == 0u)) { // 7158
                                    p7659 = asfloat(v7067); p7661 = 1.0; p7662 = 1.0; p7663 = 1.0;
                                } else {
                                    uint p7248, p7249, p7338, p7463;
                                    float p7548, p7549, p7601, p7602, p7603, p7621, p7652;
                                    float v7183 = sqrt(mad(v762, v762, mad(v766, v766, v768 * v768)));
                                    uint4 v7185 = b130[23u];
                                    float3 v7190 = r131.Load<float3>(272u + ((v4.y >> 4u) & 12u));
                                    float v7197 = asfloat(v198.w) * saturate(0.25 * v7183);
                                    float v7203 = mad(-v7190.z, v7197, mad(v7197, select(v7065, -p536, p536), v762));
                                    float v7205 = mad(-v7190.y, v7197, mad(v7197, select(v7065, -p537, p537), v768));
                                    float v7207 = mad(-v7190.x, v7197, mad(v7197, select(v7065, -p538, p538), v766));
                                    [branch] if (v7046) { // 7172
                                        float v7214 = r133.Load<float>(12u + ((v4.y >> 8u) & 12u));
                                        float v7223 = r252.Load<float>(((v16.x + 192u) >> 5u) << 2u);
                                        bool v7227 = (asuint(v7223) >> 31u) != 0u;
                                        ByteAddressBuffer h7232 = ResourceDescriptorHeap[select(v7227, 0x9423fu, asuint(v7223) & 0xfffffffu)];
                                        float v7238 = h7232.Load<float>(min((((asuint(v7214) >> 16u) << 5u) | 24u) + select(v7227, asuint(v7223) << 4u, (asuint(v7223) >> 26u) & 12u), 0x7fffffc0u));
                                        p7248 = select((asuint(v7238) & 0x300000u) == 0x200000u, 1u, 0u); p7249 = (asuint(v7238) >> 20u) & 1u;
                                    } else {
                                        p7248 = 0u; p7249 = 0u;
                                    }
                                    float v7252 = 0.5 - (asfloat(v7185.z) * 0.5);
                                    uint4 v7253 = b130[0u];
                                    uint4 v7257 = b130[1u];
                                    uint4 v7261 = b130[2u];
                                    float v7278 = mad(asfloat(v7261.x), v7203, mad(asfloat(v7257.x), v7205, asfloat(v7253.x) * v7207));
                                    float v7280 = mad(asfloat(v7261.y), v7203, mad(asfloat(v7257.y), v7205, asfloat(v7253.y) * v7207));
                                    float v7282 = mad(asfloat(v7261.z), v7203, mad(asfloat(v7257.z), v7205, asfloat(v7253.z) * v7207));
                                    uint4 v7283 = b130[9u];
                                    uint4 v7287 = b130[10u];
                                    uint4 v7291 = b130[11u];
                                    uint4 v7295 = b130[12u];
                                    uint4 v7299 = b130[13u];
                                    uint4 v7303 = b130[14u];
                                    uint4 v7307 = b130[15u];
                                    uint4 v7311 = b130[16u];
                                    float v7317 = mad(asfloat(v7283.x), v7278, asfloat(v7299.x));
                                    float v7320 = mad(asfloat(v7283.y), v7280, asfloat(v7299.y));
                                    float v7326 = max(abs(v7317), abs(v7320));
                                    [branch] if (v7326 < v7252) { // 7247
                                        float v7331 = r129.Load<float>(1324u + v7159);
                                        p7338 = select(asuint(v7331) == 0x3f800000u, 9u, 8u);
                                    } else {
                                        p7338 = 8u;
                                    }
                                    float v7342 = mad(asfloat(v7287.x), v7278, asfloat(v7303.x));
                                    float v7345 = mad(asfloat(v7287.y), v7280, asfloat(v7303.y));
                                    uint4 v7347 = b130[40u];
                                    float v7354 = mad(asfloat(v7291.x), v7278, asfloat(v7307.x));
                                    float v7358 = mad(asfloat(v7291.y), v7280, asfloat(v7307.y));
                                    float v7362 = mad(asfloat(v7295.y), v7280, asfloat(v7311.y));
                                    float v7366 = max(abs(v7342), abs(v7345));
                                    uint v7377 = select(v7366 < v7252, 2u | p7338, p7338);
                                    float v7380 = mad(asfloat(v7295.x), v7278, asfloat(v7311.x));
                                    float v7384 = max(abs(v7354), abs(v7358));
                                    uint v7396 = select(v7384 < v7252, 4u | v7377, v7377);
                                    [branch] if (v7347.w == 0u) { // 7337
                                        p7463 = v7396;
                                    } else {
                                        uint p7457;
                                        uint4 v7398 = b130[37u];
                                        uint4 v7403 = b130[38u];
                                        uint4 v7408 = b130[39u];
                                        float v7436 = asfloat(v7347.w) + mad(asfloat(v7408.w), v7203, mad(asfloat(v7403.w), v7205, asfloat(v7398.w) * v7207));
                                        [branch] if (abs(asfloat(v7347.x) + mad(asfloat(v7408.x), v7203, mad(asfloat(v7403.x), v7205, asfloat(v7398.x) * v7207))) < v7436) { // 7397
                                            p7457 = select(and(abs(asfloat(v7347.y) + mad(asfloat(v7408.y), v7203, mad(asfloat(v7403.y), v7205, asfloat(v7398.y) * v7207))) < v7436, 0.0 <= (asfloat(v7347.z) + mad(asfloat(v7408.z), v7203, mad(asfloat(v7403.z), v7205, asfloat(v7398.z) * v7207)))), 0xffffffffu, 0u);
                                        } else {
                                            p7457 = 0u;
                                        }
                                        p7463 = select(0xffffffffu == p7457, v7396, 8u);
                                    }
                                    uint v7464 = firstbitlow(p7463);
                                    bool v7465 = 1u == v7464;
                                    bool v7466 = 2u == v7464;
                                    bool v7467 = 3u == v7464;
                                    float v7472 = (float)(int)v7464;
                                    float v7487 = 0.5 + select(v7467, v7380, select(v7466, v7354, select(v7465, v7342, v7317)));
                                    float v7489 = 0.25 * ((0.5 + v7472) + select(v7467, v7362, select(v7466, v7358, select(v7465, v7345, v7320))));
                                    float v7503 = mad(v7190.z, p536, mad(v7190.x, p538, v7190.y * p537));
                                    uint4 v7505 = b130[17u];
                                    uint4 v7510 = b130[18u];
                                    uint4 v7515 = b130[19u];
                                    uint v7524 = select(v7467, v7505.w, select(v7466, v7505.z, select(v7465, v7505.y, v7505.x)));
                                    uint v7525 = select(v7467, v7510.w, select(v7466, v7510.z, select(v7465, v7510.y, v7510.x)));
                                    [branch] if (select(v890, v1983, !v550)) { // 7462
                                        p7548 = asfloat(v7525); p7549 = asfloat(v7524);
                                    } else {
                                        uint4 v7531 = b130[20u];
                                        p7548 = asfloat(select(v7467, v7531.w, select(v7466, v7531.z, select(v7465, v7531.y, v7531.x)))) * asfloat(v7525);
                                        p7549 = asfloat(select(v7467, v7531.w, select(v7466, v7531.z, select(v7465, v7531.y, v7531.x)))) * asfloat(v7524);
                                    }
                                    float v7551 = saturate(v7503 + 1.0);
                                    float v7554 = select(8189u == v545, 0.25, 1.0);
                                    float v7557 = p7549 * v7554;
                                    uint4 v7558 = b130[21u];
                                    bool v7571 = and(0.0 < v7503, and(0u == v7464, 0u != p7248));
                                    float v7573 = 1.0 - abs(v7503);
                                    float v7581 = mad(-min(mad(p7548 * v7554, select(v7551 == 0.0, 0.0, v7551 * (1.0 / asfloat(v7558.x))), v7557), asfloat(select(v7467, v7515.w, select(v7466, v7515.z, select(v7465, v7515.y, v7515.x))))), select(v7571, mad(v7573, 7.0, 2.25), 0.25), select(v7467, mad(asfloat(v7295.z), v7282, asfloat(v7311.z)), select(v7466, mad(asfloat(v7291.z), v7282, asfloat(v7307.z)), select(v7465, mad(asfloat(v7287.z), v7282, asfloat(v7303.z)), mad(asfloat(v7283.z), v7282, asfloat(v7299.z))))) - select(v7571, mad(7.0, v7573, 2.0) * v7557, v7557));
                                    float4 v7583 = t38.SampleLevel(s3, float2(v7487, v7489), 0.0);
                                    float v7586 = t35.SampleCmpLevelZero(s4, float2(v7487, v7489), v7581);
                                    [branch] if (v7583.x < v7581) { // 7547
                                        float4 v7592 = t36.SampleLevel(s2, float2(v7487, v7489), 0.0);
                                        p7601 = v7592.x; p7602 = v7592.y; p7603 = v7592.z;
                                    } else {
                                        p7601 = 1.0; p7602 = 1.0; p7603 = 1.0;
                                    }
                                    [branch] if (0u != p7249) { // 7600
                                        float v7607 = saturate(5.0 * v7503);
                                        p7621 = saturate(mad(-(v7607 * v7607), mad(-2.0, v7607, 3.0), 1.0)) * v7586;
                                    } else {
                                        p7621 = v7586;
                                    }
                                    [branch] if (and(v7472 == (asfloat(v7150.w) + (-1.0)), 0.5 < select(v7467, max(abs(v7380), abs(v7362)), select(v7466, v7384, select(v7465, v7366, v7326))))) { // 7618
                                        p7652 = asfloat(v7067);
                                    } else {
                                        uint p7632;
                                        [branch] if (v7467) { // 7622
                                            uint4 v7625 = b130[28u];
                                            p7632 = select((1u & v7625.z) == 1u, 0xffffffffu, 0u);
                                        } else {
                                            p7632 = 0u;
                                        }
                                        p7652 = min(p7621, mad(min(1.0, mad(select(16.0 < v7183, 1.0, 0.0), asfloat(v554), select(0xffffffffu == p7632, 1.0, 0.0))), asfloat(v7067) - p7621, p7621));
                                    }
                                    p7659 = p7652; p7661 = p7601; p7662 = p7602; p7663 = p7603;
                                }
                            }
                            float v7684 = (mad(v7090.x - v7153, p7138, v7153) * p2134) * p7659;
                            [branch] if ((p747 & 2048u) == 0u) { // 7658
                                p7712 = 0u; p7715 = p7661; p7716 = p7662; p7717 = p7663;
                            } else {
                                float v7700 = r129.Load<float>(1804u + (v4.y & 12u));
                                [branch] if ((asuint(v7700) & 64u) == 0u) { // 7688
                                    p7712 = 0u; p7715 = p7661; p7716 = p7662; p7717 = p7663;
                                } else {
                                    p7712 = select((1u & (p747 >> 7u)) == 1u, asuint(v7684), asuint(v7684 * (1.0 - asfloat(v554)))); p7715 = p7661; p7716 = p7662; p7717 = p7663;
                                }
                            }
                        }
                        float v7736 = v6936.y * saturate(((-asfloat(select(v887 == 0x7f800000u, v887, asuint((1.0 / asfloat(v879.y)) * 2.0)))) * mad(-0.5, asfloat(v879.y), v548)) + 1.0);
                        float v7745 = t2.Load<float>(1808u + v171);
                        uint4 v7747 = b129[115u];
                        uint4 v7752 = b129[116u];
                        float v7760 = v7745 * asfloat(select(v7042, 0x3f800000u, 0u));
                        [branch] if ((v7747.w & 8u) == 0u) { // 7711
                            p7950 = asfloat(v7747.z); p7951 = asfloat(v7747.x); p7952 = asfloat(v7747.y); p7953 = asfloat(v7752.z); p7954 = asfloat(v7752.y); p7955 = asfloat(v7752.x);
                        } else {
                            uint4 v7772 = b133[0u];
                            uint4 v7777 = b133[1u];
                            float v7786 = v780 - asfloat(v7777.x);
                            float v7792 = v780 - asfloat(v7772.x);
                            float v7807 = select(v7786 == 0.0, 0.0, v7786 * (1.0 / asfloat(v7777.z)));
                            float v7817 = mad(-(v790 - asfloat(v7777.y)), 1.0 / asfloat(v7777.w), 1.0);
                            float v7821 = select(v7792 == 0.0, 0.0, v7792 * (1.0 / asfloat(v7772.z)));
                            float v7825 = mad(-(v790 - asfloat(v7772.y)), 1.0 / asfloat(v7772.w), 1.0);
                            float4 v7828 = t30.SampleLevel(s2, float2(v7807, v7817), 0.0);
                            float4 v7833 = t29.SampleLevel(s2, float2(v7821, v7825), 0.0);
                            float4 v7842 = t31.SampleLevel(s2, float2(v7807, v7817), 0.0);
                            float4 v7855 = t28.SampleLevel(s2, float2(v7821, v7825), 0.0);
                            float v7868 = abs(mad(-0.5, asfloat(v7777.z), v780) - asfloat(v7777.x));
                            float v7873 = abs(mad(-0.5, asfloat(v7777.w), v790) - asfloat(v7777.y));
                            float v7881 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v7868 == 0.0, 0.0, v7868 * (1.0 / (asfloat(v7777.z) * 0.5)))), saturate(select(v7873 == 0.0, 0.0, v7873 * (1.0 / (asfloat(v7777.w) * 0.5)))))));
                            float v7884 = (v7881 * v7881) * mad(-2.0, v7881, 3.0);
                            float v7911 = mad(v7884, v7833.w - v7828.w, v7828.w);
                            float v7912 = mad(v7884, v7855.x - v7842.x, v7842.x);
                            float v7913 = mad(v7884, v7855.w - v7842.w, v7842.w);
                            float v7916 = mad(v7884, v7855.y - v7842.y, v7842.y);
                            float v7917 = mad(v7884, v7855.z - v7842.z, v7842.z);
                            bool v7931 = v7913 == 0.0;
                            p7950 = mad(v7884, v7833.z - v7828.z, v7828.z) * v7911; p7951 = mad(v7884, v7833.x - v7828.x, v7828.x) * v7911; p7952 = mad(v7884, v7833.y - v7828.y, v7828.y) * v7911;
                            p7953 = select(or(v7917 == 0.0, v7931), 0.0, v7917 * v7913); p7954 = select(or(v7916 == 0.0, v7931), 0.0, v7916 * v7913);
                            p7955 = select(or(v7912 == 0.0, v7931), 0.0, v7912 * v7913);
                        }
                        [branch] if ((v7747.w & 40u) != 40u) { // 7949
                            p8005 = p7950; p8006 = p7951; p8007 = p7952; p8008 = p7953; p8009 = p7954; p8010 = p7955;
                        } else {
                            p8005 = asfloat(v7747.z) * p7950; p8006 = asfloat(v7747.x) * p7951; p8007 = asfloat(v7747.y) * p7952; p8008 = asfloat(v7752.z) * p7953; p8009 = asfloat(v7752.y) * p7954;
                            p8010 = asfloat(v7752.x) * p7955;
                        }
                        [branch] if ((v7747.w & 16u) == 0u) { // 8004
                            p8080 = p8005; p8081 = p8006; p8082 = p8007; p8083 = p8008; p8084 = p8009; p8085 = p8010;
                        } else {
                            uint4 v8014 = b129[112u];
                            uint4 v8019 = b129[113u];
                            p8080 = mad(asfloat(v8014.w), asfloat(v8014.z) - p8005, p8005); p8081 = mad(asfloat(v8014.w), asfloat(v8014.x) - p8006, p8006);
                            p8082 = mad(asfloat(v8014.w), asfloat(v8014.y) - p8007, p8007); p8083 = mad(asfloat(v8014.w), asfloat(v8019.z) - p8008, p8008);
                            p8084 = mad(asfloat(v8014.w), asfloat(v8019.y) - p8009, p8009); p8085 = mad(asfloat(v8014.w), asfloat(v8019.x) - p8010, p8010);
                        }
                        float v8098 = max(p8085, p8081);
                        float v8103 = max(p8084, p8082);
                        float v8108 = max(p8083, p8080);
                        uint v8117 = select(0.0 < p877, asuint(max(p843, 0.5 * v548)), asuint(p843));
                        [branch] if (5u < v6965) { // 8079
                            p8154 = 0xffffffffu;
                        } else {
                            float v8120 = 1.0 / v6971;
                            float v8134 = t2.Load<float>(1772u + v171);
                            float v8137 = (float)(int)asuint(v8134);
                            p8154 = (((((asuint(v8134) * v6965) + ((uint)(v8137 * mad(select(v6940 == 0.0, 0.0, v6940 * v8120), 0.5, 0.5)))) * asuint(v8134)) + ((uint)(v8137 * mad(select(v6944 == 0.0, 0.0, v6944 * v8120), 0.5, 0.5)))) * asuint(v8134)) + ((uint)(v8137 * mad(select(v6948 == 0.0, 0.0, v6948 * v8120), 0.5, 0.5)));
                        }
                        bool v8161 = 0xffffffffu != p8154;
                        uint v8167 = select(v8161, p8154 << 3u, 0xffffffffu);
                        [branch] if (select(v8161, v1984, true)) { // 8153
                            p8188 = 0u; p8189 = 0u; p8191 = 1u; p8192 = 0u;
                        } else {
                            float4 v8172 = t10[min(v8167, 0x7ffffffu)];
                            p8188 = 0xffffff00u & asuint(v8172.x); p8189 = 255u & asuint(v8172.x); p8191 = select(or(1u == (1u & (asuint(v8172.x) >> 7u)), v1983), 1u, 0u);
                            p8192 = select(0u != (0xffffff7fu & asuint(v8172.x)), 1u, 0u);
                        }
                        [branch] if (select(and(0.0 < v7760, 0u != p8191), v1984, true)) { // 8187
                            p8364 = 0.0; p8365 = 0.0; p8366 = 0.0;
                        } else {
                            float p8332, p8333, p8334;
                            uint v8205 = (v4.y >> 4u) & 12u;
                            float3 v8207 = r131.Load<float3>(288u + v8205);
                            float3 v8213 = r131.Load<float3>(316u + v8205);
                            float4 v8217 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v775))), 0.0);
                            float3 v8224 = r131.Load<float3>(328u + v8205);
                            float v8231 = r130.Load<float>(180u + ((v4.y >> 2u) & 12u));
                            float v8237 = -v8207.z;
                            float v8238 = mad(v8237, p536, mad(-v8207.x, p538, -(v8207.y * p537)));
                            float v8240 = sqrt(abs(v8238));
                            float4 v8258 = t8.SampleLevel(s2, float2(mad(select(0.0 > v8238, -v8240, v8240), 0.5, 0.5), 1.0), 0.0);
                            float v8277 = ((v8213.x * (v8231 * ((p7715 * asfloat(p7712)) * v7760))) * v8217.x) * mad(v8224.x + (-1.0), asfloat(v554), 1.0);
                            float v8278 = ((v8213.y * (v8231 * ((p7716 * asfloat(p7712)) * v7760))) * v8217.y) * mad(v8224.y + (-1.0), asfloat(v554), 1.0);
                            float v8280 = ((v8213.z * (v8231 * ((p7717 * asfloat(p7712)) * v7760))) * v8217.z) * mad(v8224.z + (-1.0), asfloat(v554), 1.0);
                            [branch] if (0.0 < v824) { // 8200
                                [branch] if (or(0.0 < v8280, or(0.0 < v8278, 0.0 < v8277))) { // 8284
                                    float v8292 = max(0.0001, v8237);
                                    float v8298 = 1.0 - min(v8292, 1.0);
                                    float v8299 = v8298 * v8298;
                                    float v8302 = max(0.0, (1.0 / v8292) * v824);
                                    float v8313 = mad((v8299 * v8299) * v8298, -0.98, 0.98);
                                    p8332 = select(v8277 == 0.0, 0.0, exp2(((-1.442695) * v8098) * v8302) * v8277) * v8313;
                                    p8333 = select(v8280 == 0.0, 0.0, exp2(((-1.442695) * v8108) * v8302) * v8280) * v8313;
                                    p8334 = select(v8278 == 0.0, 0.0, exp2(((-1.442695) * v8103) * v8302) * v8278) * v8313;
                                } else {
                                    p8332 = v8277; p8333 = v8280; p8334 = v8278;
                                }
                            } else {
                                p8332 = v8277; p8333 = v8280; p8334 = v8278;
                            }
                            bool v8347 = and(0.0 < p874, 16u == p875);
                            float v8352 = mad(select(v8347, 0.31830987 * p876, 0.31830987), v8258.x, select(v8347, 0.95492953 * p874, 0.0) * v8258.y);
                            p8364 = v8352 * p8333; p8365 = v8352 * p8334; p8366 = v8352 * p8332;
                        }
                        [branch] if (select(and(0.0 < asfloat(select(and((1u & (p747 >> 1u)) == 1u, 0u != p7037), asuint(v7736), 0u)), 0u != p8192), v1984, true)) { // 8363
                            p10797 = p8364; p10798 = p8365; p10799 = p8366;
                        } else {
                            uint p8430;
                            float p8431, p8432, p8433, p8473, p10774, p10775, p10776;
                            bool v8388 = 16u == p875;
                            bool v8390 = 0.0 < p874;
                            float v8393 = (-1.442695) * v8103;
                            bool v8397 = 8190u == v545;
                            float v8399 = 1.0 - asfloat(v554);
                            float v8404 = (5e-05f) * asfloat(v8117);
                            bool v8408 = 0u != p875;
                            float v8409 = 0.25 * asfloat(v8117);
                            bool v8413 = 0.0 < v824;
                            float v8414 = (-1.442695) * v8098;
                            float v8417 = (-1.442695) * v8108;
                            float v8421 = 0.95492953 * p874;
                            float v8426 = 0.31830987 * p876;
                            p10797 = p8364; p10798 = p8365; p10799 = p8366;
                            localLights(v4, float3(v766, v768, v762), float3(p538, p537, p536), v545, v554, v8117, v824, p874, p875, p876, float3(v8098, v8103, v8108), select(and((1u & (p747 >> 1u)) == 1u, 0u != p7037), v7736, 0.0), p8188, p8189, v8167, p10797, p10798, p10799);
                        }
                        float v10825 = p10799 + p6897;
                        float v10828 = p10798 + p6895;
                        float v10831 = p10797 + p6894;
                        [branch] if ((p747 & 2u) == 0u) { // 10796
                            p11432 = v10831; p11433 = v10828; p11434 = v10825;
                        } else {
                            float p11395, p11396, p11397;
                            float v10837 = r129.Load<float>(1804u + (v4.y & 12u));
                            [branch] if (select((1u & (asuint(v10837) >> 4u)) == 1u, v553, true)) { // 10834
                                p11395 = v10831; p11396 = v10828; p11397 = v10825;
                            } else {
                                uint v10868 = 15u + ((uint)(int)ceil(0.0625 * mad(-16.0, (float)(int)((uint)(int)((-0.0625) * asfloat(v194.x))), ((-8.0) + v766) - asfloat(v194.x))));
                                uint v10869 = 15u + ((uint)(int)ceil(0.0625 * mad(-16.0, (float)(int)((uint)(int)((-0.0625) * asfloat(v194.y))), ((-8.0) + v768) - asfloat(v194.y))));
                                uint v10870 = 1u + ((uint)(int)ceil(0.0625 * v775));
                                [branch] if ((int)0xffffffffu < (int)((v10869 | v10868) | v10870)) { // 10846
                                    [branch] if (and((int)15u > (int)v10870, and((int)30u > (int)v10869, (int)30u > (int)v10868))) { // 10875
                                        uint p11042, p11043;
                                        uint v10887 = (((v10869 * 30u) + v10868) + (900u * v10870)) * 20u;
                                        uint v10891 = min((v4.y >> 16u) & 12u, 0x7fffffc0u);
                                        uint v10892 = 0x7fffffc0u - v10891;
                                        float v10895 = t6.Load<float>(min(v10887 + 16u, v10892) + v10891);
                                        [branch] if (0u != asuint(v10895)) { // 10882
                                            uint v11033, v11034, p10902, p10903, p10904, p10905;
                                            float p10906;
                                            p10902 = 0u; p10903 = 0u; p10904 = 0xffffffffu; p10905 = 0u; p10906 = 0.0;
                                            [loop] while (true) { // 10901
                                                float v10912 = t6.Load<float>(min(v10887 + ((p10903 << 1u) & 0xfffffffcu), v10892) + v10891);
                                                uint v10918 = (asuint(v10912) >> ((p10903 << 4u) & 16u)) & 2047u;
                                                uint v10919 = v10918 * 92u;
                                                uint v10921 = (v4.y >> 18u) & 12u;
                                                float4 v10923 = t5.Load<float4>(v10919 + v10921);
                                                float3 v10929 = t5.Load<float3>((v10919 + 16u) + v10921);
                                                float4 v10936 = t5.Load<float4>((v10919 + 44u) + v10921);
                                                float4 v10941 = t5.Load<float4>((v10919 + 64u) + v10921);
                                                float v10949 = v10923.y - v768;
                                                float v10951 = v10923.x - v766;
                                                float v10953 = v10923.z - v762;
                                                float v10966 = mad(v10953, v10953, mad(v10951, v10951, v10949 * v10949));
                                                float v10969 = rsqrt(max(v10966, 1.1754944e-38f));
                                                float v10980 = abs(v10923.w);
                                                float v10988 = saturate((saturate(mad(-v10929.z, v10953 * v10969, mad(v10929.x, -(v10951 * v10969), -(v10929.y * (v10949 * v10969))))) - v10936.x) * v10936.z);
                                                float v10992 = select(v10966 == 0.0, 0.0, (1.0 / (v10980 * v10980)) * v10966);
                                                float v10994 = -v10988;
                                                float v10996 = v10988 * v10988;
                                                float v11003 = saturate(mad(-v10992, v10992, 1.0));
                                                float v11018 = saturate(mad(-v10941.z, v10953, mad(v10941.x, -v10951, -(v10941.y * v10949))) + v10941.w);
                                                uint v11023 = p10903 + 1u;
                                                float v11026 = (((v11003 * v11003) * v10988) * mad(v10996 * v10996, mad(v10994, v10988, mad(v10994, v10988, 3.0)), mad(v10988, v10994, v10988))) * select(or(or(0.0 < v10941.z, 0.0 > v10941.z), or(or(0.0 < v10941.y, 0.0 > v10941.y), or(0.0 < v10941.x, 0.0 > v10941.x))), v11018 * v11018, 1.0);
                                                float v11028 = v11026 * v10936.w;
                                                bool v11030 = v11028 > p10906;
                                                v11033 = select(v11030, asuint(v11026), p10905);
                                                v11034 = select(v11030, v10918, p10904);
                                                [branch] if (v11023 == asuint(v10895)) { // 10901
                                                    break;
                                                } else {
                                                    uint v11037 = p10902 + 1u;
                                                    [branch] if (v11037 < 4096u) { // 11036
                                                        p10902 = v11037; p10903 = v11023; p10904 = v11034; p10905 = v11033; p10906 = max(v11028, p10906);
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p11042 = v11034; p11043 = v11033;
                                        } else {
                                            p11042 = 0xffffffffu; p11043 = 0u;
                                        }
                                        [branch] if (0xffffffffu != p11042) { // 11041
                                            float p11361, p11362, p11363;
                                            uint v11067 = p11042 * 92u;
                                            uint v11071 = min((v4.y >> 18u) & 12u, 0x7fffffc0u);
                                            uint v11072 = 0x7fffffc0u - v11071;
                                            float2 v11075 = t5.Load<float2>(min(v11067 + 84u, v11072) + v11071);
                                            [branch] if (or(0.0 < asfloat(p11043), 0.0 > asfloat(p11043))) { // 11066
                                                float p11258, p11259, p11260, p11315, p11316, p11319;
                                                float3 v11088 = t5.Load<float3>(min(v11067, v11072) + v11071);
                                                float v11095 = t5.Load<float>(min(v11067 + 28u, v11072) + v11071);
                                                float v11101 = t5.Load<float>(min(v11067 + 56u, v11072) + v11071);
                                                float v11107 = t5.Load<float>(min(v11067 + 80u, v11072) + v11071);
                                                float v11110 = v11088.y - v768;
                                                float v11111 = v11088.x - v766;
                                                float v11112 = v11088.z - v762;
                                                float v11116 = max(1e-05f, min(5.0, asfloat(v8117)));
                                                float v11118 = v11116 * v11116;
                                                float v11120 = mad(v11112, v11112, mad(v11111, v11111, v11110 * v11110));
                                                float v11123 = rsqrt(max(v11120, 1.1754944e-38f));
                                                float v11126 = v11123 * v11110;
                                                float v11127 = v11123 * v11111;
                                                float v11129 = v11123 * v11112;
                                                float v11135 = select(v11118 == 0.0, 0.0, v11118 * (1.0 / mad(v11116, v11116, v11120 + asfloat(v8117))));
                                                float v11136 = mad(p536, v11129, mad(p538, v11127, p537 * v11126));
                                                float v11140 = sqrt(abs(v11136));
                                                float4 v11151 = t8.SampleLevel(s2, float2(mad(select(0.0 > v11136, -v11140, v11140), 0.5, 0.5), sqrt(saturate(mad(rsqrt(v11135), 0.01010101, -0.01010101)))), 0.0);
                                                float v11160 = 0.003921569 * ((float)((asuint(v11107) >> 8u) & 255u));
                                                float v11167 = select(asfloat(p11043) == 0.0, 0.0, (1.0 / v11118) * asfloat(p11043)) * v11135;
                                                float v11169 = v11101 * v7736;
                                                float v11170 = 0.003921569 * ((float)((asuint(v11107) >> 16u) & 255u));
                                                float v11172 = 0.003921569 * ((float)(asuint(v11107) & 255u));
                                                uint v11176 = asuint(v11095) & 255u;
                                                [branch] if (v11176 != 255u) { // 11085
                                                    float3 v11184 = t5.Load<float3>(min(v11067 + 16u, v11072) + v11071);
                                                    float3 v11194 = t5.Load<float3>(min(v11067 + 32u, v11072) + v11071);
                                                    float v11203 = t5.Load<float>(min(v11067 + 44u, v11072) + v11071);
                                                    float v11209 = t5.Load<float>(min(v11067 + 48u, v11072) + v11071);
                                                    float v11233 = v11203 * mad(v11194.z, v11129, mad(v11194.x, v11127, v11194.y * v11126));
                                                    float v11234 = mad(mad(v11194.y, v11184.x, -(v11194.x * v11184.y)), v11129, mad(mad(v11194.z, v11184.y, -(v11194.y * v11184.z)), v11127, mad(v11194.x, v11184.z, -(v11194.z * v11184.x)) * v11126)) * v11203;
                                                    float v11236 = 1.0 / (mad(v11184.z, v11129, mad(v11184.x, v11127, v11184.y * v11126)) * v11209);
                                                    float4 v11245 = t46.SampleLevel(s2, float3(mad(select(v11234 == 0.0, 0.0, v11234 * v11236), 0.5, 0.5), mad(select(v11233 == 0.0, 0.0, v11233 * v11236), -0.5, 0.5), (float)v11176), 0.0);
                                                    p11258 = v11245.z * v11170; p11259 = v11245.y * v11160; p11260 = v11245.x * v11172;
                                                } else {
                                                    p11258 = v11170; p11259 = v11160; p11260 = v11172;
                                                }
                                                [branch] if (0u != (asuint(v11075.x) | asuint(v11075.y))) { // 11257
                                                    uint v11277 = QuadReadLaneAt(asuint(v11075.x), 0u);
                                                    uint v11278 = QuadReadLaneAt(asuint(v11075.x), 1u);
                                                    uint v11279 = QuadReadLaneAt(asuint(v11075.x), 2u);
                                                    uint v11280 = QuadReadLaneAt(asuint(v11075.y), 0u);
                                                    uint v11281 = QuadReadLaneAt(asuint(v11075.y), 1u);
                                                    uint v11282 = QuadReadLaneAt(asuint(v11075.y), 2u);
                                                    float v11289 = asfloat(v11278) - asfloat(v11277);
                                                    float v11290 = asfloat(v11279) - asfloat(v11277);
                                                    float v11291 = asfloat(v11281) - asfloat(v11280);
                                                    float v11292 = asfloat(v11282) - asfloat(v11280);
                                                    float4 v11293 = t42.SampleGrad(s6, float2(v11075.x, v11075.y), float2(v11289, v11291), float2(v11290, v11292));
                                                    float4 v11299 = t37.SampleGrad(s6, float2(v11075.x, v11075.y), float2(v11289, v11291), float2(v11290, v11292));
                                                    p11315 = (v11293.z * p11258) * v11299.x; p11316 = (v11293.y * p11259) * v11299.x; p11319 = (v11293.x * p11260) * v11299.x;
                                                } else {
                                                    p11315 = p11258; p11316 = p11259; p11319 = p11260;
                                                }
                                                bool v11331 = and(0.0 < p874, 16u == p875);
                                                float v11335 = mad(select(v11331, 0.31830987 * p876, 0.31830987), v11167 * v11151.x, select(v11331, 0.95492953 * p874, 0.0) * (v11167 * v11151.y));
                                                p11361 = (p11315 * v11169) * v11335; p11362 = (p11316 * v11169) * v11335; p11363 = (p11319 * v11169) * v11335;
                                            } else {
                                                p11361 = 0.0; p11362 = 0.0; p11363 = 0.0;
                                            }
                                            p11395 = p11361 + v10831; p11396 = p11362 + v10828; p11397 = p11363 + v10825;
                                        } else {
                                            p11395 = v10831; p11396 = v10828; p11397 = v10825;
                                        }
                                    } else {
                                        p11395 = v10831; p11396 = v10828; p11397 = v10825;
                                    }
                                } else {
                                    p11395 = v10831; p11396 = v10828; p11397 = v10825;
                                }
                            }
                            p11432 = p11395; p11433 = p11396; p11434 = p11397;
                        }
                    }
                    float v11471 = sqrt(mad(v762, v762, mad(v766, v766, v768 * v768)));
                    float4 v11473 = t2.Load<float4>(1896u + v171);
                    float v11479 = t2.Load<float>(1864u + v171);
                    float3 v11482 = t2.Load<float3>(2016u + v171);
                    float v11491 = saturate(mad(v11471, v11473.z, v11473.w)) * saturate(mad(v11471, v11473.x, v11473.y));
                    float v11498 = select(or(v11491 == 0.0, asfloat(v554) == 0.0), 0.0, v11491 * asfloat(v554));
                    float v11501 = mad(v11482.x, v11498, p11434);
                    float v11504 = mad(v11482.y, v11498, p11433);
                    float v11507 = mad(v11482.z, v11498, p11432);
                    [branch] if (select(and(v11479 > 0.0, 0u == v545), v1984, true)) { // 11423
                        p11635 = v11507; p11636 = v11504; p11637 = v11501;
                    } else {
                        float p11600;
                        float v11513 = v11479 * v11491;
                        float v11515 = saturate(p536);
                        uint4 v11516 = b129[139u];
                        uint4 v11521 = b129[141u];
                        float4 v11532 = t40.SampleLevel(s0, float2(mad(asfloat(v11516.z), v780, asfloat(v11516.x)), mad(asfloat(v11516.w), v790, asfloat(v11516.y))), 0.0);
                        float v11540 = t2.Load<float>(1868u + v171);
                        float2 v11543 = t2.Load<float2>(1888u + v171);
                        float3 v11548 = r129.Load<float3>(1276u + (v4.y & 12u));
                        uint4 v11554 = b129[180u];
                        float v11567 = select(v11515 == 0.0, 0.0, v11515 * exp2(select(v11540 == 0.0, 0.0, v11540 * log2(saturate(mad(v775, v11543.x, v11543.y))))));
                        [branch] if (asfloat(v11521.z) == (-1.0)) { // 11512
                            p11600 = 1.0;
                        } else {
                            float v11578 = v790 - asfloat(v11521.y);
                            float v11580 = v780 - asfloat(v11521.x);
                            float v11588 = mad(asfloat(v11521.z), sqrt(mad(v11580, v11580, v11578 * v11578)), -asfloat(v11521.w));
                            float v11592 = saturate(select(v11588 == 0.0, 0.0, v11588 * (1.0 / (1.0 - asfloat(v11521.w)))));
                            p11600 = mad(v11592 * v11592, mad(-2.0, v11592, 3.0), 0.0001);
                        }
                        p11635 = mad((v11548.z * (mad(v11532.z, v11513, asfloat(v11554.w)) * p6896)) * v11567, p11600, v11507);
                        p11636 = mad((v11548.y * (mad(v11532.y, v11513, asfloat(v11554.z)) * p6898)) * v11567, p11600, v11504);
                        p11637 = mad((v11548.x * (mad(v11532.x, v11513, asfloat(v11554.y)) * p6899)) * v11567, p11600, v11501);
                    }
                    float v11640 = mad(p11637, p534, p6893);
                    float v11644 = mad(p11636, p533, p6892);
                    float v11648 = mad(p11635, p532, p6891);
                    [branch] if ((p747 & 0x400020u) == 0u) { // 11625
                        p17184 = v11648; p17185 = v11644; p17186 = v11640;
                    } else {
                        float p15153, p15154, p15155, p15156, p15157, p15158, p17094, p17095, p17096, p17097, p17098, p17099;
                        bool v11656 = 0.0 < v425;
                        float v11659 = p632 - v635;
                        bool v11662 = 0.0 < v824;
                        float v11663 = v252 - asfloat(v194.x);
                        float v11665 = v254 - asfloat(v194.y);
                        float v11677 = max(0.0001, select(v11659 == 0.0, 0.0, v11659 * select(or(v11656, 0.0 > v425), 1.0 / v425, 0.0)));
                        [branch] if ((p747 & 32u) == 0u) { // 11653
                            p15153 = 0.0; p15154 = 1.0; p15155 = 1.0; p15156 = 1.0; p15157 = 0.0; p15158 = 0.0;
                        } else {
                            float p14840, p14842, p14843, p14846, p14847, p14848, p15108, p15110, p15111, p15114, p15115, p15116;
                            float v11688 = sqrt(mad(v256, v256, mad(v252, v252, v254 * v254)));
                            uint4 v11690 = b129[183u];
                            float v11703 = saturate(mad(v11688, asfloat(v11690.z), asfloat(v11690.w))) * saturate(mad(v548, asfloat(v11690.x), asfloat(v11690.y)));
                            bool v11711 = or(0.0 == v11703, and(v11662, v3447));
                            [branch] if (v11711) { // 11682
                                p14840 = 1.0; p14842 = 0.0; p14843 = 1.0; p14846 = 0.0; p14847 = 1.0; p14848 = 0.0;
                            } else {
                                float p11739, p11740, p11741, p11742, p11843, p11844, p14796, p14798, p14799, p14802, p14803, p14804;
                                [branch] if (select(v3447, false, true)) { // 11719
                                    p11739 = asfloat(select(v11662, asuint(v11677), asuint(v548))); p11740 = v256; p11741 = v252; p11742 = v254;
                                } else {
                                    p11739 = v548; p11740 = mad(v11677, v425, v256); p11741 = mad(v11677, v413, v252); p11742 = mad(v11677, v415, v254);
                                }
                                float v11750 = mad(v425, v425, mad(v413, v413, v415 * v415));
                                float v11753 = 4.0 * v11750;
                                float2 v11759 = t2.Load<float2>(600u + v171);
                                uint4 v11762 = b129[62u];
                                uint4 v11766 = b129[145u];
                                float v11769 = v11665 - v11759.y;
                                float v11770 = v11663 - v11759.x;
                                float v11773 = asfloat(v11766.z) + v635;
                                float v11776 = asfloat(v11762.x) + asfloat(v11766.z);
                                float v11783 = mad(v11773, v11773, mad(v11770, v11770, v11769 * v11769));
                                float v11785 = mad(v11773, v425, mad(v11770, v413, v11769 * v415)) * 2.0;
                                float v11792 = mad(v11785, v11785, -(v11753 * mad(-v11776, v11776, v11783)));
                                float v11798 = saturate(((sqrt(v11783) - asfloat(v11766.z)) - asfloat(v11762.x)) * asfloat(v11762.z));
                                bool v11800 = select(0.0 == v11750, false, true);
                                bool v11801 = select(0.0 > v11792, false, v11800);
                                float v11802 = sqrt(v11792);
                                float v11806 = 1.0 / (v11750 + v11750);
                                float v11810 = (-v11785) - v11802;
                                float v11811 = v11802 - v11785;
                                bool v11814 = v11806 == 0.0;
                                float v11817 = select(v11801, select(or(v11810 == 0.0, v11814), 0.0, v11810 * v11806), -1.0);
                                float v11822 = select(v11801, select(or(v11811 == 0.0, v11814), 0.0, v11811 * v11806), -1.0);
                                bool v11824 = 0.0 < v11798;
                                [branch] if (0.0 >= v11798) { // 11738
                                    p11843 = max(v11817, v11822); p11844 = asfloat(v11766.w) + asfloat(v11766.w);
                                } else {
                                    float v11827 = min(v11817, v11822);
                                    p11843 = 0.0; p11844 = select(0.0 > v11827, asfloat(v11766.w) + asfloat(v11766.w), v11827);
                                }
                                float v11856 = min(asfloat(select(v11824, asuint(p11739), asuint(p11843))), p11739);
                                [branch] if (select(asfloat(select(v11824, asuint(min(p11844, p11739)), 0u)) < v11856, v11711, true)) { // 11842
                                    p14796 = 1.0; p14798 = 0.0; p14799 = 1.0; p14802 = 0.0; p14803 = 1.0; p14804 = 0.0;
                                } else {
                                    float p12008, p12291, p12292, p12293, p12294, p12295, p12296, p12298, p12422, p13018, p13019, p13020, p13021, p13022, p13023, p13024;
                                    float p13025, p13026, p13027, p13028, p13029, p13030, p13363, p13364, p13365, p14730, p14732, p14733, p14734, p14736, p14737;
                                    uint p12009, p12297;
                                    float v11876 = p11742 - asfloat(v194.y);
                                    float v11880 = p11741 - asfloat(v194.x);
                                    float v11883 = p11740 - asfloat(v194.z);
                                    float v11887 = asfloat(v11762.y) + asfloat(v11766.z);
                                    float v11888 = v11876 - v11759.y;
                                    float v11890 = v11880 - v11759.x;
                                    float v11892 = asfloat(v11766.z) + v11883;
                                    float v11900 = mad(v11892, v425, mad(v11890, v413, v11888 * v415)) * 2.0;
                                    float v11905 = mad(v11900, v11900, -(v11753 * mad(-v11887, v11887, mad(v11892, v11892, mad(v11890, v11890, v11888 * v11888)))));
                                    bool v11909 = select(0.0 > v11905, false, v11800);
                                    float v11910 = sqrt(v11905);
                                    float v11915 = (-v11900) - v11910;
                                    float v11916 = v11910 - v11900;
                                    bool v11919 = v11806 == 0.0;
                                    float v11922 = select(v11909, select(or(v11915 == 0.0, v11919), 0.0, v11915 * v11806), -1.0);
                                    float v11927 = select(v11909, select(or(v11916 == 0.0, v11919), 0.0, v11916 * v11806), -1.0);
                                    uint4 v11928 = b131[2u];
                                    float v11935 = mad(0.001, v11876, -asfloat(v11928.z));
                                    float v11941 = mad(0.001, v11880, -asfloat(v11928.y));
                                    float v11946 = asfloat(v11928.x) + mad(0.001, v11883, -asfloat(v11928.w));
                                    float v11950 = mad(v11946, v425, mad(v11941, v413, v11935 * v415)) * 2.0;
                                    float v11956 = mad(v11950, v11950, -(v11753 * mad(-asfloat(v11928.x), asfloat(v11928.x), mad(v11946, v11946, mad(v11941, v11941, v11935 * v11935)))));
                                    bool v11959 = select(0.0 > v11956, false, v11800);
                                    float v11960 = sqrt(v11956);
                                    float v11964 = (-v11950) - v11960;
                                    float v11966 = v11960 - v11950;
                                    bool v11969 = v11806 == 0.0;
                                    float v11978 = 1000.0 * select(v11959, select(or(v11964 == 0.0, v11969), 0.0, v11964 * v11806), -1.0);
                                    float v11981 = 1000.0 * select(v11959, select(or(v11966 == 0.0, v11969), 0.0, v11966 * v11806), -1.0);
                                    bool v11985 = and(0.0 < v11981, 0.0 < v11978);
                                    [branch] if (select(v11985, v11711, true)) { // 11873
                                        p12008 = v11981;
                                    } else {
                                        float v11991 = r132.Load<float>(56u + ((v4.y >> 6u) & 12u));
                                        bool v11993 = v11991 < v11856;
                                        p12008 = select(v11993, min(min(v11856, v11978), v11981), v11981);
                                        p12009 = select(select(v11993, false, select(v11662, select(v890, v553, true), select(v890, v553, true))), 1u, 0u);
                                    }
                                    bool v12012 = 0u != select(select(v11985, false, true), 1u, p12009);
                                    uint4 v12021 = b129[128u];
                                    uint4 v12023 = b131[11u];
                                    uint4 v12027 = b131[12u];
                                    uint4 v12029 = b131[14u];
                                    float v12034 = min(asfloat(v12021.z), select(v12012, select(select(0.0 < v11922, v12012, 0.0 < v11927), min(v11856, max(v11922, v11927)), 0.0), p12008));
                                    float v12036 = v12034 - asfloat(select(v11824, asuint(min(p11844, p11739)), 0u));
                                    float v12044 = min(max(1e-06f, v12036 * (1.0 / max(1.0, round(0.005 * v12036)))), max(0.01, v12036));
                                    float v12046 = min(mad(0.5, v12044, asfloat(select(v11824, asuint(min(p11844, p11739)), 0u))), v12034);
                                    float v12047 = mad(v12046, v415, v11876);
                                    float v12049 = mad(v12046, v413, v11880);
                                    float v12052 = mad(v12046, v425, v11883);
                                    float v12055 = v12047 - v11759.y;
                                    float v12056 = v12049 - v11759.x;
                                    float v12057 = asfloat(v11766.z) + v12052;
                                    float v12063 = saturate(asfloat(v12029.x) * asfloat(select(v11824, asuint(min(p11844, p11739)), 0u)));
                                    float v12066 = sqrt(mad(v12057, v12057, mad(v12056, v12056, v12055 * v12055)));
                                    float v12070 = asfloat(v12023.w) * (asfloat(v12023.z) - v12063);
                                    float v12074 = rsqrt(v11750);
                                    uint4 v12075 = b129[73u];
                                    float v12094 = min(max(mad(asfloat(v12075.z), select(v425 == 0.0, 0.0, v12074 * v425), mad(asfloat(v12075.x), select(v413 == 0.0, 0.0, v12074 * v413), asfloat(v12075.y) * select(v761, 0.0, v12074 * v415))), -1.0), 1.0);
                                    float v12098 = v12066 - asfloat(v11766.z);
                                    float v12106 = select(asfloat(v12023.z) == 0.0, 0.0, asfloat(v12023.z) * v12063);
                                    float v12117 = 1.0 - asfloat(v12023.z);
                                    float v12135 = exp2(log2(saturate(0.00025 * v12098)) * 0.5);
                                    float4 v12138 = t16.SampleLevel(s2, float2(v12135, 0.375), 0.0);
                                    float4 v12143 = t16.SampleLevel(s2, float2(v12135, 0.125), 0.0);
                                    float4 v12152 = t16.SampleLevel(s2, float2(v12135, 0.625), 0.0);
                                    float v12163 = asfloat(v12023.y) + (-1.0);
                                    uint4 v12166 = b129[72u];
                                    float v12172 = asfloat(v12027.y) - asfloat(v12027.x);
                                    uint v12176 = v4.y & 12u;
                                    float v12178 = r129.Load<float>(1756u + v12176);
                                    float v12180 = mad(v12172, saturate(mad(v12066, asfloat(v12029.y), asfloat(v12029.z))), asfloat(v12027.x)) * mad(v12163, saturate(select(select(asfloat(v12023.z) > v12063, false, true), mad(((-1.0) + v12063) * v12117, 1.0 / ((1.000001 - v12063) - v12070), 1.0), select(v12106 == 0.0, 0.0, v12106 * (1.0 / (v12070 + v12063))))), 1.0);
                                    float v12182 = v12138.z * v12180;
                                    float v12186 = v12138.y * v12180;
                                    float v12190 = v12138.x * v12180;
                                    float v12198 = v12152.z * v12180;
                                    float v12201 = max(max(v12190, v12186), v12182);
                                    float v12204 = v12152.y * v12180;
                                    float v12207 = v12152.x * v12180;
                                    [branch] if (select(v12178 > v12052, v11711, true)) { // 12096
                                        p12291 = v12207; p12292 = v12198; p12293 = v12204; p12294 = 0.0; p12295 = 0.0; p12296 = 0.0; p12297 = 0x3f800000u; p12298 = 0.0;
                                    } else {
                                        uint4 v12222 = b129[33u];
                                        uint4 v12225 = b129[34u];
                                        float4 v12236 = t22.SampleLevel(s0, float2(mad(asfloat(v12222.x), v12049, asfloat(v12225.x)), mad(-asfloat(v12222.y), v12047, 1.0 - asfloat(v12225.y))), 0.0);
                                        uint4 v12240 = b129[167u];
                                        uint4 v12242 = b129[179u];
                                        float v12247 = v12236.x - v12052;
                                        float v12255 = saturate(select(v12247 == 0.0, 0.0, v12247 * (1.0 / ((1e-07f) + asfloat(v12240.w))))) * v12236.z;
                                        uint v12258 = select(v12052 < (v12236.y - asfloat(v12242.x)), 0u, 0x3f800000u);
                                        [branch] if (0.0 < v12255) { // 12221
                                            uint4 v12262 = b129[51u];
                                            uint4 v12266 = b129[57u];
                                            float v12271 = asfloat(v12262.z) * v12255;
                                            float v12274 = asfloat(v12262.y) * v12255;
                                            float v12277 = asfloat(v12262.x) * v12255;
                                            p12291 = mad(asfloat(v12266.x), v12255, v12207); p12292 = mad(asfloat(v12266.z), v12255, v12198); p12293 = mad(asfloat(v12266.y), v12255, v12204); p12294 = v12277;
                                            p12295 = v12274; p12296 = v12271; p12297 = v12258; p12298 = max(max(v12277, v12274), v12271);
                                        } else {
                                            p12291 = v12207; p12292 = v12198; p12293 = v12204; p12294 = 0.0; p12295 = 0.0; p12296 = 0.0; p12297 = v12258; p12298 = 0.0;
                                        }
                                    }
                                    float v12300 = 1.0 / asfloat(v11762.x);
                                    uint4 v12302 = b129[50u];
                                    uint4 v12306 = b129[132u];
                                    uint4 v12309 = b129[63u];
                                    uint4 v12311 = b129[66u];
                                    uint4 v12315 = b129[67u];
                                    float v12328 = saturate(((-(v12098 - asfloat(v12315.x))) * asfloat(v12315.y)) + 1.0);
                                    uint4 v12331 = b129[56u];
                                    float v12339 = saturate(((-(v12098 - asfloat(v12311.x))) * asfloat(v12311.y)) + 1.0);
                                    float v12347 = mad(asfloat(v12315.z), (v12328 * v12328) * v12328, asfloat(v12311.z) * ((v12339 * v12339) * v12339));
                                    float v12373 = -v12098;
                                    float v12378 = saturate(select(v12373 == 0.0, 0.0, v12373 * v12300) + 1.0);
                                    float4 v12385 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v12306.z), v12378, v12049), asfloat(v12309.x), 0.5), mad(mad(asfloat(v12306.w), v12378, v12047), asfloat(v12309.x), 0.5)), 0.0);
                                    [branch] if (select(or(0.0 < v12385.x, 0.0 > v12385.x), v11711, true)) { // 12389
                                        p12422 = 0.0;
                                    } else {
                                        uint4 v12400 = b129[131u];
                                        uint4 v12402 = b129[169u];
                                        float v12407 = saturate((v12098 - asfloat(v11762.x)) * asfloat(v11762.z)) - ((-0.05) + asfloat(v12400.w));
                                        p12422 = asfloat(v12402.w) * (saturate(select((-v12407) == 0.0, 0.0, (-20.0) * v12407) + 1.0) * v12385.x);
                                    }
                                    float v12423 = asfloat(v194.y) + v12047;
                                    float v12426 = asfloat(v194.x) + v12049;
                                    float v12429 = asfloat(v194.z) + v12052;
                                    uint4 v12434 = b128[1442u];
                                    uint4 v12437 = b129[52u];
                                    uint4 v12441 = b129[58u];
                                    float v12457 = 1.0 / (asfloat(v12434.y) * 0.5);
                                    float v12459 = mad(asfloat(v12437.x), p12422, mad(asfloat(v12302.x), v12347, p12294));
                                    float v12461 = mad(asfloat(v12437.y), p12422, mad(asfloat(v12302.y), v12347, p12295));
                                    float v12467 = mad(asfloat(v12437.z), p12422, mad(asfloat(v12302.z), v12347, p12296));
                                    float v12470 = mad(asfloat(v12441.x), p12422, mad(asfloat(v12331.x), v12347, p12291));
                                    float v12473 = mad(asfloat(v12441.y), p12422, mad(asfloat(v12331.y), v12347, p12293));
                                    float v12475 = (max(max(asfloat(v12302.x) * v12347, asfloat(v12302.y) * v12347), asfloat(v12302.z) * v12347) + p12298) + max(max(asfloat(v12437.x) * p12422, asfloat(v12437.y) * p12422), asfloat(v12437.z) * p12422);
                                    float v12485 = v12475 + v12201;
                                    float v12493 = saturate(mad(select(v12426 == 0.0, 0.0, v12426 * v12457), 0.5, 0.5));
                                    float v12497 = saturate(mad(select(v12423 == 0.0, 0.0, v12423 * v12457), 0.5, 0.5));
                                    float v12501 = saturate(mad(select(v12429 == 0.0, 0.0, v12429 * v12457), 0.5, 0.5));
                                    float v12505 = mad(asfloat(v12441.z), p12422, mad(asfloat(v12331.z), v12347, p12292));
                                    [branch] if (select(and(0.0 < v12501, and(0.0 < v12497, 0.0 < v12493)), v11711, true)) { // 12419
                                        p13018 = v12470; p13019 = v12505; p13020 = v12473; p13021 = v12459; p13022 = v12461; p13023 = v12467; p13024 = v12182; p13025 = v12186; p13026 = v12190;
                                        p13027 = mad(asfloat(v12166.y), v12475, asfloat(v12166.x) * v12201); p13028 = 0.0; p13029 = v12485; p13030 = v12485;
                                    } else {
                                        [branch] if (select(and(1.0 > v12501, and(1.0 > v12497, 1.0 > v12493)), v11711, true)) { // 12521
                                            p13018 = v12470; p13019 = v12505; p13020 = v12473; p13021 = v12459; p13022 = v12461; p13023 = v12467; p13024 = v12182; p13025 = v12186; p13026 = v12190;
                                            p13027 = mad(asfloat(v12166.y), v12475, asfloat(v12166.x) * v12201); p13028 = 0.0; p13029 = v12485; p13030 = v12485;
                                        } else {
                                            uint p12568;
                                            float p12569, p12570, p12571, p12572, p12573, p12574, p12575, p12576, p12577, p12578, p12579, p12580, p12581, p12987, p12988, p12989;
                                            float p12990, p12991, p12992, p12993, p12994, p12995, p12996, p12997, p12998, p12999;
                                            float v12548 = asfloat(v12434.x) + (-1.0);
                                            uint v12559 = (uint)min(v12548, (float)((uint)(asfloat(v12434.x) * v12493)));
                                            uint v12561 = (uint)min(v12548, (float)((uint)(asfloat(v12434.x) * v12497)));
                                            uint v12563 = (uint)(min(v12548, (float)((uint)(asfloat(v12434.x) * v12501))) * 2.0);
                                            p12568 = 0u; p12569 = v12470; p12570 = v12505; p12571 = v12473; p12572 = v12459; p12573 = v12461; p12574 = v12467; p12575 = v12182; p12576 = v12186; p12577 = v12190;
                                            p12578 = mad(asfloat(v12166.y), v12475, asfloat(v12166.x) * v12201); p12579 = 0.0; p12580 = v12485; p12581 = v12485;
                                            [loop] while (true) { // 12567
                                                uint4 v12596 = t9.Load(uint4(v12559, v12561, p12568 + v12563, 0u));
                                                [branch] if (v12596.x == 0u) { // 12567
                                                    p12987 = p12569; p12988 = p12570; p12989 = p12571; p12990 = p12572; p12991 = p12573; p12992 = p12574; p12993 = p12575; p12994 = p12576; p12995 = p12577; p12996 = p12578;
                                                    p12997 = p12579; p12998 = p12580; p12999 = p12581;
                                                } else {
                                                    uint4 v12684;
                                                    float v12837, v12959, v12965, v12968, v12971, p12611, p12612, p12613, p12614, p12615, p12616, p12617, p12618, p12619, p12620, p12621;
                                                    float p12622, p12623, p12933, p12934, p12935, p12936, p12937, p12938, p12939, p12940, p12941, p12942, p12943, p12944;
                                                    uint p12610, p12624, p12813, p12814, p12815;
                                                    uint v12608 = p12568 << 5u;
                                                    p12610 = 0u; p12611 = p12569; p12612 = p12570; p12613 = p12571; p12614 = p12572; p12615 = p12573; p12616 = p12574; p12617 = p12575; p12618 = p12576; p12619 = p12577;
                                                    p12620 = p12578; p12621 = p12579; p12622 = p12580; p12623 = p12581; p12624 = v12596.x;
                                                    [loop] while (true) { // 12609
                                                        uint v12653 = firstbitlow(p12624);
                                                        uint v12654 = v12653 + v12608;
                                                        uint v12656 = v12654 * 9u;
                                                        float4 v12660 = t7[min((v12654 << 1u) | 1u, 0x7ffffffu)];
                                                        uint v12670 = v12656 + 1443u;
                                                        uint v12671 = v12670 << 4u;
                                                        uint v12672 = v12656 + 1448u;
                                                        uint v12673 = v12672 << 4u;
                                                        uint4 v12675 = b128[v12670 & 0xfffffffu];
                                                        uint4 v12679 = b128[(v12671 + 4u) >> 4u];
                                                        v12684 = b128[(v12671 + 16u) >> 4u];
                                                        uint4 v12688 = b128[(v12673 + 4u) >> 4u];
                                                        uint4 v12693 = b128[(v12673 + 16u) >> 4u];
                                                        uint4 v12698 = b128[(v12673 + 32u) >> 4u];
                                                        uint4 v12703 = b128[(v12673 + 48u) >> 4u];
                                                        float v12707 = v12426 - asfloat(v12675.x);
                                                        float v12710 = v12423 - asfloat(v12679.y);
                                                        float v12712 = v12429 - asfloat(v12679.z);
                                                        float v12733 = mad(asfloat(v12698.z), v12712, mad(asfloat(v12693.z), v12710, asfloat(v12688.z) * v12707));
                                                        float v12735 = mad(asfloat(v12698.y), v12712, mad(asfloat(v12693.y), v12710, asfloat(v12688.y) * v12707));
                                                        uint v12736 = 1u << (v12653 & 31u);
                                                        float v12742 = mad(-asfloat(v12703.z), v12735, mad(asfloat(v12703.y), v12733, 1.0));
                                                        float v12753 = sqrt(mad(4.0 * v12735, asfloat(select(or(asfloat(v12703.z) < 0.0, asfloat(v12703.z) > 0.0), v12703.z, 0x38d1b717u)), v12742 * v12742)) - v12742;
                                                        float v12756 = select(v12753 == 0.0, 0.0, v12753 * (1.0 / (asfloat(select(or(asfloat(v12703.z) < 0.0, asfloat(v12703.z) > 0.0), v12703.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v12703.z) < 0.0, asfloat(v12703.z) > 0.0), v12703.z, 0x38d1b717u)))));
                                                        float v12761 = select(v12733 == 0.0, 0.0, v12733 * (1.0 / mad(v12756, asfloat(v12703.z), 1.0)));
                                                        uint4 v12765 = b128[v12672 & 0xfffffffu];
                                                        float v12776 = mad(asfloat(v12698.x), v12712, mad(asfloat(v12693.x), v12710, asfloat(v12765.x) * v12707));
                                                        float v12784 = select(v12776 == 0.0, 0.0, v12776 * (1.0 / mad(asfloat(v12703.x), v12761, mad(v12756, asfloat(v12703.w), 1.0))));
                                                        [branch] if (((v12684.w >> 2u) & 1u) != 1u) { // 12786
                                                            uint v12808 = select(1.0 > sqrt(mad(v12784, v12784, mad(v12761, v12761, v12756 * v12756))), 0x3f800000u, 0u);
                                                            p12813 = v12808; p12814 = v12808; p12815 = v12808;
                                                        } else {
                                                            p12813 = select(abs(v12761) < 1.0, 0x3f800000u, 0u); p12814 = select(abs(v12756) < 1.0, 0x3f800000u, 0u); p12815 = select(abs(v12784) < 1.0, 0x3f800000u, 0u);
                                                        }
                                                        uint4 v12826 = b128[(((v12656 + 1447u) << 4u) | 12u) >> 4u];
                                                        v12837 = (((0.003921569 * asfloat(p12815)) * asfloat(p12814)) * asfloat(p12813)) * ((float)(v12826.w & 255u));
                                                        bool v12845 = v12837 == 0.0;
                                                        float v12848 = select(or(v12845, v12660.x == 0.0), 0.0, v12837 * v12660.x);
                                                        float v12855 = select(or(v12845, v12660.y == 0.0), 0.0, v12837 * v12660.y);
                                                        float v12862 = select(or(v12845, v12660.z == 0.0), 0.0, v12837 * v12660.z);
                                                        [branch] if ((v12684.w & 3u) == 0u) { // 12812
                                                            p12933 = p12614; p12934 = p12615; p12935 = p12616; p12936 = p12617; p12937 = p12618; p12938 = p12619; p12939 = v12848; p12940 = v12855; p12941 = v12862; p12942 = 0.0;
                                                            p12943 = 0.0; p12944 = 0.0;
                                                        } else {
                                                            float v12866 = 1.0 - v12837;
                                                            float v12867 = v12848 - p12611;
                                                            float v12868 = v12855 - p12613;
                                                            float v12869 = v12862 - p12612;
                                                            float v12871 = 0.0 - p12623;
                                                            float v12873 = 0.0 - p12620;
                                                            float v12886 = 0.0 - p12622;
                                                            float v12887 = -v12837;
                                                            p12933 = mad(v12887, p12614, p12614); p12934 = mad(v12887, p12615, p12615); p12935 = mad(v12887, p12616, p12616); p12936 = v12866 * p12617; p12937 = v12866 * p12618;
                                                            p12938 = v12866 * p12619; p12939 = select(or(v12867 == 0.0, v12845), 0.0, v12867 * v12837); p12940 = select(or(v12868 == 0.0, v12845), 0.0, v12868 * v12837);
                                                            p12941 = select(or(v12869 == 0.0, v12845), 0.0, v12869 * v12837); p12942 = select(or(v12871 == 0.0, v12845), 0.0, v12871 * v12837);
                                                            p12943 = select(or(v12873 == 0.0, v12845), 0.0, v12873 * v12837); p12944 = select(or(v12886 == 0.0, v12845), 0.0, v12886 * v12837);
                                                        }
                                                        v12959 = p12612 + p12941;
                                                        v12965 = p12613 + p12940;
                                                        v12968 = p12611 + p12939;
                                                        v12971 = p12944 + p12622;
                                                        [branch] if (p12624 == v12736) { // 12932
                                                            break;
                                                        } else {
                                                            uint v12982 = p12610 + 1u;
                                                            [branch] if (v12982 < 4096u) { // 12980
                                                                p12610 = v12982; p12611 = v12968; p12612 = v12959; p12613 = v12965; p12614 = p12933; p12615 = p12934; p12616 = p12935; p12617 = p12936; p12618 = p12937; p12619 = p12938;
                                                                p12620 = p12620 + p12943; p12621 = mad(mad(0.032258064 * ((-1.0) + p12621), (float)((v12684.w >> 8u) & 31u), 1.0 - p12621), v12837, p12621); p12622 = v12971;
                                                                p12623 = p12623 + p12942; p12624 = v12736 ^ p12624;
                                                            } else {
                                                                return;
                                                            }
                                                        }
                                                    }
                                                    p12987 = v12968; p12988 = v12959; p12989 = v12965; p12990 = p12933; p12991 = p12934; p12992 = p12935; p12993 = p12936; p12994 = p12937; p12995 = p12938;
                                                    p12996 = p12620 + p12943; p12997 = mad(mad(0.032258064 * ((-1.0) + p12621), (float)((v12684.w >> 8u) & 31u), 1.0 - p12621), v12837, p12621); p12998 = v12971;
                                                    p12999 = p12623 + p12942;
                                                }
                                                uint v13012 = p12568 + 1u;
                                                [branch] if (v13012 == 2u) { // 12986
                                                    break;
                                                } else {
                                                    p12568 = v13012; p12569 = p12987; p12570 = p12988; p12571 = p12989; p12572 = p12990; p12573 = p12991; p12574 = p12992; p12575 = p12993; p12576 = p12994; p12577 = p12995;
                                                    p12578 = p12996; p12579 = p12997; p12580 = p12998; p12581 = p12999;
                                                }
                                            }
                                            p13018 = p12987; p13019 = p12988; p13020 = p12989; p13021 = p12990; p13022 = p12991; p13023 = p12992; p13024 = p12993; p13025 = p12994; p13026 = p12995; p13027 = p12996;
                                            p13028 = p12997; p13029 = p12998; p13030 = p12999;
                                        }
                                    }
                                    bool v13043 = 0.0 < p13029;
                                    float v13044 = 1.0 / p13029;
                                    uint v13061 = select(v13043, asuint(select(p13030 == 0.0, 0.0, v13044 * p13030)), 0x3f800000u);
                                    [branch] if (select(0.0 == p13028, v11711, true)) { // 13017
                                        p13363 = 0.0; p13364 = 0.0; p13365 = 0.0;
                                    } else {
                                        float p13145, p13146, p13147, p13148;
                                        uint4 v13070 = b130[33u];
                                        uint4 v13075 = b130[34u];
                                        uint4 v13080 = b130[35u];
                                        float v13104 = asfloat(v13070.w) + mad(asfloat(v13070.z), v12429, mad(asfloat(v13070.y), v12423, asfloat(v13070.x) * v12426));
                                        float v13106 = asfloat(v13075.w) + mad(asfloat(v13075.z), v12429, mad(asfloat(v13075.y), v12423, asfloat(v13075.x) * v12426));
                                        float v13109 = mad(v13104, 2.0, -1.0);
                                        float v13111 = mad(v13106, 2.0, -1.0);
                                        [branch] if (or(abs(v13111) > 1.0, abs(v13109) > 1.0)) { // 13069
                                            p13145 = 1.0; p13146 = 0.0; p13147 = 0.0; p13148 = 0.0;
                                        } else {
                                            float4 v13139 = t20.SampleLevel(s2, float2(v13104, v13106), 1.0);
                                            p13145 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v13109)), asfloat(0x7fffffffu & asuint(v13111))))); p13146 = v13139.x; p13147 = v13139.y;
                                            p13148 = v13139.z;
                                        }
                                        float v13163 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                        float3 v13166 = t2.Load<float3>(1996u + v171);
                                        uint4 v13170 = b129[134u];
                                        uint4 v13172 = b129[148u];
                                        uint4 v13175 = b129[161u];
                                        uint4 v13177 = b129[162u];
                                        uint4 v13179 = b130[3u];
                                        uint4 v13181 = b129[68u];
                                        uint4 v13185 = b129[69u];
                                        float4 v13189 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v12052))), 0.0);
                                        float v13194 = mad(v13166.z, v12426, v13166.x);
                                        float v13195 = mad(v13166.z, v12423, v13166.y);
                                        float v13200 = saturate(asfloat(v13170.w) * v12052);
                                        float v13203 = asfloat(v13175.z) * asfloat(p12297);
                                        float4 v13209 = t13.SampleLevel(s2, float3(v13194, v13195, 0.0), 0.0);
                                        float4 v13214 = t23.SampleLevel(s2, float3(v13194, v13195, 0.0), 0.0);
                                        float v13225 = saturate(exp2((-1.442695) * min(p13148, max(0.0, mad(p13147, asfloat(v13080.w) + mad(asfloat(v13080.z), v12429, mad(asfloat(v13080.y), v12423, asfloat(v13080.x) * v12426)), -p13146)))) + asfloat(v13181.y));
                                        float v13227 = r129.Load<float>(1224u + v12176);
                                        float v13233 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                        float v13236 = saturate(mad(asfloat(v13172.z), max(max(p13021, p13022), p13023), -1.0) * (-2.0)) * asfloat(select(v13043, asuint(select(p13027 == 0.0, 0.0, v13044 * p13027)), asuint(p13027)));
                                        float v13246 = mad(-v13236, v13236, 1.0);
                                        float v13249 = mad(asfloat(v13181.z) - v13225, p13145, v13225);
                                        float v13255 = v13249 * asfloat(p12297);
                                        float v13261 = saturate(1.3333334 * ((-0.25) + v13249));
                                        float v13267 = (v12143.x * v12180) * v13261;
                                        float v13268 = (v12143.y * v12180) * v13261;
                                        float v13270 = (v12143.z * v12180) * v13261;
                                        float v13291 = 0.07957747 * select(v13246 == 0.0, 0.0, v13246 * (1.0 / exp2(1.5 * log2(mad(-(v12094 + v12094), v13236, mad(v13236, v13236, 1.0))))));
                                        float v13324 = (mad(v13163 * (0.88622755 * (v13214.x - v13209.x)), v13200, v13163 * (0.88622755 * v13209.x)) * asfloat(v13061)) * v13203;
                                        float v13325 = (mad(v13163 * (0.88622755 * (v13214.y - v13209.y)), v13200, v13163 * (0.88622755 * v13209.y)) * asfloat(v13061)) * v13203;
                                        float v13327 = (mad(v13163 * (0.88622755 * (v13214.z - v13209.z)), v13200, v13163 * (0.88622755 * v13209.z)) * asfloat(v13061)) * v13203;
                                        p13363 = mad(max(min(v13270, 0.0), min(max(v13270, 0.0), v13227)) * asfloat(p12297), asfloat(select(v13179.w == 0u, v13061, 0x3f800000u)), mad(mad(v13233 * ((asfloat(v13185.z) * v13255) * v13189.z), v13291, v13327), p13023, (asfloat(v13177.w) * p13024) * v13327));
                                        p13364 = mad(max(min(v13268, 0.0), min(max(v13268, 0.0), v13227)) * asfloat(p12297), asfloat(select(v13179.w == 0u, v13061, 0x3f800000u)), mad(mad(v13233 * ((asfloat(v13185.y) * v13255) * v13189.y), v13291, v13325), p13022, (asfloat(v13177.w) * p13025) * v13325));
                                        p13365 = mad(max(min(v13267, 0.0), min(max(v13267, 0.0), v13227)) * asfloat(p12297), asfloat(select(v13179.w == 0u, v13061, 0x3f800000u)), mad(mad(v13233 * ((asfloat(v13185.x) * v13255) * v13189.x), v13291, v13324), p13021, (asfloat(v13177.w) * p13026) * v13324));
                                    }
                                    float v13376 = (-1.442695) * v12044;
                                    float v13384 = exp2(v13376 * p13018);
                                    float v13387 = exp2(v13376 * p13020);
                                    float v13389 = exp2(v13376 * p13019);
                                    float v13409 = (-200.0) + (v11856 - asfloat(select(v11824, asuint(min(p11844, p11739)), 0u)));
                                    float v13414 = ((1.0 - v13389) * p13363) * (1.0 / max(1e-06f, p13019));
                                    float v13417 = ((1.0 - v13384) * p13365) * (1.0 / max(1e-06f, p13018));
                                    float v13420 = ((1.0 - v13387) * p13364) * (1.0 / max(1e-06f, p13020));
                                    float v13423 = 200.0 + asfloat(select(v11824, asuint(min(p11844, p11739)), 0u));
                                    [branch] if (select(0.0 < v13409, v11711, true)) { // 13348
                                        p14730 = v13414; p14732 = v13389; p14733 = v13387; p14734 = v13384; p14736 = v13420; p14737 = v13417;
                                    } else {
                                        float p13635, p13636, p13637, p13638, p13639, p13640, p13642, p13727, p14301, p14302, p14303, p14304, p14305, p14306, p14307, p14308;
                                        float p14309, p14310, p14311, p14312, p14313, p14645, p14646, p14647;
                                        uint p13641;
                                        float v13439 = min(v13409, max(0.01, v12034 - v13423));
                                        float v13442 = saturate(asfloat(v12029.x) * v13423);
                                        float v13444 = min(mad(0.5, v13439, v13423), v12034);
                                        float v13445 = mad(v13444, v415, v11876);
                                        float v13447 = mad(v13444, v413, v11880);
                                        float v13449 = mad(v13444, v425, v11883);
                                        float v13452 = v13445 - v11759.y;
                                        float v13453 = v13447 - v11759.x;
                                        float v13454 = asfloat(v11766.z) + v13449;
                                        float v13459 = sqrt(mad(v13454, v13454, mad(v13453, v13453, v13452 * v13452)));
                                        float v13461 = asfloat(v12023.w) * (asfloat(v12023.z) - v13442);
                                        float v13463 = v13459 - asfloat(v11766.z);
                                        float v13469 = asfloat(v12023.z) * v13442;
                                        float v13478 = (-1.0) + v13442;
                                        float v13496 = exp2(log2(saturate(0.00025 * v13463)) * 0.5);
                                        float4 v13500 = t16.SampleLevel(s2, float2(v13496, 0.375), 0.0);
                                        float4 v13505 = t16.SampleLevel(s2, float2(v13496, 0.125), 0.0);
                                        float4 v13516 = t16.SampleLevel(s2, float2(v13496, 0.625), 0.0);
                                        float v13530 = mad(v12172, saturate(mad(v13459, asfloat(v12029.y), asfloat(v12029.z))), asfloat(v12027.x)) * mad(v12163, saturate(select(select(asfloat(v12023.z) > v13442, false, true), mad(select(v13478 == 0.0, 0.0, v13478 * v12117), 1.0 / ((1.000001 - v13442) - v13461), 1.0), select(v13469 == 0.0, 0.0, v13469 * (1.0 / (v13461 + v13442))))), 1.0);
                                        float v13531 = v13500.z * v13530;
                                        float v13534 = v13500.y * v13530;
                                        float v13537 = v13500.x * v13530;
                                        float v13541 = v13516.y * v13530;
                                        float v13544 = v13516.x * v13530;
                                        float v13549 = max(max(v13537, v13534), v13531);
                                        float v13551 = v13516.z * v13530;
                                        [branch] if (select(v12178 > v13449, v11711, true)) { // 13435
                                            p13635 = v13551; p13636 = v13541; p13637 = v13544; p13638 = 0.0; p13639 = 0.0; p13640 = 0.0; p13641 = 0x3f800000u; p13642 = 0.0;
                                        } else {
                                            uint4 v13569 = b129[33u];
                                            uint4 v13572 = b129[34u];
                                            float4 v13583 = t22.SampleLevel(s0, float2(mad(asfloat(v13569.x), v13447, asfloat(v13572.x)), mad(-asfloat(v13569.y), v13445, 1.0 - asfloat(v13572.y))), 0.0);
                                            uint4 v13587 = b129[167u];
                                            uint4 v13589 = b129[179u];
                                            float v13594 = v13583.x - v13449;
                                            float v13602 = saturate(select(v13594 == 0.0, 0.0, v13594 * (1.0 / ((1e-07f) + asfloat(v13587.w))))) * v13583.z;
                                            uint v13605 = select(v13449 < (v13583.y - asfloat(v13589.x)), 0u, 0x3f800000u);
                                            [branch] if (0.0 < v13602) { // 13568
                                                uint4 v13609 = b129[51u];
                                                uint4 v13613 = b129[57u];
                                                float v13618 = asfloat(v13609.z) * v13602;
                                                float v13620 = asfloat(v13609.y) * v13602;
                                                float v13622 = asfloat(v13609.x) * v13602;
                                                p13635 = mad(asfloat(v13613.z), v13602, v13551); p13636 = mad(asfloat(v13613.y), v13602, v13541); p13637 = mad(asfloat(v13613.x), v13602, v13544); p13638 = v13622;
                                                p13639 = v13620; p13640 = v13618; p13641 = v13605; p13642 = max(max(v13622, v13620), v13618);
                                            } else {
                                                p13635 = v13551; p13636 = v13541; p13637 = v13544; p13638 = 0.0; p13639 = 0.0; p13640 = 0.0; p13641 = v13605; p13642 = 0.0;
                                            }
                                        }
                                        float v13649 = saturate(((-(v13463 - asfloat(v12311.x))) * asfloat(v12311.y)) + 1.0);
                                        float v13657 = saturate(((-(v13463 - asfloat(v12315.x))) * asfloat(v12315.y)) + 1.0);
                                        float v13660 = mad(asfloat(v12315.z), (v13657 * v13657) * v13657, asfloat(v12311.z) * ((v13649 * v13649) * v13649));
                                        float v13682 = -v13463;
                                        float v13687 = saturate(select(v13682 == 0.0, 0.0, v13682 * v12300) + 1.0);
                                        float4 v13694 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v12306.z), v13687, v13447), asfloat(v12309.x), 0.5), mad(mad(asfloat(v12306.w), v13687, v13445), asfloat(v12309.x), 0.5)), 0.0);
                                        [branch] if (select(or(0.0 < v13694.x, 0.0 > v13694.x), v11711, true)) { // 13697
                                            p13727 = 0.0;
                                        } else {
                                            uint4 v13707 = b129[131u];
                                            uint4 v13709 = b129[169u];
                                            float v13713 = saturate((v13463 - asfloat(v11762.x)) * asfloat(v11762.z)) - ((-0.05) + asfloat(v13707.w));
                                            p13727 = asfloat(v13709.w) * (saturate(select((-v13713) == 0.0, 0.0, (-20.0) * v13713) + 1.0) * v13694.x);
                                        }
                                        float v13732 = asfloat(v194.x) + v13447;
                                        float v13734 = asfloat(v194.y) + v13445;
                                        float v13736 = asfloat(v194.z) + v13449;
                                        float v13749 = (max(max(asfloat(v12302.x) * v13660, asfloat(v12302.y) * v13660), asfloat(v12302.z) * v13660) + p13642) + max(max(asfloat(v12437.x) * p13727, asfloat(v12437.y) * p13727), asfloat(v12437.z) * p13727);
                                        float v13750 = mad(asfloat(v12441.z), p13727, mad(asfloat(v12331.z), v13660, p13635));
                                        float v13753 = saturate(mad(select(v13734 == 0.0, 0.0, v13734 * v12457), 0.5, 0.5));
                                        float v13757 = saturate(mad(select(v13732 == 0.0, 0.0, v13732 * v12457), 0.5, 0.5));
                                        float v13761 = saturate(mad(select(v13736 == 0.0, 0.0, v13736 * v12457), 0.5, 0.5));
                                        float v13764 = v13749 + v13549;
                                        float v13774 = mad(asfloat(v12441.y), p13727, mad(asfloat(v12331.y), v13660, p13636));
                                        float v13776 = mad(asfloat(v12441.x), p13727, mad(asfloat(v12331.x), v13660, p13637));
                                        [branch] if (select(and(0.0 < v13761, and(0.0 < v13757, 0.0 < v13753)), v11711, true)) { // 13725
                                            p14301 = v13750; p14302 = v13774; p14303 = v13776; p14304 = v13531; p14305 = v13534; p14306 = v13537;
                                            p14307 = mad(asfloat(v12437.x), p13727, mad(asfloat(v12302.x), v13660, p13638)); p14308 = mad(asfloat(v12437.y), p13727, mad(asfloat(v12302.y), v13660, p13639));
                                            p14309 = mad(asfloat(v12437.z), p13727, mad(asfloat(v12302.z), v13660, p13640)); p14310 = mad(asfloat(v12166.y), v13749, asfloat(v12166.x) * v13549); p14311 = v13764;
                                            p14312 = 0.0; p14313 = v13764;
                                        } else {
                                            [branch] if (select(and(1.0 > v13761, and(1.0 > v13753, 1.0 > v13757)), v11711, true)) { // 13798
                                                p14301 = v13750; p14302 = v13774; p14303 = v13776; p14304 = v13531; p14305 = v13534; p14306 = v13537;
                                                p14307 = mad(asfloat(v12437.x), p13727, mad(asfloat(v12302.x), v13660, p13638)); p14308 = mad(asfloat(v12437.y), p13727, mad(asfloat(v12302.y), v13660, p13639));
                                                p14309 = mad(asfloat(v12437.z), p13727, mad(asfloat(v12302.z), v13660, p13640)); p14310 = mad(asfloat(v12166.y), v13749, asfloat(v12166.x) * v13549); p14311 = v13764;
                                                p14312 = 0.0; p14313 = v13764;
                                            } else {
                                                uint p13845;
                                                float p13846, p13847, p13848, p13849, p13850, p13851, p13852, p13853, p13854, p13855, p13856, p13857, p13858, p14270, p14271, p14272;
                                                float p14273, p14274, p14275, p14276, p14277, p14278, p14279, p14280, p14281, p14282;
                                                float v13825 = asfloat(v12434.x) + (-1.0);
                                                uint v13836 = (uint)min(v13825, (float)((uint)(asfloat(v12434.x) * v13757)));
                                                uint v13838 = (uint)min(v13825, (float)((uint)(asfloat(v12434.x) * v13753)));
                                                uint v13840 = (uint)(min(v13825, (float)((uint)(asfloat(v12434.x) * v13761))) * 2.0);
                                                p13845 = 0u; p13846 = v13750; p13847 = v13774; p13848 = v13776; p13849 = v13531; p13850 = v13534; p13851 = v13537;
                                                p13852 = mad(asfloat(v12437.x), p13727, mad(asfloat(v12302.x), v13660, p13638)); p13853 = mad(asfloat(v12437.y), p13727, mad(asfloat(v12302.y), v13660, p13639));
                                                p13854 = mad(asfloat(v12437.z), p13727, mad(asfloat(v12302.z), v13660, p13640)); p13855 = mad(asfloat(v12166.y), v13749, asfloat(v12166.x) * v13549); p13856 = v13764;
                                                p13857 = 0.0; p13858 = v13764;
                                                [loop] while (true) { // 13844
                                                    uint4 v13873 = t9.Load(uint4(v13836, v13838, p13845 + v13840, 0u));
                                                    [branch] if (v13873.x == 0u) { // 13844
                                                        p14270 = p13846; p14271 = p13847; p14272 = p13848; p14273 = p13849; p14274 = p13850; p14275 = p13851; p14276 = p13852; p14277 = p13853; p14278 = p13854; p14279 = p13855;
                                                        p14280 = p13856; p14281 = p13857; p14282 = p13858;
                                                    } else {
                                                        uint4 v13960;
                                                        float v14112, v14242, v14248, v14251, v14254, p13888, p13889, p13890, p13891, p13892, p13893, p13894, p13895, p13896, p13897, p13898;
                                                        float p13899, p13900, p14216, p14217, p14218, p14219, p14220, p14221, p14222, p14223, p14224, p14225, p14226, p14227;
                                                        uint p13887, p13901, p14090, p14091, p14092;
                                                        uint v13885 = p13845 << 5u;
                                                        p13887 = 0u; p13888 = p13846; p13889 = p13847; p13890 = p13848; p13891 = p13849; p13892 = p13850; p13893 = p13851; p13894 = p13852; p13895 = p13853; p13896 = p13854;
                                                        p13897 = p13855; p13898 = p13856; p13899 = p13857; p13900 = p13858; p13901 = v13873.x;
                                                        [loop] while (true) { // 13886
                                                            uint v13930 = firstbitlow(p13901);
                                                            uint v13931 = v13930 + v13885;
                                                            uint v13933 = v13931 * 9u;
                                                            float4 v13937 = t7[min((v13931 << 1u) | 1u, 0x7ffffffu)];
                                                            uint v13947 = v13933 + 1443u;
                                                            uint v13948 = v13947 << 4u;
                                                            uint v13949 = v13933 + 1448u;
                                                            uint4 v13951 = b128[v13947 & 0xfffffffu];
                                                            uint4 v13955 = b128[(v13948 + 4u) >> 4u];
                                                            v13960 = b128[(v13948 + 16u) >> 4u];
                                                            uint v13962 = v13949 << 4u;
                                                            uint4 v13965 = b128[(v13962 + 4u) >> 4u];
                                                            uint4 v13970 = b128[(v13962 + 16u) >> 4u];
                                                            uint4 v13975 = b128[(v13962 + 32u) >> 4u];
                                                            uint4 v13980 = b128[(v13962 + 48u) >> 4u];
                                                            float v13984 = v13732 - asfloat(v13951.x);
                                                            float v13987 = v13734 - asfloat(v13955.y);
                                                            float v13989 = v13736 - asfloat(v13955.z);
                                                            float v14010 = mad(asfloat(v13975.z), v13989, mad(asfloat(v13970.z), v13987, asfloat(v13965.z) * v13984));
                                                            float v14012 = mad(asfloat(v13975.y), v13989, mad(asfloat(v13970.y), v13987, asfloat(v13965.y) * v13984));
                                                            uint v14013 = 1u << (v13930 & 31u);
                                                            float v14019 = mad(-asfloat(v13980.z), v14012, mad(asfloat(v13980.y), v14010, 1.0));
                                                            float v14030 = sqrt(mad(4.0 * v14012, asfloat(select(or(asfloat(v13980.z) < 0.0, asfloat(v13980.z) > 0.0), v13980.z, 0x38d1b717u)), v14019 * v14019)) - v14019;
                                                            float v14033 = select(v14030 == 0.0, 0.0, v14030 * (1.0 / (asfloat(select(or(asfloat(v13980.z) < 0.0, asfloat(v13980.z) > 0.0), v13980.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v13980.z) < 0.0, asfloat(v13980.z) > 0.0), v13980.z, 0x38d1b717u)))));
                                                            float v14038 = select(v14010 == 0.0, 0.0, v14010 * (1.0 / mad(v14033, asfloat(v13980.z), 1.0)));
                                                            uint4 v14042 = b128[v13949 & 0xfffffffu];
                                                            float v14053 = mad(asfloat(v13975.x), v13989, mad(asfloat(v13970.x), v13987, asfloat(v14042.x) * v13984));
                                                            float v14061 = select(v14053 == 0.0, 0.0, v14053 * (1.0 / mad(asfloat(v13980.x), v14038, mad(v14033, asfloat(v13980.w), 1.0))));
                                                            [branch] if (((v13960.w >> 2u) & 1u) != 1u) { // 14063
                                                                uint v14085 = select(1.0 > sqrt(mad(v14061, v14061, mad(v14038, v14038, v14033 * v14033))), 0x3f800000u, 0u);
                                                                p14090 = v14085; p14091 = v14085; p14092 = v14085;
                                                            } else {
                                                                p14090 = select(abs(v14038) < 1.0, 0x3f800000u, 0u); p14091 = select(abs(v14033) < 1.0, 0x3f800000u, 0u); p14092 = select(abs(v14061) < 1.0, 0x3f800000u, 0u);
                                                            }
                                                            uint4 v14103 = b128[(((v13933 + 1447u) << 4u) | 12u) >> 4u];
                                                            v14112 = (((0.003921569 * asfloat(p14092)) * asfloat(p14091)) * asfloat(p14090)) * ((float)(v14103.w & 255u));
                                                            bool v14122 = v14112 == 0.0;
                                                            float v14125 = select(or(v14122, v13937.z == 0.0), 0.0, v14112 * v13937.z);
                                                            float v14132 = select(or(v14122, v13937.y == 0.0), 0.0, v14112 * v13937.y);
                                                            float v14139 = select(or(v14122, v13937.x == 0.0), 0.0, v14112 * v13937.x);
                                                            [branch] if ((v13960.w & 3u) == 0u) { // 14089
                                                                p14216 = p13891; p14217 = p13892; p14218 = p13893; p14219 = p13894; p14220 = p13895; p14221 = p13896; p14222 = v14139; p14223 = v14132; p14224 = v14125; p14225 = 0.0;
                                                                p14226 = 0.0; p14227 = 0.0;
                                                            } else {
                                                                float v14143 = 1.0 - v14112;
                                                                float v14144 = v14139 - p13890;
                                                                float v14145 = v14132 - p13889;
                                                                float v14146 = v14125 - p13888;
                                                                float v14148 = 0.0 - p13900;
                                                                float v14150 = 0.0 - p13897;
                                                                float v14163 = 0.0 - p13898;
                                                                float v14164 = -v14112;
                                                                p14216 = v14143 * p13891; p14217 = v14143 * p13892; p14218 = v14143 * p13893; p14219 = mad(v14164, p13894, p13894); p14220 = mad(v14164, p13895, p13895);
                                                                p14221 = mad(v14164, p13896, p13896); p14222 = select(or(v14144 == 0.0, v14122), 0.0, v14144 * v14112); p14223 = select(or(v14145 == 0.0, v14122), 0.0, v14145 * v14112);
                                                                p14224 = select(or(v14146 == 0.0, v14122), 0.0, v14146 * v14112); p14225 = select(or(v14150 == 0.0, v14122), 0.0, v14150 * v14112);
                                                                p14226 = select(or(v14148 == 0.0, v14122), 0.0, v14148 * v14112); p14227 = select(or(v14163 == 0.0, v14122), 0.0, v14163 * v14112);
                                                            }
                                                            v14242 = p13888 + p14224;
                                                            v14248 = p13889 + p14223;
                                                            v14251 = p13890 + p14222;
                                                            v14254 = p14227 + p13898;
                                                            [branch] if (p13901 == v14013) { // 14215
                                                                break;
                                                            } else {
                                                                uint v14265 = p13887 + 1u;
                                                                [branch] if (v14265 < 4096u) { // 14263
                                                                    p13887 = v14265; p13888 = v14242; p13889 = v14248; p13890 = v14251; p13891 = p14216; p13892 = p14217; p13893 = p14218; p13894 = p14219; p13895 = p14220; p13896 = p14221;
                                                                    p13897 = p13897 + p14225; p13898 = v14254; p13899 = mad(mad(0.032258064 * ((-1.0) + p13899), (float)((v13960.w >> 8u) & 31u), 1.0 - p13899), v14112, p13899);
                                                                    p13900 = p13900 + p14226; p13901 = v14013 ^ p13901;
                                                                } else {
                                                                    return;
                                                                }
                                                            }
                                                        }
                                                        p14270 = v14242; p14271 = v14248; p14272 = v14251; p14273 = p14216; p14274 = p14217; p14275 = p14218; p14276 = p14219; p14277 = p14220; p14278 = p14221;
                                                        p14279 = p13897 + p14225; p14280 = v14254; p14281 = mad(mad(0.032258064 * ((-1.0) + p13899), (float)((v13960.w >> 8u) & 31u), 1.0 - p13899), v14112, p13899);
                                                        p14282 = p13900 + p14226;
                                                    }
                                                    uint v14295 = p13845 + 1u;
                                                    [branch] if (v14295 == 2u) { // 14269
                                                        break;
                                                    } else {
                                                        p13845 = v14295; p13846 = p14270; p13847 = p14271; p13848 = p14272; p13849 = p14273; p13850 = p14274; p13851 = p14275; p13852 = p14276; p13853 = p14277; p13854 = p14278;
                                                        p13855 = p14279; p13856 = p14280; p13857 = p14281; p13858 = p14282;
                                                    }
                                                }
                                                p14301 = p14270; p14302 = p14271; p14303 = p14272; p14304 = p14273; p14305 = p14274; p14306 = p14275; p14307 = p14276; p14308 = p14277; p14309 = p14278; p14310 = p14279;
                                                p14311 = p14280; p14312 = p14281; p14313 = p14282;
                                            }
                                        }
                                        bool v14327 = 0.0 < p14311;
                                        float v14328 = 1.0 / p14311;
                                        uint v14345 = select(v14327, asuint(select(p14313 == 0.0, 0.0, v14328 * p14313)), 0x3f800000u);
                                        [branch] if (select(0.0 == p14312, v11711, true)) { // 14300
                                            p14645 = 0.0; p14646 = 0.0; p14647 = 0.0;
                                        } else {
                                            float p14428, p14429, p14430, p14431;
                                            uint4 v14354 = b130[33u];
                                            uint4 v14359 = b130[34u];
                                            uint4 v14364 = b130[35u];
                                            float v14388 = asfloat(v14354.w) + mad(asfloat(v14354.z), v13736, mad(asfloat(v14354.y), v13734, asfloat(v14354.x) * v13732));
                                            float v14390 = asfloat(v14359.w) + mad(asfloat(v14359.z), v13736, mad(asfloat(v14359.y), v13734, asfloat(v14359.x) * v13732));
                                            float v14393 = mad(v14388, 2.0, -1.0);
                                            float v14395 = mad(v14390, 2.0, -1.0);
                                            [branch] if (or(abs(v14395) > 1.0, abs(v14393) > 1.0)) { // 14353
                                                p14428 = 1.0; p14429 = 0.0; p14430 = 0.0; p14431 = 0.0;
                                            } else {
                                                float4 v14416 = t20.SampleLevel(s2, float2(v14388, v14390), 1.0);
                                                p14428 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v14393)), asfloat(0x7fffffffu & asuint(v14395))))); p14429 = v14416.x; p14430 = v14416.y;
                                                p14431 = v14416.z;
                                            }
                                            float v14440 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                            float3 v14443 = t2.Load<float3>(1996u + v171);
                                            float v14447 = mad(v14443.z, v13732, v14443.x);
                                            float v14448 = mad(v14443.z, v13734, v14443.y);
                                            float4 v14449 = t23.SampleLevel(s2, float3(v14447, v14448, 0.0), 0.0);
                                            float4 v14453 = t13.SampleLevel(s2, float3(v14447, v14448, 0.0), 0.0);
                                            float4 v14462 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v13449))), 0.0);
                                            uint4 v14474 = b129[134u];
                                            uint4 v14476 = b129[148u];
                                            uint4 v14478 = b129[68u];
                                            uint4 v14481 = b130[3u];
                                            uint4 v14483 = b129[162u];
                                            uint4 v14485 = b129[161u];
                                            uint4 v14487 = b129[69u];
                                            float v14493 = saturate(asfloat(v14474.w) * v13449);
                                            float v14500 = saturate(mad(asfloat(v14476.z), max(max(p14307, p14308), p14309), -1.0) * (-2.0)) * asfloat(select(v14327, asuint(select(p14310 == 0.0, 0.0, v14328 * p14310)), asuint(p14310)));
                                            float v14517 = r129.Load<float>(1224u + v12176);
                                            float v14522 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                            float v14525 = mad(-v14500, v14500, 1.0);
                                            float v14529 = saturate(exp2((-1.442695) * min(p14431, max(0.0, mad(p14430, asfloat(v14364.w) + mad(asfloat(v14364.z), v13736, mad(asfloat(v14364.y), v13734, asfloat(v14364.x) * v13732)), -p14429)))) + asfloat(v14478.y));
                                            float v14534 = mad(asfloat(v14478.z) - v14529, p14428, v14529);
                                            float v14539 = 0.07957747 * select(v14525 == 0.0, 0.0, v14525 * (1.0 / exp2(1.5 * log2(mad(-(v12094 + v12094), v14500, mad(v14500, v14500, 1.0))))));
                                            float v14545 = v14534 * asfloat(p13641);
                                            float v14571 = saturate(1.3333334 * ((-0.25) + v14534));
                                            float v14574 = asfloat(v14485.z) * asfloat(p13641);
                                            float v14582 = (v13505.x * v13530) * v14571;
                                            float v14583 = (v13505.y * v13530) * v14571;
                                            float v14584 = (v13505.z * v13530) * v14571;
                                            float v14587 = (mad(v14440 * (0.88622755 * (v14449.x - v14453.x)), v14493, v14440 * (0.88622755 * v14453.x)) * asfloat(v14345)) * v14574;
                                            float v14589 = (mad(v14440 * (0.88622755 * (v14449.y - v14453.y)), v14493, v14440 * (0.88622755 * v14453.y)) * asfloat(v14345)) * v14574;
                                            float v14591 = (mad(v14440 * (0.88622755 * (v14449.z - v14453.z)), v14493, v14440 * (0.88622755 * v14453.z)) * asfloat(v14345)) * v14574;
                                            p14645 = mad(max(min(v14584, 0.0), min(max(v14584, 0.0), v14517)) * asfloat(p13641), asfloat(select(v14481.w == 0u, v14345, 0x3f800000u)), mad(mad(v14522 * ((asfloat(v14487.z) * v14545) * v14462.z), v14539, v14591), p14309, (asfloat(v14483.w) * p14304) * v14591));
                                            p14646 = mad(max(min(v14583, 0.0), min(max(v14583, 0.0), v14517)) * asfloat(p13641), asfloat(select(v14481.w == 0u, v14345, 0x3f800000u)), mad(mad(v14522 * ((asfloat(v14487.y) * v14545) * v14462.y), v14539, v14589), p14308, (asfloat(v14483.w) * p14305) * v14589));
                                            p14647 = mad(max(min(v14582, 0.0), min(max(v14582, 0.0), v14517)) * asfloat(p13641), asfloat(select(v14481.w == 0u, v14345, 0x3f800000u)), mad(mad(v14522 * ((asfloat(v14487.x) * v14545) * v14462.x), v14539, v14587), p14307, (asfloat(v14483.w) * p14306) * v14587));
                                        }
                                        float v14657 = (-1.442695) * v13439;
                                        float v14666 = exp2(v14657 * p14303);
                                        float v14668 = exp2(v14657 * p14302);
                                        float v14670 = exp2(v14657 * p14301);
                                        p14730 = mad(((1.0 - v14670) * p14645) * (1.0 / max(1e-06f, p14301)), v13389, v13414); p14732 = select(or(v14670 == 0.0, v13389 == 0.0), 0.0, v14670 * v13389);
                                        p14733 = select(or(v14668 == 0.0, v13387 == 0.0), 0.0, v14668 * v13387); p14734 = select(or(v14666 == 0.0, v13384 == 0.0), 0.0, v14666 * v13384);
                                        p14736 = mad(((1.0 - v14668) * p14646) * (1.0 / max(1e-06f, p14302)), v13387, v13420);
                                        p14737 = mad(((1.0 - v14666) * p14647) * (1.0 / max(1e-06f, p14303)), v13384, v13417);
                                    }
                                    p14796 = mad((-1.0) + p14732, v11703, 1.0); p14798 = p14737 * v11703; p14799 = mad((-1.0) + p14733, v11703, 1.0); p14802 = p14730 * v11703;
                                    p14803 = mad((-1.0) + p14734, v11703, 1.0); p14804 = p14736 * v11703;
                                }
                                p14840 = p14796; p14842 = p14798; p14843 = p14799; p14846 = p14802; p14847 = p14803; p14848 = p14804;
                            }
                            uint4 v14884 = b129[161u];
                            float v14891 = max(0.05, saturate(mad(v548, asfloat(v14884.x), asfloat(v14884.y))));
                            float v14893 = v14891 * p14847;
                            float v14896 = v14891 * p14843;
                            float v14899 = v14891 * p14840;
                            uint4 v14907 = b129[135u];
                            [branch] if (v11688 >= abs(asfloat(v14907.x))) { // 14902
                                p15108 = v14899; p15110 = p14842; p15111 = v14896; p15114 = p14846; p15115 = v14893; p15116 = p14848;
                            } else {
                                float p15094, p15096, p15097, p15098, p15099, p15100;
                                float v14914 = abs(v413);
                                float v14915 = abs(v415);
                                float v14916 = abs(v425);
                                bool v14919 = and(v14916 >= v14914, v14916 >= v14915);
                                bool v14920 = v14915 >= v14914;
                                bool v14924 = v425 < 0.0;
                                bool v14925 = v413 < 0.0;
                                bool v14931 = v415 < 0.0;
                                float v14932 = -v415;
                                float v14938 = 1.0 / abs(select(v14919, v425, select(v14920, v415, v413)) * 2.0);
                                float v14953 = mad((select(v14919, select(v14924, v771, v413), select(v14920, v413, select(v14925, v425, v784))) * v14938) + 1.5, 2.0, -3.0);
                                float v14954 = mad((select(v14919, v14932, select(v14920, select(v14931, v784, v425), v14932)) * v14938) + 1.5, 2.0, -3.0);
                                float v14955 = -v14953;
                                float v14956 = -v14954;
                                uint v14957 = (uint)select(v14919, select(v14924, 5.0, 4.0), select(v14920, select(v14931, 3.0, 2.0), select(v14925, 1.0, 0.0)));
                                bool v14958 = v14957 == 1u;
                                bool v14960 = v14957 == 2u;
                                bool v14961 = v14957 == 3u;
                                bool v14963 = v14957 == 4u;
                                bool v14966 = v14957 == 5u;
                                float v14967 = select(v14966, v14955, select(or(v14963, or(v14961, v14960)), v14953, select(v14958, -1.0, 1.0)));
                                float v14971 = select(or(v14966, v14963), v14956, select(v14961, -1.0, select(v14960, 1.0, v14956)));
                                float v14976 = select(v14966, -1.0, select(v14963, 1.0, select(v14961, v14956, select(v14960, v14954, select(v14958, v14953, v14955)))));
                                float4 v14977 = t26.SampleLevel(s2, float3(v14967, v14971, v14976), 0.0);
                                float2 v14987 = t2.Load<float2>(600u + v171);
                                uint4 v14990 = b129[145u];
                                uint4 v14992 = b129[62u];
                                float v14995 = v11665 - v14987.y;
                                float v14996 = v790 - v14987.y;
                                float v14997 = v11663 - v14987.x;
                                float v15001 = v780 - v14987.x;
                                float v15006 = asfloat(v14990.z) + v635;
                                float v15012 = asfloat(v14990.z) + v775;
                                float v15019 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                bool v15039 = 0.0 < saturate(((sqrt(mad(v15006, v15006, mad(v14997, v14997, v14995 * v14995))) - asfloat(v14990.z)) - asfloat(v14992.x)) * asfloat(v14992.z));
                                float v15042 = v15019 * v14977.x;
                                float v15045 = v15019 * v14977.y;
                                float v15049 = v15019 * v14977.z;
                                [branch] if (select(0.0 < saturate(((sqrt(mad(v15012, v15012, mad(v15001, v15001, v14996 * v14996))) - asfloat(v14990.z)) - asfloat(v14992.x)) * asfloat(v14992.z)), v15039, select(v15039, v1984, true))) { // 14913
                                    p15094 = v14899; p15096 = p14842; p15097 = v14896; p15098 = p14846; p15099 = v14893; p15100 = p14848;
                                } else {
                                    float4 v15056 = t27.SampleLevel(s2, float3(v14967, v14971, v14976), 0.0);
                                    p15094 = v15056.z * v14899; p15096 = asfloat(select(v15039, asuint(mad(v15056.x, p14842, v15042)), asuint(mad(v15042, v14893, p14842)))); p15097 = v15056.y * v14896;
                                    p15098 = asfloat(select(v15039, asuint(mad(v15056.z, p14846, v15049)), asuint(mad(v15049, v14899, p14846)))); p15099 = v15056.x * v14893;
                                    p15100 = asfloat(select(v15039, asuint(mad(v15056.y, p14848, v15045)), asuint(mad(v15045, v14896, p14848))));
                                }
                                p15108 = p15094; p15110 = p15096; p15111 = p15097; p15114 = p15098; p15115 = p15099; p15116 = p15100;
                            }
                            p15153 = p15114 * p2134; p15154 = mad((-1.0) + p15115, p2134, 1.0); p15155 = mad((-1.0) + p15108, p2134, 1.0); p15156 = mad((-1.0) + p15111, p2134, 1.0);
                            p15157 = p15110 * p2134; p15158 = p15116 * p2134;
                        }
                        bool v15208 = select(v11662, v1984, select(v3447, v1984, true));
                        [branch] if (select((1u & (p747 >> 22u)) == 1u, v15208, true)) { // 15152
                            p17094 = 1.0; p17095 = 0.0; p17096 = 1.0; p17097 = 1.0; p17098 = 0.0; p17099 = 0.0;
                        } else {
                            float p15238, p15239, p15444, p15445, p15446, p15447, p15448, p15449, p15499, p15500, p15501, p15502, p15503, p15504, p15574, p15575;
                            float p15576, p15577, p15578, p15579, p16930, p16931, p16932, p17054, p17055, p17056;
                            bool v15218 = select(v3447, false, true);
                            [branch] if (v15218) { // 15217
                                p15238 = v11677; p15239 = max(0.0001, v548 - v11677);
                            } else {
                                p15238 = 0.0; p15239 = asfloat(select(v11656, asuint(min(v548, v11677)), asuint(v548)));
                            }
                            float v15246 = mad(p15238, v413, v11663);
                            float v15247 = mad(p15238, v415, v11665);
                            uint4 v15248 = b129[115u];
                            uint4 v15253 = b129[116u];
                            [branch] if ((v15248.w & 8u) == 0u) { // 15237
                                p15444 = asfloat(v15248.z); p15445 = asfloat(v15248.y); p15446 = asfloat(v15248.x); p15447 = asfloat(v15253.y); p15448 = asfloat(v15253.z); p15449 = asfloat(v15253.x);
                            } else {
                                uint4 v15266 = b133[0u];
                                uint4 v15271 = b133[1u];
                                float v15280 = v15246 - asfloat(v15271.x);
                                float v15286 = v15246 - asfloat(v15266.x);
                                float v15300 = select(v15280 == 0.0, 0.0, v15280 * (1.0 / asfloat(v15271.z)));
                                float v15309 = mad(-(v15247 - asfloat(v15271.y)), 1.0 / asfloat(v15271.w), 1.0);
                                float v15313 = select(v15286 == 0.0, 0.0, v15286 * (1.0 / asfloat(v15266.z)));
                                float v15316 = mad(-(v15247 - asfloat(v15266.y)), 1.0 / asfloat(v15266.w), 1.0);
                                float4 v15319 = t30.SampleLevel(s2, float2(v15300, v15309), 0.0);
                                float4 v15324 = t29.SampleLevel(s2, float2(v15313, v15316), 0.0);
                                float4 v15335 = t31.SampleLevel(s2, float2(v15300, v15309), 0.0);
                                float4 v15348 = t28.SampleLevel(s2, float2(v15313, v15316), 0.0);
                                float v15365 = abs(mad(-0.5, asfloat(v15271.z), v15246) - asfloat(v15271.x));
                                float v15370 = abs(mad(-0.5, asfloat(v15271.w), v15247) - asfloat(v15271.y));
                                float v15378 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v15365 == 0.0, 0.0, v15365 * (1.0 / (asfloat(v15271.z) * 0.5)))), saturate(select(v15370 == 0.0, 0.0, v15370 * (1.0 / (asfloat(v15271.w) * 0.5)))))));
                                float v15381 = (v15378 * v15378) * mad(-2.0, v15378, 3.0);
                                float v15406 = mad(v15381, v15324.w - v15319.w, v15319.w);
                                float v15408 = mad(v15381, v15348.x - v15335.x, v15335.x);
                                float v15409 = mad(v15381, v15348.y - v15335.y, v15335.y);
                                float v15410 = mad(v15381, v15348.w - v15335.w, v15335.w);
                                float v15413 = mad(v15381, v15348.z - v15335.z, v15335.z);
                                bool v15425 = v15410 == 0.0;
                                p15444 = mad(v15381, v15324.z - v15319.z, v15319.z) * v15406; p15445 = mad(v15381, v15324.y - v15319.y, v15319.y) * v15406;
                                p15446 = mad(v15381, v15324.x - v15319.x, v15319.x) * v15406; p15447 = select(or(v15409 == 0.0, v15425), 0.0, v15409 * v15410);
                                p15448 = select(or(v15413 == 0.0, v15425), 0.0, v15413 * v15410); p15449 = select(or(v15408 == 0.0, v15425), 0.0, v15408 * v15410);
                            }
                            [branch] if ((v15248.w & 40u) != 40u) { // 15443
                                p15499 = p15444; p15500 = p15445; p15501 = p15446; p15502 = p15447; p15503 = p15448; p15504 = p15449;
                            } else {
                                p15499 = asfloat(v15248.z) * p15444; p15500 = asfloat(v15248.y) * p15445; p15501 = asfloat(v15248.x) * p15446; p15502 = asfloat(v15253.y) * p15447;
                                p15503 = asfloat(v15253.z) * p15448; p15504 = asfloat(v15253.x) * p15449;
                            }
                            [branch] if ((v15248.w & 16u) == 0u) { // 15498
                                p15574 = p15499; p15575 = p15500; p15576 = p15501; p15577 = p15502; p15578 = p15503; p15579 = p15504;
                            } else {
                                uint4 v15508 = b129[112u];
                                uint4 v15513 = b129[113u];
                                p15574 = mad(asfloat(v15508.w), asfloat(v15508.z) - p15499, p15499); p15575 = mad(asfloat(v15508.w), asfloat(v15508.y) - p15500, p15500);
                                p15576 = mad(asfloat(v15508.w), asfloat(v15508.x) - p15501, p15501); p15577 = mad(asfloat(v15508.w), asfloat(v15513.y) - p15502, p15502);
                                p15578 = mad(asfloat(v15508.w), asfloat(v15513.z) - p15503, p15503); p15579 = mad(asfloat(v15508.w), asfloat(v15513.x) - p15504, p15504);
                            }
                            float v15587 = asfloat(v194.y) + v15247;
                            float v15592 = max(p15579, p15576);
                            float v15595 = max(p15577, p15575);
                            float v15598 = max(p15578, p15574);
                            float v15599 = asfloat(v194.x) + v15246;
                            float v15601 = (p15238 * v425) + v256;
                            float v15603 = select(v648, -1.0, 1.0);
                            [branch] if (v15218) { // 15573
                                p16930 = 0.0; p16931 = 0.0; p16932 = 0.0;
                            } else {
                                uint p15704, p15729, p15730, p15731;
                                float p16900, p16901, p16902;
                                float3 v15615 = t2.Load<float3>(1756u + v171);
                                float3 v15620 = t2.Load<float3>(1784u + v171);
                                float v15623 = v15599 - v15615.x;
                                float v15627 = v15587 - v15615.y;
                                float v15631 = v15601 - v15615.z;
                                float v15650 = sqrt(mad(v15601, v15601, mad(v15599, v15599, v15587 * v15587)));
                                uint v15654 = (uint)log2(v15620.z * max(max(asfloat(0x7fffffffu & asuint(v15623)), asfloat(0x7fffffffu & asuint(v15627))), asfloat(0x7fffffffu & asuint(v15631))));
                                [branch] if (select(6u > v15654, v15208, true)) { // 15613
                                    p15704 = 0xffffffffu;
                                } else {
                                    float v15666 = 1.0 / ((0.03125 * v15620.x) * ((float)(1u << (v15654 & 31u))));
                                    float v15681 = t2.Load<float>(1772u + v171);
                                    float v15684 = (float)(int)asuint(v15681);
                                    p15704 = (((((asuint(v15681) * v15654) + ((uint)(v15684 * mad(select(v15623 == 0.0, 0.0, v15623 * v15666), 0.5, 0.5)))) * asuint(v15681)) + ((uint)(v15684 * mad(select(v15627 == 0.0, 0.0, v15627 * v15666), 0.5, 0.5)))) * asuint(v15681)) + ((uint)(v15684 * mad(select(v15631 == 0.0, 0.0, v15631 * v15666), 0.5, 0.5)));
                                }
                                bool v15706 = 0xffffffffu != p15704;
                                uint v15711 = select(v15706, p15704 << 3u, 0xffffffffu);
                                [branch] if (select(v15706, v15208, true)) { // 15698
                                    p15729 = 0u; p15730 = 0u; p15731 = 0u;
                                } else {
                                    float4 v15716 = t10[min(v15711, 0x7ffffffu)];
                                    p15729 = 0xffffff00u & asuint(v15716.x); p15730 = 255u & asuint(v15716.x); p15731 = select(0u != (0xffffff7fu & asuint(v15716.x)), 1u, 0u);
                                }
                                [branch] if (select(0u != p15731, v15208, true)) { // 15726
                                    p16900 = 0.0; p16901 = 0.0; p16902 = 0.0;
                                } else {
                                    uint p15757;
                                    float p15758, p15759, p15760, p15807, p16870, p16871, p16872;
                                    float v15747 = (5e-06f) * v15650;
                                    float v15751 = 0.025 * v15650;
                                    p15757 = 0u; p15758 = 0.0; p15759 = 0.0; p15760 = 0.0;
                                    [loop] while (true) { // 15756
                                        [branch] if (p15757 == 0u) { // 15756
                                            p15807 = asfloat(p15729);
                                        } else {
                                            float p15804;
                                            [branch] if (0u != ((1u << ((p15757 + 0xffffffffu) & 31u)) & p15730)) { // 15786
                                                float4 v15799 = t10[min(p15757 + v15711, 0x7ffffffu)];
                                                p15804 = v15799.x;
                                            } else {
                                                p15804 = 0.0;
                                            }
                                            p15807 = p15804;
                                        }
                                        [branch] if (asuint(p15807) == 0u) { // 15806
                                            p16870 = p15758; p16871 = p15759; p16872 = p15760;
                                        } else {
                                            uint p15820;
                                            float p15821, p15822, p15823, p15824, p16836, p16837, p16838;
                                            uint v15818 = (p15757 << 5u) + 0xfffffff8u;
                                            p15820 = 0u; p15821 = p15758; p15822 = p15759; p15823 = p15760; p15824 = p15807;
                                            [loop] while (true) { // 15819
                                                uint v15864 = firstbitlow(asuint(p15824));
                                                uint v15866 = 1u << (v15864 & 31u);
                                                [branch] if (0u != (v15866 & asuint(p15807))) { // 15819
                                                    float p16162, p16808, p16812, p16813, p16814;
                                                    uint v15874 = (v15818 + v15864) << 9u;
                                                    uint v15876 = (v4.y >> 28u) & 12u;
                                                    uint v15877 = min(v15876, 0x7fffffc0u);
                                                    uint v15878 = 0x7fffffc0u - v15877;
                                                    uint v15880 = min(v15874 + v15876, 0x7fffffc0u);
                                                    float3 v15881 = t0.Load<float3>(v15880);
                                                    uint v15887 = min((v15874 + 16u) + v15876, 0x7fffffc0u);
                                                    float3 v15888 = t0.Load<float3>(v15887);
                                                    float4 v15896 = t0.Load<float4>(min(v15874 | 32u, v15878) + v15877);
                                                    float v15906 = f16tof32(asuint(v15888.y) >> 16u);
                                                    float v15908 = v15881.y - v15587;
                                                    float v15910 = v15881.x - v15599;
                                                    float v15913 = f16tof32(asuint(v15896.x) >> 16u);
                                                    float v15916 = f16tof32(asuint(v15888.y));
                                                    float v15920 = f16tof32(asuint(v15896.w) & 65535u);
                                                    float v15922 = f16tof32(asuint(v15896.x));
                                                    float v15926 = f16tof32(asuint(v15888.z));
                                                    float v15928 = v15881.z - v15601;
                                                    float v15931 = f16tof32(asuint(v15896.y));
                                                    float v15934 = rsqrt(max(mad(v15926, v15926, mad(v15916, v15916, v15906 * v15906)), 1.1754944e-38f));
                                                    float v15935 = mad(v15928, v15928, mad(v15910, v15910, v15908 * v15908));
                                                    float v15937 = rsqrt(max(mad(v15931, v15931, mad(v15922, v15922, v15913 * v15913)), 1.1754944e-38f));
                                                    float v15939 = rsqrt(max(v15935, 1.1754944e-38f));
                                                    float v15940 = v15934 * v15916;
                                                    float v15942 = v15934 * v15906;
                                                    float v15944 = v15934 * v15926;
                                                    float v15946 = f16tof32(asuint(v15896.w) >> 16u);
                                                    float v15948 = v15937 * v15931;
                                                    float v15950 = v15937 * v15922;
                                                    float v15952 = v15937 * v15913;
                                                    float v15964 = mad(v15950, v15944, -(v15948 * v15940));
                                                    float v15967 = mad(v15948, v15942, -(v15952 * v15944));
                                                    float v15970 = mad(v15952, v15940, -(v15950 * v15942));
                                                    [branch] if ((asuint(v15888.z) & 131072u) != 0u) { // 15872
                                                        p16162 = 0.0;
                                                    } else {
                                                        float p16145;
                                                        uint v15975 = min((v15874 + 24u) + v15876, 0x7fffffc0u);
                                                        float v15976 = t0.Load<float>(v15975);
                                                        float v15982 = select((1u & (asuint(v15976) >> 20u)) == 1u, 0.0, 1.0);
                                                        [branch] if ((asuint(v15976) & 0x1000000u) == 0u) { // 15972
                                                            p16145 = v15982;
                                                        } else {
                                                            float p16133;
                                                            float v15989 = t0.Load<float>(min((v15874 + 60u) + v15876, 0x7fffffc0u));
                                                            [branch] if (asuint(v15989) < 0x1000000u) { // 15985
                                                                p16133 = 1.0;
                                                            } else {
                                                                uint v15995 = asuint(v15989) >> 24u;
                                                                float4 v15999 = t0.Load<float4>(min((v15874 + 160u) + v15876, 0x7fffffc0u));
                                                                float v16004 = -v15908;
                                                                float v16006 = -v15910;
                                                                float v16008 = -v15928;
                                                                float v16011 = saturate(mad(v16008, v15999.z, mad(v16006, v15999.x, v16004 * v15999.y)) + v15999.w);
                                                                float v16012 = v16011 * v16011;
                                                                [branch] if (v15995 < 2u) { // 15993
                                                                    p16133 = v16012;
                                                                } else {
                                                                    float v16125, p16073, p16108, p16109, p16110, p16111;
                                                                    uint p16071, p16072;
                                                                    float4 v16023 = t0.Load<float4>(min(v15874 | 192u, v15878) + v15877);
                                                                    float4 v16030 = t0.Load<float4>(min(v15874 | 224u, v15878) + v15877);
                                                                    float4 v16037 = t0.Load<float4>(min(v15874 | 256u, v15878) + v15877);
                                                                    float4 v16044 = t0.Load<float4>(min(v15874 | 288u, v15878) + v15877);
                                                                    float4 v16051 = t0.Load<float4>(min(v15874 | 320u, v15878) + v15877);
                                                                    float4 v16058 = t0.Load<float4>(min(v15874 | 352u, v15878) + v15877);
                                                                    float4 v16065 = t0.Load<float4>(min(v15874 | 384u, v15878) + v15877);
                                                                    p16071 = 0u; p16072 = 1u; p16073 = v16012;
                                                                    [loop] while (true) { // 16070
                                                                        [branch] if (p16072 == 6u) { // 16070
                                                                            p16108 = v16058.x; p16109 = v16058.w; p16110 = v16058.z; p16111 = v16058.y;
                                                                        } else {
                                                                            bool v16078 = p16072 == 1u;
                                                                            bool v16083 = p16072 == 2u;
                                                                            bool v16088 = p16072 == 3u;
                                                                            bool v16093 = p16072 == 4u;
                                                                            bool v16098 = p16072 == 5u;
                                                                            p16108 = select(v16098, v16051.x, select(v16093, v16044.x, select(v16088, v16037.x, select(v16083, v16030.x, select(v16078, v16023.x, v15999.x)))));
                                                                            p16109 = select(v16098, v16051.w, select(v16093, v16044.w, select(v16088, v16037.w, select(v16083, v16030.w, select(v16078, v16023.w, v15999.w)))));
                                                                            p16110 = select(v16098, v16051.z, select(v16093, v16044.z, select(v16088, v16037.z, select(v16083, v16030.z, select(v16078, v16023.z, v15999.z)))));
                                                                            p16111 = select(v16098, v16051.y, select(v16093, v16044.y, select(v16088, v16037.y, select(v16083, v16030.y, select(v16078, v16023.y, v15999.y)))));
                                                                        }
                                                                        bool v16112 = p16072 == 7u;
                                                                        uint v16118 = p16072 + 1u;
                                                                        float v16123 = saturate(mad(v16008, select(v16112, v16065.z, p16110), mad(v16006, select(v16112, v16065.x, p16108), v16004 * select(v16112, v16065.y, p16111))) + select(v16112, v16065.w, p16109));
                                                                        v16125 = (v16123 * v16123) * p16073;
                                                                        uint v16126 = p16071 + 1u;
                                                                        [branch] if (or(v16118 >= v15995, v16126 >= 4096u)) { // 16107
                                                                            break;
                                                                        } else {
                                                                            p16071 = v16126; p16072 = v16118; p16073 = v16125;
                                                                        }
                                                                    }
                                                                    p16133 = v16125;
                                                                }
                                                            }
                                                            float v16135 = t0.Load<float>(v15975);
                                                            p16145 = v15982 * select((1u & (asuint(v16135) >> 27u)) == 1u, 1.0 - p16133, p16133);
                                                        }
                                                        float v16151 = t0.Load<float>(v15887);
                                                        p16162 = (f16tof32(32736u & (asuint(v16151) >> 17u)) * p16145) * saturate((1.0 / max(0.0001, v15747)) * f16tof32(asuint(v15896.w)));
                                                    }
                                                    float v16166 = t0.Load<float>(min((v15874 + 24u) + v15876, 0x7fffffc0u));
                                                    uint v16169 = asuint(v16166) >> 30u;
                                                    [branch] if (or(0.0 < p16162, 0.0 > p16162)) { // 16161
                                                        float p16772;
                                                        float v16179 = f16tof32(asuint(v15896.w));
                                                        float v16180 = v16179 * v16179;
                                                        float v16182 = mad(v15928, v15944, mad(v15910, v15940, v15908 * v15942));
                                                        float2 v16185 = t0.Load<float2>(min((v15874 + 56u) + v15876, 0x7fffffc0u));
                                                        float2 v16193 = t0.Load<float2>(min((v15874 + 88u) + v15876, 0x7fffffc0u));
                                                        float v16198 = f16tof32(asuint(v16185.y) & 65535u);
                                                        [branch] if (v16169 != 1u) { // 16176
                                                            [branch] if (v16169 != 0u) { // 16310
                                                                [branch] if (v16169 != 2u) { // 16339
                                                                    float p16751;
                                                                    [branch] if ((-0.0) > v16182) { // 16407
                                                                        float v16418 = -v15910;
                                                                        float v16425 = mad(-v15964, v15946, mad(v15920, -v15952, v15908));
                                                                        float v16426 = mad(v15967, v15946, mad(v15950, v15920, v15910));
                                                                        float v16427 = -v15928;
                                                                        float v16428 = mad(v16427, v15948, mad(v16418, v15950, -(v15908 * v15952)));
                                                                        float v16429 = mad(v16427, v15970, mad(v16418, v15967, -(v15908 * v15964)));
                                                                        float v16430 = mad(v15964, v15946, mad(v15952, v15920, v15908));
                                                                        float v16432 = mad(-v15970, v15946, mad(v15920, -v15948, v15928));
                                                                        bool v16433 = 0.0 <= v16428;
                                                                        float v16434 = -v16429;
                                                                        float v16435 = -v15908;
                                                                        bool v16439 = 0.0 <= v16429;
                                                                        float v16446 = -select(v16433, v15920, -v15920);
                                                                        float v16447 = mad(v16446, v15952, mad(v16434, v15964, v16435));
                                                                        float v16448 = mad(v16446, v15950, mad(v16434, v15967, v16418));
                                                                        float v16449 = mad(v16446, v15948, mad(v16434, v15970, v16427));
                                                                        float v16451 = mad(v15948, v15920, -(v15970 * v15946));
                                                                        float4 v16454 = t0.Load<float4>(v15880);
                                                                        float4 v16457 = t0.Load<float4>(v15887);
                                                                        float v16463 = rsqrt(max(mad(v16449, v16449, mad(v16448, v16448, v16447 * v16447)), 1.1754944e-38f));
                                                                        float v16465 = f16tof32(asuint(v16454.w)) * v15935;
                                                                        float v16475 = mad(v15952, v15920, -(v15964 * v15946));
                                                                        float v16476 = -v16428;
                                                                        float v16480 = mad(v16463 * v16449, v15948, mad(v16463 * v16448, v15950, (v16463 * v16447) * v15952));
                                                                        float v16484 = mad(v15950, v15920, -(v15967 * v15946));
                                                                        float v16491 = mad(-v15967, v15946, mad(v15920, -v15950, v15910));
                                                                        float v16492 = mad(v15970, v15946, mad(v15948, v15920, v15928));
                                                                        float v16495 = -select(v16439, v15946, -v15946);
                                                                        float v16496 = mad(v16495, v15964, mad(v16476, v15952, v16435));
                                                                        float v16497 = mad(v16495, v15967, mad(v16476, v15950, v16418));
                                                                        float v16498 = mad(v16495, v15970, mad(v16476, v15948, v16427));
                                                                        float v16503 = saturate(mad(select(v16433, -v16480, v16480), f16tof32(asuint(v16457.w)), f16tof32(asuint(v16457.w) >> 16u)));
                                                                        float v16510 = rsqrt(max(mad(v16498, v16498, mad(v16497, v16497, v16496 * v16496)), 1.1754944e-38f));
                                                                        float v16517 = v16451 + v15928;
                                                                        float v16519 = v15928 - v16451;
                                                                        float v16524 = mad(v16510 * v16498, v15970, mad(v16510 * v16497, v15967, (v16510 * v16496) * v15964));
                                                                        float v16525 = v16475 + v15908;
                                                                        float v16527 = rsqrt(max(mad(v16432, v16432, mad(v16491, v16491, v16425 * v16425)), 1.1754944e-38f));
                                                                        float v16528 = v16484 + v15910;
                                                                        float v16529 = v15908 - v16475;
                                                                        float v16530 = v15910 - v16484;
                                                                        float v16533 = rsqrt(max(mad(v16492, v16492, mad(v16426, v16426, v16430 * v16430)), 1.1754944e-38f));
                                                                        float v16537 = v16527 * v16491;
                                                                        float v16539 = v16527 * v16425;
                                                                        float v16540 = v16527 * v16432;
                                                                        float v16546 = saturate(mad(select(v16439, -v16524, v16524), f16tof32(asuint(v15896.z)), f16tof32(asuint(v15896.z) >> 16u)));
                                                                        float v16550 = rsqrt(max(mad(v16517, v16517, mad(v16528, v16528, v16525 * v16525)), 1.1754944e-38f));
                                                                        float v16551 = (saturate(mad(-v16465, v16465, 1.0)) * v16503) * v16546;
                                                                        float v16555 = rsqrt(max(mad(v16519, v16519, mad(v16530, v16530, v16529 * v16529)), 1.1754944e-38f));
                                                                        float v16556 = v16550 * v16528;
                                                                        float v16557 = v16550 * v16525;
                                                                        float v16558 = v16550 * v16517;
                                                                        float v16559 = v16533 * v16492;
                                                                        float v16560 = v16533 * v16426;
                                                                        float v16561 = v16533 * v16430;
                                                                        float v16565 = v16555 * v16530;
                                                                        float v16566 = v16555 * v16529;
                                                                        float v16567 = v16555 * v16519;
                                                                        float v16569 = mad(v16558, v16539, -(v16557 * v16540));
                                                                        float v16572 = mad(v16560, v16558, -(v16559 * v16556));
                                                                        float v16575 = mad(v16557, v16537, -(v16556 * v16539));
                                                                        float v16577 = mad(v16556, v16540, -(v16558 * v16537));
                                                                        float v16579 = mad(v16559, v16557, -(v16561 * v16558));
                                                                        float v16582 = mad(v16561, v16556, -(v16560 * v16557));
                                                                        float v16585 = mad(v16565, v16559, -(v16567 * v16560));
                                                                        float v16588 = mad(v16567, v16561, -(v16566 * v16559));
                                                                        float v16591 = mad(v16566, v16560, -(v16565 * v16561));
                                                                        float v16594 = mad(v16566, v16540, -(v16567 * v16539));
                                                                        float v16598 = mad(v16567, v16537, -(v16565 * v16540));
                                                                        float v16601 = mad(v16565, v16539, -(v16566 * v16537));
                                                                        float v16611 = rsqrt(max(mad(v16575, v16575, mad(v16569, v16569, v16577 * v16577)), 1.1754944e-38f));
                                                                        float v16613 = rsqrt(max(mad(v16582, v16582, mad(v16579, v16579, v16572 * v16572)), 1.1754944e-38f));
                                                                        float v16614 = v16611 * v16569;
                                                                        float v16615 = v16611 * v16577;
                                                                        float v16619 = rsqrt(max(mad(v16591, v16591, mad(v16588, v16588, v16585 * v16585)), 1.1754944e-38f));
                                                                        float v16620 = v16611 * v16575;
                                                                        float v16621 = v16613 * v16572;
                                                                        float v16622 = v16613 * v16579;
                                                                        float v16624 = v16613 * v16582;
                                                                        float v16627 = v16619 * v16585;
                                                                        float v16628 = v16619 * v16588;
                                                                        float v16630 = v16619 * v16591;
                                                                        float v16631 = rsqrt(mad(v16601, v16601, mad(v16594, v16594, v16598 * v16598)));
                                                                        float v16634 = mad(v16620, v16624, mad(v16614, v16622, v16615 * v16621));
                                                                        float v16638 = abs(v16634);
                                                                        float v16643 = select(v16598 == 0.0, 0.0, v16631 * v16598);
                                                                        float v16646 = select(v16594 == 0.0, 0.0, v16631 * v16594);
                                                                        float v16647 = mad(v16624, v16630, mad(v16622, v16628, v16621 * v16627));
                                                                        float v16652 = select(v16601 == 0.0, 0.0, v16631 * v16601);
                                                                        float v16659 = abs(v16647);
                                                                        float v16663 = sqrt(1.0 - v16638);
                                                                        float v16664 = mad(v16630, v16652, mad(v16628, v16646, v16627 * v16643));
                                                                        float v16666 = mad(v16652, v16620, mad(v16646, v16614, v16643 * v16615));
                                                                        float v16667 = mad(mad(mad(mad(mad(-0.0043601324, v16638, 0.019467467), v16638, -0.045130268), v16638, 0.08797309), v16638, -0.21453293), v16638, 1.5707964);
                                                                        float v16669 = abs(v16664);
                                                                        float v16672 = abs(v16666);
                                                                        float v16685 = sqrt(1.0 - v16659);
                                                                        float v16686 = mad(mad(mad(mad(mad(-0.0043601324, v16659, 0.019467467), v16659, -0.045130268), v16659, 0.08797309), v16659, -0.21453293), v16659, 1.5707964);
                                                                        float v16689 = sqrt(1.0 - v16669);
                                                                        float v16694 = mad(mad(mad(mad(mad(-0.0043601324, v16669, 0.019467467), v16669, -0.045130268), v16669, 0.08797309), v16669, -0.21453293), v16669, 1.5707964);
                                                                        float v16703 = sqrt(1.0 - v16672);
                                                                        float v16711 = mad(mad(mad(mad(mad(-0.0043601324, v16672, 0.019467467), v16672, -0.045130268), v16672, 0.08797309), v16672, -0.21453293), v16672, 1.5707964);
                                                                        p16751 = (((((v16193.x * p16162) * saturate(mad(v15935, v16198, v16185.x))) * mad(-2.0, v16503, 3.0)) * mad(v16546, -2.0, 3.0)) * (v16551 * v16551)) * max(0.0, ((((-6.2831855) + select((-0.0) > v16634, v16667 * v16663, mad(-v16667, v16663, 3.1415927))) + select((-0.0) > v16647, v16686 * v16685, mad(-v16686, v16685, 3.1415927))) + select((-0.0) > v16664, v16694 * v16689, mad(-v16694, v16689, 3.1415927))) + select((-0.0) > v16666, v16711 * v16703, mad(-v16711, v16703, 3.1415927)));
                                                                    } else {
                                                                        p16751 = 0.0;
                                                                    }
                                                                    p16772 = p16751;
                                                                } else {
                                                                    float v16342 = v15946 * v15942;
                                                                    float v16344 = v15946 * v15940;
                                                                    float v16345 = v15946 * v15944;
                                                                    float4 v16350 = t0.Load<float4>(v15880);
                                                                    float v16357 = -(0.5 * v15946);
                                                                    float v16358 = mad(v15942, v16357, v16350.y);
                                                                    float v16360 = mad(v15940, v16357, v16350.x);
                                                                    float v16361 = mad(v15944, v16357, v16350.z);
                                                                    float v16371 = mad(v15601 - v16361, v16345, mad(v15599 - v16360, v16344, (v15587 - v16358) * v16342));
                                                                    float v16376 = saturate(select(v16371 == 0.0, 0.0, v16371 * (1.0 / mad(v16345, v16345, mad(v16344, v16344, v16342 * v16342)))));
                                                                    float v16377 = mad(v16376, v16344, v16360 - v15599);
                                                                    float v16380 = mad(v16376, v16342, v16358 - v15587);
                                                                    float v16384 = mad(v16376, v16345, v16361 - v15601);
                                                                    float v16386 = mad(v16384, v16384, mad(v16377, v16377, v16380 * v16380));
                                                                    float v16388 = v16386 * f16tof32(asuint(v16350.w));
                                                                    float v16391 = saturate(mad(-v16388, v16388, 1.0));
                                                                    p16772 = (v16193.x * select(v16180 == 0.0, 0.0, v16180 * (1.0 / (v16386 + v15751)))) * (((v16391 * v16391) * p16162) * saturate(mad(v16198, v16386, v16185.x)));
                                                                }
                                                            } else {
                                                                float v16320 = t0.Load<float>(min((v15874 + 12u) + v15876, 0x7fffffc0u));
                                                                float v16326 = f16tof32(asuint(v16320)) * v15935;
                                                                float v16331 = saturate(mad(-v16326, v16326, 1.0));
                                                                p16772 = (v16193.x * select(v16180 == 0.0, 0.0, (1.0 / (v15935 + v15751)) * v16180)) * (((v16331 * v16331) * p16162) * saturate(mad(v15935, v16198, v16185.x)));
                                                            }
                                                        } else {
                                                            float v16203 = mad(v15942, v16182, -v15908);
                                                            float v16205 = mad(v15940, v16182, -v15910);
                                                            float v16208 = mad(v15944, v16182, -v15928);
                                                            float v16227 = saturate(max(0.0, (-v16182) + (-f16tof32(asuint(v16193.y) >> 16u))) * f16tof32(asuint(v16193.y)));
                                                            float4 v16231 = t0.Load<float4>(v15880);
                                                            float4 v16234 = t0.Load<float4>(v15887);
                                                            float2 v16239 = t0.Load<float2>(min((v15874 + 64u) + v15876, 0x7fffffc0u));
                                                            float v16249 = f16tof32(asuint(v16231.w)) * v15935;
                                                            float v16254 = f16tof32(asuint(v16239.y) >> 16u);
                                                            float v16261 = saturate(mad(saturate(mad(-v15944, v15939 * v15928, mad(v15940, -(v15939 * v15910), -(v15942 * (v15939 * v15908))))), f16tof32(asuint(v16234.w)), f16tof32(asuint(v16234.w) >> 16u)));
                                                            float v16265 = saturate(mad(-v16249, v16249, 1.0));
                                                            float v16266 = 0.003921569 * ((float)(asuint(v16239.x) >> 24u));
                                                            float v16270 = -v16261;
                                                            float v16272 = v16261 * v16261;
                                                            float v16275 = mad(v16266, v15942, v15908);
                                                            float v16276 = mad(v16266, v15940, v15910);
                                                            float v16277 = mad(v16266, v15944, v15928);
                                                            float v16287 = saturate(mad((v16227 * v16227) * (f16tof32(asuint(v16239.y)) + (-v16254)), mad(v16227, -2.0, 3.0), v16254) * sqrt(mad(v16208, v16208, mad(v16205, v16205, v16203 * v16203))));
                                                            p16772 = (v16193.x * select(v16180 == 0.0, 0.0, v16180 * (1.0 / ((v16180 + v15751) + mad(v16277, v16277, mad(v16276, v16276, v16275 * v16275)))))) * ((((((v16265 * v16265) * p16162) * saturate(mad(v15935, v16198, v16185.x))) * v16261) * mad(v16272 * v16272, mad(v16270, v16261, mad(v16270, v16261, 3.0)), mad(v16261, v16270, v16261))) * mad(-(v16287 * v16287), mad(v16287, -2.0, 3.0), 1.0));
                                                        }
                                                        float v16773 = t0.Load<float>(v15887);
                                                        float4 v16781 = t3.Load<float4>(((asuint(v16773) & 511u) << 4u) + ((v4.y >> 22u) & 12u));
                                                        p16808 = v16781.z * v16781.w; p16812 = p16772; p16813 = v16781.y * v16781.w; p16814 = v16781.x * v16781.w;
                                                    } else {
                                                        p16808 = 0.0; p16812 = 0.0; p16813 = 0.0; p16814 = 0.0;
                                                    }
                                                    bool v16816 = 0.0 < p16812;
                                                    float v16817 = 0.07957747 * p16812;
                                                    p16836 = select(v16816, mad(v16817, p16808, p15821), p15821); p16837 = select(v16816, mad(v16817, p16813, p15822), p15822);
                                                    p16838 = select(v16816, mad(v16817, p16814, p15823), p15823);
                                                } else {
                                                    p16836 = p15821; p16837 = p15822; p16838 = p15823;
                                                }
                                                [branch] if (asuint(p15824) == v15866) { // 16835
                                                    break;
                                                } else {
                                                    uint v16865 = p15820 + 1u;
                                                    [branch] if (v16865 < 4096u) { // 16863
                                                        p15820 = v16865; p15821 = p16836; p15822 = p16837; p15823 = p16838; p15824 = asfloat(v15866 ^ asuint(p15824));
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p16870 = p16836; p16871 = p16837; p16872 = p16838;
                                        }
                                        uint v16895 = p15757 + 1u;
                                        [branch] if (v16895 == 8u) { // 16869
                                            break;
                                        } else {
                                            p15757 = v16895; p15758 = p16870; p15759 = p16871; p15760 = p16872;
                                        }
                                    }
                                    p16900 = p16870; p16901 = p16871; p16902 = p16872;
                                }
                                p16930 = p16900; p16931 = p16901; p16932 = p16902;
                            }
                            float v16962 = min(150.0, p15239);
                            float v16978 = exp2(((-1.442695) * v15592) * v16962);
                            float v16981 = exp2(((-1.442695) * v15598) * v16962);
                            float v16992 = exp2(((-1.442695) * v15595) * v16962);
                            float v17006 = (select(p15576 == 0.0, 0.0, p15576 * (1.0 / v15592)) * p16932) * saturate(1.0 - v16978);
                            float v17013 = (select(p15574 == 0.0, 0.0, p15574 * (1.0 / v15598)) * p16930) * saturate(1.0 - v16981);
                            float v17016 = (select(p15575 == 0.0, 0.0, p15575 * (1.0 / v15595)) * p16931) * saturate(1.0 - v16992);
                            [branch] if (v11662) { // 16929
                                p17054 = v16978; p17055 = v16992; p17056 = v16981;
                            } else {
                                float v17023 = v807 * (-v15603);
                                float v17026 = mad(-1.3225, mad(-v17023, v17023, 1.0), 1.0);
                                float v17034 = select(0.0 <= v17026, mad(-1.15, v425, mad(1.15, v17023, sqrt(v17026)) * v15603), 0.0);
                                float v17039 = select(or(0.0 < v17034, 0.0 > v17034), 1.0, 0.0);
                                bool v17041 = v17039 == 0.0;
                                p17054 = select(v17041, 0.0, v17039 * v16978); p17055 = select(v17041, 0.0, v17039 * v16992); p17056 = select(v17041, 0.0, v17039 * v16981);
                            }
                            [branch] if (select(v890, v2085, v2082)) { // 17051
                                p17094 = p17054; p17095 = v17013; p17096 = p17055; p17097 = p17056; p17098 = v17016; p17099 = v17006;
                            } else {
                                float v17062 = 1.0 - max(0.0001, v15603 * v807);
                                float v17063 = v17062 * v17062;
                                float v17067 = mad((v17063 * v17063) * v17062, -0.98, 0.98);
                                bool v17070 = v17067 == 0.0;
                                p17094 = p17054; p17095 = select(or(v17070, v17013 == 0.0), 0.0, v17067 * v17013); p17096 = p17055; p17097 = p17056;
                                p17098 = select(or(v17070, v17016 == 0.0), 0.0, v17067 * v17016); p17099 = select(or(v17070, v17006 == 0.0), 0.0, v17067 * v17006);
                            }
                        }
                        p17184 = mad(p15155 * v11648, p17097, select(v648, mad(p17097, p15153, p17095), mad(p17095, p15155, p15153)));
                        p17185 = mad(p15156 * v11644, p17096, select(v648, mad(p17096, p15158, p17098), mad(p17098, p15156, p15158)));
                        p17186 = mad(p15154 * v11640, p17094, select(v648, mad(p17094, p15157, p17099), mad(p17099, p15154, p15157)));
                    }
                    [branch] if (v218) { // 17180
                        float v17240 = 1.0 - asfloat(v554);
                        float3 v17244 = r131.Load<float3>(328u + ((v4.y >> 4u) & 12u));
                        p17277 = mad(v17244.z + (-1.0), v17240, 1.0) * p17184; p17278 = mad(v17244.y + (-1.0), v17240, 1.0) * p17185; p17279 = mad(v17244.x + (-1.0), v17240, 1.0) * p17186;
                    } else {
                        p17277 = p17184; p17278 = p17185; p17279 = p17186;
                    }
                    p17343 = p17277; p17344 = p17278; p17345 = p17279;
                }
            }
            bool v17396 = or((v705.y & 0x400020u) == 0u, select(v890, v553, true));
            [branch] if (v17396) { // 17338
                p22953 = p17343; p22954 = p17344; p22955 = p17345;
            } else {
                float p17454, p20892, p20893, p20894, p20895, p20896, p20897, p22847, p22848, p22849, p22850, p22851, p22852;
                [branch] if (select(!(0.0 < v824), select(v646, v553, true), true)) { // 17404
                    p17454 = 1.0;
                } else {
                    uint4 v17417 = b129[33u];
                    uint4 v17420 = b129[34u];
                    uint4 v17423 = b129[179u];
                    float4 v17433 = h652.SampleLevel(s0, float2(mad(asfloat(v17417.x), v780, asfloat(v17420.x)), mad(-v790, asfloat(v17417.y), 1.0 - asfloat(v17420.y))), 0.0);
                    uint v17439 = 0x7fffffffu & asuint((1.0 / asfloat(v17423.x)) * 2.0);
                    p17454 = saturate(asfloat(select(v17439 == 0x7f800000u, v17439, asuint((1.0 / asfloat(v17423.x)) * 2.0))) * (asfloat(v17423.x) + (v775 - v17433.x)));
                }
                bool v17458 = 0.0 < v425;
                float v17461 = p632 - v635;
                bool v17463 = 0.0 < v824;
                float v17464 = v252 - asfloat(v194.x);
                float v17468 = v254 - asfloat(v194.y);
                float v17480 = max(0.0001, select(v17461 == 0.0, 0.0, v17461 * select(or(v17458, 0.0 > v425), 1.0 / v425, 0.0)));
                [branch] if ((v705.y & 32u) == 0u) { // 17450
                    p20892 = 0.0; p20893 = 1.0; p20894 = 1.0; p20895 = 1.0; p20896 = 0.0; p20897 = 0.0;
                } else {
                    float p20582, p20583, p20586, p20587, p20589, p20590, p20842, p20843, p20845, p20846, p20847, p20848;
                    float v17492 = sqrt(mad(v256, v256, mad(v252, v252, v254 * v254)));
                    uint4 v17494 = b129[183u];
                    float v17507 = saturate(mad(v17492, asfloat(v17494.z), asfloat(v17494.w))) * saturate(mad(v548, asfloat(v17494.x), asfloat(v17494.y)));
                    bool v17512 = and(v645, v643);
                    bool v17517 = or(0.0 == v17507, and(v17463, v17512));
                    [branch] if (v17517) { // 17485
                        p20582 = 1.0; p20583 = 0.0; p20586 = 1.0; p20587 = 1.0; p20589 = 0.0; p20590 = 0.0;
                    } else {
                        float p17546, p17547, p17548, p17549, p17652, p17653;
                        [branch] if (select(v17512, false, true)) { // 17525
                            p17546 = v252; p17547 = v254; p17548 = asfloat(select(v17463, asuint(v17480), asuint(v548))); p17549 = v256;
                        } else {
                            p17546 = mad(v17480, v413, v252); p17547 = mad(v17480, v415, v254); p17548 = v548; p17549 = mad(v17480, v425, v256);
                        }
                        float v17557 = mad(v425, v425, mad(v413, v413, v415 * v415));
                        float v17560 = 4.0 * v17557;
                        float2 v17565 = t2.Load<float2>(600u + v171);
                        uint4 v17568 = b129[62u];
                        uint4 v17572 = b129[145u];
                        float v17576 = v17468 - v17565.y;
                        float v17577 = v17464 - v17565.x;
                        float v17580 = asfloat(v17572.z) + v635;
                        float v17583 = asfloat(v17568.x) + asfloat(v17572.z);
                        float v17590 = mad(v17580, v17580, mad(v17577, v17577, v17576 * v17576));
                        float v17592 = mad(v17580, v425, mad(v17577, v413, v17576 * v415)) * 2.0;
                        float v17599 = mad(v17592, v17592, -(v17560 * mad(-v17583, v17583, v17590)));
                        float v17605 = saturate(((sqrt(v17590) - asfloat(v17572.z)) - asfloat(v17568.x)) * asfloat(v17568.z));
                        bool v17607 = select(0.0 == v17557, false, true);
                        bool v17608 = select(0.0 > v17599, false, v17607);
                        float v17609 = sqrt(v17599);
                        float v17613 = 1.0 / (v17557 + v17557);
                        float v17617 = (-v17592) - v17609;
                        float v17618 = v17609 - v17592;
                        bool v17621 = v17613 == 0.0;
                        float v17624 = select(v17608, select(or(v17617 == 0.0, v17621), 0.0, v17617 * v17613), -1.0);
                        float v17629 = select(v17608, select(or(v17618 == 0.0, v17621), 0.0, v17618 * v17613), -1.0);
                        bool v17631 = 0.0 < v17605;
                        [branch] if (0.0 >= v17605) { // 17545
                            p17652 = max(v17624, v17629); p17653 = asfloat(v17572.w) + asfloat(v17572.w);
                        } else {
                            float v17634 = min(v17624, v17629);
                            p17652 = 0.0; p17653 = asfloat(select(0.0 > v17634, asuint(asfloat(v17572.w) + asfloat(v17572.w)), asuint(v17634)));
                        }
                        float v17661 = select(v17631, min(p17653, p17548), 0.0);
                        float v17664 = min(asfloat(select(v17631, asuint(p17548), asuint(p17652))), p17548);
                        [branch] if (select(v17661 < v17664, v17517, true)) { // 17651
                            p20582 = 1.0; p20583 = 0.0; p20586 = 1.0; p20587 = 1.0; p20589 = 0.0; p20590 = 0.0;
                        } else {
                            float p17809, p18090, p18091, p18092, p18094, p18095, p18096, p18097, p18220, p18817, p18818, p18819, p18820, p18821, p18822, p18823;
                            float p18824, p18825, p18826, p18827, p18828, p18829, p19152, p19153, p19154, p20512, p20514, p20515, p20516, p20518, p20519;
                            uint p17810, p18093;
                            float v17682 = p17547 - asfloat(v194.y);
                            float v17685 = p17546 - asfloat(v194.x);
                            float v17689 = p17549 - asfloat(v194.z);
                            float v17692 = asfloat(v17568.y) + asfloat(v17572.z);
                            float v17693 = v17682 - v17565.y;
                            float v17694 = v17685 - v17565.x;
                            float v17696 = asfloat(v17572.z) + v17689;
                            float v17706 = mad(v17696, v425, mad(v17694, v413, v17693 * v415)) * 2.0;
                            float v17711 = mad(v17706, v17706, -(v17560 * mad(-v17692, v17692, mad(v17696, v17696, mad(v17694, v17694, v17693 * v17693)))));
                            bool v17715 = select(0.0 > v17711, false, v17607);
                            float v17716 = sqrt(v17711);
                            float v17721 = (-v17706) - v17716;
                            float v17722 = v17716 - v17706;
                            bool v17725 = v17613 == 0.0;
                            float v17728 = select(v17715, select(or(v17721 == 0.0, v17725), 0.0, v17721 * v17613), -1.0);
                            float v17733 = select(v17715, select(or(v17722 == 0.0, v17725), 0.0, v17722 * v17613), -1.0);
                            uint4 v17734 = b131[2u];
                            float v17741 = mad(0.001, v17682, -asfloat(v17734.z));
                            float v17748 = mad(0.001, v17685, -asfloat(v17734.y));
                            float v17753 = asfloat(v17734.x) + mad(0.001, v17689, -asfloat(v17734.w));
                            float v17757 = mad(v17753, v425, mad(v17748, v413, v17741 * v415)) * 2.0;
                            float v17763 = mad(v17757, v17757, -(v17560 * mad(-asfloat(v17734.x), asfloat(v17734.x), mad(v17753, v17753, mad(v17748, v17748, v17741 * v17741)))));
                            bool v17766 = select(0.0 > v17763, false, v17607);
                            float v17767 = sqrt(v17763);
                            float v17772 = (-v17757) - v17767;
                            float v17773 = v17767 - v17757;
                            bool v17776 = v17613 == 0.0;
                            float v17785 = 1000.0 * select(v17766, select(or(v17772 == 0.0, v17776), 0.0, v17772 * v17613), -1.0);
                            float v17788 = 1000.0 * select(v17766, select(or(v17773 == 0.0, v17776), 0.0, v17773 * v17613), -1.0);
                            bool v17792 = and(0.0 < v17788, 0.0 < v17785);
                            [branch] if (select(v17792, v17517, true)) { // 17680
                                p17809 = v17788;
                            } else {
                                float v17798 = r132.Load<float>(56u + ((v4.y >> 6u) & 12u));
                                bool v17800 = v17798 < v17664;
                                p17809 = select(v17800, min(min(v17664, v17785), v17788), v17788); p17810 = select(v17800, 0u, 1u);
                            }
                            bool v17813 = 0u != select(select(v17792, false, true), 1u, p17810);
                            float v17822 = rsqrt(v17557);
                            uint4 v17823 = b129[73u];
                            uint4 v17827 = b129[128u];
                            uint4 v17829 = b131[11u];
                            uint4 v17833 = b131[12u];
                            uint4 v17835 = b131[14u];
                            float v17840 = min(asfloat(v17827.z), select(v17813, select(select(0.0 < v17728, v17813, 0.0 < v17733), min(v17664, max(v17728, v17733)), 0.0), p17809));
                            float v17842 = v17840 - v17661;
                            float v17850 = min(max(1e-06f, v17842 * (1.0 / max(1.0, round(0.005 * v17842)))), max(0.01, v17842));
                            float v17852 = min(mad(0.5, v17850, v17661), v17840);
                            float v17853 = mad(v17852, v415, v17682);
                            float v17855 = mad(v17852, v413, v17685);
                            float v17858 = mad(v17852, v425, v17689);
                            float v17861 = v17853 - v17565.y;
                            float v17862 = v17855 - v17565.x;
                            float v17863 = asfloat(v17572.z) + v17858;
                            float v17875 = saturate(asfloat(v17835.x) * v17661);
                            float v17886 = sqrt(mad(v17863, v17863, mad(v17862, v17862, v17861 * v17861)));
                            float v17890 = asfloat(v17829.w) * (asfloat(v17829.z) - v17875);
                            float v17893 = min(max(mad(asfloat(v17823.z), select(v425 == 0.0, 0.0, v17822 * v425), mad(asfloat(v17823.x), select(v413 == 0.0, 0.0, v17822 * v413), asfloat(v17823.y) * select(v761, 0.0, v17822 * v415))), -1.0), 1.0);
                            float v17895 = v17886 - asfloat(v17572.z);
                            float v17901 = asfloat(v17829.z) * v17875;
                            float v17912 = 1.0 - asfloat(v17829.z);
                            float v17929 = exp2(log2(saturate(0.00025 * v17895)) * 0.5);
                            uint v17934 = v4.y & 12u;
                            float v17936 = r129.Load<float>(1756u + v17934);
                            float4 v17939 = t16.SampleLevel(s2, float2(v17929, 0.375), 0.0);
                            float4 v17948 = t16.SampleLevel(s2, float2(v17929, 0.125), 0.0);
                            float4 v17957 = t16.SampleLevel(s2, float2(v17929, 0.625), 0.0);
                            float v17968 = asfloat(v17829.y) + (-1.0);
                            uint4 v17971 = b129[72u];
                            float v17977 = asfloat(v17833.y) - asfloat(v17833.x);
                            float v17981 = mad(v17977, saturate(mad(v17886, asfloat(v17835.y), asfloat(v17835.z))), asfloat(v17833.x)) * mad(v17968, saturate(select(select(asfloat(v17829.z) > v17875, false, true), mad(((-1.0) + v17875) * v17912, 1.0 / ((1.000001 - v17875) - v17890), 1.0), select(v17901 == 0.0, 0.0, v17901 * (1.0 / (v17890 + v17875))))), 1.0);
                            float v17984 = v17939.z * v17981;
                            float v17986 = v17939.y * v17981;
                            float v17990 = v17939.x * v17981;
                            float v18000 = v17957.z * v17981;
                            float v18003 = max(max(v17990, v17986), v17984);
                            float v18006 = v17957.y * v17981;
                            float v18009 = v17957.x * v17981;
                            [branch] if (select(v17936 > v17858, v17517, true)) { // 17808
                                p18090 = v18009; p18091 = v18000; p18092 = v18006; p18093 = 0x3f800000u; p18094 = 0.0; p18095 = 0.0; p18096 = 0.0; p18097 = 0.0;
                            } else {
                                uint4 v18021 = b129[33u];
                                uint4 v18024 = b129[34u];
                                float4 v18035 = t22.SampleLevel(s0, float2(mad(asfloat(v18021.x), v17855, asfloat(v18024.x)), mad(-asfloat(v18021.y), v17853, 1.0 - asfloat(v18024.y))), 0.0);
                                uint4 v18039 = b129[167u];
                                uint4 v18041 = b129[179u];
                                float v18046 = v18035.x - v17858;
                                float v18053 = saturate(select(v18046 == 0.0, 0.0, v18046 * (1.0 / ((1e-07f) + asfloat(v18039.w))))) * v18035.z;
                                uint v18057 = select(v17858 < (v18035.y - asfloat(v18041.x)), 0u, 0x3f800000u);
                                [branch] if (0.0 < v18053) { // 18020
                                    uint4 v18061 = b129[51u];
                                    uint4 v18065 = b129[57u];
                                    float v18070 = asfloat(v18061.z) * v18053;
                                    float v18073 = asfloat(v18061.y) * v18053;
                                    float v18076 = asfloat(v18061.x) * v18053;
                                    p18090 = mad(asfloat(v18065.x), v18053, v18009); p18091 = mad(asfloat(v18065.z), v18053, v18000); p18092 = mad(asfloat(v18065.y), v18053, v18006); p18093 = v18057;
                                    p18094 = v18076; p18095 = v18073; p18096 = v18070; p18097 = max(max(v18076, v18073), v18070);
                                } else {
                                    p18090 = v18009; p18091 = v18000; p18092 = v18006; p18093 = v18057; p18094 = 0.0; p18095 = 0.0; p18096 = 0.0; p18097 = 0.0;
                                }
                            }
                            float v18099 = 1.0 / asfloat(v17568.x);
                            uint4 v18101 = b129[50u];
                            uint4 v18105 = b129[132u];
                            uint4 v18108 = b129[63u];
                            uint4 v18110 = b129[66u];
                            uint4 v18114 = b129[67u];
                            uint4 v18118 = b129[56u];
                            float v18131 = saturate(((-(v17895 - asfloat(v18114.x))) * asfloat(v18114.y)) + 1.0);
                            float v18138 = saturate(((-(v17895 - asfloat(v18110.x))) * asfloat(v18110.y)) + 1.0);
                            float v18146 = mad(asfloat(v18114.z), (v18131 * v18131) * v18131, asfloat(v18110.z) * ((v18138 * v18138) * v18138));
                            float v18171 = -v17895;
                            float v18176 = saturate(select(v18171 == 0.0, 0.0, v18171 * v18099) + 1.0);
                            float4 v18183 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v18105.z), v18176, v17855), asfloat(v18108.x), 0.5), mad(mad(asfloat(v18105.w), v18176, v17853), asfloat(v18108.x), 0.5)), 0.0);
                            [branch] if (select(or(0.0 < v18183.x, 0.0 > v18183.x), v17517, true)) { // 18187
                                p18220 = 0.0;
                            } else {
                                uint4 v18198 = b129[131u];
                                uint4 v18200 = b129[169u];
                                float v18205 = saturate((v17895 - asfloat(v17568.x)) * asfloat(v17568.z)) - ((-0.05) + asfloat(v18198.w));
                                p18220 = asfloat(v18200.w) * (saturate(select((-v18205) == 0.0, 0.0, (-20.0) * v18205) + 1.0) * v18183.x);
                            }
                            float v18221 = asfloat(v194.y) + v17853;
                            float v18224 = asfloat(v194.x) + v17855;
                            float v18227 = asfloat(v194.z) + v17858;
                            uint4 v18232 = b128[1442u];
                            uint4 v18235 = b129[52u];
                            uint4 v18239 = b129[58u];
                            float v18257 = 1.0 / (asfloat(v18232.y) * 0.5);
                            float v18269 = mad(asfloat(v18239.x), p18220, mad(asfloat(v18118.x), v18146, p18090));
                            float v18272 = mad(asfloat(v18239.y), p18220, mad(asfloat(v18118.y), v18146, p18092));
                            float v18275 = mad(asfloat(v18239.z), p18220, mad(asfloat(v18118.z), v18146, p18091));
                            float v18277 = (max(max(asfloat(v18101.x) * v18146, asfloat(v18101.y) * v18146), asfloat(v18101.z) * v18146) + p18097) + max(max(asfloat(v18235.x) * p18220, asfloat(v18235.y) * p18220), asfloat(v18235.z) * p18220);
                            float v18287 = v18277 + v18003;
                            float v18295 = saturate(mad(select(v18224 == 0.0, 0.0, v18224 * v18257), 0.5, 0.5));
                            float v18299 = saturate(mad(select(v18221 == 0.0, 0.0, v18221 * v18257), 0.5, 0.5));
                            float v18303 = saturate(mad(select(v18227 == 0.0, 0.0, v18227 * v18257), 0.5, 0.5));
                            [branch] if (select(and(0.0 < v18303, and(0.0 < v18299, 0.0 < v18295)), v17517, true)) { // 18217
                                p18817 = v18269; p18818 = v18275; p18819 = v18272; p18820 = v17984; p18821 = v17986; p18822 = v17990;
                                p18823 = mad(asfloat(v18235.x), p18220, mad(asfloat(v18101.x), v18146, p18094)); p18824 = mad(asfloat(v18235.y), p18220, mad(asfloat(v18101.y), v18146, p18095));
                                p18825 = mad(asfloat(v18235.z), p18220, mad(asfloat(v18101.z), v18146, p18096)); p18826 = mad(asfloat(v17971.y), v18277, asfloat(v17971.x) * v18003); p18827 = 0.0;
                                p18828 = v18287; p18829 = v18287;
                            } else {
                                [branch] if (select(and(1.0 > v18303, and(1.0 > v18299, 1.0 > v18295)), v17517, true)) { // 18320
                                    p18817 = v18269; p18818 = v18275; p18819 = v18272; p18820 = v17984; p18821 = v17986; p18822 = v17990;
                                    p18823 = mad(asfloat(v18235.x), p18220, mad(asfloat(v18101.x), v18146, p18094)); p18824 = mad(asfloat(v18235.y), p18220, mad(asfloat(v18101.y), v18146, p18095));
                                    p18825 = mad(asfloat(v18235.z), p18220, mad(asfloat(v18101.z), v18146, p18096)); p18826 = mad(asfloat(v17971.y), v18277, asfloat(v17971.x) * v18003); p18827 = 0.0;
                                    p18828 = v18287; p18829 = v18287;
                                } else {
                                    uint p18367;
                                    float p18368, p18369, p18370, p18371, p18372, p18373, p18374, p18375, p18376, p18377, p18378, p18379, p18380, p18786, p18787, p18788;
                                    float p18789, p18790, p18791, p18792, p18793, p18794, p18795, p18796, p18797, p18798;
                                    float v18347 = asfloat(v18232.x) + (-1.0);
                                    uint v18358 = (uint)min(v18347, (float)((uint)(asfloat(v18232.x) * v18295)));
                                    uint v18360 = (uint)min(v18347, (float)((uint)(asfloat(v18232.x) * v18299)));
                                    uint v18362 = (uint)(min(v18347, (float)((uint)(asfloat(v18232.x) * v18303))) * 2.0);
                                    p18367 = 0u; p18368 = v18269; p18369 = v18275; p18370 = v18272; p18371 = v17984; p18372 = v17986; p18373 = v17990;
                                    p18374 = mad(asfloat(v18235.x), p18220, mad(asfloat(v18101.x), v18146, p18094)); p18375 = mad(asfloat(v18235.y), p18220, mad(asfloat(v18101.y), v18146, p18095));
                                    p18376 = mad(asfloat(v18235.z), p18220, mad(asfloat(v18101.z), v18146, p18096)); p18377 = mad(asfloat(v17971.y), v18277, asfloat(v17971.x) * v18003); p18378 = 0.0;
                                    p18379 = v18287; p18380 = v18287;
                                    [loop] while (true) { // 18366
                                        uint4 v18395 = t9.Load(uint4(v18358, v18360, p18367 + v18362, 0u));
                                        [branch] if (v18395.x == 0u) { // 18366
                                            p18786 = p18368; p18787 = p18369; p18788 = p18370; p18789 = p18371; p18790 = p18372; p18791 = p18373; p18792 = p18374; p18793 = p18375; p18794 = p18376; p18795 = p18377;
                                            p18796 = p18378; p18797 = p18379; p18798 = p18380;
                                        } else {
                                            uint4 v18482;
                                            float v18634, v18758, v18764, v18767, v18770, p18410, p18411, p18412, p18413, p18414, p18415, p18416, p18417, p18418, p18419, p18420;
                                            float p18421, p18422, p18732, p18733, p18734, p18735, p18736, p18737, p18738, p18739, p18740, p18741, p18742, p18743;
                                            uint p18409, p18423, p18612, p18613, p18614;
                                            uint v18407 = p18367 << 5u;
                                            p18409 = 0u; p18410 = p18368; p18411 = p18369; p18412 = p18370; p18413 = p18371; p18414 = p18372; p18415 = p18373; p18416 = p18374; p18417 = p18375; p18418 = p18376;
                                            p18419 = p18377; p18420 = p18378; p18421 = p18379; p18422 = p18380; p18423 = v18395.x;
                                            [loop] while (true) { // 18408
                                                uint v18452 = firstbitlow(p18423);
                                                uint v18453 = v18452 + v18407;
                                                uint v18455 = v18453 * 9u;
                                                float4 v18459 = t7[min((v18453 << 1u) | 1u, 0x7ffffffu)];
                                                uint v18469 = v18455 + 1443u;
                                                uint v18470 = v18469 << 4u;
                                                uint v18471 = v18455 + 1448u;
                                                uint4 v18473 = b128[v18469 & 0xfffffffu];
                                                uint4 v18477 = b128[(v18470 + 4u) >> 4u];
                                                v18482 = b128[(v18470 + 16u) >> 4u];
                                                uint v18484 = v18471 << 4u;
                                                uint4 v18487 = b128[(v18484 + 4u) >> 4u];
                                                uint4 v18492 = b128[(v18484 + 16u) >> 4u];
                                                uint4 v18497 = b128[(v18484 + 32u) >> 4u];
                                                uint4 v18502 = b128[(v18484 + 48u) >> 4u];
                                                float v18506 = v18224 - asfloat(v18473.x);
                                                float v18509 = v18221 - asfloat(v18477.y);
                                                float v18511 = v18227 - asfloat(v18477.z);
                                                float v18532 = mad(asfloat(v18497.z), v18511, mad(asfloat(v18492.z), v18509, asfloat(v18487.z) * v18506));
                                                float v18534 = mad(asfloat(v18497.y), v18511, mad(asfloat(v18492.y), v18509, asfloat(v18487.y) * v18506));
                                                uint v18535 = 1u << (v18452 & 31u);
                                                float v18541 = mad(-asfloat(v18502.z), v18534, mad(asfloat(v18502.y), v18532, 1.0));
                                                float v18552 = sqrt(mad(4.0 * v18534, asfloat(select(or(asfloat(v18502.z) < 0.0, asfloat(v18502.z) > 0.0), v18502.z, 0x38d1b717u)), v18541 * v18541)) - v18541;
                                                float v18555 = select(v18552 == 0.0, 0.0, v18552 * (1.0 / (asfloat(select(or(asfloat(v18502.z) < 0.0, asfloat(v18502.z) > 0.0), v18502.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v18502.z) < 0.0, asfloat(v18502.z) > 0.0), v18502.z, 0x38d1b717u)))));
                                                float v18560 = select(v18532 == 0.0, 0.0, v18532 * (1.0 / mad(v18555, asfloat(v18502.z), 1.0)));
                                                uint4 v18564 = b128[v18471 & 0xfffffffu];
                                                float v18575 = mad(asfloat(v18497.x), v18511, mad(asfloat(v18492.x), v18509, asfloat(v18564.x) * v18506));
                                                float v18583 = select(v18575 == 0.0, 0.0, v18575 * (1.0 / mad(asfloat(v18502.x), v18560, mad(v18555, asfloat(v18502.w), 1.0))));
                                                [branch] if (((v18482.w >> 2u) & 1u) != 1u) { // 18585
                                                    uint v18607 = select(1.0 > sqrt(mad(v18583, v18583, mad(v18560, v18560, v18555 * v18555))), 0x3f800000u, 0u);
                                                    p18612 = v18607; p18613 = v18607; p18614 = v18607;
                                                } else {
                                                    p18612 = select(abs(v18560) < 1.0, 0x3f800000u, 0u); p18613 = select(abs(v18555) < 1.0, 0x3f800000u, 0u); p18614 = select(abs(v18583) < 1.0, 0x3f800000u, 0u);
                                                }
                                                uint4 v18625 = b128[(((v18455 + 1447u) << 4u) | 12u) >> 4u];
                                                v18634 = (((0.003921569 * asfloat(p18614)) * asfloat(p18613)) * asfloat(p18612)) * ((float)(v18625.w & 255u));
                                                bool v18644 = v18634 == 0.0;
                                                float v18647 = select(or(v18644, v18459.z == 0.0), 0.0, v18634 * v18459.z);
                                                float v18654 = select(or(v18644, v18459.y == 0.0), 0.0, v18634 * v18459.y);
                                                float v18661 = select(or(v18644, v18459.x == 0.0), 0.0, v18634 * v18459.x);
                                                [branch] if ((v18482.w & 3u) == 0u) { // 18611
                                                    p18732 = p18413; p18733 = p18414; p18734 = p18415; p18735 = p18416; p18736 = p18417; p18737 = p18418; p18738 = v18661; p18739 = v18654; p18740 = v18647; p18741 = 0.0;
                                                    p18742 = 0.0; p18743 = 0.0;
                                                } else {
                                                    float v18665 = 1.0 - v18634;
                                                    float v18666 = v18661 - p18410;
                                                    float v18667 = v18654 - p18412;
                                                    float v18668 = v18647 - p18411;
                                                    float v18670 = 0.0 - p18422;
                                                    float v18672 = 0.0 - p18419;
                                                    float v18679 = 0.0 - p18421;
                                                    float v18680 = -v18634;
                                                    p18732 = v18665 * p18413; p18733 = v18665 * p18414; p18734 = v18665 * p18415; p18735 = mad(v18680, p18416, p18416); p18736 = mad(v18680, p18417, p18417);
                                                    p18737 = mad(v18680, p18418, p18418); p18738 = select(or(v18666 == 0.0, v18644), 0.0, v18666 * v18634); p18739 = select(or(v18667 == 0.0, v18644), 0.0, v18667 * v18634);
                                                    p18740 = select(or(v18668 == 0.0, v18644), 0.0, v18668 * v18634); p18741 = select(or(v18672 == 0.0, v18644), 0.0, v18672 * v18634);
                                                    p18742 = select(or(v18670 == 0.0, v18644), 0.0, v18670 * v18634); p18743 = select(or(v18679 == 0.0, v18644), 0.0, v18679 * v18634);
                                                }
                                                v18758 = p18411 + p18740;
                                                v18764 = p18412 + p18739;
                                                v18767 = p18410 + p18738;
                                                v18770 = p18743 + p18421;
                                                [branch] if (p18423 == v18535) { // 18731
                                                    break;
                                                } else {
                                                    uint v18781 = p18409 + 1u;
                                                    [branch] if (v18781 < 4096u) { // 18779
                                                        p18409 = v18781; p18410 = v18767; p18411 = v18758; p18412 = v18764; p18413 = p18732; p18414 = p18733; p18415 = p18734; p18416 = p18735; p18417 = p18736; p18418 = p18737;
                                                        p18419 = p18419 + p18741; p18420 = mad(mad(0.032258064 * ((-1.0) + p18420), (float)((v18482.w >> 8u) & 31u), 1.0 - p18420), v18634, p18420); p18421 = v18770;
                                                        p18422 = p18422 + p18742; p18423 = v18535 ^ p18423;
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p18786 = v18767; p18787 = v18758; p18788 = v18764; p18789 = p18732; p18790 = p18733; p18791 = p18734; p18792 = p18735; p18793 = p18736; p18794 = p18737;
                                            p18795 = p18419 + p18741; p18796 = mad(mad(0.032258064 * ((-1.0) + p18420), (float)((v18482.w >> 8u) & 31u), 1.0 - p18420), v18634, p18420); p18797 = v18770;
                                            p18798 = p18422 + p18742;
                                        }
                                        uint v18811 = p18367 + 1u;
                                        [branch] if (v18811 == 2u) { // 18785
                                            break;
                                        } else {
                                            p18367 = v18811; p18368 = p18786; p18369 = p18787; p18370 = p18788; p18371 = p18789; p18372 = p18790; p18373 = p18791; p18374 = p18792; p18375 = p18793; p18376 = p18794;
                                            p18377 = p18795; p18378 = p18796; p18379 = p18797; p18380 = p18798;
                                        }
                                    }
                                    p18817 = p18786; p18818 = p18787; p18819 = p18788; p18820 = p18789; p18821 = p18790; p18822 = p18791; p18823 = p18792; p18824 = p18793; p18825 = p18794; p18826 = p18795;
                                    p18827 = p18796; p18828 = p18797; p18829 = p18798;
                                }
                            }
                            bool v18842 = 0.0 < p18828;
                            float v18843 = 1.0 / p18828;
                            uint v18860 = select(v18842, asuint(select(p18829 == 0.0, 0.0, v18843 * p18829)), 0x3f800000u);
                            [branch] if (select(0.0 == p18827, v17517, true)) { // 18816
                                p19152 = 0.0; p19153 = 0.0; p19154 = 0.0;
                            } else {
                                float p18940, p18941, p18942, p18943;
                                uint4 v18869 = b130[33u];
                                uint4 v18874 = b130[34u];
                                uint4 v18879 = b130[35u];
                                float v18903 = asfloat(v18869.w) + mad(asfloat(v18869.z), v18227, mad(asfloat(v18869.y), v18221, asfloat(v18869.x) * v18224));
                                float v18905 = asfloat(v18874.w) + mad(asfloat(v18874.z), v18227, mad(asfloat(v18874.y), v18221, asfloat(v18874.x) * v18224));
                                float v18908 = mad(v18903, 2.0, -1.0);
                                float v18910 = mad(v18905, 2.0, -1.0);
                                [branch] if (or(abs(v18910) > 1.0, abs(v18908) > 1.0)) { // 18868
                                    p18940 = 1.0; p18941 = 0.0; p18942 = 0.0; p18943 = 0.0;
                                } else {
                                    float4 v18926 = t20.SampleLevel(s2, float2(v18903, v18905), 1.0);
                                    p18940 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v18908)), asfloat(0x7fffffffu & asuint(v18910))))); p18941 = v18926.x; p18942 = v18926.y;
                                    p18943 = v18926.z;
                                }
                                uint4 v18951 = b129[68u];
                                uint4 v18955 = b129[69u];
                                float v18961 = saturate(exp2((-1.442695) * min(p18943, max(0.0, mad(p18942, asfloat(v18879.w) + mad(asfloat(v18879.z), v18227, mad(asfloat(v18879.y), v18221, asfloat(v18879.x) * v18224)), -p18941)))) + asfloat(v18951.y));
                                float v18964 = mad(asfloat(v18951.z) - v18961, p18940, v18961);
                                float4 v18970 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v17858))), 0.0);
                                float v18977 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                float3 v18980 = t2.Load<float3>(1996u + v171);
                                float v18984 = mad(v18980.z, v18224, v18980.x);
                                float v18985 = mad(v18980.z, v18221, v18980.y);
                                float4 v18986 = t13.SampleLevel(s2, float3(v18984, v18985, 0.0), 0.0);
                                float v18993 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                float4 v18999 = t23.SampleLevel(s2, float3(v18984, v18985, 0.0), 0.0);
                                uint4 v19005 = b129[134u];
                                uint4 v19009 = b129[148u];
                                uint4 v19011 = b129[162u];
                                float v19015 = saturate(asfloat(v19005.w) * v17858);
                                uint4 v19016 = b129[161u];
                                float v19038 = asfloat(v19016.z) * asfloat(p18093);
                                float v19043 = (mad(v18993 * (0.88622755 * (v18999.x - v18986.x)), v19015, v18993 * (0.88622755 * v18986.x)) * asfloat(v18860)) * v19038;
                                float v19044 = (mad(v18993 * (0.88622755 * (v18999.y - v18986.y)), v19015, v18993 * (0.88622755 * v18986.y)) * asfloat(v18860)) * v19038;
                                float v19046 = (mad(v18993 * (0.88622755 * (v18999.z - v18986.z)), v19015, v18993 * (0.88622755 * v18986.z)) * asfloat(v18860)) * v19038;
                                float v19058 = saturate(mad(asfloat(v19009.z), max(max(p18823, p18824), p18825), -1.0) * (-2.0)) * asfloat(select(v18842, asuint(select(p18826 == 0.0, 0.0, v18843 * p18826)), asuint(p18826)));
                                float v19061 = mad(-v19058, v19058, 1.0);
                                float v19065 = r129.Load<float>(1224u + v17934);
                                float v19074 = v18964 * asfloat(p18093);
                                float v19075 = 0.07957747 * select(v19061 == 0.0, 0.0, v19061 * (1.0 / exp2(1.5 * log2(mad(-(v17893 + v17893), v19058, mad(v19058, v19058, 1.0))))));
                                float v19101 = saturate(1.3333334 * ((-0.25) + v18964));
                                float v19103 = (v17948.x * v17981) * v19101;
                                float v19104 = (v17948.y * v17981) * v19101;
                                float v19105 = (v17948.z * v17981) * v19101;
                                uint4 v19125 = b130[3u];
                                p19152 = mad(max(min(v19105, 0.0), min(max(v19105, 0.0), v19065)) * asfloat(p18093), asfloat(select(v19125.w == 0u, v18860, 0x3f800000u)), mad(mad(v18977 * ((asfloat(v18955.z) * v19074) * v18970.z), v19075, v19046), p18825, (asfloat(v19011.w) * p18820) * v19046));
                                p19153 = mad(max(min(v19104, 0.0), min(max(v19104, 0.0), v19065)) * asfloat(p18093), asfloat(select(v19125.w == 0u, v18860, 0x3f800000u)), mad(mad(v18977 * ((asfloat(v18955.y) * v19074) * v18970.y), v19075, v19044), p18824, (asfloat(v19011.w) * p18821) * v19044));
                                p19154 = mad(max(min(v19103, 0.0), min(max(v19103, 0.0), v19065)) * asfloat(p18093), asfloat(select(v19125.w == 0u, v18860, 0x3f800000u)), mad(mad(v18977 * ((asfloat(v18955.x) * v19074) * v18970.x), v19075, v19043), p18823, (asfloat(v19011.w) * p18822) * v19043));
                            }
                            float v19162 = (-1.442695) * v17850;
                            float v19170 = exp2(v19162 * p18817);
                            float v19172 = exp2(v19162 * p18819);
                            float v19175 = exp2(v19162 * p18818);
                            float v19196 = (-200.0) + (v17664 - v17661);
                            float v19201 = ((1.0 - v19175) * p19152) * (1.0 / max(1e-06f, p18818));
                            float v19204 = ((1.0 - v19170) * p19154) * (1.0 / max(1e-06f, p18817));
                            float v19207 = ((1.0 - v19172) * p19153) * (1.0 / max(1e-06f, p18819));
                            float v19210 = 200.0 + v17661;
                            [branch] if (select(0.0 < v19196, v17517, true)) { // 19138
                                p20512 = v19201; p20514 = v19175; p20515 = v19172; p20516 = v19170; p20518 = v19207; p20519 = v19204;
                            } else {
                                float p19423, p19424, p19425, p19426, p19427, p19428, p19430, p19514, p20085, p20086, p20087, p20088, p20089, p20090, p20091, p20092;
                                float p20093, p20094, p20095, p20096, p20097, p20430, p20431, p20432;
                                uint p19429;
                                float v19225 = min(v19196, max(0.01, v17840 - v19210));
                                float v19228 = saturate(asfloat(v17835.x) * v19210);
                                float v19230 = min(mad(0.5, v19225, v19210), v17840);
                                float v19231 = mad(v19230, v415, v17682);
                                float v19233 = mad(v19230, v413, v17685);
                                float v19235 = mad(v19230, v425, v17689);
                                float v19237 = v19231 - v17565.y;
                                float v19238 = v19233 - v17565.x;
                                float v19239 = asfloat(v17572.z) + v19235;
                                float v19244 = sqrt(mad(v19239, v19239, mad(v19238, v19238, v19237 * v19237)));
                                float v19246 = asfloat(v17829.w) * (asfloat(v17829.z) - v19228);
                                float v19248 = v19244 - asfloat(v17572.z);
                                float v19254 = asfloat(v17829.z) * v19228;
                                float v19263 = (-1.0) + v19228;
                                float v19284 = exp2(log2(saturate(0.00025 * v19248)) * 0.5);
                                float4 v19289 = t16.SampleLevel(s2, float2(v19284, 0.375), 0.0);
                                float4 v19294 = t16.SampleLevel(s2, float2(v19284, 0.125), 0.0);
                                float4 v19305 = t16.SampleLevel(s2, float2(v19284, 0.625), 0.0);
                                float v19315 = mad(v17977, saturate(mad(v19244, asfloat(v17835.y), asfloat(v17835.z))), asfloat(v17833.x)) * mad(v17968, saturate(select(select(asfloat(v17829.z) > v19228, false, true), mad(select(v19263 == 0.0, 0.0, v19263 * v17912), 1.0 / ((1.000001 - v19228) - v19246), 1.0), select(v19254 == 0.0, 0.0, v19254 * (1.0 / (v19246 + v19228))))), 1.0);
                                float v19316 = v19289.z * v19315;
                                float v19319 = v19289.y * v19315;
                                float v19323 = v19289.x * v19315;
                                float v19330 = v19305.z * v19315;
                                float v19333 = v19305.y * v19315;
                                float v19336 = max(max(v19323, v19319), v19316);
                                float v19338 = v19305.x * v19315;
                                [branch] if (select(v17936 > v19235, v17517, true)) { // 19221
                                    p19423 = v19330; p19424 = v19333; p19425 = v19338; p19426 = 0.0; p19427 = 0.0; p19428 = 0.0; p19429 = 0x3f800000u; p19430 = 0.0;
                                } else {
                                    uint4 v19357 = b129[33u];
                                    uint4 v19360 = b129[34u];
                                    float4 v19371 = t22.SampleLevel(s0, float2(mad(asfloat(v19357.x), v19233, asfloat(v19360.x)), mad(-asfloat(v19357.y), v19231, 1.0 - asfloat(v19360.y))), 0.0);
                                    uint4 v19375 = b129[167u];
                                    uint4 v19377 = b129[179u];
                                    float v19382 = v19371.x - v19235;
                                    float v19390 = saturate(select(v19382 == 0.0, 0.0, v19382 * (1.0 / ((1e-07f) + asfloat(v19375.w))))) * v19371.z;
                                    uint v19393 = select(v19235 < (v19371.y - asfloat(v19377.x)), 0u, 0x3f800000u);
                                    [branch] if (select(0.0 < v19390, v553, true)) { // 19356
                                        p19423 = v19330; p19424 = v19333; p19425 = v19338; p19426 = 0.0; p19427 = 0.0; p19428 = 0.0; p19429 = v19393; p19430 = 0.0;
                                    } else {
                                        uint4 v19397 = b129[51u];
                                        uint4 v19401 = b129[57u];
                                        float v19406 = asfloat(v19397.z) * v19390;
                                        float v19408 = asfloat(v19397.y) * v19390;
                                        float v19410 = asfloat(v19397.x) * v19390;
                                        p19423 = mad(asfloat(v19401.z), v19390, v19330); p19424 = mad(asfloat(v19401.y), v19390, v19333); p19425 = mad(asfloat(v19401.x), v19390, v19338); p19426 = v19410;
                                        p19427 = v19408; p19428 = v19406; p19429 = v19393; p19430 = max(max(v19410, v19408), v19406);
                                    }
                                }
                                float v19437 = saturate(((-(v19248 - asfloat(v18110.x))) * asfloat(v18110.y)) + 1.0);
                                float v19445 = saturate(((-(v19248 - asfloat(v18114.x))) * asfloat(v18114.y)) + 1.0);
                                float v19448 = mad(asfloat(v18114.z), (v19445 * v19445) * v19445, asfloat(v18110.z) * ((v19437 * v19437) * v19437));
                                float v19469 = -v19248;
                                float v19474 = saturate(select(v19469 == 0.0, 0.0, v19469 * v18099) + 1.0);
                                float4 v19481 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v18105.z), v19474, v19233), asfloat(v18108.x), 0.5), mad(mad(asfloat(v18105.w), v19474, v19231), asfloat(v18108.x), 0.5)), 0.0);
                                [branch] if (select(or(0.0 < v19481.x, 0.0 > v19481.x), v17517, true)) { // 19484
                                    p19514 = 0.0;
                                } else {
                                    uint4 v19494 = b129[131u];
                                    uint4 v19496 = b129[169u];
                                    float v19500 = saturate((v19248 - asfloat(v17568.x)) * asfloat(v17568.z)) - ((-0.05) + asfloat(v19494.w));
                                    p19514 = asfloat(v19496.w) * (saturate(select((-v19500) == 0.0, 0.0, (-20.0) * v19500) + 1.0) * v19481.x);
                                }
                                float v19519 = asfloat(v194.x) + v19233;
                                float v19521 = asfloat(v194.y) + v19231;
                                float v19523 = asfloat(v194.z) + v19235;
                                float v19525 = mad(asfloat(v18239.z), p19514, mad(asfloat(v18118.z), v19448, p19423));
                                float v19529 = mad(asfloat(v18239.y), p19514, mad(asfloat(v18118.y), v19448, p19424));
                                float v19540 = (max(max(asfloat(v18101.x) * v19448, asfloat(v18101.y) * v19448), asfloat(v18101.z) * v19448) + p19430) + max(max(asfloat(v18235.x) * p19514, asfloat(v18235.y) * p19514), asfloat(v18235.z) * p19514);
                                float v19541 = mad(asfloat(v18239.x), p19514, mad(asfloat(v18118.x), v19448, p19425));
                                float v19544 = saturate(mad(select(v19521 == 0.0, 0.0, v19521 * v18257), 0.5, 0.5));
                                float v19548 = saturate(mad(select(v19519 == 0.0, 0.0, v19519 * v18257), 0.5, 0.5));
                                float v19552 = saturate(mad(select(v19523 == 0.0, 0.0, v19523 * v18257), 0.5, 0.5));
                                float v19555 = v19540 + v19336;
                                float v19571 = mad(asfloat(v18235.x), p19514, mad(asfloat(v18101.x), v19448, p19426));
                                [branch] if (select(and(0.0 < v19552, and(0.0 < v19548, 0.0 < v19544)), v17517, true)) { // 19512
                                    p20085 = v19525; p20086 = v19529; p20087 = v19541; p20088 = v19571; p20089 = mad(asfloat(v18235.y), p19514, mad(asfloat(v18101.y), v19448, p19427));
                                    p20090 = mad(asfloat(v18235.z), p19514, mad(asfloat(v18101.z), v19448, p19428)); p20091 = v19316; p20092 = v19319; p20093 = v19323;
                                    p20094 = mad(asfloat(v17971.y), v19540, asfloat(v17971.x) * v19336); p20095 = v19555; p20096 = 0.0; p20097 = v19555;
                                } else {
                                    [branch] if (select(and(1.0 > v19552, and(1.0 > v19544, 1.0 > v19548)), v17517, true)) { // 19584
                                        p20085 = v19525; p20086 = v19529; p20087 = v19541; p20088 = v19571; p20089 = mad(asfloat(v18235.y), p19514, mad(asfloat(v18101.y), v19448, p19427));
                                        p20090 = mad(asfloat(v18235.z), p19514, mad(asfloat(v18101.z), v19448, p19428)); p20091 = v19316; p20092 = v19319; p20093 = v19323;
                                        p20094 = mad(asfloat(v17971.y), v19540, asfloat(v17971.x) * v19336); p20095 = v19555; p20096 = 0.0; p20097 = v19555;
                                    } else {
                                        uint p19631;
                                        float p19632, p19633, p19634, p19635, p19636, p19637, p19638, p19639, p19640, p19641, p19642, p19643, p19644, p20054, p20055, p20056;
                                        float p20057, p20058, p20059, p20060, p20061, p20062, p20063, p20064, p20065, p20066;
                                        float v19611 = asfloat(v18232.x) + (-1.0);
                                        uint v19622 = (uint)min(v19611, (float)((uint)(asfloat(v18232.x) * v19548)));
                                        uint v19624 = (uint)min(v19611, (float)((uint)(asfloat(v18232.x) * v19544)));
                                        uint v19626 = (uint)(min(v19611, (float)((uint)(asfloat(v18232.x) * v19552))) * 2.0);
                                        p19631 = 0u; p19632 = v19525; p19633 = v19529; p19634 = v19541; p19635 = v19571; p19636 = mad(asfloat(v18235.y), p19514, mad(asfloat(v18101.y), v19448, p19427));
                                        p19637 = mad(asfloat(v18235.z), p19514, mad(asfloat(v18101.z), v19448, p19428)); p19638 = v19316; p19639 = v19319; p19640 = v19323;
                                        p19641 = mad(asfloat(v17971.y), v19540, asfloat(v17971.x) * v19336); p19642 = v19555; p19643 = 0.0; p19644 = v19555;
                                        [loop] while (true) { // 19630
                                            uint4 v19659 = t9.Load(uint4(v19622, v19624, p19631 + v19626, 0u));
                                            [branch] if (v19659.x == 0u) { // 19630
                                                p20054 = p19632; p20055 = p19633; p20056 = p19634; p20057 = p19635; p20058 = p19636; p20059 = p19637; p20060 = p19638; p20061 = p19639; p20062 = p19640; p20063 = p19641;
                                                p20064 = p19642; p20065 = p19643; p20066 = p19644;
                                            } else {
                                                uint4 v19746;
                                                float v19898, v20026, v20032, v20035, v20038, p19674, p19675, p19676, p19677, p19678, p19679, p19680, p19681, p19682, p19683, p19684;
                                                float p19685, p19686, p20000, p20001, p20002, p20003, p20004, p20005, p20006, p20007, p20008, p20009, p20010, p20011;
                                                uint p19673, p19687, p19876, p19877, p19878;
                                                uint v19671 = p19631 << 5u;
                                                p19673 = 0u; p19674 = p19632; p19675 = p19633; p19676 = p19634; p19677 = p19635; p19678 = p19636; p19679 = p19637; p19680 = p19638; p19681 = p19639; p19682 = p19640;
                                                p19683 = p19641; p19684 = p19642; p19685 = p19643; p19686 = p19644; p19687 = v19659.x;
                                                [loop] while (true) { // 19672
                                                    uint v19716 = firstbitlow(p19687);
                                                    uint v19717 = v19716 + v19671;
                                                    uint v19719 = v19717 * 9u;
                                                    float4 v19723 = t7[min((v19717 << 1u) | 1u, 0x7ffffffu)];
                                                    uint v19733 = v19719 + 1443u;
                                                    uint v19734 = v19733 << 4u;
                                                    uint v19735 = v19719 + 1448u;
                                                    uint4 v19737 = b128[v19733 & 0xfffffffu];
                                                    uint4 v19741 = b128[(v19734 + 4u) >> 4u];
                                                    v19746 = b128[(v19734 + 16u) >> 4u];
                                                    uint v19748 = v19735 << 4u;
                                                    uint4 v19751 = b128[(v19748 + 4u) >> 4u];
                                                    uint4 v19756 = b128[(v19748 + 16u) >> 4u];
                                                    uint4 v19761 = b128[(v19748 + 32u) >> 4u];
                                                    uint4 v19766 = b128[(v19748 + 48u) >> 4u];
                                                    float v19770 = v19519 - asfloat(v19737.x);
                                                    float v19773 = v19521 - asfloat(v19741.y);
                                                    float v19775 = v19523 - asfloat(v19741.z);
                                                    float v19796 = mad(asfloat(v19761.z), v19775, mad(asfloat(v19756.z), v19773, asfloat(v19751.z) * v19770));
                                                    float v19798 = mad(asfloat(v19761.y), v19775, mad(asfloat(v19756.y), v19773, asfloat(v19751.y) * v19770));
                                                    uint v19799 = 1u << (v19716 & 31u);
                                                    float v19805 = mad(-asfloat(v19766.z), v19798, mad(asfloat(v19766.y), v19796, 1.0));
                                                    float v19816 = sqrt(mad(4.0 * v19798, asfloat(select(or(asfloat(v19766.z) < 0.0, asfloat(v19766.z) > 0.0), v19766.z, 0x38d1b717u)), v19805 * v19805)) - v19805;
                                                    float v19819 = select(v19816 == 0.0, 0.0, v19816 * (1.0 / (asfloat(select(or(asfloat(v19766.z) < 0.0, asfloat(v19766.z) > 0.0), v19766.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v19766.z) < 0.0, asfloat(v19766.z) > 0.0), v19766.z, 0x38d1b717u)))));
                                                    float v19824 = select(v19796 == 0.0, 0.0, v19796 * (1.0 / mad(v19819, asfloat(v19766.z), 1.0)));
                                                    uint4 v19828 = b128[v19735 & 0xfffffffu];
                                                    float v19839 = mad(asfloat(v19761.x), v19775, mad(asfloat(v19756.x), v19773, asfloat(v19828.x) * v19770));
                                                    float v19847 = select(v19839 == 0.0, 0.0, v19839 * (1.0 / mad(asfloat(v19766.x), v19824, mad(v19819, asfloat(v19766.w), 1.0))));
                                                    [branch] if (((v19746.w >> 2u) & 1u) != 1u) { // 19849
                                                        uint v19871 = select(1.0 > sqrt(mad(v19847, v19847, mad(v19824, v19824, v19819 * v19819))), 0x3f800000u, 0u);
                                                        p19876 = v19871; p19877 = v19871; p19878 = v19871;
                                                    } else {
                                                        p19876 = select(abs(v19824) < 1.0, 0x3f800000u, 0u); p19877 = select(abs(v19819) < 1.0, 0x3f800000u, 0u); p19878 = select(abs(v19847) < 1.0, 0x3f800000u, 0u);
                                                    }
                                                    uint4 v19889 = b128[(((v19719 + 1447u) << 4u) | 12u) >> 4u];
                                                    v19898 = (((0.003921569 * asfloat(p19878)) * asfloat(p19877)) * asfloat(p19876)) * ((float)(v19889.w & 255u));
                                                    bool v19908 = v19898 == 0.0;
                                                    float v19911 = select(or(v19908, v19723.z == 0.0), 0.0, v19898 * v19723.z);
                                                    float v19918 = select(or(v19908, v19723.y == 0.0), 0.0, v19898 * v19723.y);
                                                    float v19925 = select(or(v19908, v19723.x == 0.0), 0.0, v19898 * v19723.x);
                                                    [branch] if ((v19746.w & 3u) == 0u) { // 19875
                                                        p20000 = p19677; p20001 = p19678; p20002 = p19679; p20003 = p19680; p20004 = p19681; p20005 = p19682; p20006 = v19925; p20007 = v19918; p20008 = v19911; p20009 = 0.0;
                                                        p20010 = 0.0; p20011 = 0.0;
                                                    } else {
                                                        float v19929 = 1.0 - v19898;
                                                        float v19930 = v19925 - p19676;
                                                        float v19931 = v19918 - p19675;
                                                        float v19932 = v19911 - p19674;
                                                        float v19934 = 0.0 - p19686;
                                                        float v19936 = 0.0 - p19683;
                                                        float v19949 = 0.0 - p19684;
                                                        float v19950 = -v19898;
                                                        p20000 = mad(v19950, p19677, p19677); p20001 = mad(v19950, p19678, p19678); p20002 = mad(v19950, p19679, p19679); p20003 = v19929 * p19680; p20004 = v19929 * p19681;
                                                        p20005 = v19929 * p19682; p20006 = select(or(v19930 == 0.0, v19908), 0.0, v19930 * v19898); p20007 = select(or(v19931 == 0.0, v19908), 0.0, v19931 * v19898);
                                                        p20008 = select(or(v19932 == 0.0, v19908), 0.0, v19932 * v19898); p20009 = select(or(v19936 == 0.0, v19908), 0.0, v19936 * v19898);
                                                        p20010 = select(or(v19934 == 0.0, v19908), 0.0, v19934 * v19898); p20011 = select(or(v19949 == 0.0, v19908), 0.0, v19949 * v19898);
                                                    }
                                                    v20026 = p19674 + p20008;
                                                    v20032 = p19675 + p20007;
                                                    v20035 = p19676 + p20006;
                                                    v20038 = p20011 + p19684;
                                                    [branch] if (p19687 == v19799) { // 19999
                                                        break;
                                                    } else {
                                                        uint v20049 = p19673 + 1u;
                                                        [branch] if (v20049 < 4096u) { // 20047
                                                            p19673 = v20049; p19674 = v20026; p19675 = v20032; p19676 = v20035; p19677 = p20000; p19678 = p20001; p19679 = p20002; p19680 = p20003; p19681 = p20004; p19682 = p20005;
                                                            p19683 = p19683 + p20009; p19684 = v20038; p19685 = mad(mad(0.032258064 * ((-1.0) + p19685), (float)((v19746.w >> 8u) & 31u), 1.0 - p19685), v19898, p19685);
                                                            p19686 = p19686 + p20010; p19687 = v19799 ^ p19687;
                                                        } else {
                                                            return;
                                                        }
                                                    }
                                                }
                                                p20054 = v20026; p20055 = v20032; p20056 = v20035; p20057 = p20000; p20058 = p20001; p20059 = p20002; p20060 = p20003; p20061 = p20004; p20062 = p20005;
                                                p20063 = p19683 + p20009; p20064 = v20038; p20065 = mad(mad(0.032258064 * ((-1.0) + p19685), (float)((v19746.w >> 8u) & 31u), 1.0 - p19685), v19898, p19685);
                                                p20066 = p19686 + p20010;
                                            }
                                            uint v20079 = p19631 + 1u;
                                            [branch] if (v20079 == 2u) { // 20053
                                                break;
                                            } else {
                                                p19631 = v20079; p19632 = p20054; p19633 = p20055; p19634 = p20056; p19635 = p20057; p19636 = p20058; p19637 = p20059; p19638 = p20060; p19639 = p20061; p19640 = p20062;
                                                p19641 = p20063; p19642 = p20064; p19643 = p20065; p19644 = p20066;
                                            }
                                        }
                                        p20085 = p20054; p20086 = p20055; p20087 = p20056; p20088 = p20057; p20089 = p20058; p20090 = p20059; p20091 = p20060; p20092 = p20061; p20093 = p20062; p20094 = p20063;
                                        p20095 = p20064; p20096 = p20065; p20097 = p20066;
                                    }
                                }
                                bool v20112 = 0.0 < p20095;
                                float v20113 = 1.0 / p20095;
                                uint v20130 = select(v20112, asuint(select(p20097 == 0.0, 0.0, v20113 * p20097)), 0x3f800000u);
                                [branch] if (select(0.0 == p20096, v17517, true)) { // 20084
                                    p20430 = 0.0; p20431 = 0.0; p20432 = 0.0;
                                } else {
                                    float p20210, p20211, p20212, p20213;
                                    uint4 v20139 = b130[33u];
                                    uint4 v20144 = b130[34u];
                                    uint4 v20149 = b130[35u];
                                    float v20173 = asfloat(v20139.w) + mad(asfloat(v20139.z), v19523, mad(asfloat(v20139.y), v19521, asfloat(v20139.x) * v19519));
                                    float v20175 = asfloat(v20144.w) + mad(asfloat(v20144.z), v19523, mad(asfloat(v20144.y), v19521, asfloat(v20144.x) * v19519));
                                    float v20178 = mad(v20173, 2.0, -1.0);
                                    float v20180 = mad(v20175, 2.0, -1.0);
                                    [branch] if (or(abs(v20180) > 1.0, abs(v20178) > 1.0)) { // 20138
                                        p20210 = 1.0; p20211 = 0.0; p20212 = 0.0; p20213 = 0.0;
                                    } else {
                                        float4 v20204 = t20.SampleLevel(s2, float2(v20173, v20175), 1.0);
                                        p20210 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v20178)), asfloat(0x7fffffffu & asuint(v20180))))); p20211 = v20204.x; p20212 = v20204.y;
                                        p20213 = v20204.z;
                                    }
                                    float v20229 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                    float3 v20232 = t2.Load<float3>(1996u + v171);
                                    uint4 v20236 = b129[134u];
                                    uint4 v20238 = b129[148u];
                                    uint4 v20241 = b129[161u];
                                    uint4 v20243 = b129[162u];
                                    uint4 v20245 = b130[3u];
                                    uint4 v20248 = b129[68u];
                                    uint4 v20251 = b129[69u];
                                    float4 v20256 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v19235))), 0.0);
                                    float v20260 = mad(v20232.z, v19519, v20232.x);
                                    float v20261 = mad(v20232.z, v19521, v20232.y);
                                    float v20266 = saturate(asfloat(v20236.w) * v19235);
                                    float v20269 = asfloat(v20241.z) * asfloat(p19429);
                                    float4 v20275 = t13.SampleLevel(s2, float3(v20260, v20261, 0.0), 0.0);
                                    float4 v20280 = t23.SampleLevel(s2, float3(v20260, v20261, 0.0), 0.0);
                                    float v20293 = saturate(exp2((-1.442695) * min(p20213, max(0.0, mad(p20212, asfloat(v20149.w) + mad(asfloat(v20149.z), v19523, mad(asfloat(v20149.y), v19521, asfloat(v20149.x) * v19519)), -p20211)))) + asfloat(v20248.y));
                                    float v20295 = r129.Load<float>(1224u + v17934);
                                    float v20299 = saturate(mad(asfloat(v20238.z), max(max(p20088, p20089), p20090), -1.0) * (-2.0)) * asfloat(select(v20112, asuint(select(p20094 == 0.0, 0.0, v20113 * p20094)), asuint(p20094)));
                                    float v20303 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                    float v20313 = mad(-v20299, v20299, 1.0);
                                    float v20316 = mad(asfloat(v20248.z) - v20293, p20210, v20293);
                                    float v20322 = v20316 * asfloat(p19429);
                                    float v20325 = saturate(1.3333334 * ((-0.25) + v20316));
                                    float v20333 = (v19294.y * v19315) * v20325;
                                    float v20334 = (v19294.x * v19315) * v20325;
                                    float v20335 = (v19294.z * v19315) * v20325;
                                    float v20359 = 0.07957747 * select(v20313 == 0.0, 0.0, v20313 * (1.0 / exp2(1.5 * log2(mad(-(v17893 + v17893), v20299, mad(v20299, v20299, 1.0))))));
                                    float v20390 = (mad(v20229 * (0.88622755 * (v20280.x - v20275.x)), v20266, v20229 * (0.88622755 * v20275.x)) * asfloat(v20130)) * v20269;
                                    float v20391 = (mad(v20229 * (0.88622755 * (v20280.y - v20275.y)), v20266, v20229 * (0.88622755 * v20275.y)) * asfloat(v20130)) * v20269;
                                    float v20393 = (mad(v20229 * (0.88622755 * (v20280.z - v20275.z)), v20266, v20229 * (0.88622755 * v20275.z)) * asfloat(v20130)) * v20269;
                                    p20430 = mad(max(min(v20335, 0.0), min(max(v20335, 0.0), v20295)) * asfloat(p19429), asfloat(select(v20245.w == 0u, v20130, 0x3f800000u)), mad(mad(v20303 * ((asfloat(v20251.z) * v20322) * v20256.z), v20359, v20393), p20090, (asfloat(v20243.w) * p20091) * v20393));
                                    p20431 = mad(max(min(v20333, 0.0), min(max(v20333, 0.0), v20295)) * asfloat(p19429), asfloat(select(v20245.w == 0u, v20130, 0x3f800000u)), mad(mad(v20303 * ((asfloat(v20251.y) * v20322) * v20256.y), v20359, v20391), p20089, (asfloat(v20243.w) * p20092) * v20391));
                                    p20432 = mad(max(min(v20334, 0.0), min(max(v20334, 0.0), v20295)) * asfloat(p19429), asfloat(select(v20245.w == 0u, v20130, 0x3f800000u)), mad(mad(v20303 * ((asfloat(v20251.x) * v20322) * v20256.x), v20359, v20390), p20088, (asfloat(v20243.w) * p20093) * v20390));
                                }
                                float v20442 = (-1.442695) * v19225;
                                float v20450 = exp2(v20442 * p20087);
                                float v20452 = exp2(v20442 * p20086);
                                float v20454 = exp2(v20442 * p20085);
                                p20512 = mad(((1.0 - v20454) * p20430) * (1.0 / max(1e-06f, p20085)), v19175, v19201); p20514 = select(or(v20454 == 0.0, v19175 == 0.0), 0.0, v20454 * v19175);
                                p20515 = select(or(v20452 == 0.0, v19172 == 0.0), 0.0, v20452 * v19172); p20516 = select(or(v20450 == 0.0, v19170 == 0.0), 0.0, v20450 * v19170);
                                p20518 = mad(((1.0 - v20452) * p20431) * (1.0 / max(1e-06f, p20086)), v19172, v19207);
                                p20519 = mad(((1.0 - v20450) * p20432) * (1.0 / max(1e-06f, p20087)), v19170, v19204);
                            }
                            p20582 = mad((-1.0) + p20514, v17507, 1.0); p20583 = p20512 * v17507; p20586 = mad((-1.0) + p20515, v17507, 1.0); p20587 = mad((-1.0) + p20516, v17507, 1.0);
                            p20589 = p20518 * v17507; p20590 = p20519 * v17507;
                        }
                    }
                    uint4 v20625 = b129[161u];
                    float v20632 = max(0.05, saturate(mad(v548, asfloat(v20625.x), asfloat(v20625.y))));
                    float v20634 = v20632 * p20587;
                    float v20637 = v20632 * p20586;
                    float v20640 = v20632 * p20582;
                    uint4 v20649 = b129[135u];
                    [branch] if (v17492 >= abs(asfloat(v20649.x))) { // 20643
                        p20842 = v20640; p20843 = p20583; p20845 = v20637; p20846 = v20634; p20847 = p20589; p20848 = p20590;
                    } else {
                        float p20825, p20826, p20828, p20829, p20830, p20831;
                        float v20656 = abs(v413);
                        float v20657 = abs(v415);
                        float v20658 = abs(v425);
                        bool v20661 = and(v20658 >= v20656, v20658 >= v20657);
                        bool v20662 = v20657 >= v20656;
                        bool v20666 = v425 < 0.0;
                        bool v20667 = v413 < 0.0;
                        bool v20672 = v415 < 0.0;
                        float v20673 = -v415;
                        float v20679 = 1.0 / abs(select(v20661, v425, select(v20662, v415, v413)) * 2.0);
                        float v20692 = mad((select(v20661, select(v20666, v771, v413), select(v20662, v413, select(v20667, v425, v784))) * v20679) + 1.5, 2.0, -3.0);
                        float v20693 = mad((select(v20661, v20673, select(v20662, select(v20672, v784, v425), v20673)) * v20679) + 1.5, 2.0, -3.0);
                        float v20694 = -v20692;
                        float v20695 = -v20693;
                        uint v20696 = (uint)select(v20661, select(v20666, 5.0, 4.0), select(v20662, select(v20672, 3.0, 2.0), select(v20667, 1.0, 0.0)));
                        bool v20697 = v20696 == 1u;
                        bool v20699 = v20696 == 2u;
                        bool v20700 = v20696 == 3u;
                        bool v20702 = v20696 == 4u;
                        bool v20705 = v20696 == 5u;
                        float v20706 = select(v20705, v20694, select(or(v20702, or(v20700, v20699)), v20692, select(v20697, -1.0, 1.0)));
                        float v20710 = select(or(v20705, v20702), v20695, select(v20700, -1.0, select(v20699, 1.0, v20695)));
                        float v20715 = select(v20705, -1.0, select(v20702, 1.0, select(v20700, v20695, select(v20699, v20693, select(v20697, v20692, v20694)))));
                        float4 v20716 = t26.SampleLevel(s2, float3(v20706, v20710, v20715), 0.0);
                        float2 v20727 = t2.Load<float2>(600u + v171);
                        uint4 v20730 = b129[145u];
                        uint4 v20732 = b129[62u];
                        float v20735 = v17468 - v20727.y;
                        float v20736 = v790 - v20727.y;
                        float v20737 = v17464 - v20727.x;
                        float v20739 = v780 - v20727.x;
                        float v20743 = asfloat(v20730.z) + v635;
                        float v20744 = asfloat(v20730.z) + v775;
                        float v20755 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                        bool v20770 = 0.0 < saturate(((sqrt(mad(v20743, v20743, mad(v20737, v20737, v20735 * v20735))) - asfloat(v20730.z)) - asfloat(v20732.x)) * asfloat(v20732.z));
                        float v20773 = v20755 * v20716.x;
                        float v20776 = v20755 * v20716.y;
                        float v20779 = v20755 * v20716.z;
                        [branch] if (select(0.0 < saturate(((sqrt(mad(v20744, v20744, mad(v20739, v20739, v20736 * v20736))) - asfloat(v20730.z)) - asfloat(v20732.x)) * asfloat(v20732.z)), v20770, select(v20770, v17396, true))) { // 20655
                            p20825 = v20640; p20826 = p20583; p20828 = v20637; p20829 = v20634; p20830 = p20589; p20831 = p20590;
                        } else {
                            float4 v20786 = t27.SampleLevel(s2, float3(v20706, v20710, v20715), 0.0);
                            p20825 = v20786.z * v20640; p20826 = asfloat(select(v20770, asuint(mad(v20786.z, p20583, v20779)), asuint(mad(v20779, v20640, p20583)))); p20828 = v20786.y * v20637;
                            p20829 = v20786.x * v20634; p20830 = asfloat(select(v20770, asuint(mad(v20786.y, p20589, v20776)), asuint(mad(v20776, v20637, p20589))));
                            p20831 = asfloat(select(v20770, asuint(mad(v20786.x, p20590, v20773)), asuint(mad(v20773, v20634, p20590))));
                        }
                        p20842 = p20825; p20843 = p20826; p20845 = p20828; p20846 = p20829; p20847 = p20830; p20848 = p20831;
                    }
                    p20892 = p20843 * p17454; p20893 = mad((-1.0) + p20846, p17454, 1.0); p20894 = mad((-1.0) + p20842, p17454, 1.0); p20895 = mad((-1.0) + p20845, p17454, 1.0);
                    p20896 = p20848 * p17454; p20897 = p20847 * p17454;
                }
                bool v20944 = and(v645, v643);
                bool v20948 = select(v17463, v17396, select(v20944, v553, true));
                [branch] if (select((1u & (v705.y >> 22u)) == 1u, v20948, true)) { // 20885
                    p22847 = 1.0; p22848 = 1.0; p22849 = 1.0; p22850 = 0.0; p22851 = 0.0; p22852 = 0.0;
                } else {
                    float p20982, p20983, p21189, p21190, p21191, p21192, p21193, p21194, p21245, p21246, p21247, p21248, p21249, p21250, p21316, p21317;
                    float p21318, p21319, p21320, p21321, p22683, p22684, p22685, p22807, p22808, p22809;
                    bool v20958 = select(v20944, false, true);
                    [branch] if (v20958) { // 20957
                        p20982 = max(0.0001, v548 - v17480); p20983 = v17480;
                    } else {
                        p20982 = select(v17458, min(v548, v17480), v548); p20983 = 0.0;
                    }
                    float v20992 = mad(p20983, v413, v17464);
                    float v20993 = mad(p20983, v415, v17468);
                    uint4 v20994 = b129[115u];
                    uint4 v20999 = b129[116u];
                    [branch] if ((v20994.w & 8u) == 0u) { // 20981
                        p21189 = asfloat(v20994.z); p21190 = asfloat(v20994.y); p21191 = asfloat(v20994.x); p21192 = asfloat(v20999.y); p21193 = asfloat(v20999.z); p21194 = asfloat(v20999.x);
                    } else {
                        uint4 v21012 = b133[0u];
                        uint4 v21017 = b133[1u];
                        float v21026 = v20992 - asfloat(v21017.x);
                        float v21032 = v20992 - asfloat(v21012.x);
                        float v21042 = select(v21026 == 0.0, 0.0, v21026 * (1.0 / asfloat(v21017.z)));
                        float v21048 = mad(-(v20993 - asfloat(v21017.y)), 1.0 / asfloat(v21017.w), 1.0);
                        float v21052 = select(v21032 == 0.0, 0.0, v21032 * (1.0 / asfloat(v21012.z)));
                        float v21055 = mad(-(v20993 - asfloat(v21012.y)), 1.0 / asfloat(v21012.w), 1.0);
                        float4 v21057 = t30.SampleLevel(s2, float2(v21042, v21048), 0.0);
                        float4 v21062 = t29.SampleLevel(s2, float2(v21052, v21055), 0.0);
                        float4 v21075 = t31.SampleLevel(s2, float2(v21042, v21048), 0.0);
                        float4 v21088 = t28.SampleLevel(s2, float2(v21052, v21055), 0.0);
                        float v21108 = abs(mad(-0.5, asfloat(v21017.z), v20992) - asfloat(v21017.x));
                        float v21113 = abs(mad(-0.5, asfloat(v21017.w), v20993) - asfloat(v21017.y));
                        float v21121 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v21108 == 0.0, 0.0, v21108 * (1.0 / (asfloat(v21017.z) * 0.5)))), saturate(select(v21113 == 0.0, 0.0, v21113 * (1.0 / (asfloat(v21017.w) * 0.5)))))));
                        float v21124 = (v21121 * v21121) * mad(-2.0, v21121, 3.0);
                        float v21151 = mad(v21124, v21062.w - v21057.w, v21057.w);
                        float v21153 = mad(v21124, v21088.x - v21075.x, v21075.x);
                        float v21154 = mad(v21124, v21088.y - v21075.y, v21075.y);
                        float v21155 = mad(v21124, v21088.w - v21075.w, v21075.w);
                        float v21158 = mad(v21124, v21088.z - v21075.z, v21075.z);
                        bool v21170 = v21155 == 0.0;
                        p21189 = mad(v21124, v21062.z - v21057.z, v21057.z) * v21151; p21190 = mad(v21124, v21062.y - v21057.y, v21057.y) * v21151;
                        p21191 = mad(v21124, v21062.x - v21057.x, v21057.x) * v21151; p21192 = select(or(v21154 == 0.0, v21170), 0.0, v21154 * v21155);
                        p21193 = select(or(v21158 == 0.0, v21170), 0.0, v21158 * v21155); p21194 = select(or(v21153 == 0.0, v21170), 0.0, v21153 * v21155);
                    }
                    [branch] if ((v20994.w & 40u) != 40u) { // 21188
                        p21245 = p21189; p21246 = p21190; p21247 = p21191; p21248 = p21192; p21249 = p21193; p21250 = p21194;
                    } else {
                        p21245 = asfloat(v20994.z) * p21189; p21246 = asfloat(v20994.y) * p21190; p21247 = asfloat(v20994.x) * p21191; p21248 = asfloat(v20999.y) * p21192;
                        p21249 = asfloat(v20999.z) * p21193; p21250 = asfloat(v20999.x) * p21194;
                    }
                    [branch] if ((v20994.w & 16u) == 0u) { // 21244
                        p21316 = p21245; p21317 = p21246; p21318 = p21247; p21319 = p21248; p21320 = p21249; p21321 = p21250;
                    } else {
                        uint4 v21254 = b129[112u];
                        uint4 v21259 = b129[113u];
                        p21316 = mad(asfloat(v21254.w), asfloat(v21254.z) - p21245, p21245); p21317 = mad(asfloat(v21254.w), asfloat(v21254.y) - p21246, p21246);
                        p21318 = mad(asfloat(v21254.w), asfloat(v21254.x) - p21247, p21247); p21319 = mad(asfloat(v21254.w), asfloat(v21259.y) - p21248, p21248);
                        p21320 = mad(asfloat(v21254.w), asfloat(v21259.z) - p21249, p21249); p21321 = mad(asfloat(v21254.w), asfloat(v21259.x) - p21250, p21250);
                    }
                    float v21328 = asfloat(v194.x) + v20992;
                    float v21331 = asfloat(v194.y) + v20993;
                    float v21333 = (p20983 * v425) + v256;
                    float v21337 = max(p21321, p21318);
                    float v21340 = max(p21319, p21317);
                    float v21343 = max(p21320, p21316);
                    float v21344 = select(v648, -1.0, 1.0);
                    [branch] if (v20958) { // 21315
                        p22683 = 0.0; p22684 = 0.0; p22685 = 0.0;
                    } else {
                        uint p21448, p21472, p21473, p21474;
                        float p22651, p22652, p22653;
                        float3 v21356 = t2.Load<float3>(1756u + v171);
                        float3 v21361 = t2.Load<float3>(1784u + v171);
                        float v21364 = v21328 - v21356.x;
                        float v21368 = v21331 - v21356.y;
                        float v21371 = v21333 - v21356.z;
                        float v21392 = sqrt(mad(v21333, v21333, mad(v21328, v21328, v21331 * v21331)));
                        uint v21396 = (uint)log2(v21361.z * max(max(asfloat(0x7fffffffu & asuint(v21364)), asfloat(0x7fffffffu & asuint(v21368))), asfloat(0x7fffffffu & asuint(v21371))));
                        [branch] if (select(6u > v21396, v20948, true)) { // 21354
                            p21448 = 0xffffffffu;
                        } else {
                            float v21408 = 1.0 / ((0.03125 * v21361.x) * ((float)(1u << (v21396 & 31u))));
                            float v21425 = t2.Load<float>(1772u + v171);
                            float v21428 = (float)(int)asuint(v21425);
                            p21448 = (((((asuint(v21425) * v21396) + ((uint)(v21428 * mad(select(v21364 == 0.0, 0.0, v21364 * v21408), 0.5, 0.5)))) * asuint(v21425)) + ((uint)(v21428 * mad(select(or(v21368 == 0.0, v21408 == 0.0), 0.0, v21368 * v21408), 0.5, 0.5)))) * asuint(v21425)) + ((uint)(v21428 * mad(select(v21371 == 0.0, 0.0, v21371 * v21408), 0.5, 0.5)));
                        }
                        bool v21449 = 0xffffffffu != p21448;
                        uint v21454 = select(v21449, p21448 << 3u, 0xffffffffu);
                        [branch] if (select(v21449, v20948, true)) { // 21442
                            p21472 = 0xffffffffu; p21473 = 0u; p21474 = 0u;
                        } else {
                            float4 v21460 = t10[min(v21454, 0x7ffffffu)];
                            p21472 = select(0u == (0xffffff7fu & asuint(v21460.x)), 0xffffffffu, 0u); p21473 = 0xffffff00u & asuint(v21460.x); p21474 = 255u & asuint(v21460.x);
                        }
                        [branch] if (0xffffffffu == p21472) { // 21470
                            p22651 = 0.0; p22652 = 0.0; p22653 = 0.0;
                        } else {
                            uint p21499;
                            float p21500, p21501, p21502, p21551, p22619, p22620, p22621;
                            float v21490 = (5e-06f) * v21392;
                            float v21493 = 0.025 * v21392;
                            p21499 = 0u; p21500 = 0.0; p21501 = 0.0; p21502 = 0.0;
                            [loop] while (true) { // 21498
                                [branch] if (p21499 == 0u) { // 21498
                                    p21551 = asfloat(p21473);
                                } else {
                                    float p21548;
                                    [branch] if (0u != ((1u << ((p21499 + 0xffffffffu) & 31u)) & p21474)) { // 21530
                                        float4 v21543 = t10[min(p21499 + v21454, 0x7ffffffu)];
                                        p21548 = v21543.x;
                                    } else {
                                        p21548 = 0.0;
                                    }
                                    p21551 = p21548;
                                }
                                [branch] if (asuint(p21551) == 0u) { // 21550
                                    p22619 = p21500; p22620 = p21501; p22621 = p21502;
                                } else {
                                    uint p21564;
                                    float p21565, p21566, p21567, p21568, p22583, p22584, p22585;
                                    uint v21562 = (p21499 << 5u) + 0xfffffff8u;
                                    p21564 = 0u; p21565 = p21500; p21566 = p21501; p21567 = p21502; p21568 = p21551;
                                    [loop] while (true) { // 21563
                                        uint v21610 = firstbitlow(asuint(p21568));
                                        uint v21612 = 1u << (v21610 & 31u);
                                        [branch] if (0u != (v21612 & asuint(p21551))) { // 21563
                                            float p21899, p22552, p22557, p22558, p22559;
                                            uint v21620 = (v21562 + v21610) << 9u;
                                            uint v21622 = (v4.y >> 28u) & 12u;
                                            uint v21623 = min(v21622, 0x7fffffc0u);
                                            uint v21624 = 0x7fffffc0u - v21623;
                                            uint v21626 = min(v21620 + v21622, 0x7fffffc0u);
                                            float3 v21627 = t0.Load<float3>(v21626);
                                            uint v21633 = min((v21620 + 16u) + v21622, 0x7fffffc0u);
                                            float3 v21634 = t0.Load<float3>(v21633);
                                            float4 v21642 = t0.Load<float4>(min(v21620 | 32u, v21624) + v21623);
                                            float v21652 = f16tof32(asuint(v21634.y) >> 16u);
                                            float v21654 = v21627.y - v21331;
                                            float v21656 = v21627.x - v21328;
                                            float v21658 = f16tof32(asuint(v21642.x) >> 16u);
                                            float v21661 = f16tof32(asuint(v21634.y));
                                            float v21665 = f16tof32(asuint(v21642.w) & 65535u);
                                            float v21667 = f16tof32(asuint(v21642.x));
                                            float v21671 = f16tof32(asuint(v21634.z));
                                            float v21673 = v21627.z - v21333;
                                            float v21676 = f16tof32(asuint(v21642.y));
                                            float v21679 = rsqrt(max(mad(v21671, v21671, mad(v21661, v21661, v21652 * v21652)), 1.1754944e-38f));
                                            float v21680 = mad(v21673, v21673, mad(v21656, v21656, v21654 * v21654));
                                            float v21682 = rsqrt(max(mad(v21676, v21676, mad(v21667, v21667, v21658 * v21658)), 1.1754944e-38f));
                                            float v21684 = rsqrt(max(v21680, 1.1754944e-38f));
                                            float v21685 = v21679 * v21661;
                                            float v21687 = v21679 * v21652;
                                            float v21689 = v21679 * v21671;
                                            float v21691 = f16tof32(asuint(v21642.w) >> 16u);
                                            float v21693 = v21682 * v21676;
                                            float v21695 = v21682 * v21667;
                                            float v21697 = v21682 * v21658;
                                            float v21709 = mad(v21695, v21689, -(v21693 * v21685));
                                            float v21712 = mad(v21693, v21687, -(v21697 * v21689));
                                            float v21715 = mad(v21697, v21685, -(v21695 * v21687));
                                            [branch] if ((asuint(v21634.z) & 131072u) != 0u) { // 21618
                                                p21899 = 0.0;
                                            } else {
                                                float p21882;
                                                uint v21720 = min((v21620 + 24u) + v21622, 0x7fffffc0u);
                                                float v21721 = t0.Load<float>(v21720);
                                                float v21727 = select((1u & (asuint(v21721) >> 20u)) == 1u, 0.0, 1.0);
                                                [branch] if ((asuint(v21721) & 0x1000000u) == 0u) { // 21717
                                                    p21882 = v21727;
                                                } else {
                                                    float p21870;
                                                    float v21734 = t0.Load<float>(min((v21620 + 60u) + v21622, 0x7fffffc0u));
                                                    [branch] if (asuint(v21734) < 0x1000000u) { // 21730
                                                        p21870 = 1.0;
                                                    } else {
                                                        uint v21740 = asuint(v21734) >> 24u;
                                                        float4 v21744 = t0.Load<float4>(min((v21620 + 160u) + v21622, 0x7fffffc0u));
                                                        float v21749 = -v21654;
                                                        float v21751 = -v21656;
                                                        float v21753 = -v21673;
                                                        float v21756 = saturate(mad(v21753, v21744.z, mad(v21751, v21744.x, v21749 * v21744.y)) + v21744.w);
                                                        float v21757 = v21756 * v21756;
                                                        [branch] if (v21740 < 2u) { // 21738
                                                            p21870 = v21757;
                                                        } else {
                                                            float v21862, p21818;
                                                            uint p21816, p21817;
                                                            float4 v21768 = t0.Load<float4>(min(v21620 | 192u, v21624) + v21623);
                                                            float4 v21775 = t0.Load<float4>(min(v21620 | 224u, v21624) + v21623);
                                                            float4 v21782 = t0.Load<float4>(min(v21620 | 256u, v21624) + v21623);
                                                            float4 v21789 = t0.Load<float4>(min(v21620 | 288u, v21624) + v21623);
                                                            float4 v21796 = t0.Load<float4>(min(v21620 | 320u, v21624) + v21623);
                                                            float4 v21803 = t0.Load<float4>(min(v21620 | 352u, v21624) + v21623);
                                                            float4 v21810 = t0.Load<float4>(min(v21620 | 384u, v21624) + v21623);
                                                            p21816 = 0u; p21817 = 1u; p21818 = v21757;
                                                            [loop] while (true) { // 21815
                                                                bool v21819 = p21817 == 1u;
                                                                bool v21824 = p21817 == 2u;
                                                                bool v21829 = p21817 == 3u;
                                                                bool v21834 = p21817 == 4u;
                                                                bool v21839 = p21817 == 5u;
                                                                bool v21844 = p21817 == 6u;
                                                                bool v21849 = p21817 == 7u;
                                                                uint v21855 = p21817 + 1u;
                                                                float v21860 = saturate(mad(v21753, select(v21849, v21810.z, select(v21844, v21803.z, select(v21839, v21796.z, select(v21834, v21789.z, select(v21829, v21782.z, select(v21824, v21775.z, select(v21819, v21768.z, v21744.z))))))), mad(v21751, select(v21849, v21810.x, select(v21844, v21803.x, select(v21839, v21796.x, select(v21834, v21789.x, select(v21829, v21782.x, select(v21824, v21775.x, select(v21819, v21768.x, v21744.x))))))), v21749 * select(v21849, v21810.y, select(v21844, v21803.y, select(v21839, v21796.y, select(v21834, v21789.y, select(v21829, v21782.y, select(v21824, v21775.y, select(v21819, v21768.y, v21744.y))))))))) + select(v21849, v21810.w, select(v21844, v21803.w, select(v21839, v21796.w, select(v21834, v21789.w, select(v21829, v21782.w, select(v21824, v21775.w, select(v21819, v21768.w, v21744.w))))))));
                                                                v21862 = (v21860 * v21860) * p21818;
                                                                uint v21863 = p21816 + 1u;
                                                                [branch] if (or(v21855 >= v21740, v21863 >= 4096u)) { // 21815
                                                                    break;
                                                                } else {
                                                                    p21816 = v21863; p21817 = v21855; p21818 = v21862;
                                                                }
                                                            }
                                                            p21870 = v21862;
                                                        }
                                                    }
                                                    float v21872 = t0.Load<float>(v21720);
                                                    p21882 = v21727 * select((1u & (asuint(v21872) >> 27u)) == 1u, 1.0 - p21870, p21870);
                                                }
                                                float v21884 = t0.Load<float>(v21633);
                                                p21899 = (f16tof32(32736u & (asuint(v21884) >> 17u)) * p21882) * saturate((1.0 / max(0.0001, v21490)) * f16tof32(asuint(v21642.w)));
                                            }
                                            float v21903 = t0.Load<float>(min((v21620 + 24u) + v21622, 0x7fffffc0u));
                                            uint v21906 = asuint(v21903) >> 30u;
                                            [branch] if (or(0.0 < p21899, 0.0 > p21899)) { // 21898
                                                float v22145, v22147, p22515, p22133, p22134;
                                                float v21916 = f16tof32(asuint(v21642.w));
                                                float v21917 = v21916 * v21916;
                                                float v21919 = mad(v21673, v21689, mad(v21656, v21685, v21654 * v21687));
                                                float2 v21922 = t0.Load<float2>(min((v21620 + 56u) + v21622, 0x7fffffc0u));
                                                float2 v21930 = t0.Load<float2>(min((v21620 + 88u) + v21622, 0x7fffffc0u));
                                                float v21935 = f16tof32(asuint(v21922.y) & 65535u);
                                                [branch] if (v21906 != 1u) { // 21913
                                                    [branch] if (v21906 != 0u) { // 22041
                                                        [branch] if (v21906 != 2u) { // 22069
                                                            float p22493;
                                                            [branch] if ((-0.0) > v21919) { // 22149
                                                                float v22160 = -v21656;
                                                                float v22167 = mad(-v21709, v21691, mad(v21665, -v21697, v21654));
                                                                float v22168 = mad(v21712, v21691, mad(v21695, v21665, v21656));
                                                                float v22169 = -v21673;
                                                                float v22170 = mad(v22169, v21693, mad(v22160, v21695, -(v21654 * v21697)));
                                                                float v22171 = mad(v22169, v21715, mad(v22160, v21712, -(v21654 * v21709)));
                                                                float v22172 = mad(v21709, v21691, mad(v21697, v21665, v21654));
                                                                float v22175 = mad(-v21715, v21691, mad(v21665, -v21693, v21673));
                                                                float4 v22176 = t0.Load<float4>(v21626);
                                                                float4 v22179 = t0.Load<float4>(v21633);
                                                                bool v22182 = 0.0 <= v22170;
                                                                float v22183 = -v22171;
                                                                float v22184 = -v21654;
                                                                bool v22188 = 0.0 <= v22171;
                                                                float v22195 = -select(v22182, v21665, -v21665);
                                                                float v22196 = mad(v22195, v21697, mad(v22183, v21709, v22184));
                                                                float v22197 = mad(v22195, v21695, mad(v22183, v21712, v22160));
                                                                float v22198 = mad(v22195, v21693, mad(v22183, v21715, v22169));
                                                                float v22200 = mad(v21693, v21665, -(v21715 * v21691));
                                                                float v22204 = f16tof32(asuint(v22176.w)) * v21680;
                                                                float v22211 = rsqrt(max(mad(v22198, v22198, mad(v22197, v22197, v22196 * v22196)), 1.1754944e-38f));
                                                                float v22218 = mad(v21697, v21665, -(v21709 * v21691));
                                                                float v22219 = -v22170;
                                                                float v22223 = mad(v22211 * v22198, v21693, mad(v22211 * v22197, v21695, (v22211 * v22196) * v21697));
                                                                float v22227 = mad(v21695, v21665, -(v21712 * v21691));
                                                                float v22234 = mad(-v21712, v21691, mad(v21665, -v21695, v21656));
                                                                float v22235 = mad(v21715, v21691, mad(v21693, v21665, v21673));
                                                                float v22238 = -select(v22188, v21691, -v21691);
                                                                float v22239 = mad(v22238, v21709, mad(v22219, v21697, v22184));
                                                                float v22240 = mad(v22238, v21712, mad(v22219, v21695, v22160));
                                                                float v22241 = mad(v22238, v21715, mad(v22219, v21693, v22169));
                                                                float v22246 = saturate(mad(select(v22182, -v22223, v22223), f16tof32(asuint(v22179.w)), f16tof32(asuint(v22179.w) >> 16u)));
                                                                float v22253 = rsqrt(max(mad(v22241, v22241, mad(v22240, v22240, v22239 * v22239)), 1.1754944e-38f));
                                                                float v22262 = v22200 + v21673;
                                                                float v22263 = v21673 - v22200;
                                                                float v22264 = mad(v22253 * v22241, v21715, mad(v22253 * v22240, v21712, (v22253 * v22239) * v21709));
                                                                float v22266 = v22218 + v21654;
                                                                float v22267 = v22227 + v21656;
                                                                float v22269 = v21654 - v22218;
                                                                float v22271 = rsqrt(max(mad(v22175, v22175, mad(v22234, v22234, v22167 * v22167)), 1.1754944e-38f));
                                                                float v22273 = v21656 - v22227;
                                                                float v22279 = rsqrt(max(mad(v22235, v22235, mad(v22168, v22168, v22172 * v22172)), 1.1754944e-38f));
                                                                float v22284 = saturate(mad(select(v22188, -v22264, v22264), f16tof32(asuint(v21642.z)), f16tof32(asuint(v21642.z) >> 16u)));
                                                                float v22286 = v22271 * v22234;
                                                                float v22289 = v22271 * v22167;
                                                                float v22290 = v22271 * v22175;
                                                                float v22291 = (saturate(mad(-v22204, v22204, 1.0)) * v22246) * v22284;
                                                                float v22294 = rsqrt(max(mad(v22262, v22262, mad(v22267, v22267, v22266 * v22266)), 1.1754944e-38f));
                                                                float v22295 = v22279 * v22235;
                                                                float v22299 = rsqrt(max(mad(v22263, v22263, mad(v22273, v22273, v22269 * v22269)), 1.1754944e-38f));
                                                                float v22300 = v22294 * v22267;
                                                                float v22301 = v22294 * v22266;
                                                                float v22302 = v22294 * v22262;
                                                                float v22303 = v22279 * v22168;
                                                                float v22304 = v22279 * v22172;
                                                                float v22308 = v22299 * v22273;
                                                                float v22309 = v22299 * v22269;
                                                                float v22310 = v22299 * v22263;
                                                                float v22312 = mad(v22302, v22289, -(v22301 * v22290));
                                                                float v22315 = mad(v22303, v22302, -(v22295 * v22300));
                                                                float v22318 = mad(v22301, v22286, -(v22300 * v22289));
                                                                float v22320 = mad(v22300, v22290, -(v22302 * v22286));
                                                                float v22322 = mad(v22295, v22301, -(v22304 * v22302));
                                                                float v22325 = mad(v22304, v22300, -(v22303 * v22301));
                                                                float v22328 = mad(v22308, v22295, -(v22310 * v22303));
                                                                float v22331 = mad(v22310, v22304, -(v22309 * v22295));
                                                                float v22334 = mad(v22309, v22303, -(v22308 * v22304));
                                                                float v22337 = mad(v22309, v22290, -(v22310 * v22289));
                                                                float v22341 = mad(v22310, v22286, -(v22308 * v22290));
                                                                float v22344 = mad(v22308, v22289, -(v22309 * v22286));
                                                                float v22354 = rsqrt(max(mad(v22318, v22318, mad(v22312, v22312, v22320 * v22320)), 1.1754944e-38f));
                                                                float v22356 = rsqrt(max(mad(v22325, v22325, mad(v22322, v22322, v22315 * v22315)), 1.1754944e-38f));
                                                                float v22357 = v22354 * v22312;
                                                                float v22358 = v22354 * v22320;
                                                                float v22362 = rsqrt(max(mad(v22334, v22334, mad(v22331, v22331, v22328 * v22328)), 1.1754944e-38f));
                                                                float v22363 = v22354 * v22318;
                                                                float v22364 = v22356 * v22315;
                                                                float v22365 = v22356 * v22322;
                                                                float v22367 = v22356 * v22325;
                                                                float v22370 = v22362 * v22328;
                                                                float v22371 = v22362 * v22331;
                                                                float v22373 = v22362 * v22334;
                                                                float v22374 = rsqrt(mad(v22344, v22344, mad(v22337, v22337, v22341 * v22341)));
                                                                float v22377 = mad(v22363, v22367, mad(v22357, v22365, v22358 * v22364));
                                                                float v22381 = abs(v22377);
                                                                float v22386 = select(v22341 == 0.0, 0.0, v22374 * v22341);
                                                                float v22389 = select(v22337 == 0.0, 0.0, v22374 * v22337);
                                                                float v22390 = mad(v22367, v22373, mad(v22365, v22371, v22364 * v22370));
                                                                float v22395 = select(v22344 == 0.0, 0.0, v22374 * v22344);
                                                                float v22402 = abs(v22390);
                                                                float v22406 = sqrt(1.0 - v22381);
                                                                float v22407 = mad(v22373, v22395, mad(v22371, v22389, v22370 * v22386));
                                                                float v22409 = mad(v22395, v22363, mad(v22389, v22357, v22386 * v22358));
                                                                float v22410 = mad(mad(mad(mad(mad(-0.0043601324, v22381, 0.019467467), v22381, -0.045130268), v22381, 0.08797309), v22381, -0.21453293), v22381, 1.5707964);
                                                                float v22412 = abs(v22407);
                                                                float v22415 = abs(v22409);
                                                                float v22428 = sqrt(1.0 - v22402);
                                                                float v22429 = mad(mad(mad(mad(mad(-0.0043601324, v22402, 0.019467467), v22402, -0.045130268), v22402, 0.08797309), v22402, -0.21453293), v22402, 1.5707964);
                                                                float v22432 = sqrt(1.0 - v22412);
                                                                float v22437 = mad(mad(mad(mad(mad(-0.0043601324, v22412, 0.019467467), v22412, -0.045130268), v22412, 0.08797309), v22412, -0.21453293), v22412, 1.5707964);
                                                                float v22446 = sqrt(1.0 - v22415);
                                                                float v22454 = mad(mad(mad(mad(mad(-0.0043601324, v22415, 0.019467467), v22415, -0.045130268), v22415, 0.08797309), v22415, -0.21453293), v22415, 1.5707964);
                                                                p22493 = (((((v21930.x * p21899) * saturate(mad(v21680, v21935, v21922.x))) * mad(-2.0, v22246, 3.0)) * mad(v22284, -2.0, 3.0)) * (v22291 * v22291)) * max(0.0, ((((-6.2831855) + select((-0.0) > v22377, v22410 * v22406, mad(-v22410, v22406, 3.1415927))) + select((-0.0) > v22390, v22429 * v22428, mad(-v22429, v22428, 3.1415927))) + select((-0.0) > v22407, v22437 * v22432, mad(-v22437, v22432, 3.1415927))) + select((-0.0) > v22409, v22454 * v22446, mad(-v22454, v22446, 3.1415927)));
                                                            } else {
                                                                p22493 = 0.0;
                                                            }
                                                            p22515 = p22493;
                                                        } else {
                                                            float4 v22072 = t0.Load<float4>(v21626);
                                                            float v22079 = v21691 * v21687;
                                                            float v22080 = v21691 * v21685;
                                                            float v22081 = v21691 * v21689;
                                                            float v22086 = -(0.5 * v21691);
                                                            float v22087 = mad(v21687, v22086, v22072.y);
                                                            float v22088 = mad(v21685, v22086, v22072.x);
                                                            float v22089 = mad(v21689, v22086, v22072.z);
                                                            float v22100 = mad(v21333 - v22089, v22081, mad(v21328 - v22088, v22080, (v21331 - v22087) * v22079));
                                                            float v22105 = saturate(select(v22100 == 0.0, 0.0, v22100 * (1.0 / mad(v22081, v22081, mad(v22080, v22080, v22079 * v22079)))));
                                                            float v22107 = mad(v22105, v22079, v22087 - v21331);
                                                            float v22110 = mad(v22105, v22080, v22088 - v21328);
                                                            float v22113 = mad(v22105, v22081, v22089 - v21333);
                                                            float v22115 = mad(v22113, v22113, mad(v22110, v22110, v22107 * v22107));
                                                            float v22117 = v22115 * f16tof32(asuint(v22072.w));
                                                            float v22124 = saturate(mad(-v22117, v22117, 1.0));
                                                            p22133 = ((v22124 * v22124) * p21899) * saturate(mad(v21935, v22115, v21922.x)); p22134 = select(v21917 == 0.0, 0.0, v21917 * (1.0 / (v22115 + v21493)));
                                                            v22145 = v21930.x * p22134;
                                                            v22147 = v22145 * p22133;
                                                            p22515 = v22147;
                                                        }
                                                    } else {
                                                        float v22047 = t0.Load<float>(min((v21620 + 12u) + v21622, 0x7fffffc0u));
                                                        float v22057 = f16tof32(asuint(v22047)) * v21680;
                                                        float v22062 = saturate(mad(-v22057, v22057, 1.0));
                                                        p22515 = (v21930.x * select(v21917 == 0.0, 0.0, (1.0 / (v21680 + v21493)) * v21917)) * (((v22062 * v22062) * p21899) * saturate(mad(v21680, v21935, v21922.x)));
                                                    }
                                                } else {
                                                    float v21940 = mad(v21687, v21919, -v21654);
                                                    float v21946 = mad(v21685, v21919, -v21656);
                                                    float v21950 = mad(v21689, v21919, -v21673);
                                                    float v21959 = saturate(max(0.0, (-v21919) + (-f16tof32(asuint(v21930.y) >> 16u))) * f16tof32(asuint(v21930.y)));
                                                    float2 v21968 = t0.Load<float2>(min((v21620 + 64u) + v21622, 0x7fffffc0u));
                                                    float4 v21973 = t0.Load<float4>(v21626);
                                                    float4 v21976 = t0.Load<float4>(v21633);
                                                    float v21985 = f16tof32(asuint(v21968.y) >> 16u);
                                                    float v21993 = saturate(mad(saturate(mad(-v21689, v21684 * v21673, mad(v21685, -(v21684 * v21656), -(v21687 * (v21684 * v21654))))), f16tof32(asuint(v21976.w)), f16tof32(asuint(v21976.w) >> 16u)));
                                                    float v21995 = 0.003921569 * ((float)(asuint(v21968.x) >> 24u));
                                                    float v22000 = f16tof32(asuint(v21973.w)) * v21680;
                                                    float v22002 = mad(v21995, v21687, v21654);
                                                    float v22003 = mad(v21995, v21685, v21656);
                                                    float v22006 = saturate(mad(-v22000, v22000, 1.0));
                                                    float v22007 = mad(v21995, v21689, v21673);
                                                    float v22008 = -v21993;
                                                    float v22017 = v21993 * v21993;
                                                    float v22026 = saturate(mad((v21959 * v21959) * (f16tof32(asuint(v21968.y)) + (-v21985)), mad(v21959, -2.0, 3.0), v21985) * sqrt(mad(v21950, v21950, mad(v21946, v21946, v21940 * v21940))));
                                                    p22133 = (((((v22006 * v22006) * p21899) * saturate(mad(v21680, v21935, v21922.x))) * v21993) * mad(v22017 * v22017, mad(v22008, v21993, mad(v22008, v21993, 3.0)), mad(v21993, v22008, v21993))) * mad(-(v22026 * v22026), mad(v22026, -2.0, 3.0), 1.0);
                                                    p22134 = select(v21917 == 0.0, 0.0, v21917 * (1.0 / ((v21917 + v21493) + mad(v22007, v22007, mad(v22003, v22003, v22002 * v22002)))));
                                                    v22145 = v21930.x * p22134;
                                                    v22147 = v22145 * p22133;
                                                    p22515 = v22147;
                                                }
                                                float v22517 = t0.Load<float>(v21633);
                                                float4 v22525 = t3.Load<float4>(((asuint(v22517) & 511u) << 4u) + ((v4.y >> 22u) & 12u));
                                                p22552 = v22525.z * v22525.w; p22557 = p22515; p22558 = v22525.y * v22525.w; p22559 = v22525.x * v22525.w;
                                            } else {
                                                p22552 = 0.0; p22557 = 0.0; p22558 = 0.0; p22559 = 0.0;
                                            }
                                            bool v22562 = 0.0 < p22557;
                                            float v22563 = 0.07957747 * p22557;
                                            p22583 = select(v22562, mad(v22563, p22552, p21565), p21565); p22584 = select(v22562, mad(v22563, p22558, p21566), p21566);
                                            p22585 = select(v22562, mad(v22563, p22559, p21567), p21567);
                                        } else {
                                            p22583 = p21565; p22584 = p21566; p22585 = p21567;
                                        }
                                        [branch] if (asuint(p21568) == v21612) { // 22582
                                            break;
                                        } else {
                                            uint v22614 = p21564 + 1u;
                                            [branch] if (v22614 < 4096u) { // 22612
                                                p21564 = v22614; p21565 = p22583; p21566 = p22584; p21567 = p22585; p21568 = asfloat(v21612 ^ asuint(p21568));
                                            } else {
                                                return;
                                            }
                                        }
                                    }
                                    p22619 = p22583; p22620 = p22584; p22621 = p22585;
                                }
                                uint v22646 = p21499 + 1u;
                                [branch] if (v22646 == 8u) { // 22618
                                    break;
                                } else {
                                    p21499 = v22646; p21500 = p22619; p21501 = p22620; p21502 = p22621;
                                }
                            }
                            p22651 = p22619; p22652 = p22620; p22653 = p22621;
                        }
                        p22683 = p22651; p22684 = p22652; p22685 = p22653;
                    }
                    float v22717 = min(150.0, p20982);
                    float v22736 = exp2(((-1.442695) * v21337) * v22717);
                    float v22743 = exp2(((-1.442695) * v21340) * v22717);
                    float v22752 = exp2(((-1.442695) * v21343) * v22717);
                    float v22762 = (select(p21318 == 0.0, 0.0, p21318 * (1.0 / v21337)) * p22685) * saturate(1.0 - v22736);
                    float v22767 = (select(p21317 == 0.0, 0.0, p21317 * (1.0 / v21340)) * p22684) * saturate(1.0 - v22743);
                    float v22769 = (select(p21316 == 0.0, 0.0, p21316 * (1.0 / v21343)) * p22683) * saturate(1.0 - v22752);
                    [branch] if (v17463) { // 22682
                        p22807 = v22736; p22808 = v22743; p22809 = v22752;
                    } else {
                        float v22776 = v807 * (-v21344);
                        float v22779 = mad(-1.3225, mad(-v22776, v22776, 1.0), 1.0);
                        float v22786 = select(0.0 <= v22779, mad(-1.15, v425, mad(1.15, v22776, sqrt(v22779)) * v21344), 0.0);
                        float v22791 = select(or(0.0 < v22786, 0.0 > v22786), 1.0, 0.0);
                        bool v22793 = v22791 == 0.0;
                        p22807 = select(v22793, 0.0, v22791 * v22736); p22808 = select(v22793, 0.0, v22791 * v22743); p22809 = select(v22793, 0.0, v22791 * v22752);
                    }
                    [branch] if (and(v645, v643)) { // 22802
                        p22847 = p22807; p22848 = p22808; p22849 = p22809; p22850 = v22769; p22851 = v22767; p22852 = v22762;
                    } else {
                        float v22814 = 1.0 - max(0.0001, v21344 * v807);
                        float v22815 = v22814 * v22814;
                        float v22820 = mad((v22815 * v22815) * v22814, -0.98, 0.98);
                        bool v22823 = v22820 == 0.0;
                        p22847 = p22807; p22848 = p22808; p22849 = p22809; p22850 = select(or(v22823, v22769 == 0.0), 0.0, v22820 * v22769);
                        p22851 = select(or(v22823, v22767 == 0.0), 0.0, v22820 * v22767); p22852 = select(or(v22823, v22762 == 0.0), 0.0, v22820 * v22762);
                    }
                }
                p22953 = mad(p20894 * p17343, p22849, select(v648, mad(p22849, p20892, p22850), mad(p22850, p20894, p20892)));
                p22954 = mad(p20895 * p17344, p22848, select(v648, mad(p22848, p20897, p22851), mad(p22851, p20895, p20897)));
                p22955 = mad(p20893 * p17345, p22847, select(v648, mad(p22847, p20896, p22852), mad(p22852, p20893, p20896)));
            }
            [branch] if ((v705.y & 64u) == 0u) { // 22934
                p23019 = p22953; p23020 = p22954; p23021 = p22955;
            } else {
                bool v23012 = select(or(or(0.0 < p528, 0.0 > p528), or(0.0 < p529, 0.0 > p529)), true, or(0.0 < p530, 0.0 > p530));
                p23019 = asfloat(select(v23012, asuint(p528), asuint(p22953))); p23020 = select(v23012, p529, p22954); p23021 = select(v23012, p530, p22955);
            }
            p23042 = p23019; p23043 = p23020; p23044 = p23021;
        }
        bool v23086 = or(v599, false);
        [branch] if (v23086) { // 23023
            p28549 = p23042; p28550 = p23043; p28551 = p23044;
        } else {
            float p23249, p23250, p23251, p23681, p23682, p23683, p27969, p27970, p27971, p28527, p28528, p28529;
            float v23096 = v252 - asfloat(v194.x);
            float v23098 = v254 - asfloat(v194.y);
            bool v23100 = 0.0 > v425;
            uint4 v23101 = b129[145u];
            uint4 v23104 = b129[62u];
            float v23109 = t2.Load<float>(1820u + v171);
            float v23112 = asfloat(v23101.z) + v633;
            float v23114 = v23112 * v23112;
            bool v23116 = select(v23100, v23086, true);
            [branch] if (!v23116) { // 23094
                float v23118 = -v425;
                float v23120 = max(0.0, v633);
                float v23123 = select(v23120 == 0.0, 0.0, v23120 * (1.0 / v23118));
                uint v23125 = v4.y & 12u;
                float2 v23127 = r129.Load<float2>(1772u + v23125);
                float2 v23131 = r129.Load<float2>(1760u + v23125);
                float4 v23137 = t32.SampleLevel(s2, float2(mad(v23131.x, mad(v23123, v413, v23096), v23127.x), mad(v23131.y, mad(v23123, v415, v23098), v23127.y)), 0.0);
                float2 v23142 = t2.Load<float2>(600u + v171);
                float v23148 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                float v23150 = v23098 - v23142.y;
                float v23151 = v23096 - v23142.x;
                float v23164 = v23148 * v23137.x;
                float v23165 = v23148 * v23137.y;
                float v23167 = v23148 * v23137.z;
                [branch] if (0.0 >= saturate(((sqrt(mad(v23151, v23151, mad(v23150, v23150, v23114))) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z))) { // 23117
                    p23249 = v23164; p23250 = v23165; p23251 = v23167;
                } else {
                    float v23170 = abs(v413);
                    float v23171 = abs(v415);
                    float v23172 = abs(v425);
                    bool v23175 = and(v23172 >= v23170, v23172 >= v23171);
                    bool v23176 = v23171 >= v23170;
                    bool v23180 = v415 < 0.0;
                    float v23181 = -v415;
                    float v23186 = 1.0 / abs(select(v23175, v425, select(v23176, v415, v413)) * 2.0);
                    bool v23188 = v413 < 0.0;
                    float v23203 = mad((select(v23175, -v413, select(v23176, v413, select(v23188, v425, v23118))) * v23186) + 1.5, 2.0, -3.0);
                    float v23204 = mad((select(v23175, v23181, select(v23176, select(v23180, v23118, v425), v23181)) * v23186) + 1.5, 2.0, -3.0);
                    float v23205 = -v23203;
                    float v23206 = -v23204;
                    uint v23207 = (uint)select(v23175, 5.0, select(v23176, select(v23180, 3.0, 2.0), select(v23188, 1.0, 0.0)));
                    bool v23208 = v23207 == 1u;
                    bool v23210 = v23207 == 2u;
                    bool v23211 = v23207 == 3u;
                    bool v23213 = v23207 == 4u;
                    bool v23216 = v23207 == 5u;
                    float v23217 = select(v23216, v23205, select(or(v23213, or(v23211, v23210)), v23203, select(v23208, -1.0, 1.0)));
                    float v23221 = select(or(v23216, v23213), v23206, select(v23211, -1.0, select(v23210, 1.0, v23206)));
                    float v23226 = select(v23216, -1.0, select(v23213, 1.0, select(v23211, v23206, select(v23210, v23204, select(v23208, v23203, v23205)))));
                    float4 v23227 = t26.SampleLevel(s2, float3(v23217, v23221, v23226), 0.0);
                    float4 v23232 = t27.SampleLevel(s2, float3(v23217, v23221, v23226), 0.0);
                    p23249 = mad(v23232.x, v23164, v23148 * v23227.x); p23250 = mad(v23232.y, v23165, v23148 * v23227.y); p23251 = mad(v23232.z, v23167, v23148 * v23227.z);
                }
            }
            [branch] if (v23100) { // 23248
                p23681 = p23249; p23682 = p23250; p23683 = p23251;
            } else {
                float p23287, p23542, p23543, p23544, p23647, p23648, p23649;
                float2 v23265 = t2.Load<float2>(600u + v171);
                float v23268 = v23098 - v23265.y;
                float v23269 = v23096 - v23265.x;
                float v23279 = sqrt(mad(v256, v256, mad(v254, v254, v252 * v252)));
                [branch] if (0.0 < saturate(((sqrt(mad(v23269, v23269, mad(v23268, v23268, v23114))) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z))) { // 23260
                    p23287 = 0.0;
                } else {
                    p23287 = saturate(0.02 * ((-100.0) + v23279));
                }
                [branch] if (0.0 >= p23287) { // 23286
                    p23542 = 0.0; p23543 = 0.0; p23544 = 0.0;
                } else {
                    float p23519, p23520, p23521;
                    uint4 v23290 = b129[173u];
                    uint4 v23292 = b129[174u];
                    float v23294 = (float)v23290.w;
                    float v23296 = 1.0 / v23294;
                    float v23300 = asfloat(v23292.x) * mad(v23296, 0.5, 1.0);
                    [branch] if (or(abs(v254) > v23300, abs(v252) > v23300)) { // 23289
                        p23519 = 0.0; p23520 = 0.0; p23521 = 0.0;
                    } else {
                        uint v23308 = (asuint(v23294) & 0x7fffffu) | 0x800000u;
                        uint v23326 = asuint(v23296) - ((uint)(int)round(((float)(int)(v23308 * ((asuint(v23296) & 0x7fffffu) | 0x800000u))) * ((asfloat(asuint(v23296) & 0x7fffffffu) * asfloat(asuint(v23294) & 0x7f800000u)) * (1.1920929e-07f))));
                        uint v23330 = (v23308 * ((v23326 & 0x7fffffu) | 0x800000u)) << 1u;
                        float v23341 = 1.0 / asfloat(v23292.x);
                        uint v23344 = (uint)((4.2949668e+09f) * asfloat(select((((asuint(v23294) >> 23u) & 255u) - 1u) <= 250u, (v23326 - select((int)v23330 > (int)v23308, 1u, 0u)) + select((int)v23330 < (int)(0u - v23308), 1u, 0u), asuint(v23296))));
                        float v23345 = mad(v23294, mad(v23096, v23341, 1.0), -0.5);
                        float v23351 = mad(v23294, mad(v23098, v23341, 1.0), -0.5);
                        uint v23357 = WaveReadLaneFirst((uint)(int)v23345);
                        float v23362 = frac(v23351);
                        float v23364 = select(v23362 >= 1.0, 0.99999994, v23362);
                        uint64_t v23366 = (uint64_t)(v23344 + ((uint)((((uint64_t)v23344) * ((uint64_t)((0u - v23290.w) * v23344))) >> 32)));
                        uint v23371 = v23357 - (((uint)((((uint64_t)v23357) * v23366) >> 32)) * v23290.w);
                        uint v23372 = WaveReadLaneFirst((uint)(int)v23351);
                        uint v23377 = select(v23290.w <= v23371, v23371 - v23290.w, v23371);
                        uint v23386 = v23372 - (((uint)((((uint64_t)v23372) * v23366) >> 32)) * v23290.w);
                        uint4 v23387 = b129[177u];
                        uint v23393 = select(v23290.w <= v23386, v23386 - v23290.w, v23386);
                        float v23397 = 1.0 / ((abs(v413) + v425) + abs(v415));
                        uint v23399 = v23357 + 1u;
                        uint v23405 = v23399 - (((uint)((((uint64_t)v23399) * v23366) >> 32)) * v23290.w);
                        uint v23409 = select(v23290.w <= v23405, v23405 - v23290.w, v23405);
                        float v23410 = (float)v23387.x;
                        uint v23416 = v23372 + 1u;
                        float v23417 = mad((v413 - v415) * 0.5, v23397, 0.5) * v23410;
                        float v23423 = (-0.5) + v23410;
                        float v23424 = mad((v415 + v413) * 0.5, v23397, 0.5) * v23410;
                        float v23426 = 1.0 / ((float)(v23387.x * v23290.w));
                        uint v23427 = v23416 - (((uint)((((uint64_t)v23416) * v23366) >> 32)) * v23290.w);
                        float v23431 = max(min(v23417, 0.5), min(max(v23417, 0.5), v23423));
                        float v23435 = max(min(v23424, 0.5), min(max(v23424, 0.5), v23423));
                        uint v23440 = select(v23290.w <= v23427, v23427 - v23290.w, v23427);
                        float v23441 = mad(v23410, (float)(int)select(v23290.w <= v23377, v23377 - v23290.w, v23377), v23435);
                        float v23442 = mad(v23410, (float)(int)select(v23290.w <= v23393, v23393 - v23290.w, v23393), v23431);
                        float v23445 = mad(v23410, (float)(int)select(v23290.w <= v23409, v23409 - v23290.w, v23409), v23435);
                        float v23449 = select(v23441 == 0.0, 0.0, v23441 * v23426);
                        float v23453 = select(v23442 == 0.0, 0.0, v23442 * v23426);
                        float v23454 = mad(v23410, (float)(int)select(v23290.w <= v23440, v23440 - v23290.w, v23440), v23431);
                        float4 v23455 = t19.SampleLevel(s2, float2(v23449, v23453), 0.0);
                        float v23461 = select(v23445 == 0.0, 0.0, v23445 * v23426);
                        float v23464 = select(v23454 == 0.0, 0.0, v23454 * v23426);
                        float4 v23465 = t19.SampleLevel(s2, float2(v23461, v23453), 0.0);
                        float4 v23470 = t19.SampleLevel(s2, float2(v23449, v23464), 0.0);
                        float4 v23477 = t19.SampleLevel(s2, float2(v23461, v23464), 0.0);
                        float v23484 = frac(v23345);
                        float v23486 = select(v23484 >= 1.0, 0.99999994, v23484);
                        float v23487 = 1.0 - v23364;
                        float v23491 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                        float v23493 = 1.0 - v23486;
                        float v23495 = v23487 * v23493;
                        float v23497 = v23487 * v23486;
                        float v23499 = v23364 * v23486;
                        float v23503 = v23493 * v23364;
                        p23519 = v23491 * mad(v23477.y, v23499, mad(v23470.y, v23503, mad(v23465.y, v23497, v23455.y * v23495)));
                        p23520 = v23491 * mad(v23477.x, v23499, mad(v23470.x, v23503, mad(v23465.x, v23497, v23455.x * v23495)));
                        p23521 = v23491 * mad(v23477.z, v23499, mad(v23470.z, v23503, mad(v23465.z, v23497, v23455.z * v23495)));
                    }
                    p23542 = p23521 * p23287; p23543 = p23519 * p23287; p23544 = p23520 * p23287;
                }
                float v23565 = select(and(0.0 == p23542, and(0.0 == p23543, 0.0 == p23544)), 0.0, p23287);
                [branch] if (1.0 > v23565) { // 23541
                    float v23569 = abs(v413);
                    float v23570 = abs(v415);
                    float v23571 = abs(v425);
                    bool v23574 = and(v23571 >= v23569, v23571 >= v23570);
                    bool v23575 = v23570 >= v23569;
                    bool v23579 = v415 < 0.0;
                    float v23580 = -v415;
                    float v23581 = -v425;
                    float v23586 = 1.0 / abs(select(v23574, v425, select(v23575, v415, v413)) * 2.0);
                    bool v23588 = v413 < 0.0;
                    float v23600 = 1.0 - v23565;
                    float v23605 = mad((select(v23574, v413, select(v23575, v413, select(v23588, v425, v23581))) * v23586) + 1.5, 2.0, -3.0);
                    float v23606 = mad((select(v23574, v23580, select(v23575, select(v23579, v23581, v425), v23580)) * v23586) + 1.5, 2.0, -3.0);
                    float v23607 = -v23605;
                    float v23608 = -v23606;
                    uint v23609 = (uint)select(v23574, 4.0, select(v23575, select(v23579, 3.0, 2.0), select(v23588, 1.0, 0.0)));
                    bool v23610 = v23609 == 1u;
                    bool v23612 = v23609 == 2u;
                    bool v23613 = v23609 == 3u;
                    bool v23615 = v23609 == 4u;
                    bool v23618 = v23609 == 5u;
                    float4 v23629 = t33.SampleLevel(s2, float3(select(v23618, v23607, select(or(v23615, or(v23613, v23612)), v23605, select(v23610, -1.0, 1.0))), select(or(v23618, v23615), v23608, select(v23613, -1.0, select(v23612, 1.0, v23608))), select(v23618, -1.0, select(v23615, 1.0, select(v23613, v23608, select(v23612, v23606, select(v23610, v23605, v23607)))))), 0.0);
                    float v23636 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                    p23647 = mad(v23636, v23629.z * v23600, p23542); p23648 = mad(v23636, v23629.y * v23600, p23543); p23649 = mad(v23636, v23629.x * v23600, p23544);
                } else {
                    p23647 = p23542; p23648 = p23543; p23649 = p23544;
                }
                float3 v23655 = t2.Load<float3>(1824u + v171);
                uint v23660 = 0x7fffffffu & asuint(1.0 / v23655.x);
                float v23668 = mad(saturate(select(v23279 == 0.0, 0.0, asfloat(select(v23660 == 0x7f800000u, v23660, asuint(1.0 / v23655.x))) * v23279)), 1.0 - v23109, v23109);
                p23681 = v23655.z * (v23668 * p23649); p23682 = v23655.z * (v23668 * p23648); p23683 = v23655.z * (v23668 * p23647);
            }
            [branch] if ((p747 & 0x400020u) == 0u) { // 23680
                p27969 = p23681; p27970 = p23682; p27971 = p23683;
            } else {
                float p26602, p26603, p26604, p26605, p26606, p26607, p27821, p27822, p27823, p27824, p27825, p27826, p27951, p27952, p27953, p27954;
                float p27955, p27956;
                bool v23709 = 0.0 < v425;
                float v23713 = asfloat(v23101.w) + asfloat(v23101.w);
                float v23717 = (asfloat(v194.z) + p632) - v256;
                float v23730 = max(0.0001, select(v23717 == 0.0, 0.0, v23717 * select(or(v23709, v23100), 1.0 / v425, 0.0)));
                [branch] if ((p747 & 32u) == 0u) { // 23703
                    p26602 = 1.0; p26603 = 0.0; p26604 = 1.0; p26605 = 1.0; p26606 = 0.0; p26607 = 0.0;
                } else {
                    float p26577, p26578, p26579, p26580, p26581, p26582;
                    uint4 v23737 = b129[183u];
                    float v23750 = saturate(mad(sqrt(mad(v256, v256, mad(v252, v252, v254 * v254))), asfloat(v23737.z), asfloat(v23737.w))) * saturate(mad(v23713, asfloat(v23737.x), asfloat(v23737.y)));
                    bool v23753 = and(v645, v643);
                    bool v23756 = or(0.0 == v23750, and(v23100, v23753));
                    [branch] if (v23756) { // 23732
                        p26577 = 1.0; p26578 = 0.0; p26579 = 1.0; p26580 = 1.0; p26581 = 0.0; p26582 = 0.0;
                    } else {
                        float p23783, p23784, p23785, p23786, p23871, p23872;
                        [branch] if (v23753) { // 23764
                            p23783 = mad(v23730, v413, v252); p23784 = mad(v23730, v415, v254); p23785 = v23713; p23786 = mad(v23730, v425, v256);
                        } else {
                            p23783 = v252; p23784 = v254; p23785 = select(v23100, v23730, v23713); p23786 = v256;
                        }
                        float v23792 = asfloat(v23104.x) + asfloat(v23101.z);
                        float v23795 = mad(v425, v425, mad(v413, v413, v415 * v415));
                        float v23797 = 4.0 * v23795;
                        float2 v23801 = t2.Load<float2>(600u + v171);
                        float v23805 = v23098 - v23801.y;
                        float v23807 = v23096 - v23801.x;
                        float v23812 = mad(v23807, v23807, mad(v23805, v23805, v23114));
                        float v23818 = mad(v23112, v425, mad(v23807, v413, v23805 * v415)) * 2.0;
                        float v23822 = mad(v23818, v23818, -(v23797 * mad(-v23792, v23792, v23812)));
                        float v23829 = saturate(((sqrt(v23812) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z));
                        bool v23831 = select(0.0 == v23795, false, true);
                        bool v23832 = select(0.0 > v23822, false, v23831);
                        float v23833 = sqrt(v23822);
                        float v23837 = 1.0 / (v23795 + v23795);
                        float v23841 = (-v23818) - v23833;
                        float v23842 = v23833 - v23818;
                        bool v23846 = v23837 == 0.0;
                        float v23849 = select(v23832, select(or(v23841 == 0.0, v23846), 0.0, v23841 * v23837), -1.0);
                        float v23855 = select(v23832, select(or(v23842 == 0.0, v23846), 0.0, v23842 * v23837), -1.0);
                        bool v23858 = 0.0 < v23829;
                        [branch] if (0.0 >= v23829) { // 23782
                            p23871 = max(v23849, v23855); p23872 = v23713;
                        } else {
                            float v23861 = min(v23849, v23855);
                            p23871 = 0.0; p23872 = asfloat(select(0.0 > v23861, asuint(v23713), asuint(v23861)));
                        }
                        float v23879 = select(v23858, min(p23872, p23785), 0.0);
                        float v23881 = min(select(v23858, p23785, p23871), p23785);
                        [branch] if (select(v23879 < v23881, v23756, true)) { // 23870
                            p26577 = 1.0; p26578 = 0.0; p26579 = 1.0; p26580 = 1.0; p26581 = 0.0; p26582 = 0.0;
                        } else {
                            float p24027, p24330, p24331, p24332, p24333, p24334, p24335, p24337, p24455, p25033, p25034, p25035, p25036, p25037, p25038, p25039;
                            float p25040, p25041, p25042, p25043, p25044, p25045, p25351, p25352, p25353, p26544, p26545, p26546, p26547, p26548, p26549;
                            uint p24028, p24336;
                            float v23899 = p23784 - asfloat(v194.y);
                            float v23901 = p23783 - asfloat(v194.x);
                            float v23904 = p23786 - asfloat(v194.z);
                            float v23907 = asfloat(v23104.y) + asfloat(v23101.z);
                            float v23908 = v23899 - v23801.y;
                            float v23909 = v23901 - v23801.x;
                            float v23910 = asfloat(v23101.z) + v23904;
                            float v23920 = mad(v23910, v425, mad(v23909, v413, v23908 * v415)) * 2.0;
                            float v23925 = mad(v23920, v23920, -(v23797 * mad(-v23907, v23907, mad(v23910, v23910, mad(v23909, v23909, v23908 * v23908)))));
                            bool v23929 = select(0.0 > v23925, false, v23831);
                            float v23930 = sqrt(v23925);
                            float v23935 = (-v23920) - v23930;
                            float v23936 = v23930 - v23920;
                            bool v23939 = v23837 == 0.0;
                            float v23942 = select(v23929, select(or(v23935 == 0.0, v23939), 0.0, v23935 * v23837), -1.0);
                            float v23947 = select(v23929, select(or(v23936 == 0.0, v23939), 0.0, v23936 * v23837), -1.0);
                            uint4 v23948 = b131[2u];
                            float v23955 = mad(0.001, v23899, -asfloat(v23948.z));
                            float v23962 = mad(0.001, v23901, -asfloat(v23948.y));
                            float v23967 = asfloat(v23948.x) + mad(0.001, v23904, -asfloat(v23948.w));
                            float v23971 = mad(v23967, v425, mad(v23962, v413, v23955 * v415)) * 2.0;
                            float v23977 = mad(v23971, v23971, -(v23797 * mad(-asfloat(v23948.x), asfloat(v23948.x), mad(v23967, v23967, mad(v23962, v23962, v23955 * v23955)))));
                            bool v23980 = select(0.0 > v23977, false, v23831);
                            float v23981 = sqrt(v23977);
                            float v23986 = (-v23971) - v23981;
                            float v23987 = v23981 - v23971;
                            bool v23990 = v23837 == 0.0;
                            float v23999 = 1000.0 * select(v23980, select(or(v23986 == 0.0, v23990), 0.0, v23986 * v23837), -1.0);
                            float v24002 = 1000.0 * select(v23980, select(or(v23987 == 0.0, v23990), 0.0, v23987 * v23837), -1.0);
                            bool v24006 = and(0.0 < v24002, 0.0 < v23999);
                            [branch] if (select(v24006, v23756, true)) { // 23897
                                p24027 = v24002;
                            } else {
                                float v24012 = r132.Load<float>(56u + ((v4.y >> 6u) & 12u));
                                bool v24014 = v24012 < v23881;
                                p24027 = select(v24014, min(min(v23881, v23999), v24002), v24002); p24028 = select(v24014, 0u, 1u);
                            }
                            bool v24031 = 0u != select(select(v24006, false, true), 1u, p24028);
                            float v24040 = rsqrt(v23795);
                            uint4 v24041 = b129[73u];
                            uint4 v24045 = b129[128u];
                            uint4 v24047 = b131[11u];
                            uint4 v24051 = b131[12u];
                            uint4 v24053 = b131[14u];
                            float v24058 = min(asfloat(v24045.z), select(v24031, select(select(0.0 < v23942, v24031, 0.0 < v23947), min(v23881, max(v23942, v23947)), 0.0), p24027));
                            float v24060 = v24058 - v23879;
                            float v24068 = min(max(1e-06f, v24060 * (1.0 / max(1.0, round(0.005 * v24060)))), max(0.01, v24060));
                            float v24070 = min(mad(0.5, v24068, v23879), v24058);
                            float v24071 = mad(v24070, v415, v23899);
                            float v24073 = mad(v24070, v413, v23901);
                            float v24076 = mad(v24070, v425, v23904);
                            float v24079 = v24071 - v23801.y;
                            float v24080 = v24073 - v23801.x;
                            float v24081 = asfloat(v23101.z) + v24076;
                            float v24093 = saturate(asfloat(v24053.x) * v23879);
                            float v24104 = sqrt(mad(v24081, v24081, mad(v24080, v24080, v24079 * v24079)));
                            float v24108 = asfloat(v24047.w) * (asfloat(v24047.z) - v24093);
                            float v24111 = min(max(mad(asfloat(v24041.z), select(v425 == 0.0, 0.0, v24040 * v425), mad(asfloat(v24041.x), select(v413 == 0.0, 0.0, v24040 * v413), asfloat(v24041.y) * select(v415 == 0.0, 0.0, v24040 * v415))), -1.0), 1.0);
                            float v24113 = v24104 - asfloat(v23101.z);
                            float v24119 = asfloat(v24047.z) * v24093;
                            float v24130 = 1.0 - asfloat(v24047.z);
                            float v24148 = exp2(log2(saturate(0.00025 * v24113)) * 0.5);
                            uint v24151 = v4.y & 12u;
                            float v24153 = r129.Load<float>(1756u + v24151);
                            float4 v24156 = t16.SampleLevel(s2, float2(v24148, 0.375), 0.0);
                            float4 v24163 = t16.SampleLevel(s2, float2(v24148, 0.125), 0.0);
                            float4 v24172 = t16.SampleLevel(s2, float2(v24148, 0.625), 0.0);
                            float v24183 = asfloat(v24047.y) + (-1.0);
                            uint4 v24186 = b129[72u];
                            float v24192 = asfloat(v24051.y) - asfloat(v24051.x);
                            float v24195 = mad(v24192, saturate(mad(v24104, asfloat(v24053.y), asfloat(v24053.z))), asfloat(v24051.x)) * mad(v24183, saturate(select(select(asfloat(v24047.z) > v24093, false, true), mad(((-1.0) + v24093) * v24130, 1.0 / ((1.000001 - v24093) - v24108), 1.0), select(v24119 == 0.0, 0.0, v24119 * (1.0 / (v24108 + v24093))))), 1.0);
                            bool v24200 = v24195 == 0.0;
                            float v24202 = select(or(v24156.z == 0.0, v24200), 0.0, v24156.z * v24195);
                            float v24208 = select(or(v24156.y == 0.0, v24200), 0.0, v24156.y * v24195);
                            float v24215 = select(or(v24156.x == 0.0, v24200), 0.0, v24156.x * v24195);
                            float v24230 = select(or(v24172.y == 0.0, v24200), 0.0, v24172.y * v24195);
                            float v24233 = max(max(v24215, v24208), v24202);
                            float v24239 = select(or(v24172.z == 0.0, v24200), 0.0, v24172.z * v24195);
                            float v24245 = select(or(v24172.x == 0.0, v24200), 0.0, v24172.x * v24195);
                            [branch] if (select(v24153 > v24076, v23756, true)) { // 24026
                                p24330 = v24245; p24331 = v24239; p24332 = v24230; p24333 = 0.0; p24334 = 0.0; p24335 = 0.0; p24336 = 0x3f800000u; p24337 = 0.0;
                            } else {
                                uint4 v24263 = b129[33u];
                                uint4 v24266 = b129[34u];
                                float4 v24277 = t22.SampleLevel(s0, float2(mad(asfloat(v24263.x), v24073, asfloat(v24266.x)), mad(-asfloat(v24263.y), v24071, 1.0 - asfloat(v24266.y))), 0.0);
                                uint4 v24281 = b129[167u];
                                uint4 v24283 = b129[179u];
                                float v24288 = v24277.x - v24076;
                                float v24296 = saturate(select(v24288 == 0.0, 0.0, v24288 * (1.0 / ((1e-07f) + asfloat(v24281.w))))) * v24277.z;
                                uint v24298 = select(v24076 < (v24277.y - asfloat(v24283.x)), 0u, 0x3f800000u);
                                [branch] if (0.0 < v24296) { // 24262
                                    uint4 v24302 = b129[51u];
                                    uint4 v24306 = b129[57u];
                                    float v24311 = asfloat(v24302.z) * v24296;
                                    float v24314 = asfloat(v24302.y) * v24296;
                                    float v24316 = asfloat(v24302.x) * v24296;
                                    p24330 = mad(asfloat(v24306.x), v24296, v24245); p24331 = mad(asfloat(v24306.z), v24296, v24239); p24332 = mad(asfloat(v24306.y), v24296, v24230); p24333 = v24316;
                                    p24334 = v24314; p24335 = v24311; p24336 = v24298; p24337 = max(max(v24316, v24314), v24311);
                                } else {
                                    p24330 = v24245; p24331 = v24239; p24332 = v24230; p24333 = 0.0; p24334 = 0.0; p24335 = 0.0; p24336 = v24298; p24337 = 0.0;
                                }
                            }
                            float v24339 = 1.0 / asfloat(v23104.x);
                            float v24340 = -v24113;
                            float v24345 = saturate(select(v24340 == 0.0, 0.0, v24340 * v24339) + 1.0);
                            uint4 v24346 = b129[50u];
                            uint4 v24350 = b129[132u];
                            uint4 v24353 = b129[63u];
                            uint4 v24355 = b129[66u];
                            uint4 v24359 = b129[67u];
                            uint4 v24363 = b129[56u];
                            float v24383 = saturate(((-(v24113 - asfloat(v24359.x))) * asfloat(v24359.y)) + 1.0);
                            float4 v24384 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v24350.z), v24345, v24073), asfloat(v24353.x), 0.5), mad(mad(asfloat(v24350.w), v24345, v24071), asfloat(v24353.x), 0.5)), 0.0);
                            float v24392 = saturate(((-(v24113 - asfloat(v24355.x))) * asfloat(v24355.y)) + 1.0);
                            float v24400 = mad(asfloat(v24359.z), (v24383 * v24383) * v24383, asfloat(v24355.z) * ((v24392 * v24392) * v24392));
                            [branch] if (select(or(0.0 < v24384.x, 0.0 > v24384.x), v23756, true)) { // 24329
                                p24455 = 0.0;
                            } else {
                                uint4 v24433 = b129[131u];
                                uint4 v24435 = b129[169u];
                                float v24440 = saturate((v24113 - asfloat(v23104.x)) * asfloat(v23104.z)) - ((-0.05) + asfloat(v24433.w));
                                p24455 = asfloat(v24435.w) * (saturate(select((-v24440) == 0.0, 0.0, (-20.0) * v24440) + 1.0) * v24384.x);
                            }
                            float v24456 = asfloat(v194.y) + v24071;
                            float v24458 = asfloat(v194.x) + v24073;
                            float v24460 = asfloat(v194.z) + v24076;
                            uint4 v24464 = b128[1442u];
                            uint4 v24467 = b129[52u];
                            uint4 v24471 = b129[58u];
                            float v24486 = mad(asfloat(v24467.x), p24455, mad(asfloat(v24346.x), v24400, p24333));
                            float v24488 = 1.0 / (asfloat(v24464.y) * 0.5);
                            float v24490 = mad(asfloat(v24467.y), p24455, mad(asfloat(v24346.y), v24400, p24334));
                            float v24492 = mad(asfloat(v24467.z), p24455, mad(asfloat(v24346.z), v24400, p24335));
                            float v24499 = mad(asfloat(v24471.x), p24455, mad(asfloat(v24363.x), v24400, p24330));
                            float v24502 = mad(asfloat(v24471.y), p24455, mad(asfloat(v24363.y), v24400, p24332));
                            float v24505 = mad(asfloat(v24471.z), p24455, mad(asfloat(v24363.z), v24400, p24331));
                            float v24507 = (max(max(asfloat(v24346.x) * v24400, asfloat(v24346.y) * v24400), asfloat(v24346.z) * v24400) + p24337) + max(max(asfloat(v24467.x) * p24455, asfloat(v24467.y) * p24455), asfloat(v24467.z) * p24455);
                            float v24517 = v24507 + v24233;
                            float v24521 = mad(asfloat(v24186.y), v24507, asfloat(v24186.x) * v24233);
                            float v24524 = saturate(mad(select(v24458 == 0.0, 0.0, v24458 * v24488), 0.5, 0.5));
                            float v24528 = saturate(mad(select(v24456 == 0.0, 0.0, v24456 * v24488), 0.5, 0.5));
                            float v24532 = saturate(mad(select(v24460 == 0.0, 0.0, v24460 * v24488), 0.5, 0.5));
                            [branch] if (select(and(0.0 < v24532, and(0.0 < v24528, 0.0 < v24524)), v23756, true)) { // 24452
                                p25033 = v24499; p25034 = v24505; p25035 = v24502; p25036 = v24202; p25037 = v24208; p25038 = v24215; p25039 = v24486; p25040 = v24490; p25041 = v24492; p25042 = v24521;
                                p25043 = 0.0; p25044 = v24517; p25045 = v24517;
                            } else {
                                [branch] if (select(and(1.0 > v24532, and(1.0 > v24528, 1.0 > v24524)), v23756, true)) { // 24549
                                    p25033 = v24499; p25034 = v24505; p25035 = v24502; p25036 = v24202; p25037 = v24208; p25038 = v24215; p25039 = v24486; p25040 = v24490; p25041 = v24492; p25042 = v24521;
                                    p25043 = 0.0; p25044 = v24517; p25045 = v24517;
                                } else {
                                    uint p24596;
                                    float p24597, p24598, p24599, p24600, p24601, p24602, p24603, p24604, p24605, p24606, p24607, p24608, p24609, p25002, p25003, p25004;
                                    float p25005, p25006, p25007, p25008, p25009, p25010, p25011, p25012, p25013, p25014;
                                    float v24576 = asfloat(v24464.x) + (-1.0);
                                    uint v24587 = (uint)min(v24576, (float)((uint)(asfloat(v24464.x) * v24524)));
                                    uint v24589 = (uint)min(v24576, (float)((uint)(asfloat(v24464.x) * v24528)));
                                    uint v24591 = (uint)(min(v24576, (float)((uint)(asfloat(v24464.x) * v24532))) * 2.0);
                                    p24596 = 0u; p24597 = v24499; p24598 = v24505; p24599 = v24502; p24600 = v24202; p24601 = v24208; p24602 = v24215; p24603 = v24486; p24604 = v24490; p24605 = v24492;
                                    p24606 = v24521; p24607 = 0.0; p24608 = v24517; p24609 = v24517;
                                    [loop] while (true) { // 24595
                                        uint4 v24624 = t9.Load(uint4(v24587, v24589, p24596 + v24591, 0u));
                                        [branch] if (v24624.x == 0u) { // 24595
                                            p25002 = p24597; p25003 = p24598; p25004 = p24599; p25005 = p24600; p25006 = p24601; p25007 = p24602; p25008 = p24603; p25009 = p24604; p25010 = p24605; p25011 = p24606;
                                            p25012 = p24607; p25013 = p24608; p25014 = p24609;
                                        } else {
                                            uint4 v24711;
                                            float v24859, v24971, v24974, v24980, v24983, v24986, p24639, p24640, p24641, p24642, p24643, p24644, p24645, p24646, p24647, p24648;
                                            float p24649, p24650, p24651, p24950, p24951, p24952, p24953, p24954, p24955, p24956, p24957, p24958, p24959, p24960, p24961;
                                            uint p24638, p24652, p24837, p24838, p24839;
                                            uint v24636 = p24596 << 5u;
                                            p24638 = 0u; p24639 = p24597; p24640 = p24598; p24641 = p24599; p24642 = p24600; p24643 = p24601; p24644 = p24602; p24645 = p24603; p24646 = p24604; p24647 = p24605;
                                            p24648 = p24606; p24649 = p24607; p24650 = p24608; p24651 = p24609; p24652 = v24624.x;
                                            [loop] while (true) { // 24637
                                                uint v24681 = firstbitlow(p24652);
                                                uint v24682 = v24681 + v24636;
                                                uint v24684 = v24682 * 9u;
                                                float4 v24688 = t7[min((v24682 << 1u) | 1u, 0x7ffffffu)];
                                                uint v24698 = v24684 + 1443u;
                                                uint v24699 = v24698 << 4u;
                                                uint v24700 = v24684 + 1448u;
                                                uint4 v24702 = b128[v24698 & 0xfffffffu];
                                                uint4 v24706 = b128[(v24699 + 4u) >> 4u];
                                                v24711 = b128[(v24699 + 16u) >> 4u];
                                                uint v24713 = v24700 << 4u;
                                                uint4 v24715 = b128[v24700 & 0xfffffffu];
                                                uint4 v24719 = b128[(v24713 + 4u) >> 4u];
                                                uint4 v24724 = b128[(v24713 + 16u) >> 4u];
                                                uint4 v24730 = b128[(v24713 + 32u) >> 4u];
                                                uint4 v24736 = b128[(v24713 + 48u) >> 4u];
                                                float v24742 = v24458 - asfloat(v24702.x);
                                                float v24745 = v24456 - asfloat(v24706.y);
                                                float v24747 = v24460 - asfloat(v24706.z);
                                                float v24772 = mad(asfloat(v24730.z), v24747, mad(asfloat(v24724.z), v24745, asfloat(v24719.z) * v24742));
                                                float v24774 = mad(asfloat(v24730.y), v24747, mad(asfloat(v24724.y), v24745, asfloat(v24719.y) * v24742));
                                                float v24776 = mad(asfloat(v24730.x), v24747, mad(asfloat(v24724.x), v24745, asfloat(v24715.x) * v24742));
                                                uint v24777 = 1u << (v24681 & 31u);
                                                float v24783 = mad(-asfloat(v24736.z), v24774, mad(asfloat(v24736.y), v24772, 1.0));
                                                float v24794 = sqrt(mad(4.0 * v24774, asfloat(select(or(asfloat(v24736.z) < 0.0, asfloat(v24736.z) > 0.0), v24736.z, 0x38d1b717u)), v24783 * v24783)) - v24783;
                                                float v24797 = select(v24794 == 0.0, 0.0, v24794 * (1.0 / (asfloat(select(or(asfloat(v24736.z) < 0.0, asfloat(v24736.z) > 0.0), v24736.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v24736.z) < 0.0, asfloat(v24736.z) > 0.0), v24736.z, 0x38d1b717u)))));
                                                float v24804 = select(v24772 == 0.0, 0.0, v24772 * (1.0 / mad(v24797, asfloat(v24736.z), 1.0)));
                                                float v24810 = select(v24776 == 0.0, 0.0, v24776 * (1.0 / mad(asfloat(v24736.x), v24804, mad(v24797, asfloat(v24736.w), 1.0))));
                                                [branch] if (((v24711.w >> 2u) & 1u) != 1u) { // 24637
                                                    uint v24832 = select(1.0 > sqrt(mad(v24810, v24810, mad(v24804, v24804, v24797 * v24797))), 0x3f800000u, 0u);
                                                    p24837 = v24832; p24838 = v24832; p24839 = v24832;
                                                } else {
                                                    p24837 = select(abs(v24804) < 1.0, 0x3f800000u, 0u); p24838 = select(abs(v24797) < 1.0, 0x3f800000u, 0u); p24839 = select(abs(v24810) < 1.0, 0x3f800000u, 0u);
                                                }
                                                uint4 v24850 = b128[(((v24684 + 1447u) << 4u) | 12u) >> 4u];
                                                v24859 = (((0.003921569 * asfloat(p24839)) * asfloat(p24838)) * asfloat(p24837)) * ((float)(v24850.w & 255u));
                                                bool v24869 = v24859 == 0.0;
                                                float v24872 = select(or(v24869, v24688.z == 0.0), 0.0, v24859 * v24688.z);
                                                float v24879 = select(or(v24869, v24688.y == 0.0), 0.0, v24859 * v24688.y);
                                                float v24886 = select(or(v24869, v24688.x == 0.0), 0.0, v24859 * v24688.x);
                                                [branch] if ((v24711.w & 3u) == 0u) { // 24836
                                                    p24950 = p24642; p24951 = p24643; p24952 = p24644; p24953 = p24645; p24954 = p24646; p24955 = p24647; p24956 = v24886; p24957 = v24879; p24958 = v24872; p24959 = 0.0;
                                                    p24960 = 0.0; p24961 = 0.0;
                                                } else {
                                                    float v24890 = 1.0 - v24859;
                                                    float v24891 = v24886 - p24639;
                                                    float v24892 = v24879 - p24641;
                                                    float v24893 = v24872 - p24640;
                                                    float v24895 = 0.0 - p24651;
                                                    float v24896 = 0.0 - p24648;
                                                    float v24903 = 0.0 - p24650;
                                                    float v24904 = -v24859;
                                                    p24950 = v24890 * p24642; p24951 = v24890 * p24643; p24952 = v24890 * p24644; p24953 = mad(v24904, p24645, p24645); p24954 = mad(v24904, p24646, p24646);
                                                    p24955 = mad(v24904, p24647, p24647); p24956 = select(or(v24891 == 0.0, v24869), 0.0, v24891 * v24859); p24957 = select(or(v24892 == 0.0, v24869), 0.0, v24892 * v24859);
                                                    p24958 = select(or(v24893 == 0.0, v24869), 0.0, v24893 * v24859); p24959 = select(or(v24896 == 0.0, v24869), 0.0, v24896 * v24859);
                                                    p24960 = select(or(v24895 == 0.0, v24869), 0.0, v24895 * v24859); p24961 = select(or(v24903 == 0.0, v24869), 0.0, v24903 * v24859);
                                                }
                                                v24971 = p24648 + p24959;
                                                v24974 = p24640 + p24958;
                                                v24980 = p24641 + p24957;
                                                v24983 = p24639 + p24956;
                                                v24986 = p24961 + p24650;
                                                [branch] if (p24652 == v24777) { // 24949
                                                    break;
                                                } else {
                                                    uint v24997 = p24638 + 1u;
                                                    [branch] if (v24997 < 4096u) { // 24995
                                                        p24638 = v24997; p24639 = v24983; p24640 = v24974; p24641 = v24980; p24642 = p24950; p24643 = p24951; p24644 = p24952; p24645 = p24953; p24646 = p24954; p24647 = p24955;
                                                        p24648 = v24971; p24649 = mad(mad(0.032258064 * ((-1.0) + p24649), (float)((v24711.w >> 8u) & 31u), 1.0 - p24649), v24859, p24649); p24650 = v24986;
                                                        p24651 = p24651 + p24960; p24652 = v24777 ^ p24652;
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p25002 = v24983; p25003 = v24974; p25004 = v24980; p25005 = p24950; p25006 = p24951; p25007 = p24952; p25008 = p24953; p25009 = p24954; p25010 = p24955; p25011 = v24971;
                                            p25012 = mad(mad(0.032258064 * ((-1.0) + p24649), (float)((v24711.w >> 8u) & 31u), 1.0 - p24649), v24859, p24649); p25013 = v24986; p25014 = p24651 + p24960;
                                        }
                                        uint v25027 = p24596 + 1u;
                                        [branch] if (v25027 == 2u) { // 25001
                                            break;
                                        } else {
                                            p24596 = v25027; p24597 = p25002; p24598 = p25003; p24599 = p25004; p24600 = p25005; p24601 = p25006; p24602 = p25007; p24603 = p25008; p24604 = p25009; p24605 = p25010;
                                            p24606 = p25011; p24607 = p25012; p24608 = p25013; p24609 = p25014;
                                        }
                                    }
                                    p25033 = p25002; p25034 = p25003; p25035 = p25004; p25036 = p25005; p25037 = p25006; p25038 = p25007; p25039 = p25008; p25040 = p25009; p25041 = p25010; p25042 = p25011;
                                    p25043 = p25012; p25044 = p25013; p25045 = p25014;
                                }
                            }
                            bool v25058 = 0.0 < p25044;
                            float v25059 = 1.0 / p25044;
                            float v25072 = select(v25058, select(p25045 == 0.0, 0.0, v25059 * p25045), 1.0);
                            [branch] if (select(0.0 == p25043, v23756, true)) { // 25032
                                p25351 = 0.0; p25352 = 0.0; p25353 = 0.0;
                            } else {
                                float p25153, p25154, p25155, p25156;
                                uint4 v25081 = b130[33u];
                                uint4 v25086 = b130[34u];
                                uint4 v25091 = b130[35u];
                                float v25115 = asfloat(v25081.w) + mad(asfloat(v25081.z), v24460, mad(asfloat(v25081.y), v24456, asfloat(v25081.x) * v24458));
                                float v25117 = asfloat(v25086.w) + mad(asfloat(v25086.z), v24460, mad(asfloat(v25086.y), v24456, asfloat(v25086.x) * v24458));
                                float v25120 = mad(v25115, 2.0, -1.0);
                                float v25122 = mad(v25117, 2.0, -1.0);
                                [branch] if (or(abs(v25122) > 1.0, abs(v25120) > 1.0)) { // 25080
                                    p25153 = 1.0; p25154 = 0.0; p25155 = 0.0; p25156 = 0.0;
                                } else {
                                    float4 v25141 = t20.SampleLevel(s2, float2(v25115, v25117), 1.0);
                                    p25153 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v25120)), asfloat(0x7fffffffu & asuint(v25122))))); p25154 = v25141.x; p25155 = v25141.y;
                                    p25156 = v25141.z;
                                }
                                float v25164 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                float3 v25167 = t2.Load<float3>(1996u + v171);
                                float v25171 = mad(v25167.z, v24458, v25167.x);
                                float v25172 = mad(v25167.z, v24456, v25167.y);
                                float4 v25173 = t23.SampleLevel(s2, float3(v25171, v25172, 0.0), 0.0);
                                float4 v25177 = t13.SampleLevel(s2, float3(v25171, v25172, 0.0), 0.0);
                                float4 v25185 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v24076))), 0.0);
                                uint4 v25194 = b129[134u];
                                uint4 v25196 = b129[148u];
                                uint4 v25198 = b129[68u];
                                uint4 v25201 = b130[3u];
                                uint4 v25203 = b129[162u];
                                uint4 v25205 = b129[161u];
                                uint4 v25207 = b129[69u];
                                float v25213 = saturate(asfloat(v25194.w) * v24076);
                                float v25220 = saturate(mad(asfloat(v25196.z), max(max(p25039, p25040), p25041), -1.0) * (-2.0)) * select(v25058, select(p25042 == 0.0, 0.0, v25059 * p25042), p25042);
                                float v25233 = r129.Load<float>(1224u + v24151);
                                float v25238 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                float v25241 = mad(-v25220, v25220, 1.0);
                                float v25245 = saturate(exp2((-1.442695) * min(p25156, max(0.0, mad(p25155, asfloat(v25091.w) + mad(asfloat(v25091.z), v24460, mad(asfloat(v25091.y), v24456, asfloat(v25091.x) * v24458)), -p25154)))) + asfloat(v25198.y));
                                float v25250 = mad(asfloat(v25198.z) - v25245, p25153, v25245);
                                float v25255 = 0.07957747 * select(v25241 == 0.0, 0.0, v25241 * (1.0 / exp2(1.5 * log2(mad(-(v24111 + v24111), v25220, mad(v25220, v25220, 1.0))))));
                                float v25261 = v25250 * asfloat(p24336);
                                float v25288 = saturate(1.3333334 * ((-0.25) + v25250));
                                float v25290 = asfloat(v25205.z) * asfloat(p24336);
                                float v25297 = select(or(v24163.x == 0.0, v24200), 0.0, v24163.x * v24195) * v25288;
                                float v25298 = select(or(v24163.y == 0.0, v24200), 0.0, v24163.y * v24195) * v25288;
                                float v25299 = select(or(v24163.z == 0.0, v24200), 0.0, v24163.z * v24195) * v25288;
                                float v25301 = (mad(v25164 * (0.88622755 * (v25173.x - v25177.x)), v25213, v25164 * (0.88622755 * v25177.x)) * v25072) * v25290;
                                float v25302 = (mad(v25164 * (0.88622755 * (v25173.y - v25177.y)), v25213, v25164 * (0.88622755 * v25177.y)) * v25072) * v25290;
                                float v25304 = (mad(v25164 * (0.88622755 * (v25173.z - v25177.z)), v25213, v25164 * (0.88622755 * v25177.z)) * v25072) * v25290;
                                float v25327 = select(v25201.w == 0u, v25072, 1.0);
                                p25351 = mad(max(min(v25299, 0.0), min(max(v25299, 0.0), v25233)) * asfloat(p24336), v25327, mad(mad(v25238 * ((asfloat(v25207.z) * v25261) * v25185.z), v25255, v25304), p25041, (asfloat(v25203.w) * p25036) * v25304));
                                p25352 = mad(max(min(v25298, 0.0), min(max(v25298, 0.0), v25233)) * asfloat(p24336), v25327, mad(mad(v25238 * ((asfloat(v25207.y) * v25261) * v25185.y), v25255, v25302), p25040, (asfloat(v25203.w) * p25037) * v25302));
                                p25353 = mad(max(min(v25297, 0.0), min(max(v25297, 0.0), v25233)) * asfloat(p24336), v25327, mad(mad(v25238 * ((asfloat(v25207.x) * v25261) * v25185.x), v25255, v25301), p25039, (asfloat(v25203.w) * p25038) * v25301));
                            }
                            float v25363 = (-1.442695) * v24068;
                            float v25371 = exp2(v25363 * p25033);
                            float v25373 = exp2(v25363 * p25035);
                            float v25375 = exp2(v25363 * p25034);
                            float v25388 = (-200.0) + (v23881 - v23879);
                            float v25392 = ((1.0 - v25375) * p25351) * (1.0 / max(1e-06f, p25034));
                            float v25393 = ((1.0 - v25371) * p25353) * (1.0 / max(1e-06f, p25033));
                            float v25394 = ((1.0 - v25373) * p25352) * (1.0 / max(1e-06f, p25035));
                            float v25395 = 200.0 + v23879;
                            [branch] if (select(0.0 < v25388, v23756, true)) { // 25338
                                p26544 = v25375; p26545 = v25373; p26546 = v25371; p26547 = v25392; p26548 = v25394; p26549 = v25393;
                            } else {
                                float p25588, p25589, p25590, p25591, p25592, p25593, p25594, p25595, p25673, p26211, p26212, p26213, p26214, p26215, p26216, p26217;
                                float p26218, p26219, p26220, p26221, p26222, p26223, p26487, p26488, p26489;
                                float v25410 = min(v25388, max(0.01, v24058 - v25395));
                                float v25413 = saturate(asfloat(v24053.x) * v25395);
                                float v25415 = min(mad(0.5, v25410, v25395), v24058);
                                float v25416 = mad(v25415, v415, v23899);
                                float v25418 = mad(v25415, v413, v23901);
                                float v25420 = mad(v25415, v425, v23904);
                                float v25422 = v25416 - v23801.y;
                                float v25423 = v25418 - v23801.x;
                                float v25424 = asfloat(v23101.z) + v25420;
                                float v25429 = sqrt(mad(v25424, v25424, mad(v25423, v25423, v25422 * v25422)));
                                float v25431 = asfloat(v24047.w) * (asfloat(v24047.z) - v25413);
                                float v25433 = v25429 - asfloat(v23101.z);
                                float v25438 = asfloat(v24047.z) * v25413;
                                float v25447 = (-1.0) + v25413;
                                float v25468 = exp2(log2(saturate(0.00025 * v25433)) * 0.5);
                                float4 v25473 = t16.SampleLevel(s2, float2(v25468, 0.375), 0.0);
                                float4 v25477 = t16.SampleLevel(s2, float2(v25468, 0.125), 0.0);
                                float4 v25486 = t16.SampleLevel(s2, float2(v25468, 0.625), 0.0);
                                float v25495 = mad(v24192, saturate(mad(v25429, asfloat(v24053.y), asfloat(v24053.z))), asfloat(v24051.x)) * mad(v24183, saturate(select(select(asfloat(v24047.z) > v25413, false, true), mad(select(v25447 == 0.0, 0.0, v25447 * v24130), 1.0 / ((1.000001 - v25413) - v25431), 1.0), select(v25438 == 0.0, 0.0, v25438 * (1.0 / (v25431 + v25413))))), 1.0);
                                float v25496 = v25473.z * v25495;
                                float v25498 = v25473.y * v25495;
                                float v25501 = v25473.x * v25495;
                                float v25506 = v25486.z * v25495;
                                float v25509 = v25486.y * v25495;
                                float v25512 = max(max(v25501, v25498), v25496);
                                float v25513 = v25486.x * v25495;
                                [branch] if (select(v24153 > v25420, v23756, true)) { // 25406
                                    p25588 = v25506; p25589 = v25509; p25590 = v25513; p25591 = 0.0; p25592 = 0.0; p25593 = 0.0; p25594 = 1.0; p25595 = 0.0;
                                } else {
                                    uint4 v25523 = b129[33u];
                                    uint4 v25526 = b129[34u];
                                    float4 v25537 = t22.SampleLevel(s0, float2(mad(asfloat(v25523.x), v25418, asfloat(v25526.x)), mad(-asfloat(v25523.y), v25416, 1.0 - asfloat(v25526.y))), 0.0);
                                    uint4 v25541 = b129[167u];
                                    uint4 v25543 = b129[179u];
                                    float v25548 = v25537.x - v25420;
                                    float v25556 = saturate(select(v25548 == 0.0, 0.0, v25548 * (1.0 / ((1e-07f) + asfloat(v25541.w))))) * v25537.z;
                                    float v25559 = select(v25420 < (v25537.y - asfloat(v25543.x)), 0.0, 1.0);
                                    [branch] if (0.0 < v25556) { // 25522
                                        uint4 v25563 = b129[51u];
                                        uint4 v25567 = b129[57u];
                                        float v25572 = asfloat(v25563.z) * v25556;
                                        float v25574 = asfloat(v25563.y) * v25556;
                                        float v25576 = asfloat(v25563.x) * v25556;
                                        p25588 = mad(asfloat(v25567.z), v25556, v25506); p25589 = mad(asfloat(v25567.y), v25556, v25509); p25590 = mad(asfloat(v25567.x), v25556, v25513); p25591 = v25576;
                                        p25592 = v25574; p25593 = v25572; p25594 = v25559; p25595 = max(max(v25576, v25574), v25572);
                                    } else {
                                        p25588 = v25506; p25589 = v25509; p25590 = v25513; p25591 = 0.0; p25592 = 0.0; p25593 = 0.0; p25594 = v25559; p25595 = 0.0;
                                    }
                                }
                                float v25598 = -v25433;
                                float v25603 = saturate(select(v25598 == 0.0, 0.0, v25598 * v24339) + 1.0);
                                float4 v25610 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v24350.z), v25603, v25418), asfloat(v24353.x), 0.5), mad(mad(asfloat(v24350.w), v25603, v25416), asfloat(v24353.x), 0.5)), 0.0);
                                float v25617 = saturate(((-(v25433 - asfloat(v24355.x))) * asfloat(v24355.y)) + 1.0);
                                float v25625 = saturate(((-(v25433 - asfloat(v24359.x))) * asfloat(v24359.y)) + 1.0);
                                float v25628 = mad(asfloat(v24359.z), (v25625 * v25625) * v25625, asfloat(v24355.z) * ((v25617 * v25617) * v25617));
                                [branch] if (select(or(0.0 < v25610.x, 0.0 > v25610.x), v23756, true)) { // 25587
                                    p25673 = 0.0;
                                } else {
                                    uint4 v25653 = b129[131u];
                                    uint4 v25655 = b129[169u];
                                    float v25659 = saturate((v25433 - asfloat(v23104.x)) * asfloat(v23104.z)) - ((-0.05) + asfloat(v25653.w));
                                    p25673 = asfloat(v25655.w) * (saturate(select((-v25659) == 0.0, 0.0, (-20.0) * v25659) + 1.0) * v25610.x);
                                }
                                float v25678 = asfloat(v194.x) + v25418;
                                float v25680 = asfloat(v194.y) + v25416;
                                float v25682 = asfloat(v194.z) + v25420;
                                float v25684 = mad(asfloat(v24471.z), p25673, mad(asfloat(v24363.z), v25628, p25588));
                                float v25688 = mad(asfloat(v24471.y), p25673, mad(asfloat(v24363.y), v25628, p25589));
                                float v25699 = (max(max(asfloat(v24346.x) * v25628, asfloat(v24346.y) * v25628), asfloat(v24346.z) * v25628) + p25595) + max(max(asfloat(v24467.x) * p25673, asfloat(v24467.y) * p25673), asfloat(v24467.z) * p25673);
                                float v25700 = mad(asfloat(v24471.x), p25673, mad(asfloat(v24363.x), v25628, p25590));
                                float v25703 = saturate(mad(select(v25680 == 0.0, 0.0, v25680 * v24488), 0.5, 0.5));
                                float v25706 = saturate(mad(select(v25678 == 0.0, 0.0, v25678 * v24488), 0.5, 0.5));
                                float v25709 = saturate(mad(select(v25682 == 0.0, 0.0, v25682 * v24488), 0.5, 0.5));
                                float v25712 = v25699 + v25512;
                                float v25714 = mad(asfloat(v24186.y), v25699, asfloat(v24186.x) * v25512);
                                float v25720 = mad(asfloat(v24467.z), p25673, mad(asfloat(v24346.z), v25628, p25593));
                                float v25722 = mad(asfloat(v24467.y), p25673, mad(asfloat(v24346.y), v25628, p25592));
                                float v25724 = mad(asfloat(v24467.x), p25673, mad(asfloat(v24346.x), v25628, p25591));
                                [branch] if (select(and(0.0 < v25709, and(0.0 < v25706, 0.0 < v25703)), v23756, true)) { // 25671
                                    p26211 = v25684; p26212 = v25688; p26213 = v25700; p26214 = v25724; p26215 = v25722; p26216 = v25720; p26217 = v25496; p26218 = v25498; p26219 = v25501; p26220 = v25714;
                                    p26221 = v25712; p26222 = 0.0; p26223 = v25712;
                                } else {
                                    [branch] if (select(and(1.0 > v25709, and(1.0 > v25703, 1.0 > v25706)), v23756, true)) { // 25737
                                        p26211 = v25684; p26212 = v25688; p26213 = v25700; p26214 = v25724; p26215 = v25722; p26216 = v25720; p26217 = v25496; p26218 = v25498; p26219 = v25501; p26220 = v25714;
                                        p26221 = v25712; p26222 = 0.0; p26223 = v25712;
                                    } else {
                                        uint p25784;
                                        float p25785, p25786, p25787, p25788, p25789, p25790, p25791, p25792, p25793, p25794, p25795, p25796, p25797, p26180, p26181, p26182;
                                        float p26183, p26184, p26185, p26186, p26187, p26188, p26189, p26190, p26191, p26192;
                                        float v25764 = asfloat(v24464.x) + (-1.0);
                                        uint v25776 = (uint)min(v25764, (float)((uint)(asfloat(v24464.x) * v25706)));
                                        uint v25778 = (uint)min(v25764, (float)((uint)(asfloat(v24464.x) * v25703)));
                                        uint v25780 = (uint)(min(v25764, (float)((uint)(asfloat(v24464.x) * v25709))) * 2.0);
                                        p25784 = 0u; p25785 = v25684; p25786 = v25688; p25787 = v25700; p25788 = v25724; p25789 = v25722; p25790 = v25720; p25791 = v25496; p25792 = v25498; p25793 = v25501;
                                        p25794 = v25714; p25795 = v25712; p25796 = 0.0; p25797 = v25712;
                                        [loop] while (true) { // 25783
                                            uint4 v25812 = t9.Load(uint4(v25776, v25778, p25784 + v25780, 0u));
                                            [branch] if (v25812.x == 0u) { // 25783
                                                p26180 = p25785; p26181 = p25786; p26182 = p25787; p26183 = p25788; p26184 = p25789; p26185 = p25790; p26186 = p25791; p26187 = p25792; p26188 = p25793; p26189 = p25794;
                                                p26190 = p25795; p26191 = p25796; p26192 = p25797;
                                            } else {
                                                float v26148, v26151, v26154, v26159, v26162, v26165, v26171, p25827, p25828, p25829, p25830, p25831, p25832, p25833, p25834, p25835;
                                                float p25836, p25837, p25838, p25839, p26133, p26134, p26135, p26136, p26137, p26138, p26139, p26140, p26141, p26142, p26143, p26144;
                                                uint p25826, p25840, p26024, p26025, p26026;
                                                uint v25824 = p25784 << 5u;
                                                p25826 = 0u; p25827 = p25785; p25828 = p25786; p25829 = p25787; p25830 = p25788; p25831 = p25789; p25832 = p25790; p25833 = p25791; p25834 = p25792; p25835 = p25793;
                                                p25836 = p25794; p25837 = p25795; p25838 = p25796; p25839 = p25797; p25840 = v25812.x;
                                                [loop] while (true) { // 25825
                                                    uint v25869 = firstbitlow(p25840);
                                                    uint v25870 = v25869 + v25824;
                                                    uint v25872 = v25870 * 9u;
                                                    float4 v25876 = t7[min((v25870 << 1u) | 1u, 0x7ffffffu)];
                                                    uint v25885 = v25872 + 1443u;
                                                    uint v25886 = v25885 << 4u;
                                                    uint v25887 = v25872 + 1448u;
                                                    uint4 v25889 = b128[v25885 & 0xfffffffu];
                                                    uint4 v25893 = b128[(v25886 + 4u) >> 4u];
                                                    uint4 v25898 = b128[(v25886 + 16u) >> 4u];
                                                    uint v25900 = v25887 << 4u;
                                                    uint4 v25902 = b128[v25887 & 0xfffffffu];
                                                    uint4 v25906 = b128[(v25900 + 4u) >> 4u];
                                                    uint4 v25911 = b128[(v25900 + 16u) >> 4u];
                                                    uint4 v25917 = b128[(v25900 + 32u) >> 4u];
                                                    uint4 v25923 = b128[(v25900 + 48u) >> 4u];
                                                    float v25929 = v25678 - asfloat(v25889.x);
                                                    float v25932 = v25680 - asfloat(v25893.y);
                                                    float v25934 = v25682 - asfloat(v25893.z);
                                                    float v25959 = mad(asfloat(v25917.z), v25934, mad(asfloat(v25911.z), v25932, asfloat(v25906.z) * v25929));
                                                    float v25961 = mad(asfloat(v25917.y), v25934, mad(asfloat(v25911.y), v25932, asfloat(v25906.y) * v25929));
                                                    float v25963 = mad(asfloat(v25917.x), v25934, mad(asfloat(v25911.x), v25932, asfloat(v25902.x) * v25929));
                                                    uint v25964 = 1u << (v25869 & 31u);
                                                    float v25970 = mad(-asfloat(v25923.z), v25961, mad(asfloat(v25923.y), v25959, 1.0));
                                                    float v25981 = sqrt(mad(4.0 * v25961, asfloat(select(or(asfloat(v25923.z) < 0.0, asfloat(v25923.z) > 0.0), v25923.z, 0x38d1b717u)), v25970 * v25970)) - v25970;
                                                    float v25984 = select(v25981 == 0.0, 0.0, v25981 * (1.0 / (asfloat(select(or(asfloat(v25923.z) < 0.0, asfloat(v25923.z) > 0.0), v25923.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v25923.z) < 0.0, asfloat(v25923.z) > 0.0), v25923.z, 0x38d1b717u)))));
                                                    float v25991 = select(v25959 == 0.0, 0.0, v25959 * (1.0 / mad(v25984, asfloat(v25923.z), 1.0)));
                                                    float v25997 = select(v25963 == 0.0, 0.0, v25963 * (1.0 / mad(asfloat(v25923.x), v25991, mad(v25984, asfloat(v25923.w), 1.0))));
                                                    [branch] if (((v25898.w >> 2u) & 1u) != 1u) { // 25825
                                                        uint v26019 = select(1.0 > sqrt(mad(v25997, v25997, mad(v25991, v25991, v25984 * v25984))), 0x3f800000u, 0u);
                                                        p26024 = v26019; p26025 = v26019; p26026 = v26019;
                                                    } else {
                                                        p26024 = select(abs(v25991) < 1.0, 0x3f800000u, 0u); p26025 = select(abs(v25984) < 1.0, 0x3f800000u, 0u); p26026 = select(abs(v25997) < 1.0, 0x3f800000u, 0u);
                                                    }
                                                    uint4 v26037 = b128[(((v25872 + 1447u) << 4u) | 12u) >> 4u];
                                                    float v26046 = (((0.003921569 * asfloat(p26026)) * asfloat(p26025)) * asfloat(p26024)) * ((float)(v26037.w & 255u));
                                                    bool v26056 = v26046 == 0.0;
                                                    float v26059 = select(or(v26056, v25876.z == 0.0), 0.0, v26046 * v25876.z);
                                                    float v26065 = select(or(v26056, v25876.y == 0.0), 0.0, v26046 * v25876.y);
                                                    float v26071 = select(or(v26056, v25876.x == 0.0), 0.0, v26046 * v25876.x);
                                                    [branch] if ((v25898.w & 3u) == 0u) { // 26023
                                                        p26133 = p25830; p26134 = p25831; p26135 = p25832; p26136 = p25833; p26137 = p25834; p26138 = p25835; p26139 = v26071; p26140 = v26065; p26141 = v26059; p26142 = 0.0;
                                                        p26143 = 0.0; p26144 = 0.0;
                                                    } else {
                                                        float v26075 = 1.0 - v26046;
                                                        float v26076 = v26071 - p25829;
                                                        float v26077 = v26065 - p25828;
                                                        float v26078 = v26059 - p25827;
                                                        float v26079 = 0.0 - p25839;
                                                        float v26080 = 0.0 - p25836;
                                                        float v26087 = 0.0 - p25837;
                                                        float v26088 = -v26046;
                                                        p26133 = mad(v26088, p25830, p25830); p26134 = mad(v26088, p25831, p25831); p26135 = mad(v26088, p25832, p25832); p26136 = v26075 * p25833; p26137 = v26075 * p25834;
                                                        p26138 = v26075 * p25835; p26139 = select(or(v26076 == 0.0, v26056), 0.0, v26076 * v26046); p26140 = select(or(v26077 == 0.0, v26056), 0.0, v26077 * v26046);
                                                        p26141 = select(or(v26078 == 0.0, v26056), 0.0, v26078 * v26046); p26142 = select(or(v26080 == 0.0, v26056), 0.0, v26080 * v26046);
                                                        p26143 = select(or(v26079 == 0.0, v26056), 0.0, v26079 * v26046); p26144 = select(or(v26087 == 0.0, v26056), 0.0, v26087 * v26046);
                                                    }
                                                    v26148 = p25839 + p26143;
                                                    v26151 = p25836 + p26142;
                                                    v26154 = p25827 + p26141;
                                                    v26159 = p25828 + p26140;
                                                    v26162 = p25829 + p26139;
                                                    v26165 = p26144 + p25837;
                                                    v26171 = mad(mad(0.032258064 * ((-1.0) + p25838), (float)((v25898.w >> 8u) & 31u), 1.0 - p25838), v26046, p25838);
                                                    [branch] if (p25840 == v25964) { // 26132
                                                        break;
                                                    } else {
                                                        uint v26175 = p25826 + 1u;
                                                        [branch] if (v26175 < 4096u) { // 26173
                                                            p25826 = v26175; p25827 = v26154; p25828 = v26159; p25829 = v26162; p25830 = p26133; p25831 = p26134; p25832 = p26135; p25833 = p26136; p25834 = p26137; p25835 = p26138;
                                                            p25836 = v26151; p25837 = v26165; p25838 = v26171; p25839 = v26148; p25840 = v25964 ^ p25840;
                                                        } else {
                                                            return;
                                                        }
                                                    }
                                                }
                                                p26180 = v26154; p26181 = v26159; p26182 = v26162; p26183 = p26133; p26184 = p26134; p26185 = p26135; p26186 = p26136; p26187 = p26137; p26188 = p26138; p26189 = v26151;
                                                p26190 = v26165; p26191 = v26171; p26192 = v26148;
                                            }
                                            uint v26205 = p25784 + 1u;
                                            [branch] if (v26205 == 2u) { // 26179
                                                break;
                                            } else {
                                                p25784 = v26205; p25785 = p26180; p25786 = p26181; p25787 = p26182; p25788 = p26183; p25789 = p26184; p25790 = p26185; p25791 = p26186; p25792 = p26187; p25793 = p26188;
                                                p25794 = p26189; p25795 = p26190; p25796 = p26191; p25797 = p26192;
                                            }
                                        }
                                        p26211 = p26180; p26212 = p26181; p26213 = p26182; p26214 = p26183; p26215 = p26184; p26216 = p26185; p26217 = p26186; p26218 = p26187; p26219 = p26188; p26220 = p26189;
                                        p26221 = p26190; p26222 = p26191; p26223 = p26192;
                                    }
                                }
                                bool v26224 = 0.0 < p26221;
                                float v26225 = 1.0 / p26221;
                                float v26231 = select(p26223 == 0.0, 0.0, v26225 * p26223);
                                [branch] if (select(0.0 == p26222, v23756, true)) { // 26210
                                    p26487 = 0.0; p26488 = 0.0; p26489 = 0.0;
                                } else {
                                    float p26309, p26310, p26311, p26312;
                                    uint4 v26236 = b130[33u];
                                    uint4 v26241 = b130[34u];
                                    uint4 v26246 = b130[35u];
                                    float v26270 = asfloat(v26236.w) + mad(asfloat(v26236.z), v25682, mad(asfloat(v26236.y), v25680, asfloat(v26236.x) * v25678));
                                    float v26272 = asfloat(v26241.w) + mad(asfloat(v26241.z), v25682, mad(asfloat(v26241.y), v25680, asfloat(v26241.x) * v25678));
                                    float v26275 = mad(v26270, 2.0, -1.0);
                                    float v26277 = mad(v26272, 2.0, -1.0);
                                    [branch] if (or(abs(v26277) > 1.0, abs(v26275) > 1.0)) { // 26235
                                        p26309 = 1.0; p26310 = 0.0; p26311 = 0.0; p26312 = 0.0;
                                    } else {
                                        float4 v26303 = t20.SampleLevel(s2, float2(v26270, v26272), 1.0);
                                        p26309 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v26275)), asfloat(0x7fffffffu & asuint(v26277))))); p26310 = v26303.x; p26311 = v26303.y;
                                        p26312 = v26303.z;
                                    }
                                    float v26326 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                                    float3 v26329 = t2.Load<float3>(1996u + v171);
                                    uint4 v26333 = b129[134u];
                                    uint4 v26335 = b129[148u];
                                    uint4 v26338 = b129[161u];
                                    uint4 v26340 = b129[162u];
                                    uint4 v26342 = b130[3u];
                                    uint4 v26345 = b129[68u];
                                    uint4 v26348 = b129[69u];
                                    float4 v26353 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v25420))), 0.0);
                                    float v26357 = mad(v26329.z, v25678, v26329.x);
                                    float v26358 = mad(v26329.z, v25680, v26329.y);
                                    float v26363 = saturate(asfloat(v26333.w) * v25420);
                                    float v26365 = asfloat(v26338.z) * p25594;
                                    float4 v26368 = t13.SampleLevel(s2, float3(v26357, v26358, 0.0), 0.0);
                                    float4 v26372 = t23.SampleLevel(s2, float3(v26357, v26358, 0.0), 0.0);
                                    float v26381 = saturate(exp2((-1.442695) * min(p26312, max(0.0, mad(p26311, asfloat(v26246.w) + mad(asfloat(v26246.z), v25682, mad(asfloat(v26246.y), v25680, asfloat(v26246.x) * v25678)), -p26310)))) + asfloat(v26345.y));
                                    float v26383 = r129.Load<float>(1224u + v24151);
                                    float v26386 = saturate(mad(asfloat(v26335.z), max(max(p26214, p26215), p26216), -1.0) * (-2.0)) * select(v26224, select(p26220 == 0.0, 0.0, v26225 * p26220), p26220);
                                    float v26390 = r130.Load<float>(240u + ((v4.y >> 2u) & 12u));
                                    float v26397 = mad(-v26386, v26386, 1.0);
                                    float v26399 = mad(asfloat(v26345.z) - v26381, p26309, v26381);
                                    float v26404 = v26399 * p25594;
                                    float v26407 = saturate(1.3333334 * ((-0.25) + v26399));
                                    float v26414 = (v25477.y * v25495) * v26407;
                                    float v26415 = (v25477.x * v25495) * v26407;
                                    float v26416 = (v25477.z * v25495) * v26407;
                                    float v26438 = 0.07957747 * select(v26397 == 0.0, 0.0, v26397 * (1.0 / exp2(1.5 * log2(mad(-(v24111 + v24111), v26386, mad(v26386, v26386, 1.0))))));
                                    float v26463 = select(v26224, v26231, 1.0);
                                    float v26467 = (mad(v26326 * (0.88622755 * (v26372.x - v26368.x)), v26363, v26326 * (0.88622755 * v26368.x)) * v26463) * v26365;
                                    float v26468 = (mad(v26326 * (0.88622755 * (v26372.y - v26368.y)), v26363, v26326 * (0.88622755 * v26368.y)) * v26463) * v26365;
                                    float v26469 = (mad(v26326 * (0.88622755 * (v26372.z - v26368.z)), v26363, v26326 * (0.88622755 * v26368.z)) * v26463) * v26365;
                                    float v26479 = select(and(v26342.w == 0u, v26224), v26231, 1.0);
                                    p26487 = mad(max(min(v26416, 0.0), min(max(v26416, 0.0), v26383)) * p25594, v26479, mad(mad(v26390 * ((asfloat(v26348.z) * v26404) * v26353.z), v26438, v26469), p26216, (asfloat(v26340.w) * p26217) * v26469));
                                    p26488 = mad(max(min(v26414, 0.0), min(max(v26414, 0.0), v26383)) * p25594, v26479, mad(mad(v26390 * ((asfloat(v26348.y) * v26404) * v26353.y), v26438, v26468), p26215, (asfloat(v26340.w) * p26218) * v26468));
                                    p26489 = mad(max(min(v26415, 0.0), min(max(v26415, 0.0), v26383)) * p25594, v26479, mad(mad(v26390 * ((asfloat(v26348.x) * v26404) * v26353.x), v26438, v26467), p26214, (asfloat(v26340.w) * p26219) * v26467));
                                }
                                float v26490 = (-1.442695) * v25410;
                                float v26498 = exp2(v26490 * p26213);
                                float v26499 = exp2(v26490 * p26212);
                                float v26501 = exp2(v26490 * p26211);
                                p26544 = select(or(v26501 == 0.0, v25375 == 0.0), 0.0, v26501 * v25375); p26545 = select(or(v26499 == 0.0, v25373 == 0.0), 0.0, v26499 * v25373);
                                p26546 = select(or(v26498 == 0.0, v25371 == 0.0), 0.0, v26498 * v25371); p26547 = mad(((1.0 - v26501) * p26487) * (1.0 / max(1e-06f, p26211)), v25375, v25392);
                                p26548 = mad(((1.0 - v26499) * p26488) * (1.0 / max(1e-06f, p26212)), v25373, v25394);
                                p26549 = mad(((1.0 - v26498) * p26489) * (1.0 / max(1e-06f, p26213)), v25371, v25393);
                            }
                            p26577 = mad((-1.0) + p26544, v23750, 1.0); p26578 = select(p26547 == 0.0, 0.0, p26547 * v23750); p26579 = mad((-1.0) + p26545, v23750, 1.0);
                            p26580 = mad((-1.0) + p26546, v23750, 1.0); p26581 = select(p26548 == 0.0, 0.0, p26548 * v23750); p26582 = select(p26549 == 0.0, 0.0, p26549 * v23750);
                        }
                    }
                    [branch] if (10000.0 <= v23713) { // 26576
                        p26602 = p26577; p26603 = p26578; p26604 = p26579; p26605 = p26580; p26606 = p26581; p26607 = p26582;
                    } else {
                        uint4 v26586 = b129[161u];
                        float v26593 = max(0.05, saturate(mad(v23713, asfloat(v26586.x), asfloat(v26586.y))));
                        p26602 = v26593 * p26577; p26603 = p26578; p26604 = v26593 * p26579; p26605 = v26593 * p26580; p26606 = p26581; p26607 = p26582;
                    }
                }
                bool v26611 = and(v645, v643);
                [branch] if (select(and((1u & (p747 >> 22u)) == 1u, or(v23100, v26611)), v23086, true)) { // 26601
                    p27821 = 0.0; p27822 = 0.0; p27823 = 1.0; p27824 = 1.0; p27825 = 1.0; p27826 = 0.0;
                } else {
                    float p26627, p26628, p26755, p26756, p26757, p26758, p26759, p26760, p26790, p26791, p26792, p26793, p26794, p26795, p26841, p26842;
                    float p26843, p26844, p26845, p26846, p27740, p27741, p27742, p27802, p27803, p27804;
                    [branch] if (v26611) { // 26615
                        p26627 = select(v23709, min(v23713, v23730), v23713); p26628 = 0.0;
                    } else {
                        p26627 = max(0.0001, v23713 - v23730); p26628 = v23730;
                    }
                    float v26630 = mad(p26628, v413, v23096);
                    float v26631 = mad(p26628, v415, v23098);
                    uint4 v26632 = b129[115u];
                    uint4 v26637 = b129[116u];
                    [branch] if ((v26632.w & 8u) == 0u) { // 26626
                        p26755 = asfloat(v26632.z); p26756 = asfloat(v26632.y); p26757 = asfloat(v26632.x); p26758 = asfloat(v26637.y); p26759 = asfloat(v26637.z); p26760 = asfloat(v26637.x);
                    } else {
                        uint4 v26644 = b133[0u];
                        uint4 v26649 = b133[1u];
                        float v26657 = v26630 - asfloat(v26649.x);
                        float v26661 = v26630 - asfloat(v26644.x);
                        float v26670 = select(v26657 == 0.0, 0.0, v26657 * (1.0 / asfloat(v26649.z)));
                        float v26674 = mad(-(v26631 - asfloat(v26649.y)), 1.0 / asfloat(v26649.w), 1.0);
                        float v26677 = select(v26661 == 0.0, 0.0, v26661 * (1.0 / asfloat(v26644.z)));
                        float v26679 = mad(-(v26631 - asfloat(v26644.y)), 1.0 / asfloat(v26644.w), 1.0);
                        float4 v26680 = t30.SampleLevel(s2, float2(v26670, v26674), 0.0);
                        float4 v26685 = t29.SampleLevel(s2, float2(v26677, v26679), 0.0);
                        float4 v26690 = t31.SampleLevel(s2, float2(v26670, v26674), 0.0);
                        float4 v26695 = t28.SampleLevel(s2, float2(v26677, v26679), 0.0);
                        float v26708 = abs(mad(-0.5, asfloat(v26649.z), v26630) - asfloat(v26649.x));
                        float v26713 = abs(mad(-0.5, asfloat(v26649.w), v26631) - asfloat(v26649.y));
                        float v26721 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v26708 == 0.0, 0.0, v26708 * (1.0 / (asfloat(v26649.z) * 0.5)))), saturate(select(v26713 == 0.0, 0.0, v26713 * (1.0 / (asfloat(v26649.w) * 0.5)))))));
                        float v26724 = (v26721 * v26721) * mad(-2.0, v26721, 3.0);
                        float v26735 = mad(v26724, v26685.w - v26680.w, v26680.w);
                        float v26738 = mad(v26724, v26695.w - v26690.w, v26690.w);
                        p26755 = mad(v26724, v26685.z - v26680.z, v26680.z) * v26735; p26756 = mad(v26724, v26685.y - v26680.y, v26680.y) * v26735;
                        p26757 = mad(v26724, v26685.x - v26680.x, v26680.x) * v26735; p26758 = mad(v26724, v26695.y - v26690.y, v26690.y) * v26738;
                        p26759 = mad(v26724, v26695.z - v26690.z, v26690.z) * v26738; p26760 = mad(v26724, v26695.x - v26690.x, v26690.x) * v26738;
                    }
                    [branch] if ((v26632.w & 40u) != 40u) { // 26754
                        p26790 = p26755; p26791 = p26756; p26792 = p26757; p26793 = p26758; p26794 = p26759; p26795 = p26760;
                    } else {
                        p26790 = asfloat(v26632.z) * p26755; p26791 = asfloat(v26632.y) * p26756; p26792 = asfloat(v26632.x) * p26757; p26793 = asfloat(v26637.y) * p26758;
                        p26794 = asfloat(v26637.z) * p26759; p26795 = asfloat(v26637.x) * p26760;
                    }
                    [branch] if ((v26632.w & 16u) == 0u) { // 26789
                        p26841 = p26790; p26842 = p26791; p26843 = p26792; p26844 = p26793; p26845 = p26794; p26846 = p26795;
                    } else {
                        uint4 v26799 = b129[112u];
                        uint4 v26804 = b129[113u];
                        p26841 = mad(asfloat(v26799.w), asfloat(v26799.z) - p26790, p26790); p26842 = mad(asfloat(v26799.w), asfloat(v26799.y) - p26791, p26791);
                        p26843 = mad(asfloat(v26799.w), asfloat(v26799.x) - p26792, p26792); p26844 = mad(asfloat(v26799.w), asfloat(v26804.y) - p26793, p26793);
                        p26845 = mad(asfloat(v26799.w), asfloat(v26804.z) - p26794, p26794); p26846 = mad(asfloat(v26799.w), asfloat(v26804.x) - p26795, p26795);
                    }
                    float v26847 = (p26628 * v425) + v256;
                    float v26850 = max(p26846, p26843);
                    float v26853 = max(p26844, p26842);
                    float v26856 = max(p26845, p26841);
                    float v26857 = asfloat(v194.x) + v26630;
                    float v26858 = asfloat(v194.y) + v26631;
                    [branch] if (v26611) { // 26840
                        uint p26929, p26950, p26951, p26952;
                        float p27735, p27736, p27737;
                        float3 v26861 = t2.Load<float3>(1756u + v171);
                        float3 v26866 = t2.Load<float3>(1784u + v171);
                        float v26869 = v26857 - v26861.x;
                        float v26871 = v26858 - v26861.y;
                        float v26873 = v26847 - v26861.z;
                        float v26889 = sqrt(mad(v26847, v26847, mad(v26857, v26857, v26858 * v26858)));
                        uint v26890 = (uint)log2(v26866.z * max(max(asfloat(0x7fffffffu & asuint(v26869)), asfloat(0x7fffffffu & asuint(v26871))), asfloat(0x7fffffffu & asuint(v26873))));
                        [branch] if (6u > v26890) { // 26859
                            float v26898 = 1.0 / ((0.03125 * v26866.x) * ((float)(1u << (v26890 & 31u))));
                            float v26912 = t2.Load<float>(1772u + v171);
                            float v26915 = (float)(int)asuint(v26912);
                            p26929 = (((((asuint(v26912) * v26890) + ((uint)(v26915 * mad(select(v26869 == 0.0, 0.0, v26869 * v26898), 0.5, 0.5)))) * asuint(v26912)) + ((uint)(v26915 * mad(select(v26871 == 0.0, 0.0, v26871 * v26898), 0.5, 0.5)))) * asuint(v26912)) + ((uint)(v26915 * mad(select(v26873 == 0.0, 0.0, v26873 * v26898), 0.5, 0.5)));
                        } else {
                            p26929 = 0xffffffffu;
                        }
                        bool v26930 = 0xffffffffu != p26929;
                        uint v26936 = select(v26930, p26929 << 3u, 0xffffffffu);
                        [branch] if (v26930) { // 26928
                            float4 v26940 = t10[min(v26936, 0x7ffffffu)];
                            p26950 = 0xffffff00u & asuint(v26940.x); p26951 = 255u & asuint(v26940.x); p26952 = select(0u != (0xffffff7fu & asuint(v26940.x)), 1u, 0u);
                        } else {
                            p26950 = 0u; p26951 = 0u; p26952 = 0u;
                        }
                        [branch] if (0u != p26952) { // 26949
                            uint p26959;
                            float p26960, p26961, p26962, p26981, p27728, p27729, p27730;
                            float v26956 = (5e-06f) * v26889;
                            float v26957 = 0.025 * v26889;
                            p26959 = 0u; p26960 = 0.0; p26961 = 0.0; p26962 = 0.0;
                            [loop] while (true) { // 26958
                                [branch] if (p26959 == 0u) { // 26958
                                    p26981 = asfloat(p26950);
                                } else {
                                    float p26978;
                                    [branch] if (0u != ((1u << ((p26959 + 0xffffffffu) & 31u)) & p26951)) { // 26964
                                        float4 v26974 = t10[min(p26959 + v26936, 0x7ffffffu)];
                                        p26978 = v26974.x;
                                    } else {
                                        p26978 = 0.0;
                                    }
                                    p26981 = p26978;
                                }
                                [branch] if (asuint(p26981) == 0u) { // 26980
                                    p27728 = p26960; p27729 = p26961; p27730 = p26962;
                                } else {
                                    uint p26988;
                                    float p26989, p26990, p26991, p26992, p27716, p27717, p27718;
                                    uint v26986 = (p26959 << 5u) + 0xfffffff8u;
                                    p26988 = 0u; p26989 = p26960; p26990 = p26961; p26991 = p26962; p26992 = p26981;
                                    [loop] while (true) { // 26987
                                        uint v26993 = firstbitlow(asuint(p26992));
                                        uint v26995 = 1u << (v26993 & 31u);
                                        [branch] if (0u != (v26995 & asuint(p26981))) { // 26987
                                            float p27166, p27703, p27704, p27705, p27706;
                                            uint v27001 = (v26986 + v26993) << 9u;
                                            uint v27003 = (v4.y >> 28u) & 12u;
                                            uint v27004 = min(v27003, 0x7fffffc0u);
                                            uint v27005 = 0x7fffffc0u - v27004;
                                            uint v27007 = min(v27001 + v27003, 0x7fffffc0u);
                                            float3 v27008 = t0.Load<float3>(v27007);
                                            uint v27014 = min((v27001 + 16u) + v27003, 0x7fffffc0u);
                                            float3 v27015 = t0.Load<float3>(v27014);
                                            float4 v27023 = t0.Load<float4>(min(v27001 | 32u, v27005) + v27004);
                                            float v27033 = f16tof32(asuint(v27015.y) >> 16u);
                                            float v27035 = v27008.y - v26858;
                                            float v27036 = v27008.x - v26857;
                                            float v27038 = f16tof32(asuint(v27023.x) >> 16u);
                                            float v27040 = v27008.z - v26847;
                                            float v27041 = f16tof32(asuint(v27015.y));
                                            float v27045 = f16tof32(asuint(v27023.w) & 65535u);
                                            float v27046 = f16tof32(asuint(v27023.x));
                                            float v27049 = f16tof32(asuint(v27015.z));
                                            float v27051 = f16tof32(asuint(v27023.w) >> 16u);
                                            float v27054 = f16tof32(asuint(v27023.y));
                                            float v27058 = rsqrt(max(mad(v27049, v27049, mad(v27041, v27041, v27033 * v27033)), 1.1754944e-38f));
                                            float v27059 = mad(v27040, v27040, mad(v27036, v27036, v27035 * v27035));
                                            float v27061 = rsqrt(max(mad(v27054, v27054, mad(v27046, v27046, v27038 * v27038)), 1.1754944e-38f));
                                            float v27063 = rsqrt(max(v27059, 1.1754944e-38f));
                                            float v27064 = v27058 * v27041;
                                            float v27065 = v27058 * v27033;
                                            float v27066 = v27058 * v27049;
                                            float v27067 = v27061 * v27038;
                                            float v27068 = v27061 * v27046;
                                            float v27069 = v27061 * v27054;
                                            float v27077 = mad(v27069, v27065, -(v27067 * v27066));
                                            float v27079 = mad(v27068, v27066, -(v27069 * v27064));
                                            float v27081 = mad(v27067, v27064, -(v27068 * v27065));
                                            [branch] if ((asuint(v27015.z) & 131072u) != 0u) { // 26999
                                                p27166 = 0.0;
                                            } else {
                                                float p27150;
                                                uint v27085 = min((v27001 + 24u) + v27003, 0x7fffffc0u);
                                                float v27086 = t0.Load<float>(v27085);
                                                float v27092 = select((1u & (asuint(v27086) >> 20u)) == 1u, 0.0, 1.0);
                                                [branch] if ((asuint(v27086) & 0x1000000u) == 0u) { // 27082
                                                    p27150 = v27092;
                                                } else {
                                                    float p27138;
                                                    float v27099 = t0.Load<float>(min((v27001 + 60u) + v27003, 0x7fffffc0u));
                                                    [branch] if (asuint(v27099) < 0x1000000u) { // 27095
                                                        p27138 = 1.0;
                                                    } else {
                                                        float v27131, p27108;
                                                        uint p27106, p27107;
                                                        uint v27104 = asuint(v27099) >> 24u;
                                                        p27106 = 0u; p27107 = 0u; p27108 = 1.0;
                                                        [loop] while (true) { // 27105
                                                            uint v27110 = p27107 + 1u;
                                                            float4 v27117 = t0.Load<float4>(min(v27001 + (((p27107 << 5u) | 16u) + 144u), v27005) + v27004);
                                                            float v27129 = saturate(mad(-v27040, v27117.z, mad(-v27036, v27117.x, (-v27035) * v27117.y)) + v27117.w);
                                                            v27131 = (v27129 * v27129) * p27108;
                                                            uint v27132 = p27106 + 1u;
                                                            [branch] if (or(v27110 >= v27104, v27132 >= 4096u)) { // 27105
                                                                break;
                                                            } else {
                                                                p27106 = v27132; p27107 = v27110; p27108 = v27131;
                                                            }
                                                        }
                                                        p27138 = v27131;
                                                    }
                                                    float v27140 = t0.Load<float>(v27085);
                                                    p27150 = v27092 * select((1u & (asuint(v27140) >> 27u)) == 1u, 1.0 - p27138, p27138);
                                                }
                                                float v27152 = t0.Load<float>(v27014);
                                                p27166 = (f16tof32(32736u & (asuint(v27152) >> 17u)) * p27150) * saturate((1.0 / max(0.0001, v26956)) * f16tof32(asuint(v27023.w)));
                                            }
                                            float v27170 = t0.Load<float>(min((v27001 + 24u) + v27003, 0x7fffffc0u));
                                            uint v27173 = asuint(v27170) >> 30u;
                                            [branch] if (or(0.0 < p27166, 0.0 > p27166)) { // 27165
                                                float v27381, v27382, p27685, p27379, p27380;
                                                float v27182 = f16tof32(asuint(v27023.w));
                                                float v27183 = v27182 * v27182;
                                                float v27185 = mad(v27040, v27066, mad(v27036, v27064, v27035 * v27065));
                                                float2 v27188 = t0.Load<float2>(min((v27001 + 56u) + v27003, 0x7fffffc0u));
                                                float2 v27196 = t0.Load<float2>(min((v27001 + 88u) + v27003, 0x7fffffc0u));
                                                float v27201 = f16tof32(asuint(v27188.y) & 65535u);
                                                [branch] if (v27173 != 1u) { // 27179
                                                    [branch] if (v27173 != 0u) { // 27298
                                                        [branch] if (v27173 != 2u) { // 27323
                                                            float p27683;
                                                            [branch] if ((-0.0) > v27185) { // 27383
                                                                float v27394 = -v27036;
                                                                float v27401 = mad(-v27079, v27051, mad(v27045, -v27067, v27035));
                                                                float v27402 = mad(v27077, v27051, mad(v27068, v27045, v27036));
                                                                float v27403 = -v27040;
                                                                float v27404 = mad(v27403, v27069, mad(v27394, v27068, -(v27035 * v27067)));
                                                                float v27405 = mad(v27403, v27081, mad(v27394, v27077, -(v27035 * v27079)));
                                                                float v27406 = mad(v27079, v27051, mad(v27067, v27045, v27035));
                                                                float v27408 = mad(-v27081, v27051, mad(v27045, -v27069, v27040));
                                                                bool v27411 = 0.0 <= v27404;
                                                                float v27412 = -v27405;
                                                                float v27413 = -v27035;
                                                                bool v27417 = 0.0 <= v27405;
                                                                float v27422 = -select(v27411, v27045, -v27045);
                                                                float v27423 = mad(v27422, v27067, mad(v27412, v27079, v27413));
                                                                float v27424 = mad(v27422, v27068, mad(v27412, v27077, v27394));
                                                                float v27425 = mad(v27422, v27069, mad(v27412, v27081, v27403));
                                                                float v27427 = mad(v27069, v27045, -(v27081 * v27051));
                                                                float v27433 = rsqrt(max(mad(v27425, v27425, mad(v27424, v27424, v27423 * v27423)), 1.1754944e-38f));
                                                                float v27440 = mad(v27067, v27045, -(v27079 * v27051));
                                                                float v27441 = -v27404;
                                                                float4 v27445 = t0.Load<float4>(v27007);
                                                                float4 v27448 = t0.Load<float4>(v27014);
                                                                float v27451 = mad(v27433 * v27425, v27069, mad(v27433 * v27424, v27068, (v27433 * v27423) * v27067));
                                                                float v27455 = mad(v27068, v27045, -(v27077 * v27051));
                                                                float v27462 = mad(-v27077, v27051, mad(v27045, -v27068, v27036));
                                                                float v27463 = mad(v27081, v27051, mad(v27069, v27045, v27040));
                                                                float v27466 = -select(v27417, v27051, -v27051);
                                                                float v27467 = mad(v27466, v27079, mad(v27441, v27067, v27413));
                                                                float v27468 = mad(v27466, v27077, mad(v27441, v27068, v27394));
                                                                float v27469 = mad(v27466, v27081, mad(v27441, v27069, v27403));
                                                                float v27472 = f16tof32(asuint(v27445.w)) * v27059;
                                                                float v27477 = saturate(mad(select(v27411, -v27451, v27451), f16tof32(asuint(v27448.w)), f16tof32(asuint(v27448.w) >> 16u)));
                                                                float v27485 = rsqrt(max(mad(v27469, v27469, mad(v27468, v27468, v27467 * v27467)), 1.1754944e-38f));
                                                                float v27494 = v27427 + v27040;
                                                                float v27495 = v27040 - v27427;
                                                                float v27496 = mad(v27485 * v27469, v27081, mad(v27485 * v27468, v27077, (v27485 * v27467) * v27079));
                                                                float v27498 = v27440 + v27035;
                                                                float v27499 = v27455 + v27036;
                                                                float v27501 = v27035 - v27440;
                                                                float v27503 = rsqrt(max(mad(v27408, v27408, mad(v27462, v27462, v27401 * v27401)), 1.1754944e-38f));
                                                                float v27505 = v27036 - v27455;
                                                                float v27511 = rsqrt(max(mad(v27463, v27463, mad(v27402, v27402, v27406 * v27406)), 1.1754944e-38f));
                                                                float v27516 = saturate(mad(select(v27417, -v27496, v27496), f16tof32(asuint(v27023.z)), f16tof32(asuint(v27023.z) >> 16u)));
                                                                float v27517 = v27503 * v27462;
                                                                float v27520 = v27503 * v27401;
                                                                float v27521 = v27503 * v27408;
                                                                float v27522 = (saturate(mad(-v27472, v27472, 1.0)) * v27477) * v27516;
                                                                float v27525 = rsqrt(max(mad(v27494, v27494, mad(v27499, v27499, v27498 * v27498)), 1.1754944e-38f));
                                                                float v27526 = v27511 * v27463;
                                                                float v27530 = rsqrt(max(mad(v27495, v27495, mad(v27505, v27505, v27501 * v27501)), 1.1754944e-38f));
                                                                float v27531 = v27525 * v27499;
                                                                float v27532 = v27525 * v27498;
                                                                float v27533 = v27525 * v27494;
                                                                float v27534 = v27511 * v27402;
                                                                float v27535 = v27511 * v27406;
                                                                float v27539 = v27530 * v27505;
                                                                float v27540 = v27530 * v27501;
                                                                float v27541 = v27530 * v27495;
                                                                float v27543 = mad(v27533, v27520, -(v27532 * v27521));
                                                                float v27546 = mad(v27534, v27533, -(v27526 * v27531));
                                                                float v27549 = mad(v27532, v27517, -(v27531 * v27520));
                                                                float v27551 = mad(v27531, v27521, -(v27533 * v27517));
                                                                float v27553 = mad(v27526, v27532, -(v27535 * v27533));
                                                                float v27556 = mad(v27535, v27531, -(v27534 * v27532));
                                                                float v27559 = mad(v27539, v27526, -(v27541 * v27534));
                                                                float v27562 = mad(v27541, v27535, -(v27540 * v27526));
                                                                float v27565 = mad(v27540, v27534, -(v27539 * v27535));
                                                                float v27568 = mad(v27540, v27521, -(v27541 * v27520));
                                                                float v27572 = mad(v27541, v27517, -(v27539 * v27521));
                                                                float v27575 = mad(v27539, v27520, -(v27540 * v27517));
                                                                float v27585 = rsqrt(max(mad(v27549, v27549, mad(v27543, v27543, v27551 * v27551)), 1.1754944e-38f));
                                                                float v27587 = rsqrt(max(mad(v27556, v27556, mad(v27553, v27553, v27546 * v27546)), 1.1754944e-38f));
                                                                float v27588 = v27585 * v27543;
                                                                float v27589 = v27585 * v27551;
                                                                float v27592 = rsqrt(max(mad(v27565, v27565, mad(v27562, v27562, v27559 * v27559)), 1.1754944e-38f));
                                                                float v27593 = v27585 * v27549;
                                                                float v27594 = v27587 * v27546;
                                                                float v27595 = v27587 * v27553;
                                                                float v27597 = v27587 * v27556;
                                                                float v27600 = v27592 * v27559;
                                                                float v27601 = v27592 * v27562;
                                                                float v27603 = v27592 * v27565;
                                                                float v27605 = rsqrt(max(mad(v27575, v27575, mad(v27568, v27568, v27572 * v27572)), 1.1754944e-38f));
                                                                float v27607 = mad(v27593, v27597, mad(v27588, v27595, v27589 * v27594));
                                                                float v27610 = abs(v27607);
                                                                float v27613 = v27605 * v27572;
                                                                float v27614 = v27605 * v27568;
                                                                float v27615 = mad(v27597, v27603, mad(v27595, v27601, v27594 * v27600));
                                                                float v27617 = v27605 * v27575;
                                                                float v27624 = abs(v27615);
                                                                float v27628 = sqrt(1.0 - v27610);
                                                                float v27629 = mad(v27603, v27617, mad(v27601, v27614, v27600 * v27613));
                                                                float v27631 = mad(v27617, v27593, mad(v27614, v27588, v27613 * v27589));
                                                                float v27632 = mad(mad(mad(mad(mad(-0.0043601324, v27610, 0.019467467), v27610, -0.045130268), v27610, 0.08797309), v27610, -0.21453293), v27610, 1.5707964);
                                                                float v27634 = abs(v27629);
                                                                float v27637 = abs(v27631);
                                                                float v27649 = sqrt(1.0 - v27624);
                                                                float v27650 = mad(mad(mad(mad(mad(-0.0043601324, v27624, 0.019467467), v27624, -0.045130268), v27624, 0.08797309), v27624, -0.21453293), v27624, 1.5707964);
                                                                float v27653 = sqrt(1.0 - v27634);
                                                                float v27657 = mad(mad(mad(mad(mad(-0.0043601324, v27634, 0.019467467), v27634, -0.045130268), v27634, 0.08797309), v27634, -0.21453293), v27634, 1.5707964);
                                                                float v27663 = sqrt(1.0 - v27637);
                                                                float v27669 = mad(mad(mad(mad(mad(-0.0043601324, v27637, 0.019467467), v27637, -0.045130268), v27637, 0.08797309), v27637, -0.21453293), v27637, 1.5707964);
                                                                p27683 = (((((v27196.x * p27166) * saturate(mad(v27059, v27201, v27188.x))) * mad(-2.0, v27477, 3.0)) * mad(v27516, -2.0, 3.0)) * (v27522 * v27522)) * max(0.0, ((((-6.2831855) + select((-0.0) > v27607, v27632 * v27628, mad(-v27632, v27628, 3.1415927))) + select((-0.0) > v27615, v27650 * v27649, mad(-v27650, v27649, 3.1415927))) + select((-0.0) > v27629, v27657 * v27653, mad(-v27657, v27653, 3.1415927))) + select((-0.0) > v27631, v27669 * v27663, mad(-v27669, v27663, 3.1415927)));
                                                            } else {
                                                                p27683 = 0.0;
                                                            }
                                                            p27685 = p27683;
                                                        } else {
                                                            float4 v27326 = t0.Load<float4>(v27007);
                                                            float v27333 = v27051 * v27065;
                                                            float v27334 = v27051 * v27064;
                                                            float v27335 = v27051 * v27066;
                                                            float v27339 = -(0.5 * v27051);
                                                            float v27340 = mad(v27065, v27339, v27326.y);
                                                            float v27341 = mad(v27064, v27339, v27326.x);
                                                            float v27342 = mad(v27066, v27339, v27326.z);
                                                            float v27351 = mad(v26847 - v27342, v27335, mad(v26857 - v27341, v27334, (v26858 - v27340) * v27333));
                                                            float v27355 = saturate(select(v27351 == 0.0, 0.0, v27351 * (1.0 / mad(v27335, v27335, mad(v27334, v27334, v27333 * v27333)))));
                                                            float v27356 = mad(v27355, v27333, v27340 - v26858);
                                                            float v27358 = mad(v27355, v27334, v27341 - v26857);
                                                            float v27360 = mad(v27355, v27335, v27342 - v26847);
                                                            float v27362 = mad(v27360, v27360, mad(v27358, v27358, v27356 * v27356));
                                                            float v27364 = v27362 * f16tof32(asuint(v27326.w));
                                                            float v27370 = saturate(mad(-v27364, v27364, 1.0));
                                                            p27379 = ((v27370 * v27370) * p27166) * saturate(mad(v27201, v27362, v27188.x)); p27380 = select(v27183 == 0.0, 0.0, v27183 * (1.0 / (v27362 + v26957)));
                                                            v27381 = v27196.x * p27380;
                                                            v27382 = v27381 * p27379;
                                                            p27685 = v27382;
                                                        }
                                                    } else {
                                                        float v27304 = t0.Load<float>(min((v27001 + 12u) + v27003, 0x7fffffc0u));
                                                        float v27313 = f16tof32(asuint(v27304)) * v27059;
                                                        float v27318 = saturate(mad(-v27313, v27313, 1.0));
                                                        p27685 = (v27196.x * select(v27183 == 0.0, 0.0, (1.0 / (v27059 + v26957)) * v27183)) * (((v27318 * v27318) * p27166) * saturate(mad(v27059, v27201, v27188.x)));
                                                    }
                                                } else {
                                                    float v27206 = mad(v27065, v27185, -v27035);
                                                    float v27212 = mad(v27064, v27185, -v27036);
                                                    float v27216 = mad(v27066, v27185, -v27040);
                                                    float v27227 = saturate(max(0.0, (-v27185) + (-f16tof32(asuint(v27196.y) >> 16u))) * f16tof32(asuint(v27196.y)));
                                                    float2 v27233 = t0.Load<float2>(min((v27001 + 64u) + v27003, 0x7fffffc0u));
                                                    float4 v27238 = t0.Load<float4>(v27007);
                                                    float4 v27241 = t0.Load<float4>(v27014);
                                                    float v27248 = f16tof32(asuint(v27238.w)) * v27059;
                                                    float v27251 = f16tof32(asuint(v27233.y) >> 16u);
                                                    float v27258 = saturate(mad(saturate(mad(-v27066, v27063 * v27040, mad(v27064, -(v27063 * v27036), -(v27065 * (v27063 * v27035))))), f16tof32(asuint(v27241.w)), f16tof32(asuint(v27241.w) >> 16u)));
                                                    float v27259 = 0.003921569 * ((float)(asuint(v27233.x) >> 24u));
                                                    float v27262 = saturate(mad(-v27248, v27248, 1.0));
                                                    float v27265 = mad(v27259, v27065, v27035);
                                                    float v27266 = mad(v27259, v27064, v27036);
                                                    float v27267 = mad(v27259, v27066, v27040);
                                                    float v27271 = -v27258;
                                                    float v27276 = v27258 * v27258;
                                                    float v27286 = saturate(mad((v27227 * v27227) * (f16tof32(asuint(v27233.y)) + (-v27251)), mad(v27227, -2.0, 3.0), v27251) * sqrt(mad(v27216, v27216, mad(v27212, v27212, v27206 * v27206))));
                                                    p27379 = (((((v27262 * v27262) * p27166) * saturate(mad(v27059, v27201, v27188.x))) * v27258) * mad(v27276 * v27276, mad(v27271, v27258, mad(v27271, v27258, 3.0)), mad(v27258, v27271, v27258))) * mad(-(v27286 * v27286), mad(v27286, -2.0, 3.0), 1.0);
                                                    p27380 = select(v27183 == 0.0, 0.0, v27183 * (1.0 / ((v27183 + v26957) + mad(v27267, v27267, mad(v27266, v27266, v27265 * v27265)))));
                                                    v27381 = v27196.x * p27380;
                                                    v27382 = v27381 * p27379;
                                                    p27685 = v27382;
                                                }
                                                float v27686 = t0.Load<float>(v27014);
                                                float4 v27694 = t3.Load<float4>(((asuint(v27686) & 511u) << 4u) + ((v4.y >> 22u) & 12u));
                                                p27703 = v27694.z * v27694.w; p27704 = p27685; p27705 = v27694.y * v27694.w; p27706 = v27694.x * v27694.w;
                                            } else {
                                                p27703 = 0.0; p27704 = 0.0; p27705 = 0.0; p27706 = 0.0;
                                            }
                                            bool v27707 = 0.0 < p27704;
                                            float v27708 = 0.07957747 * p27704;
                                            p27716 = select(v27707, mad(v27708, p27703, p26989), p26989); p27717 = select(v27707, mad(v27708, p27705, p26990), p26990);
                                            p27718 = select(v27707, mad(v27708, p27706, p26991), p26991);
                                        } else {
                                            p27716 = p26989; p27717 = p26990; p27718 = p26991;
                                        }
                                        [branch] if (asuint(p26992) == v26995) { // 27715
                                            break;
                                        } else {
                                            uint v27722 = p26988 + 1u;
                                            [branch] if (v27722 < 4096u) { // 27721
                                                p26988 = v27722; p26989 = p27716; p26990 = p27717; p26991 = p27718; p26992 = asfloat(v26995 ^ asuint(p26992));
                                            } else {
                                                return;
                                            }
                                        }
                                    }
                                    p27728 = p27716; p27729 = p27717; p27730 = p27718;
                                }
                                uint v27731 = p26959 + 1u;
                                [branch] if (v27731 == 8u) { // 27727
                                    break;
                                } else {
                                    p26959 = v27731; p26960 = p27728; p26961 = p27729; p26962 = p27730;
                                }
                            }
                            p27735 = p27728; p27736 = p27729; p27737 = p27730;
                        } else {
                            p27735 = 0.0; p27736 = 0.0; p27737 = 0.0;
                        }
                        p27740 = p27735; p27741 = p27736; p27742 = p27737;
                    } else {
                        p27740 = 0.0; p27741 = 0.0; p27742 = 0.0;
                    }
                    float v27744 = min(150.0, p26627);
                    float v27756 = exp2(((-1.442695) * v26853) * v27744);
                    float v27760 = exp2(((-1.442695) * v26850) * v27744);
                    float v27762 = exp2(((-1.442695) * v26856) * v27744);
                    float v27774 = (select(p26843 == 0.0, 0.0, p26843 * (1.0 / v26850)) * p27742) * saturate(1.0 - v27760);
                    float v27775 = (select(p26842 == 0.0, 0.0, p26842 * (1.0 / v26853)) * p27741) * saturate(1.0 - v27756);
                    float v27776 = (select(p26841 == 0.0, 0.0, p26841 * (1.0 / v26856)) * p27740) * saturate(1.0 - v27762);
                    [branch] if (v23100) { // 27739
                        p27802 = v27762; p27803 = v27756; p27804 = v27760;
                    } else {
                        float v27779 = v425 * (-1.0);
                        float v27782 = mad(-1.3225, mad(-v27779, v27779, 1.0), 1.0);
                        float v27788 = select(0.0 <= v27782, mad(-1.15, v425, mad(1.15, v27779, sqrt(v27782)) * (-1.0)), 0.0);
                        float v27792 = select(or(0.0 < v27788, 0.0 > v27788), 1.0, 0.0);
                        bool v27794 = v27792 == 0.0;
                        p27802 = select(v27794, 0.0, v27792 * v27762); p27803 = select(v27794, 0.0, v27792 * v27756); p27804 = select(v27794, 0.0, v27792 * v27760);
                    }
                    [branch] if (v26611) { // 27801
                        p27821 = v27776; p27822 = v27775; p27823 = p27802; p27824 = p27803; p27825 = p27804; p27826 = v27774;
                    } else {
                        float v27810 = 1.0 - max(0.0001, 1.0 * (-v425));
                        float v27811 = v27810 * v27810;
                        float v27814 = mad((v27811 * v27811) * v27810, -0.98, 0.98);
                        p27821 = v27814 * v27776; p27822 = v27814 * v27775; p27823 = p27802; p27824 = p27803; p27825 = p27804; p27826 = v27814 * v27774;
                    }
                }
                float v27839 = select(p26604 == 0.0, 0.0, p27824 * p26604);
                float v27840 = select(v648, mad(p27824, p26606, p27822), mad(p27822, p26604, p26606));
                float v27843 = select(p26605 == 0.0, 0.0, p27825 * p26605);
                float v27845 = select(v648, mad(p27823, p26603, p27821), mad(p27821, p26602, p26603));
                float v27846 = select(v648, mad(p27825, p26607, p27826), mad(p27826, p26605, p26607));
                float v27849 = select(p26602 == 0.0, 0.0, p27823 * p26602);
                [branch] if (v23116) { // 27820
                    p27951 = v27846; p27952 = v27843; p27953 = v27839; p27954 = v27840; p27955 = v27849; p27956 = v27845;
                } else {
                    float2 v27852 = t2.Load<float2>(600u + v171);
                    float v27855 = v23098 - v27852.y;
                    float v27856 = v23096 - v27852.x;
                    [branch] if (0.0 >= saturate(((sqrt(mad(v27856, v27856, mad(v27855, v27855, v23114))) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z))) { // 27850
                        p27951 = v27846; p27952 = v27843; p27953 = v27839; p27954 = v27840; p27955 = v27849; p27956 = v27845;
                    } else {
                        float v27868 = abs(v413);
                        float v27869 = abs(v415);
                        float v27870 = abs(v425);
                        bool v27873 = and(v27870 >= v27868, v27870 >= v27869);
                        bool v27874 = v27869 >= v27868;
                        bool v27878 = v415 < 0.0;
                        float v27879 = -v415;
                        float v27880 = -v425;
                        float v27885 = 1.0 / abs(select(v27873, v425, select(v27874, v415, v413)) * 2.0);
                        bool v27887 = v413 < 0.0;
                        float v27902 = mad((select(v27873, -v413, select(v27874, v413, select(v27887, v425, v27880))) * v27885) + 1.5, 2.0, -3.0);
                        float v27903 = mad((select(v27873, v27879, select(v27874, select(v27878, v27880, v425), v27879)) * v27885) + 1.5, 2.0, -3.0);
                        float v27904 = -v27902;
                        float v27905 = -v27903;
                        uint v27906 = (uint)select(v27873, 5.0, select(v27874, select(v27878, 3.0, 2.0), select(v27887, 1.0, 0.0)));
                        bool v27907 = v27906 == 1u;
                        bool v27909 = v27906 == 2u;
                        bool v27910 = v27906 == 3u;
                        bool v27912 = v27906 == 4u;
                        bool v27915 = v27906 == 5u;
                        float v27916 = select(v27915, v27904, select(or(v27912, or(v27910, v27909)), v27902, select(v27907, -1.0, 1.0)));
                        float v27920 = select(or(v27915, v27912), v27905, select(v27910, -1.0, select(v27909, 1.0, v27905)));
                        float v27925 = select(v27915, -1.0, select(v27912, 1.0, select(v27910, v27905, select(v27909, v27903, select(v27907, v27902, v27904)))));
                        float4 v27926 = t26.SampleLevel(s2, float3(v27916, v27920, v27925), 0.0);
                        float4 v27930 = t27.SampleLevel(s2, float3(v27916, v27920, v27925), 0.0);
                        float v27937 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                        p27951 = mad(v27930.x, v27846, v27937 * v27926.x); p27952 = v27930.x * v27843; p27953 = v27930.y * v27839; p27954 = mad(v27930.y, v27840, v27937 * v27926.y);
                        p27955 = v27930.z * v27849; p27956 = mad(v27930.z, v27845, v27937 * v27926.z);
                    }
                }
                p27969 = mad(p27952, p23681, p27951); p27970 = mad(p27953, p23682, p27954); p27971 = mad(p27955, p23683, p27956);
            }
            float3 v27978 = r131.Load<float3>(328u + ((v4.y >> 4u) & 12u));
            float v27985 = select(v218, 1.0, 0.0);
            float v27989 = mad(v27978.x + (-1.0), v27985, 1.0) * p27969;
            float v27991 = mad(v27978.z + (-1.0), v27985, 1.0) * p27971;
            float v27993 = mad(v27978.y + (-1.0), v27985, 1.0) * p27970;
            [branch] if (select(v23100, and(v645, v643), true)) { // 27968
                p28527 = v27991; p28528 = v27993; p28529 = v27989;
            } else {
                float p28136, p28137, p28138, p28505, p28506, p28507;
                float v27998 = 10000.0 - asfloat(v194.z);
                float v27999 = 10000.0 - asfloat(v194.x);
                float v28000 = 10000.0 - asfloat(v194.y);
                float v28001 = asfloat(v23101.z) + v27998;
                float v28002 = v28001 * v28001;
                bool v28003 = (-0.0) < v425;
                [branch] if (v28003) { // 27997
                    float p28129, p28130, p28131;
                    float v28007 = max(0.0, v27998);
                    float v28010 = select(v28007 == 0.0, 0.0, v28007 * (1.0 / v425));
                    uint v28012 = v4.y & 12u;
                    float2 v28014 = r129.Load<float2>(1772u + v28012);
                    float2 v28018 = r129.Load<float2>(1760u + v28012);
                    float2 v28024 = t2.Load<float2>(600u + v171);
                    float4 v28028 = t32.SampleLevel(s2, float2(mad(v28018.x, mad(v28010, v413, v27999), v28014.x), mad(v28018.y, mad(v28010, v415, v28000), v28014.y)), 0.0);
                    float v28032 = v28000 - v28024.y;
                    float v28033 = v27999 - v28024.x;
                    float v28037 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                    float v28049 = v28037 * v28028.x;
                    float v28050 = v28037 * v28028.y;
                    float v28051 = v28037 * v28028.z;
                    [branch] if (0.0 >= saturate(((sqrt(mad(v28033, v28033, mad(v28032, v28032, v28002))) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z))) { // 28005
                        p28129 = v28049; p28130 = v28050; p28131 = v28051;
                    } else {
                        float v28053 = -v425;
                        float v28054 = abs(v413);
                        float v28055 = abs(v415);
                        float v28056 = abs(v425);
                        bool v28059 = and(v28056 >= v28054, v28056 >= v28055);
                        bool v28060 = v28055 >= v28054;
                        bool v28064 = v415 < 0.0;
                        float v28065 = -v415;
                        bool v28069 = v28053 < 0.0;
                        bool v28070 = v413 < 0.0;
                        float v28077 = 1.0 / abs(select(v28059, v28053, select(v28060, v415, v413)) * 2.0);
                        float v28087 = mad((select(v28059, select(v28069, -v413, v413), select(v28060, v413, select(v28070, v28053, v425))) * v28077) + 1.5, 2.0, -3.0);
                        float v28088 = mad((select(v28059, v28065, select(v28060, select(v28064, v425, v28053), v28065)) * v28077) + 1.5, 2.0, -3.0);
                        float v28089 = -v28087;
                        float v28090 = -v28088;
                        uint v28091 = (uint)select(v28059, select(v28069, 5.0, 4.0), select(v28060, select(v28064, 3.0, 2.0), select(v28070, 1.0, 0.0)));
                        bool v28092 = v28091 == 1u;
                        bool v28094 = v28091 == 2u;
                        bool v28095 = v28091 == 3u;
                        bool v28097 = v28091 == 4u;
                        bool v28100 = v28091 == 5u;
                        float v28101 = select(v28100, v28089, select(or(v28097, or(v28095, v28094)), v28087, select(v28092, -1.0, 1.0)));
                        float v28105 = select(or(v28100, v28097), v28090, select(v28095, -1.0, select(v28094, 1.0, v28090)));
                        float v28110 = select(v28100, -1.0, select(v28097, 1.0, select(v28095, v28090, select(v28094, v28088, select(v28092, v28087, v28089)))));
                        float4 v28111 = t26.SampleLevel(s2, float3(v28101, v28105, v28110), 0.0);
                        float4 v28115 = t27.SampleLevel(s2, float3(v28101, v28105, v28110), 0.0);
                        p28129 = mad(v28115.x, v28049, v28037 * v28111.x); p28130 = mad(v28115.y, v28050, v28037 * v28111.y); p28131 = mad(v28115.z, v28051, v28037 * v28111.z);
                    }
                    p28136 = p28129; p28137 = p28130; p28138 = p28131;
                } else {
                    p28136 = v28002; p28137 = v28000; p28138 = v27999;
                }
                [branch] if (v28003) { // 28133
                    p28505 = p28136; p28506 = p28137; p28507 = p28138;
                } else {
                    float p28387, p28388, p28389, p28480, p28481, p28482;
                    float2 v28141 = t2.Load<float2>(600u + v171);
                    float v28144 = p28137 - v28141.y;
                    float v28145 = p28138 - v28141.x;
                    bool v28155 = 0.0 < saturate(((sqrt(mad(v28145, v28145, mad(v28144, v28144, p28136))) - asfloat(v23101.z)) - asfloat(v23104.x)) * asfloat(v23104.z));
                    float v28157 = select(v28155, 0.0, 1.0);
                    [branch] if (0.0 >= v28157) { // 28139
                        p28387 = 0.0; p28388 = 0.0; p28389 = 0.0;
                    } else {
                        float p28376, p28377, p28378;
                        uint4 v28160 = b129[173u];
                        uint4 v28162 = b129[174u];
                        float v28164 = (float)v28160.w;
                        float v28166 = 1.0 / v28164;
                        [branch] if (10000.0 > (asfloat(v28162.x) * mad(v28166, 0.5, 1.0))) { // 28159
                            p28376 = 0.0; p28377 = 0.0; p28378 = 0.0;
                        } else {
                            uint v28174 = (asuint(v28164) & 0x7fffffu) | 0x800000u;
                            uint v28192 = asuint(v28166) - ((uint)(int)round(((float)(int)(v28174 * ((asuint(v28166) & 0x7fffffu) | 0x800000u))) * ((asfloat(asuint(v28166) & 0x7fffffffu) * asfloat(asuint(v28164) & 0x7f800000u)) * (1.1920929e-07f))));
                            uint v28196 = (v28174 * ((v28192 & 0x7fffffu) | 0x800000u)) << 1u;
                            float v28207 = 1.0 / asfloat(v28162.x);
                            uint v28210 = (uint)((4.2949668e+09f) * asfloat(select((((asuint(v28164) >> 23u) & 255u) - 1u) <= 250u, (v28192 - select((int)v28196 > (int)v28174, 1u, 0u)) + select((int)v28196 < (int)(0u - v28174), 1u, 0u), asuint(v28166))));
                            float v28212 = mad(v28164, mad(p28138, v28207, 1.0), -0.5);
                            float v28213 = mad(v28164, mad(p28137, v28207, 1.0), -0.5);
                            uint4 v28214 = b129[177u];
                            float v28226 = frac(v28212);
                            float v28228 = select(v28226 >= 1.0, 0.99999994, v28226);
                            uint v28229 = WaveReadLaneFirst((uint)(int)v28212);
                            uint v28231 = WaveReadLaneFirst((uint)(int)v28213);
                            uint64_t v28238 = (uint64_t)(v28210 + ((uint)((((uint64_t)v28210) * ((uint64_t)((0u - v28160.w) * v28210))) >> 32)));
                            float v28242 = frac(v28213);
                            float v28244 = select(v28242 >= 1.0, 0.99999994, v28242);
                            uint v28250 = v28229 - (((uint)((((uint64_t)v28229) * v28238) >> 32)) * v28160.w);
                            uint v28256 = select(v28160.w <= v28250, v28250 - v28160.w, v28250);
                            float v28257 = (float)v28214.x;
                            float v28260 = 1.0 / ((abs(v413) + (-v425)) + abs(v415));
                            uint v28262 = v28231 - (((uint)((((uint64_t)v28231) * v28238) >> 32)) * v28160.w);
                            float v28266 = (-0.5) + v28257;
                            uint v28267 = select(v28160.w <= v28262, v28262 - v28160.w, v28262);
                            uint v28273 = v28229 + 1u;
                            float v28279 = mad((v413 - v415) * 0.5, v28260, 0.5) * v28257;
                            uint v28282 = v28273 - (((uint)((((uint64_t)v28273) * v28238) >> 32)) * v28160.w);
                            float v28283 = mad((v415 + v413) * 0.5, v28260, 0.5) * v28257;
                            float v28289 = max(min(v28279, 0.5), min(max(v28279, 0.5), v28266));
                            uint v28290 = select(v28160.w <= v28282, v28282 - v28160.w, v28282);
                            float v28294 = max(min(v28283, 0.5), min(max(v28283, 0.5), v28266));
                            uint v28299 = v28231 + 1u;
                            float v28305 = 1.0 / ((float)(v28214.x * v28160.w));
                            uint v28306 = v28299 - (((uint)((((uint64_t)v28299) * v28238) >> 32)) * v28160.w);
                            float v28307 = mad(v28257, (float)(int)select(v28160.w <= v28256, v28256 - v28160.w, v28256), v28294);
                            uint v28311 = select(v28160.w <= v28306, v28306 - v28160.w, v28306);
                            float v28312 = mad(v28257, (float)(int)select(v28160.w <= v28267, v28267 - v28160.w, v28267), v28289);
                            float v28315 = mad(v28257, (float)(int)select(v28160.w <= v28290, v28290 - v28160.w, v28290), v28294);
                            float v28319 = select(v28307 == 0.0, 0.0, v28307 * v28305);
                            float v28323 = select(v28312 == 0.0, 0.0, v28312 * v28305);
                            float v28324 = mad(v28257, (float)(int)select(v28160.w <= v28311, v28311 - v28160.w, v28311), v28289);
                            float4 v28325 = t19.SampleLevel(s2, float2(v28319, v28323), 0.0);
                            float v28331 = select(v28315 == 0.0, 0.0, v28315 * v28305);
                            float v28332 = 1.0 - v28244;
                            float v28333 = 1.0 - v28228;
                            float v28336 = select(v28324 == 0.0, 0.0, v28324 * v28305);
                            float v28340 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                            float4 v28342 = t19.SampleLevel(s2, float2(v28331, v28323), 0.0);
                            float v28346 = v28332 * v28333;
                            float4 v28347 = t19.SampleLevel(s2, float2(v28319, v28336), 0.0);
                            float4 v28351 = t19.SampleLevel(s2, float2(v28331, v28336), 0.0);
                            float v28356 = v28332 * v28228;
                            float v28357 = v28333 * v28244;
                            float v28364 = v28244 * v28228;
                            p28376 = v28340 * mad(v28351.y, v28364, mad(v28347.y, v28357, mad(v28342.y, v28356, v28325.y * v28346)));
                            p28377 = v28340 * mad(v28351.x, v28364, mad(v28347.x, v28357, mad(v28342.x, v28356, v28325.x * v28346)));
                            p28378 = v28340 * mad(v28351.z, v28364, mad(v28347.z, v28357, mad(v28342.z, v28356, v28325.z * v28346)));
                        }
                        p28387 = p28378 * v28157; p28388 = p28376 * v28157; p28389 = p28377 * v28157;
                    }
                    float v28400 = select(or(and(0.0 == p28387, and(0.0 == p28388, 0.0 == p28389)), v28155), 0.0, 1.0);
                    [branch] if (1.0 > v28400) { // 28386
                        float v28404 = -v425;
                        float v28405 = abs(v413);
                        float v28406 = abs(v415);
                        float v28407 = abs(v425);
                        bool v28410 = and(v28407 >= v28405, v28407 >= v28406);
                        bool v28411 = v28406 >= v28405;
                        bool v28415 = v415 < 0.0;
                        float v28416 = -v415;
                        bool v28420 = v28404 < 0.0;
                        bool v28421 = v413 < 0.0;
                        float v28428 = 1.0 / abs(select(v28410, v28404, select(v28411, v415, v413)) * 2.0);
                        float v28441 = r128.Load<float>(8u + ((v4.y << 2u) & 12u));
                        float v28443 = mad((select(v28410, select(v28420, -v413, v413), select(v28411, v413, select(v28421, v28404, v425))) * v28428) + 1.5, 2.0, -3.0);
                        float v28444 = mad((select(v28410, v28416, select(v28411, select(v28415, v425, v28404), v28416)) * v28428) + 1.5, 2.0, -3.0);
                        float v28445 = -v28443;
                        float v28446 = -v28444;
                        uint v28447 = (uint)select(v28410, select(v28420, 5.0, 4.0), select(v28411, select(v28415, 3.0, 2.0), select(v28421, 1.0, 0.0)));
                        bool v28448 = v28447 == 1u;
                        bool v28450 = v28447 == 2u;
                        bool v28451 = v28447 == 3u;
                        bool v28453 = v28447 == 4u;
                        bool v28456 = v28447 == 5u;
                        float4 v28467 = t33.SampleLevel(s2, float3(select(v28456, v28445, select(or(v28453, or(v28451, v28450)), v28443, select(v28448, -1.0, 1.0))), select(or(v28456, v28453), v28446, select(v28451, -1.0, select(v28450, 1.0, v28446))), select(v28456, -1.0, select(v28453, 1.0, select(v28451, v28446, select(v28450, v28444, select(v28448, v28443, v28445)))))), 0.0);
                        float v28471 = 1.0 - v28400;
                        p28480 = mad(v28441, v28467.z * v28471, p28387); p28481 = mad(v28441, v28467.y * v28471, p28388); p28482 = mad(v28441, v28467.x * v28471, p28389);
                    } else {
                        p28480 = p28387; p28481 = p28388; p28482 = p28389;
                    }
                    float3 v28485 = t2.Load<float3>(1824u + v171);
                    uint v28490 = 0x7fffffffu & asuint(1.0 / v28485.x);
                    float v28496 = mad(saturate(17320.508 * asfloat(select(v28490 == 0x7f800000u, v28490, asuint(1.0 / v28485.x)))), 1.0 - v23109, v23109);
                    p28505 = v28485.z * (v28496 * p28482); p28506 = v28485.z * (v28496 * p28481); p28507 = v28485.z * (v28496 * p28480);
                }
                float v28517 = 1.0 - min(max(-v425, 0.0001), 1.0);
                float v28518 = v28517 * v28517;
                float v28521 = mad((v28518 * v28518) * v28517, 0.98, 0.02);
                p28527 = mad(v28521, p28507 - v27991, v27991); p28528 = mad(v28521, p28506 - v27993, v27993); p28529 = mad(v28521, p28505 - v27989, v27989);
            }
            p28549 = (p702 * p532) * p28527; p28550 = (p702 * p533) * p28528; p28551 = (p702 * p534) * p28529;
        }
        p28554 = p28549; p28555 = p28550; p28556 = p28551;
    }
    float v28560 = r128.Load<float>(12u + ((v4.y << 2u) & 12u));
    float v28562 = v28560 * p28556;
    float v28564 = v28560 * p28554;
    float v28565 = v28560 * p28555;
    u0[uint2(v362, v350)] = float4(v28562, v28565, v28564, 0.0);
    [branch] if (0u == v187) { // 28553
        u0[uint2(v220, v345 + (7u - v186))] = float4(v28562, v28565, v28564, 0.0);
        [branch] if (0u == v186) { // 28568
            u0[uint2(8u + v223, v345 + 8u)] = float4(v28562, v28565, v28564, 0.0);
        }
        [branch] if (7u == v186) { // 28576
            u0[uint2(8u + v223, v285)] = float4(v28562, v28565, v28564, 0.0);
        }
    }
    bool v28582 = 0u == v186;
    [branch] if (v28582) { // 28581
        u0[uint2((v187 ^ 7u) + v223, v285)] = float4(v28562, v28565, v28564, 0.0);
    }
    [branch] if (7u == v187) { // 28587
        u0[uint2(8u + v223, v345 + (7u - v186))] = float4(v28562, v28565, v28564, 0.0);
        [branch] if (7u == v186) { // 28590
            u0[uint2(v220, v285)] = float4(v28562, v28565, v28564, 0.0);
        }
        [branch] if (v28582) { // 28597
            u0[uint2(v220, v345 + 8u)] = float4(v28562, v28565, v28564, 0.0);
        }
    }
    [branch] if (7u == v186) { // 28601
        u0[uint2((v187 ^ 7u) + v223, v345 + 8u)] = float4(v28562, v28565, v28564, 0.0);
    }
}
