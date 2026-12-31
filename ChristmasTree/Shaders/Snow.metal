//
//  Snow.metal
//  Snowflakes that glide down around the tree. Their pictures come from Crystals.metal.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

struct SnowVertex {
    float4 position [[position]];
    float2 local;                      // the crystal goes from -1 to 1
    half3 light [[flat]];
    float blur [[flat]];               // in the same unit as `local`
    float pixel [[flat]];              // one real pixel, in the same unit
    float2 turn [[flat]];              // the direction of its first arm on the screen
    float2 tilt [[flat]];              // how the whole plate leans
    float uneven [[flat]];             // 1: the arms are not equally long
    float2 dice [[flat]];
    uint crystal [[flat]];
};

vertex SnowVertex snowVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                             constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                             const device Snowflake *flakes [[buffer(BufferIndexElements)]],
                             texture2d<float> body [[texture(TextureIndexBody)]])
{
    Snowflake flake = flakes[instanceID];
    float z = flake.place.z, scale = uniforms.cameraDistance / (uniforms.cameraDistance - z);
    float now = fullTurn * uniforms.moment;

    // Down, and in again at the top. The room is larger than the picture, so nobody sees the jump.
    float2 room = 0.5 * uniforms.viewportSize / uniforms.unit + 70.0;
    float2 way = float2(flake.place.x, fract(flake.place.y - flake.falls * uniforms.moment)) * 2.0 - 1.0;
    float2 seen = way * room;

    // A flake glides like a sheet of paper: it leans to one side, slides there, slows down and comes back.
    // The way is a bowl, deepest in the middle. Slow swings are wide ones.
    float swing = flake.swings * now + flake.phase, wide = 120.0 / flake.swings;
    seen += scale * wide * float2(sin(swing), -0.22 * cos(2.0 * swing));
    // Soft gusts. Neighbours have nearly the same phase, so the air carries them together.
    seen.x += scale * (42.0 * sin(now + 0.006 * way.y * room.y + 0.3 * flake.phase) + 14.0 * sin(3.0 * now + 0.011 * way.y * room.y + flake.phase));

    // The same small movement of the camera as in Particles.metal.
    float2 view = float2(46.0 * loopWave(1.0, 0.0, uniforms), 16.0 * loopWave(2.0, 1.0, uniforms)) * z / 1400.0;
    float3 place = float3((seen + view - float2(0, uniforms.shift)) / scale, z);

    // The plate leans to the side it slides to. Most flakes only rock, a few turn over and over.
    float tumble = (flake.tumbles == 0.0 ? 0.6 * sin(3.0 * flake.phase) : flake.tumbles * now + 2.0 * flake.phase) + 0.6 * sin(swing);
    float facing = abs(cos(tumble));
    // A plate is thin from the side. A column or a ball is not.
    bool isPlate = flake.crystal <= CrystalKindRimed;
    float narrow = mix(isPlate ? 0.16 : 0.72, 1.0, facing);
    float2 hinge = float2(cos(flake.hinge), sin(flake.hinge));

    float radius = flake.size * scale * uniforms.unit;
    float blur = 5.0 * abs(z + 200.0) / (uniforms.cameraDistance - z) * uniforms.unit;
    // Nothing may be smaller than a pixel, or it flickers. The light pays for the extra area.
    float2 solid = max(radius * float2(1.0, narrow), 1.0), drawn = solid + blur;
    float spread = radius * radius * narrow / (drawn.x * drawn.y);

    float strength = flake.strength * uniforms.snowOpacity * pow(spread, 0.55);
    strength *= 0.60 + 1.5 * pow(facing, 10.0);                         // ice is a mirror: it flashes when it faces us
    strength *= smoothstep(0.0, 0.06, 1.0 - abs(way.y));
    strength *= smoothstep(-495.0, -430.0, place.y);                    // it melts on the wet floor
    strength *= notHidden(place, body, uniforms);

    // Cold in the dark room, warm close to the lamps of the tree.
    float depth = 640.0 - place.y;
    float away = length(float2(place.x, 0.6 * z)) - treeRadius(clamp(depth, TREE_TOP, TREE_BOTTOM));
    float3 color = mix(float3(0.52, 0.76, 1.15), float3(1.10, 0.80, 0.52), mix(0.75, 0.92, uniforms.warmth) * exp(-max(away, 0.0) / mix(150.0, 330.0, uniforms.warmth)));

    float2 corner = float2(vertexID & 1, vertexID >> 1) * 2.0 - 1.0, offset = corner * drawn;
    SnowVertex out;
    out.position = strength < 0.004 ? float4(-2, -2, 0, 1)
                 : screenPosition(pixelOf(place, uniforms) + hinge * offset.x + float2(-hinge.y, hinge.x) * offset.y, uniforms);
    out.light = half3(color * strength);
    out.pixel = 1.0 / sqrt(solid.x * solid.y);
    out.blur = blur * out.pixel;
    // In its own plane, it also turns like a wheel.
    float wheel = flake.wheel * now + 3.0 * flake.phase, c = cos(wheel), s = sin(wheel);
    float2 local = corner * drawn / solid;
    out.local = float2(local.x * c + local.y * s, local.y * c - local.x * s);
    out.turn = float2(hinge.x * c - hinge.y * s, hinge.y * c + hinge.x * s);
    out.tilt = float2(-hinge.y, hinge.x) * sin(tumble);
    out.uneven = flake.crystal < CrystalSizeCrystals ? 1.0 : 0.0;
    out.dice = float2(flake.phase, flake.hinge);
    out.crystal = uint(flake.crystal);
    return out;
}

