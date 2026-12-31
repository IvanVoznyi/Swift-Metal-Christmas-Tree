import Foundation
import simd

/// The air of the room for one loop: gusts and small whirls. It is a sum of waves, and each of them fits
/// a whole number of times into the loop.
struct Wind {
    static let waveCount = 72

    /// A push in units of gravity, one number per wave. `along` goes to the right, `across` comes towards us.
    private(set) var along: [Wave] = [], across: [Wave] = []

    init(seed: UInt64) {
        var dice = SeededGenerator(seed: seed ^ 0x3117D)
        for number in 0..<Self.waveCount {
            // Fast whirls are weaker than slow ones, as in real air.
            let whirl = number == 0 ? 0 : 0.0085 * pow(Float(number), -0.55)
            along.append(Wave(size: whirl * dice.value(0.5...1.5), angle: dice.angle()))
            across.append(Wave(size: 0.75 * whirl * dice.value(0.5...1.5), angle: dice.angle()))
        }
        // A light steady wind, and the same three gusts that carry the dust.
        along[0] = Wave(0.012, 0)
        along[3] += Wave(0.016, 0)
        along[6] += Wave(0.005, 0)
    }
}

/// The size and the start of a wave in one complex number. The sum of all is the real part of `wave * e^(i * number * time)`.
struct Wave {
    var real, imaginary: Float

    init(_ real: Float, _ imaginary: Float) { (self.real, self.imaginary) = (real, imaginary) }
    init(size: Float, angle: Float) { self.init(size * cos(angle), size * sin(angle)) }

    static func + (a: Wave, b: Wave) -> Wave { Wave(a.real + b.real, a.imaginary + b.imaginary) }
    static func - (a: Wave, b: Wave) -> Wave { Wave(a.real - b.real, a.imaginary - b.imaginary) }
    static func * (a: Wave, b: Wave) -> Wave {
        Wave(a.real * b.real - a.imaginary * b.imaginary, a.real * b.imaginary + a.imaginary * b.real)
    }
    static func / (a: Wave, b: Wave) -> Wave {
        let size = b.real * b.real + b.imaginary * b.imaginary
        return a * Wave(b.real / size, -b.imaginary / size)
    }
    static func += (a: inout Wave, b: Wave) { a = a + b }
}

/// How one ornament moves: it swings on its thread, it wobbles in its ring, and the thread twists and untwists.
///
/// We do not simulate step by step. The equations of a pendulum with small swings are linear, so each wave of the wind
/// makes a wave with the same length in the ornament, only larger or smaller, and later. We solve that once per wave.
/// All waves fit into the loop, so the motion does too, without any trick.
struct BaubleMotion {
    /// Radians.
    struct State {
        var lean: SIMD2<Float>                             // of the thread: to the right, and towards us
        var tilt: SIMD2<Float>                             // of the body
        var twist: Float
    }

    /// Pixels per second². Slower than on a real tree: these ornaments shall look large and heavy.
    static let gravity: Float = 4_200

    /// Two numbers per wave. The five lanes are lean x, lean z, tilt x, tilt z and twist.
    private var cosines: [SIMD8<Float>] = [], sines: [SIMD8<Float>] = []
    private let rest: Float

