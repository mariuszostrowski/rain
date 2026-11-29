//
//  TreeField.swift
//  rain
//
//  Trees close to the window on a rainy day, swaying in the breeze.
//  Every tree is a branching skeleton. Each limb is a damped spring that the
//  gusts push against, so heavy wood leans and rocks slowly while the twigs
//  whip about. The trees near the glass carry individual leaves, oval on some
//  and five-pointed like maple or sweetgum on others, that stream and flutter
//  in the wind; the row in the distance is only clumps of foliage.
//  Everything is emitted as soft-edged sprites, because the camera is focused
//  on the glass. Summer and autumn differ in leaf colour, in how much foliage
//  is left, in the leaves coming down and in those lying under the trees.
//

import Foundation
import simd

final class TreeField {

    static let maxSprites = 131_072
    /// Daylight scatters far more in the mist than street lights do, so the
    /// condensation is kept a little thinner than at night.
    static let fogStrength: Float = 0.9
    /// Blur applied to the whole scene, as a fraction of its height. The camera is focused
    /// on the glass, so nothing outside is sharp; leaves stay recognisable, not crisp.
    static let defocus: Float = 0.0030

    // Sprite kinds, matching spriteFragment in Shaders.metal
    private static let clumpKind: Float = 0
    private static let ovalLeafKind: Float = 1
    private static let barkKind: Float = 2
    private static let palmateLeafKind: Float = 3
    private static let lightKind: Float = 4         // seed 1: a lamp's disc, 0: its glow in the air
    /// Half-width of a palmate leaf's sprite over its length; its side lobes reach this far.
    private static let palmateSpan: Float = 0.66

    private struct Node {
        var parent: Int             // -1 for the trunk
        var attach: Float           // where along the parent it grows from (0…1)
        var restAngle: Float        // relative to the parent
        var length: Float
        var r0: Float, r1: Float
        var flex: Float             // bend in a steady full wind, radians
        var omega: Float            // natural frequency, rad/s: thick wood is slow
        var freq: Float, phase: Float
        // motion, integrated every frame
        var bend: Float = 0
        var velocity: Float = 0
        var wind: Float = 0         // wind felt here
        var angle: Float = 0        // from straight up, clockwise
        var start = SIMD2<Float>(0, 0)
        var end = SIMD2<Float>(0, 0)
    }

    private struct Leaf {
        var node: Int
        var along: Float            // where on the twig it sits
        var across: Float           // clumps: offset beside the twig
        var turn: Float             // leaves: angle to the twig
        var length: Float           // leaves: stalk to tip; 0 marks a clump
        var radius: Float           // half-width
        var axis: SIMD2<Float>      // clumps: half-extent, in the twig's frame
        var color: SIMD3<Float>
        var rate: Float, phase: Float
        var depth: Float            // 0 back … 1 front
    }

    private struct Tree {
        var base: SIMD2<Float>
        var nodes: [Node] = []
        var leaves: [Leaf] = []     // back to front
        var backCount = 0           // foliage drawn behind the branches
        var litter: [GPUSprite] = []    // on the ground behind the trunk: its shadow, fallen leaves
        var apron: [GPUSprite] = []     // in front of the foot of the trunk: grass, fallen leaves
        var rooted: Bool
        var bark: SIMD3<Float>
        var parallax: Float
        var softness: Float
        var seed: Float
        var leafKind: Float
    }

    /// A chink of sky between the leaves or a wet leaf catching the light: out of focus
    /// it becomes a soft disc, like the lights of the street scene.
    private struct Glint {
        var tree: Int, node: Int
        var offset: SIMD2<Float>
        var radius: Float, power: Float
        var color: SIMD3<Float>
        var rate: Float, phase: Float, seed: Float
    }

    private struct Lamp {
        var head: SIMD2<Float>, foot: SIMD2<Float>
        var color: SIMD3<Float>
        var power: Float
    }

    /// Rain is only seen where it falls through lamplight.
    private struct Streak {
        var lamp: Int
        var dx: Float               // sideways from the lamp
        var phase: Float, speed: Float
        var length: Float, radius: Float, gain: Float
        var front: Bool             // nearer than the trees by the window
    }

    /// A bank of mist lying between the distant row and the nearer trees.
    private struct Mist {
        var x: Float, y: Float
        var halfWidth: Float, radius: Float
        var opacity: Float, drift: Float
    }

    private struct FallingLeaf {
        var p: SIMD2<Float>
        var speed: Float, length: Float
        var rate: Float, phase: Float
        var color: SIMD3<Float>
        var palmate: Bool
    }

    private struct Species {
        var spread: Float           // angle of side limbs
        var lengthRatio: Float
        var lean: Float
        var density: Float          // share of foliage still on the tree
        var palmate: Bool           // five-pointed leaves instead of oval ones
        var slender: Float          // oval leaves: half-width over length
        var leafA: SIMD3<Float>, leafB: SIMD3<Float>
        var bark: SIMD3<Float>
    }

    /// How a tree is placed and how much of it is worth drawing.
    private struct Style {
        var size: Float
        var levels: Int
        var haze: Float
        var parallax: Float
        var softness: Float
        var leafLength: Float = 0   // 0: foliage as clumps only
        var leavesPerTwig: Int
        var palmate: Bool? = nil        // nil: either
        var startAngle: Float? = nil    // boughs reaching in from outside the frame
        var maxAngle: Float = 1.75      // limbs do not grow further round than this
        var girth: Float = 1            // thickness of the wood, relative to a whole tree
        var rooted = true               // stands on the ground in view
    }

