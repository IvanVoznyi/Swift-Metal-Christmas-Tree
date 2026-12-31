import Foundation
import simd

/// What an ornament looks like: a shape, and a picture that is drawn on it with grains of glitter.
///
/// A place on the surface is an angle around the axis and a height, -1 at the bottom and 1 at the top.
struct BaubleDesign {
    enum Picture: CaseIterable {
        // drawings
        case snowflake, reindeer, star, firTree, bell, village, angel, candle, dove, holly, poinsettia, heart, moon, gift, candyCane, knitting
        // patterns
        case swirl, harlequin, glitter, dots, zigzag, garlands, reflector
        // ornaments with a shape of their own
        case pineCone, finial, feather, onion, icicle, goldenBell, acorn, mushroom, lentil, double

        // figures
        case prayingAngel, trumpetAngel, starAngel, cherub
        case flyingDove, snowman, nutcracker, santa

        enum Kind { case drawing, pattern, angel, companion }

        var kind: Kind {
            switch self {
                case .snowflake, .reindeer, .star, .firTree, .bell, .village, .angel, .candle, .dove, .holly, .poinsettia,
                     .heart, .moon, .gift, .candyCane, .knitting: .drawing
                case .prayingAngel, .trumpetAngel, .starAngel, .cherub: .angel
                case .flyingDove, .snowman, .nutcracker, .santa: .companion
                default: .pattern
            }
        }

        var isFigure: Bool { kind == .angel || kind == .companion }

        var shape: BaubleShape {
            switch self {
                case .pineCone: .cone
                case .finial: .finial
                case .feather: .drop
                case .onion: .onion
                case .icicle: .icicle
                case .goldenBell: .bell
                case .acorn: .acorn
                case .mushroom: .mushroom
                case .lentil: .lentil
                case .double: .double
                case .prayingAngel: .prayingAngel
                case .trumpetAngel: .trumpetAngel
                case .starAngel: .starAngel
                case .cherub: .cherub
                case .flyingDove: .flyingDove
                case .snowman: .snowman
                case .nutcracker: .nutcracker
                case .santa: .santa
                default: .ball
            }
        }
    }

    let shape: BaubleShape
    private(set) var grains: [Grain] = []
    private var dice: SeededGenerator

    /// A line of the drawing. The drawing itself lives in a square from -1 to 1.
    private struct Stroke {
        let start, end: SIMD2<Float>
        var width: Float = 0.035
    }

    init(_ picture: Picture, dice: SeededGenerator) {
        self.dice = dice
        shape = picture.shape
        switch picture {
            case .swirl: addSwirl()
            case .snowflake: addPictures(Self.snowflake, copies: 4, size: 0.62); addBands([0.80, -0.80])
            case .reindeer: addPictures(Self.reindeer, copies: 3, size: 0.66); addBands([0.80, -0.74, -0.82])
            case .star: addPictures(Self.star, copies: 4, size: 0.58); addBands([0.74, 0.82, -0.74, -0.82])
            case .harlequin: addHarlequin()
            case .firTree: addPictures(Self.firTree, copies: 4, size: 0.62); addBands([0.80, -0.70, -0.78])
            case .pineCone: addScales()
            case .village: addPictures(Self.village, copies: 2, size: 0.60); addBands([0.84, -0.62, -0.80])
            case .angel: addPictures(Self.angel, copies: 3, size: 0.72); addBands([0.84, -0.84])
            case .candle: addPictures(Self.candle, copies: 4, size: 0.66); addBands([0.82, -0.78])
            case .dove: addPictures(Self.dove, copies: 3, size: 0.72); addBands([0.80, -0.80])
            case .holly: addPictures(Self.holly, copies: 3, size: 0.72); addBands([0.80, -0.80])
            case .poinsettia: addPictures(Self.poinsettia, copies: 3, size: 0.80)
            case .heart: addPictures(Self.heart, copies: 4, size: 0.58); addBands([0.74, 0.82, -0.74, -0.82])
            case .moon: addPictures(Self.moon, copies: 3, size: 0.70); addBands([0.84, -0.84])
            case .gift: addPictures(Self.gift, copies: 4, size: 0.56); addBands([0.78, -0.72])
            case .candyCane: addPictures(Self.candyCane, copies: 4, size: 0.66); addBands([0.82, -0.82])
            case .knitting: addKnitting()
            case .dots: addDots(rows: 7, across: 12, size: 0.055)
            case .zigzag: for row in -2...2 { addWave(height: Float(row) * 0.30, tall: 0.11, count: 10, isSharp: true) }
            case .garlands: addGarlands()
            case .reflector: addReflectorRims()
            case .feather: addFeathers()
            case .onion: addRibs(16); addBands([0.10, 0.06, -0.06, -0.10])
            case .icicle: addTwist()
            case .goldenBell: addWave(height: -0.62, tall: 0.10, count: 9, isSharp: false); addBands([-0.94, -0.90, -0.42, -0.38, 0.34]); addPictures(Self.star, copies: 4, size: 0.20)
            case .acorn: addAcorn()
            case .mushroom: addMushroom()
            case .lentil: addRays(20)
            case .double: addWave(height: -0.35, tall: 0.13, count: 8, isSharp: true); addBands([-0.62, -0.10, 0.52, 0.62, 0.72]); addDots(rows: 3, across: 8, size: 0.035)
            case .bell: addPictures(Self.bell, copies: 4, size: 0.58); addBands([0.78, -0.78])
            case .finial: addRibs(12); addBands([0.34, 0.30, 0.02, -0.02, -0.30])
            case .glitter: addGlitter(3_600, strength: 0.25...1.7)
            default: addFigureGlitter(2_600)
        }
        if picture != .glitter, !picture.isFigure { addGlitter(650, strength: 0.10...0.55) }
        // A small ornament draws only the first part of its grains, so every part must show the whole picture.
        grains.shuffle(using: &self.dice)
        addCap()
    }

