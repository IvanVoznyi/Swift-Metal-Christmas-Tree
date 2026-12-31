//
//  Backdrop.metal
//  Everything that does not shine by itself: the night, the painted floor and the trunk. And the star.
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

/// A soft pool of light on the floor. It turns with the tree.
static float pool(float2 floorPlace, float angle, float distance, float2 size, constant TreeUniforms &uniforms)
{
    float seen = angle + uniforms.spin;
    float2 outward = float2(sin(seen), cos(seen)), along = float2(outward.y, -outward.x);
    float2 offset = floorPlace - outward * distance;
    offset = float2(dot(offset, along), dot(offset, outward)) / size;
    return exp(-dot(offset, offset));
}

/// What the whole tree sends down to a place on the floor. Close to the trunk the lowest branches are right above it.
static float3 warmFloor(float2 place, float strokes)
{
    // The lamps hang in a ring at the lowest lip, and the floor looks up at them.
    float radius = length(place * float2(1.0, 1.15)), high = 190.0;
    float ring = max(radius - 215.0, 0.0) / high, close = 1.0 / (1.0 + ring * ring);
    float under = 0.42 + 0.58 * smoothstep(20.0, 210.0, radius);      // the trunk and the foot of the tree take light away
    return float3(0.070, 0.0235, 0.0040) * close * close * under * (0.45 + 0.95 * strokes);
}

static float3 floorLight(float2 canvas, constant TreeUniforms &uniforms)
{
    // Which place of the floor do we see? The trunk ends 495 under the eye.
    float under = canvas.y - 640.0;
    if (under < 420.0) return 0.0;
    float z = uniforms.cameraDistance * (1.0 - 495.0 / under);
    if (z <= -330.0) return 0.0;                     // behind the far edge
    float x = canvas.x * (uniforms.cameraDistance - z) / uniforms.cameraDistance;
    float2 place = float2(x, z);

    // Brush strokes that stay, and spots of light that turn with the tree.
    float radius = length(place), angle = atan2(x, z) - uniforms.spin;
    float2 turnedPlace = radius * float2(cos(angle), sin(angle));
    float strokes = noise(place * float2(0.012, 0.05) + 40.0) * 0.6
                  + noise(turnedPlace * 0.035 + 90.0) * 0.4;
    float patches = noise(turnedPlace * 0.009 + 20.0);

    float3 light = mix(float3(0.016, 0.004, 0.002), float3(0.075, 0.030, 0.002), smoothstep(0.35, 0.8, patches)) * smoothstep(0.30, 0.8, strokes);
    light += float3(0.02, 0.55, 1.30) * pool(place, 1.3, 105.0, float2(85, 20), uniforms) * (0.4 + strokes);
    light += float3(0.03, 0.10, 0.90) * pool(place, 0.5, 90.0, float2(120, 40), uniforms) * 0.6;
    light += float3(0.01, 0.25, 0.30) * pool(place, 2.3, 250.0, float2(90, 28), uniforms) * strokes;
    light += float3(0.01, 0.16, 0.05) * pool(place, 3.6, 190.0, float2(110, 40), uniforms) * strokes;
    light += float3(0.22, 0.11, 0.005) * pool(place, 4.4, 240.0, float2(150, 55), uniforms) * strokes;
    light += float3(0.22, 0.02, 0.05) * pool(place, 5.4, 170.0, float2(110, 36), uniforms) * strokes;

    float shadow = 0.25 + 0.75 * smoothstep(30.0, 95.0, radius);
    // Most of the light on the ground is the reflection in Ground.metal. This is only its base.
    float3 floor = 0.40 * light * shadow * exp(-max(z, 0.0) / 330.0) * exp(-x * x / 260000.0);
    if (uniforms.warmth > 0.0) floor = mix(floor, warmFloor(place, strokes) * exp(-max(z, 0.0) / 520.0), uniforms.warmth);
    return floor * smoothstep(-330.0, -110.0, z);
}