    private static let summerLeaves: [SIMD3<Float>] = [
        SIMD3(0.050, 0.120, 0.030), SIMD3(0.075, 0.165, 0.035), SIMD3(0.130, 0.215, 0.040),
        SIMD3(0.040, 0.110, 0.055), SIMD3(0.095, 0.180, 0.030)
    ]
    private static let autumnLeaves: [SIMD3<Float>] = [
        SIMD3(0.560, 0.330, 0.035), SIMD3(0.520, 0.180, 0.025), SIMD3(0.380, 0.055, 0.030),
        SIMD3(0.250, 0.100, 0.035), SIMD3(0.420, 0.300, 0.045), SIMD3(0.160, 0.190, 0.040),
        SIMD3(0.230, 0.030, 0.045)
    ]
    // Overcast glow at the horizon, cool or warm; same values as the backdrop in Shaders.metal
    private static let skyCool = SIMD3<Float>(0.300, 0.320, 0.345)
    private static let skyWarm = SIMD3<Float>(0.360, 0.320, 0.270)
    private static let windowGlow = SIMD3<Float>(1.0, 0.78, 0.50)   // as in Shaders.metal
    private static let barks: [SIMD3<Float>] = [
        SIMD3(0.040, 0.032, 0.026), SIMD3(0.055, 0.049, 0.044), SIMD3(0.030, 0.027, 0.025)
    ]

    private let season: Season
    private let detail: Float
    private let settings: RainSettings
    private var rng: RandomGenerator
    private var trees: [Tree] = []
    private var falling: [FallingLeaf] = []
    private var glints: [Glint] = []
    private var lamps: [Lamp] = []
    private var streaks: [Streak] = []
    private var mist: [Mist] = []
    private var windows: [SIMD4<Float>] = []    // x, y, radius, brightness
    private var lampLayer = 0                   // lamps are drawn before this tree
    private var sprites: [GPUSprite] = []
    private var aspect: Float = 0
    private var time: Float = 0

    // Randomised per session in build()
    private var horizon: Float = 0.65
    private var tint: Float = 0
    private var backdropSeed: Float = 0
    private var daylight: Float = 1
    private var softness: Float = 0.004
    private var nearLightX: Float = 0
    private var windDir: Float = 1
    private var windPhase = SIMD3<Float>(0, 0, 0)

    /// Keeps the top-right corner free of highlights (for the neon clock).
    var keepClockCornerClear = false