    // MARK: - Grains

    private mutating func add(angle: Float, height: Float, size: ClosedRange<Float> = 0.007...0.017,
                              strength: ClosedRange<Float> = 0.55...2.2) {
        guard abs(height) < 0.995 else { return }
        let radius = baubleRadius(shape, height), step: Float = 0.01
        let slope = (baubleRadius(shape, height + step) - baubleRadius(shape, height - step)) / (2 * step)
        let around = SIMD3(sin(angle), 0, cos(angle)), tall = baubleHeight(shape)
        // Every grain is a small mirror that looks a little in its own direction. So they flash one after another.
        let tremble = SIMD3(dice.value(-1...1), dice.value(-1...1), dice.value(-1...1)) * 0.38
        grains.append(Grain(place: around * radius + SIMD3(0, height * tall, 0),
                            normal: simd_normalize(around + SIMD3(0, -slope / tall, 0)),
                            mirror: simd_normalize(around + SIMD3(0, -slope / tall, 0) + tremble),
                            size: dice.rarelyHigh(size), strength: dice.rarelyHigh(strength), tint: dice.value(0...1)))
    }

    /// Glitter everywhere. The same number of grains on every piece of the surface.
    private mutating func addGlitter(_ count: Int, strength: ClosedRange<Float>) {
        for _ in 0..<count { add(angle: dice.value(0...(2 * .pi)), height: dice.value(-0.99...0.99), strength: strength) }
    }

    /// Glitter on a figure. We throw a grain anywhere near it, and let it fall to the surface.
    private mutating func addFigureGlitter(_ count: Int) {
        let tall = baubleHeight(shape)
        var tries = 0
        while grains.count < count, tries < 60_000 {
            tries += 1
            var place = SIMD3(dice.value(-1...1), dice.value(-1.05...1.05) * tall, dice.value(-1...1))
            guard figureAt(shape, place).distance < 0.10 else { continue }
            for _ in 0..<4 { place -= figureNormal(shape, place) * figureAt(shape, place).distance }
            let surface = figureAt(shape, place), normal = figureNormal(shape, place)
            guard abs(surface.distance) < 0.004 else { continue }
            // Gold carries the most glitter, the cloth only a few grains, faces none.
            let amount: Float, strength: ClosedRange<Float>
            switch Paint(rawValue: Int(surface.paint)) {
                case .gilt: (amount, strength) = (1, 0.35...1.9)
                case .snow: (amount, strength) = (0.24, 0.12...0.9)
                case .lacquer: (amount, strength) = (0.24, 0.15...1.3)
                default: continue
            }
            guard dice.chance(amount) else { continue }
            let tremble = SIMD3(dice.value(-1...1), dice.value(-1...1), dice.value(-1...1)) * 0.38
            grains.append(Grain(place: place, normal: normal, mirror: simd_normalize(normal + tremble), size: dice.rarelyHigh(0.006...0.013),
                                strength: dice.rarelyHigh(strength), tint: dice.value(0...1)))
        }
    }

