//
//  TrafficWorld.swift
//  rain
//
//  Traffic jam ("Korek"): a wet night, three lanes, and we sit in the middle one,
//  looking through our own windscreen. Queues stand ahead on all three lanes,
//  brake lights on, red smeared over the asphalt; the queues creep forward in waves,
//  sometimes the left lane is faster, sometimes the right, sometimes ours. Beyond the
//  median the oncoming carriageway's headlights drift past. Inside the car: the
//  rear-view mirror shows the street behind us (its own little view, painted into the
//  scene texture and picked up by the composite), and the top of the steering wheel.
//
//  World: x across the road (− left), z along it (+ ahead), h up. Distances in metres.
//  Each lane is a chain of cars following one another (a simple car-following model);
//  the lane's own pace, randomly changing, is what its first car aims for.
//

import Foundation
import simd

final class TrafficWorld: SceneWorld {

    // Camera, shared with Shaders.metal (trafficBackground): eye height and focal length.
    static let camHeight: Float = 1.15
    static let focal: Float = 0.92
    static let mirrorFocal: Float = 0.30
    static let maxLights = 1024

    /// The rear-view mirror, in glass units: centre and half size. Must match `trafficMirror` in Shaders.metal.
    static func mirror(aspect: Float) -> (center: SIMD2<Float>, half: SIMD2<Float>) {
        let hw = min(aspect * 0.16, 0.27)
        return (SIMD2(aspect - 0.035 - hw, 0.115), SIMD2(hw, 0.085))
    }

    private static let laneXs: [Float] = [-3.5, 0, 3.5]
    private static let sodium = SIMD3<Float>(1.0, 0.50, 0.15)
    private static let ledWhite = SIMD3<Float>(0.82, 0.90, 1.0)
    private static let tailRed = SIMD3<Float>(1.0, 0.035, 0.02)
    private static let amber = SIMD3<Float>(1.0, 0.50, 0.05)
    private static let heads: [SIMD3<Float>] = [
        SIMD3(1.0, 0.9, 0.74), SIMD3(0.86, 0.93, 1.0), SIMD3(0.8, 0.88, 1.0), SIMD3(1.0, 0.95, 0.88)
    ]
    private static let windowColors: [SIMD3<Float>] = [
        SIMD3(1.0, 0.72, 0.42), SIMD3(1.0, 0.84, 0.60), SIMD3(0.95, 0.62, 0.30), SIMD3(0.78, 0.86, 1.0)
    ]

    private struct Car {
        var z: Float                 // rear bumper
        var v: Float
        var length: Float
        var span: Float, height: Float
        var power: Float, seed: Float
        var head: SIMD3<Float>
        var brake: Float = 1
        var signal: Float = 0        // −1 left, +1 right, 0 none
        var rearFog: Bool = false
        var reaction: Float          // personal sluggishness
        var isUs = false
    }

    private struct Lane {
        var x: Float
        var cars: [Car] = []         // front first
        var pace: Float, target: Float, timer: Float
    }

    private struct Lamp { var x: Float, h: Float, z: Float, color: SIMD3<Float>, power: Float, seed: Float }
    private struct Oncoming { var x: Float, z: Float, v: Float, power: Float, seed: Float, head: SIMD3<Float> }
    private struct Glow { var x: Float, y: Float, color: SIMD3<Float>, power: Float, seed: Float }
    private struct Body { var x0: Float, x1: Float, y0: Float, y1: Float, d: Float }

