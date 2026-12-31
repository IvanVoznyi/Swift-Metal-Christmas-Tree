import MetalKit

@MainActor
final class TreeRenderer: NSObject, MTKViewDelegate {
    enum SetupError: Error {
        case commandQueue
        case shaderLibrary
        case buffer
    }

    static let outputPixelFormat = MTLPixelFormat.bgra8Unorm_srgb
    static let outputPixelFormatHDR = MTLPixelFormat.rgba16Float
    private nonisolated static let hdrPixelFormat = MTLPixelFormat.rgba16Float

    var configuration: TreeConfiguration {
        didSet {
            if configuration.seed != oldValue.seed { decorate(); hangBaubles() }
            if configuration.baubleColor != oldValue.baubleColor { mixLacquers() }
            if configuration.baublePhysics != oldValue.baublePhysics {
                garland?.tune(configuration.baublePhysics)
                (sinceTuning, nextGarland) = (0, nil)
            }
        }
    }

    private enum Blending { case none, light, cover }

    /// Pieces of one hair of the ribbon. Must match Ribbon.metal.
    private static let strandSteps = 180
    /// Pieces of the body, around the tree and from neck to lip. Must match Foliage.metal.
    private static let skirtSteps = 1000
    private static let skirtRows = 14
    /// Spots of light under the ribbon. Must match Ribbon.metal.
    private static let ribbonGlows = 220
    /// The unrolled surface of the branches. One texel is about 4 design pixels at the wide end.
    private static let glowSize = (width: 4096, height: 32)
    /// From this row on, the lip has holes.
    private static let lipRow = 12
    /// How close the body is to us, in design pixels.
    private nonisolated static let bodyPixelFormat = MTLPixelFormat.r16Float
    private nonisolated static let depthPixelFormat = MTLPixelFormat.depth32Float

    /// One kind of element: how to draw it, and all of them.
    private struct Layer {
        let pipeline: MTLRenderPipelineState
        let vertexCount: Int
        var buffer: MTLBuffer?
        var count = 0
    }

    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private let backdropPipeline: MTLRenderPipelineState
    private let foliagePipeline: MTLRenderPipelineState
    private let lipPipeline: MTLRenderPipelineState
    private let foliageDepth: MTLDepthStencilState
    private let lampGlowPipeline: MTLRenderPipelineState
    private let ribbonGlowPipeline: MTLRenderPipelineState
    /// The light that falls on the branches, and blurred copies of it.
    private let glowTexture: MTLTexture
    private let groundPipeline: MTLRenderPipelineState
    private let downsamplePipeline: MTLRenderPipelineState
    private let upsamplePipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let compositePipelineHDR: MTLRenderPipelineState
    /// How much brighter than normal white the screen can be right now. 1 is a normal screen.
    var headroom: Float = 1

    // All lights add up, so the order does not matter.
    private var strands: Layer
    private var lights: Layer
    private var particles: Layer
    private var snow: Layer
    /// The first snowflake that falls in front of the ornaments.
    private var nearSnow = 0
    private let crystals: MTLTexture
    private var shape = SIMD4<Float>()

    // The ornaments. All designs share one buffer of grains.
    private let grainPipeline: MTLRenderPipelineState
    private let threadPipeline: MTLRenderPipelineState
    private let glassPipeline: MTLRenderPipelineState
    /// Each figure has its own programs, for the glass and for the glitter.
    private typealias FigurePipelines = (glass: MTLRenderPipelineState, grain: MTLRenderPipelineState, shown: MTLComputePipelineState)
    private let figurePipelines: [BaubleShape: FigurePipelines]
    /// For every grain of a figure: 0 if the figure itself hides it.
    private var shownBuffer: MTLBuffer?
    private var grainBuffer: MTLBuffer?
    private var designs: [(picture: BaubleDesign.Picture, grains: Range<Int>)] = []
    private var garland: BaubleGarland?
    private var baubles: [Bauble] { garland?.baubles ?? [] }
    /// Seconds since the physics changed. Nothing to do when it is nil.
    private var sinceTuning: Double?
    /// Ornaments with better places. They come when the old ones have faded out.
    private var nextGarland: BaubleGarland?
    /// What the ornaments wear now, and what they should wear.
    private var lacquers: [BaubleColor.Lacquer] = []
    private var wantedLacquers: [BaubleColor.Lacquer] = []
    /// Real pixels at the upper edge that belong to the system.
    private var coveredHeight: Float = 0 {
        didSet { if coveredHeight != oldValue { hangBaubles() } }
    }

