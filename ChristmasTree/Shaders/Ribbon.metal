//
//  Ribbon.metal
//  The ribbon of light: thin cords that part and meet, and small copies that leave it.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// Must match TreeRenderer.strandSteps.
constant int strandSteps = 180;

struct StrandVertex {
    float4 position [[position]];
    half3 color;
    float across;
    float z;
};

/// Gold, with stretches of cyan, blue, violet and pink. They slowly change places.
static float3 ribbonColor(float turn, constant TreeUniforms &uniforms)
{
    float start = 10.0 * uniforms.dice.x;
    // We walk in a circle through a field of random numbers. After one loop we are back.
    float now = fullTurn * uniforms.moment;
    float2 walk = 0.9 * float2(cos(now), sin(now));
    float cool = smoothstep(0.55, 0.68, noise(float2(turn * 1.7 + start, 5.0) + walk)) * smoothstep(0.7, 1.1, turn);
    float hue = 0.88 * smoothstep(0.2, 0.8, noise(float2(turn * 1.2 + start + 50.0, 9.0) + walk));
    float3 gold = mix(float3(1.0, 0.36, 0.045), float3(1.0, 0.21, 0.035), noise(turn * 2.7 + start + 90.0));
    float3 cold = hue < 0.5 ? mix(float3(0.01, 0.42, 0.80), float3(0.02, 0.10, 1.0), hue * 2.0)
                            : mix(float3(0.02, 0.10, 1.0), float3(0.45, 0.05, 0.80), hue * 2.0 - 1.0);
    float3 pink = float3(0.95, 0.10, 0.30);
    // Pink lies between gold and the cold colors, otherwise the mix would be grey.
    return cool < 0.5 ? mix(gold, pink, cool * 2.0) : mix(pink, cold, cool * 2.0 - 1.0);
}

/// Throws the dice for one hair of a bridge. A bundle lives two or three times in a loop, and every life is another one:
/// another place, another number of hairs, and another length for each of them. While the dice fall, it is dark.
/// `seen` is the part of the hair that we see right now: from its tail to its head.
static bool throwBridge(thread Strand &strand, thread float2 &seen, constant TreeUniforms &uniforms)
{
    float bundle = strand.cord, hair = strand.side;
    float lives = 2.0 + fmod(bundle, 2.0), time = lives * uniforms.moment + fract(0.618 * bundle);
    float life = fract(time), number = fmod(lives * uniforms.rounds.x + floor(time), lives * uniforms.rounds.y);

    // What all hairs of the bundle share. The tree has its own dice, so every tree gets other bridges.
    float2 seed = float2(number + 90.0 * fract(uniforms.dice.x), 31.0 * bundle);
    float4 one = float4(hash(seed), hash(seed + float2(0, 1)), hash(seed + float2(0, 2)), hash(seed + float2(0, 3)));
    float4 two = float4(hash(seed + float2(0, 4)), hash(seed + float2(0, 5)), hash(seed + float2(0, 6)), hash(seed + float2(0, 7)));
    float count = 1.0 + floor(float(BRIDGE_HAIRS) * pow(one.x, 1.15));
    if (hair >= count) return false;

    // What each hair has for itself.
    seed += float2(400.0, 8.0 * hair);
    float4 own = float4(hash(seed), hash(seed + float2(0, 1)), hash(seed + float2(0, 2)), hash(seed + float2(0, 3)));
    float4 more = float4(hash(seed + float2(0, 4)), hash(seed + float2(0, 5)), hash(seed + float2(0, 6)), hash(seed + float2(0, 7)));

    // Not above the second round, there is no room. And there must be a next round to arrive at.
    float middle = 1.40 + (RIBBON_TURNS - 2.65) * fract((bundle + one.y) / 12.0 + 0.618 * number);
    float fan = mix(0.007, 0.055, one.z * one.z * one.z);                      // a tight bundle, or an open fan
    middle += (hair - 0.5 * (count - 1.0) + 0.8 * (own.x - 0.5)) * fan;
    // Short ones fall steeply, long ones take their time. Most run against the ribbon.
    float length = mix(0.34, 0.52, one.w) * mix(0.75, 1.40, own.y) * (two.x < 0.7 ? -1.0 : 1.0);
    strand.start = middle - 0.5 * length;
    strand.end = middle + 0.5 * length;
    strand.cord = fullTurn * two.y;
    strand.side = 2.0 * own.z - 1.0;
    strand.away = mix(0.015, 0.055, own.w);
    bool isMain = hair == floor(0.5 * count);
    strand.width = isMain ? 3.0 : mix(1.1, 2.4, more.x);
    strand.strength = mix(1.9, 2.8, two.z) * (isMain ? 1.25 : mix(0.55, 1.0, more.y));
    strand.color = two.w < 0.45 ? float3(0.36, 0.05, 0.95) : (two.w < 0.75 ? float3(0.90, 0.07, 0.50) : float3(1.0, 0.20, 0.02));

    // It grows from one round to the other, stays for a while, and its tail follows. Every hair in its own time.
    float late = 0.10 * more.z;
    seen = 1.12 * float2(saturate((life - 0.72 - late) / 0.18), saturate((life - late) / 0.22)) - float2(0.12, 0.0);
    return true;
}

