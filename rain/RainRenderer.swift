//
//  RainRenderer.swift
//  rain
//
//  Frame pipeline:
//   0. shapes    – neon tubes / panels / water streaks of River and Tokyo (½ res),
//                  blurred at three radii (½, ¼, ⅛ res, MPS)
//   1. scene     – the world behind the glass (Street, River, Tokyo or Trees) + bokeh;
//                  the trees themselves are soft sprites                   (½ res, HDR)
//   1b. defocus  – Trees only: the scene put slightly out of focus as a whole (½ res, MPS)
//   2. blur      – heavy gaussian of the scene, seen through condensation  (⅙ res, MPS)
//   3. water     – drops splatted as metaballs: R = height, G = height·radius (½ res)
//   4. fog       – persistent condensation map: R = fog, G = wetness       (½ res, ping-pong)
//   5. composite – refraction, fog, micro-beads, tonemap                   (full res)
//

import Foundation
import Metal
import MetalKit
import MetalPerformanceShaders
import QuartzCore
import simd

// Layouts must match Shaders.metal
struct RainUniforms {
    var a: SIMD4<Float> // aspect, time, dt, fogInit
    var b: SIMD4<Float> // drawableW, drawableH, waterW, waterH
    var c: SIMD4<Float> // photoAspect, hasPhoto, photoExposure, refraction
    var d: SIMD4<Float> // fogTau, wetTau, fogStrength, seed
    var e: SIMD4<Float> // vanishX fraction, horizon, haze warmth, skyline seed
    var f: SIMD4<Float> // parallax: street offset (uv), bokeh offset (glass units)
    var k: SIMD4<Float> // parallax: glass offset (uv), glass zoom, street zoom
    var g: SIMD4<Float> // neon clock region: x, y, width, height (glass units)
    var h: SIMD4<Float> // neon clock brightness (flicker), clock enabled, heavy rain, drop squash (raked pane)
    var m: SIMD4<Float> // scene: kind (0 Street, 1 River, 2 Tokyo, 3 Skyscrapers, 4 Landing, 5 Airport, 6 Traffic, 7 City Park), shape-layer weights: sharp, soft, haze
    var n: SIMD4<Float> // trees: autumn, daylight, wind direction, the walk's height on screen
    var l0: SIMD4<Float> // trees: first lamp, foot x, foot y, power | x of the light by the window
    var l1: SIMD4<Float> // trees: second lamp | strength of the light by the window
    var lc: SIMD4<Float> // trees: colour of the lamps | padding around the clock's digits
}

struct GPUDrop {
    var a: SIMD4<Float> // x, y, radius, stretch
    var b: SIMD4<Float> // vx, vy, -, -
}

struct GPUBokeh {
    var a: SIMD4<Float> // x, y, radius, intensity
    var b: SIMD4<Float> // r, g, b, seed
}

/// A soft-edged shape along an axis: a clump of foliage, a single leaf or a length of bark.
struct GPUSprite {
    var a: SIMD4<Float> // x0, y0, x1, y1
    var b: SIMD4<Float> // radius0, radius1, softness, opacity
    var c: SIMD4<Float> // r, g, b, parallax weight (0 far … 1 near)
    var d: SIMD4<Float> // kind (0 clump, 1 oval leaf, 2 bark, 3 palmate leaf, 4 light), seed, foot of a trunk, -
}

private enum RendererError: Error { case missingFunction(String) }

final class RainRenderer {

    private static let maxDrops = 4096
    private static let maxLights = TrafficWorld.maxLights
    private static let maxShapes = SceneEmitter.maxShapes
    private static let framesInFlight = 3
    private static let windscreenIncline: Float = 0.6