    // Everything that can be hidden fades, so nothing pops.
    private var solidStar: Float
    private var crossingOpacity: Float
    private var warmth: Float
    private var goldenLamps: Float
    /// Flows to the count in the configuration, so a new hair does not pop.
    private var ribbonCount: Float
    private var baubleOpacity: Float
    private var backgroundOpacity: Float
    private var dustOpacity: Float
    private var snowOpacity: Float
    private var sceneTexture: MTLTexture?
    private var bodyTexture: MTLTexture?
    private var depthTexture: MTLTexture?
    /// A small copy of the tree with all its blurred versions, for the reflection on the ground.
    private var mirrorTexture: MTLTexture?
    private var bloomTextures: [MTLTexture] = []

    /// Seconds since the start of the loop. It goes back to 0 at the end, so it never loses precision.
    private var clock: Double = 0
    /// Loops since the start.
    private var loops = 0
    private var lastFrameTime: CFTimeInterval?

    init(device: MTLDevice, library: MTLLibrary? = nil, configuration: TreeConfiguration) throws {
        guard let commandQueue = device.makeCommandQueue() else { throw SetupError.commandQueue }
        guard let library = library ?? device.makeDefaultLibrary() else { throw SetupError.shaderLibrary }
        self.device = device
        self.commandQueue = commandQueue
        self.configuration = configuration
        solidStar = configuration.showsSolidStar ? 1 : 0
        crossingOpacity = configuration.showsCrossingPaths ? 1 : 0
        warmth = configuration.light.isRealistic ? 1 : 0
        goldenLamps = configuration.light == .gold ? 1 : 0
        ribbonCount = Float(configuration.ribbonCount)
        baubleOpacity = configuration.showsBaubles ? 1 : 0
        backgroundOpacity = configuration.showsBackgroundLights ? 1 : 0
        dustOpacity = configuration.showsDust ? 1 : 0
        snowOpacity = configuration.showsSnow ? 1 : 0

        func pipeline(_ vertex: String, _ fragment: String, format: MTLPixelFormat = TreeRenderer.hdrPixelFormat,
                      blending: Blending, figure: BaubleShape? = nil) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = "\(vertex) + \(fragment)"
            let constants = MTLFunctionConstantValues()
            if var shape = figure?.rawValue { constants.setConstantValue(&shape, type: .int, index: 0) }
            descriptor.vertexFunction = try library.makeFunction(name: vertex, constantValues: constants)
            descriptor.fragmentFunction = try library.makeFunction(name: fragment, constantValues: constants)
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = format
            if blending != .none {   // light adds up, so no sorting or depth buffer is needed
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .one
                attachment.destinationRGBBlendFactor = blending == .light ? .one : .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        /// Everything solid writes its color and how close it is.
        func solidPipeline(_ vertex: String, _ fragment: String) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.label = "\(vertex) + \(fragment)"
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            descriptor.colorAttachments[0].pixelFormat = Self.hdrPixelFormat
            descriptor.colorAttachments[1].pixelFormat = Self.bodyPixelFormat
            descriptor.depthAttachmentPixelFormat = Self.depthPixelFormat
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        backdropPipeline = try solidPipeline("backdropVertex", "backdropFragment")
        foliagePipeline = try solidPipeline("foliageVertex", "foliageFragment")
        lipPipeline = try solidPipeline("foliageVertex", "lipFragment")
        let nearest = MTLDepthStencilDescriptor()
        nearest.depthCompareFunction = .less
        nearest.isDepthWriteEnabled = true
        guard let state = device.makeDepthStencilState(descriptor: nearest) else { throw SetupError.buffer }
        foliageDepth = state
        lampGlowPipeline = try pipeline("lampGlowVertex", "glowFragment", blending: .light)
        ribbonGlowPipeline = try pipeline("ribbonGlowVertex", "glowFragment", blending: .light)
        let unrolled = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.hdrPixelFormat, width: Self.glowSize.width,
                                                                height: Self.glowSize.height, mipmapped: true)
        unrolled.usage = [.renderTarget, .shaderRead]
        unrolled.storageMode = .private
        guard let glow = device.makeTexture(descriptor: unrolled) else { throw SetupError.buffer }
        glow.label = "Glow on the branches"
        glowTexture = glow
        strands = Layer(pipeline: try pipeline("strandVertex", "strandFragment", blending: .light),
                        vertexCount: 2 * (Self.strandSteps + 1))
        lights = Layer(pipeline: try pipeline("lightVertex", "lightFragment", blending: .light), vertexCount: 4)
        particles = Layer(pipeline: try pipeline("particleVertex", "particleFragment", blending: .light), vertexCount: 4)
        snow = Layer(pipeline: try pipeline("snowVertex", "snowFragment", blending: .cover), vertexCount: 4)
        // The snowflakes grow only once. The first frame waits for them on the GPU, not here.
        guard let growing = commandQueue.makeCommandBuffer() else { throw SetupError.buffer }
        crystals = try Crystals.grow(device: device, library: library, commandBuffer: growing)
        growing.commit()
        grainPipeline = try pipeline("grainVertex", "grainFragment", blending: .light)
        threadPipeline = try pipeline("threadVertex", "grainFragment", blending: .light)
        glassPipeline = try pipeline("glassVertex", "glassFragment", blending: .cover)
        var figures: [BaubleShape: FigurePipelines] = [:]
        for shape in BaubleDesign.Picture.allCases.map(\.shape) where isFigure(shape) {
            let constants = MTLFunctionConstantValues()
            var number = shape.rawValue
            constants.setConstantValue(&number, type: .int, index: 0)
            let shown = try library.makeFunction(name: "grainsShown", constantValues: constants)
            figures[shape] = (try pipeline("glassVertex", "figureFragment", blending: .cover, figure: shape),
                              try pipeline("grainVertex", "grainFragment", blending: .light, figure: shape),
                              try device.makeComputePipelineState(function: shown))
        }
        figurePipelines = figures
        groundPipeline = try pipeline("groundVertex", "groundFragment", blending: .light)
        downsamplePipeline = try pipeline("fullscreenVertex", "bloomDownsample", blending: .none)
        upsamplePipeline = try pipeline("fullscreenVertex", "bloomUpsample", blending: .light)
        compositePipeline = try pipeline("fullscreenVertex", "compositeFragment",
                                         format: Self.outputPixelFormat, blending: .none)
        compositePipelineHDR = try pipeline("fullscreenVertex", "compositeFragment",
                                            format: Self.outputPixelFormatHDR, blending: .none)

        super.init()
        decorate()
        makeDesigns()
        guard strands.buffer != nil, lights.buffer != nil, particles.buffer != nil, snow.buffer != nil, grainBuffer != nil else { throw SetupError.buffer }
    }