/// How far a bridge is on its way: 0 is on its own round of the ribbon, 1 on the next one below.
static float crossed(Strand strand, float part)
{
    return strand.isBridge * smoothstep(0.24, 0.76, part);
}

static float3 hairPlace(Strand strand, float part, constant TreeUniforms &uniforms)
{
    float inside = clamp(part, 0.0, 1.0);
    // A small copy leaves the ribbon, runs beside it and comes back. A tail never comes back.
    float leaves = smoothstep(0.0, 0.35, inside), returns = 1.0 - smoothstep(0.65, 1.0, inside);
    float loose = mix(leaves * returns, inside * inside * (3.0 - 2.0 * inside), strand.isTail);
    Hair hair = { strand.cord, strand.spread, strand.side, strand.away * loose,
                  strand.drop * loose * smoothstep(0.8, 2.4, strand.start) };
    float turn = mix(strand.start, strand.end, part);
    float3 place = ribbonPlace(turn, hair, uniforms);
    // One turn further, the ribbon passes the same side of the tree again, only lower. A bridge melts from one
    // place into the other. So it leaves along the ribbon and arrives along the ribbon, without any corner.
    if (strand.isBridge > 0.0) place = mix(place, ribbonPlace(turn + 1.0, hair, uniforms), crossed(strand, part));
    return place;
}

