//
//  ShaderTypes.h
//  The Swift <-> Metal bridge.
//
//  This one header is compiled twice: by the Metal compiler (from the .metal files)
//  and by Swift (through the bridging header). Both sides therefore agree on the
//  memory layout of every struct, on every index, and on the shape of the tree.
//

#ifndef ShaderTypes_h
#define ShaderTypes_h

#ifdef __METAL_VERSION__
#include <metal_stdlib>
#define ROOT metal::sqrt
#define NS_ENUM(_type, _name) enum _name : _type _name; enum _name : _type
typedef metal::int32_t EnumBackingType;
#else
#import <Foundation/Foundation.h>
#include <math.h>
#define ROOT sqrtf
typedef NSInteger EnumBackingType;
#endif

#include <simd/simd.h>

typedef NS_ENUM(EnumBackingType, BufferIndex) {
    BufferIndexUniforms = 0,
    BufferIndexElements = 1,         // strands, lights, particles or grains
    BufferIndexBloom    = 2,
    BufferIndexBauble   = 3,
    BufferIndexWater     = 4,        // the next three only while the snowflakes grow
    BufferIndexFreeWater = 5,
    BufferIndexRecipes   = 6,
    BufferIndexShown     = 7         // which grains of a figure we can see
};

typedef NS_ENUM(EnumBackingType, TextureIndex) {
    TextureIndexSource = 0,
    TextureIndexBloom  = 1,
    TextureIndexBody   = 2,          // how close the body of the tree is, in every pixel
    TextureIndexCrystals = 3,        // the pictures of the snowflakes
    TextureIndexGlow   = 4           // the light that falls on the branches
};

/// Constants for one frame. Lengths in design pixels, angles in radians.
typedef struct {
    vector_float2 viewportSize;      // real pixels
    float unit;                      // one design pixel, in real pixels
    float shift;                     // moves the picture up in wide windows
    float cameraDistance;
    float moment;                    // 0...1, the place in the loop
    float spin;                      // how far the tree has turned
    float solidStar;                 // 0: the flat star of light, 1: the golden one that turns
    float crossingOpacity;           // the paths of the ribbon that run over the branches
    float warmth;                    // 1: only the tree lights the room, and that light is warm
    float goldenLamps;               // 1: most lamps are golden bulbs, 0: they have many colors
    float ribbonCount;               // how much of the ribbon we see, 1...MOST_RIBBONS
    float baubleOpacity;
    float backgroundOpacity;         // the lights in the air
    float dustOpacity;
    float snowOpacity;
    vector_float2 rounds;            // how many loops have passed, and after how many the bridges repeat
    vector_float4 dice;              // four random angles, they shape the ribbon and the branches
} TreeUniforms;

/// One hair of the ribbon of light that runs around the tree, from the star to the ground.
typedef struct {
    vector_float3 color;
    float colorPart;                 // 0: takes the color of the ribbon, 1: keeps its own
    float start;                     // on the ribbon, in turns from the top
    float end;
    float cord;                      // an angle. Hairs with the same angle stay together as one cord
    float spread;                    // how far the cord moves away from the middle of the ribbon, 0...1
    float side;                      // -1...1, place inside of the cord
    float away;                      // extra distance from the tree, 0 is on the ribbon
    float drop;                      // extra depth
    float isTail;                    // 1: leaves the ribbon and ends in the air. 0: comes back
    float isBridge;                  // 1: crosses the branches to the next round of the ribbon. Then `cord` is the number
                                     // of its bundle and `side` its own number in it. The rest is thrown in Ribbon.metal
    float isCrossing;                // 1: runs over the branches, so `crossingOpacity` can hide it
    float queue;                     // shows itself when `ribbonCount` is at least this large. 0: only while there are few
    float phase;                     // 0...1, when it shows itself in the loop. Below 0: always
    float width;
    float strength;
} Strand;

typedef NS_ENUM(EnumBackingType, LightKind) {
    LightKindLamp    = 0,            // hangs in the tree
    LightKindDust    = 1,            // falls off the ribbon
    LightKindFloater = 2,            // hovers under the branches
    LightKindComet   = 3             // runs down the ribbon
};

