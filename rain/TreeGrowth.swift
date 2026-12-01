//
//  TreeGrowth.swift
//  rain
//
//  Lays out the trees scene and grows its trees: where they stand, the lamps
//  and mist between them, each skeleton and its foliage, and how a trunk
//  meets the ground. Runs once per session; TreeField.swift animates the result.
//

import Foundation
import simd

extension TreeField {

    /// A different stand of trees and a different sky every time the saver starts.
    func build() {
        trees.removeAll()
        falling.removeAll()
        glints.removeAll()
        lamps.removeAll()
        streaks.removeAll()
        downpour.removeAll()
        mist.removeAll()
        windows.removeAll()
        roadLamps.removeAll()
        cars.removeAll()

        horizon = rng.range(0.60, 0.70)
        tint = rng.chance(0.35) ? rng.range(0.5, 1.0) : rng.range(0.0, 0.25)
        backdropSeed = rng.range(0, 100)
        // Night, as in the city scenes: what is left in the sky is the glow of the town on the
        // clouds, and the lamps do the rest
        daylight = rng.range(0.085, 0.11) * (autumn ? 0.84 : 1)   // bright leaves need less light
        daylight *= settings.daylight
        nearLightX = aspect * rng.range(0.25, 0.75)
        softness = rng.range(0.0040, 0.0054)
        bokehRadius = rng.range(0.021, 0.028)
        road = horizon + rng.range(0.008, 0.016)
        walk = horizon + rng.range(0.10, 0.14)
        windDir = rng.chance(0.5) ? 1 : -1
        windPhase = SIMD3(rng.range(0, 6.283), rng.range(0, 6.283), rng.range(0, 6.283))
        // crowded crowns hide one another, so each tree gets by with fewer leaves
        let leafDetail = detail * min(1, 1.15 / settings.density)
        func perTwig(_ n: Int) -> Int { max(2, Int((Float(n) * leafDetail).rounded())) }
        // as many trees to a given width on any screen
        let density = settings.density * aspect / 1.6

        // The trees just outside the window, crowns filling the upper part of the view.
        // Oval-leaved and maple-leaved trees alternate, so both kinds are always there.
        // Some stand a little further back and look smaller.
        let count = min(max(Int((3.0 + rng.unit()) * density), 1), Int(7 * max(aspect / 1.6, 1)))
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
        for _ in 0..<min(gaps.count, 1 + (rng.chance(0.7) ? 1 : 0)) {
            let x = gaps.remove(at: Int(rng.unit() * Float(gaps.count)) % gaps.count)
            let foot = SIMD2(x, walk + rng.range(-0.004, 0.004))
            lamps.append(Lamp(head: foot - SIMD2(0, rng.range(0.27, 0.34)), foot: foot,
                              color: warm * rng.range(0.9, 1.05), power: rng.range(0.8, 1.2) * settings.lamps,
                              size: rng.range(1.0, 1.2), seed: rng.unit()))
        }
        for i in lamps.indices where lamps[i].power > 0 {
            for _ in 0..<Int(260 * detail) * Self.heavyRainDrops {      // most are kept for heavy rain
                let front = rng.chance(0.35)
                streaks.append(Streak(lamp: i, dx: rng.range(-0.30, 0.30),
                                      phase: rng.unit(), speed: rng.range(0.9, 1.7) * (front ? 1.3 : 1),
                                      length: rng.range(0.025, 0.055) * (front ? 1.4 : 1),
                                      radius: rng.range(0.0004, 0.0007),
                                      gain: rng.range(0.25, 1.0), front: front))
            }
        }
        for _ in 0..<Int(560 * detail * aspect / 1.6) {
            let front = rng.chance(0.4)
            downpour.append(Streak(lamp: 0, dx: rng.range(-0.2, aspect + 0.2),
                                   phase: rng.unit(), speed: rng.range(0.9, 1.7) * (front ? 1.3 : 1),
                                   length: rng.range(0.030, 0.065) * (front ? 1.5 : 1),
                                   radius: rng.range(0.0003, 0.0005) * (front ? 1.25 : 1),
                                   gain: rng.range(0.25, 1.0), front: front))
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
        // Beyond the park a road runs along the far side, lit by a row of street lamps,
        // sodium or white, and mirrored in the wet asphalt. Houses stand behind it.
        let sodium = rng.chance(0.3 + 0.6 * tint)
        let roadColor = sodium ? SIMD3<Float>(1.0, 0.52, 0.16) : SIMD3<Float>(0.82, 0.90, 1.0)
        // The road bends away a little, so the lamps on one side are further off: lower,
        // closer together and dimmer. Now and then one is out.
        let spacing = rng.range(0.15, 0.24)
        let bend = rng.range(-1, 1)
        var lx = rng.range(-0.05, spacing)
        while lx < aspect + 0.05 {
            let far = 0.5 + 0.5 * bend * (lx / aspect * 2 - 1)        // 0 near … 1 far
            if rng.chance(0.85) {
                roadLamps.append(FarLight(p: SIMD2(lx + rng.range(-0.012, 0.012), road - (0.052 - 0.020 * far)),
                                          radius: bokehRadius * rng.range(0.80, 0.95) * (1 - 0.15 * far),
                                          color: roadColor * rng.range(0.85, 1.05),
                                          power: rng.range(0.13, 0.22) * (1 - 0.45 * far) * settings.lamps,
                                          seed: rng.unit(), reflected: true))
            }
            lx += spacing * rng.range(0.75, 1.25) * (1 - 0.35 * far)
        }
        for _ in 0..<Int(rng.range(5, 11.99) * aspect / 1.6) {
            let on = rng.chance(0.7)
            let screen = rng.chance(0.12)
            let color = screen ? SIMD3<Float>(0.55, 0.68, 1.0)
                : Self.windowColors[Int(rng.unit() * Float(Self.windowColors.count)) % Self.windowColors.count]
            windows.append(FarLight(p: SIMD2(rng.range(0, aspect), road - rng.range(0.04, 0.13)),
                                    radius: bokehRadius * rng.range(0.6, 0.85), color: color,
                                    power: rng.range(0.10, 0.28), seed: rng.unit(),
                                    level: on ? 1 : 0, target: on ? 1 : 0, timer: rng.range(10, 200), screen: screen))
        }
        let busy = rng.range(3, 12)
        carInterval = (busy * 0.5)...(busy * 1.8)
        nextCar = rng.range(0, busy)
        for _ in 0..<Int(rng.range(0, 2.99)) { cars.append(newCar(anywhere: true)) }

        // A row in the distance, hazy and too far away to show single leaves
        var x = rng.range(-0.10, 0.10)
        while x < aspect + 0.1 {
            trees.append(makeTree(base: SIMD2(x, horizon + rng.range(0.015, 0.05)),
                                  Style(size: rng.range(0.27, 0.40), levels: 5, haze: rng.range(0.30, 0.42),
                                        parallax: 0.1, softness: softness * 2, leavesPerTwig: perTwig(4))))
            x += rng.range(0.15, 0.32) / settings.density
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

        if autumn {
            for _ in 0..<Int(rng.range(14, 30) * detail) {
                falling.append(newFallingLeaf(anywhere: true))
            }
        }

        // If all of this is more than the sprite buffer holds, every crown gives up the
        // same share of its foliage, so that nothing in front goes missing.
        let foliage = trees.reduce(0) { $0 + $1.leaves.count }
        let rest = trees.reduce(0) { $0 + $1.nodes.reduce(0) { $0 + $1.pieces } + $1.litter.count + $1.apron.count }
                 + streaks.count + downpour.count + falling.count + mist.count + lamps.count * 4
                 + (windows.count + roadLamps.count) * 3 + 64
        if foliage + rest > Self.maxSprites {
            let keep = Float(max(Self.maxSprites - rest, 0)) / Float(foliage)
            for t in trees.indices {
                var owed: Float = 0
                trees[t].leaves.removeAll { _ in
                    owed += keep
                    if owed < 1 { return true }
                    owed -= 1
                    return false
                }
                trees[t].sortFoliage()
            }
        }

        // Highlights in the crowns: wet leaves catching a lamp, which wink as the wind turns
        // them, and, faint, a chink of glowing sky between the leaves. Most are where the
        // lamplight is strong.
        let sky = skyGlow * 0.5
        let disc = rng.range(0.020, 0.030)
        for t in trees.indices {
            let tree = trees[t]
            let near = tree.parallax > 0.3
            let twigs = tree.leaves.indices.filter { tree.leaves[$0].length > 0 || !near }
            guard !twigs.isEmpty else { continue }
            var placed = 0, tries = 0
            let wanted = Int((near ? 24 : 5) * max(detail, 0.6))
            while placed < wanted && tries < wanted * 12 {
                tries += 1
                let leaf = tree.leaves[twigs[Int(rng.unit() * Float(twigs.count)) % twigs.count]]
                let at = tree.nodes[leaf.node].end
                let light = lamplight(at: at)
                let strength = max(light.x, max(light.y, light.z))
                let lamp = rng.chance(min(1, strength * 3))
                guard lamp || rng.chance(0.03) else { continue }
                placed += 1
                glints.append(Glint(tree: t, node: leaf.node,
                                    offset: SIMD2(rng.range(-1, 1), rng.range(-1, 1)) * disc,
                                    radius: disc * (near ? rng.range(0.40, 0.75) : rng.range(0.30, 0.45)),
                                    power: (near ? 1 : 0.45) * (lamp ? min(strength, 1.2) * rng.range(0.10, 0.22)
                                                                     : rng.range(0.02, 0.05)),
                                    color: lamp ? light / max(strength, 1e-4) : sky,
                                    rate: rng.range(0.5, 1.6), phase: rng.range(0, 6.283), seed: rng.unit()))
            }
        }

        // let the trees settle into the wind before the first frame
        let step: Float = 1.0 / 30.0
        for _ in 0..<90 {
            time += step
            for t in trees.indices { sway(&trees[t], dt: step) }
        }
    }

    private func makeSpecies(palmate: Bool?) -> Species {
        let palette = autumn ? Self.autumnLeaves : Self.summerLeaves
        let a = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        let b = palette[Int(rng.unit() * Float(palette.count)) % palette.count]
        let leader = rng.unit()
        return Species(spread: rng.range(0.42, 0.80) - 0.18 * leader,
                       lengthRatio: rng.range(0.74, 0.82),
                       lean: rng.range(-0.09, 0.09),
                       density: autumn ? rng.range(0.40, 1.0) : 1,
                       palmate: palmate ?? rng.chance(0.5),
                       slender: rng.range(0.24, 0.36),
                       leafA: a, leafB: b,
                       bark: Self.barks[Int(rng.unit() * Float(Self.barks.count)) % Self.barks.count],
                       stem: 1 + Int(rng.unit() * 3.99), leader: leader, droop: rng.range(0, 0.20))
    }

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
        // the bole forks low on some trees and high on others; a bough reaching in from
        // outside the frame keeps the proportions it always had
        let stem = style.rooted ? sp.stem : 2
        var buds = [Bud(parent: -1, attach: 1, rel: start, absolute: start,
                        length: size * 0.10, radius: style.trunkRadius, level: 0, stem: stem)]
        var next = 0
        while next < buds.count {
            let b = buds[next]
            next += 1
            let tip = b.radius * (b.stem > 0 ? Self.stemTaper : (b.level == 0 ? Self.trunkTaper : Self.limbTaper))
            let level = Float(b.level)
            tree.nodes.append(Node(parent: b.parent, attach: b.attach, restAngle: b.rel,
                                   length: b.length, r0: b.radius, r1: tip,
                                   flex: (b.level == 0 ? 0.004 : 0.0075) * pow(1.45, level),
                                   omega: 6.283 * 0.35 * pow(1.38, level) * rng.range(0.85, 1.15),
                                   freq: rng.range(0.9, 1.6) * (1 + 0.45 * level),
                                   phase: rng.range(0, 6.283)))
            let index = tree.nodes.count - 1
            // Wood is never quite straight: a long limb is drawn as a few pieces along a gentle
            // bow with a little S in it, the bole less so. Twigs and the foot of the trunk stay
            // single strokes.
            let pieces = b.radius > 0.003 && b.parent >= 0 ? min(5, Int(b.length / 0.04) + 1) : 1
            if pieces > 1 {
                let bend: Float = b.stem > 0 || b.level == 0 ? 0.03 : min(0.05 + 0.02 * level, 0.11)
                tree.nodes[index].pieces = pieces
                tree.nodes[index].bow = SIMD2(rng.range(-bend, bend), rng.range(-0.45, 0.45) * bend)
            }

            // the trunk rises in a few sections, never quite straight
            if b.stem > 0 {
                let rel = rng.range(-0.07, 0.07)
                buds.append(Bud(parent: index, attach: 1, rel: rel, absolute: b.absolute + rel,
                                length: b.length, radius: tip, level: 0, stem: b.stem - 1))
                continue
            }
            guard b.level < style.levels, buds.count < Self.maxNodes else { continue }
            let reach = b.level == 0 ? b.length * 3 : b.length

            // the limb carries on, straightening towards the light; on a tree with a strong
            // leader the trunk keeps on straight up, and long outer limbs sag a little
            let wander: Float = b.level == 0 ? 0.28 - 0.12 * sp.leader : 0.28
            let rel = rng.range(-wander, wander) - b.absolute * (0.18 - sp.droop * min(level, 3) / 3)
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
                // side limbs off a strong leader stay shorter and thinner than it
                let lesser = b.level <= 1 ? 1 - 0.30 * sp.leader : 1
                buds.append(Bud(parent: index, attach: attach, rel: rel, absolute: b.absolute + rel,
                                length: reach * sp.lengthRatio * rng.range(0.70, 1.0) * lesser,
                                radius: radiusHere * rng.range(0.50, 0.70) * lesser, level: b.level + 1, stem: 0))
                sign = -sign
            }
        }

        // Foliage on everything but the main limbs: wood no thicker than a limb is after
        // all but two of the forks.
        sway(&tree, dt: 0)
        let twigLimit = style.trunkRadius * pow(Self.stemTaper, Float(stem))
                      * pow(Self.limbTaper, Float(style.levels - 2)) * 1.05
        let clumpScale = pow(size, 0.6)
        var rest: [SIMD2<Float>] = []
        var bough: [SIMD2<Float>] = []   // x: height above the bough the leaf hangs on, y: its extent
        for (i, n) in tree.nodes.enumerated() where n.r0 <= twigLimit {
            var limb = n
            for _ in 0..<2 where limb.parent >= 0 { limb = tree.nodes[limb.parent] }
            let dir = n.dir
            let across = SIMD2(-dir.y, dir.x)
            let tone = rng.unit()   // leaves on one twig turn colour together

            if style.leafLength > 0 {
                // single leaves, set alternately along the twig and hanging a little
                var side: Float = rng.chance(0.5) ? 1 : -1
                for k in 0..<style.leavesPerTwig where rng.chance(sp.density) {
                    let along = (Float(k) + rng.range(0.2, 1.0)) / Float(style.leavesPerTwig)
                    var a = n.angle + side * rng.range(0.5, 1.3)
                    a = atan2(sin(a), cos(a))                                           // into -π…π
                    a += ((a < 0 ? -Float.pi : Float.pi) - a) * rng.range(0.10, 0.50)   // part of the way to straight down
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
                let turn = rng.range(0, .pi)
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
        let glowing = autumn ? SIMD3<Float>(1.35, 1.25, 1.0) : SIMD3<Float>(1.45, 1.50, 0.85)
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
            let lamped = lit(c * light * daylight, at: rest[i], gain: 0.09 + 0.14 * tree.leaves[i].depth,
                             nearness: style.parallax)
            tree.leaves[i].color = mix(lamped, fog, style.haze)
        }
        tree.sortFoliage()
        // Wet bark shines where a lamp falls on it: a bright edge on the side towards the lamp.
        let barkLevel = max(tree.bark.x, max(tree.bark.y, tree.bark.z))
        for i in tree.nodes.indices {
            let mid = (tree.nodes[i].start + tree.nodes[i].end) * 0.5
            let lamp = lamplight(at: mid) * 0.075
            let glow = lamp + windowLight(at: mid, nearness: style.parallax) * 0.015
            tree.nodes[i].glow = glow
            // which side the strongest lamp is on, in the limb's own frame (across = −dir.y, dir.x)
            var side: Float = 0
            if let nearest = lamps.min(by: { simd_distance_squared($0.head, mid) < simd_distance_squared($1.head, mid) }) {
                let to = nearest.head - mid
                let across = SIMD2(-tree.nodes[i].dir.y, tree.nodes[i].dir.x)
                side = simd_dot(to, across) >= 0 ? 1 : -1
            }
            let glowLevel = max(lamp.x, max(lamp.y, lamp.z))
            tree.nodes[i].glowSide = side * min(0.98, glowLevel / max(glowLevel + barkLevel, 1e-5))
        }

        if style.rooted {
            groundTree(&tree, sp, style)
        }
        return tree
    }

    /// The grass as the backdrop in Shaders.metal paints it at this height, on average.
    private func grassColor(at y: Float) -> SIMD3<Float> {
        let gy = min(max((y - horizon) / (1 - horizon), 0), 1)
        let green = SIMD3<Float>(0.045, 0.085, 0.026), faded = SIMD3<Float>(0.070, 0.072, 0.028)
        let grass = (autumn ? faded : green) * (1 - 0.4 * gy)
        return mix(grass, skyGlow * 0.55, 0.55 * exp(-gy * 7)) * daylight
    }

    /// Plants the tree: a shadow where the trunk meets the ground, grass growing up in
    /// front of its foot, and in autumn a pool of what has already come down, thickest
    /// by the trunk. The barer the crown, the more of it there is.
    private func groundTree(_ tree: inout Tree, _ sp: Species, _ style: Style) {
        let fog = hazeColor
        let base = tree.base
        let trunk = style.trunkRadius
        let foot = trunk * 1.6                              // half-width of the flared foot
        let grass = grassColor(at: base.y)
        let parallax = tree.parallax
        func clump(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, _ r0: Float, _ r1: Float,
                   _ soft: Float, _ opacity: Float, _ c: SIMD3<Float>) -> GPUSprite {
            GPUSprite(p0, p1, r0: r0, r1: r1, soft: soft, opacity: opacity, color: c,
                      parallax: parallax, kind: Self.clumpKind)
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
                tree.litter.append(GPUSprite(from, to, r0: trunk * rng.range(0.30, 0.50), r1: tree.softness,
                                             soft: tree.softness, color: tree.bark, parallax: parallax,
                                             kind: Self.barkKind, seed: tree.seed))
                side = -side
            }
        }

        var pool: (rx: Float, ry: Float) = (0, 0)
        if autumn {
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
                    // leaves lying nearer than the trunk look larger, those beyond it smaller
                    let scale = min(max((p.y - horizon) / max(base.y - horizon, 1e-3), 0.3), 1.3)
                    let length = style.leafLength * 0.85 * rng.range(0.7, 1.2) * scale
                    let lie = rng.range(0, 6.283)
                    let half = SIMD2(cos(lie), sin(lie) * 0.4) * length * 0.5
                    let width = length * (sp.palmate ? Self.palmateSpan : sp.slender) * rng.range(0.55, 0.9)
                    let shade = rng.range(0.45, 0.95) * daylight
                    // lit as if a little above the ground, where the lamplight is
                    let c = lit(mix(sp.leafA, sp.leafB, rng.unit()) * shade, at: p + SIMD2(0, -0.2),
                                gain: 0.5, nearness: style.parallax)
                    let leaf = GPUSprite(p - half, p + half, r0: width, r1: width, soft: tree.softness,
                                         opacity: 0.95, color: mix(c, fog, style.haze), parallax: parallax,
                                         kind: tree.leafKind, seed: rng.range(0, 6.283))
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
}