    /// The same drawing several times around the ornament.
    private mutating func addPictures(_ strokes: [Stroke], copies: Int, size: Float) {
        for copy in 0..<copies {
            let middle = 2 * .pi * Float(copy) / Float(copies)
            for stroke in strokes {
                let length = simd_length(stroke.end - stroke.start)
                for _ in 0..<Int(length * size * (260 + 3_600 * stroke.width)) + 4 {
                    let blur = SIMD2(dice.value(-1...1), dice.value(-1...1)) * stroke.width
                    let place = (stroke.start + (stroke.end - stroke.start) * dice.value(0...1) + blur) * size
                    let height = place.y
                    // On a small circle near the poles the same length is a larger angle.
                    add(angle: middle + place.x / max(baubleRadius(shape, height), 0.35), height: height)
                }
            }
        }
    }

    private mutating func addBands(_ heights: [Float]) {
        for height in heights {
            for _ in 0..<Int(420 * baubleRadius(shape, height)) {
                add(angle: dice.value(0...(2 * .pi)), height: height + dice.value(-0.010...0.010))
            }
        }
    }

    // MARK: - Pictures that cover the whole ornament

    private mutating func addSwirl() {
        for _ in 0..<3_400 {
            let height = dice.value(-0.97...0.97), stripe = Float(Int.random(in: 0..<6, using: &dice))
            // More grains in the middle of a stripe than at its edges.
            let across = (dice.value(-1...1) + dice.value(-1...1)) * 0.17
            add(angle: 2 * .pi * stripe / 6 + 1.7 * asin(height) + across, height: height)
        }
    }

    private mutating func addHarlequin() {
        for _ in 0..<3_000 {
            let height = dice.value(-0.93...0.93), line = Float(Int.random(in: 0..<8, using: &dice))
            let lean: Float = dice.chance(0.5) ? 1 : -1
            add(angle: 2 * .pi * line / 8 + lean * asin(height) * 1.0 + dice.value(-0.025...0.025), height: height)
        }
        // A bright stone where two lines cross.
        for row in -3...3 {
            let latitude = Float(row) * .pi / 8
            for line in 0..<8 {
                let angle = 2 * .pi * (Float(line) + (row % 2 == 0 ? 0 : 0.5)) / 8
                for _ in 0..<7 {
                    add(angle: angle + dice.value(-0.03...0.03), height: sin(latitude) + dice.value(-0.02...0.02),
                        size: 0.012...0.022, strength: 1.2...2.6)
                }
            }
        }
    }

    /// The scales of a pine cone: rows of small arcs, each row turned by half a scale.
    private mutating func addScales() {
        let rows = 11, scales = 9
        for row in 0..<rows {
            let top = 0.92 - 1.80 * Float(row) / Float(rows)
            for scale in 0..<scales {
                let middle = 2 * .pi * (Float(scale) + (row % 2 == 0 ? 0 : 0.5)) / Float(scales)
                for _ in 0..<34 {
                    let across = dice.value(-1...1)
                    add(angle: middle + across * .pi / Float(scales),
                        height: top - 0.20 * (1 - across * across) + dice.value(-0.012...0.012))
                }
            }
        }
    }

    /// Ribs from pole to pole, and rings around the waist.
    private mutating func addRibs(_ count: Int) {
        for _ in 0..<2_300 {
            let rib = Float(Int.random(in: 0..<count, using: &dice))
            add(angle: 2 * .pi * rib / Float(count) + dice.value(-0.03...0.03), height: dice.value(-0.96...0.96))
        }
    }

    /// Long and short rays from the pole to the waist.
    private mutating func addRays(_ count: Int) {
        for _ in 0..<2_600 {
            let ray = Int.random(in: 0..<count, using: &dice), long: Float = ray % 2 == 0 ? 0.16 : 0.52
            let height = (long + (0.97 - long) * dice.value(0...1)) * (dice.chance(0.5) ? 1 : -1)
            add(angle: 2 * .pi * Float(ray) / Float(count) + dice.value(-0.03...0.03), height: height)
        }
        addDots(rows: 1, across: 20, size: 0.05)
        addBands([0.13, -0.13])
    }