vertex StrandVertex strandVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                 constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                 const device Strand *strands [[buffer(BufferIndexElements)]])
{
    Strand strand = strands[instanceID];
    float part = float(vertexID >> 1) / float(strandSteps);
    float2 seen = float2(-1.0, 2.0);
    // The last hairs in the queue fade while the count changes.
    float opacity = mix(1.0, uniforms.crossingOpacity, strand.isCrossing) * saturate(strand.queue > 0.0 ? uniforms.ribbonCount - strand.queue + 1.0 : 1.0 - uniforms.ribbonCount / 12.0);
    if (opacity <= 0.0 || (strand.isBridge > 0.0 && !throwBridge(strand, seen, uniforms))) return { float4(-2, -2, 0, 1), 0.0h, 0.0, 0.0 };
    float over = crossed(strand, part), turn = mix(strand.start, strand.end, part) + over;

    // A loose hair leaves the ribbon and comes back, or it ends in the air.
    float3 place = hairPlace(strand, part, uniforms);
    float2 pixel = pixelOf(place, uniforms);
    float3 next = hairPlace(strand, part + 0.5 / float(strandSteps), uniforms);
    float3 last = hairPlace(strand, part - 0.5 / float(strandSteps), uniforms);
    float2 along = pixelOf(next, uniforms) - pixelOf(last, uniforms);
    float2 normal = float2(-along.y, along.x) / max(length(along), 1e-4);

    // A line thinner than a pixel would flicker. We draw it wider and weaker instead.
    float wanted = strand.width * uniforms.unit, width = max(wanted, 0.9);
    float side = (vertexID & 1) ? 1.0 : -1.0;

    float ends = smoothstep(0.0, 0.22, part) * (1.0 - smoothstep(0.78, 1.0, part));
    float edges = smoothstep(0.0, 0.10, turn) * (1.0 - smoothstep(RIBBON_TURNS - 0.45, RIBBON_TURNS, turn));
    float glint = 0.35 + 0.9 * noise(turn * 3.0 + 31.0 * strand.side + 7.0 * strand.cord);
    float light = opacity * strand.strength * ends * edges * glint * (0.70 + 1.8 * runningLight(turn, uniforms));
    // Where a hair runs straight at us, its picture shrinks to a point and all hairs would end in one hard edge.
    light *= smoothstep(0.03, 0.30, length(along) / max(length(next - last) * uniforms.unit, 1e-4));
    // Hairs and copies come and go, so the ribbon keeps changing. The cores of the cords (phase below 0) stay.
    if (strand.phase >= 0.0)
        light *= 0.06 + 1.1 * smoothstep(-0.45, 0.35, loopWave(2, fullTurn * strand.phase, uniforms));
    light *= smoothstep(0.0, 0.12, part - seen.x) * smoothstep(0.0, 0.12, seen.y - part);
    // The front is closer to us and brighter.
    light *= 0.80 + 0.20 * smoothstep(-0.5, 0.5, place.z / 200.0);

    StrandVertex out;
    out.position = screenPosition(pixel + normal * side * width, uniforms);
    // A bridge wears the color of the ribbon where it touches it. In between it has its own, and a cold one
    // gets colder on the way down.
    float own = strand.colorPart * mix(1.0, smoothstep(0.0, 0.25, over) * (1.0 - 0.6 * smoothstep(0.85, 1.0, over)), strand.isBridge);
    float3 color = mix(ribbonColor(turn, uniforms), mix(strand.color, float3(0.02, 0.22, 1.0), 0.9 * saturate(strand.color.b * 1.6) * over * over), own);
    out.color = half3(color * light * wanted / width);
    out.across = side;
    out.z = place.z;
    return out;
}

fragment half4 strandFragment(StrandVertex in [[stage_in]],
                              constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                              texture2d<float> body [[texture(TextureIndexBody)]])
{
    float edge = 1.0 - in.across * in.across;
    float seen = notHidden(in.position.xy / uniforms.viewportSize, in.z, uniforms.unit / uniforms.viewportSize, body);
    return half4(in.color * half(edge * edge * seen), 1.0h);
}

// MARK: - The light on the branches

/// Must match TreeRenderer.ribbonGlows.
constant int ribbonGlows = 220;

/// The ribbon is a long lamp. Many soft spots under it make a band of light that wanders over the branches.
vertex GlowVertex ribbonGlowVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                   constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    float turn = RIBBON_TURNS * (float(instanceID >> 1) + 0.5) / float(ribbonGlows);
    float3 place = ribbonPlace(turn, Hair{ 0.0, 0.0, 0.0, 0.0, 0.0 }, uniforms);
    float depth = 640.0 - place.y;

    // Which step of the staircase is behind it? The angle stays, only the number of whole turns can change.
    float step = fract(turn);
    while (step < SKIRT_TURNS - 1.0 && lipDepth(step) < depth) step += 1.0;
    float above = step < 1.0 ? TREE_TOP : lipDepth(step - 1.0);
    float fall = (depth - above) / max(lipDepth(step) - above, 1.0);
    // Close to an edge of the step, the light reaches the next one too.
    if (instanceID & 1) {
        float other = fall < 0.5 ? -1.0 : 1.0;
        step += other;
        fall -= other;
    }
    float away = max(length(place.xz) - treeRadius(clamp(depth, TREE_TOP, TREE_BOTTOM)), 4.0);
    float ends = smoothstep(0.1, 0.5, turn) * (1.0 - smoothstep(RIBBON_TURNS - 0.6, RIBBON_TURNS - 0.05, turn));
    float full = 0.45 + 0.55 * saturate(uniforms.ribbonCount / 12.0);
    float height = 14.0 + 0.8 * away;
    float light = 0.85 * ends * full * (0.55 + 1.8 * runningLight(turn, uniforms));
    return glowAround(step, fall, ribbonColor(turn, uniforms) * light, height, 4.0 * height, vertexID);
}
