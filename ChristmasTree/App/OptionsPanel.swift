import SwiftUI

/// A small panel with everything that can be changed. The round button opens and closes it.
struct OptionsPanel: View {
    @Binding var configuration: TreeConfiguration
    @Binding var showsText: Bool
    @State private var isOpen = false
    @State private var showsMovement = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if isOpen {
                options.transition(.scale(scale: 0.85, anchor: .bottomTrailing).combined(with: .opacity))
            }
            Button {
                withAnimation(.easeOut(duration: 0.22)) { isOpen.toggle() }
            } label: {
                Image(systemName: isOpen ? "xmark" : "slider.horizontal.3")
                    .font(.system(size: 17, weight: .medium))
                    .frame(width: 44, height: 44)
                    .background(.white.opacity(0.22), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .opacity(isOpen ? 1 : 0.6)
            .accessibilityLabel(isOpen ? "Close options" : "Open options")
        }
        .foregroundStyle(.white)
        .padding()
    }

    private var options: some View {
        // In a low window the options scroll.
        ViewThatFits(in: .vertical) {
            page
            ScrollView { page }
        }
        .toggleStyle(.switch)
        .tint(.orange)
        .font(.callout)
        .frame(width: 236)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20))
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .environment(\.colorScheme, .dark)
        .animation(.easeOut(duration: 0.2), value: configuration.showsBaubles)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 14) {
            if showsMovement { movement } else { overview }
        }
        .padding(16)
    }

    @ViewBuilder private var overview: some View {
        Toggle("Ornaments", isOn: $configuration.showsBaubles)
        if configuration.showsBaubles {
            VStack(alignment: .leading, spacing: 8) {
                Text("Color: \(configuration.baubleColor.rawValue.capitalized)")
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.7))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                    ForEach(BaubleColor.allCases) { swatch($0) }
                }
            }
            Button { turnPage() } label: {
                HStack {
                    Text("Ornament movement")
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.white.opacity(0.7))
                }
                .frame(minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        VStack(alignment: .leading, spacing: 8) {
            Text("Light")
            HStack(spacing: 6) {
                ForEach(TreeLight.allCases) { light in
                    choice(light.rawValue, isChosen: configuration.light == light) { configuration.light = light }
                }
            }
        }
        Toggle("3D star", isOn: $configuration.showsSolidStar)
        ribbonSlider
        Toggle("Crossing ribbons", isOn: $configuration.showsCrossingPaths)
        Toggle("Background lights", isOn: $configuration.showsBackgroundLights)
        Toggle("Wind dust", isOn: $configuration.showsDust)
        Toggle("Snowfall", isOn: $configuration.showsSnow)
        Toggle("Text", isOn: $showsText.animation(.easeInOut(duration: 0.35)))
    }

    /// A page of its own, so the panel stays low and the ornaments stay visible while they are tuned.
    @ViewBuilder private var movement: some View {
        Button { turnPage() } label: {
            HStack {
                Image(systemName: "chevron.left").foregroundStyle(.white.opacity(0.7))
                Text("Ornament movement")
                Spacer()
            }
            .frame(minHeight: 28)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Back to all options")
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(BaublePhysics.Preset.allCases) { presetButton($0) }
        }
        slider("Wind", \.wind, 0...3)
        slider("Wobble", \.wobble, 0...3)
        slider("Turning", \.turning, 0...3)
        slider("Gravity", \.gravity, 0.3...3)
        slider("Air drag", \.drag, 0.3...3)
    }

    /// Sets all sliders at once. It stays marked until a slider moves.
    private func presetButton(_ preset: BaublePhysics.Preset) -> some View {
        choice(preset.rawValue, isChosen: configuration.baublePhysics == preset.physics) {
            withAnimation(.easeOut(duration: 0.3)) { configuration.baublePhysics = preset.physics }
        }
    }

    /// One of a few buttons that stand side by side.
    private func choice(_ name: String, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            Text(name.capitalized)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 32)
                .foregroundStyle(isChosen ? .black : .white)
                .background(isChosen ? AnyShapeStyle(.orange) : AnyShapeStyle(.white.opacity(0.14)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func turnPage() {
        withAnimation(.easeOut(duration: 0.2)) { showsMovement.toggle() }
    }

    private func slider(_ name: String, _ value: WritableKeyPath<BaublePhysics, Float>, _ range: ClosedRange<Float>) -> some View {
        let percent = "\(Int((configuration.baublePhysics[keyPath: value] * 100).rounded())) %"
        return VStack(spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text(percent).monospacedDigit().foregroundStyle(.white.opacity(0.7))
            }
            .font(.footnote)
            .accessibilityHidden(true)
            Slider(value: $configuration.baublePhysics[dynamicMember: value], in: range)
                .accessibilityLabel(name)
                .accessibilityValue(percent)
        }
    }

    private var ribbonSlider: some View {
        let count = Binding { Double(configuration.ribbonCount) } set: { configuration.ribbonCount = Int($0.rounded()) }
        return VStack(spacing: 2) {
            HStack {
                Text("Ribbons")
                Spacer()
                Text("\(configuration.ribbonCount)").monospacedDigit().foregroundStyle(.white.opacity(0.7))
            }
            .accessibilityHidden(true)
            Slider(value: count, in: 1...Double(MOST_RIBBONS))
                .accessibilityLabel("Number of ribbons")
                .accessibilityValue("\(configuration.ribbonCount)")
        }
    }

    private func swatch(_ color: BaubleColor) -> some View {
        let isChosen = configuration.baubleColor == color
        return Button {
            configuration.baubleColor = color              // the renderer lets the old color flow into the new one
        } label: {
            Circle()
                .fill(fill(of: color))
                .frame(width: 28, height: 28)
                .padding(4)
                .overlay(Circle().strokeBorder(.white, lineWidth: isChosen ? 2 : 0))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(color.rawValue.capitalized)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private func fill(of color: BaubleColor) -> AnyShapeStyle {
        func shown(_ color: BaubleColor) -> Color {
            let glass = color.lacquer.glass
            return Color(.sRGBLinear, red: Double(glass.x), green: Double(glass.y), blue: Double(glass.z))
        }
        guard color == .mixed else { return AnyShapeStyle(shown(color).gradient) }
        let circle: [BaubleColor] = [.ruby, .gold, .emerald, .turquoise, .sapphire, .violet, .ruby]
        return AnyShapeStyle(AngularGradient(colors: circle.map(shown), center: .center))
    }
}