    /// Throws the dice again. A frame that is still on the GPU keeps the old buffers alive.
    private func decorate() {
        let decoration = Decoration(seed: configuration.seed)
        fill(&strands, with: decoration.strands, "Strands")
        fill(&lights, with: decoration.lights, "Lights")
        fill(&particles, with: decoration.particles, "Particles")
        fill(&snow, with: decoration.snowflakes, "Snow")
        nearSnow = decoration.snowflakes.firstIndex { $0.place.z > 800 } ?? decoration.snowflakes.count
        shape = decoration.shape
    }

    /// Draws every picture once. Many ornaments can wear the same one.
    private func makeDesigns() {
        var grains: [Grain] = []
        // Every design is work of its own, so all cores of the processor can help.
        let pictures = BaubleDesign.Picture.allCases
        var made = [BaubleDesign?](repeating: nil, count: pictures.count)
        made.withUnsafeMutableBufferPointer { places in
            nonisolated(unsafe) let places = places            // everyone writes only to their own place
            DispatchQueue.concurrentPerform(iterations: pictures.count) { index in
                places[index] = BaubleDesign(pictures[index], dice: SeededGenerator(seed: UInt64(index)))
            }
        }
        for (picture, design) in zip(pictures, made.compactMap { $0 }) {
            designs.append((picture, grains.count ..< grains.count + design.grains.count))
            grains += design.grains
        }
        grainBuffer = device.makeBuffer(bytes: grains, length: MemoryLayout<Grain>.stride * grains.count,
                                        options: .storageModeShared)
        grainBuffer?.label = "Grains"
    }