/// Color and opacity of the trunk.
static float4 trunk(float2 canvas, constant TreeUniforms &uniforms)
{
    // Most of the picture is not even close to it.
    if (abs(canvas.x) > 32.0 + 1.0 / uniforms.unit || canvas.y < 880.0 || canvas.y > 1141.0) return 0.0;
    float foot = smoothstep(1060.0, 1138.0, canvas.y);
    float halfWidth = 20.0 + 4.0 * smoothstep(960.0, 1080.0, canvas.y) + 7.0 * foot * foot;
    halfWidth += 1.6 * (noise(canvas.y * 0.07) - 0.5);
    float across = canvas.x / halfWidth;
    float edge = 1.0 / (halfWidth * uniforms.unit);
    float bottom = 1136.0 + 3.0 * sqrt(max(1.0 - across * across, 0.0));
    float opacity = (1.0 - smoothstep(1.0 - edge, 1.0 + edge, abs(across))) * (1.0 - smoothstep(bottom - 1.0, bottom + 1.0, canvas.y))
                  * smoothstep(880.0, 890.0, canvas.y);
    if (opacity <= 0.0) return 0.0;

    // The bark is wrapped around the trunk, so it turns with the tree.
    float angle = asin(clamp(across, -1.0, 1.0)) - uniforms.spin;
    float2 round = float2(cos(angle), sin(angle));
    float bark = 0.55 * noise(round * 5.0 + float2(0, canvas.y * 0.035)) + 0.45 * noise(round * 13.0 + float2(canvas.y * 0.06, 7));
    float ridge = smoothstep(0.38, 0.72, bark);
    float3 color = float3(0.026, 0.006, 0.003) * (0.25 + ridge) * (1.0 - 0.5 * across * across);
    color += float3(0.02, 0.09, 0.75) * smoothstep(0.45, 0.95, across) * (0.05 + ridge) * 0.40;    // cold light from the right
    color += float3(0.18, 0.035, 0.01) * smoothstep(-0.45, -0.98, across) * ridge * 0.35;
    // Alone in a dark room, the bark gets light from the lamps right above it.
    float3 warm = float3(0.260, 0.080, 0.016) * (0.10 + ridge) * (0.40 + 0.60 * across * across) * exp(-(canvas.y - 930.0) / 120.0);
    color = mix(color, warm, uniforms.warmth);
    color *= mix(0.45, 1.0, smoothstep(935.0, 1010.0, canvas.y)) * mix(1.0, 0.45, foot);
    return float4(color, opacity);
}

/// Distance to a star with five points, below 0 inside.
static float starDistance(float2 p, float radius, float inner)
{
    float sector = fullTurn / 5.0;
    float angle = atan2(p.x, p.y);
    angle = abs(angle - sector * round(angle / sector));             // all ten halves fall on one
    float2 q = length(p) * float2(sin(angle), cos(angle));
    float2 tip = float2(0, radius), notch = radius * inner * float2(sin(0.5 * sector), cos(0.5 * sector));
    float2 side = notch - tip, offset = q - tip;
    float2 nearest = offset - side * clamp(dot(offset, side) / dot(side, side), 0.0, 1.0);
    return length(nearest) * sign(side.y * offset.x - side.x * offset.y) * -1.0;
}

/// The flat star of light. It does not turn.
static float3 flatStar(float3 behind, float2 p, float breath, constant TreeUniforms &uniforms)
{
    float distance = starDistance(p, 46.0, 0.44);
    float pixel = 0.7 / uniforms.unit;
    float inside = 1.0 - smoothstep(-pixel, pixel, distance);
    float3 body = mix(float3(3.2, 1.9, 0.75), float3(5.0, 4.4, 3.4), smoothstep(0.0, 6.0, -distance));
    float outside = max(distance, 0.0);
    return mix(behind, body * breath, inside)
         + (1.0 - inside) * breath * (float3(1.5, 0.62, 0.12) * exp(-outside / 4.0)
                                    + float3(0.13, 0.040, 0.004) * exp(-outside / 20.0));
}

// MARK: - The golden star

/// The area between two directions. Above 0 if `b` is to the left of `a`.
static float cross2(float2 a, float2 b) { return a.x * b.y - a.y * b.x; }

static float edgeDistance(float2 p, float2 from, float2 to)
{
    float2 side = to - from, offset = p - from;
    return length(offset - side * saturate(dot(offset, side) / dot(side, side)));
}

/// Polished gold with a weak lamp inside. The lights of the room stay where they are, so a facet flashes when it
/// turns through the right angle.
static float3 gold(float3 normal, float3 place, float ridge)
{
    float3 mirrored = reflect(float3(0, 0, -1), normal);
    float key = saturate(dot(normal, normalize(float3(-0.55, 0.50, 0.67))));
    float fill = saturate(dot(normal, normalize(float3(0.80, -0.10, 0.55))));
    float flash = pow(saturate(dot(mirrored, normalize(float3(-0.50, 0.42, 0.76)))), 14.0)
                + pow(saturate(dot(mirrored, normalize(float3(0.72, 0.20, 0.66)))), 18.0) * 0.7;
    return float3(0.13, 0.036, 0.003)
         + float3(2.70, 1.15, 0.17) * key * key * key
         + float3(0.75, 0.24, 0.028) * fill
         + float3(5.50, 4.00, 2.10) * flash
         + float3(0.30, 0.13, 0.02) * exp(-5.0 * dot(place, place))
         + float3(1.60, 1.05, 0.45) * ridge;
}

