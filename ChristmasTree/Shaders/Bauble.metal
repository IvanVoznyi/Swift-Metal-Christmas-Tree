//
//  Bauble.metal
//  The ornaments: a thread of small beads, a body of lacquered glass, and grains of glitter on it.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Figures.h"
#include "Stage.h"
using namespace metal;

/// Every figure gets programs of its own, so the GPU never carries the code of the other seven along.
constant int figureShape [[function_constant(0)]];
constant bool hasFigure = is_function_constant_defined(figureShape);

/// Where an ornament is right now, and how it is turned.
struct Pose {
    float3 middle;
    float3x3 turn;                     // from the ornament to the world
};

/// Where the thread goes, a vector of length 1.
static float3 threadWay(Bauble bauble)
{
    return normalize(float3(bauble.lean.x, -1.0, bauble.lean.y));
}

static Pose poseOf(Bauble bauble)
{
    // The axis nods towards us: we see a bit of the upper side, and rings become ellipses.
    float3 axis = normalize(float3(-bauble.tilt.x, 1.0, 0.16 - bauble.tilt.y));
    float3 right = normalize(cross(axis, float3(0, 0, 1))), front = cross(right, axis);
    float angle = bauble.twist;
    Pose pose;
    // The thread leads to the ring, and the body hangs in the ring.
    pose.middle = float3(bauble.hook.x, 640.0 - bauble.hook.y, 0) + threadWay(bauble) * bauble.drop
                - axis * bauble.radius * (baubleHeight(BaubleShape(bauble.shape)) + 0.27);
    pose.turn = float3x3(cos(angle) * right - sin(angle) * front, axis, sin(angle) * right + cos(angle) * front);
    return pose;
}

// MARK: - Glitter

struct GrainVertex {
    float4 position [[position]];
    half3 color;
    float2 corner;
    float core, pixel, flare;
};

static GrainVertex grain(float2 pixel, float size, float3 color, float flare, uint vertexID, constant TreeUniforms &uniforms)
{
    float wanted = size * uniforms.unit, core = max(wanted, 0.60);
    color *= min(wanted * wanted / (core * core), 1.0);      // smaller than a pixel: darker instead
    float radius = core * (flare > 0.02 ? 9.0 : 2.0) + 1.0;
    GrainVertex out;
    out.corner = float2(vertexID & 1, vertexID >> 1) * 2.0 - 1.0;
    out.position = screenPosition(pixel + out.corner * radius, uniforms);
    out.color = half3(color * uniforms.baubleOpacity);
    out.core = core / radius;
    out.pixel = 0.7 / radius;
    out.flare = flare;
    return out;
}

vertex GrainVertex grainVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]], uint first [[base_instance]],
                               constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                               const device Grain *grains [[buffer(BufferIndexElements)]],
                               constant Bauble &bauble [[buffer(BufferIndexBauble)]],
                               const device float *shown [[buffer(BufferIndexShown), function_constant(hasFigure)]])
{
    Grain g = grains[instanceID];
    Pose pose = poseOf(bauble);
    float3 place = pose.middle + pose.turn * g.place * bauble.radius;
    float3 normal = pose.turn * g.normal, mirror = pose.turn * g.mirror;

    // The grain is a mirror. It flashes when it throws the light of one of three lamps to us.
    float flash = pow(max(dot(mirror, normalize(float3(-0.45, 0.55, 0.75))), 0.0), 40.0)
                + 0.8 * pow(max(dot(mirror, normalize(float3(0.75, 0.10, 0.65))), 0.0), 50.0)
                + 0.5 * pow(max(dot(mirror, normalize(float3(0.05, -0.75, 0.65))), 0.0), 50.0);
    // The far side shines through the glass, but weaker. So the eye knows what is in front.
    float side = mix(0.10, 1.0, smoothstep(-0.12, 0.22, normal.z));
    if (hasFigure && instanceID < uint(bauble.capStart)) side *= shown[instanceID - first];
    float light = g.strength * (0.42 + 3.6 * flash) * side;
    float flare = g.strength > 1.5 ? smoothstep(0.55, 1.0, flash) * step(0.0, normal.z) : 0.0;
    float grow = clamp(sqrt(44.0 / bauble.radius), 0.9, 1.6);      // small ornaments need larger grains
    return grain(pixelOf(place, uniforms), g.size * bauble.radius * grow, mix(bauble.deep, bauble.light, g.tint) * light, flare, vertexID, uniforms);
}

