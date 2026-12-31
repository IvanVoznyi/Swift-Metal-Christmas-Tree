//
//  Crystals.metal
//  Grows snowflakes out of cold air. This happens once, when the app starts.
//
//  The air is a honeycomb of cells with water in it. A cell with 1 or more is ice. The model is
//  from C. Reiter, "A local cellular model for snow crystal growth" (2005).
//

#include <metal_stdlib>
#include "ShaderTypes.h"
#include "Stage.h"
using namespace metal;

// MARK: - The honeycomb

constant int2 neighbours[6] = { {1, 0}, {-1, 0}, {0, 1}, {0, -1}, {1, -1}, {-1, 1} };

/// A snowflake is the same 12 times, so we only keep one piece: 0 <= y <= x. This finds the cell
/// of our piece that has the same water as `cell`.
static int2 fold(int2 cell)
{
    int3 a = abs(int3(cell, cell.x + cell.y));
    int largest = max3(a.x, a.y, a.z), smallest = min3(a.x, a.y, a.z);
    return int2(a.x + a.y + a.z - largest - smallest, smallest);
}

static bool isInside(int2 cell) { return cell.y <= cell.x && cell.x + cell.y <= CrystalSizeCells; }

/// The place of a cell in the buffer.
static uint indexOf(int2 cell, uint crystal)
{
    return (crystal * CrystalSizeRows + uint(cell.y)) * CrystalSizeColumns + uint(cell.x);
}

// MARK: - Growing

/// Step 1: which water is still free? Ice, and the air that touches ice, hold their water.
kernel void findFreeWater(const device float *water [[buffer(BufferIndexWater)]],
                          device float *freeWater [[buffer(BufferIndexFreeWater)]],
                          uint3 position [[thread_position_in_grid]])
{
    int2 cell = int2(position.xy);
    if (!isInside(cell)) return;
    float own = water[indexOf(cell, position.z)];
    bool held = own >= 1.0;
    for (int i = 0; i < 6 && !held; i++) {
        int2 next = fold(cell + neighbours[i]);
        held = isInside(next) && water[indexOf(next, position.z)] >= 1.0;
    }
    freeWater[indexOf(cell, position.z)] = held ? 0.0 : own;
}

/// Step 2: free water spreads to its neighbours, and held water grows by a little frost.
kernel void growCrystal(device float *water [[buffer(BufferIndexWater)]],
                        const device float *freeWater [[buffer(BufferIndexFreeWater)]],
                        constant CrystalRecipe *recipes [[buffer(BufferIndexRecipes)]],
                        uint3 position [[thread_position_in_grid]])
{
    int2 cell = int2(position.xy);
    CrystalRecipe recipe = recipes[position.z];
    if (cell.x + cell.y >= CrystalSizeCells || !isInside(cell)) return;    // the border never changes
    // No free water at a cell of the arm means that the ice has arrived there.
    if (freeWater[indexOf(int2(CrystalSizeArm, 0), position.z)] == 0.0) return;
    int turningPoint = int(recipe.change * float(CrystalSizeArm));
    bool isLater = freeWater[indexOf(int2(turningPoint, 0), position.z)] == 0.0;

    float around = 0.0;
    for (int i = 0; i < 6; i++) {
        int2 next = fold(cell + neighbours[i]);
        around += isInside(next) ? freeWater[indexOf(next, position.z)] : recipe.water;
    }
    uint index = indexOf(cell, position.z);
    float own = freeWater[index];
    float frost = own == 0.0 ? (isLater ? recipe.laterFrost : recipe.frost) : 0.0;
    water[index] += 0.5 * (around / 6.0 - own) + frost;
}

// MARK: - From cells to a picture

struct Ice {
    float cover;                     // 0 is air, 1 is ice
    float height;                    // how thick it is, 0...1
    float2 slope;                    // how the surface leans
};