    /// A line that runs up and down around the ornament.
    private mutating func addWave(height: Float, tall: Float, count: Int, isSharp: Bool) {
        for _ in 0..<Int(620 * baubleRadius(shape, height)) {
            let turn = dice.value(0...1), part = (turn * Float(count)).truncatingRemainder(dividingBy: 1)
            let wave = isSharp ? abs(4 * part - 2) - 1 : cos(2 * .pi * part)
            add(angle: 2 * .pi * turn, height: height + tall * wave + dice.value(-0.014...0.014))
        }
    }

    private mutating func addDot(angle: Float, height: Float, size: Float) {
        for _ in 0..<Int(7_000 * size * size) + 8 {
            let away = size * dice.value(0...1).squareRoot(), turn = dice.angle()
            add(angle: angle + away * cos(turn) / max(baubleRadius(shape, height), 0.2),
                height: height + away * sin(turn) / baubleHeight(shape), strength: 0.7...2.0)
        }
    }

    private mutating func addDots(rows: Int, across: Int, size: Float) {
        for row in 0..<rows {
            let latitude = (Float(row) - 0.5 * Float(rows - 1)) * .pi / Float(rows + 1), height = sin(latitude)
            let count = max(Int(Float(across) * cos(latitude)), 3)
            for dot in 0..<count {
                addDot(angle: 2 * .pi * (Float(dot) + (row % 2 == 0 ? 0 : 0.5)) / Float(count), height: height, size: size)
            }
        }
    }

    /// Strings of pearls that hang in bows from a ring, with a stone at every knot.
    private mutating func addGarlands() {
        for (top, deep, count) in [(Float(0.62), Float(0.34), 6), (0.12, 0.34, 8), (-0.36, 0.26, 7)] {
            for bow in 0..<count {
                let start = 2 * .pi * Float(bow) / Float(count)
                for pearl in 0..<12 {
                    let part = Float(pearl) / 12, hang = 4 * part * (1 - part)
                    addDot(angle: start + part * 2 * .pi / Float(count), height: top - deep * hang, size: pearl == 0 ? 0.042 : 0.018)
                }
            }
        }
        addBands([0.62, 0.12, -0.36, -0.80])
    }

    /// The eyes of peacock feathers, one row over the other.
    private mutating func addFeathers() {
        for row in 0..<6 {
            let height = 0.52 - 0.25 * Float(row), count = 7
            for eye in 0..<count {
                let middle = 2 * .pi * (Float(eye) + (row % 2 == 0 ? 0 : 0.5)) / Float(count)
                for ring in [Float(1), 0.62] {
                    for _ in 0..<Int(80 * ring) {
                        let turn = dice.angle()
                        add(angle: middle + ring * 0.40 * cos(turn), height: height + ring * 0.115 * sin(turn))
                    }
                }
                addDot(angle: middle, height: height - 0.02, size: 0.045)
            }
        }
    }

    /// Three strings that wind down to the tip.
    private mutating func addTwist() {
        for _ in 0..<2_600 {
            let height = dice.value(-0.97...0.97), string = Float(Int.random(in: 0..<3, using: &dice))
            add(angle: 2 * .pi * string / 3 + 9 * height + dice.value(-0.16...0.16), height: height)
        }
    }

    /// The cup of an acorn is rough, the nut below it is smooth with a few fine lines.
    private mutating func addAcorn() {
        for _ in 0..<2_600 {
            let height = dice.value(0.13...0.96), line = Float(Int.random(in: 0..<14, using: &dice))
            let lean: Float = dice.chance(0.5) ? 1 : -1
            add(angle: 2 * .pi * line / 14 + lean * 1.6 * height + dice.value(-0.03...0.03), height: height)
        }
        for _ in 0..<420 {
            let line = Float(Int.random(in: 0..<10, using: &dice))
            add(angle: 2 * .pi * line / 10, height: dice.value(-0.95...0.0), strength: 0.3...1.0)
        }
        addBands([0.10, 0.06])
    }

    private mutating func addMushroom() {
        for (height, count, size) in [(Float(0.12), 7, Float(0.13)), (0.48, 5, 0.12), (0.78, 3, 0.09)] {
            for dot in 0..<count {
                addDot(angle: 2 * .pi * (Float(dot) + dice.value(0...0.4)) / Float(count), height: height, size: size * dice.value(0.7...1.1))
            }
        }
        addBands([-0.04, -0.07, -0.90])
    }