    /// Looks for free places around the tree. Needed again when the window or the seed changes.
    private func hangBaubles() {
        guard let garland = makeGarland() else { return }
        hang(garland)
    }

    private func hang(_ new: BaubleGarland) {
        (garland, nextGarland) = (new, nil)
        mixLacquers()
        lacquers = wantedLacquers
    }

    private func makeGarland() -> BaubleGarland? {
        guard let sceneTexture else { return nil }
        let size = SIMD2(Float(sceneTexture.width), Float(sceneTexture.height)), (unit, shift) = TreeStage.framing(size)
        return BaubleGarland(seed: configuration.seed, designs: designs.map(\.picture), halfWidth: 0.5 * size.x / unit,
                             top: 640 - 0.5 * size.y / unit + shift, covered: coveredHeight / unit,
                             physics: configuration.baublePhysics)
    }

    /// Lets the ornaments follow the sliders. They keep their places as long as nobody bumps into a neighbour.
    private func tuneBaubles(_ seconds: Double) {
        if let nextGarland, baubleOpacity == 0 { hang(nextGarland) }
        guard let before = sinceTuning else { return }
        let now = before + seconds
        garland?.approach(by: min(Float(seconds) * 4, 1))
        sinceTuning = now < 3 ? now : nil
        // The slider rests for a moment: now we look if there is enough room.
        if before < 0.3, now >= 0.3, let garland, let better = makeGarland() {
            // After a storm there may be room for more ornaments again.
            nextGarland = garland.isCrowded || better.baubles.count > garland.baubles.count + 1 ? better : nil
        }
    }

    private func mixLacquers() {
        wantedLacquers = configuration.baubleColor.lacquers(baubles.count, seed: configuration.seed)
        // Among many colors, Santa wears the one that everybody knows.
        guard configuration.baubleColor == .mixed else { return }
        for (index, bauble) in baubles.enumerated() where designs[Int(bauble.design)].picture == .santa {
            wantedLacquers[index] = BaubleColor.ruby.lacquer
        }
    }

    private func fill<Element: BitwiseCopyable>(_ layer: inout Layer, with elements: [Element], _ label: String) {
        layer.buffer = device.makeBuffer(bytes: elements, length: MemoryLayout<Element>.stride * elements.count,
                                         options: .storageModeShared)
        layer.buffer?.label = label
        layer.count = elements.count
    }

    // MARK: - MTKViewDelegate

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard view.isSeen else { return }
        let now = CACurrentMediaTime()
        // The limit avoids a jump after the app was paused or in the background.
        let elapsed = min(now - (lastFrameTime ?? now), 0.1)
        lastFrameTime = now
        advance(by: elapsed)

        // The window can move to another screen at any time. This must happen before we ask for the drawable.
        view.setHDR(configuration.usesHDR && view.possibleHeadroom > 1.01)
        headroom = view.headroom   // the system changes it with the brightness of the screen

        coveredHeight = view.coveredHeight

