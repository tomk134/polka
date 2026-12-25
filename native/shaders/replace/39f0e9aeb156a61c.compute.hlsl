// CS_ScreenProbes_ActivateRays: which rays each screen probe shoots. A group (one wave of 32) is one probe: 32 basic rays spread around the normal, the light the four
// probes around got in the frame before as a list to draw from, the number of rays that follows from it, further layers of the probe on other pixels of
// its tile, then the rays 32..127 drawn from the list, the probe's count and the counter of its region.
// The numbers v../p.. are those of the pack's listing (the arithmetic was carried over by a tool and is kept word for word, "precise" where the compiler
// would otherwise put products or sums in another order). What is done in another way than in the original:
//  - no reading of the first lane for values that are the same in the whole group (430 places)
//  - the tries for the further layers side by side, a lane each, instead of one after the other by all lanes; the waves' marks then say which one is taken
//  - the grid that holds a pixel: a lane for each grid, one load each; the eight cells around: eight lanes, one test, instead of a chain of 111 thousand cases
//  - the four probes around: a lane of each quad reads one and hands it to the others; no branches around their loads
//  - the list's sums from registers; the draw from it by halving instead of one entry after the other; a row without a new ray repeats the last word
//  - the clearing stores at the end, where nothing waits for them
ByteAddressBuffer r128 : register(t128, space1);
ByteAddressBuffer r129 : register(t129, space1);
ByteAddressBuffer r130 : register(t130, space1);
ByteAddressBuffer r252 : register(t252, space1);
ByteAddressBuffer t0 : register(t0, space2);
ByteAddressBuffer t1 : register(t1, space2);
ByteAddressBuffer t2 : register(t2, space2);
ByteAddressBuffer t3 : register(t3, space2);
ByteAddressBuffer t4 : register(t4, space2);
Buffer<float4> t5 : register(t5, space2);
Texture2D<float4> t6 : register(t6, space2);
Texture2D<uint4> t7 : register(t7, space2);
Texture2D<uint4> t8 : register(t8, space2);
Texture2D<float4> t9 : register(t9, space2);
Texture2D<float4> t10 : register(t10, space2);
Texture2D<float4> t11 : register(t11, space2);
Texture2D<float4> t12 : register(t12, space2);
Texture2D<float4> t13 : register(t13, space2);
Texture2D<float4> t14 : register(t14, space2);
Texture2D<float4> t15 : register(t15, space2);
Texture2D<float4> t16 : register(t16, space2);
Buffer<float4> t17 : register(t17, space2);
Buffer<float4> t18 : register(t18, space2);
Texture2D<float4> t19 : register(t19, space2);
Texture2D<float4> t20 : register(t20, space2);
Texture2D<float4> t21 : register(t21, space2);
Texture2D<float4> t22 : register(t22, space2);
Texture2D<float4> t23 : register(t23, space2);
RWByteAddressBuffer u0 : register(u0, space2);
RWByteAddressBuffer u1 : register(u1, space2);
RWBuffer<float4> u2 : register(u2, space2);
RWBuffer<float4> u3 : register(u3, space2);
RWBuffer<float4> u4 : register(u4, space2);
cbuffer c_b0 : register(b0, space0) { uint4 b0[2]; };
cbuffer c_b128 : register(b128, space1) { uint4 b128[4096]; };
cbuffer c_b129 : register(b129, space1) { uint4 b129[4096]; };
cbuffer c_b130 : register(b130, space1) { uint4 b130[4096]; };
cbuffer c_b131 : register(b131, space1) { uint4 b131[4096]; };
SamplerState s0 : register(s0, space0);
SamplerState s1 : register(s1, space0);
groupshared uint lds[128];
// a product the compiler leaves where it stands
float mul_(float a, float b) { return mad(a, b, -0.0); }
static const uint kinds[32] = { 0u, 1u, 4u, 2u, 64u, 16u, 128u, 8u, 4096u, 512u, 16384u, 32768u, 98304u, 5u, 32769u, 98305u, 3u, 4097u, 12u, 44u, 10u, 1058u, 1570u, 576u, 32832u, 33280u, 135168u, 135184u, 262144u, 8224u, 0u, 0u };
// one of the eight cells around is inside the grid and has its bit clear: eight lanes look at one each
bool open_(Buffer<float4> cells, uint3 size, uint3 at, uint cascade) {
    const uint lane = WaveGetLaneIndex(); const uint3 c = at + uint3(lane & 1u, lane >> 1u & 1u, lane >> 2u & 1u);
    bool is = false;
    [branch] if (and(lane < 8u, all(c < size))) is = (asuint(cells[min(cascade * size.x * size.x * size.z + c.x * (size.z * size.x) + c.y * size.z + c.z, 0x7ffffffu)].x) & 0x20000000u) == 0u;
    return WaveActiveAnyTrue(is);
}

