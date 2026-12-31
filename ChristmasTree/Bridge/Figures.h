//
//  Figures.h
//  The figures among the ornaments: angels and their companions.
//
//  A figure is a distance field: for any place it tells how far away the surface is, and what is painted there.
//  Metal walks along a ray with it to draw the glass, Swift lays the glitter on the very same surface.
//  Lengths are in radii of the ornament, y is up, and the figure looks along z.
//

#ifndef Figures_h
#define Figures_h

#include "ShaderTypes.h"

#ifdef __METAL_VERSION__
#define P3(x, y, z) float3(x, y, z)
#define LENGTH3(v) metal::length(v)
#define DOT3(a, b) metal::dot(a, b)
#define ATAN2 metal::atan2
#define COS metal::cos
#else
#define P3(x, y, z) simd_make_float3(x, y, z)
#define LENGTH3(v) simd_length(v)
#define DOT3(a, b) simd_dot(a, b)
#define ATAN2 atan2f
#define COS cosf
#endif

typedef NS_ENUM(EnumBackingType, Paint) {
    PaintLacquer = 0,                // the color of the ornament
    PaintGilt    = 1,                // gold or silver, like the glitter
    PaintSnow    = 2,
    PaintSkin    = 3,
    PaintDark    = 4
};

typedef struct {
    float distance;
    int paint;                       // Paint
} Surface;

// MARK: - Tools

static inline float least(float a, float b) { return a < b ? a : b; }
static inline float most(float a, float b) { return a > b ? a : b; }
static inline float between(float x, float low, float high) { return x < low ? low : (x > high ? high : x); }
static inline float size2(float x, float y) { return ROOT(x * x + y * y); }
static inline float positive(float x) { return x < 0.0f ? -x : x; }

/// Joins two bodies with a soft seam instead of a sharp corner.
static inline float melted(float a, float b, float seam)
{
    float h = most(seam - positive(a - b), 0.0f) / seam;
    return least(a, b) - 0.25f * h * h * seam;
}

static inline Surface with(Surface figure, float distance, Paint paint)
{
    if (distance < figure.distance) { figure.distance = distance; figure.paint = (int)paint; }
    return figure;
}

/// A ball around some parts of a figure. If even the ball is further away than what we already found, none of its
/// parts can be the nearest one, and nobody has to measure them. The result is the same, only faster.
/// A flat `egg` says less than its real distance. `sure` is the part of it that is always there, 1 for round parts.
static inline bool mayBeNearer(Surface figure, vector_float3 p, vector_float3 middle, float reach, float sure)
{
    return sure * LENGTH3(p - middle) - reach < figure.distance;
}

static inline float egg(vector_float3 p, vector_float3 radii)
{
    vector_float3 q = p / radii;
    float near = LENGTH3(q), slope = LENGTH3(q / radii);
    return near * (near - 1.0f) / most(slope, 1e-4f);
}

/// A limb from `a` to `b`. Its thickness may change on the way.
static inline float limb(vector_float3 p, vector_float3 a, vector_float3 b, float thickA, float thickB)
{
    vector_float3 way = b - a, from = p - a;
    float part = between(DOT3(from, way) / DOT3(way, way), 0.0f, 1.0f);
    return LENGTH3(from - way * part) - (thickA + (thickB - thickA) * part);
}

/// A ring around the y axis.
static inline float ring(vector_float3 p, float radius, float thick)
{
    return size2(size2(p.x, p.z) - radius, p.y) - thick;
}

/// A standing cylinder with a soft edge.
static inline float drum(vector_float3 p, float radius, float half_)
{
    float side = size2(p.x, p.z) - radius + 0.02f, end = positive(p.y) - half_ + 0.02f;
    return least(most(side, end), 0.0f) + size2(most(side, 0.0f), most(end, 0.0f)) - 0.02f;
}

/// Gives a flat outline a thickness. `flat` is the distance to the outline, `depth` to its plane.
static inline float plate(float flat, float depth, float half_)
{
    float end = positive(depth) - half_;
    return least(most(flat, end), 0.0f) + size2(most(flat, 0.0f), most(end, 0.0f));
}

