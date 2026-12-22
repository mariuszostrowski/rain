//
//  LandingWorld.swift
//  rain
//
//  "Landing" – night at the end of a runway, seen from a low window just short of
//  the threshold, looking along the runway into the distance. Edge lights run away
//  to the vanishing point, single lamps flash now and then, a taxiway glows red off
//  to the side. Every 16–20 seconds a big, lit passenger jet comes in from behind
//  the camera, passes right over our heads into view from beyond the top of the
//  screen, descends on the 3° glide path, touches down and rolls away along the
//  runway, shrinking into the rain before it turns off and the next one appears.
//

import Foundation
import simd

final class LandingWorld: SceneWorld {

    private struct Lamp {
        var p: SIMD3<Float>
        var intensity: Float
        var color: SIMD3<Float>
        var size: Float
        var reflect: Float
        var seed: Float
    }

    private struct Blink {
        var p: SIMD3<Float>
        var age: Float
        var duration: Float
        var seed: Float
    }

    private static let white = SIMD3<Float>(1.0, 0.95, 0.85)
    private static let green = SIMD3<Float>(0.2, 1.0, 0.45)
    private static let red = SIMD3<Float>(1.0, 0.07, 0.04)
    private static let strobe = SIMD3<Float>(0.9, 0.95, 1.0)

