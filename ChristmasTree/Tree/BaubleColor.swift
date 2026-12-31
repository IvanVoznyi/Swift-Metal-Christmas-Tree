import simd

/// The color of the ornaments: all kinds together, or one for all of them.
enum BaubleColor: String, CaseIterable, Identifiable {
    case mixed, gold, ruby, copper, rose, emerald, turquoise, sapphire, violet, silver

    var id: Self { self }

    /// What an ornament is painted with. Linear RGB.
    struct Lacquer {
        var glass: SIMD3<Float>
        /// The glitter goes from the deep color to the light one.
        var deep, light: SIMD3<Float>

        /// Moves a part of the way to another lacquer.
        mutating func approach(_ other: Lacquer, by part: Float) {
            glass += (other.glass - glass) * part
            deep += (other.deep - deep) * part
            light += (other.light - light) * part
        }
    }

    /// `mixed` is not a lacquer. It is all of them in turn.
    var lacquer: Lacquer {
        let gold = (SIMD3<Float>(1.0, 0.37, 0.035), SIMD3<Float>(1.0, 0.66, 0.24))
        let silver = (SIMD3<Float>(0.62, 0.74, 1.0), SIMD3<Float>(1.0, 0.95, 0.88))
        let (glass, glitter): (SIMD3<Float>, (SIMD3<Float>, SIMD3<Float>)) = switch self {
            case .mixed, .gold: (SIMD3(1.0, 0.37, 0.037), gold)
            case .ruby: (SIMD3(0.85, 0.010, 0.020), gold)
            case .copper: (SIMD3(0.95, 0.150, 0.020), gold)
            case .rose: (SIMD3(0.95, 0.210, 0.190), (SIMD3(1.0, 0.44, 0.26), SIMD3(1.0, 0.80, 0.66)))
            case .emerald: (SIMD3(0.008, 0.420, 0.110), gold)
            case .turquoise: (SIMD3(0.008, 0.430, 0.520), silver)
            case .sapphire: (SIMD3(0.012, 0.075, 0.900), silver)
            case .violet: (SIMD3(0.330, 0.030, 0.780), silver)
            case .silver: (SIMD3(0.560, 0.640, 0.740), silver)
        }
        return Lacquer(glass: glass, deep: glitter.0, light: glitter.1)
    }

    /// Paints `count` ornaments. No two of them get exactly the same tone, as if they were made by hand.
    func lacquers(_ count: Int, seed: UInt64) -> [Lacquer] {
        var dice = SeededGenerator(seed: seed ^ 0xC0_1042)
        var pots: [BaubleColor] = []
        return (0..<count).map { _ in
            if pots.isEmpty { pots = Self.allCases.filter { $0 != .mixed }.shuffled(using: &dice) }
            let next = pots.removeLast()
            var lacquer = (self == .mixed ? next : self).lacquer
            let tone = SIMD3(dice.value(-0.16...0.16), dice.value(-0.16...0.16), dice.value(-0.16...0.16))
            lacquer.glass *= (SIMD3(repeating: 1) + tone) * dice.rarelyHigh(0.78...1.22)
            return lacquer
        }
    }
}
