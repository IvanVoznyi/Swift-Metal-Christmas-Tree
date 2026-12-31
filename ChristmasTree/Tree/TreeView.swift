import MetalKit
import SwiftUI

/// The tree as a SwiftUI view. The same code runs on macOS and iOS.
struct TreeView {
    var configuration: TreeConfiguration

    @MainActor
    final class Coordinator {
        var renderer: TreeRenderer?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    private func makeView(_ coordinator: Coordinator) -> MTKView {
        let view = MTKView(frame: .zero, device: MTLCreateSystemDefaultDevice())
        view.colorPixelFormat = TreeRenderer.outputPixelFormat
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.preferredFramesPerSecond = 120   // capped to what the display supports
        guard let device = view.device else {
            assertionFailure("Metal is not available on this device")
            return view
        }
        do {
            let renderer = try TreeRenderer(device: device, configuration: configuration)
            coordinator.renderer = renderer   // MTKView holds its delegate weakly
            view.delegate = renderer
        } catch {
            assertionFailure("Could not create the tree renderer: \(error)")
        }
        return view
    }

    @MainActor
    private func update(_ view: MTKView, _ coordinator: Coordinator) {
        coordinator.renderer?.configuration = configuration
        view.isPaused = configuration.isPaused
    }
}

#if os(macOS)
extension TreeView: NSViewRepresentable {
    func makeNSView(context: Context) -> MTKView { makeView(context.coordinator) }
    func updateNSView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#else
extension TreeView: UIViewRepresentable {
    func makeUIView(context: Context) -> MTKView { makeView(context.coordinator) }
    func updateUIView(_ view: MTKView, context: Context) { update(view, context.coordinator) }
}
#endif