/// A figure hides parts of itself. We walk from the grain towards the eye and look if something is in the way.
/// A grain has four corners, but it needs this answer only once. So it is found before anything is drawn.
kernel void grainsShown(uint index [[thread_position_in_grid]],
                        constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                        const device Grain *grains [[buffer(BufferIndexElements)]],
                        constant Bauble &bauble [[buffer(BufferIndexBauble)]],
                        device float *shown [[buffer(BufferIndexShown)]])
{
    Grain g = grains[index];
    Pose pose = poseOf(bauble);
    float3 place = pose.middle + pose.turn * g.place * bauble.radius, normal = pose.turn * g.normal;
    float side = smoothstep(0.0, 0.25, normal.z), far = mix(0.10, 1.0, smoothstep(-0.12, 0.22, normal.z));
    float3 toEye = float3(-place.xy / uniforms.cameraDistance, 1) * pose.turn, start = g.place + g.normal * 0.02;
    for (float way = 0.03; way < 1.6 && side * far > 0.01;) {
        float room = figureAt(BaubleShape(figureShape), start + toEye * way).distance;
        if (room < 0.004) side = 0.0;
        way += max(room, 0.03);
    }
    shown[index] = side;
}

/// The beads of the thread. The first one is at the upper edge of the screen.
vertex GrainVertex threadVertex(uint vertexID [[vertex_id]], uint instanceID [[instance_id]],
                                constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                                constant Bauble &bauble [[buffer(BufferIndexBauble)]])
{
    float3 place = float3(bauble.hook.x, 640.0 - bauble.hook.y, 0) + threadWay(bauble) * float(instanceID) * BEAD_SPACING;
    float luck = hash(float(instanceID) + 57.0 * bauble.phase);
    bool isPearl = instanceID % 9 == 4;
    float twinkle = pow(0.5 + 0.5 * loopWave(2.0 + floor(luck * 7.0), 40.0 * luck, uniforms), 12.0);
    float size = isPearl ? 1.15 : 0.55, light = (isPearl ? 0.9 : 0.40) * (0.5 + 0.7 * luck) + 1.8 * twinkle * luck;
    float near = clamp(bauble.radius / 44.0, 0.55, 1.15);
    return grain(pixelOf(place, uniforms), size * near, mix(bauble.deep, bauble.light, luck) * light * near, isPearl ? twinkle * 0.8 : 0.0, vertexID, uniforms);
}

fragment half4 grainFragment(GrainVertex in [[stage_in]])
{
    float distance = length(in.corner);
    if (distance >= 1.0) discard_fragment();
    float disc = 1.0 - smoothstep(in.core - in.pixel, in.core + in.pixel, distance);
    float2 cross = abs(in.corner) / in.core;
    float rays = (exp(-cross.x * 3.6) * exp(-cross.y * 0.55) + exp(-cross.y * 3.6) * exp(-cross.x * 0.55)) * (1.0 - distance);
    float3 color = float3(in.color);
    return half4(half3(color * (disc + 0.9 * rays * in.flare) + 0.5 * in.flare * disc * color.r), 1.0h);
}

// MARK: - Glass

struct GlassVertex {
    float4 position [[position]];
    float2 place;                      // in radii, from the middle of the ornament
    float pixel;
    int shape [[flat]];
    int finish [[flat]];
    float phase [[flat]];
    float angle [[flat]];              // how far it has turned
    float3 glass [[flat]];
    float3 light [[flat]];
    float3 deep [[flat]];
    float3 start;
    float3 toEye;
    float3 front [[flat]];
    float3 right [[flat]];
    float3 up [[flat]];
    float3 toTree [[flat]];            // where the tree is, and how much of its light arrives
};

