import simd

/// Throws the dice once and hangs everything into the tree.
struct Decoration {
    private(set) var strands: [Strand] = []
    private(set) var lights: [Light] = []
    private(set) var particles: [Particle] = []
    /// Sorted from far to near, because a near flake covers what is behind it.
    private(set) var snowflakes: [Snowflake] = []
    /// Random angles that shape the ribbon and the branches.
    let shape: SIMD4<Float>

    private var dice: SeededGenerator

    private enum Palette {
        static let gold = SIMD3<Float>(1.0, 0.40, 0.045)
        static let amber = SIMD3<Float>(1.0, 0.20, 0.02)
        static let red = SIMD3<Float>(1.0, 0.05, 0.03)
        static let pink = SIMD3<Float>(0.90, 0.07, 0.50)
        static let violet = SIMD3<Float>(0.36, 0.05, 0.95)
        static let blue = SIMD3<Float>(0.01, 0.12, 1.0)
        static let cyan = SIMD3<Float>(0.005, 0.42, 0.85)
        static let teal = SIMD3<Float>(0.005, 0.50, 0.32)
        static let cold = [cyan, blue, red, pink, teal]
    }

    init(seed: UInt64) {
        dice = SeededGenerator(seed: seed)
        shape = SIMD4(dice.angle(), dice.angle(), dice.angle(), dice.angle())
        addLamps()
        addFloaters()
        addRibbon(.normal)
        addDust()
        addParticles()
        addSnow()
        addBridges()
        addRibbon(.second)
        addRibbon(.third)
        addThread()
    }

    // MARK: - The tree

    /// A random place on the staircase where every piece of the surface is equally likely:
    /// the wide steps at the bottom get more than the small ones at the top, and the thin end of the last one gets few.
    private mutating func turn() -> Float {
        while true {
            let turn = dice.value(0.05...SKIRT_TURNS)
            let tall = turn < 5 ? 1 : (lipDepth(turn) - lipDepth(turn - 1)) / 120
            if dice.value(0...340) < (treeRadius(lipDepth(turn)) + 10) * tall { return turn }
        }
    }

    /// More things hang close to the lip than in the dark neck.
    private mutating func fall() -> Float { pow(dice.value(0...1), 0.62) }

    /// Lamps of one color stand together in clouds, with some strangers between them.
    private mutating func color(angle: Float, depth: Float) -> SIMD3<Float> {
        if depth < 440 { return dice.chance(0.8) ? Palette.gold : Palette.amber }
        let cloud = sin(2 * angle + 0.021 * depth + shape.x) + sin(3 * angle - 0.034 * depth + shape.y)
        let roll = dice.value(0...1)
        if roll < 0.10 { return Palette.pink }
        if roll < 0.17 { return Palette.red }
        if roll < 0.30 { return Palette.blue }
        if cloud > 0.15 { return roll < 0.82 ? Palette.teal : Palette.gold }
        return roll < 0.72 ? Palette.gold : (roll < 0.90 ? Palette.amber : Palette.cyan)
    }

    private mutating func addLamp(turn: Float, fall: Float, color: SIMD3<Float>, reach: Float, size: Float, strength: Float) {
        lights.append(Light(color: color, turn: turn, fall: fall, reach: reach, size: size, strength: strength,
                            rate: dice.value(3...16).rounded(), phase: dice.value(0...1),
                            kind: Int32(LightKind.lamp.rawValue)))
    }

