//
//  TreeField.swift
//  rain
//
//  A stand of trees on a rainy day, swaying in the breeze.
//  Every tree is a branching skeleton that bends with the wind from the trunk
//  outwards; foliage hangs on the outer twigs as clumps of leaves. Everything
//  is emitted as soft-edged sprites, because the camera is focused on the glass
//  and the trees are out of focus. Summer and autumn differ in leaf colour,
//  in how much foliage is left, and in the leaves coming down.
//

import Foundation
import simd

final class TreeField {

    static let maxSprites = 65_536
    /// Daylight scatters far more in the mist than street lights do, so the
    /// condensation is kept a little thinner than at night.
    static let fogStrength: Float = 0.8

    private struct Node {
        var parent: Int             // -1 for the trunk
        var attach: Float           // where along the parent it grows from (0…1)
        var restAngle: Float        // relative to the parent
        var length: Float
        var r0: Float, r1: Float
        var flex: Float             // bend at full wind, radians
        var freq: Float, phase: Float
        // pose, recomputed every frame
        var angle: Float = 0        // from straight up, clockwise
        var start = SIMD2<Float>(0, 0)
        var end = SIMD2<Float>(0, 0)
    }

    private struct Leaf {
        var node: Int
        var along: Float            // centre, in the twig's frame
        var across: Float
        var axis: SIMD2<Float>      // half-extent of the clump, in the twig's frame
        var radius: Float
        var color: SIMD3<Float>
        var rate: Float, phase: Float
        var depth: Float            // 0 back … 1 front
    }

    private struct Tree {
        var base: SIMD2<Float>
        var nodes: [Node] = []
        var leaves: [Leaf] = []     // back to front
        var backCount = 0           // leaves drawn behind the branches
        var bark: SIMD3<Float>
        var parallax: Float
    }

    private struct FallingLeaf {
        var p: SIMD2<Float>
        var speed: Float, radius: Float
        var rate: Float, phase: Float
        var color: SIMD3<Float>
    }

    private struct Species {
        var spread: Float           // angle of side limbs
        var lengthRatio: Float
        var lean: Float
        var density: Float          // share of foliage still on the tree
        var leafA: SIMD3<Float>, leafB: SIMD3<Float>
        var bark: SIMD3<Float>
    }

    private static let summerLeaves: [SIMD3<Float>] = [
        SIMD3(0.050, 0.120, 0.030), SIMD3(0.075, 0.165, 0.035), SIMD3(0.130, 0.215, 0.040),
        SIMD3(0.040, 0.110, 0.055), SIMD3(0.095, 0.180, 0.030)
    ]
    private static let autumnLeaves: [SIMD3<Float>] = [
        SIMD3(0.560, 0.330, 0.035), SIMD3(0.520, 0.180, 0.025), SIMD3(0.380, 0.055, 0.030),
        SIMD3(0.250, 0.100, 0.035), SIMD3(0.420, 0.300, 0.045), SIMD3(0.160, 0.190, 0.040)
    ]
    private static let barks: [SIMD3<Float>] = [
        SIMD3(0.028, 0.022, 0.018), SIMD3(0.040, 0.034, 0.030), SIMD3(0.020, 0.018, 0.017)
    ]

    private let season: Season
    private let detail: Float
    private var rng: RandomGenerator
    private var trees: [Tree] = []
    private var falling: [FallingLeaf] = []
    private var sprites: [GPUSprite] = []
    private var aspect: Float = 0
    private var time: Float = 0

    // Randomised per session in build()
    private var horizon: Float = 0.65
    private var pathX: Float = 0.5
    private var tint: Float = 0
    private var backdropSeed: Float = 0
    private var daylight: Float = 1
    private var softness: Float = 0.0055
    private var windDir: Float = 1
    private var windPhase = SIMD3<Float>(0, 0, 0)

    /// path position (fraction of width), horizon, warm tint, backdrop seed — for the procedural park.
    var sceneParams: SIMD4<Float> { SIMD4(pathX, horizon, tint, backdropSeed) }
    /// scene = trees, autumn, daylight
    var modeParams: SIMD4<Float> { SIMD4(1, season == .autumn ? 1 : 0, daylight, 0) }