    /// A band like on a warm pullover: rows of small signs that repeat all around.
    private mutating func addKnitting() {
        addPictures(Self.firTree, copies: 9, size: 0.24)
        for side in [Float(-1), 1] {
            addWave(height: side * 0.38, tall: 0.05, count: 18, isSharp: true)
            for sign in 0..<12 { addDot(angle: 2 * .pi * Float(sign) / 12, height: side * 0.54, size: 0.032) }
            addWave(height: side * 0.70, tall: 0.05, count: 12, isSharp: true)
        }
        addBands([0.29, -0.29, 0.47, -0.47, 0.61, -0.61, 0.80, -0.80])
    }

    /// A ring around each hollow mirror, and pearls between them.
    private mutating func addReflectorRims() {
        for index in 0..<REFLECTORS {
            let middle = 2 * .pi * Float(index) / Float(REFLECTORS)
            for size in [REFLECTOR_SIZE, REFLECTOR_SIZE * 1.09] {
                for _ in 0..<420 {
                    let turn = dice.angle(), size = size + dice.value(-0.012...0.012), front = (1 - size * size).squareRoot()
                    add(angle: middle + atan2(size * cos(turn), front), height: size * sin(turn))
                }
            }
            for row in -3...3 { addDot(angle: middle + .pi / Float(REFLECTORS), height: Float(row) * 0.24, size: 0.035) }
        }
        addBands([0.84, -0.84])
    }

    /// The metal cap and its ring. They do not belong to the picture, so they come last.
    private mutating func addCap() {
        let top = baubleHeight(shape)
        for _ in 0..<BAUBLE_CAP_GRAINS {
            let angle = dice.value(0...(2 * .pi))
            var place: SIMD3<Float>, normal: SIMD3<Float>
            if dice.chance(0.72) {
                normal = SIMD3(sin(angle), 0, cos(angle))
                place = normal * 0.15 + SIMD3(0, top - 0.03 + dice.value(0...0.15), 0)
            } else {
                normal = SIMD3(sin(angle), cos(angle), 0)
                place = normal * 0.075 + SIMD3(0, top + 0.18, 0)
            }
            let tremble = SIMD3(dice.value(-1...1), dice.value(-1...1), dice.value(-1...1)) * 0.3
            grains.append(Grain(place: place, normal: normal, mirror: simd_normalize(normal + tremble),
                                size: dice.value(0.009...0.015), strength: dice.value(0.5...1.4), tint: dice.value(0...0.6)))
        }
    }

    // MARK: - Drawings

    private static func path(_ points: [SIMD2<Float>], width: Float = 0.022) -> [Stroke] {
        zip(points, points.dropFirst()).map { Stroke(start: $0, end: $1, width: width) }
    }

    private static func direction(_ angle: Float) -> SIMD2<Float> { SIMD2(sin(angle), cos(angle)) }

    private static let snowflake: [Stroke] = (0..<6).flatMap { arm -> [Stroke] in
        let angle = Float(arm) * .pi / 3, out = direction(angle)
        var strokes = [Stroke(start: .zero, end: out, width: 0.022)]
        for (place, length) in [(Float(0.42), Float(0.26)), (0.68, 0.24)] {
            for side in [Float(-1), 1] {
                strokes.append(Stroke(start: out * place, end: out * place + direction(angle + side * .pi / 3.4) * length, width: 0.018))
            }
        }
        strokes.append(Stroke(start: out * 0.2, end: direction(angle + .pi / 3) * 0.2, width: 0.018))
        return strokes
    }

    /// A star with a smaller one inside of it.
    private static let star: [Stroke] = [Float(1), 0.55].flatMap { size in
        path((0...10).map { direction(Float($0) * .pi / 5) * ($0 % 2 == 0 ? size : size * 0.42) }, width: 0.026)
    }

    private static let firTree: [Stroke] = {
        var strokes: [Stroke] = path([[0, 0.92], [-0.30, 0.45], [-0.14, 0.45], [-0.46, 0.0], [-0.24, 0.0], [-0.64, -0.55], [0.64, -0.55],
              [0.24, 0.0], [0.46, 0.0], [0.14, 0.45], [0.30, 0.45], [0, 0.92]])
        strokes += path([[-0.09, -0.58], [-0.09, -0.80], [0.09, -0.80], [0.09, -0.58]])
        strokes += path([[-0.20, 0.28], [0.22, 0.14]]) + path([[-0.38, -0.12], [0.40, -0.32]])
        return strokes
    }()