/// Any round light.
typedef struct {
    vector_float3 color;             // linear RGB
    float turn;                      // on the staircase or on the ribbon. Floaters: around the trunk
    float fall;                      // 0 at the neck of a step, 1 at its lip. Floaters: depth on the canvas
    float reach;                     // 1 is the surface of the tree
    float size;                      // radius of the core
    float strength;
    float rate;                      // blinks or lives per loop. A whole number, or the loop would jump
    float phase;                     // 0...1
    int kind;                        // LightKind
} Light;

/// A light or a grain of dust in the air of the room.
typedef struct {
    vector_float3 color;
    vector_float3 place;             // x and y: 0...1 in the picture, z: distance to the tree
    float size;
    float strength;
    float rise;                      // ways up per loop, a whole number
    float wind;                      // ways to the right per loop, a whole number. 0: not dust
    float rate;                      // blinks per loop, a whole number
    float phase;
} Particle;

/// The honeycomb in which the snowflakes grow.
typedef NS_ENUM(EnumBackingType, CrystalSize) {
    CrystalSizeCells    = 110,       // from the middle to the border
    CrystalSizeArm      = 94,        // a crystal is finished when its arms are this long
    CrystalSizeColumns  = 112,       // the piece that we keep, rounded up to blocks of 8
    CrystalSizeRows     = 56,
    CrystalSizeCrystals = 12
};

/// The pictures after the grown crystals. They are put together from grown crystals and from simple prisms of ice.
/// Up to `CrystalKindRimed` they are flat plates, the others are bodies that look thick from every side.
typedef NS_ENUM(EnumBackingType, CrystalKind) {
    CrystalKindTwelveArms    = 12,   // two stars that grew together, one turned by 30 degrees
    CrystalKindTwelveLeaves  = 13,
    CrystalKindDoublePlate   = 14,   // a small crystal on a short axle in front of a large one
    CrystalKindDoubleStar    = 15,
    CrystalKindTriangle      = 16,
    CrystalKindTriangleStar  = 17,   // a triangle with arms at its corners
    CrystalKindRimed         = 18,   // a star that flew through a cloud: frozen drops stick to it
    CrystalKindSpatial       = 19,   // stars in several planes with one middle
    CrystalKindColumn        = 20,   // a prism with a hollow at each end
    CrystalKindNeedles       = 21,
    CrystalKindCappedColumn  = 22,   // a column with a plate at each end, like a spool
    CrystalKindRosette       = 23,   // columns that grew out of one point
    CrystalKindGraupel       = 24,   // so many frozen drops that it became a soft ball
    CrystalKindClump         = 25,   // crystals that met on their way down. The first of four pictures
    CrystalKindCount         = 29
};

/// The weather in which one snowflake grows.
typedef struct {
    float water;                     // in the air at the start, 0...1. More water: more twigs
    float frost;                     // what the ice gets in each step. More frost: more solid
    float laterFrost;                // the same, after the flake has fallen into other air
    float change;                    // how long the arms are at this moment. 1 is never
} CrystalRecipe;

/// One falling snowflake.
typedef struct {
    vector_float3 place;             // x and y: 0...1 in the picture, z: distance to the tree
    float size;                      // radius
    float strength;
    float falls;                     // ways down per loop, a whole number
    float swings;                    // glides from side to side per loop, a whole number
    float tumbles;                   // turns of the plate per loop, a whole number. 0: it only rocks
    float wheel;                     // turns in its own plane per loop, a whole number
    float phase;                     // an angle
    float hinge;                     // an angle: the plate tumbles around this line
    int crystal;                     // which picture
} Snowflake;

typedef NS_ENUM(EnumBackingType, BaubleShape) {
    BaubleShapeBall   = 0,
    BaubleShapeCone   = 1,           // a pine cone
    BaubleShapeFinial = 2,           // a ball with a long tip
    BaubleShapeDrop   = 3,           // a tear
    BaubleShapeOnion  = 4,           // wide in the middle, a point at both ends
    BaubleShapeIcicle = 5,
    BaubleShapeBell   = 6,
    BaubleShapeAcorn  = 7,
    BaubleShapeMushroom = 8,
    BaubleShapeLentil = 9,           // a flat ball
    BaubleShapeDouble = 10,          // a small ball on a large one
    // Figures. They are not round, see Figures.h.
    BaubleShapePrayingAngel = 11,
    BaubleShapeTrumpetAngel = 12,
    BaubleShapeStarAngel    = 13,
    BaubleShapeCherub       = 14,
    BaubleShapeFlyingDove   = 15,
    BaubleShapeSnowman      = 16,
    BaubleShapeNutcracker   = 17,
    BaubleShapeSanta        = 18
};