    private mutating func addLamps() {
        func add(_ count: Int, size: ClosedRange<Float>, strength: ClosedRange<Float>, reach: ClosedRange<Float>) {
            for _ in 0..<count {
                let turn = turn(), fall = fall()
                let above = lipDepth(max(turn - 1, 0)), depth = above + (lipDepth(turn) - above) * fall
                addLamp(turn: turn, fall: fall, color: color(angle: 2 * .pi * turn, depth: depth), reach: dice.value(reach),
                        size: dice.rarelyHigh(size), strength: dice.rarelyHigh(strength))
            }
        }
        add(4_000, size: 0.55...1.4, strength: 0.15...1.6, reach: 1.0...1.03)
        add(3_000, size: 0.5...0.9, strength: 0.08...0.5, reach: 1.0...1.02)
        add(560, size: 1.6...2.8, strength: 0.4...1.4, reach: 1.0...1.03)
        add(190, size: 3.0...5.2, strength: 0.8...1.8, reach: 1.01...1.04)
        // A few sparks around the tree, outside of the branches.
        add(260, size: 0.6...1.5, strength: 0.4...1.6, reach: 1.06...1.25)

        // The lip of every step carries its own lights, in one color for a while.
        for _ in 0..<1_700 {
            let turn = turn()
            let color = color(angle: 2 * .pi * (turn * 6).rounded() / 6, depth: lipDepth(turn))
            addLamp(turn: turn, fall: dice.value(0.88...1.0), color: color, reach: dice.value(1.0...1.05),
                    size: dice.rarelyHigh(0.7...2.4), strength: dice.rarelyHigh(0.3...1.8))
        }

        // Strings of tiny lights that lie across the branches.
        for _ in 0..<13 {
            let start = turn(), length = dice.value(0.12...0.42), color = Palette.cold.randomElement(using: &dice)!
            let from = dice.value(0.25...0.95), to = dice.value(0.25...0.95), strength = dice.value(0.4...1.2)
            let beads = Int(length * 2 * .pi * treeRadius(lipDepth(start)) / 5.5)
            for bead in 0..<max(beads, 1) {
                let part = Float(bead) / Float(max(beads, 1))
                addLamp(turn: min(start + length * part, SKIRT_TURNS), fall: from + (to - from) * part + dice.value(-0.02...0.02), color: color, reach: 1.02,
                        size: dice.value(0.7...1.2), strength: strength * dice.rarelyHigh(0.08...1.5))
            }
        }

        // The thin top is a rope of gold up to the star.
        for _ in 0..<620 {
            addLamp(turn: dice.value(0...1), fall: 0.75 * pow(dice.value(0...1), 1.2), color: Palette.gold,
                    reach: dice.value(0.7...1.2), size: dice.rarelyHigh(0.6...1.8), strength: dice.rarelyHigh(0.4...1.7))
        }
    }

    /// Under the lowest branches hang loose lights. The large ones are flat and calm.
    private mutating func addFloaters() {
        for index in 0..<95 {
            let isLarge = index < 10
            let angle = dice.angle()
            lights.append(Light(color: isLarge ? [Palette.blue, Palette.pink, Palette.cyan].randomElement(using: &dice)!
                                               : color(angle: angle, depth: 950),
                                turn: angle / (2 * .pi), fall: 945 + 62 * pow(dice.value(0...1), 1.6),
                                reach: dice.value(0.35...1.08).squareRoot(),
                                size: isLarge ? dice.value(3.6...5.6) : dice.rarelyHigh(0.8...3.2),
                                strength: isLarge ? 0.8 : dice.rarelyHigh(0.5...1.8),
                                rate: dice.value(2...8).rounded(), phase: dice.value(0...1),
                                kind: Int32(LightKind.floater.rawValue)))
        }
    }

    // MARK: - The ribbon

    /// The count of ribbons goes from 1 to `MOST_RIBBONS`. Up to 12 it builds the normal ribbon, and then the same comes
    /// two more times. Every hair has its place in this queue.
    private enum Layer {
        case normal, second, third
        var queue: ClosedRange<Float> {
            switch self {
                case .normal: 1...12
                case .second: 13...26
                case .third: 27...Float(MOST_RIBBONS)
            }
        }
        /// Turns the cords, so new ones go into the gaps between the others.
        var shift: Float {
            switch self {
                case .normal: 0
                case .second: 0.5
                case .third: 0.25
            }
        }

        /// Spreads `count` things evenly over the queue, from `start` (0...1) on.
        func place(_ index: Int, of count: Int, from start: Float = 0, to end: Float = 1) -> Float {
            let part = start + (end - start) * Float(index) / Float(max(count - 1, 1))
            return (queue.lowerBound + part * (queue.upperBound - queue.lowerBound)).rounded()
        }
    }

    private mutating func addRibbon(_ layer: Layer) {
        addCords(layer)
        addCopies(layer)
    }

