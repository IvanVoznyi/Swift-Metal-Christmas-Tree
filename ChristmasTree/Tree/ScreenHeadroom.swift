import MetalKit

/// Headroom: how much brighter than normal white a screen can be. 1 is a normal screen, 4 is four times.
extension MTKView {
    /// Very strong light is unpleasant in a dark room, so we never use more than this.
    private static let comfortableHeadroom: Float = 4

    /// What the screen can do right now. It gets smaller when the user makes the screen brighter.
    var headroom: Float {
        #if os(macOS)
        let value = window?.screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1
        #else
        let value = window?.windowScene?.screen.currentEDRHeadroom ?? 1
        #endif
        return min(Float(value), Self.comfortableHeadroom)
    }

    /// What the screen can do at best. It stays above 1 even while nobody uses HDR.
    var possibleHeadroom: Float {
        #if os(macOS)
        Float(window?.screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
        #else
        Float(window?.windowScene?.screen.potentialEDRHeadroom ?? 1)
        #endif
    }

    /// Switches the picture between a normal and an HDR format.
    func setHDR(_ isOn: Bool) {
        let format = isOn ? TreeRenderer.outputPixelFormatHDR : TreeRenderer.outputPixelFormat
        guard colorPixelFormat != format, let layer = layer as? CAMetalLayer else { return }
        colorPixelFormat = format
        layer.wantsExtendedDynamicRangeContent = isOn
        // The same colours in both cases, so nothing changes its hue. "Extended" allows more than 1.
        layer.colorspace = CGColorSpace(name: isOn ? CGColorSpace.extendedLinearSRGB : CGColorSpace.sRGB)
    }
}

extension MTKView {
    /// A window that is fully covered by others needs no pictures. The tree waits until somebody looks again.
    var isSeen: Bool {
        #if os(macOS)
        window?.occlusionState.contains(.visible) ?? false
        #else
        true                                               // iOS stops the view by itself
        #endif
    }

    /// Pixels at the upper edge that are under the camera of a phone or under the bar of a window.
    var coveredHeight: Float {
        #if os(macOS)
        let inset = safeAreaInsets.top
        #else
        let inset = window?.safeAreaInsets.top ?? 0        // the view itself ignores the safe area
        #endif
        return bounds.height > 0 ? Float((inset * drawableSize.height / bounds.height).rounded()) : 0
    }
}