[WaveSize(32)] [numthreads(32,1,1)] void main(uint3 gid : SV_GroupID, uint gi : SV_GroupIndex) {
    uint to = 0u;
    uint4 v3 = b0[1u];
    uint v7 = gid.x;
    uint v9 = v7 + v3.z;
    uint v10 = WaveGetLaneIndex();
    uint v15 = min((v3.w >> 18u) & 12u, 0x7fffffc0u);
    uint v16 = 0x7fffffc0u - v15;
    uint v20 = min(v9 * 12u, v16) + v15;
    float3 v21 = u0.Load<float3>(v20);
    uint4 v30 = b128[31u];
    uint v35 = (v3.w << 2u) & 12u;
    uint v36 = 76u + v35;
    float2 v37 = r128.Load<float2>(v36);
    uint v40 = (asuint(v21.z));
    uint v41 = (asuint(v21.x));
    uint v42 = (asuint(v21.y));
    uint v52 = (v41 >> 13u) & 8191u;
    uint v53 = v41 & 8191u;
    float v59 = mad(0.003921569 * ((float)((v40 >> 8u) & 255u)), 2.0, -1.0);
    float v60 = mad(0.003921569 * ((float)(v40 & 255u)), 2.0, -1.0);
    float v61 = mad(0.003921569 * ((float)((v40 >> 16u) & 255u)), 2.0, -1.0);
    uint v62 = (v52 * 0x915f77f5u) + 0x3c6ef35fu;
    uint v68 = ((v62 * 0x915f77f5u) + (v53 * 0x915f77f5u)) + 0x3c6ef35fu;
    uint v71 = (v68 * 0x915f77f5u) + v62;
    float v73 = rsqrt(mad(v61, v61, mad(v60, v60, v59 * v59)));
    uint v74 = (v71 >> 16u) ^ v71;
    uint v78 = (v74 * 0x915f77f5u) + ((v68 >> 16u) ^ v68);
    float v80 = v61 * v73;
    float v81 = v60 * v73;
    float v82 = v59 * v73;
    uint v84 = (v78 * 0x915f77f5u) + v74;
    float v88 = select(v80 >= 0.0, 1.0, -1.0);
    float v91 = v88 * v81;
    float v93 = 1.0 / mad(v61, v73, v88);
    float v96 = select(v82 == 0.0, 0.0, v82 * v93);
    float v100 = v37.x * (0.5 + ((float)v53));
    float v101 = v96 * v81;
    float v102 = mad(select(v81 == 0.0, 0.0, v93 * v81), v91, -1.0);
    float v103 = v37.y * (0.5 + ((float)v52));
    float v105 = mad(v96, v82, -v88);
    float v106 = v88 * v101;
    uint v211 = (v84 >> 16u) ^ v84;
    uint v213 = v40 >> 24u;
    uint v214 = v41 >> 26u;
    to = 0u;
    [branch] if (!(!(asfloat(v42) >= 0.0))) { // 208
        uint p299, p310, p815, p11998, p12010;
        float p300, p301, p302, p303, p304, p305, p306, p307, p311, p312, p313, p314, p315, p316, p317, p318;
        float p519, p520, p521, p522, p523, p524, p525, p526, p554, p555, p556, p634, p727, p11994, p11995, p11996;
        float p11948, p11949, p11950, p11999, p12000, p12001, p12011, p12012, p12013, p12219, p12220, p12221, p12288, p12289, p12290;
        bool v218 = 0u == v10;
        uint v223 = reversebits(v10);
        uint4 v225 = b128[16u];
        float4 v227 = t20.Load(uint3(v53, v52, 0u));
        const float brighten = t21.Load(uint3(0u, 0u, 0u)).x, scale0 = r130.Load<float>((v3.w >> 2u) & 12u);
        uint v229 = v213 & 7u;
        bool v231 = (v213 & 3u) == 1u;
        bool v232 = v229 == 2u;
        float2 v235 = r128.Load<float2>(v36);
        float v239 = 0.03125 * (0.5 + ((float)v10));
        float v240 = (float)(v211 ^ v223);
        float v241 = (float)((v78 >> 16u) ^ (v78 & 65535u));
        uint v245 = (v3.w >> 28u) & 12u;
        uint v246 = min(v245, 0x7fffffc0u);
        uint v247 = 0x7fffffc0u - v246;
        float3 v249 = t0.Load<float3>(1796u + v245);
        const uint2 tile0 = uint2(v53, v52) / asuint(v249.z); const float near0 = t22.Load(uint3(tile0, 0u)).x, near1 = t23.Load(uint3(tile0, 0u)).x;
        float v257 = (1.5258789e-05f) * v241;
        float v260 = frac(mad(1.5258789e-05f, v241, v239));
        float v262 = select(v260 >= 1.0, 0.99999994, v260);
        float v264 = mad(2.3283064e-10f, v240, -trunc((2.3283064e-10f) * v240));
        float v265 = sqrt(v262);
        float v267 = (float)asuint(v249.x);
        float v270 = (v264 - round(v264)) * 6.2831855;
        float v272 = (float)asuint(v249.y);
        float v274 = cos(v270) * v265;
        float v276 = sqrt(1.0 - v262);
        float v277 = sin(v270) * v265;
        float v285 = mad(v276, v81, mad(v277, v101, v274 * v102));
        float v287 = mad(v276, v82, mad(v277, v105, v274 * v106));
        float v289 = mad(v80, v276, mad(v277, v82, v274 * v91));
        uint v296 = ((uint)(int)mad(mad(v235.x, v227.x, v100), v267, -0.5));
        uint v297 = ((uint)(int)mad(mad(v235.y, v227.y, v103), v272, -0.5));
        // the four probes around in the frame before, all words at once
        const uint2 dims = asuint(v249.xy); const uint2 at4[4] = { uint2(v296, v297), uint2(v296, v297 + 1u), uint2(v296 + 1u, v297), uint2(v296 + 1u, v297 + 1u) };
        float3 head4[4]; float moved4[4], weight4[4]; uint n4[4]; bool in4[4];
        [unroll] for (uint q0 = 0u; q0 < 4u; ++q0) {
            in4[q0] = all(at4[q0] < dims); n4[q0] = in4[q0] ? dims.x * at4[q0].y + at4[q0].x : 0u;
        }
        {   // a lane of a quad reads one of the four and hands it to the others
            const uint own = n4[v10 & 3u]; const float3 h4 = t4.Load<float3>(own * 12u + ((v3.w >> 20u) & 12u)); const float m4 = t18[own].y, w4 = t17[own].x;
            [unroll] for (uint q2 = 0u; q2 < 4u; ++q2) { head4[q2] = QuadReadLaneAt(h4, q2); moved4[q2] = QuadReadLaneAt(m4, q2); weight4[q2] = QuadReadLaneAt(w4, q2); }
        }
        const float v371 = 1.0 / max(1e-05f, asfloat(v42));
        p519 = 0.0; p520 = 0.0; p521 = 0.0; p522 = 0.0; p523 = 0.0; p524 = 0.0; p525 = 0.0; p526 = 0.0;
        [unroll] for (uint q1 = 0u; q1 < 4u; ++q1) {
            const float3 v335 = head4[q1]; const uint v328 = n4[q1];
            { const bool use4 = and(in4[q1], v335.y >= 0.0);
                uint v351 = asuint(v335.z) >> 24u;
                float v360 = mad(0.003921569 * ((float)((asuint(v335.z) >> 8u) & 255u)), 2.0, -1.0);
                float v361 = mad(0.003921569 * ((float)(asuint(v335.z) & 255u)), 2.0, -1.0);
                float v362 = mad(0.003921569 * ((float)((asuint(v335.z) >> 16u) & 255u)), 2.0, -1.0);
                float v376 = rsqrt(mad(v362, v362, mad(v361, v361, v360 * v360)));
                float v381 = v362 * v376;
                float v382 = v361 * v376;
                float v383 = v360 * v376;
                float v388 = select(0.0 <= v381, 1.0, -1.0);
                float v390 = v388 * v382;
                float v391 = mad(v381, v289, mad(v383, v287, v382 * v285));
                float v392 = 1.0 / mad(v362, v376, v388);
                float v395 = sqrt(1.0 - abs(v391));
                float v398 = select(v383 == 0.0, 0.0, v383 * v392);
                float v401 = v398 * v382;
                float v413 = mad(v390, v289, mad(v388 * v401, v287, mad(select(v382 == 0.0, 0.0, v392 * v382), v390, -1.0) * v285));
                float v415 = mad(v383, v289, mad(mad(v398, v383, -v388), v287, v401 * v285));
                float v418 = abs(v413);
                float v419 = abs(v415);
                float v427 = min(v418, v419) * (1.0 / ((5.421011e-20f) + max(v418, v419)));
                float v432 = mad(mad(mad(mad(mad(v427, -0.025139097, 0.041903883), v427, 0.08817707), v427, -0.24733374), v427, 0.0061572017), v427, 0.63622653);
                bool v436 = 0.0 > v391;
                float v437 = select(v418 < v419, mad(-v432, v427, 0.99999595), mad(v432, v427, 4.0675855e-06f));
                float v438 = -v437;
                float v439 = mad(v395, v438, v395);
                float v464 = v267 * mad(v235.x, -(0.5 + ((float)(asuint(v335.x) & 8191u))), v100);
                float v476 = v272 * mad(v235.y, -(0.5 + ((float)((asuint(v335.x) >> 13u) & 8191u))), v103);
                uint v477 = (uint)mad(asfloat(select(v436, asuint(mad(v438, v395, 1.0)), asuint(v439)) ^ (0x80000000u & asuint(v413))) - asfloat(select(v436, asuint(1.0 - v439), asuint(v437 * v395)) ^ (0x80000000u & asuint(v415))), 4.0, 4.0);
                uint v478 = (uint)mad(asfloat(select(v436, asuint(1.0 - v439), asuint(v437 * v395)) ^ (0x80000000u & asuint(v415))) + asfloat(select(v436, asuint(mad(v438, v395, 1.0)), asuint(v439)) ^ (0x80000000u & asuint(v413))), 4.0, 4.0);
                bool v484 = or(v232, v231);
                float4 v494 = t19.Load(uint3(((v328 << 3u) & 2040u) | select(7u < v478, 7u, v478), ((v328 >> 5u) & 0x7fffff8u) | select(7u < v477, 7u, v477), 0u));
                float v501 = 1.0 - saturate(min(abs(v335.y - asfloat(v42)) * v371, abs((v335.y + asfloat(v225.w)) - asfloat(v42)) * v371) * 4.0);
                float v504 = (1.0 / mad(0.25, mad(v464, v464, v476 * v476), 1.0)) * v501;
                float v505 = select(0.0 < v391, 1.0, 0.0);
                float v506 = v504 * v505;
                p519 = use4 ? select(select(or((v351 & 7u) == 2u, (v351 & 3u) == 1u), !v484, v484), p519, 1.0) : p519; p520 = use4 ? mad(v506, v494.z, p520) : p520; p521 = use4 ? mad(v506, v494.y, p521) : p521;
                p522 = use4 ? mad(v506, v494.x, p522) : p522; p523 = use4 ? p523 + v501 : p523; p524 = use4 ? mad(v501, (float)asuint(moved4[q1]), p524) : p524; p525 = use4 ? mad(v504, v505, p525) : p525;
                p526 = use4 ? mad((float)asuint(weight4[q1]), v501 * max(0.0, mad(v80, v381, mad(v81, v382, v82 * v383))), p526) : p526;
            }
        }
        bool v533 = 0.0 < p525;
        [branch] if (v533) { // 532
            float v538 = scale0;
            float v540 = 1.0 / p525;
            p554 = v538 * select(p520 == 0.0, 0.0, p520 * v540); p555 = v538 * select(p521 == 0.0, 0.0, p521 * v540); p556 = v538 * select(p522 == 0.0, 0.0, p522 * v540);
        } else {
            p554 = p520; p555 = p521; p556 = p522;
        }
        uint v562 = ((uint)mad(0.25, p526, 0.5));
        float v569 = (float)v562;
        float v573 = select(v533, saturate(0.125 * v569), 0.0);
        precise float v575 = select(v533, mad(0.0721, p554, mad(0.2125, p556, 0.7154 * p555)) * v276, v276);
        const uint v609_ = WavePrefixCountBits(0.0 < v575), v647 = WaveActiveCountBits(0.0 < v575);
        [branch] if (0.0 < v575) { // 553
            float v580 = abs(v274);
            float v581 = abs(v277);
            float v589 = sqrt(1.0 - v276);
            float v591 = min(v580, v581) * (1.0 / ((5.421011e-20f) + max(v580, v581)));
            float v596 = mad(mad(mad(mad(mad(v591, -0.025139097, 0.041903883), v591, 0.08817707), v591, -0.24733374), v591, 0.0061572017), v591, 0.63622653);
            float v600 = select(v580 < v581, mad(-v596, v591, 0.99999595), mad(v596, v591, 4.0675855e-06f));
            uint v607 = asuint(mad(-v600, v589, v589)) ^ (0x80000000u & asuint(v274));
            const uint v609 = v609_;
            float v613 = asfloat(asuint(v600 * v589) ^ (0x80000000u & asuint(v277))) + asfloat(v607);
            uint v616 = f32tof16(mad(asfloat(v607) - asfloat(asuint(v600 * v589) ^ (0x80000000u & asuint(v277))), 0.5, 0.5));
            uint v620 = f32tof16(mad(v613, 0.5, 0.5));
            uint v626 = v609 << 3u;
            lds[(v626 + 8u) >> 2u] = asuint(v575);
            lds[(v626 + 12u) >> 2u] = (((v607 & 0xffff0000u) | v616) << 16u) | (((asuint(v613) & 0xffff0000u) | v620) & 65535u);
            p634 = asfloat(v626);
        } else {
            p634 = v274;
        }
        bool v635 = 0.0 < v573;
        const uint v645 = WaveActiveSum(v635 ? (uint)(255.0 * v573) : 0u);
        float v649 = 0.00012254903 * ((float)v645);
        [branch] if (v218) { // 643
            float p684, p685;
            // all entries at once, then the sums one after the other as ever; behind the last entry the words mean nothing
            float e_[32]; { [unroll] for (uint k1 = 0u; k1 < 32u; ++k1) e_[k1] = asfloat(lds[2u * k1 + 2u]); }
            p684 = e_[0]; p685 = e_[0] * e_[0];
            float sum_ = 0.0;
            [unroll] for (uint k2 = 1u; k2 < 32u; ++k2) {
                const bool in_ = k2 < max(v647, 2u) && v647 >= 2u;
                sum_ = e_[k2] + sum_; p684 = in_ ? e_[k2] + p684 : p684; p685 = in_ ? mad(e_[k2], e_[k2], p685) : p685;
                lds[2u * k2 + 2u] = asuint(sum_);
            }
            float v687 = 1.0 / ((float)v647);
            precise float v691 = select(p684 == 0.0, 0.0, p684 * v687); precise float v692 = select(p685 == 0.0, 0.0, p685 * v687);
            // without an entry the original reads what an earlier group left; what is left gives the smallest count then, as here
            lds[66u] = v647 == 0u ? 0u : asuint(sqrt(abs(mad(-v691, v691, v692))));
        }
        float v704 = max(0.0, 1.0 - v649);
        [branch] if (0.0 >= v649) { // 701
            p727 = v704;
        } else {
            
            uint v709 = lds[66u];
            float v712 = scale0;
            uint4 v714 = b128[28u];
            precise float v723 = 1.0 - exp2(asfloat(v714.y) * ((v712 * ((-1.442695) * asfloat(v709))) * brighten)); p727 = v723 * v704;
        }
        float4 v729 = r128.Load<float4>(68u + v35);
        float v736 = (float)asuint(v249.z);
        uint4 v738 = b128[27u];
        float v743 = 1.0 / v729.y;
        uint v755 = 0x7fffffffu & asuint(6.6666665 * v743);
        uint v757 = 0x7fffffffu & asuint(6.666668 * v743);
        uint v775 = tile0.x;
        uint v776 = tile0.y;
        float v782 = (-0.5) + select(0.0 < p523, 0.003921569 * (p524 * (1.0 / (p523 * (1.0 / p523)))), p524);
        float v786 = max(saturate(v782 + v782), 0.5 * saturate(((-4.0) + v569) * (-0.5)));
        precise float v789 = select(v562 > 1u, max(v786, 1.0 - p519), v786);
        bool v790 = 0.01 > v789;
        [branch] if ((v214 & 2u) != 0u) { // 726
            p815 = 0u;
        } else {
            float v805 = saturate(6.6666665 * saturate((near0 - near1) * (1.0 / max(0.0001, near0))));
            p815 = (uint)(int)(max(select(or((v213 & 23u) == 3u, v229 == 3u), 0.5 * v805, v805), v789) * ((float)v30.y));
        }
        float v816 = abs(v285);
        float v817 = abs(v287);
        uint4 v831 = b128[4u];
        uint v836 = v9 << 7u;
        float v838 = min(v816, v817) * (1.0 / ((5.421011e-20f) + max(v816, v817)));
        precise float v823 = saturate(asfloat(v738.w) + max(max(p727, 0.010416667 * ((float)v738.z)), max(0.5 * saturate(asfloat(select(v755 == 0x7f800000u, v755, asuint(6.6666665 * v743))) * mad(v729.x, abs(mad(v100, 2.0, -1.0)), -mad(-0.15, v729.y, v729.x))), 0.5 * saturate(asfloat(select(v757 == 0x7f800000u, v757, asuint(6.666668 * v743))) * (v729.y * ((-0.85) + abs(mad(v103, 2.0, -1.0))))))));
        uint v839 = (uint)(v823 * ((float)((8u & ((v214 << 3u) ^ 0xffffffffu)) + 88u)));
        float v843 = sqrt(1.0 - abs(v289));
        float v847 = mad(mad(mad(mad(mad(-0.025139097, v838, 0.041903883), v838, 0.08817707), v838, -0.24733374), v838, 0.0061572017), v838, 0.63622653);
        bool v851 = 0.0 > v289;
        float v852 = select(v816 < v817, mad(-v847, v838, 0.99999595), mad(v847, v838, 4.0675855e-06f));
        float v853 = -v852;
        float v854 = mad(v843, v853, v843);
        float v869 = mad(asfloat(select(v851, asuint(1.0 - v854), asuint(v852 * v843)) ^ (0x80000000u & asuint(v287))), 0.5, 0.5);
        float v871 = mad(asfloat(select(v851, asuint(mad(v853, v843, 1.0)), asuint(v854)) ^ (0x80000000u & asuint(v285))), 0.5, 0.5);
        bool v872 = 0.5 < v869;
        bool v873 = 0.5 < v871;
        uint v889 = select(and(0.5 > v869, v873), 3u, select(and(0.5 > v871, v872), 2u, select(and(v873, v872), 1u, 0u)));
        bool v893 = 31u < v10;
        uint v900 = ((((uint)mad(4095.5, asfloat(select(v851, asuint(1.0 - v854), asuint(v852 * v843)) ^ (0x80000000u & asuint(v287))), 4095.5)) << 13u) | ((uint)mad(4095.5, asfloat(select(v851, asuint(mad(v853, v843, 1.0)), asuint(v854)) ^ (0x80000000u & asuint(v285))), 4095.5))) | (select(0.0 < mad(0.5, abs(asfloat(select(v851, asuint(mad(v853, v843, 1.0)), asuint(v854)) ^ (0x80000000u & asuint(v285)))) + (-0.5), (abs(asfloat(select(v851, asuint(1.0 - v854), asuint(v852 * v843)) ^ (0x80000000u & asuint(v287)))) + (-0.5)) * 0.5), 4u | v889, v889) << 26u);
        u2[min(v836 + v10, 0x7ffffffu)] = float4(asfloat(select(v893, 0x80000000u | v900, v900)), asfloat(select(v893, 0x80000000u | v900, v900)), asfloat(select(v893, 0x80000000u | v900, v900)), asfloat(select(v893, 0x80000000u | v900, v900)));
        float p967 = v285, p968 = v287, p969 = v289;
        [branch] if (v30.y >= 2u) { // 814
            float v910 = r252.Load<float>(((v3.x + 1792u) >> 5u) << 2u);
            Texture2D<uint4> h915 = ResourceDescriptorHeap[asuint(v910) & 0xfffffffu];
            Texture2D<float4> h916 = ResourceDescriptorHeap[asuint(v910) & 0xfffffffu];
            float v920 = r252.Load<float>(((v3.x + 1600u) >> 5u) << 2u);
            Buffer<float4> h925 = ResourceDescriptorHeap[asuint(v920) & 0xfffffffu];
            uint v926 = v831.y * v831.x;
            uint v927 = 32u + v10;
            uint4 v928 = b128[2u];
            uint4 v930 = b128[6u];
            uint4 v932 = b131[12u];
            uint4 v934 = b129[116u];
            uint4 v936 = b129[157u];
            uint4 v939 = b129[147u];
            uint v943 = asuint(v249.z) * (v776 + 1u);
            uint4 v944 = b130[3u];
            uint4 v947 = b129[177u];
            bool v949 = v936.z == 0u;
            bool v953 = or(asfloat(v939.x) < (-1.0), asfloat(v939.x) > (-1.0));
            bool v954 = v936.w == 0u;
            uint v955 = asuint(v249.z) * (v775 + 1u);
            bool v956 = 128u > v927;
            uint v958 = (v928.z * 0x915f77f5u) + 0x3c6ef35fu;
            bool v962 = or(asfloat(v947.y) < (-1.0), asfloat(v947.y) > (-1.0));
            float v977 = v729.y + (-1.0);
            uint v978 = asuint(v249.z) * v775;
            float v979 = v729.x + (-1.0);
            uint v983 = asuint(v249.z) * v776;
            uint v991 = (uint)(0.5 * (min((float)v955, v979) - ((float)v978)));
            uint v992 = (uint)(0.5 * (min((float)v943, v977) - ((float)v983)));
            float v994 = (float)(v991 + v978);
            float v995 = (float)v991;
            float v998 = (float)(v992 + v983);
            uint v999 = (v776 * 0x915f77f5u) + 0x3c6ef35fu;
            uint v1005 = ((v999 * v958) + (v775 * 0x915f77f5u)) + 0x3c6ef35fu;
            float v1008 = (float)v992;
            uint v1017 = (v1005 >> 16u) ^ v1005;
            uint v1036 = 8u + v35;
            float4 v1037 = r128.Load<float4>(v1036);
            uint v1040 = 24u + v35;
            float4 v1041 = r128.Load<float4>(v1040);
            float3 v1047 = r128.Load<float3>(40u + v35);
            uint v1074 = v3.w & 12u;
            float2 v1076 = r129.Load<float2>(900u + v1074);
            uint v1081 = asuint(v1076.y) + 0xffffffffu;
            uint v1082 = asuint(v1076.x) + 0xffffffffu;
            float v1267 = r129.Load<float>(1804u + v1074);
            bool v1271 = (asuint(v1267) & 0x200000u) == 0u;
            float2 v1310 = r128.Load<float2>(v1036);
            float v1313 = v1310.y + 1.0;
            uint v7259 = (asuint(v736) & 0x7fffffu) | 0x800000u;
            uint v7277 = asuint(1.0 / v736) - ((uint)(int)round(((float)(int)(v7259 * ((asuint(1.0 / v736) & 0x7fffffu) | 0x800000u))) * ((asfloat(asuint(1.0 / v736) & 0x7fffffffu) * asfloat(asuint(v736) & 0x7f800000u)) * (1.1920929e-07f))));
            uint v7281 = (v7259 * ((v7277 & 0x7fffffu) | 0x800000u)) << 1u;
            const float per = asfloat(select((((asuint(v736) >> 23u) & 255u) - 1u) <= 250u, (v7277 - select((int)v7281 > (int)v7259, 1u, 0u)) + select((int)v7281 < (int)(0u - v7259), 1u, 0u), asuint(1.0 / v736)));
            const float4 grid4 = t0.Load<float4>(min(1200u + 16u * v10, v247) + v246); const float grid1 = t0.Load<float>(min(1292u + 16u * v10, v247) + v246);
            const uint lastGrid = asuint(t0.Load<float>(1836u + v245)) + 0xffffffffu; const float2 v7387 = t0.Load<float2>(1032u + v245);
            uint p966 = p815;
            // the pixels of the tile that may be asked: layer 1, 2, .. and, while one is too much like the probe's own, up to as many more as layers are left.
            // Each lane looks at one of them, all at once; the marks of the lanes then say which one each layer takes. Up to 5 layers in one go.
            const uint layers = min(v30.y, 16u), row_ = layers + 1u, once = min(32u / row_, 4u);
            for (uint first = 1u; first < layers; first += once) {
                const uint mine = first + v10 / row_, asked = v10 % row_;
                uint taken = 0x20202020u, left_ = 0u; // a byte for each layer
                uint4 at_ = 0u; float4 seen = 0.0; float3 pos_ = 0.0; uint last1 = 0u;
                [branch] if (first < p966) {
    uint v6445, v6446, p6643, p7065, p7164, p7232, p7329, p7338, p7339, p7367, p11694;
    uint v7352, v7353, v7354, v7082, v7108, v6479, material; bool v7165, v7133, v7134; float v7102, v6691, v6692, v6693;
    float p6684, p6737, p7066, p7067, p7068, p7069, p7070, p7071, p7072, p7073, p7074, p7075, p7076, p7129, p7130, p7131;
    float p7340, p7341, p7342;
                    p7329 = 0u; p7129 = 0.0; p7130 = 0.0; p7131 = 0.0; p7164 = 0u; v7165 = false; v6445 = 0u; v6446 = 0u; v7082 = 0u; v7108 = 0u; v6479 = 0u; material = 0u; v7133 = false; v7134 = false; v7102 = 0.0; v6691 = 0.0; v6692 = 0.0; v6693 = 0.0; p6737 = 0.0;
                    bool unlike = false, last = false;
                    [branch] if (and(mine < min(p966, layers), and(mine < first + once, or(asked == 0u, and(v790, asked <= p966))))) {
                        uint v6406 = (((asked << 2u) + mine) * 0x915f77f5u) + 0x3c6ef35fu;
                        uint v6408 = (v1005 * v6406) + v999;
                        uint v6413 = (v6408 * ((v1005 * v6408) + v6406)) + v958;
                        float v6428 = (float)(((((v6408 >> 16u) ^ v6408) * ((v6413 >> 16u) ^ v6413)) + v1017) & 63u);
                        float v6431 = frac(mad(0.7548776, v6428, 0.5));
                        float v6434 = frac(mad(0.56984025, v6428, 0.5));
                        v6445 = (uint)min(mad(v995, asfloat(v930.x) * mad(select(v6431 >= 1.0, 0.99999994, v6431), 2.0, -1.0), v994), v979);
                        v6446 = (uint)min(mad(v1008, asfloat(v930.x) * mad(select(v6434 >= 1.0, 0.99999994, v6434), 2.0, -1.0), v998), v977);
                        float v6447 = (float)v6445;
                        float v6448 = (float)v6446;
                        float v6453 = mad(mad(v6448 + 0.5, -2.0, -0.0), v729.w, 1.0);
                        uint v6454 = v6446 >> 4u;
                        float v6455 = mad((v6447 + 0.5) * 2.0, v729.z, -1.0);
                        float v6463 = mad(v1047.x, v6455, mad(v1047.y, v6453, v1047.z));
                        float4 v6464 = t12.Load(uint3(v6445, v6446, 0u));
                        uint4 v6468 = t8.Load(uint3(select(v1082 < v6445, v1082, v6445), select(v1081 < v6454, v1081, v6454), 0u));
                        uint v6472 = (v6468.x);
                        uint4 v6475 = t7.Load(uint3(v6445, v6446, 0u));
                        float4 v6477 = t9.Load(uint3(v6445, v6446, 0u));
                        v6479 = (v6475.y);
                        float4 v6480 = t14.Load(uint3(v6445, v6446, 0u));
                        float4 v6484 = t11.Load(uint3(v6445, v6446, 0u));
                        float4 v6488 = t13.Load(uint3(v6445, v6446, 0u));
                        float4 v6493 = t15.Load(uint3(v6445, v6446, 0u));
                        uint v6500 = ((uint)(255.0 * v6477.w));
                        uint v6501 = v6500 & 31u;
                        uint v6506 = ((uint)(255.0 * v6480.y));
                        uint v6508 = ((uint)(255.0 * v6480.z));
                        uint v6511 = (v6508 << 8u) | v6506;
                        uint v6512 = ((uint)(255.0 * v6480.w));
                        float v6522 = mad(0.00024420026 * ((float)(v6511 & 4095u)), 2.0, -1.0);
                        float v6523 = mad(0.00024420026 * ((float)(((v6511 | (v6512 << 16u)) >> 12u) & 4095u)), 2.0, -1.0);
                        float v6528 = (1.0 - abs(v6522)) - abs(v6523);
                        float v6530 = saturate(-v6528);
                        float v6531 = -v6530;
                        float v6534 = v6522 + select(0.0 <= v6522, v6531, v6530);
                        float v6536 = v6523 + select(0.0 <= v6523, v6531, v6530);
                        float v6541 = rsqrt(max(mad(v6528, v6528, mad(v6534, v6534, v6536 * v6536)), 1.1754944e-38f));
                        float v6542 = v6536 * v6541;
                        float v6543 = v6528 * v6541;
                        float v6545 = v6534 * v6541;
                        uint v6547 = ((uint)(255.0 * v6488.z));
                        uint v6550 = ((uint)(255.0 * v6488.w));
                        p6643 = kinds[v6501];
                        float v6644 = 1.0 - v6488.y;
                        uint v6645 = (v6550 << 8u) | v6547;
                        const uint v6660 = (v6645 * 48u) | 12u; material = asuint(t1.Load<float>((((asuint(t2.Load<float>(min(v6660 + ((v3.w >> 24u) & 12u), 0x7fffffc0u))) >> 16u) << 5u) | 24u) + ((v3.w >> 26u) & 12u)));
                        [branch] if (v1271) { // 6642
                            p6684 = 0.0;
                        } else {
                            uint v6648 = v6479 & 7u;
                            [branch] if (v6648 != 2u) { // 6647
                                [branch] if (and((v6479 & 3u) != 1u, v6648 != 0u)) { // 6654
                                    p6684 = 0.0;
                                } else {
                                    p6684 = 0.003921569 * ((float)(material & 255u));
                                }
                            } else {
                                p6684 = (float)((v6500 & 128u) >> 7u);
                            }
                        }
                        float v6689 = v1310.x * (1.0 / (v1313 - v6464.x));
                        v6691 = v6689 * mad(v1037.z, v6455, mad(v1037.w, v6453, v1041.x));
                        v6692 = v6689 * mad(v1041.y, v6455, mad(v1041.z, v6453, v1041.w));
                        v6693 = v6689 * v6463;
                        [branch] if ((v6472 & (1u << (v6446 & 15u))) != 0u) { // 6683
                            float p6725;
                            float4 v6697 = t16.Load(uint3(v6445, v6446, 0u));
                            float4 v6699 = t10.Load(uint3(v6445, v6446, 0u));
                            [branch] if (and(!(0.0 < v6699.x), !(0.0 < v6697.x))) { // 6695
                                p6725 = -1000.0;
                            } else {
                                [branch] if (!(v6699.x > v6697.x)) { // 6704
                                    p6725 = mad(select(v1310.x == 0.0, 0.0, v1310.x * (1.0 / (v1313 - v6697.x))), v6463, -asfloat(v932.z));
                                } else {
                                    float v6708 = r129.Load<float>(880u + v1074);
                                    p6725 = v6708;
                                }
                            }
                            p6737 = max((asfloat(v932.z) - v6693) + asfloat(select(or((-1000.0) < p6725, (-1000.0) > p6725), asuint(p6725), select(v953, v939.x, v934.w))), 0.0001);
                        } else {
                            p6737 = 0.0;
                        }
                        [branch] if ((p6643 & 128u) == 0u) { // 6736
                            float p7054, p7055, p7056, p7057, p7059, p7060, p7061, p7062;
                            uint p7058;
                            [branch] if ((p6643 & 9216u) == 0u) { // 6764
                                [branch] if ((p6643 & 5u) != 5u) { // 6958
                                    uint p7051;
                                    float p7052;
                                    to = 0u;
                                    [branch] if ((p6643 & 32769u) != 32769u) { // 6962
                                        [branch] if ((p6643 & 3u) != 3u) { // 6966
                                            [branch] if ((p6643 & 4097u) != 4097u) { // 6971
                                                to = 0u;
                                                [branch] if ((p6643 & 12u) != 12u) { // 6975
                                                    [branch] if ((p6643 & 10u) != 10u) { // 6979
                                                        float p7048;
                                                        uint p7049;
                                                        [branch] if ((p6643 & 32832u) == 32832u) { // 6987
                                                            p7048 = 0.0; p7049 = p6643;
                                                        } else {
                                                            uint p7044;
                                                            float p7045;
                                                            [branch] if ((p6643 & 4096u) == 0u) { // 6990
                                                                [branch] if ((p6643 & 16u) == 0u) { // 7008
                                                                    float p7040;
                                                                    uint p7041;
                                                                    [branch] if ((p6643 & 16896u) != 0u) { // 7024
                                                                        p7040 = 0.0; p7041 = p6643;
                                                                    } else {
                                                                        [branch] if ((p6643 & 1u) == 0u) { // 7027
                                                                            bool v7035 = and(p6643 != 0u, 0.0 < v6484.w);
                                                                            p7040 = select(v7035, v6484.w, 0.0); p7041 = select(v7035, p6643 | 16u, p6643);
                                                                        } else {
                                                                            p7040 = 0.0; p7041 = p6643;
                                                                        }
                                                                    }
                                                                    uint v7042 = (p7041);
                                                                    p7044 = v7042; p7045 = p7040;
                                                                } else {
                                                                    float p7023;
                                                                    [branch] if (v6501 != 27u) { // 7011
                                                                        p7023 = v6484.w;
                                                                    } else {
                                                                        uint v7016 = ((uint)(255.0 * v6484.w));
                                                                        p7023 = 0.06666667 * ((float)((v7016 >> 4u) & 15u));
                                                                    }
                                                                    p7044 = p6643; p7045 = p7023;
                                                                }
                                                            } else {
                                                                [branch] if (or((p6643 & 16u) == 0u, (p6643 & 131072u) == 0u)) { // 6993
                                                                    p7044 = p6643; p7045 = 0.0;
                                                                } else {
                                                                    uint v7002 = ((uint)(255.0 * v6484.w));
                                                                    p7044 = p6643; p7045 = 0.06666667 * ((float)((v7002 >> 4u) & 15u));
                                                                }
                                                            }
                                                            p7048 = p7045; p7049 = p7044;
                                                        }
                                                        p7051 = p7049; p7052 = p7048;
                                                    } else {
                                                        to = 6983u;
                                                    }
                                                } else {
                                                    to = 6983u;
                                                }
                                                [branch] if (to == 6983u) {
                                                    p7051 = select(0.0 < v6484.w, p6643 | 16u, p6643); p7052 = v6484.w;
                                                }
                                            } else {
                                                p7051 = p6643; p7052 = 0.0;
                                            }
                                        } else {
                                            to = 6970u;
                                        }
                                    } else {
                                        to = 6970u;
                                    }
                                    [branch] if (to == 6970u) {
                                        p7051 = p6643; p7052 = 0.0;
                                    }
                                    p7054 = v6545; p7055 = v6543; p7056 = v6542; p7057 = v6543; p7058 = p7051; p7059 = p7052; p7060 = v6644; p7061 = v6542; p7062 = v6545;
                                } else {
                                    p7054 = v6545; p7055 = v6543; p7056 = v6542; p7057 = v6543; p7058 = p6643; p7059 = 0.0; p7060 = v6644; p7061 = v6542; p7062 = v6545;
                                }
                            } else {
                                uint p6916, p6917;
                                float p6918, p6919, p6920, p6921, p6922, p6951, p6952, p6953, p6954, p6955, p6956, p6957;
                                uint v6769 = (uint)mad(v729.x, v6448, v6447);
                                float4 v6773 = t5[v6769 >> 5u];
                                uint v6776 = (asuint(v6773.x));
                                uint v6777 = (1u << (v6769 & 31u)) & v6776;
                                [branch] if ((p6643 & 8192u) == 0u) { // 6767
                                    uint p6909, p6910;
                                    float p6911, p6912, p6913, p6914;
                                    [branch] if ((p6643 & 1024u) == 0u) { // 6798
                                        p6909 = p6643; p6910 = 0u; p6911 = v6545; p6912 = v6542; p6913 = v6644; p6914 = v6543;
                                    } else {
                                        float p6901, p6902, p6903;
                                        uint v6808 = ((uint)(255.0 * v6493.x));
                                        uint v6810 = ((uint)(255.0 * v6488.x));
                                        uint v6812 = ((uint)(255.0 * v6493.y));
                                        uint v6815 = ((v6812 << 8u) & 1792u) | v6808;
                                        [branch] if (or(2047u == v6815, !(1.0 > v6493.z))) { // 6801
                                            p6901 = v6545; p6902 = v6542; p6903 = v6543;
                                        } else {
                                            float4 v6822 = t6.SampleLevel(s0, float2(asfloat(v944.w) * v6484.y, asfloat(v944.w) * v6484.z), 0.0);
                                            uint v6825 = v6815 << 5u;
                                            uint v6826 = v6825 | 12u;
                                            uint v6828 = (v3.w >> 22u) & 12u;
                                            float3 v6832 = t3.Load<float3>(min(max(v6826, v6826 + v6828), 0x7fffffc0u));
                                            float3 v6838 = t3.Load<float3>(min(v6825 + v6828, 0x7fffffc0u));
                                            float v6848 = mad(v6838.z, v6832.x, -(v6838.x * v6832.z));
                                            float v6850 = mad(v6838.y, v6832.z, -(v6838.z * v6832.y));
                                            float v6851 = mad(v6838.z, v6832.z, mad(v6838.x, v6832.x, v6838.y * v6832.y));
                                            float v6853 = mad(-v6832.y, v6851, v6838.y);
                                            float v6855 = mad(-v6832.x, v6851, v6838.x);
                                            float v6857 = mad(v6838.x, v6832.y, -(v6838.y * v6832.x));
                                            float v6859 = mad(-v6832.z, v6851, v6838.z);
                                            float v6867 = rsqrt(max(mad(v6857, v6857, mad(v6850, v6850, v6848 * v6848)), 1.1754944e-38f));
                                            float v6871 = rsqrt(max(mad(v6859, v6859, mad(v6855, v6855, v6853 * v6853)), 1.1754944e-38f));
                                            float v6875 = 1.0 - v6493.z;
                                            float v6880 = asfloat(v944.z) * mad(v6822.y, 2.0, -1.0);
                                            float v6881 = asfloat(v944.z) * mad(v6822.x, 2.0, -1.0);
                                            float v6888 = mad(v6875, mad(mul_(v6853, v6871), v6881, mul_(v6848, v6867) * v6880), v6542);
                                            float v6889 = mad(v6875, mad(mul_(v6855, v6871), v6881, mul_(v6850, v6867) * v6880), v6545);
                                            float v6890 = mad(v6875, mad(v6859 * v6871, v6881, (v6857 * v6867) * v6880), v6543);
                                            float v6895 = rsqrt(max(mad(v6890, v6890, mad(v6889, v6889, v6888 * v6888)), 1.1754944e-38f));
                                            p6901 = v6895 * v6889; p6902 = v6895 * v6888; p6903 = v6895 * v6890;
                                        }
                                        p6909 = p6643 | 1u; p6910 = (v6810 >> 6u) & 1u; p6911 = p6901; p6912 = p6902; p6913 = 1.0 - v6484.w; p6914 = p6903;
                                    }
                                    p6916 = p6909; p6917 = p6910; p6918 = p6911; p6919 = p6912; p6920 = 0.0; p6921 = p6913; p6922 = p6914;
                                } else {
                                    uint p6795;
                                    uint v6783 = ((uint)(255.0 * v6493.x));
                                    [branch] if ((v6777 | (v6783 & 128u)) == 0u) { // 6780
                                        p6795 = 0u;
                                    } else {
                                        uint v6790 = ((uint)(255.0 * v6488.x));
                                        p6795 = (v6790 >> 6u) & 1u;
                                    }
                                    p6916 = p6643 | 16u; p6917 = p6795; p6918 = v6545; p6919 = v6542; p6920 = v6493.w; p6921 = 1.0 - v6484.w; p6922 = v6543;
                                }
                                uint v6923 = p6916 & 1024u;
                                [branch] if ((v6923 | v6777) == 0u) { // 6915
                                    p6951 = v6545; p6952 = v6543; p6953 = v6542; p6954 = p6918; p6955 = p6919; p6956 = p6921; p6957 = p6922;
                                } else {
                                    float v6930 = select(v6923 != 0u, 1.0 - v6484.w, p6921);
                                    [branch] if (p6917 == 0u) { // 6927
                                        p6951 = v6545; p6952 = v6543; p6953 = v6542; p6954 = p6918; p6955 = p6919; p6956 = v6930; p6957 = p6922;
                                    } else {
                                        float v6939 = rsqrt(max(mad(v6543, v6543, mad(v6545, v6545, v6542 * v6542)), 1.1754944e-38f));
                                        float v6941 = rsqrt(max(mad(p6922, p6922, mad(p6918, p6918, p6919 * p6919)), 1.1754944e-38f));
                                        p6951 = v6545 * v6939; p6952 = v6543 * v6939; p6953 = v6542 * v6939; p6954 = p6918 * v6941; p6955 = p6919 * v6941; p6956 = v6930; p6957 = p6922 * v6941;
                                    }
                                }
                                p7054 = p6954; p7055 = p6957; p7056 = p6955; p7057 = p6952; p7058 = p6916; p7059 = p6920; p7060 = p6956; p7061 = p6953; p7062 = p6951;
                            }
                            uint v7063 = (p7058);
                            p7065 = v7063; p7066 = p7062; p7067 = p7057; p7068 = p7061; p7069 = p7054; p7070 = p7055; p7071 = p7059; p7072 = p7056; p7073 = 1.0; p7074 = 0.0; p7075 = p7060;
                            p7076 = 0.0;
                        } else {
                            float v6741 = mad(v6493.z, 2.0, -1.0);
                            float v6742 = mad(v6493.w, 2.0, -1.0);
                            float v6747 = (1.0 - abs(v6741)) - abs(v6742);
                            float v6749 = saturate(-v6747);
                            float v6750 = -v6749;
                            float v6753 = v6741 + select(0.0 <= v6741, v6750, v6749);
                            float v6755 = v6742 + select(0.0 <= v6742, v6750, v6749);
                            float v6760 = rsqrt(max(mad(v6747, v6747, mad(v6753, v6753, v6755 * v6755)), 1.1754944e-38f));
                            p7065 = p6643; p7066 = v6545; p7067 = v6543; p7068 = v6542; p7069 = v6545; p7070 = v6543; p7071 = v6484.w; p7072 = v6542; p7073 = v6747 * v6760; p7074 = v6755 * v6760;
                            p7075 = v6644; p7076 = v6753 * v6760;
                        }
                        v7082 = v6479 & 7u;
                        bool v7086 = or(v7082 == 5u, (p7065 & 128u) == 0u);
                        bool v7096 = (1u & (p7065 >> 7u)) == 1u;
                        float v7099 = select(v7096, p7076, 0.0);
                        v7102 = select((p7065 & 160u) == 0u, select((1u & (p7065 >> 4u)) == 1u, saturate(p7075 * p7071), 0.0), p7071);
                        float v7103 = select(v7096, p7073, 0.0);
                        float v7105 = select(v7096, p7074, 0.0);
                        v7108 = (select(and((1u & (p7065 >> 10u)) == 1u, 1.0 > p7075), p7065 & 0xfffff7ffu, p7065));
                        bool v7110 = (v7108 & 128u) == 0u;
                        [branch] if (or(v7110, v7082 != 5u)) { // 7064
                            p7129 = select(v7110, select(v7086, p7066, p7076), v7099); p7130 = select(v7110, select(v7086, p7067, p7073), v7103);
                            p7131 = select(v7110, select(v7086, p7068, p7074), v7105);
                        } else {
                            float v7116 = mad(0.99, p7072, v7105);
                            float v7117 = mad(0.99, p7069, v7099);
                            float v7118 = mad(0.99, p7070, v7103);
                            float v7123 = rsqrt(max(mad(v7118, v7118, mad(v7117, v7117, v7116 * v7116)), 1.1754944e-38f));
                            p7129 = v7117 * v7123; p7130 = v7118 * v7123; p7131 = v7116 * v7123;
                        }
                        bool v7132 = 0.0 != v6464.x;
                        v7133 = v7082 == 2u;
                        v7134 = 65535u == v6645;
                        uint v7135 = select(v7132, asuint(v6689), 0xbf800000u);
                        [branch] if (or(v7134, v7133)) { // 7128
                            p7164 = v6479;
                        } else {
                            p7164 = select((material & 0x40000u) == 0u, v6479, (v6479 & 0xfffffff8u) | 2u);
                        }
                        v7165 = 0.0 < p6684;
                        [branch] if (!(0.0 <= select(v7132, v6689, -1.0))) { // 7231
                            p7329 = v7135;
                        } else {
                            uint p7324;
                            [branch] if (asuint(v249.z) > 16u) { // 7243
                                [branch] if (or(v954, v949)) { // 7255
                                    p7324 = 0u;
                                } else {
                                    float4 v7301 = h916.GatherRed(s1, float2(v729.z * mul_(0.5 + floor(v6447 * per), v736), v729.w * mul_(0.5 + floor(v6448 * per), v736)));
                                    uint v7310 = (asuint(v7301.x));
                                    uint v7311 = (asuint(v7301.y));
                                    uint v7312 = (asuint(v7301.z));
                                    uint v7313 = (asuint(v7301.w));
                                    p7324 = select(and(v7313 == 1u, and(v7312 == 1u, and(v7311 == 1u, v7310 == 1u))), 1u, 0u);
                                }
                            } else {
                                [branch] if (or(v954, v949)) { // 7245
                                    p7324 = 0u;
                                } else {
                                    uint4 v7249 = h915.Load(uint3(v6445 >> 4u, v6454, 0u));
                                    uint v7251 = (v7249.x);
                                    p7324 = select(v7251 != 0u, 1u, 0u);
                                }
                            }
                            p7329 = select(0u == p7324, v7135, 0xbf800000u);
                        }
                        unlike = or(!(0.15 > saturate(abs(asfloat(v42) - asfloat(p7329)) * (1.0 / max(0.0001, asfloat(p7329))))), !(0.7 < mad(v80, p7130, mad(v81, p7129, v82 * p7131))));
                        const uint kind_ = select(v7165, 2u | (0xfffffff8u & p7164), p7164); last = or(3u == (23u & kind_), 3u == (7u & kind_));
                        uint v7168 = select(v7165, 16u, 0u);
                        to = 0u;
                        [branch] if ((v7108 & 0x40000u) != 0u) { // 7163
                            to = 7203u;
                        } else {
                            uint p7198;
                            [branch] if ((v7108 & 16u) == 0u) { // 7169
                                p7198 = 0u;
                            } else {
                                uint p7192;
                                [branch] if (or(v7133, or(v7082 == 4u, (v6479 & 3u) == 1u))) { // 7172
                                    p7192 = 0u;
                                } else {
                                    float v7180 = t0.Load<float>(2012u + v245);
                                    [branch] if (v7180 < v7102) { // 7178
                                        p7192 = 0xffffffffu;
                                    } else {
                                        p7192 = select(and((v6479 & 23u) == 3u, 0.0 < v7102), 0xffffffffu, 0u);
                                    }
                                }
                                [branch] if (0xffffffffu == p7192) { // 7191
                                    p7198 = 1u;
                                } else {
                                    p7198 = 0u;
                                }
                            }
                            [branch] if (0u != p7198) { // 7197
                                to = 7203u;
                            } else {
                                p7232 = v7168;
                            }
                        }
                        [branch] if (to == 7203u) {
                            uint p7228;
                            [branch] if (v7134) { // 7203
                                p7228 = 0u;
                            } else {
                                p7228 = (material >> 20u) & 1u;
                            }
                            p7232 = (p7228 | v7168) ^ 1u;
                        }
                        uint v7233 = (p7232);
                        uint v7242 = (select(and(0.0 < p6737, v962), v7233 | 2u, v7233));
                        uint v7330 = v7242 | ((v6479 >> 1u) & 4u);
                        at_ = uint4(v6445, v6446, v7330, kind_); seen = float4(p7129, p7130, p7131, asfloat(p7329)); pos_ = float3(v6691, v6692, v6693);
                    }
                    const uint unlikes = WaveActiveBallot(unlike).x, lasts = WaveActiveBallot(last).x;
                    uint still = p966;
                    [unroll] for (uint k0 = 0u; k0 < 4u; ++k0) {
                        const uint layer = first + k0;
                        [branch] if (and(k0 < once, layer < min(still, layers))) {
                            const uint from = k0 * row_, marks = (unlikes >> (from & 31u)) & ((2u << min(still, 30u)) - 1u);
                            const uint n = v790 ? min(marks != 0u ? firstbitlow(marks) : still, min(still, row_ - 1u)) : 0u;
                            taken = (taken & ~(255u << 8u * k0)) | (from + n) << 8u * k0; left_ |= (still - n) << 8u * k0;
                            still = ((lasts >> ((from + n) & 31u)) & 1u) != 0u ? 0u : still - n;
                        }
                    }
                    p966 = still;
                }
                for (uint p965 = first; p965 < min(layers, first + once); ++p965) {
                    const uint v972 = (v926 * p965) + v9, from = taken >> 8u * (p965 - first) & 255u;
                    [branch] if (from < 32u) {
                        const uint4 at1 = WaveReadLaneAt(at_, from); const float4 seen1 = WaveReadLaneAt(seen, from); const float3 pos1 = WaveReadLaneAt(pos_, from);
                        const uint v6445 = at1.x, v6446 = at1.y, v7330 = at1.z; const float p7129 = seen1.x, p7130 = seen1.y, p7131 = seen1.z; const uint p7329 = asuint(seen1.w);
                        const float v6691 = pos1.x, v6692 = pos1.y, v6693 = pos1.z; uint p11694, p7339, v7352, v7353, v7354; float p7340, p7341, p7342;
                        {   // the first grid that holds the pixel, or the last one: each lane has a grid of its own
                            const float3 in_ = float3(mad(grid4.w, v6691, grid4.x), mad(grid4.w, v6692, grid4.y), mad(grid1, v6693, grid4.z));
                            const uint4 stops = WaveActiveBallot(or(all(abs(in_) <= 1.0), v10 >= lastGrid));
                            [branch] if (stops.x != 0u) {
                                p7339 = firstbitlow(stops.x); const float3 at0 = WaveReadLaneAt(in_, p7339);
                                p7340 = at0.x; p7341 = at0.y; p7342 = at0.z;
                            } else { // more than 32 grids
                                p7339 = 31u; p7340 = 2.0; p7341 = 2.0; p7342 = 2.0;
                                [loop] for (uint more = 32u; more < 128u; ++more) {
                                    const float4 g4 = t0.Load<float4>(min(1200u + 16u * more, v247) + v246); const float g1 = t0.Load<float>(min(1292u + 16u * more, v247) + v246);
                                    p7339 = more; p7340 = mad(g4.w, v6691, g4.x); p7341 = mad(g4.w, v6692, g4.y); p7342 = mad(g1, v6693, g4.z);
                                    if (or(and(abs(p7342) <= 1.0, and(abs(p7341) <= 1.0, abs(p7340) <= 1.0)), more >= lastGrid)) break;
                                }
                            }
                            v7352 = 0x7fffffffu & asuint(p7340); v7353 = 0x7fffffffu & asuint(p7341); v7354 = 0x7fffffffu & asuint(p7342);
                        }
                        bool v7379 = (!and(and(1.0 <= asfloat(v7354), 1.0 <= asfloat(v7353)), 1.0 <= asfloat(v7352)));
                        [branch] if (v7379) { // 7369
                            
                            float v7392 = (float)asuint(v7387.x);
                            uint v7399 = ((uint)(int)mad(v7392, mad(p7340, 0.5, 0.5), -0.5));
                            uint v7401 = ((uint)(int)mad((float)asuint(v7387.y), mad(p7342, 0.5, 0.5), -0.5));
                            bool v7403 = asuint(v7387.x) <= v7399;
                            uint v7404 = ((uint)(int)mad(v7392, mad(p7341, 0.5, 0.5), -0.5));
                            uint v7405 = ((uint)((float)p7339));
                            bool v7406 = asuint(v7387.x) <= v7404;
                            bool v7407 = asuint(v7387.y) <= v7401;
                            bool v7408 = or(v7406, v7403);
                            p11694 = open_(h925, asuint(v7387.xxy), uint3(v7399, v7404, v7401), v7405) ? v7330 | 8u : v7330;
                        } else {
                            p11694 = v7330;
                        }
                        uint p11682, p11686, p11687, p11688, p11693, p11695, p11696; float p11683, p11684, p11685, p11689, p11690, p11691, p11692, p11697;
                        float v11647 = select(0.0 <= p7130, 1.0, -1.0);
                        float v11650 = v11647 * p7129;
                        float v11651 = 1.0 / (v11647 + p7130);
                        float v11655 = select(p7131 == 0.0, 0.0, v11651 * p7131);
                        float v11656 = v11655 * p7129;
                        uint v11663 = 0x3c6ef35fu + (v6446 * 0x915f77f5u);
                        uint v11666 = 0x3c6ef35fu + ((v11663 * 0x915f77f5u) + (v6445 * 0x915f77f5u));
                        uint v11670 = (v11666 * 0x915f77f5u) + v11663;
                        uint v11672 = (v11670 >> 16u) ^ v11670;
                        uint v11674 = (v11672 * 0x915f77f5u) + ((v11666 >> 16u) ^ v11666);
                        uint v11678 = (v11674 * 0x915f77f5u) + v11672;
                        p11682 = left_ >> 8u * (p965 - first) & 255u; p11683 = p7129; p11684 = p7130; p11685 = p7131; p11686 = p7329; p11687 = v6445; p11688 = v6446; p11689 = v11650; p11690 = mad(v11655, p7131, -v11647);
                        p11691 = v11656 * v11647; p11692 = mad(v11650 * p7129, v11651, -1.0); p11693 = (v11678 >> 16u) ^ v11678;
                        p11695 = at1.w; p11696 = (v11674 >> 16u) ^ v11674; p11697 = v11656;
                        float v11701 = (float)(v223 ^ p11693);
                        float v11704 = frac(mad(1.5258789e-05f, (float)(p11696 & 65535u), v239));
                        float v11706 = select(v11704 >= 1.0, 0.99999994, v11704);
                        float v11709 = mad(2.3283064e-10f, v11701, -trunc((2.3283064e-10f) * v11701));
                        float v11710 = sqrt(v11706);
                        float v11714 = (v11709 - round(v11709)) * 6.2831855;
                        float v11717 = cos(v11714) * v11710;
                        float v11718 = sqrt(1.0 - v11706);
                        float v11719 = sin(v11714) * v11710;
                        float v11726 = mad(v11718, p11685, mad(v11719, p11690, v11717 * p11691));
                        float v11728 = mad(v11718, p11683, mad(v11719, p11697, v11717 * p11692));
                        float v11730 = mad(v11718, p11684, mad(v11719, p11685, v11717 * p11689));
                        float v11732 = abs(v11728);
                        float v11733 = abs(v11726);
                        float v11741 = sqrt(1.0 - abs(v11730));
                        float v11743 = min(v11732, v11733) * (1.0 / ((5.421011e-20f) + max(v11732, v11733)));
                        float v11748 = mad(mad(mad(mad(mad(-0.025139097, v11743, 0.041903883), v11743, 0.08817707), v11743, -0.24733374), v11743, 0.0061572017), v11743, 0.63622653);
                        bool v11752 = 0.0 > v11730;
                        float v11753 = select(v11732 < v11733, mad(-v11748, v11743, 0.99999595), mad(v11748, v11743, 4.0675855e-06f));
                        float v11754 = -v11753;
                        float v11755 = mad(v11741, v11754, v11741);
                        float v11768 = mad(asfloat(select(v11752, asuint(mad(v11754, v11741, 1.0)), asuint(v11755)) ^ (0x80000000u & asuint(v11728))), 0.5, 0.5);
                        float v11770 = mad(asfloat(select(v11752, asuint(1.0 - v11755), asuint(v11753 * v11741)) ^ (0x80000000u & asuint(v11726))), 0.5, 0.5);
                        bool v11774 = 0.5 < v11768;
                        bool v11776 = 0.5 < v11770;
                        uint v11786 = select(and(0.5 > v11770, v11774), 3u, select(and(v11776, 0.5 > v11768), 2u, select(and(v11776, v11774), 1u, 0u)));
                        bool v11795 = 0u == p11682;
                        uint v11799 = ((((uint)mad(4095.5, asfloat(select(v11752, asuint(1.0 - v11755), asuint(v11753 * v11741)) ^ (0x80000000u & asuint(v11726))), 4095.5)) << 13u) | ((uint)mad(4095.5, asfloat(select(v11752, asuint(mad(v11754, v11741, 1.0)), asuint(v11755)) ^ (0x80000000u & asuint(v11728))), 4095.5))) | (select(0.0 < mad(0.5, abs(asfloat(select(v11752, asuint(mad(v11754, v11741, 1.0)), asuint(v11755)) ^ (0x80000000u & asuint(v11728)))) + (-0.5), (abs(asfloat(select(v11752, asuint(1.0 - v11755), asuint(v11753 * v11741)) ^ (0x80000000u & asuint(v11726)))) + (-0.5)) * 0.5), 4u | v11786, v11786) << 26u);
                        u2[min((v972 << 7u) + v10, 0x7ffffffu)] = float4(asfloat(select(or(v11795, v893), 0x80000000u | v11799, v11799)), asfloat(select(or(v11795, v893), 0x80000000u | v11799, v11799)), asfloat(select(or(v11795, v893), 0x80000000u | v11799, v11799)), asfloat(select(or(v11795, v893), 0x80000000u | v11799, v11799)));
                        [branch] if (v218) { // 11681
                            u0.Store3(min(v972 * 12u, v16) + v15, uint3(((p11688 << 13u) | p11687) | (select((int)0u < (int)p11682, 32u | p11694, p11694) << 26u), select(v11795, 0xbf800000u, p11686), ((((((((uint)min(max(round(255.0 * saturate(mad(p11683, 0.5, 0.5))), 0.0), 255.0)) & 0xffff00ffu) | (((uint)min(max(round(255.0 * saturate(mad(p11685, 0.5, 0.5))), 0.0), 255.0)) << 8u)) & 0xff00ffffu) | (((uint)min(max(round(255.0 * saturate(mad(p11684, 0.5, 0.5))), 0.0), 255.0)) << 16u)) & 0xffffffu) | (((uint)min(max(round(0.0), 0.0), 255.0)) << 24u)) | (p11695 << 24u)));
                        }
                        p967 = v11728; p968 = v11726; p969 = v11730;
                    }
                    u2[min((v972 << 7u) + 32u + v10, 0x7ffffffu)] = -9.4016584e-38f; u2[min((v972 << 7u) + 64u + v10, 0x7ffffffu)] = -9.4016584e-38f; u2[min((v972 << 7u) + 96u + v10, 0x7ffffffu)] = -9.4016584e-38f;
                }
            }
            p815 = p966;
        }
        p11999 = p967; p12000 = p968; p12001 = p969; p11998 = v214;
        [branch] if ((int)p815 >= 1) {
            uint v11961 = v214 | 32u;
            u0.Store3(v20, uint3(((v52 << 13u) | v53) | (v11961 << 26u), v42, (v213 << 24u) | ((((((((uint)min(max(round(255.0 * saturate(mad(v81, 0.5, 0.5))), 0.0), 255.0)) & 0xffff00ffu) | (((uint)min(max(round(255.0 * saturate(mad(v82, 0.5, 0.5))), 0.0), 255.0)) << 8u)) & 0xff00ffffu) | (((uint)min(max(round(255.0 * saturate(mad(v80, 0.5, 0.5))), 0.0), 255.0)) << 16u)) & 0xffffffu) | (((uint)min(max(round(0.0), 0.0), 255.0)) << 24u))));
            p11998 = v11961;
        }
        float v12003 = (float)v839;
        uint v12004 = v647 << 3u;
        bool v12005 = 0u != v647;
        bool v12006 = 1u == (1u & p11998);
        uint4 v12007 = b128[2u];
        p12010 = 1u; p12011 = p11999; p12012 = p12000; p12013 = p12001;
        uint before_ = 0u;
        [loop] while (true) { // 12009
            uint v12015 = (p12010 << 5u) + v10;
            bool v12019 = ((float)(v12015 - 32u)) < v12003;
            bool v12020 = and(119u < v12015, v12006);
            // no ray of this row is drawn: they all repeat the one before
            [branch] if (and(p12010 > 1u, and(!((float)((p12010 << 5u) - 32u) < v12003), or(p12010 < 3u, !v12006)))) {
                u2[min(v836 + v12015, 0x7ffffffu)] = asfloat(0x80000000u | before_);
                if (p12010 >= 3u) break;
                ++p12010; continue;
            }
            [branch] if (select(v12019, v12020, true)) { // 12009
                p12219 = p12011; p12220 = p12012; p12221 = p12013;
            } else {
                uint p12094;
                uint v12026 = ((v12015 & 0xffffffu) * 0xc083c5u) + 0x3c6ef35fu;
                uint v12028 = 0x3c6ef35fu + ((v12007.z & 0xffffffu) * 0xc083c5u);
                [branch] if (!v12005) { // 12022
                    p12094 = 0u;
                } else {
                    uint v12034 = lds[v12004 >> 2u];
                    uint v12038 = v12028 & 0xffffffu;
                    uint v12040 = ((v12026 & 0xffffffu) * v12038) + (0x3c6ef35fu + ((v9 & 0xffffffu) * 0xc083c5u));
                    uint v12041 = v12040 & 0xffffffu;
                    uint v12043 = (v12041 * v12038) + v12026;
                    uint v12047 = (v12041 * (v12043 & 0xffffffu)) + v12028;
                    float v12061 = ((5.9604645e-08f) * asfloat(v12034)) * ((float)(0xffffffu & (((((v12043 >> 12u) ^ v12043) & 0xffffffu) * (((v12047 >> 12u) ^ v12047) & 0xffffffu)) + ((v12040 >> 12u) ^ v12040))));
                    // the first entry whose sum lies above the draw: entry 0 stands alone, from 1 on the sums only grow
                    uint k = 0u; bool hit = asfloat(lds[2u]) > v12061;
                    [branch] if (and(!hit, v647 > 1u)) {
                        uint lo = 1u, hi = v647; // the answer lies in lo .. hi, hi = none
                        [loop] for (uint step_ = 0u; step_ < 6u && lo < hi; ++step_) { const uint mid = (lo + hi) >> 1u; if (asfloat(lds[min(2u * mid + 2u, 127u)]) > v12061) hi = mid; else lo = mid + 1u; }
                        k = lo; hit = lo < v647;
                    }
                    p12094 = hit ? lds[min(2u * k + 3u, 127u)] : 0u;
                }
                uint v12097 = 0x3c6ef35fu + (v52 * 0xc083c5u);
                uint v12102 = (0x3c6ef35fu + (v53 * 0xc083c5u)) + ((v12097 & 0xffffffu) * (v12028 & 0xffffffu));
                uint v12103 = v12102 & 0xffffffu;
                uint v12106 = (v12103 * (v12026 & 0xffffffu)) + v12097;
                uint v12108 = v12106 & 0xffffffu;
                uint v12110 = (v12103 * v12108) + v12026;
                uint v12115 = (v12108 * (v12110 & 0xffffffu)) + v12028;
                uint v12117 = (v12106 >> 12u) ^ v12106;
                uint v12125 = (((v12117 & 0xffffffu) * (((v12115 >> 12u) ^ v12115) & 0xffffffu)) + (v12102 ^ (v12102 >> 12u))) & 0xffffffu;
                float v12143 = mad(min(max(mad(1.4901161e-08f, (float)v12125, f16tof32(p12094) + (-0.125)), 0.0625), 0.9375), 2.0, -1.0);
                float v12144 = mad(min(max(mad(1.4901161e-08f, (float)(0xffffffu & ((v12125 * (((v12110 >> 12u) ^ v12110) & 0xffffffu)) + v12117)), f16tof32(p12094 >> 16u) + (-0.125)), 0.0625), 0.9375), 2.0, -1.0);
                float v12146 = (v12144 + v12143) * 0.5;
                float v12149 = (v12143 - v12144) * 0.5;
                float v12156 = (1.0 - abs(v12146)) - abs(v12149);
                float v12158 = 1.0 - abs(v12156);
                float v12168 = select(or(0.0 < v12158, 0.0 > v12158), 0.7853982 * mad(asfloat(0x7fffffffu & asuint(v12149)) - asfloat(0x7fffffffu & asuint(v12146)), 1.0 / v12158, 1.0), 0.0);
                float v12173 = mad(v12168, 0.15915494, -trunc(0.15915494 * v12168));
                float v12174 = -v12158;
                float v12178 = (v12173 - round(v12173)) * 6.2831855;
                float v12179 = cos(v12178);
                float v12182 = sin(v12178);
                float v12185 = sqrt(mad(v12174, v12158, 2.0)) * v12158;
                float v12191 = mad(v12174, v12158, 1.0);
                float v12194 = select(0.0 > v12146, -abs(v12179), asfloat(0x7fffffffu & asuint(v12179))) * v12185;
                float v12204 = select(0.0 > v12149, -abs(v12182), asfloat(0x7fffffffu & asuint(v12182))) * v12185;
                float v12208 = select(0.0 > v12156, -abs(v12191), asfloat(0x7fffffffu & asuint(v12191)));
                p12219 = mad(v12208, v81, mad(v12204, v101, v12194 * v102)); p12220 = mad(v12208, v82, mad(v12204, v105, v12194 * v106));
                p12221 = mad(v80, v12208, mad(v12204, v82, v12194 * v91));
            }
            bool v12222 = !v12020;
            [branch] if (and(v12019, v12222)) { // 12218
                p12288 = p12219; p12289 = p12220; p12290 = p12221;
            } else {
                [branch] if (v12222) { // 12224
                    p12288 = p12219; p12289 = p12220; p12290 = p12221;
                } else {
                    uint v12226 = v12015 - 24u;
                    float v12232 = frac(mad(0.125, 0.5 + ((float)v12226), v257));
                    float v12236 = mad(select(v12232 >= 1.0, 0.99999994, v12232), 2.0, -1.0);
                    float v12237 = mad(4.656613e-10f, (float)(v211 ^ reversebits(v12226)), -1.0);
                    bool v12240 = abs(v12236) > abs(v12237);
                    float v12251 = select(v12240, 0.7853982 * select(v12237 == 0.0, 0.0, mul_(v12237, 1.0 / v12236)), mad(select(v12236 == 0.0, 0.0, v12236 * (1.0 / v12237)), -0.7853982, 1.5707964));
                    float v12254 = 0.71414286 * select(v12240, v12236, v12237);
                    float v12257 = mad(v12251, 0.15915494, -trunc(0.15915494 * v12251));
                    float v12260 = (v12257 - round(v12257)) * 6.2831855;
                    float v12263 = v12254 * sin(v12260);
                    float v12264 = v12254 * cos(v12260);
                    float v12276 = -sqrt(mad(-v12264, v12264, mad(-v12263, v12263, 1.0)));
                    p12288 = mad(v12276, v81, -mad(v12263, v101, v12264 * v102)); p12289 = mad(v12276, v82, -mad(v12263, v105, v12264 * v106));
                    p12290 = mad(v12276, v80, -mad(v12263, v82, v12264 * v91));
                }
            }
            float v12292 = abs(p12288);
            float v12294 = abs(p12289);
            float v12303 = sqrt(1.0 - abs(p12290));
            uint v12305 = p12010 + 1u;
            float v12307 = min(v12292, v12294) * (1.0 / ((5.421011e-20f) + max(v12292, v12294)));
            float v12312 = mad(mad(mad(mad(mad(v12307, -0.025139097, 0.041903883), v12307, 0.08817707), v12307, -0.24733374), v12307, 0.0061572017), v12307, 0.63622653);
            bool v12316 = 0.0 > p12290;
            float v12317 = select(v12292 < v12294, mad(-v12312, v12307, 0.99999595), mad(v12312, v12307, 4.0675855e-06f));
            float v12318 = -v12317;
            float v12319 = mad(v12303, v12318, v12303);
            float v12332 = mad(asfloat(select(v12316, asuint(mad(v12318, v12303, 1.0)), asuint(v12319)) ^ (0x80000000u & asuint(p12288))), 0.5, 0.5);
            float v12334 = mad(asfloat(select(v12316, asuint(1.0 - v12319), asuint(v12317 * v12303)) ^ (0x80000000u & asuint(p12289))), 0.5, 0.5);
            bool v12338 = 0.5 < v12332;
            bool v12341 = 0.5 < v12334;
            uint v12356 = select(and(0.5 > v12334, v12338), 3u, select(and(v12341, 0.5 > v12332), 2u, select(and(v12341, v12338), 1u, 0u)));
            uint v12362 = ((((uint)mad(4095.5, asfloat(select(v12316, asuint(1.0 - v12319), asuint(v12317 * v12303)) ^ (0x80000000u & asuint(p12289))), 4095.5)) << 13u) | ((uint)mad(4095.5, asfloat(select(v12316, asuint(mad(v12318, v12303, 1.0)), asuint(v12319)) ^ (0x80000000u & asuint(p12288))), 4095.5))) | (select(0.0 < mad(0.5, abs(asfloat(select(v12316, asuint(mad(v12318, v12303, 1.0)), asuint(v12319)) ^ (0x80000000u & asuint(p12288)))) + (-0.5), (abs(asfloat(select(v12316, asuint(1.0 - v12319), asuint(v12317 * v12303)) ^ (0x80000000u & asuint(p12289)))) + (-0.5)) * 0.5), 4u | v12356, v12356) << 26u);
            before_ = v12362;
            u2[min(v836 + v12015, 0x7ffffffu)] = float4(asfloat(select(or(v12019, v12020), v12362, 0x80000000u | v12362)), asfloat(select(or(v12019, v12020), v12362, 0x80000000u | v12362)), asfloat(select(or(v12019, v12020), v12362, 0x80000000u | v12362)), asfloat(select(or(v12019, v12020), v12362, 0x80000000u | v12362)));
            [branch] if (v12305 == 4u) { // 12287
                break;
            } else {
                p12010 = v12305; p12011 = p12288; p12012 = p12289; p12013 = p12290;
            }
        }
    const uint clears = min(v30.y, 16u); const float2 dims3 = t0.Load<float2>(1796u + ((v3.w >> 28u) & 12u));
    [loop] for (uint c0 = 0u; c0 < clears; ++c0) {
        const uint w = (((asuint(dims3.x) * c0) * asuint(dims3.y) + v9) << 7u) + v10;
        u3[min(w, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 32u, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 64u, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 96u, 0x7ffffffu)] = 9.1834e-41f;
    }
        [branch] if (v218) { // 12368
            uint v12378 = 0x3c6ef35fu + (v52 * 0xc083c5u);
            uint v12379 = 0x3c6ef35fu + ((v12007.z & 0xffffffu) * 0xc083c5u);
            uint v12381 = v12379 & 0xffffffu;
            uint v12385 = (0x3c6ef35fu + (v53 * 0xc083c5u)) + ((v12378 & 0xffffffu) * v12381);
            uint v12386 = v12385 & 0xffffffu;
            uint v12390 = v12378 + (v12386 * v12381);
            uint v12395 = v12379 + (v12386 * (v12390 & 0xffffffu));
            uint v12397 = v12390 ^ (v12390 >> 12u);
            float v12398 = max(0.0, mad(0.0625, (float)(v52 / v831.z), -0.5));
            float v12401 = frac(v12398);
            uint v12405 = (v12395 ^ (v12395 >> 12u)) & 0xffffffu;
            uint v12408 = (((v12397 & 0xffffffu) * v12405) + (v12385 ^ (v12385 >> 12u))) & 0xffffffu;
            uint4 v12412 = b128[9u];
            float v12419 = max(0.0, mad(0.0625, (float)(v53 / v831.z), -0.5));
            float v12422 = frac(v12419);
            uint v12427 = v12412.y + 0xffffffffu;
            uint v12429 = ((uint)(int)v12398) + ((uint)(select(v12401 >= 1.0, 0.99999994, v12401) > ((5.9604645e-08f) * ((float)(0xffffffu & ((v12408 * v12405) + v12397))))));
            uint v12432 = select((int)v12429 < (int)0u, v12429, 0u);
            uint v12434 = select((int)v12429 > (int)0u, v12429, 0u);
            uint v12436 = select((int)v12434 < (int)v12427, v12434, v12427);
            uint v12440 = ((uint)(int)v12419) + ((uint)(select(v12422 >= 1.0, 0.99999994, v12422) > ((5.9604645e-08f) * ((float)v12408))));
            uint v12442 = v12412.x + 0xffffffffu;
            uint v12444 = select((int)v12440 < (int)0u, v12440, 0u);
            uint v12446 = select((int)v12440 > (int)0u, v12440, 0u);
            uint v12448 = select((int)v12446 < (int)v12442, v12446, v12442);
            uint v12451 = (v12412.x * select((int)v12432 > (int)v12436, v12432, v12436)) + select((int)v12444 > (int)v12448, v12444, v12448);
            u4[min(v9, 0x7ffffffu)] = float4(asfloat(v839 | (v12451 << 8u)), asfloat(v839 | (v12451 << 8u)), asfloat(v839 | (v12451 << 8u)), asfloat(v839 | (v12451 << 8u)));
            uint v12456 = v12451 << 2u;
            uint v12462; u1.InterlockedAdd(min(max(v12456, v12456 + ((v3.w >> 16u) & 12u)), 0x7fffffc0u), v839, v12462);
            return;
        } else {
            to = 12370u;
        }
    } else {
    const uint clears = min(v30.y, 16u); const float2 dims3 = t0.Load<float2>(1796u + ((v3.w >> 28u) & 12u));
    [loop] for (uint c0 = 0u; c0 < clears; ++c0) {
        const uint w = (((asuint(dims3.x) * c0) * asuint(dims3.y) + v9) << 7u) + v10;
        u3[min(w, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 32u, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 64u, 0x7ffffffu)] = 9.1834e-41f; u3[min(w + 96u, 0x7ffffffu)] = 9.1834e-41f;
    }
        to = 12370u;
    }
    [branch] if (to == 12370u) {
        return;
    }
}