    /// The main ribbon: three thin cords, and fine hairs in the gaps between them.
    private mutating func addCords(_ layer: Layer) {
        func start(_ length: Float) -> Float { dice.value(-0.4...(RIBBON_TURNS - 0.5 * length)) }

        for cord in 0..<3 {
            let angle = 2 * .pi * (Float(cord) + layer.shift + dice.value(-0.12...0.12)) / 3
            let begin = Float(cord) / 3
            let share: Float = cord == 0 ? 1 : 0.75                            // the first one is the strongest
            func add(_ count: Int, length: ClosedRange<Float>, width: ClosedRange<Float>, strength: ClosedRange<Float>, isCore: Bool) {
                for index in 0..<count {
                    let length = dice.value(length), start = start(length)
                    // The first cord is there from the beginning, and complete. A part of it would have gaps.
                    let queue = layer == .normal && cord == 0 && isCore ? 1
                              : layer.place(index, of: count, from: max(begin, 0.09), to: isCore ? begin + 0.33 : 1)
                    strands.append(Strand(color: Palette.pink, colorPart: isCore ? 0 : dice.value(0...0.25), start: start,
                                          end: start + length, cord: angle, spread: 0.8,
                                          side: dice.value(-1...1) * (isCore ? 0.35 : 1), away: 0, drop: 0, isTail: 0, isBridge: 0,
                                          isCrossing: 0, queue: queue, phase: isCore ? -1 : dice.value(0...1),
                                          width: dice.rarelyHigh(width), strength: share * dice.rarelyHigh(strength)))
                }
            }
            add(11, length: 1.3...2.4, width: 1.9...3.2, strength: 0.55...1.25, isCore: true)
            add(24, length: 0.7...1.8, width: 0.8...1.4, strength: 0.35...1.5, isCore: false)
        }
        for index in 0..<46 {
            let length = dice.value(0.5...1.4), start = start(length)
            strands.append(Strand(color: Palette.cold.randomElement(using: &dice)!, colorPart: dice.chance(0.3) ? 0.8 : 0,
                                  start: start, end: start + length, cord: dice.angle(), spread: dice.value(0.3...1.1),
                                  side: 0, away: 0, drop: 0, isTail: 0, isBridge: 0, isCrossing: 0,
                                  queue: layer.place(index, of: 46, from: 0.09), phase: dice.value(0...1),
                                  width: dice.value(0.6...0.95), strength: dice.rarelyHigh(0.15...0.8)))
        }
    }

    /// The pieces of a cord lie at random places, so a single cord can have gaps. This thread runs through the first one
    /// from the star to the ground. With more ribbons nobody needs it, and it fades out.
    private mutating func addThread() {
        guard let cord = strands.first?.cord else { return }
        for piece in 0..<7 {
            let start = 0.9 * Float(piece) - 0.6
            strands.append(Strand(color: Palette.pink, colorPart: 0, start: start, end: start + 1.8, cord: cord, spread: 0.8,
                                  side: 0, away: 0, drop: 0, isTail: 0, isBridge: 0, isCrossing: 0, queue: 0, phase: -1,
                                  width: 2, strength: 0.6))
        }
    }

    /// Small copies of the ribbon: a few parallel hairs in one color that leave it together.
    private mutating func addCopies(_ layer: Layer) {
        func add(_ count: Int, hairs: ClosedRange<Int>, length: ClosedRange<Float>, away: ClosedRange<Float>,
                 drop: ClosedRange<Float>, step: Float, isTail: Bool, isCrossing: Bool = false, warm: Float) {
            for index in 0..<count {
                let length = dice.value(length), hairs = Int.random(in: hairs, using: &dice)
                // Spread over the whole ribbon. Pure dice would leave long parts without any copy.
                let place = (Float(index) + dice.value(0...1)) / Float(count)
                let start = 0.5 + place * (RIBBON_TURNS - 0.7 - 0.6 * length)
                let away = dice.value(away), drop = dice.value(drop) * (dice.chance(0.5) ? 1 : -1)
                let cord = dice.angle(), phase = dice.value(0...1), strength = dice.value(0.6...1.3)
                let color = dice.chance(warm) ? [Palette.amber, Palette.gold].randomElement(using: &dice)!
                                              : [Palette.cyan, Palette.blue, Palette.pink, Palette.red].randomElement(using: &dice)!
                let main = Int.random(in: 0..<hairs, using: &dice)
                // In steps of 5, so the first ones are not all at the top.
                let queue = layer.place(index * 5 % count, of: count, from: 0.09)
                for hair in 0..<hairs {
                    let next = Float(hair) * step
                    strands.append(Strand(color: color, colorPart: 0.92, start: start + dice.value(-0.05...0.05),
                                          end: start + length * dice.value(0.82...1.1), cord: cord, spread: 0.5,
                                          side: 0, away: away + next, drop: drop + (drop < 0 ? -90 : 90) * next,
                                          isTail: isTail ? 1 : 0, isBridge: 0, isCrossing: isCrossing ? 1 : 0, queue: queue,
                                          phase: phase + dice.value(-0.05...0.05) + 1, width: hair == main ? 1.7 : dice.value(0.75...1.15),
                                          strength: strength * (hair == main ? 1.2 : dice.value(0.45...1.0))))
                }
            }
        }
        // Beside the ribbon and back, wide loops that end in the air, and bundles that cross the branches.
        add(9, hairs: 3...5, length: 0.7...1.4, away: 0.03...0.12, drop: 9...22, step: 0.018, isTail: false, warm: 0.5)
        add(13, hairs: 3...6, length: 0.5...0.9, away: 0.14...0.36, drop: 0...22, step: 0.030, isTail: true, warm: 0.2)
        add(6, hairs: 2...3, length: 0.35...0.6, away: -0.02...0.02, drop: 50...95, step: 0.050, isTail: true, isCrossing: true, warm: 0.15)
    }