vertex GlassVertex glassVertex(uint vertexID [[vertex_id]],
                               constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]],
                               constant Bauble &bauble [[buffer(BufferIndexBauble)]])
{
    Pose pose = poseOf(bauble);
    float2 up = normalize(float2(-bauble.tilt.x, 1.0)), right = float2(up.y, -up.x);
    GlassVertex out;
    float room = isFigure(BaubleShape(bauble.shape)) ? 1.25 : 1.1;
    out.place = (float2(vertexID & 1, vertexID >> 1) * 2.0 - 1.0) * room * float2(1.0, baubleHeight(BaubleShape(bauble.shape)));
    float3 corner = pose.middle + float3(right * out.place.x + up * out.place.y, 0) * bauble.radius;
    out.position = screenPosition(pixelOf(corner, uniforms), uniforms);
    out.pixel = 1.0 / (bauble.radius * uniforms.unit);
    out.shape = bauble.shape;
    out.finish = bauble.finish;
    out.phase = bauble.phase;
    out.angle = bauble.twist;
    // For figures: the eye in their own space.
    out.start = float3(corner.xy - pose.middle.xy, 0) / bauble.radius * pose.turn;
    out.toEye = float3(-corner.xy / uniforms.cameraDistance, 1) * pose.turn;      // the rays meet in the camera
    out.front = float3(0, 0, 1) * pose.turn;
    out.right = float3(1, 0, 0) * pose.turn;
    out.up = float3(0, 1, 0) * pose.turn;
    out.deep = bauble.deep;
    // The middle of the lamps is a bit in front of the trunk.
    float3 way = float3(0, -40, 130) - pose.middle;
    out.toTree = normalize(way) * (1.0 / (1.0 + dot(way, way) / 230000.0));
    out.glass = bauble.glass;
    out.light = bauble.light;
    return out;
}

/// One of the three hollows that are pressed into an old reflector ball.
struct Hollow {
    float3 normal;
    float inside;                      // 0 on the ball, 1 in the hollow
    float fold;                        // 0...1, the hollow is pleated like a paper fan
};

static Hollow hollowAt(float3 normal, float angle)
{
    Hollow hollow = { normal, 0.0, 0.0 };
    for (int index = 0; index < REFLECTORS; ++index) {
        float around = fullTurn * float(index) / float(REFLECTORS) + angle;
        float3 axis = float3(sin(around), 0, cos(around));
        float along = dot(normal, axis);
        if (along <= 0.0) continue;
        float3 away = normal - axis * along;               // from the middle of the hollow
        float distance = length(away) / REFLECTOR_SIZE;
        if (distance >= 1.0) continue;
        float turn = atan2(away.y, dot(away, float3(axis.z, 0, -axis.x)));
        hollow.fold = pow(0.5 + 0.5 * cos(16.0 * turn), 2.0) * smoothstep(0.08, 0.35, distance);
        hollow.inside = smoothstep(1.0, 0.93, distance);
        // In a hollow the surface looks to the middle, not away from it.
        float3 fan = normalize(cross(axis, away + 1e-4)) * sin(16.0 * turn) * 0.30 * smoothstep(0.05, 0.4, distance);
        hollow.normal = normalize(mix(normal, axis - 1.25 * away + fan, hollow.inside));
    }
    return hollow;
}

/// What a piece of glass is made of.
struct Coat {
    float3 glass;                      // the lacquer
    float3 light;                      // the color of its reflections
    bool isSatin;
    bool isClear;
};