/// The outline of a star with five points.
static inline float starOutline(float x, float y, float size)
{
    float turn = ATAN2(x, y) / 1.2566371f + 0.5f, away = size2(x, y);
    turn = positive(turn - (float)(int)(turn + 8.0f) + 8.0f - 0.5f) * 1.2566371f;       // 0 at a point, 0.63 between two
    float along = away * COS(turn), across = away * COS(1.5707963f - turn);
    // The edge runs from the point to the inner corner.
    return (along - size) * 0.5878f + across * 0.8090f;
}

/// A flat star with a round belly. `depth` is the distance to its plane.
static inline Surface goldStar(Surface figure, float x, float y, float depth, float size, float thin, float belly, float edge)
{
    // The outline is never closer than this, see the factor in `starOutline`.
    float nearest = most(0.587f * (size2(x, y) - size), positive(depth) - thin - 0.15f * belly) - edge;
    if (nearest >= figure.distance) return figure;
    float flat = starOutline(x, y, size);
    return with(figure, plate(flat, depth, thin + belly * between(-flat, 0.0f, 0.15f)) - edge, PaintGilt);
}

/// Feathers that open like a fan. The first one points along (`c`, `s`), each next one is turned by (`stepC`, `stepS`).
static inline float fan(float u, float v, int count, float c, float s, float stepC, float stepS, float first, float last, float width)
{
    float best = 10.0f;
    for (int index = 0; index < count; ++index) {
        float size = first + (last - first) * (float)index / (float)(count - 1);
        float along = u * c + v * s, across = v * c - u * s, part = between(along / size, 0.0f, 1.0f);
        best = least(best, size2(along - part * size, across) - width * (0.40f + 0.60f * part));
        float next = c * stepC - s * stepS;
        s = s * stepC + c * stepS;
        c = next;
    }
    return best;
}

/// A feather is thick in its middle and thin at the edge.
static inline float feathers(float flat, float depth, float width)
{
    return plate(flat, depth, 0.012f + 0.045f * between(-flat / width, 0.0f, 1.0f));
}

/// A row of feathers in a plane. `depth` is the distance to it. The measures are the same as in `fan`.
static inline Surface wing(Surface figure, float u, float v, float depth, int count, float c, float s, float stepC, float stepS,
                           float first, float last, float width, Paint paint)
{
    // No feather is longer than the longest one, and none is thicker than its middle.
    float nearest = most(size2(u, v) - most(first, last) - width, positive(depth) - 0.057f);
    if (0.9f * nearest >= figure.distance) return figure;
    return with(figure, 0.9f * feathers(fan(u, v, count, c, s, stepC, stepS, first, last, width), depth, width), paint);
}

// MARK: - Angels

/// Everything the grown angels have in common: gown, wings, head, hair and halo.
static inline Surface angelBody(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    float side = positive(p.x);

    // The gown falls in folds, and they get deeper towards the hem.
    float down = between((0.64f - p.y) / 1.72f, 0.0f, 1.0f), away = size2(p.x, p.z);
    float folds = COS(9.0f * ATAN2(p.x, p.z)) * 0.045f * down * down;
    float gown = (away - (0.125f + 0.13f * down + 0.34f * down * down * down + folds)) * 0.80f;
    gown = most(gown, most(-1.08f - p.y, p.y - 0.66f));
    figure = with(figure, gown, PaintLacquer);
    figure = with(figure, ring(p - P3(0, -1.06f, 0), 0.585f + 1.2f * folds, 0.028f), PaintGilt);
    figure = with(figure, ring(p - P3(0, 0.36f, 0), 0.165f, 0.022f), PaintGilt);

    // Head, hair and halo.
    if (mayBeNearer(figure, p, P3(0, 0.88f, -0.04f), 0.48f, 0.88f)) {
        figure = with(figure, limb(p, P3(0, 0.60f, 0), P3(0, 0.80f, 0.01f), 0.07f, 0.07f), PaintSkin);
        figure = with(figure, egg(p - P3(0, 0.90f, 0.03f), P3(0.165f, 0.195f, 0.175f)), PaintSkin);
        float hair = LENGTH3(p - P3(0, 0.945f, -0.035f)) - 0.200f;
        hair = melted(hair, egg(p - P3(0, 0.74f, -0.115f), P3(0.200f, 0.28f, 0.115f)), 0.08f);
        figure = with(figure, hair, PaintGilt);
        figure = with(figure, LENGTH3(P3(side, p.y, p.z) - P3(0.062f, 0.905f, 0.195f)) - 0.017f, PaintDark);
        vector_float3 above = p - P3(0, 1.19f, -0.04f);
        figure = with(figure, ring(P3(above.x, above.y + 0.22f * above.z, above.z), 0.25f, 0.022f), PaintGilt);
    }

    // Two rows of feathers. The wings sweep back a little.
    if (p.z < 0.25f) {
        float u = side - 0.05f, v = p.y - 0.42f, depth = p.z + 0.15f + 0.26f * side;
        figure = wing(figure, u, v, depth, 7, 0.55f, 0.835f, 0.951f, -0.309f, 0.84f, 0.50f, 0.105f, PaintSnow);
        figure = wing(figure, u, v, depth - 0.055f, 5, 0.62f, 0.785f, 0.921f, -0.389f, 0.50f, 0.30f, 0.095f, PaintGilt);
    }
    return figure;
}

