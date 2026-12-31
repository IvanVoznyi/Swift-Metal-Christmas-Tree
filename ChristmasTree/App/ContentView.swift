import SwiftUI

struct ContentView: View {
    /// Kept in `@State`: the random seed must be thrown once, not every time the body runs.
    @State private var configuration = TreeConfiguration()
    @State private var showsText = true

    var body: some View {
        TreeView(configuration: configuration)
            .accessibilityElement()
            .accessibilityLabel("Turning Christmas tree made of light")
            .ignoresSafeArea()
            .overlay {
                GeometryReader { window in
                    // The same framing as the tree, so the text keeps its place and its size under the trunk.
                    let (unit, shift) = TreeStage.framing(SIMD2(Float(window.size.width), Float(window.size.height)))
                    Text("Happy New Year")
                        .font(.system(size: CGFloat(74 * unit), weight: .semibold, design: .rounded))
                        .lineLimit(1)
                        .fixedSize()
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.6), radius: 12, y: 4)
                        .position(x: window.size.width / 2, y: window.size.height / 2 + CGFloat((558 - shift) * unit))
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .opacity(showsText ? 1 : 0)
                .accessibilityHidden(!showsText)
            }
            .overlay(alignment: .bottomTrailing) { OptionsPanel(configuration: $configuration, showsText: $showsText) }
            .background(.black)
    }
}

#Preview {
    ContentView()
}