    private static let bell: [Stroke] = {
        var strokes: [Stroke] = path([[0, 0.80], [-0.24, 0.70], [-0.36, 0.40], [-0.42, -0.05], [-0.68, -0.45], [0.68, -0.45],
              [0.42, -0.05], [0.36, 0.40], [0.24, 0.70], [0, 0.80]], width: 0.026)
        strokes += path([[-0.46, -0.16], [0.46, -0.16]]) + [Stroke(start: [-0.04, -0.62], end: [0.04, -0.62], width: 0.10)]
        return strokes
    }()

    private static let reindeer: [Stroke] = {
        var strokes: [Stroke] = [Stroke(start: [-0.40, -0.02], end: [0.22, 0.02], width: 0.13),
         Stroke(start: [0.24, 0.06], end: [0.44, 0.36], width: 0.075),
         Stroke(start: [0.46, 0.42], end: [0.72, 0.32], width: 0.050),
         Stroke(start: [-0.52, 0.10], end: [-0.62, 0.02], width: 0.030)]
        strokes += path([[0.42, 0.46], [0.28, 0.50]], width: 0.022)
        strokes += path([[0.46, 0.48], [0.36, 0.72], [0.48, 0.98]]) + path([[0.37, 0.70], [0.16, 0.86]]) + path([[0.42, 0.84], [0.28, 1.0]])
        strokes += path([[0.52, 0.48], [0.64, 0.72], [0.84, 0.90]]) + path([[0.62, 0.68], [0.84, 0.66]])
        strokes += path([[0.24, -0.10], [0.26, -0.46], [0.22, -0.88]], width: 0.032)
        strokes += path([[0.30, -0.08], [0.54, -0.28], [0.46, -0.56]], width: 0.032)
        strokes += path([[-0.46, -0.10], [-0.58, -0.44], [-0.50, -0.88]], width: 0.034)
        strokes += path([[-0.38, -0.12], [-0.32, -0.46], [-0.38, -0.88]], width: 0.034)
        return strokes
    }()

    private static func circle(_ middle: SIMD2<Float>, _ size: Float, width: Float = 0.022) -> [Stroke] {
        path((0...12).map { middle + direction(Float($0) * .pi / 6) * size }, width: width)
    }

    /// The same drawing at another place, smaller or larger, and turned.
    private static func placed(_ strokes: [Stroke], at place: SIMD2<Float>, size: Float = 1, turn: Float = 0) -> [Stroke] {
        func move(_ point: SIMD2<Float>) -> SIMD2<Float> {
            place + size * SIMD2(cos(turn) * point.x + sin(turn) * point.y, cos(turn) * point.y - sin(turn) * point.x)
        }
        return strokes.map { Stroke(start: move($0.start), end: move($0.end), width: $0.width * max(size, 0.5)) }
    }

    /// The strokes, and the same ones in a mirror.
    private static func bothSides(_ strokes: [Stroke]) -> [Stroke] {
        strokes + strokes.map { Stroke(start: $0.start * [-1, 1], end: $0.end * [-1, 1], width: $0.width) }
    }

    /// Snowy roofs, warm windows, a church, and stars above. It is a long strip: two of them go once around.
    private static let village: [Stroke] = {
        func house(_ x: Float, _ wide: Float, _ tall: Float) -> [Stroke] {
            let left = x - wide, right = x + wide, base: Float = -0.78, eaves = base + tall
            var strokes = path([[left, base], [left, eaves], [right, eaves], [right, base]], width: 0.018)
            strokes += path([[left - 0.06, eaves - 0.04], [x, eaves + 1.1 * wide], [right + 0.06, eaves - 0.04]], width: 0.045)
            for window in [x - 0.45 * wide, x + 0.45 * wide] {
                strokes.append(Stroke(start: [window, base + 0.45 * tall], end: [window, base + 0.62 * tall], width: 0.050))
            }
            return strokes
        }
        var picture = house(-2.15, 0.30, 0.42) + house(-0.72, 0.32, 0.50) + house(1.48, 0.34, 0.44)
        picture += house(0.1, 0.20, 0.72)                     // the church and its tower
        picture += path([[-0.02, 0.10], [0.1, 0.72], [0.22, 0.10]], width: 0.022)
        picture += path([[0.1, 0.72], [0.1, 0.92]], width: 0.014) + path([[0.04, 0.85], [0.16, 0.85]], width: 0.014)
        picture += [Float(-1.30), 0.72, 2.28].flatMap { placed(firTree, at: [$0, -0.42], size: 0.42) }
        picture += [SIMD2<Float>(-2.1, 0.62), [-1.2, 0.84], [-0.6, 0.55], [0.8, 0.70], [1.5, 0.52], [2.1, 0.86]].flatMap {
            placed(star.prefix(10).map { $0 }, at: $0, size: 0.13)
        }
        picture += path((0...20).map { [-2.6 + 0.26 * Float($0), -0.80 + 0.03 * sin(1.3 * Float($0))] }, width: 0.030)
        return picture
    }()