/// Both arms bend at the elbow and meet at `hands`.
static inline Surface arms(Surface figure, vector_float3 p, vector_float3 hands)
{
    if (!mayBeNearer(figure, p, P3(0, 0.42f, 0.15f), 0.50f, 1.0f)) return figure;
    vector_float3 mirrored = P3(positive(p.x), p.y, p.z), elbow = P3(0.275f, 0.27f, 0.13f);
    float sleeve = limb(mirrored, P3(0.13f, 0.54f, 0.0f), elbow, 0.075f, 0.085f);
    sleeve = melted(sleeve, limb(mirrored, elbow, hands * 0.72f + elbow * 0.28f, 0.085f, 0.105f), 0.05f);
    figure = with(figure, sleeve, PaintLacquer);
    return with(figure, limb(mirrored, hands * 0.80f + elbow * 0.20f, hands, 0.048f, 0.048f), PaintSkin);
}

static inline Surface prayingAngel(vector_float3 p)
{
    Surface figure = arms(angelBody(p), p, P3(0.025f, 0.47f, 0.35f));
    return with(figure, limb(P3(positive(p.x), p.y, p.z), P3(0.028f, 0.46f, 0.35f), P3(0.012f, 0.62f, 0.335f), 0.038f, 0.022f), PaintSkin);
}

static inline Surface trumpetAngel(vector_float3 p)
{
    Surface figure = arms(angelBody(p), p, P3(0.045f, 0.68f, 0.40f));
    vector_float3 mouth = P3(0, 0.835f, 0.20f), end = P3(0.34f, 0.72f, 0.78f);
    figure = with(figure, limb(p, mouth, end, 0.020f, 0.036f), PaintGilt);
    return with(figure, limb(p, mouth * 0.24f + end * 0.76f, end, 0.030f, 0.125f), PaintGilt);
}

static inline Surface starAngel(vector_float3 p)
{
    Surface figure = arms(angelBody(p), p, P3(0.13f, 0.30f, 0.38f));
    return goldStar(figure, p.x, p.y - 0.36f, p.z - 0.46f, 0.27f, 0.012f, 0.30f, 0.008f);
}

