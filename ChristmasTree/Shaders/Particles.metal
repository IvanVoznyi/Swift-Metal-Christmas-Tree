//
//  Particles.metal
//  The air of the room: lights at different distances, and dust that flies with the wind.
//  Nothing here has a hard edge. The further away from the plane of focus, the larger and softer a light becomes.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// The eye of the camera is open for this part of the loop. What moves in that time leaves a streak.
constant float shutter = 0.00045;

/// How far the light of a particle runs out. 1 is normal.
constant float softness = 1.0;

/// Where a particle is on the canvas around the middle of the screen, before perspective.
/// `later` is a small step in time. The start of its way is not wrapped twice, so a streak never crosses the screen.
static float2 driftPlace(Particle particle, float2 room, float later, constant TreeUniforms &uniforms)
{
    float now = uniforms.moment, then = now + later;
    // Gusts: all dust gets faster and slower together. Three of them fit into the loop.
    float gust = 0.80 / (fullTurn * 3.0);
    float blown = particle.wind * (then + gust * sin(fullTurn * 3.0 * then));
    float blownNow = particle.wind * (now + gust * sin(fullTurn * 3.0 * now));
    float2 start = particle.place.xy;
    float2 way = float2(fract(start.x + blownNow) + blown - blownNow,
                        fract(start.y + particle.rise * now) + particle.rise * later);
    float2 place = (way * 2.0 - 1.0) * room;

    // Whirls. Neighbours have nearly the same phase, so they turn together, as in real air.
    float time = fullTurn * then;
    float2 whirl = float2(sin(3.0 * time + 0.011 * place.y + 0.4 * particle.phase), sin(4.0 * time + 0.009 * place.x + 0.5 * particle.phase))
                 + 0.5 * float2(sin(7.0 * time + 0.023 * place.y + particle.phase), sin(6.0 * time + 0.019 * place.x + particle.phase));
    return place + whirl * (particle.wind > 0.0 ? float2(16.0, 34.0) : float2(9.0, 5.0));
}

struct ParticleVertex {
    float4 position [[position]];
    half3 color;
    float2 place;                      // along the streak and across it, in pixels
    float reach;                       // half of the length of the streak
    float core;
    float melt;                        // 0: a disc with a soft edge, 1: only a glow, brightest in the middle
    float2 offset;                     // from the middle, in pixels of the screen
    float flare;                       // strength of the rays
};

