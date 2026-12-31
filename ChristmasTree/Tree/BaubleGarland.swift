import simd

/// Hangs the ornaments from the upper edge of the screen, around the tree but never over it.
/// The free space is different in every window, so this runs again when the size changes.
struct BaubleGarland {
    private(set) var baubles: [Bauble] = []
    /// How each of them moves, in the same order.
    private(set) var motions: [BaubleMotion] = []
    /// How they shall move. After a change of the physics, `motions` flows into it.
    private var wantedMotions: [BaubleMotion] = []
    private var figures: [Bool] = []
    private var seeds: [UInt64] = []
    private let wind: Wind

    /// How far from the trunk the tree, its ribbon and the star need the picture for themselves.
    private static func treeNeeds(at depth: Float) -> Float {
        if depth < 235 { return 0 }
        if depth < 350 { return 78 }                       // the star and its glow
        return max(1.36 * treeRadius(depth) + 34, 78)
    }

    /// `halfWidth` and `top` are the edges of the picture on the design canvas. The threads begin at the edge,
    /// but no ornament hangs in the first `covered` pixels: there is the camera of a phone or the bar of a window.
    init(seed: UInt64, designs: [BaubleDesign.Picture], halfWidth: Float, top: Float, covered: Float,
         physics: BaublePhysics = BaublePhysics()) {
        var dice = SeededGenerator(seed: seed ^ 0xBA_0B1E)
        // Large ones first, they are the hardest to place. A wide window has room for more.
        let more = min(max(halfWidth / 360, 1), 2.2)
        // Figures and fine drawings go to ornaments that are large enough for them.
        let sizes: [(count: Int, radius: ClosedRange<Float>, kinds: [BaubleDesign.Picture.Kind])] = [
            (Int(3 * more), 47...56, [.angel, .drawing, .pattern, .companion]),
            (Int(4 * more), 32...40, [.angel, .companion, .drawing, .pattern]),
            (Int(6 * more), 17...25, [.pattern])
        ]
        // All designs of a kind take turns, so nothing comes twice before everything was there once.
        var decks: [BaubleDesign.Picture.Kind: [Int]] = [:]
        func draw(_ kind: BaubleDesign.Picture.Kind) -> Int {
            if decks[kind, default: []].isEmpty {
                decks[kind] = designs.indices.filter { designs[$0].kind == kind }.shuffled(using: &dice)
            }
            return decks[kind]!.removeLast()
        }

        wind = Wind(seed: seed)
        let moments = Self.moments
        var paths: [Path] = []

        for (count, range, kinds) in sizes {
            for index in 0..<count {
                let kind = kinds[index % kinds.count], design = draw(kind), shape = designs[design].shape
                let isFigure = kind == .angel || kind == .companion
                // A long ornament gets thinner, or it would look much larger than the others.
                let radius = dice.value(range) * (isFigure ? 1.12 : min(1.6 / baubleHeight(shape), 1))
                let finish: BaubleFinish = designs[design] == .reflector ? .reflector
                    : isFigure ? (dice.chance(0.6) ? .shiny : .satin)
                    : (dice.chance(0.58) ? .shiny : (dice.chance(0.55) ? .satin : .clear))
                let tall = radius * baubleHeight(shape), upper = tall + 0.27 * radius
                for _ in 0..<1_500 {
                    let x = dice.value(-1...1) * (halfWidth - radius - 10)
                    // From a short thread to a long one.
                    let depth = top + covered + upper + 14 + dice.value(0...1) * 560
                    guard depth + tall < 700, isFree(x: x, depth: depth, radius: radius, upper: upper, tall: tall) else { continue }
                    let bauble = Bauble(hook: SIMD2(x, top - 6), drop: depth - upper - top + 6, radius: radius,
                                        // A figure looks at us when its thread is not twisted.
                                        phase: isFigure ? dice.value(-0.35...0.35) : dice.angle(),
                                        lean: .zero, tilt: .zero, twist: 0, shape: Int32(shape.rawValue),
                                        design: Int32(design), finish: Int32(finish.rawValue), capStart: 0, glass: .zero, deep: .zero, light: .zero)
                    let motionSeed = dice.next()
                    let motion = BaubleMotion(bauble, isFigure: isFigure, wind: wind, physics: physics, seed: motionSeed)
                    let path = Path(bauble, motion, moments)
                    guard !path.coversTree, paths.allSatisfy({ !$0.touches(path) }) else { continue }
                    baubles.append(bauble)
                    motions.append(motion)
                    paths.append(path)
                    figures.append(isFigure)
                    seeds.append(motionSeed)
                    break
                }
            }
        }
        // The small ones are far away, so they are drawn first.
        let order = baubles.indices.sorted { baubles[$0].radius < baubles[$1].radius }
        (baubles, motions) = (order.map { baubles[$0] }, order.map { motions[$0] })
        wantedMotions = motions
        (figures, seeds) = (order.map { figures[$0] }, order.map { seeds[$0] })
    }