/// A small, round child with curls that carries a heart.
static inline Surface cherub(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    vector_float3 mirrored = P3(positive(p.x), p.y, p.z);

    float body = egg(p - P3(0, -0.18f, 0), P3(0.27f, 0.34f, 0.24f));
    figure = with(figure, body, PaintSkin);
    figure = with(figure, most(body - 0.030f, p.y + 0.24f + 0.25f * p.x), PaintLacquer);      // a cloth around the hips
    if (mayBeNearer(figure, mirrored, P3(0.17f, -0.66f, 0.08f), 0.41f, 1.0f)) {
        figure = with(figure, limb(mirrored, P3(0.13f, -0.42f, 0.05f), P3(0.20f, -0.66f, 0.17f), 0.125f, 0.095f), PaintSkin);
        figure = with(figure, limb(mirrored, P3(0.20f, -0.66f, 0.17f), P3(0.17f, -0.90f, 0.05f), 0.090f, 0.062f), PaintSkin);
    }
    if (mayBeNearer(figure, mirrored, P3(0.17f, -0.06f, 0.25f), 0.36f, 1.0f)) {
        figure = with(figure, limb(mirrored, P3(0.21f, 0.03f, 0.04f), P3(0.29f, -0.14f, 0.22f), 0.080f, 0.070f), PaintSkin);
        figure = with(figure, limb(mirrored, P3(0.29f, -0.14f, 0.22f), P3(0.13f, -0.10f, 0.36f), 0.068f, 0.056f), PaintSkin);

        // Two round halves and a tip make a heart.
        vector_float3 heart = P3(mirrored.x, p.y + 0.06f, p.z - 0.40f);
        float half_ = limb(heart, P3(0.085f, 0.055f, 0.0f), P3(0.0f, -0.145f, 0.0f), 0.105f, 0.022f);
        figure = with(figure, half_, PaintLacquer);
    }

    if (mayBeNearer(figure, p, P3(0, 0.50f, 0.04f), 0.48f, 0.98f)) {
        float head = egg(p - P3(0, 0.44f, 0.04f), P3(0.295f, 0.285f, 0.275f));
        head = melted(head, LENGTH3(mirrored - P3(0.14f, 0.365f, 0.20f)) - 0.095f, 0.06f);         // cheeks
        figure = with(figure, head, PaintSkin);
        float curls = LENGTH3(p - P3(0, 0.54f, -0.06f)) - 0.285f;
        curls = least(curls, LENGTH3(mirrored - P3(0.0f, 0.78f, 0.11f)) - 0.105f);
        curls = least(curls, LENGTH3(mirrored - P3(0.155f, 0.725f, 0.12f)) - 0.105f);
        curls = least(curls, LENGTH3(mirrored - P3(0.265f, 0.605f, 0.07f)) - 0.100f);
        curls = least(curls, LENGTH3(mirrored - P3(0.300f, 0.460f, 0.00f)) - 0.095f);
        curls = least(curls, LENGTH3(mirrored - P3(0.265f, 0.330f, -0.08f)) - 0.095f);
        figure = with(figure, curls, PaintGilt);
        figure = with(figure, LENGTH3(mirrored - P3(0.105f, 0.455f, 0.300f)) - 0.030f, PaintDark);
        figure = with(figure, LENGTH3(p - P3(0, 0.395f, 0.318f)) - 0.030f, PaintSkin);
    }
    if (p.z < 0.20f)
        figure = wing(figure, mirrored.x - 0.10f, p.y - 0.02f, p.z + 0.20f + 0.22f * mirrored.x, 5, 0.70f, 0.714f, 0.891f, -0.454f,
                      0.80f, 0.42f, 0.125f, PaintSnow);
    return figure;
}

// MARK: - Companions

/// It flies: the wings are up, the tail is open, and it brings a twig.
static inline Surface flyingDove(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    float side = positive(p.x);
    float body = egg(p - P3(0, 0.0f, 0.05f), P3(0.215f, 0.215f, 0.46f));
    body = melted(body, LENGTH3(p - P3(0, 0.20f, 0.46f)) - 0.155f, 0.20f);
    figure = with(figure, body, PaintSnow);
    // The plane of a wing goes up and out from the shoulder.
    float out = 0.70f * (side - 0.10f) + 0.714f * (p.y - 0.10f), depth = 0.70f * (p.y - 0.10f) - 0.714f * (side - 0.10f);
    figure = wing(figure, out, -p.z + 0.12f, depth, 7, 0.985f, -0.174f, 0.970f, 0.242f, 0.92f, 0.50f, 0.115f, PaintSnow);
    figure = wing(figure, out, -p.z + 0.12f, depth - 0.045f, 5, 0.985f, -0.174f, 0.940f, 0.342f, 0.50f, 0.32f, 0.100f, PaintLacquer);
    figure = wing(figure, -p.z - 0.28f, side, p.y + 0.02f - 0.10f * (p.z + 0.28f), 3, 1.0f, 0.0f, 0.956f, 0.292f, 0.60f, 0.52f, 0.095f, PaintLacquer);
    figure = with(figure, limb(p, P3(0, 0.15f, 0), P3(0, 0.80f, 0), 0.014f, 0.014f), PaintGilt);   // a wire up to the cap
    figure = with(figure, egg(p - P3(-0.15f, 0.045f, 0.70f), P3(0.035f, 0.065f, 0.020f)), PaintGilt);
    figure = with(figure, egg(p - P3(0.15f, 0.110f, 0.69f), P3(0.035f, 0.065f, 0.020f)), PaintGilt);
    if (!mayBeNearer(figure, p, P3(0, 0.14f, 0.66f), 0.29f, 1.0f)) return figure;       // beak, eyes and twig
    figure = with(figure, limb(p, P3(0, 0.19f, 0.60f), P3(0, 0.165f, 0.70f), 0.042f, 0.012f), PaintGilt);
    figure = with(figure, LENGTH3(P3(side, p.y, p.z) - P3(0.125f, 0.235f, 0.535f)) - 0.024f, PaintDark);
    return with(figure, limb(p, P3(-0.16f, 0.10f, 0.70f), P3(0.17f, 0.17f, 0.69f), 0.011f, 0.011f), PaintGilt);
}

