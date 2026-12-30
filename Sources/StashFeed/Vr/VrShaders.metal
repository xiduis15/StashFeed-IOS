#include <metal_stdlib>
using namespace metal;

// Same layout as VrUniforms in VrVideoView.swift.
struct VrUniforms {
    float3x3 view;
    float2 halfSize;
    float eyeWidth;
};

struct VrVertex {
    float4 position [[position]];
    float2 screen;
};

// One triangle that covers the whole screen.
vertex VrVertex vrVertex(uint id [[vertex_id]]) {
    float2 corner = float2(id == 1 ? 3.0 : -1.0, id == 2 ? 3.0 : -1.0);
    VrVertex out;
    out.position = float4(corner, 0.0, 1.0);
    out.screen = corner;
    return out;
}

// For every pixel, works out the direction looked at and reads the video there (half
// equirectangular, 180° x 180°). The left eye is the left half of a side-by-side frame. uv stays
// 0.1 % away from the borders so the other eye never bleeds in; beyond the 180° it fades to black.
fragment float4 vrFragment(VrVertex in [[stage_in]],
                           constant VrUniforms &uniforms [[buffer(0)]],
                           texture2d<float> video [[texture(0)]]) {
    constexpr sampler videoSampler(filter::linear, address::clamp_to_edge);
    float3 d = normalize(uniforms.view * float3(in.screen * uniforms.halfSize, -1.0));
    float lon = atan2(d.x, -d.z);
    float lat = asin(clamp(d.y, -1.0, 1.0));
    float inside = 1.0 - smoothstep(M_PI_F * 0.49, M_PI_F * 0.5, abs(lon));
    // The texture starts at the top.
    float2 uv = clamp(float2(lon, -lat) / M_PI_F + 0.5, 0.001, 0.999);
    uv.x *= uniforms.eyeWidth;
    return float4(video.sample(videoSampler, uv).rgb * inside, 1.0);
}