/// How thick the ice of one cell is. Real plates are not flat: a ridge runs along each arm and
/// between the arms, and every change of the weather leaves a ring.
static float heightOf(int2 cell, float amount, float thickest, uint crystal)
{
    float growth = pow(saturate((amount - 1.0) / max(thickest, 0.05)), 0.6);
    float distance = float(cell.x + cell.y);                       // from the centre, in rings of cells
    float arm = float(cell.y), gap = float(cell.x - cell.y);
    float ridge = exp(-0.12 * arm * arm) + 0.6 * exp(-0.10 * gap * gap);
    float ring = sin(distance * 0.33 + 2.2 * sin(distance * 0.071 + float(crystal)));
    return 0.25 + 0.30 * growth + 0.30 * ridge + 0.15 * smoothstep(0.3, 0.9, ring);
}

/// The ice at one point of a crystal whose arms go almost to 1. A soft brush over the cells
/// around hides the honeycomb.
static Ice iceAt(float2 p, uint crystal, const device float *water)
{
    Ice ice = { 0.0, 0.0, 0.0 };
    if (length(p) > 1.0) return ice;
    constexpr float cells = float(CrystalSizeCells) * 0.9;
    float2 center = p * cells;
    int row = int(round(center.y * 2.0 / sqrt(3.0)));
    int column = int(round(center.x - 0.5 * float(row)));
    float thickest = water[indexOf(int2(0), crystal)] - 1.0;

    float total = 0.0;
    for (int y = -3; y <= 3; y++) {
        for (int x = -3; x <= 3; x++) {
            int2 cell = int2(column + x, row + y);
            float2 away = float2(cell.x + 0.5 * cell.y, cell.y * 0.5 * sqrt(3.0)) - center;
            float weight = exp(-1.1 * dot(away, away));
            total += weight;
            int2 same = fold(cell);
            if (!isInside(same)) continue;
            float amount = water[indexOf(same, crystal)];
            if (amount < 1.0) continue;
            float height = heightOf(same, amount, thickest, crystal);
            ice.cover += weight;
            ice.height += weight * height;
            ice.slope += weight * height * away * 2.2;       // the derivative of the brush
        }
    }
    ice.cover /= total;
    ice.height /= total;
    ice.slope /= total;
    return ice;
}

// MARK: - Pieces

/// A grown crystal at another place, turned, and squeezed in one direction as if it was tilted.
static Ice piece(float2 p, float2 center, float turn, float2 size, uint crystal, const device float *water)
{
    float2x2 rotate = float2x2(cos(turn), -sin(turn), sin(turn), cos(turn));
    Ice part = iceAt(rotate * (p - center) / size, crystal, water);
    part.slope = transpose(rotate) * part.slope;
    return part;
}

/// Lays one piece in front of the others. Ice is clear, so what is behind still shines through.
static Ice inFront(Ice part, Ice behind)
{
    behind.height = behind.height * (1.0 - 0.5 * part.cover) + 0.6 * part.height;
    behind.slope = mix(behind.slope, part.slope, 0.7 * part.cover);
    behind.cover = max(behind.cover, part.cover);
    return behind;
}

/// A plate on an axle, closer to the light than the one behind it. So it is brighter and its edges are stronger.
static Ice raised(Ice ice)
{
    ice.height *= 1.7;
    ice.slope *= 2.2;
    return ice;
}

// MARK: - Prisms

/// x: 1 inside of the ice, 0 outside. y: how thick it is.
static float2 thicker(float2 a, float2 b) { return float2(max(a.x, b.x), max(a.y, b.y)); }

static float inside(float distance) { return smoothstep(0.012, -0.012, distance); }

/// A flat plate with six sides. Every second side is `near` to the middle, the others are `far`. Equal numbers
/// give a hexagon, different ones a triangle with cut corners.
static float2 plate(float2 p, float near, float far)
{
    float first = 0.0, second = 0.0;                     // the two sides that are closest to us
    for (int i = 0; i < 6; i++) {
        float angle = fullTurn * (float(i) + 0.5) / 6.0;
        float side = dot(p, float2(cos(angle), sin(angle))) / (i % 2 ? near : far);
        second = max(second, min(side, first));
        first = max(first, side);
    }
    float ridge = exp(-28.0 * (first - second));         // from the middle to each corner
    float ring = smoothstep(0.2, 0.8, sin(34.0 * first + 2.0 * sin(9.0 * first)));
    return inside((first - 1.0) * near) * float2(1.0, 0.42 + 0.34 * ridge + 0.16 * ring);
}

