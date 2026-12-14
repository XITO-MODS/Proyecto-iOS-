#include <metal_stdlib>
using namespace metal;

struct SceneVertexIn {
    float3 position [[attribute(0)]];
    float3 normal   [[attribute(1)]];
};

struct SceneUniforms {
    float4x4 viewProjection;
    float4x4 modelMatrix;
    float4   baseColor;
};

struct SceneVertexOut {
    float4 position [[position]];
    float3 normal;
    float4 color;
};

vertex SceneVertexOut scene_vertex(SceneVertexIn in [[stage_in]],
                                   constant SceneUniforms &u [[buffer(1)]]) {
    SceneVertexOut out;
    float4 worldPos = u.modelMatrix * float4(in.position, 1.0);
    out.position = u.viewProjection * worldPos;
    out.normal = normalize((u.modelMatrix * float4(in.normal, 0.0)).xyz);
    out.color = u.baseColor;
    return out;
}

fragment float4 scene_fragment(SceneVertexOut in [[stage_in]]) {
    float3 lightDir = normalize(float3(0.4, 0.8, 0.5));
    float ndotl = max(dot(normalize(in.normal), lightDir), 0.25);
    return float4(in.color.rgb * ndotl, 1.0);
}

struct PostProcessUniforms {
    float4 outlineColor;
    float4 outlineParams;
    float4 colorblindRow0;
    float4 colorblindRow1;
    float4 colorblindRow2;
    float4 filterParams;
};

struct PostVertexOut {
    float4 position [[position]];
    float2 uv;
};

vertex PostVertexOut post_vertex(uint vid [[vertex_id]]) {
    float2 positions[3] = { float2(-1, -1), float2(3, -1), float2(-1, 3) };
    PostVertexOut out;
    out.position = float4(positions[vid], 0.0, 1.0);
    out.uv = positions[vid] * 0.5 + 0.5;
    out.uv.y = 1.0 - out.uv.y;
    return out;
}

static float linearizeDepth(float d, float nearZ, float farZ) {
    return (nearZ * farZ) / max(0.0001, farZ - d * (farZ - nearZ));
}

fragment float4 post_fragment(PostVertexOut in [[stage_in]],
                              texture2d<float> colorTex [[texture(0)]],
                              depth2d<float> depthTex [[texture(1)]],
                              constant PostProcessUniforms &u [[buffer(0)]]) {
    constexpr sampler s(mag_filter::linear, min_filter::linear, address::clamp_to_edge);
    float4 baseColor = colorTex.sample(s, in.uv);
    float3 rgb = baseColor.rgb;
    
    if (u.outlineParams.x > 0.5) {
        float2 texel = float2(1.0 / float(colorTex.get_width()),
                              1.0 / float(colorTex.get_height())) * u.outlineParams.y;
        float nearZ = u.outlineParams.z;
        float farZ  = u.outlineParams.w;
        
        float dC = linearizeDepth(depthTex.sample(s, in.uv), nearZ, farZ);
        float dL = linearizeDepth(depthTex.sample(s, in.uv - float2(texel.x, 0)), nearZ, farZ);
        float dR = linearizeDepth(depthTex.sample(s, in.uv + float2(texel.x, 0)), nearZ, farZ);
        float dU = linearizeDepth(depthTex.sample(s, in.uv - float2(0, texel.y)), nearZ, farZ);
        float dD = linearizeDepth(depthTex.sample(s, in.uv + float2(0, texel.y)), nearZ, farZ);
        
        float edge = abs(dC - dL) + abs(dC - dR) + abs(dC - dU) + abs(dC - dD);
        float edgeMask = smoothstep(0.35, 1.2, edge);
        rgb = mix(rgb, u.outlineColor.rgb, edgeMask * u.outlineColor.a);
    }
    
    float3x3 cbMat = float3x3(u.colorblindRow0.xyz, u.colorblindRow1.xyz, u.colorblindRow2.xyz);
    float3 cbColor = cbMat * rgb;
    rgb = mix(rgb, cbColor, clamp(u.filterParams.x, 0.0, 1.0));
    
    if (u.filterParams.y > 0.5) {
        float k = u.filterParams.z;
        rgb = clamp((rgb - 0.5) * k + 0.5, 0.0, 1.0);
    }
    
    return float4(rgb, 1.0);
}