    /// The same seed gives the same personal whirls, also with other physics.
    init(_ bauble: Bauble, isFigure: Bool, wind: Wind, physics: BaublePhysics, seed: UInt64) {
        var dice = SeededGenerator(seed: seed)
        rest = bauble.phase
        let gravity = Self.gravity * physics.gravity
        // From the ring to the middle of the body, and how hard it is to turn. A hollow ball: 2/3 of r².
        let tall = baubleHeight(BaubleShape(rawValue: Int(bauble.shape)) ?? .ball)
        let ring = bauble.radius * (tall + 0.27), inertia = bauble.radius * bauble.radius * (0.38 + 0.28 * tall * tall)
        let thread = max(bauble.drop, 8)

        let speed = 2 * Float.pi / Float(TreeStage.loopDuration)
        let threadDrag = 2 * 0.050 * physics.drag * (gravity * thread).squareRoot(), bodyDrag = 2 * 0.075 * physics.drag * (gravity * ring).squareRoot()
        let threadTwist = 2 * .pi / dice.value(9...15)        // how fast the thread turns back, long ones are weak

        var twists: [Wave] = []
        for number in 0..<Wind.waveCount {
            let pace = speed * Float(number), square = pace * pace
            // The wind comes from the left. The further right an ornament hangs, the later it gets the same gust.
            // Slow gusts reach everybody, small whirls are different everywhere.
            let delay = -0.0016 * pace * bauble.hook.x + min(Float(number) / 18, 1) * dice.value(-.pi ... .pi)
            let late = Wave(size: gravity * physics.wind, angle: delay)

            // Two pendulums, one hangs on the other:
            //   thread * lean'' + ring * tilt''                       + drag * lean' + gravity * lean = wind
            //   thread * lean'' + (ring + inertia / ring) * tilt''    + drag * tilt' + gravity * tilt = wind + rock
            let a = Wave(gravity - square * thread, pace * threadDrag), b = Wave(-square * ring, 0)
            let c = Wave(-square * thread, 0), d = Wave(gravity - square * (ring + inertia / ring), pace * bodyDrag)
            let whole = a * d - b * c
            // A whirl hits the body above or below its middle, so it also rocks the body in its ring.
            func rock() -> Wave {
                guard number > 0 else { return Wave(0, 0) }
                let size = 0.0045 * gravity * physics.wobble * pow(Float(number), -0.15)
                return Wave(size: size * dice.value(0.3...1), angle: dice.angle())
            }
            func solve(_ push: Wave) -> (lean: Wave, tilt: Wave) {
                let onBody = push + rock()
                return ((d * push - b * onBody) / whole, (a * onBody - c * push) / whole)
            }
            let (leanX, tiltX) = solve(wind.along[number] * late), (leanZ, tiltZ) = solve(wind.across[number] * late)

            // The wind also catches one side more than the other. That twists the thread, and the thread twists back.
            let uneven = number == 0 ? Wave(0, 0) : Wave(size: pow(Float(number), -0.4) * dice.value(0.4...1), angle: dice.angle())
            let twist = uneven / Wave(threadTwist * threadTwist - square, 2 * 0.13 * physics.drag * threadTwist * pace)
            twists.append(twist)

            cosines.append(SIMD8(leanX.real, leanZ.real, tiltX.real, tiltZ.real, twist.real, 0, 0, 0))
            sines.append(-SIMD8(leanX.imaginary, leanZ.imaginary, tiltX.imaginary, tiltZ.imaginary, twist.imaginary, 0, 0, 0))
        }

        // Balls turn far, about half a turn to each side. Figures are broad, and the air holds their wings, so they turn less.
        let power = twists.reduce(0) { $0 + 0.5 * ($1.real * $1.real + $1.imaginary * $1.imaginary) }.squareRoot()
        let wanted: Float = isFigure ? dice.value(0.45...0.75) : dice.value(0.9...1.8)
        for number in cosines.indices {
            cosines[number][4] *= physics.turning * wanted / power
            sines[number][4] *= physics.turning * wanted / power
        }
    }

    /// The waves of this moment. They are the same for all ornaments, so we compute them only once per picture.
    static func waves(at moment: Float) -> [SIMD2<Float>] {
        (0..<Wind.waveCount).map { number in
            let angle = 2 * .pi * (Float(number) * moment).truncatingRemainder(dividingBy: 1)
            return SIMD2(cos(angle), sin(angle))
        }
    }

    /// Flows a part of the way into another motion. We mix the finished motions and not the physics:
    /// with a gravity between two values, the ornaments would whip around for a moment.
    mutating func approach(_ other: BaubleMotion, by part: Float) {
        for number in cosines.indices {
            cosines[number] += (other.cosines[number] - cosines[number]) * part
            sines[number] += (other.sines[number] - sines[number]) * part
        }
    }

    func state(_ waves: [SIMD2<Float>]) -> State {
        var sum = SIMD8<Float>.zero
        for number in waves.indices { sum += cosines[number] * waves[number].x + sines[number] * waves[number].y }
        return State(lean: Self.limited(SIMD2(sum[0], sum[1])), tilt: Self.limited(SIMD2(sum[2], sum[3])), twist: rest + sum[4])
    }

    /// Our equations are good for small swings only. In a storm they would go through the ceiling,
    /// so a large swing is made softly smaller. It never reaches `largestSwing`.
    static func limited(_ swing: SIMD2<Float>) -> SIMD2<Float> {
        swing / (1 + simd_length_squared(swing) / (largestSwing * largestSwing)).squareRoot()
    }
    static let largestSwing: Float = 0.6
}