/// A column that lies on its side. We see three of its six faces. `hollow` is how deep the funnels at the ends go.
static float2 column(float2 p, float length, float width, float hollow)
{
    float2 q = abs(p);
    float across = q.y / width;
    float height = across < 0.5 ? 0.80 : mix(0.62, 0.30, 2.0 * across - 1.0);
    float funnel = 0.72 * width * saturate((q.x - length * (1.0 - hollow)) / (length * hollow + 0.001));
    height -= 0.38 * inside(q.y - funnel) * step(0.001, hollow);
    return inside(max(q.x - length, q.y - width)) * float2(1.0, height);
}

static float2 prismAt(float2 p, uint kind)
{
    float2 ice = 0.0;
    switch (kind) {
        case CrystalKindTriangle:
            return plate(p, 0.50, 0.76);
        case CrystalKindTriangleStar:
            // Turned by 30 degrees, so that its corners look along the arms.
            return plate(float2(p.x * 0.866 - p.y * 0.5, p.x * 0.5 + p.y * 0.866), 0.30, 0.48);
        case CrystalKindColumn:
            return column(p, 0.88, 0.25, 0.72);
        case CrystalKindNeedles:                         // a loose bundle, each one a little shifted and turned
            for (int i = 0; i < 5; i++) {
                float n = float(i) - 2.0, lean = 0.05 * sin(5.0 * n);
                float2 q = float2(p.x + 0.13 * sin(2.6 * n + 1.0), p.y - 0.075 * n - lean * p.x);
                ice = thicker(ice, column(q, 0.80 - 0.09 * abs(n), 0.030 + 0.006 * float(i % 3), 0.0));
            }
            return ice;
        case CrystalKindCappedColumn: {
            float2 behind = plate(float2((p.x - 0.60) * 5.0, p.y), 0.56, 0.56);
            float2 front = plate(float2((p.x + 0.60) * 5.0, p.y), 0.70, 0.70);
            ice = mix(behind, column(p, 0.60, 0.17, 0.5), step(0.5, column(p, 0.60, 0.17, 0.5).x));
            return mix(ice, float2(1.0, front.y), front.x);
        }
        case CrystalKindRosette:
            for (int i = 0; i < 6; i++) {
                float angle = fullTurn * (float(i) / 6.0 + 0.035 * sin(4.0 * float(i)));
                float2 along = float2(cos(angle), sin(angle));
                float2 q = float2(dot(p, along), dot(p, float2(-along.y, along.x)));
                float reach = 0.94 - 0.36 * hash(float(i) + 3.0);          // some point towards us and look short
                float width = min(0.12, 0.02 + 0.32 * max(q.x, 0.0));      // sharp where they began, like a bullet
                ice = thicker(ice, column(q - float2(0.5 * reach, 0), 0.5 * reach, width, q.x > 0.5 * reach ? 0.5 : 0.0));
            }
            return ice;
        case CrystalKindGraupel: {
            float lumps = noise(p * 3.2 + 40.0), drops = 0.6 * noise(p * 11.0 + 90.0) + 0.4 * noise(p * 23.0 + 15.0);
            float distance = length(p * float2(1.0, 1.10)) - 0.66 - 0.16 * lumps - 0.09 * drops;
            float round = sqrt(saturate(1.0 - 1.35 * dot(p, p)));
            return inside(distance) * float2(1.0, 0.15 + 0.55 * round + 0.35 * drops);
        }
        default:
            return 0.0;
    }
}