    /// The same ornaments in the same places, but they move in another way.
    mutating func tune(_ physics: BaublePhysics) {
        wantedMotions = baubles.indices.map {
            BaubleMotion(baubles[$0], isFigure: figures[$0], wind: wind, physics: physics, seed: seeds[$0])
        }
    }

    mutating func approach(by part: Float) {
        for index in motions.indices { motions[index].approach(wantedMotions[index], by: part) }
    }

    /// Will they bump into each other, or swing over the tree?
    var isCrowded: Bool {
        let moments = Self.moments, paths = zip(baubles, wantedMotions).map { Path($0, $1, moments) }
        return paths.indices.contains { index in
            paths[index].coversTree || paths[..<index].contains { $0.touches(paths[index]) }
        }
    }

    /// We look at the loop 120 times.
    private static var moments: [[SIMD2<Float>]] { (0..<120).map { BaubleMotion.waves(at: Float($0) / 120) } }

    private func isFree(x: Float, depth: Float, radius: Float, upper: Float, tall: Float) -> Bool {
        for step in stride(from: depth - upper, through: depth + tall + 12, by: 8)
        where abs(x) - radius < Self.treeNeeds(at: step) { return false }

        return baubles.allSatisfy { other in
            let otherTall = other.radius * baubleHeight(BaubleShape(rawValue: Int(other.shape)) ?? .ball)
            let otherDepth = other.hook.y + other.drop + otherTall + 0.27 * other.radius
            let apart = SIMD2(x - other.hook.x, depth - otherDepth)
            // A quick first test, for ornaments that hang still. They need some air to swing.
            let air = 5 + 0.035 * max(depth, otherDepth)
            if simd_length(apart) < max(radius, tall) + max(other.radius, otherTall) + air { return false }
            // The lower one hangs on a thread that must not run over the higher one.
            return abs(apart.x) > (depth > otherDepth ? other.radius : radius) + 0.6 * air
        }
    }

    /// Where an ornament is during the whole loop. With it we find a place where nobody bumps into a neighbour.
    private struct Path {
        let hook: SIMD2<Float>, drop: Float, size: SIMD2<Float>
        var leans: [Float] = [], middles: [SIMD2<Float>] = []

        init(_ bauble: Bauble, _ motion: BaubleMotion, _ moments: [[SIMD2<Float>]]) {
            let tall = baubleHeight(BaubleShape(rawValue: Int(bauble.shape)) ?? .ball), ring = bauble.radius * (tall + 0.27)
            (hook, drop, size) = (bauble.hook, bauble.drop, bauble.radius * SIMD2(1, tall))
            for waves in moments {
                let state = motion.state(waves)
                leans.append(state.lean.x)
                middles.append(hook + SIMD2(state.lean.x * drop + state.tilt.x * ring, drop + ring))
            }
        }

        func touches(_ other: Path) -> Bool {
            let room = size + other.size + 4
            return middles.indices.contains { index in
                simd_length((middles[index] - other.middles[index]) / room) < 1
                    || threadTouches(other, index) || other.threadTouches(self, index)
            }
        }

        /// The still ornament keeps a distance to the tree. It may use most of that for its swing.
        var coversTree: Bool {
            middles.contains { middle in
                [middle.y - size.y, middle.y, middle.y + size.y].contains {
                    abs(middle.x) - size.x < BaubleGarland.treeNeeds(at: $0) - 26
                }
            }
        }

        /// Only the thread of the lower one can touch the higher one.
        private func threadTouches(_ other: Path, _ index: Int) -> Bool {
            let middle = other.middles[index], down = middle.y - hook.y
            return down < drop && abs(hook.x + leans[index] * down - middle.x) < other.size.x + 3
        }
    }
}