    private let layer: CAMetalLayer
    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let scenePipeline: MTLRenderPipelineState
    private let bokehPipeline: MTLRenderPipelineState
    private let shapePipeline: MTLRenderPipelineState
    private let facadePipeline: MTLRenderPipelineState
    private let dropPipeline: MTLRenderPipelineState
    private let fogPipeline: MTLRenderPipelineState
    private let compositePipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    private let panePipeline: MTLRenderPipelineState
    private let sampler: MTLSamplerState
    private let photo: MTLTexture
    private let hasPhoto: Bool
    private let photoAspect: Float
    private let scaler: MPSImageBilinearScale
    private let dropBuffers: [MTLBuffer]
    private let bokehBuffers: [MTLBuffer]
    private let shapeBuffers: [MTLBuffer]
    private let spriteBuffers: [MTLBuffer]
    private let simulation: DropSimulation
    private let world: SceneWorld
    private let trees: TreeField?           // the world again, when it is the trees: they draw sprites too
    private let scene: RainScene
    private let seed: Float
    private let inFlight = DispatchSemaphore(value: RainRenderer.framesInFlight)

    private var sceneTex: MTLTexture?
    private var softTex: MTLTexture?        // trees only: the scene after defocus
    private var defocus: MPSImageGaussianBlur?
    private var smallTex: MTLTexture?
    private var blurTex: MTLTexture?
    private var waterTex: MTLTexture?
    private var fogTex: [MTLTexture] = []
    /// The pane's static noise (smudges, wet-film ripple), baked once per size: see `paneFragment`.
    private var paneTex: MTLTexture?
    private var needsPaneBake = true
    private var fogIndex = 0
    private var gaussian: MPSImageGaussianBlur?
    // shape layer and its three blurs
    private var shapesTex: MTLTexture?
    private var shapesSharp: MTLTexture?
    private var shapesQuarter: MTLTexture?
    private var shapesSoft: MTLTexture?
    private var shapesEighth: MTLTexture?
    private var shapesHaze: MTLTexture?
    private var blurSharp: MPSImageGaussianBlur?
    private var blurSoft: MPSImageGaussianBlur?
    private var blurHaze: MPSImageGaussianBlur?
    private var textureSize = (width: 0, height: 0)
    private var bufferIndex = 0
    private var time: Float = 0
    private var needsFogInit = true
    private var drift: Float = 1
    private var lastDt: Float = 0
    private let cameraPhase: SIMD4<Float>
    private let clock: NeonClock
    private let blank: MTLTexture

    /// How long the GPU takes per frame (seconds, smoothed); RainView sizes the drawable by it.
    var gpuFrameTime: Double { gpuTiming.value }
    private let gpuTiming = GPUTiming()

    /// Neon clock in the top-right corner (off by default, see RainOptions).
    var clockEnabled = false

    /// No camera drift (off by default, see RainOptions): the parallax layers settle back to rest.
    var stillCamera = false {
        didSet { if time == 0 { drift = stillCamera ? 0 : 1 } }   // set before the first frame: start at rest
    }

    /// Heavier rain: more drops landing on the glass, a denser curtain of rain
    /// outside and more rings on the river (off by default, see RainOptions).
    var heavyRain = false {
        didSet {
            simulation.rainIntensity = heavyRain ? 2.0 : 1.0
            trees?.heavyRain = heavyRain
        }
    }

    // Parallax: a slow, gentle camera drift. Nearer layers move further.
    private static let streetShift: Float = 0.006   // far street (uv)
    private static let bokehShift: Float = 0.016    // out-of-focus lights
    private static let glassShift: Float = 0.030    // the pane with its drops (nearest)
    private static let foliageShift: Float = 0.0132 // trees: highlights among the leaves