    private static let angel: [Stroke] = {
        var strokes: [Stroke] = circle([0, 0.56], 0.17) + circle([0, 0.86], 0.15, width: 0.012)
        strokes += path([[-0.10, 0.36], [-0.46, -0.82], [0.46, -0.82], [0.10, 0.36]], width: 0.024)
        strokes += path([[-0.38, -0.62], [-0.20, -0.70], [0, -0.62], [0.20, -0.70], [0.38, -0.62]], width: 0.018)
        strokes += bothSides(path([[0.12, 0.30], [0.50, 0.66], [0.86, 0.60], [0.80, 0.28], [0.60, 0.06], [0.20, 0.02]], width: 0.026))
        strokes += bothSides(path([[0.20, 0.22], [0.72, 0.42]], width: 0.016) + path([[0.22, 0.12], [0.66, 0.22]], width: 0.016))
        strokes += bothSides(path([[0.14, 0.20], [0, -0.06]], width: 0.022))
        return strokes
    }()

    private static let candle: [Stroke] = {
        var strokes: [Stroke] = path([[-0.15, -0.52], [-0.15, 0.30], [0.15, 0.36], [0.15, -0.52]], width: 0.024)
        strokes += path([[0, 0.34], [0, 0.46]], width: 0.012)
        strokes += path([[0, 0.44], [-0.12, 0.60], [0, 0.94], [0.12, 0.60], [0, 0.44]], width: 0.022) + [Stroke(start: [0, 0.56], end: [0, 0.72], width: 0.045)]
        strokes += path([[-0.10, 0.30], [-0.08, 0.10]], width: 0.022)
        strokes += bothSides(placed(leaf, at: [0.14, -0.62], size: 0.62, turn: 1.75))
        strokes += berries(at: [0, -0.62], size: 0.09)
        return strokes
    }()

    private static let dove: [Stroke] = {
        var strokes: [Stroke] = path([[0.92, 0.26], [0.74, 0.40], [0.56, 0.36], [0.44, 0.16], [0.10, 0.06], [-0.34, -0.14], [-0.88, -0.20], [-0.66, -0.36], [-0.84, -0.54],
              [-0.36, -0.42], [0.10, -0.40], [0.46, -0.20], [0.66, 0.12], [0.92, 0.26]], width: 0.026)
        strokes += path([[0.30, 0.10], [0.10, 0.60], [-0.36, 0.94], [-0.40, 0.56], [-0.34, 0.24], [-0.16, 0.00]], width: 0.026)
        strokes += path([[0.06, 0.12], [-0.20, 0.66]], width: 0.016) + path([[-0.06, 0.06], [-0.30, 0.42]], width: 0.016)
        strokes += [Stroke(start: [0.68, 0.28], end: [0.69, 0.28], width: 0.028)]
        strokes += path([[0.92, 0.24], [0.98, 0.02], [0.90, -0.16]], width: 0.014) + placed(leaf, at: [0.96, 0.04], size: 0.24, turn: 2.2)
        return strokes
    }()

    /// A leaf of holly with its thorns. It begins at zero and points up.
    private static let leaf: [Stroke] = {
        var strokes: [Stroke] = bothSides(path([[0, 0], [0.22, 0.10], [0.18, 0.26], [0.36, 0.40], [0.24, 0.54], [0.30, 0.74], [0.12, 0.80], [0, 1.02]], width: 0.024))
        strokes += path([[0, 0.04], [0, 0.88]], width: 0.014)
        return strokes
    }()

