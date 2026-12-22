//
//  TokyoWorld.swift
//  rain
//
//  "Tokyo" – a narrow street packed with neon, seen from a first-floor window,
//  the camera turned towards one side (left or right, chosen at random).
//  Signs come in many shapes: framed boards, rings, arrows, waves, vertical blade
//  signs with columns of glyphs, LED screens, shop fronts and a gate across the
//  street. Each sign has its own temperament: steady, blinking, pulsing, flickering
//  in bursts, or dead. Everything is mirrored in the wet road.
//

import Foundation
import simd

final class TokyoWorld: SceneWorld {

    private enum Behaviour {
        case steady
        case blink(period: Float, duty: Float)
        case pulse(speed: Float)
        case flicker
        case dead
    }

    private struct Highlight {
        var pos: SIMD2<Float>
        var radius: Float
        var intensity: Float
        var color: SIMD3<Float>
        var seed: Float
    }

    private struct Sign {
        var shapes: [GPUShape] = []           // projected, at full brightness
        var highlights: [Highlight] = []
        var behaviour: Behaviour = .steady
        var level: Float = 1
        var phase: Float = 0
        var burst: [(level: Float, duration: Float)] = []
        var stepLeft: Float = 0
        var nextFlicker: Float = 5
    }

    private struct Car {
        var lane: Float, z: Float, speed: Float
        var oncoming: Bool
        var color: SIMD3<Float>
        var taxi: Bool
        var age: Float
        var seed: Float
    }

    private static let palette: [SIMD3<Float>] = [
        SIMD3(1.0, 0.10, 0.62), SIMD3(0.10, 0.90, 1.0), SIMD3(0.20, 0.38, 1.0), SIMD3(1.0, 0.22, 0.45),
        SIMD3(0.62, 0.25, 1.0), SIMD3(0.55, 1.0, 0.25), SIMD3(1.0, 0.62, 0.10), SIMD3(1.0, 0.05, 0.12),
        SIMD3(1.0, 0.95, 1.0), SIMD3(0.1, 1.0, 0.7),
    ]
    private static let white = SIMD3<Float>(1.0, 0.95, 1.0)
    private static let amber = SIMD3<Float>(1.0, 0.62, 0.10)
    private static let lime = SIMD3<Float>(0.55, 1.0, 0.25)

