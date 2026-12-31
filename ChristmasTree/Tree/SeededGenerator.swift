import simd

/// SplitMix64: a tiny random generator that repeats its numbers for the same seed.
/// The system generator cannot do that, so a nice picture would be lost after a restart.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var bits = state
        bits = (bits ^ (bits >> 30)) &* 0xBF58_476D_1CE4_E5B9
        bits = (bits ^ (bits >> 27)) &* 0x94D0_49BB_1331_11EB
        return bits ^ (bits >> 31)
    }

    mutating func value(_ range: ClosedRange<Float>) -> Float { .random(in: range, using: &self) }

    /// Most results are close to the lower end, a few are close to the upper end. Like stars.
    mutating func rarelyHigh(_ range: ClosedRange<Float>) -> Float {
        range.lowerBound * pow(range.upperBound / range.lowerBound, value(0...1))
    }

    mutating func angle() -> Float { value(0...(2 * .pi)) }

    mutating func chance(_ probability: Float) -> Bool { value(0...1) < probability }
}