    /// `worldSeed`: shared by all displays of one activation, so they show the same scene.
    init?(layer: CAMetalLayer, bundle: Bundle, isPreview: Bool, scene: RainScene,
          settings: RainSettings = RainSettings(), worldSeed: UInt64? = nil) {
        guard let device = layer.device ?? MTLCreateSystemDefaultDevice(),
              let queue = device.makeCommandQueue() else { return nil }
        layer.device = device

        let library: MTLLibrary
        do {
            library = try device.makeDefaultLibrary(bundle: bundle)
        } catch {
            NSLog("RainGlass: cannot load Metal library: \(error)")
            return nil
        }

        let sceneP, bokehP, shapeP, facadeP, sprite, drop, fog, composite, paneP: MTLRenderPipelineState
        do {
            sceneP = try Self.pipeline(device, library, "fullscreenVertex", "sceneFragment", .rgba16Float, additive: false)
            bokehP = try Self.pipeline(device, library, "bokehVertex", "bokehFragment", .rgba16Float, additive: true)
            shapeP = try Self.pipeline(device, library, "shapeVertex", "shapeFragment", .rgba16Float, additive: true)
            facadeP = try Self.pipeline(device, library, "shapeVertex", "shapeFragment", .rgba16Float, additive: false)
            sprite = try Self.pipeline(device, library, "spriteVertex", "spriteFragment", .rgba16Float, additive: false, over: true)
            drop = try Self.pipeline(device, library, "dropVertex", "dropFragment", .rg16Float, additive: true)
            fog = try Self.pipeline(device, library, "fullscreenVertex", "fogFragment", .rg16Float, additive: false)
            composite = try Self.pipeline(device, library, "fullscreenVertex", "compositeFragment", layer.pixelFormat, additive: false)
            paneP = try Self.pipeline(device, library, "fullscreenVertex", "paneFragment", .rgba16Float, additive: false)
        } catch {
            NSLog("RainGlass: pipeline error: \(error)")
            return nil
        }

        let sd = MTLSamplerDescriptor()
        sd.minFilter = .linear
        sd.magFilter = .linear
        sd.mipFilter = .linear
        sd.sAddressMode = .clampToEdge
        sd.tAddressMode = .clampToEdge
        guard let sampler = device.makeSamplerState(descriptor: sd) else { return nil }

        var dbs: [MTLBuffer] = []
        var bbs: [MTLBuffer] = []
        var sbs: [MTLBuffer] = []
        var tbs: [MTLBuffer] = []       // trees: their sprites
        for _ in 0..<Self.framesInFlight {
            guard let db = device.makeBuffer(length: MemoryLayout<GPUDrop>.stride * Self.maxDrops, options: .storageModeShared),
                  let bb = device.makeBuffer(length: MemoryLayout<GPUBokeh>.stride * Self.maxLights, options: .storageModeShared),
                  let sb = device.makeBuffer(length: MemoryLayout<GPUShape>.stride * Self.maxShapes, options: .storageModeShared)
            else { return nil }
            dbs.append(db)
            bbs.append(bb)
            sbs.append(sb)
            if scene == .trees {
                guard let tb = device.makeBuffer(length: MemoryLayout<GPUSprite>.stride * TreeField.maxSprites,
                                                 options: .storageModeShared) else { return nil }
                tbs.append(tb)
            }
        }

        // own photos replace the procedural street only
        let seed64 = settings.seed != 0 ? settings.seed
            : worldSeed ?? (UInt64(Date().timeIntervalSinceReferenceDate * 1000) | 1)
        let loaded = scene == .street ? Self.loadPhoto(device: device, bundle: bundle, seed: seed64) : nil
        guard let photoTexture = loaded ?? Self.placeholderTexture(device: device),
              let blankTexture = Self.placeholderTexture(device: device) else { return nil }


        self.layer = layer
        self.device = device
        self.queue = queue
        self.scenePipeline = sceneP
        self.bokehPipeline = bokehP
        self.shapePipeline = shapeP
        self.facadePipeline = facadeP
        self.dropPipeline = drop
        self.fogPipeline = fog
        self.compositePipeline = composite
        self.spritePipeline = sprite
        self.panePipeline = paneP
        self.sampler = sampler
        self.photo = photoTexture
        self.blank = blankTexture
        self.clock = NeonClock(device: device, seed: seed64 &* 0x2545_F491_4F6C_DD1D)
        self.hasPhoto = loaded != nil
        self.photoAspect = Float(photoTexture.width) / Float(max(photoTexture.height, 1))
        self.scaler = MPSImageBilinearScale(device: device)
        self.dropBuffers = dbs
        self.bokehBuffers = bbs
        self.shapeBuffers = sbs
        self.spriteBuffers = tbs
        // drops are each display's own; identical drops on two screens would look fake
        self.simulation = DropSimulation(seed: UInt64.random(in: 1...UInt64.max),
                                         detail: isPreview ? 0.6 : (PowerState.isWeakGPU(device) ? 0.75 : 1.0))
        self.scene = scene
        var trees: TreeField?
        switch scene {
        case .street: self.world = BokehField(seed: seed64 &* 2_654_435_761)
        case .river:  self.world = RiverWorld(seed: seed64 &* 2_654_435_761)
        case .tokyo:  self.world = TokyoWorld(seed: seed64 &* 2_654_435_761)
        case .towers: self.world = TowersWorld(seed: seed64 &* 2_654_435_761)
        case .landing: self.world = LandingWorld(seed: seed64 &* 2_654_435_761)
        case .airport: self.world = AirportWorld(seed: seed64 &* 2_654_435_761)
        case .traffic: self.world = TrafficWorld(seed: seed64 &* 2_654_435_761)
        case .trees:
            let field = TreeField(seed: seed64 &* 0xD6E8_FEB8_6659_FD93, settings: settings, detail: isPreview ? 0.5 : 1.0)
            self.world = field
            trees = field
        }
        self.trees = trees
        self.seed = Float(seed64 % 1000) / 1000.0
        var phaseRNG = RandomGenerator(seed: seed64 &* 0x9E37_79B9)
        self.cameraPhase = SIMD4(phaseRNG.range(0, 6.283), phaseRNG.range(0, 6.283),
                                 phaseRNG.range(0, 6.283), phaseRNG.range(0, 6.283))
        if scene == .traffic { simulation.incline = Self.windscreenIncline }   // a raked windscreen
    }