typedef NS_ENUM(EnumBackingType, BaubleFinish) {
    BaubleFinishShiny     = 0,
    BaubleFinishSatin     = 1,       // matte, like frosted glass
    BaubleFinishClear     = 2,       // nearly no lacquer, we look through it
    BaubleFinishReflector = 3        // three hollow mirrors are pressed into the ball
};

/// An ornament that hangs from the upper edge of the screen.
typedef struct {
    vector_float2 hook;              // where its thread begins, on the canvas
    float drop;                      // length of the thread
    float radius;
    float phase;                     // an angle, different for every ornament
    // How it hangs right now, in radians. BaubleMotion computes it for every picture.
    vector_float2 lean;              // of the thread: to the right, and towards us
    vector_float2 tilt;              // of the body
    float twist;
    int shape;                       // BaubleShape. An enum has another size in Swift than in Metal
    int design;                      // which grains it wears
    int finish;                      // BaubleFinish
    int capStart;                    // number of its first grain that belongs to the cap
    vector_float3 glass;             // the lacquer
    vector_float3 deep;              // the glitter goes from this color...
    vector_float3 light;             // ...to this one
} Bauble;

/// A grain of glitter on an ornament. Lengths in radii of the ornament.
typedef struct {
    vector_float3 place;
    vector_float3 normal;            // of the glass under it
    vector_float3 mirror;            // where the grain itself looks
    float size;
    float strength;
    float tint;                      // 0 deep color, 1 light color
} Grain;

typedef struct {
    vector_float2 texelSize;         // of the source texture
    float strength;
    float threshold;                 // only light above it glows
    float exposure;
    float headroom;                  // the brightest light of the screen. 1 is normal white
    float warmth;                    // 1: a dark room, so the glow is wide and a little red
} BloomUniforms;

// MARK: - The shape of the ornaments

#define BAUBLE_CAP_GRAINS 260
#define REFLECTORS 3
/// Radius of a hollow mirror, in radii of the ball.
#define REFLECTOR_SIZE 0.66f
/// Distance of the beads on a thread.
#define BEAD_SPACING 2.6f

/// Half of the height, in radii.
static inline float baubleHeight(BaubleShape shape)
{
    switch (shape) {
        case BaubleShapeCone:     return 1.45f;
        case BaubleShapeFinial:   return 1.75f;
        case BaubleShapeDrop:     return 1.45f;
        case BaubleShapeOnion:    return 1.40f;
        case BaubleShapeIcicle:   return 2.60f;
        case BaubleShapeBell:     return 1.05f;
        case BaubleShapeAcorn:    return 1.25f;
        case BaubleShapeMushroom: return 1.00f;
        case BaubleShapeLentil:   return 0.64f;
        case BaubleShapeDouble:   return 1.55f;
        case BaubleShapePrayingAngel:
        case BaubleShapeTrumpetAngel:
        case BaubleShapeStarAngel: return 1.14f;
        case BaubleShapeCherub:   return 0.89f;
        case BaubleShapeFlyingDove: return 0.80f;
        case BaubleShapeSnowman:  return 1.05f;
        case BaubleShapeNutcracker: return 1.23f;
        case BaubleShapeSanta:    return 1.00f;
        default:                  return 1.0f;
    }
}

/// The outline of a ball. `middle` and `half` are its place and half of its size on the axis.
static inline float ballRadius(float height, float middle, float half_)
{
    float place = (height - middle) / half_, round = 1.0f - place * place;
    return round > 0.0f ? ROOT(round) : 0.0f;
}