        guard let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }
        encode(into: drawable.texture, commandBuffer: commandBuffer)
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    // MARK: - Frame

    func advance(by seconds: Double) {
        clock += seconds * Double(configuration.speed)
        loops += Int(clock / TreeStage.loopDuration)
        clock = clock.truncatingRemainder(dividingBy: TreeStage.loopDuration)
        // Everything fades in a third of a second.
        let step = Float(seconds) * 3
        func fade(_ opacity: inout Float, _ isShown: Bool) { opacity = isShown ? min(opacity + step, 1) : max(opacity - step, 0) }
        fade(&solidStar, configuration.showsSolidStar)
        fade(&crossingOpacity, configuration.showsCrossingPaths)
        fade(&warmth, configuration.light.isRealistic)
        fade(&goldenLamps, configuration.light == .gold)
        let missing = Float(configuration.ribbonCount) - ribbonCount
        ribbonCount += abs(missing) < 0.01 ? missing : missing * min(Float(seconds) * 6, 1)
        tuneBaubles(seconds)
        fade(&baubleOpacity, configuration.showsBaubles && nextGarland == nil)
        fade(&backgroundOpacity, configuration.showsBackgroundLights)
        fade(&dustOpacity, configuration.showsDust)
        fade(&snowOpacity, configuration.showsSnow)
        for index in lacquers.indices { lacquers[index].approach(wantedLacquers[index], by: min(Float(seconds) * 5, 1)) }
    }

    /// Draws the current moment into any texture that uses `outputPixelFormat` or `outputPixelFormatHDR`.
    func encode(into target: MTLTexture, commandBuffer: MTLCommandBuffer) {
        updateTextures(width: target.width, height: target.height)
        guard let sceneTexture, !bloomTextures.isEmpty else { return }

        encodeScene(into: sceneTexture, commandBuffer: commandBuffer)
        encodeBloom(from: sceneTexture, commandBuffer: commandBuffer)

        encodePass("Composite", into: target, load: .dontCare, commandBuffer: commandBuffer) { encoder in
            var bloom = BloomUniforms()
            bloom.strength = 0.120 * configuration.bloom
            bloom.exposure = configuration.brightness
            bloom.warmth = soft(warmth)
            let isHDR = target.pixelFormat == Self.outputPixelFormatHDR
            bloom.headroom = isHDR ? max(headroom, 1) : 1
            encoder.setRenderPipelineState(isHDR ? compositePipelineHDR : compositePipeline)
            encoder.setFragmentTexture(sceneTexture, index: TextureIndex.source.rawValue)
            encoder.setFragmentTexture(bloomTextures[0], index: TextureIndex.bloom.rawValue)
            encoder.setFragmentBytes(&bloom, length: MemoryLayout<BloomUniforms>.stride,
                                     index: BufferIndex.bloom.rawValue)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func encodeScene(into texture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        var uniforms = makeUniforms(width: Float(texture.width), height: Float(texture.height))
        let posed = posedBaubles()
        encodeShownGrains(posed, &uniforms, commandBuffer: commandBuffer)
        encodeGlow(&uniforms, commandBuffer: commandBuffer)
        encodeBody(&uniforms, into: texture, commandBuffer: commandBuffer)
        encodePass("Lights", into: texture, load: .load, commandBuffer: commandBuffer) { encoder in
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)

            encoder.setVertexTexture(bodyTexture, index: TextureIndex.body.rawValue)
            encoder.setFragmentTexture(bodyTexture, index: TextureIndex.body.rawValue)

            for layer in (backgroundOpacity + dustOpacity > 0 ? [particles] : []) + [lights, strands] {
                encoder.setRenderPipelineState(layer.pipeline)
                encoder.setVertexBuffer(layer.buffer, offset: 0, index: BufferIndex.elements.rawValue)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: layer.vertexCount,
                                       instanceCount: layer.count)
            }
            drawSnow(encoder, 0..<nearSnow)
            drawBaubles(encoder, posed)
            drawSnow(encoder, nearSnow..<snow.count)
        }
        encodeGround(&uniforms, into: texture, commandBuffer: commandBuffer)
    }

    /// Ice covers what is behind it, so the far flakes come before the ornaments and the near ones after them.
    private func drawSnow(_ encoder: MTLRenderCommandEncoder, _ flakes: Range<Int>) {
        guard snowOpacity > 0, !flakes.isEmpty else { return }
        encoder.setRenderPipelineState(snow.pipeline)
        encoder.setVertexBuffer(snow.buffer, offset: 0, index: BufferIndex.elements.rawValue)
        encoder.setFragmentTexture(crystals, index: TextureIndex.crystals.rawValue)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: snow.vertexCount,
                               instanceCount: flakes.count, baseInstance: flakes.lowerBound)
    }

    /// One ornament as it hangs right now, and the grains that it wears.
    private struct PosedBauble {
        var bauble: Bauble
        let picture: Range<Int>, cap: Range<Int>
    }

    private func posedBaubles() -> [PosedBauble] {
        guard let garland, baubleOpacity > 0 else { return [] }
        let waves = BaubleMotion.waves(at: Float(clock / TreeStage.loopDuration))
        return lacquers.enumerated().map { index, lacquer in
            var bauble = garland.baubles[index]
            let state = garland.motions[index].state(waves)
            (bauble.lean, bauble.tilt, bauble.twist) = (state.lean, state.tilt, state.twist)
            (bauble.glass, bauble.deep, bauble.light) = (lacquer.glass, lacquer.deep, lacquer.light)
            let grains = designs[Int(bauble.design)].grains, capStart = grains.upperBound - Int(BAUBLE_CAP_GRAINS)
            // The surface of a small one has no room for all grains. Its cap needs them, and they are at the end.
            let count = Int(Float(capStart - grains.lowerBound) * min(max(bauble.radius / 46, 0.38), 1))
            bauble.capStart = Int32(capStart)
            return PosedBauble(bauble: bauble, picture: grains.lowerBound ..< grains.lowerBound + count,
                               cap: capStart ..< grains.upperBound)
        }
    }

    private func figure(_ posed: PosedBauble) -> FigurePipelines? {
        BaubleShape(rawValue: Int(posed.bauble.shape)).flatMap { figurePipelines[$0] }
    }

    /// Asks every grain of a figure if we can see it. The answers of all figures stand one after the other.
    private func encodeShownGrains(_ baubles: [PosedBauble], _ uniforms: inout TreeUniforms, commandBuffer: MTLCommandBuffer) {
        let figures = baubles.compactMap { bauble in figure(bauble).map { (bauble, $0.shown) } }
        let needed = figures.reduce(0) { $0 + $1.0.picture.count } * MemoryLayout<Float>.stride
        guard needed > 0 else { return }
        if (shownBuffer?.length ?? 0) < needed {
            shownBuffer = device.makeBuffer(length: needed, options: .storageModePrivate)
            shownBuffer?.label = "Shown grains"
        }
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return }
        encoder.label = "Shown grains"
        encoder.setBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
        encoder.setBuffer(grainBuffer, offset: 0, index: BufferIndex.elements.rawValue)
        encoder.setBuffer(shownBuffer, offset: 0, index: BufferIndex.shown.rawValue)
        var place = 0
        for (var bauble, pipeline) in figures {
            encoder.setComputePipelineState(pipeline)
            encoder.setBytes(&bauble.bauble, length: MemoryLayout<Bauble>.stride, index: BufferIndex.bauble.rawValue)
            encoder.setBufferOffset(bauble.picture.lowerBound * MemoryLayout<Grain>.stride, index: BufferIndex.elements.rawValue)
            encoder.setBufferOffset(place, index: BufferIndex.shown.rawValue)
            encoder.dispatchThreads(MTLSize(width: bauble.picture.count, height: 1, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: pipeline.threadExecutionWidth, height: 1, depth: 1))
            place += bauble.picture.count * MemoryLayout<Float>.stride
        }
        encoder.endEncoding()
    }

    private func drawBaubles(_ encoder: MTLRenderCommandEncoder, _ baubles: [PosedBauble]) {
        encoder.setVertexBuffer(grainBuffer, offset: 0, index: BufferIndex.elements.rawValue)
        encoder.setVertexBuffer(shownBuffer, offset: 0, index: BufferIndex.shown.rawValue)
        var place = 0
        for var posed in baubles {
            encoder.setVertexBytes(&posed.bauble, length: MemoryLayout<Bauble>.stride, index: BufferIndex.bauble.rawValue)

            func draw(_ pipeline: MTLRenderPipelineState, _ count: Int, from first: Int = 0) {
                encoder.setRenderPipelineState(pipeline)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count, baseInstance: first)
            }
            draw(threadPipeline, max(Int(posed.bauble.drop / BEAD_SPACING), 1))
            if let figure = figure(posed) {
                draw(figure.glass, 1)
                encoder.setVertexBufferOffset(place, index: BufferIndex.shown.rawValue)
                draw(figure.grain, posed.picture.count, from: posed.picture.lowerBound)
                place += posed.picture.count * MemoryLayout<Float>.stride
            } else {
                draw(glassPipeline, 1)
                draw(grainPipeline, posed.picture.count, from: posed.picture.lowerBound)
            }
            draw(grainPipeline, posed.cap.count, from: posed.cap.lowerBound)
        }
    }

    /// Mirrors the tree on the floor.
    private func encodeGround(_ uniforms: inout TreeUniforms, into texture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        guard let mirrorTexture else { return }
        encodeFilter("Mirror", downsamplePipeline, from: texture, to: mirrorTexture, load: .dontCare, strength: 1,
                     spacing: 1.5, commandBuffer: commandBuffer)
        makeCopies(of: mirrorTexture, commandBuffer: commandBuffer)
        encodePass("Ground", into: texture, load: .load, commandBuffer: commandBuffer) { encoder in
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
            encoder.setRenderPipelineState(groundPipeline)
            encoder.setFragmentTexture(mirrorTexture, index: TextureIndex.source.rawValue)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
    }

    /// All lamps and the ribbon draw the light that they throw on the branches.
    private func encodeGlow(_ uniforms: inout TreeUniforms, commandBuffer: MTLCommandBuffer) {
        guard warmth > 0 else { return }
        encodePass("Glow", into: glowTexture, load: .clear, commandBuffer: commandBuffer) { encoder in
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
            encoder.setVertexBuffer(lights.buffer, offset: 0, index: BufferIndex.elements.rawValue)
            for (pipeline, count) in [(lampGlowPipeline, lights.count), (ribbonGlowPipeline, Self.ribbonGlows)] {
                encoder.setRenderPipelineState(pipeline)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 2 * count)
            }
        }
        makeCopies(of: glowTexture, commandBuffer: commandBuffer)
    }

    /// Smaller and smaller copies of a picture. A small copy is a blurred one.
    private func makeCopies(of texture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        guard let encoder = commandBuffer.makeBlitCommandEncoder() else { return }
        encoder.label = "\(texture.label ?? "") mipmaps"
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
    }

    /// Draws the night and the branches, and a second picture that says how close they are. The lights need it to hide behind them.
    private func encodeBody(_ uniforms: inout TreeUniforms, into texture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = texture
        descriptor.colorAttachments[0].loadAction = .dontCare      // the backdrop covers every pixel of both pictures
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[1].texture = bodyTexture
        descriptor.colorAttachments[1].loadAction = .dontCare
        descriptor.colorAttachments[1].storeAction = .store
        descriptor.depthAttachment.texture = depthTexture
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.depthAttachment.clearDepth = 1
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = "Body"
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<TreeUniforms>.stride, index: BufferIndex.uniforms.rawValue)
        encoder.setRenderPipelineState(backdropPipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.setDepthStencilState(foliageDepth)
        encoder.setFragmentTexture(glowTexture, index: TextureIndex.glow.rawValue)
        for (pipeline, rows) in [(foliagePipeline, 0..<Self.lipRow), (lipPipeline, Self.lipRow..<Self.skirtRows)] {
            encoder.setRenderPipelineState(pipeline)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 2 * (Self.skirtSteps + 1),
                                   instanceCount: rows.count, baseInstance: rows.lowerBound)
        }
        encoder.endEncoding()
    }

    private func encodeBloom(from scene: MTLTexture, commandBuffer: MTLCommandBuffer) {
        var source = scene
        for (level, target) in bloomTextures.enumerated() {
            encodeFilter("Bloom down \(level)", downsamplePipeline, from: source, to: target, load: .dontCare,
                         strength: 1, threshold: level == 0 ? 0.55 : 0, commandBuffer: commandBuffer)
            source = target
        }
        for level in stride(from: bloomTextures.count - 1, to: 0, by: -1) {
            encodeFilter("Bloom up \(level)", upsamplePipeline, from: bloomTextures[level], to: bloomTextures[level - 1],
                         load: .load, strength: 0.84, commandBuffer: commandBuffer)
        }
    }

    /// One step of a blur. `spacing` is the distance of its samples in texels of the source.
    private func encodeFilter(_ label: String, _ pipeline: MTLRenderPipelineState, from source: MTLTexture,
                              to target: MTLTexture, load: MTLLoadAction, strength: Float, threshold: Float = 0,
                              spacing: Float = 1, commandBuffer: MTLCommandBuffer) {
        encodePass(label, into: target, load: load, commandBuffer: commandBuffer) { encoder in
            var bloom = BloomUniforms(texelSize: [spacing / Float(source.width), spacing / Float(source.height)],
                                      strength: strength, threshold: threshold, exposure: 1, headroom: 1, warmth: 0)
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(source, index: TextureIndex.source.rawValue)
            encoder.setFragmentBytes(&bloom, length: MemoryLayout<BloomUniforms>.stride, index: BufferIndex.bloom.rawValue)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
    }

    private func encodePass(_ label: String, into texture: MTLTexture, load: MTLLoadAction,
                            commandBuffer: MTLCommandBuffer, body: (MTLRenderCommandEncoder) -> Void) {
        let descriptor = MTLRenderPassDescriptor()
        descriptor.colorAttachments[0].texture = texture
        descriptor.colorAttachments[0].loadAction = load
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        encoder.label = label
        body(encoder)
        encoder.endEncoding()
    }

    // MARK: - Per-frame data

    /// A fade that starts and ends gently.
    private func soft(_ opacity: Float) -> Float { opacity * opacity * (3 - 2 * opacity) }

    private func makeUniforms(width: Float, height: Float) -> TreeUniforms {
        var uniforms = TreeUniforms()
        uniforms.viewportSize = SIMD2(width, height)
        (uniforms.unit, uniforms.shift) = TreeStage.framing(uniforms.viewportSize)
        uniforms.cameraDistance = TreeStage.cameraDistance

        // Everything that moves is made from this one number. So the end of the loop is its start.
        let moment = clock / TreeStage.loopDuration
        uniforms.moment = Float(moment)
        uniforms.spin = Float((moment * TreeStage.turnsPerLoop).truncatingRemainder(dividingBy: 1) * 2 * .pi)
        uniforms.dice = shape
        let repeating = max(configuration.loopsUntilRepeat, 1)
        uniforms.rounds = SIMD2(Float(loops % repeating), Float(repeating))
        uniforms.solidStar = soft(solidStar)
        uniforms.crossingOpacity = soft(crossingOpacity)
        uniforms.warmth = soft(warmth)
        uniforms.goldenLamps = soft(goldenLamps)
        uniforms.ribbonCount = ribbonCount
        uniforms.baubleOpacity = soft(baubleOpacity)
        uniforms.backgroundOpacity = soft(backgroundOpacity)
        uniforms.dustOpacity = soft(dustOpacity)
        uniforms.snowOpacity = soft(snowOpacity)
        return uniforms
    }

    private func updateTextures(width: Int, height: Int) {
        guard width > 0, height > 0,
              sceneTexture?.width != width || sceneTexture?.height != height else { return }

        func texture(_ width: Int, _ height: Int, _ label: String,
                     format: MTLPixelFormat = TreeRenderer.hdrPixelFormat, mipmapped: Bool = false,
                     isKept: Bool = true) -> MTLTexture? {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format,
                                                                      width: width, height: height, mipmapped: mipmapped)
            descriptor.usage = isKept ? [.renderTarget, .shaderRead] : .renderTarget
            // What nobody reads later can stay inside of an Apple GPU and needs no memory at all.
            descriptor.storageMode = !isKept && device.supportsFamily(.apple1) ? .memoryless : .private
            let texture = device.makeTexture(descriptor: descriptor)
            texture?.label = label
            return texture
        }

        sceneTexture = texture(width, height, "Scene HDR")
        bodyTexture = texture(width, height, "Body", format: Self.bodyPixelFormat)
        depthTexture = texture(width, height, "Depth", format: Self.depthPixelFormat, isKept: false)
        mirrorTexture = texture(max(width / 4, 1), max(height / 4, 1), "Mirror", mipmapped: true)
        // More levels on larger screens keep the glow the same size relative to the picture.
        let shortSide = Float(min(width, height))
        let levels = min(max(Int(log2(shortSide / 16).rounded()), 1), 8)
        bloomTextures = (1...levels).compactMap { level in
            texture(max(width >> level, 1), max(height >> level, 1), "Bloom \(level)")
        }
        hangBaubles()
    }
}
