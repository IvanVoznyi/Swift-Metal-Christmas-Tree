/// The light of the whole picture.
enum TreeLight: String, CaseIterable, Identifiable {
    /// Only the tree lights the dark room. Most of its lamps are small golden bulbs.
    case gold
    /// The same dark room, but the lamps have many colors, and each one throws its own on the branches.
    case colors
    /// Lamps in many colors, and an even light that does not come from them.
    case classic

    var id: Self { self }
    /// The lamps shine on the branches, the floor and the ornaments.
    var isRealistic: Bool { self != .classic }
}