    /// -, horizon, warm tint, backdrop seed — for the procedural park.
    var sceneParams: SIMD4<Float> { SIMD4(0, horizon, tint, backdropSeed) }
    /// Lamps for the backdrop: foot x, foot y, power, - (two of them), and their colour.
    var lampParams: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        func foot(_ i: Int) -> SIMD4<Float> {
            i < lamps.count ? SIMD4(lamps[i].foot.x, lamps[i].foot.y, lamps[i].power, 0) : .zero
        }
        let c = lamps.first?.color ?? .zero
        var first = foot(0), second = foot(1)
        first.w = nearLightX
        second.w = settings.windowLight
        return (first, second, SIMD4(c.x, c.y, c.z, 0))
    }
    /// scene = trees, autumn, daylight, wind direction
    var modeParams: SIMD4<Float> { SIMD4(1, season == .autumn ? 1 : 0, daylight, windDir) }

    init(seed: UInt64, settings: RainSettings, detail: Float) {
        self.rng = RandomGenerator(seed: seed)
        self.season = settings.season
        self.detail = detail
        self.settings = settings
        sprites.reserveCapacity(Self.maxSprites)
    }

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            build()
        }
        time += dt
        for t in trees.indices { sway(&trees[t], dt: dt) }
        updateFalling(dt: dt)
        emitAll()
    }

    /// The highlights, for the bokeh pass. They ride on the twigs and come and go as
    /// the foliage moves across them, faster when the wind is up.
    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        var n = 0
        for g in glints where n < capacity {
            let node = trees[g.tree].nodes[g.node]
            let w = min(node.wind, 1.5)
            var flicker = 0.5 + 0.5 * sin(time * g.rate * (0.6 + 0.8 * w) + g.phase)
            flicker *= 0.6 + 0.4 * sin(time * g.rate * 2.7 + g.phase * 1.9)
            let intensity = g.power * daylight * flicker * flicker * 2.2
            guard intensity > 0.004 else { continue }
            let c = node.end + g.offset
            if keepClockCornerClear && c.x > aspect - 0.62 && c.y < 0.33 { continue }
            p[n] = GPUBokeh(a: SIMD4(c.x, c.y, g.radius, intensity),
                            b: SIMD4(g.color.x, g.color.y, g.color.z, g.seed))
            n += 1
        }
        return n
    }

    func write(into p: UnsafeMutablePointer<GPUSprite>, capacity: Int) -> Int {
        let n = min(capacity, sprites.count)
        sprites.withUnsafeBufferPointer { src in
            if n > 0, let base = src.baseAddress { p.update(from: base, count: n) }
        }
        return n
    }

    // MARK: - Wind

    /// The breeze at a point: long lulls and gusts that roll across the scene in the
    /// direction of the wind, with turbulence riding on top so that neighbouring
    /// limbs are never pushed quite alike. 0 is still air, 1 a strong gust.
    private func wind(at p: SIMD2<Float>) -> Float {
        let u = p.x * windDir
        var g: Float = 0.45
        g += 0.28 * sin(time * 0.21 - u * 0.8 + windPhase.x)
        g += 0.20 * sin(time * 0.53 - u * 1.9 + windPhase.y)
        g += 0.12 * sin(time * 1.17 - u * 3.3 + windPhase.z)
        g = max(g, 0.05)
        let strength = 0.08 + 1.25 * g * g
        var turbulence: Float = 0.30 * sin(time * 2.9 - u * 7.0 + p.y * 5.0 + windPhase.y)
        turbulence += 0.22 * sin(time * 4.7 - u * 12.0 - p.y * 9.0 + windPhase.x)
        turbulence += 0.14 * sin(time * 7.3 - u * 19.0 + p.y * 15.0 + windPhase.z)
        return strength * (1 + turbulence)
    }

    // MARK: - Lamplight

    /// Light from the lamps arriving at a point, falling off quickly with distance.
    private func lamplight(at p: SIMD2<Float>) -> SIMD3<Float> {
        var sum = SIMD3<Float>(0, 0, 0)
        for lamp in lamps {
            let d = (p - lamp.head) / 0.14
            let f = 1 / (1 + simd_dot(d, d))
            sum += lamp.color * (lamp.power * f * f)
        }
        return sum
    }

    /// Light spilling out of the window we are looking through. It reaches what is close
    /// (`nearness` 0 far … 1 at the glass) and low in the view, and little else.
    private func windowLight(at p: SIMD2<Float>, nearness: Float) -> SIMD3<Float> {
        let d = (p - SIMD2(nearLightX, 1.15)) / 0.80
        let f = 1 / (1 + simd_dot(d, d))
        return Self.windowGlow * (settings.windowLight * f * f * nearness * nearness.squareRoot())
    }

    /// A surface of the given colour with the lamplight and the light from the window
    /// added. Leaves pass light as well as reflect it, so they glow in their own colour
    /// whichever side the light is on.
    private func lit(_ color: SIMD3<Float>, at p: SIMD2<Float>, gain: Float, nearness: Float) -> SIMD3<Float> {
        let peak = max(max(color.x, color.y), max(color.z, 1e-4))
        let light = lamplight(at: p) * gain + windowLight(at: p, nearness: nearness) * 0.08
        return color + (color / peak) * light
    }

    // MARK: - Scene setup

    /// Same overcast glow as the horizon of the backdrop in Shaders.metal.
    private var hazeColor: SIMD3<Float> {
        return (Self.skyCool + (Self.skyWarm - Self.skyCool) * tint) * 0.80 * daylight
    }

    private func build() {
        trees.removeAll()
        falling.removeAll()
        glints.removeAll()
        lamps.removeAll()
        streaks.removeAll()
        mist.removeAll()
        windows.removeAll()

        // A different stand of trees and a different sky every time the saver starts
        horizon = rng.range(0.60, 0.70)
        tint = rng.chance(0.35) ? rng.range(0.5, 1.0) : rng.range(0.0, 0.25)
        backdropSeed = rng.range(0, 100)
        daylight = rng.range(0.15, 0.195) * (season == .autumn ? 0.84 : 1)   // bright leaves need less light
        daylight *= settings.daylight
        nearLightX = aspect * rng.range(0.25, 0.75)
        softness = rng.range(0.0040, 0.0054)
        windDir = rng.chance(0.5) ? 1 : -1
        windPhase = SIMD3(rng.range(0, 6.283), rng.range(0, 6.283), rng.range(0, 6.283))
        // crowded crowns hide one another, so each tree gets by with fewer leaves
        let detail = self.detail * min(1, 1.15 / settings.density)
        func perTwig(_ n: Int) -> Int { max(2, Int((Float(n) * detail).rounded())) }

        // The trees just outside the window, crowns filling the upper part of the view.
        // Oval-leaved and maple-leaved trees alternate, so both kinds are always there.
        // Some stand a little further back and look smaller.
        let density = settings.density
        let count = min(max(Int((3.0 + rng.unit()) * density), 1), 7)
        let firstPalmate = rng.chance(0.5)
        var near: [(base: SIMD2<Float>, style: Style)] = []
        for i in 0..<count {
            let slot = (Float(i) + rng.range(0.2, 0.8)) / Float(count)
            let back = i % 2 == 1 ? rng.range(0.3, 1.0) : rng.range(0.0, 0.3)   // 0 by the window
            let size = rng.range(1.15, 1.45) * (1 - 0.28 * back)
            let palmate = (i % 2 == 0) == firstPalmate
            near.append((SIMD2(aspect * (0.04 + 0.92 * slot), rng.range(0.92, 1.0) - 0.11 * back),
                         Style(size: size, levels: 7, haze: rng.range(0.03, 0.08),
                               parallax: 0.6, softness: softness,
                               leafLength: size * (palmate ? 0.026 : 0.021),
                               leavesPerTwig: perTwig(palmate ? 5 : 7), palmate: palmate)))
        }

        // Lamps along a walk further back, already lit on a day this dark. They stand in
        // the gaps between the near trunks and decide how everything around them is lit,
        // so they are placed before any tree is grown.
        var gaps: [Float] = []
        let trunks = ([0] + near.map(\.base.x).sorted() + [aspect])
        var widest: [(width: Float, middle: Float)] = []
        for i in 1..<trunks.count {
            widest.append((trunks[i] - trunks[i - 1], (trunks[i] + trunks[i - 1]) * 0.5))
        }
        for gap in widest.sorted(by: { $0.width > $1.width }).prefix(3) {
            gaps.append(gap.middle + rng.range(-0.25, 0.25) * gap.width)
        }
        let warm = rng.chance(0.6) ? SIMD3<Float>(1.0, 0.60, 0.26) : SIMD3<Float>(1.0, 0.80, 0.56)
        for _ in 0..<min(gaps.count, 1 + (rng.chance(0.5) ? 1 : 0)) {
            let x = gaps.remove(at: Int(rng.unit() * Float(gaps.count)) % gaps.count)
            let foot = SIMD2(x, horizon + rng.range(0.09, 0.15))
            lamps.append(Lamp(head: foot - SIMD2(0, rng.range(0.27, 0.34)), foot: foot,
                              color: warm * rng.range(0.9, 1.05), power: rng.range(0.8, 1.2) * settings.lamps))
        }
        for i in lamps.indices {
            for _ in 0..<Int(260 * detail) {
                let front = rng.chance(0.35)
                streaks.append(Streak(lamp: i, dx: rng.range(-0.30, 0.30),
                                      phase: rng.unit(), speed: rng.range(0.9, 1.7) * (front ? 1.3 : 1),
                                      length: rng.range(0.025, 0.055) * (front ? 1.4 : 1),
                                      radius: rng.range(0.0004, 0.0007),
                                      gain: rng.range(0.25, 1.0), front: front))
            }
        }
        // mist hanging over the grass and drifting through the trunks further back
        for _ in 0..<8 {
            let low = rng.chance(0.5)
            mist.append(Mist(x: rng.range(0, aspect),
                             y: horizon + (low ? rng.range(0.0, 0.06) : rng.range(-0.22, -0.03)),
                             halfWidth: rng.range(0.25, 0.60), radius: low ? rng.range(0.025, 0.05) : rng.range(0.05, 0.10),
                             opacity: low ? rng.range(0.16, 0.28) : rng.range(0.08, 0.17),
                             drift: rng.range(0.004, 0.012)))
        }
        // and a few windows of houses beyond the trees
        for _ in 0..<Int(rng.range(2, 6.99)) {
            windows.append(SIMD4(rng.range(0, aspect), horizon - rng.range(0.004, 0.035),
                                 rng.range(0.006, 0.010), rng.range(0.35, 1.0)))
        }

        // A row in the distance, hazy and too far away to show single leaves
        var x = rng.range(-0.10, 0.10)
        while x < aspect + 0.1 {
            trees.append(makeTree(base: SIMD2(x, horizon + rng.range(0.015, 0.05)),
                                  Style(size: rng.range(0.27, 0.40), levels: 5, haze: rng.range(0.30, 0.42),
                                        parallax: 0.1, softness: softness * 2, leavesPerTwig: perTwig(4))))
            x += rng.range(0.15, 0.32) / density
        }

        // Between that row and the trees by the window, a scatter of trees at middle distance
        for _ in 0..<Int((2.0 + rng.unit() * 1.5) * density) {
            let size = rng.range(0.55, 0.80)
            let palmate = rng.chance(0.5)
            trees.append(makeTree(base: SIMD2(rng.range(0, aspect), horizon + rng.range(0.07, 0.17)),
                                  Style(size: size, levels: 6, haze: rng.range(0.14, 0.22),
                                        parallax: 0.3, softness: softness * 1.4,
                                        leafLength: size * (palmate ? 0.028 : 0.023),
                                        leavesPerTwig: perTwig(palmate ? 3 : 4), palmate: palmate)))
        }
        lampLayer = trees.count

        // the near tree standing furthest back is drawn first
        for tree in near.sorted(by: { $0.base.y < $1.base.y }) {
            trees.append(makeTree(base: tree.base, tree.style))
        }

        // A bough reaching in from beside the window, nearest of all
        if rng.chance(0.85) {
            let fromLeft = rng.chance(0.5)
            let angle = (fromLeft ? 1 : -1) * rng.range(1.55, 1.95)
            let palmate = rng.chance(0.5)
            trees.append(makeTree(base: SIMD2(fromLeft ? -0.06 : aspect + 0.06, rng.range(-0.04, 0.22)),
                                  Style(size: rng.range(0.85, 1.1), levels: 5, haze: 0,
                                        parallax: 1.0, softness: softness * 0.85,
                                        leafLength: rng.range(0.046, 0.058) * (palmate ? 1.2 : 1),
                                        leavesPerTwig: perTwig(palmate ? 6 : 8), palmate: palmate,
                                        startAngle: angle, maxAngle: 2.7, girth: 0.45, rooted: false)))
        }

        if season == .autumn {
            for _ in 0..<Int(rng.range(14, 30) * detail) {
                falling.append(newFallingLeaf(anywhere: true))
            }
        }

        // Highlights in the crowns: sky showing through, cool, or light caught by a leaf
        let sky = hazeColor / max(daylight, 1e-3)
        let disc = rng.range(0.020, 0.030)
        for t in trees.indices {
            let tree = trees[t]
            let near = tree.parallax > 0.3
            let twigs = tree.leaves.indices.filter { tree.leaves[$0].length > 0 || !near }
            guard !twigs.isEmpty else { continue }
            for _ in 0..<Int((near ? 34 : 5) * max(detail, 0.6)) {
                let leaf = tree.leaves[twigs[Int(rng.unit() * Float(twigs.count)) % twigs.count]]
                let lit = rng.chance(0.55)
                let hue = leaf.color / max(max(leaf.color.x, leaf.color.y), max(leaf.color.z, 1e-4))
                glints.append(Glint(tree: t, node: leaf.node,
                                    offset: SIMD2(rng.range(-1, 1), rng.range(-1, 1)) * disc,
                                    radius: disc * (near ? rng.range(0.7, 1.25) : rng.range(0.35, 0.55)),
                                    power: (near ? 1 : 0.45) * rng.range(0.05, 0.14),
                                    color: lit ? hue : sky,
                                    rate: rng.range(0.5, 1.6), phase: rng.range(0, 6.283), seed: rng.unit()))
            }
        }

        // let the trees settle into the wind before the first frame
        for _ in 0..<90 {
            time += 1.0 / 30.0
            for t in trees.indices { sway(&trees[t], dt: 1.0 / 30.0) }
        }
    }

    private func makeSpecies(palmate: Bool?) -> Species {
        let palette = season == .autumn ? Self.autumnLeaves : Self.summerLeaves
        let a = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        let b = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        return Species(spread: rng.range(0.42, 0.80),
                       lengthRatio: rng.range(0.74, 0.82),
                       lean: rng.range(-0.09, 0.09),
                       density: season == .autumn ? rng.range(0.40, 1.0) : 1,
                       palmate: palmate ?? rng.chance(0.5),
                       slender: rng.range(0.24, 0.36),
                       leafA: a, leafB: b,
                       bark: Self.barks[Int(rng.unit() * Float(Self.barks.count)) % Self.barks.count])
    }

    private func direction(_ angle: Float) -> SIMD2<Float> { SIMD2(sin(angle), -cos(angle)) }
    private func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    private func makeTree(base: SIMD2<Float>, _ style: Style) -> Tree {
        let sp = makeSpecies(palmate: style.palmate)
        let fog = hazeColor
        let size = style.size
        var tree = Tree(base: base, rooted: style.rooted,
                        bark: mix(sp.bark * daylight, fog, style.haze * 0.5),   // wet bark stays dark
                        parallax: style.parallax, softness: style.softness, seed: rng.unit(),
                        leafKind: sp.palmate ? Self.palmateLeafKind : Self.ovalLeafKind)

        // Skeleton. Parents are always stored before their children.
        struct Bud {
            var parent: Int, attach: Float, rel: Float, absolute: Float
            var length: Float, radius: Float, level: Int
            var stem: Int   // trunk sections still to come before the first fork
        }
        let start = style.startAngle ?? sp.lean
        var buds = [Bud(parent: -1, attach: 1, rel: start, absolute: start,
                        length: size * 0.10, radius: size * 0.037 * style.girth, level: 0, stem: 2)]
        while let b = buds.popLast() {
            let tip = b.radius * (b.stem > 0 ? 0.90 : (b.level == 0 ? 0.78 : 0.70))
            let level = Float(b.level)
            tree.nodes.append(Node(parent: b.parent, attach: b.attach, restAngle: b.rel,
                                   length: b.length, r0: b.radius, r1: tip,
                                   flex: (b.level == 0 ? 0.004 : 0.0075) * pow(1.45, level),
                                   omega: 6.283 * 0.35 * pow(1.38, level) * rng.range(0.85, 1.15),
                                   freq: rng.range(0.9, 1.6) * (1 + 0.45 * level),
                                   phase: rng.range(0, 6.283)))
            let index = tree.nodes.count - 1

            // the trunk rises in a few sections, never quite straight
            if b.stem > 0 {
                let rel = rng.range(-0.07, 0.07)
                buds.append(Bud(parent: index, attach: 1, rel: rel, absolute: b.absolute + rel,
                                length: b.length, radius: tip, level: 0, stem: b.stem - 1))
                continue
            }
            guard b.level < style.levels, tree.nodes.count < 2600 else { continue }
            let reach = b.level == 0 ? b.length * 3 : b.length

            // the limb carries on, straightening towards the light
            let rel = rng.range(-0.28, 0.28) - b.absolute * 0.18
            buds.append(Bud(parent: index, attach: 1, rel: rel, absolute: b.absolute + rel,
                            length: reach * sp.lengthRatio * rng.range(0.90, 1.08),
                            radius: tip, level: b.level + 1, stem: 0))

            // side limbs on alternating sides
            let sides = b.level == 0 ? 2 + (rng.chance(0.5) ? 1 : 0) : (rng.chance(0.7) ? 2 : 1)
            var sign: Float = rng.chance(0.5) ? 1 : -1
            for _ in 0..<sides {
                let attach = b.level == 0 ? rng.range(0.25, 0.98) : rng.range(0.35, 0.95)
                var rel = sign * sp.spread * rng.range(0.7, 1.25)
                if abs(b.absolute + rel) > style.maxAngle { rel = -rel * 0.6 }
                let radiusHere = b.radius + (tip - b.radius) * attach
                buds.append(Bud(parent: index, attach: attach, rel: rel, absolute: b.absolute + rel,
                                length: reach * sp.lengthRatio * rng.range(0.70, 1.0),
                                radius: radiusHere * rng.range(0.50, 0.70), level: b.level + 1, stem: 0))
                sign = -sign
            }
        }

        // Foliage on the outer twigs: only thin wood carries leaves.
        sway(&tree, dt: 0)
        let twigLimit = size * style.girth * 0.030 * pow(0.70, Float(style.levels - 2)) * 1.05
        let clumpScale = pow(size, 0.6)
        var rest: [SIMD2<Float>] = []
        var bough: [SIMD2<Float>] = []   // x: height above the bough the leaf hangs on, y: its extent
        for (i, n) in tree.nodes.enumerated() where n.r0 <= twigLimit {
            var limb = n
            for _ in 0..<2 where limb.parent >= 0 { limb = tree.nodes[limb.parent] }
            let dir = direction(n.angle)
            let across = SIMD2(-dir.y, dir.x)
            let tone = rng.unit()   // leaves on one twig turn colour together

            if style.leafLength > 0 {
                // single leaves, set alternately along the twig and hanging a little
                var side: Float = rng.chance(0.5) ? 1 : -1
                for k in 0..<style.leavesPerTwig where rng.chance(sp.density) {
                    let along = (Float(k) + rng.range(0.2, 1.0)) / Float(style.leavesPerTwig)
                    var a = n.angle + side * rng.range(0.5, 1.3)
                    a = atan2(sin(a), cos(a))
                    a += ((a < 0 ? -Float.pi : Float.pi) - a) * rng.range(0.10, 0.50)
                    let length = style.leafLength * rng.range(0.75, 1.25)
                    let width = sp.palmate ? Self.palmateSpan : sp.slender * rng.range(0.85, 1.15)
                    let t = min(max(tone + rng.range(-0.3, 0.3), 0), 1)
                    tree.leaves.append(Leaf(node: i, along: n.length * along * 1.1, across: 0,
                                            turn: a - n.angle, length: length,
                                            radius: length * width,
                                            axis: .zero, color: mix(sp.leafA, sp.leafB, t),
                                            rate: rng.range(3.0, 7.5), phase: rng.range(0, 6.283),
                                            depth: rng.unit()))
                    var p = n.start + dir * (n.length * along * 1.1)
                p += direction(a) * (length * 0.5)
                    rest.append(p)
                    bough.append(SIMD2(limb.end.y - p.y, max(limb.length, 1e-4)))
                    side = -side
                }
            }

            // clumps: all there is to see of a distant tree, the shaded inside of a near one
            let clumps = style.leafLength > 0 ? 1 : style.leavesPerTwig
            for _ in 0..<clumps where rng.chance(sp.density) {
                let radius = clumpScale * rng.range(0.0065, 0.0135)
                let turn = rng.range(0, 3.1416)
                var leaf = Leaf(node: i, along: n.length * rng.range(0.15, 1.15),
                                across: n.length * rng.range(-0.55, 0.55), turn: 0, length: 0,
                                radius: radius,
                                axis: SIMD2(cos(turn), sin(turn)) * radius * rng.range(0.3, 1.3),
                                color: mix(sp.leafA, sp.leafB, rng.unit()),
                                rate: rng.range(2.0, 5.5), phase: rng.range(0, 6.283),
                                depth: rng.unit())
                if style.leafLength > 0 {
                    leaf.depth *= 0.3
                    leaf.color *= 0.45
                }
                tree.leaves.append(leaf)
                var p = n.start + dir * leaf.along
                p += across * leaf.across
                rest.append(p)
                bough.append(SIMD2(limb.end.y - p.y, max(limb.length, 1e-4)))
            }
        }

        // Light falls from the overcast sky: the top of the crown and the top of every
        // bough are bright, their undersides and the far side of the crown are in shade.
        // Some leaves are lit from behind, and a few wet ones catch the sky.
        let top = rest.map(\.y).min() ?? 0
        let bottom = rest.map(\.y).max() ?? 1
        let glowing = season == .autumn ? SIMD3<Float>(1.35, 1.25, 1.0) : SIMD3<Float>(1.45, 1.50, 0.85)
        for i in tree.leaves.indices {
            let h = (bottom - rest[i].y) / max(bottom - top, 1e-4)
            let up = min(max(bough[i].x / bough[i].y, -1), 1) * 0.5 + 0.5
            var light = 0.22 + 0.34 * h + 0.50 * up * up
            light *= 0.50 + 0.70 * tree.leaves[i].depth
            light *= rng.range(0.85, 1.15)
            if rng.chance(0.06) { light *= 1.5 }
            let jitter = SIMD3(rng.range(0.88, 1.12), rng.range(0.92, 1.08), rng.range(0.85, 1.15))
            var c = tree.leaves[i].color * jitter
            if tree.leaves[i].length > 0, rng.chance(0.18) { c *= glowing }
            let lamped = lit(c * light * daylight, at: rest[i], gain: 0.13 + 0.20 * tree.leaves[i].depth,
                             nearness: style.parallax)
            tree.leaves[i].color = mix(lamped, fog, style.haze)
        }
        tree.leaves.sort { $0.depth < $1.depth }
        tree.backCount = tree.leaves.firstIndex { $0.depth >= 0.35 } ?? tree.leaves.count

        if style.rooted {
            groundTree(&tree, sp, style)
        }
        return tree
    }

    /// The grass as the backdrop in Shaders.metal paints it at this height, on average.
    private func grassColor(at y: Float) -> SIMD3<Float> {
        let gy = min(max((y - horizon) / (1 - horizon), 0), 1)
        let summer = SIMD3<Float>(0.045, 0.085, 0.026), autumn = SIMD3<Float>(0.070, 0.072, 0.028)
        let grass = (season == .autumn ? autumn : summer) * (1 - 0.4 * gy)
        let glow = Self.skyCool + (Self.skyWarm - Self.skyCool) * tint
        return mix(grass, glow * 0.55, 0.55 * exp(-gy * 7)) * daylight
    }

    /// Plants the tree: a shadow where the trunk meets the ground, grass growing up in
    /// front of its foot, and in autumn a pool of what has already come down, thickest
    /// by the trunk. The barer the crown, the more of it there is.
    private func groundTree(_ tree: inout Tree, _ sp: Species, _ style: Style) {
        let fog = hazeColor
        let base = tree.base
        let trunk = style.size * 0.037 * style.girth
        let foot = trunk * 1.6                              // half-width of the flared foot
        let grass = grassColor(at: base.y)
        func clump(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, _ r0: Float, _ r1: Float,
                   _ soft: Float, _ opacity: Float, _ c: SIMD3<Float>) -> GPUSprite {
            GPUSprite(a: SIMD4(p0.x, p0.y, p1.x, p1.y), b: SIMD4(r0, r1, soft, opacity),
                      c: SIMD4(c.x, c.y, c.z, tree.parallax), d: SIMD4(Self.clumpKind, 0, 0, 0))
        }

        // under an overcast sky there is no cast shadow, only darkness gathering at the foot
        for k in 0..<2 {
            let s: Float = k == 0 ? 2.6 : 1.5
            tree.litter.append(clump(base + SIMD2(-foot * s, foot * 0.05), base + SIMD2(foot * s, foot * 0.05),
                                     foot * 0.30 * s, foot * 0.30 * s, foot * 0.5,
                                     0.32, grass * 0.25))
        }

        // roots running out from the foot before they go under
        if style.leafLength > 0 {
            var side: Float = rng.chance(0.5) ? 1 : -1
            for _ in 0..<Int(rng.range(3, 5.99)) {
                let reach = trunk * rng.range(1.3, 2.6)
                let from = base + SIMD2(side * trunk * rng.range(0.2, 0.8), -trunk * rng.range(0.15, 0.7))
                let to = base + SIMD2(side * (trunk * 0.9 + reach), trunk * rng.range(0.0, 0.40))
                tree.litter.append(GPUSprite(a: SIMD4(from.x, from.y, to.x, to.y),
                                             b: SIMD4(trunk * rng.range(0.30, 0.50), tree.softness, tree.softness, 1),
                                             c: SIMD4(tree.bark.x, tree.bark.y, tree.bark.z, tree.parallax),
                                             d: SIMD4(Self.barkKind, tree.seed, 0, 0)))
                side = -side
            }
        }

        var pool: (rx: Float, ry: Float) = (0, 0)
        if season == .autumn {
            let amount = 1.25 - 0.6 * sp.density
            pool.rx = style.size * 0.30 * amount
            pool.ry = pool.rx * 0.20                      // the ground is seen at a shallow angle
            let carpet = mix(mix(sp.leafA, sp.leafB, 0.5) * 0.50 * daylight, fog, style.haze)

            // a soft carpet, denser towards the middle
            for k in 0..<3 {
                let s = 1 - 0.27 * Float(k)
                let centre = base + SIMD2(0, pool.ry * 0.15)
                tree.litter.append(clump(centre - SIMD2(pool.rx * s * 0.75, 0), centre + SIMD2(pool.rx * s * 0.75, 0),
                                         pool.ry * s, pool.ry * s, max(0.012, pool.ry * 0.6),
                                         0.30 + 0.18 * Float(k), carpet))
            }

            // single leaves lying flat on top of it; those nearer than the trunk go in front
            if style.leafLength > 0 {
                for _ in 0..<Int(460 * amount * detail) {
                    let turn = rng.range(0, 6.283)
                    let r = pow(rng.unit(), 0.8)
                    let p = base + SIMD2(cos(turn) * pool.rx * r, sin(turn) * pool.ry * r + pool.ry * 0.15)
                    let scale = min(max((p.y - horizon) / max(base.y - horizon, 1e-3), 0.3), 1.3)
                    let length = style.leafLength * 0.85 * rng.range(0.7, 1.2) * scale
                    let lie = rng.range(0, 6.283)
                    let half = SIMD2(cos(lie), sin(lie) * 0.4) * length * 0.5
                    let width = length * (sp.palmate ? Self.palmateSpan : sp.slender) * rng.range(0.55, 0.9)
                    let shade = rng.range(0.45, 0.95) * daylight
                    let c = mix(lit(mix(sp.leafA, sp.leafB, rng.unit()) * shade, at: p + SIMD2(0, -0.2), gain: 0.5, nearness: style.parallax), fog, style.haze)
                    let leaf = GPUSprite(a: SIMD4(p.x - half.x, p.y - half.y, p.x + half.x, p.y + half.y),
                                         b: SIMD4(width, width, tree.softness, 0.95),
                                         c: SIMD4(c.x, c.y, c.z, tree.parallax),
                                         d: SIMD4(tree.leafKind, rng.range(0, 6.283), 0, 0))
                    if p.y > base.y + foot * 0.1 { tree.apron.append(leaf) } else { tree.litter.append(leaf) }
                }
            }
        }

        // tufts of grass in front of the foot, so the trunk stands in the grass, not on it
        let tufts = Int(Float(style.leafLength > 0 ? 16 : 6) * max(detail, 0.6))
        for _ in 0..<tufts {
            let x = base.x + foot * rng.range(-1.5, 1.5)
            let y = base.y + foot * rng.range(0.10, 0.42)
            let height = foot * rng.range(0.35, 0.95)
            let lean = rng.range(-0.35, 0.35)
            let c = mix(grassColor(at: y) * rng.range(0.75, 1.25), fog, style.haze * 0.5)
            tree.apron.append(clump(SIMD2(x, y), SIMD2(x + lean * height, y - height),
                                    foot * rng.range(0.10, 0.20), foot * 0.03,
                                    max(tree.softness, foot * 0.06), 0.9, c))
        }
    }

    // MARK: - Motion

    /// Moves the skeleton. Every limb is a damped spring: the wind bends it, hardest when
    /// it strikes side-on, and the wood swings back past its rest position when the gust
    /// drops. Thick limbs answer slowly and little, twigs quickly and a lot, and each
    /// carries the motion of the limb it grows from.
    private func sway(_ tree: inout Tree, dt: Float) {
        let base = tree.base
        let steps = max(1, Int((dt / 0.012).rounded(.up)))
        let h = dt / Float(steps)
        let damping: Float = 0.16
        tree.nodes.withUnsafeMutableBufferPointer { nodes in
            for i in nodes.indices {
                var n = nodes[i]
                var origin = base
                var parentAngle: Float = 0
                if n.parent >= 0 {
                    let p = nodes[n.parent]
                    origin = p.start + (p.end - p.start) * n.attach
                    parentAngle = p.angle
                }
                let restAngle = parentAngle + n.restAngle
                if dt > 0 {
                    n.wind = wind(at: n.end)
                    let push = windDir * cos(restAngle) + 0.5 * sin(time * n.freq + n.phase)
                    let target = n.flex * n.wind * push
                    for _ in 0..<steps {
                        let pull = n.omega * n.omega * (target - n.bend)
                        n.velocity += (pull - 2 * damping * n.omega * n.velocity) * h
                        n.bend += n.velocity * h
                    }
                }
                n.angle = restAngle + n.bend
                n.start = origin
                n.end = origin + SIMD2(sin(n.angle), -cos(n.angle)) * n.length
                nodes[i] = n
            }
        }
    }

    private func newFallingLeaf(anywhere: Bool) -> FallingLeaf {
        let c = Self.autumnLeaves[Int(rng.unit() * 4) % 4]
        return FallingLeaf(p: SIMD2(rng.range(-0.1, aspect + 0.1),
                                    anywhere ? rng.range(-0.1, 1.0) : rng.range(-0.15, horizon * 0.6)),
                           speed: rng.range(0.07, 0.15), length: rng.range(0.016, 0.034),
                           rate: rng.range(1.5, 3.5), phase: rng.range(0, 6.283),
                           color: c * rng.range(0.6, 1.1) * daylight,
                           palmate: rng.chance(0.5))
    }

    private func updateFalling(dt: Float) {
        for i in falling.indices {
            var f = falling[i]
            let w = min(wind(at: f.p), 1.5)
            let s = time * f.rate + f.phase
            f.p.x += (windDir * w * 0.16 + sin(s) * 0.035) * dt
            f.p.y += f.speed * (0.75 + 0.35 * cos(s * 2)) * dt
            if f.p.y > 1.05 || f.p.x < -0.2 || f.p.x > aspect + 0.2 { f = newFallingLeaf(anywhere: false) }
            falling[i] = f
        }
    }

    // MARK: - Emission

    private func push(_ sprite: GPUSprite) {
        let reach = (max(sprite.b.x, sprite.b.y) + sprite.b.z) * 2 + 0.03
        guard max(sprite.a.x, sprite.a.z) > -reach, min(sprite.a.x, sprite.a.z) < aspect + reach,
              max(sprite.a.y, sprite.a.w) > -reach, min(sprite.a.y, sprite.a.w) < 1 + reach,
              sprites.count < Self.maxSprites else { return }
        sprites.append(sprite)
    }

    private func emit(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, _ r0: Float, _ r1: Float,
                      _ soft: Float, _ opacity: Float, _ color: SIMD3<Float>,
                      _ parallax: Float, _ kind: Float, _ seed: Float, foot: Bool = false) {
        push(GPUSprite(a: SIMD4(p0.x, p0.y, p1.x, p1.y),
                       b: SIMD4(r0, r1, soft, opacity),
                       c: SIMD4(color.x, color.y, color.z, parallax),
                       d: SIMD4(kind, seed, foot ? 1 : 0, 0)))
    }

    private func emitLeaves(_ tree: Tree, _ range: Range<Int>) {
        let downwind = windDir * 1.75   // where a leaf points when the wind has hold of it
        for leaf in tree.leaves[range] {
            let n = tree.nodes[leaf.node]
            let w = min(n.wind, 1.6)
            let dir = SIMD2(sin(n.angle), -cos(n.angle))
            let f = time * leaf.rate + leaf.phase
            // leaves flash their paler undersides as they turn in the wind
            let color = leaf.color * (1 + 0.25 * min(w, 1) * sin(f * 1.7 + leaf.phase))
            if leaf.length > 0 {
                // a leaf streams downwind in a gust and trembles on its stalk
                var a = n.angle + leaf.turn
                a += sin(downwind - a) * min(0.55, 0.45 * w)
                a += (0.05 + 0.34 * w) * sin(f) + 0.12 * w * sin(f * 2.3 + 1.0)
                let stalk = n.start + dir * leaf.along
                emit(stalk, stalk + SIMD2(sin(a), -cos(a)) * leaf.length, leaf.radius, leaf.radius,
                     tree.softness, 0.96, color, tree.parallax, tree.leafKind, leaf.phase)
            } else {
                let across = SIMD2(-dir.y, dir.x)
                var centre = n.start + dir * leaf.along + across * leaf.across
                centre += SIMD2(sin(f), cos(f * 1.31)) * leaf.radius * 0.4 * min(w, 1.2)
                let axis = dir * leaf.axis.x + across * leaf.axis.y
                emit(centre - axis, centre + axis, leaf.radius, leaf.radius * 0.8,
                     max(tree.softness, 0.006), 0.94, color, tree.parallax, Self.clumpKind, 0)
            }
        }
    }

    /// Lit windows of houses beyond the trees: small discs low on the horizon.
    private func emitWindows() {
        let color = SIMD3<Float>(1.0, 0.72, 0.42)
        for w in windows {
            let p = SIMD2(w.x, w.y)
            emit(p, p, w.z, w.z, w.z * 0.35, 1, color * (w.w * 0.5 * daylight), 0, Self.lightKind, 1)
        }
    }

    /// A lamp: its post, the out-of-focus disc of the lamp itself, and the glow it
    /// makes in the wet air. Foliage drawn afterwards passes in front of it.
    private func emitLamps() {
        for lamp in lamps {
            let c = lamp.color * lamp.power
            emit(lamp.foot, lamp.head, 0.0045, 0.0035, softness, 1, SIMD3(0.006, 0.006, 0.007), 0.1, Self.clumpKind, 0)
            emit(lamp.head, lamp.head, 0.24, 0.24, 0, 1, c * 0.030, 0.1, Self.lightKind, 0)
            emit(lamp.head, lamp.head, 0.075, 0.075, 0, 1, c * 0.12, 0.1, Self.lightKind, 0)
            emit(lamp.head, lamp.head, 0.014, 0.014, 0.005, 1, c * 2.4, 0.1, Self.lightKind, 1)
        }
    }

    /// Soft banks of mist, the colour of the horizon, moving slowly with the wind.
    private func emitMist() {
        let color = hazeColor
        let span = aspect + 1.4
        for m in mist {
            var x = m.x + windDir * m.drift * time + 0.7
            x = x - span * (x / span).rounded(.down) - 0.7
            emit(SIMD2(x - m.halfWidth, m.y), SIMD2(x + m.halfWidth, m.y), m.radius, m.radius,
                 m.radius * 0.95, m.opacity, color, 0.2, Self.clumpKind, 0)
        }
    }

    /// Rain falling through the light of the lamps, slanted by the wind. Each streak is
    /// as bright as the light it is passing through, and invisible outside it.
    private func emitRain(front: Bool) {
        let top: Float = -0.24, span: Float = 0.58
        let slant = windDir * 0.14
        for s in streaks where s.front == front {
            let lamp = lamps[s.lamp]
            let fall = s.phase + time * s.speed / span
            let dy = top + (fall - fall.rounded(.down)) * span
            let p = lamp.head + SIMD2(s.dx + slant * dy, dy)
            let d = (p - lamp.head) / 0.10
            let f = 1 / pow(1 + simd_dot(d, d), 1.5)
            guard f > 0.02 else { continue }
            emit(p, p + SIMD2(slant, 1) * s.length, s.radius, s.radius, 0, 1,
                 lamp.color * (lamp.power * f * s.gain * 0.50), front ? 1 : 0.1, Self.lightKind, 0)
        }
    }

    private func emitAll() {
        sprites.removeAll(keepingCapacity: true)

        emitWindows()
        for (t, tree) in trees.enumerated() {
            let thin = tree.softness * 0.5   // wood thinner than the blur fades instead of shrinking
            if t == lampLayer {
                emitMist()
                emitLamps()
                emitRain(front: false)
            }
            for sprite in tree.litter { push(sprite) }
            emitLeaves(tree, 0..<tree.backCount)
            for (i, n) in tree.nodes.enumerated() {
                let opacity = min(1, n.r0 / thin)
                guard opacity > 0.1 else { continue }
                let mid = (n.start + n.end) * 0.5
                let bark = tree.bark + lamplight(at: mid) * 0.045 + windowLight(at: mid, nearness: tree.parallax) * 0.015
                emit(n.start, n.end, max(n.r0, thin), max(n.r1, thin), tree.softness, opacity,
                     bark, tree.parallax, Self.barkKind, tree.seed, foot: i == 0 && tree.rooted)
            }
            for sprite in tree.apron { push(sprite) }
            emitLeaves(tree, tree.backCount..<tree.leaves.count)
        }

        emitRain(front: true)
        for f in falling {
            let s = time * f.rate + f.phase
            let half = SIMD2(cos(s * 1.7), sin(s * 1.7)) * f.length * 0.5
            let width = f.length * (f.palmate ? Self.palmateSpan : 0.3)
            emit(f.p - half, f.p + half, width, width, softness, 0.92, f.color, 1,
                 f.palmate ? Self.palmateLeafKind : Self.ovalLeafKind, f.phase)
        }
    }
}
