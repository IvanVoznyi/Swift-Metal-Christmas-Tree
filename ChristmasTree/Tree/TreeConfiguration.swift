/// Everything that can be changed from outside.
struct TreeConfiguration: Equatable {
    /// On: a golden star with facets that turns with the tree. Off: a flat star of light that always looks at us.
    var showsSolidStar = true
    /// Golden lamps or many colors in a dark room, or the even light.
    var light = TreeLight.gold
    /// How many ribbons run around and across the tree. 1 is a single cord, `MOST_RIBBONS` is the most.
    var ribbonCount = 12
    /// The paths of the ribbon that run diagonally over the branches.
    var showsCrossingPaths = true
    /// The ornaments at the upper edge.
    var showsBaubles = true
    var baubleColor = BaubleColor.mixed
    var baublePhysics = BaublePhysics()
    /// The soft lights far behind the tree and close to us.
    var showsBackgroundLights = true
    /// The fine dust that flies with the wind.
    var showsDust = true
    /// Snowflakes that fall slowly around the tree.
    var showsSnow = true
    /// Another seed is another tree: other lamps, other colors, other ribbons.
    var seed = UInt64.random(in: .min ... .max)
    var speed: Float = 1
    /// The paths between the rounds of the ribbon are new in every loop. They repeat after this many loops.
    /// Take 1 to record a film that ends exactly where it began.
    var loopsUntilRepeat = 1_000
    var brightness: Float = 1
    var bloom: Float = 1
    /// Uses the extra brightness of an HDR screen, if there is one.
    var usesHDR = true
    var isPaused = false
}