/// A solid star that turns with the tree. It has 20 facets: five rays, two sides of each, front and back.
static float3 goldenStar(float3 behind, float2 p, float breath, constant TreeUniforms &uniforms)
{
    const float size = 50.0;
    p /= size;                                                         // from here on, a ray is 1 long
    float away = length(p);
    if (away > 3.0) return behind;

    // Twelve corners: the middle in front and at the back, then all around a tip and an inner corner in turns.
    float c = cos(uniforms.spin), s = sin(uniforms.spin);
    float eye = uniforms.cameraDistance / size, pixel = 1.0 / (size * uniforms.unit);
    float3 corner[12];
    float2 flat[12];
    for (int i = 0; i < 12; i++) {
        float angle = 0.1 * fullTurn * float(i - 2), reach = i & 1 ? 0.44 : 1.0;
        float3 place = i < 2 ? float3(0, 0, i == 0 ? -0.36 : 0.36) : reach * float3(sin(angle), cos(angle), 0);
        corner[i] = float3(place.x * c + place.z * s, place.y, place.z * c - place.x * s);
        flat[i] = corner[i].xy * eye / (eye - corner[i].z);
    }

    // The star itself. Only pixels that can lie on it have to look for a facet.
    float3 seen[4] = { 0.0, 0.0, 0.0, 0.0 };                           // four looks per pixel, for smooth edges
    float4 nearest = -9.0;
    for (int i = 0; i < 20 && away < 1.1; i++) {
        int middle = i & 1, around = i >> 1, tip = 2 + ((around + 1) / 2 * 2) % 10, notch = 3 + around / 2 * 2;
        float2 ray = flat[tip] - flat[middle], side = flat[notch] - flat[middle];
        float area = cross2(ray, side);
        if (abs(area) < 1e-5) continue;                                // we look exactly along this facet
        float3 toTip = corner[tip] - corner[middle], toNotch = corner[notch] - corner[middle];
        float3 normal = normalize(cross(toTip, toNotch));
        if (dot(normal, corner[middle]) < 0.0) normal = -normal;       // away from the middle
        if (normal.z <= 0.0) continue;                                 // the far side
        for (int look = 0; look < 4; look++) {
            float2 q = p + 0.6 * pixel * (float2(look & 1, look >> 1) - 0.5) - flat[middle];
            float u = cross2(q, side) / area, v = cross2(ray, q) / area;
            if (u < 0.0 || v < 0.0 || u + v > 1.0) continue;
            float3 place = corner[middle] + toTip * u + toNotch * v;
            if (place.z <= nearest[look]) continue;                    // another ray is in front of it
            nearest[look] = place.z;
            float ridge = 0.40 * smoothstep(0.030, 0.0, abs(cross2(q, normalize(ray))));
            seen[look] = gold(normal, place, ridge);
        }
    }
    float inside = dot(float4(nearest > -9.0), 0.25);
    float3 body = 0.25 * (seen[0] + seen[1] + seen[2] + seen[3]);
    if (inside == 1.0) return breath * body;

    // All edges count for the outline, so the glow around the star follows its real shape.
    float outside = 9.0;
    for (int i = 2; i < 12; i++) {
        outside = min(outside, edgeDistance(p, flat[i], flat[i == 11 ? 2 : i + 1]));
        outside = min(outside, min(edgeDistance(p, flat[0], flat[i]), edgeDistance(p, flat[1], flat[i])));
    }
    outside *= size;
    float3 glow = float3(0.75, 0.31, 0.06) * exp(-outside / 4.0) + float3(0.13, 0.040, 0.004) * exp(-outside / 20.0);
    return behind * (1.0 - inside) + breath * (body + (1.0 - inside) * smoothstep(3.0, 2.0, away) * glow);
}

struct BackdropVertex { float4 position [[position]]; };

struct BackdropOutput {
    half4 color [[color(0)]];
    float z [[color(1)]];              // no branch here, so it hides nothing
};

vertex BackdropVertex backdropVertex(uint vertexID [[vertex_id]])
{
    float2 uv = float2((vertexID << 1) & 2, vertexID & 2);
    return { float4(uv * 2.0 - 1.0, 0, 1) };
}

fragment BackdropOutput backdropFragment(BackdropVertex in [[stage_in]],
                                constant TreeUniforms &uniforms [[buffer(BufferIndexUniforms)]])
{
    // Canvas coordinates: x from the trunk to the right, y from the upper edge down.
    float2 canvas = (in.position.xy - 0.5 * uniforms.viewportSize) / uniforms.unit;
    canvas.y += 640.0 + uniforms.shift;

    float3 color = float3(0.0006, 0.0007, 0.0011);
    color += floorLight(canvas, uniforms);
    // Fine dust hangs in the air of a room. Close to the tree it glows a little.
    if (uniforms.warmth > 0.0) {
        float depth = clamp(canvas.y, 400.0, 930.0), side = max(abs(canvas.x) - 0.8 * treeRadius(depth), 0.0);
        float outside = length(float2(side, canvas.y - depth));
        color += uniforms.warmth * (float3(0.0115, 0.0040, 0.0008) * exp(-outside / 85.0) + float3(0.0050, 0.0019, 0.0005) * exp(-outside / 260.0));
    }
    float4 wood = trunk(canvas, uniforms);
    color = mix(color, wood.rgb, wood.a);

    // The star breathes. While the switch in the options moves, one star melts into the other.
    float2 p = float2(canvas.x, 311.0 - canvas.y);
    float breath = 1.0 + 0.10 * loopWave(5, 0.0, uniforms) + 0.05 * loopWave(13, 1.0, uniforms);
    float3 night = color;
    if (uniforms.solidStar < 1.0) color = flatStar(night, p, breath, uniforms);
    if (uniforms.solidStar > 0.0) color = mix(color, goldenStar(night, p, breath, uniforms), uniforms.solidStar);
    return { half4(half3(color), 1.0h), -1000.0 };
}