    private static func berries(at place: SIMD2<Float>, size: Float) -> [Stroke] {
        [SIMD2<Float>(0, 1), [-0.95, -0.55], [0.95, -0.55]].map {
            Stroke(start: place + size * $0, end: place + size * $0 + [0.01, 0], width: size * 0.80)
        }
    }

    private static let holly: [Stroke] = {
        var strokes: [Stroke] = placed(leaf, at: [-0.10, 0.06], size: 0.88, turn: -1.05) + placed(leaf, at: [0.10, 0.06], size: 0.88, turn: 1.05)
        strokes += placed(leaf, at: [0, -0.14], size: 0.74, turn: .pi) + berries(at: [0, 0.02], size: 0.13)
        return strokes
    }()

    private static let poinsettia: [Stroke] = (0..<12).flatMap { index -> [Stroke] in
        let isLarge = index % 2 == 0, size: Float = isLarge ? 1.0 : 0.66, wide: Float = isLarge ? 0.20 : 0.15
        let petal = path([[0, 0.14], [-wide, 0.50], [-0.6 * wide, 0.78], [0, 1.0], [0.6 * wide, 0.78], [wide, 0.50], [0, 0.14]], width: 0.020)
            + path([[0, 0.20], [0, 0.80]], width: 0.012)
        return placed(petal, at: .zero, size: size, turn: Float(index) * .pi / 6)
    } + berries(at: .zero, size: 0.07)

    private static let heart: [Stroke] = [Float(1), 0.62].flatMap { size -> [Stroke] in
        path((0...20).map { step in
            let turn = Float(step) * .pi / 10, wide = sin(turn)
            let tall = 13 * cos(turn) - 5 * cos(2 * turn) - 2 * cos(3 * turn) - cos(4 * turn)
            return SIMD2(wide * wide * wide, tall / 16 + 0.10) * size * 0.92
        }, width: size == 1 ? 0.032 : 0.018)
    } + placed(snowflake, at: [0, 0.10], size: 0.26)

    private static let moon: [Stroke] = {
        var strokes: [Stroke] = path((0...14).map { direction(0.65 + Float($0) * 0.36) * 0.80 }, width: 0.030)
        strokes += path((0...14).map { step in direction(0.95 + Float(step) * 0.317) * 0.62 + SIMD2<Float>(0.20, 0.08) }, width: 0.026)
        strokes += placed(star, at: [0.36, 0.20], size: 0.30) + placed(star.prefix(10).map { $0 }, at: [0.72, -0.40], size: 0.14)
        strokes += placed(star.prefix(10).map { $0 }, at: [0.78, 0.66], size: 0.12)
        return strokes
    }()

    private static let gift: [Stroke] = {
        var strokes: [Stroke] = path([[-0.70, -0.80], [-0.70, 0.20], [0.70, 0.20], [0.70, -0.80], [-0.70, -0.80]], width: 0.026)
        strokes += path([[-0.80, 0.20], [-0.80, 0.44], [0.80, 0.44], [0.80, 0.20], [-0.80, 0.20]], width: 0.026)
        strokes += [Stroke(start: [0, -0.78], end: [0, 0.42], width: 0.075)]
        strokes += bothSides(path([[0, 0.46], [0.24, 0.86], [0.56, 0.84], [0.50, 0.58], [0, 0.46]], width: 0.030))
        return strokes
    }()

    private static let candyCane: [Stroke] = {
        let middle: [SIMD2<Float>] = [[-0.30, -0.92], [-0.30, 0.42]] + (1...8).map { step in
            let turn = Float.pi * Float(step) / 8
            return [0.04 - 0.34 * cos(turn), 0.42 + 0.40 * sin(turn)]
        } + [[0.38, 0.22]]
        let edges = path(middle.map { $0 + [-0.09, 0] }, width: 0.014) + path(middle.map { $0 + [0.09, 0] }, width: 0.014)
        let stripes = (0..<6).map { Stroke(start: [-0.38, -0.84 + 0.22 * Float($0)], end: [-0.22, -0.72 + 0.22 * Float($0)], width: 0.032) }
            + [Stroke(start: [-0.24, 0.60], end: [-0.10, 0.54], width: 0.032), Stroke(start: [0.04, 0.74], end: [0.06, 0.90], width: 0.032),
               Stroke(start: [0.26, 0.56], end: [0.42, 0.66], width: 0.032), Stroke(start: [0.30, 0.28], end: [0.46, 0.38], width: 0.032)]
        return edges + stripes
    }()
}
