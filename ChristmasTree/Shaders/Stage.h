//
//  Stage.h
//  The turning tree, its ribbon and the camera, shared by everything that shines.
//

#ifndef Stage_h
#define Stage_h

#include <metal_stdlib>
#include "ShaderTypes.h"

constant float fullTurn = 2.0 * M_PI_F;

// MARK: - Dice

inline float hash(float value)
{
    float p = metal::fract(value * 0.1031);
    p *= p + 33.33;
    p *= p + p;
    return metal::fract(p);
}

inline float hash(float2 place)
{
    float3 p = metal::fract(float3(place.xyx) * 0.1031);
    p += metal::dot(p, p.yzx + 33.33);
    return metal::fract((p.x + p.y) * p.z);
}

/// Smooth random hills, 0...1.
inline float noise(float value)
{
    float cell = metal::floor(value), f = value - cell;
    return metal::mix(hash(cell), hash(cell + 1.0), f * f * (3.0 - 2.0 * f));
}

inline float noise(float2 place)
{
    float2 cell = metal::floor(place), f = place - cell;
    f = f * f * (3.0 - 2.0 * f);
    return metal::mix(metal::mix(hash(cell), hash(cell + float2(1, 0)), f.x),
                      metal::mix(hash(cell + float2(0, 1)), hash(cell + float2(1, 1)), f.x), f.y);
}

inline float noise(float3 place)
{
    // Two layers of the flat noise, with a soft step from one to the next.
    float layer = metal::floor(place.z), f = place.z - layer;
    return metal::mix(noise(place.xy + 37.0 * layer), noise(place.xy + 37.0 * (layer + 1.0)), f * f * (3.0 - 2.0 * f));
}

// MARK: - Time

/// A wave that fits a whole number of times into the loop, so it ends where it began. -1...1
inline float loopWave(float times, float phase, constant TreeUniforms &uniforms)
{
    return metal::sin(fullTurn * times * uniforms.moment + phase);
}

// MARK: - The tree

/// From cylinder coordinates that turn with the tree to world space. The front moves to the right.
inline float3 placed(float angle, float radius, float depth, constant TreeUniforms &uniforms)
{
    float seen = angle + uniforms.spin;
    return float3(radius * metal::sin(seen), 640.0 - depth, radius * metal::cos(seen));
}

/// The lip rises and falls on its way around the tree. The waves of two steps never lie over each other, but
/// at the bottom they must: there the last two steps become one. So we change to two whole waves per turn.
inline float lipWave(float turn, constant TreeUniforms &uniforms)
{
    float free = metal::sin(1.83 * fullTurn * turn + uniforms.dice.x), whole = metal::sin(2.0 * fullTurn * turn + uniforms.dice.x);
    return 0.060 * treeRadius(lipDepth(turn)) * metal::mix(free, whole, metal::smoothstep(4.2, 5.4, turn));
}

/// How far the neck of a step begins above the lip that covers it. At the bottom it is more: there the steps are
/// low, and we would look through a gap between them.
inline float overlap(float turn) { return metal::mix(5.0, 34.0, metal::smoothstep(5.3, 6.0, turn)); }

/// A place on the staircase. `turn` counts from the top, `fall` goes from the neck of a step (0) to its lip (1).
/// The neck begins under the lip that is one turn higher.
inline float3 skirtPlace(float turn, float fall, float reach, constant TreeUniforms &uniforms)
{
    float angle = fullTurn * turn;
    float lip = lipDepth(turn), above = turn < 1.0 ? TREE_TOP : lipDepth(turn - 1.0);
    float neckDepth = above + (turn < 1.0 ? 0.0 : lipWave(turn - 1.0, uniforms) - overlap(turn));
    float depth = metal::mix(neckDepth, lip + lipWave(turn, uniforms), fall);

    float neck = treeRadius(above) * metal::mix(0.90, 0.62, metal::smoothstep(390.0, 500.0, above));
    // The upper steps are bells: a narrow neck, a round shoulder. The lowest one sweeps out to the sides.
    float bell = metal::smoothstep(0.08, 1.06, fall), sweep = metal::pow(metal::max(fall, 0.0), 1.45);
    float radius = metal::mix(neck, treeRadius(lip), metal::mix(bell, sweep, metal::smoothstep(780.0, 930.0, lip)));

    // Single branches: bumps that grow towards the lip.
    float bumps = metal::sin(11.0 * angle + 9.0 * turn + uniforms.dice.y) * 0.5
                + metal::sin(23.0 * angle + uniforms.dice.z) * 0.3 + metal::sin(5.0 * angle + uniforms.dice.w);
    radius *= 1.0 + 0.030 * bumps * fall;
    depth += 4.0 * bumps * fall * metal::smoothstep(420.0, 560.0, lip);

    // The lowest branches are long and heavy: each one reaches out and hangs down a little, with a gap beside it.
    float low = metal::smoothstep(4.6, 5.6, turn) * fall * fall;
    float bough = metal::sin(9.0 * angle + uniforms.dice.y + 0.8 * metal::sin(4.0 * angle + uniforms.dice.w));
    radius *= 1.0 + 0.035 * bough * low;
    depth += (9.0 * bough + 5.0 * metal::sin(5.0 * angle + uniforms.dice.x)) * low;
    // The end of the spiral slips under the step above.
    float tuck = metal::smoothstep(SKIRT_TURNS - 0.9, SKIRT_TURNS - 0.2, turn);
    radius *= 1.0 - 0.12 * tuck * fall;
    depth -= 20.0 * tuck * fall;
    return placed(angle, radius * reach, depth, uniforms);
}