    /// Bundles that leave one round of the ribbon, cross the branches and flow into the next round below.
    /// Here we only make room for them. Where they cross, how many hairs come along and how long each one is, changes
    /// all the time, so those dice are thrown in Ribbon.metal.
    private mutating func addBridges() {
        for bundle in 0..<Int(MOST_RIBBONS) {
            for hair in 0..<Int(BRIDGE_HAIRS) {
                strands.append(Strand(color: Palette.violet, colorPart: 0.95, start: 0, end: 0, cord: Float(bundle), spread: 0.6,
                                      side: Float(hair), away: 0, drop: 0, isTail: 0, isBridge: 1, isCrossing: 1, queue: Float(bundle + 1),
                                      phase: -1, width: 1, strength: 1))
            }
        }
    }

    /// The air of the room: large discs far away, smaller ones near the tree, and dust in the wind.
    private mutating func addParticles() {
        let warm = [SIMD3<Float>(1.0, 0.42, 0.10), SIMD3(1.0, 0.24, 0.06), SIMD3(1.0, 0.54, 0.18)]
        let cold = [SIMD3<Float>(0.10, 0.62, 0.48), SIMD3(0.20, 0.78, 0.62)]
        let groups = (0..<7).map { SIMD2(($0 % 2 == 0 ? 0.02 : 0.70) + dice.value(0...0.28), (Float($0) + dice.value(0...1)) / 7) }
        func add(_ count: Int, z: ClosedRange<Float>, size: ClosedRange<Float>, strength: ClosedRange<Float>) {
            for _ in 0..<count {
                // Loose groups with dark air between them look more natural than an even pattern.
                var place = SIMD2(dice.value(0...1), dice.value(0...1))
                if dice.chance(0.55) {
                    let group = groups.randomElement(using: &dice)!
                    place = group + SIMD2(dice.value(-1...1) + dice.value(-1...1), dice.value(-1...1) + dice.value(-1...1)) * SIMD2(0.09, 0.07)
                    place -= place.rounded(.down)
                }
                let x = place.x                            // the cold lights gather on the right
                let color = (dice.chance(x > 0.62 ? 0.50 : 0.12) ? cold : warm).randomElement(using: &dice)!
                particles.append(Particle(color: color, place: SIMD3(place, dice.value(z)),
                                          size: dice.rarelyHigh(size), strength: dice.rarelyHigh(strength), rise: 1, wind: 0,
                                          rate: dice.value(1...5).rounded(), phase: dice.angle()))
            }
        }
        // Large and hardly visible: the room is not empty black, it has a warm haze.
        add(16, z: -9_000 ... -6_500, size: 70...150, strength: 0.06...0.18)
        add(60, z: -8_000 ... -2_600, size: 2...6, strength: 0.25...2.0)
        add(100, z: -2_600 ... -900, size: 1.5...4, strength: 0.30...4.4)
        add(150, z: -900 ... 200, size: 0.6...1.5, strength: 0.2...1.8)
        add(10, z: 900...1_900, size: 2...4, strength: 0.06...0.20)

        let dust = [SIMD3<Float>(1.0, 0.50, 0.16), SIMD3(1.0, 0.62, 0.26), SIMD3(1.0, 0.74, 0.40), SIMD3(1.0, 0.88, 0.70), SIMD3(0.55, 0.74, 1.0)]
        func addDust(_ place: SIMD2<Float>, z: Float, wind: Float, rise: Float, strength: ClosedRange<Float>) {
            particles.append(Particle(color: dust.randomElement(using: &dice)!, place: SIMD3(place, z),
                                      size: dice.rarelyHigh(0.18...0.75), strength: dice.rarelyHigh(0.05...1) * dice.rarelyHigh(strength),
                                      rise: rise, wind: wind, rate: dice.value(3...10).rounded(), phase: dice.angle()))
        }
        for _ in 0..<1_100 {
            // What is near seems to fly faster. That alone already looks deep.
            let z = dice.value(-1_800...1_500), near = (z + 1_800) / 3_300
            addDust(SIMD2(dice.value(0...1), dice.value(0...1)), z: z, wind: (1 + 3 * near + dice.value(0...1)).rounded(),
                    rise: dice.value(-1.4...1.4).rounded(), strength: 0.30...5.0)
        }
        // Wind carries dust in long, thin veils. All grains of a veil have the same speed, or it would fall apart.
        for veil in 0..<5 {
            let middle = (Float(veil) + dice.value(0.2...0.8)) / 5, bend = dice.value(0.04...0.10), start = dice.angle()
            let z = dice.value(-900...300), wind = dice.value(1...2.4).rounded()
            for _ in 0..<240 {
                let x = dice.value(0...1), thick = (dice.value(-1...1) + dice.value(-1...1) + dice.value(-1...1)) * 0.022
                let y = middle + bend * sin(2 * .pi * x + start) + thick
                addDust(SIMD2(x, y - y.rounded(.down)), z: z + dice.value(-250...250), wind: wind, rise: 0, strength: 0.25...3.6)
            }
        }
    }