    private var rng: RandomGenerator
    private let emitter = SceneEmitter()
    private var signs: [Sign] = []
    private var gateBulbs: [Highlight] = []
    private var lamps: [Highlight] = []
    private var signals: [(light: Highlight, reflection: SIMD2<Float>)] = []
    private var cars: [Car] = []
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }
    private var nextCar: Float = 1

    // Camera: above the near pavement, turned towards the opposite facade
    private var yaw: Float = 0.33
    private var camX: Float = -3.8
    private let camH: Float = 4.2
    private let horizon: Float = 0.56
    private let focal: Float = 0.85
    private let R0: Float = 0.045

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    /// Vanishing point of the street (for the purple haze in the shader).
    var sceneParams: SIMD4<Float> { SIMD4(aspect * 0.5 - tan(yaw) * focal, horizon, 0, 0) }

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
    }

    // MARK: - Camera

    private func project(_ p: SIMD3<Float>) -> SIMD3<Float>? {
        let x = p.x - camX, z = p.z
        let xr = x * cos(yaw) - z * sin(yaw)
        let zr = x * sin(yaw) + z * cos(yaw)
        guard zr > 0.4 else { return nil }
        return SIMD3(aspect * 0.5 + xr / zr * focal, horizon + (camH - p.y) / zr * focal, zr)
    }

    private func coc(_ zr: Float) -> Float { R0 * (1 - 0.5 / max(zr, 1)) }

    private func pick() -> SIMD3<Float> { Self.palette[Int(rng.unit() * Float(Self.palette.count)) % Self.palette.count] }

    // MARK: - Sign primitives

    private func tube(_ s: inout Sign, _ a: SIMD3<Float>, _ b: SIMD3<Float>, _ color: SIMD3<Float>,
                      _ intensity: Float, _ width: Float, reflect: Bool = true) {
        guard let pa = project(a), let pb = project(b) else { return }
        let w = width * min(max(10 / ((pa.z + pb.z) * 0.5), 0.35), 1.0)
        s.shapes.append(.tube(SIMD2(pa.x, pa.y), SIMD2(pb.x, pb.y), width: w, color: color, intensity: intensity))
        if reflect, let ra = project(SIMD3(a.x, -a.y, a.z)), let rb = project(SIMD3(b.x, -b.y, b.z)) {
            s.shapes.append(.tube(SIMD2(ra.x, ra.y), SIMD2(rb.x, rb.y), width: w * 1.5, color: color,
                                  intensity: intensity * 0.28, reflection: true))
        }
    }

    private func polyline(_ s: inout Sign, _ pts: [SIMD3<Float>], closed: Bool, _ color: SIMD3<Float>,
                          _ intensity: Float, _ width: Float, reflect: Bool = true) {
        guard pts.count > 1 else { return }
        for i in 0..<(pts.count - 1) { tube(&s, pts[i], pts[i + 1], color, intensity, width, reflect: reflect) }
        if closed { tube(&s, pts[pts.count - 1], pts[0], color, intensity, width, reflect: reflect) }
    }

    private func panel(_ s: inout Sign, _ q: [SIMD3<Float>], _ color: SIMD3<Float>, _ intensity: Float,
                       pattern: Float = 0, reflect: Bool = true) {
        let p = q.compactMap { project($0) }
        guard p.count == 4 else { return }
        s.shapes.append(.panel(p.map { SIMD2($0.x, $0.y) }, color: color, intensity: intensity, pattern: pattern))
        if reflect {
            let r = q.compactMap { project(SIMD3($0.x, -$0.y, $0.z)) }
            if r.count == 4 {
                s.shapes.append(.panel(r.map { SIMD2($0.x, $0.y) }, color: color, intensity: intensity * 0.28,
                                       pattern: pattern, reflection: true))
            }
        }
    }

    private func highlights(_ s: inout Sign, _ pts: [SIMD3<Float>], _ n: Int, _ color: SIMD3<Float>, _ intensity: Float) {
        guard !pts.isEmpty else { return }
        for _ in 0..<n {
            guard let p = project(pts[Int(rng.unit() * Float(pts.count)) % pts.count]) else { continue }
            s.highlights.append(Highlight(pos: SIMD2(p.x, p.y), radius: coc(p.z) * rng.range(0.6, 0.95),
                                          intensity: intensity * rng.range(0.15, 0.4), color: color, seed: rng.unit()))
        }
    }

    private func facade(_ L: Float, _ u: Float, _ v: Float) -> SIMD3<Float> { SIMD3(L, v, u) }

    private func randomBehaviour() -> Behaviour {
        let r = rng.unit()
        if r < 0.55 { return .steady }
        if r < 0.70 { return .blink(period: rng.range(0.6, 2.5), duty: rng.range(0.5, 0.85)) }
        if r < 0.85 { return .flicker }
        if r < 0.95 { return .pulse(speed: rng.range(1.5, 4.0)) }
        return .dead
    }

    // MARK: - Signs

    private func flatSign(_ L: Float, _ u0: Float, _ v0: Float, _ du: Float, _ dv: Float) -> Sign {
        var s = Sign()
        let kinds = ["ring", "frame", "arrow", "screen", "banner", "wave", "double", "triangle", "banner"]
        let kind = kinds[Int(rng.unit() * Float(kinds.count)) % kinds.count]
        let color = pick()
        let I = rng.range(0.7, 1.8)
        let quad = [facade(L, u0, v0), facade(L, u0 + du, v0), facade(L, u0 + du, v0 + dv), facade(L, u0, v0 + dv)]

        switch kind {
        case "ring":
            let r = min(du, dv) / 2, cu = u0 + du / 2, cv = v0 + dv / 2
            let ring = (0..<39).map { i -> SIMD3<Float> in
                let t = Float(i) / 39 * 2 * .pi
                return facade(L, cu + r * cos(t), cv + r * sin(t))
            }
            polyline(&s, ring, closed: true, color, I, 0.0045)
            highlights(&s, ring, 2, color, I)
            if rng.chance(0.5) {
                let r2 = r * 0.62
                let inner = (0..<31).map { i -> SIMD3<Float> in
                    let t = Float(i) / 31 * 2 * .pi
                    return facade(L, cu + r2 * cos(t), cv + r2 * sin(t))
                }
                polyline(&s, inner, closed: true, pick(), I * 0.8, 0.0025)
            }
        case "frame", "double":
            polyline(&s, quad, closed: true, color, I, 0.0045)
            panel(&s, quad, color, I * 0.12, pattern: rng.range(150, 300), reflect: false)
            highlights(&s, quad, 2, color, I)
            if kind == "double" {
                let e: Float = 0.25
                polyline(&s, [facade(L, u0 + e, v0 + e), facade(L, u0 + du - e, v0 + e),
                              facade(L, u0 + du - e, v0 + dv - e), facade(L, u0 + e, v0 + dv - e)],
                         closed: true, pick(), I * 0.8, 0.0022)
            }
        case "arrow":
            let n = Int(rng.range(2, 3.99))
            for k in 0..<n {
                let uu = u0 + Float(k) * du / Float(n)
                let chevron = [facade(L, uu, v0), facade(L, uu + du / Float(n) * 0.8, v0 + dv / 2), facade(L, uu, v0 + dv)]
                polyline(&s, chevron, closed: false, color, I, 0.003)
                highlights(&s, chevron, 1, color, I)
            }
        case "triangle":
            let tri = [facade(L, u0, v0), facade(L, u0 + du, v0), facade(L, u0 + du / 2, v0 + dv)]
            polyline(&s, tri, closed: true, color, I, 0.003)
            highlights(&s, tri, 1, color, I)
        case "wave":
            let pts = (0..<24).map { i -> SIMD3<Float> in
                let u = u0 + du * Float(i) / 23
                return facade(L, u, v0 + dv / 2 + dv * 0.3 * sin((u - u0) / du * 4 * .pi))
            }
            polyline(&s, pts, closed: false, color, I, 0.003)
            highlights(&s, pts, 1, color, I)
        case "screen":
            panel(&s, quad, color, I * 0.55, pattern: -1)
            panel(&s, quad, pick(), I * 0.55, pattern: -2)
            highlights(&s, quad, 2, color, I)
        default: // banner with lettering
            let q = [facade(L, u0, v0), facade(L, u0 + du, v0), facade(L, u0 + du, v0 + dv * 0.45), facade(L, u0, v0 + dv * 0.45)]
            panel(&s, q, color, I * 0.8, pattern: rng.range(60, 140))
            highlights(&s, q, 2, color, I)
        }
        return s
    }

    /// A vertical sign sticking out of the facade, with a column of glyphs.
    private func bladeSign(_ L: Float, _ side: Float, _ Z: Float, _ v0: Float, _ dv: Float, _ width: Float) -> Sign {
        var s = Sign()
        let color = pick()
        let I = rng.range(0.8, 1.9)
        let s0 = L - side * 0.3, s1 = L - side * (0.3 + width)
        let q = [SIMD3(s0, v0, Z), SIMD3(s1, v0, Z), SIMD3(s1, v0 + dv, Z), SIMD3(s0, v0 + dv, Z)]
        panel(&s, q, color, I * 0.35)
        polyline(&s, q, closed: true, color, I, 0.0022)
        highlights(&s, q, 2, color, I)
        let glyph = rng.chance(0.5) ? Self.white : pick()
        let mid = (s0 + s1) / 2
        let n = max(Int(dv / (width * 0.9)), 2)
        for k in 0..<n {
            let cv = v0 + dv * (Float(k) + 0.5) / Float(n)
            let h = dv / Float(n) * 0.36
            for _ in 0..<Int(rng.range(2, 3.99)) {
                if rng.chance(0.5) {
                    let a = rng.range(-0.35, 0.35) * width, vv = cv + rng.range(-h, h)
                    tube(&s, SIMD3(mid + a - width * 0.3, vv, Z), SIMD3(mid + a + width * 0.3, vv, Z), glyph, I * 0.9, 0.0016, reflect: false)
                } else {
                    let a = rng.range(-0.3, 0.3) * width
                    tube(&s, SIMD3(mid + a, cv - h, Z), SIMD3(mid + a, cv + h, Z), glyph, I * 0.9, 0.0016, reflect: false)
                }
            }
        }
        return s
    }

    private func add(_ sign: Sign, behaviour: Behaviour? = nil) {
        var s = sign
        guard !s.shapes.isEmpty || !s.highlights.isEmpty else { return }
        s.behaviour = behaviour ?? randomBehaviour()
        s.phase = rng.range(0, 10)
        s.nextFlicker = rng.range(2, 15)
        signs.append(s)
    }

    // MARK: - Build

    private func build() {
        signs.removeAll(); gateBulbs.removeAll(); lamps.removeAll(); signals.removeAll(); cars.removeAll()

        let turn = rng.range(16, 22) * .pi / 180
        yaw = rng.chance(0.5) ? turn : -turn
        let nearSide: Float = yaw > 0 ? 1 : -1
        camX = -3.8 * nearSide

        for side: Float in [-1, 1] {
            let L = 6 * side
            var z: Float = side == nearSide ? 3 : 14
            while z < 150 {
                for _ in 0..<Int(rng.range(1, 3.99)) where rng.chance(0.75) {
                    add(flatSign(L, z, rng.range(3, 16), rng.range(1.5, 4.5), rng.range(0.9, 3.0)))
                }
                if rng.chance(0.65) {
                    add(bladeSign(L, side, z + rng.range(0, 2), rng.range(3.5, 9), rng.range(3, 8), rng.range(0.7, 1.2)))
                }
                if rng.chance(0.7) && z > 7 {   // shop front at street level
                    var s = Sign()
                    let color = rng.chance(0.25) ? Self.white : pick()
                    let w = rng.range(2, 3.5)
                    let q = [facade(L, z, 0.3), facade(L, z + w, 0.3), facade(L, z + w, 2.6), facade(L, z, 2.6)]
                    panel(&s, q, color, rng.range(0.12, 0.3), pattern: rng.range(40, 90))
                    highlights(&s, q, 1, color, 0.8)
                    add(s, behaviour: .steady)
                }
                z += rng.range(2.2, 5.0) * (1 + z / 80)
            }
        }

        // a neon gate across the street further down
        let gz = rng.range(45, 70)
        var gate = Sign()
        let gateColor = pick()
        let gq = [SIMD3<Float>(-6, 7.2, gz), SIMD3(6, 7.2, gz), SIMD3(6, 9.4, gz), SIMD3(-6, 9.4, gz)]
        panel(&gate, gq, gateColor, 1.2, pattern: 80)
        polyline(&gate, [SIMD3<Float>(-6, 7.0, gz), SIMD3(6, 7.0, gz), SIMD3(6, 9.6, gz), SIMD3(-6, 9.6, gz)],
                 closed: true, Self.white, 0.8, 0.0025)
        highlights(&gate, gq, 4, gateColor, 1.2)
        add(gate, behaviour: .steady)
        for i in 0..<16 {
            let X = -5.6 + 11.2 * Float(i) / 15
            if let p = project(SIMD3(X, 9.9, gz)) {
                gateBulbs.append(Highlight(pos: SIMD2(p.x, p.y), radius: coc(p.z) * 0.7, intensity: 0.35,
                                           color: Self.amber, seed: Float(i) / 16))
            }
        }

        for Z in stride(from: Float(10), to: 60, by: 18) {
            for X: Float in [-4.5, 4.5] {
                if let p = project(SIMD3(X, 6.5, Z)) {
                    lamps.append(Highlight(pos: SIMD2(p.x, p.y), radius: coc(p.z), intensity: 0.6 / (1 + p.z * 0.08),
                                           color: SIMD3(0.85, 0.9, 1.0), seed: rng.unit()))
                }
            }
        }
        for X: Float in [-4.2, 4.2] {
            if let p = project(SIMD3(X, 5.0, 22)), let r = project(SIMD3(X, -5.0, 22)) {
                signals.append((Highlight(pos: SIMD2(p.x, p.y), radius: coc(p.z) * 0.8, intensity: 0.9,
                                          color: .zero, seed: rng.unit()), SIMD2(r.x, r.y)))
            }
        }
        for _ in 0..<Int(rng.range(2, 5)) { spawnCar(randomZ: true) }
    }

    // MARK: - Traffic

    private func spawnCar(randomZ: Bool) {
        let oncoming = rng.chance(0.5)
        let speed = rng.range(7, 13)
        let z: Float = randomZ ? rng.range(8, 100) : (oncoming ? 140 : 5)
        cars.append(Car(lane: oncoming ? -1.6 : 1.6, z: z, speed: speed, oncoming: oncoming,
                        color: oncoming ? SIMD3(1, 0.93, 0.82) : SIMD3(1, 0.04, 0.03),
                        taxi: oncoming && rng.chance(0.5), age: randomZ ? 10 : 0, seed: rng.unit()))
        if cars.count > 10 { cars.removeFirst() }
    }

    private var signalColor: SIMD3<Float> {
        let p = time.truncatingRemainder(dividingBy: 30)
        if p < 14 { return SIMD3(0.1, 1.0, 0.55) }
        if p < 17 { return SIMD3(1.0, 0.62, 0.04) }
        return SIMD3(1.0, 0.06, 0.03)
    }

    // MARK: - Frame

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = newAspect
            build()
        }
        elapsed += Double(dt)

        for i in signs.indices { updateLevel(&signs[i], dt) }

        nextCar -= dt
        if nextCar <= 0 { spawnCar(randomZ: false); nextCar = rng.range(1.5, 5) }
        for i in cars.indices {
            cars[i].age += dt
            cars[i].z += (cars[i].oncoming ? -1 : 1) * cars[i].speed * dt
        }
        cars.removeAll { $0.oncoming ? $0.z < 3 : $0.z > 150 }

        emitter.begin()
        for s in signs {
            for var shape in s.shapes {
                shape.c.w *= s.level
                emitter.shape(shape)
            }
            for h in s.highlights {
                emitter.light(h.pos.x, h.pos.y, h.radius, h.intensity * s.level, h.color, h.seed)
            }
        }
        for b in gateBulbs {   // chasing bulbs
            let on: Float = (time * 1.5 - b.seed).truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : 0.35
            emitter.light(b.pos.x, b.pos.y, b.radius, b.intensity * on, b.color, b.seed)
        }
        for l in lamps { emitter.light(l.pos.x, l.pos.y, l.radius, l.intensity, l.color, l.seed) }
        let sc = signalColor
        for (l, r) in signals {
            emitter.light(l.pos.x, l.pos.y, l.radius, l.intensity, sc, l.seed)
            emitter.light(r.x, r.y, l.radius, l.intensity * 0.15, sc, l.seed + 0.5)
        }
        for c in cars {
            let fade = min(1, c.age * 1.2) * (1 - smoothStep(110, 145, c.z)) * smoothStep(3, 8, c.z)
            for sgn: Float in [-1, 1] {
                guard let p = project(SIMD3(c.lane + sgn * 0.75, 0.7, c.z)) else { continue }
                let I = (c.oncoming ? 1.6 : 1.2) / (1 + p.z * 0.08) * fade
                emitter.light(p.x, p.y, coc(p.z), I, c.color, c.seed + sgn * 0.1)
                for (k, m) in [Float(0.3), 0.15, 0.07].enumerated() {
                    if let r = project(SIMD3(c.lane + sgn * 0.75, -0.7 * (1 + Float(k) * 0.9), c.z)) {
                        emitter.light(r.x, r.y, coc(r.z) * 0.9, I * m, c.color, c.seed + 0.3 + Float(k) * 0.1)
                    }
                }
            }
            if c.taxi, let p = project(SIMD3(c.lane, 1.7, c.z)) {
                emitter.light(p.x, p.y, coc(p.z) * 0.6, 0.8 / (1 + p.z * 0.08) * fade, Self.lime, c.seed + 0.9)
            }
        }
    }

    private func updateLevel(_ s: inout Sign, _ dt: Float) {
        var target: Float = 1
        switch s.behaviour {
        case .steady:
            target = 1
        case .dead:
            target = 0.04
        case .pulse(let speed):
            target = 0.55 + 0.45 * sin(time * speed + s.phase)
        case .blink(let period, let duty):
            target = ((time + s.phase) / period).truncatingRemainder(dividingBy: 1) < duty ? 1 : 0.05
        case .flicker:
            // like a tube with a tired transformer: a burst of quick dropouts, then steady
            if !s.burst.isEmpty {
                s.stepLeft -= dt
                if s.stepLeft <= 0 {
                    s.burst.removeFirst()
                    s.stepLeft = s.burst.first?.duration ?? 0
                }
                target = s.burst.first?.level ?? 1
            } else {
                s.nextFlicker -= dt
                if s.nextFlicker <= 0 {
                    let count = Int(rng.range(2, 7))
                    for _ in 0..<count {
                        s.burst.append((rng.chance(0.75) ? rng.range(0, 0.08) : rng.range(0.15, 0.45), rng.range(0.03, 0.09)))
                        s.burst.append((rng.range(0.7, 1.0), rng.range(0.04, 0.12)))
                    }
                    s.stepLeft = s.burst.first?.duration ?? 0
                    s.nextFlicker = rng.range(3, 14)
                }
            }
        }
        s.level += (target - s.level) * min(1, dt * (target > s.level ? 40 : 90))
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