    private var rng: RandomGenerator
    private let emitter = SceneEmitter()
    private var lamps: [Lamp] = []
    private var blinkSpots: [SIMD3<Float>] = []     // lamps that may flash on their own
    private var blinks: [Blink] = []
    private var nextBlink: Float = 0
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }
    private var reflectScale: Float = 1             // the aircraft only mirrors in the runway when it is low

    // camera: low, just short of the threshold, a little to one side, looking down the runway
    private var camX: Float = 10
    private var yaw: Float = 0
    private var camH: Float = 6
    private var horizon: Float = 0.55
    private var focal: Float = 1.2
    private let R0: Float = 0.05
    private var Zt: Float = 60                      // the threshold, in front of us
    private var touchdown: Float = 310              // touchdown point on the runway
    private var runwayWidth: Float = 45
    private var skySeed: Float = 0

    // the aircraft: nil when none is in sight
    private var planeZ: Float?
    private var planeSpeed: Float = 0
    private var planeAge: Float = 0
    private var planeSeed: Float = 0
    private var nextPlane: Float = 0
    private let approachSpeed: Float = 66           // m/s, about 130 knots
    private let taxiSpeed: Float = 12
    private let braking: Float = 3.5                // m/s² after touchdown
    private let spawnZ: Float = -60                 // behind and above us, out of view
    private let lifetime: Float = 15                // it turns off the runway before the next one

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    var sceneParams: SIMD4<Float> { SIMD4(horizon, skySeed, 0, 0) }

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

    // MARK: - Build

    private func build() {
        lamps.removeAll(); blinkSpots.removeAll(); blinks.removeAll()
        // a different airfield and viewpoint every time; always close to the centreline,
        // so the jet passes right over us
        let side: Float = rng.chance(0.5) ? 1 : -1
        camX = side * rng.range(0.5, 3)
        yaw = (rng.unit() * 2 - 1) * 1.6 * .pi / 180
        camH = rng.range(4, 9)
        horizon = rng.range(0.50, 0.60)
        focal = rng.range(1.0, 1.35)
        Zt = rng.range(35, 95)
        touchdown = Zt + rng.range(220, 290)
        runwayWidth = [30, 45, 45, 60][Int(rng.unit() * 4) % 4]
        skySeed = rng.range(0, 100)
        let RW = runwayWidth

        func lamp(_ X: Float, _ Y: Float, _ Z: Float, _ I: Float, _ col: SIMD3<Float>,
                  size: Float = 1, reflect: Float = 0.22) {
            lamps.append(Lamp(p: SIMD3(X, Y, Z), intensity: I, color: col, size: size, reflect: reflect, seed: rng.unit()))
        }

        let bar = Int(rng.range(8, 14))
        for k in 0..<bar {                                      // green threshold bar
            lamp(-RW / 2 + 1 + Float(k) * (RW - 2) / Float(bar - 1), 0.3, Zt, 0.8, Self.green, size: 0.95)
        }
        if rng.chance(0.7) {
            for k: Float in [-1, 1] {                           // wing bars
                for m in 0..<Int(rng.range(3, 6)) { lamp(k * (RW / 2 + 3 + Float(m) * 3), 0.3, Zt, 0.7, Self.green, size: 0.9) }
            }
        }
        let spacing = rng.range(50, 75), reach = rng.range(350, 600)
        for ze in stride(from: Zt + spacing, to: Zt + reach, by: spacing) {   // a few edge lights, fading into the rain
            for X in [-RW / 2, RW / 2] {
                lamp(X, 0.4, ze, 0.35 * exp(-ze / 450), Self.white, reflect: 0.12)
                blinkSpots.append(SIMD3(X, 0.6, ze))
            }
        }
        let papiSide: Float = rng.chance(0.5) ? 1 : -1
        for (k, col) in [Self.white, Self.white, Self.red, Self.red].enumerated() {   // PAPI
            lamp(papiSide * (RW / 2 + 15 + Float(k) * 9), 0.8, touchdown, 0.5, col, size: 0.9)
        }
        let taxiSide: Float = rng.chance(0.5) ? 1 : -1          // taxiway off to one side
        let taxiX = taxiSide * rng.range(100, 220), taxiStep = rng.range(50, 90)
        for Z in stride(from: rng.range(0, 60), to: rng.range(450, 900), by: taxiStep) {
            lamp(taxiX, 0.3, Z, 0.25, Self.red, size: 0.85, reflect: 0.12)
            blinkSpots.append(SIMD3(taxiX, 0.5, Z))
        }
        if rng.chance(0.6) {                                    // a lit apron and hangars on the far side
            let ax = -taxiSide * rng.range(260, 600), az = rng.range(250, 900)
            for _ in 0..<Int(rng.range(4, 10)) {
                lamp(ax + rng.range(-120, 120), rng.range(8, 22), az + rng.range(-80, 80), rng.range(0.25, 0.5),
                     SIMD3(1.0, 0.62, 0.28), size: 1.0, reflect: 0.18)
            }
        }
        for _ in 0..<Int(rng.range(10, 30)) {                   // villages and roads, off to the sides
            let sx: Float = rng.chance(0.5) ? 1 : -1
            lamp(sx * rng.range(600, 3000), rng.range(2, 20), rng.range(3000, 6000), rng.range(0.08, 0.25),
                 rng.chance(0.5) ? SIMD3(1.0, 0.7, 0.35) : SIMD3(0.9, 0.9, 1.0), size: 0.9, reflect: 0.05)
        }

        // the first jet comes over us 3–4 s after the saver starts (about 1 s from spawn to view)
        planeZ = nil
        nextPlane = rng.range(2, 3)
        nextBlink = rng.range(0.2, 0.8)
    }

    // MARK: - Frame

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = newAspect
            build()
        }
        elapsed += Double(dt)

        // a new aircraft every 16–20 s; each one is gone before the next appears
        nextPlane -= dt
        if nextPlane <= 0 {
            planeZ = spawnZ
            planeSpeed = approachSpeed
            planeAge = 0
            planeSeed = rng.unit()
            nextPlane = rng.range(16, 20)
        }
        if let z = planeZ {
            if z > touchdown { planeSpeed = max(taxiSpeed, planeSpeed - braking * dt) }
            planeZ = z + planeSpeed * dt
            planeAge += dt
            if planeAge > lifetime { planeZ = nil }
        }

        // single lamps flashing at random
        nextBlink -= dt
        if nextBlink <= 0, !blinkSpots.isEmpty {
            let p = blinkSpots[Int(rng.unit() * Float(blinkSpots.count)) % blinkSpots.count]
            blinks.append(Blink(p: p, age: 0, duration: rng.range(0.08, 0.2), seed: rng.unit()))
            nextBlink = rng.range(0.25, 1.1)
        }
        for i in blinks.indices { blinks[i].age += dt }
        blinks.removeAll { $0.age > $0.duration }

        emitter.begin()
        for l in lamps { light(l.p, l.intensity, l.color, size: l.size, reflect: l.reflect, seed: l.seed) }
        for b in blinks {
            let k = 1 - b.age / b.duration
            light(b.p, 1.6 * k, Self.strobe, size: 1.05, reflect: 0.2, seed: b.seed)
        }

        if let z = planeZ { aircraft(at: z) }
    }

    private func light(_ p: SIMD3<Float>, _ intensity: Float, _ color: SIMD3<Float>,
                       size: Float = 1, reflect: Float = 0.22, seed: Float) {
        guard intensity > 0.001, let q = project(p) else { return }
        let fade = 1 / (1 + q.z * 0.0015)
        emitter.light(q.x, q.y, coc(q.z) * size, intensity * fade, color, seed)
        if reflect * reflectScale > 0.002, let r = project(SIMD3(p.x, -p.y - 1.5, p.z)) {      // the wet tarmac mirrors it
            emitter.light(r.x, r.y, coc(r.z) * size * 0.9, intensity * fade * reflect * reflectScale, color, seed + 0.5)
        }
    }

    /// Height of the wheels above the runway at distance `z`: 3° glide, flare, then on the ground.
    private func gearHeight(_ z: Float) -> Float {
        let d = touchdown - z
        let t = tan(3 * Float.pi / 180)
        if d <= 0 { return 0 }
        return t * (d > 60 ? d - 30 : d * d / 120)
    }

    /// A flat, faintly lit part of the airframe.
    private func skin(_ pts: [SIMD3<Float>], _ color: SIMD3<Float>, _ intensity: Float) {
        var q: [SIMD2<Float>] = []
        var zr: Float = 0
        for p in pts {
            guard let r = project(p) else { return }
            q.append(SIMD2(r.x, r.y)); zr += r.z
        }
        let I = intensity / (1 + zr / Float(pts.count) * 0.004)
        emitter.shape(.panel(q, color: color, intensity: I))
    }

    private func edge(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ width: Float, _ color: SIMD3<Float>, _ intensity: Float) {
        guard let p = project(a), let q = project(b) else { return }
        let w = width / ((p.z + q.z) * 0.5) * focal
        let I = intensity / (1 + (p.z + q.z) * 0.002)
        emitter.shape(.tube(SIMD2(p.x, p.y), SIMD2(q.x, q.y), width: max(w, 0.0015), color: color, intensity: I))
    }

    /// The airframe, lit by the airfield, its logo lights and wing lights.
    private func airframe(z: Float, centre c: Float, light out: Float) {
        let hull = SIMD3<Float>(0.55, 0.62, 0.75)
        let I = out
        skin([SIMD3(-2, c - 1.8, z - 16), SIMD3(2, c - 1.8, z - 16),
              SIMD3(2, c - 1.8, z + 18), SIMD3(-2, c - 1.8, z + 18)], hull, 0.08 * I)               // belly
        skin([SIMD3(-1.2, c - 1, z - 22), SIMD3(1.2, c - 1, z - 22),
              SIMD3(2, c - 1.8, z - 16), SIMD3(-2, c - 1.8, z - 16)], hull, 0.06 * I)               // tail cone
        skin([SIMD3(-2.1, c - 2.1, z - 8), SIMD3(2.1, c - 2.1, z - 8),
              SIMD3(2.1, c + 2.1, z - 8), SIMD3(-2.1, c + 2.1, z - 8)], hull, 0.05 * I)             // fuselage seen from behind
        for k: Float in [-1, 1] {
            skin([SIMD3(k * 2, c - 1.2, z + 4), SIMD3(k * 17, c + 0.4, z - 9),
                  SIMD3(k * 17, c + 0.4, z - 11.5), SIMD3(k * 2, c - 1.2, z - 4)], hull, 0.07 * I)  // wings
            edge(SIMD3(k * 2.2, c - 1.1, z + 4), SIMD3(k * 16.5, c + 0.4, z - 9), 0.35,
                 SIMD3(0.85, 0.88, 0.95), 0.16 * I)                                                  // lit leading edge
            skin([SIMD3(k * 1.5, c + 0.4, z - 15), SIMD3(k * 7, c + 1, z - 19.5),
                  SIMD3(k * 7, c + 1, z - 21), SIMD3(k * 1.2, c + 0.4, z - 20)], hull, 0.05 * I)    // stabilisers
            skin([SIMD3(k * 6 - 1.3, c - 3.8, z + 1), SIMD3(k * 6 + 1.3, c - 3.8, z + 1),
                  SIMD3(k * 6 + 1.3, c - 1.4, z + 1), SIMD3(k * 6 - 1.3, c - 1.4, z + 1)], hull, 0.06 * I)   // engines
        }
        let logo = SIMD3<Float>(1.0, 0.93, 0.82)
        skin([SIMD3(0.3, c + 1.8, z - 13), SIMD3(0.3, c + 10, z - 18.5),
              SIMD3(0.3, c + 10, z - 21), SIMD3(0.3, c + 1.8, z - 20)], logo, 0.22 * I)             // fin in its logo lights
        edge(SIMD3(0, c + 2, z - 17), SIMD3(0, c + 9.8, z - 20), 0.9, logo, 0.25 * I)
        for i in 0..<14 {                                                                           // cabin windows
            let wz = z - 12 + Float(i) * 2
            let wx: Float = camX > 0 ? 2.05 : -2.05
            edge(SIMD3(wx, c + 0.5, wz), SIMD3(wx, c + 0.5, wz + 0.6), 0.35, SIMD3(1.0, 0.8, 0.55), 0.18 * I)
        }
    }

    /// The aircraft at distance `z`, seen from behind and below as it passes over and lands.
    private func aircraft(at z: Float) {
        let h = gearHeight(z) + 3                              // lights sit ~3 m above the wheels
        let out = min(1, max(0, (lifetime - planeAge) / 3))   // lights off as it turns off the runway
        let span: Float = 34
        let seed = planeSeed
        let airborne = min(1, gearHeight(z) / 8)
        airframe(z: z, centre: h + 1, light: out)
        reflectScale = 0.35 * exp(-gearHeight(z) / 2.5)      // a faint smear on the wet tarmac, only near the ground
        defer { reflectScale = 1 }

        // landing lights: seen from below while it passes over, then only their pool on the wet runway
        for X: Float in [-4, 4] {
            light(SIMD3(X, h - 1.5, z + 2), (0.25 + 2.75 * airborne) * out, SIMD3(1.0, 0.97, 0.92),
                  size: 1.1, reflect: 0.25, seed: seed)
        }
        let pool = SIMD3<Float>(0, 0.2, z + 90)
        light(pool, (0.25 + 0.35 * airborne) * out, SIMD3(1.0, 0.95, 0.85), size: 1.6, reflect: 0.5, seed: seed + 0.05)
        if let q = project(pool) {
            let rx: Float = 0.1, ry: Float = 0.05
            let glare = (0.15 + 0.3 * airborne) * out / (1 + q.z * 0.0008)
            emitter.shape(.panel([SIMD2(q.x - rx, q.y - ry), SIMD2(q.x + rx, q.y - ry),
                                  SIMD2(q.x + rx, q.y + ry), SIMD2(q.x - rx, q.y + ry)],
                                 color: SIMD3(0.9, 0.92, 0.95), intensity: glare, kind: 4))
        }
        // white tail light
        light(SIMD3(0, h + 2, z - 18), 0.9 * out, SIMD3(1, 1, 1), size: 0.7, reflect: 0.15, seed: seed + 0.1)
        // wingtips seen from behind: red (port) on our left, green (starboard) on our right
        light(SIMD3(-span / 2, h + 1, z), 0.8 * out, Self.red, size: 0.7, reflect: 0.15, seed: seed + 0.2)
        light(SIMD3(span / 2, h + 1, z), 0.8 * out, SIMD3(0.1, 1.0, 0.4), size: 0.7, reflect: 0.15, seed: seed + 0.3)
        // red beacons on top and belly, once a second
        if (time + seed).truncatingRemainder(dividingBy: 1) < 0.15 {
            light(SIMD3(0, h + 4, z - 2), 0.9 * out, Self.red, size: 0.6, reflect: 0.1, seed: seed + 0.4)
            light(SIMD3(0, h - 2, z + 4), 0.7 * out, Self.red, size: 0.6, reflect: 0.1, seed: seed + 0.45)
        }
        // white wingtip strobes: a double flash every 1.2 s
        let st = (time + seed * 3).truncatingRemainder(dividingBy: 1.2)
        if st < 0.05 || (st > 0.12 && st < 0.17) {
            light(SIMD3(span / 2 + 1, h + 1, z), 2.0 * out, SIMD3(1, 1, 1), size: 0.8, reflect: 0.2, seed: seed + 0.5)
            light(SIMD3(-span / 2 - 1, h + 1, z), 2.0 * out, SIMD3(1, 1, 1), size: 0.8, reflect: 0.2, seed: seed + 0.6)
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