/// Glass with a thin coat of lacquer inside, like the old ones that were blown by mouth.
/// `skin` is a place on the ornament itself, so the clouds in the lacquer turn with it.
static float3 shine(Coat coat, float3 normal, float rim, Hollow hollow, float3 skin, float phase, float3 toTree, constant TreeUniforms &uniforms)
{
    // The lacquer is not even: thicker clouds here, thinner ones there.
    float clouds = 0.65 * noise(skin) + 0.35 * noise(skin * 2.7);
    float3 lacquer = coat.glass * mix(0.62, 1.30, smoothstep(0.25, 0.75, clouds));

    // The hollow mirrors are bare silver or gold, only the ball around them is painted.
    lacquer = mix(lacquer, mix(coat.light, coat.glass, 0.45) * 0.75, hollow.inside);
    if (coat.isClear) lacquer *= 0.30;

    // In warm light the lamp of the room is almost off.
    float room = 1.0 - 0.62 * uniforms.warmth;
    // One lamp of the room at the upper left, and a dark side that never is quite black.
    float lit = pow(max(dot(normal, normalize(float3(-0.42, 0.58, 0.70))), 0.0), coat.isSatin ? 1.3 : 2.2) * room;
    float3 color = lacquer * (0.022 + 0.030 * smoothstep(-0.9, 0.9, normal.y) + 0.30 * lit);
    // At the rim we look through much more lacquer. That is what makes glass look like glass.
    float3 edge = mix(coat.glass, coat.light, 0.18);
    color += (coat.isSatin ? 0.22 : (coat.isClear ? 0.80 : 0.55)) * edge * rim * (1.0 - hollow.inside)
           * (0.40 + 0.60 * smoothstep(-0.8, 0.8, normal.y - 0.4 * normal.x));

    // Sharp reflections of the room: a bright window, a weak second one, and the lights of the tree below.
    // Matte glass scatters them, so all that is left of the window is a wide, soft light.
    float clean = coat.isSatin ? 0.0 : 1.0;
    if (coat.isSatin) color += mix(coat.light, coat.glass, 0.45) * 0.20 * pow(max(dot(normal, normalize(float3(-0.36, 0.46, 0.80))), 0.0), 9.0);
    float3 mirrored = reflect(float3(0, 0, -1), normal);
    float2 window = mirrored.xy - float2(-0.62, 0.62);
    float pane = smoothstep(0.17, 0.13, abs(window.x + 0.25 * window.y)) * smoothstep(0.24, 0.20, abs(window.y - 0.25 * window.x));
    color += mix(float3(1.0, 0.80, 0.56), coat.glass, 0.25) * pane * 0.62 * room * clean * (1.0 - 0.6 * hollow.inside);
    float2 second = mirrored.xy - float2(0.70, -0.30);
    color += coat.light * 0.10 * smoothstep(0.16, 0.04, length(second * float2(1.6, 0.8))) * clean;
    float low = smoothstep(0.30, 1.05, dot(mirrored, normalize(float3(0.45, -0.75, 0.25))));
    color += (0.20 * coat.glass + float3(0.050, 0.016, 0.004)) * low * low * (0.7 + 0.3 * loopWave(4.0, phase, uniforms));
    if (uniforms.warmth > 0.0) {
        // The tree is the only lamp: warm light from below, and its picture in the glass, a bright cone full of points.
        float power = length(toTree);
        float3 way = toTree / power, lamps = float3(1.0, 0.44, 0.10);
        float wrap = saturate(0.55 * dot(normal, way) + 0.45);
        float3 warm = lacquer * lamps * 1.15 * wrap * wrap;
        float3 side = normalize(cross(way, float3(0, 0, 1))), rise = cross(side, way);
        float2 seen = float2(dot(mirrored, side), dot(mirrored, rise)) / max(dot(mirrored, way), 0.15);
        float cone = smoothstep(1.35, 0.15, length(seen * float2(1.0, 0.75))) * smoothstep(0.0, 0.4, dot(mirrored, way));
        // One lamp per cell, each at its own place in it.
        float2 cell = floor(seen * 6.0), dice = float2(hash(cell + 7.0), hash(cell + 19.0));
        float2 toLamp = fract(seen * 6.0) - 0.15 - 0.7 * dice;
        float points = exp(-34.0 * dot(toLamp, toLamp)) * 1.5 * dice.y * dice.y * (0.75 + 0.25 * loopWave(3.0 + floor(5.0 * dice.y), fullTurn * dice.x, uniforms));
        // Lamps in many colors have many colors in the glass too.
        float3 hue = 0.10 + 0.90 * pow(0.5 + 0.5 * cos(fullTurn * (dice.x + float3(0.0, 0.33, 0.67))), 2.0);
        float3 lamp = mix(mix(lamps, hue, 0.65 * (1.0 - uniforms.goldenLamps)), coat.glass, 0.25);
        float3 image = cone * (0.22 * mix(lamps, coat.glass, 0.25) + 3.4 * points * lamp);
        warm += clean * image + (1.0 - clean) * 0.30 * mix(lamps, coat.glass, 0.4) * cone;
        color += uniforms.warmth * power * warm * (1.0 - 0.4 * hollow.inside);
    }
    // Folds in the hollow break the light into rays.
    return color + mix(coat.light, coat.glass, 0.30) * hollow.inside * (0.05 + 0.75 * hollow.fold * lit + 0.35 * hollow.fold * low);
}

