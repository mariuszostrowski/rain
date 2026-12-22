//
//  ChristmasWorld.swift
//  rain
//
//  "Christmas" – a big Christmas tree in an old town market square on a snowy night,
//  seen from a first-floor window across the square. Hundreds of coloured bulbs on the
//  tree, a star on top; tenements round the square with warm windows and lit shop fronts;
//  old lanterns on posts with garlands of bulbs strung between them; snow on the cobbles
//  and the roofs. The camera is turned a little to the right, so the rows of houses
//  recede at an angle. Snow falls between the window and the square (composite shader).
//
//  Garden ("world") coordinates: X along the back row, d away from the window, h up (metres).
//  The camera is turned by `yaw`; the tree and the lights hung on it are round, so they are
//  laid out directly in camera space.
//

import Foundation
import simd

final class ChristmasWorld: SceneWorld {

    static let maxLights = 1024

    private struct Light {
        var pos: SIMD2<Float>
        var radius: Float
        var intensity: Float
        var color: SIMD3<Float>
        var seed: Float
        var twinkle: Float      // 0 steady; otherwise speed of a slow shimmer
        var phase: Float
        var sparkles: Bool      // a bulb on the tree or a garland: now and then it glints or flickers
        var nextSparkle: Float = 0
        var sparkleStart: Float = -10
        var sparkleKind: Int = 0
    }