    /// From tiny flakes far behind the tree to a few large ones right in front of the camera.
    private mutating func addSnow() {
        let shares = (0..<Crystals.count).map(Crystals.share), all = shares.reduce(0, +)
        func anyCrystal() -> Int {
            var rest = dice.value(0...all)
            return shares.firstIndex { rest -= $0; return rest <= 0 } ?? 0
        }
        // Right in front of the camera everything is blurred. Only a star is still a snowflake there.
        func commonCrystal() -> Int {
            while true {
                let crystal = anyCrystal()
                if shares[crystal] >= 5 { return crystal }
            }
        }
        func add(_ count: Int, z: ClosedRange<Float>, size: ClosedRange<Float>, falls: ClosedRange<Float>, strength: ClosedRange<Float>) {
            for _ in 0..<count {
                let crystal = z.lowerBound > 800 ? commonCrystal() : anyCrystal()
                // A lacy star is mostly air: it swings slowly and wide. A solid plate is heavier and hurries.
                let weight = Crystals.weight(of: crystal)
                func eitherWay(_ value: Float) -> Float { dice.chance(0.5) ? value : -value }
                snowflakes.append(Snowflake(place: SIMD3(dice.value(0...1), dice.value(0...1), dice.value(z)),
                                            size: dice.rarelyHigh(size), strength: dice.rarelyHigh(strength),
                                            falls: (dice.value(falls) + 0.5 * weight).rounded(),
                                            swings: (dice.value(3...5) + 4 * weight).rounded(),
                                            tumbles: dice.chance(0.65) ? 0 : eitherWay(dice.value(1...3).rounded()),
                                            wheel: eitherWay(dice.value(0...1.5).rounded()),
                                            phase: dice.angle(), hinge: dice.angle(), crystal: Int32(crystal)))
            }
        }
        add(260, z: -3_200 ... -500, size: 4...11, falls: 0.6...1.4, strength: 1.0...2.8)
        add(130, z: -500...700, size: 6...15, falls: 0.8...2.2, strength: 1.0...3.0)
        add(26, z: 900...2_300, size: 10...19, falls: 1.8...3.2, strength: 0.7...1.6)
        snowflakes.sort { $0.place.z < $1.place.z }
    }

    private mutating func addDust() {
        for _ in 0..<1_500 {
            // For dust, `reach` chooses the cord and `fall` says how far it flies.
            lights.append(Light(color: dice.chance(0.6) ? Palette.gold : Palette.cold.randomElement(using: &dice)!,
                                turn: dice.value(0.2...RIBBON_TURNS), fall: dice.value(0...1), reach: dice.value(0...1),
                                size: dice.rarelyHigh(0.6...1.7), strength: dice.rarelyHigh(0.8...3),
                                rate: dice.value(3...8).rounded(), phase: dice.value(0...1),
                                kind: Int32(LightKind.dust.rawValue)))
        }
        let comets = Int((RIBBON_TURNS / COMET_SPACING).rounded())
        for index in 0..<comets {
            lights.append(Light(color: SIMD3(1.0, 0.62, 0.25), turn: 0, fall: 0, reach: 0, size: 3.2, strength: 2.2,
                                rate: 0, phase: Float(index) / Float(comets), kind: Int32(LightKind.comet.rawValue)))
        }
    }
}