static inline Surface snowman(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    vector_float3 mirrored = P3(positive(p.x), p.y, p.z);
    float snow = LENGTH3(p - P3(0, -0.66f, 0)) - 0.440f;
    snow = melted(snow, LENGTH3(p - P3(0, -0.08f, 0)) - 0.330f, 0.05f);
    snow = melted(snow, LENGTH3(p - P3(0, 0.42f, 0)) - 0.250f, 0.05f);
    figure = with(figure, snow, PaintSnow);
    if (mayBeNearer(figure, p, P3(0, 0.78f, -0.01f), 0.39f, 1.0f)) {
        figure = with(figure, drum(p - P3(0, 0.625f, -0.01f), 0.295f, 0.030f), PaintLacquer);
        figure = with(figure, drum(p - P3(0, 0.80f, -0.01f), 0.190f, 0.190f), PaintLacquer);
        figure = with(figure, drum(p - P3(0, 0.690f, -0.01f), 0.202f, 0.036f), PaintGilt);
    }
    figure = with(figure, ring(p - P3(0, 0.205f, 0), 0.215f, 0.062f), PaintLacquer);
    figure = with(figure, limb(p, P3(0.13f, 0.18f, 0.20f), P3(0.19f, -0.17f, 0.33f), 0.055f, 0.068f), PaintLacquer);
    figure = with(figure, limb(p, P3(0, 0.40f, 0.24f), P3(0.02f, 0.375f, 0.46f), 0.042f, 0.010f), PaintGilt);
    figure = with(figure, LENGTH3(mirrored - P3(0.088f, 0.485f, 0.222f)) - 0.032f, PaintDark);
    figure = with(figure, LENGTH3(p - P3(0, 0.03f, 0.315f)) - 0.034f, PaintDark);
    figure = with(figure, LENGTH3(p - P3(0, -0.13f, 0.330f)) - 0.034f, PaintDark);
    if (!mayBeNearer(figure, mirrored, P3(0.47f, 0.16f, 0.06f), 0.30f, 1.0f)) return figure;
    figure = with(figure, limb(mirrored, P3(0.28f, 0.02f, 0.02f), P3(0.66f, 0.22f, 0.10f), 0.026f, 0.017f), PaintGilt);
    return with(figure, limb(mirrored, P3(0.54f, 0.16f, 0.07f), P3(0.60f, 0.34f, 0.07f), 0.017f, 0.012f), PaintGilt);
}

