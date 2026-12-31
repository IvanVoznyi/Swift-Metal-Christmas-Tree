//
//  Foliage.metal
//  The body of the tree: one long skirt of branches that winds down like a spiral staircase.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// Must match TreeRenderer.skirtSteps and TreeRenderer.skirtRows.
constant int skirtSteps = 1000;
constant int skirtRows = 14;

struct FoliageVertex {
    float4 position [[position]];
    float3 place;                      // turns with the tree, so the pattern sticks to it
    float turn;
    float fall;                        // 0 at the neck of a step, 1 at its lip
    float z;
    float facing;                      // 1 looks at us, 0 is the outline
};

struct FoliageOutput {
    half4 color [[color(0)]];
    float z [[color(1)]];              // everything that shines asks this picture if it is hidden
};

vertex FoliageVertex foliageVertex(uint vertexID [[vertex_id]], uint row [[instance_id]],
                                   constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    float turn = SKIRT_TURNS * float(vertexID >> 1) / float(skirtSteps);
    float fall = float(row + (vertexID & 1)) / float(skirtRows);
    float3 place = skirtPlace(turn, fall, 1.0, uniforms);

    FoliageVertex out;
    float2 pixel = pixelOf(place, uniforms);
    out.position = float4(pixel / (0.5 * uniforms.viewportSize), 0.5 - place.z / 1200.0, 1);
    float c = cos(uniforms.spin), s = sin(uniforms.spin);
    out.place = float3(place.x * c - place.z * s, place.y, place.x * s + place.z * c);
    out.turn = turn;
    out.fall = fall;
    out.z = place.z;
    out.facing = cos(fullTurn * turn + uniforms.spin);
    return out;
}

/// What the lamps do to the needles. The far copy of the picture is the light that went from twig to twig.
static float3 lampLight(FoliageVertex in, float clouds, float grain, constant TreeUniforms &uniforms, texture2d<float> glow)
{
    constexpr sampler smooth(filter::linear, mip_filter::linear, address::clamp_to_edge);
    float2 place = glowPlace(in.turn, in.fall);
    float3 near = glow.sample(smooth, place, level(0)).rgb, wide = glow.sample(smooth, place, level(3.2)).rgb;

    // Needles are green on the outside. Light that comes through them from behind is yellow.
    float3 needles = mix(float3(0.007, 0.050, 0.016), float3(0.016, 0.058, 0.012), clouds), through = float3(0.020, 0.018, 0.003);
    // Every twig has a bright side and a shadow. Close to a lamp we see it best.
    float twigs = smoothstep(0.30, 0.72, grain);
    float fine = noise(in.place * float3(0.55, 0.95, 0.55) + 15.0);
    float relief = (0.10 + 1.35 * twigs) * (0.45 + 1.1 * fine);
    // Deep under the lip above, only a little of it arrives.
    float open = 0.22 + 0.78 * smoothstep(0.10, 0.65, in.fall);
    // Right beside a bulb the light goes through the needles, and they turn gold.
    float strong = max3(near.r, near.g, near.b);
    float3 lit = needles + through * strong / (strong + 1.6);
    // Needles are smooth like wax. They mirror a little of every color, so red and blue lamps are not lost on them.
    // Not of gold: red and green together would make them brown.
    float red = 1.0 - smoothstep(0.12, 0.34, near.g / max(near.r, 1e-4));
    lit += float3(0.030 * red, 0.010, 0.030) * (1.0 - uniforms.goldenLamps);
    return (near * lit * relief + wide * (0.36 * through + 0.20 * needles) * (0.12 + 1.1 * smoothstep(0.25, 0.75, clouds))) * open;
}

static FoliageOutput foliage(FoliageVertex in, constant TreeUniforms &uniforms, texture2d<float> glow)
{
    // Soft like velvet, as if it was a little out of focus: only wide clouds, and a trace of grain. No strokes.
    float clouds = 0.60 * noise(in.place * 0.034 + 11.0) + 0.40 * noise(in.place * 0.085 + 70.0);
    float grain = 0.55 * noise(in.place * 0.20 + 30.0) + 0.45 * noise(in.place * 0.45 + 90.0);
    float light = (0.16 + 1.75 * smoothstep(0.28, 0.74, clouds)) * (0.45 + 1.10 * grain);

    // The outline sinks into the night, so the edge of the body never looks cut.
    float outline = 0.25 + 0.75 * smoothstep(0.0, 0.55, in.facing);
    FoliageOutput out;
    float3 color = foliageColor(in.turn, in.fall, uniforms) * light;
    // In warm light the branches have almost no light of their own. What we see comes from the lamps.
    if (uniforms.warmth > 0.0) color = mix(color, 0.30 * color + lampLight(in, clouds, grain, uniforms, glow), uniforms.warmth);
    out.color = half4(half3(color * outline), 1.0h);
    out.z = in.z;
    return out;
}

/// The upper rows have no holes. So the GPU knows what is hidden behind them, and never colors it.
fragment FoliageOutput foliageFragment(FoliageVertex in [[stage_in]],
                                       constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                       texture2d<float> glow [[texture(TextureIndexGlow)]])
{
    return foliage(in, uniforms, glow);
}

/// The lip is torn into small tufts. They begin at a fall of 0.86, so only the last rows need this.
fragment FoliageOutput lipFragment(FoliageVertex in [[stage_in]],
                                   constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                   texture2d<float> glow [[texture(TextureIndexGlow)]])
{
    float tufts = 0.6 * noise(in.place * 0.13) + 0.4 * noise(in.place * 0.33 + 20.0);
    if (in.fall > 1.02 - 0.16 * tufts) discard_fragment();
    return foliage(in, uniforms, glow);
}
