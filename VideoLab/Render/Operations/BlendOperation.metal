//
//  BlendOperation.metal
//  VideoLab
//
//  Created by Bear on 2020/8/5.
//  Copyright © 2020 Chocolate. All rights reserved.
//

#include <metal_stdlib>
#include "OperationShaderTypes.h"
#include "BlendModeConstants.h"

using namespace metal;

vertex SingleInputVertexIO blendOperationVertex(const device packed_float2 *position [[ buffer(0) ]],
                                                const device packed_float2 *texturecoord [[ buffer(1) ]],
                                                constant float4x4& modelView [[ buffer(2) ]],
                                                constant float4x4& projection [[ buffer(3) ]],
                                                uint vid [[vertex_id]])
{
    SingleInputVertexIO outputVertices;
    
    outputVertices.position = projection * modelView * float4(position[vid], 0, 1.0);
    outputVertices.textureCoordinate = texturecoord[vid];
    
    return outputVertices;
}

half4 normalBlend(half3 Sca, half3 Dca, half Sa, half Da) {
    half4 blendColor;
    blendColor.rgb = Sca + Dca * (1.0 - Sa);
    blendColor.a = Sa + Da - Sa * Da;
    return blendColor;
}

half4 darken(half3 Sca, half3 Dca, half Sa, half Da) {
    half4 blendColor;
    blendColor.rgb = min(Sca * Da, Dca * Sa) + Sca * (1.0 - Da) + Dca * (1.0 - Sa);
    blendColor.a = Sa + Da - Sa * Da;
    return blendColor;
}

half4 multiply(half3 Sca, half3 Dca, half Sa, half Da) {
    half4 blendColor;
    blendColor.rgb = Sca * Dca + Sca * (1.0 - Da) + Dca * (1.0 - Sa);
    blendColor.a = Sa + Da - Sa * Da;
    return blendColor;
}

// Convert straight RGB only. Extended sRGB preserves negative channels and HDR highlights.
static float4 graphicsEncoded(float4 c) {
    if (c.a <= 0) return float4(0);
    float3 v = c.rgb / c.a;
    float3 rgb = float3(dot(v, float3(1.660491, -0.587641, -0.072850)),
                        dot(v, float3(-0.124550, 1.132900, -0.008350)),
                        dot(v, float3(-0.018151, -0.100579, 1.118730)));
    float3 x = abs(rgb);
    float3 encoded = select(1.055f * pow(x, float3(1.0f / 2.4f)) - 0.055f,
                            x * 12.92f, x <= 0.0031308f);
    return float4(sign(rgb) * encoded * c.a, c.a);
}

static half4 graphicsLinear(float4 c) {
    if (c.a <= 0) return half4(0);
    float3 x = abs(c.rgb / c.a);
    float3 v = sign(c.rgb) * select(pow((x + 0.055f) / 1.055f, float3(2.4f)),
                                    x / 12.92f, x <= 0.04045f);
    float3 rgb = float3(dot(v, float3(0.627404, 0.329283, 0.043313)),
                        dot(v, float3(0.069097, 0.919540, 0.011363)),
                        dot(v, float3(0.016391, 0.088013, 0.895596)));
    return half4(float4(rgb * c.a, c.a));
}

fragment half4 blendOperationFragment(SingleInputVertexIO fragmentInput [[stage_in]],
                                      texture2d<half> inputTexture [[texture(0)]],
                                      half4 backColor [[color(0)]],
                                      constant int& blendMode [[ buffer(1) ]],
                                      constant float& blendOpacity [[ buffer(2) ]],
                                      constant float& sdrGraphics [[ buffer(3) ]])
{
    constexpr sampler quadSampler;
    half4 sourceColor = inputTexture.sample(quadSampler, fragmentInput.textureCoordinate);
    
    if (sdrGraphics > 0 && blendMode == BlendModeNormal) {
        if (sourceColor.a <= 0 || blendOpacity <= 0) return backColor;
        if (sourceColor.a == 1 && blendOpacity == 1) return sourceColor;
        float4 src = graphicsEncoded(float4(sourceColor)) * blendOpacity;
        return graphicsLinear(src + graphicsEncoded(float4(backColor)) * (1.0f - src.a));
    }
    half3 Sca = sourceColor.rgb;
    half3 Dca = backColor.rgb;
    half Sa = sourceColor.a;
    half Da = backColor.a;
    
    half4 blendColor;
    if (blendMode == BlendModeNormal) {
        blendColor = normalBlend(Sca, Dca, Sa, Da);
    } else if (blendMode == BlendModeDarken) {
        blendColor = darken(Sca, Dca, Sa, Da);
    } else if (blendMode == BlendModeMultiply) {
        blendColor = multiply(Sca, Dca, Sa, Da);
    } else {
        blendColor = half4(0.0, 0.0, 0.0, 1.0);
    }

    return mix(backColor, blendColor, blendOpacity);
}
