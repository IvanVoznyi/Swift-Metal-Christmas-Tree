/// How the ornaments move. 1 is the normal value of everything.
struct BaublePhysics: Equatable {
    /// How hard the gusts push. Without wind the threads hang still.
    var wind: Float = 1
    /// How much the body rocks in its ring.
    var wobble: Float = 1
    /// How far the threads twist.
    var turning: Float = 1
    /// Little gravity makes the swing slow and floating, much gravity makes it quick.
    var gravity: Float = 1
    /// Thick air stops a swing soon. In thin air it goes on for a long time.
    var drag: Float = 1
}

extension BaublePhysics {
    /// Ready-made settings. They are also good starting points for own ones.
    enum Preset: String, CaseIterable, Identifiable {
        case calm, normal, windy, storm, floating, spinning

        var id: Self { self }

        var physics: BaublePhysics {
            switch self {
            case .calm: BaublePhysics(wind: 0.4, wobble: 0.4, turning: 0.5, drag: 1.5)
            case .normal: BaublePhysics()
            case .windy: BaublePhysics(wind: 1.7, wobble: 1.3, turning: 1.4)
            case .storm: BaublePhysics(wind: 2.5, wobble: 1.8, turning: 2, drag: 0.8)
            case .floating: BaublePhysics(wind: 1.2, wobble: 1.2, turning: 0.8, gravity: 0.3)
            case .spinning: BaublePhysics(wind: 0.5, wobble: 0.5, turning: 3)
            }
        }
    }
}