    private var rng: RandomGenerator
    private let emitter = SceneEmitter(maxLights: ChristmasWorld.maxLights)
    private var opaque: [(depth: Float, shape: GPUShape)] = []
    private var glows: [GPUShape] = []
    private var lights: [Light] = []
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }

    // camera (must match christmasBackground in Shaders.metal only through sceneParams)
    private let camH: Float = 5.0
    private let focal: Float = 1.63
    private let horizon: Float = 0.62
    private let yaw: Float = 0.33
    private var r0: Float = 0.046

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    /// For the shader: horizon, seed (sky and snow), the tree's screen x and its height (m).
    private var skySeed: Float = 0
    var sceneParams: SIMD4<Float> { SIMD4(horizon, skySeed, project(treeX, 0, Self.treeZ).x, treeHeight) }

    private(set) var opaqueShapeCount = 0

    // the tree: camera-space x (m), height (m); distance, radius and tiers are the same every time
    private var treeX: Float = 0
    private var treeHeight: Float = 13
    private static let treeZ: Float = 27
    private static let treeRadius: Float = 4.4
    private static let treeTiers = 11

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
    }

    // MARK: - Camera

    private func project(_ x: Float, _ h: Float, _ z: Float) -> SIMD2<Float> {
        SIMD2(aspect * 0.5 + x / z * focal, horizon + (camH - h) / z * focal)
    }
    /// Garden coordinates → camera space (x across, z depth).
    private func rot(_ X: Float, _ d: Float) -> (x: Float, z: Float) {
        (X * cos(yaw) - d * sin(yaw), X * sin(yaw) + d * cos(yaw))
    }
    private func world(_ X: Float, _ h: Float, _ d: Float) -> SIMD2<Float> {
        let c = rot(X, d)
        return project(c.x, h, max(c.z, 0.05))
    }
    private func depth(_ X: Float, _ d: Float) -> Float { rot(X, d).z }

    private static let warm: [SIMD3<Float>] = [SIMD3(1.0, 0.72, 0.42), SIMD3(1.0, 0.80, 0.55), SIMD3(1.0, 0.64, 0.34), SIMD3(1.0, 0.86, 0.68)]
    private static let bulbs: [SIMD3<Float>] = [SIMD3(1.0, 0.16, 0.10), SIMD3(0.15, 0.95, 0.30), SIMD3(0.20, 0.42, 1.0),
                                                 SIMD3(1.0, 0.70, 0.12), SIMD3(0.95, 0.25, 0.85), SIMD3(1.0, 0.82, 0.55)]

    private func pick<T>(_ a: [T]) -> T { a[min(Int(rng.unit() * Float(a.count)), a.count - 1)] }

    private func addLight(_ p: SIMD2<Float>, _ r: Float, _ i: Float, _ c: SIMD3<Float>,
                          twinkle: Float = 0, sparkles: Bool = false) {
        guard p.x > -r, p.x < aspect + r, p.y > -r, p.y < 1 + r else { return }
        lights.append(Light(pos: p, radius: r, intensity: i, color: c, seed: rng.unit(),
                            twinkle: twinkle, phase: rng.range(0, 6.283), sparkles: sparkles,
                            nextSparkle: rng.range(0, Self.sparkleEvery * 2)))
    }
    private func addLightW(_ X: Float, _ h: Float, _ d: Float, _ r: Float, _ i: Float, _ c: SIMD3<Float>,
                           sparkles: Bool = false) {
        let cz = rot(X, d)
        guard cz.z > 1 else { return }
        let p = project(cz.x, h, cz.z)
        let seen = cz.z > Self.treeZ ? 1 - treeCover(p, r) : 1      // the tree hides what stands behind it
        addLight(p, r, i * seen, c, sparkles: sparkles)
    }

    /// One tier of branches: a triangle, given by its base and top (m) and the half width of the base.
    /// Must match `behindTree()` in Shaders.metal.
    private func treeTier(_ i: Int) -> (base: Float, top: Float, half: Float) {
        let h0 = 0.8 + Float(i) * (treeHeight - 1.4) / Float(Self.treeTiers)
        let h1 = min(h0 + (treeHeight - 0.8) / Float(Self.treeTiers) * 2.1, treeHeight)
        return (h0 - 0.3, h1, Self.treeRadius * (1 - (h0 - 0.8) / (treeHeight - 0.8)) + 0.3)
    }

    /// The share of a disc at `p` (glass units) that the tree covers, 0…1.
    private func treeCover(_ p: SIMD2<Float>, _ r: Float) -> Float {
        let scale = Self.treeZ / focal                              // glass units → metres at the tree
        var covered = 0, total = 0
        for iy in -2...2 {
            for ix in -2...2 where ix * ix + iy * iy <= 5 {
                total += 1
                let x = (p.x + Float(ix) * 0.4 * r - aspect * 0.5) * scale - treeX
                let h = camH - (p.y + Float(iy) * 0.4 * r - horizon) * scale
                for i in 0..<Self.treeTiers {
                    let t = treeTier(i)
                    if h > t.base && h < t.top && abs(x) < t.half * (t.top - h) / (t.top - t.base) {
                        covered += 1
                        break
                    }
                }
            }
        }
        return Float(covered) / Float(total)
    }

    /// Mean seconds between two glints of one bulb: with ~600 bulbs, a few somewhere every second.
    private static let sparkleEvery: Float = 110
    private static let sparkleLength: Float = 0.7

    /// Brightness of a bulb during its glint, t = 0…1 through it.
    private static func sparkle(kind: Int, _ t: Float) -> Float {
        switch kind {
        case 0:  return 1 + 1.6 * sin(.pi * t) * sin(.pi * t)                    // swells bright and back
        case 1:  return t < 0.25 || (t > 0.45 && t < 0.6) ? 0.15 : 1             // a loose contact: flickers off twice
        default: return 1 + 2.4 * max(0, 1 - t * 4) + 0.5 * sin(.pi * t)        // a quick flash, then a glow
        }
    }

    /// An opaque quad: corners top-left, top-right, bottom-right, bottom-left (screen positions).
    private func solid(_ q: [SIMD2<Float>], _ color: SIMD3<Float>, depth: Float) {
        opaque.append((depth, GPUShape(a: SIMD4(q[0].x, q[0].y, q[1].x, q[1].y), b: SIMD4(q[2].x, q[2].y, q[3].x, q[3].y),
                                       c: SIMD4(color.x, color.y, color.z, 1), d: SIMD4(5, 0, 0, 0))))
    }
    /// A soft glow: an ellipse filling the quad around `c`, half size `hs` (glass units).
    /// `behind`: it lies behind the tree, which then hides its part of it (in the shader).
    private func glow(_ c: SIMD2<Float>, _ hs: SIMD2<Float>, _ color: SIMD3<Float>, _ i: Float, behind: Bool = false) {
        let q = [c + SIMD2(-hs.x, -hs.y), c + SIMD2(hs.x, -hs.y), c + SIMD2(hs.x, hs.y), c + SIMD2(-hs.x, hs.y)]
        glows.append(.panel(q, color: color, intensity: i, reflection: behind, kind: 4))
    }

    // MARK: - Build

    private func build() {
        opaque.removeAll(); glows.removeAll(); lights.removeAll()
        r0 = rng.range(0.042, 0.05)
        skySeed = rng.range(0, 100)
        treeX = rng.range(-1.5, 0.5)
        treeHeight = rng.range(12.8, 13.3)

        // the tenements round the square: across the back, down the left side, the right side
        row(from: -40, to: 40) { s in (s, 58) }
        row(from: -58, to: -6) { s in (-24, -s) }
        row(from: -58, to: -12) { s in (30, -s) }

        lanterns()
        tree()

        opaque.sort { $0.depth > $1.depth }          // far to near
        opaqueShapeCount = opaque.count
    }

    /// One row of tenements between two points along a straight line; `along(s)` → (X, d).
    private func row(from s0: Float, to s1: Float, along: (Float) -> (Float, Float)) {
        var s = s0
        while s < s1 {
            let width = rng.range(8, 12), height = rng.range(13, 18)
            let e = min(s + width, s1)
            let (X0, d0) = along(s), (X1, d1) = along(e)
            let (Xm, dm) = along((s + e) / 2)
            let z = max(depth(X0, d0), depth(X1, d1))
            if min(depth(X0, d0), depth(X1, d1)) < 2 { s = e + rng.range(0, 0.4); continue }
            let tones: [Float] = [0, 1, 2, 3, 4]
            let tone = pick(tones)
            let bright = rng.range(0.8, 1.25)
            // the facade: windows, the shop front and the warm light from below are the shader's
            let q = [world(X0, height, d0), world(X1, height, d1), world(X1, 0, d1), world(X0, 0, d0)]
            let shop: Float = rng.chance(0.8) ? 1 : 0
            opaque.append((z, GPUShape(a: SIMD4(q[0].x, q[0].y, q[1].x, q[1].y), b: SIMD4(q[2].x, q[2].y, q[3].x, q[3].y),
                                       c: SIMD4(rng.range(0, 100), rng.range(0.35, 0.5), tone, bright),
                                       d: SIMD4(6, e - s, height, shop))))
            let wall = Self.wallColor(Int(tone)) * bright * 0.025
            let snow = SIMD3<Float>(0.075, 0.07, 0.08)
            if rng.chance(0.45) {                    // a stepped gable, snow along its edges
                let top = world(Xm, height + 3.5, dm)
                solid([top, top, world(X1, height - 0.05, d1), world(X0, height - 0.05, d0)], wall + SIMD3(0.008, 0.008, 0.011), depth: z - 0.01)
                let top2 = world(Xm, height + 3.8, dm)
                solid([top2, top2, world(X1, height + 0.3, d1), world(X0, height + 0.3, d0)], snow, depth: z + 0.01)
            } else {
                solid([world(X0, height + 0.25, d0), world(X1, height + 0.25, d1), world(X1, height - 0.2, d1), world(X0, height - 0.2, d0)],
                      snow, depth: z - 0.01)
            }
            // a candle bridge or a star here and there in a window
            for _ in 0..<Int(rng.range(0, 2.6)) {
                let u = rng.range(0.1, 0.9)
                let fl = Float(Int(rng.range(0, 3.99)))
                let h = 4.2 + fl * 3.1 + 0.9
                if h < height - 1 {
                    let (X, d) = along(s + (e - s) * u)
                    addLightW(X, h, d, r0 * 0.32, 0.22, pick(Self.warm))
                }
            }
            // the shop front's lights, a few of them seen as bokeh, and its glow on the snow
            if shop > 0 {
                var u = s + 1.8
                while u < e - 1.0 {
                    if rng.chance(0.45) {
                        let (X, d) = along(u)
                        addLightW(X, rng.range(1.2, 2.8), d, r0 * 0.38, rng.range(0.12, 0.3), pick(Self.warm))
                    }
                    u += 1.6
                }
                let c = world(Xm, 0, dm)
                let hw = abs(world(X1, 0, d1).x - world(X0, 0, d0).x) * 0.55
                glow(c + SIMD2(0, 0.006), SIMD2(max(hw, 0.02), max(hw * 0.18, 0.008)), pick(Self.warm), 0.10,
                     behind: depth(Xm, dm) > Self.treeZ)
            }
            s = e + rng.range(0, 0.4)
        }
    }

    /// Must match `tenementWall()` in Shaders.metal.
    static func wallColor(_ i: Int) -> SIMD3<Float> {
        switch i {
        case 0: return SIMD3(1.2, 0.95, 0.7)
        case 1: return SIMD3(1.1, 0.8, 0.75)
        case 2: return SIMD3(0.85, 0.9, 1.0)
        case 3: return SIMD3(1.15, 1.05, 0.8)
        default: return SIMD3(0.95, 0.95, 0.95)
        }
    }

    /// Old lanterns on posts round the square, garlands of bulbs strung between them.
    private func lanterns() {
        let rows: [[(Float, Float)]] = [
            stride(from: Float(-30), to: 34, by: 9).map { ($0, Float(52)) },
            stride(from: Float(10), to: 50, by: 9).map { (Float(-19), $0) },
            stride(from: Float(14), to: 50, by: 9).map { (Float(25), $0) },
        ]
        let dark = SIMD3<Float>(0.010, 0.009, 0.010)
        for r in rows {
            let placed = r.map { (X: $0.0 + rng.range(-0.8, 0.8), d: $0.1) }
            for p in placed {
                let z = depth(p.X, p.d)
                guard z > 4 else { continue }
                solid([world(p.X - 0.06, 3.9, p.d), world(p.X + 0.06, 3.9, p.d), world(p.X + 0.08, 0, p.d), world(p.X - 0.08, 0, p.d)], dark, depth: z)
                solid([world(p.X - 0.22, 4.6, p.d), world(p.X + 0.22, 4.6, p.d), world(p.X + 0.3, 3.9, p.d), world(p.X - 0.3, 3.9, p.d)], dark, depth: z)
                addLightW(p.X, 4.25, p.d, r0 * rng.range(0.5, 0.75), min(1, 22 / z) * rng.range(0.55, 0.9), SIMD3(1.0, 0.74, 0.42))
                // its pool of light on the snow
                let c = world(p.X, 0, p.d)
                let rr = 3.2 / z * focal
                glow(c, SIMD2(rr * 1.6, rr * 0.5), SIMD3(1.0, 0.66, 0.34), 0.16, behind: z > Self.treeZ)
            }
            for (a, b) in zip(placed, placed.dropFirst()) {
                let span = hypot(b.X - a.X, b.d - a.d)
                let n = Int(span / 0.55)
                let sag = rng.range(0.7, 1.1)
                guard n > 1 else { continue }
                for k in 1..<n {
                    let u = Float(k) / Float(n)
                    let X = a.X + (b.X - a.X) * u, d = a.d + (b.d - a.d) * u
                    let z = depth(X, d)
                    guard z > 4 else { continue }
                    let h = 3.85 - sag * 4 * u * (1 - u)
                    let col: SIMD3<Float> = rng.chance(0.9) ? SIMD3(1.0, 0.78, 0.48) : SIMD3(1.0, 0.86, 0.66)
                    addLightW(X, h, d, r0 * rng.range(0.18, 0.23), min(1, 22 / z) * rng.range(0.1, 0.16), col, sparkles: true)
                }
            }
        }
    }

    /// The tree: a tall spruce in the middle of the square, hundreds of coloured bulbs, a star on top.
    private func tree() {
        let xc = treeX, zc = Self.treeZ
        let height = treeHeight, radius = Self.treeRadius
        let needles = SIMD3<Float>(0.004, 0.040, 0.012)
        // body: tiers of drooping branches, each a broad triangle
        for i in 0..<Self.treeTiers {
            let t = treeTier(i)
            let apex = project(xc, t.top, zc)
            let shade = 0.85 + 0.3 * rng.unit()
            solid([apex, apex, project(xc + t.half, t.base, zc), project(xc - t.half, t.base, zc)], needles * shade, depth: zc - 0.01 * Float(i))
        }
        solid([project(xc - 0.2, 1.2, zc), project(xc + 0.2, 1.2, zc), project(xc + 0.25, 0, zc), project(xc - 0.25, 0, zc)],
              SIMD3(0.012, 0.009, 0.008), depth: zc + 0.1)
        // the bulbs: scattered over the cone (more lower down, where it is wider); those round the
        // back are hidden by the needles, those round the sides dimmer
        for _ in 0..<Int(rng.range(340, 420)) {
            let u = sqrt(rng.unit())
            let h = height - 0.4 - u * (height - 1.5)
            let r = (radius * (1 - (h - 0.8) / (height - 0.8)) + 0.2) * rng.range(0.82, 0.98)
            let ang = rng.range(-1.45, 1.45)
            let p = project(xc + r * sin(ang), h + rng.range(-0.15, 0.15), zc - r * cos(ang) * 0.6)
            let tw: Float = rng.chance(0.25) ? rng.range(0.6, 1.6) : 0
            addLight(p, r0 * rng.range(0.22, 0.3), rng.range(0.12, 0.24) * (0.55 + 0.45 * cos(ang)), pick(Self.bulbs),
                     twinkle: tw, sparkles: true)
        }
        addLight(project(xc, height + 0.6, zc), r0 * 0.6, 0.75, SIMD3(1.0, 0.85, 0.5))     // the star
        // a faint glow in the needles, and the light the tree throws on the snow round its foot
        let mid = project(xc, height * 0.42, zc)
        let halfH = height * 0.5 / zc * focal, halfW = radius / zc * focal
        glow(mid, SIMD2(halfW * 0.9, halfH * 0.95), SIMD3(0.3, 1.0, 0.45), 0.07)
        glow(project(xc, 0, zc) + SIMD2(0, 0.01), SIMD2(0.32, 0.06), SIMD3(1.0, 0.7, 0.4), 0.11)
    }

    // MARK: - Frame

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = newAspect
            build()
        }
        elapsed += Double(dt)
        emitter.begin()
        for o in opaque { emitter.shape(o.shape) }
        for g in glows { emitter.shape(g) }
        for i in lights.indices {
            var level: Float = 1
            if lights[i].twinkle > 0 { level = 0.7 + 0.3 * sin(time * lights[i].twinkle + lights[i].phase) }
            if lights[i].sparkles {
                if time >= lights[i].nextSparkle {                  // a new glint starts
                    lights[i].sparkleStart = time
                    lights[i].sparkleKind = rng.chance(0.6) ? 0 : (rng.chance(0.5) ? 1 : 2)
                    lights[i].nextSparkle = time + Self.sparkleLength + rng.range(0.2, 1.8) * Self.sparkleEvery
                }
                let t = (time - lights[i].sparkleStart) / Self.sparkleLength
                if t >= 0 && t < 1 { level *= Self.sparkle(kind: lights[i].sparkleKind, t) }
            }
            let l = lights[i]
            emitter.light(l.pos.x, l.pos.y, l.radius, l.intensity * level, l.color, l.seed)
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