/// The same with its slope, measured between four places close by.
static Ice prism(float2 p, uint kind)
{
    const float step = 0.008;
    float2 here = prismAt(p, kind);
    float right = prismAt(p + float2(step, 0), kind).y - prismAt(p - float2(step, 0), kind).y;
    float up = prismAt(p + float2(0, step), kind).y - prismAt(p - float2(0, step), kind).y;
    constexpr float cells = float(CrystalSizeCells) * 0.9;                 // grown ice measures its slope per cell
    return { here.x, here.y, float2(right, up) / (2.0 * step * cells) };
}

// MARK: - All kinds

static Ice snowflake(float2 p, uint kind, const device float *water)
{
    if (kind < CrystalSizeCrystals) return iceAt(p, kind, water);
    const float twelfth = fullTurn / 12.0;
    Ice ice = { 0.0, 0.0, 0.0 };
    switch (kind) {
        case CrystalKindTwelveArms:
            return inFront(iceAt(p, 7, water), piece(p, 0.0, twelfth, 0.94, 7, water));
        case CrystalKindTwelveLeaves:
            return inFront(iceAt(p, 2, water), piece(p, 0.0, twelfth, 0.82, 9, water));
        case CrystalKindDoublePlate:
            return inFront(raised(piece(p, float2(0.03, 0.02), 0.0, 0.52, 5, water)), iceAt(p, 11, water));
        case CrystalKindDoubleStar:
            return inFront(raised(piece(p, float2(-0.03, 0.02), 0.0, 0.46, 10, water)), iceAt(p, 1, water));
        case CrystalKindTriangleStar: {
            // Only every second arm of a star, and the triangle in front of them.
            ice = iceAt(p, 7, water);
            float third = smoothstep(0.0, 0.25, cos(3.0 * atan2(p.y, p.x)));
            ice.cover *= third;
            ice.height *= third;
            ice.slope *= third;
            return inFront(prism(p, kind), ice);
        }
        case CrystalKindRimed: {
            // The drops make every edge ragged and every face rough.
            float2 rough = float2(noise(p * 26.0 + 10.0), noise(p * 26.0 + 60.0)) - 0.5;
            ice = iceAt(p + 0.05 * rough, 6, water);
            ice.height *= 0.75 + 0.5 * noise(p * 30.0 + 20.0);
            ice.slope += 0.30 * ice.cover * rough;
            return ice;
        }
        case CrystalKindSpatial:
            for (uint i = 0; i < 3; i++)
                ice = inFront(piece(p, 0.0, fullTurn * (0.06 + float(i) / 6.0), float2(0.98, i == 0 ? 0.62 : 0.34), i == 1 ? 1 : 5, water), ice);
            return ice;
        default:
            break;
    }
    if (kind < CrystalKindClump) return prism(p, kind);

    for (uint i = 0; i < 5; i++) {
        float4 dice = fract(sin(float(kind * 5 + i) * float4(12.99, 78.23, 37.72, 53.11)) * 43758.5);
        float angle = fullTurn * (float(i) / 5.0 + 0.15 * dice.x);
        float2 center = (i == 0 ? 0.08 : 0.42) * float2(cos(angle), sin(angle));
        Ice part = piece(p, center, fullTurn * dice.z, mix(0.36, 0.52, dice.y) * float2(1.0, mix(0.45, 1.0, dice.w)),
                         (kind * 7 + i * 5) % CrystalSizeCrystals, water);
        part.slope += part.cover * 0.5 * (dice.xy - 0.5);
        ice = inFront(part, ice);
    }
    return ice;
}

/// One picture for each kind.
kernel void bakeCrystals(const device float *water [[buffer(BufferIndexWater)]],
                         texture2d_array<float, access::write> pictures [[texture(TextureIndexCrystals)]],
                         uint3 position [[thread_position_in_grid]])
{
    float2 p = (float2(position.xy) + 0.5) / float(pictures.get_width()) * 2.0 - 1.0;
    Ice ice = snowflake(p, position.z, water);
    pictures.write(float4(ice.cover, saturate(ice.height), 0.5 + 0.5 * clamp(ice.slope, -1.0, 1.0)),
                   position.xy, position.z);
}