static inline Surface nutcracker(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    vector_float3 mirrored = P3(positive(p.x), p.y, p.z);
    figure = with(figure, drum(p - P3(0, -1.16f, 0.02f), 0.36f, 0.070f), PaintGilt);
    figure = with(figure, drum(p - P3(0, -0.02f, 0), 0.275f + 0.05f * between(-p.y, 0.0f, 0.4f), 0.36f), PaintLacquer);
    figure = with(figure, drum(p - P3(0, -0.20f, 0), 0.298f, 0.040f), PaintGilt);
    figure = with(figure, LENGTH3(P3(mirrored.x, p.y - 0.22f + 0.17f * (p.y < 0.135f ? 1.0f : 0.0f), p.z) - P3(0.095f, 0, 0.262f)) - 0.030f, PaintGilt);
    if (mayBeNearer(figure, mirrored, P3(0, -0.72f, 0.04f), 0.52f, 0.90f)) {
        figure = with(figure, limb(mirrored, P3(0.125f, -0.96f, 0.0f), P3(0.115f, -0.62f, 0.0f), 0.105f, 0.095f), PaintDark);
        figure = with(figure, egg(mirrored - P3(0.13f, -1.02f, 0.10f), P3(0.095f, 0.075f, 0.17f)), PaintDark);
        figure = with(figure, limb(mirrored, P3(0.115f, -0.60f, 0.0f), P3(0.11f, -0.36f, 0.0f), 0.098f, 0.105f), PaintSnow);
    }
    if (mayBeNearer(figure, mirrored, P3(0.355f, 0.02f, 0.01f), 0.47f, 0.88f)) {
        figure = with(figure, limb(mirrored, P3(0.335f, 0.23f, 0), P3(0.375f, -0.14f, 0.02f), 0.085f, 0.075f), PaintLacquer);
        figure = with(figure, limb(mirrored, P3(0.375f, -0.17f, 0.02f), P3(0.370f, -0.28f, 0.04f), 0.066f, 0.060f), PaintSnow);
        figure = with(figure, egg(mirrored - P3(0.335f, 0.335f, 0), P3(0.130f, 0.050f, 0.130f)), PaintGilt);
    }
    if (mayBeNearer(figure, p, P3(0, 0.55f, 0.05f), 0.45f, 0.87f)) {
        figure = with(figure, drum(p - P3(0, 0.55f, 0), 0.205f, 0.205f), PaintSkin);
        figure = with(figure, egg(p - P3(0, 0.40f, 0.165f), P3(0.140f, 0.165f, 0.085f)), PaintSnow);      // beard
        figure = with(figure, limb(mirrored, P3(0.02f, 0.545f, 0.215f), P3(0.135f, 0.525f, 0.185f), 0.030f, 0.018f), PaintSnow);
        figure = with(figure, egg(p - P3(0, 0.595f, 0.215f), P3(0.034f, 0.045f, 0.050f)), PaintSkin);
        figure = with(figure, LENGTH3(mirrored - P3(0.082f, 0.655f, 0.185f)) - 0.030f, PaintDark);
        figure = with(figure, egg(P3(mirrored.x, p.y, p.z) - P3(0.175f, 0.53f, -0.05f), P3(0.075f, 0.20f, 0.16f)), PaintSnow);
    }
    if (mayBeNearer(figure, p, P3(0, 0.98f, 0), 0.40f, 1.0f)) {
        figure = with(figure, drum(p - P3(0, 0.97f, 0), 0.225f + 0.05f * between(p.y - 0.8f, 0.0f, 0.4f), 0.230f), PaintLacquer);
        figure = with(figure, drum(p - P3(0, 0.775f, 0), 0.240f, 0.036f), PaintGilt);
        figure = with(figure, drum(p - P3(0, 1.190f, 0), 0.250f, 0.026f), PaintGilt);
    }
    return goldStar(figure, p.x, p.y - 0.98f, p.z - 0.225f, 0.115f, 0.030f, 0.0f, 0.0f);
}