/// One of the pictures from Crystals.metal, lit like a piece of clear ice.
fragment half4 snowFragment(SnowVertex in [[stage_in]],
                            texture2d_array<float> crystals [[texture(TextureIndexCrystals)]])
{
    // Six arms never grow equally long. Two slow waves around the middle make some shorter.
    float angle = atan2(in.local.y, in.local.x);
    float2 p = in.local * (1.0 + in.uneven * (0.07 * sin(angle + in.dice.x) + 0.05 * sin(2.0 * angle + in.dice.y)));

    // A smaller copy of the picture is a blurred copy. Four looks hide its large pixels.
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float copy = log2(max(0.5 * float(crystals.get_width()) * max(in.pixel, 0.45 * in.blur), 1.0));
    float4 ice = 0.0;
    for (int i = 0; i < 4; i++) {
        float2 step = float2(i & 1, i >> 1) - 0.5;
        ice += 0.25 * crystals.sample(smooth, 0.5 + 0.5 * (p + step * (0.6 * in.pixel + 0.9 * in.blur)), in.crystal, level(copy));
    }
    // Far out of focus, every shape becomes a round disc.
    float width = in.blur + 0.75 * in.pixel;
    float cover = ice.r * (1.0 - smoothstep(max(1.0 - width, 0.0), 1.0 + width, length(p))), height = ice.g;
    float2 slope = ice.ba * 2.0 - 1.0;

    // Clear ice lets the light through where it is flat, and bends it towards us at each edge.
    float edge = saturate(2.6 * length(slope));
    float body = 0.16 + 0.55 * height * height;

    // Every slope is a small mirror. It flashes when it leans exactly between us and the light.
    float2 lean = float2x2(in.turn.x, in.turn.y, -in.turn.y, in.turn.x) * slope + in.tilt;
    float2 toLight = lean - float2(-0.35, 0.45);
    float mirror = exp(-14.0 * dot(toLight, toLight));

    float amount = cover * (body + 1.5 * edge * edge + 1.6 * mirror * edge);
    float3 light = float3(in.light) * amount;
    return half4(half3(light), half(0.8 * (1.0 - exp(-1.6 * max3(light.r, light.g, light.b)))));
}