    init(seed: UInt64, season: Season, detail: Float) {
        self.rng = RandomGenerator(seed: seed)
        self.season = season
        self.detail = detail
        sprites.reserveCapacity(Self.maxSprites)
    }

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            build()
        }
        time += dt
        updateFalling(dt: dt)
        emitAll()
    }

    func write(into p: UnsafeMutablePointer<GPUSprite>, capacity: Int) -> Int {
        let n = min(capacity, sprites.count)
        sprites.withUnsafeBufferPointer { src in
            if n > 0, let base = src.baseAddress { p.update(from: base, count: n) }
        }
        return n
    }

    // MARK: - Wind

    /// Gusts roll across the scene in the direction of the wind; 0 is still air.
    private func wind(at x: Float) -> Float {
        let u = x * windDir
        let g = 0.50
            + 0.30 * sin(time * 0.21 - u * 0.8 + windPhase.x)
            + 0.22 * sin(time * 0.53 - u * 1.9 + windPhase.y)
            + 0.12 * sin(time * 1.17 - u * 3.3 + windPhase.z)
        return min(max(g, 0.12), 1.15)
    }

    // MARK: - Scene setup

    /// Same overcast glow as the horizon of the backdrop in Shaders.metal.
    private var hazeColor: SIMD3<Float> {
        let cool = SIMD3<Float>(0.80, 0.84, 0.88), warm = SIMD3<Float>(0.95, 0.84, 0.70)
        return (cool + (warm - cool) * tint) * 0.62 * daylight
    }

    private func build() {
        trees.removeAll()
        falling.removeAll()

        // A different stand of trees and a different sky every time the saver starts
        horizon = rng.range(0.60, 0.70)
        pathX = rng.range(0.30, 0.70)
        tint = rng.chance(0.35) ? rng.range(0.5, 1.0) : rng.range(0.0, 0.25)
        backdropSeed = rng.range(0, 100)
        daylight = rng.range(0.78, 1.08)
        softness = rng.range(0.008, 0.011)
        windDir = rng.chance(0.5) ? 1 : -1
        windPhase = SIMD3(rng.range(0, 6.283), rng.range(0, 6.283), rng.range(0, 6.283))

        // Far row along the horizon, hazy
        var x = rng.range(-0.10, 0.10)
        while x < aspect + 0.1 {
            trees.append(makeTree(base: SIMD2(x, horizon + rng.range(0.015, 0.05)),
                                  size: rng.range(0.27, 0.40), levels: 5, haze: rng.range(0.30, 0.42),
                                  parallax: 0.1, leavesPerTwig: 4))
            x += rng.range(0.20, 0.42)
        }

        // Middle distance
        let midCount = 2 + (rng.chance(0.5) ? 1 : 0)
        for i in 0..<midCount {
            let slot = (Float(i) + rng.range(0.25, 0.75)) / Float(midCount)
            trees.append(makeTree(base: SIMD2(aspect * (0.08 + 0.84 * slot), horizon + rng.range(0.12, 0.20)),
                                  size: rng.range(0.62, 0.86), levels: 6, haze: rng.range(0.10, 0.18),
                                  parallax: 0.5, leavesPerTwig: 6))
        }

        // Close to the window: a trunk at the edge of the frame, boughs overhead
        let left = rng.chance(0.5)
        let both = rng.chance(0.4)
        for side in [left, !left].prefix(both ? 2 : 1) {
            let nx = side ? rng.range(-0.03, 0.13) : rng.range(0.87, 1.03)
            trees.append(makeTree(base: SIMD2(aspect * nx, rng.range(1.02, 1.14)),
                                  size: rng.range(1.25, 1.6), levels: 7, haze: 0,
                                  parallax: 1.0, leavesPerTwig: 7))
        }

        if season == .autumn {
            for _ in 0..<Int(rng.range(14, 30) * detail) {
                falling.append(newFallingLeaf(anywhere: true))
            }
        }
    }

    private func makeSpecies() -> Species {
        let palette = season == .autumn ? Self.autumnLeaves : Self.summerLeaves
        let a = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        let b = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        return Species(spread: rng.range(0.42, 0.80),
                       lengthRatio: rng.range(0.74, 0.82),
                       lean: rng.range(-0.09, 0.09),
                       density: season == .autumn ? rng.range(0.40, 1.0) : 1,
                       leafA: a, leafB: b,
                       bark: Self.barks[Int(rng.unit() * Float(Self.barks.count)) % Self.barks.count])
    }

    private func direction(_ angle: Float) -> SIMD2<Float> { SIMD2(sin(angle), -cos(angle)) }
    private func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    private func makeTree(base: SIMD2<Float>, size: Float, levels: Int, haze: Float,
                          parallax: Float, leavesPerTwig: Int) -> Tree {
        let sp = makeSpecies()
        let fog = hazeColor
        var tree = Tree(base: base, bark: mix(sp.bark * daylight, fog, haze * 0.5), parallax: parallax)   // wet bark stays dark

        // Skeleton. Parents are always stored before their children.
        struct Bud {
            var parent: Int, attach: Float, rel: Float, absolute: Float
            var length: Float, radius: Float, level: Int
        }
        var buds = [Bud(parent: -1, attach: 1, rel: sp.lean, absolute: sp.lean,
                        length: size * 0.30, radius: size * 0.030, level: 0)]
        while let b = buds.popLast() {
            let tip = b.radius * (b.level == 0 ? 0.78 : 0.70)
            tree.nodes.append(Node(parent: b.parent, attach: b.attach, restAngle: b.rel,
                                   length: b.length, r0: b.radius, r1: tip,
                                   flex: 0.006 * pow(1.75, Float(b.level)),
                                   freq: rng.range(0.9, 1.6) * (1 + 0.45 * Float(b.level)),
                                   phase: rng.range(0, 6.283)))
            let index = tree.nodes.count - 1
            guard b.level < levels, tree.nodes.count < 2600 else { continue }

            // the limb carries on, straightening towards the light
            let rel = rng.range(-0.28, 0.28) - b.absolute * 0.18
            buds.append(Bud(parent: index, attach: 1, rel: rel, absolute: b.absolute + rel,
                            length: b.length * sp.lengthRatio * rng.range(0.90, 1.08),
                            radius: tip, level: b.level + 1))

            // side limbs on alternating sides
            let sides = b.level == 0 ? 2 + (rng.chance(0.5) ? 1 : 0) : (rng.chance(0.7) ? 2 : 1)
            var sign: Float = rng.chance(0.5) ? 1 : -1
            for _ in 0..<sides {
                let attach = b.level == 0 ? rng.range(0.55, 0.98) : rng.range(0.35, 0.95)
                var rel = sign * sp.spread * rng.range(0.7, 1.25)
                if abs(b.absolute + rel) > 1.75 { rel = -rel * 0.6 }   // nothing grows downwards
                let radiusHere = b.radius + (tip - b.radius) * attach
                buds.append(Bud(parent: index, attach: attach, rel: rel, absolute: b.absolute + rel,
                                length: b.length * sp.lengthRatio * rng.range(0.70, 1.0),
                                radius: radiusHere * rng.range(0.50, 0.70), level: b.level + 1))
                sign = -sign
            }
        }

        // Foliage on the outer twigs. Levels are implied by thickness: only thin wood carries leaves.
        pose(&tree, wind: 0)
        let twigLimit = size * 0.030 * pow(0.70, Float(levels - 2)) * 1.05
        let leafScale = pow(size, 0.6)   // nearer trees show their leaves larger, but not in proportion
        var rest: [SIMD2<Float>] = []
        var bough: [SIMD2<Float>] = []   // x: height above the bough the leaf hangs on, y: its extent
        for (i, n) in tree.nodes.enumerated() where n.r0 <= twigLimit {
            var limb = n
            for _ in 0..<2 where limb.parent >= 0 { limb = tree.nodes[limb.parent] }
            for _ in 0..<leavesPerTwig where rng.chance(sp.density) {
                let radius = leafScale * rng.range(0.0065, 0.0135)
                let turn = rng.range(0, 3.1416)
                let leaf = Leaf(node: i,
                                along: n.length * rng.range(0.15, 1.15),
                                across: n.length * rng.range(-0.55, 0.55),
                                axis: SIMD2(cos(turn), sin(turn)) * radius * rng.range(0.3, 1.3),
                                radius: radius,
                                color: mix(sp.leafA, sp.leafB, rng.unit()),
                                rate: rng.range(2.0, 5.5), phase: rng.range(0, 6.283),
                                depth: rng.unit())
                tree.leaves.append(leaf)
                let p = n.start + direction(n.angle) * leaf.along
                    + SIMD2(cos(n.angle), sin(n.angle)) * leaf.across
                rest.append(p)
                bough.append(SIMD2(limb.end.y - p.y, max(limb.length, 1e-4)))
            }
        }

        // Light falls from the overcast sky: the top of the crown and the top of every
        // bough are bright, their undersides and the far side of the crown are in shade.
        // A few wet leaves catch the sky.
        let top = rest.map(\.y).min() ?? 0
        let bottom = rest.map(\.y).max() ?? 1
        for i in tree.leaves.indices {
            let h = (bottom - rest[i].y) / max(bottom - top, 1e-4)
            let up = min(max(bough[i].x / bough[i].y, -1), 1) * 0.5 + 0.5
            var light = (0.22 + 0.34 * h + 0.50 * up * up) * (0.50 + 0.70 * tree.leaves[i].depth)
                * rng.range(0.85, 1.15)
            if rng.chance(0.06) { light *= 1.5 }
            tree.leaves[i].color = mix(tree.leaves[i].color * light * daylight, fog, haze)
        }
        tree.leaves.sort { $0.depth < $1.depth }
        tree.backCount = tree.leaves.firstIndex { $0.depth >= 0.4 } ?? tree.leaves.count
        return tree
    }

    // MARK: - Motion

    /// Bends the skeleton. A limb is pushed hardest when the wind hits it side-on,
    /// thin wood gives more than thick, and each limb also rocks at its own pace.
    private func pose(_ tree: inout Tree, wind w: Float) {
        tree.nodes.withUnsafeMutableBufferPointer { nodes in
            for i in nodes.indices {
                var n = nodes[i]
                var origin = tree.base
                var parentAngle: Float = 0
                if n.parent >= 0 {
                    let p = nodes[n.parent]
                    origin = p.start + (p.end - p.start) * n.attach
                    parentAngle = p.angle
                }
                let restAngle = parentAngle + n.restAngle
                n.angle = restAngle + n.flex * w * (windDir * cos(restAngle) + 0.45 * sin(time * n.freq + n.phase))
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
                           speed: rng.range(0.07, 0.15), radius: rng.range(0.004, 0.009),
                           rate: rng.range(1.5, 3.5), phase: rng.range(0, 6.283),
                           color: c * rng.range(0.6, 1.1) * daylight)
    }

    private func updateFalling(dt: Float) {
        for i in falling.indices {
            var f = falling[i]
            let w = wind(at: f.p.x)
            let s = time * f.rate + f.phase
            f.p.x += (windDir * w * 0.10 + sin(s) * 0.035) * dt
            f.p.y += f.speed * (0.75 + 0.35 * cos(s * 2)) * dt
            if f.p.y > 1.05 || f.p.x < -0.2 || f.p.x > aspect + 0.2 { f = newFallingLeaf(anywhere: false) }
            falling[i] = f
        }
    }

    // MARK: - Emission

    private func emit(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, _ r0: Float, _ r1: Float,
                      _ opacity: Float, _ color: SIMD3<Float>, _ parallax: Float) {
        let reach = max(r0, r1) + softness + 0.03
        guard max(p0.x, p1.x) > -reach, min(p0.x, p1.x) < aspect + reach,
              max(p0.y, p1.y) > -reach, min(p0.y, p1.y) < 1 + reach,
              sprites.count < Self.maxSprites else { return }
        sprites.append(GPUSprite(a: SIMD4(p0.x, p0.y, p1.x, p1.y),
                                 b: SIMD4(r0, r1, softness, opacity),
                                 c: SIMD4(color.x, color.y, color.z, parallax)))
    }

    private func emitLeaves(_ tree: Tree, _ range: Range<Int>, wind w: Float) {
        for leaf in tree.leaves[range] {
            let n = tree.nodes[leaf.node]
            let dir = SIMD2(sin(n.angle), -cos(n.angle))
            let across = SIMD2(-dir.y, dir.x)
            let f = time * leaf.rate + leaf.phase
            // leaves tremble on their stalks, and flash their paler undersides
            let centre = n.start + dir * leaf.along + across * leaf.across
                + SIMD2(sin(f), cos(f * 1.31)) * leaf.radius * 0.4 * w
            let axis = dir * leaf.axis.x + across * leaf.axis.y
            let shimmer = 1 + 0.2 * w * sin(f * 1.7 + leaf.phase)
            emit(centre - axis, centre + axis, leaf.radius, leaf.radius * 0.8, 0.94,
                 leaf.color * shimmer, tree.parallax)
        }
    }

    private func emitAll() {
        sprites.removeAll(keepingCapacity: true)
        let thin = softness * 0.5   // wood thinner than the blur fades instead of shrinking

        for t in trees.indices {
            let w = wind(at: trees[t].base.x)
            pose(&trees[t], wind: w)
            let tree = trees[t]
            emitLeaves(tree, 0..<tree.backCount, wind: w)
            for n in tree.nodes {
                let opacity = min(1, n.r0 / thin)
                guard opacity > 0.1 else { continue }
                emit(n.start, n.end, max(n.r0, thin), max(n.r1, thin), opacity, tree.bark, tree.parallax)
            }
            emitLeaves(tree, tree.backCount..<tree.leaves.count, wind: w)
        }

        for f in falling {
            let s = time * f.rate + f.phase
            let axis = SIMD2(cos(s * 1.7), sin(s * 1.7)) * f.radius * 0.8
            emit(f.p - axis, f.p + axis, f.radius, f.radius * 0.7, 0.9, f.color, 1)
        }
    }
}