fragment half4 glassFragment(GlassVertex in [[stage_in]],
                             constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    BaubleShape shape = BaubleShape(in.shape);
    float tall = baubleHeight(shape), height = in.place.y / tall;
    if (abs(height) >= 1.0) discard_fragment();
    float radius = baubleRadius(shape, height);
    float slope = (baubleRadius(shape, min(height + 0.01, 1.0)) - baubleRadius(shape, max(height - 0.01, -1.0))) / (0.02 * tall);
    // Distance to the outline, corrected for places where the outline is flat.
    float inside = (radius - abs(in.place.x)) / sqrt(1.0 + slope * slope);
    float opacity = smoothstep(0.0, 1.5 * in.pixel, inside) * uniforms.baubleOpacity;
    if (opacity <= 0.0) discard_fragment();

    // The shape is round, so the outline alone tells us where the surface looks.
    float across = clamp(in.place.x / max(radius, 1e-3), -1.0, 1.0);
    float3 normal = normalize(float3(across, -slope, sqrt(1.0 - across * across)));
    float rim = pow(1.0 - normal.z, 3.0);
    Hollow hollow = in.finish == BaubleFinishReflector ? hollowAt(normal, in.angle) : Hollow{normal, 0.0, 0.0};
    normal = hollow.normal;

    float around = atan2(normal.x, normal.z) - in.angle;
    float3 skin = float3(cos(around) * 1.7, in.place.y * 2.2 + 20.0, sin(around) * 1.7) * 1.3 + in.phase;
    Coat coat = { in.glass, in.light, in.finish == BaubleFinishSatin, in.finish == BaubleFinishClear };
    float3 color = shine(coat, normal, rim, hollow, skin, in.phase, in.toTree, uniforms);
    float cover = opacity * mix(coat.isClear ? 0.22 : (coat.isSatin ? 0.93 : 0.80), 0.97, rim);
    return half4(half3(color * opacity), half(cover));
}

// MARK: - Figures

/// Walks from the eye to the figure. Every step is as long as the distance field allows, so it never walks through.
fragment half4 figureFragment(GlassVertex in [[stage_in]],
                              constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    BaubleShape shape = BaubleShape(figureShape);
    float way = -1.25, nearest = 1.0, nearestWay = way;
    int paint = PaintLacquer;
    for (int step = 0; step < 110 && way < 1.25; ++step) {
        Surface found = figureAt(shape, in.start - in.toEye * way);
        float room = found.distance;
        if (room < nearest) { nearest = room; nearestWay = way; paint = found.paint; }
        if (room < 0.25 * in.pixel || room > 1.25 - way + 1.25 * in.pixel) break;      // on it, or past it
        way += max(room * 0.88, 0.006);
    }
    // A ray that only just misses still gives a part of the pixel. So the outline is smooth.
    float opacity = (1.0 - smoothstep(0.25, 1.25, nearest / in.pixel)) * uniforms.baubleOpacity;
    if (opacity <= 0.0) discard_fragment();

    float3 place = in.start - in.toEye * nearestWay, own = figureNormal(shape, place);
    float3 normal = float3(dot(own, in.right), dot(own, in.up), dot(own, in.front));
    normal = normalize(float3(normal.xy, max(normal.z, 0.02)));
    float rim = pow(1.0 - normal.z, 3.0);
    // In folds and under the arms there is less light: something close is in the way.
    float open = 0.5 * clamp(figureAt(shape, place + own * 0.05).distance / 0.05, 0.0, 1.0)
               + 0.5 * clamp(figureAt(shape, place + own * 0.16).distance / 0.16, 0.0, 1.0);

    Coat coat = { in.glass, in.light, in.finish == BaubleFinishSatin, false };
    float power = 1.0;
    switch (paint) {
        case PaintGilt: coat = { in.deep, in.light, false, false }; power = 1.5; break;
        case PaintSnow: coat = { float3(0.86, 0.84, 0.88), float3(1.0, 0.94, 0.86), true, false }; power = 2.3; break;
        case PaintSkin: coat = { float3(0.92, 0.50, 0.32), float3(1.0, 0.86, 0.72), true, false }; power = 2.1; break;
        case PaintDark: coat = { float3(0.030, 0.026, 0.032), float3(0.7), false, false }; break;
        default: break;
    }
    float3 color = shine(coat, normal, rim, Hollow{normal, 0.0, 0.0}, place * 2.2 + 20.0 + in.phase, in.phase, in.toTree, uniforms);
    color *= power * mix(0.22, 1.0, open);
    return half4(half3(color * opacity), half(opacity * 0.97));
}