vertex ParticleVertex particleVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                     constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                     const device Particle *particles [[buffer(BufferIndexElements)]],
                                     texture2d<float> body [[texture(TextureIndexBody)]])
{
    Particle particle = particles[instanceID];
    float z = particle.place.z, scale = uniforms.cameraDistance / (uniforms.cameraDistance - z);
    float2 room = 0.5 * uniforms.viewportSize / uniforms.unit + 60.0;

    // The camera moves a little from side to side. What is far away stays behind, what is near runs ahead.
    float2 view = float2(46.0 * loopWave(1.0, 0.0, uniforms), 16.0 * loopWave(2.0, 1.0, uniforms)) * z / 1400.0;
    float2 seen = driftPlace(particle, room, 0.0, uniforms);
    float2 streak = (driftPlace(particle, room, particle.wind > 0.0 ? shutter : 0.0, uniforms) - seen) * uniforms.unit;
    float3 place = float3((seen + view - float2(0, uniforms.shift)) / scale, z);

    // The circle of confusion of a real lens. The focus wanders slowly into the depth and comes back,
    // so the lights behind the tree melt and become clear again.
    float focus = -450.0 + 450.0 * loopWave(1.0, -0.5 * M_PI_F, uniforms);
    float blur = 72.0 * abs(z - focus) / (uniforms.cameraDistance - z);
    if (particle.wind > 0.0) blur *= 0.018;                 // dust is so fine that it never becomes a large disc
    float size = particle.size * scale + blur;

    float2 edge = 1.0 - abs(seen) / room;
    float strength = particle.strength * (0.66 + 0.34 * loopWave(particle.rate, particle.phase, uniforms));
    strength *= smoothstep(0.0, 0.07, edge.y) * smoothstep(0.0, 0.05, edge.x) * (particle.wind > 0.0 ? uniforms.dustOpacity : uniforms.backgroundOpacity);
    // The same light on a larger area is weaker.
    bool isDust = particle.wind > 0.0;
    float wanted = size * uniforms.unit * (isDust ? 1.9 : 1.45) * softness;
    float core = max(wanted, 1.3), reach = 0.5 * length(streak);
    strength *= pow(particle.size / size, isDust ? 0.95 : 0.56) * core / (core + 0.55 * reach);
    strength *= min(wanted * wanted / (core * core), 1.0);   // smaller than a pixel: darker instead
    // Nothing floats under the floor, and the middle of the picture belongs to the tree.
    float depth = 640.0 - place.y * scale;
    strength *= 1.0 - smoothstep(1040.0, 1100.0, depth + size);
    float nearTree = exp(-pow(place.x * scale / (90.0 + 0.55 * treeRadius(depth)), 2.0)) * smoothstep(200.0, 320.0, depth);
    strength *= 1.0 - (particle.wind > 0.0 ? 0.55 : (z > 0.0 ? 1.0 : 0.65)) * nearTree;
    strength *= notHidden(place, body, uniforms);

    // Now and then each one shines. A grain of dust turns and flashes for a moment, a lamp swells slowly.
    float wave = 0.5 + 0.5 * loopWave(particle.rate, 2.3 * particle.phase, uniforms);
    float shine = isDust ? pow(wave, 14.0) : pow(wave, 4.0);
    strength *= 1.0 + (isDust ? 3.6 : mix(1.8, 0.25, smoothstep(12.0, 45.0, blur))) * shine;
    float sharp = 1.0 - smoothstep(1.5, 9.0, blur);

    ParticleVertex out;
    out.flare = particle.strength > (isDust ? 1.7 : 0.9) ? shine * sharp : 0.0;
    // Close to the focus a light is a glowing point. Then it opens to a soft disc, and far away it melts into the dark.
    out.melt = isDust ? 1.0 : 1.0 - 0.65 * smoothstep(2.0, 9.0, blur) * (1.0 - smoothstep(16.0, 48.0, blur));
    float margin = core * 2.3 + 1.0;
    if (out.flare > 0.03) margin = max(margin, 15.0 * uniforms.unit);
    float2 along = reach > 0.01 ? streak / (2.0 * reach) : float2(1, 0), across = float2(-along.y, along.x);
    out.place = (float2(vertexID & 1, vertexID >> 1) * 2.0 - 1.0) * float2(reach + margin, margin);
    out.position = strength < 0.0012 ? float4(-2, -2, 0, 1)
                 : screenPosition(pixelOf(place, uniforms) + along * out.place.x + across * out.place.y, uniforms);
    out.offset = (along * out.place.x + across * out.place.y) / uniforms.unit;
    out.color = half3(particle.color * strength);
    out.reach = reach;
    out.core = core;
    return out;
}

fragment half4 particleFragment(ParticleVertex in [[stage_in]])
{
    // Distance to a line. If nothing moves it is a point, and the streak is a disc.
    float distance = length(float2(max(abs(in.place.x) - in.reach, 0.0), in.place.y));
    float far = distance / in.core;
    float glow = exp(-2.4 * far * far) + 0.10 * exp(-0.9 * far * far);
    float disc = (1.0 - smoothstep(0.35, 1.15, far)) * (0.62 + 0.16 * far * far) + 0.10 * exp(-0.9 * far * far);
    float light = mix(disc, glow, in.melt) * (1.0 - smoothstep(1.7, 2.3, far));
    if (in.flare > 0.03) {             // four faint rays in a round glow
        float2 cross = abs(in.offset);
        float rays = exp(-cross.x * 1.9) * exp(-cross.y * 0.36) + exp(-cross.y * 1.9) * exp(-cross.x * 0.36);
        float away = dot(in.offset, in.offset);
        light += in.flare * (0.45 * rays + 0.20 * exp(-0.045 * away)) * (1.0 - smoothstep(90.0, 210.0, away));
    }
    if (light <= 0.0) discard_fragment();
    return half4(in.color * half(light), 1.0h);
}
