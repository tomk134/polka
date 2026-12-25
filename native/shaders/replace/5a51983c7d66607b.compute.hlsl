// CS_IrradianceCache_ShadeVerify (5a51983c7d66607b), for a card with waves of 32.
// Turned back into HLSL from the listing of the pack's program (pack.ll) by a script (a53a7977fe762268/tools), so most names are the listing's own (v = value, p = value
// that comes from more than one side). Changed against the pack:
//  - the console's "any lane of the wave" branches are branches of each thread by itself, and what a thread does not need is not worked out
//  - the lamps: each thread goes through its own light bits, not through those of the whole wave (localLights, written by hand): reach, cone and side are tested first,
//    the rest of a lamp is only loaded when it can count
//  - the list u1 is filled in the order the waves arrive, as in the original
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
Texture2D<float4> t46 : register(t46, space2);
Texture2DArray<float4> t47 : register(t47, space2);
RWBuffer<float4> u0 : register(u0, space2);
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
groupshared uint lds[131];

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

[WaveSize(32)] [numthreads(32,1,1)] void main(uint3 gid : SV_GroupID, uint gi : SV_GroupIndex) {
    uint v1 = gid.x;
    uint4 v4 = b0[1u];
    uint v7 = WaveGetLaneIndex();
    uint v10 = ((v1 + v4.w) << 5u) + v7;
    float v16 = r252.Load<float>(((v4.y + 480u) >> 5u) << 2u);
    RWBuffer<float4> h21 = ResourceDescriptorHeap[asuint(v16) & 0xfffffffu];
    float4 v22 = h21[19u];
    uint4 v36 = b0[2u];
    [branch] if (asuint(v22.x) > v10) { // 0
        uint p21747;
        uint v171 = min(v10, 0x7ffffffu);
        float4 v172 = t44[v171];
        uint4 v177 = b132[1u];
        uint4 v179 = b132[5u];
        float4 v183 = t14[min(asuint(v172.x), 0x7ffffffu)];
        float4 v187 = t11[min(asuint(v172.y), 0x7ffffffu)];
        uint v191 = asuint(v172.x) / v177.y;
        uint v192 = asuint(v172.y) / v177.y;
        uint v196 = asuint(v172.y) - (v192 * v177.y);
        uint v206 = 131071u & asuint(v187.x);
        uint v207 = 131071u & asuint(v183.x);
        [branch] if (and(and(0u == (0x20000000u & (asuint(v187.x) | asuint(v183.x))), and(0xffffffffu != asuint(v187.x), 0xffffffffu != asuint(v183.x))), (int)v179.y > (int)0xffffffffu)) { // 170
            float p576, p577, p578, p579, p580, p581, p584, p586, p587, p588;
            uint p582, p583, p585;
            uint4 v216 = b132[0u];
            uint v220 = v192 << 4u;
            uint v222 = (v36.x >> 24u) & 12u;
            uint v223 = min(v222, 0x7fffffc0u);
            uint v224 = 0x7fffffc0u - v223;
            float2 v226 = t2.Load<float2>(1420u + v222);
            uint4 v231 = b134[12u];
            float v238 = t2.Load<float>(min(1440u + v220, v224) + v223);
            float4 v243 = t2.Load<float4>(min(1508u + v220, v224) + v223);
            float v248 = (float)asuint(v226.y);
            float v250 = (float)asuint(v226.x);
            float v252 = 1.0 / v248;
            float v253 = 1.0 / v250;
            uint v254 = v196 / asuint(v226.y);
            uint v257 = (v179.z * 0x915f77f5u) + 0x3c6ef35fu;
            uint v261 = 0x3c6ef35fu + ((v257 * 0x915f77f5u) + (v207 * 0x915f77f5u));
            uint v264 = v257 + (v261 * 0x915f77f5u);
            uint v272 = ((v261 >> 16u) ^ v261) + (((v264 >> 16u) ^ v264) * 0x915f77f5u);
            bool v273 = 0u != (0x1ffe0000u & asuint(v183.x));
            uint v277 = 63u & ((v272 >> 16u) ^ v272);
            float v295 = mad(v238, mad((0.5 + ((float)(v196 / (asuint(v226.y) * asuint(v226.x))))) * v253, 2.0, -1.0), v243.x);
            float v297 = mad(v238, mad((0.5 + ((float)(v254 % asuint(v226.x)))) * v253, 2.0, -1.0), v243.y);
            float v298 = mad(v243.w, mad((0.5 + ((float)(v196 - (v254 * asuint(v226.y))))) * v252, 2.0, -1.0), v243.z);
            uint v299 = (uint)(0.125 * (0.5 + ((float)v277)));
            uint v300 = (uint)((1.8626451e-09f) * ((float)reversebits(v277)));
            uint v305 = select(7u < v299, 7u, v299);
            uint v307 = select(7u < v300, 7u, v300);
            uint v315 = (v307 << 3u) | v305;
            uint v324 = (0xc083c5u * (v315 & 0xffffffu)) + 0x3c6ef35fu;
            uint v330 = (0xc083c5u * (asuint(floor(((-0.25) + v297) - asfloat(v231.y))) & 0xffffffu)) + 0x3c6ef35fu;
            uint v333 = (0xc083c5u * (asuint(floor(((-0.25) + v298) - asfloat(v231.z))) & 0xffffffu)) + 0x3c6ef35fu;
            uint v337 = ((v330 & 0xffffffu) * (v324 & 0xffffffu)) + ((0xc083c5u * (asuint(floor(((-0.25) + v295) - asfloat(v231.x))) & 0xffffffu)) + 0x3c6ef35fu);
            uint v338 = v337 & 0xffffffu;
            uint v341 = (v338 * (v333 & 0xffffffu)) + v330;
            uint v343 = v341 & 0xffffffu;
            uint v345 = (v338 * v343) + v333;
            uint v350 = (v343 * (v345 & 0xffffffu)) + v324;
            uint v352 = (v341 >> 12u) ^ v341;
            uint v361 = (((v352 & 0xffffffu) * (((v350 >> 12u) ^ v350) & 0xffffffu)) + ((v337 >> 12u) ^ v337)) & 0xffffffu;
            float v379 = mad(0.25, mad(asfloat(v216.z), mad(5.9604645e-08f, (float)v361, -0.5), 0.5 + ((float)(7u & v315))), -1.0);
            float v381 = mad(0.25, mad(asfloat(v216.z), mad(5.9604645e-08f, (float)(0xffffffu & ((v361 * (((v345 >> 12u) ^ v345) & 0xffffffu)) + v352)), -0.5), 0.5 + ((float)((v315 >> 3u) & 255u))), -1.0);
            float v388 = (1.0 - abs(v379)) - abs(v381);
            float v390 = 1.0 - abs(v388);
            float v400 = select(or(0.0 < v390, 0.0 > v390), 0.7853982 * mad(asfloat(0x7fffffffu & asuint(v381)) - asfloat(0x7fffffffu & asuint(v379)), 1.0 / v390, 1.0), 0.0);
            float v404 = -v390;
            float v405 = mad(v404, v390, 1.0);
            uint v408 = 6u * (((v206 << 6u) | v315) & 0xffffffu);
            float4 v411 = t25[v408];
            float4 v414 = t25[1u | v408];
            uint v417 = v305 + (1u | (10u * (127u & asuint(v187.x))));
            uint v418 = v307 + (1u | (10u * ((asuint(v187.x) >> 7u) & 1023u)));
            float4 v420 = t25[v408 + 2u];
            float4 v425 = t45.Load(uint3(v417, v418, 0u));
            float4 v428 = t25[v408 + 3u];
            float4 v431 = t25[v408 + 4u];
            float4 v434 = t25[v408 + 5u];
            float v442 = mad(v400, 0.15915494, -trunc(0.15915494 * v400));
            float v445 = (v442 - round(v442)) * 6.2831855;
            float v446 = cos(v445);
            float v448 = sqrt(mad(v404, v390, 2.0)) * v390;
            float v449 = sin(v445);
            float v455 = select(0.0 > v379, -abs(v446), asfloat(0x7fffffffu & asuint(v446)));
            float v458 = v455 * v448;
            float v463 = select(0.0 > v381, -abs(v449), asfloat(0x7fffffffu & asuint(v449)));
            float v465 = v463 * v448;
            uint v469 = (asuint(v414.x) << 8u) | asuint(v411.x);
            uint v472 = (asuint(v420.x) << 16u) | v469;
            float v476 = select(0.0 > v388, -abs(v405), asfloat(0x7fffffffu & asuint(v405)));
            uint v480 = (asuint(v428.x) << 24u) | v472;
            [branch] if (0u == (1u & asuint(v411.x))) { // 215
                float v540 = mad(0.06451613, (float)((v469 >> 11u) & 31u), -1.0);
                float v541 = mad(0.06451613, (float)((v469 >> 6u) & 31u), -1.0);
                float v547 = (1.0 - abs(v540)) - abs(v541);
                float v549 = saturate(-v547);
                float v550 = -v549;
                float v554 = select(0.0 <= v540, v550, v549) + v540;
                float v555 = select(0.0 <= v541, v550, v549) + v541;
                float v561 = rsqrt(max(mad(v547, v547, mad(v554, v554, v555 * v555)), 1.1754944e-38f));
                p576 = 0.0; p577 = 0.0; p578 = 0.0; p579 = 0.032258064 * ((float)((v480 >> 21u) & 31u)); p580 = 0.032258064 * ((float)((v480 >> 26u) & 31u));
                p581 = 0.032258064 * ((float)((v472 >> 16u) & 31u)); p582 = (asuint(v411.x) >> 1u) & 1u; p583 = (asuint(v411.x) >> 2u) & 1u;
                p584 = 0.14285715 * ((float)((asuint(v411.x) >> 3u) & 7u)); p585 = select((int)0u > (int)v480, 0xffffffffu, 0u); p586 = v561 * v547; p587 = v554 * v561;
                p588 = v555 * v561;
            } else {
                float v492 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                float v495 = t2.Load<float>(1828u + v222);
                float v503 = v495 * (v492 * f16tof32(32736u & (v472 >> 7u)));
                float v505 = v495 * (v492 * f16tof32(32736u & (v480 >> 17u)));
                float v507 = v495 * (v492 * f16tof32(32736u & (v469 << 3u)));
                p576 = v507; p577 = v503; p578 = v505; p579 = 0.0; p580 = 0.0; p581 = 0.0; p582 = 0u; p583 = 0u; p584 = 0.0;
                p585 = select(or(or(or(0.0 < v507, 0.0 > v507), or(0.0 < v505, 0.0 > v505)), or(0.0 < v503, 0.0 > v503)), 0xffffffffu, 0u); p586 = 0.0; p587 = 0.0; p588 = 0.0;
            }
            uint v593 = ((asuint(v434.x) << 6u) & 8128u) | (63u & asuint(v431.x));
            float v596 = max(0.0, asfloat(0x7fffffffu & asuint(v425.x)));
            bool v597 = 0u != v593;
            bool v598 = 8189u != v593;
            bool v600 = and(v598, v597);
            float v601 = select(v600, 1.0, 0.0);
            [branch] if (0xffffffffu == p585) { // 575
                float p626, p678, p17056, p17057, p17058, p21704, p21705, p21706;
                uint p694;
                bool v605 = 10000.0 > v596;
                float v609 = r252.Load<float>(((v4.y + 96u) >> 5u) << 2u);
                Buffer<uint4> h614 = ResourceDescriptorHeap[asuint(v609) & 0xfffffffu];
                uint4 v615 = h614[v206];
                float v618 = f16tof32(v615.x & 65535u);
                [branch] if ((-1000.0) == v618) { // 604
                    uint4 v623 = b132[19u];
                    p626 = asfloat(v623.w);
                } else {
                    p626 = v618;
                }
                float v628 = t2.Load<float>(2028u + v222);
                float v631 = v298 - asfloat(v231.z);
                bool v635 = or((-1000.0) < p626, (-1000.0) > p626);
                bool v636 = v631 < p626;
                bool v637 = asuint(v628) != 0u;
                bool v638 = and(v636, v635);
                bool v639 = select(v637, v638, true);
                Texture2D<float4> h642 = ResourceDescriptorHeap[asuint(v628) & 0x7ffffffu];
                [branch] if (v639) { // 625
                    p678 = 1.0;
                } else {
                    uint4 v646 = b129[33u];
                    uint4 v649 = b129[34u];
                    float4 v660 = h642.SampleLevel(s0, float2(mad(asfloat(v646.x), v295 - asfloat(v231.x), asfloat(v649.x)), mad(-(v297 - asfloat(v231.y)), asfloat(v646.y), 1.0 - asfloat(v649.y))), 0.0);
                    uint4 v662 = b129[179u];
                    uint v668 = 0x7fffffffu & asuint((1.0 / asfloat(v662.x)) * 2.0);
                    p678 = saturate(asfloat(select(v668 == 0x7f800000u, v668, asuint((1.0 / asfloat(v662.x)) * 2.0))) * (asfloat(v662.x) + (v631 - v660.x)));
                }
                bool v681 = (int)v179.y < (int)0u;
                [branch] if (v681) { // 677
                    p694 = v179.y & 0xfffffffbu;
                } else {
                    uint p690;
                    uint4 v683 = b132[34u];
                    [branch] if (v683.x == 0u) { // 682
                        p690 = v179.y & 0xfffffffbu;
                    } else {
                        p690 = v179.y;
                    }
                    p694 = p690;
                }
                [branch] if (v605) { // 693
                    float p740, p765, p766, p768, p1688, p1689, p1690, p13408, p13409, p13410, p17011, p17012, p17013;
                    uint p767;
                    float v698 = mad(v596, v476, v298);
                    float v701 = mad(v596, v458, v295);
                    float v702 = mad(v596, v465, v297);
                    float v704 = v698 - asfloat(v231.z);
                    float v705 = -v458;
                    float v708 = v701 - asfloat(v231.x);
                    float v710 = -v476;
                    float v712 = v702 - asfloat(v231.y);
                    float v713 = max(0.0, p626 - v704);
                    float v719 = 0.0 - v476;
                    bool v724 = and(v635, or(v636, 1u == (1u & (asuint(v431.x) >> 6u))));
                    [branch] if ((v179.y & 0x100000u) == 0u) { // 697
                        p740 = 0.0;
                    } else {
                        uint4 v729 = b132[6u];
                        uint4 v731 = b132[33u];
                        p740 = max(asfloat(v731.y), asfloat(v729.y) * v596);
                    }
                    [branch] if (0.0 < p584) { // 739
                        float v745 = saturate(p584);
                        float v747 = 0.2 * v745;
                        float v749 = saturate(v745 + v745);
                        float v756 = exp2((1.0 / max(0.0001, v747)) * mad(v749 * v749, 0.09137069, -0.09617967));
                        p765 = select(0.0 < v747, (0.25 * v756) * mad(v756, v756, 3.0), 0.0); p766 = mad(-0.6, v749, 1.0); p767 = 16u; p768 = v745;
                    } else {
                        p765 = 0.0; p766 = 0.0; p767 = 0u; p768 = 0.0;
                    }
                    uint4 v769 = b132[3u];
                    uint v775 = 0x7fffffffu & asuint((1.0 / asfloat(v769.y)) * 2.0);
                    bool v780 = 0u != p583;
                    bool v787 = select(v780, v600, true);
                    [branch] if (!v787) { // 764
                        [branch] if (v681) { // 788
                            p1688 = 0.0; p1689 = 0.0; p1690 = 0.0;
                        } else {
                            uint4 v790 = b132[34u];
                            [branch] if (v790.x != 0u) { // 789
                                p1688 = 0.0; p1689 = 0.0; p1690 = 0.0;
                            } else {
                                uint p895, p896, p924;
                                float p897, p898, p899, p1645, p1646, p1648;
                                float v794 = abs(v458);
                                float v795 = abs(v465);
                                uint v800 = (0xc083c5u * (asuint(v476) & 0xffffffu)) + 0x3c6ef35fu;
                                uint v804 = (0xc083c5u * (asuint(v465) & 0xffffffu)) + 0x3c6ef35fu;
                                float v814 = sqrt(1.0 - abs(v476));
                                float v815 = min(v794, v795) * (1.0 / ((5.421011e-20f) + max(v794, v795)));
                                uint v817 = v800 & 0xffffffu;
                                uint v819 = ((v804 & 0xffffffu) * v817) + ((0xc083c5u * (asuint(v458) & 0xffffffu)) + 0x3c6ef35fu);
                                float v821 = t2.Load<float>(1000u + v222);
                                uint v824 = v819 & 0xffffffu;
                                uint v826 = (v824 * v817) + v804;
                                uint4 v828 = b132[2u];
                                uint v833 = (v824 * (v826 & 0xffffffu)) + v800;
                                float v837 = t2.Load<float>(1600u + v222);
                                uint v841 = (v826 >> 12u) ^ v826;
                                float4 v843 = t2.Load<float4>(1668u + v222);
                                uint v850 = (v833 >> 12u) ^ v833;
                                float v851 = mad(mad(mad(mad(mad(v815, -0.025139097, 0.041903883), v815, 0.08817707), v815, -0.24733374), v815, 0.0061572017), v815, 0.63622653);
                                uint v853 = v850 & 0xffffffu;
                                uint v859 = (((v841 & 0xffffffu) * v853) + ((v819 >> 12u) ^ v819)) & 0xffffffu;
                                uint v862 = ((v859 * v853) + v841) & 0xffffffu;
                                bool v865 = 0.0 > v476;
                                float v866 = select(v794 < v795, mad(-v851, v815, 0.99999595), mad(v851, v815, 4.0675855e-06f));
                                float v867 = -v866;
                                float v870 = mad(v814, v867, v814);
                                float v872 = mad(v821, v476, v698);
                                float v873 = mad(v821, v458, v701);
                                float v874 = mad(v821, v465, v702);
                                uint v892 = select(v865, asuint(mad(v867, v814, 1.0)), asuint(v870)) ^ (0x80000000u & asuint(v458));
                                uint v893 = 1840u + v222;
                                p895 = 0u; p896 = 0u; p897 = mad(v837, v873, v843.x); p898 = mad(v843.w, v872, v843.z); p899 = mad(v837, v874, v843.y);
                                [loop] while (true) { // 894
                                    [branch] if (or(or(abs(p898) >= 1.0, abs(p899) >= 1.0), abs(p897) >= 1.0)) { // 894
                                        float v916 = t2.Load<float>(v893);
                                        p924 = select((asuint(v916) + 0xffffffffu) > p896, 0xffffffffu, 0u);
                                    } else {
                                        p924 = 0u;
                                    }
                                    [branch] if (0xffffffffu == p924) { // 923
                                        uint v1661 = p896 + 1u;
                                        uint v1662 = v1661 << 4u;
                                        float v1667 = t2.Load<float>(min(v1662 + 1600u, v224) + v223);
                                        float4 v1671 = t2.Load<float4>(min(v1662 + 1668u, v224) + v223);
                                        uint v1682 = p895 + 1u;
                                        [branch] if (v1682 < 4096u) { // 1660
                                            p895 = v1682; p896 = v1661; p897 = mad(v1667, v873, v1671.x); p898 = mad(v1671.w, v872, v1671.z); p899 = mad(v1667, v874, v1671.y);
                                        } else {
                                            return;
                                        }
                                    } else {
                                        break;
                                    }
                                }
                                float v935 = max(0.0, mad(v250, mad(p899, 0.5, 0.5), -0.5));
                                float v936 = max(0.0, mad(v250, mad(p897, 0.5, 0.5), -0.5));
                                float v937 = max(0.0, mad(v248, mad(p898, 0.5, 0.5), -0.5));
                                float v940 = frac(v935);
                                float v942 = select(v940 >= 1.0, 0.99999994, v940);
                                float v943 = frac(v936);
                                float v945 = select(v943 >= 1.0, 0.99999994, v943);
                                bool v953 = ((5.9604645e-08f) * ((float)v862)) < v942;
                                bool v954 = ((5.9604645e-08f) * ((float)v859)) < v945;
                                float v955 = frac(v937);
                                float v957 = select(v955 >= 1.0, 0.99999994, v955);
                                uint v959 = select(v954, 1u, 0u);
                                bool v960 = ((5.9604645e-08f) * ((float)(0xffffffu & ((v859 * v862) + v850)))) < v957;
                                uint v964 = 1u ^ v959;
                                float v965 = (select(v953, 1.0, 0.0) - v942) * v465;
                                float v969 = select(v960, 1.0, 0.0) - v957;
                                uint v973 = select(0.0 > mad(v969, v476, mad(select(v954, 1.0, 0.0) - v945, v458, v965)), v964, v959);
                                uint v977 = select(v953, 1u, 0u);
                                uint v979 = 1u ^ v977;
                                bool v980 = 0.0 > mad(v969, v476, mad(((float)v973) - v945, v458, v965));
                                uint v981 = select(v980, v979, v977);
                                uint v982 = select(v980, v959, v973);
                                bool v990 = 0.0 > mad(v969, v476, mad(((float)v982) - v945, v458, (((float)v981) - v942) * v465));
                                uint v991 = select(v990, v977, v981);
                                uint v992 = select(v990, v959, v982);
                                bool v994 = select(v990, !v960, v960);
                                bool v1005 = 0.0 > mad(select(v994, 1.0, 0.0) - v957, v476, mad(((float)v992) - v945, v458, (((float)v991) - v942) * v465));
                                uint v1006 = select(v960, 1u, 0u);
                                uint v1007 = select(v1005, v979, v991);
                                uint v1008 = select(v1005, v964, v992);
                                uint v1009 = select(v1005, v1006, select(v994, 1u, 0u));
                                uint v1010 = 1u ^ v1006;
                                bool v1020 = 0.0 > mad(((float)v1009) - v957, v476, mad(((float)v1008) - v945, v458, (((float)v1007) - v942) * v465));
                                uint v1021 = select(v1020, v977, v1007);
                                uint v1022 = select(v1020, v964, v1008);
                                uint v1023 = select(v1020, v1010, v1009);
                                float v1024 = t2.Load<float>(v893);
                                uint v1035 = (uint)((float)p896);
                                uint v1041 = select(v865, asuint(1.0 - v870), asuint(v866 * v814)) ^ (0x80000000u & asuint(v465));
                                bool v1042 = 0.0 > mad(((float)v1023) - v957, v476, mad(((float)(int)v1022) - v945, v458, (((float)v1021) - v942) * v465));
                                uint v1048 = select(v1042, v1010, v1023);
                                uint v1049 = select(v1042, v979, v1021);
                                uint v1050 = select(v1042, v959, v1022);
                                [branch] if (1.0 > select((asuint(v1024) + 0xffffffffu) == v1035, max(max(asfloat(0x7fffffffu & asuint(p897)), asfloat(0x7fffffffu & asuint(p899))), asfloat(0x7fffffffu & asuint(p898))), 0.0)) { // 926
                                    float p1319, p1320, p1321, p1322, p1628, p1629, p1630, p1631;
                                    uint v1055 = (uint)(int)floor(v936);
                                    uint v1056 = (uint)(int)floor(v935);
                                    uint v1058 = asuint(v226.x) + 0xffffffffu;
                                    uint v1059 = (uint)(int)floor(v937);
                                    uint v1060 = v1050 + v1055;
                                    uint v1061 = v1049 + v1056;
                                    uint v1062 = asuint(v226.y) + 0xffffffffu;
                                    uint v1064 = select((int)v1060 < (int)0u, v1060, 0u);
                                    uint v1066 = select((int)v1060 > (int)0u, v1060, 0u);
                                    uint v1068 = select((int)v1066 < (int)v1058, v1066, v1058);
                                    uint v1070 = select((int)v1064 > (int)v1068, v1064, v1068);
                                    uint v1072 = select((int)v1061 < (int)0u, v1061, 0u);
                                    uint v1074 = select((int)v1061 > (int)0u, v1061, 0u);
                                    uint v1076 = select((int)v1074 < (int)v1058, v1074, v1058);
                                    uint v1078 = select((int)v1072 > (int)v1076, v1072, v1076);
                                    uint v1080 = v1048 + v1059;
                                    uint v1084 = select((int)v1080 < (int)0u, v1080, 0u);
                                    uint v1086 = select((int)v1080 > (int)0u, v1080, 0u);
                                    uint v1088 = select((int)v1086 < (int)v1062, v1086, v1062);
                                    uint v1090 = select((int)v1084 > (int)v1088, v1084, v1088);
                                    uint v1091 = ((asuint(v226.x) * v1035) * asuint(v226.x)) * asuint(v226.y);
                                    float4 v1097 = t11[min((((asuint(v226.y) * v1078) + v1090) + ((asuint(v226.y) * v1070) * asuint(v226.x))) + v1091, 0x7ffffffu)];
                                    uint v1100 = asuint(v1097.x) >> 29u;
                                    [branch] if (or(1u == (1u & v1100), 0xffffffffu == asuint(v1097.x))) { // 1054
                                        p1319 = 0.0; p1320 = 0.0; p1321 = 0.0; p1322 = 0.0;
                                    } else {
                                        float p1302;
                                        uint v1106 = v1035 << 4u;
                                        float4 v1122 = t2.Load<float4>(min(1508u + v1106, v224) + v223);
                                        float v1130 = t2.Load<float>(min(1440u + v1106, v224) + v223);
                                        float2 v1134 = t2.Load<float2>(1748u + v222);
                                        float v1137 = mad(v1130, mad((0.5 + ((float)v1078)) * v253, 2.0, -1.0), v1122.y);
                                        float v1138 = mad(v1130, mad((0.5 + ((float)v1070)) * v253, 2.0, -1.0), v1122.x);
                                        float v1140 = v1137 - v874;
                                        float v1141 = v1138 - v873;
                                        float v1142 = mad(v1122.w, mad((0.5 + ((float)v1090)) * v252, 2.0, -1.0), v1122.z);
                                        float v1143 = v1137 - v702;
                                        float v1144 = v1138 - v701;
                                        float v1146 = v1142 - v872;
                                        float v1147 = v1142 - v698;
                                        float v1149 = mad(v1146, v1146, mad(v1141, v1141, v1140 * v1140));
                                        float v1150 = rsqrt(v1149);
                                        float v1151 = sqrt(v1149);
                                        float v1152 = -v1150;
                                        float v1155 = select(v1140 == 0.0, 0.0, v1140 * v1152);
                                        float v1159 = select(v1141 == 0.0, 0.0, v1141 * v1152);
                                        float v1163 = select(v1146 == 0.0, 0.0, v1146 * v1150);
                                        float v1164 = abs(v1159);
                                        float v1165 = abs(v1155);
                                        float v1173 = min(v1164, v1165) * (1.0 / ((5.421011e-20f) + max(v1164, v1165)));
                                        float v1178 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                        float v1185 = mad(mad(mad(mad(mad(v1173, -0.025139097, 0.041903883), v1173, 0.08817707), v1173, -0.24733374), v1173, 0.0061572017), v1173, 0.63622653);
                                        float v1186 = sqrt(1.0 - abs(v1163));
                                        bool v1196 = (-0.0) < v1163;
                                        float v1197 = select(v1164 < v1165, mad(-v1185, v1173, 0.99999595), mad(v1185, v1173, 4.0675855e-06f));
                                        float v1198 = -v1197;
                                        float v1199 = mad(v1186, v1198, v1186);
                                        float v1209 = (float)(1u | (10u * (127u & asuint(v1097.x))));
                                        float v1210 = (float)(1u | (10u * ((asuint(v1097.x) >> 7u) & 1023u)));
                                        uint v1218 = select(0u == (4u & v1100), (asuint(v1097.x) >> 17u) & 4095u, 8189u);
                                        float4 v1229 = t12.GatherRed(s1, float2(v1134.x * mad(4.0, asfloat(select(v1196, asuint(mad(v1198, v1186, 1.0)), asuint(v1199)) ^ (0x80000000u & asuint(v1159))), 4.0 + v1209), v1134.y * mad(4.0, asfloat(select(v1196, asuint(1.0 - v1199), asuint(v1197 * v1186)) ^ (0x80000000u & asuint(v1155))), 4.0 + v1210)));
                                        float v1241 = rsqrt(mad(v1147, v1147, mad(v1144, v1144, v1143 * v1143)));
                                        float4 v1242 = t18.SampleLevel(s1, float2(v1134.x * (mad(asfloat(v892), 4.0, 4.0) + v1209), v1134.y * (mad(asfloat(v1041), 4.0, 4.0) + v1210)), 0.0);
                                        float v1263 = frac(mad(asfloat(select(v1196, asuint(mad(v1198, v1186, 1.0)), asuint(v1199)) ^ (0x80000000u & asuint(v1159))), 4.0, 3.5));
                                        float v1265 = select(v1263 >= 1.0, 0.99999994, v1263);
                                        float v1268 = select(abs(v1229.x) >= v1151, 1.0, 0.0);
                                        float v1271 = select(abs(v1229.w) >= v1151, 1.0, 0.0);
                                        float v1274 = mad(select(abs(v1229.z) >= v1151, 1.0, 0.0) - v1271, v1265, v1271);
                                        float v1278 = frac(mad(asfloat(select(v1196, asuint(1.0 - v1199), asuint(v1197 * v1186)) ^ (0x80000000u & asuint(v1155))), 4.0, 3.5));
                                        float v1289 = max(0.0, mad(mad(v1265, select(abs(v1229.y) >= v1151, 1.0, 0.0) - v1268, v1268) - v1274, select(v1278 >= 1.0, 0.99999994, v1278), v1274)) * max(0.0, mad(select(v1147 == 0.0, 0.0, v1241 * v1147), v476, mad(select(v1144 == 0.0, 0.0, v1241 * v1144), v458, select(v1143 == 0.0, 0.0, v1241 * v1143) * v465)));
                                        bool v1290 = 8191u == v593;
                                        [branch] if (v1290) { // 1105
                                            p1302 = select(or(and(8189u != v1218, 0u != v1218), v1289 == 0.0), 0.0, v1289);
                                        } else {
                                            p1302 = asfloat(v1218);
                                        }
                                        float v1311 = select(and(8190u == v593, !v1290), v1289, select(v1290, asfloat(select(v1290, asuint(p1302), select(asuint(p1302) == v593, 0x3f800000u, 0u))), v1289 * asfloat(select(v1290, asuint(p1302), select(asuint(p1302) == v593, 0x3f800000u, 0u)))));
                                        p1319 = v1178 * v1242.x; p1320 = v1178 * v1242.y; p1321 = v1178 * v1242.z; p1322 = select(0.2 > v1311, (24.999998 * (v1311 * v1311)) * v1311, v1311);
                                    }
                                    [branch] if (0.01 > p1322) { // 1318
                                        uint p1348, p1349;
                                        float p1350, p1351, p1352, p1353, p1611, p1612, p1613, p1614;
                                        uint v1327 = v1035 << 4u;
                                        float v1329 = mad(asfloat(v1041), 4.0, 4.0);
                                        float v1331 = mad(asfloat(v892), 4.0, 4.0);
                                        bool v1332 = 8191u == v593;
                                        uint v1338 = min(v1327 + 1440u, v224) + v223;
                                        uint v1340 = min(1508u + v1327, v224) + v223;
                                        uint v1341 = 1748u + v222;
                                        uint v1344 = 8u + ((v36.x << 2u) & 12u);
                                        bool v1346 = and(!v1332, 8190u == v593);
                                        p1348 = 0u; p1349 = 0u; p1350 = p1319; p1351 = p1320; p1352 = p1321; p1353 = p1322;
                                        [loop] while (true) { // 1347
                                            uint v1355 = p1349 >> 2u;
                                            uint v1357 = (p1349 >> 1u) & 1u;
                                            uint v1358 = p1349 & 1u;
                                            [branch] if (or(or(v1358 != v1048, v1357 != v1049), v1355 != v1050)) { // 1347
                                                uint v1366 = v1355 + v1055;
                                                uint v1367 = v1357 + v1056;
                                                uint v1369 = select((int)v1366 < (int)0u, v1366, 0u);
                                                uint v1371 = select((int)v1366 > (int)0u, v1366, 0u);
                                                uint v1373 = select((int)v1371 < (int)v1058, v1371, v1058);
                                                uint v1375 = select((int)v1369 > (int)v1373, v1369, v1373);
                                                uint v1377 = select((int)v1367 < (int)0u, v1367, 0u);
                                                uint v1379 = select((int)v1367 > (int)0u, v1367, 0u);
                                                uint v1381 = select((int)v1379 < (int)v1058, v1379, v1058);
                                                uint v1383 = select((int)v1377 > (int)v1381, v1377, v1381);
                                                uint v1384 = v1358 + v1059;
                                                uint v1388 = select((int)v1384 < (int)0u, v1384, 0u);
                                                uint v1390 = select((int)v1384 > (int)0u, v1384, 0u);
                                                uint v1392 = select((int)v1390 < (int)v1062, v1390, v1062);
                                                uint v1394 = select((int)v1388 > (int)v1392, v1388, v1392);
                                                float4 v1400 = t11[min((((asuint(v226.y) * v1383) + v1394) + ((asuint(v226.y) * v1375) * asuint(v226.x))) + v1091, 0x7ffffffu)];
                                                uint v1403 = asuint(v1400.x) >> 29u;
                                                [branch] if (or(1u == (1u & v1403), 0xffffffffu == asuint(v1400.x))) { // 1365
                                                    p1611 = 0.0; p1612 = 0.0; p1613 = 0.0; p1614 = 0.0;
                                                } else {
                                                    float p1594;
                                                    float v1427 = t2.Load<float>(v1338);
                                                    float4 v1429 = t2.Load<float4>(v1340);
                                                    float2 v1437 = t2.Load<float2>(v1341);
                                                    float v1440 = r128.Load<float>(v1344);
                                                    float v1442 = (float)(1u | (10u * (127u & asuint(v1400.x))));
                                                    float v1443 = (float)(1u | (10u * ((asuint(v1400.x) >> 7u) & 1023u)));
                                                    float4 v1451 = t18.SampleLevel(s1, float2(v1437.x * (v1331 + v1442), v1437.y * (v1329 + v1443)), 0.0);
                                                    float v1455 = mad(v1427, mad((0.5 + ((float)v1383)) * v253, 2.0, -1.0), v1429.y);
                                                    float v1456 = mad(v1427, mad((0.5 + ((float)v1375)) * v253, 2.0, -1.0), v1429.x);
                                                    float v1457 = mad(v1429.w, mad((0.5 + ((float)v1394)) * v252, 2.0, -1.0), v1429.z);
                                                    float v1458 = v1455 - v874;
                                                    float v1459 = v1456 - v873;
                                                    float v1460 = v1457 - v872;
                                                    float v1461 = v1455 - v702;
                                                    float v1462 = v1456 - v701;
                                                    float v1464 = v1457 - v698;
                                                    float v1466 = mad(v1460, v1460, mad(v1459, v1459, v1458 * v1458));
                                                    float v1467 = rsqrt(v1466);
                                                    float v1468 = sqrt(v1466);
                                                    float v1469 = -v1467;
                                                    float v1472 = select(v1459 == 0.0, 0.0, v1459 * v1469);
                                                    float v1476 = select(v1458 == 0.0, 0.0, v1458 * v1469);
                                                    float v1480 = select(v1460 == 0.0, 0.0, v1460 * v1467);
                                                    float v1481 = abs(v1472);
                                                    float v1482 = abs(v1476);
                                                    float v1487 = min(v1481, v1482) * (1.0 / ((5.421011e-20f) + max(v1481, v1482)));
                                                    float v1497 = mad(mad(mad(mad(mad(v1487, -0.025139097, 0.041903883), v1487, 0.08817707), v1487, -0.24733374), v1487, 0.0061572017), v1487, 0.63622653);
                                                    float v1498 = sqrt(1.0 - abs(v1480));
                                                    bool v1505 = (-0.0) < v1480;
                                                    float v1506 = select(v1481 < v1482, mad(-v1497, v1487, 0.99999595), mad(v1497, v1487, 4.0675855e-06f));
                                                    float v1507 = -v1506;
                                                    float v1508 = mad(v1498, v1507, v1498);
                                                    float4 v1530 = t12.GatherRed(s1, float2(v1437.x * mad(4.0, asfloat(select(v1505, asuint(mad(v1507, v1498, 1.0)), asuint(v1508)) ^ (0x80000000u & asuint(v1472))), 4.0 + v1442), v1437.y * mad(4.0, asfloat(select(v1505, asuint(1.0 - v1508), asuint(v1506 * v1498)) ^ (0x80000000u & asuint(v1476))), 4.0 + v1443)));
                                                    float v1537 = rsqrt(max(mad(v1464, v1464, mad(v1462, v1462, v1461 * v1461)), 1.1754944e-38f));
                                                    float v1551 = select(abs(v1530.x) >= v1468, 1.0, 0.0);
                                                    float v1556 = frac(mad(asfloat(select(v1505, asuint(mad(v1507, v1498, 1.0)), asuint(v1508)) ^ (0x80000000u & asuint(v1472))), 4.0, 3.5));
                                                    float v1558 = select(v1556 >= 1.0, 0.99999994, v1556);
                                                    float v1565 = select(abs(v1530.w) >= v1468, 1.0, 0.0);
                                                    uint v1569 = select(0u == (4u & v1403), (asuint(v1400.x) >> 17u) & 4095u, 8189u);
                                                    float v1571 = mad(select(abs(v1530.z) >= v1468, 1.0, 0.0) - v1565, v1558, v1565);
                                                    float v1572 = frac(mad(asfloat(select(v1505, asuint(1.0 - v1508), asuint(v1506 * v1498)) ^ (0x80000000u & asuint(v1476))), 4.0, 3.5));
                                                    float v1581 = max(0.0, mad(mad(v1558, select(abs(v1530.y) >= v1468, 1.0, 0.0) - v1551, v1551) - v1571, select(v1572 >= 1.0, 0.99999994, v1572), v1571)) * max(0.0, mad(v1537 * v1464, v476, mad(v1537 * v1462, v458, (v1537 * v1461) * v465)));
                                                    [branch] if (v1332) { // 1408
                                                        p1594 = select(or(and(8189u != v1569, 0u != v1569), v1581 == 0.0), 0.0, v1581);
                                                    } else {
                                                        p1594 = asfloat(v1569);
                                                    }
                                                    float v1601 = select(v1346, v1581, select(v1332, asfloat(select(v1332, asuint(p1594), select(asuint(p1594) == v593, 0x3f800000u, 0u))), v1581 * asfloat(select(v1332, asuint(p1594), select(asuint(p1594) == v593, 0x3f800000u, 0u)))));
                                                    p1611 = v1440 * v1451.x; p1612 = v1440 * v1451.y; p1613 = v1440 * v1451.z; p1614 = select(0.2 > v1601, (24.999998 * (v1601 * v1601)) * v1601, v1601);
                                                }
                                            } else {
                                                p1611 = p1350; p1612 = p1351; p1613 = p1352; p1614 = p1353;
                                            }
                                            uint v1616 = p1349 + 1u;
                                            [branch] if (or(v1616 > 7u, 0.01 <= p1614)) { // 1610
                                                break;
                                            } else {
                                                uint v1623 = p1348 + 1u;
                                                [branch] if (v1623 < 4096u) { // 1622
                                                    p1348 = v1623; p1349 = v1616; p1350 = p1611; p1351 = p1612; p1352 = p1613; p1353 = p1614;
                                                } else {
                                                    return;
                                                }
                                            }
                                        }
                                        p1628 = p1611; p1629 = p1612; p1630 = p1613; p1631 = p1614;
                                    } else {
                                        p1628 = p1319; p1629 = p1320; p1630 = p1321; p1631 = p1322;
                                    }
                                    float v1635 = select(0.01 < p1631, 1.0, 0.0);
                                    p1645 = v1635 * p1630; p1646 = v1635 * p1628; p1648 = v1635 * p1629;
                                } else {
                                    p1645 = 0.0; p1646 = 0.0; p1648 = 0.0;
                                }
                                p1688 = p1645 * ((asfloat(v828.y) * (1.0 - p580)) + p580); p1689 = p1646 * mad(asfloat(v828.y), 1.0 - p581, p581); p1690 = p1648 * mad(asfloat(v828.y), 1.0 - p579, p579);
                            }
                        }
                    }
                    bool v1704 = !v600;
                    [branch] if (and(v780, v1704)) { // 1687
                        p13408 = p1688; p13409 = p1689; p13410 = p1690;
                    } else {
                        float p1802, p1828, p1829, p1830, p2813, p2814, p2815, p2934, p2935, p2936, p2947, p2948, p2949, p3652, p3653, p3654;
                        float p3655, p5749, p5750, p5751, p5754, p5755, p5756, p5757, p5758, p5759, p5760, p9533, p9534, p9535, p9670, p9671;
                        float p9672, p13318, p13319, p13320;
                        uint p1826, p1827, p1855, p2945, p2946;
                        float v1708 = p588 - v465;
                        float v1709 = p587 - v458;
                        float v1712 = p586 - v476;
                        float v1719 = min(mad(saturate(v596 * 4.0), 0.2, 0.05), v596);
                        uint v1722 = (0xc083c5u * (asuint(0.0 - v465) & 0xffffffu)) + 0x3c6ef35fu;
                        float v1727 = rsqrt(mad(v1712, v1712, mad(v1709, v1709, v1708 * v1708)));
                        float v1728 = mad(v1719 * v1709, v1727, v701);
                        float v1729 = mad(v1719 * v1708, v1727, v702);
                        float v1730 = mad(v1719 * v1712, v1727, v698);
                        uint v1733 = (0xc083c5u * (asuint(v719) & 0xffffffu)) + 0x3c6ef35fu;
                        uint v1735 = v1733 & 0xffffffu;
                        uint v1737 = ((v1722 & 0xffffffu) * v1735) + ((0xc083c5u * (asuint(0.0 - v458) & 0xffffffu)) + 0x3c6ef35fu);
                        uint v1738 = v1737 & 0xffffffu;
                        uint v1740 = (v1738 * v1735) + v1722;
                        uint v1744 = (v1738 * (v1740 & 0xffffffu)) + v1733;
                        uint v1748 = (v1740 >> 12u) ^ v1740;
                        uint v1749 = (v1744 >> 12u) ^ v1744;
                        uint v1751 = v1749 & 0xffffffu;
                        uint v1754 = (((v1748 & 0xffffffu) * v1751) + ((v1737 >> 12u) ^ v1737)) & 0xffffffu;
                        uint v1757 = ((v1754 * v1751) + v1748) & 0xffffffu;
                        float v1764 = (5.9604645e-08f) * ((float)v1754);
                        float v1765 = (5.9604645e-08f) * ((float)v1757);
                        float v1766 = (5.9604645e-08f) * ((float)(0xffffffu & ((v1754 * v1757) + v1749)));
                        [branch] if (v639) { // 1706
                            p1802 = 1.0;
                        } else {
                            uint4 v1768 = b129[33u];
                            uint4 v1771 = b129[34u];
                            uint4 v1779 = b129[179u];
                            float4 v1784 = h642.SampleLevel(s0, float2(mad(asfloat(v1768.x), v708, asfloat(v1771.x)), mad(-v712, asfloat(v1768.y), 1.0 - asfloat(v1771.y))), 0.0);
                            uint v1790 = 0x7fffffffu & asuint((1.0 / asfloat(v1779.x)) * 2.0);
                            p1802 = saturate(asfloat(select(v1790 == 0x7f800000u, v1790, asuint((1.0 / asfloat(v1779.x)) * 2.0))) * (asfloat(v1779.x) + (v704 - v1784.x)));
                        }
                        float4 v1804 = t2.Load<float4>(1588u + v222);
                        float4 v1810 = t2.Load<float4>(1668u + v222);
                        uint v1824 = 1840u + v222;
                        p1826 = 0u; p1827 = 0u; p1828 = mad(v1804.w, v1728, v1810.x); p1829 = mad(v1810.w, v1730, v1810.z); p1830 = mad(v1804.w, v1729, v1810.y);
                        [loop] while (true) { // 1825
                            [branch] if (or(or(abs(p1829) >= 1.0, abs(p1830) >= 1.0), abs(p1828) >= 1.0)) { // 1825
                                float v1847 = t2.Load<float>(v1824);
                                p1855 = select((asuint(v1847) + 0xffffffffu) > p1827, 0xffffffffu, 0u);
                            } else {
                                p1855 = 0u;
                            }
                            [branch] if (0xffffffffu == p1855) { // 1854
                                uint v13380 = p1827 + 1u;
                                uint v13381 = v13380 << 4u;
                                float v13386 = t2.Load<float>(min(v13381 + 1600u, v224) + v223);
                                float4 v13390 = t2.Load<float4>(min(v13381 + 1668u, v224) + v223);
                                uint v13401 = p1826 + 1u;
                                [branch] if (v13401 < 4096u) { // 13379
                                    p1826 = v13401; p1827 = v13380; p1828 = mad(v13386, v1728, v13390.x); p1829 = mad(v13390.w, v1730, v13390.z); p1830 = mad(v13386, v1729, v13390.y);
                                } else {
                                    return;
                                }
                            } else {
                                break;
                            }
                        }
                        float v1865 = max(0.0, mad(v250, mad(p1830, 0.5, 0.5), -0.5));
                        float v1866 = max(0.0, mad(v250, mad(p1828, 0.5, 0.5), -0.5));
                        float v1867 = max(0.0, mad(v248, mad(p1829, 0.5, 0.5), -0.5));
                        float v1868 = frac(v1865);
                        float v1870 = select(v1868 >= 1.0, 0.99999994, v1868);
                        float v1871 = frac(v1866);
                        float v1873 = select(v1871 >= 1.0, 0.99999994, v1871);
                        float v1874 = frac(v1867);
                        float v1876 = select(v1874 >= 1.0, 0.99999994, v1874);
                        bool v1879 = v1765 < v1870;
                        bool v1880 = v1764 < v1873;
                        bool v1881 = v1766 < v1876;
                        float v1882 = t2.Load<float>(v1824);
                        uint v1889 = select(v1880, 1u, 0u);
                        float v1895 = select(v1881, 1.0, 0.0) - v1876;
                        uint v1896 = 1u ^ v1889;
                        float v1897 = (select(v1879, 1.0, 0.0) - v1870) * p588;
                        uint v1899 = asuint(v1882) + 0xffffffffu;
                        uint v1903 = select(0.0 > mad(v1895, p586, mad(select(v1880, 1.0, 0.0) - v1873, p587, v1897)), v1896, v1889);
                        uint v1907 = select(v1879, 1u, 0u);
                        uint v1909 = 1u ^ v1907;
                        bool v1910 = 0.0 > mad(v1895, p586, mad(((float)v1903) - v1873, p587, v1897));
                        uint v1912 = select(v1910, v1909, v1907);
                        uint v1913 = select(v1910, v1889, v1903);
                        bool v1921 = 0.0 > mad(v1895, p586, mad(((float)v1913) - v1873, p587, (((float)v1912) - v1870) * p588));
                        uint v1923 = select(v1921, v1907, v1912);
                        uint v1924 = select(v1921, v1889, v1913);
                        bool v1926 = select(v1921, select(v1881, false, v787), v1881);
                        bool v1937 = 0.0 > mad(select(v1926, 1.0, 0.0) - v1876, p586, mad(((float)v1924) - v1873, p587, (((float)v1923) - v1870) * p588));
                        uint v1938 = select(v1881, 1u, 0u);
                        uint v1940 = select(v1937, v1909, v1923);
                        uint v1941 = select(v1937, v1896, v1924);
                        uint v1942 = select(v1937, v1938, select(v1926, 1u, 0u));
                        uint v1943 = 1u ^ v1938;
                        bool v1953 = 0.0 > mad(((float)v1942) - v1876, p586, mad(((float)v1941) - v1873, p587, (((float)v1940) - v1870) * p588));
                        uint v1955 = select(v1953, v1907, v1940);
                        uint v1956 = select(v1953, v1896, v1941);
                        uint v1957 = select(v1953, v1943, v1942);
                        uint v1966 = (uint)((float)p1827);
                        bool v1974 = 0.0 > mad(((float)v1957) - v1876, p586, mad(((float)(int)v1956) - v1873, p587, (((float)v1955) - v1870) * p588));
                        uint v1977 = select(v1974, v1943, v1957);
                        uint v1978 = select(v1974, v1909, v1955);
                        uint v1979 = select(v1974, v1889, v1956);
                        float v1980 = select(v1899 == v1966, max(max(asfloat(0x7fffffffu & asuint(p1828)), asfloat(0x7fffffffu & asuint(p1830))), asfloat(0x7fffffffu & asuint(p1829))), 0.0);
                        [branch] if (1.0 > v1980) { // 1857
                            float p2372, p2373, p2374, p2375, p2797, p2798, p2799, p2800;
                            uint v1984 = (uint)(int)floor(v1866);
                            uint v1985 = (uint)(int)floor(v1865);
                            uint v1987 = asuint(v226.x) + 0xffffffffu;
                            uint v1988 = v1979 + v1984;
                            uint v1989 = v1978 + v1985;
                            uint v1990 = asuint(v226.y) + 0xffffffffu;
                            uint v1992 = select((int)v1988 < (int)0u, v1988, 0u);
                            uint v1994 = select((int)v1988 > (int)0u, v1988, 0u);
                            uint v1996 = select((int)v1994 < (int)v1987, v1994, v1987);
                            uint v1998 = select((int)v1992 > (int)v1996, v1992, v1996);
                            uint v1999 = (uint)(int)floor(v1867);
                            uint v2001 = select((int)v1989 < (int)0u, v1989, 0u);
                            uint v2003 = select((int)v1989 > (int)0u, v1989, 0u);
                            uint v2005 = select((int)v2003 < (int)v1987, v2003, v1987);
                            uint v2007 = select((int)v2001 > (int)v2005, v2001, v2005);
                            uint v2010 = v1977 + v1999;
                            uint v2013 = select((int)v2010 < (int)0u, v2010, 0u);
                            uint v2015 = select((int)v2010 > (int)0u, v2010, 0u);
                            uint v2017 = select((int)v2015 < (int)v1990, v2015, v1990);
                            uint v2019 = select((int)v2013 > (int)v2017, v2013, v2017);
                            uint v2020 = ((asuint(v226.x) * v1966) * asuint(v226.x)) * asuint(v226.y);
                            float4 v2026 = t11[min((((asuint(v226.y) * v2007) + v2019) + ((asuint(v226.y) * v1998) * asuint(v226.x))) + v2020, 0x7ffffffu)];
                            uint v2029 = asuint(v2026.x) >> 29u;
                            [branch] if (or(1u == (1u & v2029), 0xffffffffu == asuint(v2026.x))) { // 1983
                                p2372 = 0.0; p2373 = 0.0; p2374 = 0.0; p2375 = 0.0;
                            } else {
                                float p2353;
                                uint v2036 = v1966 << 4u;
                                float v2047 = 1.0233277 * p586;
                                float v2048 = 0.8580852 * p587;
                                float4 v2054 = t2.Load<float4>(min(1508u + v2036, v224) + v223);
                                float v2062 = t2.Load<float>(min(1440u + v2036, v224) + v223);
                                uint v2065 = (131071u & asuint(v2026.x)) * 56u;
                                uint v2068 = (v36.x >> 20u) & 12u;
                                float2 v2070 = t4.Load<float2>((v2065 + 48u) + v2068);
                                float4 v2077 = t4.Load<float4>((v2065 + 32u) + v2068);
                                float2 v2089 = t2.Load<float2>(1748u + v222);
                                float v2097 = mad(v2062, mad((0.5 + ((float)v2007)) * v253, 2.0, -1.0), v2054.y) - v1729;
                                float v2098 = mad(v2062, mad((0.5 + ((float)v1998)) * v253, 2.0, -1.0), v2054.x) - v1728;
                                float v2101 = mad(v2054.w, mad((0.5 + ((float)v2019)) * v252, 2.0, -1.0), v2054.z) - v1730;
                                float v2103 = mad(v2101, v2101, mad(v2098, v2098, v2097 * v2097));
                                float v2104 = rsqrt(v2103);
                                float v2105 = -v2104;
                                bool v2107 = v2097 == 0.0;
                                float v2108 = select(v2107, 0.0, v2097 * v2105);
                                bool v2111 = v2098 == 0.0;
                                float v2112 = select(v2111, 0.0, v2098 * v2105);
                                float v2116 = select(v2101 == 0.0, 0.0, v2101 * v2104);
                                float v2117 = abs(v2112);
                                float v2118 = abs(v2108);
                                float v2126 = min(v2117, v2118) * (1.0 / ((5.421011e-20f) + max(v2117, v2118)));
                                float v2131 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                float v2138 = mad(mad(mad(mad(mad(v2126, -0.025139097, 0.041903883), v2126, 0.08817707), v2126, -0.24733374), v2126, 0.0061572017), v2126, 0.63622653);
                                float v2139 = sqrt(1.0 - abs(v2116));
                                float4 v2144 = t4.Load<float4>(v2065 + v2068);
                                bool v2156 = (-0.0) < v2116;
                                float v2157 = select(v2117 < v2118, mad(-v2138, v2126, 0.99999595), mad(v2138, v2126, 4.0675855e-06f));
                                float v2158 = -v2157;
                                float v2159 = mad(v2139, v2158, v2139);
                                float4 v2165 = t4.Load<float4>((v2065 + 16u) + v2068);
                                float v2196 = frac(mad(asfloat(select(v2156, asuint(1.0 - v2159), asuint(v2157 * v2139)) ^ (0x80000000u & asuint(v2108))), 4.0, 3.5));
                                float4 v2199 = t12.GatherRed(s1, float2(v2089.x * mad(4.0, asfloat(select(v2156, asuint(mad(v2158, v2139, 1.0)), asuint(v2159)) ^ (0x80000000u & asuint(v2112))), 4.0 + ((float)(1u | (10u * (127u & asuint(v2026.x)))))), v2089.y * mad(4.0, asfloat(select(v2156, asuint(1.0 - v2159), asuint(v2157 * v2139)) ^ (0x80000000u & asuint(v2108))), 4.0 + ((float)(1u | (10u * ((131071u & asuint(v2026.x)) >> 7u)))))));
                                float v2204 = 1.0233277 * p588;
                                float v2205 = 1.0233277 * p587;
                                float v2231 = v2048 * p586;
                                float v2241 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                                float v2249 = (0.8580852 * p588) * p586;
                                float v2250 = 3.4641016 * v2062;
                                float v2254 = v2048 * p588;
                                float v2265 = select(v2250 == 0.0, 0.0, v2250 * v253);
                                float v2266 = mad(p586 * p586, 0.7431249, -0.24770829);
                                float v2282 = min(abs(v2199.w), v2265);
                                float v2288 = min(abs(v2199.x), v2265);
                                float v2296 = frac(mad(asfloat(select(v2156, asuint(mad(v2158, v2139, 1.0)), asuint(v2159)) ^ (0x80000000u & asuint(v2112))), 4.0, 3.5));
                                float v2298 = select(v2296 >= 1.0, 0.99999994, v2296);
                                float v2306 = mad(min(abs(v2199.z), v2265) - v2282, v2298, v2282);
                                uint v2331 = select(0u == (4u & v2029), (asuint(v2026.x) >> 17u) & 4095u, 8189u);
                                float v2333 = select(mad(mad(min(abs(v2199.y), v2265) - v2288, v2298, v2288) - v2306, select(v2196 >= 1.0, 0.99999994, v2196), v2306) >= sqrt(v2103), 1.0, 0.0) * max(0.0, mad(v2116, p586, mad(select(v2111, 0.0, v2104 * v2098), p587, select(v2107, 0.0, v2104 * v2097) * p588)));
                                bool v2335 = 8191u == v593;
                                [branch] if (v2335) { // 2035
                                    p2353 = select(select(and(8189u != v2331, 0u != v2331), false, v787), v2333 * (1.0 - v601), v2333 * v601);
                                } else {
                                    p2353 = asfloat(v2331);
                                }
                                bool v2355 = select(v2335, false, v787);
                                float v2363 = select(and(8190u == v593, v2355), v2333, select(v2355, v2333 * asfloat(select(v2355, select(asuint(p2353) == v593, 0x3f800000u, 0u), asuint(p2353))), asfloat(select(v2355, select(asuint(p2353) == v593, 0x3f800000u, 0u), asuint(p2353)))));
                                p2372 = exp2(log2(v2131 * max(0.0, mad(f16tof32(asuint(v2070.x)), v2266, mad(f16tof32(asuint(v2077.z)), v2254, mad(f16tof32(asuint(v2077.x)), v2249, mad(f16tof32(asuint(v2165.w) >> 16u), v2241, mad(f16tof32(asuint(v2165.z)), v2231, mad(f16tof32(asuint(v2165.x)), v2047, mad(f16tof32(asuint(v2144.z)), v2204, mad(f16tof32(asuint(v2144.y) >> 16u), v2205, f16tof32(asuint(v2144.x)) * 0.88622755)))))))))) * 0.5);
                                p2373 = exp2(log2(v2131 * max(0.0, mad(f16tof32(asuint(v2070.x) >> 16u), v2266, mad(f16tof32(asuint(v2077.z) >> 16u), v2254, mad(f16tof32(asuint(v2077.y) >> 16u), v2241, mad(f16tof32(asuint(v2077.x) >> 16u), v2249, mad(f16tof32(asuint(v2165.z) >> 16u), v2231, mad(f16tof32(asuint(v2165.x) >> 16u), v2047, mad(f16tof32(asuint(v2144.w) >> 16u), v2205, mad(f16tof32(asuint(v2144.z) >> 16u), v2204, f16tof32(asuint(v2144.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                p2374 = exp2(log2(v2131 * max(0.0, mad(f16tof32(asuint(v2070.y)), v2266, mad(f16tof32(asuint(v2077.w) >> 16u), v2241, mad(f16tof32(asuint(v2077.w)), v2254, mad(f16tof32(asuint(v2077.y)), v2249, mad(f16tof32(asuint(v2165.w)), v2231, mad(f16tof32(asuint(v2165.y) >> 16u), v2205, mad(f16tof32(asuint(v2165.y)), v2047, mad(f16tof32(asuint(v2144.w)), v2204, f16tof32(asuint(v2144.y)) * 0.88622755)))))))))) * 0.5);
                                p2375 = select(0.2 > v2363, (24.999998 * (v2363 * v2363)) * v2363, v2363);
                            }
                            [branch] if (0.01 > p2375) { // 2371
                                uint p2413, p2414;
                                float p2415, p2416, p2417, p2418, p2782, p2783, p2784, p2785;
                                float v2381 = 0.8580852 * p587;
                                uint v2383 = v1966 << 4u;
                                float v2386 = v2381 * p586;
                                float v2387 = mad(p586 * p586, 0.7431249, -0.24770829);
                                float v2388 = 1.0233277 * p588;
                                float v2389 = 1.0233277 * p586;
                                float v2390 = 1.0233277 * p587;
                                float v2391 = (0.8580852 * p588) * p586;
                                float v2392 = v2381 * p588;
                                float v2393 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                                bool v2395 = 8191u == v593;
                                float v2397 = 1.0 - v601;
                                uint v2400 = min(v2383 + 1440u, v224) + v223;
                                uint v2402 = min(1508u + v2383, v224) + v223;
                                uint v2404 = (v36.x >> 20u) & 12u;
                                uint v2405 = 1748u + v222;
                                uint v2408 = 8u + ((v36.x << 2u) & 12u);
                                bool v2411 = and(!v2395, 8190u == v593);
                                p2413 = 0u; p2414 = 0u; p2415 = p2372; p2416 = p2373; p2417 = p2374; p2418 = p2375;
                                [loop] while (true) { // 2412
                                    uint v2419 = p2414 >> 2u;
                                    uint v2421 = (p2414 >> 1u) & 1u;
                                    uint v2422 = p2414 & 1u;
                                    [branch] if (or(or(v2422 != v1977, v2421 != v1978), v2419 != v1979)) { // 2412
                                        uint v2430 = v2419 + v1984;
                                        uint v2431 = v2421 + v1985;
                                        uint v2433 = select((int)v2430 < (int)0u, v2430, 0u);
                                        uint v2435 = select((int)v2430 > (int)0u, v2430, 0u);
                                        uint v2437 = select((int)v2435 < (int)v1987, v2435, v1987);
                                        uint v2439 = select((int)v2433 > (int)v2437, v2433, v2437);
                                        uint v2441 = select((int)v2431 < (int)0u, v2431, 0u);
                                        uint v2443 = select((int)v2431 > (int)0u, v2431, 0u);
                                        uint v2445 = select((int)v2443 < (int)v1987, v2443, v1987);
                                        uint v2447 = select((int)v2441 > (int)v2445, v2441, v2445);
                                        uint v2448 = v2422 + v1999;
                                        uint v2452 = select((int)v2448 < (int)0u, v2448, 0u);
                                        uint v2454 = select((int)v2448 > (int)0u, v2448, 0u);
                                        uint v2456 = select((int)v2454 < (int)v1990, v2454, v1990);
                                        uint v2458 = select((int)v2452 > (int)v2456, v2452, v2456);
                                        float4 v2464 = t11[min((((asuint(v226.y) * v2447) + v2458) + ((asuint(v226.y) * v2439) * asuint(v226.x))) + v2020, 0x7ffffffu)];
                                        uint v2467 = asuint(v2464.x) >> 29u;
                                        uint v2469 = 131071u & asuint(v2464.x);
                                        [branch] if (or(1u == (1u & v2467), 0xffffffffu == asuint(v2464.x))) { // 2429
                                            p2782 = 0.0; p2783 = 0.0; p2784 = 0.0; p2785 = 0.0;
                                        } else {
                                            float p2765;
                                            float v2486 = t2.Load<float>(v2400);
                                            float4 v2488 = t2.Load<float4>(v2402);
                                            uint v2496 = v2469 * 56u;
                                            float4 v2498 = t4.Load<float4>(v2496 + v2404);
                                            float4 v2509 = t4.Load<float4>((v2496 + 16u) + v2404);
                                            float2 v2519 = t2.Load<float2>(v2405);
                                            float4 v2529 = t4.Load<float4>((v2496 + 32u) + v2404);
                                            float v2538 = mad(v2486, mad((0.5 + ((float)v2439)) * v253, 2.0, -1.0), v2488.x) - v1728;
                                            float v2539 = mad(v2488.w, mad((0.5 + ((float)v2458)) * v252, 2.0, -1.0), v2488.z) - v1730;
                                            float v2547 = r128.Load<float>(v2408);
                                            float v2552 = mad(v2486, mad((0.5 + ((float)v2447)) * v253, 2.0, -1.0), v2488.y) - v1729;
                                            float v2577 = mad(v2539, v2539, mad(v2538, v2538, v2552 * v2552));
                                            float v2586 = rsqrt(v2577);
                                            float v2588 = -v2586;
                                            bool v2590 = v2538 == 0.0;
                                            float v2591 = select(v2590, 0.0, v2538 * v2588);
                                            bool v2594 = v2552 == 0.0;
                                            float v2595 = select(v2594, 0.0, v2552 * v2588);
                                            float v2599 = select(v2539 == 0.0, 0.0, v2539 * v2586);
                                            float v2604 = abs(v2591);
                                            float v2605 = abs(v2595);
                                            float v2613 = min(v2604, v2605) * (1.0 / ((5.421011e-20f) + max(v2604, v2605)));
                                            float v2623 = mad(mad(mad(mad(mad(v2613, -0.025139097, 0.041903883), v2613, 0.08817707), v2613, -0.24733374), v2613, 0.0061572017), v2613, 0.63622653);
                                            float v2624 = sqrt(1.0 - abs(v2599));
                                            bool v2632 = (-0.0) < v2599;
                                            float v2634 = select(v2604 < v2605, mad(-v2623, v2613, 0.99999595), mad(v2623, v2613, 4.0675855e-06f));
                                            float v2635 = -v2634;
                                            float v2636 = mad(v2624, v2635, v2624);
                                            float2 v2649 = t4.Load<float2>((v2496 + 48u) + v2404);
                                            float v2665 = frac(mad(asfloat(select(v2632, asuint(mad(v2635, v2624, 1.0)), asuint(v2636)) ^ (0x80000000u & asuint(v2591))), 4.0, 3.5));
                                            float v2667 = select(v2665 >= 1.0, 0.99999994, v2665);
                                            float4 v2689 = t12.GatherRed(s1, float2(v2519.x * mad(4.0, asfloat(select(v2632, asuint(mad(v2635, v2624, 1.0)), asuint(v2636)) ^ (0x80000000u & asuint(v2591))), 4.0 + ((float)(1u | (10u * (127u & asuint(v2464.x)))))), v2519.y * mad(4.0, asfloat(select(v2632, asuint(1.0 - v2636), asuint(v2634 * v2624)) ^ (0x80000000u & asuint(v2595))), 4.0 + ((float)(1u | (10u * (v2469 >> 7u)))))));
                                            float v2694 = 3.4641016 * v2486;
                                            float v2697 = select(v2694 == 0.0, 0.0, v2694 * v253);
                                            float v2709 = min(abs(v2689.x), v2697);
                                            float v2715 = min(abs(v2689.w), v2697);
                                            float v2720 = mad(min(abs(v2689.z), v2697) - v2715, v2667, v2715);
                                            float v2723 = frac(mad(asfloat(select(v2632, asuint(1.0 - v2636), asuint(v2634 * v2624)) ^ (0x80000000u & asuint(v2595))), 4.0, 3.5));
                                            uint v2745 = select(0u == (4u & v2467), (asuint(v2464.x) >> 17u) & 4095u, 8189u);
                                            float v2747 = select(mad(mad(min(abs(v2689.y), v2697) - v2709, v2667, v2709) - v2720, select(v2723 >= 1.0, 0.99999994, v2723), v2720) >= sqrt(v2577), 1.0, 0.0) * max(0.0, mad(v2599, p586, mad(select(v2590, 0.0, v2586 * v2538), p587, select(v2594, 0.0, v2586 * v2552) * p588)));
                                            [branch] if (v2395) { // 2473
                                                p2765 = select(select(and(8189u != v2745, 0u != v2745), false, v787), v2747 * v2397, v2747 * v601);
                                            } else {
                                                p2765 = asfloat(v2745);
                                            }
                                            float v2772 = select(v2411, v2747, select(v2395, asfloat(select(v2395, asuint(p2765), select(asuint(p2765) == v593, 0x3f800000u, 0u))), v2747 * asfloat(select(v2395, asuint(p2765), select(asuint(p2765) == v593, 0x3f800000u, 0u)))));
                                            p2782 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2649.x)), v2387, mad(f16tof32(asuint(v2529.z)), v2392, mad(f16tof32(asuint(v2529.x)), v2391, mad(f16tof32(asuint(v2509.w) >> 16u), v2393, mad(f16tof32(asuint(v2509.z)), v2386, mad(f16tof32(asuint(v2509.x)), v2389, mad(f16tof32(asuint(v2498.z)), v2388, mad(f16tof32(asuint(v2498.y) >> 16u), v2390, f16tof32(asuint(v2498.x)) * 0.88622755)))))))))) * 0.5);
                                            p2783 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2649.x) >> 16u), v2387, mad(f16tof32(asuint(v2529.z) >> 16u), v2392, mad(f16tof32(asuint(v2529.y) >> 16u), v2393, mad(f16tof32(asuint(v2529.x) >> 16u), v2391, mad(f16tof32(asuint(v2509.z) >> 16u), v2386, mad(f16tof32(asuint(v2509.x) >> 16u), v2389, mad(f16tof32(asuint(v2498.w) >> 16u), v2390, mad(f16tof32(asuint(v2498.z) >> 16u), v2388, f16tof32(asuint(v2498.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                            p2784 = exp2(log2(v2547 * max(0.0, mad(f16tof32(asuint(v2649.y)), v2387, mad(f16tof32(asuint(v2529.w) >> 16u), v2393, mad(f16tof32(asuint(v2529.w)), v2392, mad(f16tof32(asuint(v2529.y)), v2391, mad(f16tof32(asuint(v2509.w)), v2386, mad(f16tof32(asuint(v2509.y) >> 16u), v2390, mad(f16tof32(asuint(v2509.y)), v2389, mad(f16tof32(asuint(v2498.w)), v2388, f16tof32(asuint(v2498.y)) * 0.88622755)))))))))) * 0.5);
                                            p2785 = select(0.2 > v2772, (24.999998 * (v2772 * v2772)) * v2772, v2772);
                                        }
                                    } else {
                                        p2782 = p2415; p2783 = p2416; p2784 = p2417; p2785 = p2418;
                                    }
                                    uint v2786 = p2414 + 1u;
                                    [branch] if (or(v2786 > 7u, 0.01 <= p2785)) { // 2781
                                        break;
                                    } else {
                                        uint v2793 = p2413 + 1u;
                                        [branch] if (v2793 < 4096u) { // 2792
                                            p2413 = v2793; p2414 = v2786; p2415 = p2782; p2416 = p2783; p2417 = p2784; p2418 = p2785;
                                        } else {
                                            return;
                                        }
                                    }
                                }
                                p2797 = p2782; p2798 = p2783; p2799 = p2784; p2800 = p2785;
                            } else {
                                p2797 = p2372; p2798 = p2373; p2799 = p2374; p2800 = p2375;
                            }
                            float v2803 = select(0.01 < p2800, 1.0, 0.0);
                            bool v2804 = v2803 == 0.0;
                            p2813 = select(v2804, 0.0, v2803 * p2797); p2814 = select(v2804, 0.0, v2803 * p2798); p2815 = select(v2804, 0.0, v2803 * p2799);
                        } else {
                            p2813 = 0.0; p2814 = 0.0; p2815 = 0.0;
                        }
                        float v2817 = p2813 * p2813;
                        float v2818 = p2814 * p2814;
                        float v2819 = p2815 * p2815;
                        float v2821 = saturate(19.999996 * ((-0.95) + v1980));
                        [branch] if (or(!(0.0 < v2821), or(v638, v597))) { // 2812
                            p2934 = v2817; p2935 = v2819; p2936 = v2818;
                        } else {
                            float v2827 = 1.0233277 * p587;
                            float v2828 = 1.0233277 * p588;
                            float v2829 = 1.0233277 * p586;
                            float3 v2831 = t2.Load<float3>(1996u + v222);
                            float v2838 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                            float v2840 = mad(v2831.z, v1728, v2831.x);
                            float v2841 = mad(v2831.z, v1729, v2831.y);
                            float4 v2842 = t13.SampleLevel(s2, float3(v2840, v2841, 0.0), 0.0);
                            float4 v2847 = t13.SampleLevel(s2, float3(v2840, v2841, 1.0), 0.0);
                            float4 v2852 = t13.SampleLevel(s2, float3(v2840, v2841, 2.0), 0.0);
                            float4 v2857 = t13.SampleLevel(s2, float3(v2840, v2841, 3.0), 0.0);
                            float4 v2862 = t13.SampleLevel(s2, float3(v2840, v2841, 4.0), 0.0);
                            float4 v2867 = t13.SampleLevel(s2, float3(v2840, v2841, 5.0), 0.0);
                            float4 v2872 = t13.SampleLevel(s2, float3(v2840, v2841, 6.0), 0.0);
                            float v2883 = 0.8580852 * p587;
                            float v2890 = v2883 * p586;
                            float v2894 = (0.8580852 * p588) * p586;
                            float v2895 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                            float v2899 = v2883 * p588;
                            float v2904 = mad(p586 * p586, 0.7431249, -0.24770829);
                            float v2919 = p1802 * (1.0 - v601);
                            p2934 = mad(mad(v2919, max(0.0, v2838 * mad(v2872.x, v2904, mad(v2867.x, v2899, mad(v2862.x, v2894, mad(v2857.w, v2895, mad(v2857.x, v2890, mad(v2852.x, v2829, mad(v2847.x, v2828, mad(0.88622755, v2842.x, v2842.w * v2827))))))))), -v2817), v2821, v2817);
                            p2935 = mad(mad(v2919, max(0.0, v2838 * mad(v2872.z, v2904, mad(v2867.w, v2895, mad(v2867.z, v2899, mad(v2862.z, v2894, mad(v2857.z, v2890, mad(v2852.w, v2827, mad(v2852.z, v2829, mad(v2847.z, v2828, 0.88622755 * v2842.z))))))))), -v2819), v2821, v2819);
                            p2936 = mad(mad(v2919, max(0.0, v2838 * mad(v2872.y, v2904, mad(v2867.y, v2899, mad(v2862.w, v2895, mad(v2862.y, v2894, mad(v2857.y, v2890, mad(v2852.y, v2829, mad(v2847.w, v2827, mad(v2847.y, v2828, 0.88622755 * v2842.y))))))))), -v2818), v2821, v2818);
                        }
                        float v2937 = 0.31830987 * p2936;
                        p2945 = 0u; p2946 = 0u; p2947 = v1804.x + (v1804.w * v1728); p2948 = v1804.y + (v1804.w * v1729); p2949 = v1804.z + (v1810.w * v1730);
                        [loop] while (true) { // 2944
                            [branch] if (or(v1899 <= p2946, and(and(abs(p2949) < 1.0, abs(p2948) < 1.0), abs(p2947) < 1.0))) { // 2944
                                break;
                            } else {
                                uint v13356 = p2946 + 1u;
                                uint v13357 = v13356 << 4u;
                                float4 v13362 = t2.Load<float4>(min(v13357 + 1588u, v224) + v223);
                                float v13369 = t2.Load<float>(min(v13357 + 1680u, v224) + v223);
                                uint v13377 = p2945 + 1u;
                                [branch] if (v13377 < 4096u) { // 13355
                                    p2945 = v13377; p2946 = v13356; p2947 = mad(v13362.w, v1728, v13362.x); p2948 = mad(v13362.w, v1729, v13362.y); p2949 = mad(v13369, v1730, v13362.z);
                                } else {
                                    return;
                                }
                            }
                        }
                        float v2969 = 0.31830987 * p2934;
                        float v2974 = 0.31830987 * p2935;
                        uint v2975 = (uint)((float)p2946);
                        float v2982 = max(0.0, mad(v250, mad(p2948, 0.5, 0.5), -0.5));
                        float v2985 = max(0.0, mad(v250, mad(p2947, 0.5, 0.5), -0.5));
                        float v2987 = frac(v2982);
                        float v2989 = select(v2987 >= 1.0, 0.99999994, v2987);
                        float v2990 = max(0.0, mad(v248, mad(p2949, 0.5, 0.5), -0.5));
                        float v2993 = frac(v2985);
                        float v2995 = select(v2993 >= 1.0, 0.99999994, v2993);
                        bool v2996 = v1765 < v2989;
                        float v2998 = frac(v2990);
                        float v3000 = select(v2998 >= 1.0, 0.99999994, v2998);
                        bool v3001 = v1764 < v2995;
                        uint v3003 = select(v2996, 1u, 0u);
                        bool v3004 = v1766 < v3000;
                        uint v3008 = select(v3001, 1u, 0u);
                        uint v3010 = select(v3004, 1u, 0u);
                        float v3013 = (select(v2996, 1.0, 0.0) - v2989) * p588;
                        float v3015 = select(v3004, 1.0, 0.0) - v3000;
                        uint v3019 = 1u ^ v3008;
                        uint v3021 = select(0.0 > mad(v3015, p586, mad(select(v3001, 1.0, 0.0) - v2995, p587, v3013)), v3019, v3008);
                        bool v3026 = 0.0 > mad(v3015, p586, mad(((float)v3021) - v2995, p587, v3013));
                        uint v3027 = 1u ^ v3003;
                        uint v3029 = select(v3026, v3008, v3021);
                        uint v3030 = select(v3026, v3027, v3003);
                        bool v3038 = 0.0 > mad(v3015, p586, mad(((float)v3029) - v2995, p587, (((float)v3030) - v2989) * p588));
                        uint v3040 = select(v3038, v3008, v3029);
                        uint v3041 = select(v3038, v3003, v3030);
                        bool v3043 = select(v3038, select(v3004, false, v787), v3004);
                        bool v3054 = 0.0 > mad(select(v3043, 1.0, 0.0) - v3000, p586, mad(((float)v3040) - v2995, p587, (((float)v3041) - v2989) * p588));
                        uint v3056 = select(v3054, v3027, v3041);
                        uint v3057 = select(v3054, v3019, v3040);
                        uint v3058 = select(v3054, v3010, select(v3043, 1u, 0u));
                        uint v3059 = 1u ^ v3010;
                        bool v3069 = 0.0 > mad(((float)v3058) - v3000, p586, mad(((float)v3057) - v2995, p587, (((float)v3056) - v2989) * p588));
                        uint v3071 = select(v3069, v3003, v3056);
                        uint v3072 = select(v3069, v3019, v3057);
                        uint v3073 = select(v3069, v3059, v3058);
                        bool v3083 = 0.0 > mad(((float)v3073) - v3000, p586, mad(((float)(int)v3072) - v2995, p587, (((float)v3071) - v2989) * p588));
                        uint v3085 = select(v3083, v3059, v3073);
                        uint v3086 = select(v3083, v3008, v3072);
                        uint v3087 = select(v3083, v3027, v3071);
                        float v3088 = select(v1899 == v2975, max(max(asfloat(0x7fffffffu & asuint(p2947)), asfloat(0x7fffffffu & asuint(p2948))), asfloat(0x7fffffffu & asuint(p2949))), 0.0);
                        [branch] if (1.0 > v3088) { // 2967
                            float p3347, p3348, p3349, p3639, p3640, p3641, p3642;
                            uint v3092 = (uint)(int)floor(v2985);
                            uint v3093 = (uint)(int)floor(v2982);
                            uint v3094 = asuint(v226.x) + 0xffffffffu;
                            uint v3095 = (uint)(int)floor(v2990);
                            uint v3096 = v3086 + v3092;
                            uint v3097 = v3087 + v3093;
                            uint v3099 = asuint(v226.y) + 0xffffffffu;
                            uint v3102 = select((int)v3096 < (int)0u, v3096, 0u);
                            uint v3104 = select((int)v3096 > (int)0u, v3096, 0u);
                            uint v3106 = select((int)v3104 < (int)v3094, v3104, v3094);
                            uint v3108 = select((int)v3102 > (int)v3106, v3102, v3106);
                            uint v3110 = select((int)v3097 < (int)0u, v3097, 0u);
                            uint v3112 = select((int)v3097 > (int)0u, v3097, 0u);
                            uint v3114 = select((int)v3112 < (int)v3094, v3112, v3094);
                            uint v3116 = select((int)v3110 > (int)v3114, v3110, v3114);
                            uint v3117 = v3085 + v3095;
                            uint v3121 = select((int)v3117 < (int)0u, v3117, 0u);
                            uint v3123 = select((int)v3117 > (int)0u, v3117, 0u);
                            uint v3125 = select((int)v3123 < (int)v3099, v3123, v3099);
                            uint v3127 = select((int)v3121 > (int)v3125, v3121, v3125);
                            uint v3128 = ((asuint(v226.x) * asuint(v226.x)) * asuint(v226.y)) * v2975;
                            uint v3133 = min((((asuint(v226.y) * v3116) + v3127) + ((asuint(v226.y) * v3108) * asuint(v226.x))) + v3128, 0x7ffffffu);
                            float4 v3134 = t14[v3133];
                            float4 v3137 = t15[v3133];
                            uint v3139 = asuint(v3134.x) >> 29u;
                            uint v3140 = v3139 & 1u;
                            float v3146 = select(0.0 < v3137.x, 1.0, 0.0);
                            float v3150 = select(and(0u == v3140, 1.0 > v3137.x), 1.0, 0.0);
                            [branch] if (or(1u == v3140, 0xffffffffu == asuint(v3134.x))) { // 3091
                                p3347 = v3150; p3348 = 0.0; p3349 = 0.0;
                            } else {
                                float p3327;
                                uint v3153 = v2975 << 4u;
                                float4 v3169 = t2.Load<float4>(min(1428u + v3153, v224) + v223);
                                float v3177 = t2.Load<float>(min(1520u + v3153, v224) + v223);
                                float2 v3181 = t2.Load<float2>(1748u + v222);
                                float v3187 = 3.4641016 * v3169.w;
                                float v3188 = mad(v3169.w, mad((0.5 + ((float)v3116)) * v253, 2.0, -1.0), v3169.y) - v1729;
                                float v3190 = mad(v3169.w, mad((0.5 + ((float)v3108)) * v253, 2.0, -1.0), v3169.x) - v1728;
                                float v3193 = select(v3187 == 0.0, 0.0, v3187 * v253);
                                float v3195 = mad(v3177, mad((0.5 + ((float)v3127)) * v252, 2.0, -1.0), v3169.z) - v1730;
                                float v3197 = mad(v3195, v3195, mad(v3190, v3190, v3188 * v3188));
                                float v3198 = rsqrt(v3197);
                                float v3199 = -v3198;
                                bool v3201 = v3188 == 0.0;
                                float v3202 = select(v3201, 0.0, v3188 * v3199);
                                bool v3205 = v3190 == 0.0;
                                float v3206 = select(v3205, 0.0, v3190 * v3199);
                                float v3210 = select(v3195 == 0.0, 0.0, v3195 * v3198);
                                float v3213 = abs(v3206);
                                float v3214 = abs(v3202);
                                float v3223 = min(v3213, v3214) * (1.0 / ((5.421011e-20f) + max(v3213, v3214)));
                                float v3230 = mad(mad(mad(mad(mad(v3223, -0.025139097, 0.041903883), v3223, 0.08817707), v3223, -0.24733374), v3223, 0.0061572017), v3223, 0.63622653);
                                float v3231 = sqrt(1.0 - abs(v3210));
                                bool v3242 = (-0.0) < v3210;
                                float v3243 = select(v3213 < v3214, mad(-v3230, v3223, 0.99999595), mad(v3230, v3223, 4.0675855e-06f));
                                float v3244 = -v3243;
                                float v3245 = mad(v3231, v3244, v3231);
                                float4 v3271 = t17.GatherRed(s1, float2(v3181.x * mad(4.0, asfloat(select(v3242, asuint(mad(v3244, v3231, 1.0)), asuint(v3245)) ^ (0x80000000u & asuint(v3206))), 4.0 + ((float)(1u | (10u * (127u & asuint(v3134.x)))))), v3181.y * mad(4.0, asfloat(select(v3242, asuint(1.0 - v3245), asuint(v3243 * v3231)) ^ (0x80000000u & asuint(v3202))), 4.0 + ((float)(1u | (10u * ((asuint(v3134.x) >> 7u) & 1023u)))))));
                                float v3277 = min(abs(v3271.w), v3193);
                                float v3283 = min(abs(v3271.x), v3193);
                                float v3284 = frac(mad(asfloat(select(v3242, asuint(mad(v3244, v3231, 1.0)), asuint(v3245)) ^ (0x80000000u & asuint(v3206))), 4.0, 3.5));
                                float v3286 = select(v3284 >= 1.0, 0.99999994, v3284);
                                float v3290 = mad(min(abs(v3271.z), v3193) - v3277, v3286, v3277);
                                float v3295 = frac(mad(asfloat(select(v3242, asuint(1.0 - v3245), asuint(v3243 * v3231)) ^ (0x80000000u & asuint(v3202))), 4.0, 3.5));
                                uint v3307 = select(0u == (4u & v3139), (asuint(v3134.x) >> 17u) & 4095u, 8189u);
                                float v3308 = select(mad(mad(min(abs(v3271.y), v3193) - v3283, v3286, v3283) - v3290, select(v3295 >= 1.0, 0.99999994, v3295), v3290) >= sqrt(v3197), 1.0, 0.0) * max(0.0, mad(v3210, p586, mad(select(v3205, 0.0, v3198 * v3190), p587, select(v3201, 0.0, v3198 * v3188) * p588)));
                                bool v3309 = 8191u == v593;
                                [branch] if (v3309) { // 3152
                                    p3327 = select(select(and(8189u != v3307, 0u != v3307), false, v787), v3308 * (1.0 - v601), v3308 * v601);
                                } else {
                                    p3327 = asfloat(v3307);
                                }
                                bool v3329 = select(v3309, false, v787);
                                float v3337 = select(and(8190u == v593, v3329), v3308, select(v3329, v3308 * asfloat(select(v3329, select(asuint(p3327) == v593, 0x3f800000u, 0u), asuint(p3327))), asfloat(select(v3329, select(asuint(p3327) == v593, 0x3f800000u, 0u), asuint(p3327)))));
                                float v3343 = select(0.2 > v3337, (24.999998 * (v3337 * v3337)) * v3337, v3337);
                                p3347 = v3343 * v3150; p3348 = v3343; p3349 = v3146;
                            }
                            [branch] if (0.01 > p3348) { // 3346
                                uint p3368, p3369;
                                float p3370, p3371, p3372, p3373, p3624, p3625, p3626, p3627;
                                uint v3353 = v2975 << 4u;
                                bool v3354 = 8191u == v593;
                                float v3356 = 1.0 - v601;
                                uint v3359 = min(1428u + v3353, v224) + v223;
                                uint v3362 = min(v3353 + 1520u, v224) + v223;
                                uint v3363 = 1748u + v222;
                                bool v3366 = and(!v3354, 8190u == v593);
                                p3368 = 0u; p3369 = 0u; p3370 = v3146; p3371 = p3347; p3372 = p3348; p3373 = p3349;
                                [loop] while (true) { // 3367
                                    uint v3374 = p3369 >> 2u;
                                    uint v3376 = (p3369 >> 1u) & 1u;
                                    uint v3377 = p3369 & 1u;
                                    [branch] if (or(or(v3377 != v3085, v3376 != v3087), v3374 != v3086)) { // 3367
                                        uint v3385 = v3374 + v3092;
                                        uint v3386 = v3376 + v3093;
                                        uint v3388 = select((int)v3385 < (int)0u, v3385, 0u);
                                        uint v3390 = select((int)v3385 > (int)0u, v3385, 0u);
                                        uint v3392 = select((int)v3390 < (int)v3094, v3390, v3094);
                                        uint v3394 = select((int)v3388 > (int)v3392, v3388, v3392);
                                        uint v3396 = select((int)v3386 < (int)0u, v3386, 0u);
                                        uint v3398 = select((int)v3386 > (int)0u, v3386, 0u);
                                        uint v3400 = select((int)v3398 < (int)v3094, v3398, v3094);
                                        uint v3402 = select((int)v3396 > (int)v3400, v3396, v3400);
                                        uint v3403 = v3377 + v3095;
                                        uint v3407 = select((int)v3403 < (int)0u, v3403, 0u);
                                        uint v3409 = select((int)v3403 > (int)0u, v3403, 0u);
                                        uint v3411 = select((int)v3409 < (int)v3099, v3409, v3099);
                                        uint v3413 = select((int)v3407 > (int)v3411, v3407, v3411);
                                        uint v3418 = min((((asuint(v226.y) * v3402) + v3413) + ((asuint(v226.y) * v3394) * asuint(v226.x))) + v3128, 0x7ffffffu);
                                        float4 v3419 = t14[v3418];
                                        float4 v3422 = t15[v3418];
                                        uint v3424 = asuint(v3419.x) >> 29u;
                                        uint v3425 = v3424 & 1u;
                                        float v3433 = select(0.0 < v3422.x, 1.0, 0.0);
                                        float v3437 = select(and(0u == v3425, 1.0 > v3422.x), 1.0, 0.0);
                                        [branch] if (or(1u == v3425, 0xffffffffu == asuint(v3419.x))) { // 3384
                                            p3624 = v3433; p3625 = v3437; p3626 = 0.0; p3627 = 0.0;
                                        } else {
                                            float p3606;
                                            float4 v3452 = t2.Load<float4>(v3359);
                                            float v3457 = t2.Load<float>(v3362);
                                            float2 v3460 = t2.Load<float2>(v3363);
                                            float v3467 = 3.4641016 * v3452.w;
                                            float v3468 = mad(v3452.w, mad((0.5 + ((float)v3402)) * v253, 2.0, -1.0), v3452.y) - v1729;
                                            float v3469 = mad(v3452.w, mad((0.5 + ((float)v3394)) * v253, 2.0, -1.0), v3452.x) - v1728;
                                            float v3470 = mad(v3457, mad((0.5 + ((float)v3413)) * v252, 2.0, -1.0), v3452.z) - v1730;
                                            float v3473 = select(v3467 == 0.0, 0.0, v3467 * v253);
                                            float v3476 = mad(v3470, v3470, mad(v3469, v3469, v3468 * v3468));
                                            float v3477 = rsqrt(v3476);
                                            float v3478 = -v3477;
                                            bool v3480 = v3468 == 0.0;
                                            float v3481 = select(v3480, 0.0, v3468 * v3478);
                                            bool v3484 = v3469 == 0.0;
                                            float v3485 = select(v3484, 0.0, v3469 * v3478);
                                            float v3489 = select(v3470 == 0.0, 0.0, v3470 * v3477);
                                            float v3492 = abs(v3485);
                                            float v3493 = abs(v3481);
                                            float v3499 = min(v3492, v3493) * (1.0 / ((5.421011e-20f) + max(v3492, v3493)));
                                            float v3509 = mad(mad(mad(mad(mad(v3499, -0.025139097, 0.041903883), v3499, 0.08817707), v3499, -0.24733374), v3499, 0.0061572017), v3499, 0.63622653);
                                            float v3510 = sqrt(1.0 - abs(v3489));
                                            bool v3521 = (-0.0) < v3489;
                                            float v3522 = select(v3492 < v3493, mad(-v3509, v3499, 0.99999595), mad(v3509, v3499, 4.0675855e-06f));
                                            float v3523 = -v3522;
                                            float v3524 = mad(v3510, v3523, v3510);
                                            float4 v3550 = t17.GatherRed(s1, float2(v3460.x * mad(4.0, asfloat(select(v3521, asuint(mad(v3523, v3510, 1.0)), asuint(v3524)) ^ (0x80000000u & asuint(v3485))), 4.0 + ((float)(1u | (10u * (127u & asuint(v3419.x)))))), v3460.y * mad(4.0, asfloat(select(v3521, asuint(1.0 - v3524), asuint(v3522 * v3510)) ^ (0x80000000u & asuint(v3481))), 4.0 + ((float)(1u | (10u * ((asuint(v3419.x) >> 7u) & 1023u)))))));
                                            float v3556 = min(abs(v3550.w), v3473);
                                            float v3562 = min(abs(v3550.x), v3473);
                                            float v3563 = frac(mad(asfloat(select(v3521, asuint(mad(v3523, v3510, 1.0)), asuint(v3524)) ^ (0x80000000u & asuint(v3485))), 4.0, 3.5));
                                            float v3565 = select(v3563 >= 1.0, 0.99999994, v3563);
                                            float v3569 = mad(min(abs(v3550.z), v3473) - v3556, v3565, v3556);
                                            float v3574 = frac(mad(asfloat(select(v3521, asuint(1.0 - v3524), asuint(v3522 * v3510)) ^ (0x80000000u & asuint(v3481))), 4.0, 3.5));
                                            uint v3587 = select(0u == (4u & v3424), (asuint(v3419.x) >> 17u) & 4095u, 8189u);
                                            float v3588 = select(mad(mad(min(abs(v3550.y), v3473) - v3562, v3565, v3562) - v3569, select(v3574 >= 1.0, 0.99999994, v3574), v3569) >= sqrt(v3476), 1.0, 0.0) * max(0.0, mad(v3489, p586, mad(select(v3484, 0.0, v3477 * v3469), p587, select(v3480, 0.0, v3477 * v3468) * p588)));
                                            [branch] if (v3354) { // 3439
                                                p3606 = select(select(and(8189u != v3587, 0u != v3587), false, v787), v3588 * v3356, v3588 * v601);
                                            } else {
                                                p3606 = asfloat(v3587);
                                            }
                                            float v3613 = select(v3366, v3588, select(v3354, asfloat(select(v3354, asuint(p3606), select(asuint(p3606) == v593, 0x3f800000u, 0u))), v3588 * asfloat(select(v3354, asuint(p3606), select(asuint(p3606) == v593, 0x3f800000u, 0u)))));
                                            float v3619 = select(0.2 > v3613, (24.999998 * (v3613 * v3613)) * v3613, v3613);
                                            p3624 = v3433; p3625 = v3619 * v3437; p3626 = v3619; p3627 = v3433;
                                        }
                                    } else {
                                        p3624 = p3370; p3625 = p3371; p3626 = p3372; p3627 = p3373;
                                    }
                                    uint v3628 = p3369 + 1u;
                                    [branch] if (or(v3628 > 7u, 0.01 <= p3626)) { // 3623
                                        break;
                                    } else {
                                        uint v3635 = p3368 + 1u;
                                        [branch] if (v3635 < 4096u) { // 3634
                                            p3368 = v3635; p3369 = v3628; p3370 = p3624; p3371 = p3625; p3372 = p3626; p3373 = p3627;
                                        } else {
                                            return;
                                        }
                                    }
                                }
                                p3639 = p3624; p3640 = p3625; p3641 = p3626; p3642 = p3627;
                            } else {
                                p3639 = v3146; p3640 = p3347; p3641 = p3348; p3642 = p3349;
                            }
                            float v3645 = select(0.01 < p3640, 1.0, 0.0);
                            p3652 = v3645; p3653 = p3639; p3654 = select(0.01 < p3641, 1.0, 0.0); p3655 = v3645 * p3642;
                        } else {
                            p3652 = 0.0; p3653 = 0.0; p3654 = 0.0; p3655 = 0.0;
                        }
                        bool v3659 = 0.0 == p3652;
                        [branch] if ((p694 & 4u) == 0u) { // 3651
                            p5749 = 0.0; p5750 = 0.0; p5751 = 0.0; p5754 = 0.0; p5755 = 0.0; p5756 = 1.0; p5757 = 0.0; p5758 = 1.0; p5759 = 1.0; p5760 = 0.0;
                        } else {
                            float p5646, p5647, p5648, p5649;
                            float4 v3676 = t41.SampleLevel(s1, float2(min(max(mad(v710, p586, mad(v705, p587, -(v465 * p588))), 0.0001), 1.0), 0.5), 0.0);
                            float v3681 = v3676.z * v2969;
                            float v3682 = v3676.z * v2937;
                            float v3683 = v3676.z * v2974;
                            float v3684 = 0.04 * (v3676.y - v3676.x);
                            [branch] if (0u != p767) { // 3675
                                float v3689 = t2.Load<float>(2012u + v222);
                                [branch] if (v3689 < p768) { // 3687
                                    uint p3712, p3713, p4852, p4853;
                                    float p3714, p3715, p3716, p4715, p4716, p4717, p4838, p4839, p4840, p4854, p4855, p4856, p5575, p5576, p5577, p5578;
                                    float v3698 = mad(0.25, v458 - p587, v701);
                                    float v3699 = 0.0 - p586;
                                    float v3700 = mad(0.25, v465 - p588, v702);
                                    float v3701 = mad(0.25, v476 - p586, v698);
                                    p3712 = 0u; p3713 = 0u; p3714 = mad(v1804.w, v3698, v1810.x); p3715 = mad(v1804.w, v3700, v1810.y); p3716 = mad(v1810.w, v3701, v1810.z);
                                    [loop] while (true) { // 3711
                                        [branch] if (or(v1899 <= p3713, and(and(abs(p3716) < 1.0, abs(p3715) < 1.0), abs(p3714) < 1.0))) { // 3711
                                            break;
                                        } else {
                                            uint v5620 = p3713 + 1u;
                                            uint v5621 = v5620 << 4u;
                                            float v5626 = t2.Load<float>(min(v5621 + 1600u, v224) + v223);
                                            float4 v5630 = t2.Load<float4>(min(v5621 + 1668u, v224) + v223);
                                            uint v5641 = p3712 + 1u;
                                            [branch] if (v5641 < 4096u) { // 5619
                                                p3712 = v5641; p3713 = v5620; p3714 = mad(v5626, v3698, v5630.x); p3715 = mad(v5626, v3700, v5630.y); p3716 = mad(v5630.w, v3701, v5630.z);
                                            } else {
                                                return;
                                            }
                                        }
                                    }
                                    uint v3739 = select(0u != p582, 8190u, v593);
                                    uint v3740 = (uint)((float)p3713);
                                    float v3750 = max(0.0, mad(v250, mad(p3714, 0.5, 0.5), -0.5));
                                    float v3751 = max(0.0, mad(v250, mad(p3715, 0.5, 0.5), -0.5));
                                    float v3752 = max(0.0, mad(v248, mad(p3716, 0.5, 0.5), -0.5));
                                    float v3755 = frac(v3750);
                                    float v3757 = select(v3755 >= 1.0, 0.99999994, v3755);
                                    float v3759 = frac(v3751);
                                    float v3761 = select(v3759 >= 1.0, 0.99999994, v3759);
                                    float v3763 = frac(v3752);
                                    float v3765 = select(v3763 >= 1.0, 0.99999994, v3763);
                                    bool v3766 = v1764 < v3757;
                                    bool v3767 = v1765 < v3761;
                                    bool v3768 = v1766 < v3765;
                                    uint v3770 = select(v3766, 1u, 0u);
                                    uint v3772 = select(v3767, 1u, 0u);
                                    uint v3776 = select(v3768, 1u, 0u);
                                    float v3778 = select(v3767, 1.0, 0.0) - v3761;
                                    float v3780 = select(v3768, 1.0, 0.0) - v3765;
                                    float v3782 = -p588;
                                    uint v3787 = 1u ^ v3770;
                                    uint v3789 = select(0.0 > mad(v3780, v3699, mad(v3778, v3782, -((select(v3766, 1.0, 0.0) - v3757) * p587))), v3787, v3770);
                                    bool v3796 = 0.0 > mad(v3780, v3699, mad(v3778, v3782, -((((float)v3789) - v3757) * p587)));
                                    uint v3797 = 1u ^ v3772;
                                    uint v3799 = select(v3796, v3770, v3789);
                                    uint v3800 = select(v3796, v3797, v3772);
                                    bool v3809 = 0.0 > mad(v3780, v3699, mad(((float)v3800) - v3761, v3782, -((((float)v3799) - v3757) * p587)));
                                    uint v3811 = select(v3809, v3770, v3799);
                                    uint v3812 = select(v3809, v3772, v3800);
                                    bool v3814 = select(v3809, select(v3768, false, v787), v3768);
                                    bool v3826 = 0.0 > mad(select(v3814, 1.0, 0.0) - v3765, v3699, mad(((float)v3812) - v3761, v3782, -((((float)v3811) - v3757) * p587)));
                                    uint v3828 = select(v3826, v3787, v3811);
                                    uint v3829 = select(v3826, v3797, v3812);
                                    uint v3830 = select(v3826, v3776, select(v3814, 1u, 0u));
                                    uint v3831 = 1u ^ v3776;
                                    bool v3842 = 0.0 > mad(((float)v3830) - v3765, v3699, mad(((float)v3829) - v3761, v3782, -((((float)v3828) - v3757) * p587)));
                                    uint v3844 = select(v3842, v3787, v3828);
                                    uint v3845 = select(v3842, v3772, v3829);
                                    uint v3846 = select(v3842, v3831, v3830);
                                    bool v3857 = 0.0 > mad(((float)v3846) - v3765, v3699, mad(((float)v3845) - v3761, v3782, -((((float)(int)v3844) - v3757) * p587)));
                                    uint v3859 = select(v3857, v3770, v3844);
                                    uint v3860 = select(v3857, v3797, v3845);
                                    uint v3861 = select(v3857, v3831, v3846);
                                    float v3862 = select(v1899 == v3740, max(max(asfloat(0x7fffffffu & asuint(p3714)), asfloat(0x7fffffffu & asuint(p3715))), asfloat(0x7fffffffu & asuint(p3716))), 0.0);
                                    [branch] if (1.0 > v3862) { // 3734
                                        float p4262, p4263, p4264, p4265, p4699, p4700, p4701, p4702;
                                        uint v3866 = (uint)(int)floor(v3750);
                                        uint v3867 = (uint)(int)floor(v3751);
                                        uint v3869 = asuint(v226.x) + 0xffffffffu;
                                        uint v3870 = (uint)(int)floor(v3752);
                                        uint v3871 = v3859 + v3866;
                                        uint v3872 = v3860 + v3867;
                                        uint v3873 = asuint(v226.y) + 0xffffffffu;
                                        uint v3875 = select((int)v3871 < (int)0u, v3871, 0u);
                                        uint v3877 = select((int)v3871 > (int)0u, v3871, 0u);
                                        uint v3879 = select((int)v3877 < (int)v3869, v3877, v3869);
                                        uint v3881 = select((int)v3875 > (int)v3879, v3875, v3879);
                                        uint v3883 = select((int)v3872 < (int)0u, v3872, 0u);
                                        uint v3885 = select((int)v3872 > (int)0u, v3872, 0u);
                                        uint v3887 = select((int)v3885 < (int)v3869, v3885, v3869);
                                        uint v3889 = select((int)v3883 > (int)v3887, v3883, v3887);
                                        uint v3891 = v3861 + v3870;
                                        uint v3895 = select((int)v3891 < (int)0u, v3891, 0u);
                                        uint v3897 = select((int)v3891 > (int)0u, v3891, 0u);
                                        uint v3899 = select((int)v3897 < (int)v3873, v3897, v3873);
                                        uint v3901 = select((int)v3895 > (int)v3899, v3895, v3899);
                                        uint v3902 = ((asuint(v226.x) * v3740) * asuint(v226.x)) * asuint(v226.y);
                                        float4 v3908 = t11[min((((asuint(v226.y) * v3889) + v3901) + ((asuint(v226.y) * v3881) * asuint(v226.x))) + v3902, 0x7ffffffu)];
                                        uint v3911 = asuint(v3908.x) >> 29u;
                                        uint v3915 = 131071u & asuint(v3908.x);
                                        [branch] if (or(1u == (1u & v3911), 0xffffffffu == asuint(v3908.x))) { // 3865
                                            p4262 = 0.0; p4263 = 0.0; p4264 = 0.0; p4265 = 0.0;
                                        } else {
                                            float p4243;
                                            uint v3918 = v3740 << 4u;
                                            float v3928 = (-1.0233277) * p586;
                                            float4 v3936 = t2.Load<float4>(min(1508u + v3918, v224) + v223);
                                            float v3944 = t2.Load<float>(min(1440u + v3918, v224) + v223);
                                            uint v3946 = v3915 * 56u;
                                            uint v3949 = (v36.x >> 20u) & 12u;
                                            float2 v3951 = t4.Load<float2>((v3946 + 48u) + v3949);
                                            float4 v3958 = t4.Load<float4>((v3946 + 32u) + v3949);
                                            float2 v3970 = t2.Load<float2>(1748u + v222);
                                            float v3976 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                            float v3982 = mad(v3944, mad((0.5 + ((float)v3889)) * v253, 2.0, -1.0), v3936.y);
                                            float v3984 = mad(v3944, mad((0.5 + ((float)v3881)) * v253, 2.0, -1.0), v3936.x);
                                            float v3985 = v3982 - v3700;
                                            float v3986 = mad(v3936.w, mad((0.5 + ((float)v3901)) * v252, 2.0, -1.0), v3936.z);
                                            float v3987 = v3984 - v3698;
                                            float v3988 = v3982 - v702;
                                            float v3989 = v3984 - v701;
                                            float v3991 = v3986 - v3701;
                                            float v3992 = v3986 - v698;
                                            float v3994 = mad(v3991, v3991, mad(v3987, v3987, v3985 * v3985));
                                            float v3995 = rsqrt(v3994);
                                            float v3996 = sqrt(v3994);
                                            float v3997 = -v3995;
                                            float v4000 = select(v3985 == 0.0, 0.0, v3985 * v3997);
                                            float v4004 = select(v3987 == 0.0, 0.0, v3987 * v3997);
                                            float v4008 = select(v3991 == 0.0, 0.0, v3991 * v3995);
                                            float v4009 = abs(v4004);
                                            float v4010 = abs(v4000);
                                            float v4019 = sqrt(1.0 - abs(v4008));
                                            float v4021 = min(v4009, v4010) * (1.0 / ((5.421011e-20f) + max(v4009, v4010)));
                                            float v4026 = mad(mad(mad(mad(mad(v4021, -0.025139097, 0.041903883), v4021, 0.08817707), v4021, -0.24733374), v4021, 0.0061572017), v4021, 0.63622653);
                                            float4 v4028 = t4.Load<float4>(v3946 + v3949);
                                            float4 v4045 = t4.Load<float4>((v3946 + 16u) + v3949);
                                            bool v4054 = (-0.0) < v4008;
                                            float v4055 = select(v4009 < v4010, mad(-v4026, v4021, 0.99999595), mad(v4026, v4021, 4.0675855e-06f));
                                            float v4056 = -v4055;
                                            float v4057 = mad(v4019, v4056, v4019);
                                            float v4073 = (-1.0233277) * p587;
                                            uint v4082 = select(0u == (4u & v3911), (asuint(v3908.x) >> 17u) & 4095u, 8189u);
                                            float v4084 = (-1.0233277) * p588;
                                            float v4086 = frac(mad(asfloat(select(v4054, asuint(mad(v4056, v4019, 1.0)), asuint(v4057)) ^ (0x80000000u & asuint(v4004))), 4.0, 3.5));
                                            float v4088 = select(v4086 >= 1.0, 0.99999994, v4086);
                                            float4 v4089 = t12.GatherRed(s1, float2(v3970.x * mad(4.0, asfloat(select(v4054, asuint(mad(v4056, v4019, 1.0)), asuint(v4057)) ^ (0x80000000u & asuint(v4004))), 4.0 + ((float)(1u | (10u * (127u & asuint(v3908.x)))))), v3970.y * mad(4.0, asfloat(select(v4054, asuint(1.0 - v4057), asuint(v4055 * v4019)) ^ (0x80000000u & asuint(v4000))), 4.0 + ((float)(1u | (10u * (v3915 >> 7u)))))));
                                            float v4119 = ((-0.8580852) * p587) * v3699;
                                            float v4130 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                                            float v4136 = ((-0.8580852) * p588) * v3699;
                                            float v4148 = (0.8580852 * p587) * p588;
                                            float v4160 = 0.7853982 * mad((-0.946176) * p586, v3699, -0.315392);
                                            float v4167 = rsqrt(max(mad(v3992, v3992, mad(v3989, v3989, v3988 * v3988)), 1.1754944e-38f));
                                            float v4192 = select(abs(v4089.x) >= v3996, 1.0, 0.0);
                                            float v4195 = select(abs(v4089.w) >= v3996, 1.0, 0.0);
                                            float v4202 = mad(select(abs(v4089.z) >= v3996, 1.0, 0.0) - v4195, v4088, v4195);
                                            float v4209 = frac(mad(asfloat(select(v4054, asuint(1.0 - v4057), asuint(v4055 * v4019)) ^ (0x80000000u & asuint(v4000))), 4.0, 3.5));
                                            float v4223 = max(0.001, mad(mad(v4088, select(abs(v4089.y) >= v3996, 1.0, 0.0) - v4192, v4192) - v4202, select(v4209 >= 1.0, 0.99999994, v4209), v4202)) * max(0.0, mad(v4167 * v3992, v3699, mad(-p587, v4167 * v3989, v3782 * (v4167 * v3988))));
                                            bool v4225 = 8191u == v3739;
                                            [branch] if (v4225) { // 3917
                                                p4243 = select(select(and(8189u != v4082, 0u != v4082), false, v787), v4223 * (1.0 - v601), v4223 * v601);
                                            } else {
                                                p4243 = asfloat(v4082);
                                            }
                                            bool v4245 = select(v4225, false, v787);
                                            float v4253 = select(and(8190u == v3739, v4245), v4223, select(v4245, v4223 * asfloat(select(v4245, select(asuint(p4243) == v3739, 0x3f800000u, 0u), asuint(p4243))), asfloat(select(v4245, select(asuint(p4243) == v3739, 0x3f800000u, 0u), asuint(p4243)))));
                                            p4262 = exp2(log2(v3976 * max(0.0, mad(f16tof32(asuint(v3951.x)), v4160, mad(f16tof32(asuint(v3958.z)), v4148, mad(f16tof32(asuint(v3958.x)), v4136, mad(f16tof32(asuint(v4045.w) >> 16u), v4130, mad(f16tof32(asuint(v4045.z)), v4119, mad(f16tof32(asuint(v4045.x)), v3928, mad(f16tof32(asuint(v4028.z)), v4084, mad(f16tof32(asuint(v4028.y) >> 16u), v4073, f16tof32(asuint(v4028.x)) * 0.88622755)))))))))) * 0.5);
                                            p4263 = exp2(log2(v3976 * max(0.0, mad(f16tof32(asuint(v3951.x) >> 16u), v4160, mad(f16tof32(asuint(v3958.z) >> 16u), v4148, mad(f16tof32(asuint(v3958.y) >> 16u), v4130, mad(f16tof32(asuint(v3958.x) >> 16u), v4136, mad(f16tof32(asuint(v4045.z) >> 16u), v4119, mad(f16tof32(asuint(v4045.x) >> 16u), v3928, mad(f16tof32(asuint(v4028.w) >> 16u), v4073, mad(f16tof32(asuint(v4028.z) >> 16u), v4084, f16tof32(asuint(v4028.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                            p4264 = exp2(log2(v3976 * max(0.0, mad(f16tof32(asuint(v3951.y)), v4160, mad(f16tof32(asuint(v3958.w) >> 16u), v4130, mad(f16tof32(asuint(v3958.w)), v4148, mad(f16tof32(asuint(v3958.y)), v4136, mad(f16tof32(asuint(v4045.w)), v4119, mad(f16tof32(asuint(v4045.y) >> 16u), v4073, mad(f16tof32(asuint(v4045.y)), v3928, mad(f16tof32(asuint(v4028.w)), v4084, f16tof32(asuint(v4028.y)) * 0.88622755)))))))))) * 0.5);
                                            p4265 = select(0.2 > v4253, (24.999998 * (v4253 * v4253)) * v4253, v4253);
                                        }
                                        [branch] if (0.01 > p4265) { // 4261
                                            uint p4306, p4307;
                                            float p4308, p4309, p4310, p4311, p4684, p4685, p4686, p4687;
                                            uint v4273 = v3740 << 4u;
                                            float v4278 = ((-0.8580852) * p588) * v3699;
                                            float v4279 = (-1.0233277) * p588;
                                            float v4280 = (-1.0233277) * p586;
                                            float v4281 = (-1.0233277) * p587;
                                            float v4282 = (0.8580852 * p587) * p588;
                                            float v4283 = ((-0.8580852) * p587) * v3699;
                                            float v4284 = 0.7853982 * mad((-0.946176) * p586, v3699, -0.315392);
                                            float v4285 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                                            bool v4287 = 8191u == v3739;
                                            float v4289 = 1.0 - v601;
                                            uint v4292 = min(v4273 + 1440u, v224) + v223;
                                            uint v4294 = min(1508u + v4273, v224) + v223;
                                            uint v4296 = (v36.x >> 20u) & 12u;
                                            uint v4297 = 1748u + v222;
                                            uint v4300 = 8u + ((v36.x << 2u) & 12u);
                                            float v4301 = -p587;
                                            bool v4304 = and(!v4287, 8190u == v3739);
                                            p4306 = 0u; p4307 = 0u; p4308 = p4262; p4309 = p4263; p4310 = p4264; p4311 = p4265;
                                            [loop] while (true) { // 4305
                                                uint v4312 = p4307 >> 2u;
                                                uint v4314 = (p4307 >> 1u) & 1u;
                                                uint v4315 = p4307 & 1u;
                                                [branch] if (or(or(v4315 != v3861, v4314 != v3860), v4312 != v3859)) { // 4305
                                                    uint v4323 = v4312 + v3866;
                                                    uint v4324 = v4314 + v3867;
                                                    uint v4326 = select((int)v4323 < (int)0u, v4323, 0u);
                                                    uint v4328 = select((int)v4323 > (int)0u, v4323, 0u);
                                                    uint v4330 = select((int)v4328 < (int)v3869, v4328, v3869);
                                                    uint v4332 = select((int)v4326 > (int)v4330, v4326, v4330);
                                                    uint v4334 = select((int)v4324 < (int)0u, v4324, 0u);
                                                    uint v4336 = select((int)v4324 > (int)0u, v4324, 0u);
                                                    uint v4338 = select((int)v4336 < (int)v3869, v4336, v3869);
                                                    uint v4340 = select((int)v4334 > (int)v4338, v4334, v4338);
                                                    uint v4341 = v4315 + v3870;
                                                    uint v4345 = select((int)v4341 < (int)0u, v4341, 0u);
                                                    uint v4347 = select((int)v4341 > (int)0u, v4341, 0u);
                                                    uint v4349 = select((int)v4347 < (int)v3873, v4347, v3873);
                                                    uint v4351 = select((int)v4345 > (int)v4349, v4345, v4349);
                                                    float4 v4357 = t11[min((((asuint(v226.y) * v4340) + v4351) + ((asuint(v226.y) * v4332) * asuint(v226.x))) + v3902, 0x7ffffffu)];
                                                    uint v4360 = asuint(v4357.x) >> 29u;
                                                    uint v4362 = 131071u & asuint(v4357.x);
                                                    [branch] if (or(1u == (1u & v4360), 0xffffffffu == asuint(v4357.x))) { // 4322
                                                        p4684 = 0.0; p4685 = 0.0; p4686 = 0.0; p4687 = 0.0;
                                                    } else {
                                                        float p4667;
                                                        float v4381 = t2.Load<float>(v4292);
                                                        float4 v4383 = t2.Load<float4>(v4294);
                                                        uint v4390 = v4362 * 56u;
                                                        float4 v4392 = t4.Load<float4>(v4390 + v4296);
                                                        float4 v4403 = t4.Load<float4>((v4390 + 16u) + v4296);
                                                        float2 v4415 = t2.Load<float2>(v4297);
                                                        float v4418 = r128.Load<float>(v4300);
                                                        float4 v4423 = t4.Load<float4>((v4390 + 32u) + v4296);
                                                        float2 v4434 = t4.Load<float2>((v4390 + 48u) + v4296);
                                                        float v4444 = mad(v4381, mad((0.5 + ((float)v4340)) * v253, 2.0, -1.0), v4383.y);
                                                        float v4445 = mad(v4381, mad((0.5 + ((float)v4332)) * v253, 2.0, -1.0), v4383.x);
                                                        float v4446 = mad(v4383.w, mad((0.5 + ((float)v4351)) * v252, 2.0, -1.0), v4383.z);
                                                        float v4452 = v4444 - v3700;
                                                        float v4453 = v4445 - v3698;
                                                        float v4454 = v4446 - v3701;
                                                        float v4464 = v4444 - v702;
                                                        float v4473 = v4445 - v701;
                                                        float v4479 = mad(v4454, v4454, mad(v4453, v4453, v4452 * v4452));
                                                        float v4489 = rsqrt(v4479);
                                                        float v4492 = v4446 - v698;
                                                        float v4502 = sqrt(v4479);
                                                        float v4508 = -v4489;
                                                        float v4511 = select(v4453 == 0.0, 0.0, v4453 * v4508);
                                                        float v4515 = select(v4452 == 0.0, 0.0, v4452 * v4508);
                                                        float v4525 = abs(v4511);
                                                        float v4526 = abs(v4515);
                                                        float v4535 = rsqrt(max(mad(v4492, v4492, mad(v4473, v4473, v4464 * v4464)), 1.1754944e-38f));
                                                        float v4546 = select(v4454 == 0.0, 0.0, v4454 * v4489);
                                                        bool v4557 = (-0.0) < v4546;
                                                        float v4558 = min(v4525, v4526) * (1.0 / ((5.421011e-20f) + max(v4525, v4526)));
                                                        float v4566 = sqrt(1.0 - abs(v4546));
                                                        float v4579 = mad(mad(mad(mad(mad(v4558, -0.025139097, 0.041903883), v4558, 0.08817707), v4558, -0.24733374), v4558, 0.0061572017), v4558, 0.63622653);
                                                        float v4586 = select(v4525 < v4526, mad(-v4579, v4558, 0.99999595), mad(v4579, v4558, 4.0675855e-06f));
                                                        float v4587 = -v4586;
                                                        float v4588 = mad(v4566, v4587, v4566);
                                                        float v4608 = frac(mad(asfloat(select(v4557, asuint(mad(v4587, v4566, 1.0)), asuint(v4588)) ^ (0x80000000u & asuint(v4511))), 4.0, 3.5));
                                                        float v4610 = select(v4608 >= 1.0, 0.99999994, v4608);
                                                        float4 v4612 = t12.GatherRed(s1, float2(v4415.x * mad(4.0, asfloat(select(v4557, asuint(mad(v4587, v4566, 1.0)), asuint(v4588)) ^ (0x80000000u & asuint(v4511))), 4.0 + ((float)(1u | (10u * (127u & asuint(v4357.x)))))), v4415.y * mad(4.0, asfloat(select(v4557, asuint(1.0 - v4588), asuint(v4586 * v4566)) ^ (0x80000000u & asuint(v4515))), 4.0 + ((float)(1u | (10u * (v4362 >> 7u)))))));
                                                        float v4626 = select(abs(v4612.x) >= v4502, 1.0, 0.0);
                                                        float v4635 = select(abs(v4612.w) >= v4502, 1.0, 0.0);
                                                        uint v4638 = select(0u == (4u & v4360), (asuint(v4357.x) >> 17u) & 4095u, 8189u);
                                                        float v4639 = mad(select(abs(v4612.z) >= v4502, 1.0, 0.0) - v4635, v4610, v4635);
                                                        float v4640 = frac(mad(asfloat(select(v4557, asuint(1.0 - v4588), asuint(v4586 * v4566)) ^ (0x80000000u & asuint(v4515))), 4.0, 3.5));
                                                        float v4649 = max(0.001, mad(mad(v4610, select(abs(v4612.y) >= v4502, 1.0, 0.0) - v4626, v4626) - v4639, select(v4640 >= 1.0, 0.99999994, v4640), v4639)) * max(0.0, mad(v4535 * v4492, v3699, mad(v4301, v4535 * v4473, v3782 * (v4535 * v4464))));
                                                        [branch] if (v4287) { // 4366
                                                            p4667 = select(select(and(8189u != v4638, 0u != v4638), false, v787), v4649 * v4289, v4649 * v601);
                                                        } else {
                                                            p4667 = asfloat(v4638);
                                                        }
                                                        float v4674 = select(v4304, v4649, select(v4287, asfloat(select(v4287, asuint(p4667), select(asuint(p4667) == v3739, 0x3f800000u, 0u))), v4649 * asfloat(select(v4287, asuint(p4667), select(asuint(p4667) == v3739, 0x3f800000u, 0u)))));
                                                        p4684 = exp2(log2(v4418 * max(0.0, mad(f16tof32(asuint(v4434.x)), v4284, mad(f16tof32(asuint(v4423.z)), v4282, mad(f16tof32(asuint(v4423.x)), v4278, mad(f16tof32(asuint(v4403.w) >> 16u), v4285, mad(f16tof32(asuint(v4403.z)), v4283, mad(f16tof32(asuint(v4403.x)), v4280, mad(f16tof32(asuint(v4392.z)), v4279, mad(f16tof32(asuint(v4392.y) >> 16u), v4281, f16tof32(asuint(v4392.x)) * 0.88622755)))))))))) * 0.5);
                                                        p4685 = exp2(log2(v4418 * max(0.0, mad(f16tof32(asuint(v4434.x) >> 16u), v4284, mad(f16tof32(asuint(v4423.z) >> 16u), v4282, mad(f16tof32(asuint(v4423.y) >> 16u), v4285, mad(f16tof32(asuint(v4423.x) >> 16u), v4278, mad(f16tof32(asuint(v4403.z) >> 16u), v4283, mad(f16tof32(asuint(v4403.x) >> 16u), v4280, mad(f16tof32(asuint(v4392.w) >> 16u), v4281, mad(f16tof32(asuint(v4392.z) >> 16u), v4279, f16tof32(asuint(v4392.x) >> 16u) * 0.88622755)))))))))) * 0.5);
                                                        p4686 = exp2(log2(v4418 * max(0.0, mad(f16tof32(asuint(v4434.y)), v4284, mad(f16tof32(asuint(v4423.w) >> 16u), v4285, mad(f16tof32(asuint(v4423.w)), v4282, mad(f16tof32(asuint(v4423.y)), v4278, mad(f16tof32(asuint(v4403.w)), v4283, mad(f16tof32(asuint(v4403.y) >> 16u), v4281, mad(f16tof32(asuint(v4403.y)), v4280, mad(f16tof32(asuint(v4392.w)), v4279, f16tof32(asuint(v4392.y)) * 0.88622755)))))))))) * 0.5);
                                                        p4687 = select(0.2 > v4674, (24.999998 * (v4674 * v4674)) * v4674, v4674);
                                                    }
                                                } else {
                                                    p4684 = p4308; p4685 = p4309; p4686 = p4310; p4687 = p4311;
                                                }
                                                uint v4688 = p4307 + 1u;
                                                [branch] if (or(v4688 > 7u, 0.01 <= p4687)) { // 4683
                                                    break;
                                                } else {
                                                    uint v4695 = p4306 + 1u;
                                                    [branch] if (v4695 < 4096u) { // 4694
                                                        p4306 = v4695; p4307 = v4688; p4308 = p4684; p4309 = p4685; p4310 = p4686; p4311 = p4687;
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p4699 = p4684; p4700 = p4685; p4701 = p4686; p4702 = p4687;
                                        } else {
                                            p4699 = p4262; p4700 = p4263; p4701 = p4264; p4702 = p4265;
                                        }
                                        float v4705 = select(0.01 < p4702, 1.0, 0.0);
                                        bool v4707 = v4705 == 0.0;
                                        p4715 = select(v4707, 0.0, v4705 * p4701); p4716 = select(v4707, 0.0, v4705 * p4700); p4717 = select(v4707, 0.0, v4705 * p4699);
                                    } else {
                                        p4715 = 0.0; p4716 = 0.0; p4717 = 0.0;
                                    }
                                    float v4719 = p4717 * p4717;
                                    float v4720 = p4716 * p4716;
                                    float v4721 = p4715 * p4715;
                                    float v4723 = saturate(19.999996 * ((-0.95) + v3862));
                                    [branch] if (or(0u != v3739, or(!(0.0 < v4723), or(v638, v600)))) { // 4714
                                        p4838 = v4719; p4839 = v4720; p4840 = v4721;
                                    } else {
                                        float v4731 = (-1.0233277) * p587;
                                        float v4732 = (-1.0233277) * p588;
                                        float v4733 = (-1.0233277) * p586;
                                        float3 v4735 = t2.Load<float3>(1996u + v222);
                                        float v4742 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                        float v4744 = mad(v4735.z, v701, v4735.x);
                                        float v4745 = mad(v4735.z, v702, v4735.y);
                                        float4 v4746 = t13.SampleLevel(s2, float3(v4744, v4745, 0.0), 0.0);
                                        float4 v4751 = t13.SampleLevel(s2, float3(v4744, v4745, 1.0), 0.0);
                                        float4 v4756 = t13.SampleLevel(s2, float3(v4744, v4745, 2.0), 0.0);
                                        float4 v4761 = t13.SampleLevel(s2, float3(v4744, v4745, 3.0), 0.0);
                                        float4 v4766 = t13.SampleLevel(s2, float3(v4744, v4745, 4.0), 0.0);
                                        float4 v4771 = t13.SampleLevel(s2, float3(v4744, v4745, 5.0), 0.0);
                                        float4 v4776 = t13.SampleLevel(s2, float3(v4744, v4745, 6.0), 0.0);
                                        float v4793 = ((-0.8580852) * p587) * v3699;
                                        float v4799 = ((-0.8580852) * p588) * v3699;
                                        float v4800 = 0.4290426 * mad(p587, p587, -(p588 * p588));
                                        float v4804 = (0.8580852 * p587) * p588;
                                        float v4813 = 0.7853982 * mad((-0.946176) * p586, v3699, -0.315392);
                                        float v4820 = select(p1802 == 0.0, 0.0, p1802);
                                        p4838 = mad(mad(v4820, max(0.0, v4742 * mad(v4776.x, v4813, mad(v4771.x, v4804, mad(v4766.x, v4799, mad(v4761.w, v4800, mad(v4761.x, v4793, mad(v4756.x, v4733, mad(v4751.x, v4732, mad(0.88622755, v4746.x, v4746.w * v4731))))))))), -v4719), v4723, v4719);
                                        p4839 = mad(mad(v4820, max(0.0, v4742 * mad(v4776.y, v4813, mad(v4771.y, v4804, mad(v4766.w, v4800, mad(v4766.y, v4799, mad(v4761.y, v4793, mad(v4756.y, v4733, mad(v4751.w, v4731, mad(v4751.y, v4732, 0.88622755 * v4746.y))))))))), -v4720), v4723, v4720);
                                        p4840 = mad(mad(v4820, max(0.0, v4742 * mad(v4776.z, v4813, mad(v4771.w, v4800, mad(v4771.z, v4804, mad(v4766.z, v4799, mad(v4761.z, v4793, mad(v4756.w, v4731, mad(v4756.z, v4733, mad(v4751.z, v4732, 0.88622755 * v4746.z))))))))), -v4721), v4723, v4721);
                                    }
                                    float v4842 = 0.07599088 * p765;
                                    p4852 = 0u; p4853 = 0u; p4854 = v1804.z + (v1810.w * v3701); p4855 = v1804.y + (v1804.w * v3700); p4856 = v1804.x + (v1804.w * v3698);
                                    [loop] while (true) { // 4851
                                        [branch] if (or(v1899 <= p4853, and(and(abs(p4854) < 1.0, abs(p4855) < 1.0), abs(p4856) < 1.0))) { // 4851
                                            break;
                                        } else {
                                            uint v5596 = p4853 + 1u;
                                            uint v5597 = v5596 << 4u;
                                            float4 v5602 = t2.Load<float4>(min(v5597 + 1588u, v224) + v223);
                                            float v5609 = t2.Load<float>(min(v5597 + 1680u, v224) + v223);
                                            uint v5617 = p4852 + 1u;
                                            [branch] if (v5617 < 4096u) { // 5595
                                                p4852 = v5617; p4853 = v5596; p4854 = mad(v5609, v3701, v5602.z); p4855 = mad(v5602.w, v3700, v5602.y); p4856 = mad(v5602.w, v3698, v5602.x);
                                            } else {
                                                return;
                                            }
                                        }
                                    }
                                    uint v4884 = (uint)((float)p4853);
                                    float v4890 = max(0.0, mad(v250, mad(p4855, 0.5, 0.5), -0.5));
                                    float v4891 = max(0.0, mad(v248, mad(p4854, 0.5, 0.5), -0.5));
                                    float v4892 = max(0.0, mad(v250, mad(p4856, 0.5, 0.5), -0.5));
                                    float v4895 = frac(v4890);
                                    float v4897 = select(v4895 >= 1.0, 0.99999994, v4895);
                                    float v4899 = frac(v4892);
                                    float v4901 = select(v4899 >= 1.0, 0.99999994, v4899);
                                    float v4903 = frac(v4891);
                                    float v4905 = select(v4903 >= 1.0, 0.99999994, v4903);
                                    bool v4906 = v1765 < v4897;
                                    bool v4908 = v1764 < v4901;
                                    bool v4909 = v1766 < v4905;
                                    uint v4911 = select(v4906, 1u, 0u);
                                    uint v4913 = select(v4908, 1u, 0u);
                                    uint v4917 = select(v4909, 1u, 0u);
                                    float v4921 = select(v4909, 1.0, 0.0) - v4905;
                                    float v4922 = v3782 * (select(v4906, 1.0, 0.0) - v4897);
                                    float v4923 = -p587;
                                    uint v4927 = 1u ^ v4913;
                                    uint v4929 = select(0.0 > mad(v4921, v3699, mad(select(v4908, 1.0, 0.0) - v4901, v4923, v4922)), v4927, v4913);
                                    bool v4934 = 0.0 > mad(v4921, v3699, mad(v4923, ((float)v4929) - v4901, v4922));
                                    uint v4935 = 1u ^ v4911;
                                    uint v4937 = select(v4934, v4913, v4929);
                                    uint v4938 = select(v4934, v4935, v4911);
                                    bool v4946 = 0.0 > mad(v4921, v3699, mad(v4923, ((float)v4937) - v4901, v3782 * (((float)v4938) - v4897)));
                                    uint v4948 = select(v4946, v4913, v4937);
                                    uint v4949 = select(v4946, v4911, v4938);
                                    bool v4951 = select(v4946, select(v4909, false, v787), v4909);
                                    bool v4962 = 0.0 > mad(select(v4951, 1.0, 0.0) - v4905, v3699, mad(v4923, ((float)v4948) - v4901, v3782 * (((float)v4949) - v4897)));
                                    uint v4964 = select(v4962, v4935, v4949);
                                    uint v4965 = select(v4962, v4927, v4948);
                                    uint v4966 = select(v4962, v4917, select(v4951, 1u, 0u));
                                    uint v4967 = 1u ^ v4917;
                                    bool v4977 = 0.0 > mad(((float)v4966) - v4905, v3699, mad(v4923, ((float)v4965) - v4901, v3782 * (((float)v4964) - v4897)));
                                    uint v4979 = select(v4977, v4911, v4964);
                                    uint v4980 = select(v4977, v4927, v4965);
                                    uint v4981 = select(v4977, v4967, v4966);
                                    bool v4991 = 0.0 > mad(((float)v4981) - v4905, v3699, mad(v4923, ((float)(int)v4980) - v4901, v3782 * (((float)v4979) - v4897)));
                                    uint v4993 = select(v4991, v4913, v4980);
                                    uint v4994 = select(v4991, v4935, v4979);
                                    uint v4995 = select(v4991, v4967, v4981);
                                    float v4996 = select(v1899 == v4884, max(max(asfloat(0x7fffffffu & asuint(p4856)), asfloat(0x7fffffffu & asuint(p4855))), asfloat(0x7fffffffu & asuint(p4854))), 0.0);
                                    [branch] if (1.0 > v4996) { // 4874
                                        float p5261, p5262, p5263, p5562, p5563, p5564, p5565;
                                        uint v5000 = (uint)(int)floor(v4892);
                                        uint v5001 = (uint)(int)floor(v4890);
                                        uint v5002 = asuint(v226.x) + 0xffffffffu;
                                        uint v5003 = (uint)(int)floor(v4891);
                                        uint v5004 = v4993 + v5000;
                                        uint v5005 = v4994 + v5001;
                                        uint v5007 = asuint(v226.y) + 0xffffffffu;
                                        uint v5010 = select((int)v5004 < (int)0u, v5004, 0u);
                                        uint v5012 = select((int)v5004 > (int)0u, v5004, 0u);
                                        uint v5014 = select((int)v5012 < (int)v5002, v5012, v5002);
                                        uint v5016 = select((int)v5010 > (int)v5014, v5010, v5014);
                                        uint v5018 = select((int)v5005 < (int)0u, v5005, 0u);
                                        uint v5020 = select((int)v5005 > (int)0u, v5005, 0u);
                                        uint v5022 = select((int)v5020 < (int)v5002, v5020, v5002);
                                        uint v5024 = select((int)v5018 > (int)v5022, v5018, v5022);
                                        uint v5025 = v4995 + v5003;
                                        uint v5029 = select((int)v5025 < (int)0u, v5025, 0u);
                                        uint v5031 = select((int)v5025 > (int)0u, v5025, 0u);
                                        uint v5033 = select((int)v5031 < (int)v5007, v5031, v5007);
                                        uint v5035 = select((int)v5029 > (int)v5033, v5029, v5033);
                                        uint v5036 = ((asuint(v226.x) * asuint(v226.x)) * asuint(v226.y)) * v4884;
                                        uint v5041 = min((((asuint(v226.y) * v5024) + v5035) + ((asuint(v226.y) * v5016) * asuint(v226.x))) + v5036, 0x7ffffffu);
                                        float4 v5042 = t14[v5041];
                                        float4 v5045 = t15[v5041];
                                        uint v5047 = asuint(v5042.x) >> 29u;
                                        uint v5048 = v5047 & 1u;
                                        float v5054 = select(0.0 < v5045.x, 1.0, 0.0);
                                        float v5058 = select(and(0u == v5048, 1.0 > v5045.x), 1.0, 0.0);
                                        [branch] if (or(1u == v5048, 0xffffffffu == asuint(v5042.x))) { // 4999
                                            p5261 = v5058; p5262 = 0.0; p5263 = 0.0;
                                        } else {
                                            float p5241;
                                            uint v5061 = v4884 << 4u;
                                            float4 v5077 = t2.Load<float4>(min(1428u + v5061, v224) + v223);
                                            float v5085 = t2.Load<float>(min(1520u + v5061, v224) + v223);
                                            float2 v5089 = t2.Load<float2>(1748u + v222);
                                            float v5092 = mad(v5077.w, mad((0.5 + ((float)v5024)) * v253, 2.0, -1.0), v5077.y);
                                            float v5094 = mad(v5077.w, mad((0.5 + ((float)v5016)) * v253, 2.0, -1.0), v5077.x);
                                            float v5095 = v5092 - v3700;
                                            float v5096 = mad(v5085, mad((0.5 + ((float)v5035)) * v252, 2.0, -1.0), v5077.z);
                                            float v5097 = v5094 - v3698;
                                            float v5098 = v5092 - v702;
                                            float v5099 = v5094 - v701;
                                            float v5101 = v5096 - v3701;
                                            float v5102 = v5096 - v698;
                                            float v5104 = mad(v5101, v5101, mad(v5097, v5097, v5095 * v5095));
                                            float v5105 = rsqrt(v5104);
                                            float v5106 = sqrt(v5104);
                                            float v5107 = -v5105;
                                            float v5110 = select(v5095 == 0.0, 0.0, v5095 * v5107);
                                            float v5114 = select(v5097 == 0.0, 0.0, v5097 * v5107);
                                            float v5118 = select(v5101 == 0.0, 0.0, v5101 * v5105);
                                            float v5119 = abs(v5114);
                                            float v5120 = abs(v5110);
                                            float v5128 = min(v5119, v5120) * (1.0 / ((5.421011e-20f) + max(v5119, v5120)));
                                            float v5135 = mad(mad(mad(mad(mad(v5128, -0.025139097, 0.041903883), v5128, 0.08817707), v5128, -0.24733374), v5128, 0.0061572017), v5128, 0.63622653);
                                            float v5136 = sqrt(1.0 - abs(v5118));
                                            bool v5147 = (-0.0) < v5118;
                                            float v5148 = select(v5119 < v5120, mad(-v5135, v5128, 0.99999595), mad(v5135, v5128, 4.0675855e-06f));
                                            float v5149 = -v5148;
                                            float v5150 = mad(v5136, v5149, v5136);
                                            uint v5171 = select(0u == (4u & v5047), (asuint(v5042.x) >> 17u) & 4095u, 8189u);
                                            float4 v5180 = t17.GatherRed(s1, float2(v5089.x * mad(4.0, asfloat(select(v5147, asuint(mad(v5149, v5136, 1.0)), asuint(v5150)) ^ (0x80000000u & asuint(v5114))), 4.0 + ((float)(1u | (10u * (127u & asuint(v5042.x)))))), v5089.y * mad(4.0, asfloat(select(v5147, asuint(1.0 - v5150), asuint(v5148 * v5136)) ^ (0x80000000u & asuint(v5110))), 4.0 + ((float)(1u | (10u * ((asuint(v5042.x) >> 7u) & 1023u)))))));
                                            float v5188 = rsqrt(max(mad(v5102, v5102, mad(v5099, v5099, v5098 * v5098)), 1.1754944e-38f));
                                            float v5202 = frac(mad(asfloat(select(v5147, asuint(mad(v5149, v5136, 1.0)), asuint(v5150)) ^ (0x80000000u & asuint(v5114))), 4.0, 3.5));
                                            float v5204 = select(v5202 >= 1.0, 0.99999994, v5202);
                                            float v5206 = select(abs(v5180.x) >= v5106, 1.0, 0.0);
                                            float v5209 = select(abs(v5180.w) >= v5106, 1.0, 0.0);
                                            float v5212 = mad(select(abs(v5180.z) >= v5106, 1.0, 0.0) - v5209, v5204, v5209);
                                            float v5214 = frac(mad(asfloat(select(v5147, asuint(1.0 - v5150), asuint(v5148 * v5136)) ^ (0x80000000u & asuint(v5110))), 4.0, 3.5));
                                            float v5222 = max(0.001, mad(mad(v5204, select(abs(v5180.y) >= v5106, 1.0, 0.0) - v5206, v5206) - v5212, select(v5214 >= 1.0, 0.99999994, v5214), v5212)) * max(0.0, mad(v5188 * v5102, v3699, mad(v4923, v5188 * v5099, v3782 * (v5188 * v5098))));
                                            bool v5223 = 8191u == v3739;
                                            [branch] if (v5223) { // 5060
                                                p5241 = select(select(and(8189u != v5171, 0u != v5171), false, v787), v5222 * (1.0 - v601), v5222 * v601);
                                            } else {
                                                p5241 = asfloat(v5171);
                                            }
                                            bool v5243 = select(v5223, false, v787);
                                            float v5251 = select(and(8190u == v3739, v5243), v5222, select(v5243, v5222 * asfloat(select(v5243, select(asuint(p5241) == v3739, 0x3f800000u, 0u), asuint(p5241))), asfloat(select(v5243, select(asuint(p5241) == v3739, 0x3f800000u, 0u), asuint(p5241)))));
                                            float v5257 = select(0.2 > v5251, (24.999998 * (v5251 * v5251)) * v5251, v5251);
                                            p5261 = v5257 * v5058; p5262 = v5257; p5263 = v5054;
                                        }
                                        [branch] if (0.01 > p5262) { // 5260
                                            uint p5282, p5283;
                                            float p5284, p5285, p5286, p5287, p5547, p5548, p5549, p5550;
                                            uint v5267 = v4884 << 4u;
                                            bool v5268 = 8191u == v3739;
                                            float v5270 = 1.0 - v601;
                                            uint v5273 = min(1428u + v5267, v224) + v223;
                                            uint v5276 = min(v5267 + 1520u, v224) + v223;
                                            uint v5277 = 1748u + v222;
                                            bool v5280 = and(!v5268, 8190u == v3739);
                                            p5282 = 0u; p5283 = 0u; p5284 = v5054; p5285 = p5261; p5286 = p5262; p5287 = p5263;
                                            [loop] while (true) { // 5281
                                                uint v5288 = p5283 >> 2u;
                                                uint v5290 = (p5283 >> 1u) & 1u;
                                                uint v5291 = p5283 & 1u;
                                                [branch] if (or(or(v5291 != v4995, v5290 != v4994), v5288 != v4993)) { // 5281
                                                    uint v5299 = v5288 + v5000;
                                                    uint v5300 = v5290 + v5001;
                                                    uint v5302 = select((int)v5299 < (int)0u, v5299, 0u);
                                                    uint v5304 = select((int)v5299 > (int)0u, v5299, 0u);
                                                    uint v5306 = select((int)v5304 < (int)v5002, v5304, v5002);
                                                    uint v5308 = select((int)v5302 > (int)v5306, v5302, v5306);
                                                    uint v5310 = select((int)v5300 < (int)0u, v5300, 0u);
                                                    uint v5312 = select((int)v5300 > (int)0u, v5300, 0u);
                                                    uint v5314 = select((int)v5312 < (int)v5002, v5312, v5002);
                                                    uint v5316 = select((int)v5310 > (int)v5314, v5310, v5314);
                                                    uint v5317 = v5291 + v5003;
                                                    uint v5321 = select((int)v5317 < (int)0u, v5317, 0u);
                                                    uint v5323 = select((int)v5317 > (int)0u, v5317, 0u);
                                                    uint v5325 = select((int)v5323 < (int)v5007, v5323, v5007);
                                                    uint v5327 = select((int)v5321 > (int)v5325, v5321, v5325);
                                                    uint v5332 = min((((asuint(v226.y) * v5316) + v5327) + ((asuint(v226.y) * v5308) * asuint(v226.x))) + v5036, 0x7ffffffu);
                                                    float4 v5333 = t14[v5332];
                                                    float4 v5336 = t15[v5332];
                                                    uint v5338 = asuint(v5333.x) >> 29u;
                                                    uint v5339 = v5338 & 1u;
                                                    float v5347 = select(0.0 < v5336.x, 1.0, 0.0);
                                                    float v5351 = select(and(0u == v5339, 1.0 > v5336.x), 1.0, 0.0);
                                                    [branch] if (or(1u == v5339, 0xffffffffu == asuint(v5333.x))) { // 5298
                                                        p5547 = v5347; p5548 = v5351; p5549 = 0.0; p5550 = 0.0;
                                                    } else {
                                                        float p5529;
                                                        float4 v5366 = t2.Load<float4>(v5273);
                                                        float v5371 = t2.Load<float>(v5276);
                                                        float2 v5374 = t2.Load<float2>(v5277);
                                                        float v5378 = mad(v5366.w, mad((0.5 + ((float)v5316)) * v253, 2.0, -1.0), v5366.y);
                                                        float v5379 = mad(v5366.w, mad((0.5 + ((float)v5308)) * v253, 2.0, -1.0), v5366.x);
                                                        float v5380 = mad(v5371, mad((0.5 + ((float)v5327)) * v252, 2.0, -1.0), v5366.z);
                                                        float v5381 = v5378 - v3700;
                                                        float v5382 = v5379 - v3698;
                                                        float v5383 = v5380 - v3701;
                                                        float v5384 = v5378 - v702;
                                                        float v5385 = v5379 - v701;
                                                        float v5387 = v5380 - v698;
                                                        float v5389 = mad(v5383, v5383, mad(v5382, v5382, v5381 * v5381));
                                                        float v5390 = rsqrt(v5389);
                                                        float v5391 = sqrt(v5389);
                                                        float v5392 = -v5390;
                                                        float v5395 = select(v5381 == 0.0, 0.0, v5381 * v5392);
                                                        float v5399 = select(v5382 == 0.0, 0.0, v5382 * v5392);
                                                        float v5403 = select(v5383 == 0.0, 0.0, v5383 * v5390);
                                                        float v5404 = abs(v5399);
                                                        float v5405 = abs(v5395);
                                                        float v5410 = min(v5404, v5405) * (1.0 / ((5.421011e-20f) + max(v5404, v5405)));
                                                        float v5420 = mad(mad(mad(mad(mad(v5410, -0.025139097, 0.041903883), v5410, 0.08817707), v5410, -0.24733374), v5410, 0.0061572017), v5410, 0.63622653);
                                                        float v5421 = sqrt(1.0 - abs(v5403));
                                                        bool v5432 = (-0.0) < v5403;
                                                        float v5433 = select(v5404 < v5405, mad(-v5420, v5410, 0.99999595), mad(v5420, v5410, 4.0675855e-06f));
                                                        float v5434 = -v5433;
                                                        float v5435 = mad(v5421, v5434, v5421);
                                                        float4 v5462 = t17.GatherRed(s1, float2(v5374.x * mad(4.0, asfloat(select(v5432, asuint(mad(v5434, v5421, 1.0)), asuint(v5435)) ^ (0x80000000u & asuint(v5399))), 4.0 + ((float)(1u | (10u * (127u & asuint(v5333.x)))))), v5374.y * mad(4.0, asfloat(select(v5432, asuint(1.0 - v5435), asuint(v5433 * v5421)) ^ (0x80000000u & asuint(v5395))), 4.0 + ((float)(1u | (10u * ((asuint(v5333.x) >> 7u) & 1023u)))))));
                                                        float v5470 = rsqrt(max(mad(v5387, v5387, mad(v5385, v5385, v5384 * v5384)), 1.1754944e-38f));
                                                        float v5488 = frac(mad(asfloat(select(v5432, asuint(mad(v5434, v5421, 1.0)), asuint(v5435)) ^ (0x80000000u & asuint(v5399))), 4.0, 3.5));
                                                        float v5490 = select(v5488 >= 1.0, 0.99999994, v5488);
                                                        float v5493 = select(abs(v5462.x) >= v5391, 1.0, 0.0);
                                                        float v5496 = select(abs(v5462.w) >= v5391, 1.0, 0.0);
                                                        uint v5499 = select(0u == (4u & v5338), (asuint(v5333.x) >> 17u) & 4095u, 8189u);
                                                        float v5501 = mad(select(abs(v5462.z) >= v5391, 1.0, 0.0) - v5496, v5490, v5496);
                                                        float v5503 = frac(mad(asfloat(select(v5432, asuint(1.0 - v5435), asuint(v5433 * v5421)) ^ (0x80000000u & asuint(v5395))), 4.0, 3.5));
                                                        float v5511 = max(0.001, mad(mad(v5490, select(abs(v5462.y) >= v5391, 1.0, 0.0) - v5493, v5493) - v5501, select(v5503 >= 1.0, 0.99999994, v5503), v5501)) * max(0.0, mad(v5470 * v5387, v3699, mad(v4923, v5470 * v5385, v3782 * (v5470 * v5384))));
                                                        [branch] if (v5268) { // 5353
                                                            p5529 = select(select(and(8189u != v5499, 0u != v5499), false, v787), v5511 * v5270, v5511 * v601);
                                                        } else {
                                                            p5529 = asfloat(v5499);
                                                        }
                                                        float v5536 = select(v5280, v5511, select(v5268, asfloat(select(v5268, asuint(p5529), select(asuint(p5529) == v3739, 0x3f800000u, 0u))), v5511 * asfloat(select(v5268, asuint(p5529), select(asuint(p5529) == v3739, 0x3f800000u, 0u)))));
                                                        float v5542 = select(0.2 > v5536, (24.999998 * (v5536 * v5536)) * v5536, v5536);
                                                        p5547 = v5347; p5548 = v5542 * v5351; p5549 = v5542; p5550 = v5347;
                                                    }
                                                } else {
                                                    p5547 = p5284; p5548 = p5285; p5549 = p5286; p5550 = p5287;
                                                }
                                                uint v5551 = p5283 + 1u;
                                                [branch] if (or(v5551 > 7u, 0.01 <= p5549)) { // 5546
                                                    break;
                                                } else {
                                                    uint v5558 = p5282 + 1u;
                                                    [branch] if (v5558 < 4096u) { // 5557
                                                        p5282 = v5558; p5283 = v5551; p5284 = p5547; p5285 = p5548; p5286 = p5549; p5287 = p5550;
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p5562 = p5547; p5563 = p5548; p5564 = p5549; p5565 = p5550;
                                        } else {
                                            p5562 = v5054; p5563 = p5261; p5564 = p5262; p5565 = p5263;
                                        }
                                        float v5568 = select(0.01 < p5563, 1.0, 0.0);
                                        p5575 = v5568; p5576 = p5562; p5577 = select(0.01 < p5564, 1.0, 0.0); p5578 = v5568 * p5565;
                                    } else {
                                        p5575 = 0.0; p5576 = 0.0; p5577 = 0.0; p5578 = 0.0;
                                    }
                                    bool v5582 = 0.0 == p5575;
                                    p5646 = (v4842 * p4840) + v3683; p5647 = mad(v4842, p4839, v3682); p5648 = mad(v4842, p4838, v3681);
                                    p5649 = select(and(1.0 < v4996, v5582), (p1802 * select(8189u != v3739, 1.0, 0.0)) * saturate(19.999996 * ((-0.95) + v4996)), select(v5582, 0.0, select(0.0 == p5577, p5576, p5578)));
                                } else {
                                    p5646 = v3683; p5647 = v3682; p5648 = v3681; p5649 = 0.0;
                                }
                            } else {
                                p5646 = v3683; p5647 = v3682; p5648 = v3681; p5649 = 0.0;
                            }
                            uint v5651 = v36.x & 12u;
                            float2 v5653 = r129.Load<float2>(1772u + v5651);
                            float v5657 = r129.Load<float>(1744u + v5651);
                            float3 v5660 = r129.Load<float3>(1756u + v5651);
                            float3 v5665 = t2.Load<float3>(1944u + v222);
                            float v5669 = mad(v5660.y, v708, v5653.x);
                            float v5671 = mad(v5660.z, v712, v5653.y);
                            float4 v5675 = t34.SampleLevel(s2, float2(v5669, v5671), 0.0);
                            float4 v5677 = t43.SampleLevel(s2, float2(v5669, v5671), 0.0);
                            float4 v5681 = t2.Load<float4>(1960u + v222);
                            float4 v5687 = t2.Load<float4>(1976u + v222);
                            uint v5692 = 0x7fffffffu & asuint(1.0 / v5665.z);
                            float v5703 = max(0.0, (1.0 - v601) - saturate(mad(v5665.x, sqrt(mad(v698, v698, mad(v701, v701, v702 * v702))), v5665.y)));
                            float v5709 = mad(v5687.x - v5681.y, v5703, v5681.y);
                            float v5710 = mad(v5687.y - v5681.z, v5703, v5681.z);
                            float v5711 = mad(v5681.w - v5681.x, v5703, v5681.x);
                            float v5713 = mad(-v5665.z, v5677.x, mad(-(v5660.x - v5657), v5675.x, v704 - v5657) - v5687.w);
                            float v5721 = saturate(select(v5713 == 0.0, 0.0, asfloat(select(v5692 == 0x7f800000u, v5692, asuint(1.0 / v5665.z))) * v5713));
                            float v5725 = 1.0 - v3684;
                            float v5729 = saturate(v5677.x * v5687.z);
                            float v5735 = mad(mad(1.0 - v5710, v5721, (-1.0) + v5710), v5729, 1.0);
                            float v5736 = mad(mad(1.0 - v5709, v5721, (-1.0) + v5709), v5729, 1.0);
                            float v5737 = mad(mad(1.0 - v5711, v5721, (-1.0) + v5711), v5729, 1.0);
                            p5749 = (v2974 * v3684) * v5735; p5750 = (v2969 * v3684) * v5737; p5751 = (v2937 * v3684) * v5736; p5754 = (p5646 * v5725) * v5735; p5755 = (p5647 * v5725) * v5736;
                            p5756 = v5735; p5757 = (p5648 * v5725) * v5737; p5758 = v5736; p5759 = v5737; p5760 = p5649;
                        }
                        [branch] if ((p694 & 1u) == 0u) { // 5748
                            p9533 = p5754; p9534 = p5755; p9535 = p5757;
                        } else {
                            uint p5832, p5852, p5853, p6744, p6768, p6769, p6770, p6771;
                            float p6458, p6459, p6460, p6461, p6601, p6602, p6603, p6604, p6605, p6606, p6637, p6638, p6639, p6640, p6641, p6642;
                            float p6688, p6689, p6690, p6691, p6692, p6693, p6912, p6913, p6914, p9063, p9064, p9065;
                            float3 v5765 = t2.Load<float3>(1756u + v222);
                            float3 v5770 = t2.Load<float3>(1784u + v222);
                            float v5774 = v701 - v5765.x;
                            float v5776 = v702 - v5765.y;
                            float v5778 = v698 - v5765.z;
                            uint v5791 = (uint)log2(v5770.z * max(max(asfloat(0x7fffffffu & asuint(v5774)), asfloat(0x7fffffffu & asuint(v5776))), asfloat(0x7fffffffu & asuint(v5778))));
                            float v5796 = (0.03125 * v5770.x) * ((float)(1u << (v5791 & 31u)));
                            [branch] if (6u > v5791) { // 5763
                                float v5800 = 1.0 / v5796;
                                float v5814 = t2.Load<float>(1772u + v222);
                                float v5817 = (float)(int)asuint(v5814);
                                p5832 = (((((asuint(v5814) * v5791) + ((uint)(v5817 * mad(select(v5774 == 0.0, 0.0, v5774 * v5800), 0.5, 0.5)))) * asuint(v5814)) + ((uint)(v5817 * mad(select(v5776 == 0.0, 0.0, v5776 * v5800), 0.5, 0.5)))) * asuint(v5814)) + ((uint)(v5817 * mad(select(v5778 == 0.0, 0.0, v5778 * v5800), 0.5, 0.5)));
                            } else {
                                p5832 = 0xffffffffu;
                            }
                            [branch] if (0xffffffffu != p5832) { // 5831
                                float4 v5838 = t10[min(p5832 << 3u, 0x7ffffffu)];
                                p5852 = select(or(1u == (1u & (asuint(v5838.x) >> 7u)), v1704), 1u, 0u); p5853 = select(0u != (0xffffff7fu & asuint(v5838.x)), 1u, 0u);
                            } else {
                                p5852 = 1u; p5853 = 0u;
                            }
                            bool v5854 = 0u != p5852;
                            [branch] if (v5854) { // 5851
                                uint p5876;
                                float p5947, p5948, p5949, p5950, p6429, p6430, p6431, p6432;
                                bool v5858 = 0.0 < p768;
                                [branch] if (v5858) { // 5856
                                    float3 v5864 = r131.Load<float3>(272u + ((v36.x >> 4u) & 12u));
                                    p5876 = select(0.0 < mad(v5864.z, p586, mad(v5864.x, p587, v5864.y * p588)), 0xffffffffu, 0u);
                                } else {
                                    p5876 = 0u;
                                }
                                bool v5877 = 0xffffffffu == p5876;
                                float v5879 = select(v5877, p5760, select(and(1.0 < v3088, v3659), (p1802 * select(v598, 1.0, 0.0)) * saturate(19.999996 * ((-0.95) + v3088)), select(v3659, 0.0, select(0.0 == p3654, p3653, p3655))));
                                uint4 v5880 = b130[33u];
                                uint4 v5885 = b130[34u];
                                uint4 v5890 = b130[35u];
                                float2 v5902 = t2.Load<float2>(580u + v222);
                                float v5918 = asfloat(v5880.w) + mad(asfloat(v5880.z), v698, mad(asfloat(v5880.y), v702, asfloat(v5880.x) * v701));
                                float v5920 = asfloat(v5885.w) + mad(asfloat(v5885.z), v698, mad(asfloat(v5885.y), v702, asfloat(v5885.x) * v701));
                                float v5923 = mad(v5918, 2.0, -1.0);
                                float v5925 = mad(v5920, 2.0, -1.0);
                                [branch] if (or(abs(v5925) > 1.0, abs(v5923) > 1.0)) { // 5875
                                    p5947 = 1.0; p5948 = 0.0; p5949 = 0.0; p5950 = 0.0;
                                } else {
                                    float4 v5935 = t20.SampleLevel(s2, float2(v5918, v5920), 1.0);
                                    p5947 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v5923)), asfloat(0x7fffffffu & asuint(v5925))))); p5948 = v5935.x; p5949 = v5935.y; p5950 = v5935.z;
                                }
                                uint4 v5957 = b130[3u];
                                float v5960 = saturate(exp2((-1.442695) * min(p5950, max(0.0, mad(p5949, asfloat(v5890.w) + mad(asfloat(v5890.z), v698, mad(asfloat(v5890.y), v702, asfloat(v5890.x) * v701)), -p5948)))) + v5902.y);
                                [branch] if (v5957.w == 0u) { // 5946
                                    p6429 = v5879; p6430 = 1.0; p6431 = 1.0; p6432 = 1.0;
                                } else {
                                    uint v5965 = v36.x & 12u;
                                    float v5967 = r129.Load<float>(1804u + v5965);
                                    [branch] if (select((1u & (p694 >> 28u)) == 1u, v787, (asuint(v5967) & 32u) == 0u)) { // 5964
                                        p6429 = v5879; p6430 = 1.0; p6431 = 1.0; p6432 = 1.0;
                                    } else {
                                        uint p6052, p6053, p6142, p6259;
                                        float p6338, p6339, p6384, p6385, p6386, p6399, p6424;
                                        float v5985 = sqrt(mad(v698, v698, mad(v701, v701, v702 * v702)));
                                        uint4 v5989 = b130[23u];
                                        float3 v5994 = r131.Load<float3>(272u + ((v36.x >> 4u) & 12u));
                                        float v6001 = asfloat(v216.w) * saturate(0.25 * v5985);
                                        float v6007 = mad(-v5994.z, v6001, mad(v6001, select(v5877, -p586, p586), v698));
                                        float v6009 = mad(-v5994.y, v6001, mad(v6001, select(v5877, -p588, p588), v702));
                                        float v6011 = mad(-v5994.x, v6001, mad(v6001, select(v5877, -p587, p587), v701));
                                        [branch] if (v5858) { // 5977
                                            float v6018 = r133.Load<float>(12u + ((v36.x >> 8u) & 12u));
                                            float v6027 = r252.Load<float>(((v4.x + 192u) >> 5u) << 2u);
                                            bool v6031 = (asuint(v6027) >> 31u) != 0u;
                                            ByteAddressBuffer h6036 = ResourceDescriptorHeap[select(v6031, 0x9423fu, asuint(v6027) & 0xfffffffu)];
                                            float v6042 = h6036.Load<float>(min((((asuint(v6018) >> 16u) << 5u) | 24u) + select(v6031, asuint(v6027) << 4u, (asuint(v6027) >> 26u) & 12u), 0x7fffffc0u));
                                            p6052 = select((asuint(v6042) & 0x300000u) == 0x200000u, 1u, 0u); p6053 = (asuint(v6042) >> 20u) & 1u;
                                        } else {
                                            p6052 = 0u; p6053 = 0u;
                                        }
                                        float v6056 = 0.5 - (asfloat(v5989.z) * 0.5);
                                        uint4 v6057 = b130[0u];
                                        uint4 v6061 = b130[1u];
                                        uint4 v6065 = b130[2u];
                                        uint4 v6069 = b130[9u];
                                        uint4 v6073 = b130[10u];
                                        uint4 v6077 = b130[11u];
                                        uint4 v6081 = b130[12u];
                                        uint4 v6085 = b130[13u];
                                        uint4 v6089 = b130[14u];
                                        uint4 v6093 = b130[15u];
                                        uint4 v6097 = b130[16u];
                                        float v6114 = mad(asfloat(v6065.x), v6007, mad(asfloat(v6061.x), v6009, asfloat(v6057.x) * v6011));
                                        float v6116 = mad(asfloat(v6065.y), v6007, mad(asfloat(v6061.y), v6009, asfloat(v6057.y) * v6011));
                                        float v6118 = mad(asfloat(v6065.z), v6007, mad(asfloat(v6061.z), v6009, asfloat(v6057.z) * v6011));
                                        float v6121 = mad(asfloat(v6069.x), v6114, asfloat(v6085.x));
                                        float v6124 = mad(asfloat(v6069.y), v6116, asfloat(v6085.y));
                                        float v6130 = max(abs(v6121), abs(v6124));
                                        [branch] if (v6130 < v6056) { // 6051
                                            float v6135 = r129.Load<float>(1324u + v5965);
                                            p6142 = select(asuint(v6135) == 0x3f800000u, 9u, 8u);
                                        } else {
                                            p6142 = 8u;
                                        }
                                        float v6146 = mad(asfloat(v6073.x), v6114, asfloat(v6089.x));
                                        float v6149 = mad(asfloat(v6073.y), v6116, asfloat(v6089.y));
                                        uint4 v6150 = b130[40u];
                                        float v6157 = mad(asfloat(v6077.x), v6114, asfloat(v6093.x));
                                        float v6160 = mad(asfloat(v6077.y), v6116, asfloat(v6093.y));
                                        float v6163 = mad(asfloat(v6081.y), v6116, asfloat(v6097.y));
                                        float v6166 = max(abs(v6146), abs(v6149));
                                        uint v6175 = select(v6166 < v6056, 2u | p6142, p6142);
                                        float v6178 = mad(asfloat(v6081.x), v6114, asfloat(v6097.x));
                                        float v6181 = max(abs(v6157), abs(v6160));
                                        uint v6192 = select(v6181 < v6056, 4u | v6175, v6175);
                                        [branch] if (v6150.w == 0u) { // 6141
                                            p6259 = v6192;
                                        } else {
                                            uint p6253;
                                            uint4 v6194 = b130[37u];
                                            uint4 v6199 = b130[38u];
                                            uint4 v6204 = b130[39u];
                                            float v6232 = asfloat(v6150.w) + mad(asfloat(v6204.w), v6007, mad(asfloat(v6199.w), v6009, asfloat(v6194.w) * v6011));
                                            [branch] if (abs(asfloat(v6150.x) + mad(asfloat(v6204.x), v6007, mad(asfloat(v6199.x), v6009, asfloat(v6194.x) * v6011))) < v6232) { // 6193
                                                p6253 = select(and(abs(asfloat(v6150.y) + mad(asfloat(v6204.y), v6007, mad(asfloat(v6199.y), v6009, asfloat(v6194.y) * v6011))) < v6232, 0.0 <= (asfloat(v6150.z) + mad(asfloat(v6204.z), v6007, mad(asfloat(v6199.z), v6009, asfloat(v6194.z) * v6011)))), 0xffffffffu, 0u);
                                            } else {
                                                p6253 = 0u;
                                            }
                                            p6259 = select(0xffffffffu == p6253, v6192, 8u);
                                        }
                                        uint v6260 = firstbitlow(p6259);
                                        bool v6261 = 1u == v6260;
                                        bool v6262 = 2u == v6260;
                                        bool v6263 = 3u == v6260;
                                        float v6268 = (float)(int)v6260;
                                        float v6281 = (0.5 + v6268) + select(v6263, v6163, select(v6262, v6160, select(v6261, v6149, v6124)));
                                        float v6282 = 0.5 + select(v6263, v6178, select(v6262, v6157, select(v6261, v6146, v6121)));
                                        float v6283 = 0.25 * v6281;
                                        bool v6284 = v6268 == (asfloat(v5957.w) + (-1.0));
                                        float v6294 = mad(v5994.z, p586, mad(v5994.x, p587, v5994.y * p588));
                                        uint4 v6295 = b130[17u];
                                        uint4 v6300 = b130[18u];
                                        uint4 v6305 = b130[19u];
                                        uint v6316 = select(v6263, v6300.w, select(v6262, v6300.z, select(v6261, v6300.y, v6300.x)));
                                        uint v6317 = select(v6263, v6295.w, select(v6262, v6295.z, select(v6261, v6295.y, v6295.x)));
                                        [branch] if (select(v780, v1704, !v597)) { // 6258
                                            p6338 = asfloat(v6317); p6339 = asfloat(v6316);
                                        } else {
                                            uint4 v6321 = b130[20u];
                                            p6338 = asfloat(select(v6263, v6321.w, select(v6262, v6321.z, select(v6261, v6321.y, v6321.x)))) * asfloat(v6317);
                                            p6339 = asfloat(select(v6263, v6321.w, select(v6262, v6321.z, select(v6261, v6321.y, v6321.x)))) * asfloat(v6316);
                                        }
                                        float v6341 = saturate(v6294 + 1.0);
                                        float v6343 = select(8189u == v593, 0.25, 1.0);
                                        float v6346 = p6338 * v6343;
                                        uint4 v6347 = b130[21u];
                                        bool v6360 = and(0.0 < v6294, and(0u == v6260, 0u != p6052));
                                        float v6362 = 1.0 - abs(v6294);
                                        float v6370 = mad(-min(mad(p6339 * v6343, select(v6341 == 0.0, 0.0, v6341 * (1.0 / asfloat(v6347.x))), v6346), asfloat(select(v6263, v6305.w, select(v6262, v6305.z, select(v6261, v6305.y, v6305.x))))), select(v6360, mad(v6362, 7.0, 2.25), 0.25), select(v6263, mad(asfloat(v6081.z), v6118, asfloat(v6097.z)), select(v6262, mad(asfloat(v6077.z), v6118, asfloat(v6093.z)), select(v6261, mad(asfloat(v6073.z), v6118, asfloat(v6089.z)), mad(asfloat(v6069.z), v6118, asfloat(v6085.z))))) - select(v6360, mad(7.0, v6362, 2.0) * v6346, v6346));
                                        float4 v6371 = t38.SampleLevel(s3, float2(v6282, v6283), 0.0);
                                        float v6373 = t35.SampleCmpLevelZero(s4, float2(v6282, v6283), v6370);
                                        [branch] if (v6371.x < v6370) { // 6337
                                            float4 v6378 = t36.SampleLevel(s2, float2(v6282, v6283), 0.0);
                                            p6384 = v6378.x; p6385 = v6378.y; p6386 = v6378.z;
                                        } else {
                                            p6384 = 1.0; p6385 = 1.0; p6386 = 1.0;
                                        }
                                        [branch] if (0u != p6053) { // 6383
                                            float v6390 = saturate(5.0 * v6294);
                                            p6399 = saturate(mad(-(v6390 * v6390), mad(-2.0, v6390, 3.0), 1.0)) * v6373;
                                        } else {
                                            p6399 = v6373;
                                        }
                                        [branch] if (and(0.5 < select(v6284, select(v6263, max(abs(v6178), abs(v6163)), select(v6262, v6181, select(v6261, v6166, v6130))), v6281), v6284)) { // 6398
                                            p6424 = v5879;
                                        } else {
                                            uint p6410;
                                            [branch] if (v6263) { // 6400
                                                uint4 v6403 = b130[28u];
                                                p6410 = select((1u & v6403.z) == 1u, 0xffffffffu, 0u);
                                            } else {
                                                p6410 = 0u;
                                            }
                                            p6424 = min(p6399, mad(min(1.0, mad(select(16.0 < v5985, 1.0, 0.0), v601, select(0xffffffffu == p6410, 1.0, 0.0))), v5879 - p6399, p6399));
                                        }
                                        p6429 = p6424; p6430 = p6384; p6431 = p6385; p6432 = p6386;
                                    }
                                }
                                float v6436 = (mad(v5902.x - v5960, p5947, v5960) * p1802) * p6429;
                                [branch] if ((p694 & 2048u) == 0u) { // 6428
                                    p6458 = p6430; p6459 = p6431; p6460 = p6432; p6461 = 0.0;
                                } else {
                                    float v6447 = r129.Load<float>(1804u + (v36.x & 12u));
                                    [branch] if ((asuint(v6447) & 64u) == 0u) { // 6437
                                        p6458 = p6430; p6459 = p6431; p6460 = p6432; p6461 = 0.0;
                                    } else {
                                        p6458 = p6430; p6459 = p6431; p6460 = p6432; p6461 = select((1u & (p694 >> 7u)) == 1u, v6436, v6436 * (1.0 - v601));
                                    }
                                }
                            } else {
                                p6458 = 1.0; p6459 = 1.0; p6460 = 1.0; p6461 = 1.0;
                            }
                            float v6467 = v5770.y * saturate(((-asfloat(select(v775 == 0x7f800000u, v775, asuint((1.0 / asfloat(v769.y)) * 2.0)))) * mad(-0.5, asfloat(v769.y), v596)) + 1.0);
                            float v6474 = t2.Load<float>(1808u + v222);
                            uint4 v6476 = b129[115u];
                            uint4 v6481 = b129[116u];
                            float v6486 = v6474 * select(v5854, 1.0, 0.0);
                            [branch] if ((v6476.w & 8u) == 0u) { // 6457
                                p6601 = asfloat(v6476.z); p6602 = asfloat(v6476.x); p6603 = asfloat(v6476.y); p6604 = asfloat(v6481.z); p6605 = asfloat(v6481.y); p6606 = asfloat(v6481.x);
                            } else {
                                uint4 v6490 = b133[0u];
                                uint4 v6495 = b133[1u];
                                float v6503 = v708 - asfloat(v6495.x);
                                float v6507 = v708 - asfloat(v6490.x);
                                float v6518 = select(v6503 == 0.0, 0.0, v6503 * (1.0 / asfloat(v6495.z)));
                                float v6524 = mad(-(v712 - asfloat(v6495.y)), 1.0 / asfloat(v6495.w), 1.0);
                                float v6527 = select(v6507 == 0.0, 0.0, v6507 * (1.0 / asfloat(v6490.z)));
                                float v6529 = mad(-(v712 - asfloat(v6490.y)), 1.0 / asfloat(v6490.w), 1.0);
                                float4 v6530 = t30.SampleLevel(s2, float2(v6518, v6524), 0.0);
                                float4 v6535 = t29.SampleLevel(s2, float2(v6527, v6529), 0.0);
                                float4 v6540 = t31.SampleLevel(s2, float2(v6518, v6524), 0.0);
                                float4 v6545 = t28.SampleLevel(s2, float2(v6527, v6529), 0.0);
                                float v6554 = abs(mad(-0.5, asfloat(v6495.z), v708) - asfloat(v6495.x));
                                float v6559 = abs(mad(-0.5, asfloat(v6495.w), v712) - asfloat(v6495.y));
                                float v6567 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v6554 == 0.0, 0.0, v6554 * (1.0 / (asfloat(v6495.z) * 0.5)))), saturate(select(v6559 == 0.0, 0.0, v6559 * (1.0 / (asfloat(v6495.w) * 0.5)))))));
                                float v6570 = (v6567 * v6567) * mad(-2.0, v6567, 3.0);
                                float v6582 = mad(v6570, v6535.w - v6530.w, v6530.w);
                                float v6584 = mad(v6570, v6545.w - v6540.w, v6540.w);
                                p6601 = mad(v6570, v6535.z - v6530.z, v6530.z) * v6582; p6602 = mad(v6570, v6535.x - v6530.x, v6530.x) * v6582; p6603 = mad(v6570, v6535.y - v6530.y, v6530.y) * v6582;
                                p6604 = mad(v6570, v6545.z - v6540.z, v6540.z) * v6584; p6605 = mad(v6570, v6545.y - v6540.y, v6540.y) * v6584; p6606 = mad(v6570, v6545.x - v6540.x, v6540.x) * v6584;
                            }
                            [branch] if ((v6476.w & 40u) != 40u) { // 6600
                                p6637 = p6601; p6638 = p6602; p6639 = p6603; p6640 = p6604; p6641 = p6605; p6642 = p6606;
                            } else {
                                p6637 = asfloat(v6476.z) * p6601; p6638 = asfloat(v6476.x) * p6602; p6639 = asfloat(v6476.y) * p6603; p6640 = asfloat(v6481.z) * p6604; p6641 = asfloat(v6481.y) * p6605;
                                p6642 = asfloat(v6481.x) * p6606;
                            }
                            [branch] if ((v6476.w & 16u) == 0u) { // 6636
                                p6688 = p6637; p6689 = p6638; p6690 = p6639; p6691 = p6640; p6692 = p6641; p6693 = p6642;
                            } else {
                                uint4 v6646 = b129[112u];
                                uint4 v6651 = b129[113u];
                                p6688 = mad(asfloat(v6646.w), asfloat(v6646.z) - p6637, p6637); p6689 = mad(asfloat(v6646.w), asfloat(v6646.x) - p6638, p6638);
                                p6690 = mad(asfloat(v6646.w), asfloat(v6646.y) - p6639, p6639); p6691 = mad(asfloat(v6646.w), asfloat(v6651.z) - p6640, p6640);
                                p6692 = mad(asfloat(v6646.w), asfloat(v6651.y) - p6641, p6641); p6693 = mad(asfloat(v6646.w), asfloat(v6651.x) - p6642, p6642);
                            }
                            float v6699 = max(p6693, p6689);
                            float v6702 = max(p6692, p6690);
                            float v6705 = max(p6691, p6688);
                            uint v6710 = select(0.0 < p768, asuint(max(p740, 0.5 * v596)), asuint(p740));
                            [branch] if (5u < v5791) { // 6687
                                p6744 = 0xffffffffu;
                            } else {
                                float v6712 = 1.0 / v5796;
                                float v6726 = t2.Load<float>(1772u + v222);
                                float v6729 = (float)(int)asuint(v6726);
                                p6744 = (((((asuint(v6726) * v5791) + ((uint)(v6729 * mad(select(v5774 == 0.0, 0.0, v5774 * v6712), 0.5, 0.5)))) * asuint(v6726)) + ((uint)(v6729 * mad(select(v5776 == 0.0, 0.0, v5776 * v6712), 0.5, 0.5)))) * asuint(v6726)) + ((uint)(v6729 * mad(select(v5778 == 0.0, 0.0, v5778 * v6712), 0.5, 0.5)));
                            }
                            bool v6745 = 0xffffffffu != p6744;
                            uint v6748 = select(v6745, p6744 << 3u, 0xffffffffu);
                            [branch] if (v6745) { // 6743
                                float4 v6752 = t10[min(v6748, 0x7ffffffu)];
                                p6768 = 0xffffff00u & asuint(v6752.x); p6769 = 255u & asuint(v6752.x); p6770 = select(or(1u == (1u & (asuint(v6752.x) >> 7u)), v1704), 1u, 0u);
                                p6771 = select(0u != (0xffffff7fu & asuint(v6752.x)), 1u, 0u);
                            } else {
                                p6768 = 0u; p6769 = 0u; p6770 = 1u; p6771 = 0u;
                            }
                            [branch] if (and(0.0 < v6486, 0u != p6770)) { // 6767
                                float p6892, p6893, p6894;
                                uint v6781 = (v36.x >> 4u) & 12u;
                                float3 v6783 = r131.Load<float3>(288u + v6781);
                                float3 v6789 = r131.Load<float3>(316u + v6781);
                                float4 v6793 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v704))), 0.0);
                                float3 v6798 = r131.Load<float3>(328u + v6781);
                                float v6805 = r130.Load<float>(180u + ((v36.x >> 2u) & 12u));
                                float v6811 = -v6783.z;
                                float v6812 = mad(v6811, p586, mad(-v6783.x, p587, -(v6783.y * p588)));
                                float v6814 = sqrt(abs(v6812));
                                float4 v6828 = t8.SampleLevel(s2, float2(mad(select(0.0 > v6812, -v6814, v6814), 0.5, 0.5), 1.0), 0.0);
                                float v6844 = ((v6789.x * (v6805 * ((p6458 * p6461) * v6486))) * v6793.x) * mad(v6798.x + (-1.0), v601, 1.0);
                                float v6845 = ((v6789.y * (v6805 * ((p6459 * p6461) * v6486))) * v6793.y) * mad(v6798.y + (-1.0), v601, 1.0);
                                float v6846 = ((v6789.z * (v6805 * ((p6460 * p6461) * v6486))) * v6793.z) * mad(v6798.z + (-1.0), v601, 1.0);
                                float v6847 = select(v724, v713, 0.0);
                                [branch] if (0.0 < v6847) { // 6776
                                    [branch] if (or(0.0 < v6846, or(0.0 < v6845, 0.0 < v6844))) { // 6850
                                        float v6858 = max(0.0001, v6811);
                                        float v6864 = 1.0 - min(v6858, 1.0);
                                        float v6865 = v6864 * v6864;
                                        float v6867 = max(0.0, (1.0 / v6858) * v6847);
                                        float v6875 = mad((v6865 * v6865) * v6864, -0.98, 0.98);
                                        p6892 = select(v6844 == 0.0, 0.0, exp2(((-1.442695) * v6699) * v6867) * v6844) * v6875;
                                        p6893 = select(v6846 == 0.0, 0.0, exp2(((-1.442695) * v6705) * v6867) * v6846) * v6875;
                                        p6894 = select(v6845 == 0.0, 0.0, exp2(((-1.442695) * v6702) * v6867) * v6845) * v6875;
                                    } else {
                                        p6892 = v6844; p6893 = v6846; p6894 = v6845;
                                    }
                                } else {
                                    p6892 = v6844; p6893 = v6846; p6894 = v6845;
                                }
                                bool v6902 = and(0.0 < p765, 16u == p767);
                                float v6906 = mad(select(v6902, 0.31830987 * p766, 0.31830987), v6828.x, select(v6902, 0.95492953 * p765, 0.0) * v6828.y);
                                p6912 = v6906 * p6893; p6913 = v6906 * p6894; p6914 = v6906 * p6892;
                            } else {
                                p6912 = 0.0; p6913 = 0.0; p6914 = 0.0;
                            }
                            float v6916 = select(and((1u & (p694 >> 1u)) == 1u, 0u != p5853), v6467, 0.0);
                            [branch] if (and(0.0 < v6916, 0u != p6771)) { // 6911
                                uint p6964;
                                float p6965, p6966, p6967, p6986, p9055, p9056, p9057;
                                float v6924 = (-1.442695) * v6699;
                                float v6925 = (-1.442695) * v6702;
                                bool v6926 = 8190u == v593;
                                float v6927 = 1.0 - v601;
                                bool v6930 = 0u != p767;
                                float v6931 = 0.25 * asfloat(v6710);
                                float v6932 = select(v724, v713, 0.0);
                                bool v6933 = 0.0 < v6932;
                                float v6934 = (-1.442695) * v6705;
                                uint v6939 = (v36.x >> 28u) & 12u;
                                uint v6940 = min(v6939, 0x7fffffc0u);
                                uint v6941 = 0x7fffffc0u - v6940;
                                float v6943 = max(0.0001, (5e-05f) * asfloat(v6710));
                                uint v6947 = (v36.x >> 26u) & 12u;
                                uint v6954 = 220u + v222;
                                uint v6956 = (v36.x >> 22u) & 12u;
                                bool v6958 = !v6933;
                                bool v6960 = and(0.0 < p765, 16u == p767);
                                float v6961 = select(v6960, 0.95492953 * p765, 0.0);
                                float v6962 = select(v6960, 0.31830987 * p766, 0.31830987);
                                p9063 = p6912; p9064 = p6913; p9065 = p6914;
                                localLights(v36.xxxx, float3(v701, v702, v698), float3(p587, p588, p586), v593, asuint(v601), v6710, select(v724, v713, 0.0), p765, p767, p766, float3(v6699, v6702, v6705), v6916, p6768, p6769, v6748, p9063, p9064, p9065);
                            } else {
                                p9063 = p6912; p9064 = p6913; p9065 = p6914;
                            }
                            float v9066 = p9065 + p5757;
                            float v9067 = p9064 + p5755;
                            float v9068 = p9063 + p5754;
                            [branch] if ((p694 & 2u) == 0u) { // 9062
                                p9533 = v9068; p9534 = v9067; p9535 = v9066;
                            } else {
                                float p9520, p9521, p9522;
                                float v9073 = r129.Load<float>(1804u + (v36.x & 12u));
                                [branch] if (select((1u & (asuint(v9073) >> 4u)) == 1u, v600, true)) { // 9070
                                    p9520 = v9068; p9521 = v9067; p9522 = v9066;
                                } else {
                                    uint v9103 = 15u + ((uint)(int)ceil(0.0625 * mad(-16.0, (float)(int)((uint)(int)((-0.0625) * asfloat(v231.x))), ((-8.0) + v701) - asfloat(v231.x))));
                                    uint v9104 = 15u + ((uint)(int)ceil(0.0625 * mad(-16.0, (float)(int)((uint)(int)((-0.0625) * asfloat(v231.y))), ((-8.0) + v702) - asfloat(v231.y))));
                                    uint v9105 = 1u + ((uint)(int)ceil(0.0625 * v704));
                                    [branch] if ((int)0xffffffffu < (int)((v9104 | v9103) | v9105)) { // 9081
                                        [branch] if (and((int)15u > (int)v9105, and((int)30u > (int)v9104, (int)30u > (int)v9103))) { // 9110
                                            uint p9258, p9259;
                                            uint v9122 = (((v9104 * 30u) + v9103) + (900u * v9105)) * 20u;
                                            uint v9126 = min((v36.x >> 16u) & 12u, 0x7fffffc0u);
                                            uint v9127 = 0x7fffffc0u - v9126;
                                            float v9130 = t6.Load<float>(min(v9122 + 16u, v9127) + v9126);
                                            [branch] if (0u != asuint(v9130)) { // 9117
                                                uint v9249, v9250, p9139, p9140, p9141, p9142;
                                                float p9143;
                                                uint v9137 = (v36.x >> 18u) & 12u;
                                                p9139 = 0u; p9140 = 0u; p9141 = 0xffffffffu; p9142 = 0u; p9143 = 0.0;
                                                [loop] while (true) { // 9138
                                                    float v9149 = t6.Load<float>(min(v9122 + ((p9140 << 1u) & 0xfffffffcu), v9127) + v9126);
                                                    uint v9155 = (asuint(v9149) >> ((p9140 << 4u) & 16u)) & 2047u;
                                                    uint v9156 = v9155 * 92u;
                                                    float4 v9158 = t5.Load<float4>(v9156 + v9137);
                                                    float3 v9164 = t5.Load<float3>((v9156 + 16u) + v9137);
                                                    float4 v9171 = t5.Load<float4>((v9156 + 44u) + v9137);
                                                    float4 v9176 = t5.Load<float4>((v9156 + 64u) + v9137);
                                                    float v9182 = v9158.y - v702;
                                                    float v9183 = v9158.x - v701;
                                                    float v9184 = v9158.z - v698;
                                                    float v9196 = mad(v9184, v9184, mad(v9183, v9183, v9182 * v9182));
                                                    float v9198 = rsqrt(max(v9196, 1.1754944e-38f));
                                                    float v9206 = abs(v9158.w);
                                                    float v9214 = saturate((saturate(mad(-v9164.z, v9184 * v9198, mad(v9164.x, -(v9183 * v9198), -(v9164.y * (v9182 * v9198))))) - v9171.x) * v9171.z);
                                                    float v9217 = select(v9196 == 0.0, 0.0, (1.0 / (v9206 * v9206)) * v9196);
                                                    float v9218 = -v9214;
                                                    float v9220 = v9214 * v9214;
                                                    float v9226 = saturate(mad(-v9217, v9217, 1.0));
                                                    float v9237 = saturate(mad(-v9176.z, v9184, mad(v9176.x, -v9183, -(v9176.y * v9182))) + v9176.w);
                                                    uint v9241 = p9140 + 1u;
                                                    float v9244 = (((v9226 * v9226) * v9214) * mad(v9220 * v9220, mad(v9218, v9214, mad(v9218, v9214, 3.0)), mad(v9214, v9218, v9214))) * select(or(or(0.0 < v9176.z, 0.0 > v9176.z), or(or(0.0 < v9176.y, 0.0 > v9176.y), or(0.0 < v9176.x, 0.0 > v9176.x))), v9237 * v9237, 1.0);
                                                    float v9246 = v9244 * v9171.w;
                                                    bool v9247 = v9246 > p9143;
                                                    v9249 = select(v9247, asuint(v9244), p9142);
                                                    v9250 = select(v9247, v9155, p9141);
                                                    [branch] if (v9241 == asuint(v9130)) { // 9138
                                                        break;
                                                    } else {
                                                        uint v9253 = p9139 + 1u;
                                                        [branch] if (v9253 < 4096u) { // 9252
                                                            p9139 = v9253; p9140 = v9241; p9141 = v9250; p9142 = v9249; p9143 = max(v9246, p9143);
                                                        } else {
                                                            return;
                                                        }
                                                    }
                                                }
                                                p9258 = v9250; p9259 = v9249;
                                            } else {
                                                p9258 = 0xffffffffu; p9259 = 0u;
                                            }
                                            [branch] if (0xffffffffu != p9258) { // 9257
                                                float p9501, p9502, p9503;
                                                uint v9263 = p9258 * 92u;
                                                uint v9267 = min((v36.x >> 18u) & 12u, 0x7fffffc0u);
                                                uint v9268 = 0x7fffffc0u - v9267;
                                                float2 v9271 = t5.Load<float2>(min(v9263 + 84u, v9268) + v9267);
                                                [branch] if (or(0.0 < asfloat(p9259), 0.0 > asfloat(p9259))) { // 9262
                                                    float p9431, p9432, p9433, p9469, p9470, p9472;
                                                    float3 v9284 = t5.Load<float3>(min(v9263, v9268) + v9267);
                                                    float v9291 = t5.Load<float>(min(v9263 + 28u, v9268) + v9267);
                                                    float v9297 = t5.Load<float>(min(v9263 + 56u, v9268) + v9267);
                                                    float v9302 = t5.Load<float>(min(v9263 + 80u, v9268) + v9267);
                                                    float v9305 = v9284.y - v702;
                                                    float v9306 = v9284.x - v701;
                                                    float v9307 = v9284.z - v698;
                                                    float v9311 = max(1e-05f, min(5.0, asfloat(v6710)));
                                                    float v9313 = v9311 * v9311;
                                                    float v9314 = mad(v9307, v9307, mad(v9306, v9306, v9305 * v9305));
                                                    float v9317 = rsqrt(max(v9314, 1.1754944e-38f));
                                                    float v9320 = v9317 * v9305;
                                                    float v9321 = v9317 * v9306;
                                                    float v9322 = v9317 * v9307;
                                                    float v9327 = select(v9313 == 0.0, 0.0, v9313 * (1.0 / mad(v9311, v9311, v9314 + asfloat(v6710))));
                                                    float v9328 = mad(p586, v9322, mad(p587, v9321, p588 * v9320));
                                                    float v9332 = sqrt(abs(v9328));
                                                    float4 v9342 = t8.SampleLevel(s2, float2(mad(select(0.0 > v9328, -v9332, v9332), 0.5, 0.5), sqrt(saturate(mad(rsqrt(v9327), 0.01010101, -0.01010101)))), 0.0);
                                                    float v9354 = select(asfloat(p9259) == 0.0, 0.0, (1.0 / v9313) * asfloat(p9259)) * v9327;
                                                    float v9355 = v9297 * v6467;
                                                    float v9356 = 0.003921569 * ((float)((asuint(v9302) >> 16u) & 255u));
                                                    float v9357 = 0.003921569 * ((float)((asuint(v9302) >> 8u) & 255u));
                                                    float v9358 = 0.003921569 * ((float)(asuint(v9302) & 255u));
                                                    uint v9363 = asuint(v9291) & 255u;
                                                    [branch] if (v9363 != 255u) { // 9281
                                                        float3 v9371 = t5.Load<float3>(min(v9263 + 16u, v9268) + v9267);
                                                        float3 v9378 = t5.Load<float3>(min(v9263 + 32u, v9268) + v9267);
                                                        float v9385 = t5.Load<float>(min(v9263 + 44u, v9268) + v9267);
                                                        float v9390 = t5.Load<float>(min(v9263 + 48u, v9268) + v9267);
                                                        float v9410 = v9385 * mad(v9378.z, v9322, mad(v9378.x, v9321, v9378.y * v9320));
                                                        float v9411 = mad(mad(v9378.y, v9371.x, -(v9378.x * v9371.y)), v9322, mad(mad(v9378.z, v9371.y, -(v9378.y * v9371.z)), v9321, mad(v9378.x, v9371.z, -(v9378.z * v9371.x)) * v9320)) * v9385;
                                                        float v9413 = 1.0 / (mad(v9371.z, v9322, mad(v9371.x, v9321, v9371.y * v9320)) * v9390);
                                                        float4 v9422 = t47.SampleLevel(s2, float3(mad(select(v9411 == 0.0, 0.0, v9411 * v9413), 0.5, 0.5), mad(select(v9410 == 0.0, 0.0, v9410 * v9413), -0.5, 0.5), (float)v9363), 0.0);
                                                        p9431 = v9422.z * v9356; p9432 = v9422.y * v9357; p9433 = v9422.x * v9358;
                                                    } else {
                                                        p9431 = v9356; p9432 = v9357; p9433 = v9358;
                                                    }
                                                    [branch] if (0u != (asuint(v9271.x) | asuint(v9271.y))) { // 9430
                                                        uint v9438 = QuadReadLaneAt(asuint(v9271.x), 0u);
                                                        uint v9439 = QuadReadLaneAt(asuint(v9271.x), 1u);
                                                        uint v9440 = QuadReadLaneAt(asuint(v9271.x), 2u);
                                                        uint v9441 = QuadReadLaneAt(asuint(v9271.y), 0u);
                                                        uint v9442 = QuadReadLaneAt(asuint(v9271.y), 1u);
                                                        uint v9443 = QuadReadLaneAt(asuint(v9271.y), 2u);
                                                        float v9450 = asfloat(v9439) - asfloat(v9438);
                                                        float v9451 = asfloat(v9440) - asfloat(v9438);
                                                        float v9452 = asfloat(v9442) - asfloat(v9441);
                                                        float v9453 = asfloat(v9443) - asfloat(v9441);
                                                        float4 v9454 = t42.SampleGrad(s6, float2(v9271.x, v9271.y), float2(v9450, v9452), float2(v9451, v9453));
                                                        float4 v9458 = t37.SampleGrad(s6, float2(v9271.x, v9271.y), float2(v9450, v9452), float2(v9451, v9453));
                                                        p9469 = (v9454.z * p9431) * v9458.x; p9470 = (v9454.y * p9432) * v9458.x; p9472 = (v9454.x * p9433) * v9458.x;
                                                    } else {
                                                        p9469 = p9431; p9470 = p9432; p9472 = p9433;
                                                    }
                                                    bool v9481 = and(0.0 < p765, 16u == p767);
                                                    float v9485 = mad(select(v9481, 0.31830987 * p766, 0.31830987), v9354 * v9342.x, select(v9481, 0.95492953 * p765, 0.0) * (v9354 * v9342.y));
                                                    p9501 = (p9469 * v9355) * v9485; p9502 = (p9470 * v9355) * v9485; p9503 = (p9472 * v9355) * v9485;
                                                } else {
                                                    p9501 = 0.0; p9502 = 0.0; p9503 = 0.0;
                                                }
                                                p9520 = p9501 + v9068; p9521 = p9502 + v9067; p9522 = p9503 + v9066;
                                            } else {
                                                p9520 = v9068; p9521 = v9067; p9522 = v9066;
                                            }
                                        } else {
                                            p9520 = v9068; p9521 = v9067; p9522 = v9066;
                                        }
                                    } else {
                                        p9520 = v9068; p9521 = v9067; p9522 = v9066;
                                    }
                                }
                                p9533 = p9520; p9534 = p9521; p9535 = p9522;
                            }
                        }
                        float v9540 = sqrt(mad(v698, v698, mad(v701, v701, v702 * v702)));
                        float4 v9542 = t2.Load<float4>(1896u + v222);
                        float v9548 = t2.Load<float>(1864u + v222);
                        float3 v9551 = t2.Load<float3>(2016u + v222);
                        float v9560 = saturate(mad(v9540, v9542.z, v9542.w)) * saturate(mad(v9540, v9542.x, v9542.y));
                        float v9561 = v9560 * v601;
                        float v9562 = mad(v9551.x, v9561, p9535);
                        float v9563 = mad(v9551.y, v9561, p9534);
                        float v9564 = mad(v9551.z, v9561, p9533);
                        [branch] if (and(v9548 > 0.0, 0u == v593)) { // 9525
                            float p9651;
                            float v9568 = v9548 * v9560;
                            uint4 v9570 = b129[139u];
                            uint4 v9575 = b129[141u];
                            float4 v9586 = t40.SampleLevel(s0, float2(mad(asfloat(v9570.z), v708, asfloat(v9570.x)), mad(asfloat(v9570.w), v712, asfloat(v9570.y))), 0.0);
                            float v9590 = saturate(p586);
                            float v9592 = t2.Load<float>(1868u + v222);
                            float2 v9595 = t2.Load<float2>(1888u + v222);
                            uint4 v9598 = b129[180u];
                            float3 v9604 = r129.Load<float3>(1276u + (v36.x & 12u));
                            float v9619 = select(v9590 == 0.0, 0.0, v9590 * exp2(select(v9592 == 0.0, 0.0, v9592 * log2(saturate(mad(v704, v9595.x, v9595.y))))));
                            [branch] if (asfloat(v9575.z) == (-1.0)) { // 9567
                                p9651 = 1.0;
                            } else {
                                float v9631 = v712 - asfloat(v9575.y);
                                float v9633 = v708 - asfloat(v9575.x);
                                float v9641 = mad(asfloat(v9575.z), sqrt(mad(v9633, v9633, v9631 * v9631)), -asfloat(v9575.w));
                                float v9645 = saturate(select(v9641 == 0.0, 0.0, v9641 * (1.0 / (1.0 - asfloat(v9575.w)))));
                                p9651 = mad(v9645 * v9645, mad(-2.0, v9645, 3.0), 0.0001);
                            }
                            p9670 = mad((v9604.z * (mad(v9586.z, v9568, asfloat(v9598.w)) * p5756)) * v9619, p9651, v9564);
                            p9671 = mad((v9604.y * (mad(v9586.y, v9568, asfloat(v9598.z)) * p5758)) * v9619, p9651, v9563);
                            p9672 = mad((v9604.x * (mad(v9586.x, v9568, asfloat(v9598.y)) * p5759)) * v9619, p9651, v9562);
                        } else {
                            p9670 = v9564; p9671 = v9563; p9672 = v9562;
                        }
                        float v9673 = mad(p9672, p581, p5750);
                        float v9675 = mad(p9671, p579, p5751);
                        float v9677 = mad(p9670, p580, p5749);
                        [branch] if ((p694 & 0x400020u) == 0u) { // 9665
                            p13318 = v9677; p13319 = v9673; p13320 = v9675;
                        } else {
                            float p11954, p11955, p11956, p11957, p11958, p11959, p13286, p13287, p13288, p13289, p13290, p13291;
                            bool v9683 = 0.0 < v476;
                            float v9686 = p626 - v631;
                            bool v9688 = 0.0 < select(v724, v713, 0.0);
                            float v9689 = v295 - asfloat(v231.x);
                            float v9690 = v297 - asfloat(v231.y);
                            float v9698 = max(0.0001, select(v9686 == 0.0, 0.0, v9686 * select(or(v9683, 0.0 > v476), 1.0 / v476, 0.0)));
                            [branch] if ((p694 & 32u) == 0u) { // 9681
                                p11954 = 0.0; p11955 = 1.0; p11956 = 1.0; p11957 = 1.0; p11958 = 0.0; p11959 = 0.0;
                            } else {
                                float p11786, p11787, p11788, p11789, p11790, p11791, p11937, p11938, p11939, p11940, p11941, p11942;
                                float v9703 = sqrt(mad(v298, v298, mad(v295, v295, v297 * v297)));
                                uint4 v9704 = b129[183u];
                                float v9717 = saturate(mad(v9703, asfloat(v9704.z), asfloat(v9704.w))) * saturate(mad(v596, asfloat(v9704.x), asfloat(v9704.y)));
                                [branch] if (or(0.0 == v9717, and(v9688, v638))) { // 9699
                                    p11786 = 1.0; p11787 = 0.0; p11788 = 1.0; p11789 = 0.0; p11790 = 1.0; p11791 = 0.0;
                                } else {
                                    bool v9738 = select(v780, select(v638, false, v600), !v638);
                                    float v9741 = select(v9738, select(v9688, v9698, v596), v596);
                                    float v9744 = mad(v476, v476, mad(v458, v458, v465 * v465));
                                    float v9745 = 4.0 * v9744;
                                    float2 v9748 = t2.Load<float2>(600u + v222);
                                    uint4 v9751 = b129[62u];
                                    uint4 v9755 = b129[145u];
                                    float v9758 = v9690 - v9748.y;
                                    float v9759 = v9689 - v9748.x;
                                    float v9761 = asfloat(v9755.z) + v631;
                                    float v9763 = asfloat(v9751.x) + asfloat(v9755.z);
                                    float v9768 = mad(v9761, v9761, mad(v9759, v9759, v9758 * v9758));
                                    float v9770 = mad(v9761, v476, mad(v9759, v458, v9758 * v465)) * 2.0;
                                    float v9777 = mad(v9770, v9770, -(v9745 * mad(-v9763, v9763, v9768)));
                                    bool v9783 = select(v9688, v9738, v787);
                                    bool v9784 = select(0.0 == v9744, false, v9783);
                                    bool v9785 = select(0.0 > v9777, false, v9784);
                                    float v9786 = sqrt(v9777);
                                    float v9788 = 1.0 / (v9744 + v9744);
                                    float v9790 = (-v9770) - v9786;
                                    float v9791 = v9786 - v9770;
                                    float v9795 = select(v9785, select(v9790 == 0.0, 0.0, v9790 * v9788), -1.0);
                                    float v9799 = select(v9785, select(v9791 == 0.0, 0.0, v9791 * v9788), -1.0);
                                    bool v9800 = 0.0 < saturate(((sqrt(v9768) - asfloat(v9755.z)) - asfloat(v9751.x)) * asfloat(v9751.z));
                                    float v9802 = min(v9795, v9799);
                                    float v9810 = select(v9800, select(0.0 > v9802, asfloat(v9755.w) + asfloat(v9755.w), v9802), v9795);
                                    float v9818 = min(select(v9800, v9741, max(v9810, v9799)), v9741);
                                    float v9819 = select(v9800, min(v9810, v9741), 0.0);
                                    [branch] if (v9819 < v9818) { // 9721
                                        float p9929, p10139, p10140, p10141, p10142, p10143, p10144, p10145, p10146, p10250, p10603, p10604, p10605, p10606, p10607, p10608;
                                        float p10609, p10610, p10611, p10612, p10613, p10614, p10615, p10874, p10875, p10876, p11768, p11769, p11770, p11771, p11772, p11773;
                                        uint p9930;
                                        float v9824 = select(v9738, v297, mad(v9698, v465, v297)) - asfloat(v231.y);
                                        float v9826 = select(v9738, v295, mad(v9698, v458, v295)) - asfloat(v231.x);
                                        float v9828 = select(v9738, v298, mad(v9698, v476, v298)) - asfloat(v231.z);
                                        float v9830 = asfloat(v9751.y) + asfloat(v9755.z);
                                        float v9831 = v9824 - v9748.y;
                                        float v9832 = v9826 - v9748.x;
                                        float v9833 = asfloat(v9755.z) + v9828;
                                        float v9840 = mad(v9833, v476, mad(v9832, v458, v9831 * v465)) * 2.0;
                                        float v9845 = mad(v9840, v9840, -(v9745 * mad(-v9830, v9830, mad(v9833, v9833, mad(v9832, v9832, v9831 * v9831)))));
                                        bool v9847 = select(0.0 > v9845, false, v9784);
                                        float v9848 = sqrt(v9845);
                                        float v9850 = (-v9840) - v9848;
                                        float v9851 = v9848 - v9840;
                                        float v9855 = select(v9847, select(v9850 == 0.0, 0.0, v9850 * v9788), -1.0);
                                        float v9859 = select(v9847, select(v9851 == 0.0, 0.0, v9851 * v9788), -1.0);
                                        uint4 v9860 = b131[2u];
                                        float v9867 = mad(0.001, v9824, -asfloat(v9860.z));
                                        float v9873 = mad(0.001, v9826, -asfloat(v9860.y));
                                        float v9877 = asfloat(v9860.x) + mad(0.001, v9828, -asfloat(v9860.w));
                                        float v9881 = mad(v9877, v476, mad(v9873, v458, v9867 * v465)) * 2.0;
                                        float v9887 = mad(v9881, v9881, -(v9745 * mad(-asfloat(v9860.x), asfloat(v9860.x), mad(v9877, v9877, mad(v9873, v9873, v9867 * v9867)))));
                                        bool v9889 = select(0.0 > v9887, false, v9784);
                                        float v9890 = sqrt(v9887);
                                        float v9894 = (-v9881) - v9890;
                                        float v9895 = v9890 - v9881;
                                        bool v9898 = v9788 == 0.0;
                                        float v9907 = 1000.0 * select(v9889, select(or(v9894 == 0.0, v9898), 0.0, v9894 * v9788), -1.0);
                                        float v9908 = 1000.0 * select(v9889, select(or(v9895 == 0.0, v9898), 0.0, v9895 * v9788), -1.0);
                                        bool v9911 = and(0.0 < v9908, 0.0 < v9907);
                                        [branch] if (v9911) { // 9822
                                            float v9917 = r132.Load<float>(56u + ((v36.x >> 6u) & 12u));
                                            bool v9919 = v9917 < v9818;
                                            p9929 = select(v9919, min(min(v9818, v9907), v9908), v9908); p9930 = select(select(v9919, false, v9783), 1u, 0u);
                                        } else {
                                            p9929 = v9908;
                                        }
                                        float v9944 = rsqrt(max(v9744, 1.1754944e-38f));
                                        uint4 v9946 = b129[73u];
                                        uint4 v9950 = b129[128u];
                                        uint4 v9952 = b131[11u];
                                        uint4 v9956 = b131[12u];
                                        uint4 v9958 = b131[14u];
                                        float v9965 = min(asfloat(v9950.z), select(0u != select(select(v9911, false, v9783), 1u, p9930), select(select(0.0 < v9855, v787, 0.0 < v9859), min(v9818, max(v9855, v9859)), 0.0), p9929));
                                        float v9967 = v9965 - v9819;
                                        float v9975 = min(max(1e-06f, v9967 * (1.0 / max(1.0, round(0.005 * v9967)))), max(0.01, v9967));
                                        float v9977 = min(mad(0.5, v9975, v9819), v9965);
                                        float v9978 = mad(v9977, v465, v9824);
                                        float v9979 = mad(v9977, v458, v9826);
                                        float v9980 = mad(v9977, v476, v9828);
                                        float v9981 = v9978 - v9748.y;
                                        float v9982 = v9979 - v9748.x;
                                        float v9983 = asfloat(v9755.z) + v9980;
                                        float v9992 = saturate(asfloat(v9958.x) * v9819);
                                        float v9993 = sqrt(mad(v9983, v9983, mad(v9982, v9982, v9981 * v9981)));
                                        float v9999 = asfloat(v9952.w) * (asfloat(v9952.z) - v9992);
                                        float v10001 = min(max(mad(asfloat(v9946.z), v9944 * v476, mad(asfloat(v9946.x), v9944 * v458, asfloat(v9946.y) * (v9944 * v465))), -1.0), 1.0);
                                        float v10002 = v9993 - asfloat(v9755.z);
                                        float v10006 = asfloat(v9952.z) * v9992;
                                        float v10016 = 1.0 - asfloat(v9952.z);
                                        float v10030 = exp2(log2(saturate(0.00025 * v10002)) * 0.5);
                                        uint v10031 = v36.x & 12u;
                                        float v10033 = r129.Load<float>(1756u + v10031);
                                        float4 v10035 = t16.SampleLevel(s2, float2(v10030, 0.375), 0.0);
                                        float4 v10039 = t16.SampleLevel(s2, float2(v10030, 0.125), 0.0);
                                        float4 v10043 = t16.SampleLevel(s2, float2(v10030, 0.625), 0.0);
                                        float v10048 = asfloat(v9952.y) + (-1.0);
                                        uint4 v10050 = b129[72u];
                                        float v10056 = asfloat(v9956.y) - asfloat(v9956.x);
                                        float v10058 = mad(v10056, saturate(mad(v9993, asfloat(v9958.y), asfloat(v9958.z))), asfloat(v9956.x)) * mad(v10048, saturate(select(select(asfloat(v9952.z) > v9992, false, v9783), mad(((-1.0) + v9992) * v10016, 1.0 / ((1.000001 - v9992) - v9999), 1.0), select(v10006 == 0.0, 0.0, v10006 * (1.0 / (v9999 + v9992))))), 1.0);
                                        float v10059 = v10035.z * v10058;
                                        float v10060 = v10035.y * v10058;
                                        float v10061 = v10035.x * v10058;
                                        float v10063 = v10043.y * v10058;
                                        float v10065 = max(max(v10061, v10060), v10059);
                                        float v10066 = v10043.z * v10058;
                                        float v10067 = v10043.x * v10058;
                                        [branch] if (v10033 > v9980) { // 9928
                                            uint4 v10075 = b129[33u];
                                            uint4 v10078 = b129[34u];
                                            uint4 v10089 = b129[167u];
                                            uint4 v10091 = b129[179u];
                                            float4 v10093 = t22.SampleLevel(s0, float2(mad(asfloat(v10075.x), v9979, asfloat(v10078.x)), mad(-asfloat(v10075.y), v9978, 1.0 - asfloat(v10078.y))), 0.0);
                                            float v10100 = v10093.x - v9980;
                                            float v10107 = saturate(select(v10100 == 0.0, 0.0, v10100 * (1.0 / ((1e-07f) + asfloat(v10089.w))))) * v10093.z;
                                            float v10110 = select(v9980 < (v10093.y - asfloat(v10091.x)), 0.0, 1.0);
                                            [branch] if (0.0 < v10107) { // 10074
                                                uint4 v10114 = b129[51u];
                                                uint4 v10118 = b129[57u];
                                                float v10123 = asfloat(v10114.x) * v10107;
                                                float v10125 = asfloat(v10114.y) * v10107;
                                                float v10127 = asfloat(v10114.z) * v10107;
                                                p10139 = mad(asfloat(v10118.x), v10107, v10067); p10140 = mad(asfloat(v10118.z), v10107, v10066); p10141 = mad(asfloat(v10118.y), v10107, v10063); p10142 = v10123;
                                                p10143 = v10125; p10144 = v10110; p10145 = v10127; p10146 = max(max(v10123, v10125), v10127);
                                            } else {
                                                p10139 = v10067; p10140 = v10066; p10141 = v10063; p10142 = 0.0; p10143 = 0.0; p10144 = v10110; p10145 = 0.0; p10146 = 0.0;
                                            }
                                        } else {
                                            p10139 = v10067; p10140 = v10066; p10141 = v10063; p10142 = 0.0; p10143 = 0.0; p10144 = 1.0; p10145 = 0.0; p10146 = 0.0;
                                        }
                                        float v10147 = 1.0 / asfloat(v9751.x);
                                        float v10148 = -v10002;
                                        float v10153 = saturate(select(v10148 == 0.0, 0.0, v10148 * v10147) + 1.0);
                                        uint4 v10154 = b129[50u];
                                        uint4 v10158 = b129[132u];
                                        uint4 v10161 = b129[63u];
                                        uint4 v10163 = b129[66u];
                                        uint4 v10167 = b129[67u];
                                        uint4 v10171 = b129[56u];
                                        float v10188 = saturate(((-(v10002 - asfloat(v10167.x))) * asfloat(v10167.y)) + 1.0);
                                        float4 v10189 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v10158.z), v10153, v9979), asfloat(v10161.x), 0.5), mad(mad(asfloat(v10158.w), v10153, v9978), asfloat(v10161.x), 0.5)), 0.0);
                                        float v10197 = saturate(((-(v10002 - asfloat(v10163.x))) * asfloat(v10163.y)) + 1.0);
                                        float v10205 = mad(asfloat(v10167.z), (v10188 * v10188) * v10188, asfloat(v10163.z) * ((v10197 * v10197) * v10197));
                                        [branch] if (or(0.0 < v10189.x, 0.0 > v10189.x)) { // 10138
                                            uint4 v10232 = b129[131u];
                                            uint4 v10234 = b129[169u];
                                            float v10238 = saturate((v10002 - asfloat(v9751.x)) * asfloat(v9751.z)) - ((-0.05) + asfloat(v10232.w));
                                            p10250 = asfloat(v10234.w) * (saturate(select((-v10238) == 0.0, 0.0, (-20.0) * v10238) + 1.0) * v10189.x);
                                        } else {
                                            p10250 = 0.0;
                                        }
                                        float v10251 = asfloat(v231.x) + v9979;
                                        float v10252 = asfloat(v231.y) + v9978;
                                        float v10253 = asfloat(v231.z) + v9980;
                                        uint4 v10254 = b128[1442u];
                                        uint4 v10257 = b129[52u];
                                        uint4 v10261 = b129[58u];
                                        float v10274 = mad(asfloat(v10261.z), p10250, mad(asfloat(v10171.z), v10205, p10140));
                                        float v10275 = 1.0 / (asfloat(v10254.y) * 0.5);
                                        float v10277 = mad(asfloat(v10261.y), p10250, mad(asfloat(v10171.y), v10205, p10141));
                                        float v10279 = mad(asfloat(v10261.x), p10250, mad(asfloat(v10171.x), v10205, p10139));
                                        float v10282 = mad(asfloat(v10257.z), p10250, mad(asfloat(v10154.z), v10205, p10145));
                                        float v10283 = mad(asfloat(v10257.y), p10250, mad(asfloat(v10154.y), v10205, p10143));
                                        float v10284 = mad(asfloat(v10257.x), p10250, mad(asfloat(v10154.x), v10205, p10142));
                                        float v10285 = (max(max(asfloat(v10154.x) * v10205, asfloat(v10154.y) * v10205), asfloat(v10154.z) * v10205) + p10146) + max(max(asfloat(v10257.x) * p10250, asfloat(v10257.y) * p10250), asfloat(v10257.z) * p10250);
                                        float v10295 = v10285 + v10065;
                                        float v10297 = mad(asfloat(v10050.y), v10285, asfloat(v10050.x) * v10065);
                                        float v10299 = saturate(mad(select(v10252 == 0.0, 0.0, v10252 * v10275), 0.5, 0.5));
                                        float v10301 = saturate(mad(select(v10251 == 0.0, 0.0, v10251 * v10275), 0.5, 0.5));
                                        float v10303 = saturate(mad(select(v10253 == 0.0, 0.0, v10253 * v10275), 0.5, 0.5));
                                        [branch] if (and(0.0 < v10303, and(0.0 < v10301, 0.0 < v10299))) { // 10249
                                            [branch] if (and(1.0 > v10303, and(1.0 > v10299, 1.0 > v10301))) { // 10310
                                                uint p10337;
                                                float p10338, p10339, p10340, p10341, p10342, p10343, p10344, p10345, p10346, p10347, p10348, p10349, p10350, p10584, p10585, p10586;
                                                float p10587, p10588, p10589, p10590, p10591, p10592, p10593, p10594, p10595, p10596;
                                                float v10322 = asfloat(v10254.x) + (-1.0);
                                                uint v10333 = (uint)min(v10322, (float)((uint)(asfloat(v10254.x) * v10301)));
                                                uint v10334 = (uint)min(v10322, (float)((uint)(asfloat(v10254.x) * v10299)));
                                                uint v10335 = (uint)(min(v10322, (float)((uint)(asfloat(v10254.x) * v10303))) * 2.0);
                                                p10337 = 0u; p10338 = v10279; p10339 = v10274; p10340 = v10277; p10341 = v10059; p10342 = v10060; p10343 = v10061; p10344 = v10284; p10345 = v10283; p10346 = v10282;
                                                p10347 = v10297; p10348 = v10295; p10349 = 0.0; p10350 = v10295;
                                                [loop] while (true) { // 10336
                                                    uint4 v10352 = t9.Load(uint4(v10333, v10334, p10337 + v10335, 0u));
                                                    [branch] if (v10352.x == 0u) { // 10336
                                                        p10584 = p10338; p10585 = p10339; p10586 = p10340; p10587 = p10341; p10588 = p10342; p10589 = p10343; p10590 = p10344; p10591 = p10345; p10592 = p10346; p10593 = p10347;
                                                        p10594 = p10348; p10595 = p10349; p10596 = p10350;
                                                    } else {
                                                        float v10568, v10569, v10570, v10572, v10573, v10574, v10577, p10360, p10361, p10362, p10363, p10364, p10365, p10366, p10367, p10368;
                                                        float p10369, p10370, p10371, p10372, p10507, p10508, p10509, p10554, p10555, p10556, p10557, p10558, p10559, p10560, p10561, p10562;
                                                        float p10563, p10564, p10565;
                                                        uint p10359, p10373;
                                                        uint v10357 = p10337 << 5u;
                                                        p10359 = 0u; p10360 = p10338; p10361 = p10339; p10362 = p10340; p10363 = p10341; p10364 = p10342; p10365 = p10343; p10366 = p10344; p10367 = p10345; p10368 = p10346;
                                                        p10369 = p10347; p10370 = p10348; p10371 = p10349; p10372 = p10350; p10373 = v10352.x;
                                                        [loop] while (true) { // 10358
                                                            uint v10374 = firstbitlow(p10373);
                                                            uint v10375 = v10374 + v10357;
                                                            uint v10377 = v10375 * 9u;
                                                            uint v10379 = v10377 + 1443u;
                                                            uint v10380 = v10379 << 4u;
                                                            uint v10381 = v10377 + 1448u;
                                                            float4 v10383 = t7[min((v10375 << 1u) | 1u, 0x7ffffffu)];
                                                            uint v10387 = v10381 << 4u;
                                                            uint4 v10389 = b128[v10379 & 0xfffffffu];
                                                            uint4 v10393 = b128[(v10380 + 4u) >> 4u];
                                                            uint4 v10398 = b128[(v10380 + 16u) >> 4u];
                                                            uint4 v10401 = b128[v10381 & 0xfffffffu];
                                                            uint4 v10405 = b128[(v10387 + 4u) >> 4u];
                                                            uint4 v10410 = b128[(v10387 + 16u) >> 4u];
                                                            uint4 v10416 = b128[(v10387 + 32u) >> 4u];
                                                            uint4 v10422 = b128[(v10387 + 48u) >> 4u];
                                                            float v10428 = v10251 - asfloat(v10389.x);
                                                            float v10430 = v10252 - asfloat(v10393.y);
                                                            float v10432 = v10253 - asfloat(v10393.z);
                                                            float v10454 = mad(asfloat(v10416.z), v10432, mad(asfloat(v10410.z), v10430, asfloat(v10405.z) * v10428));
                                                            float v10456 = mad(asfloat(v10416.y), v10432, mad(asfloat(v10410.y), v10430, asfloat(v10405.y) * v10428));
                                                            float v10458 = mad(asfloat(v10416.x), v10432, mad(asfloat(v10410.x), v10430, asfloat(v10401.x) * v10428));
                                                            uint v10459 = 1u << (v10374 & 31u);
                                                            float v10464 = mad(-asfloat(v10422.z), v10456, mad(asfloat(v10422.y), v10454, 1.0));
                                                            float v10472 = sqrt(mad(4.0 * v10456, asfloat(select(or(asfloat(v10422.z) < 0.0, asfloat(v10422.z) > 0.0), v10422.z, 0x38d1b717u)), v10464 * v10464)) - v10464;
                                                            float v10475 = select(v10472 == 0.0, 0.0, v10472 * (1.0 / (asfloat(select(or(asfloat(v10422.z) < 0.0, asfloat(v10422.z) > 0.0), v10422.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v10422.z) < 0.0, asfloat(v10422.z) > 0.0), v10422.z, 0x38d1b717u)))));
                                                            float v10482 = select(v10454 == 0.0, 0.0, v10454 * (1.0 / mad(v10475, asfloat(v10422.z), 1.0)));
                                                            float v10488 = select(v10458 == 0.0, 0.0, v10458 * (1.0 / mad(asfloat(v10422.x), v10482, mad(v10475, asfloat(v10422.w), 1.0))));
                                                            [branch] if (((v10398.w >> 2u) & 1u) != 1u) { // 10358
                                                                float v10505 = select(1.0 > sqrt(mad(v10488, v10488, mad(v10482, v10482, v10475 * v10475))), 1.0, 0.0);
                                                                p10507 = v10505; p10508 = v10505; p10509 = v10505;
                                                            } else {
                                                                p10507 = select(abs(v10482) < 1.0, 1.0, 0.0); p10508 = select(abs(v10475) < 1.0, 1.0, 0.0); p10509 = select(abs(v10488) < 1.0, 1.0, 0.0);
                                                            }
                                                            uint4 v10517 = b128[(((v10377 + 1447u) << 4u) | 12u) >> 4u];
                                                            float v10524 = (((0.003921569 * p10509) * p10508) * p10507) * ((float)(v10517.w & 255u));
                                                            float v10525 = v10524 * v10383.y;
                                                            float v10527 = v10524 * v10383.x;
                                                            float v10528 = v10524 * v10383.z;
                                                            [branch] if ((v10398.w & 3u) == 0u) { // 10506
                                                                p10554 = p10363; p10555 = p10364; p10556 = p10365; p10557 = p10366; p10558 = p10367; p10559 = p10368; p10560 = v10527; p10561 = v10528; p10562 = v10525; p10563 = 0.0;
                                                                p10564 = 0.0; p10565 = 0.0;
                                                            } else {
                                                                float v10532 = 1.0 - v10524;
                                                                float v10542 = -v10524;
                                                                p10554 = v10532 * p10363; p10555 = v10532 * p10364; p10556 = v10532 * p10365; p10557 = mad(v10542, p10366, p10366); p10558 = mad(v10542, p10367, p10367);
                                                                p10559 = mad(v10542, p10368, p10368); p10560 = (v10527 - p10360) * v10524; p10561 = (v10528 - p10361) * v10524; p10562 = (v10525 - p10362) * v10524;
                                                                p10563 = (0.0 - p10372) * v10524; p10564 = (0.0 - p10369) * v10524; p10565 = (0.0 - p10370) * v10524;
                                                            }
                                                            v10568 = p10372 + p10563;
                                                            v10569 = p10369 + p10564;
                                                            v10570 = p10361 + p10561;
                                                            v10572 = p10362 + p10562;
                                                            v10573 = p10360 + p10560;
                                                            v10574 = p10565 + p10370;
                                                            v10577 = mad(mad(0.032258064 * ((-1.0) + p10371), (float)((v10398.w >> 8u) & 31u), 1.0 - p10371), v10524, p10371);
                                                            [branch] if (p10373 == v10459) { // 10553
                                                                break;
                                                            } else {
                                                                uint v10579 = p10359 + 1u;
                                                                [branch] if (v10579 < 4096u) { // 10578
                                                                    p10359 = v10579; p10360 = v10573; p10361 = v10570; p10362 = v10572; p10363 = p10554; p10364 = p10555; p10365 = p10556; p10366 = p10557; p10367 = p10558; p10368 = p10559;
                                                                    p10369 = v10569; p10370 = v10574; p10371 = v10577; p10372 = v10568; p10373 = v10459 ^ p10373;
                                                                } else {
                                                                    return;
                                                                }
                                                            }
                                                        }
                                                        p10584 = v10573; p10585 = v10570; p10586 = v10572; p10587 = p10554; p10588 = p10555; p10589 = p10556; p10590 = p10557; p10591 = p10558; p10592 = p10559; p10593 = v10569;
                                                        p10594 = v10574; p10595 = v10577; p10596 = v10568;
                                                    }
                                                    uint v10597 = p10337 + 1u;
                                                    [branch] if (v10597 == 2u) { // 10583
                                                        break;
                                                    } else {
                                                        p10337 = v10597; p10338 = p10584; p10339 = p10585; p10340 = p10586; p10341 = p10587; p10342 = p10588; p10343 = p10589; p10344 = p10590; p10345 = p10591; p10346 = p10592;
                                                        p10347 = p10593; p10348 = p10594; p10349 = p10595; p10350 = p10596;
                                                    }
                                                }
                                                p10603 = p10584; p10604 = p10585; p10605 = p10586; p10606 = p10587; p10607 = p10588; p10608 = p10589; p10609 = p10590; p10610 = p10591; p10611 = p10592; p10612 = p10593;
                                                p10613 = p10594; p10614 = p10595; p10615 = p10596;
                                            } else {
                                                p10603 = v10279; p10604 = v10274; p10605 = v10277; p10606 = v10059; p10607 = v10060; p10608 = v10061; p10609 = v10284; p10610 = v10283; p10611 = v10282; p10612 = v10297;
                                                p10613 = v10295; p10614 = 0.0; p10615 = v10295;
                                            }
                                        } else {
                                            p10603 = v10279; p10604 = v10274; p10605 = v10277; p10606 = v10059; p10607 = v10060; p10608 = v10061; p10609 = v10284; p10610 = v10283; p10611 = v10282; p10612 = v10297;
                                            p10613 = v10295; p10614 = 0.0; p10615 = v10295;
                                        }
                                        bool v10616 = 0.0 < p10613;
                                        float v10617 = 1.0 / p10613;
                                        float v10623 = select(p10615 == 0.0, 0.0, v10617 * p10615);
                                        [branch] if (0.0 == p10614) { // 10602
                                            float p10698, p10699, p10700, p10701;
                                            uint4 v10629 = b130[33u];
                                            uint4 v10634 = b130[34u];
                                            uint4 v10639 = b130[35u];
                                            float v10663 = asfloat(v10629.w) + mad(asfloat(v10629.z), v10253, mad(asfloat(v10629.y), v10252, asfloat(v10629.x) * v10251));
                                            float v10665 = asfloat(v10634.w) + mad(asfloat(v10634.z), v10253, mad(asfloat(v10634.y), v10252, asfloat(v10634.x) * v10251));
                                            float v10668 = mad(v10663, 2.0, -1.0);
                                            float v10670 = mad(v10665, 2.0, -1.0);
                                            [branch] if (or(abs(v10670) > 1.0, abs(v10668) > 1.0)) { // 10628
                                                p10698 = 1.0; p10699 = 0.0; p10700 = 0.0; p10701 = 0.0;
                                            } else {
                                                float4 v10686 = t20.SampleLevel(s2, float2(v10663, v10665), 1.0);
                                                p10698 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v10668)), asfloat(0x7fffffffu & asuint(v10670))))); p10699 = v10686.x; p10700 = v10686.y;
                                                p10701 = v10686.z;
                                            }
                                            float3 v10707 = t2.Load<float3>(1996u + v222);
                                            float v10714 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                            float v10716 = mad(v10707.z, v10251, v10707.x);
                                            float v10717 = mad(v10707.z, v10252, v10707.y);
                                            float4 v10718 = t23.SampleLevel(s2, float3(v10716, v10717, 0.0), 0.0);
                                            float4 v10722 = t13.SampleLevel(s2, float3(v10716, v10717, 0.0), 0.0);
                                            float4 v10728 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v9980))), 0.0);
                                            uint4 v10734 = b129[134u];
                                            uint4 v10736 = b129[148u];
                                            uint4 v10738 = b130[3u];
                                            uint4 v10740 = b129[162u];
                                            uint4 v10742 = b129[161u];
                                            float v10746 = saturate(asfloat(v10734.w) * v9980);
                                            uint4 v10749 = b129[68u];
                                            uint4 v10752 = b129[69u];
                                            float v10765 = saturate(mad(asfloat(v10736.z), max(max(p10609, p10610), p10611), -1.0) * (-2.0)) * select(v10616, select(p10612 == 0.0, 0.0, v10617 * p10612), p10612);
                                            float v10773 = mad(-v10765, v10765, 1.0);
                                            float v10777 = saturate(exp2((-1.442695) * min(p10701, max(0.0, mad(p10700, asfloat(v10639.w) + mad(asfloat(v10639.z), v10253, mad(asfloat(v10639.y), v10252, asfloat(v10639.x) * v10251)), -p10699)))) + asfloat(v10749.y));
                                            float v10782 = r129.Load<float>(1224u + v10031);
                                            float v10787 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                            float v10790 = mad(asfloat(v10749.z) - v10777, p10698, v10777);
                                            float v10795 = 0.07957747 * select(v10773 == 0.0, 0.0, v10773 * (1.0 / exp2(1.5 * log2(mad(-(v10001 + v10001), v10765, mad(v10765, v10765, 1.0))))));
                                            float v10800 = v10790 * p10144;
                                            float v10823 = saturate(1.3333334 * ((-0.25) + v10790));
                                            float v10825 = asfloat(v10742.z) * p10144;
                                            float v10829 = select(v10616, v10623, 1.0);
                                            float v10833 = (v10039.x * v10058) * v10823;
                                            float v10834 = (v10039.y * v10058) * v10823;
                                            float v10835 = (v10039.z * v10058) * v10823;
                                            float v10837 = (mad(v10714 * (0.88622755 * (v10718.x - v10722.x)), v10746, v10714 * (0.88622755 * v10722.x)) * v10829) * v10825;
                                            float v10838 = (mad(v10714 * (0.88622755 * (v10718.y - v10722.y)), v10746, v10714 * (0.88622755 * v10722.y)) * v10829) * v10825;
                                            float v10840 = (mad(v10714 * (0.88622755 * (v10718.z - v10722.z)), v10746, v10714 * (0.88622755 * v10722.z)) * v10829) * v10825;
                                            float v10868 = select(and(v10738.w == 0u, v10616), v10623, 1.0);
                                            p10874 = mad(max(min(v10835, 0.0), min(max(v10835, 0.0), v10782)) * p10144, v10868, mad(mad(v10787 * ((asfloat(v10752.z) * v10800) * v10728.z), v10795, v10840), p10611, (asfloat(v10740.w) * p10606) * v10840));
                                            p10875 = mad(max(min(v10834, 0.0), min(max(v10834, 0.0), v10782)) * p10144, v10868, mad(mad(v10787 * ((asfloat(v10752.y) * v10800) * v10728.y), v10795, v10838), p10610, (asfloat(v10740.w) * p10607) * v10838));
                                            p10876 = mad(max(min(v10833, 0.0), min(max(v10833, 0.0), v10782)) * p10144, v10868, mad(mad(v10787 * ((asfloat(v10752.x) * v10800) * v10728.x), v10795, v10837), p10609, (asfloat(v10740.w) * p10608) * v10837));
                                        } else {
                                            p10874 = 0.0; p10875 = 0.0; p10876 = 0.0;
                                        }
                                        float v10877 = (-1.442695) * v9975;
                                        float v10885 = exp2(v10877 * p10603);
                                        float v10886 = exp2(v10877 * p10605);
                                        float v10887 = exp2(v10877 * p10604);
                                        float v10896 = (-200.0) + (v9818 - v9819);
                                        float v10898 = ((1.0 - v10887) * p10874) * (1.0 / max(1e-06f, p10604));
                                        float v10899 = ((1.0 - v10885) * p10876) * (1.0 / max(1e-06f, p10603));
                                        float v10900 = ((1.0 - v10886) * p10875) * (1.0 / max(1e-06f, p10605));
                                        float v10901 = 200.0 + v9819;
                                        [branch] if (0.0 < v10896) { // 10873
                                            float p11044, p11045, p11046, p11047, p11048, p11049, p11050, p11051, p11118, p11450, p11451, p11452, p11453, p11454, p11455, p11456;
                                            float p11457, p11458, p11459, p11460, p11461, p11462, p11723, p11724, p11725;
                                            float v10907 = min(v10896, max(0.01, v9965 - v10901));
                                            float v10910 = saturate(asfloat(v9958.x) * v10901);
                                            float v10911 = min(mad(0.5, v10907, v10901), v9965);
                                            float v10912 = mad(v10911, v465, v9824);
                                            float v10913 = mad(v10911, v458, v9826);
                                            float v10914 = mad(v10911, v476, v9828);
                                            float v10915 = v10912 - v9748.y;
                                            float v10916 = v10913 - v9748.x;
                                            float v10917 = asfloat(v9755.z) + v10914;
                                            float v10921 = sqrt(mad(v10917, v10917, mad(v10916, v10916, v10915 * v10915)));
                                            float v10923 = asfloat(v9952.w) * (asfloat(v9952.z) - v10910);
                                            float v10924 = v10921 - asfloat(v9755.z);
                                            float v10928 = asfloat(v9952.z) * v10910;
                                            float v10950 = exp2(log2(saturate(0.00025 * v10924)) * 0.5);
                                            float4 v10952 = t16.SampleLevel(s2, float2(v10950, 0.375), 0.0);
                                            float4 v10956 = t16.SampleLevel(s2, float2(v10950, 0.125), 0.0);
                                            float4 v10960 = t16.SampleLevel(s2, float2(v10950, 0.625), 0.0);
                                            float v10964 = mad(v10056, saturate(mad(v10921, asfloat(v9958.y), asfloat(v9958.z))), asfloat(v9956.x)) * mad(v10048, saturate(select(select(asfloat(v9952.z) > v10910, false, v9783), mad(((-1.0) + v10910) * v10016, 1.0 / ((1.000001 - v10910) - v10923), 1.0), select(v10928 == 0.0, 0.0, v10928 * (1.0 / (v10923 + v10910))))), 1.0);
                                            float v10965 = v10952.z * v10964;
                                            float v10966 = v10952.y * v10964;
                                            float v10967 = v10952.x * v10964;
                                            float v10968 = v10960.z * v10964;
                                            float v10969 = v10960.y * v10964;
                                            float v10971 = max(max(v10967, v10966), v10965);
                                            float v10972 = v10960.x * v10964;
                                            [branch] if (v10033 > v10914) { // 10904
                                                uint4 v10980 = b129[33u];
                                                uint4 v10983 = b129[34u];
                                                uint4 v10994 = b129[167u];
                                                uint4 v10996 = b129[179u];
                                                float4 v10998 = t22.SampleLevel(s0, float2(mad(asfloat(v10980.x), v10913, asfloat(v10983.x)), mad(-asfloat(v10980.y), v10912, 1.0 - asfloat(v10983.y))), 0.0);
                                                float v11005 = v10998.x - v10914;
                                                float v11013 = saturate(select(v11005 == 0.0, 0.0, v11005 * (1.0 / ((1e-07f) + asfloat(v10994.w))))) * v10998.z;
                                                float v11015 = select(v10914 < (v10998.y - asfloat(v10996.x)), 0.0, 1.0);
                                                [branch] if (0.0 < v11013) { // 10979
                                                    uint4 v11019 = b129[51u];
                                                    uint4 v11023 = b129[57u];
                                                    float v11028 = asfloat(v11019.x) * v11013;
                                                    float v11030 = asfloat(v11019.y) * v11013;
                                                    float v11032 = asfloat(v11019.z) * v11013;
                                                    p11044 = mad(asfloat(v11023.z), v11013, v10968); p11045 = mad(asfloat(v11023.y), v11013, v10969); p11046 = mad(asfloat(v11023.x), v11013, v10972); p11047 = v11028;
                                                    p11048 = v11030; p11049 = v11032; p11050 = v11015; p11051 = max(max(v11028, v11030), v11032);
                                                } else {
                                                    p11044 = v10968; p11045 = v10969; p11046 = v10972; p11047 = 0.0; p11048 = 0.0; p11049 = 0.0; p11050 = v11015; p11051 = 0.0;
                                                }
                                            } else {
                                                p11044 = v10968; p11045 = v10969; p11046 = v10972; p11047 = 0.0; p11048 = 0.0; p11049 = 0.0; p11050 = 1.0; p11051 = 0.0;
                                            }
                                            float v11052 = -v10924;
                                            float v11057 = saturate(select(v11052 == 0.0, 0.0, v11052 * v10147) + 1.0);
                                            float4 v11062 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v10158.z), v11057, v10913), asfloat(v10161.x), 0.5), mad(mad(asfloat(v10158.w), v11057, v10912), asfloat(v10161.x), 0.5)), 0.0);
                                            float v11069 = saturate(((-(v10924 - asfloat(v10163.x))) * asfloat(v10163.y)) + 1.0);
                                            float v11073 = saturate(((-(v10924 - asfloat(v10167.x))) * asfloat(v10167.y)) + 1.0);
                                            float v11079 = mad(asfloat(v10167.z), (v11073 * v11073) * v11073, asfloat(v10163.z) * ((v11069 * v11069) * v11069));
                                            [branch] if (or(0.0 < v11062.x, 0.0 > v11062.x)) { // 11043
                                                uint4 v11100 = b129[131u];
                                                uint4 v11102 = b129[169u];
                                                float v11106 = saturate((v10924 - asfloat(v9751.x)) * asfloat(v9751.z)) - ((-0.05) + asfloat(v11100.w));
                                                p11118 = asfloat(v11102.w) * (saturate(select((-v11106) == 0.0, 0.0, (-20.0) * v11106) + 1.0) * v11062.x);
                                            } else {
                                                p11118 = 0.0;
                                            }
                                            float v11122 = asfloat(v231.x) + v10913;
                                            float v11123 = asfloat(v231.y) + v10912;
                                            float v11124 = asfloat(v231.z) + v10914;
                                            float v11125 = mad(asfloat(v10261.z), p11118, mad(asfloat(v10171.z), v11079, p11044));
                                            float v11128 = mad(asfloat(v10261.y), p11118, mad(asfloat(v10171.y), v11079, p11045));
                                            float v11138 = (max(max(asfloat(v10154.x) * v11079, asfloat(v10154.y) * v11079), asfloat(v10154.z) * v11079) + p11051) + max(max(asfloat(v10257.x) * p11118, asfloat(v10257.y) * p11118), asfloat(v10257.z) * p11118);
                                            float v11139 = mad(asfloat(v10261.x), p11118, mad(asfloat(v10171.x), v11079, p11046));
                                            float v11141 = saturate(mad(select(v11123 == 0.0, 0.0, v11123 * v10275), 0.5, 0.5));
                                            float v11143 = saturate(mad(select(v11122 == 0.0, 0.0, v11122 * v10275), 0.5, 0.5));
                                            float v11145 = saturate(mad(select(v11124 == 0.0, 0.0, v11124 * v10275), 0.5, 0.5));
                                            float v11146 = v11138 + v10971;
                                            float v11150 = mad(asfloat(v10257.z), p11118, mad(asfloat(v10154.z), v11079, p11049));
                                            float v11151 = mad(asfloat(v10257.y), p11118, mad(asfloat(v10154.y), v11079, p11048));
                                            float v11152 = mad(asfloat(v10257.x), p11118, mad(asfloat(v10154.x), v11079, p11047));
                                            float v11153 = mad(asfloat(v10050.y), v11138, asfloat(v10050.x) * v10971);
                                            [branch] if (and(0.0 < v11145, and(0.0 < v11143, 0.0 < v11141))) { // 11117
                                                [branch] if (and(1.0 > v11145, and(1.0 > v11141, 1.0 > v11143))) { // 11157
                                                    uint p11184;
                                                    float p11185, p11186, p11187, p11188, p11189, p11190, p11191, p11192, p11193, p11194, p11195, p11196, p11197, p11431, p11432, p11433;
                                                    float p11434, p11435, p11436, p11437, p11438, p11439, p11440, p11441, p11442, p11443;
                                                    float v11169 = asfloat(v10254.x) + (-1.0);
                                                    uint v11180 = (uint)min(v11169, (float)((uint)(asfloat(v10254.x) * v11143)));
                                                    uint v11181 = (uint)min(v11169, (float)((uint)(asfloat(v10254.x) * v11141)));
                                                    uint v11182 = (uint)(min(v11169, (float)((uint)(asfloat(v10254.x) * v11145))) * 2.0);
                                                    p11184 = 0u; p11185 = v11125; p11186 = v11128; p11187 = v11139; p11188 = v11152; p11189 = v11151; p11190 = v11150; p11191 = v10965; p11192 = v10966; p11193 = v10967;
                                                    p11194 = v11153; p11195 = v11146; p11196 = 0.0; p11197 = v11146;
                                                    [loop] while (true) { // 11183
                                                        uint4 v11199 = t9.Load(uint4(v11180, v11181, p11184 + v11182, 0u));
                                                        [branch] if (v11199.x == 0u) { // 11183
                                                            p11431 = p11185; p11432 = p11186; p11433 = p11187; p11434 = p11188; p11435 = p11189; p11436 = p11190; p11437 = p11191; p11438 = p11192; p11439 = p11193; p11440 = p11194;
                                                            p11441 = p11195; p11442 = p11196; p11443 = p11197;
                                                        } else {
                                                            float v11415, v11416, v11417, v11419, v11420, v11421, v11424, p11207, p11208, p11209, p11210, p11211, p11212, p11213, p11214, p11215;
                                                            float p11216, p11217, p11218, p11219, p11354, p11355, p11356, p11401, p11402, p11403, p11404, p11405, p11406, p11407, p11408, p11409;
                                                            float p11410, p11411, p11412;
                                                            uint p11206, p11220;
                                                            uint v11204 = p11184 << 5u;
                                                            p11206 = 0u; p11207 = p11185; p11208 = p11186; p11209 = p11187; p11210 = p11188; p11211 = p11189; p11212 = p11190; p11213 = p11191; p11214 = p11192; p11215 = p11193;
                                                            p11216 = p11194; p11217 = p11195; p11218 = p11196; p11219 = p11197; p11220 = v11199.x;
                                                            [loop] while (true) { // 11205
                                                                uint v11221 = firstbitlow(p11220);
                                                                uint v11222 = v11221 + v11204;
                                                                uint v11224 = v11222 * 9u;
                                                                uint v11226 = v11224 + 1443u;
                                                                uint v11227 = v11226 << 4u;
                                                                uint v11228 = v11224 + 1448u;
                                                                float4 v11230 = t7[min((v11222 << 1u) | 1u, 0x7ffffffu)];
                                                                uint v11234 = v11228 << 4u;
                                                                uint4 v11236 = b128[v11226 & 0xfffffffu];
                                                                uint4 v11240 = b128[(v11227 + 4u) >> 4u];
                                                                uint4 v11245 = b128[(v11227 + 16u) >> 4u];
                                                                uint4 v11248 = b128[v11228 & 0xfffffffu];
                                                                uint4 v11252 = b128[(v11234 + 4u) >> 4u];
                                                                uint4 v11257 = b128[(v11234 + 16u) >> 4u];
                                                                uint4 v11263 = b128[(v11234 + 32u) >> 4u];
                                                                uint4 v11269 = b128[(v11234 + 48u) >> 4u];
                                                                float v11275 = v11122 - asfloat(v11236.x);
                                                                float v11277 = v11123 - asfloat(v11240.y);
                                                                float v11279 = v11124 - asfloat(v11240.z);
                                                                float v11301 = mad(asfloat(v11263.z), v11279, mad(asfloat(v11257.z), v11277, asfloat(v11252.z) * v11275));
                                                                float v11303 = mad(asfloat(v11263.y), v11279, mad(asfloat(v11257.y), v11277, asfloat(v11252.y) * v11275));
                                                                float v11305 = mad(asfloat(v11263.x), v11279, mad(asfloat(v11257.x), v11277, asfloat(v11248.x) * v11275));
                                                                uint v11306 = 1u << (v11221 & 31u);
                                                                float v11311 = mad(-asfloat(v11269.z), v11303, mad(asfloat(v11269.y), v11301, 1.0));
                                                                float v11319 = sqrt(mad(4.0 * v11303, asfloat(select(or(asfloat(v11269.z) < 0.0, asfloat(v11269.z) > 0.0), v11269.z, 0x38d1b717u)), v11311 * v11311)) - v11311;
                                                                float v11322 = select(v11319 == 0.0, 0.0, v11319 * (1.0 / (asfloat(select(or(asfloat(v11269.z) < 0.0, asfloat(v11269.z) > 0.0), v11269.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v11269.z) < 0.0, asfloat(v11269.z) > 0.0), v11269.z, 0x38d1b717u)))));
                                                                float v11329 = select(v11301 == 0.0, 0.0, v11301 * (1.0 / mad(v11322, asfloat(v11269.z), 1.0)));
                                                                float v11335 = select(v11305 == 0.0, 0.0, v11305 * (1.0 / mad(asfloat(v11269.x), v11329, mad(v11322, asfloat(v11269.w), 1.0))));
                                                                [branch] if (((v11245.w >> 2u) & 1u) != 1u) { // 11205
                                                                    float v11352 = select(1.0 > sqrt(mad(v11335, v11335, mad(v11329, v11329, v11322 * v11322))), 1.0, 0.0);
                                                                    p11354 = v11352; p11355 = v11352; p11356 = v11352;
                                                                } else {
                                                                    p11354 = select(abs(v11329) < 1.0, 1.0, 0.0); p11355 = select(abs(v11322) < 1.0, 1.0, 0.0); p11356 = select(abs(v11335) < 1.0, 1.0, 0.0);
                                                                }
                                                                uint4 v11364 = b128[(((v11224 + 1447u) << 4u) | 12u) >> 4u];
                                                                float v11371 = (((0.003921569 * p11356) * p11355) * p11354) * ((float)(v11364.w & 255u));
                                                                float v11372 = v11371 * v11230.y;
                                                                float v11374 = v11371 * v11230.x;
                                                                float v11375 = v11371 * v11230.z;
                                                                [branch] if ((v11245.w & 3u) == 0u) { // 11353
                                                                    p11401 = p11210; p11402 = p11211; p11403 = p11212; p11404 = p11213; p11405 = p11214; p11406 = p11215; p11407 = v11374; p11408 = v11375; p11409 = v11372; p11410 = 0.0;
                                                                    p11411 = 0.0; p11412 = 0.0;
                                                                } else {
                                                                    float v11379 = 1.0 - v11371;
                                                                    float v11389 = -v11371;
                                                                    p11401 = mad(v11389, p11210, p11210); p11402 = mad(v11389, p11211, p11211); p11403 = mad(v11389, p11212, p11212); p11404 = v11379 * p11213; p11405 = v11379 * p11214;
                                                                    p11406 = v11379 * p11215; p11407 = (v11374 - p11209) * v11371; p11408 = (v11375 - p11207) * v11371; p11409 = (v11372 - p11208) * v11371; p11410 = (0.0 - p11219) * v11371;
                                                                    p11411 = (0.0 - p11216) * v11371; p11412 = (0.0 - p11217) * v11371;
                                                                }
                                                                v11415 = p11219 + p11410;
                                                                v11416 = p11216 + p11411;
                                                                v11417 = p11207 + p11408;
                                                                v11419 = p11208 + p11409;
                                                                v11420 = p11209 + p11407;
                                                                v11421 = p11412 + p11217;
                                                                v11424 = mad(mad(0.032258064 * ((-1.0) + p11218), (float)((v11245.w >> 8u) & 31u), 1.0 - p11218), v11371, p11218);
                                                                [branch] if (p11220 == v11306) { // 11400
                                                                    break;
                                                                } else {
                                                                    uint v11426 = p11206 + 1u;
                                                                    [branch] if (v11426 < 4096u) { // 11425
                                                                        p11206 = v11426; p11207 = v11417; p11208 = v11419; p11209 = v11420; p11210 = p11401; p11211 = p11402; p11212 = p11403; p11213 = p11404; p11214 = p11405; p11215 = p11406;
                                                                        p11216 = v11416; p11217 = v11421; p11218 = v11424; p11219 = v11415; p11220 = v11306 ^ p11220;
                                                                    } else {
                                                                        return;
                                                                    }
                                                                }
                                                            }
                                                            p11431 = v11417; p11432 = v11419; p11433 = v11420; p11434 = p11401; p11435 = p11402; p11436 = p11403; p11437 = p11404; p11438 = p11405; p11439 = p11406; p11440 = v11416;
                                                            p11441 = v11421; p11442 = v11424; p11443 = v11415;
                                                        }
                                                        uint v11444 = p11184 + 1u;
                                                        [branch] if (v11444 == 2u) { // 11430
                                                            break;
                                                        } else {
                                                            p11184 = v11444; p11185 = p11431; p11186 = p11432; p11187 = p11433; p11188 = p11434; p11189 = p11435; p11190 = p11436; p11191 = p11437; p11192 = p11438; p11193 = p11439;
                                                            p11194 = p11440; p11195 = p11441; p11196 = p11442; p11197 = p11443;
                                                        }
                                                    }
                                                    p11450 = p11431; p11451 = p11432; p11452 = p11433; p11453 = p11434; p11454 = p11435; p11455 = p11436; p11456 = p11437; p11457 = p11438; p11458 = p11439; p11459 = p11440;
                                                    p11460 = p11441; p11461 = p11442; p11462 = p11443;
                                                } else {
                                                    p11450 = v11125; p11451 = v11128; p11452 = v11139; p11453 = v11152; p11454 = v11151; p11455 = v11150; p11456 = v10965; p11457 = v10966; p11458 = v10967; p11459 = v11153;
                                                    p11460 = v11146; p11461 = 0.0; p11462 = v11146;
                                                }
                                            } else {
                                                p11450 = v11125; p11451 = v11128; p11452 = v11139; p11453 = v11152; p11454 = v11151; p11455 = v11150; p11456 = v10965; p11457 = v10966; p11458 = v10967; p11459 = v11153;
                                                p11460 = v11146; p11461 = 0.0; p11462 = v11146;
                                            }
                                            bool v11463 = 0.0 < p11460;
                                            float v11464 = 1.0 / p11460;
                                            float v11470 = select(p11462 == 0.0, 0.0, v11464 * p11462);
                                            [branch] if (0.0 == p11461) { // 11449
                                                float p11546, p11547, p11548, p11549;
                                                uint4 v11476 = b130[33u];
                                                uint4 v11481 = b130[34u];
                                                uint4 v11486 = b130[35u];
                                                float v11510 = asfloat(v11476.w) + mad(asfloat(v11476.z), v11124, mad(asfloat(v11476.y), v11123, asfloat(v11476.x) * v11122));
                                                float v11512 = asfloat(v11481.w) + mad(asfloat(v11481.z), v11124, mad(asfloat(v11481.y), v11123, asfloat(v11481.x) * v11122));
                                                float v11515 = mad(v11510, 2.0, -1.0);
                                                float v11517 = mad(v11512, 2.0, -1.0);
                                                [branch] if (or(abs(v11517) > 1.0, abs(v11515) > 1.0)) { // 11475
                                                    p11546 = 1.0; p11547 = 0.0; p11548 = 0.0; p11549 = 0.0;
                                                } else {
                                                    float4 v11540 = t20.SampleLevel(s2, float2(v11510, v11512), 1.0);
                                                    p11546 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v11515)), asfloat(0x7fffffffu & asuint(v11517))))); p11547 = v11540.x; p11548 = v11540.y;
                                                    p11549 = v11540.z;
                                                }
                                                uint4 v11560 = b129[134u];
                                                uint4 v11562 = b129[148u];
                                                uint4 v11564 = b129[161u];
                                                uint4 v11566 = b129[162u];
                                                uint4 v11568 = b130[3u];
                                                float3 v11571 = t2.Load<float3>(1996u + v222);
                                                float v11579 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                                uint4 v11581 = b129[68u];
                                                uint4 v11584 = b129[69u];
                                                float4 v11588 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v10914))), 0.0);
                                                float v11597 = saturate(asfloat(v11560.w) * v10914);
                                                float v11600 = asfloat(v11564.z) * p11050;
                                                float v11601 = mad(v11571.z, v11122, v11571.x);
                                                float v11602 = mad(v11571.z, v11123, v11571.y);
                                                float4 v11609 = t13.SampleLevel(s2, float3(v11601, v11602, 0.0), 0.0);
                                                float4 v11613 = t23.SampleLevel(s2, float3(v11601, v11602, 0.0), 0.0);
                                                float v11617 = saturate(mad(asfloat(v11562.z), max(max(p11453, p11454), p11455), -1.0) * (-2.0)) * select(v11463, select(p11459 == 0.0, 0.0, v11464 * p11459), p11459);
                                                float v11620 = saturate(exp2((-1.442695) * min(p11549, max(0.0, mad(p11548, asfloat(v11486.w) + mad(asfloat(v11486.z), v11124, mad(asfloat(v11486.y), v11123, asfloat(v11486.x) * v11122)), -p11547)))) + asfloat(v11581.y));
                                                float v11622 = r129.Load<float>(1224u + v10031);
                                                float v11627 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                                float v11634 = mad(-v11617, v11617, 1.0);
                                                float v11638 = mad(asfloat(v11581.z) - v11620, p11546, v11620);
                                                float v11642 = v11638 * p11050;
                                                float v11647 = saturate(1.3333334 * ((-0.25) + v11638));
                                                float v11653 = (v10956.x * v10964) * v11647;
                                                float v11654 = (v10956.y * v10964) * v11647;
                                                float v11655 = (v10956.z * v10964) * v11647;
                                                float v11676 = 0.07957747 * select(v11634 == 0.0, 0.0, v11634 * (1.0 / exp2(1.5 * log2(mad(-(v10001 + v10001), v11617, mad(v11617, v11617, 1.0))))));
                                                float v11701 = select(v11463, v11470, 1.0);
                                                float v11705 = (mad(v11579 * (0.88622755 * (v11613.y - v11609.y)), v11597, v11579 * (0.88622755 * v11609.y)) * v11701) * v11600;
                                                float v11706 = (mad(v11579 * (0.88622755 * (v11613.x - v11609.x)), v11597, v11579 * (0.88622755 * v11609.x)) * v11701) * v11600;
                                                float v11707 = (mad(v11579 * (0.88622755 * (v11613.z - v11609.z)), v11597, v11579 * (0.88622755 * v11609.z)) * v11701) * v11600;
                                                float v11717 = select(and(v11568.w == 0u, v11463), v11470, 1.0);
                                                p11723 = mad(max(min(v11655, 0.0), min(max(v11655, 0.0), v11622)) * p11050, v11717, mad(mad(v11627 * ((asfloat(v11584.z) * v11642) * v11588.z), v11676, v11707), p11455, (asfloat(v11566.w) * p11456) * v11707));
                                                p11724 = mad(max(min(v11654, 0.0), min(max(v11654, 0.0), v11622)) * p11050, v11717, mad(mad(v11627 * ((asfloat(v11584.y) * v11642) * v11588.y), v11676, v11705), p11454, (asfloat(v11566.w) * p11457) * v11705));
                                                p11725 = mad(max(min(v11653, 0.0), min(max(v11653, 0.0), v11622)) * p11050, v11717, mad(mad(v11627 * ((asfloat(v11584.x) * v11642) * v11588.x), v11676, v11706), p11453, (asfloat(v11566.w) * p11458) * v11706));
                                            } else {
                                                p11723 = 0.0; p11724 = 0.0; p11725 = 0.0;
                                            }
                                            float v11726 = (-1.442695) * v10907;
                                            float v11734 = exp2(v11726 * p11452);
                                            float v11735 = exp2(v11726 * p11451);
                                            float v11736 = exp2(v11726 * p11450);
                                            p11768 = mad(((1.0 - v11736) * p11723) * (1.0 / max(1e-06f, p11450)), v10887, v10898); p11769 = select(or(v11736 == 0.0, v10887 == 0.0), 0.0, v11736 * v10887);
                                            p11770 = select(or(v11735 == 0.0, v10886 == 0.0), 0.0, v11735 * v10886); p11771 = select(or(v11734 == 0.0, v10885 == 0.0), 0.0, v11734 * v10885);
                                            p11772 = mad(((1.0 - v11735) * p11724) * (1.0 / max(1e-06f, p11451)), v10886, v10900);
                                            p11773 = mad(((1.0 - v11734) * p11725) * (1.0 / max(1e-06f, p11452)), v10885, v10899);
                                        } else {
                                            p11768 = v10898; p11769 = v10887; p11770 = v10886; p11771 = v10885; p11772 = v10900; p11773 = v10899;
                                        }
                                        p11786 = mad((-1.0) + p11769, v9717, 1.0); p11787 = p11773 * v9717; p11788 = mad((-1.0) + p11770, v9717, 1.0); p11789 = p11768 * v9717;
                                        p11790 = mad((-1.0) + p11771, v9717, 1.0); p11791 = p11772 * v9717;
                                    } else {
                                        p11786 = 1.0; p11787 = 0.0; p11788 = 1.0; p11789 = 0.0; p11790 = 1.0; p11791 = 0.0;
                                    }
                                }
                                uint4 v11792 = b129[161u];
                                float v11799 = max(0.05, saturate(mad(v596, asfloat(v11792.x), asfloat(v11792.y))));
                                float v11800 = v11799 * p11790;
                                float v11801 = v11799 * p11788;
                                float v11802 = v11799 * p11786;
                                uint4 v11803 = b129[135u];
                                [branch] if (v9703 < abs(asfloat(v11803.x))) { // 11785
                                    float v11810 = abs(v458);
                                    float v11811 = abs(v465);
                                    float v11812 = abs(v476);
                                    bool v11815 = and(v11812 >= v11810, v11812 >= v11811);
                                    bool v11816 = v11811 >= v11810;
                                    bool v11820 = v465 < 0.0;
                                    float v11821 = -v465;
                                    bool v11825 = v476 < 0.0;
                                    bool v11826 = v458 < 0.0;
                                    float v11837 = 1.0 / abs(select(v11815, v476, select(v11816, v465, v458)) * 2.0);
                                    float v11842 = mad((select(v11815, select(v11825, v705, v458), select(v11816, v458, select(v11826, v476, v710))) * v11837) + 1.5, 2.0, -3.0);
                                    float v11843 = mad((select(v11815, v11821, select(v11816, select(v11820, v710, v476), v11821)) * v11837) + 1.5, 2.0, -3.0);
                                    float v11844 = -v11842;
                                    float v11845 = -v11843;
                                    uint v11846 = (uint)select(v11815, select(v11825, 5.0, 4.0), select(v11816, select(v11820, 3.0, 2.0), select(v11826, 1.0, 0.0)));
                                    bool v11847 = v11846 == 1u;
                                    bool v11849 = v11846 == 2u;
                                    bool v11850 = v11846 == 3u;
                                    bool v11852 = v11846 == 4u;
                                    bool v11855 = v11846 == 5u;
                                    float v11856 = select(v11855, v11844, select(or(v11852, or(v11850, v11849)), v11842, select(v11847, -1.0, 1.0)));
                                    float v11860 = select(or(v11855, v11852), v11845, select(v11850, -1.0, select(v11849, 1.0, v11845)));
                                    float v11865 = select(v11855, -1.0, select(v11852, 1.0, select(v11850, v11845, select(v11849, v11843, select(v11847, v11842, v11844)))));
                                    float4 v11866 = t26.SampleLevel(s2, float3(v11856, v11860, v11865), 0.0);
                                    float2 v11871 = t2.Load<float2>(600u + v222);
                                    uint4 v11874 = b129[62u];
                                    uint4 v11877 = b129[145u];
                                    float v11882 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                    float v11884 = v712 - v11871.y;
                                    float v11885 = v9690 - v11871.y;
                                    float v11886 = v9689 - v11871.x;
                                    float v11887 = v708 - v11871.x;
                                    float v11889 = asfloat(v11877.z) + v704;
                                    float v11892 = asfloat(v11877.z) + v631;
                                    bool v11909 = 0.0 < saturate(((sqrt(mad(v11889, v11889, mad(v11887, v11887, v11884 * v11884))) - asfloat(v11877.z)) - asfloat(v11874.x)) * asfloat(v11874.z));
                                    bool v11910 = 0.0 < saturate(((sqrt(mad(v11892, v11892, mad(v11886, v11886, v11885 * v11885))) - asfloat(v11877.z)) - asfloat(v11874.x)) * asfloat(v11874.z));
                                    float v11911 = v11882 * v11866.z;
                                    float v11912 = v11882 * v11866.y;
                                    float v11913 = v11882 * v11866.x;
                                    [branch] if (select(v11910, v11909, !v11909)) { // 11809
                                        p11937 = v11802; p11938 = p11787; p11939 = v11801; p11940 = p11789; p11941 = v11800; p11942 = p11791;
                                    } else {
                                        float4 v11917 = t27.SampleLevel(s2, float3(v11856, v11860, v11865), 0.0);
                                        p11937 = v11917.z * v11802; p11938 = select(v11910, mad(v11917.x, p11787, v11913), mad(v11913, v11800, p11787)); p11939 = v11917.y * v11801;
                                        p11940 = select(v11910, mad(v11917.z, p11789, v11911), mad(v11911, v11802, p11789)); p11941 = v11917.x * v11800;
                                        p11942 = select(v11910, mad(v11917.y, p11791, v11912), mad(v11912, v11801, p11791));
                                    }
                                } else {
                                    p11937 = v11802; p11938 = p11787; p11939 = v11801; p11940 = p11789; p11941 = v11800; p11942 = p11791;
                                }
                                p11954 = p11940 * p1802; p11955 = mad((-1.0) + p11941, p1802, 1.0); p11956 = mad((-1.0) + p11937, p1802, 1.0); p11957 = mad((-1.0) + p11939, p1802, 1.0);
                                p11958 = p11938 * p1802; p11959 = p11942 * p1802;
                            }
                            bool v11963 = !v638;
                            bool v11966 = select(v780, !v638, v11963);
                            [branch] if (select((1u & (p694 >> 22u)) == 1u, select(v9688, false, v11966), true)) { // 11953
                                p13286 = 1.0; p13287 = 1.0; p13288 = 1.0; p13289 = 0.0; p13290 = 0.0; p13291 = 0.0;
                            } else {
                                float p12118, p12119, p12120, p12121, p12122, p12123, p12153, p12154, p12155, p12156, p12157, p12158, p12204, p12205, p12206, p12207;
                                float p12208, p12209, p13183, p13184, p13185, p13254, p13255, p13256;
                                float v11980 = select(and(v636, v635), 0.0, v9698);
                                bool v11982 = select(v780, select(v638, false, v600), v11963);
                                float v11993 = mad(v11980, v458, v9689);
                                float v11994 = mad(v11980, v465, v9690);
                                uint4 v11995 = b129[115u];
                                uint4 v12000 = b129[116u];
                                [branch] if ((v11995.w & 8u) == 0u) { // 11969
                                    p12118 = asfloat(v11995.z); p12119 = asfloat(v11995.y); p12120 = asfloat(v11995.x); p12121 = asfloat(v12000.y); p12122 = asfloat(v12000.z); p12123 = asfloat(v12000.x);
                                } else {
                                    uint4 v12007 = b133[0u];
                                    uint4 v12012 = b133[1u];
                                    float v12020 = v11993 - asfloat(v12012.x);
                                    float v12024 = v11993 - asfloat(v12007.x);
                                    float v12034 = select(v12020 == 0.0, 0.0, v12020 * (1.0 / asfloat(v12012.z)));
                                    float v12039 = mad(-(v11994 - asfloat(v12012.y)), 1.0 / asfloat(v12012.w), 1.0);
                                    float v12042 = select(v12024 == 0.0, 0.0, v12024 * (1.0 / asfloat(v12007.z)));
                                    float v12044 = mad(-(v11994 - asfloat(v12007.y)), 1.0 / asfloat(v12007.w), 1.0);
                                    float4 v12045 = t30.SampleLevel(s2, float2(v12034, v12039), 0.0);
                                    float4 v12050 = t29.SampleLevel(s2, float2(v12042, v12044), 0.0);
                                    float4 v12055 = t31.SampleLevel(s2, float2(v12034, v12039), 0.0);
                                    float4 v12060 = t28.SampleLevel(s2, float2(v12042, v12044), 0.0);
                                    float v12071 = abs(mad(-0.5, asfloat(v12012.z), v11993) - asfloat(v12012.x));
                                    float v12076 = abs(mad(-0.5, asfloat(v12012.w), v11994) - asfloat(v12012.y));
                                    float v12084 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v12071 == 0.0, 0.0, v12071 * (1.0 / (asfloat(v12012.z) * 0.5)))), saturate(select(v12076 == 0.0, 0.0, v12076 * (1.0 / (asfloat(v12012.w) * 0.5)))))));
                                    float v12087 = (v12084 * v12084) * mad(-2.0, v12084, 3.0);
                                    float v12098 = mad(v12087, v12050.w - v12045.w, v12045.w);
                                    float v12102 = mad(v12087, v12060.w - v12055.w, v12055.w);
                                    p12118 = mad(v12087, v12050.z - v12045.z, v12045.z) * v12098; p12119 = mad(v12087, v12050.y - v12045.y, v12045.y) * v12098;
                                    p12120 = mad(v12087, v12050.x - v12045.x, v12045.x) * v12098; p12121 = mad(v12087, v12060.y - v12055.y, v12055.y) * v12102;
                                    p12122 = mad(v12087, v12060.z - v12055.z, v12055.z) * v12102; p12123 = mad(v12087, v12060.x - v12055.x, v12055.x) * v12102;
                                }
                                [branch] if ((v11995.w & 40u) != 40u) { // 12117
                                    p12153 = p12118; p12154 = p12119; p12155 = p12120; p12156 = p12121; p12157 = p12122; p12158 = p12123;
                                } else {
                                    p12153 = asfloat(v11995.z) * p12118; p12154 = asfloat(v11995.y) * p12119; p12155 = asfloat(v11995.x) * p12120; p12156 = asfloat(v12000.y) * p12121;
                                    p12157 = asfloat(v12000.z) * p12122; p12158 = asfloat(v12000.x) * p12123;
                                }
                                [branch] if ((v11995.w & 16u) == 0u) { // 12152
                                    p12204 = p12153; p12205 = p12154; p12206 = p12155; p12207 = p12156; p12208 = p12157; p12209 = p12158;
                                } else {
                                    uint4 v12162 = b129[112u];
                                    uint4 v12167 = b129[113u];
                                    p12204 = mad(asfloat(v12162.w), asfloat(v12162.z) - p12153, p12153); p12205 = mad(asfloat(v12162.w), asfloat(v12162.y) - p12154, p12154);
                                    p12206 = mad(asfloat(v12162.w), asfloat(v12162.x) - p12155, p12155); p12207 = mad(asfloat(v12162.w), asfloat(v12167.y) - p12156, p12156);
                                    p12208 = mad(asfloat(v12162.w), asfloat(v12167.z) - p12157, p12157); p12209 = mad(asfloat(v12162.w), asfloat(v12167.x) - p12158, p12158);
                                }
                                float v12210 = asfloat(v231.x) + v11993;
                                float v12213 = max(p12209, p12206);
                                float v12216 = max(p12207, p12205);
                                float v12219 = max(p12208, p12204);
                                float v12220 = asfloat(v231.y) + v11994;
                                float v12221 = (v11980 * v476) + v298;
                                [branch] if (v11966) { // 12203
                                    p13183 = 0.0; p13184 = 0.0; p13185 = 0.0;
                                } else {
                                    uint p12293, p12312, p12313, p12314;
                                    float3 v12224 = t2.Load<float3>(1756u + v222);
                                    float3 v12229 = t2.Load<float3>(1784u + v222);
                                    float v12232 = v12210 - v12224.x;
                                    float v12234 = v12220 - v12224.y;
                                    float v12236 = v12221 - v12224.z;
                                    float v12252 = sqrt(mad(v12221, v12221, mad(v12210, v12210, v12220 * v12220)));
                                    uint v12253 = (uint)log2(v12229.z * max(max(asfloat(0x7fffffffu & asuint(v12232)), asfloat(0x7fffffffu & asuint(v12234))), asfloat(0x7fffffffu & asuint(v12236))));
                                    [branch] if (6u > v12253) { // 12222
                                        float v12261 = 1.0 / ((0.03125 * v12229.x) * ((float)(1u << (v12253 & 31u))));
                                        float v12275 = t2.Load<float>(1772u + v222);
                                        float v12278 = (float)(int)asuint(v12275);
                                        p12293 = (((((asuint(v12275) * v12253) + ((uint)(v12278 * mad(select(v12232 == 0.0, 0.0, v12232 * v12261), 0.5, 0.5)))) * asuint(v12275)) + ((uint)(v12278 * mad(select(v12234 == 0.0, 0.0, v12234 * v12261), 0.5, 0.5)))) * asuint(v12275)) + ((uint)(v12278 * mad(select(v12236 == 0.0, 0.0, v12236 * v12261), 0.5, 0.5)));
                                    } else {
                                        p12293 = 0xffffffffu;
                                    }
                                    bool v12294 = 0xffffffffu != p12293;
                                    uint v12297 = select(v12294, p12293 << 3u, 0xffffffffu);
                                    [branch] if (v12294) { // 12292
                                        float4 v12301 = t10[min(v12297, 0x7ffffffu)];
                                        p12312 = 0xffffff00u & asuint(v12301.x); p12313 = 255u & asuint(v12301.x); p12314 = select(0u != (0xffffff7fu & asuint(v12301.x)), 1u, 0u);
                                    } else {
                                        p12312 = 0u; p12313 = 0u; p12314 = 0u;
                                    }
                                    [branch] if (0u != p12314) { // 12311
                                        uint p12328;
                                        float p12329, p12330, p12331, p12350, p13174, p13175, p13176;
                                        float v12319 = 0.025 * v12252;
                                        uint v12321 = (v36.x >> 28u) & 12u;
                                        uint v12322 = min(v12321, 0x7fffffc0u);
                                        uint v12323 = 0x7fffffc0u - v12322;
                                        float v12324 = max(0.0001, (5e-06f) * v12252);
                                        uint v12326 = (v36.x >> 22u) & 12u;
                                        p12328 = 0u; p12329 = 0.0; p12330 = 0.0; p12331 = 0.0;
                                        [loop] while (true) { // 12327
                                            [branch] if (p12328 == 0u) { // 12327
                                                p12350 = asfloat(p12312);
                                            } else {
                                                float p12347;
                                                [branch] if (0u != ((1u << ((p12328 + 0xffffffffu) & 31u)) & p12313)) { // 12333
                                                    float4 v12343 = t10[min(p12328 + v12297, 0x7ffffffu)];
                                                    p12347 = v12343.x;
                                                } else {
                                                    p12347 = 0.0;
                                                }
                                                p12350 = p12347;
                                            }
                                            [branch] if (asuint(p12350) == 0u) { // 12349
                                                p13174 = p12329; p13175 = p12330; p13176 = p12331;
                                            } else {
                                                uint p12357;
                                                float p12358, p12359, p12360, p12361, p13163, p13164, p13165;
                                                uint v12355 = (p12328 << 5u) + 0xfffffff8u;
                                                p12357 = 0u; p12358 = p12329; p12359 = p12330; p12360 = p12331; p12361 = p12350;
                                                [loop] while (true) { // 12356
                                                    uint v12362 = firstbitlow(asuint(p12361));
                                                    uint v12364 = 1u << (v12362 & 31u);
                                                    [branch] if (0u != (v12364 & asuint(p12350))) { // 12356
                                                        float p12623, p13150, p13151, p13152, p13153;
                                                        uint v12370 = (v12355 + v12362) << 9u;
                                                        uint v12372 = min(v12370 + v12321, 0x7fffffc0u);
                                                        float3 v12373 = t0.Load<float3>(v12372);
                                                        uint v12379 = min((v12370 + 16u) + v12321, 0x7fffffc0u);
                                                        float3 v12380 = t0.Load<float3>(v12379);
                                                        float4 v12388 = t0.Load<float4>(min(v12370 | 32u, v12323) + v12322);
                                                        float2 v12400 = t0.Load<float2>(min(v12370 | 56u, v12323) + v12322);
                                                        float v12405 = f16tof32(asuint(v12380.y) >> 16u);
                                                        float v12407 = v12373.y - v12220;
                                                        float v12408 = v12373.x - v12210;
                                                        float v12410 = f16tof32(asuint(v12388.x) >> 16u);
                                                        float v12412 = v12373.z - v12221;
                                                        float v12413 = f16tof32(asuint(v12380.y));
                                                        float v12417 = f16tof32(asuint(v12388.x));
                                                        float v12420 = f16tof32(asuint(v12388.w) & 65535u);
                                                        float v12421 = f16tof32(asuint(v12380.z));
                                                        float v12424 = f16tof32(asuint(v12388.w) >> 16u);
                                                        float v12425 = f16tof32(asuint(v12388.y));
                                                        float v12430 = rsqrt(max(mad(v12421, v12421, mad(v12413, v12413, v12405 * v12405)), 1.1754944e-38f));
                                                        float v12431 = mad(v12412, v12412, mad(v12408, v12408, v12407 * v12407));
                                                        float v12433 = rsqrt(max(mad(v12425, v12425, mad(v12417, v12417, v12410 * v12410)), 1.1754944e-38f));
                                                        float v12435 = rsqrt(max(v12431, 1.1754944e-38f));
                                                        float v12436 = v12430 * v12413;
                                                        float v12437 = v12430 * v12405;
                                                        float v12438 = v12430 * v12421;
                                                        float v12439 = v12433 * v12410;
                                                        float v12440 = v12433 * v12417;
                                                        float v12441 = v12433 * v12425;
                                                        float v12449 = mad(v12441, v12437, -(v12439 * v12438));
                                                        float v12451 = mad(v12440, v12438, -(v12441 * v12436));
                                                        float v12453 = mad(v12439, v12436, -(v12440 * v12437));
                                                        [branch] if ((asuint(v12380.z) & 131072u) != 0u) { // 12368
                                                            p12623 = 0.0;
                                                        } else {
                                                            float p12608;
                                                            uint v12457 = min((v12370 + 24u) + v12321, 0x7fffffc0u);
                                                            float v12458 = t0.Load<float>(v12457);
                                                            float v12464 = select((1u & (asuint(v12458) >> 20u)) == 1u, 0.0, 1.0);
                                                            [branch] if ((asuint(v12458) & 0x1000000u) == 0u) { // 12454
                                                                p12608 = v12464;
                                                            } else {
                                                                float p12596;
                                                                uint v12468 = asuint(v12400.y) >> 24u;
                                                                [branch] if (v12468 == 0u) { // 12467
                                                                    p12596 = 1.0;
                                                                } else {
                                                                    float4 v12475 = t0.Load<float4>(min((v12370 + 160u) + v12321, 0x7fffffc0u));
                                                                    float v12480 = -v12407;
                                                                    float v12482 = -v12408;
                                                                    float v12484 = -v12412;
                                                                    float v12487 = saturate(mad(v12484, v12475.z, mad(v12482, v12475.x, v12480 * v12475.y)) + v12475.w);
                                                                    float v12488 = v12487 * v12487;
                                                                    [branch] if (v12468 == 1u) { // 12470
                                                                        p12596 = v12488;
                                                                    } else {
                                                                        float v12588, p12549;
                                                                        uint p12547, p12548;
                                                                        float4 v12499 = t0.Load<float4>(min(v12370 | 192u, v12323) + v12322);
                                                                        float4 v12506 = t0.Load<float4>(min(v12370 | 224u, v12323) + v12322);
                                                                        float4 v12513 = t0.Load<float4>(min(v12370 | 256u, v12323) + v12322);
                                                                        float4 v12520 = t0.Load<float4>(min(v12370 | 288u, v12323) + v12322);
                                                                        float4 v12527 = t0.Load<float4>(min(v12370 | 320u, v12323) + v12322);
                                                                        float4 v12534 = t0.Load<float4>(min(v12370 | 352u, v12323) + v12322);
                                                                        float4 v12541 = t0.Load<float4>(min(v12370 | 384u, v12323) + v12322);
                                                                        p12547 = 0u; p12548 = 1u; p12549 = v12488;
                                                                        [loop] while (true) { // 12546
                                                                            bool v12550 = p12548 == 2u;
                                                                            bool v12555 = p12548 == 3u;
                                                                            bool v12560 = p12548 == 4u;
                                                                            bool v12565 = p12548 == 5u;
                                                                            bool v12570 = p12548 == 6u;
                                                                            bool v12575 = p12548 == 7u;
                                                                            uint v12581 = p12548 + 1u;
                                                                            float v12586 = saturate(mad(v12484, select(v12575, v12541.z, select(v12570, v12534.z, select(v12565, v12527.z, select(v12560, v12520.z, select(v12555, v12513.z, select(v12550, v12506.z, v12499.z)))))), mad(v12482, select(v12575, v12541.x, select(v12570, v12534.x, select(v12565, v12527.x, select(v12560, v12520.x, select(v12555, v12513.x, select(v12550, v12506.x, v12499.x)))))), v12480 * select(v12575, v12541.y, select(v12570, v12534.y, select(v12565, v12527.y, select(v12560, v12520.y, select(v12555, v12513.y, select(v12550, v12506.y, v12499.y)))))))) + select(v12575, v12541.w, select(v12570, v12534.w, select(v12565, v12527.w, select(v12560, v12520.w, select(v12555, v12513.w, select(v12550, v12506.w, v12499.w)))))));
                                                                            v12588 = (v12586 * v12586) * p12549;
                                                                            uint v12589 = p12547 + 1u;
                                                                            [branch] if (or(v12581 == v12468, v12589 >= 4096u)) { // 12546
                                                                                break;
                                                                            } else {
                                                                                p12547 = v12589; p12548 = v12581; p12549 = v12588;
                                                                            }
                                                                        }
                                                                        p12596 = v12588;
                                                                    }
                                                                }
                                                                float v12598 = t0.Load<float>(v12457);
                                                                p12608 = v12464 * select((1u & (asuint(v12598) >> 27u)) == 1u, 1.0 - p12596, p12596);
                                                            }
                                                            float v12609 = t0.Load<float>(v12379);
                                                            p12623 = (f16tof32(32736u & (asuint(v12609) >> 17u)) * p12608) * saturate((1.0 / v12324) * f16tof32(asuint(v12388.w)));
                                                        }
                                                        float v12627 = t0.Load<float>(min((v12370 + 24u) + v12321, 0x7fffffc0u));
                                                        uint v12630 = asuint(v12627) >> 30u;
                                                        [branch] if (or(0.0 < p12623, 0.0 > p12623)) { // 12622
                                                            float p13134;
                                                            float v12639 = f16tof32(asuint(v12388.w));
                                                            float v12640 = v12639 * v12639;
                                                            float v12642 = f16tof32(asuint(v12400.y) & 65535u);
                                                            float v12645 = mad(v12412, v12438, mad(v12408, v12436, v12407 * v12437));
                                                            float2 v12648 = t0.Load<float2>(min((v12370 + 88u) + v12321, 0x7fffffc0u));
                                                            [branch] if (v12630 != 1u) { // 12636
                                                                [branch] if (v12630 != 0u) { // 12750
                                                                    [branch] if (v12630 != 2u) { // 12775
                                                                        float p13132;
                                                                        [branch] if ((-0.0) > v12645) { // 12832
                                                                            float v12841 = -v12408;
                                                                            float v12851 = -v12412;
                                                                            float v12852 = mad(v12851, v12441, mad(v12841, v12440, -(v12407 * v12439)));
                                                                            float v12853 = mad(v12851, v12453, mad(v12841, v12449, -(v12407 * v12451)));
                                                                            bool v12859 = 0.0 <= v12852;
                                                                            float v12860 = -v12853;
                                                                            float v12861 = -v12407;
                                                                            float v12866 = mad(v12439, v12420, -(v12451 * v12424));
                                                                            float v12870 = mad(v12440, v12420, -(v12449 * v12424));
                                                                            float v12872 = mad(v12441, v12420, -(v12453 * v12424));
                                                                            float v12874 = v12866 + v12407;
                                                                            float v12875 = -select(v12859, v12420, -v12420);
                                                                            float v12876 = mad(v12875, v12439, mad(v12860, v12451, v12861));
                                                                            float v12877 = mad(v12875, v12440, mad(v12860, v12449, v12841));
                                                                            float v12879 = mad(-v12451, v12424, mad(v12420, -v12439, v12407));
                                                                            float v12880 = mad(v12875, v12441, mad(v12860, v12453, v12851));
                                                                            float v12881 = v12870 + v12408;
                                                                            float v12885 = mad(-v12449, v12424, mad(v12420, -v12440, v12408));
                                                                            float v12888 = mad(-v12453, v12424, mad(v12420, -v12441, v12412));
                                                                            float v12890 = mad(v12451, v12424, mad(v12439, v12420, v12407));
                                                                            bool v12891 = 0.0 <= v12853;
                                                                            float v12893 = v12872 + v12412;
                                                                            float v12896 = v12408 - v12870;
                                                                            float v12897 = v12407 - v12866;
                                                                            float v12898 = mad(v12449, v12424, mad(v12440, v12420, v12408));
                                                                            float v12900 = rsqrt(max(mad(v12880, v12880, mad(v12877, v12877, v12876 * v12876)), 1.1754944e-38f));
                                                                            float v12902 = mad(v12453, v12424, mad(v12441, v12420, v12412));
                                                                            float v12903 = -v12852;
                                                                            float v12914 = -select(v12891, v12424, -v12424);
                                                                            float v12915 = mad(v12914, v12451, mad(v12903, v12439, v12861));
                                                                            float v12916 = mad(v12914, v12449, mad(v12903, v12440, v12841));
                                                                            float v12917 = mad(v12914, v12453, mad(v12903, v12441, v12851));
                                                                            float v12921 = rsqrt(max(mad(v12893, v12893, mad(v12881, v12881, v12874 * v12874)), 1.1754944e-38f));
                                                                            float v12923 = v12412 - v12872;
                                                                            float v12927 = rsqrt(max(mad(v12888, v12888, mad(v12885, v12885, v12879 * v12879)), 1.1754944e-38f));
                                                                            float4 v12928 = t0.Load<float4>(v12372);
                                                                            float4 v12931 = t0.Load<float4>(v12379);
                                                                            float v12935 = mad(v12900 * v12880, v12441, mad(v12900 * v12877, v12440, (v12900 * v12876) * v12439));
                                                                            float v12938 = rsqrt(max(mad(v12902, v12902, mad(v12898, v12898, v12890 * v12890)), 1.1754944e-38f));
                                                                            float v12939 = v12921 * v12893;
                                                                            float v12940 = v12921 * v12874;
                                                                            float v12941 = v12921 * v12881;
                                                                            float v12943 = v12927 * v12885;
                                                                            float v12944 = v12927 * v12888;
                                                                            float v12946 = v12927 * v12879;
                                                                            float v12948 = rsqrt(max(mad(v12917, v12917, mad(v12916, v12916, v12915 * v12915)), 1.1754944e-38f));
                                                                            float v12953 = v12938 * v12902;
                                                                            float v12955 = mad(v12941, v12944, -(v12939 * v12943));
                                                                            float v12957 = mad(v12939, v12946, -(v12940 * v12944));
                                                                            float v12959 = v12938 * v12898;
                                                                            float v12960 = v12938 * v12890;
                                                                            float v12964 = rsqrt(max(mad(v12923, v12923, mad(v12896, v12896, v12897 * v12897)), 1.1754944e-38f));
                                                                            float v12966 = mad(v12940, v12943, -(v12941 * v12946));
                                                                            float v12970 = mad(v12959, v12939, -(v12953 * v12941));
                                                                            float v12974 = mad(v12953, v12940, -(v12960 * v12939));
                                                                            float v12978 = v12964 * v12923;
                                                                            float v12979 = v12964 * v12897;
                                                                            float v12981 = rsqrt(max(mad(v12966, v12966, mad(v12957, v12957, v12955 * v12955)), 1.1754944e-38f));
                                                                            float v12982 = v12964 * v12896;
                                                                            float v12984 = mad(v12960, v12941, -(v12959 * v12940));
                                                                            float v12992 = v12981 * v12957;
                                                                            float v12994 = mad(v12982, v12953, -(v12978 * v12959));
                                                                            float v12996 = mad(v12978, v12960, -(v12979 * v12953));
                                                                            float v12999 = rsqrt(max(mad(v12984, v12984, mad(v12974, v12974, v12970 * v12970)), 1.1754944e-38f));
                                                                            float v13003 = mad(v12979, v12944, -(v12978 * v12946));
                                                                            float v13005 = mad(v12978, v12943, -(v12982 * v12944));
                                                                            float v13008 = mad(v12979, v12959, -(v12982 * v12960));
                                                                            float v13010 = v12981 * v12955;
                                                                            float v13012 = v12999 * v12970;
                                                                            float v13014 = mad(v12982, v12946, -(v12979 * v12943));
                                                                            float v13016 = v12999 * v12974;
                                                                            float v13021 = rsqrt(max(mad(v13008, v13008, mad(v12996, v12996, v12994 * v12994)), 1.1754944e-38f));
                                                                            float v13022 = v12981 * v12966;
                                                                            float v13024 = v12999 * v12984;
                                                                            float v13029 = rsqrt(max(mad(v13014, v13014, mad(v13003, v13003, v13005 * v13005)), 1.1754944e-38f));
                                                                            float v13030 = mad(v12948 * v12917, v12453, mad(v12948 * v12916, v12449, (v12948 * v12915) * v12451));
                                                                            float v13031 = mad(v13022, v13024, mad(v12992, v13016, v13010 * v13012));
                                                                            float v13032 = v13021 * v12994;
                                                                            float v13033 = v13021 * v12996;
                                                                            float v13034 = v13021 * v13008;
                                                                            float v13037 = abs(v13031);
                                                                            float v13041 = v13029 * v13005;
                                                                            float v13042 = v13029 * v13003;
                                                                            float v13045 = v13029 * v13014;
                                                                            float v13049 = mad(v13024, v13034, mad(v13016, v13033, v13012 * v13032));
                                                                            float v13050 = sqrt(1.0 - v13037);
                                                                            float v13054 = abs(v13049);
                                                                            float v13057 = mad(v13034, v13045, mad(v13033, v13042, v13032 * v13041));
                                                                            float v13058 = mad(v13045, v13022, mad(v13042, v12992, v13041 * v13010));
                                                                            float v13059 = mad(mad(mad(mad(mad(-0.0043601324, v13037, 0.019467467), v13037, -0.045130268), v13037, 0.08797309), v13037, -0.21453293), v13037, 1.5707964);
                                                                            float v13062 = f16tof32(asuint(v12928.w)) * v12431;
                                                                            float v13063 = abs(v13057);
                                                                            float v13065 = abs(v13058);
                                                                            float v13077 = sqrt(1.0 - v13054);
                                                                            float v13078 = mad(mad(mad(mad(mad(-0.0043601324, v13054, 0.019467467), v13054, -0.045130268), v13054, 0.08797309), v13054, -0.21453293), v13054, 1.5707964);
                                                                            float v13081 = sqrt(1.0 - v13063);
                                                                            float v13087 = mad(mad(mad(mad(mad(-0.0043601324, v13063, 0.019467467), v13063, -0.045130268), v13063, 0.08797309), v13063, -0.21453293), v13063, 1.5707964);
                                                                            float v13091 = sqrt(1.0 - v13065);
                                                                            float v13097 = saturate(mad(select(v12859, -v12935, v12935), f16tof32(asuint(v12931.w)), f16tof32(asuint(v12931.w) >> 16u)));
                                                                            float v13104 = mad(mad(mad(mad(mad(-0.0043601324, v13065, 0.019467467), v13065, -0.045130268), v13065, 0.08797309), v13065, -0.21453293), v13065, 1.5707964);
                                                                            float v13109 = saturate(mad(select(v12891, -v13030, v13030), f16tof32(asuint(v12388.z)), f16tof32(asuint(v12388.z) >> 16u)));
                                                                            float v13123 = (saturate(mad(-v13062, v13062, 1.0)) * v13097) * v13109;
                                                                            p13132 = (((((v12648.x * p12623) * saturate(mad(v12642, v12431, v12400.x))) * mad(-2.0, v13097, 3.0)) * mad(v13109, -2.0, 3.0)) * (v13123 * v13123)) * max(0.0, ((((-6.2831855) + select((-0.0) > v13031, v13059 * v13050, mad(-v13059, v13050, 3.1415927))) + select((-0.0) > v13049, v13078 * v13077, mad(-v13078, v13077, 3.1415927))) + select((-0.0) > v13057, v13087 * v13081, mad(-v13087, v13081, 3.1415927))) + select((-0.0) > v13058, v13104 * v13091, mad(-v13104, v13091, 3.1415927)));
                                                                        } else {
                                                                            p13132 = 0.0;
                                                                        }
                                                                        p13134 = p13132;
                                                                    } else {
                                                                        float4 v12778 = t0.Load<float4>(v12372);
                                                                        float v12785 = v12424 * v12437;
                                                                        float v12786 = v12424 * v12436;
                                                                        float v12787 = v12424 * v12438;
                                                                        float v12791 = -(0.5 * v12424);
                                                                        float v12792 = mad(v12437, v12791, v12778.y);
                                                                        float v12793 = mad(v12436, v12791, v12778.x);
                                                                        float v12794 = mad(v12438, v12791, v12778.z);
                                                                        float v12803 = mad(v12221 - v12794, v12787, mad(v12210 - v12793, v12786, (v12220 - v12792) * v12785));
                                                                        float v12807 = saturate(select(v12803 == 0.0, 0.0, v12803 * (1.0 / mad(v12787, v12787, mad(v12786, v12786, v12785 * v12785)))));
                                                                        float v12808 = mad(v12807, v12785, v12792 - v12220);
                                                                        float v12810 = mad(v12807, v12786, v12793 - v12210);
                                                                        float v12812 = mad(v12807, v12787, v12794 - v12221);
                                                                        float v12814 = mad(v12812, v12812, mad(v12810, v12810, v12808 * v12808));
                                                                        float v12816 = v12814 * f16tof32(asuint(v12778.w));
                                                                        float v12822 = saturate(mad(-v12816, v12816, 1.0));
                                                                        p13134 = (v12648.x * select(v12640 == 0.0, 0.0, v12640 * (1.0 / (v12814 + v12319)))) * (((v12822 * v12822) * p12623) * saturate(mad(v12814, v12642, v12400.x)));
                                                                    }
                                                                } else {
                                                                    float v12756 = t0.Load<float>(min((v12370 + 12u) + v12321, 0x7fffffc0u));
                                                                    float v12767 = f16tof32(asuint(v12756)) * v12431;
                                                                    float v12770 = saturate(mad(-v12767, v12767, 1.0));
                                                                    p13134 = (v12648.x * select(v12640 == 0.0, 0.0, (1.0 / (v12431 + v12319)) * v12640)) * (((v12770 * v12770) * p12623) * saturate(mad(v12642, v12431, v12400.x)));
                                                                }
                                                            } else {
                                                                float v12656 = mad(v12437, v12645, -v12407);
                                                                float v12658 = mad(v12436, v12645, -v12408);
                                                                float v12666 = mad(v12438, v12645, -v12412);
                                                                float v12675 = saturate(max(0.0, (-v12645) + (-f16tof32(asuint(v12648.y) >> 16u))) * f16tof32(asuint(v12648.y)));
                                                                float2 v12682 = t0.Load<float2>(min((v12370 + 64u) + v12321, 0x7fffffc0u));
                                                                float4 v12687 = t0.Load<float4>(v12372);
                                                                float4 v12690 = t0.Load<float4>(v12379);
                                                                float v12699 = f16tof32(asuint(v12682.y) >> 16u);
                                                                float v12706 = saturate(mad(saturate(mad(-v12438, v12435 * v12412, mad(v12436, -(v12435 * v12408), -(v12437 * (v12435 * v12407))))), f16tof32(asuint(v12690.w)), f16tof32(asuint(v12690.w) >> 16u)));
                                                                float v12707 = 0.003921569 * ((float)(asuint(v12682.x) >> 24u));
                                                                float v12711 = f16tof32(asuint(v12687.w)) * v12431;
                                                                float v12713 = mad(v12437, v12707, v12407);
                                                                float v12714 = mad(v12436, v12707, v12408);
                                                                float v12717 = saturate(mad(-v12711, v12711, 1.0));
                                                                float v12718 = mad(v12438, v12707, v12412);
                                                                float v12719 = v12706 * v12706;
                                                                float v12725 = -v12706;
                                                                float v12730 = saturate(mad((v12675 * v12675) * (f16tof32(asuint(v12682.y)) + (-v12699)), mad(v12675, -2.0, 3.0), v12699) * sqrt(mad(v12666, v12666, mad(v12658, v12658, v12656 * v12656))));
                                                                p13134 = (v12648.x * select(v12640 == 0.0, 0.0, v12640 * (1.0 / ((v12640 + v12319) + mad(v12718, v12718, mad(v12714, v12714, v12713 * v12713)))))) * ((((((v12717 * v12717) * p12623) * saturate(mad(v12642, v12431, v12400.x))) * v12706) * mad(v12719 * v12719, mad(v12725, v12706, mad(v12725, v12706, 3.0)), mad(v12706, v12725, v12706))) * mad(-(v12730 * v12730), mad(v12730, -2.0, 3.0), 1.0));
                                                            }
                                                            float v13135 = t0.Load<float>(v12379);
                                                            float4 v13141 = t3.Load<float4>(((asuint(v13135) & 511u) << 4u) + v12326);
                                                            p13150 = p13134; p13151 = v13141.z * v13141.w; p13152 = v13141.y * v13141.w; p13153 = v13141.x * v13141.w;
                                                        } else {
                                                            p13150 = 0.0; p13151 = 0.0; p13152 = 0.0; p13153 = 0.0;
                                                        }
                                                        bool v13154 = 0.0 < p13150;
                                                        float v13155 = 0.07957747 * p13150;
                                                        p13163 = select(v13154, mad(v13155, p13151, p12358), p12358); p13164 = select(v13154, mad(v13155, p13152, p12359), p12359);
                                                        p13165 = select(v13154, mad(v13155, p13153, p12360), p12360);
                                                    } else {
                                                        p13163 = p12358; p13164 = p12359; p13165 = p12360;
                                                    }
                                                    [branch] if (asuint(p12361) == v12364) { // 13162
                                                        break;
                                                    } else {
                                                        uint v13169 = p12357 + 1u;
                                                        [branch] if (v13169 < 4096u) { // 13168
                                                            p12357 = v13169; p12358 = p13163; p12359 = p13164; p12360 = p13165; p12361 = asfloat(v12364 ^ asuint(p12361));
                                                        } else {
                                                            return;
                                                        }
                                                    }
                                                }
                                                p13174 = p13163; p13175 = p13164; p13176 = p13165;
                                            }
                                            uint v13177 = p12328 + 1u;
                                            [branch] if (v13177 == 8u) { // 13173
                                                break;
                                            } else {
                                                p12328 = v13177; p12329 = p13174; p12330 = p13175; p12331 = p13176;
                                            }
                                        }
                                        p13183 = p13174; p13184 = p13175; p13185 = p13176;
                                    } else {
                                        p13183 = 0.0; p13184 = 0.0; p13185 = 0.0;
                                    }
                                }
                                float v13186 = min(150.0, select(v11982, max(0.0001, v596 - v9698), select(v9683, min(v596, v9698), v596)));
                                float v13199 = exp2(((-1.442695) * v12213) * v13186);
                                float v13201 = exp2(((-1.442695) * v12219) * v13186);
                                float v13210 = exp2(((-1.442695) * v12216) * v13186);
                                float v13217 = (select(p12206 == 0.0, 0.0, p12206 * (1.0 / v12213)) * p13185) * saturate(1.0 - v13199);
                                float v13220 = (select(p12204 == 0.0, 0.0, p12204 * (1.0 / v12219)) * p13183) * saturate(1.0 - v13201);
                                float v13221 = (select(p12205 == 0.0, 0.0, p12205 * (1.0 / v12216)) * p13184) * saturate(1.0 - v13210);
                                [branch] if (v9688) { // 13182
                                    p13254 = v13199; p13255 = v13210; p13256 = v13201;
                                } else {
                                    float v13226 = v719 * (-(-1.0));
                                    float v13229 = mad(-1.3225, mad(-v13226, v13226, 1.0), 1.0);
                                    float v13236 = select(0.0 <= v13229, mad(-1.15, v476, mad(1.15, v13226, sqrt(v13229)) * (-1.0)), 0.0);
                                    float v13241 = select(or(0.0 < v13236, 0.0 > v13236), 1.0, 0.0);
                                    bool v13243 = v13241 == 0.0;
                                    p13254 = select(v13243, 0.0, v13241 * v13199); p13255 = select(v13243, 0.0, v13241 * v13210); p13256 = select(v13243, 0.0, v13241 * v13201);
                                }
                                float v13260 = 1.0 - max(0.0001, 1.0 * v719);
                                float v13261 = v13260 * v13260;
                                float v13264 = mad((v13261 * v13261) * v13260, -0.98, 0.98);
                                bool v13267 = v13264 == 0.0;
                                p13286 = p13254; p13287 = p13255; p13288 = p13256; p13289 = select(v11982, select(or(v13267, v13221 == 0.0), 0.0, v13264 * v13221), v13221);
                                p13290 = select(v11982, select(or(v13267, v13217 == 0.0), 0.0, v13264 * v13217), v13217);
                                p13291 = select(v11982, select(or(v13267, v13220 == 0.0), 0.0, v13264 * v13220), v13220);
                            }
                            p13318 = mad(p11956 * v9677, p13288, select(v638, mad(p13288, p11954, p13291), mad(p13291, p11956, p11954)));
                            p13319 = mad(p11955 * v9673, p13286, select(v638, mad(p13286, p11958, p13290), mad(p13290, p11955, p11958)));
                            p13320 = mad(p11957 * v9675, p13287, select(v638, mad(p13287, p11959, p13289), mad(p13289, p11957, p11959)));
                        }
                        [branch] if (select(v780, !v273, !v273)) { // 13314
                            p13408 = p13318; p13409 = p13319; p13410 = p13320;
                        } else {
                            float v13331 = 1.0 - v601;
                            float3 v13335 = r131.Load<float3>(328u + ((v36.x >> 4u) & 12u));
                            p13408 = mad(v13335.z + (-1.0), v13331, 1.0) * p13318; p13409 = mad(v13335.x + (-1.0), v13331, 1.0) * p13319; p13410 = mad(v13335.y + (-1.0), v13331, 1.0) * p13320;
                        }
                    }
                    [branch] if (or((v179.y & 0x400020u) == 0u, v787)) { // 13404
                        p17011 = p13408; p17012 = p13409; p17013 = p13410;
                    } else {
                        float p13457, p15719, p15720, p15721, p15722, p15723, p15724, p16956, p16957, p16958, p16960, p16964, p16965;
                        float v13420 = select(v724, v713, 0.0);
                        [branch] if (and(!(0.0 < v13420), v637)) { // 13419
                            uint4 v13425 = b129[33u];
                            uint4 v13428 = b129[34u];
                            uint4 v13436 = b129[179u];
                            float4 v13441 = h642.SampleLevel(s0, float2(mad(asfloat(v13425.x), v708, asfloat(v13428.x)), mad(-v712, asfloat(v13425.y), 1.0 - asfloat(v13428.y))), 0.0);
                            uint v13447 = 0x7fffffffu & asuint((1.0 / asfloat(v13436.x)) * 2.0);
                            p13457 = saturate(asfloat(select(v13447 == 0x7f800000u, v13447, asuint((1.0 / asfloat(v13436.x)) * 2.0))) * (asfloat(v13436.x) + (v704 - v13441.x)));
                        } else {
                            p13457 = 1.0;
                        }
                        bool v13459 = 0.0 < v476;
                        float v13462 = p626 - v631;
                        bool v13463 = 0.0 < v13420;
                        float v13464 = v295 - asfloat(v231.x);
                        float v13465 = v297 - asfloat(v231.y);
                        float v13472 = max(0.0001, select(v13462 == 0.0, 0.0, v13462 * select(or(v13459, 0.0 > v476), 1.0 / v476, 0.0)));
                        [branch] if ((v179.y & 32u) == 0u) { // 13456
                            p15719 = 0.0; p15720 = 1.0; p15721 = 1.0; p15722 = 1.0; p15723 = 0.0; p15724 = 0.0;
                        } else {
                            float p15543, p15544, p15545, p15546, p15547, p15550, p15697, p15698, p15699, p15700, p15701, p15704;
                            float v13477 = sqrt(mad(v298, v298, mad(v295, v295, v297 * v297)));
                            uint4 v13478 = b129[183u];
                            float v13491 = saturate(mad(v13477, asfloat(v13478.z), asfloat(v13478.w))) * saturate(mad(v596, asfloat(v13478.x), asfloat(v13478.y)));
                            [branch] if (or(0.0 == v13491, and(v13463, v638))) { // 13473
                                p15543 = 1.0; p15544 = 0.0; p15545 = 1.0; p15546 = 0.0; p15547 = 0.0; p15550 = 1.0;
                            } else {
                                float v13511 = select(v638, v596, select(v13463, v13472, v596));
                                float v13514 = mad(v476, v476, mad(v458, v458, v465 * v465));
                                float v13515 = 4.0 * v13514;
                                float2 v13518 = t2.Load<float2>(600u + v222);
                                uint4 v13521 = b129[62u];
                                uint4 v13525 = b129[145u];
                                float v13528 = v13465 - v13518.y;
                                float v13529 = v13464 - v13518.x;
                                float v13531 = asfloat(v13525.z) + v631;
                                float v13533 = asfloat(v13521.x) + asfloat(v13525.z);
                                float v13538 = mad(v13531, v13531, mad(v13529, v13529, v13528 * v13528));
                                float v13540 = mad(v13531, v476, mad(v13529, v458, v13528 * v465)) * 2.0;
                                float v13547 = mad(v13540, v13540, -(v13515 * mad(-v13533, v13533, v13538)));
                                bool v13553 = select(v13463, true, v1704);
                                bool v13554 = select(0.0 == v13514, false, v13553);
                                bool v13555 = select(0.0 > v13547, false, v13554);
                                float v13556 = sqrt(v13547);
                                float v13558 = 1.0 / (v13514 + v13514);
                                float v13559 = v13556 - v13540;
                                float v13561 = (-v13540) - v13556;
                                float v13565 = select(v13555, select(v13561 == 0.0, 0.0, v13561 * v13558), -1.0);
                                float v13569 = select(v13555, select(v13559 == 0.0, 0.0, v13559 * v13558), -1.0);
                                bool v13570 = 0.0 < saturate(((sqrt(v13538) - asfloat(v13525.z)) - asfloat(v13521.x)) * asfloat(v13521.z));
                                float v13572 = min(v13565, v13569);
                                float v13578 = select(v13570, select(0.0 > v13572, asfloat(v13525.w) + asfloat(v13525.w), v13572), v13565);
                                float v13583 = min(select(v13570, v13511, max(v13578, v13569)), v13511);
                                float v13584 = select(v13570, min(v13578, v13511), 0.0);
                                [branch] if (v13584 < v13583) { // 13495
                                    float p13689, p13897, p13898, p13899, p13900, p13901, p13902, p13903, p13904, p14008, p14361, p14362, p14363, p14364, p14365, p14366;
                                    float p14367, p14368, p14369, p14370, p14371, p14372, p14373, p14630, p14631, p14632, p15523, p15524, p15525, p15526, p15527, p15528;
                                    uint p13690;
                                    float v13588 = select(v638, mad(v13472, v465, v297), v297) - asfloat(v231.y);
                                    float v13590 = select(v638, mad(v13472, v458, v295), v295) - asfloat(v231.x);
                                    float v13592 = select(v638, mad(v13472, v476, v298), v298) - asfloat(v231.z);
                                    float v13594 = asfloat(v13521.y) + asfloat(v13525.z);
                                    float v13595 = v13588 - v13518.y;
                                    float v13596 = v13590 - v13518.x;
                                    float v13597 = asfloat(v13525.z) + v13592;
                                    float v13604 = mad(v13597, v476, mad(v13596, v458, v13595 * v465)) * 2.0;
                                    float v13609 = mad(v13604, v13604, -(v13515 * mad(-v13594, v13594, mad(v13597, v13597, mad(v13596, v13596, v13595 * v13595)))));
                                    bool v13611 = select(0.0 > v13609, false, v13554);
                                    float v13612 = sqrt(v13609);
                                    float v13614 = (-v13604) - v13612;
                                    float v13615 = v13612 - v13604;
                                    float v13619 = select(v13611, select(v13614 == 0.0, 0.0, v13614 * v13558), -1.0);
                                    float v13623 = select(v13611, select(v13615 == 0.0, 0.0, v13615 * v13558), -1.0);
                                    uint4 v13624 = b131[2u];
                                    float v13631 = mad(0.001, v13588, -asfloat(v13624.z));
                                    float v13637 = mad(0.001, v13590, -asfloat(v13624.y));
                                    float v13641 = asfloat(v13624.x) + mad(0.001, v13592, -asfloat(v13624.w));
                                    float v13645 = mad(v13641, v476, mad(v13637, v458, v13631 * v465)) * 2.0;
                                    float v13651 = mad(v13645, v13645, -(v13515 * mad(-asfloat(v13624.x), asfloat(v13624.x), mad(v13641, v13641, mad(v13637, v13637, v13631 * v13631)))));
                                    bool v13653 = select(0.0 > v13651, false, v13554);
                                    float v13654 = sqrt(v13651);
                                    float v13656 = (-v13645) - v13654;
                                    float v13657 = v13654 - v13645;
                                    float v13667 = 1000.0 * select(v13653, select(v13656 == 0.0, 0.0, v13656 * v13558), -1.0);
                                    float v13668 = 1000.0 * select(v13653, select(v13657 == 0.0, 0.0, v13657 * v13558), -1.0);
                                    bool v13671 = and(0.0 < v13668, 0.0 < v13667);
                                    [branch] if (v13671) { // 13587
                                        float v13677 = r132.Load<float>(56u + ((v36.x >> 6u) & 12u));
                                        bool v13679 = v13677 < v13583;
                                        p13689 = select(v13679, min(min(v13583, v13667), v13668), v13668); p13690 = select(select(v13679, false, v13553), 1u, 0u);
                                    } else {
                                        p13689 = v13668;
                                    }
                                    bool v13693 = 0u != select(select(v13671, false, v13553), 1u, p13690);
                                    float v13703 = rsqrt(max(v13514, 1.1754944e-38f));
                                    uint4 v13705 = b129[73u];
                                    uint4 v13709 = b129[128u];
                                    uint4 v13711 = b131[11u];
                                    uint4 v13715 = b131[12u];
                                    uint4 v13717 = b131[14u];
                                    float v13722 = min(asfloat(v13709.z), select(v13693, select(select(0.0 < v13619, v13693, 0.0 < v13623), min(v13583, max(v13619, v13623)), 0.0), p13689));
                                    float v13723 = v13722 - v13584;
                                    float v13731 = min(max(1e-06f, v13723 * (1.0 / max(1.0, round(0.005 * v13723)))), max(0.01, v13723));
                                    float v13733 = min(mad(0.5, v13731, v13584), v13722);
                                    float v13734 = mad(v13733, v465, v13588);
                                    float v13735 = mad(v13733, v458, v13590);
                                    float v13736 = mad(v13733, v476, v13592);
                                    float v13739 = v13734 - v13518.y;
                                    float v13740 = v13735 - v13518.x;
                                    float v13741 = asfloat(v13525.z) + v13736;
                                    float v13751 = saturate(asfloat(v13717.x) * v13584);
                                    float v13752 = sqrt(mad(v13741, v13741, mad(v13740, v13740, v13739 * v13739)));
                                    float v13758 = asfloat(v13711.w) * (asfloat(v13711.z) - v13751);
                                    float v13760 = min(max(mad(asfloat(v13705.z), v13703 * v476, mad(asfloat(v13705.x), v13703 * v458, asfloat(v13705.y) * (v13703 * v465))), -1.0), 1.0);
                                    float v13761 = v13752 - asfloat(v13525.z);
                                    float v13765 = asfloat(v13711.z) * v13751;
                                    float v13775 = 1.0 - asfloat(v13711.z);
                                    float v13785 = exp2(log2(saturate(0.00025 * v13761)) * 0.5);
                                    float v13787 = asfloat(v13711.y) + (-1.0);
                                    uint v13789 = v36.x & 12u;
                                    float v13791 = r129.Load<float>(1756u + v13789);
                                    float4 v13793 = t16.SampleLevel(s2, float2(v13785, 0.375), 0.0);
                                    float4 v13797 = t16.SampleLevel(s2, float2(v13785, 0.125), 0.0);
                                    float4 v13801 = t16.SampleLevel(s2, float2(v13785, 0.625), 0.0);
                                    uint4 v13809 = b129[72u];
                                    float v13815 = asfloat(v13715.y) - asfloat(v13715.x);
                                    float v13817 = mad(v13815, saturate(mad(v13752, asfloat(v13717.y), asfloat(v13717.z))), asfloat(v13715.x)) * mad(v13787, saturate(select(select(asfloat(v13711.z) > v13751, false, v13553), mad(((-1.0) + v13751) * v13775, 1.0 / ((1.000001 - v13751) - v13758), 1.0), select(v13765 == 0.0, 0.0, v13765 * (1.0 / (v13758 + v13751))))), 1.0);
                                    float v13818 = v13793.z * v13817;
                                    float v13819 = v13793.y * v13817;
                                    float v13820 = v13793.x * v13817;
                                    float v13823 = max(max(v13820, v13819), v13818);
                                    float v13824 = v13801.z * v13817;
                                    float v13825 = v13801.y * v13817;
                                    float v13826 = v13801.x * v13817;
                                    [branch] if (v13791 > v13736) { // 13688
                                        uint4 v13834 = b129[33u];
                                        uint4 v13837 = b129[34u];
                                        uint4 v13848 = b129[167u];
                                        uint4 v13850 = b129[179u];
                                        float4 v13852 = t22.SampleLevel(s0, float2(mad(asfloat(v13834.x), v13735, asfloat(v13837.x)), mad(-asfloat(v13834.y), v13734, 1.0 - asfloat(v13837.y))), 0.0);
                                        float v13859 = v13852.x - v13736;
                                        float v13866 = saturate(select(v13859 == 0.0, 0.0, v13859 * (1.0 / ((1e-07f) + asfloat(v13848.w))))) * v13852.z;
                                        float v13868 = select(v13736 < (v13852.y - asfloat(v13850.x)), 0.0, 1.0);
                                        [branch] if (0.0 < v13866) { // 13833
                                            uint4 v13872 = b129[51u];
                                            uint4 v13876 = b129[57u];
                                            float v13881 = asfloat(v13872.x) * v13866;
                                            float v13883 = asfloat(v13872.y) * v13866;
                                            float v13885 = asfloat(v13872.z) * v13866;
                                            p13897 = mad(asfloat(v13876.x), v13866, v13826); p13898 = mad(asfloat(v13876.z), v13866, v13824); p13899 = mad(asfloat(v13876.y), v13866, v13825); p13900 = v13881;
                                            p13901 = v13883; p13902 = v13868; p13903 = v13885; p13904 = max(max(v13881, v13883), v13885);
                                        } else {
                                            p13897 = v13826; p13898 = v13824; p13899 = v13825; p13900 = 0.0; p13901 = 0.0; p13902 = v13868; p13903 = 0.0; p13904 = 0.0;
                                        }
                                    } else {
                                        p13897 = v13826; p13898 = v13824; p13899 = v13825; p13900 = 0.0; p13901 = 0.0; p13902 = 1.0; p13903 = 0.0; p13904 = 0.0;
                                    }
                                    float v13905 = 1.0 / asfloat(v13521.x);
                                    float v13906 = -v13761;
                                    float v13911 = saturate(select(v13906 == 0.0, 0.0, v13906 * v13905) + 1.0);
                                    uint4 v13912 = b129[50u];
                                    uint4 v13916 = b129[132u];
                                    uint4 v13919 = b129[63u];
                                    uint4 v13921 = b129[66u];
                                    uint4 v13925 = b129[67u];
                                    uint4 v13929 = b129[56u];
                                    float v13946 = saturate(((-(v13761 - asfloat(v13925.x))) * asfloat(v13925.y)) + 1.0);
                                    float4 v13947 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v13916.z), v13911, v13735), asfloat(v13919.x), 0.5), mad(mad(asfloat(v13916.w), v13911, v13734), asfloat(v13919.x), 0.5)), 0.0);
                                    float v13955 = saturate(((-(v13761 - asfloat(v13921.x))) * asfloat(v13921.y)) + 1.0);
                                    float v13963 = mad(asfloat(v13925.z), (v13946 * v13946) * v13946, asfloat(v13921.z) * ((v13955 * v13955) * v13955));
                                    [branch] if (or(0.0 < v13947.x, 0.0 > v13947.x)) { // 13896
                                        uint4 v13990 = b129[131u];
                                        uint4 v13992 = b129[169u];
                                        float v13996 = saturate((v13761 - asfloat(v13521.x)) * asfloat(v13521.z)) - ((-0.05) + asfloat(v13990.w));
                                        p14008 = asfloat(v13992.w) * (saturate(select((-v13996) == 0.0, 0.0, (-20.0) * v13996) + 1.0) * v13947.x);
                                    } else {
                                        p14008 = 0.0;
                                    }
                                    float v14009 = asfloat(v231.x) + v13735;
                                    float v14010 = asfloat(v231.y) + v13734;
                                    float v14011 = asfloat(v231.z) + v13736;
                                    uint4 v14012 = b128[1442u];
                                    uint4 v14015 = b129[52u];
                                    uint4 v14019 = b129[58u];
                                    float v14032 = mad(asfloat(v14019.z), p14008, mad(asfloat(v13929.z), v13963, p13898));
                                    float v14033 = 1.0 / (asfloat(v14012.y) * 0.5);
                                    float v14035 = mad(asfloat(v14019.y), p14008, mad(asfloat(v13929.y), v13963, p13899));
                                    float v14037 = mad(asfloat(v14019.x), p14008, mad(asfloat(v13929.x), v13963, p13897));
                                    float v14040 = mad(asfloat(v14015.z), p14008, mad(asfloat(v13912.z), v13963, p13903));
                                    float v14041 = mad(asfloat(v14015.y), p14008, mad(asfloat(v13912.y), v13963, p13901));
                                    float v14042 = mad(asfloat(v14015.x), p14008, mad(asfloat(v13912.x), v13963, p13900));
                                    float v14043 = (max(max(asfloat(v13912.x) * v13963, asfloat(v13912.y) * v13963), asfloat(v13912.z) * v13963) + p13904) + max(max(asfloat(v14015.x) * p14008, asfloat(v14015.y) * p14008), asfloat(v14015.z) * p14008);
                                    float v14053 = v14043 + v13823;
                                    float v14055 = mad(asfloat(v13809.y), v14043, asfloat(v13809.x) * v13823);
                                    float v14057 = saturate(mad(select(v14010 == 0.0, 0.0, v14010 * v14033), 0.5, 0.5));
                                    float v14059 = saturate(mad(select(v14009 == 0.0, 0.0, v14009 * v14033), 0.5, 0.5));
                                    float v14061 = saturate(mad(select(v14011 == 0.0, 0.0, v14011 * v14033), 0.5, 0.5));
                                    [branch] if (and(0.0 < v14061, and(0.0 < v14059, 0.0 < v14057))) { // 14007
                                        [branch] if (and(1.0 > v14061, and(1.0 > v14057, 1.0 > v14059))) { // 14068
                                            uint p14095;
                                            float p14096, p14097, p14098, p14099, p14100, p14101, p14102, p14103, p14104, p14105, p14106, p14107, p14108, p14342, p14343, p14344;
                                            float p14345, p14346, p14347, p14348, p14349, p14350, p14351, p14352, p14353, p14354;
                                            float v14080 = asfloat(v14012.x) + (-1.0);
                                            uint v14091 = (uint)min(v14080, (float)((uint)(asfloat(v14012.x) * v14059)));
                                            uint v14092 = (uint)min(v14080, (float)((uint)(asfloat(v14012.x) * v14057)));
                                            uint v14093 = (uint)(min(v14080, (float)((uint)(asfloat(v14012.x) * v14061))) * 2.0);
                                            p14095 = 0u; p14096 = v14037; p14097 = v14032; p14098 = v14035; p14099 = v13818; p14100 = v13819; p14101 = v13820; p14102 = v14042; p14103 = v14041; p14104 = v14040;
                                            p14105 = v14055; p14106 = v14053; p14107 = 0.0; p14108 = v14053;
                                            [loop] while (true) { // 14094
                                                uint4 v14110 = t9.Load(uint4(v14091, v14092, p14095 + v14093, 0u));
                                                [branch] if (v14110.x == 0u) { // 14094
                                                    p14342 = p14096; p14343 = p14097; p14344 = p14098; p14345 = p14099; p14346 = p14100; p14347 = p14101; p14348 = p14102; p14349 = p14103; p14350 = p14104; p14351 = p14105;
                                                    p14352 = p14106; p14353 = p14107; p14354 = p14108;
                                                } else {
                                                    float v14326, v14327, v14328, v14330, v14331, v14332, v14335, p14118, p14119, p14120, p14121, p14122, p14123, p14124, p14125, p14126;
                                                    float p14127, p14128, p14129, p14130, p14265, p14266, p14267, p14312, p14313, p14314, p14315, p14316, p14317, p14318, p14319, p14320;
                                                    float p14321, p14322, p14323;
                                                    uint p14117, p14131;
                                                    uint v14115 = p14095 << 5u;
                                                    p14117 = 0u; p14118 = p14096; p14119 = p14097; p14120 = p14098; p14121 = p14099; p14122 = p14100; p14123 = p14101; p14124 = p14102; p14125 = p14103; p14126 = p14104;
                                                    p14127 = p14105; p14128 = p14106; p14129 = p14107; p14130 = p14108; p14131 = v14110.x;
                                                    [loop] while (true) { // 14116
                                                        uint v14132 = firstbitlow(p14131);
                                                        uint v14133 = v14132 + v14115;
                                                        uint v14135 = v14133 * 9u;
                                                        uint v14137 = v14135 + 1443u;
                                                        uint v14138 = v14137 << 4u;
                                                        uint v14139 = v14135 + 1448u;
                                                        float4 v14141 = t7[min((v14133 << 1u) | 1u, 0x7ffffffu)];
                                                        uint v14145 = v14139 << 4u;
                                                        uint4 v14147 = b128[v14137 & 0xfffffffu];
                                                        uint4 v14151 = b128[(v14138 + 4u) >> 4u];
                                                        uint4 v14156 = b128[(v14138 + 16u) >> 4u];
                                                        uint4 v14159 = b128[v14139 & 0xfffffffu];
                                                        uint4 v14163 = b128[(v14145 + 4u) >> 4u];
                                                        uint4 v14168 = b128[(v14145 + 16u) >> 4u];
                                                        uint4 v14174 = b128[(v14145 + 32u) >> 4u];
                                                        uint4 v14180 = b128[(v14145 + 48u) >> 4u];
                                                        float v14186 = v14009 - asfloat(v14147.x);
                                                        float v14188 = v14010 - asfloat(v14151.y);
                                                        float v14190 = v14011 - asfloat(v14151.z);
                                                        float v14212 = mad(asfloat(v14174.z), v14190, mad(asfloat(v14168.z), v14188, asfloat(v14163.z) * v14186));
                                                        float v14214 = mad(asfloat(v14174.y), v14190, mad(asfloat(v14168.y), v14188, asfloat(v14163.y) * v14186));
                                                        float v14216 = mad(asfloat(v14174.x), v14190, mad(asfloat(v14168.x), v14188, asfloat(v14159.x) * v14186));
                                                        uint v14217 = 1u << (v14132 & 31u);
                                                        float v14222 = mad(-asfloat(v14180.z), v14214, mad(asfloat(v14180.y), v14212, 1.0));
                                                        float v14230 = sqrt(mad(4.0 * v14214, asfloat(select(or(asfloat(v14180.z) < 0.0, asfloat(v14180.z) > 0.0), v14180.z, 0x38d1b717u)), v14222 * v14222)) - v14222;
                                                        float v14233 = select(v14230 == 0.0, 0.0, v14230 * (1.0 / (asfloat(select(or(asfloat(v14180.z) < 0.0, asfloat(v14180.z) > 0.0), v14180.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v14180.z) < 0.0, asfloat(v14180.z) > 0.0), v14180.z, 0x38d1b717u)))));
                                                        float v14240 = select(v14212 == 0.0, 0.0, v14212 * (1.0 / mad(v14233, asfloat(v14180.z), 1.0)));
                                                        float v14246 = select(v14216 == 0.0, 0.0, v14216 * (1.0 / mad(asfloat(v14180.x), v14240, mad(v14233, asfloat(v14180.w), 1.0))));
                                                        [branch] if (((v14156.w >> 2u) & 1u) != 1u) { // 14116
                                                            float v14263 = select(1.0 > sqrt(mad(v14246, v14246, mad(v14240, v14240, v14233 * v14233))), 1.0, 0.0);
                                                            p14265 = v14263; p14266 = v14263; p14267 = v14263;
                                                        } else {
                                                            p14265 = select(abs(v14240) < 1.0, 1.0, 0.0); p14266 = select(abs(v14233) < 1.0, 1.0, 0.0); p14267 = select(abs(v14246) < 1.0, 1.0, 0.0);
                                                        }
                                                        uint4 v14275 = b128[(((v14135 + 1447u) << 4u) | 12u) >> 4u];
                                                        float v14282 = (((0.003921569 * p14267) * p14266) * p14265) * ((float)(v14275.w & 255u));
                                                        float v14283 = v14282 * v14141.y;
                                                        float v14285 = v14282 * v14141.x;
                                                        float v14286 = v14282 * v14141.z;
                                                        [branch] if ((v14156.w & 3u) == 0u) { // 14264
                                                            p14312 = p14121; p14313 = p14122; p14314 = p14123; p14315 = p14124; p14316 = p14125; p14317 = p14126; p14318 = v14285; p14319 = v14286; p14320 = v14283; p14321 = 0.0;
                                                            p14322 = 0.0; p14323 = 0.0;
                                                        } else {
                                                            float v14290 = 1.0 - v14282;
                                                            float v14300 = -v14282;
                                                            p14312 = v14290 * p14121; p14313 = v14290 * p14122; p14314 = v14290 * p14123; p14315 = mad(v14300, p14124, p14124); p14316 = mad(v14300, p14125, p14125);
                                                            p14317 = mad(v14300, p14126, p14126); p14318 = (v14285 - p14118) * v14282; p14319 = (v14286 - p14119) * v14282; p14320 = (v14283 - p14120) * v14282;
                                                            p14321 = (0.0 - p14130) * v14282; p14322 = (0.0 - p14127) * v14282; p14323 = (0.0 - p14128) * v14282;
                                                        }
                                                        v14326 = p14130 + p14321;
                                                        v14327 = p14127 + p14322;
                                                        v14328 = p14119 + p14319;
                                                        v14330 = p14120 + p14320;
                                                        v14331 = p14118 + p14318;
                                                        v14332 = p14323 + p14128;
                                                        v14335 = mad(mad(0.032258064 * ((-1.0) + p14129), (float)((v14156.w >> 8u) & 31u), 1.0 - p14129), v14282, p14129);
                                                        [branch] if (p14131 == v14217) { // 14311
                                                            break;
                                                        } else {
                                                            uint v14337 = p14117 + 1u;
                                                            [branch] if (v14337 < 4096u) { // 14336
                                                                p14117 = v14337; p14118 = v14331; p14119 = v14328; p14120 = v14330; p14121 = p14312; p14122 = p14313; p14123 = p14314; p14124 = p14315; p14125 = p14316; p14126 = p14317;
                                                                p14127 = v14327; p14128 = v14332; p14129 = v14335; p14130 = v14326; p14131 = v14217 ^ p14131;
                                                            } else {
                                                                return;
                                                            }
                                                        }
                                                    }
                                                    p14342 = v14331; p14343 = v14328; p14344 = v14330; p14345 = p14312; p14346 = p14313; p14347 = p14314; p14348 = p14315; p14349 = p14316; p14350 = p14317; p14351 = v14327;
                                                    p14352 = v14332; p14353 = v14335; p14354 = v14326;
                                                }
                                                uint v14355 = p14095 + 1u;
                                                [branch] if (v14355 == 2u) { // 14341
                                                    break;
                                                } else {
                                                    p14095 = v14355; p14096 = p14342; p14097 = p14343; p14098 = p14344; p14099 = p14345; p14100 = p14346; p14101 = p14347; p14102 = p14348; p14103 = p14349; p14104 = p14350;
                                                    p14105 = p14351; p14106 = p14352; p14107 = p14353; p14108 = p14354;
                                                }
                                            }
                                            p14361 = p14342; p14362 = p14343; p14363 = p14344; p14364 = p14345; p14365 = p14346; p14366 = p14347; p14367 = p14348; p14368 = p14349; p14369 = p14350; p14370 = p14351;
                                            p14371 = p14352; p14372 = p14353; p14373 = p14354;
                                        } else {
                                            p14361 = v14037; p14362 = v14032; p14363 = v14035; p14364 = v13818; p14365 = v13819; p14366 = v13820; p14367 = v14042; p14368 = v14041; p14369 = v14040; p14370 = v14055;
                                            p14371 = v14053; p14372 = 0.0; p14373 = v14053;
                                        }
                                    } else {
                                        p14361 = v14037; p14362 = v14032; p14363 = v14035; p14364 = v13818; p14365 = v13819; p14366 = v13820; p14367 = v14042; p14368 = v14041; p14369 = v14040; p14370 = v14055;
                                        p14371 = v14053; p14372 = 0.0; p14373 = v14053;
                                    }
                                    bool v14374 = 0.0 < p14371;
                                    float v14375 = 1.0 / p14371;
                                    float v14381 = select(p14373 == 0.0, 0.0, v14375 * p14373);
                                    [branch] if (0.0 == p14372) { // 14360
                                        float p14455, p14456, p14457, p14458;
                                        uint4 v14386 = b130[33u];
                                        uint4 v14391 = b130[34u];
                                        uint4 v14396 = b130[35u];
                                        float v14420 = asfloat(v14386.w) + mad(asfloat(v14386.z), v14011, mad(asfloat(v14386.y), v14010, asfloat(v14386.x) * v14009));
                                        float v14422 = asfloat(v14391.w) + mad(asfloat(v14391.z), v14011, mad(asfloat(v14391.y), v14010, asfloat(v14391.x) * v14009));
                                        float v14425 = mad(v14420, 2.0, -1.0);
                                        float v14427 = mad(v14422, 2.0, -1.0);
                                        [branch] if (or(abs(v14427) > 1.0, abs(v14425) > 1.0)) { // 14385
                                            p14455 = 1.0; p14456 = 0.0; p14457 = 0.0; p14458 = 0.0;
                                        } else {
                                            float4 v14443 = t20.SampleLevel(s2, float2(v14420, v14422), 1.0);
                                            p14455 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v14425)), asfloat(0x7fffffffu & asuint(v14427))))); p14456 = v14443.x; p14457 = v14443.y;
                                            p14458 = v14443.z;
                                        }
                                        float3 v14464 = t2.Load<float3>(1996u + v222);
                                        float v14471 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                        float v14473 = mad(v14464.z, v14009, v14464.x);
                                        float v14474 = mad(v14464.z, v14010, v14464.y);
                                        float4 v14475 = t23.SampleLevel(s2, float3(v14473, v14474, 0.0), 0.0);
                                        float4 v14479 = t13.SampleLevel(s2, float3(v14473, v14474, 0.0), 0.0);
                                        float4 v14485 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v13736))), 0.0);
                                        uint4 v14491 = b129[134u];
                                        uint4 v14493 = b129[148u];
                                        uint4 v14495 = b130[3u];
                                        uint4 v14497 = b129[162u];
                                        uint4 v14499 = b129[161u];
                                        float v14503 = saturate(asfloat(v14491.w) * v13736);
                                        uint4 v14506 = b129[68u];
                                        uint4 v14509 = b129[69u];
                                        float v14522 = saturate(mad(asfloat(v14493.z), max(max(p14367, p14368), p14369), -1.0) * (-2.0)) * select(v14374, select(p14370 == 0.0, 0.0, v14375 * p14370), p14370);
                                        float v14530 = mad(-v14522, v14522, 1.0);
                                        float v14534 = saturate(exp2((-1.442695) * min(p14458, max(0.0, mad(p14457, asfloat(v14396.w) + mad(asfloat(v14396.z), v14011, mad(asfloat(v14396.y), v14010, asfloat(v14396.x) * v14009)), -p14456)))) + asfloat(v14506.y));
                                        float v14539 = r129.Load<float>(1224u + v13789);
                                        float v14544 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                        float v14547 = mad(asfloat(v14506.z) - v14534, p14455, v14534);
                                        float v14552 = 0.07957747 * select(v14530 == 0.0, 0.0, v14530 * (1.0 / exp2(1.5 * log2(mad(-(v13760 + v13760), v14522, mad(v14522, v14522, 1.0))))));
                                        float v14557 = v14547 * p13902;
                                        float v14580 = saturate(1.3333334 * ((-0.25) + v14547));
                                        float v14582 = asfloat(v14499.z) * p13902;
                                        float v14586 = select(v14374, v14381, 1.0);
                                        float v14590 = (v13797.x * v13817) * v14580;
                                        float v14591 = (v13797.y * v13817) * v14580;
                                        float v14592 = (v13797.z * v13817) * v14580;
                                        float v14594 = (mad(v14471 * (0.88622755 * (v14475.x - v14479.x)), v14503, v14471 * (0.88622755 * v14479.x)) * v14586) * v14582;
                                        float v14595 = (mad(v14471 * (0.88622755 * (v14475.y - v14479.y)), v14503, v14471 * (0.88622755 * v14479.y)) * v14586) * v14582;
                                        float v14597 = (mad(v14471 * (0.88622755 * (v14475.z - v14479.z)), v14503, v14471 * (0.88622755 * v14479.z)) * v14586) * v14582;
                                        float v14624 = select(and(v14495.w == 0u, v14374), v14381, 1.0);
                                        p14630 = mad(max(min(v14592, 0.0), min(max(v14592, 0.0), v14539)) * p13902, v14624, mad(mad(v14544 * ((asfloat(v14509.z) * v14557) * v14485.z), v14552, v14597), p14369, (asfloat(v14497.w) * p14364) * v14597));
                                        p14631 = mad(max(min(v14591, 0.0), min(max(v14591, 0.0), v14539)) * p13902, v14624, mad(mad(v14544 * ((asfloat(v14509.y) * v14557) * v14485.y), v14552, v14595), p14368, (asfloat(v14497.w) * p14365) * v14595));
                                        p14632 = mad(max(min(v14590, 0.0), min(max(v14590, 0.0), v14539)) * p13902, v14624, mad(mad(v14544 * ((asfloat(v14509.x) * v14557) * v14485.x), v14552, v14594), p14367, (asfloat(v14497.w) * p14366) * v14594));
                                    } else {
                                        p14630 = 0.0; p14631 = 0.0; p14632 = 0.0;
                                    }
                                    float v14633 = (-1.442695) * v13731;
                                    float v14641 = exp2(v14633 * p14361);
                                    float v14642 = exp2(v14633 * p14363);
                                    float v14643 = exp2(v14633 * p14362);
                                    float v14652 = (-200.0) + (v13583 - v13584);
                                    float v14654 = ((1.0 - v14643) * p14630) * (1.0 / max(1e-06f, p14362));
                                    float v14655 = ((1.0 - v14641) * p14632) * (1.0 / max(1e-06f, p14361));
                                    float v14656 = ((1.0 - v14642) * p14631) * (1.0 / max(1e-06f, p14363));
                                    float v14658 = 200.0 + v13584;
                                    [branch] if (0.0 < v14652) { // 14629
                                        float p14800, p14801, p14802, p14803, p14804, p14805, p14806, p14807, p14874, p15206, p15207, p15208, p15209, p15210, p15211, p15212;
                                        float p15213, p15214, p15215, p15216, p15217, p15218, p15477, p15478, p15479;
                                        float v14664 = min(v14652, max(0.01, v13722 - v14658));
                                        float v14667 = saturate(asfloat(v13717.x) * v14658);
                                        float v14668 = min(mad(0.5, v14664, v14658), v13722);
                                        float v14669 = mad(v14668, v465, v13588);
                                        float v14670 = mad(v14668, v458, v13590);
                                        float v14671 = mad(v14668, v476, v13592);
                                        float v14672 = v14669 - v13518.y;
                                        float v14673 = v14670 - v13518.x;
                                        float v14674 = asfloat(v13525.z) + v14671;
                                        float v14678 = sqrt(mad(v14674, v14674, mad(v14673, v14673, v14672 * v14672)));
                                        float v14680 = asfloat(v13711.w) * (asfloat(v13711.z) - v14667);
                                        float v14681 = v14678 - asfloat(v13525.z);
                                        float v14685 = asfloat(v13711.z) * v14667;
                                        float v14707 = exp2(log2(saturate(0.00025 * v14681)) * 0.5);
                                        float4 v14709 = t16.SampleLevel(s2, float2(v14707, 0.375), 0.0);
                                        float4 v14713 = t16.SampleLevel(s2, float2(v14707, 0.125), 0.0);
                                        float4 v14717 = t16.SampleLevel(s2, float2(v14707, 0.625), 0.0);
                                        float v14721 = mad(v13815, saturate(mad(v14678, asfloat(v13717.y), asfloat(v13717.z))), asfloat(v13715.x)) * mad(v13787, saturate(select(select(asfloat(v13711.z) > v14667, false, v13553), mad(((-1.0) + v14667) * v13775, 1.0 / ((1.000001 - v14667) - v14680), 1.0), select(v14685 == 0.0, 0.0, v14685 * (1.0 / (v14680 + v14667))))), 1.0);
                                        float v14722 = v14709.z * v14721;
                                        float v14723 = v14709.y * v14721;
                                        float v14724 = v14709.x * v14721;
                                        float v14725 = v14717.z * v14721;
                                        float v14726 = v14717.y * v14721;
                                        float v14728 = max(max(v14724, v14723), v14722);
                                        float v14729 = v14717.x * v14721;
                                        [branch] if (v13791 > v14671) { // 14661
                                            uint4 v14737 = b129[33u];
                                            uint4 v14740 = b129[34u];
                                            uint4 v14751 = b129[167u];
                                            uint4 v14753 = b129[179u];
                                            float4 v14755 = t22.SampleLevel(s0, float2(mad(asfloat(v14737.x), v14670, asfloat(v14740.x)), mad(-asfloat(v14737.y), v14669, 1.0 - asfloat(v14740.y))), 0.0);
                                            float v14762 = v14755.x - v14671;
                                            float v14770 = saturate(select(v14762 == 0.0, 0.0, v14762 * (1.0 / ((1e-07f) + asfloat(v14751.w))))) * v14755.z;
                                            float v14771 = select(v14671 < (v14755.y - asfloat(v14753.x)), 0.0, 1.0);
                                            [branch] if (0.0 < v14770) { // 14736
                                                uint4 v14775 = b129[51u];
                                                uint4 v14779 = b129[57u];
                                                float v14784 = asfloat(v14775.x) * v14770;
                                                float v14786 = asfloat(v14775.y) * v14770;
                                                float v14788 = asfloat(v14775.z) * v14770;
                                                p14800 = mad(asfloat(v14779.z), v14770, v14725); p14801 = mad(asfloat(v14779.y), v14770, v14726); p14802 = mad(asfloat(v14779.x), v14770, v14729); p14803 = v14784;
                                                p14804 = v14786; p14805 = v14788; p14806 = v14771; p14807 = max(max(v14784, v14786), v14788);
                                            } else {
                                                p14800 = v14725; p14801 = v14726; p14802 = v14729; p14803 = 0.0; p14804 = 0.0; p14805 = 0.0; p14806 = v14771; p14807 = 0.0;
                                            }
                                        } else {
                                            p14800 = v14725; p14801 = v14726; p14802 = v14729; p14803 = 0.0; p14804 = 0.0; p14805 = 0.0; p14806 = 1.0; p14807 = 0.0;
                                        }
                                        float v14808 = -v14681;
                                        float v14813 = saturate(select(v14808 == 0.0, 0.0, v14808 * v13905) + 1.0);
                                        float4 v14818 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v13916.z), v14813, v14670), asfloat(v13919.x), 0.5), mad(mad(asfloat(v13916.w), v14813, v14669), asfloat(v13919.x), 0.5)), 0.0);
                                        float v14825 = saturate(((-(v14681 - asfloat(v13921.x))) * asfloat(v13921.y)) + 1.0);
                                        float v14829 = saturate(((-(v14681 - asfloat(v13925.x))) * asfloat(v13925.y)) + 1.0);
                                        float v14835 = mad(asfloat(v13925.z), (v14829 * v14829) * v14829, asfloat(v13921.z) * ((v14825 * v14825) * v14825));
                                        [branch] if (or(0.0 < v14818.x, 0.0 > v14818.x)) { // 14799
                                            uint4 v14856 = b129[131u];
                                            uint4 v14858 = b129[169u];
                                            float v14862 = saturate((v14681 - asfloat(v13521.x)) * asfloat(v13521.z)) - ((-0.05) + asfloat(v14856.w));
                                            p14874 = asfloat(v14858.w) * (saturate(select((-v14862) == 0.0, 0.0, (-20.0) * v14862) + 1.0) * v14818.x);
                                        } else {
                                            p14874 = 0.0;
                                        }
                                        float v14878 = asfloat(v231.x) + v14670;
                                        float v14879 = asfloat(v231.y) + v14669;
                                        float v14880 = asfloat(v231.z) + v14671;
                                        float v14881 = mad(asfloat(v14019.z), p14874, mad(asfloat(v13929.z), v14835, p14800));
                                        float v14884 = mad(asfloat(v14019.y), p14874, mad(asfloat(v13929.y), v14835, p14801));
                                        float v14894 = (max(max(asfloat(v13912.x) * v14835, asfloat(v13912.y) * v14835), asfloat(v13912.z) * v14835) + p14807) + max(max(asfloat(v14015.x) * p14874, asfloat(v14015.y) * p14874), asfloat(v14015.z) * p14874);
                                        float v14895 = mad(asfloat(v14019.x), p14874, mad(asfloat(v13929.x), v14835, p14802));
                                        float v14897 = saturate(mad(select(v14879 == 0.0, 0.0, v14879 * v14033), 0.5, 0.5));
                                        float v14899 = saturate(mad(select(v14878 == 0.0, 0.0, v14878 * v14033), 0.5, 0.5));
                                        float v14901 = saturate(mad(select(v14880 == 0.0, 0.0, v14880 * v14033), 0.5, 0.5));
                                        float v14902 = v14894 + v14728;
                                        float v14906 = mad(asfloat(v14015.z), p14874, mad(asfloat(v13912.z), v14835, p14805));
                                        float v14907 = mad(asfloat(v14015.y), p14874, mad(asfloat(v13912.y), v14835, p14804));
                                        float v14908 = mad(asfloat(v14015.x), p14874, mad(asfloat(v13912.x), v14835, p14803));
                                        float v14909 = mad(asfloat(v13809.y), v14894, asfloat(v13809.x) * v14728);
                                        [branch] if (and(0.0 < v14901, and(0.0 < v14899, 0.0 < v14897))) { // 14873
                                            [branch] if (and(1.0 > v14901, and(1.0 > v14897, 1.0 > v14899))) { // 14913
                                                uint p14940;
                                                float p14941, p14942, p14943, p14944, p14945, p14946, p14947, p14948, p14949, p14950, p14951, p14952, p14953, p15187, p15188, p15189;
                                                float p15190, p15191, p15192, p15193, p15194, p15195, p15196, p15197, p15198, p15199;
                                                float v14925 = asfloat(v14012.x) + (-1.0);
                                                uint v14936 = (uint)min(v14925, (float)((uint)(asfloat(v14012.x) * v14899)));
                                                uint v14937 = (uint)min(v14925, (float)((uint)(asfloat(v14012.x) * v14897)));
                                                uint v14938 = (uint)(min(v14925, (float)((uint)(asfloat(v14012.x) * v14901))) * 2.0);
                                                p14940 = 0u; p14941 = v14881; p14942 = v14884; p14943 = v14895; p14944 = v14908; p14945 = v14907; p14946 = v14906; p14947 = v14722; p14948 = v14723; p14949 = v14724;
                                                p14950 = v14909; p14951 = v14902; p14952 = 0.0; p14953 = v14902;
                                                [loop] while (true) { // 14939
                                                    uint4 v14955 = t9.Load(uint4(v14936, v14937, p14940 + v14938, 0u));
                                                    [branch] if (v14955.x == 0u) { // 14939
                                                        p15187 = p14941; p15188 = p14942; p15189 = p14943; p15190 = p14944; p15191 = p14945; p15192 = p14946; p15193 = p14947; p15194 = p14948; p15195 = p14949; p15196 = p14950;
                                                        p15197 = p14951; p15198 = p14952; p15199 = p14953;
                                                    } else {
                                                        float v15171, v15172, v15173, v15175, v15176, v15177, v15180, p14963, p14964, p14965, p14966, p14967, p14968, p14969, p14970, p14971;
                                                        float p14972, p14973, p14974, p14975, p15110, p15111, p15112, p15157, p15158, p15159, p15160, p15161, p15162, p15163, p15164, p15165;
                                                        float p15166, p15167, p15168;
                                                        uint p14962, p14976;
                                                        uint v14960 = p14940 << 5u;
                                                        p14962 = 0u; p14963 = p14941; p14964 = p14942; p14965 = p14943; p14966 = p14944; p14967 = p14945; p14968 = p14946; p14969 = p14947; p14970 = p14948; p14971 = p14949;
                                                        p14972 = p14950; p14973 = p14951; p14974 = p14952; p14975 = p14953; p14976 = v14955.x;
                                                        [loop] while (true) { // 14961
                                                            uint v14977 = firstbitlow(p14976);
                                                            uint v14978 = v14977 + v14960;
                                                            uint v14980 = v14978 * 9u;
                                                            uint v14982 = v14980 + 1443u;
                                                            uint v14983 = v14982 << 4u;
                                                            uint v14984 = v14980 + 1448u;
                                                            float4 v14986 = t7[min((v14978 << 1u) | 1u, 0x7ffffffu)];
                                                            uint v14990 = v14984 << 4u;
                                                            uint4 v14992 = b128[v14982 & 0xfffffffu];
                                                            uint4 v14996 = b128[(v14983 + 4u) >> 4u];
                                                            uint4 v15001 = b128[(v14983 + 16u) >> 4u];
                                                            uint4 v15004 = b128[v14984 & 0xfffffffu];
                                                            uint4 v15008 = b128[(v14990 + 4u) >> 4u];
                                                            uint4 v15013 = b128[(v14990 + 16u) >> 4u];
                                                            uint4 v15019 = b128[(v14990 + 32u) >> 4u];
                                                            uint4 v15025 = b128[(v14990 + 48u) >> 4u];
                                                            float v15031 = v14878 - asfloat(v14992.x);
                                                            float v15033 = v14879 - asfloat(v14996.y);
                                                            float v15035 = v14880 - asfloat(v14996.z);
                                                            float v15057 = mad(asfloat(v15019.z), v15035, mad(asfloat(v15013.z), v15033, asfloat(v15008.z) * v15031));
                                                            float v15059 = mad(asfloat(v15019.y), v15035, mad(asfloat(v15013.y), v15033, asfloat(v15008.y) * v15031));
                                                            float v15061 = mad(asfloat(v15019.x), v15035, mad(asfloat(v15013.x), v15033, asfloat(v15004.x) * v15031));
                                                            uint v15062 = 1u << (v14977 & 31u);
                                                            float v15067 = mad(-asfloat(v15025.z), v15059, mad(asfloat(v15025.y), v15057, 1.0));
                                                            float v15075 = sqrt(mad(4.0 * v15059, asfloat(select(or(asfloat(v15025.z) < 0.0, asfloat(v15025.z) > 0.0), v15025.z, 0x38d1b717u)), v15067 * v15067)) - v15067;
                                                            float v15078 = select(v15075 == 0.0, 0.0, v15075 * (1.0 / (asfloat(select(or(asfloat(v15025.z) < 0.0, asfloat(v15025.z) > 0.0), v15025.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v15025.z) < 0.0, asfloat(v15025.z) > 0.0), v15025.z, 0x38d1b717u)))));
                                                            float v15085 = select(v15057 == 0.0, 0.0, v15057 * (1.0 / mad(v15078, asfloat(v15025.z), 1.0)));
                                                            float v15091 = select(v15061 == 0.0, 0.0, v15061 * (1.0 / mad(asfloat(v15025.x), v15085, mad(v15078, asfloat(v15025.w), 1.0))));
                                                            [branch] if (((v15001.w >> 2u) & 1u) != 1u) { // 14961
                                                                float v15108 = select(1.0 > sqrt(mad(v15091, v15091, mad(v15085, v15085, v15078 * v15078))), 1.0, 0.0);
                                                                p15110 = v15108; p15111 = v15108; p15112 = v15108;
                                                            } else {
                                                                p15110 = select(abs(v15085) < 1.0, 1.0, 0.0); p15111 = select(abs(v15078) < 1.0, 1.0, 0.0); p15112 = select(abs(v15091) < 1.0, 1.0, 0.0);
                                                            }
                                                            uint4 v15120 = b128[(((v14980 + 1447u) << 4u) | 12u) >> 4u];
                                                            float v15127 = (((0.003921569 * p15112) * p15111) * p15110) * ((float)(v15120.w & 255u));
                                                            float v15128 = v15127 * v14986.y;
                                                            float v15130 = v15127 * v14986.x;
                                                            float v15131 = v15127 * v14986.z;
                                                            [branch] if ((v15001.w & 3u) == 0u) { // 15109
                                                                p15157 = p14966; p15158 = p14967; p15159 = p14968; p15160 = p14969; p15161 = p14970; p15162 = p14971; p15163 = v15130; p15164 = v15131; p15165 = v15128; p15166 = 0.0;
                                                                p15167 = 0.0; p15168 = 0.0;
                                                            } else {
                                                                float v15135 = 1.0 - v15127;
                                                                float v15145 = -v15127;
                                                                p15157 = mad(v15145, p14966, p14966); p15158 = mad(v15145, p14967, p14967); p15159 = mad(v15145, p14968, p14968); p15160 = v15135 * p14969; p15161 = v15135 * p14970;
                                                                p15162 = v15135 * p14971; p15163 = (v15130 - p14965) * v15127; p15164 = (v15131 - p14963) * v15127; p15165 = (v15128 - p14964) * v15127; p15166 = (0.0 - p14975) * v15127;
                                                                p15167 = (0.0 - p14972) * v15127; p15168 = (0.0 - p14973) * v15127;
                                                            }
                                                            v15171 = p14975 + p15166;
                                                            v15172 = p14972 + p15167;
                                                            v15173 = p14963 + p15164;
                                                            v15175 = p14964 + p15165;
                                                            v15176 = p14965 + p15163;
                                                            v15177 = p15168 + p14973;
                                                            v15180 = mad(mad(0.032258064 * ((-1.0) + p14974), (float)((v15001.w >> 8u) & 31u), 1.0 - p14974), v15127, p14974);
                                                            [branch] if (p14976 == v15062) { // 15156
                                                                break;
                                                            } else {
                                                                uint v15182 = p14962 + 1u;
                                                                [branch] if (v15182 < 4096u) { // 15181
                                                                    p14962 = v15182; p14963 = v15173; p14964 = v15175; p14965 = v15176; p14966 = p15157; p14967 = p15158; p14968 = p15159; p14969 = p15160; p14970 = p15161; p14971 = p15162;
                                                                    p14972 = v15172; p14973 = v15177; p14974 = v15180; p14975 = v15171; p14976 = v15062 ^ p14976;
                                                                } else {
                                                                    return;
                                                                }
                                                            }
                                                        }
                                                        p15187 = v15173; p15188 = v15175; p15189 = v15176; p15190 = p15157; p15191 = p15158; p15192 = p15159; p15193 = p15160; p15194 = p15161; p15195 = p15162; p15196 = v15172;
                                                        p15197 = v15177; p15198 = v15180; p15199 = v15171;
                                                    }
                                                    uint v15200 = p14940 + 1u;
                                                    [branch] if (v15200 == 2u) { // 15186
                                                        break;
                                                    } else {
                                                        p14940 = v15200; p14941 = p15187; p14942 = p15188; p14943 = p15189; p14944 = p15190; p14945 = p15191; p14946 = p15192; p14947 = p15193; p14948 = p15194; p14949 = p15195;
                                                        p14950 = p15196; p14951 = p15197; p14952 = p15198; p14953 = p15199;
                                                    }
                                                }
                                                p15206 = p15187; p15207 = p15188; p15208 = p15189; p15209 = p15190; p15210 = p15191; p15211 = p15192; p15212 = p15193; p15213 = p15194; p15214 = p15195; p15215 = p15196;
                                                p15216 = p15197; p15217 = p15198; p15218 = p15199;
                                            } else {
                                                p15206 = v14881; p15207 = v14884; p15208 = v14895; p15209 = v14908; p15210 = v14907; p15211 = v14906; p15212 = v14722; p15213 = v14723; p15214 = v14724; p15215 = v14909;
                                                p15216 = v14902; p15217 = 0.0; p15218 = v14902;
                                            }
                                        } else {
                                            p15206 = v14881; p15207 = v14884; p15208 = v14895; p15209 = v14908; p15210 = v14907; p15211 = v14906; p15212 = v14722; p15213 = v14723; p15214 = v14724; p15215 = v14909;
                                            p15216 = v14902; p15217 = 0.0; p15218 = v14902;
                                        }
                                        bool v15219 = 0.0 < p15216;
                                        float v15220 = 1.0 / p15216;
                                        float v15226 = select(p15218 == 0.0, 0.0, v15220 * p15218);
                                        [branch] if (0.0 == p15217) { // 15205
                                            float p15301, p15302, p15303, p15304;
                                            uint4 v15231 = b130[33u];
                                            uint4 v15236 = b130[34u];
                                            uint4 v15241 = b130[35u];
                                            float v15265 = asfloat(v15231.w) + mad(asfloat(v15231.z), v14880, mad(asfloat(v15231.y), v14879, asfloat(v15231.x) * v14878));
                                            float v15267 = asfloat(v15236.w) + mad(asfloat(v15236.z), v14880, mad(asfloat(v15236.y), v14879, asfloat(v15236.x) * v14878));
                                            float v15270 = mad(v15265, 2.0, -1.0);
                                            float v15272 = mad(v15267, 2.0, -1.0);
                                            [branch] if (or(abs(v15272) > 1.0, abs(v15270) > 1.0)) { // 15230
                                                p15301 = 1.0; p15302 = 0.0; p15303 = 0.0; p15304 = 0.0;
                                            } else {
                                                float4 v15295 = t20.SampleLevel(s2, float2(v15265, v15267), 1.0);
                                                p15301 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v15270)), asfloat(0x7fffffffu & asuint(v15272))))); p15302 = v15295.x; p15303 = v15295.y;
                                                p15304 = v15295.z;
                                            }
                                            uint4 v15314 = b129[134u];
                                            uint4 v15316 = b129[148u];
                                            uint4 v15318 = b129[161u];
                                            uint4 v15320 = b129[162u];
                                            uint4 v15322 = b130[3u];
                                            float3 v15325 = t2.Load<float3>(1996u + v222);
                                            float v15333 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                            uint4 v15336 = b129[68u];
                                            uint4 v15339 = b129[69u];
                                            float4 v15345 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v14671))), 0.0);
                                            float v15351 = saturate(asfloat(v15314.w) * v14671);
                                            float v15355 = asfloat(v15318.z) * p14806;
                                            float v15359 = mad(v15325.z, v14878, v15325.x);
                                            float v15360 = mad(v15325.z, v14879, v15325.y);
                                            float4 v15365 = t13.SampleLevel(s2, float3(v15359, v15360, 0.0), 0.0);
                                            float4 v15369 = t23.SampleLevel(s2, float3(v15359, v15360, 0.0), 0.0);
                                            float v15373 = saturate(mad(asfloat(v15316.z), max(max(p15209, p15210), p15211), -1.0) * (-2.0)) * select(v15219, select(p15215 == 0.0, 0.0, v15220 * p15215), p15215);
                                            float v15376 = saturate(exp2((-1.442695) * min(p15304, max(0.0, mad(p15303, asfloat(v15241.w) + mad(asfloat(v15241.z), v14880, mad(asfloat(v15241.y), v14879, asfloat(v15241.x) * v14878)), -p15302)))) + asfloat(v15336.y));
                                            float v15378 = r129.Load<float>(1224u + v13789);
                                            float v15383 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                            float v15389 = mad(-v15373, v15373, 1.0);
                                            float v15394 = mad(asfloat(v15336.z) - v15376, p15301, v15376);
                                            float v15396 = v15394 * p14806;
                                            float v15401 = saturate(1.3333334 * ((-0.25) + v15394));
                                            float v15407 = (v14713.y * v14721) * v15401;
                                            float v15408 = (v14713.x * v14721) * v15401;
                                            float v15409 = (v14713.z * v14721) * v15401;
                                            float v15430 = 0.07957747 * select(v15389 == 0.0, 0.0, v15389 * (1.0 / exp2(1.5 * log2(mad(-(v13760 + v13760), v15373, mad(v15373, v15373, 1.0))))));
                                            float v15455 = select(v15219, v15226, 1.0);
                                            float v15459 = (mad(v15333 * (0.88622755 * (v15369.x - v15365.x)), v15351, v15333 * (0.88622755 * v15365.x)) * v15455) * v15355;
                                            float v15460 = (mad(v15333 * (0.88622755 * (v15369.y - v15365.y)), v15351, v15333 * (0.88622755 * v15365.y)) * v15455) * v15355;
                                            float v15461 = (mad(v15333 * (0.88622755 * (v15369.z - v15365.z)), v15351, v15333 * (0.88622755 * v15365.z)) * v15455) * v15355;
                                            float v15471 = select(and(v15322.w == 0u, v15219), v15226, 1.0);
                                            p15477 = mad(max(min(v15409, 0.0), min(max(v15409, 0.0), v15378)) * p14806, v15471, mad(mad(v15383 * ((asfloat(v15339.z) * v15396) * v15345.z), v15430, v15461), p15211, (asfloat(v15320.w) * p15212) * v15461));
                                            p15478 = mad(max(min(v15407, 0.0), min(max(v15407, 0.0), v15378)) * p14806, v15471, mad(mad(v15383 * ((asfloat(v15339.y) * v15396) * v15345.y), v15430, v15460), p15210, (asfloat(v15320.w) * p15213) * v15460));
                                            p15479 = mad(max(min(v15408, 0.0), min(max(v15408, 0.0), v15378)) * p14806, v15471, mad(mad(v15383 * ((asfloat(v15339.x) * v15396) * v15345.x), v15430, v15459), p15209, (asfloat(v15320.w) * p15214) * v15459));
                                        } else {
                                            p15477 = 0.0; p15478 = 0.0; p15479 = 0.0;
                                        }
                                        float v15480 = (-1.442695) * v14664;
                                        float v15488 = exp2(v15480 * p15208);
                                        float v15489 = exp2(v15480 * p15207);
                                        float v15490 = exp2(v15480 * p15206);
                                        p15523 = mad(((1.0 - v15490) * p15477) * (1.0 / max(1e-06f, p15206)), v14643, v14654); p15524 = select(or(v15490 == 0.0, v14643 == 0.0), 0.0, v15490 * v14643);
                                        p15525 = select(or(v15489 == 0.0, v14642 == 0.0), 0.0, v15489 * v14642); p15526 = select(or(v15488 == 0.0, v14641 == 0.0), 0.0, v15488 * v14641);
                                        p15527 = mad(((1.0 - v15489) * p15478) * (1.0 / max(1e-06f, p15207)), v14642, v14656);
                                        p15528 = mad(((1.0 - v15488) * p15479) * (1.0 / max(1e-06f, p15208)), v14641, v14655);
                                    } else {
                                        p15523 = v14654; p15524 = v14643; p15525 = v14642; p15526 = v14641; p15527 = v14656; p15528 = v14655;
                                    }
                                    p15543 = mad((-1.0) + p15524, v13491, 1.0); p15544 = p15523 * v13491; p15545 = mad((-1.0) + p15525, v13491, 1.0); p15546 = p15528 * v13491; p15547 = p15527 * v13491;
                                    p15550 = mad((-1.0) + p15526, v13491, 1.0);
                                } else {
                                    p15543 = 1.0; p15544 = 0.0; p15545 = 1.0; p15546 = 0.0; p15547 = 0.0; p15550 = 1.0;
                                }
                            }
                            uint4 v15551 = b129[161u];
                            float v15558 = max(0.05, saturate(mad(v596, asfloat(v15551.x), asfloat(v15551.y))));
                            float v15559 = v15558 * p15550;
                            float v15560 = v15558 * p15545;
                            float v15561 = v15558 * p15543;
                            uint4 v15562 = b129[135u];
                            [branch] if (v13477 < abs(asfloat(v15562.x))) { // 15542
                                float v15569 = abs(v458);
                                float v15570 = abs(v465);
                                float v15571 = abs(v476);
                                bool v15574 = and(v15571 >= v15569, v15571 >= v15570);
                                bool v15575 = v15570 >= v15569;
                                bool v15579 = v465 < 0.0;
                                float v15580 = -v465;
                                bool v15584 = v476 < 0.0;
                                bool v15585 = v458 < 0.0;
                                float v15591 = 1.0 / abs(select(v15574, v476, select(v15575, v465, v458)) * 2.0);
                                float v15601 = mad((select(v15574, select(v15584, v705, v458), select(v15575, v458, select(v15585, v476, v710))) * v15591) + 1.5, 2.0, -3.0);
                                float v15602 = mad((select(v15574, v15580, select(v15575, select(v15579, v710, v476), v15580)) * v15591) + 1.5, 2.0, -3.0);
                                float v15603 = -v15601;
                                float v15604 = -v15602;
                                uint v15605 = (uint)select(v15574, select(v15584, 5.0, 4.0), select(v15575, select(v15579, 3.0, 2.0), select(v15585, 1.0, 0.0)));
                                bool v15606 = v15605 == 1u;
                                bool v15608 = v15605 == 2u;
                                bool v15609 = v15605 == 3u;
                                bool v15611 = v15605 == 4u;
                                bool v15614 = v15605 == 5u;
                                float v15615 = select(v15614, v15603, select(or(v15611, or(v15609, v15608)), v15601, select(v15606, -1.0, 1.0)));
                                float v15619 = select(or(v15614, v15611), v15604, select(v15609, -1.0, select(v15608, 1.0, v15604)));
                                float v15624 = select(v15614, -1.0, select(v15611, 1.0, select(v15609, v15604, select(v15608, v15602, select(v15606, v15601, v15603)))));
                                float4 v15625 = t26.SampleLevel(s2, float3(v15615, v15619, v15624), 0.0);
                                float2 v15631 = t2.Load<float2>(600u + v222);
                                uint4 v15634 = b129[62u];
                                uint4 v15637 = b129[145u];
                                float v15642 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                float v15644 = v712 - v15631.y;
                                float v15645 = v13465 - v15631.y;
                                float v15646 = v13464 - v15631.x;
                                float v15647 = v708 - v15631.x;
                                float v15649 = asfloat(v15637.z) + v704;
                                float v15652 = asfloat(v15637.z) + v631;
                                bool v15669 = 0.0 < saturate(((sqrt(mad(v15649, v15649, mad(v15647, v15647, v15644 * v15644))) - asfloat(v15637.z)) - asfloat(v15634.x)) * asfloat(v15634.z));
                                bool v15670 = 0.0 < saturate(((sqrt(mad(v15652, v15652, mad(v15646, v15646, v15645 * v15645))) - asfloat(v15637.z)) - asfloat(v15634.x)) * asfloat(v15634.z));
                                float v15671 = v15642 * v15625.z;
                                float v15672 = v15642 * v15625.y;
                                float v15673 = v15642 * v15625.x;
                                [branch] if (select(v15670, v15669, !v15669)) { // 15568
                                    p15697 = v15561; p15698 = p15544; p15699 = v15560; p15700 = p15546; p15701 = p15547; p15704 = v15559;
                                } else {
                                    float4 v15677 = t27.SampleLevel(s2, float3(v15615, v15619, v15624), 0.0);
                                    p15697 = v15677.z * v15561; p15698 = select(v15670, mad(v15677.z, p15544, v15671), mad(v15671, v15561, p15544)); p15699 = v15677.y * v15560;
                                    p15700 = select(v15670, mad(v15677.x, p15546, v15673), mad(v15673, v15559, p15546)); p15701 = select(v15670, mad(v15677.y, p15547, v15672), mad(v15672, v15560, p15547));
                                    p15704 = v15677.x * v15559;
                                }
                            } else {
                                p15697 = v15561; p15698 = p15544; p15699 = v15560; p15700 = p15546; p15701 = p15547; p15704 = v15559;
                            }
                            p15719 = p15698 * p13457; p15720 = mad((-1.0) + p15704, p13457, 1.0); p15721 = mad((-1.0) + p15697, p13457, 1.0); p15722 = mad((-1.0) + p15699, p13457, 1.0);
                            p15723 = p15700 * p13457; p15724 = p15701 * p13457;
                        }
                        [branch] if (and((1u & (v179.y >> 22u)) == 1u, or(v13463, v638))) { // 15717
                            float p15874, p15875, p15876, p15877, p15878, p15879, p15911, p15912, p15913, p15914, p15915, p15916, p15962, p15963, p15964, p15965;
                            float p15966, p15967, p16860, p16861, p16862, p16925, p16926, p16927;
                            float v15742 = select(and(and(v636, v635), v13459), min(v596, v13472), v596);
                            float v15744 = select(v638, 0.0, v13472);
                            float v15748 = mad(v15744, v458, v13464);
                            float v15749 = mad(v15744, v465, v13465);
                            uint4 v15750 = b129[115u];
                            uint4 v15755 = b129[116u];
                            [branch] if ((v15750.w & 8u) == 0u) { // 15734
                                p15874 = asfloat(v15750.z); p15875 = asfloat(v15750.y); p15876 = asfloat(v15750.x); p15877 = asfloat(v15755.z); p15878 = asfloat(v15755.x); p15879 = asfloat(v15755.y);
                            } else {
                                uint4 v15762 = b133[0u];
                                uint4 v15767 = b133[1u];
                                float v15775 = v15748 - asfloat(v15767.x);
                                float v15779 = v15748 - asfloat(v15762.x);
                                float v15788 = select(v15775 == 0.0, 0.0, v15775 * (1.0 / asfloat(v15767.z)));
                                float v15792 = mad(-(v15749 - asfloat(v15767.y)), 1.0 / asfloat(v15767.w), 1.0);
                                float v15795 = select(v15779 == 0.0, 0.0, v15779 * (1.0 / asfloat(v15762.z)));
                                float v15797 = mad(-(v15749 - asfloat(v15762.y)), 1.0 / asfloat(v15762.w), 1.0);
                                float4 v15798 = t30.SampleLevel(s2, float2(v15788, v15792), 0.0);
                                float4 v15803 = t29.SampleLevel(s2, float2(v15795, v15797), 0.0);
                                float4 v15808 = t31.SampleLevel(s2, float2(v15788, v15792), 0.0);
                                float4 v15814 = t28.SampleLevel(s2, float2(v15795, v15797), 0.0);
                                float v15827 = abs(mad(-0.5, asfloat(v15767.z), v15748) - asfloat(v15767.x));
                                float v15832 = abs(mad(-0.5, asfloat(v15767.w), v15749) - asfloat(v15767.y));
                                float v15840 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v15827 == 0.0, 0.0, v15827 * (1.0 / (asfloat(v15767.z) * 0.5)))), saturate(select(v15832 == 0.0, 0.0, v15832 * (1.0 / (asfloat(v15767.w) * 0.5)))))));
                                float v15843 = (v15840 * v15840) * mad(-2.0, v15840, 3.0);
                                float v15853 = mad(v15843, v15803.w - v15798.w, v15798.w);
                                float v15858 = mad(v15843, v15814.w - v15808.w, v15808.w);
                                p15874 = mad(v15843, v15803.z - v15798.z, v15798.z) * v15853; p15875 = mad(v15843, v15803.y - v15798.y, v15798.y) * v15853;
                                p15876 = mad(v15843, v15803.x - v15798.x, v15798.x) * v15853; p15877 = mad(v15843, v15814.z - v15808.z, v15808.z) * v15858;
                                p15878 = mad(v15843, v15814.x - v15808.x, v15808.x) * v15858; p15879 = mad(v15843, v15814.y - v15808.y, v15808.y) * v15858;
                            }
                            [branch] if ((v15750.w & 40u) != 40u) { // 15873
                                p15911 = p15874; p15912 = p15875; p15913 = p15876; p15914 = p15877; p15915 = p15878; p15916 = p15879;
                            } else {
                                p15911 = asfloat(v15750.z) * p15874; p15912 = asfloat(v15750.y) * p15875; p15913 = asfloat(v15750.x) * p15876; p15914 = asfloat(v15755.z) * p15877;
                                p15915 = asfloat(v15755.x) * p15878; p15916 = asfloat(v15755.y) * p15879;
                            }
                            [branch] if ((v15750.w & 16u) == 0u) { // 15910
                                p15962 = p15911; p15963 = p15912; p15964 = p15913; p15965 = p15914; p15966 = p15915; p15967 = p15916;
                            } else {
                                uint4 v15920 = b129[112u];
                                uint4 v15925 = b129[113u];
                                p15962 = mad(asfloat(v15920.w), asfloat(v15920.z) - p15911, p15911); p15963 = mad(asfloat(v15920.w), asfloat(v15920.y) - p15912, p15912);
                                p15964 = mad(asfloat(v15920.w), asfloat(v15920.x) - p15913, p15913); p15965 = mad(asfloat(v15920.w), asfloat(v15925.z) - p15914, p15914);
                                p15966 = mad(asfloat(v15920.w), asfloat(v15925.x) - p15915, p15915); p15967 = mad(asfloat(v15920.w), asfloat(v15925.y) - p15916, p15916);
                            }
                            float v15968 = asfloat(v231.x) + v15748;
                            float v15969 = (v15744 * v476) + v298;
                            float v15970 = asfloat(v231.y) + v15749;
                            float v15973 = max(p15966, p15964);
                            float v15976 = max(p15967, p15963);
                            float v15979 = max(p15965, p15962);
                            [branch] if (v638) { // 15961
                                uint p16051, p16068, p16069, p16070;
                                float v15984 = sqrt(mad(v15969, v15969, mad(v15968, v15968, v15970 * v15970)));
                                float3 v15986 = t2.Load<float3>(1756u + v222);
                                float3 v15991 = t2.Load<float3>(1784u + v222);
                                float v15994 = v15968 - v15986.x;
                                float v15996 = v15970 - v15986.y;
                                float v15998 = v15969 - v15986.z;
                                uint v16011 = (uint)log2(v15991.z * max(max(asfloat(0x7fffffffu & asuint(v15994)), asfloat(0x7fffffffu & asuint(v15996))), asfloat(0x7fffffffu & asuint(v15998))));
                                [branch] if (6u > v16011) { // 15980
                                    float v16019 = 1.0 / ((0.03125 * v15991.x) * ((float)(1u << (v16011 & 31u))));
                                    float v16033 = t2.Load<float>(1772u + v222);
                                    float v16036 = (float)(int)asuint(v16033);
                                    p16051 = (((((asuint(v16033) * v16011) + ((uint)(v16036 * mad(select(v15994 == 0.0, 0.0, v15994 * v16019), 0.5, 0.5)))) * asuint(v16033)) + ((uint)(v16036 * mad(select(v15996 == 0.0, 0.0, v15996 * v16019), 0.5, 0.5)))) * asuint(v16033)) + ((uint)(v16036 * mad(select(v15998 == 0.0, 0.0, v15998 * v16019), 0.5, 0.5)));
                                } else {
                                    p16051 = 0xffffffffu;
                                }
                                bool v16052 = 0xffffffffu != p16051;
                                uint v16054 = select(v16052, p16051 << 3u, 0xffffffffu);
                                [branch] if (v16052) { // 16050
                                    float4 v16058 = t10[min(v16054, 0x7ffffffu)];
                                    p16068 = select(0u == (0xffffff7fu & asuint(v16058.x)), 0xffffffffu, 0u); p16069 = 0xffffff00u & asuint(v16058.x); p16070 = 255u & asuint(v16058.x);
                                } else {
                                    p16068 = 0xffffffffu; p16069 = 0u; p16070 = 0u;
                                }
                                [branch] if (0xffffffffu == p16068) { // 16067
                                    p16860 = 0.0; p16861 = 0.0; p16862 = 0.0;
                                } else {
                                    uint p16083;
                                    float p16084, p16085, p16086, p16106, p16850, p16851, p16852;
                                    float v16074 = 0.025 * v15984;
                                    uint v16076 = (v36.x >> 28u) & 12u;
                                    uint v16077 = min(v16076, 0x7fffffc0u);
                                    uint v16078 = 0x7fffffc0u - v16077;
                                    float v16079 = max(0.0001, (5e-06f) * v15984);
                                    uint v16081 = (v36.x >> 22u) & 12u;
                                    p16083 = 0u; p16084 = 0.0; p16085 = 0.0; p16086 = 0.0;
                                    [loop] while (true) { // 16082
                                        [branch] if (p16083 == 0u) { // 16082
                                            p16106 = asfloat(p16069);
                                        } else {
                                            float p16103;
                                            [branch] if (0u != ((1u << ((p16083 + 0xffffffffu) & 31u)) & p16070)) { // 16089
                                                float4 v16099 = t10[min(p16083 + v16054, 0x7ffffffu)];
                                                p16103 = v16099.x;
                                            } else {
                                                p16103 = 0.0;
                                            }
                                            p16106 = p16103;
                                        }
                                        [branch] if (asuint(p16106) == 0u) { // 16105
                                            p16850 = p16084; p16851 = p16085; p16852 = p16086;
                                        } else {
                                            uint p16113;
                                            float p16114, p16115, p16116, p16117, p16838, p16839, p16840;
                                            uint v16111 = (p16083 << 5u) + 0xfffffff8u;
                                            p16113 = 0u; p16114 = p16084; p16115 = p16085; p16116 = p16086; p16117 = p16106;
                                            [loop] while (true) { // 16112
                                                uint v16119 = firstbitlow(asuint(p16117));
                                                uint v16121 = 1u << (v16119 & 31u);
                                                [branch] if (0u != (v16121 & asuint(p16106))) { // 16112
                                                    float p16287, p16825, p16826, p16827, p16828;
                                                    uint v16127 = (v16111 + v16119) << 9u;
                                                    uint v16129 = min(v16127 + v16076, 0x7fffffc0u);
                                                    float3 v16130 = t0.Load<float3>(v16129);
                                                    uint v16136 = min((v16127 + 16u) + v16076, 0x7fffffc0u);
                                                    float3 v16137 = t0.Load<float3>(v16136);
                                                    float4 v16145 = t0.Load<float4>(min(v16127 | 32u, v16078) + v16077);
                                                    float v16155 = f16tof32(asuint(v16137.y) >> 16u);
                                                    float v16157 = v16130.y - v15970;
                                                    float v16158 = v16130.x - v15968;
                                                    float v16160 = f16tof32(asuint(v16145.x) >> 16u);
                                                    float v16162 = v16130.z - v15969;
                                                    float v16163 = f16tof32(asuint(v16137.y));
                                                    float v16167 = f16tof32(asuint(v16145.x));
                                                    float v16170 = f16tof32(asuint(v16145.w) & 65535u);
                                                    float v16171 = f16tof32(asuint(v16137.z));
                                                    float v16174 = f16tof32(asuint(v16145.w) >> 16u);
                                                    float v16175 = f16tof32(asuint(v16145.y));
                                                    float v16180 = rsqrt(max(mad(v16171, v16171, mad(v16163, v16163, v16155 * v16155)), 1.1754944e-38f));
                                                    float v16181 = mad(v16162, v16162, mad(v16158, v16158, v16157 * v16157));
                                                    float v16183 = rsqrt(max(mad(v16175, v16175, mad(v16167, v16167, v16160 * v16160)), 1.1754944e-38f));
                                                    float v16185 = rsqrt(max(v16181, 1.1754944e-38f));
                                                    float v16186 = v16180 * v16163;
                                                    float v16187 = v16180 * v16155;
                                                    float v16188 = v16180 * v16171;
                                                    float v16189 = v16183 * v16160;
                                                    float v16190 = v16183 * v16167;
                                                    float v16191 = v16183 * v16175;
                                                    float v16199 = mad(v16191, v16187, -(v16189 * v16188));
                                                    float v16201 = mad(v16190, v16188, -(v16191 * v16186));
                                                    float v16203 = mad(v16189, v16186, -(v16190 * v16187));
                                                    [branch] if ((asuint(v16137.z) & 131072u) != 0u) { // 16125
                                                        p16287 = 0.0;
                                                    } else {
                                                        float p16272;
                                                        uint v16207 = min((v16127 + 24u) + v16076, 0x7fffffc0u);
                                                        float v16208 = t0.Load<float>(v16207);
                                                        float v16214 = select((1u & (asuint(v16208) >> 20u)) == 1u, 0.0, 1.0);
                                                        [branch] if ((asuint(v16208) & 0x1000000u) == 0u) { // 16204
                                                            p16272 = v16214;
                                                        } else {
                                                            float p16260;
                                                            float v16221 = t0.Load<float>(min((v16127 + 60u) + v16076, 0x7fffffc0u));
                                                            [branch] if (asuint(v16221) < 0x1000000u) { // 16217
                                                                p16260 = 1.0;
                                                            } else {
                                                                float v16253, p16233;
                                                                uint p16231, p16232;
                                                                uint v16226 = asuint(v16221) >> 24u;
                                                                float v16227 = -v16157;
                                                                float v16228 = -v16158;
                                                                float v16229 = -v16162;
                                                                p16231 = 0u; p16232 = 0u; p16233 = 1.0;
                                                                [loop] while (true) { // 16230
                                                                    uint v16235 = p16232 + 1u;
                                                                    float4 v16242 = t0.Load<float4>(min(v16127 + (((p16232 << 5u) | 16u) + 144u), v16078) + v16077);
                                                                    float v16251 = saturate(mad(v16229, v16242.z, mad(v16228, v16242.x, v16227 * v16242.y)) + v16242.w);
                                                                    v16253 = (v16251 * v16251) * p16233;
                                                                    uint v16254 = p16231 + 1u;
                                                                    [branch] if (or(v16235 >= v16226, v16254 >= 4096u)) { // 16230
                                                                        break;
                                                                    } else {
                                                                        p16231 = v16254; p16232 = v16235; p16233 = v16253;
                                                                    }
                                                                }
                                                                p16260 = v16253;
                                                            }
                                                            float v16262 = t0.Load<float>(v16207);
                                                            p16272 = v16214 * select((1u & (asuint(v16262) >> 27u)) == 1u, 1.0 - p16260, p16260);
                                                        }
                                                        float v16273 = t0.Load<float>(v16136);
                                                        p16287 = (f16tof32(32736u & (asuint(v16273) >> 17u)) * p16272) * saturate((1.0 / v16079) * f16tof32(asuint(v16145.w)));
                                                    }
                                                    float v16291 = t0.Load<float>(min((v16127 + 24u) + v16076, 0x7fffffc0u));
                                                    uint v16294 = asuint(v16291) >> 30u;
                                                    [branch] if (or(0.0 < p16287, 0.0 > p16287)) { // 16286
                                                        float v16502, v16503, p16808, p16500, p16501;
                                                        float v16304 = f16tof32(asuint(v16145.w));
                                                        float v16305 = v16304 * v16304;
                                                        float v16308 = mad(v16162, v16188, mad(v16158, v16186, v16157 * v16187));
                                                        float2 v16311 = t0.Load<float2>(min((v16127 + 56u) + v16076, 0x7fffffc0u));
                                                        float2 v16317 = t0.Load<float2>(min((v16127 + 88u) + v16076, 0x7fffffc0u));
                                                        float v16322 = f16tof32(asuint(v16311.y) & 65535u);
                                                        [branch] if (v16294 != 1u) { // 16300
                                                            [branch] if (v16294 != 0u) { // 16419
                                                                [branch] if (v16294 != 2u) { // 16444
                                                                    float p16805;
                                                                    [branch] if ((-0.0) > v16308) { // 16504
                                                                        float v16513 = -v16158;
                                                                        float v16523 = -v16162;
                                                                        float v16524 = mad(v16523, v16191, mad(v16513, v16190, -(v16157 * v16189)));
                                                                        float v16525 = mad(v16523, v16203, mad(v16513, v16199, -(v16157 * v16201)));
                                                                        bool v16531 = 0.0 <= v16524;
                                                                        float v16532 = -v16525;
                                                                        float v16533 = -v16157;
                                                                        float v16538 = mad(v16189, v16170, -(v16201 * v16174));
                                                                        float v16542 = mad(v16190, v16170, -(v16199 * v16174));
                                                                        float v16544 = mad(v16191, v16170, -(v16203 * v16174));
                                                                        float v16546 = v16538 + v16157;
                                                                        float v16547 = -select(v16531, v16170, -v16170);
                                                                        float v16548 = mad(v16547, v16189, mad(v16532, v16201, v16533));
                                                                        float v16549 = mad(v16547, v16190, mad(v16532, v16199, v16513));
                                                                        float v16551 = mad(-v16201, v16174, mad(v16170, -v16189, v16157));
                                                                        float v16552 = mad(v16547, v16191, mad(v16532, v16203, v16523));
                                                                        float v16553 = v16542 + v16158;
                                                                        float v16557 = mad(-v16199, v16174, mad(v16170, -v16190, v16158));
                                                                        float v16560 = mad(-v16203, v16174, mad(v16170, -v16191, v16162));
                                                                        float v16562 = v16544 + v16162;
                                                                        bool v16565 = 0.0 <= v16525;
                                                                        float v16567 = mad(v16201, v16174, mad(v16189, v16170, v16157));
                                                                        float v16568 = v16158 - v16542;
                                                                        float v16569 = v16157 - v16538;
                                                                        float v16570 = mad(v16199, v16174, mad(v16190, v16170, v16158));
                                                                        float v16572 = rsqrt(max(mad(v16552, v16552, mad(v16549, v16549, v16548 * v16548)), 1.1754944e-38f));
                                                                        float v16573 = mad(v16203, v16174, mad(v16191, v16170, v16162));
                                                                        float v16574 = -v16524;
                                                                        float v16583 = -select(v16565, v16174, -v16174);
                                                                        float v16584 = mad(v16583, v16201, mad(v16574, v16189, v16533));
                                                                        float v16587 = mad(v16583, v16199, mad(v16574, v16190, v16513));
                                                                        float v16588 = mad(v16583, v16203, mad(v16574, v16191, v16523));
                                                                        float v16592 = rsqrt(max(mad(v16562, v16562, mad(v16553, v16553, v16546 * v16546)), 1.1754944e-38f));
                                                                        float v16594 = v16162 - v16544;
                                                                        float v16598 = rsqrt(max(mad(v16560, v16560, mad(v16557, v16557, v16551 * v16551)), 1.1754944e-38f));
                                                                        float4 v16600 = t0.Load<float4>(v16129);
                                                                        float4 v16603 = t0.Load<float4>(v16136);
                                                                        float v16607 = mad(v16572 * v16552, v16191, mad(v16572 * v16549, v16190, (v16572 * v16548) * v16189));
                                                                        float v16608 = v16592 * v16562;
                                                                        float v16610 = rsqrt(max(mad(v16573, v16573, mad(v16570, v16570, v16567 * v16567)), 1.1754944e-38f));
                                                                        float v16611 = v16592 * v16546;
                                                                        float v16612 = v16592 * v16553;
                                                                        float v16614 = v16598 * v16557;
                                                                        float v16615 = v16598 * v16560;
                                                                        float v16617 = v16598 * v16551;
                                                                        float v16619 = rsqrt(max(mad(v16588, v16588, mad(v16587, v16587, v16584 * v16584)), 1.1754944e-38f));
                                                                        float v16624 = v16610 * v16573;
                                                                        float v16626 = mad(v16612, v16615, -(v16608 * v16614));
                                                                        float v16628 = mad(v16608, v16617, -(v16611 * v16615));
                                                                        float v16630 = v16610 * v16570;
                                                                        float v16631 = v16610 * v16567;
                                                                        float v16635 = rsqrt(max(mad(v16594, v16594, mad(v16568, v16568, v16569 * v16569)), 1.1754944e-38f));
                                                                        float v16637 = mad(v16611, v16614, -(v16612 * v16617));
                                                                        float v16641 = mad(v16630, v16608, -(v16624 * v16612));
                                                                        float v16645 = mad(v16624, v16611, -(v16631 * v16608));
                                                                        float v16649 = v16635 * v16594;
                                                                        float v16650 = v16635 * v16569;
                                                                        float v16652 = rsqrt(max(mad(v16637, v16637, mad(v16628, v16628, v16626 * v16626)), 1.1754944e-38f));
                                                                        float v16653 = v16635 * v16568;
                                                                        float v16655 = mad(v16631, v16612, -(v16630 * v16611));
                                                                        float v16663 = v16652 * v16628;
                                                                        float v16665 = mad(v16653, v16624, -(v16649 * v16630));
                                                                        float v16667 = mad(v16649, v16631, -(v16650 * v16624));
                                                                        float v16670 = rsqrt(max(mad(v16655, v16655, mad(v16645, v16645, v16641 * v16641)), 1.1754944e-38f));
                                                                        float v16674 = mad(v16650, v16615, -(v16649 * v16617));
                                                                        float v16676 = mad(v16649, v16614, -(v16653 * v16615));
                                                                        float v16679 = mad(v16650, v16630, -(v16653 * v16631));
                                                                        float v16681 = v16652 * v16626;
                                                                        float v16683 = v16670 * v16641;
                                                                        float v16685 = mad(v16653, v16617, -(v16650 * v16614));
                                                                        float v16687 = v16670 * v16645;
                                                                        float v16692 = rsqrt(max(mad(v16679, v16679, mad(v16667, v16667, v16665 * v16665)), 1.1754944e-38f));
                                                                        float v16693 = v16652 * v16637;
                                                                        float v16695 = v16670 * v16655;
                                                                        float v16700 = rsqrt(max(mad(v16685, v16685, mad(v16674, v16674, v16676 * v16676)), 1.1754944e-38f));
                                                                        float v16701 = mad(v16619 * v16588, v16203, mad(v16619 * v16587, v16199, (v16619 * v16584) * v16201));
                                                                        float v16702 = mad(v16693, v16695, mad(v16663, v16687, v16681 * v16683));
                                                                        float v16703 = v16692 * v16665;
                                                                        float v16704 = v16692 * v16667;
                                                                        float v16705 = v16692 * v16679;
                                                                        float v16708 = abs(v16702);
                                                                        float v16712 = v16700 * v16676;
                                                                        float v16713 = v16700 * v16674;
                                                                        float v16716 = v16700 * v16685;
                                                                        float v16720 = mad(v16695, v16705, mad(v16687, v16704, v16683 * v16703));
                                                                        float v16721 = sqrt(1.0 - v16708);
                                                                        float v16725 = abs(v16720);
                                                                        float v16728 = mad(v16705, v16716, mad(v16704, v16713, v16703 * v16712));
                                                                        float v16729 = mad(v16716, v16693, mad(v16713, v16663, v16712 * v16681));
                                                                        float v16730 = mad(mad(mad(mad(mad(-0.0043601324, v16708, 0.019467467), v16708, -0.045130268), v16708, 0.08797309), v16708, -0.21453293), v16708, 1.5707964);
                                                                        float v16733 = f16tof32(asuint(v16600.w)) * v16181;
                                                                        float v16734 = abs(v16728);
                                                                        float v16736 = abs(v16729);
                                                                        float v16748 = sqrt(1.0 - v16725);
                                                                        float v16749 = mad(mad(mad(mad(mad(-0.0043601324, v16725, 0.019467467), v16725, -0.045130268), v16725, 0.08797309), v16725, -0.21453293), v16725, 1.5707964);
                                                                        float v16752 = sqrt(1.0 - v16734);
                                                                        float v16756 = mad(mad(mad(mad(mad(-0.0043601324, v16734, 0.019467467), v16734, -0.045130268), v16734, 0.08797309), v16734, -0.21453293), v16734, 1.5707964);
                                                                        float v16760 = sqrt(1.0 - v16736);
                                                                        float v16771 = mad(mad(mad(mad(mad(-0.0043601324, v16736, 0.019467467), v16736, -0.045130268), v16736, 0.08797309), v16736, -0.21453293), v16736, 1.5707964);
                                                                        float v16776 = saturate(mad(select(v16531, -v16607, v16607), f16tof32(asuint(v16603.w)), f16tof32(asuint(v16603.w) >> 16u)));
                                                                        float v16781 = saturate(mad(select(v16565, -v16701, v16701), f16tof32(asuint(v16145.z)), f16tof32(asuint(v16145.z) >> 16u)));
                                                                        float v16795 = (saturate(mad(-v16733, v16733, 1.0)) * v16776) * v16781;
                                                                        p16805 = (((((v16317.x * p16287) * saturate(mad(v16181, v16322, v16311.x))) * mad(-2.0, v16776, 3.0)) * mad(v16781, -2.0, 3.0)) * (v16795 * v16795)) * max(0.0, ((((-6.2831855) + select((-0.0) > v16702, v16730 * v16721, mad(-v16730, v16721, 3.1415927))) + select((-0.0) > v16720, v16749 * v16748, mad(-v16749, v16748, 3.1415927))) + select((-0.0) > v16728, v16756 * v16752, mad(-v16756, v16752, 3.1415927))) + select((-0.0) > v16729, v16771 * v16760, mad(-v16771, v16760, 3.1415927)));
                                                                    } else {
                                                                        p16805 = 0.0;
                                                                    }
                                                                    p16808 = p16805;
                                                                } else {
                                                                    float4 v16447 = t0.Load<float4>(v16129);
                                                                    float v16454 = v16174 * v16187;
                                                                    float v16455 = v16174 * v16186;
                                                                    float v16456 = v16174 * v16188;
                                                                    float v16460 = -(0.5 * v16174);
                                                                    float v16461 = mad(v16187, v16460, v16447.y);
                                                                    float v16462 = mad(v16186, v16460, v16447.x);
                                                                    float v16463 = mad(v16188, v16460, v16447.z);
                                                                    float v16472 = mad(v15969 - v16463, v16456, mad(v15968 - v16462, v16455, (v15970 - v16461) * v16454));
                                                                    float v16476 = saturate(select(v16472 == 0.0, 0.0, v16472 * (1.0 / mad(v16456, v16456, mad(v16455, v16455, v16454 * v16454)))));
                                                                    float v16477 = mad(v16476, v16454, v16461 - v15970);
                                                                    float v16479 = mad(v16476, v16455, v16462 - v15968);
                                                                    float v16481 = mad(v16476, v16456, v16463 - v15969);
                                                                    float v16483 = mad(v16481, v16481, mad(v16479, v16479, v16477 * v16477));
                                                                    float v16485 = v16483 * f16tof32(asuint(v16447.w));
                                                                    float v16491 = saturate(mad(-v16485, v16485, 1.0));
                                                                    p16500 = ((v16491 * v16491) * p16287) * saturate(mad(v16322, v16483, v16311.x)); p16501 = select(v16305 == 0.0, 0.0, v16305 * (1.0 / (v16483 + v16074)));
                                                                    v16502 = v16317.x * p16501;
                                                                    v16503 = v16502 * p16500;
                                                                    p16808 = v16503;
                                                                }
                                                            } else {
                                                                float v16425 = t0.Load<float>(min((v16127 + 12u) + v16076, 0x7fffffc0u));
                                                                float v16436 = f16tof32(asuint(v16425)) * v16181;
                                                                float v16439 = saturate(mad(-v16436, v16436, 1.0));
                                                                p16808 = (v16317.x * select(v16305 == 0.0, 0.0, (1.0 / (v16181 + v16074)) * v16305)) * (((v16439 * v16439) * p16287) * saturate(mad(v16181, v16322, v16311.x)));
                                                            }
                                                        } else {
                                                            float4 v16324 = t0.Load<float4>(v16129);
                                                            float4 v16327 = t0.Load<float4>(v16136);
                                                            float v16334 = mad(v16186, v16308, -v16158);
                                                            float v16337 = mad(v16188, v16308, -v16162);
                                                            float v16340 = f16tof32(asuint(v16324.w)) * v16181;
                                                            float v16342 = mad(v16187, v16308, -v16157);
                                                            float v16345 = saturate(mad(-v16340, v16340, 1.0));
                                                            float2 v16356 = t0.Load<float2>(min((v16127 + 64u) + v16076, 0x7fffffc0u));
                                                            float v16370 = saturate(mad(saturate(mad(-v16188, v16185 * v16162, mad(v16186, -(v16185 * v16158), -(v16187 * (v16185 * v16157))))), f16tof32(asuint(v16327.w)), f16tof32(asuint(v16327.w) >> 16u)));
                                                            float v16371 = v16370 * v16370;
                                                            float v16372 = -v16370;
                                                            float v16379 = f16tof32(asuint(v16356.y) >> 16u);
                                                            float v16385 = 0.003921569 * ((float)(asuint(v16356.x) >> 24u));
                                                            float v16391 = mad(v16385, v16187, v16157);
                                                            float v16392 = mad(v16385, v16186, v16158);
                                                            float v16393 = mad(v16385, v16188, v16162);
                                                            float v16400 = saturate(max(0.0, (-v16308) + (-f16tof32(asuint(v16317.y) >> 16u))) * f16tof32(asuint(v16317.y)));
                                                            float v16410 = saturate(mad((v16400 * v16400) * (f16tof32(asuint(v16356.y)) + (-v16379)), mad(v16400, -2.0, 3.0), v16379) * sqrt(mad(v16337, v16337, mad(v16334, v16334, v16342 * v16342))));
                                                            p16500 = (((((v16345 * v16345) * p16287) * saturate(mad(v16181, v16322, v16311.x))) * v16370) * mad(v16371 * v16371, mad(v16372, v16370, mad(v16372, v16370, 3.0)), mad(v16370, v16372, v16370))) * mad(-(v16410 * v16410), mad(v16410, -2.0, 3.0), 1.0);
                                                            p16501 = select(v16305 == 0.0, 0.0, v16305 * (1.0 / ((v16305 + v16074) + mad(v16393, v16393, mad(v16392, v16392, v16391 * v16391)))));
                                                            v16502 = v16317.x * p16501;
                                                            v16503 = v16502 * p16500;
                                                            p16808 = v16503;
                                                        }
                                                        float v16809 = t0.Load<float>(v16136);
                                                        float4 v16815 = t3.Load<float4>(((asuint(v16809) & 511u) << 4u) + v16081);
                                                        p16825 = p16808; p16826 = v16815.z * v16815.w; p16827 = v16815.y * v16815.w; p16828 = v16815.x * v16815.w;
                                                    } else {
                                                        p16825 = 0.0; p16826 = 0.0; p16827 = 0.0; p16828 = 0.0;
                                                    }
                                                    bool v16829 = 0.0 < p16825;
                                                    float v16830 = 0.07957747 * p16825;
                                                    p16838 = select(v16829, mad(v16830, p16827, p16114), p16114); p16839 = select(v16829, mad(v16830, p16826, p16115), p16115);
                                                    p16840 = select(v16829, mad(v16830, p16828, p16116), p16116);
                                                } else {
                                                    p16838 = p16114; p16839 = p16115; p16840 = p16116;
                                                }
                                                [branch] if (asuint(p16117) == v16121) { // 16837
                                                    break;
                                                } else {
                                                    uint v16845 = p16113 + 1u;
                                                    [branch] if (v16845 < 4096u) { // 16844
                                                        p16113 = v16845; p16114 = p16838; p16115 = p16839; p16116 = p16840; p16117 = asfloat(v16121 ^ asuint(p16117));
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p16850 = p16838; p16851 = p16839; p16852 = p16840;
                                        }
                                        uint v16854 = p16083 + 1u;
                                        [branch] if (v16854 == 8u) { // 16849
                                            break;
                                        } else {
                                            p16083 = v16854; p16084 = p16850; p16085 = p16851; p16086 = p16852;
                                        }
                                    }
                                    p16860 = p16850; p16861 = p16851; p16862 = p16852;
                                }
                            } else {
                                p16860 = 0.0; p16861 = 0.0; p16862 = 0.0;
                            }
                            float v16865 = min(150.0, select(v638, v15742, max(0.0001, v15742 - v13472)));
                            float v16878 = exp2(((-1.442695) * v15973) * v16865);
                            float v16883 = exp2(((-1.442695) * v15976) * v16865);
                            float v16888 = exp2(((-1.442695) * v15979) * v16865);
                            float v16894 = (select(p15964 == 0.0, 0.0, p15964 * (1.0 / v15973)) * p16862) * saturate(1.0 - v16878);
                            float v16897 = (select(p15963 == 0.0, 0.0, p15963 * (1.0 / v15976)) * p16860) * saturate(1.0 - v16883);
                            float v16898 = (select(p15962 == 0.0, 0.0, p15962 * (1.0 / v15979)) * p16861) * saturate(1.0 - v16888);
                            [branch] if (v13463) { // 16859
                                p16925 = v16878; p16926 = v16883; p16927 = v16888;
                            } else {
                                float v16902 = select(v719 == 0.0, 0.0, v719);
                                float v16905 = mad(-1.3225, mad(-v16902, v16902, 1.0), 1.0);
                                float v16911 = select(0.0 <= v16905, mad(-1.15, v476, mad(1.15, v16902, sqrt(v16905)) * (-1.0)), 0.0);
                                float v16915 = select(or(0.0 < v16911, 0.0 > v16911), 1.0, 0.0);
                                bool v16917 = v16915 == 0.0;
                                p16925 = select(v16917, 0.0, v16915 * v16878); p16926 = select(v16917, 0.0, v16915 * v16883); p16927 = select(v16917, 0.0, v16915 * v16888);
                            }
                            float v16931 = 1.0 - max(0.0001, 1.0 * v719);
                            float v16932 = v16931 * v16931;
                            float v16935 = mad((v16932 * v16932) * v16931, -0.98, 0.98);
                            bool v16938 = v16935 == 0.0;
                            p16956 = p16925; p16957 = p16926; p16958 = p16927; p16960 = select(v638, v16898, select(or(v16938, v16898 == 0.0), 0.0, v16935 * v16898));
                            p16964 = select(v638, v16894, select(or(v16938, v16894 == 0.0), 0.0, v16935 * v16894));
                            p16965 = select(v638, v16897, select(or(v16938, v16897 == 0.0), 0.0, v16935 * v16897));
                        } else {
                            p16956 = 1.0; p16957 = 1.0; p16958 = 1.0; p16960 = 0.0; p16964 = 0.0; p16965 = 0.0;
                        }
                        p17011 = mad(p15721 * p13408, p16958, select(v638, mad(p16958, p15719, p16960), mad(p16960, p15721, p15719)));
                        p17012 = mad(p15720 * p13409, p16956, select(v638, mad(p16956, p15723, p16964), mad(p16964, p15720, p15723)));
                        p17013 = mad(p15722 * p13410, p16957, select(v638, mad(p16957, p15724, p16965), mad(p16965, p15722, p15724)));
                    }
                    [branch] if ((v179.y & 64u) == 0u) { // 16993
                        p17056 = p17011; p17057 = p17012; p17058 = p17013;
                    } else {
                        bool v17033 = or(or(or(0.0 < p576, 0.0 > p576), or(0.0 < p577, 0.0 > p577)), or(0.0 < p578, 0.0 > p578));
                        p17056 = asfloat(select(v17033, asuint(p576), asuint(p17011))); p17057 = asfloat(select(v17033, asuint(p578), asuint(p17012)));
                        p17058 = asfloat(select(v17033, asuint(p577), asuint(p17013)));
                    }
                }
                [branch] if (v605) { // 17038
                    p21704 = p17056; p21705 = p17057; p21706 = p17058;
                } else {
                    float p17213, p17214, p17215, p17596, p17597, p17598, p21139, p21140, p21141, p21690, p21691, p21692;
                    float v17063 = v295 - asfloat(v231.x);
                    float v17064 = v297 - asfloat(v231.y);
                    bool v17065 = 0.0 > v476;
                    uint4 v17066 = b129[145u];
                    uint4 v17069 = b129[62u];
                    float v17074 = t2.Load<float>(1820u + v222);
                    float v17077 = asfloat(v17066.z) + v631;
                    float v17078 = v17077 * v17077;
                    [branch] if (v17065) { // 17062
                        float p17207, p17208, p17209;
                        float v17081 = -v476;
                        float v17083 = max(0.0, v631);
                        float v17086 = select(v17083 == 0.0, 0.0, v17083 * (1.0 / v17081));
                        uint v17088 = v36.x & 12u;
                        float2 v17090 = r129.Load<float2>(1772u + v17088);
                        float2 v17094 = r129.Load<float2>(1760u + v17088);
                        float4 v17100 = t32.SampleLevel(s2, float2(mad(v17094.x, mad(v17086, v458, v17063), v17090.x), mad(v17094.y, mad(v17086, v465, v17064), v17090.y)), 0.0);
                        float2 v17106 = t2.Load<float2>(600u + v222);
                        float v17112 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                        float v17114 = v17064 - v17106.y;
                        float v17115 = v17063 - v17106.x;
                        float v17125 = v17112 * v17100.x;
                        float v17126 = v17112 * v17100.y;
                        float v17127 = v17112 * v17100.z;
                        [branch] if (0.0 < saturate(((sqrt(mad(v17115, v17115, mad(v17114, v17114, v17078))) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z))) { // 17080
                            float v17132 = abs(v458);
                            float v17133 = abs(v465);
                            float v17134 = abs(v476);
                            bool v17137 = and(v17134 >= v17132, v17134 >= v17133);
                            bool v17138 = v17133 >= v17132;
                            bool v17142 = v465 < 0.0;
                            float v17143 = -v465;
                            float v17148 = 1.0 / abs(select(v17137, v476, select(v17138, v465, v458)) * 2.0);
                            bool v17150 = v458 < 0.0;
                            float v17165 = mad((select(v17137, -v458, select(v17138, v458, select(v17150, v476, v17081))) * v17148) + 1.5, 2.0, -3.0);
                            float v17166 = mad((select(v17137, v17143, select(v17138, select(v17142, v17081, v476), v17143)) * v17148) + 1.5, 2.0, -3.0);
                            float v17167 = -v17165;
                            float v17168 = -v17166;
                            uint v17169 = (uint)select(v17137, 5.0, select(v17138, select(v17142, 3.0, 2.0), select(v17150, 1.0, 0.0)));
                            bool v17170 = v17169 == 1u;
                            bool v17172 = v17169 == 2u;
                            bool v17173 = v17169 == 3u;
                            bool v17175 = v17169 == 4u;
                            bool v17178 = v17169 == 5u;
                            float v17179 = select(v17178, v17167, select(or(v17175, or(v17173, v17172)), v17165, select(v17170, -1.0, 1.0)));
                            float v17183 = select(or(v17178, v17175), v17168, select(v17173, -1.0, select(v17172, 1.0, v17168)));
                            float v17188 = select(v17178, -1.0, select(v17175, 1.0, select(v17173, v17168, select(v17172, v17166, select(v17170, v17165, v17167)))));
                            float4 v17189 = t26.SampleLevel(s2, float3(v17179, v17183, v17188), 0.0);
                            float4 v17194 = t27.SampleLevel(s2, float3(v17179, v17183, v17188), 0.0);
                            p17207 = mad(v17194.x, v17125, v17112 * v17189.x); p17208 = mad(v17194.y, v17126, v17112 * v17189.y); p17209 = mad(v17194.z, v17127, v17112 * v17189.z);
                        } else {
                            p17207 = v17125; p17208 = v17126; p17209 = v17127;
                        }
                        p17213 = p17207; p17214 = p17208; p17215 = p17209;
                    }
                    [branch] if (v17065) { // 17212
                        p17596 = p17213; p17597 = p17214; p17598 = p17215;
                    } else {
                        float p17476, p17477, p17478, p17567, p17568, p17569;
                        float2 v17223 = t2.Load<float2>(600u + v222);
                        float v17226 = v17064 - v17223.y;
                        float v17227 = v17063 - v17223.x;
                        float v17234 = sqrt(mad(v298, v298, mad(v295, v295, v297 * v297)));
                        float v17242 = select(0.0 >= saturate(((sqrt(mad(v17227, v17227, mad(v17226, v17226, v17078))) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z)), saturate(0.02 * ((-100.0) + v17234)), 0.0);
                        [branch] if (0.0 < v17242) { // 17218
                            float p17466, p17467, p17468;
                            uint4 v17246 = b129[173u];
                            uint4 v17248 = b129[174u];
                            float v17250 = (float)v17246.w;
                            float v17252 = 1.0 / v17250;
                            float v17256 = asfloat(v17248.x) * mad(v17252, 0.5, 1.0);
                            [branch] if (or(abs(v297) > v17256, abs(v295) > v17256)) { // 17245
                                p17466 = 0.0; p17467 = 0.0; p17468 = 0.0;
                            } else {
                                float p17296;
                                [branch] if ((((asuint(v17250) >> 23u) & 255u) - 1u) <= 250u) { // 17262
                                    uint v17269 = (asuint(v17250) & 0x7fffffu) | 0x800000u;
                                    uint v17283 = asuint(v17252) - ((uint)(int)round(((float)(int)(v17269 * ((asuint(v17252) & 0x7fffffu) | 0x800000u))) * ((asfloat(asuint(v17252) & 0x7fffffffu) * asfloat(asuint(v17250) & 0x7f800000u)) * (1.1920929e-07f))));
                                    uint v17287 = (v17269 * ((v17283 & 0x7fffffu) | 0x800000u)) << 1u;
                                    p17296 = asfloat((v17283 - select((int)v17287 > (int)v17269, 1u, 0u)) + select((int)v17287 < (int)(0u - v17269), 1u, 0u));
                                } else {
                                    p17296 = v17252;
                                }
                                float v17301 = 0.5 * v448;
                                float v17302 = 1.0 / asfloat(v17248.x);
                                float v17308 = 1.0 / ((abs(v458) + v476) + abs(v465));
                                uint v17309 = (uint)((4.2949668e+09f) * p17296);
                                float v17312 = mad(v17250, mad(v17063, v17302, 1.0), -0.5);
                                float v17313 = mad(v17250, mad(v17064, v17302, 1.0), -0.5);
                                uint v17316 = (uint)(int)v17312;
                                uint v17317 = (uint)(int)v17313;
                                float v17323 = frac(v17312);
                                float v17325 = select(v17323 >= 1.0, 0.99999994, v17323);
                                uint v17327 = 1u + v17316;
                                uint64_t v17329 = (uint64_t)(v17309 + ((uint)((((uint64_t)v17309) * ((uint64_t)((0u - v17246.w) * v17309))) >> 32)));
                                uint v17337 = 1u + v17317;
                                uint4 v17338 = b129[177u];
                                float v17350 = frac(v17313);
                                float v17352 = select(v17350 >= 1.0, 0.99999994, v17350);
                                uint v17355 = v17317 - (((uint)((((uint64_t)v17317) * v17329) >> 32)) * v17246.w);
                                uint v17356 = v17316 - (((uint)((((uint64_t)v17316) * v17329) >> 32)) * v17246.w);
                                uint v17359 = v17327 - (((uint)((((uint64_t)v17327) * v17329) >> 32)) * v17246.w);
                                uint v17365 = v17337 - (((uint)((((uint64_t)v17337) * v17329) >> 32)) * v17246.w);
                                uint v17366 = select(v17246.w <= v17355, v17355 - v17246.w, v17355);
                                uint v17368 = select(v17246.w <= v17356, v17356 - v17246.w, v17356);
                                float v17370 = (float)v17338.x;
                                uint v17374 = select(v17246.w <= v17359, v17359 - v17246.w, v17359);
                                uint v17382 = select(v17246.w <= v17365, v17365 - v17246.w, v17365);
                                float v17383 = mad(v17301 * (v455 - v463), v17308, 0.5) * v17370;
                                float v17385 = (-0.5) + v17370;
                                float v17386 = mad(v17301 * (v463 + v455), v17308, 0.5) * v17370;
                                float v17389 = 1.0 / ((float)(v17338.x * v17246.w));
                                float v17393 = max(min(v17383, 0.5), min(max(v17383, 0.5), v17385));
                                float v17397 = max(min(v17386, 0.5), min(max(v17386, 0.5), v17385));
                                float v17403 = mad(v17370, (float)(int)select(v17246.w <= v17366, v17366 - v17246.w, v17366), v17393);
                                float v17405 = mad(v17370, (float)(int)select(v17246.w <= v17368, v17368 - v17246.w, v17368), v17397);
                                float v17409 = select(v17403 == 0.0, 0.0, v17403 * v17389);
                                float v17410 = mad(v17370, (float)(int)select(v17246.w <= v17374, v17374 - v17246.w, v17374), v17397);
                                float v17413 = select(v17405 == 0.0, 0.0, v17405 * v17389);
                                float v17418 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                float v17422 = select(v17410 == 0.0, 0.0, v17410 * v17389);
                                float v17423 = mad(v17370, (float)(int)select(v17246.w <= v17382, v17382 - v17246.w, v17382), v17393);
                                float4 v17424 = t19.SampleLevel(s2, float2(v17413, v17409), 0.0);
                                float4 v17428 = t19.SampleLevel(s2, float2(v17422, v17409), 0.0);
                                float v17432 = 1.0 - v17325;
                                float v17435 = select(v17423 == 0.0, 0.0, v17423 * v17389);
                                float4 v17436 = t19.SampleLevel(s2, float2(v17413, v17435), 0.0);
                                float4 v17440 = t19.SampleLevel(s2, float2(v17422, v17435), 0.0);
                                float v17444 = 1.0 - v17352;
                                float v17445 = v17444 * v17432;
                                float v17446 = v17444 * v17325;
                                float v17450 = v17432 * v17352;
                                float v17454 = v17352 * v17325;
                                p17466 = v17418 * mad(v17440.z, v17454, mad(v17436.z, v17450, mad(v17428.z, v17446, v17424.z * v17445)));
                                p17467 = v17418 * mad(v17440.x, v17454, mad(v17436.x, v17450, mad(v17428.x, v17446, v17424.x * v17445)));
                                p17468 = v17418 * mad(v17440.y, v17454, mad(v17436.y, v17450, mad(v17428.y, v17446, v17424.y * v17445)));
                            }
                            p17476 = p17466 * v17242; p17477 = p17468 * v17242; p17478 = p17467 * v17242;
                        } else {
                            p17476 = 0.0; p17477 = 0.0; p17478 = 0.0;
                        }
                        float v17487 = select(and(0.0 == p17476, and(0.0 == p17477, 0.0 == p17478)), 0.0, v17242);
                        [branch] if (1.0 > v17487) { // 17475
                            float v17491 = abs(v458);
                            float v17492 = abs(v465);
                            float v17493 = abs(v476);
                            bool v17496 = and(v17493 >= v17491, v17493 >= v17492);
                            bool v17497 = v17492 >= v17491;
                            bool v17501 = v465 < 0.0;
                            float v17502 = -v465;
                            float v17503 = -v476;
                            bool v17508 = v458 < 0.0;
                            float v17520 = 1.0 / abs(select(v17496, v476, select(v17497, v465, v458)) * 2.0);
                            float v17528 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                            float v17530 = mad((select(v17496, v458, select(v17497, v458, select(v17508, v476, v17503))) * v17520) + 1.5, 2.0, -3.0);
                            float v17531 = mad((select(v17496, v17502, select(v17497, select(v17501, v17503, v476), v17502)) * v17520) + 1.5, 2.0, -3.0);
                            float v17532 = -v17530;
                            float v17533 = -v17531;
                            uint v17534 = (uint)select(v17496, 4.0, select(v17497, select(v17501, 3.0, 2.0), select(v17508, 1.0, 0.0)));
                            bool v17535 = v17534 == 1u;
                            bool v17537 = v17534 == 2u;
                            bool v17538 = v17534 == 3u;
                            bool v17540 = v17534 == 4u;
                            bool v17543 = v17534 == 5u;
                            float4 v17554 = t33.SampleLevel(s2, float3(select(v17543, v17532, select(or(v17540, or(v17538, v17537)), v17530, select(v17535, -1.0, 1.0))), select(or(v17543, v17540), v17533, select(v17538, -1.0, select(v17537, 1.0, v17533))), select(v17543, -1.0, select(v17540, 1.0, select(v17538, v17533, select(v17537, v17531, select(v17535, v17530, v17532)))))), 0.0);
                            float v17558 = 1.0 - v17487;
                            p17567 = mad(v17528, v17554.z * v17558, p17476); p17568 = mad(v17528, v17554.y * v17558, p17477); p17569 = mad(v17528, v17554.x * v17558, p17478);
                        } else {
                            p17567 = p17476; p17568 = p17477; p17569 = p17478;
                        }
                        float3 v17572 = t2.Load<float3>(1824u + v222);
                        uint v17577 = 0x7fffffffu & asuint(1.0 / v17572.x);
                        float v17585 = mad(saturate(select(v17234 == 0.0, 0.0, asfloat(select(v17577 == 0x7f800000u, v17577, asuint(1.0 / v17572.x))) * v17234)), 1.0 - v17074, v17074);
                        p17596 = v17572.z * (v17585 * p17569); p17597 = v17572.z * (v17585 * p17568); p17598 = v17572.z * (v17585 * p17567);
                    }
                    [branch] if ((p694 & 0x400020u) == 0u) { // 17595
                        p21139 = p17596; p21140 = p17597; p21141 = p17598;
                    } else {
                        float p19673, p19674, p19675, p19676, p19677, p19678, p20999, p21000, p21002, p21003, p21004, p21005, p21126, p21127, p21128, p21129;
                        float p21130, p21131;
                        bool v17609 = 0.0 < v476;
                        float v17612 = asfloat(v17066.w) + asfloat(v17066.w);
                        float v17614 = (asfloat(v231.z) + p626) - v298;
                        float v17621 = max(0.0001, select(v17614 == 0.0, 0.0, v17614 * select(or(v17609, v17065), 1.0 / v476, 0.0)));
                        [branch] if ((p694 & 32u) == 0u) { // 17605
                            p19673 = 1.0; p19674 = 0.0; p19675 = 1.0; p19676 = 1.0; p19677 = 0.0; p19678 = 0.0;
                        } else {
                            float p19650, p19651, p19652, p19653, p19654, p19655;
                            uint4 v17627 = b129[183u];
                            float v17640 = saturate(mad(sqrt(mad(v298, v298, mad(v295, v295, v297 * v297))), asfloat(v17627.z), asfloat(v17627.w))) * saturate(mad(v17612, asfloat(v17627.x), asfloat(v17627.y)));
                            [branch] if (or(0.0 == v17640, and(v17065, v638))) { // 17622
                                p19650 = 1.0; p19651 = 0.0; p19652 = 1.0; p19653 = 1.0; p19654 = 0.0; p19655 = 0.0;
                            } else {
                                bool v17645 = select(v17065, false, v638);
                                float v17655 = select(v638, v17612, select(v17065, v17621, v17612));
                                float v17659 = asfloat(v17069.x) + asfloat(v17066.z);
                                float v17661 = mad(v476, v476, mad(v458, v458, v465 * v465));
                                float v17662 = 4.0 * v17661;
                                bool v17663 = 0.0 == v17661;
                                float2 v17665 = t2.Load<float2>(600u + v222);
                                float v17668 = v17064 - v17665.y;
                                float v17669 = v17063 - v17665.x;
                                float v17672 = mad(v17669, v17669, mad(v17668, v17668, v17078));
                                float v17678 = mad(v17077, v476, mad(v17669, v458, v17668 * v465)) * 2.0;
                                float v17682 = mad(v17678, v17678, -(v17662 * mad(-v17659, v17659, v17672)));
                                bool v17688 = or(0.0 > v17682, v17663);
                                float v17689 = sqrt(v17682);
                                float v17691 = 1.0 / (v17661 + v17661);
                                float v17693 = (-v17678) - v17689;
                                float v17694 = v17689 - v17678;
                                float v17698 = select(v17688, -1.0, select(v17693 == 0.0, 0.0, v17693 * v17691));
                                float v17702 = select(v17688, -1.0, select(v17694 == 0.0, 0.0, v17694 * v17691));
                                bool v17703 = 0.0 < saturate(((sqrt(v17672) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z));
                                float v17704 = min(v17698, v17702);
                                float v17710 = min(select(v17703, v17655, max(v17698, v17702)), v17655);
                                float v17711 = select(v17703, min(select(0.0 > v17704, v17612, v17704), v17655), 0.0);
                                [branch] if (v17711 < v17710) { // 17644
                                    float p17811, p18014, p18015, p18016, p18017, p18018, p18019, p18020, p18021, p18125, p18478, p18479, p18480, p18481, p18482, p18483;
                                    float p18484, p18485, p18486, p18487, p18488, p18489, p18490, p18745, p18746, p18747, p19631, p19632, p19633, p19634, p19635, p19636;
                                    uint p17812;
                                    float v17715 = select(v17645, mad(v17621, v465, v297), v297) - asfloat(v231.y);
                                    float v17716 = select(v17645, mad(v17621, v458, v295), v295) - asfloat(v231.x);
                                    float v17717 = select(v638, mad(v17621, v476, v298), v298) - asfloat(v231.z);
                                    float v17719 = asfloat(v17069.y) + asfloat(v17066.z);
                                    float v17720 = v17715 - v17665.y;
                                    float v17721 = v17716 - v17665.x;
                                    float v17722 = asfloat(v17066.z) + v17717;
                                    float v17729 = mad(v17722, v476, mad(v17721, v458, v17720 * v465)) * 2.0;
                                    float v17734 = mad(v17729, v17729, -(v17662 * mad(-v17719, v17719, mad(v17722, v17722, mad(v17721, v17721, v17720 * v17720)))));
                                    bool v17736 = or(0.0 > v17734, v17663);
                                    float v17737 = sqrt(v17734);
                                    float v17739 = (-v17729) - v17737;
                                    float v17740 = v17737 - v17729;
                                    float v17744 = select(v17736, -1.0, select(v17739 == 0.0, 0.0, v17739 * v17691));
                                    float v17748 = select(v17736, -1.0, select(v17740 == 0.0, 0.0, v17740 * v17691));
                                    uint4 v17749 = b131[2u];
                                    float v17756 = mad(0.001, v17715, -asfloat(v17749.z));
                                    float v17762 = mad(0.001, v17716, -asfloat(v17749.y));
                                    float v17765 = asfloat(v17749.x) + mad(0.001, v17717, -asfloat(v17749.w));
                                    float v17771 = mad(v17765, v476, mad(v17762, v458, v17756 * v465)) * 2.0;
                                    float v17776 = mad(v17771, v17771, -(v17662 * mad(-asfloat(v17749.x), asfloat(v17749.x), mad(v17765, v17765, mad(v17762, v17762, v17756 * v17756)))));
                                    bool v17778 = or(0.0 > v17776, v17663);
                                    float v17779 = sqrt(v17776);
                                    float v17781 = (-v17771) - v17779;
                                    float v17782 = v17779 - v17771;
                                    float v17790 = select(v17778, -1.0, select(v17782 == 0.0, 0.0, v17782 * v17691));
                                    float v17791 = 1000.0 * select(v17778, -1.0, select(v17781 == 0.0, 0.0, v17781 * v17691));
                                    float v17793 = 1000.0 * v17790;
                                    bool v17796 = and(0.0 < v17793, 0.0 < v17791);
                                    [branch] if (v17796) { // 17714
                                        float v17802 = r132.Load<float>(56u + ((v36.x >> 6u) & 12u));
                                        bool v17804 = v17802 < v17710;
                                        p17811 = select(v17804, min(min(v17710, v17791), v17793), v17790); p17812 = select(v17804, 0u, 1u);
                                    } else {
                                        p17811 = v17790;
                                    }
                                    bool v17814 = 0u != select(v17796, p17812, 1u);
                                    float v17823 = rsqrt(max(v17661, 1.1754944e-38f));
                                    uint4 v17825 = b129[73u];
                                    uint4 v17829 = b129[128u];
                                    uint4 v17831 = b131[11u];
                                    uint4 v17835 = b131[12u];
                                    uint4 v17837 = b131[14u];
                                    float v17842 = min(asfloat(v17829.z), select(v17814, select(select(0.0 < v17744, v17814, 0.0 < v17748), min(v17710, max(v17744, v17748)), 0.0), p17811));
                                    float v17843 = v17842 - v17711;
                                    float v17851 = min(max(1e-06f, v17843 * (1.0 / max(1.0, round(0.005 * v17843)))), max(0.01, v17843));
                                    float v17853 = min(mad(0.5, v17851, v17711), v17842);
                                    float v17854 = mad(v17853, v465, v17715);
                                    float v17855 = mad(v17853, v458, v17716);
                                    float v17856 = mad(v17853, v476, v17717);
                                    float v17857 = v17854 - v17665.y;
                                    float v17858 = v17855 - v17665.x;
                                    float v17859 = asfloat(v17066.z) + v17856;
                                    float v17867 = saturate(asfloat(v17837.x) * v17711);
                                    float v17874 = sqrt(mad(v17859, v17859, mad(v17858, v17858, v17857 * v17857)));
                                    float v17878 = asfloat(v17831.w) * (asfloat(v17831.z) - v17867);
                                    float v17880 = min(max(mad(asfloat(v17825.z), v17823 * v476, mad(asfloat(v17825.x), v17823 * v458, asfloat(v17825.y) * (v17823 * v465))), -1.0), 1.0);
                                    float v17881 = v17874 - asfloat(v17066.z);
                                    float v17884 = asfloat(v17831.z) * v17867;
                                    float v17892 = 1.0 - asfloat(v17831.z);
                                    float v17906 = exp2(log2(saturate(0.00025 * v17881)) * 0.5);
                                    float v17908 = asfloat(v17831.y) + (-1.0);
                                    uint v17910 = v36.x & 12u;
                                    float v17912 = r129.Load<float>(1756u + v17910);
                                    float4 v17914 = t16.SampleLevel(s2, float2(v17906, 0.375), 0.0);
                                    float4 v17918 = t16.SampleLevel(s2, float2(v17906, 0.125), 0.0);
                                    float4 v17922 = t16.SampleLevel(s2, float2(v17906, 0.625), 0.0);
                                    uint4 v17926 = b129[72u];
                                    float v17932 = asfloat(v17835.y) - asfloat(v17835.x);
                                    float v17934 = mad(v17932, saturate(mad(v17874, asfloat(v17837.y), asfloat(v17837.z))), asfloat(v17835.x)) * mad(v17908, saturate(select(asfloat(v17831.z) > v17867, select(v17884 == 0.0, 0.0, v17884 * (1.0 / (v17878 + v17867))), mad(((-1.0) + v17867) * v17892, 1.0 / ((1.000001 - v17867) - v17878), 1.0))), 1.0);
                                    float v17935 = v17914.z * v17934;
                                    float v17936 = v17914.y * v17934;
                                    float v17937 = v17914.x * v17934;
                                    float v17940 = max(max(v17937, v17936), v17935);
                                    float v17941 = v17922.z * v17934;
                                    float v17942 = v17922.y * v17934;
                                    float v17943 = v17922.x * v17934;
                                    [branch] if (v17912 > v17856) { // 17810
                                        uint4 v17951 = b129[33u];
                                        uint4 v17954 = b129[34u];
                                        uint4 v17965 = b129[167u];
                                        uint4 v17967 = b129[179u];
                                        float4 v17969 = t22.SampleLevel(s0, float2(mad(asfloat(v17951.x), v17855, asfloat(v17954.x)), mad(-asfloat(v17951.y), v17854, 1.0 - asfloat(v17954.y))), 0.0);
                                        float v17976 = v17969.x - v17856;
                                        float v17983 = saturate(select(v17976 == 0.0, 0.0, v17976 * (1.0 / ((1e-07f) + asfloat(v17965.w))))) * v17969.z;
                                        float v17985 = select(v17856 < (v17969.y - asfloat(v17967.x)), 0.0, 1.0);
                                        [branch] if (0.0 < v17983) { // 17950
                                            uint4 v17989 = b129[51u];
                                            uint4 v17993 = b129[57u];
                                            float v17998 = asfloat(v17989.x) * v17983;
                                            float v18000 = asfloat(v17989.y) * v17983;
                                            float v18002 = asfloat(v17989.z) * v17983;
                                            p18014 = mad(asfloat(v17993.x), v17983, v17943); p18015 = mad(asfloat(v17993.z), v17983, v17941); p18016 = mad(asfloat(v17993.y), v17983, v17942); p18017 = v17998;
                                            p18018 = v18000; p18019 = v17985; p18020 = v18002; p18021 = max(max(v17998, v18000), v18002);
                                        } else {
                                            p18014 = v17943; p18015 = v17941; p18016 = v17942; p18017 = 0.0; p18018 = 0.0; p18019 = v17985; p18020 = 0.0; p18021 = 0.0;
                                        }
                                    } else {
                                        p18014 = v17943; p18015 = v17941; p18016 = v17942; p18017 = 0.0; p18018 = 0.0; p18019 = 1.0; p18020 = 0.0; p18021 = 0.0;
                                    }
                                    float v18022 = 1.0 / asfloat(v17069.x);
                                    float v18023 = -v17881;
                                    float v18028 = saturate(select(v18023 == 0.0, 0.0, v18023 * v18022) + 1.0);
                                    uint4 v18029 = b129[50u];
                                    uint4 v18033 = b129[132u];
                                    uint4 v18036 = b129[63u];
                                    uint4 v18038 = b129[66u];
                                    uint4 v18042 = b129[67u];
                                    uint4 v18046 = b129[56u];
                                    float v18063 = saturate(((-(v17881 - asfloat(v18042.x))) * asfloat(v18042.y)) + 1.0);
                                    float4 v18064 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v18033.z), v18028, v17855), asfloat(v18036.x), 0.5), mad(mad(asfloat(v18033.w), v18028, v17854), asfloat(v18036.x), 0.5)), 0.0);
                                    float v18072 = saturate(((-(v17881 - asfloat(v18038.x))) * asfloat(v18038.y)) + 1.0);
                                    float v18080 = mad(asfloat(v18042.z), (v18063 * v18063) * v18063, asfloat(v18038.z) * ((v18072 * v18072) * v18072));
                                    [branch] if (or(0.0 < v18064.x, 0.0 > v18064.x)) { // 18013
                                        uint4 v18107 = b129[131u];
                                        uint4 v18109 = b129[169u];
                                        float v18113 = saturate((v17881 - asfloat(v17069.x)) * asfloat(v17069.z)) - ((-0.05) + asfloat(v18107.w));
                                        p18125 = asfloat(v18109.w) * (saturate(select((-v18113) == 0.0, 0.0, (-20.0) * v18113) + 1.0) * v18064.x);
                                    } else {
                                        p18125 = 0.0;
                                    }
                                    float v18126 = asfloat(v231.x) + v17855;
                                    float v18127 = asfloat(v231.y) + v17854;
                                    float v18128 = asfloat(v231.z) + v17856;
                                    uint4 v18129 = b128[1442u];
                                    uint4 v18132 = b129[52u];
                                    uint4 v18136 = b129[58u];
                                    float v18149 = mad(asfloat(v18136.z), p18125, mad(asfloat(v18046.z), v18080, p18015));
                                    float v18150 = 1.0 / (asfloat(v18129.y) * 0.5);
                                    float v18152 = mad(asfloat(v18136.y), p18125, mad(asfloat(v18046.y), v18080, p18016));
                                    float v18154 = mad(asfloat(v18136.x), p18125, mad(asfloat(v18046.x), v18080, p18014));
                                    float v18157 = mad(asfloat(v18132.z), p18125, mad(asfloat(v18029.z), v18080, p18020));
                                    float v18158 = mad(asfloat(v18132.y), p18125, mad(asfloat(v18029.y), v18080, p18018));
                                    float v18159 = mad(asfloat(v18132.x), p18125, mad(asfloat(v18029.x), v18080, p18017));
                                    float v18160 = (max(max(asfloat(v18029.x) * v18080, asfloat(v18029.y) * v18080), asfloat(v18029.z) * v18080) + p18021) + max(max(asfloat(v18132.x) * p18125, asfloat(v18132.y) * p18125), asfloat(v18132.z) * p18125);
                                    float v18170 = v18160 + v17940;
                                    float v18172 = mad(asfloat(v17926.y), v18160, asfloat(v17926.x) * v17940);
                                    float v18174 = saturate(mad(select(v18127 == 0.0, 0.0, v18127 * v18150), 0.5, 0.5));
                                    float v18176 = saturate(mad(select(v18126 == 0.0, 0.0, v18126 * v18150), 0.5, 0.5));
                                    float v18178 = saturate(mad(select(v18128 == 0.0, 0.0, v18128 * v18150), 0.5, 0.5));
                                    [branch] if (and(0.0 < v18178, and(0.0 < v18176, 0.0 < v18174))) { // 18124
                                        [branch] if (and(1.0 > v18178, and(1.0 > v18174, 1.0 > v18176))) { // 18185
                                            uint p18212;
                                            float p18213, p18214, p18215, p18216, p18217, p18218, p18219, p18220, p18221, p18222, p18223, p18224, p18225, p18459, p18460, p18461;
                                            float p18462, p18463, p18464, p18465, p18466, p18467, p18468, p18469, p18470, p18471;
                                            float v18197 = asfloat(v18129.x) + (-1.0);
                                            uint v18208 = (uint)min(v18197, (float)((uint)(asfloat(v18129.x) * v18176)));
                                            uint v18209 = (uint)min(v18197, (float)((uint)(asfloat(v18129.x) * v18174)));
                                            uint v18210 = (uint)(min(v18197, (float)((uint)(asfloat(v18129.x) * v18178))) * 2.0);
                                            p18212 = 0u; p18213 = v18154; p18214 = v18149; p18215 = v18152; p18216 = v17935; p18217 = v17936; p18218 = v17937; p18219 = v18159; p18220 = v18158; p18221 = v18157;
                                            p18222 = v18172; p18223 = v18170; p18224 = 0.0; p18225 = v18170;
                                            [loop] while (true) { // 18211
                                                uint4 v18227 = t9.Load(uint4(v18208, v18209, p18212 + v18210, 0u));
                                                [branch] if (v18227.x == 0u) { // 18211
                                                    p18459 = p18213; p18460 = p18214; p18461 = p18215; p18462 = p18216; p18463 = p18217; p18464 = p18218; p18465 = p18219; p18466 = p18220; p18467 = p18221; p18468 = p18222;
                                                    p18469 = p18223; p18470 = p18224; p18471 = p18225;
                                                } else {
                                                    float v18443, v18444, v18445, v18447, v18448, v18449, v18452, p18235, p18236, p18237, p18238, p18239, p18240, p18241, p18242, p18243;
                                                    float p18244, p18245, p18246, p18247, p18382, p18383, p18384, p18429, p18430, p18431, p18432, p18433, p18434, p18435, p18436, p18437;
                                                    float p18438, p18439, p18440;
                                                    uint p18234, p18248;
                                                    uint v18232 = p18212 << 5u;
                                                    p18234 = 0u; p18235 = p18213; p18236 = p18214; p18237 = p18215; p18238 = p18216; p18239 = p18217; p18240 = p18218; p18241 = p18219; p18242 = p18220; p18243 = p18221;
                                                    p18244 = p18222; p18245 = p18223; p18246 = p18224; p18247 = p18225; p18248 = v18227.x;
                                                    [loop] while (true) { // 18233
                                                        uint v18249 = firstbitlow(p18248);
                                                        uint v18250 = v18249 + v18232;
                                                        uint v18252 = v18250 * 9u;
                                                        float4 v18255 = t7[min((v18250 << 1u) | 1u, 0x7ffffffu)];
                                                        uint v18259 = v18252 + 1443u;
                                                        uint v18260 = v18259 << 4u;
                                                        uint v18261 = v18252 + 1448u;
                                                        uint4 v18263 = b128[v18259 & 0xfffffffu];
                                                        uint4 v18267 = b128[(v18260 + 4u) >> 4u];
                                                        uint4 v18272 = b128[(v18260 + 16u) >> 4u];
                                                        uint v18274 = v18261 << 4u;
                                                        uint4 v18276 = b128[v18261 & 0xfffffffu];
                                                        uint4 v18280 = b128[(v18274 + 4u) >> 4u];
                                                        uint4 v18285 = b128[(v18274 + 16u) >> 4u];
                                                        uint4 v18291 = b128[(v18274 + 32u) >> 4u];
                                                        uint4 v18297 = b128[(v18274 + 48u) >> 4u];
                                                        float v18303 = v18126 - asfloat(v18263.x);
                                                        float v18305 = v18127 - asfloat(v18267.y);
                                                        float v18307 = v18128 - asfloat(v18267.z);
                                                        float v18329 = mad(asfloat(v18291.z), v18307, mad(asfloat(v18285.z), v18305, asfloat(v18280.z) * v18303));
                                                        float v18331 = mad(asfloat(v18291.y), v18307, mad(asfloat(v18285.y), v18305, asfloat(v18280.y) * v18303));
                                                        float v18333 = mad(asfloat(v18291.x), v18307, mad(asfloat(v18285.x), v18305, asfloat(v18276.x) * v18303));
                                                        uint v18334 = 1u << (v18249 & 31u);
                                                        float v18339 = mad(-asfloat(v18297.z), v18331, mad(asfloat(v18297.y), v18329, 1.0));
                                                        float v18347 = sqrt(mad(4.0 * v18331, asfloat(select(or(asfloat(v18297.z) < 0.0, asfloat(v18297.z) > 0.0), v18297.z, 0x38d1b717u)), v18339 * v18339)) - v18339;
                                                        float v18350 = select(v18347 == 0.0, 0.0, v18347 * (1.0 / (asfloat(select(or(asfloat(v18297.z) < 0.0, asfloat(v18297.z) > 0.0), v18297.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v18297.z) < 0.0, asfloat(v18297.z) > 0.0), v18297.z, 0x38d1b717u)))));
                                                        float v18357 = select(v18329 == 0.0, 0.0, v18329 * (1.0 / mad(v18350, asfloat(v18297.z), 1.0)));
                                                        float v18363 = select(v18333 == 0.0, 0.0, v18333 * (1.0 / mad(asfloat(v18297.x), v18357, mad(v18350, asfloat(v18297.w), 1.0))));
                                                        [branch] if (((v18272.w >> 2u) & 1u) != 1u) { // 18233
                                                            float v18380 = select(1.0 > sqrt(mad(v18363, v18363, mad(v18357, v18357, v18350 * v18350))), 1.0, 0.0);
                                                            p18382 = v18380; p18383 = v18380; p18384 = v18380;
                                                        } else {
                                                            p18382 = select(abs(v18357) < 1.0, 1.0, 0.0); p18383 = select(abs(v18350) < 1.0, 1.0, 0.0); p18384 = select(abs(v18363) < 1.0, 1.0, 0.0);
                                                        }
                                                        uint4 v18392 = b128[(((v18252 + 1447u) << 4u) | 12u) >> 4u];
                                                        float v18399 = (((0.003921569 * p18384) * p18383) * p18382) * ((float)(v18392.w & 255u));
                                                        float v18400 = v18399 * v18255.y;
                                                        float v18402 = v18399 * v18255.x;
                                                        float v18403 = v18399 * v18255.z;
                                                        [branch] if ((v18272.w & 3u) == 0u) { // 18381
                                                            p18429 = p18238; p18430 = p18239; p18431 = p18240; p18432 = p18241; p18433 = p18242; p18434 = p18243; p18435 = v18402; p18436 = v18403; p18437 = v18400; p18438 = 0.0;
                                                            p18439 = 0.0; p18440 = 0.0;
                                                        } else {
                                                            float v18407 = 1.0 - v18399;
                                                            float v18417 = -v18399;
                                                            p18429 = v18407 * p18238; p18430 = v18407 * p18239; p18431 = v18407 * p18240; p18432 = mad(v18417, p18241, p18241); p18433 = mad(v18417, p18242, p18242);
                                                            p18434 = mad(v18417, p18243, p18243); p18435 = (v18402 - p18235) * v18399; p18436 = (v18403 - p18236) * v18399; p18437 = (v18400 - p18237) * v18399;
                                                            p18438 = (0.0 - p18247) * v18399; p18439 = (0.0 - p18244) * v18399; p18440 = (0.0 - p18245) * v18399;
                                                        }
                                                        v18443 = p18247 + p18438;
                                                        v18444 = p18244 + p18439;
                                                        v18445 = p18236 + p18436;
                                                        v18447 = p18237 + p18437;
                                                        v18448 = p18235 + p18435;
                                                        v18449 = p18440 + p18245;
                                                        v18452 = mad(mad(0.032258064 * ((-1.0) + p18246), (float)((v18272.w >> 8u) & 31u), 1.0 - p18246), v18399, p18246);
                                                        [branch] if (p18248 == v18334) { // 18428
                                                            break;
                                                        } else {
                                                            uint v18454 = p18234 + 1u;
                                                            [branch] if (v18454 < 4096u) { // 18453
                                                                p18234 = v18454; p18235 = v18448; p18236 = v18445; p18237 = v18447; p18238 = p18429; p18239 = p18430; p18240 = p18431; p18241 = p18432; p18242 = p18433; p18243 = p18434;
                                                                p18244 = v18444; p18245 = v18449; p18246 = v18452; p18247 = v18443; p18248 = v18334 ^ p18248;
                                                            } else {
                                                                return;
                                                            }
                                                        }
                                                    }
                                                    p18459 = v18448; p18460 = v18445; p18461 = v18447; p18462 = p18429; p18463 = p18430; p18464 = p18431; p18465 = p18432; p18466 = p18433; p18467 = p18434; p18468 = v18444;
                                                    p18469 = v18449; p18470 = v18452; p18471 = v18443;
                                                }
                                                uint v18472 = p18212 + 1u;
                                                [branch] if (v18472 == 2u) { // 18458
                                                    break;
                                                } else {
                                                    p18212 = v18472; p18213 = p18459; p18214 = p18460; p18215 = p18461; p18216 = p18462; p18217 = p18463; p18218 = p18464; p18219 = p18465; p18220 = p18466; p18221 = p18467;
                                                    p18222 = p18468; p18223 = p18469; p18224 = p18470; p18225 = p18471;
                                                }
                                            }
                                            p18478 = p18459; p18479 = p18460; p18480 = p18461; p18481 = p18462; p18482 = p18463; p18483 = p18464; p18484 = p18465; p18485 = p18466; p18486 = p18467; p18487 = p18468;
                                            p18488 = p18469; p18489 = p18470; p18490 = p18471;
                                        } else {
                                            p18478 = v18154; p18479 = v18149; p18480 = v18152; p18481 = v17935; p18482 = v17936; p18483 = v17937; p18484 = v18159; p18485 = v18158; p18486 = v18157; p18487 = v18172;
                                            p18488 = v18170; p18489 = 0.0; p18490 = v18170;
                                        }
                                    } else {
                                        p18478 = v18154; p18479 = v18149; p18480 = v18152; p18481 = v17935; p18482 = v17936; p18483 = v17937; p18484 = v18159; p18485 = v18158; p18486 = v18157; p18487 = v18172;
                                        p18488 = v18170; p18489 = 0.0; p18490 = v18170;
                                    }
                                    bool v18491 = 0.0 < p18488;
                                    float v18492 = 1.0 / p18488;
                                    float v18498 = select(p18490 == 0.0, 0.0, v18492 * p18490);
                                    [branch] if (0.0 == p18489) { // 18477
                                        float p18570, p18571, p18572, p18573;
                                        uint4 v18503 = b130[33u];
                                        uint4 v18508 = b130[34u];
                                        uint4 v18513 = b130[35u];
                                        float v18537 = asfloat(v18503.w) + mad(asfloat(v18503.z), v18128, mad(asfloat(v18503.y), v18127, asfloat(v18503.x) * v18126));
                                        float v18539 = asfloat(v18508.w) + mad(asfloat(v18508.z), v18128, mad(asfloat(v18508.y), v18127, asfloat(v18508.x) * v18126));
                                        float v18542 = mad(v18537, 2.0, -1.0);
                                        float v18544 = mad(v18539, 2.0, -1.0);
                                        [branch] if (or(abs(v18544) > 1.0, abs(v18542) > 1.0)) { // 18502
                                            p18570 = 1.0; p18571 = 0.0; p18572 = 0.0; p18573 = 0.0;
                                        } else {
                                            float4 v18558 = t20.SampleLevel(s2, float2(v18537, v18539), 1.0);
                                            p18570 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v18542)), asfloat(0x7fffffffu & asuint(v18544))))); p18571 = v18558.x; p18572 = v18558.y;
                                            p18573 = v18558.z;
                                        }
                                        float3 v18579 = t2.Load<float3>(1996u + v222);
                                        float v18586 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                        float v18588 = mad(v18579.z, v18126, v18579.x);
                                        float v18589 = mad(v18579.z, v18127, v18579.y);
                                        float4 v18590 = t23.SampleLevel(s2, float3(v18588, v18589, 0.0), 0.0);
                                        float4 v18594 = t13.SampleLevel(s2, float3(v18588, v18589, 0.0), 0.0);
                                        float4 v18600 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v17856))), 0.0);
                                        uint4 v18606 = b129[134u];
                                        uint4 v18608 = b129[148u];
                                        uint4 v18610 = b130[3u];
                                        uint4 v18612 = b129[162u];
                                        uint4 v18614 = b129[161u];
                                        float v18618 = saturate(asfloat(v18606.w) * v17856);
                                        uint4 v18621 = b129[68u];
                                        uint4 v18624 = b129[69u];
                                        float v18637 = saturate(mad(asfloat(v18608.z), max(max(p18484, p18485), p18486), -1.0) * (-2.0)) * select(v18491, select(p18487 == 0.0, 0.0, v18492 * p18487), p18487);
                                        float v18645 = mad(-v18637, v18637, 1.0);
                                        float v18649 = saturate(exp2((-1.442695) * min(p18573, max(0.0, mad(p18572, asfloat(v18513.w) + mad(asfloat(v18513.z), v18128, mad(asfloat(v18513.y), v18127, asfloat(v18513.x) * v18126)), -p18571)))) + asfloat(v18621.y));
                                        float v18654 = r129.Load<float>(1224u + v17910);
                                        float v18659 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                        float v18662 = mad(asfloat(v18621.z) - v18649, p18570, v18649);
                                        float v18667 = 0.07957747 * select(v18645 == 0.0, 0.0, v18645 * (1.0 / exp2(1.5 * log2(mad(-(v17880 + v17880), v18637, mad(v18637, v18637, 1.0))))));
                                        float v18672 = v18662 * p18019;
                                        float v18695 = saturate(1.3333334 * ((-0.25) + v18662));
                                        float v18697 = asfloat(v18614.z) * p18019;
                                        float v18701 = select(v18491, v18498, 1.0);
                                        float v18705 = (v17918.x * v17934) * v18695;
                                        float v18706 = (v17918.y * v17934) * v18695;
                                        float v18707 = (v17918.z * v17934) * v18695;
                                        float v18709 = (mad(v18586 * (0.88622755 * (v18590.x - v18594.x)), v18618, v18586 * (0.88622755 * v18594.x)) * v18701) * v18697;
                                        float v18710 = (mad(v18586 * (0.88622755 * (v18590.y - v18594.y)), v18618, v18586 * (0.88622755 * v18594.y)) * v18701) * v18697;
                                        float v18712 = (mad(v18586 * (0.88622755 * (v18590.z - v18594.z)), v18618, v18586 * (0.88622755 * v18594.z)) * v18701) * v18697;
                                        float v18739 = select(and(v18610.w == 0u, v18491), v18498, 1.0);
                                        p18745 = mad(max(min(v18707, 0.0), min(max(v18707, 0.0), v18654)) * p18019, v18739, mad(mad(v18659 * ((asfloat(v18624.z) * v18672) * v18600.z), v18667, v18712), p18486, (asfloat(v18612.w) * p18481) * v18712));
                                        p18746 = mad(max(min(v18706, 0.0), min(max(v18706, 0.0), v18654)) * p18019, v18739, mad(mad(v18659 * ((asfloat(v18624.y) * v18672) * v18600.y), v18667, v18710), p18485, (asfloat(v18612.w) * p18482) * v18710));
                                        p18747 = mad(max(min(v18705, 0.0), min(max(v18705, 0.0), v18654)) * p18019, v18739, mad(mad(v18659 * ((asfloat(v18624.x) * v18672) * v18600.x), v18667, v18709), p18484, (asfloat(v18612.w) * p18483) * v18709));
                                    } else {
                                        p18745 = 0.0; p18746 = 0.0; p18747 = 0.0;
                                    }
                                    float v18748 = (-1.442695) * v17851;
                                    float v18756 = exp2(v18748 * p18478);
                                    float v18757 = exp2(v18748 * p18480);
                                    float v18758 = exp2(v18748 * p18479);
                                    float v18767 = (-200.0) + (v17710 - v17711);
                                    float v18769 = ((1.0 - v18758) * p18745) * (1.0 / max(1e-06f, p18479));
                                    float v18770 = ((1.0 - v18756) * p18747) * (1.0 / max(1e-06f, p18478));
                                    float v18771 = ((1.0 - v18757) * p18746) * (1.0 / max(1e-06f, p18480));
                                    float v18772 = 200.0 + v17711;
                                    [branch] if (0.0 < v18767) { // 18744
                                        float p18911, p18912, p18913, p18914, p18915, p18916, p18917, p18918, p18985, p19317, p19318, p19319, p19320, p19321, p19322, p19323;
                                        float p19324, p19325, p19326, p19327, p19328, p19329, p19586, p19587, p19588;
                                        float v18778 = min(v18767, max(0.01, v17842 - v18772));
                                        float v18781 = saturate(asfloat(v17837.x) * v18772);
                                        float v18782 = min(mad(0.5, v18778, v18772), v17842);
                                        float v18783 = mad(v18782, v465, v17715);
                                        float v18784 = mad(v18782, v458, v17716);
                                        float v18785 = mad(v18782, v476, v17717);
                                        float v18786 = v18783 - v17665.y;
                                        float v18787 = v18784 - v17665.x;
                                        float v18788 = asfloat(v17066.z) + v18785;
                                        float v18792 = sqrt(mad(v18788, v18788, mad(v18787, v18787, v18786 * v18786)));
                                        float v18794 = asfloat(v17831.w) * (asfloat(v17831.z) - v18781);
                                        float v18795 = v18792 - asfloat(v17066.z);
                                        float v18798 = asfloat(v17831.z) * v18781;
                                        float v18818 = exp2(log2(saturate(0.00025 * v18795)) * 0.5);
                                        float4 v18820 = t16.SampleLevel(s2, float2(v18818, 0.375), 0.0);
                                        float4 v18824 = t16.SampleLevel(s2, float2(v18818, 0.125), 0.0);
                                        float4 v18828 = t16.SampleLevel(s2, float2(v18818, 0.625), 0.0);
                                        float v18832 = mad(v17932, saturate(mad(v18792, asfloat(v17837.y), asfloat(v17837.z))), asfloat(v17835.x)) * mad(v17908, saturate(select(asfloat(v17831.z) > v18781, select(v18798 == 0.0, 0.0, v18798 * (1.0 / (v18794 + v18781))), mad(((-1.0) + v18781) * v17892, 1.0 / ((1.000001 - v18781) - v18794), 1.0))), 1.0);
                                        float v18833 = v18820.z * v18832;
                                        float v18834 = v18820.y * v18832;
                                        float v18835 = v18820.x * v18832;
                                        float v18836 = v18828.z * v18832;
                                        float v18837 = v18828.y * v18832;
                                        float v18839 = max(max(v18835, v18834), v18833);
                                        float v18840 = v18828.x * v18832;
                                        [branch] if (v17912 > v18785) { // 18775
                                            uint4 v18848 = b129[33u];
                                            uint4 v18851 = b129[34u];
                                            uint4 v18862 = b129[167u];
                                            uint4 v18864 = b129[179u];
                                            float4 v18866 = t22.SampleLevel(s0, float2(mad(asfloat(v18848.x), v18784, asfloat(v18851.x)), mad(-asfloat(v18848.y), v18783, 1.0 - asfloat(v18851.y))), 0.0);
                                            float v18873 = v18866.x - v18785;
                                            float v18881 = saturate(select(v18873 == 0.0, 0.0, v18873 * (1.0 / ((1e-07f) + asfloat(v18862.w))))) * v18866.z;
                                            float v18882 = select(v18785 < (v18866.y - asfloat(v18864.x)), 0.0, 1.0);
                                            [branch] if (0.0 < v18881) { // 18847
                                                uint4 v18886 = b129[51u];
                                                uint4 v18890 = b129[57u];
                                                float v18895 = asfloat(v18886.x) * v18881;
                                                float v18897 = asfloat(v18886.y) * v18881;
                                                float v18899 = asfloat(v18886.z) * v18881;
                                                p18911 = mad(asfloat(v18890.z), v18881, v18836); p18912 = mad(asfloat(v18890.y), v18881, v18837); p18913 = mad(asfloat(v18890.x), v18881, v18840); p18914 = v18895;
                                                p18915 = v18897; p18916 = v18899; p18917 = v18882; p18918 = max(max(v18895, v18897), v18899);
                                            } else {
                                                p18911 = v18836; p18912 = v18837; p18913 = v18840; p18914 = 0.0; p18915 = 0.0; p18916 = 0.0; p18917 = v18882; p18918 = 0.0;
                                            }
                                        } else {
                                            p18911 = v18836; p18912 = v18837; p18913 = v18840; p18914 = 0.0; p18915 = 0.0; p18916 = 0.0; p18917 = 1.0; p18918 = 0.0;
                                        }
                                        float v18919 = -v18795;
                                        float v18924 = saturate(select(v18919 == 0.0, 0.0, v18919 * v18022) + 1.0);
                                        float4 v18929 = t24.SampleLevel(s6, float2(mad(mad(asfloat(v18033.z), v18924, v18784), asfloat(v18036.x), 0.5), mad(mad(asfloat(v18033.w), v18924, v18783), asfloat(v18036.x), 0.5)), 0.0);
                                        float v18936 = saturate(((-(v18795 - asfloat(v18038.x))) * asfloat(v18038.y)) + 1.0);
                                        float v18940 = saturate(((-(v18795 - asfloat(v18042.x))) * asfloat(v18042.y)) + 1.0);
                                        float v18946 = mad(asfloat(v18042.z), (v18940 * v18940) * v18940, asfloat(v18038.z) * ((v18936 * v18936) * v18936));
                                        [branch] if (or(0.0 < v18929.x, 0.0 > v18929.x)) { // 18910
                                            uint4 v18967 = b129[131u];
                                            uint4 v18969 = b129[169u];
                                            float v18973 = saturate((v18795 - asfloat(v17069.x)) * asfloat(v17069.z)) - ((-0.05) + asfloat(v18967.w));
                                            p18985 = asfloat(v18969.w) * (saturate(select((-v18973) == 0.0, 0.0, (-20.0) * v18973) + 1.0) * v18929.x);
                                        } else {
                                            p18985 = 0.0;
                                        }
                                        float v18989 = asfloat(v231.x) + v18784;
                                        float v18990 = asfloat(v231.y) + v18783;
                                        float v18991 = asfloat(v231.z) + v18785;
                                        float v18992 = mad(asfloat(v18136.z), p18985, mad(asfloat(v18046.z), v18946, p18911));
                                        float v18995 = mad(asfloat(v18136.y), p18985, mad(asfloat(v18046.y), v18946, p18912));
                                        float v19005 = (max(max(asfloat(v18029.x) * v18946, asfloat(v18029.y) * v18946), asfloat(v18029.z) * v18946) + p18918) + max(max(asfloat(v18132.x) * p18985, asfloat(v18132.y) * p18985), asfloat(v18132.z) * p18985);
                                        float v19006 = mad(asfloat(v18136.x), p18985, mad(asfloat(v18046.x), v18946, p18913));
                                        float v19008 = saturate(mad(select(v18990 == 0.0, 0.0, v18990 * v18150), 0.5, 0.5));
                                        float v19010 = saturate(mad(select(v18989 == 0.0, 0.0, v18989 * v18150), 0.5, 0.5));
                                        float v19012 = saturate(mad(select(v18991 == 0.0, 0.0, v18991 * v18150), 0.5, 0.5));
                                        float v19013 = v19005 + v18839;
                                        float v19017 = mad(asfloat(v18132.z), p18985, mad(asfloat(v18029.z), v18946, p18916));
                                        float v19018 = mad(asfloat(v18132.y), p18985, mad(asfloat(v18029.y), v18946, p18915));
                                        float v19019 = mad(asfloat(v18132.x), p18985, mad(asfloat(v18029.x), v18946, p18914));
                                        float v19020 = mad(asfloat(v17926.y), v19005, asfloat(v17926.x) * v18839);
                                        [branch] if (and(0.0 < v19012, and(0.0 < v19010, 0.0 < v19008))) { // 18984
                                            [branch] if (and(1.0 > v19012, and(1.0 > v19008, 1.0 > v19010))) { // 19024
                                                uint p19051;
                                                float p19052, p19053, p19054, p19055, p19056, p19057, p19058, p19059, p19060, p19061, p19062, p19063, p19064, p19298, p19299, p19300;
                                                float p19301, p19302, p19303, p19304, p19305, p19306, p19307, p19308, p19309, p19310;
                                                float v19036 = asfloat(v18129.x) + (-1.0);
                                                uint v19047 = (uint)min(v19036, (float)((uint)(asfloat(v18129.x) * v19010)));
                                                uint v19048 = (uint)min(v19036, (float)((uint)(asfloat(v18129.x) * v19008)));
                                                uint v19049 = (uint)(min(v19036, (float)((uint)(asfloat(v18129.x) * v19012))) * 2.0);
                                                p19051 = 0u; p19052 = v18992; p19053 = v18995; p19054 = v19006; p19055 = v19019; p19056 = v19018; p19057 = v19017; p19058 = v18833; p19059 = v18834; p19060 = v18835;
                                                p19061 = v19020; p19062 = v19013; p19063 = 0.0; p19064 = v19013;
                                                [loop] while (true) { // 19050
                                                    uint4 v19066 = t9.Load(uint4(v19047, v19048, p19051 + v19049, 0u));
                                                    [branch] if (v19066.x == 0u) { // 19050
                                                        p19298 = p19052; p19299 = p19053; p19300 = p19054; p19301 = p19055; p19302 = p19056; p19303 = p19057; p19304 = p19058; p19305 = p19059; p19306 = p19060; p19307 = p19061;
                                                        p19308 = p19062; p19309 = p19063; p19310 = p19064;
                                                    } else {
                                                        float v19282, v19283, v19284, v19286, v19287, v19288, v19291, p19074, p19075, p19076, p19077, p19078, p19079, p19080, p19081, p19082;
                                                        float p19083, p19084, p19085, p19086, p19221, p19222, p19223, p19268, p19269, p19270, p19271, p19272, p19273, p19274, p19275, p19276;
                                                        float p19277, p19278, p19279;
                                                        uint p19073, p19087;
                                                        uint v19071 = p19051 << 5u;
                                                        p19073 = 0u; p19074 = p19052; p19075 = p19053; p19076 = p19054; p19077 = p19055; p19078 = p19056; p19079 = p19057; p19080 = p19058; p19081 = p19059; p19082 = p19060;
                                                        p19083 = p19061; p19084 = p19062; p19085 = p19063; p19086 = p19064; p19087 = v19066.x;
                                                        [loop] while (true) { // 19072
                                                            uint v19088 = firstbitlow(p19087);
                                                            uint v19089 = v19088 + v19071;
                                                            uint v19091 = v19089 * 9u;
                                                            float4 v19094 = t7[min((v19089 << 1u) | 1u, 0x7ffffffu)];
                                                            uint v19098 = v19091 + 1443u;
                                                            uint v19099 = v19098 << 4u;
                                                            uint4 v19101 = b128[v19098 & 0xfffffffu];
                                                            uint4 v19105 = b128[(v19099 + 4u) >> 4u];
                                                            uint4 v19110 = b128[(v19099 + 16u) >> 4u];
                                                            uint v19112 = v19091 + 1448u;
                                                            uint v19113 = v19112 << 4u;
                                                            uint4 v19115 = b128[v19112 & 0xfffffffu];
                                                            uint4 v19119 = b128[(v19113 + 4u) >> 4u];
                                                            uint4 v19124 = b128[(v19113 + 16u) >> 4u];
                                                            uint4 v19130 = b128[(v19113 + 32u) >> 4u];
                                                            uint4 v19136 = b128[(v19113 + 48u) >> 4u];
                                                            float v19142 = v18989 - asfloat(v19101.x);
                                                            float v19144 = v18990 - asfloat(v19105.y);
                                                            float v19146 = v18991 - asfloat(v19105.z);
                                                            float v19166 = mad(asfloat(v19130.z), v19146, mad(asfloat(v19124.z), v19144, asfloat(v19119.z) * v19142));
                                                            float v19168 = mad(asfloat(v19130.y), v19146, mad(asfloat(v19124.y), v19144, asfloat(v19119.y) * v19142));
                                                            uint v19171 = 1u << (v19088 & 31u);
                                                            float v19173 = mad(asfloat(v19130.x), v19146, mad(asfloat(v19124.x), v19144, asfloat(v19115.x) * v19142));
                                                            float v19178 = mad(-asfloat(v19136.z), v19168, mad(asfloat(v19136.y), v19166, 1.0));
                                                            float v19186 = sqrt(mad(4.0 * v19168, asfloat(select(or(asfloat(v19136.z) < 0.0, asfloat(v19136.z) > 0.0), v19136.z, 0x38d1b717u)), v19178 * v19178)) - v19178;
                                                            float v19189 = select(v19186 == 0.0, 0.0, v19186 * (1.0 / (asfloat(select(or(asfloat(v19136.z) < 0.0, asfloat(v19136.z) > 0.0), v19136.z, 0x38d1b717u)) + asfloat(select(or(asfloat(v19136.z) < 0.0, asfloat(v19136.z) > 0.0), v19136.z, 0x38d1b717u)))));
                                                            float v19196 = select(v19166 == 0.0, 0.0, v19166 * (1.0 / mad(v19189, asfloat(v19136.z), 1.0)));
                                                            float v19202 = select(v19173 == 0.0, 0.0, v19173 * (1.0 / mad(asfloat(v19136.x), v19196, mad(v19189, asfloat(v19136.w), 1.0))));
                                                            [branch] if (((v19110.w >> 2u) & 1u) != 1u) { // 19072
                                                                float v19219 = select(1.0 > sqrt(mad(v19202, v19202, mad(v19196, v19196, v19189 * v19189))), 1.0, 0.0);
                                                                p19221 = v19219; p19222 = v19219; p19223 = v19219;
                                                            } else {
                                                                p19221 = select(abs(v19196) < 1.0, 1.0, 0.0); p19222 = select(abs(v19189) < 1.0, 1.0, 0.0); p19223 = select(abs(v19202) < 1.0, 1.0, 0.0);
                                                            }
                                                            uint4 v19231 = b128[(((v19091 + 1447u) << 4u) | 12u) >> 4u];
                                                            float v19238 = (((0.003921569 * p19223) * p19222) * p19221) * ((float)(v19231.w & 255u));
                                                            float v19242 = v19238 * v19094.z;
                                                            float v19243 = v19238 * v19094.y;
                                                            float v19244 = v19238 * v19094.x;
                                                            [branch] if ((v19110.w & 3u) == 0u) { // 19220
                                                                p19268 = p19077; p19269 = p19078; p19270 = p19079; p19271 = p19080; p19272 = p19081; p19273 = p19082; p19274 = v19244; p19275 = v19243; p19276 = v19242; p19277 = 0.0;
                                                                p19278 = 0.0; p19279 = 0.0;
                                                            } else {
                                                                float v19246 = 1.0 - v19238;
                                                                float v19256 = -v19238;
                                                                p19268 = mad(v19256, p19077, p19077); p19269 = mad(v19256, p19078, p19078); p19270 = mad(v19256, p19079, p19079); p19271 = v19246 * p19080; p19272 = v19246 * p19081;
                                                                p19273 = v19246 * p19082; p19274 = (v19244 - p19076) * v19238; p19275 = (v19243 - p19075) * v19238; p19276 = (v19242 - p19074) * v19238; p19277 = (0.0 - p19083) * v19238;
                                                                p19278 = (0.0 - p19086) * v19238; p19279 = (0.0 - p19084) * v19238;
                                                            }
                                                            v19282 = p19086 + p19278;
                                                            v19283 = p19083 + p19277;
                                                            v19284 = p19074 + p19276;
                                                            v19286 = p19075 + p19275;
                                                            v19287 = p19076 + p19274;
                                                            v19288 = p19279 + p19084;
                                                            v19291 = mad(mad(0.032258064 * ((-1.0) + p19085), (float)((v19110.w >> 8u) & 31u), 1.0 - p19085), v19238, p19085);
                                                            [branch] if (p19087 == v19171) { // 19267
                                                                break;
                                                            } else {
                                                                uint v19293 = p19073 + 1u;
                                                                [branch] if (v19293 < 4096u) { // 19292
                                                                    p19073 = v19293; p19074 = v19284; p19075 = v19286; p19076 = v19287; p19077 = p19268; p19078 = p19269; p19079 = p19270; p19080 = p19271; p19081 = p19272; p19082 = p19273;
                                                                    p19083 = v19283; p19084 = v19288; p19085 = v19291; p19086 = v19282; p19087 = v19171 ^ p19087;
                                                                } else {
                                                                    return;
                                                                }
                                                            }
                                                        }
                                                        p19298 = v19284; p19299 = v19286; p19300 = v19287; p19301 = p19268; p19302 = p19269; p19303 = p19270; p19304 = p19271; p19305 = p19272; p19306 = p19273; p19307 = v19283;
                                                        p19308 = v19288; p19309 = v19291; p19310 = v19282;
                                                    }
                                                    uint v19311 = p19051 + 1u;
                                                    [branch] if (v19311 == 2u) { // 19297
                                                        break;
                                                    } else {
                                                        p19051 = v19311; p19052 = p19298; p19053 = p19299; p19054 = p19300; p19055 = p19301; p19056 = p19302; p19057 = p19303; p19058 = p19304; p19059 = p19305; p19060 = p19306;
                                                        p19061 = p19307; p19062 = p19308; p19063 = p19309; p19064 = p19310;
                                                    }
                                                }
                                                p19317 = p19298; p19318 = p19299; p19319 = p19300; p19320 = p19301; p19321 = p19302; p19322 = p19303; p19323 = p19304; p19324 = p19305; p19325 = p19306; p19326 = p19307;
                                                p19327 = p19308; p19328 = p19309; p19329 = p19310;
                                            } else {
                                                p19317 = v18992; p19318 = v18995; p19319 = v19006; p19320 = v19019; p19321 = v19018; p19322 = v19017; p19323 = v18833; p19324 = v18834; p19325 = v18835; p19326 = v19020;
                                                p19327 = v19013; p19328 = 0.0; p19329 = v19013;
                                            }
                                        } else {
                                            p19317 = v18992; p19318 = v18995; p19319 = v19006; p19320 = v19019; p19321 = v19018; p19322 = v19017; p19323 = v18833; p19324 = v18834; p19325 = v18835; p19326 = v19020;
                                            p19327 = v19013; p19328 = 0.0; p19329 = v19013;
                                        }
                                        bool v19330 = 0.0 < p19327;
                                        float v19331 = 1.0 / p19327;
                                        float v19337 = select(p19329 == 0.0, 0.0, v19331 * p19329);
                                        [branch] if (0.0 == p19328) { // 19316
                                            float p19410, p19411, p19412, p19413;
                                            uint4 v19342 = b130[33u];
                                            uint4 v19347 = b130[34u];
                                            uint4 v19352 = b130[35u];
                                            float v19376 = asfloat(v19342.w) + mad(asfloat(v19342.z), v18991, mad(asfloat(v19342.y), v18990, asfloat(v19342.x) * v18989));
                                            float v19378 = asfloat(v19347.w) + mad(asfloat(v19347.z), v18991, mad(asfloat(v19347.y), v18990, asfloat(v19347.x) * v18989));
                                            float v19381 = mad(v19376, 2.0, -1.0);
                                            float v19383 = mad(v19378, 2.0, -1.0);
                                            [branch] if (or(abs(v19383) > 1.0, abs(v19381) > 1.0)) { // 19341
                                                p19410 = 1.0; p19411 = 0.0; p19412 = 0.0; p19413 = 0.0;
                                            } else {
                                                float4 v19404 = t20.SampleLevel(s2, float2(v19376, v19378), 1.0);
                                                p19410 = saturate(10.0 * ((-0.9) + max(asfloat(0x7fffffffu & asuint(v19381)), asfloat(0x7fffffffu & asuint(v19383))))); p19411 = v19404.x; p19412 = v19404.y;
                                                p19413 = v19404.z;
                                            }
                                            uint4 v19423 = b129[134u];
                                            uint4 v19425 = b129[148u];
                                            uint4 v19427 = b129[161u];
                                            uint4 v19429 = b129[162u];
                                            uint4 v19431 = b130[3u];
                                            float3 v19434 = t2.Load<float3>(1996u + v222);
                                            float v19442 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                            uint4 v19445 = b129[68u];
                                            uint4 v19448 = b129[69u];
                                            float4 v19454 = t21.SampleLevel(s2, (exp2(0.25 * log2(0.000125 * v18785))), 0.0);
                                            float v19460 = saturate(asfloat(v19423.w) * v18785);
                                            float v19464 = asfloat(v19427.z) * p18917;
                                            float v19468 = mad(v19434.z, v18989, v19434.x);
                                            float v19469 = mad(v19434.z, v18990, v19434.y);
                                            float4 v19474 = t13.SampleLevel(s2, float3(v19468, v19469, 0.0), 0.0);
                                            float4 v19478 = t23.SampleLevel(s2, float3(v19468, v19469, 0.0), 0.0);
                                            float v19482 = saturate(mad(asfloat(v19425.z), max(max(p19320, p19321), p19322), -1.0) * (-2.0)) * select(v19330, select(p19326 == 0.0, 0.0, v19331 * p19326), p19326);
                                            float v19485 = saturate(exp2((-1.442695) * min(p19413, max(0.0, mad(p19412, asfloat(v19352.w) + mad(asfloat(v19352.z), v18991, mad(asfloat(v19352.y), v18990, asfloat(v19352.x) * v18989)), -p19411)))) + asfloat(v19445.y));
                                            float v19487 = r129.Load<float>(1224u + v17910);
                                            float v19492 = r130.Load<float>(240u + ((v36.x >> 2u) & 12u));
                                            float v19498 = mad(-v19482, v19482, 1.0);
                                            float v19503 = mad(asfloat(v19445.z) - v19485, p19410, v19485);
                                            float v19505 = v19503 * p18917;
                                            float v19510 = saturate(1.3333334 * ((-0.25) + v19503));
                                            float v19516 = (v18824.y * v18832) * v19510;
                                            float v19517 = (v18824.x * v18832) * v19510;
                                            float v19518 = (v18824.z * v18832) * v19510;
                                            float v19539 = 0.07957747 * select(v19498 == 0.0, 0.0, v19498 * (1.0 / exp2(1.5 * log2(mad(-(v17880 + v17880), v19482, mad(v19482, v19482, 1.0))))));
                                            float v19564 = select(v19330, v19337, 1.0);
                                            float v19568 = (mad(v19442 * (0.88622755 * (v19478.x - v19474.x)), v19460, v19442 * (0.88622755 * v19474.x)) * v19564) * v19464;
                                            float v19569 = (mad(v19442 * (0.88622755 * (v19478.y - v19474.y)), v19460, v19442 * (0.88622755 * v19474.y)) * v19564) * v19464;
                                            float v19570 = (mad(v19442 * (0.88622755 * (v19478.z - v19474.z)), v19460, v19442 * (0.88622755 * v19474.z)) * v19564) * v19464;
                                            float v19580 = select(and(v19431.w == 0u, v19330), v19337, 1.0);
                                            p19586 = mad(max(min(v19518, 0.0), min(max(v19518, 0.0), v19487)) * p18917, v19580, mad(mad(v19492 * ((asfloat(v19448.z) * v19505) * v19454.z), v19539, v19570), p19322, (asfloat(v19429.w) * p19323) * v19570));
                                            p19587 = mad(max(min(v19516, 0.0), min(max(v19516, 0.0), v19487)) * p18917, v19580, mad(mad(v19492 * ((asfloat(v19448.y) * v19505) * v19454.y), v19539, v19569), p19321, (asfloat(v19429.w) * p19324) * v19569));
                                            p19588 = mad(max(min(v19517, 0.0), min(max(v19517, 0.0), v19487)) * p18917, v19580, mad(mad(v19492 * ((asfloat(v19448.x) * v19505) * v19454.x), v19539, v19568), p19320, (asfloat(v19429.w) * p19325) * v19568));
                                        } else {
                                            p19586 = 0.0; p19587 = 0.0; p19588 = 0.0;
                                        }
                                        float v19589 = (-1.442695) * v18778;
                                        float v19596 = exp2(v19589 * p19317);
                                        float v19597 = exp2(v19589 * p19319);
                                        float v19598 = exp2(v19589 * p19318);
                                        p19631 = select(or(v19596 == 0.0, v18758 == 0.0), 0.0, v19596 * v18758); p19632 = select(or(v19598 == 0.0, v18757 == 0.0), 0.0, v19598 * v18757);
                                        p19633 = select(or(v19597 == 0.0, v18756 == 0.0), 0.0, v19597 * v18756); p19634 = mad(((1.0 - v19596) * p19586) * (1.0 / max(1e-06f, p19317)), v18758, v18769);
                                        p19635 = mad(((1.0 - v19598) * p19587) * (1.0 / max(1e-06f, p19318)), v18757, v18771);
                                        p19636 = mad(((1.0 - v19597) * p19588) * (1.0 / max(1e-06f, p19319)), v18756, v18770);
                                    } else {
                                        p19631 = v18758; p19632 = v18757; p19633 = v18756; p19634 = v18769; p19635 = v18771; p19636 = v18770;
                                    }
                                    p19650 = mad((-1.0) + p19631, v17640, 1.0); p19651 = p19634 * v17640; p19652 = mad((-1.0) + p19632, v17640, 1.0); p19653 = mad((-1.0) + p19633, v17640, 1.0);
                                    p19654 = p19635 * v17640; p19655 = p19636 * v17640;
                                } else {
                                    p19650 = 1.0; p19651 = 0.0; p19652 = 1.0; p19653 = 1.0; p19654 = 0.0; p19655 = 0.0;
                                }
                            }
                            [branch] if (10000.0 <= v17612) { // 19649
                                p19673 = p19650; p19674 = p19651; p19675 = p19652; p19676 = p19653; p19677 = p19654; p19678 = p19655;
                            } else {
                                uint4 v19659 = b129[161u];
                                float v19666 = max(0.05, saturate(mad(v17612, asfloat(v19659.x), asfloat(v19659.y))));
                                p19673 = v19666 * p19650; p19674 = p19651; p19675 = v19666 * p19652; p19676 = v19666 * p19653; p19677 = p19654; p19678 = p19655;
                            }
                        }
                        [branch] if (and((1u & (p694 >> 22u)) == 1u, or(v17065, v638))) { // 19672
                            float p19823, p19824, p19825, p19826, p19827, p19828, p19858, p19859, p19860, p19861, p19862, p19863, p19909, p19910, p19911, p19912;
                            float p19913, p19914, p20904, p20905, p20906, p20966, p20968, p20969;
                            float v19694 = select(v638, 0.0, v17621);
                            float v19698 = mad(v19694, v458, v17063);
                            float v19699 = mad(v19694, v465, v17064);
                            uint4 v19700 = b129[115u];
                            uint4 v19705 = b129[116u];
                            [branch] if ((v19700.w & 8u) == 0u) { // 19687
                                p19823 = asfloat(v19700.z); p19824 = asfloat(v19700.y); p19825 = asfloat(v19700.x); p19826 = asfloat(v19705.y); p19827 = asfloat(v19705.z); p19828 = asfloat(v19705.x);
                            } else {
                                uint4 v19712 = b133[0u];
                                uint4 v19717 = b133[1u];
                                float v19725 = v19698 - asfloat(v19717.x);
                                float v19729 = v19698 - asfloat(v19712.x);
                                float v19738 = select(v19725 == 0.0, 0.0, v19725 * (1.0 / asfloat(v19717.z)));
                                float v19744 = select(v19729 == 0.0, 0.0, v19729 * (1.0 / asfloat(v19712.z)));
                                float v19746 = mad(-(v19699 - asfloat(v19712.y)), 1.0 / asfloat(v19712.w), 1.0);
                                float v19749 = mad(-(v19699 - asfloat(v19717.y)), 1.0 / asfloat(v19717.w), 1.0);
                                float4 v19751 = t30.SampleLevel(s2, float2(v19738, v19749), 0.0);
                                float4 v19756 = t29.SampleLevel(s2, float2(v19744, v19746), 0.0);
                                float4 v19761 = t31.SampleLevel(s2, float2(v19738, v19749), 0.0);
                                float4 v19766 = t28.SampleLevel(s2, float2(v19744, v19746), 0.0);
                                float v19776 = abs(mad(-0.5, asfloat(v19717.z), v19698) - asfloat(v19717.x));
                                float v19781 = abs(mad(-0.5, asfloat(v19717.w), v19699) - asfloat(v19717.y));
                                float v19789 = saturate(5.0000005 * ((-0.8) + max(saturate(select(v19776 == 0.0, 0.0, v19776 * (1.0 / (asfloat(v19717.z) * 0.5)))), saturate(select(v19781 == 0.0, 0.0, v19781 * (1.0 / (asfloat(v19717.w) * 0.5)))))));
                                float v19792 = (v19789 * v19789) * mad(-2.0, v19789, 3.0);
                                float v19803 = mad(v19792, v19756.w - v19751.w, v19751.w);
                                float v19806 = mad(v19792, v19766.w - v19761.w, v19761.w);
                                p19823 = mad(v19792, v19756.z - v19751.z, v19751.z) * v19803; p19824 = mad(v19792, v19756.y - v19751.y, v19751.y) * v19803;
                                p19825 = mad(v19792, v19756.x - v19751.x, v19751.x) * v19803; p19826 = mad(v19792, v19766.y - v19761.y, v19761.y) * v19806;
                                p19827 = mad(v19792, v19766.z - v19761.z, v19761.z) * v19806; p19828 = mad(v19792, v19766.x - v19761.x, v19761.x) * v19806;
                            }
                            [branch] if ((v19700.w & 40u) != 40u) { // 19822
                                p19858 = p19823; p19859 = p19824; p19860 = p19825; p19861 = p19826; p19862 = p19827; p19863 = p19828;
                            } else {
                                p19858 = asfloat(v19700.z) * p19823; p19859 = asfloat(v19700.y) * p19824; p19860 = asfloat(v19700.x) * p19825; p19861 = asfloat(v19705.y) * p19826;
                                p19862 = asfloat(v19705.z) * p19827; p19863 = asfloat(v19705.x) * p19828;
                            }
                            [branch] if ((v19700.w & 16u) == 0u) { // 19857
                                p19909 = p19858; p19910 = p19859; p19911 = p19860; p19912 = p19861; p19913 = p19862; p19914 = p19863;
                            } else {
                                uint4 v19867 = b129[112u];
                                uint4 v19872 = b129[113u];
                                p19909 = mad(asfloat(v19867.w), asfloat(v19867.z) - p19858, p19858); p19910 = mad(asfloat(v19867.w), asfloat(v19867.y) - p19859, p19859);
                                p19911 = mad(asfloat(v19867.w), asfloat(v19867.x) - p19860, p19860); p19912 = mad(asfloat(v19867.w), asfloat(v19872.y) - p19861, p19861);
                                p19913 = mad(asfloat(v19867.w), asfloat(v19872.z) - p19862, p19862); p19914 = mad(asfloat(v19867.w), asfloat(v19872.x) - p19863, p19863);
                            }
                            float v19915 = (v19694 * v476) + v298;
                            float v19918 = max(p19914, p19911);
                            float v19921 = max(p19912, p19910);
                            float v19924 = max(p19913, p19909);
                            float v19925 = asfloat(v231.x) + v19698;
                            float v19926 = asfloat(v231.y) + v19699;
                            [branch] if (v638) { // 19908
                                uint p19997, p20013, p20014, p20015;
                                float3 v19929 = t2.Load<float3>(1756u + v222);
                                float3 v19934 = t2.Load<float3>(1784u + v222);
                                float v19937 = v19925 - v19929.x;
                                float v19939 = v19926 - v19929.y;
                                float v19941 = v19915 - v19929.z;
                                float v19957 = sqrt(mad(v19915, v19915, mad(v19925, v19925, v19926 * v19926)));
                                uint v19958 = (uint)log2(v19934.z * max(max(asfloat(0x7fffffffu & asuint(v19937)), asfloat(0x7fffffffu & asuint(v19939))), asfloat(0x7fffffffu & asuint(v19941))));
                                [branch] if (6u > v19958) { // 19927
                                    float v19966 = 1.0 / ((0.03125 * v19934.x) * ((float)(1u << (v19958 & 31u))));
                                    float v19980 = t2.Load<float>(1772u + v222);
                                    float v19983 = (float)(int)asuint(v19980);
                                    p19997 = (((((asuint(v19980) * v19958) + ((uint)(v19983 * mad(select(v19937 == 0.0, 0.0, v19937 * v19966), 0.5, 0.5)))) * asuint(v19980)) + ((uint)(v19983 * mad(select(v19939 == 0.0, 0.0, v19939 * v19966), 0.5, 0.5)))) * asuint(v19980)) + ((uint)(v19983 * mad(select(v19941 == 0.0, 0.0, v19941 * v19966), 0.5, 0.5)));
                                } else {
                                    p19997 = 0xffffffffu;
                                }
                                bool v19998 = 0xffffffffu != p19997;
                                uint v20000 = select(v19998, p19997 << 3u, 0xffffffffu);
                                [branch] if (v19998) { // 19996
                                    float4 v20004 = t10[min(v20000, 0x7ffffffu)];
                                    p20013 = 0xffffff00u & asuint(v20004.x); p20014 = 255u & asuint(v20004.x); p20015 = select(0u != (0xffffff7fu & asuint(v20004.x)), 1u, 0u);
                                } else {
                                    p20013 = 0u; p20014 = 0u; p20015 = 0u;
                                }
                                [branch] if (0u != p20015) { // 20012
                                    uint p20029;
                                    float p20030, p20031, p20032, p20051, p20896, p20897, p20898;
                                    float v20020 = 0.025 * v19957;
                                    uint v20022 = (v36.x >> 28u) & 12u;
                                    uint v20023 = min(v20022, 0x7fffffc0u);
                                    uint v20024 = 0x7fffffc0u - v20023;
                                    float v20025 = max(0.0001, (5e-06f) * v19957);
                                    uint v20027 = (v36.x >> 22u) & 12u;
                                    p20029 = 0u; p20030 = 0.0; p20031 = 0.0; p20032 = 0.0;
                                    [loop] while (true) { // 20028
                                        [branch] if (p20029 == 0u) { // 20028
                                            p20051 = asfloat(p20013);
                                        } else {
                                            float p20048;
                                            [branch] if (0u != ((1u << ((p20029 + 0xffffffffu) & 31u)) & p20014)) { // 20034
                                                float4 v20044 = t10[min(p20029 + v20000, 0x7ffffffu)];
                                                p20048 = v20044.x;
                                            } else {
                                                p20048 = 0.0;
                                            }
                                            p20051 = p20048;
                                        }
                                        [branch] if (asuint(p20051) == 0u) { // 20050
                                            p20896 = p20030; p20897 = p20031; p20898 = p20032;
                                        } else {
                                            uint p20058;
                                            float p20059, p20060, p20061, p20062, p20884, p20885, p20886;
                                            uint v20056 = (p20029 << 5u) + 0xfffffff8u;
                                            p20058 = 0u; p20059 = p20030; p20060 = p20031; p20061 = p20032; p20062 = p20051;
                                            [loop] while (true) { // 20057
                                                uint v20063 = firstbitlow(asuint(p20062));
                                                uint v20065 = 1u << (v20063 & 31u);
                                                [branch] if (0u != (v20065 & asuint(p20051))) { // 20057
                                                    float p20336, p20871, p20872, p20873, p20874;
                                                    uint v20071 = (v20056 + v20063) << 9u;
                                                    uint v20073 = min(v20071 + v20022, 0x7fffffc0u);
                                                    float3 v20074 = t0.Load<float3>(v20073);
                                                    uint v20080 = min((v20071 + 16u) + v20022, 0x7fffffc0u);
                                                    float3 v20081 = t0.Load<float3>(v20080);
                                                    float4 v20089 = t0.Load<float4>(min(v20071 | 32u, v20024) + v20023);
                                                    float v20099 = f16tof32(asuint(v20081.y) >> 16u);
                                                    float v20101 = v20074.y - v19926;
                                                    float v20102 = v20074.x - v19925;
                                                    float v20104 = f16tof32(asuint(v20089.x) >> 16u);
                                                    float v20106 = v20074.z - v19915;
                                                    float v20107 = f16tof32(asuint(v20081.y));
                                                    float v20111 = f16tof32(asuint(v20089.x));
                                                    float v20114 = f16tof32(asuint(v20089.w) & 65535u);
                                                    float v20115 = f16tof32(asuint(v20081.z));
                                                    float v20118 = f16tof32(asuint(v20089.w) >> 16u);
                                                    float v20119 = f16tof32(asuint(v20089.y));
                                                    float v20124 = rsqrt(max(mad(v20115, v20115, mad(v20107, v20107, v20099 * v20099)), 1.1754944e-38f));
                                                    float v20125 = mad(v20106, v20106, mad(v20102, v20102, v20101 * v20101));
                                                    float v20127 = rsqrt(max(mad(v20119, v20119, mad(v20111, v20111, v20104 * v20104)), 1.1754944e-38f));
                                                    float v20129 = rsqrt(max(v20125, 1.1754944e-38f));
                                                    float v20130 = v20124 * v20107;
                                                    float v20131 = v20124 * v20099;
                                                    float v20132 = v20124 * v20115;
                                                    float v20133 = v20127 * v20104;
                                                    float v20134 = v20127 * v20111;
                                                    float v20135 = v20127 * v20119;
                                                    float v20143 = mad(v20135, v20131, -(v20133 * v20132));
                                                    float v20145 = mad(v20134, v20132, -(v20135 * v20130));
                                                    float v20147 = mad(v20133, v20130, -(v20134 * v20131));
                                                    [branch] if ((asuint(v20081.z) & 131072u) != 0u) { // 20069
                                                        p20336 = 0.0;
                                                    } else {
                                                        float p20321;
                                                        uint v20151 = min((v20071 + 24u) + v20022, 0x7fffffc0u);
                                                        float v20152 = t0.Load<float>(v20151);
                                                        float v20158 = select((1u & (asuint(v20152) >> 20u)) == 1u, 0.0, 1.0);
                                                        [branch] if ((asuint(v20152) & 0x1000000u) == 0u) { // 20148
                                                            p20321 = v20158;
                                                        } else {
                                                            float p20309;
                                                            float v20165 = t0.Load<float>(min((v20071 + 60u) + v20022, 0x7fffffc0u));
                                                            [branch] if (asuint(v20165) < 0x1000000u) { // 20161
                                                                p20309 = 1.0;
                                                            } else {
                                                                uint v20171 = asuint(v20165) >> 24u;
                                                                float4 v20175 = t0.Load<float4>(min((v20071 + 160u) + v20022, 0x7fffffc0u));
                                                                float v20180 = -v20101;
                                                                float v20182 = -v20102;
                                                                float v20184 = -v20106;
                                                                float v20187 = saturate(mad(v20184, v20175.z, mad(v20182, v20175.x, v20180 * v20175.y)) + v20175.w);
                                                                float v20188 = v20187 * v20187;
                                                                [branch] if (v20171 < 2u) { // 20169
                                                                    p20309 = v20188;
                                                                } else {
                                                                    float v20301, p20249, p20284, p20285, p20286, p20287;
                                                                    uint p20247, p20248;
                                                                    float4 v20199 = t0.Load<float4>(min(v20071 | 192u, v20024) + v20023);
                                                                    float4 v20206 = t0.Load<float4>(min(v20071 | 224u, v20024) + v20023);
                                                                    float4 v20213 = t0.Load<float4>(min(v20071 | 256u, v20024) + v20023);
                                                                    float4 v20220 = t0.Load<float4>(min(v20071 | 288u, v20024) + v20023);
                                                                    float4 v20227 = t0.Load<float4>(min(v20071 | 320u, v20024) + v20023);
                                                                    float4 v20234 = t0.Load<float4>(min(v20071 | 352u, v20024) + v20023);
                                                                    float4 v20241 = t0.Load<float4>(min(v20071 | 384u, v20024) + v20023);
                                                                    p20247 = 0u; p20248 = 1u; p20249 = v20188;
                                                                    [loop] while (true) { // 20246
                                                                        [branch] if (p20248 == 6u) { // 20246
                                                                            p20284 = v20234.x; p20285 = v20234.w; p20286 = v20234.z; p20287 = v20234.y;
                                                                        } else {
                                                                            bool v20254 = p20248 == 1u;
                                                                            bool v20259 = p20248 == 2u;
                                                                            bool v20264 = p20248 == 3u;
                                                                            bool v20269 = p20248 == 4u;
                                                                            bool v20274 = p20248 == 5u;
                                                                            p20284 = select(v20274, v20227.x, select(v20269, v20220.x, select(v20264, v20213.x, select(v20259, v20206.x, select(v20254, v20199.x, v20175.x)))));
                                                                            p20285 = select(v20274, v20227.w, select(v20269, v20220.w, select(v20264, v20213.w, select(v20259, v20206.w, select(v20254, v20199.w, v20175.w)))));
                                                                            p20286 = select(v20274, v20227.z, select(v20269, v20220.z, select(v20264, v20213.z, select(v20259, v20206.z, select(v20254, v20199.z, v20175.z)))));
                                                                            p20287 = select(v20274, v20227.y, select(v20269, v20220.y, select(v20264, v20213.y, select(v20259, v20206.y, select(v20254, v20199.y, v20175.y)))));
                                                                        }
                                                                        bool v20288 = p20248 == 7u;
                                                                        uint v20294 = p20248 + 1u;
                                                                        float v20299 = saturate(mad(v20184, select(v20288, v20241.z, p20286), mad(v20182, select(v20288, v20241.x, p20284), v20180 * select(v20288, v20241.y, p20287))) + select(v20288, v20241.w, p20285));
                                                                        v20301 = (v20299 * v20299) * p20249;
                                                                        uint v20302 = p20247 + 1u;
                                                                        [branch] if (or(v20294 >= v20171, v20302 >= 4096u)) { // 20283
                                                                            break;
                                                                        } else {
                                                                            p20247 = v20302; p20248 = v20294; p20249 = v20301;
                                                                        }
                                                                    }
                                                                    p20309 = v20301;
                                                                }
                                                            }
                                                            float v20311 = t0.Load<float>(v20151);
                                                            p20321 = v20158 * select((1u & (asuint(v20311) >> 27u)) == 1u, 1.0 - p20309, p20309);
                                                        }
                                                        float v20322 = t0.Load<float>(v20080);
                                                        p20336 = (f16tof32(32736u & (asuint(v20322) >> 17u)) * p20321) * saturate((1.0 / v20025) * f16tof32(asuint(v20089.w)));
                                                    }
                                                    float v20340 = t0.Load<float>(min((v20071 + 24u) + v20022, 0x7fffffc0u));
                                                    uint v20343 = asuint(v20340) >> 30u;
                                                    [branch] if (or(0.0 < p20336, 0.0 > p20336)) { // 20335
                                                        float v20551, v20552, p20855, p20549, p20550;
                                                        float v20353 = f16tof32(asuint(v20089.w));
                                                        float v20354 = v20353 * v20353;
                                                        float v20357 = mad(v20106, v20132, mad(v20102, v20130, v20101 * v20131));
                                                        float2 v20360 = t0.Load<float2>(min((v20071 + 56u) + v20022, 0x7fffffc0u));
                                                        float2 v20366 = t0.Load<float2>(min((v20071 + 88u) + v20022, 0x7fffffc0u));
                                                        float v20371 = f16tof32(asuint(v20360.y) & 65535u);
                                                        [branch] if (v20343 != 1u) { // 20349
                                                            [branch] if (v20343 != 0u) { // 20468
                                                                [branch] if (v20343 != 2u) { // 20493
                                                                    float p20853;
                                                                    [branch] if ((-0.0) > v20357) { // 20553
                                                                        float v20563 = -v20102;
                                                                        float v20573 = -v20106;
                                                                        float v20574 = mad(v20573, v20135, mad(v20563, v20134, -(v20101 * v20133)));
                                                                        float v20575 = mad(v20573, v20147, mad(v20563, v20143, -(v20101 * v20145)));
                                                                        bool v20580 = 0.0 <= v20574;
                                                                        float v20581 = -v20575;
                                                                        float v20582 = -v20101;
                                                                        float v20587 = mad(v20133, v20114, -(v20145 * v20118));
                                                                        float v20591 = mad(v20134, v20114, -(v20143 * v20118));
                                                                        float v20593 = mad(v20135, v20114, -(v20147 * v20118));
                                                                        float v20595 = v20587 + v20101;
                                                                        float v20596 = -select(v20580, v20114, -v20114);
                                                                        float v20597 = mad(v20596, v20133, mad(v20581, v20145, v20582));
                                                                        float v20598 = mad(v20596, v20134, mad(v20581, v20143, v20563));
                                                                        float v20600 = mad(-v20145, v20118, mad(v20114, -v20133, v20101));
                                                                        float v20601 = mad(v20596, v20135, mad(v20581, v20147, v20573));
                                                                        float v20602 = v20591 + v20102;
                                                                        float v20606 = mad(-v20143, v20118, mad(v20114, -v20134, v20102));
                                                                        float v20609 = mad(-v20147, v20118, mad(v20114, -v20135, v20106));
                                                                        float v20611 = v20593 + v20106;
                                                                        bool v20614 = 0.0 <= v20575;
                                                                        float v20616 = mad(v20145, v20118, mad(v20133, v20114, v20101));
                                                                        float v20617 = v20102 - v20591;
                                                                        float v20618 = v20101 - v20587;
                                                                        float v20619 = mad(v20143, v20118, mad(v20134, v20114, v20102));
                                                                        float v20621 = rsqrt(max(mad(v20601, v20601, mad(v20598, v20598, v20597 * v20597)), 1.1754944e-38f));
                                                                        float v20622 = mad(v20147, v20118, mad(v20135, v20114, v20106));
                                                                        float v20623 = -v20574;
                                                                        float v20632 = -select(v20614, v20118, -v20118);
                                                                        float v20633 = mad(v20632, v20145, mad(v20623, v20133, v20582));
                                                                        float v20636 = mad(v20632, v20143, mad(v20623, v20134, v20563));
                                                                        float v20637 = mad(v20632, v20147, mad(v20623, v20135, v20573));
                                                                        float v20641 = rsqrt(max(mad(v20611, v20611, mad(v20602, v20602, v20595 * v20595)), 1.1754944e-38f));
                                                                        float v20643 = v20106 - v20593;
                                                                        float v20647 = rsqrt(max(mad(v20609, v20609, mad(v20606, v20606, v20600 * v20600)), 1.1754944e-38f));
                                                                        float4 v20649 = t0.Load<float4>(v20073);
                                                                        float4 v20652 = t0.Load<float4>(v20080);
                                                                        float v20656 = mad(v20621 * v20601, v20135, mad(v20621 * v20598, v20134, (v20621 * v20597) * v20133));
                                                                        float v20657 = v20641 * v20611;
                                                                        float v20659 = rsqrt(max(mad(v20622, v20622, mad(v20619, v20619, v20616 * v20616)), 1.1754944e-38f));
                                                                        float v20660 = v20641 * v20595;
                                                                        float v20661 = v20641 * v20602;
                                                                        float v20663 = v20647 * v20606;
                                                                        float v20664 = v20647 * v20609;
                                                                        float v20666 = v20647 * v20600;
                                                                        float v20668 = rsqrt(max(mad(v20637, v20637, mad(v20636, v20636, v20633 * v20633)), 1.1754944e-38f));
                                                                        float v20673 = v20659 * v20622;
                                                                        float v20675 = mad(v20661, v20664, -(v20657 * v20663));
                                                                        float v20677 = mad(v20657, v20666, -(v20660 * v20664));
                                                                        float v20679 = v20659 * v20619;
                                                                        float v20680 = v20659 * v20616;
                                                                        float v20684 = rsqrt(max(mad(v20643, v20643, mad(v20617, v20617, v20618 * v20618)), 1.1754944e-38f));
                                                                        float v20686 = mad(v20660, v20663, -(v20661 * v20666));
                                                                        float v20690 = mad(v20679, v20657, -(v20673 * v20661));
                                                                        float v20694 = mad(v20673, v20660, -(v20680 * v20657));
                                                                        float v20698 = v20684 * v20643;
                                                                        float v20699 = v20684 * v20618;
                                                                        float v20701 = rsqrt(max(mad(v20686, v20686, mad(v20677, v20677, v20675 * v20675)), 1.1754944e-38f));
                                                                        float v20702 = v20684 * v20617;
                                                                        float v20704 = mad(v20680, v20661, -(v20679 * v20660));
                                                                        float v20712 = v20701 * v20677;
                                                                        float v20714 = mad(v20702, v20673, -(v20698 * v20679));
                                                                        float v20716 = mad(v20698, v20680, -(v20699 * v20673));
                                                                        float v20719 = rsqrt(max(mad(v20704, v20704, mad(v20694, v20694, v20690 * v20690)), 1.1754944e-38f));
                                                                        float v20723 = mad(v20699, v20664, -(v20698 * v20666));
                                                                        float v20725 = mad(v20698, v20663, -(v20702 * v20664));
                                                                        float v20728 = mad(v20699, v20679, -(v20702 * v20680));
                                                                        float v20730 = v20701 * v20675;
                                                                        float v20732 = v20719 * v20690;
                                                                        float v20734 = mad(v20702, v20666, -(v20699 * v20663));
                                                                        float v20736 = v20719 * v20694;
                                                                        float v20741 = rsqrt(max(mad(v20728, v20728, mad(v20716, v20716, v20714 * v20714)), 1.1754944e-38f));
                                                                        float v20742 = v20701 * v20686;
                                                                        float v20744 = v20719 * v20704;
                                                                        float v20749 = rsqrt(max(mad(v20734, v20734, mad(v20723, v20723, v20725 * v20725)), 1.1754944e-38f));
                                                                        float v20750 = mad(v20668 * v20637, v20147, mad(v20668 * v20636, v20143, (v20668 * v20633) * v20145));
                                                                        float v20751 = mad(v20742, v20744, mad(v20712, v20736, v20730 * v20732));
                                                                        float v20752 = v20741 * v20714;
                                                                        float v20753 = v20741 * v20716;
                                                                        float v20754 = v20741 * v20728;
                                                                        float v20757 = abs(v20751);
                                                                        float v20761 = v20749 * v20725;
                                                                        float v20762 = v20749 * v20723;
                                                                        float v20765 = v20749 * v20734;
                                                                        float v20769 = mad(v20744, v20754, mad(v20736, v20753, v20732 * v20752));
                                                                        float v20770 = sqrt(1.0 - v20757);
                                                                        float v20774 = abs(v20769);
                                                                        float v20777 = mad(v20754, v20765, mad(v20753, v20762, v20752 * v20761));
                                                                        float v20778 = mad(v20765, v20742, mad(v20762, v20712, v20761 * v20730));
                                                                        float v20779 = mad(mad(mad(mad(mad(-0.0043601324, v20757, 0.019467467), v20757, -0.045130268), v20757, 0.08797309), v20757, -0.21453293), v20757, 1.5707964);
                                                                        float v20782 = f16tof32(asuint(v20649.w)) * v20125;
                                                                        float v20783 = abs(v20777);
                                                                        float v20785 = abs(v20778);
                                                                        float v20797 = sqrt(1.0 - v20774);
                                                                        float v20798 = mad(mad(mad(mad(mad(-0.0043601324, v20774, 0.019467467), v20774, -0.045130268), v20774, 0.08797309), v20774, -0.21453293), v20774, 1.5707964);
                                                                        float v20801 = sqrt(1.0 - v20783);
                                                                        float v20805 = mad(mad(mad(mad(mad(-0.0043601324, v20783, 0.019467467), v20783, -0.045130268), v20783, 0.08797309), v20783, -0.21453293), v20783, 1.5707964);
                                                                        float v20809 = sqrt(1.0 - v20785);
                                                                        float v20820 = mad(mad(mad(mad(mad(-0.0043601324, v20785, 0.019467467), v20785, -0.045130268), v20785, 0.08797309), v20785, -0.21453293), v20785, 1.5707964);
                                                                        float v20825 = saturate(mad(select(v20580, -v20656, v20656), f16tof32(asuint(v20652.w)), f16tof32(asuint(v20652.w) >> 16u)));
                                                                        float v20830 = saturate(mad(select(v20614, -v20750, v20750), f16tof32(asuint(v20089.z)), f16tof32(asuint(v20089.z) >> 16u)));
                                                                        float v20844 = (saturate(mad(-v20782, v20782, 1.0)) * v20825) * v20830;
                                                                        p20853 = (((((v20366.x * p20336) * saturate(mad(v20125, v20371, v20360.x))) * mad(-2.0, v20825, 3.0)) * mad(v20830, -2.0, 3.0)) * (v20844 * v20844)) * max(0.0, ((((-6.2831855) + select((-0.0) > v20751, v20779 * v20770, mad(-v20779, v20770, 3.1415927))) + select((-0.0) > v20769, v20798 * v20797, mad(-v20798, v20797, 3.1415927))) + select((-0.0) > v20777, v20805 * v20801, mad(-v20805, v20801, 3.1415927))) + select((-0.0) > v20778, v20820 * v20809, mad(-v20820, v20809, 3.1415927)));
                                                                    } else {
                                                                        p20853 = 0.0;
                                                                    }
                                                                    p20855 = p20853;
                                                                } else {
                                                                    float4 v20496 = t0.Load<float4>(v20073);
                                                                    float v20503 = v20118 * v20131;
                                                                    float v20504 = v20118 * v20130;
                                                                    float v20505 = v20118 * v20132;
                                                                    float v20509 = -(0.5 * v20118);
                                                                    float v20510 = mad(v20131, v20509, v20496.y);
                                                                    float v20511 = mad(v20130, v20509, v20496.x);
                                                                    float v20512 = mad(v20132, v20509, v20496.z);
                                                                    float v20521 = mad(v19915 - v20512, v20505, mad(v19925 - v20511, v20504, (v19926 - v20510) * v20503));
                                                                    float v20525 = saturate(select(v20521 == 0.0, 0.0, v20521 * (1.0 / mad(v20505, v20505, mad(v20504, v20504, v20503 * v20503)))));
                                                                    float v20526 = mad(v20525, v20503, v20510 - v19926);
                                                                    float v20528 = mad(v20525, v20504, v20511 - v19925);
                                                                    float v20530 = mad(v20525, v20505, v20512 - v19915);
                                                                    float v20532 = mad(v20530, v20530, mad(v20528, v20528, v20526 * v20526));
                                                                    float v20534 = v20532 * f16tof32(asuint(v20496.w));
                                                                    float v20540 = saturate(mad(-v20534, v20534, 1.0));
                                                                    p20549 = ((v20540 * v20540) * p20336) * saturate(mad(v20371, v20532, v20360.x)); p20550 = select(v20354 == 0.0, 0.0, v20354 * (1.0 / (v20532 + v20020)));
                                                                    v20551 = v20366.x * p20550;
                                                                    v20552 = v20551 * p20549;
                                                                    p20855 = v20552;
                                                                }
                                                            } else {
                                                                float v20474 = t0.Load<float>(min((v20071 + 12u) + v20022, 0x7fffffc0u));
                                                                float v20485 = f16tof32(asuint(v20474)) * v20125;
                                                                float v20488 = saturate(mad(-v20485, v20485, 1.0));
                                                                p20855 = (v20366.x * select(v20354 == 0.0, 0.0, (1.0 / (v20125 + v20020)) * v20354)) * (((v20488 * v20488) * p20336) * saturate(mad(v20125, v20371, v20360.x)));
                                                            }
                                                        } else {
                                                            float4 v20373 = t0.Load<float4>(v20073);
                                                            float4 v20376 = t0.Load<float4>(v20080);
                                                            float v20383 = mad(v20130, v20357, -v20102);
                                                            float v20386 = mad(v20132, v20357, -v20106);
                                                            float v20389 = f16tof32(asuint(v20373.w)) * v20125;
                                                            float v20391 = mad(v20131, v20357, -v20101);
                                                            float v20394 = saturate(mad(-v20389, v20389, 1.0));
                                                            float2 v20405 = t0.Load<float2>(min((v20071 + 64u) + v20022, 0x7fffffc0u));
                                                            float v20420 = saturate(mad(saturate(mad(-v20132, v20129 * v20106, mad(v20130, -(v20129 * v20102), -(v20131 * (v20129 * v20101))))), f16tof32(asuint(v20376.w)), f16tof32(asuint(v20376.w) >> 16u)));
                                                            float v20421 = v20420 * v20420;
                                                            float v20422 = -v20420;
                                                            float v20429 = f16tof32(asuint(v20405.y) >> 16u);
                                                            float v20435 = 0.003921569 * ((float)(asuint(v20405.x) >> 24u));
                                                            float v20441 = mad(v20435, v20131, v20101);
                                                            float v20442 = mad(v20435, v20130, v20102);
                                                            float v20443 = mad(v20435, v20132, v20106);
                                                            float v20449 = saturate(max(0.0, (-v20357) + (-f16tof32(asuint(v20366.y) >> 16u))) * f16tof32(asuint(v20366.y)));
                                                            float v20459 = saturate(mad((v20449 * v20449) * (f16tof32(asuint(v20405.y)) + (-v20429)), mad(v20449, -2.0, 3.0), v20429) * sqrt(mad(v20386, v20386, mad(v20383, v20383, v20391 * v20391))));
                                                            p20549 = (((((v20394 * v20394) * p20336) * saturate(mad(v20125, v20371, v20360.x))) * v20420) * mad(v20421 * v20421, mad(v20422, v20420, mad(v20422, v20420, 3.0)), mad(v20420, v20422, v20420))) * mad(-(v20459 * v20459), mad(v20459, -2.0, 3.0), 1.0);
                                                            p20550 = select(v20354 == 0.0, 0.0, v20354 * (1.0 / ((v20354 + v20020) + mad(v20443, v20443, mad(v20442, v20442, v20441 * v20441)))));
                                                            v20551 = v20366.x * p20550;
                                                            v20552 = v20551 * p20549;
                                                            p20855 = v20552;
                                                        }
                                                        float v20856 = t0.Load<float>(v20080);
                                                        float4 v20862 = t3.Load<float4>(((asuint(v20856) & 511u) << 4u) + v20027);
                                                        p20871 = p20855; p20872 = v20862.z * v20862.w; p20873 = v20862.y * v20862.w; p20874 = v20862.x * v20862.w;
                                                    } else {
                                                        p20871 = 0.0; p20872 = 0.0; p20873 = 0.0; p20874 = 0.0;
                                                    }
                                                    bool v20875 = 0.0 < p20871;
                                                    float v20876 = 0.07957747 * p20871;
                                                    p20884 = select(v20875, mad(v20876, p20872, p20059), p20059); p20885 = select(v20875, mad(v20876, p20873, p20060), p20060);
                                                    p20886 = select(v20875, mad(v20876, p20874, p20061), p20061);
                                                } else {
                                                    p20884 = p20059; p20885 = p20060; p20886 = p20061;
                                                }
                                                [branch] if (asuint(p20062) == v20065) { // 20883
                                                    break;
                                                } else {
                                                    uint v20890 = p20058 + 1u;
                                                    [branch] if (v20890 < 4096u) { // 20889
                                                        p20058 = v20890; p20059 = p20884; p20060 = p20885; p20061 = p20886; p20062 = asfloat(v20065 ^ asuint(p20062));
                                                    } else {
                                                        return;
                                                    }
                                                }
                                            }
                                            p20896 = p20884; p20897 = p20885; p20898 = p20886;
                                        }
                                        uint v20899 = p20029 + 1u;
                                        [branch] if (v20899 == 8u) { // 20895
                                            break;
                                        } else {
                                            p20029 = v20899; p20030 = p20896; p20031 = p20897; p20032 = p20898;
                                        }
                                    }
                                    p20904 = p20896; p20905 = p20897; p20906 = p20898;
                                } else {
                                    p20904 = 0.0; p20905 = 0.0; p20906 = 0.0;
                                }
                            } else {
                                p20904 = 0.0; p20905 = 0.0; p20906 = 0.0;
                            }
                            float v20908 = min(150.0, select(v638, select(v17609, min(v17612, v17621), v17612), max(0.0001, v17612 - v17621)));
                            float v20920 = exp2(((-1.442695) * v19918) * v20908);
                            float v20925 = exp2(((-1.442695) * v19921) * v20908);
                            float v20930 = exp2(((-1.442695) * v19924) * v20908);
                            float v20936 = (select(p19911 == 0.0, 0.0, p19911 * (1.0 / v19918)) * p20906) * saturate(1.0 - v20920);
                            float v20939 = (select(p19910 == 0.0, 0.0, p19910 * (1.0 / v19921)) * p20905) * saturate(1.0 - v20925);
                            float v20940 = (select(p19909 == 0.0, 0.0, p19909 * (1.0 / v19924)) * p20904) * saturate(1.0 - v20930);
                            [branch] if (v17065) { // 20903
                                p20966 = v20930; p20968 = v20925; p20969 = v20920;
                            } else {
                                float v20943 = v476 * (-1.0);
                                float v20946 = mad(-1.3225, mad(-v20943, v20943, 1.0), 1.0);
                                float v20952 = select(0.0 <= v20946, mad(-1.15, v476, mad(1.15, v20943, sqrt(v20946)) * (-1.0)), 0.0);
                                float v20956 = select(or(0.0 < v20952, 0.0 > v20952), 1.0, 0.0);
                                bool v20958 = v20956 == 0.0;
                                p20966 = select(v20958, 0.0, v20956 * v20930); p20968 = select(v20958, 0.0, v20956 * v20925); p20969 = select(v20958, 0.0, v20956 * v20920);
                            }
                            float v20970 = -v476;
                            float v20974 = 1.0 - max(0.0001, select(v20970 == 0.0, 0.0, v20970));
                            float v20975 = v20974 * v20974;
                            float v20978 = mad((v20975 * v20975) * v20974, -0.98, 0.98);
                            bool v20982 = v20978 == 0.0;
                            p20999 = p20966; p21000 = select(v638, v20940, select(or(v20982, v20940 == 0.0), 0.0, v20978 * v20940)); p21002 = p20968; p21003 = p20969;
                            p21004 = select(v638, v20936, select(or(v20982, v20936 == 0.0), 0.0, v20978 * v20936));
                            p21005 = select(v638, v20939, select(or(v20982, v20939 == 0.0), 0.0, v20978 * v20939));
                        } else {
                            p20999 = 1.0; p21000 = 0.0; p21002 = 1.0; p21003 = 1.0; p21004 = 0.0; p21005 = 0.0;
                        }
                        float v21015 = select(p19676 == 0.0, 0.0, p21003 * p19676);
                        float v21018 = select(p19673 == 0.0, 0.0, p20999 * p19673);
                        float v21019 = select(v638, mad(p21003, p19678, p21004), mad(p21004, p19676, p19678));
                        float v21020 = select(v638, mad(p20999, p19674, p21000), mad(p21000, p19673, p19674));
                        float v21021 = select(v638, mad(p21002, p19677, p21005), mad(p21005, p19675, p19677));
                        float v21024 = select(p19675 == 0.0, 0.0, p21002 * p19675);
                        [branch] if (v17065) { // 20998
                            float2 v21028 = t2.Load<float2>(600u + v222);
                            float v21031 = v17064 - v21028.y;
                            float v21032 = v17063 - v21028.x;
                            [branch] if (0.0 < saturate(((sqrt(mad(v21032, v21032, mad(v21031, v21031, v17078))) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z))) { // 21026
                                float v21045 = abs(v458);
                                float v21046 = abs(v465);
                                float v21047 = abs(v476);
                                bool v21050 = and(v21047 >= v21045, v21047 >= v21046);
                                bool v21051 = v21046 >= v21045;
                                bool v21055 = v465 < 0.0;
                                float v21056 = -v465;
                                float v21057 = -v476;
                                bool v21062 = v458 < 0.0;
                                float v21069 = 1.0 / abs(select(v21050, v476, select(v21051, v465, v458)) * 2.0);
                                float v21082 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                float v21084 = mad((select(v21050, -v458, select(v21051, v458, select(v21062, v476, v21057))) * v21069) + 1.5, 2.0, -3.0);
                                float v21085 = mad((select(v21050, v21056, select(v21051, select(v21055, v21057, v476), v21056)) * v21069) + 1.5, 2.0, -3.0);
                                float v21086 = -v21084;
                                float v21087 = -v21085;
                                uint v21088 = (uint)select(v21050, 5.0, select(v21051, select(v21055, 3.0, 2.0), select(v21062, 1.0, 0.0)));
                                bool v21089 = v21088 == 1u;
                                bool v21091 = v21088 == 2u;
                                bool v21092 = v21088 == 3u;
                                bool v21094 = v21088 == 4u;
                                bool v21097 = v21088 == 5u;
                                float v21098 = select(v21097, v21086, select(or(v21094, or(v21092, v21091)), v21084, select(v21089, -1.0, 1.0)));
                                float v21102 = select(or(v21097, v21094), v21087, select(v21092, -1.0, select(v21091, 1.0, v21087)));
                                float v21107 = select(v21097, -1.0, select(v21094, 1.0, select(v21092, v21087, select(v21091, v21085, select(v21089, v21084, v21086)))));
                                float4 v21108 = t26.SampleLevel(s2, float3(v21098, v21102, v21107), 0.0);
                                float4 v21112 = t27.SampleLevel(s2, float3(v21098, v21102, v21107), 0.0);
                                p21126 = mad(v21112.x, v21019, v21082 * v21108.x); p21127 = v21112.z * v21018; p21128 = v21112.x * v21015; p21129 = v21112.y * v21024;
                                p21130 = mad(v21112.z, v21020, v21082 * v21108.z); p21131 = mad(v21112.y, v21021, v21082 * v21108.y);
                            } else {
                                p21126 = v21019; p21127 = v21018; p21128 = v21015; p21129 = v21024; p21130 = v21020; p21131 = v21021;
                            }
                        } else {
                            p21126 = v21019; p21127 = v21018; p21128 = v21015; p21129 = v21024; p21130 = v21020; p21131 = v21021;
                        }
                        p21139 = mad(p21128, p17596, p21126); p21140 = mad(p21129, p17597, p21131); p21141 = mad(p21127, p17598, p21130);
                    }
                    float3 v21147 = r131.Load<float3>(328u + ((v36.x >> 4u) & 12u));
                    float v21154 = select(v273, 1.0, 0.0);
                    float v21158 = mad(v21147.x + (-1.0), v21154, 1.0) * p21139;
                    float v21160 = mad(v21147.z + (-1.0), v21154, 1.0) * p21141;
                    float v21161 = mad(v21147.y + (-1.0), v21154, 1.0) * p21140;
                    [branch] if (select(v17065, v638, true)) { // 21138
                        p21690 = v21160; p21691 = v21158; p21692 = v21161;
                    } else {
                        float p21301, p21306, p21307, p21669, p21670, p21671;
                        float v21164 = 10000.0 - asfloat(v231.z);
                        float v21165 = 10000.0 - asfloat(v231.x);
                        float v21166 = 10000.0 - asfloat(v231.y);
                        float v21167 = asfloat(v17066.z) + v21164;
                        float v21168 = v21167 * v21167;
                        bool v21169 = (-0.0) < v476;
                        [branch] if (v21169) { // 21163
                            float v21173 = max(0.0, v21164);
                            float v21176 = select(v21173 == 0.0, 0.0, v21173 * (1.0 / v476));
                            uint v21178 = v36.x & 12u;
                            float2 v21180 = r129.Load<float2>(1772u + v21178);
                            float2 v21184 = r129.Load<float2>(1760u + v21178);
                            float4 v21190 = t32.SampleLevel(s2, float2(mad(v21184.x, mad(v21176, v458, v21165), v21180.x), mad(v21184.y, mad(v21176, v465, v21166), v21180.y)), 0.0);
                            float2 v21195 = t2.Load<float2>(600u + v222);
                            float v21201 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                            float v21203 = v21166 - v21195.y;
                            float v21204 = v21165 - v21195.x;
                            float v21215 = v21201 * v21190.x;
                            float v21217 = v21201 * v21190.y;
                            float v21219 = v21201 * v21190.z;
                            [branch] if (0.0 >= saturate(((sqrt(mad(v21204, v21204, mad(v21203, v21203, v21168))) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z))) { // 21171
                                p21301 = v21219; p21306 = v21217; p21307 = v21215;
                            } else {
                                float v21221 = -v476;
                                float v21222 = abs(v458);
                                float v21223 = abs(v465);
                                float v21224 = abs(v476);
                                bool v21227 = and(v21224 >= v21222, v21224 >= v21223);
                                bool v21228 = v21223 >= v21222;
                                bool v21232 = v465 < 0.0;
                                float v21233 = -v465;
                                float v21238 = 1.0 / abs(select(v21227, v21221, select(v21228, v465, v458)) * 2.0);
                                bool v21239 = v21221 < 0.0;
                                bool v21240 = v458 < 0.0;
                                float v21255 = mad((select(v21227, select(v21239, -v458, v458), select(v21228, v458, select(v21240, v21221, v476))) * v21238) + 1.5, 2.0, -3.0);
                                float v21256 = mad((select(v21227, v21233, select(v21228, select(v21232, v476, v21221), v21233)) * v21238) + 1.5, 2.0, -3.0);
                                float v21257 = -v21255;
                                float v21258 = -v21256;
                                uint v21259 = (uint)select(v21227, select(v21239, 5.0, 4.0), select(v21228, select(v21232, 3.0, 2.0), select(v21240, 1.0, 0.0)));
                                bool v21260 = v21259 == 1u;
                                bool v21262 = v21259 == 2u;
                                bool v21263 = v21259 == 3u;
                                bool v21265 = v21259 == 4u;
                                bool v21268 = v21259 == 5u;
                                float v21269 = select(v21268, v21257, select(or(v21265, or(v21263, v21262)), v21255, select(v21260, -1.0, 1.0)));
                                float v21273 = select(or(v21268, v21265), v21258, select(v21263, -1.0, select(v21262, 1.0, v21258)));
                                float v21278 = select(v21268, -1.0, select(v21265, 1.0, select(v21263, v21258, select(v21262, v21256, select(v21260, v21255, v21257)))));
                                float4 v21279 = t26.SampleLevel(s2, float3(v21269, v21273, v21278), 0.0);
                                float4 v21283 = t27.SampleLevel(s2, float3(v21269, v21273, v21278), 0.0);
                                p21301 = mad(v21283.z, v21219, v21201 * v21279.z); p21306 = mad(v21283.y, v21217, v21201 * v21279.y); p21307 = mad(v21283.x, v21215, v21201 * v21279.x);
                            }
                        }
                        [branch] if (v21169) { // 21297
                            p21669 = p21301; p21670 = p21306; p21671 = p21307;
                        } else {
                            float p21553, p21554, p21555, p21642, p21643, p21644;
                            float2 v21310 = t2.Load<float2>(600u + v222);
                            float v21313 = v21166 - v21310.y;
                            float v21314 = v21165 - v21310.x;
                            bool v21324 = 0.0 < saturate(((sqrt(mad(v21314, v21314, mad(v21313, v21313, v21168))) - asfloat(v17066.z)) - asfloat(v17069.x)) * asfloat(v17069.z));
                            float v21325 = select(v21324, 0.0, 1.0);
                            [branch] if (0.0 >= v21325) { // 21308
                                p21553 = 0.0; p21554 = 0.0; p21555 = 0.0;
                            } else {
                                float p21545, p21546, p21547;
                                uint4 v21328 = b129[173u];
                                uint4 v21330 = b129[174u];
                                float v21332 = (float)v21328.w;
                                float v21334 = 1.0 / v21332;
                                [branch] if (10000.0 > (asfloat(v21330.x) * mad(v21334, 0.5, 1.0))) { // 21327
                                    p21545 = 0.0; p21546 = 0.0; p21547 = 0.0;
                                } else {
                                    float p21374;
                                    [branch] if ((((asuint(v21332) >> 23u) & 255u) - 1u) <= 250u) { // 21340
                                        uint v21347 = (asuint(v21332) & 0x7fffffu) | 0x800000u;
                                        uint v21361 = asuint(v21334) - ((uint)(int)round(((float)(int)(v21347 * ((asuint(v21334) & 0x7fffffu) | 0x800000u))) * ((asfloat(asuint(v21334) & 0x7fffffffu) * asfloat(asuint(v21332) & 0x7f800000u)) * (1.1920929e-07f))));
                                        uint v21365 = (v21347 * ((v21361 & 0x7fffffu) | 0x800000u)) << 1u;
                                        p21374 = asfloat((v21361 - select((int)v21365 > (int)v21347, 1u, 0u)) + select((int)v21365 < (int)(0u - v21347), 1u, 0u));
                                    } else {
                                        p21374 = v21334;
                                    }
                                    float v21377 = 0.5 * v448;
                                    float v21378 = 1.0 / asfloat(v21330.x);
                                    uint v21381 = (uint)((4.2949668e+09f) * p21374);
                                    float v21382 = mad(v21332, mad(v21165, v21378, 1.0), -0.5);
                                    float v21386 = mad(v21332, mad(v21166, v21378, 1.0), -0.5);
                                    uint v21392 = WaveReadLaneFirst((uint)(int)v21382);
                                    uint v21394 = (uint)(int)v21386;
                                    uint64_t v21398 = (uint64_t)(v21381 + ((uint)((((uint64_t)v21381) * ((uint64_t)((0u - v21328.w) * v21381))) >> 32)));
                                    float v21402 = frac(v21382);
                                    float v21404 = select(v21402 >= 1.0, 0.99999994, v21402);
                                    uint v21407 = v21392 - (((uint)((((uint64_t)v21392) * v21398) >> 32)) * v21328.w);
                                    uint v21413 = select(v21328.w <= v21407, v21407 - v21328.w, v21407);
                                    uint v21422 = v21394 - (((uint)((((uint64_t)v21394) * v21398) >> 32)) * v21328.w);
                                    uint4 v21423 = b129[177u];
                                    uint v21429 = select(v21328.w <= v21422, v21422 - v21328.w, v21422);
                                    float v21433 = 1.0 / ((abs(v458) + (-v476)) + abs(v465));
                                    uint v21435 = v21392 + 1u;
                                    float v21441 = frac(v21386);
                                    float v21443 = select(v21441 >= 1.0, 0.99999994, v21441);
                                    float v21445 = 1.0 - v21404;
                                    uint v21446 = v21435 - (((uint)((((uint64_t)v21435) * v21398) >> 32)) * v21328.w);
                                    uint v21450 = select(v21328.w <= v21446, v21446 - v21328.w, v21446);
                                    float v21453 = (float)v21423.x;
                                    uint v21457 = v21394 + 1u;
                                    float v21462 = mad(v21377 * (v463 + v455), v21433, 0.5) * v21453;
                                    float v21464 = mad(v21377 * (v455 - v463), v21433, 0.5) * v21453;
                                    float v21465 = (-0.5) + v21453;
                                    uint v21468 = v21457 - (((uint)((((uint64_t)v21457) * v21398) >> 32)) * v21328.w);
                                    float v21469 = 1.0 / ((float)(v21423.x * v21328.w));
                                    float v21473 = max(min(v21464, 0.5), min(max(v21464, 0.5), v21465));
                                    float v21477 = max(min(v21462, 0.5), min(max(v21462, 0.5), v21465));
                                    uint v21481 = select(v21328.w <= v21468, v21468 - v21328.w, v21468);
                                    float v21482 = mad(v21453, (float)(int)select(v21328.w <= v21413, v21413 - v21328.w, v21413), v21477);
                                    float v21483 = mad(v21453, (float)(int)select(v21328.w <= v21429, v21429 - v21328.w, v21429), v21473);
                                    float v21486 = mad(v21453, (float)(int)select(v21328.w <= v21450, v21450 - v21328.w, v21450), v21477);
                                    float v21490 = select(v21482 == 0.0, 0.0, v21482 * v21469);
                                    float v21494 = select(v21483 == 0.0, 0.0, v21483 * v21469);
                                    float v21495 = mad(v21453, (float)(int)select(v21328.w <= v21481, v21481 - v21328.w, v21481), v21473);
                                    float v21498 = select(v21486 == 0.0, 0.0, v21486 * v21469);
                                    float4 v21499 = t19.SampleLevel(s2, float2(v21490, v21494), 0.0);
                                    float v21503 = 1.0 - v21443;
                                    float v21507 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                    float v21511 = select(v21495 == 0.0, 0.0, v21495 * v21469);
                                    float4 v21512 = t19.SampleLevel(s2, float2(v21498, v21494), 0.0);
                                    float v21516 = v21503 * v21445;
                                    float v21517 = v21503 * v21404;
                                    float4 v21518 = t19.SampleLevel(s2, float2(v21490, v21511), 0.0);
                                    float4 v21522 = t19.SampleLevel(s2, float2(v21498, v21511), 0.0);
                                    float v21526 = v21445 * v21443;
                                    float v21533 = v21443 * v21404;
                                    p21545 = v21507 * mad(v21522.z, v21533, mad(v21518.z, v21526, mad(v21512.z, v21517, v21499.z * v21516)));
                                    p21546 = v21507 * mad(v21522.x, v21533, mad(v21518.x, v21526, mad(v21512.x, v21517, v21499.x * v21516)));
                                    p21547 = v21507 * mad(v21522.y, v21533, mad(v21518.y, v21526, mad(v21512.y, v21517, v21499.y * v21516)));
                                }
                                p21553 = p21547 * v21325; p21554 = p21546 * v21325; p21555 = p21545 * v21325;
                            }
                            float v21562 = select(or(and(0.0 == p21555, and(0.0 == p21553, 0.0 == p21554)), v21324), 0.0, 1.0);
                            [branch] if (1.0 > v21562) { // 21552
                                float v21566 = -v476;
                                float v21567 = abs(v458);
                                float v21568 = abs(v465);
                                float v21569 = abs(v476);
                                bool v21572 = and(v21569 >= v21567, v21569 >= v21568);
                                bool v21573 = v21568 >= v21567;
                                bool v21577 = v465 < 0.0;
                                float v21578 = -v465;
                                bool v21582 = v21566 < 0.0;
                                bool v21583 = v458 < 0.0;
                                float v21595 = 1.0 / abs(select(v21572, v21566, select(v21573, v465, v458)) * 2.0);
                                float v21596 = 1.0 - v21562;
                                float v21604 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                                float v21606 = mad((select(v21572, select(v21582, -v458, v458), select(v21573, v458, select(v21583, v21566, v476))) * v21595) + 1.5, 2.0, -3.0);
                                float v21607 = mad((select(v21572, v21578, select(v21573, select(v21577, v476, v21566), v21578)) * v21595) + 1.5, 2.0, -3.0);
                                float v21608 = -v21606;
                                float v21609 = -v21607;
                                uint v21610 = (uint)select(v21572, select(v21582, 5.0, 4.0), select(v21573, select(v21577, 3.0, 2.0), select(v21583, 1.0, 0.0)));
                                bool v21611 = v21610 == 1u;
                                bool v21613 = v21610 == 2u;
                                bool v21614 = v21610 == 3u;
                                bool v21616 = v21610 == 4u;
                                bool v21619 = v21610 == 5u;
                                float4 v21630 = t33.SampleLevel(s2, float3(select(v21619, v21608, select(or(v21616, or(v21614, v21613)), v21606, select(v21611, -1.0, 1.0))), select(or(v21619, v21616), v21609, select(v21614, -1.0, select(v21613, 1.0, v21609))), select(v21619, -1.0, select(v21616, 1.0, select(v21614, v21609, select(v21613, v21607, select(v21611, v21606, v21608)))))), 0.0);
                                p21642 = mad(v21604, v21630.y * v21596, p21553); p21643 = mad(v21604, v21630.x * v21596, p21554); p21644 = mad(v21604, v21630.z * v21596, p21555);
                            } else {
                                p21642 = p21553; p21643 = p21554; p21644 = p21555;
                            }
                            float3 v21647 = t2.Load<float3>(1824u + v222);
                            uint v21652 = 0x7fffffffu & asuint(1.0 / v21647.x);
                            float v21658 = mad(saturate(17320.508 * asfloat(select(v21652 == 0x7f800000u, v21652, asuint(1.0 / v21647.x)))), 1.0 - v17074, v17074);
                            p21669 = v21647.z * (v21658 * p21644); p21670 = v21647.z * (v21658 * p21642); p21671 = v21647.z * (v21658 * p21643);
                        }
                        float v21680 = 1.0 - min(max(-v476, 0.0001), 1.0);
                        float v21681 = v21680 * v21680;
                        float v21684 = mad((v21681 * v21681) * v21680, 0.98, 0.02);
                        p21690 = mad(v21684, p21669 - v21160, v21160); p21691 = mad(v21684, p21671 - v21158, v21158); p21692 = mad(v21684, p21670 - v21161, v21161);
                    }
                    p21704 = (p678 * p580) * p21690; p21705 = (p678 * p581) * p21691; p21706 = (p678 * p579) * p21692;
                }
                float v21712 = mad(0.0721, p21704, mad(0.2125, p21705, 0.7154 * p21706));
                float4 v21713 = t46.Load(uint3(v417, v418, 0u));
                float4 v21717 = t39.Load(uint3(0u, 0u, 0u));
                float v21722 = r128.Load<float>(8u + ((v36.x << 2u) & 12u));
                uint4 v21724 = b132[33u];
                float v21732 = mad(0.0721, v21722 * v21713.z, mad(0.2125, v21722 * v21713.x, 0.7154 * (v21722 * v21713.y)));
                p21747 = select(asfloat(v21724.w) <= ((abs(v21712 - v21732) * abs(v21717.x)) * (1.0 / max(max(0.01, v21712 * v21717.x), v21732 * v21717.x))), 0xffffffffu, 0u);
            } else {
                p21747 = 0u;
            }
        } else {
            p21747 = 0u;
        }
        [branch] if (0xffffffffu == p21747) { // 21746
            uint p21786;
            uint v21751 = WaveGetLaneIndex();
            uint4 v21754 = WaveActiveBallot(true);
            [branch] if (firstbitlow(v21754.x) == v21751) { // 21750
                uint p21781;
                uint v21762 = countbits(v21754.x);
                uint v21763 = WaveActiveSum(v21762);
                uint v21764 = WaveGetLaneIndex();
                uint4 v21765 = WaveActiveBallot(true);
                [branch] if (firstbitlow(v21765.x) == v21764) { // 21761
                    RWByteAddressBuffer h21778 = ResourceDescriptorHeap[asuint(v16) & 0xfffffffu];
                    uint v21779; h21778.InterlockedAdd(72u + select((asuint(v16) >> 31u) != 0u, asuint(v16) << 4u, (asuint(v16) >> 26u) & 12u), v21763, v21779);
                    p21781 = v21779;
                } else {
                    p21781 = 0u;
                }
                uint v21782 = WaveReadLaneFirst(p21781);
                uint v21783 = WavePrefixSum(v21762);
                p21786 = v21782 + v21783;
            } else {
                p21786 = 0u;
            }
            uint v21788 = WaveReadLaneFirst(p21786);
            u1[min(v21788 + countbits(v21754.x & ((1u << v21751) - 1u)), 0x7ffffffu)] = float4(asfloat(((asuint(v172.x) - (v191 * v177.y)) & 0xfffffffu) | (v191 << 29u)), asfloat(v207), asfloat(((asuint(v172.x) - (v191 * v177.y)) & 0xfffffffu) | (v191 << 29u)), asfloat(((asuint(v172.x) - (v191 * v177.y)) & 0xfffffffu) | (v191 << 29u)));
            u0[v171] = float4(asfloat(0xffffffffu), asfloat(0xffffffffu), asfloat(0xffffffffu), asfloat(0xffffffffu));
            return;
        } else {
            return;
        }
    } else {
        return;
    }
}