/// How wide an ornament is at a height between -1 and 1.
static inline float baubleRadius(BaubleShape shape, float height)
{
    float round = ballRadius(height, 0.0f, 1.0f);
    switch (shape) {
        case BaubleShapeCone:
            return round * (0.86f + 0.24f * height);
        case BaubleShapeFinial: {
            // A ball in the upper half, and a tip below it.
            float ball = ballRadius(height, 0.32f, 0.66f), tip = (height + 1.0f) / 1.32f;
            tip = tip > 0.0f ? (tip < 1.0f ? 0.62f * tip * tip + 0.05f * tip : 0.0f) : 0.0f;
            return ball > tip ? ball : tip;
        }
        case BaubleShapeDrop:
            return round * (0.86f - 0.68f * height) * 0.88f;
        case BaubleShapeOnion:
            return round * round * round * 0.94f + 0.06f * round;
        case BaubleShapeIcicle: {
            // Thick above, a needle below, with a few soft waves.
            float along = 0.5f + 0.5f * height, end = 1.0f - height * height * height * height * height * height;
            float wave = height * 5.0f - (float)(int)(height * 5.0f + 5.0f) + 5.0f;          // 0...1 in every ring
            return (end > 0.0f ? ROOT(end) : 0.0f) * (0.05f + 0.43f * along) * (0.90f + 0.48f * wave * (1.0f - wave));
        }
        case BaubleShapeBell: {
            float dome = height > 0.10f ? ballRadius(height, 0.10f, 0.90f) : 1.0f;
            float flare = height < 0.10f ? (0.10f - height) / 1.10f : 0.0f, lip = (height + 1.0f) * 9.0f;
            lip = lip < 1.0f ? ROOT(lip > 0.0f ? lip : 0.0f) : 1.0f;
            return (0.60f * dome + 0.40f * flare * flare) * lip;
        }
        case BaubleShapeAcorn: {
            float cap = height > 0.12f ? ballRadius(height, 0.12f, 0.88f) : ballRadius(height, 0.12f, 0.10f);
            float nut = height < 0.20f ? 0.84f * ballRadius(height, 0.12f, 1.12f) * (1.0f + 0.12f * height) : 0.0f;
            return cap > nut ? cap : nut;
        }
        case BaubleShapeMushroom: {
            float cap = height > -0.05f ? ballRadius(height, -0.05f, 1.05f) : ballRadius(height, -0.05f, 0.14f);
            float foot = (height + 1.0f) * 6.0f;
            foot = foot < 1.0f ? ROOT(foot > 0.0f ? foot : 0.0f) : 1.0f;
            float stem = height < 0.0f ? (0.27f + 0.17f * height * height) * foot : 0.0f;
            return cap > stem ? cap : stem;
        }
        case BaubleShapeDouble: {
            float large = ballRadius(height, -0.355f, 0.645f), small = 0.62f * ballRadius(height, 0.60f, 0.40f);
            return large > small ? large : small;
        }
        default:
            return round;
    }
}

// MARK: - The shape of the tree

#define TREE_TOP 345.0f
#define TREE_BOTTOM 940.0f
/// Steps of the spiral staircase, from the star to the ground. In the last turn the step gets lower and lower,
/// until it has slipped under the one above. So the spiral has no visible end.
#define SKIRT_TURNS 7.0f
#define RIBBON_TURNS 5.4f
/// The lights that run down the ribbon keep this distance, in turns. RIBBON_TURNS is a multiple of it.
#define COMET_SPACING 1.35f
/// The most hairs that can cross together from one round of the ribbon to the next.
#define BRIDGE_HAIRS 9
/// The fullest ribbon. Its normal count is 12.
#define MOST_RIBBONS 40

/// How far the branches reach at a depth of the canvas.
static inline float treeRadius(float depth)
{
    const float profile[21] = { 3, 12, 30, 55, 82, 103, 117, 127, 137, 147, 157,
                                171, 187, 202, 218, 234, 252, 277, 308, 332, 340 };
    float place = (depth - TREE_TOP) / 30.0f;
    if (place <= 0.0f) return 3.0f;
    if (place >= 20.0f) return 340.0f;
    int index = (int)place;
    float part = place - (float)index;
    return profile[index] + (profile[index + 1] - profile[index]) * part;
}

/// Where the lip of the staircase is after some turns. Every step is higher than the one above,
/// and the last one runs level instead of ending in the air.
static inline float lipDepth(float turn)
{
    float depth = 350.0f + 78.0f * turn + 5.2f * turn * turn;
    float mix = 0.5f + 0.5f * (depth - TREE_BOTTOM) / 60.0f;        // a soft minimum
    mix = mix < 0.0f ? 0.0f : (mix > 1.0f ? 1.0f : mix);
    return depth + (TREE_BOTTOM - depth) * mix - 60.0f * mix * (1.0f - mix);
}

#endif