    deinit {
        // A DispatchSemaphore must not be released below its initial value,
        // so wait for frames still on the GPU before tearing down.
        for _ in 0..<Self.framesInFlight { _ = inFlight.wait(timeout: .now() + .seconds(1)) }
        for _ in 0..<Self.framesInFlight { inFlight.signal() }
    }

    // MARK: - Frame

    func render(dt: Float) {
        let size = layer.drawableSize
        let width = Int(size.width), height = Int(size.height)
        guard width > 8, height > 8 else { return }
        ensureTextures(width: width, height: height)
        guard let sceneTex, let smallTex, let blurTex, let waterTex, let gaussian, fogTex.count == 2 else { return }

        // Never block the host's main thread: if the GPU/compositor stops consuming
        // frames (window hidden, display asleep), skip this frame instead of hanging.
        guard inFlight.wait(timeout: .now() + .milliseconds(50)) == .success else { return }

        time += dt
        lastDt = dt
        let aspect = Float(width) / Float(height)
        simulation.update(dt: dt, aspect: aspect)
        world.keepClockCornerClear = clockEnabled
        world.update(dt: dt, aspect: aspect)

        let dropBuffer = dropBuffers[bufferIndex]
        let bokehBuffer = bokehBuffers[bufferIndex]
        let shapeBuffer = shapeBuffers[bufferIndex]
        let dropCount = simulation.write(
            into: dropBuffer.contents().bindMemory(to: GPUDrop.self, capacity: Self.maxDrops),
            capacity: Self.maxDrops)
        let lightCount = world.writeLights(
            into: bokehBuffer.contents().bindMemory(to: GPUBokeh.self, capacity: Self.maxLights),
            capacity: Self.maxLights)
        let shapeCount = world.writeShapes(
            into: shapeBuffer.contents().bindMemory(to: GPUShape.self, capacity: Self.maxShapes),
            capacity: Self.maxShapes)
        let opaqueCount = world.opaqueShapeCount
        var spriteCount = 0
        if let trees {
            spriteCount = trees.write(
                into: spriteBuffers[bufferIndex].contents().bindMemory(to: GPUSprite.self, capacity: TreeField.maxSprites),
                capacity: TreeField.maxSprites)
        }

        var u = RainUniforms(
            a: SIMD4(aspect, time, dt, needsFogInit ? 1 : 0),
            b: SIMD4(Float(width), Float(height), Float(waterTex.width), Float(waterTex.height)),
            c: SIMD4(photoAspect, hasPhoto ? 1 : 0, 0.8, 0.11),
            d: SIMD4(16.0, 7.0, trees == nil ? 1.0 : TreeField.fogStrength, seed),
            e: world.sceneParams,
            f: .zero,
            k: .zero,
            g: .zero,
            h: .zero,
            m: scene.shaderParams,
            n: trees?.treeParams ?? .zero,
            l0: .zero, l1: .zero, lc: .zero)
        if let trees { (u.l0, u.l1, u.lc) = trees.lampParams }
        let cam = cameraPosition()
        let street = -cam * Self.streetShift
        let pane = -cam * Self.glassShift
        // among trees the bokeh layer holds highlights in the foliage, which drift with it
        let lights = trees == nil ? -cam * Self.bokehShift : cam * Self.foliageShift
        u.f = SIMD4(street.x, street.y, lights.x * aspect, lights.y)
        // Each layer is zoomed just enough that its edges never come into view
        u.k = SIMD4(pane.x, pane.y, 1 + 2.2 * Self.glassShift, 1 + 2.2 * Self.streetShift)
        needsFogInit = false
        let uSize = MemoryLayout<RainUniforms>.stride

        guard let drawable = layer.nextDrawable(), let cb = queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let semaphore = inFlight
        let timing = gpuTiming
        cb.addCompletedHandler { done in
            let t = done.gpuEndTime - done.gpuStartTime
            if t > 0 && t < 1 { timing.add(t) }
            semaphore.signal()
        }

        // 0. Neon clock (re-rasterised only when the displayed time changes)
        var clockTextures: [MTLTexture] = []
        if clockEnabled {
            let sign = clock.update(dt: dt, aspect: aspect, commandBuffer: cb)
            u.g = sign.region
            u.h = SIMD4(sign.level, 1, 0, 0)
            u.lc.w = Float(NeonClock.padding)       // for the clock's reflection among trees
            clockTextures = clock.textures
        }

        u.h.z = heavyRain ? 1 : 0
        // seen at a slant, drops on a raked windscreen look squashed top to bottom
        u.h.w = scene == .traffic ? 1 - 0.55 * Self.windscreenIncline : 1

        // 0b. Neon tubes, panels and water streaks, then their three blurs
        var shapeLayers: [MTLTexture] = [blank, blank, blank]
        if shapeCount > 0, let shapesTex, let shapesSharp, let shapesQuarter, let shapesSoft,
           let shapesEighth, let shapesHaze, let blurSharp, let blurSoft, let blurHaze {
            if let enc = beginPass(cb, shapesTex, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)) {
                enc.setVertexBuffer(shapeBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.setFragmentBytes(&u, length: uSize, index: 0)
                // opaque shapes first (far to near), then whatever glows on top of them
                let opaque = scene.opaqueShapes ? shapeCount : min(opaqueCount, shapeCount)
                if opaque > 0 {
                    enc.setRenderPipelineState(facadePipeline)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: opaque)
                }
                if shapeCount > opaque {
                    enc.setRenderPipelineState(shapePipeline)
                    enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4,
                                       instanceCount: shapeCount - opaque, baseInstance: opaque)
                }
                enc.endEncoding()
            }
            blurSharp.encode(commandBuffer: cb, sourceTexture: shapesTex, destinationTexture: shapesSharp)
            scaler.encode(commandBuffer: cb, sourceTexture: shapesTex, destinationTexture: shapesQuarter)
            blurSoft.encode(commandBuffer: cb, sourceTexture: shapesQuarter, destinationTexture: shapesSoft)
            scaler.encode(commandBuffer: cb, sourceTexture: shapesQuarter, destinationTexture: shapesEighth)
            blurHaze.encode(commandBuffer: cb, sourceTexture: shapesEighth, destinationTexture: shapesHaze)
            shapeLayers = [shapesSharp, shapesSoft, shapesHaze]
        }

        // 1. Scene behind the glass
        if let enc = beginPass(cb, sceneTex, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)) {
            enc.setRenderPipelineState(scenePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.setFragmentTexture(photo, index: 0)
            for i in 0..<4 {
                enc.setFragmentTexture(i < clockTextures.count ? clockTextures[i] : blank, index: 1 + i)
            }
            for i in 0..<3 { enc.setFragmentTexture(shapeLayers[i], index: 5 + i) }
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            if spriteCount > 0 {
                enc.setRenderPipelineState(spritePipeline)
                enc.setVertexBuffer(spriteBuffers[bufferIndex], offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: spriteCount)
            }
            if lightCount > 0 {
                enc.setRenderPipelineState(bokehPipeline)
                enc.setVertexBuffer(bokehBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lightCount)
            }
            enc.endEncoding()
        }

        // 1b. The other scenes are nothing but out-of-focus lights; the trees get their defocus here
        var viewTex = sceneTex
        if let defocus, let softTex {
            defocus.encode(commandBuffer: cb, sourceTexture: sceneTex, destinationTexture: softTex)
            viewTex = softTex
        }

        // 2. Heavy blur for the condensation layer
        scaler.encode(commandBuffer: cb, sourceTexture: viewTex, destinationTexture: smallTex)
        gaussian.encode(commandBuffer: cb, sourceTexture: smallTex, destinationTexture: blurTex)

        // 3. Water height field
        if let enc = beginPass(cb, waterTex, clear: MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)) {
            if dropCount > 0 {
                enc.setRenderPipelineState(dropPipeline)
                enc.setVertexBuffer(dropBuffer, offset: 0, index: 0)
                enc.setVertexBytes(&u, length: uSize, index: 1)
                enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: dropCount)
            }
            enc.endEncoding()
        }

        // 4. Condensation / wetness memory
        let fogSrc = fogTex[fogIndex]
        let fogDst = fogTex[1 - fogIndex]
        fogIndex = 1 - fogIndex
        if let enc = beginPass(cb, fogDst, clear: nil) {
            enc.setRenderPipelineState(fogPipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.setFragmentTexture(fogSrc, index: 0)
            enc.setFragmentTexture(waterTex, index: 1)
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        // 4b. The pane's static noise, once per drawable size
        if needsPaneBake, let paneTex, let enc = beginPass(cb, paneTex, clear: nil) {
            enc.setRenderPipelineState(panePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
            needsPaneBake = false
        }

        // 5. Composite to screen
        if let enc = beginPass(cb, drawable.texture, clear: nil) {
            enc.setRenderPipelineState(compositePipeline)
            enc.setFragmentBytes(&u, length: uSize, index: 0)
            enc.setFragmentTexture(viewTex, index: 0)
            enc.setFragmentTexture(blurTex, index: 1)
            enc.setFragmentTexture(waterTex, index: 2)
            enc.setFragmentTexture(fogDst, index: 3)
            enc.setFragmentTexture(paneTex ?? blank, index: 4)
            // among trees the clock is a reflection in the pane, added here (paneReflection)
            for i in 0..<3 {
                enc.setFragmentTexture(i < clockTextures.count ? clockTextures[i] : blank, index: 5 + i)
            }
            enc.setFragmentSamplerState(sampler, index: 0)
            enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            enc.endEncoding()
        }

        cb.present(drawable)
        cb.commit()
        bufferIndex = (bufferIndex + 1) % Self.framesInFlight
    }

    /// Smooth, never-repeating drift in −1…1, like a camera held by a calm hand.
    private func cameraPosition() -> SIMD2<Float> {
        // easing the drift in and out, so switching the option never makes the picture jump
        drift += ((stillCamera ? 0 : 1) - drift) * min(1, lastDt * 1.5)
        let t = time
        let p = cameraPhase
        let x = 0.6 * sin(t * 0.31 + p.x) + 0.4 * sin(t * 0.19 + p.y)
        let y = 0.55 * sin(t * 0.23 + p.z) + 0.3 * sin(t * 0.13 + p.w)
        return SIMD2(x, y * 0.7) * drift
    }

    // MARK: - Resources

    private func beginPass(_ cb: MTLCommandBuffer, _ texture: MTLTexture, clear: MTLClearColor?) -> MTLRenderCommandEncoder? {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = texture
        if let clear {
            rp.colorAttachments[0].loadAction = .clear
            rp.colorAttachments[0].clearColor = clear
        } else {
            rp.colorAttachments[0].loadAction = .dontCare
        }
        rp.colorAttachments[0].storeAction = .store
        return cb.makeRenderCommandEncoder(descriptor: rp)
    }

    private func ensureTextures(width: Int, height: Int) {
        guard width != textureSize.width || height != textureSize.height else { return }
        textureSize = (width, height)
        gpuTiming.reset()                  // a new size: measure afresh

        let hw = max(1, width / 2), hh = max(1, height / 2)
        let sw = max(1, width / 6), sh = max(1, height / 6)

        sceneTex = makeTexture(.rgba16Float, hw, hh, [.renderTarget, .shaderRead])
        if trees != nil {
            softTex = makeTexture(.rgba16Float, hw, hh, [.shaderRead, .shaderWrite])
            let d = MPSImageGaussianBlur(device: device, sigma: max(1.0, Float(hh) * TreeField.defocus))
            d.edgeMode = .clamp
            defocus = d
        }
        smallTex = makeTexture(.rgba16Float, sw, sh, [.shaderRead, .shaderWrite])
        blurTex = makeTexture(.rgba16Float, sw, sh, [.shaderRead, .shaderWrite])
        waterTex = makeTexture(.rg16Float, hw, hh, [.renderTarget, .shaderRead])
        paneTex = makeTexture(.rgba16Float, hw, hh, [.renderTarget, .shaderRead])
        needsPaneBake = true
        fogTex = [makeTexture(.rg16Float, hw, hh, [.renderTarget, .shaderRead]),
                  makeTexture(.rg16Float, hw, hh, [.renderTarget, .shaderRead])].compactMap { $0 }
        fogIndex = 0
        needsFogInit = true

        let g = MPSImageGaussianBlur(device: device, sigma: max(2.0, Float(sh) * 0.03))
        g.edgeMode = .clamp
        gaussian = g

        // shape layer (River, Tokyo): sharp ½, soft ¼, haze ⅛ resolution
        let qw = max(1, width / 4), qh = max(1, height / 4)
        let ew = max(1, width / 8), eh = max(1, height / 8)
        shapesTex = makeTexture(.rgba16Float, hw, hh, [.renderTarget, .shaderRead])
        shapesSharp = makeTexture(.rgba16Float, hw, hh, [.shaderRead, .shaderWrite])
        shapesQuarter = makeTexture(.rgba16Float, qw, qh, [.shaderRead, .shaderWrite])
        shapesSoft = makeTexture(.rgba16Float, qw, qh, [.shaderRead, .shaderWrite])
        shapesEighth = makeTexture(.rgba16Float, ew, eh, [.shaderRead, .shaderWrite])
        shapesHaze = makeTexture(.rgba16Float, ew, eh, [.shaderRead, .shaderWrite])
        func blur(_ sigma: Float) -> MPSImageGaussianBlur {
            let b = MPSImageGaussianBlur(device: device, sigma: max(0.8, sigma))
            b.edgeMode = .clamp
            return b
        }
        // radii as fractions of the screen height: 0.35 %, 1.2 %, 6 %
        blurSharp = blur(Float(hh) * 0.0035)
        blurSoft = blur(Float(qh) * 0.012)
        blurHaze = blur(Float(eh) * 0.06)
    }

    private func makeTexture(_ format: MTLPixelFormat, _ w: Int, _ h: Int, _ usage: MTLTextureUsage) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
        d.usage = usage
        d.storageMode = .private
        return device.makeTexture(descriptor: d)
    }

    private static func pipeline(_ device: MTLDevice, _ lib: MTLLibrary, _ v: String, _ f: String,
                                 _ format: MTLPixelFormat, additive: Bool, over: Bool = false) throws -> MTLRenderPipelineState {
        guard let vf = lib.makeFunction(name: v) else { throw RendererError.missingFunction(v) }
        guard let ff = lib.makeFunction(name: f) else { throw RendererError.missingFunction(f) }
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = vf
        d.fragmentFunction = ff
        d.colorAttachments[0].pixelFormat = format
        if additive || over, let ca = d.colorAttachments[0] {
            // `over`: premultiplied colour laid over what is there (the trees' sprites)
            let destination: MTLBlendFactor = over ? .oneMinusSourceAlpha : .one
            ca.isBlendingEnabled = true
            ca.rgbBlendOperation = .add
            ca.alphaBlendOperation = .add
            ca.sourceRGBBlendFactor = .one
            ca.destinationRGBBlendFactor = destination
            ca.sourceAlphaBlendFactor = .one
            ca.destinationAlphaBlendFactor = destination
        }
        return try device.makeRenderPipelineState(descriptor: d)
    }

    /// Picks a random `background*.(heic|jpg|jpeg|png)` from the .saver bundle
    /// (e.g. background.jpg, background-2.jpg, background_oslo.heic…).
    private static func loadPhoto(device: MTLDevice, bundle: Bundle, seed: UInt64) -> MTLTexture? {
        let loader = MTKTextureLoader(device: device)
        let options: [MTKTextureLoader.Option: Any] = [
            .SRGB: true,
            .generateMipmaps: true,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue)
        ]
        var candidates: [URL] = []
        for ext in ["heic", "jpg", "jpeg", "png"] {
            candidates += (bundle.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [])
                .filter { $0.lastPathComponent.lowercased().hasPrefix("background") }
        }
        // the same pick on every display of one activation
        candidates.sort { $0.lastPathComponent < $1.lastPathComponent }
        if !candidates.isEmpty {
            let start = Int(seed % UInt64(candidates.count))
            candidates = Array(candidates[start...] + candidates[..<start])
        }
        for url in candidates {
            do {
                return try loader.newTexture(URL: url, options: options)
            } catch {
                NSLog("RainGlass: cannot load \(url.lastPathComponent): \(error)")
            }
        }
        return nil
    }

    private static func placeholderTexture(device: MTLDevice) -> MTLTexture? {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        d.usage = .shaderRead
        guard let t = device.makeTexture(descriptor: d) else { return nil }
        var px: [UInt8] = [0, 0, 0, 255]
        t.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: &px, bytesPerRow: 4)
        return t
    }
}

/// A smoothed GPU frame time, written from Metal's completion handlers (another thread)
/// and read on the main thread.
final class GPUTiming: @unchecked Sendable {
    private let lock = NSLock()
    private var smoothed: Double = 0

    var value: Double { lock.lock(); defer { lock.unlock() }; return smoothed }

    func add(_ t: Double) {
        lock.lock()
        smoothed = smoothed == 0 ? t : smoothed + (t - smoothed) * 0.1
        lock.unlock()
    }

    func reset() { lock.lock(); smoothed = 0; lock.unlock() }
}
