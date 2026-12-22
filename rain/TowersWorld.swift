//
//  TowersWorld.swift
//  rain
//
//  "Skyscrapers" – the view from a high floor across a dense city at night.
//  About a hundred towers rise out of a few hundred lower blocks. Their facades
//  are drawn as panels whose windows (lit or dark, warm or cool, whole office
//  floors, crowns on the roofs, windows switching on and off over time) are
//  worked out in the shader. Panels are drawn far to near and opaque, so nearer
//  buildings hide the ones behind them. Distant buildings sink into the haze.
//  Red aviation lights blink on the tallest roofs; the city far below glitters.
//

import Foundation
import simd

final class TowersWorld: SceneWorld {

    private struct Building {
        var d: Float, x: Float, w: Float, depth: Float, h: Float
    }

    private struct Beacon {
        var pos: SIMD2<Float>
        var radius: Float
        var intensity: Float
        var color: SIMD3<Float>
        var seed: Float
        var period: Float      // 0 = steady
        var phase: Float
    }

    private var rng: RandomGenerator
    private let emitter = SceneEmitter()
    private var facades: [GPUShape] = []
    private var beacons: [Beacon] = []
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }

    private var camH: Float = 160
    private var horizon: Float = 0.5
    private var vanishX: Float = 0.9
    private let focal: Float = 0.9

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    /// For the sky and the city on the ground (shader): vanishing x, horizon, camera height, seed.
    var sceneParams: SIMD4<Float> { SIMD4(vanishX, horizon, camH, 0) }

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
    }

    private func gaussian() -> Float {
        let u1 = max(rng.unit(), 1e-6), u2 = rng.unit()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }

    private func lognormal(_ median: Float, _ sigma: Float) -> Float { median * exp(sigma * gaussian()) }

    // MARK: - Build

    private func build() {
        facades.removeAll(); beacons.removeAll()
        camH = rng.range(140, 190)
        horizon = rng.range(0.47, 0.53)
        vanishX = aspect * rng.range(0.42, 0.58)

        var buildings: [Building] = []
        let spread = { (d: Float) -> Float in (0.45 + d / 2600 * 1.5) * 900 }
        for _ in 0..<120 {                      // towers
            let d = 180 + 2420 * pow(rng.unit(), 1.3)
            buildings.append(Building(d: d, x: rng.range(-1, 1) * spread(d), w: rng.range(25, 60),
                                      depth: rng.range(25, 60), h: min(max(lognormal(190, 0.4), 110), 480)))
        }
        for _ in 0..<520 {                      // the dense city they rise from
            let d = 200 + 2800 * pow(rng.unit(), 1.1)
            buildings.append(Building(d: d, x: rng.range(-1, 1) * spread(d), w: rng.range(25, 80),
                                      depth: rng.range(20, 70), h: min(max(lognormal(70, 0.45), 25), 150)))
        }
        for _ in 0..<160 {                      // mid-rise blocks close by, so no street shows at the bottom
            let d = rng.range(120, 420)
            buildings.append(Building(d: d, x: rng.range(-1, 1) * spread(d) * 1.2, w: rng.range(30, 70),
                                      depth: rng.range(25, 60), h: rng.range(70, 140)))
        }
        for _ in 0..<260 {                      // a solid wall of distant buildings along the horizon
            let d = rng.range(2800, 4500)
            let halfView = (aspect * 0.65) / focal * d          // the whole width of the view at that distance
            buildings.append(Building(d: d, x: rng.range(-1, 1) * halfView, w: rng.range(30, 90),
                                      depth: 40, h: min(max(lognormal(110, 0.5), 40), 300)))
        }
        // two big ones framing the view
        buildings.append(Building(d: rng.range(180, 260), x: -rng.range(260, 360), w: 55, depth: 45, h: rng.range(260, 380)))
        buildings.append(Building(d: rng.range(220, 320), x: rng.range(300, 420), w: 50, depth: 50, h: rng.range(220, 340)))
        buildings.sort { $0.d > $1.d }          // far to near: nearer facades are drawn over farther ones

        for b in buildings { addBuilding(b) }
    }

    private func screenX(_ X: Float, _ z: Float) -> Float { vanishX + X / z * focal }
    private func screenY(_ Y: Float, _ z: Float) -> Float { horizon + (camH - Y) / z * focal }
    private func coc(_ d: Float) -> Float { 0.05 * (1 - 0.5 / max(d / 100, 1)) }

    private func addBuilding(_ b: Building) {
        let seed = rng.range(0, 100)
        let pLit = rng.range(0.05, 0.32)
        let office = rng.range(0, 0.18)
        let bright = rng.range(0.18, 0.4) * (1 + 300 / (b.d + 300)) * exp(-b.d / 3500)
        let haze = 1 - exp(-b.d / 1800)
        let crown: Float = b.h > 110 && rng.chance(0.4) ? Float(1 + Int(rng.unit() * 4.999)) : 0
        let floors = max(b.h / 3.8, 10)
        let kind = 3 + haze * 0.49                // facade; distance haze packed into the fraction

        // side face, seen when the building stands to one side of us
        for (Xe, side) in [(b.x - b.w / 2, Float(1)), (b.x + b.w / 2, Float(-1))] where Xe * side > 0 {
            let near = b.d, far = b.d + b.depth
            let quad = [SIMD2(screenX(Xe, far), screenY(b.h, far)), SIMD2(screenX(Xe, near), screenY(b.h, near)),
                        SIMD2(screenX(Xe, near), screenY(0, near)), SIMD2(screenX(Xe, far), screenY(0, far))]
            addFacade(quad, seed: seed + 50, pLit: pLit, office: office, bright: bright * 0.6,
                      cols: max(b.depth / 3.2, 4), floors: floors, crown: 0, kind: kind)
        }

        // front face
        let x0 = screenX(b.x - b.w / 2, b.d), x1 = screenX(b.x + b.w / 2, b.d)
        let yt = screenY(b.h, b.d), yb = screenY(0, b.d)
        addFacade([SIMD2(x0, yt), SIMD2(x1, yt), SIMD2(x1, yb), SIMD2(x0, yb)], seed: seed, pLit: pLit, office: office,
                  bright: bright, cols: max(b.w / 3.2, 4), floors: floors, crown: crown, kind: kind)

        // beacons: red aviation lights, lit crowns, the odd bright window
        let cx = screenX(b.x, b.d), halfW = b.w / 2 / b.d * focal
        if b.h > 200 && (b.d < 1100 || rng.chance(0.2)) {
            beacons.append(Beacon(pos: SIMD2(cx + rng.range(-0.6, 0.6) * halfW, yt - 0.004), radius: coc(b.d) * 0.75,
                                  intensity: 0.9 * (1 + 200 / (b.d + 200)), color: SIMD3(1, 0.05, 0.03),
                                  seed: rng.unit(), period: rng.range(1.4, 2.6), phase: rng.range(0, 3)))
        }
        if crown > 0 && b.d < 800 {
            beacons.append(Beacon(pos: SIMD2(cx + rng.range(-0.6, 0.6) * halfW, yt + 0.01), radius: coc(b.d),
                                  intensity: bright, color: Self.crownColors[Int(crown) - 1] * 0.8,
                                  seed: rng.unit(), period: 0, phase: 0))
        }
        if b.h > 110 && b.d < 1000 && rng.chance(0.2) {
            beacons.append(Beacon(pos: SIMD2(cx + rng.range(-1, 1) * halfW, yt + rng.range(0.02, 0.9) * (b.h / b.d * focal)),
                                  radius: coc(b.d) * 0.8, intensity: rng.range(0.06, 0.14), color: SIMD3(1, 0.8, 0.55),
                                  seed: rng.unit(), period: 0, phase: 0))
        }
    }

    /// Must match `crownColor()` in Shaders.metal.
    private static let crownColors: [SIMD3<Float>] = [
        SIMD3(1.0, 0.85, 0.55), SIMD3(0.6, 0.8, 1.0), SIMD3(1.0, 1.0, 1.0), SIMD3(0.3, 0.6, 1.0), SIMD3(1.0, 0.3, 0.5),
    ]

    private func addFacade(_ q: [SIMD2<Float>], seed: Float, pLit: Float, office: Float, bright: Float,
                           cols: Float, floors: Float, crown: Float, kind: Float) {
        let xs = q.map(\.x), ys = q.map(\.y)
        guard xs.max()! > 0, xs.min()! < aspect, ys.max()! > 0, ys.min()! < 1 else { return }
        facades.append(GPUShape(a: SIMD4(q[0].x, q[0].y, q[1].x, q[1].y),
                                b: SIMD4(q[2].x, q[2].y, q[3].x, q[3].y),
                                c: SIMD4(seed, pLit, office, bright),
                                d: SIMD4(kind, floor(cols), floor(floors), crown)))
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
        for f in facades { emitter.shape(f) }
        for b in beacons {
            var level: Float = 1
            if b.period > 0 {   // aviation light: a short flash, then a pause
                level = ((time + b.phase) / b.period).truncatingRemainder(dividingBy: 1) < 0.35 ? 1 : 0.08
            }
            emitter.light(b.pos.x, b.pos.y, b.radius, b.intensity * level, b.color, b.seed)
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
