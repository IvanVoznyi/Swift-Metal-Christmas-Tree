//
//  Lights.metal
//  Every round light: lamps in the tree, dust from the ribbon, floaters and comets.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// How strong a lamp shines right now, and how strong its flash is.
struct Pulse { float strength, size, flare; };

static Pulse pulseOf(Light light, float life, float wave)
{
    Pulse pulse = { light.strength * (0.45 + 0.35 * wave + 1.2 * pow(wave, 14.0)), light.size * (0.92 + 0.16 * wave), 0.0 };
    if (light.size < 1.3)              // small ones gather on the twigs
        pulse.strength *= 0.10 + 1.25 * smoothstep(0.30, 0.75, noise(float2(light.turn * 44.0 + 60.0, light.fall * 5.0)));
    if (light.size >= 1.6) {           // the ornaments beat like a heart: a fast flash that dies slowly
        float beat = smoothstep(0.0, 0.10, life) * exp(-3.2 * max(life - 0.10, 0.0));
        pulse = { light.strength * (0.42 + 2.5 * beat), light.size * (0.90 + 0.28 * beat), light.size > 2.3 ? beat : 0.0 };
    }
    return pulse;
}

/// Golden lamps are small bulbs with a glowing wire. One lamp in three keeps its color.
static float3 lampColor(Light light, constant TreeUniforms &uniforms)
{
    float luck = fract(light.phase * 57.31);
    float3 bulb = mix(float3(1.0, 0.33, 0.045), float3(1.0, 0.46, 0.12), fract(light.phase * 13.7));
    return mix(light.color, bulb, uniforms.goldenLamps * step(0.34, luck));
}

// MARK: - The light on the branches

/// Every lamp twice: on its own step, and on the step below, because a lamp at the lip shines down there too.
vertex GlowVertex lampGlowVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                 constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                 const device Light *lights [[buffer(BufferIndexElements)]])
{
    Light light = lights[instanceID >> 1];
    bool isBelow = instanceID & 1;
    GlowVertex nothing = { float4(-2, -2, 0, 1), 0.0, 0.0, 1.0, 1.0 };
    if (light.kind != LightKindLamp || light.size < 0.9 || light.reach > 1.055 || (isBelow && light.fall < 0.6)) return nothing;
    float life = fract(light.rate * uniforms.moment + light.phase);
    Pulse pulse = pulseOf(light, life, 0.5 + 0.5 * cos(fullTurn * life));
    float power = 0.66 * pulse.strength * min(pulse.size * pulse.size, 14.0) * (isBelow ? 0.45 : 1.0);
    float height = 3.2 + 1.7 * light.size;
    float turn = light.turn + (isBelow ? 1.0 : 0.0), fall = isBelow ? 0.22 * light.fall : light.fall;
    return glowAround(turn, fall, lampColor(light, uniforms) * power, height, 7.0 * height, vertexID);
}

/// Light gets weaker with the square of the distance, and it falls flat on needles that are far away.
fragment half4 glowFragment(GlowVertex in [[stage_in]])
{
    float distance = length(in.away) / in.reach;
    if (distance >= 1.0) discard_fragment();
    float2 away = in.away / in.height;
    float close = 1.0 / (1.0 + dot(away, away));
    float window = 1.0 - distance * distance;
    return half4(half3(in.light * close * sqrt(close) * window * window), 1.0h);
}

struct LightVertex {
    float4 position [[position]];
    half3 color;
    float2 corner;                     // -1...1
    float core;                        // radius of the core, in the same units
    float pixel;                       // one real pixel, in the same units
    float flare;                       // strength of the rays, 0 for small lights
};