    private var rng: RandomGenerator
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }

    // per run
    private var horizon: Float = 0.5
    private var vanish: Float = 0.5
    private var baseRadius: Float = 0.058
    private var warmth: Float = 1
    private var sodiumShare: Float = 0.6

    private var lanes: [Lane] = []
    private var lamps: [Lamp] = []
    private var oncoming: [Oncoming] = []
    private var glows: [Glow] = []
    private var nextOncoming: Float = 1
    private var signalZ: Float = 100
    private var signalOffset: Float = 0
    private var eyeZ: Float = 0

    private var lights: [GPUBokeh] = []
    private var shapes: [GPUShape] = []
    private var bodies: [Body] = []
    private var mirrorBodies: [Body] = []
    private(set) var opaqueShapeCount = 0
    private var mirrorBox = SIMD4<Float>(0, 0, 0, 0)   // centre, half size (glass units)

    var keepClockCornerClear = false

    /// vanishX fraction, horizon, haze warmth, distance driven (for the lane markings).
    var sceneParams: SIMD4<Float> { SIMD4(vanish, horizon, warmth, eyeZ.truncatingRemainder(dividingBy: 900)) }

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
        lights.reserveCapacity(Self.maxLights)
        shapes.reserveCapacity(512)
    }

    // MARK: - Setup

    private func build() {
        horizon = rng.range(0.46, 0.53)
        vanish = 0.5 + rng.range(-0.04, 0.04)
        baseRadius = rng.range(0.05, 0.066)
        let warmths: [Float] = [1.0, 0.7, 0.3]
        warmth = warmths[Int(rng.unit() * 3) % 3]
        sodiumShare = warmth > 0.9 ? 0.95 : (warmth > 0.5 ? 0.6 : 0.1)
        elapsed = 0
        eyeZ = 2.3

        lanes = Self.laneXs.map { x in
            Lane(x: x, pace: rng.range(0.3, 2.5), target: rng.range(0, 3), timer: rng.range(3, 12))
        }
        for li in lanes.indices {
            var z: Float = -95
            var cars: [Car] = []
            while z < 165 {
                var c = makeCar(z: z, v: lanes[li].pace)
                if li == 1 && z > -6 && !cars.contains(where: { $0.isUs }) {
                    c = makeCar(z: z, v: lanes[li].pace)
                    c.isUs = true; c.length = 4.5
                }
                cars.append(c)
                z = c.z + c.length + gap(for: c.v)
            }
            lanes[li].cars = cars.reversed()
        }

        lamps.removeAll()
        for side: Float in [-1, 1] {
            let sod = rng.chance(sodiumShare)
            let spacing = rng.range(22, 34)
            var z = rng.range(-100, -80)
            while z < 170 {
                lamps.append(Lamp(x: side * rng.range(12.5, 14), h: rng.range(7.5, 9), z: z,
                                  color: (sod ? Self.sodium : Self.ledWhite) * rng.range(0.9, 1.05),
                                  power: rng.range(0.9, 1.2), seed: rng.unit()))
                z += spacing * rng.range(0.9, 1.1)
            }
        }

        oncoming.removeAll()
        for _ in 0..<Int(rng.range(3, 8)) { spawnOncoming(z: eyeZ + rng.range(-90, 150)) }

        glows.removeAll()
        for _ in 0..<Int(rng.range(8, 22)) {
            let x = rng.range(0, aspect)
            let side = abs(x / aspect - vanish) * 2
            let y = horizon - (side > 0.35 ? rng.range(0.04, 0.3) : rng.range(0.02, 0.08))
            glows.append(Glow(x: x, y: y, color: Self.windowColors[Int(rng.unit() * 4) % 4],
                              power: rng.range(0.1, 0.3), seed: rng.unit()))
        }

        signalZ = eyeZ + rng.range(60, 110)
        signalOffset = rng.range(0, 30)
    }

    private func gap(for v: Float) -> Float { rng.range(1.8, 4.2) + v * 1.2 }

    private func makeCar(z: Float, v: Float) -> Car {
        // passenger cars only: anything taller reads as a dark blot in the mirror
        return Car(z: z, v: v, length: rng.range(4.1, 4.9),
                   span: rng.range(0.6, 0.75), height: rng.range(0.75, 0.95),
                   power: rng.range(0.8, 1.15), seed: rng.unit(), head: Self.heads[Int(rng.unit() * 4) % 4],
                   brake: 1, signal: rng.chance(0.05) ? (rng.chance(0.5) ? -1 : 1) : 0,
                   rearFog: rng.chance(0.04), reaction: rng.range(0.8, 1.3))
    }

    private func spawnOncoming(z: Float) {
        oncoming.append(Oncoming(x: -(rng.chance(0.5) ? rng.range(10.8, 12.5) : rng.range(14, 16.5)), z: z,
                                 v: rng.range(9, 14), power: rng.range(0.8, 1.1), seed: rng.unit(),
                                 head: Self.heads[Int(rng.unit() * 4) % 4]))
    }

    // MARK: - Simulation

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            build()
        }
        let dt = min(dt, 0.1)
        elapsed += Double(dt)
        updateLanes(dt: dt)
        updateScenery(dt: dt)
        rebase()
        emitAll()
    }

    private func updateLanes(dt: Float) {
        for li in lanes.indices {
            // each lane has its own pace: crawling, stopping, picking up again
            lanes[li].timer -= dt
            if lanes[li].timer <= 0 {
                lanes[li].target = rng.chance(0.35) ? 0 : rng.range(0.6, 3.6)
                lanes[li].timer = rng.range(5, 16)
            }
            lanes[li].pace += (lanes[li].target - lanes[li].pace) * min(1, dt * 0.4)

            var cars = lanes[li].cars
            for i in cars.indices {
                var c = cars[i]
                let desired: Float
                if i == 0 {
                    desired = lanes[li].pace
                } else {
                    let lead = cars[i - 1]
                    let room = lead.z - (c.z + c.length)
                    desired = min(max(0, (room - 2.0) / (1.3 * c.reaction)), 4.5)
                }
                let a = min(max((desired - c.v) * 1.2 / c.reaction, -3.5), 1.2)
                c.v = max(0, c.v + a * dt)
                c.z += c.v * dt
                if i > 0 { c.z = min(c.z, cars[i - 1].z - c.length - 0.8) }
                let braking: Float = (a < -0.25 || c.v < 0.15) ? 1 : 0
                c.brake += (braking - c.brake) * min(1, dt * 8)
                cars[i] = c
            }
            lanes[li].cars = cars
        }
        if let us = lanes[1].cars.first(where: { $0.isUs }) { eyeZ = us.z + 2.3 }

        // keep every lane populated from far behind us to far ahead
        for li in lanes.indices {
            var cars = lanes[li].cars
            if let first = cars.first, first.z - eyeZ < 150 {
                cars.insert(makeCar(z: first.z + first.length + gap(for: first.v), v: first.v), at: 0)
            }
            if cars.count > 1, let first = cars.first, !first.isUs, first.z - eyeZ > 170 {
                cars.removeFirst()
            }
            if let last = cars.last, last.z + last.length - eyeZ > -85 {
                var c = makeCar(z: 0, v: last.v)
                c.z = last.z - gap(for: last.v) - c.length
                cars.append(c)
            }
            if cars.count > 1, let last = cars.last, !last.isUs, last.z + last.length - eyeZ < -100 {
                cars.removeLast()
            }
            lanes[li].cars = cars
        }
    }

    /// Now and then moves the whole street back towards zero: far from it a Float could no longer
    /// hold a crawling car's small steps. (900 m: the period of the lane markings, see sceneParams.)
    private func rebase() {
        let shift: Float = 900
        guard eyeZ > 2 * shift else { return }
        eyeZ -= shift
        signalZ -= shift
        for li in lanes.indices { for i in lanes[li].cars.indices { lanes[li].cars[i].z -= shift } }
        for i in lamps.indices { lamps[i].z -= shift }
        for i in oncoming.indices { oncoming[i].z -= shift }
    }

    private func updateScenery(dt: Float) {
        // lamps behind us move to the front
        for left in [true, false] {
            var front = -Float.infinity
            for l in lamps where (l.x < 0) == left { front = max(front, l.z) }
            for i in lamps.indices where (lamps[i].x < 0) == left && lamps[i].z - eyeZ < -100 {
                front += rng.range(22, 34)
                lamps[i].z = front
            }
        }
        for i in oncoming.indices { oncoming[i].z -= oncoming[i].v * dt }
        oncoming.removeAll { $0.z - eyeZ < -95 }
        nextOncoming -= dt
        if nextOncoming <= 0 {
            spawnOncoming(z: eyeZ + 165)
            nextOncoming = rng.range(1.5, 7)
        }
        // we drive under the light and it leaves the view; the next one fades in from far away
        if signalZ - eyeZ < 5 { signalZ = eyeZ + rng.range(150, 190) }
    }

    // MARK: - Projection

    private func project(_ x: Float, _ h: Float, _ d: Float) -> SIMD2<Float> {
        SIMD2(aspect * vanish + x / d * Self.focal, horizon + (Self.camHeight - h) / d * Self.focal)
    }

    /// Into the mirror: the street behind us, `d` metres back. Left stays left in a mirror.
    private func projectMirror(_ x: Float, _ h: Float, _ d: Float) -> SIMD2<Float> {
        let m = Self.mirror(aspect: aspect)
        return SIMD2(m.center.x + x / d * Self.mirrorFocal,
                     m.center.y + 0.006 + (Self.camHeight - h) / d * Self.mirrorFocal)
    }

    private func coc(_ d: Float) -> Float { baseRadius * (1 - 0.5 / max(d, 1)) }
    private func far(_ d: Float) -> Float { (1 - smoothStep(70, 130, d)) * exp(-d / 40) }

    // MARK: - Emission

    private func emit(_ p: SIMD2<Float>, _ r: Float, _ intensity: Float, _ color: SIMD3<Float>, _ seed: Float) {
        guard intensity > 0.004, r > 0.001, lights.count < Self.maxLights else { return }
        guard p.x > -r, p.x < aspect + r, p.y > -r, p.y < 1 + r else { return }
        if seed < 10 {
            if keepClockCornerClear && p.x > aspect - 0.62 && p.y < 0.33 { return }
            // wholly behind the rear-view mirror: never seen, so don't spend fill rate on it
            if abs(p.x - mirrorBox.x) < mirrorBox.z - r - 0.02 && abs(p.y - mirrorBox.y) < mirrorBox.w - r - 0.02 { return }   // 0.02: room for the camera drift
        }
        lights.append(GPUBokeh(a: SIMD4(p.x, p.y, r, intensity), b: SIMD4(color.x, color.y, color.z, seed)))
    }

    private func hidden(_ p: SIMD2<Float>, _ d: Float, in list: [Body]) -> Bool {
        for b in list where b.d < d - 1 && p.x > b.x0 && p.x < b.x1 && p.y > b.y0 && p.y < b.y1 { return true }
        return false
    }

    /// A light ahead and its smear in the wet asphalt.
    private func emitAhead(_ x: Float, _ h: Float, _ d: Float, _ r: Float, _ intensity: Float,
                           _ color: SIMD3<Float>, _ seed: Float) {
        guard d > 1.5, intensity > 0.004 else { return }
        let p = project(x, h, d)
        if hidden(p, d, in: bodies) { return }
        emit(p, r, intensity, color, seed)
        let n = d < 25 ? 4 : (d < 60 ? 2 : 1)
        for k in 1...n {
            let t = Float(k) / Float(n)
            let q = project(x, -h * (0.25 + 2.2 * t), d)
            if hidden(q, d, in: bodies) { continue }
            emit(q, r * (0.55 - 0.15 * t), intensity * 0.09 * (1.15 - t) * (n == 1 ? 1.5 : 1),
                 color, seed + 0.1 * Float(k))
        }
    }

    /// A light behind us, seen in the rear-view mirror. Its seed is shifted by 20: anything ≥ 10 marks a mirror
    /// light (the shaders keep it in the glass), and the callers' small ± offsets must never pull it below that.
    private func emitBehind(_ x: Float, _ h: Float, _ d: Float, _ intensity: Float, _ color: SIMD3<Float>, _ seed: Float) {
        guard d > 1.5 else { return }
        let m = Self.mirror(aspect: aspect)
        let p = projectMirror(x, h, d)
        guard abs(p.x - m.center.x) < m.half.x + 0.01, abs(p.y - m.center.y) < m.half.y + 0.01 else { return }
        if hidden(p, d, in: mirrorBodies) { return }
        let r = 0.0065 * (1 - 0.5 / max(d, 1))
        let fade = 1 - smoothStep(60, 95, d)
        emit(p, r, intensity * fade, color, seed + 20)
        let q = projectMirror(x, -h * 0.9, d)
        emit(q, r * 0.6, intensity * fade * 0.12, color, seed + 20.4)
    }

    /// A car's dark silhouette — body, and a narrower cabin on top — through a projection of
    /// (offset across the car, height). Returns its bounding box (x0, y0, x1, y1) and the panels.
    private func carBody(_ proj: (Float, Float) -> SIMD2<Float>) -> (SIMD4<Float>, [GPUShape]) {
        let bw: Float = 0.92, bh: Float = 1.45, waist: Float = 0.9
        let dark = SIMD3<Float>(0.010, 0.009, 0.010)
        let tl = proj(-bw, bh), br = proj(bw, 0), mid = proj(0, waist).y
        let ct = proj(-bw * 0.78, bh), cb = proj(bw * 0.78, waist)
        return (SIMD4(tl.x, tl.y, br.x, br.y), [
            .panel([SIMD2(tl.x, mid), SIMD2(br.x, mid), br, SIMD2(tl.x, br.y)], color: dark, intensity: 1, kind: 5),
            .panel([ct, SIMD2(cb.x, ct.y), SIMD2(cb.x, mid), SIMD2(ct.x, mid)], color: dark, intensity: 1, kind: 5),
        ])
    }

    private func emitAll() {
        let m = Self.mirror(aspect: aspect)
        mirrorBox = SIMD4(m.center.x, m.center.y, m.half.x, m.half.y)
        lights.removeAll(keepingCapacity: true)
        shapes.removeAll(keepingCapacity: true)
        bodies.removeAll(keepingCapacity: true)
        mirrorBodies.removeAll(keepingCapacity: true)

        // bodies of the cars ahead (they hide what is behind them) and behind (in the mirror)
        struct Ahead { var lane: Float; var car: Car; var d: Float }
        var ahead: [Ahead] = []
        for lane in lanes {
            for c in lane.cars where !c.isUs {
                let d = c.z - eyeZ
                if d > 2.5 && d < 150 { ahead.append(Ahead(lane: lane.x, car: c, d: d)) }
                let db = eyeZ - (c.z + c.length)
                if db > 1.5 && db < 45 {
                    let (rect, parts) = carBody { x, h in self.projectMirror(lane.x + x, h, db) }
                    mirrorBodies.append(Body(x0: rect.x, x1: rect.z, y0: rect.y, y1: rect.w, d: db))
                    // its dark shape in the mirror (d.w = 2: a mirror shape, no parallax, clipped to the glass)
                    for var sh in parts { sh.d.w = 2; shapes.append(sh) }
                }
            }
        }
        ahead.sort { $0.d > $1.d }                       // far to near: nearer bodies drawn over farther
        for a in ahead where a.d < 90 {
            let (rect, parts) = carBody { x, h in self.project(a.lane + x, h, a.d) }
            bodies.append(Body(x0: rect.x, x1: rect.z, y0: rect.y, y1: rect.w, d: a.d))
            shapes.append(contentsOf: parts)
        }
        opaqueShapeCount = shapes.count

        // the wet road under the nearest cars: a red glow when they brake, our own low beams before them
        for a in ahead where a.d < 30 {
            let g = a.car.brake * a.car.power * 0.05 / (1 + a.d * 0.08)
            guard g > 0.002 else { continue }
            let p0 = project(a.lane - 1.3, 0, a.d), p1 = project(a.lane + 1.3, 0, a.d)
            let p2 = project(a.lane + 1.6, 0, max(a.d - 4, 1.6)), p3 = project(a.lane - 1.6, 0, max(a.d - 4, 1.6))
            shapes.append(.panel([p0, p1, p2, p3], color: Self.tailRed, intensity: g, kind: 4))
        }
        let pool0 = project(-1.6, 0, 9), pool1 = project(1.6, 0, 9)
        let pool2 = project(2.2, 0, 2.4), pool3 = project(-2.2, 0, 2.4)
        shapes.append(.panel([pool0, pool1, pool2, pool3], color: SIMD3(0.95, 0.93, 0.88), intensity: 0.05, kind: 4))

        // ── ahead, near to far so the closest lights claim the budget first
        for a in ahead.reversed() {
            let c = a.car, d = a.d
            let near = d < 10
            let r = coc(d) * (near ? 1.1 : 1.0)
            let i = c.power * (0.9 + 1.5 * c.brake) / (1 + d * 0.04) * far(d) * (near ? 1.3 : 1)
            for s: Float in [-1, 1] {
                emitAhead(a.lane + s * c.span, c.height, d, r, i, Self.tailRed, c.seed + s * 0.1)
            }
            if c.brake > 0.05 {                    // third brake light, high in the rear window
                emitAhead(a.lane, c.height + 0.5, d, r * 0.5, i * 0.4 * c.brake, Self.tailRed, c.seed + 0.3)
            }
            if c.rearFog { emitAhead(a.lane - c.span * 0.6, 0.45, d, r * 0.8, i * 0.7, Self.tailRed, c.seed + 0.6) }
            if c.signal != 0 && (time * 1.4 + c.seed).truncatingRemainder(dividingBy: 1) < 0.5 {
                emitAhead(a.lane + c.signal * (c.span + 0.08), c.height + 0.02, d, r * 0.8,
                          max(i, 0.5) * 1.1, Self.amber, c.seed + 0.7)
            }
        }

        // oncoming carriageway on our left: headlights ahead, taillights in the mirror
        for o in oncoming {
            let d = o.z - eyeZ
            if d > 2 {
                let i = o.power * 2.2 / (1 + d * 0.05) * far(d)
                for s: Float in [-1, 1] { emitAhead(o.x + s * 0.75, 0.65, d, coc(d) * 0.9, i, o.head, o.seed + s * 0.1) }
            } else if d < -2 {
                for s: Float in [-1, 1] { emitBehind(o.x + s * 0.75, 0.8, -d - 4.5, o.power * 0.9, Self.tailRed, o.seed + s * 0.1) }
            }
        }

        // street lamps, the traffic light at the next junction, lit windows far away
        for l in lamps {
            let d = l.z - eyeZ
            if d > 2 {
                emitAhead(l.x, l.h, d, coc(d) * (0.9 + 0.2 * l.seed),
                          l.power * 2.4 / (1 + d * 0.09) * far(d), l.color, l.seed)
            } else if d < -2 {
                emitBehind(l.x, l.h, -d, l.power * 2.0 / (1 + -d * 0.09), l.color, l.seed)
            }
        }
        let phase = (time + signalOffset).truncatingRemainder(dividingBy: 30)
        let signalColor: SIMD3<Float> = phase < 14 ? SIMD3(0.1, 1, 0.55) : (phase < 17 ? SIMD3(1, 0.62, 0.04) : SIMD3(1, 0.05, 0.03))
        let sd = signalZ - eyeZ
        for s: Float in [-1, 1] { emitAhead(s * 7.5, 5.0, sd, coc(sd) * 0.85, 0.9 * (1 - smoothStep(100, 150, sd)), signalColor, 0.77 + s * 0.1) }
        for g in glows { emit(SIMD2(g.x, g.y), baseRadius * (0.5 + 0.3 * g.seed), g.power, g.color, g.seed) }

        // ── behind us, in the mirror: the queues' headlights
        for lane in lanes {
            for c in lane.cars where !c.isUs {
                let d = eyeZ - (c.z + c.length)
                guard d > 1.5, d < 95 else { continue }
                let i = c.power * 2.4 / (1 + d * 0.05)
                for s: Float in [-1, 1] { emitBehind(lane.x + s * (c.span + 0.05), 0.68, d, i, c.head, c.seed + s * 0.1) }
            }
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        let n = min(capacity, lights.count)
        for i in 0..<n { p[i] = lights[i] }
        return n
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        let n = min(capacity, shapes.count)
        for i in 0..<n { p[i] = shapes[i] }
        return n
    }
}