/// The green of the branches, with the light of the lamps in it.
inline float3 foliageColor(float turn, float fall, constant TreeUniforms &uniforms)
{
    float place = turn * 3.1 + 40.0 + uniforms.dice.w;
    float mood = metal::smoothstep(0.30, 0.70, noise(float2(place, fall * 1.6 + 7.0)));
    float glow = metal::smoothstep(0.45, 0.85, noise(float2(place * 1.9 + 30.0, fall * 2.4)));
    float3 pine = float3(0.0072, 0.0150, 0.0016);
    float3 emerald = float3(0.0014, 0.0200, 0.0070);
    float3 color = metal::mix(pine, emerald, mood);
    color += glow * metal::mix(float3(0.0060, 0.0090, 0.0004), float3(0.0004, 0.0230, 0.0130), mood);

    // Under the lip above it is dark, and the own lip catches the light. That is what makes the steps visible.
    // The shadow begins where the step comes out from under the other one.
    float tall = turn < 1.0 ? 100.0 : lipDepth(turn) - lipDepth(turn - 1.0), covered = metal::min((overlap(turn) - 5.0) / (overlap(turn) + tall), 0.75);
    float open = metal::max((fall - covered) / (1.0 - covered), 0.0);
    float step = 0.06 + 0.94 * metal::smoothstep(0.04, 0.62, open);
    return color * step * (1.0 + 1.3 * metal::smoothstep(0.45, 0.85, fall)) * (1.0 - 0.75 * metal::smoothstep(0.86, 1.0, fall));
}

// MARK: - The light on the branches

/// The surface of the branches, unrolled: x is the way around the tree in turns, y goes from neck to lip. All lamps draw
/// their light into a picture of it. `turn` and `fall` are the same as in `skirtPlace`.
inline float2 glowPlace(float turn, float fall) { return float2(turn / SKIRT_TURNS, fall); }

struct GlowVertex {
    float4 position [[position]];
    float3 light [[flat]];
    float2 away;                       // from the lamp, in design pixels
    float height [[flat]];             // of the lamp above the needles
    float reach [[flat]];
};

/// A square around a lamp on the unrolled surface.
inline GlowVertex glowAround(float turn, float fall, float3 light, float height, float reach, uint corner)
{
    float lip = lipDepth(turn), above = turn < 1.0 ? TREE_TOP : lipDepth(turn - 1.0);
    float around = fullTurn * metal::max(treeRadius(metal::mix(above, lip, metal::clamp(fall, 0.3, 1.0))), 20.0);
    float down = metal::max(1.15 * (lip - above), 40.0);
    GlowVertex out;
    out.away = (float2(corner & 1, corner >> 1) * 2.0 - 1.0) * reach;
    float2 place = glowPlace(turn + out.away.x / around, fall + out.away.y / down) * 2.0 - 1.0;
    out.position = float4(place.x, -place.y, 0, 1);
    out.light = light;
    out.height = height;
    out.reach = reach;
    return out;
}

constexpr metal::sampler bodySampler(metal::filter::linear, metal::address::clamp_to_edge);

/// Compares a place with the picture of the body. The body is solid: far behind it nothing is left.
/// `pixel` is one design pixel in texture coordinates.
inline float notHidden(float2 uv, float z, float2 pixel, metal::texture2d<float> body)
{
    float2 step = 2.6 * pixel;                        // five looks, so that the outline is soft
    float hidden = 0.0;
    for (int i = 0; i < 5; i++) {
        float2 offset = i == 0 ? float2(0) : float2(i < 3 ? 1 : -1, i % 2 ? 1 : -1);
        hidden += metal::smoothstep(8.0, 26.0, body.sample(bodySampler, uv + offset * step, metal::level(0)).r - z);
    }
    return 1.0 - 0.2 * hidden;
}