vertex LightVertex lightVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                               constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                               const device Light *lights [[buffer(BufferIndexElements)]],
                               texture2d<float> body [[texture(TextureIndexBody)]])
{
    Light light = lights[instanceID];
    float life = fract(light.rate * uniforms.moment + light.phase);
    float wave = 0.5 + 0.5 * cos(fullTurn * life);
    float strength = light.strength, size = light.size;
    float3 place;
    float flare = 0.0;

    switch (light.kind) {
        case LightKindDust: {          // leaves the ribbon, sinks and goes out
            float fall = life * life;
            place = ribbonPlace(light.turn, Hair{ fullTurn * light.reach, 1.0, 0.0, 0.0, 0.0 }, uniforms);
            place.xz *= 1.0 + 0.16 * life * light.fall;
            place.y -= 34.0 * fall - 8.0 * life + 5.0 * sin(5.0 * life + 40.0 * light.phase);
            strength *= smoothstep(0.0, 0.08, life) * (1.0 - life) * (1.0 - life);
            strength *= 0.6 + 0.4 * sin(60.0 * life + 90.0 * light.phase);
            break;
        }
        case LightKindFloater: {
            float radius = 335.0 * light.reach;
            place = placed(fullTurn * light.turn, radius, light.fall + 7.0 * sin(fullTurn * life), uniforms);
            strength *= 0.60 + 0.35 * wave + 1.3 * pow(wave, 10.0);
            flare = light.size > 2.4 ? pow(wave, 6.0) : 0.0;
            break;
        }
        case LightKindComet: {
            float turn = RIBBON_TURNS * fract(light.phase + 4.0 * uniforms.moment * COMET_SPACING / RIBBON_TURNS);
            place = ribbonPlace(turn, Hair{ 0.0, 0.8, 0.0, 0.0, 0.0 }, uniforms);
            strength *= smoothstep(0.05, 0.4, turn) * (1.0 - smoothstep(RIBBON_TURNS - 0.5, RIBBON_TURNS - 0.05, turn));
            break;
        }
        default: {                     // a lamp: mostly calm, with a short bright moment
            place = skirtPlace(light.turn, light.fall, light.reach, uniforms);
            Pulse pulse = pulseOf(light, life, wave);
            strength = pulse.strength;
            size = pulse.size;
            flare = pulse.flare;
        }
    }
    strength *= notHidden(place, body, uniforms);

    float core = max(size * uniforms.unit, 0.75);
    strength *= min(size * uniforms.unit / core, 1.0);
    float radius = core * (light.size > 1.5 ? (flare > 0.05 ? 13.0 : 9.0) : 2.6) + 1.0;   // only larger lights have a wide halo

    LightVertex out;
    out.corner = float2(vertexID & 1, vertexID >> 1) * 2.0 - 1.0;
    out.position = strength < 0.004 ? float4(-2, -2, 0, 1)
                                    : screenPosition(pixelOf(place, uniforms) + out.corner * radius, uniforms);
    out.color = half3((light.kind == LightKindLamp || light.kind == LightKindFloater ? lampColor(light, uniforms) : light.color) * strength);
    out.core = core / radius;
    out.pixel = 1.0 / radius;
    out.flare = flare;
    return out;
}

fragment half4 lightFragment(LightVertex in [[stage_in]])
{
    float distance = length(in.corner);
    if (distance >= 1.0) discard_fragment();
    float disc = 1.0 - smoothstep(in.core - in.pixel, in.core + in.pixel, distance);
    float halo = exp(-1.5 * distance / in.core) * (1.0 - distance);
    float glow = 0.075 * exp(-distance * distance / (9.0 * in.core * in.core)) * (1.0 - distance);      // on the branches around it
    float heart = exp(-3.0 * distance * distance / (in.core * in.core));
    // A strong lamp is almost white in the middle and keeps its color around it.
    float3 color = float3(in.color);
    float white = (0.32 + 0.9 * in.flare) * max3(color.r, color.g, color.b);
    // Four thin rays, like a light seen through wet eyelashes.
    float2 cross = abs(in.corner) / in.core;
    float rays = (exp(-cross.x * 3.4) * exp(-cross.y * 0.42) + exp(-cross.y * 3.4) * exp(-cross.x * 0.42))
               * in.flare * (1.0 - distance);
    return half4(half3(color * (0.8 * disc + 0.75 * halo + glow + 1.1 * rays) + white * heart), 1.0h);
}
