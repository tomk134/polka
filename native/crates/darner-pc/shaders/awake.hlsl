// One group that only counts, so that the card has something to do on a black screen (src/render/awake.rs). Its sums go to a buffer nobody reads: no
// compiler leaves it out. Each step waits for the last, so it takes every card about as long.
//
//   dxc -T cs_6_0 -E main -Fo awake.dxil awake.hlsl
//
// From Tequila's cardawake.rs, by way of Polka's (GPL-3.0-or-later).
#define RS "RootConstants(num32BitConstants=1, b0), UAV(u0)"
cbuffer Rounds : register(b0) {
    uint rounds;
};
RWByteAddressBuffer sums : register(u0);

[RootSignature(RS)]
[numthreads(64, 1, 1)]
void main(uint3 at : SV_DispatchThreadID) {
    uint x = at.x;
    [loop]
    for (uint i = 0; i < rounds; i++)
        x = x * 1664525u + 1013904223u;
    sums.Store(at.x * 4, x);
}
