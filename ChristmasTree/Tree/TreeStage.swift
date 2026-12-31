import simd

/// Where the tree stands and how time runs.
///
/// World space: the trunk is the y axis, 0 is the middle of the design canvas.
/// x goes right, y goes up, z comes to the camera. One unit is one design pixel.
enum TreeStage {
    /// The canvas that we design on. All sizes in the project are in its pixels.
    static let designSize = SIMD2<Float>(720, 1280)
    /// The part of the canvas, from top to bottom, that must stay visible in a wide window.
    static let neededHeight: Float = 1040
    /// How far the picture moves up in such a window.
    static let largestShift: Float = 100
    /// Far away with a long lens: only a little perspective.
    static let cameraDistance: Float = 4500

    /// Seconds until everything is exactly where it was at the start.
    static let loopDuration: Double = 20
    /// Full turns of the tree in one loop. It must be a whole number, or the loop would jump.
    static let turnsPerLoop: Double = 1

    /// The size of a design pixel, and how far the picture moves up. The tree and the text use the same answer.
    static func framing(_ size: SIMD2<Float>) -> (unit: Float, shift: Float) {
        // The whole tree must fit, on an upright phone and in a wide window.
        let unit = min(size.x / designSize.x, size.y / neededHeight)
        // There is empty night above the star. A wide window has no room for it, so the tree moves up.
        let missing = (designSize.y - size.y / unit) / (designSize.y - neededHeight)
        return (unit, largestShift * min(max(missing, 0), 1))
    }
}