static inline Surface santa(vector_float3 p)
{
    Surface figure = { 10.0f, 0 };
    vector_float3 mirrored = P3(positive(p.x), p.y, p.z);
    float coat = egg(p - P3(0, -0.28f, 0), P3(0.47f, 0.54f, 0.42f));
    figure = with(figure, coat, PaintLacquer);
    figure = with(figure, most(coat - 0.028f, positive(p.x) - 0.060f + (p.z < 0.0f ? 1.0f : 0.0f)), PaintSnow);
    figure = with(figure, most(coat - 0.045f, positive(p.y + 0.34f) - 0.050f), PaintDark);
    figure = with(figure, most(coat - 0.050f, positive(p.y + 0.70f) - 0.060f), PaintSnow);
    figure = with(figure, plate(most(positive(p.x) - 0.085f, positive(p.y + 0.34f) - 0.075f), p.z - 0.46f, 0.018f) - 0.010f, PaintGilt);
    figure = with(figure, limb(mirrored, P3(0.17f, -0.72f, 0.02f), P3(0.17f, -0.90f, 0.05f), 0.135f, 0.115f), PaintDark);
    if (mayBeNearer(figure, mirrored, P3(0.43f, -0.15f, 0.13f), 0.40f, 1.0f)) {
        figure = with(figure, limb(mirrored, P3(0.33f, 0.02f, 0.02f), P3(0.50f, -0.24f, 0.18f), 0.125f, 0.115f), PaintLacquer);
        figure = with(figure, LENGTH3(mirrored - P3(0.515f, -0.27f, 0.20f)) - 0.122f, PaintSnow);
        figure = with(figure, LENGTH3(mirrored - P3(0.535f, -0.36f, 0.245f)) - 0.092f, PaintDark);
    }
    if (mayBeNearer(figure, p, P3(0, 0.30f, 0.10f), 0.42f, 0.96f)) {
        figure = with(figure, LENGTH3(p - P3(0, 0.40f, 0.04f)) - 0.235f, PaintSkin);
        float beard = egg(p - P3(0, 0.215f, 0.155f), P3(0.235f, 0.255f, 0.165f));
        beard = melted(beard, limb(mirrored, P3(0.04f, 0.345f, 0.29f), P3(0.17f, 0.315f, 0.23f), 0.045f, 0.025f), 0.02f);
        figure = with(figure, beard, PaintSnow);
        figure = with(figure, LENGTH3(p - P3(0, 0.405f, 0.285f)) - 0.043f, PaintSkin);
        figure = with(figure, LENGTH3(mirrored - P3(0.085f, 0.465f, 0.245f)) - 0.028f, PaintDark);
    }
    if (!mayBeNearer(figure, p, P3(0.10f, 0.72f, 0), 0.48f, 1.0f)) return figure;
    // The hat has a white rim, and its tip hangs to one side.
    figure = with(figure, limb(p, P3(0, 0.56f, 0.0f), P3(0.05f, 0.90f, -0.03f), 0.225f, 0.090f), PaintLacquer);
    figure = with(figure, limb(p, P3(0.05f, 0.90f, -0.03f), P3(0.30f, 0.74f, 0.0f), 0.090f, 0.045f), PaintLacquer);
    figure = with(figure, LENGTH3(p - P3(0.33f, 0.69f, 0.0f)) - 0.085f, PaintSnow);
    return with(figure, ring(p - P3(0, 0.555f, 0.02f), 0.215f, 0.062f), PaintSnow);
}

static inline bool isFigure(BaubleShape shape) { return shape >= BaubleShapePrayingAngel; }

/// How far a place is from the surface of a figure, and what is painted there.
static inline Surface figureAt(BaubleShape shape, vector_float3 place)
{
    switch (shape) {
        case BaubleShapeTrumpetAngel: return trumpetAngel(place);
        case BaubleShapeStarAngel:    return starAngel(place);
        case BaubleShapeCherub:       return cherub(place);
        case BaubleShapeFlyingDove:   return flyingDove(place);
        case BaubleShapeSnowman:      return snowman(place);
        case BaubleShapeNutcracker:   return nutcracker(place);
        case BaubleShapeSanta:        return santa(place);
        default:                      return prayingAngel(place);
    }
}

/// Where the surface looks.
static inline vector_float3 figureNormal(BaubleShape shape, vector_float3 place)
{
    // Four corners of a tetrahedron are enough to find the steepest way up.
    const float step = 0.006f;
    const vector_float3 a = P3(1, -1, -1), b = P3(-1, -1, 1), c = P3(-1, 1, -1), d = P3(1, 1, 1);
    vector_float3 slope = a * figureAt(shape, place + a * step).distance + b * figureAt(shape, place + b * step).distance
                        + c * figureAt(shape, place + c * step).distance + d * figureAt(shape, place + d * step).distance;
    return slope / most(LENGTH3(slope), 1e-6f);
}

#endif