inline float notHidden(float3 place, metal::texture2d<float> body, constant TreeUniforms &uniforms);

// MARK: - The ribbon

/// Which hair of the ribbon we mean. The names are the same as in `Strand`.
struct Hair {
    float cord, spread, side, away, drop;
};

/// A place on the ribbon that winds around the tree. `turn` counts from the top.
inline float3 ribbonPlace(float turn, Hair hair, constant TreeUniforms &uniforms)
{
    float angle = fullTurn * turn, seen = angle + uniforms.spin;
    float depth = lipDepth(turn), reach = treeRadius(depth), swing = metal::min(reach, 250.0);
    float open = metal::smoothstep(0.0, 1.0, turn), now = fullTurn * uniforms.moment;

    // Two waves run along the ribbon in opposite directions. So its curves grow, meet and melt away while the
    // tree turns. Each one moves by a whole number of waves in a loop.
    depth += swing * open * (0.125 * metal::sin(1.55 * angle + uniforms.dice.x + now)
                           + 0.060 * metal::sin(2.70 * angle + uniforms.dice.w - 2.0 * now));

    // At the left and right edge of the tree the ribbon must fall steeply. There it turns back, and without
    // a way down it would fold into a sharp corner instead of a round loop. It climbs again behind the tree.
    depth += 0.17 * swing * open * (1.15 * metal::sin(seen) - 0.5 * metal::sin(2.0 * seen));

    // It never dives into the branches. The outline of the tree has corners, so we take the middle of five places,
    // and a soft maximum. Otherwise every hair would get a kink there.
    float outline = 0.0;
    for (int i = -2; i <= 2; i++) outline += 0.2 * treeRadius(depth + 14.0 * float(i));
    float wanted = reach * (1.09 + 0.07 * metal::sin(0.71 * angle + uniforms.dice.y + now)), least = 1.05 * outline;
    float radius = 0.5 * (wanted + least + metal::sqrt((wanted - least) * (wanted - least) + 0.012 * reach * reach)) + 4.0;

    // The ribbon is a loose braid of thin cords. They part, leave a dark gap between them, and meet again.
    float parted = metal::smoothstep(-0.75, 0.75, metal::sin(4.6 * turn + uniforms.dice.z + now));
    float gap = (3.0 + 0.095 * reach) * open * hair.spread * (0.10 + 0.90 * parted);
    float weave = hair.cord + 2.6 * turn + now;
    depth += gap * metal::sin(weave);
    radius += gap * 0.9 * (1.0 + metal::cos(weave));

    // The hairs of one cord lie close together and turn around each other.
    float thick = 1.2 + 0.013 * reach, twist = 7.0 * turn + 2.0 * hair.cord + 2.0 * now;
    depth += thick * hair.side * metal::cos(twist) + hair.drop;
    radius += thick * hair.side * metal::sin(twist) + hair.away * radius;
    // Far out it bends back softly, so that it stays in the picture.
    float beyond = radius - 300.0;
    radius -= 0.20 * (beyond + metal::sqrt(beyond * beyond + 900.0));
    return placed(angle, radius, depth, uniforms);
}

/// Bright waves that run from the star to the ground. 0...1
inline float runningLight(float turn, constant TreeUniforms &uniforms)
{
    float part = metal::fract(turn / COMET_SPACING - 4.0 * uniforms.moment);   // 1 is right at the head
    return metal::pow(part, 7.0) * (1.0 - metal::smoothstep(0.985, 1.0, part));
}

// MARK: - Camera

/// From world space to real pixels from the middle of the screen, y up.
inline float2 pixelOf(float3 place, constant TreeUniforms &uniforms)
{
    float scale = uniforms.cameraDistance / (uniforms.cameraDistance - place.z);
    return (place.xy * scale + float2(0, uniforms.shift)) * uniforms.unit;
}

inline float4 screenPosition(float2 pixel, constant TreeUniforms &uniforms)
{
    return float4(pixel / (0.5 * uniforms.viewportSize), 0, 1);
}

inline float notHidden(float3 place, metal::texture2d<float> body, constant TreeUniforms &uniforms)
{
    float2 uv = pixelOf(place, uniforms) / uniforms.viewportSize;
    return notHidden(float2(0.5 + uv.x, 0.5 - uv.y), place.z, uniforms.unit / uniforms.viewportSize, body);
}

#endif
