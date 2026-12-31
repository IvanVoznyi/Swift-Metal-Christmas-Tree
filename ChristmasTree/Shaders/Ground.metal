//
//  Ground.metal
//  A wet, icy floor that mirrors the shining tree. It reads the finished picture, so every light that
//  moves, pulses or changes its color does the same on the ground.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// Where the trunk touches the floor, and the far edge of the floor. Depths on the canvas.
constant float contact = 1136.0;
constant float farEdge = 1108.0;

struct GroundVertex { float4 position [[position]]; };

/// Only the part of the screen below the far edge.
vertex GroundVertex groundVertex(uint vertexID [[vertex_id]],
                                 constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    float top = (640.0 - farEdge + uniforms.shift) * uniforms.unit / (0.5 * uniforms.viewportSize.y);
    return { float4(float(vertexID & 1) * 2.0 - 1.0, (vertexID >> 1) ? top : -1.0, 0, 1) };
}

/// The small copy of the tree. Ask it with a place on the canvas and a blur in design pixels.
struct MirrorPicture {
    texture2d<float> picture;
    float unit, shift;
    float2 scale;

    float3 operator()(float x, float depth, float blur) const {
        constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_zero);
        float2 uv = float2(x, depth - 640.0 - shift) * scale + 0.5;
        // One texel of the sharpest version is four real pixels.
        float sharpness = log2(max(blur * unit / 4.0, 1.0));
        return min(picture.sample(smooth, uv, level(sharpness)).rgb, 5.0);
    }
};

fragment half4 groundFragment(GroundVertex in [[stage_in]],
                              constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                              texture2d<float> picture [[texture(TextureIndexSource)]])
{
    float2 canvas = (in.position.xy - 0.5 * uniforms.viewportSize) / uniforms.unit;
    canvas.y += 640.0 + uniforms.shift;
    float below = canvas.y - farEdge;

    MirrorPicture look = { picture, uniforms.unit, uniforms.shift, uniforms.unit / uniforms.viewportSize };

    // The floor seen from the side: things far away are pressed together, so the pattern is flat and wide.
    float z = uniforms.cameraDistance * (1.0 - 495.0 / max(canvas.y - 640.0, 1.0));
    float2 floorPlace = float2(canvas.x, z);
    float waves = noise(floorPlace * float2(0.020, 0.028)) - 0.5;
    float ripples = noise(floorPlace * float2(0.030, 0.060) + 40.0) - 0.5;
    float wet = smoothstep(0.20, 0.85, noise(floorPlace * float2(0.0075, 0.012) + 90.0));
    float bend = (16.0 * waves + 9.0 * ripples) * smoothstep(0.0, 60.0, below);

    // 1. Rough parts. A light draws a long streak towards us, so we collect light from many heights.
    float3 streaks = 0.0;
    float weights = 0.0;
    float middle = 985.0 - 3.3 * below;
    for (int i = 0; i < 20; i++) {
        float t = (float(i) + 0.5) / 20.0 * 2.0 - 1.0;
        float weight = exp(-2.2 * t * t);
        float3 found = look(canvas.x + bend * (1.0 + 0.5 * t), middle + 120.0 * t, 4.0 + 0.030 * below);
        // Lamps leave a streak, the dim branches between them do not.
        float brightness = max3(found.r, found.g, found.b);
        streaks += weight * found * brightness / (brightness + 0.35);
        weights += weight;
    }
    streaks /= weights;
    // Many colors mixed together turn grey. Wet ground at night keeps them strong.
    streaks = max(mix(float3(dot(streaks, float3(0.30, 0.59, 0.11))), streaks, 1.4), 0.0);

    // 2. Wet parts are a mirror: the trunk and the lights under the branches stand on their heads.
    float mirrorDepth = 2.0 * contact - canvas.y;
    float3 mirror = canvas.y > contact - 4.0 ? look(canvas.x + 0.6 * bend, mirrorDepth, 1.5 + 0.09 * below) : float3(0);

    // 3. The whole tree throws a soft light around it.
    float3 around = look(canvas.x * 0.8, 860.0, 150.0) + 0.6 * look(canvas.x * 0.7, 640.0, 220.0);

    // A flat look at a floor mirrors much more than a steep one. The far floor is a mirror, the near one drinks the light.
    float flat = mix(1.0, 0.80 + 1.30 * exp(-below / 80.0), uniforms.warmth);

    float grain = 0.55 + 0.9 * noise(floorPlace * float2(0.16, 0.22) + 7.0);
    float3 light = streaks * (0.20 + 1.00 * wet) * (0.95 + 0.8 * ripples) + mirror * (0.12 + 0.75 * wet) * (1.0 - 0.75 * smoothstep(80.0, 260.0, below))
                 + around * mix(0.022, 0.040, uniforms.warmth) * grain;
    light *= flat;

    // Ice crystals: here and there one catches the light for a moment.
    float2 cell = floor(floorPlace * float2(0.22, 0.10)), inside = fract(floorPlace * float2(0.22, 0.10)) - 0.5;
    float luck = hash(cell + 3.0);
    if (luck > 0.985) {
        float beat = 0.5 + 0.5 * loopWave(3.0 + floor(9.0 * hash(cell + 11.0)), fullTurn * hash(cell + 23.0), uniforms);
        float spark = exp(-dot(inside, inside) * 16.0) * pow(beat, 8.0);
        light += spark * 5.0 * (around + streaks);
    }

    // Behind the trunk the floor ends in the dark, and close to us it leaves the light of the tree.
    float reach = smoothstep(0.0, 44.0, below) * exp(-canvas.x * canvas.x / 105000.0) * (1.0 - 0.85 * smoothstep(40.0, 260.0, below));
    // The foot of the trunk stands in its own way.
    float foot = 1.0 - smoothstep(24.0, 40.0, abs(canvas.x)) ;
    reach *= 1.0 - foot * (1.0 - smoothstep(contact - 2.0, contact + 4.0, canvas.y));
    return half4(half3(light * reach), 1.0h);
}
