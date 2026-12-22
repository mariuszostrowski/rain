//
//  AirportWorld.swift
//  rain
//
//  "Airport" – the view through a terminal window onto a wet, floodlit apron at night.
//  Two or three jets stand at their stands with the cabin lit, navigation and logo
//  lights on, some with their beacons already flashing. Floodlight masts throw pools
//  of light on the wet concrete, tugs and service vans crawl about with amber beacons,
//  now and then a jet taxis past further out, and beyond the taxiway, on the runway,
//  jets take off and land.
//
//  The airframes are opaque shapes (drawn far to near, with the windows on top); light
//  pools, reflections and glare are additive and drawn after them.
//

import Foundation
import simd

final class AirportWorld: SceneWorld {

    private struct Lamp {
        var p: SIMD3<Float>
        var intensity: Float
        var color: SIMD3<Float>
        var size: Float
        var reflect: Float
        var streak: Bool
        var seed: Float
    }

    private struct Plane {
        var base: SIMD3<Float>
        var heading: Float               // degrees; 180 = nose towards the terminal
        var livery: SIMD3<Float>
        var parked: Bool
        var beacon: Bool                 // engines running
        var nextToggle: Float
        var windows: [Float]             // brightness of each cabin window (0 = blind down)
        var seed: Float
    }

    private struct Vehicle {
        var p: SIMD3<Float>
        var speed: Float                 // along x, m/s (0 = parked)
        var phase: Float
        var seed: Float
    }

    private struct Flight {
        var landing: Bool
        var dir: Float                   // +1 / -1 along the runway (x)
        var x: Float
        var y: Float
        var speed: Float
        var age: Float
        var touchdownX: Float
        var seed: Float
    }

    private struct Part {
        var q: [SIMD2<Float>]            // projected corners, in order around
        var depth: Float
        var color: SIMD3<Float>
        var occludes: Bool
    }

    private struct Occluder {            // an airframe part that hides lights behind it
        var q: [SIMD2<Float>]
        var lo: SIMD2<Float>, hi: SIMD2<Float>
        var depth: Float
    }

    /// One airframe's occluders, with their common bounding box: most lights miss it entirely.
    private struct OccluderGroup {
        var lo: SIMD2<Float>, hi: SIMD2<Float>
        var near: Float
        var items: [Occluder]
    }

    private struct Glint {               // a floodlight mirrored in a fuselage
        var p: SIMD3<Float>
        var intensity: Float
        var color: SIMD3<Float>
        var seed: Float
    }

    private struct Frame {               // an airframe's local axes
        var base: SIMD3<Float>
        var f: SIMD3<Float>              // forward
        var s: SIMD3<Float>              // starboard
        func L(_ a: Float, _ b: Float, _ h: Float) -> SIMD3<Float> { base + f * a + s * b + SIMD3(0, h, 0) }
    }

    private static let white = SIMD3<Float>(1.0, 0.95, 0.88)
    private static let sodium = SIMD3<Float>(1.0, 0.58, 0.26)
    private static let led = SIMD3<Float>(0.86, 0.92, 1.0)
    private static let red = SIMD3<Float>(1.0, 0.07, 0.04)
    private static let green = SIMD3<Float>(0.15, 1.0, 0.45)
    private static let blue = SIMD3<Float>(0.25, 0.4, 1.0)
    private static let amber = SIMD3<Float>(1.0, 0.55, 0.08)
    private static let cabin = SIMD3<Float>(1.0, 0.82, 0.58)
    private static let liveries: [SIMD3<Float>] = [
        SIMD3(0.15, 0.3, 0.85), SIMD3(0.85, 0.12, 0.12), SIMD3(0.1, 0.6, 0.65), SIMD3(0.9, 0.55, 0.1),
        SIMD3(0.55, 0.2, 0.7), SIMD3(0.92, 0.92, 0.95), SIMD3(0.1, 0.25, 0.45),
    ]
    private static let cy: Float = 3.6                 // fuselage centre above the ground

    private var rng: RandomGenerator
    private let emitter = SceneEmitter()
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }

    // camera: an upper floor of the terminal, looking out across the apron
    private var camH: Float = 15
    private var yaw: Float = 0
    private var horizon: Float = 0.41
    private var focal: Float = 1.1
    private let R0: Float = 0.032
    private var warmth: Float = 1                     // 1 sodium, 0 LED, 0.5 a mix
    private var skySeed: Float = 0
    private var floodColor: SIMD3<Float>? = nil       // nil: a mix of both
    private var runwayZ: Float = 750

    private var lamps: [Lamp] = []
    private var masts: [(p: SIMD3<Float>, color: SIMD3<Float>)] = []
    private var statics: [Part] = []                  // tower, hangars, mast poles
    private var planes: [Plane] = []
    private var taxiing: Plane?
    private var taxiDir: Float = 1
    private var nextTaxi: Float = 0
    private var vehicles: [Vehicle] = []
    private var flights: [Flight] = []
    private var nextFlight: Float = 0

    // The camera never moves and parked jets stay put, so their geometry, occluders and glints
    // are worked out once per build; each frame only the taxiing jet is rebuilt.
    private var staticShapes: [GPUShape] = []         // tower, hangars, poles and parked jets, far to near
    private var staticDepths: [Float] = []
    private var parkedGroups: [OccluderGroup] = []
    private var parkedGlints: [[Glint]] = []
    private var taxiGroup: OccluderGroup?
    private var parts: [Part] = []                    // scratch, filled by `part`
    private var occluders: [Occluder] = []            // scratch, filled by `part`

    private(set) var opaqueShapeCount = 0

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    var sceneParams: SIMD4<Float> { SIMD4(horizon, skySeed, warmth, 0) }

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
    }

    // MARK: - Camera

    private func project(_ p: SIMD3<Float>) -> SIMD3<Float>? {
        let xr = p.x * cos(yaw) - p.z * sin(yaw)
        let zr = p.x * sin(yaw) + p.z * cos(yaw)
        guard zr > 0.5 else { return nil }
        return SIMD3(aspect * 0.5 + xr / zr * focal, horizon + (camH - p.y) / zr * focal, zr)
    }

    private var camPos: SIMD3<Float> { SIMD3(0, camH, 0) }

    private func coc(_ zr: Float) -> Float { R0 * (1 - 0.5 / max(zr, 1)) }

    private func flood() -> SIMD3<Float> { floodColor ?? (rng.chance(0.5) ? Self.sodium : Self.led) }

    private func pick<T>(_ a: [T]) -> T { a[Int(rng.unit() * Float(a.count)) % a.count] }

    // MARK: - Build

    private func build() {
        lamps.removeAll(); masts.removeAll(); statics.removeAll(); planes.removeAll()
        vehicles.removeAll(); flights.removeAll()

        horizon = rng.range(0.38, 0.44)
        camH = rng.range(13, 18)
        yaw = rng.range(-6, 6) * .pi / 180
        focal = rng.range(1.0, 1.2)
        skySeed = rng.range(0, 100)
        let u = rng.unit()
        if u < 0.45 { floodColor = Self.sodium; warmth = 1 }
        else if u < 0.78 { floodColor = Self.led; warmth = 0 }
        else { floodColor = nil; warmth = 0.5 }

        func lamp(_ p: SIMD3<Float>, _ I: Float, _ c: SIMD3<Float>, size: Float = 1, reflect: Float = 0.3, streak: Bool = false) {
            lamps.append(Lamp(p: p, intensity: I, color: c, size: size, reflect: reflect, streak: streak, seed: rng.unit()))
        }
        func solid(_ pts: [SIMD3<Float>], _ c: SIMD3<Float>) {
            var q: [SIMD2<Float>] = []; var d: Float = 0
            for p in pts { guard let r = project(p) else { return }; q.append(SIMD2(r.x, r.y)); d += r.z }
            statics.append(Part(q: q, depth: d / Float(pts.count), color: c, occludes: false))
        }

        // the town beyond the airfield
        for _ in 0..<Int(rng.range(25, 45)) {
            lamp(SIMD3(rng.range(-3000, 3000), rng.range(2, 25), rng.range(1600, 4000)), rng.range(0.06, 0.22),
                 rng.chance(0.5) ? SIMD3(1.0, 0.7, 0.35) : SIMD3(0.9, 0.9, 1.0), size: 0.8, reflect: 0.05)
        }
        // the control tower, its cab glowing green-white, a red light on top
        let tx = (rng.chance(0.5) ? 1 : -1) * rng.range(250, 700), tz = rng.range(900, 1300)
        solid([SIMD3(tx - 3, 0, tz), SIMD3(tx + 3, 0, tz), SIMD3(tx + 3, 60, tz), SIMD3(tx - 3, 60, tz)], SIMD3(0.010, 0.010, 0.012))
        solid([SIMD3(tx - 7, 58, tz), SIMD3(tx + 7, 58, tz), SIMD3(tx + 6, 72, tz), SIMD3(tx - 6, 72, tz)], SIMD3(0.012, 0.012, 0.014))
        solid([SIMD3(tx - 6.5, 63, tz - 1), SIMD3(tx + 6.5, 63, tz - 1), SIMD3(tx + 6, 69, tz - 1), SIMD3(tx - 6, 69, tz - 1)],
              SIMD3(0.10, 0.20, 0.16))
        lamp(SIMD3(tx, 75, tz), 0.6, Self.red, size: 0.6, reflect: 0.1)
        // hangars and cargo sheds, some with their doors open
        for _ in 0..<Int(rng.range(1, 3)) {
            let hx = rng.range(-1500, 1500), hz = rng.range(1100, 1500), w = rng.range(80, 180), h = rng.range(18, 30)
            solid([SIMD3(hx - w, 0, hz), SIMD3(hx + w, 0, hz), SIMD3(hx + w, h, hz), SIMD3(hx - w, h, hz)], SIMD3(0.008, 0.008, 0.010))
            let c = flood()
            if rng.chance(0.6) {
                let dw = w * rng.range(0.3, 0.6)
                solid([SIMD3(hx - dw, 0, hz - 1), SIMD3(hx + dw, 0, hz - 1), SIMD3(hx + dw, h * 0.8, hz - 1), SIMD3(hx - dw, h * 0.8, hz - 1)],
                      c * 0.25)
            }
            for X in stride(from: hx - w, to: hx + w, by: 25) { lamp(SIMD3(X, h + 1, hz), 0.12, c, size: 0.7, reflect: 0.1) }
        }
        // the runway, parallel to the terminal, and the taxiway in front of it
        runwayZ = rng.range(650, 850)
        for X in stride(from: Float(-3000), to: 3000, by: 120) {
            lamp(SIMD3(X, 0.4, runwayZ), 0.12, Self.white, size: 0.55, reflect: 0.1)
            lamp(SIMD3(X + 60, 0.4, runwayZ + 45), 0.09, Self.white, size: 0.55, reflect: 0.1)
        }
        let taxiZ = rng.range(300, 420)
        for X in stride(from: Float(-2000), to: 2000, by: 45) { lamp(SIMD3(X, 0.2, taxiZ), 0.12, Self.green, size: 0.6, reflect: 0.2) }
        for X in stride(from: Float(-2000), to: 2000, by: 90) {
            lamp(SIMD3(X, 0.4, taxiZ - 12), 0.10, Self.blue, size: 0.6, reflect: 0.15)
            lamp(SIMD3(X + 45, 0.4, taxiZ + 12), 0.10, Self.blue, size: 0.6, reflect: 0.15)
        }
        // floodlight masts
        for _ in 0..<Int(rng.range(5, 9)) {
            let mz = rng.range(40, 280), mx = rng.range(-0.55, 0.55) * aspect / focal * mz, mh = rng.range(25, 35)
            let c = flood()
            masts.append((p: SIMD3(mx, mh, mz), color: c))
            solid([SIMD3(mx - 0.4, 0, mz), SIMD3(mx + 0.4, 0, mz), SIMD3(mx + 0.25, mh, mz), SIMD3(mx - 0.25, mh, mz)],
                  SIMD3(0.006, 0.006, 0.007))
            let n = Int(rng.range(3, 6))
            for k in 0..<n {
                lamp(SIMD3(mx + (Float(k) - Float(n - 1) / 2) * 1.3, mh + Float(k % 2) * 0.8, mz), rng.range(0.45, 0.8), c,
                     size: 0.55, reflect: 0.45, streak: true)
            }
        }
        // jets at their stands, nose in, seen at an angle
        let gates = rng.chance(0.55) ? 2 : 3
        for i in 0..<gates {
            let u = (Float(i) + 0.5) / Float(gates) + rng.range(-0.06, 0.06)
            let z = gates == 2 ? rng.range(48, 66) : rng.range(62, 80)
            planes.append(makePlane(base: SIMD3((u - 0.5) * aspect / focal * z, 0, z),
                                    heading: 180 + rng.range(-35, 35), parked: true))
        }
        planes.sort { $0.base.z > $1.base.z }
        // one already taxiing further out when the saver starts, most of the time
        taxiing = nil
        if rng.chance(0.85) { spawnTaxi(progress: rng.range(0.2, 0.7)) } else { nextTaxi = rng.range(4, 12) }
        // tugs, baggage trains, catering trucks, a follow-me car
        for _ in 0..<Int(rng.range(4, 9)) {
            vehicles.append(Vehicle(p: SIMD3(rng.range(-110, 110), 0, rng.range(25, 120)),
                                    speed: rng.chance(0.5) ? 0 : (rng.chance(0.5) ? 1 : -1) * rng.range(3, 6),
                                    phase: rng.range(0, 6.283), seed: rng.unit()))
        }
        // traffic on the runway: one movement already under way
        spawnFlight(progress: rng.range(0.2, 0.6))
        nextFlight = rng.range(14, 26)

        // bake everything that stays put
        parts.removeAll()
        parkedGroups.removeAll()
        for p in planes {
            occluders.removeAll(keepingCapacity: true)
            airframe(p)
            if let g = Self.group(occluders) { parkedGroups.append(g) }
        }
        let still = (statics + parts).sorted { $0.depth > $1.depth }
        staticShapes = still.map { GPUShape.panel($0.q, color: $0.color, intensity: 1, kind: 5) }
        staticDepths = still.map(\.depth)
        parkedGlints = planes.map { glints($0) }
        parts.removeAll()
        occluders.removeAll()
    }

    private static func group(_ items: [Occluder]) -> OccluderGroup? {
        guard var lo = items.first?.lo, var hi = items.first?.hi else { return nil }
        var near = Float.infinity
        for o in items { lo = simd_min(lo, o.lo); hi = simd_max(hi, o.hi); near = min(near, o.depth) }
        return OccluderGroup(lo: lo, hi: hi, near: near, items: items)
    }

    private func makePlane(base: SIMD3<Float>, heading: Float, parked: Bool) -> Plane {
        var w: [Float] = []
        for _ in 0..<50 { w.append(rng.chance(0.06) ? 0 : rng.range(1.6, 2.6)) }
        return Plane(base: base, heading: heading, livery: pick(Self.liveries), parked: parked,
                     beacon: !parked || rng.chance(0.3), nextToggle: rng.range(30, 120), windows: w, seed: rng.unit())
    }

    private func spawnTaxi(progress: Float) {
        taxiDir = rng.chance(0.5) ? 1 : -1
        let z = rng.range(150, 220)
        let half = aspect * 0.5 / focal * z + 40
        let x = -taxiDir * half + taxiDir * 2 * half * progress
        taxiing = makePlane(base: SIMD3(x, 0, z), heading: taxiDir * 90 + rng.range(-8, 8), parked: false)
    }

    private func spawnFlight(progress: Float) {
        let landing = rng.chance(0.5)
        let dir: Float = rng.chance(0.5) ? 1 : -1
        let half = aspect * 0.5 / focal * runwayZ
        var f = Flight(landing: landing, dir: dir, x: 0, y: 0, speed: 0, age: 0,
                       touchdownX: -dir * half * rng.range(0.3, 0.7), seed: rng.unit())
        if landing {
            f.x = f.touchdownX - dir * 2600; f.speed = 70
        } else {
            f.x = -dir * (half + 150); f.speed = 35
        }
        // fast-forward into the movement
        let steps = Int(progress * 50 / 0.1)
        for _ in 0..<steps { Self.advance(&f, 0.1) }
        flights.append(f)
    }

    private static func advance(_ f: inout Flight, _ dt: Float) {
        f.age += dt
        if f.landing {
            let d = (f.touchdownX - f.x) * f.dir                         // distance to touchdown
            if d <= 0 { f.speed = max(15, f.speed - 3 * dt) }
            f.x += f.dir * f.speed * dt
            let d2 = (f.touchdownX - f.x) * f.dir
            f.y = d2 > 0 ? d2 * tan(3 * Float.pi / 180) : 0
        } else {
            f.speed = min(90, f.speed + 2.4 * dt)
            f.x += f.dir * f.speed * dt * cos(f.y > 0 ? 0.14 : 0)
            if f.speed > 74 { f.y += f.speed * sin(0.14) * dt }
        }
    }

    // MARK: - Frame

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = newAspect
            build()
        }
        elapsed += Double(dt)

        // parked jets now and then start or stop their engines (beacons on / off)
        for i in planes.indices {
            planes[i].nextToggle -= dt
            if planes[i].nextToggle <= 0 {
                planes[i].beacon.toggle()
                planes[i].nextToggle = rng.range(40, 140)
            }
        }
        // a jet taxiing past further out
        if var t = taxiing {
            let th = t.heading * .pi / 180
            t.base += SIMD3(sin(th), 0, cos(th)) * 7 * dt
            let half = aspect * 0.5 / focal * t.base.z + 60
            if t.base.x * taxiDir > half { taxiing = nil; nextTaxi = rng.range(8, 25) } else { taxiing = t }
        } else {
            nextTaxi -= dt
            if nextTaxi <= 0 { spawnTaxi(progress: 0) }
        }
        // vehicles
        for i in vehicles.indices where vehicles[i].speed != 0 {
            vehicles[i].p.x += vehicles[i].speed * dt
            if vehicles[i].p.x > 140 { vehicles[i].p.x = -140 }
            if vehicles[i].p.x < -140 { vehicles[i].p.x = 140 }
        }
        // runway traffic
        for i in flights.indices { Self.advance(&flights[i], dt) }
        let half = aspect * 0.5 / focal * runwayZ
        flights.removeAll { $0.x * $0.dir > half + 2500 || $0.y > 600 || $0.age > 90 }
        nextFlight -= dt
        if nextFlight <= 0 && flights.count < 2 {
            spawnFlight(progress: 0)
            nextFlight = rng.range(22, 40)
        }

        // geometry: everything opaque, far to near — the baked still parts merged with the taxiing jet
        parts.removeAll(keepingCapacity: true)
        occluders.removeAll(keepingCapacity: true)
        taxiGroup = nil
        if let t = taxiing {
            airframe(t)
            taxiGroup = Self.group(occluders)
            parts.sort { $0.depth > $1.depth }
        }

        emitter.begin()
        var k = 0
        for p in parts {
            while k < staticShapes.count && staticDepths[k] >= p.depth { emitter.shape(staticShapes[k]); k += 1 }
            emitter.shape(.panel(p.q, color: p.color, intensity: 1, kind: 5))
        }
        while k < staticShapes.count { emitter.shape(staticShapes[k]); k += 1 }
        opaqueShapeCount = emitter.shapes.count

        // light pools under the masts on the wet concrete
        for m in masts {
            guard let q = project(SIMD3(m.p.x, 0, m.p.z)) else { continue }
            let R = m.p.y * 1.6
            let rx = R / q.z * focal * 1.6, ry = rx * min(1, camH / q.z)
            glare(q.x, q.y, rx, ry, m.color, 0.013)
        }
        for l in lamps { light(l.p, l.intensity, l.color, size: l.size, reflect: l.reflect, streak: l.streak, seed: l.seed) }
        for (i, p) in planes.enumerated() { aircraftLights(p, glints: parkedGlints[i], taxi: false) }
        if let t = taxiing { aircraftLights(t, glints: glints(t), taxi: true) }
        for v in vehicles { vehicleLights(v) }
        for f in flights { flightLights(f) }
    }

    // MARK: - Drawing helpers

    private func glare(_ x: Float, _ y: Float, _ rx: Float, _ ry: Float, _ color: SIMD3<Float>, _ intensity: Float) {
        emitter.shape(.panel([SIMD2(x - rx, y - ry), SIMD2(x + rx, y - ry), SIMD2(x + rx, y + ry), SIMD2(x - rx, y + ry)],
                             color: color, intensity: intensity, kind: 4))
    }

    private func hidden(_ x: Float, _ y: Float, _ z: Float) -> Bool {
        for g in parkedGroups where hidden(x, y, z, by: g) { return true }
        if let g = taxiGroup, hidden(x, y, z, by: g) { return true }
        return false
    }

    private func hidden(_ x: Float, _ y: Float, _ z: Float, by g: OccluderGroup) -> Bool {
        guard g.near < z - 2, x >= g.lo.x, x <= g.hi.x, y >= g.lo.y, y <= g.hi.y else { return false }
        for o in g.items where o.depth < z - 2 {
            guard x >= o.lo.x, x <= o.hi.x, y >= o.lo.y, y <= o.hi.y else { continue }
            var inside = false
            var j = o.q.count - 1
            for i in 0..<o.q.count {
                let a = o.q[i], b = o.q[j]
                if (a.y > y) != (b.y > y), x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
                j = i
            }
            if inside { return true }
        }
        return false
    }

    private func light(_ p: SIMD3<Float>, _ intensity: Float, _ color: SIMD3<Float>, size: Float = 1,
                       reflect: Float = 0.3, streak: Bool = false, seed: Float) {
        guard intensity > 0.002, let q = project(p) else { return }
        guard q.x > -0.1, q.x < aspect + 0.1, q.y > -0.1, q.y < 1.1 else { return }
        if hidden(q.x, q.y, q.z) { return }
        let fade = 1 / (1 + q.z * 0.0012)
        emitter.light(q.x, q.y, coc(q.z) * size, intensity * fade, color, seed)
        guard reflect > 0, p.y > 0.2, let r = project(SIMD3(p.x, -p.y, p.z)), r.y < 1.05 else { return }
        emitter.light(r.x, r.y, coc(r.z) * size * 0.85, intensity * fade * reflect * 0.5, color, seed + 0.5)
        if streak {                       // the wet concrete smears it into a long vertical streak
            let L = min(0.35, (r.y - q.y) * 0.9), w: Float = 0.012
            emitter.shape(.panel([SIMD2(r.x - w, r.y - 0.01), SIMD2(r.x + w, r.y - 0.01),
                                  SIMD2(r.x + w, r.y + L), SIMD2(r.x - w, r.y + L)],
                                 color: color, intensity: intensity * fade * reflect * 0.12, kind: 2))
        }
    }

    private func frame(_ p: Plane) -> Frame {
        let th = p.heading * .pi / 180
        let f = SIMD3<Float>(sin(th), 0, cos(th))
        return Frame(base: p.base, f: f, s: SIMD3(f.z, 0, -f.x))
    }

    /// Adds one part of an airframe; `bias` pulls details (windows, the crown) in front of the skin under them.
    private func part(_ pts: [SIMD3<Float>], _ color: SIMD3<Float>, bias: Float = 0, occludes: Bool = true) {
        var q: [SIMD2<Float>] = []; var d: Float = 0
        for p in pts { guard let r = project(p) else { return }; q.append(SIMD2(r.x, r.y)); d += r.z }
        let depth = d / Float(pts.count) - bias
        parts.append(Part(q: q, depth: depth, color: color, occludes: occludes))
        if occludes {
            var lo = q[0], hi = q[0]
            for v in q { lo = simd_min(lo, v); hi = simd_max(hi, v) }
            occluders.append(Occluder(q: q, lo: lo, hi: hi, depth: depth))
        }
    }

    private static let keyLight = simd_normalize(SIMD3<Float>(0.25, 1.0, -0.35))   // the floodlights, from above

    /// Glossy paint under the floodlights: key light from above, a little ground bounce,
    /// a specular highlight and the sheen of the night sky at grazing angles.
    private func shade(_ n: SIMD3<Float>, _ P: SIMD3<Float>, paint: Float = 0.85, gloss: Float = 1) -> SIMD3<Float> {
        // white paint under sodium turns orange, but not muddy brown: keep some of the white
        let lit = simd_mix(floodColor ?? Self.white, Self.white, SIMD3(repeating: 0.35))
        let V = simd_normalize(camPos - P), Hh = simd_normalize(Self.keyLight + V)
        let nl = max(0, simd_dot(n, Self.keyLight)), nh = max(0, simd_dot(n, Hh)), nv = max(0, simd_dot(n, V))
        let diffuse = (SIMD3<Float>(0.012, 0.014, 0.018) + lit * (0.15 * nl + 0.025 * max(0, -n.y))) * paint
        let specular = lit * gloss * (0.55 * pow(nh, 40) + 0.08 * pow(nh, 6))
                     + SIMD3<Float>(0.02, 0.022, 0.028) * gloss * pow(1 - nv, 3)
        return diffuse + specular
    }

    private func airframe(_ p: Plane) {
        let F = frame(p)
        let cy = Self.cy
        let lit = floodColor ?? Self.white
        let side: Float = simd_dot(F.s, camPos - p.base) > 0 ? 1 : -1
        let up = SIMD3<Float>(0, 1, 0)

        for b: Float in [-1, 1] {
            part([F.L(3, b * 2, cy - 1.4), F.L(-5.5, b * 17, cy - 0.2), F.L(-8, b * 17, cy - 0.2), F.L(-4, b * 2, cy - 1.4)],
                 shade(up, F.L(-3, b * 9, cy - 0.8), paint: 0.6, gloss: 0.6))
            part([F.L(-14.5, b * 1.4, cy + 0.6), F.L(-18, b * 6.5, cy + 1.2), F.L(-19.5, b * 6.5, cy + 1.2), F.L(-18.5, b * 1.2, cy + 0.6)],
                 shade(up, F.L(-17, b * 4, cy + 0.9), paint: 0.7, gloss: 0.6))
            // engine nacelle (a lit upper half, a darker lower half) and pylon
            let e0 = F.L(6.5, b * 5.8, cy - 2.3), e1 = F.L(1.5, b * 5.8, cy - 2.1)
            let vdE = simd_normalize(e0 - camPos)
            var pp = simd_normalize(simd_cross(simd_normalize(e0 - e1), vdE))
            if pp.y < 0 { pp = -pp }
            part([e0 + pp * 1.15, e1 + pp * 1.0, e1 + pp * 0.2, e0 + pp * 0.25],
                 shade(simd_normalize(pp - vdE * 0.6), e0, paint: 0.6))
            part([e0 + pp * 0.25, e1 + pp * 0.2, e1 - pp * 1.0, e0 - pp * 1.15],
                 shade(simd_normalize(-pp * 0.6 - vdE), e0, paint: 0.5))
            part([F.L(3.5, b * 5.8, cy - 1.2), F.L(0.5, b * 5.8, cy - 1.4), F.L(0.5, b * 5.8, cy - 1.9), F.L(3.5, b * 5.8, cy - 1.9)],
                 shade(F.s * side, F.L(2, b * 5.8, cy - 1.6), paint: 0.6))
        }
        // nose gear: a leg and a pair of wheels
        let gearCol = lit * 0.03 + SIMD3(repeating: 0.004)
        part([F.L(15.2, -0.15, cy - 1.8), F.L(15.6, -0.15, cy - 1.8), F.L(15.6, -0.15, 0.5), F.L(15.2, -0.15, 0.5)], gearCol)
        part([F.L(15.2, 0.15, cy - 1.8), F.L(15.6, 0.15, cy - 1.8), F.L(15.6, 0.15, 0.5), F.L(15.2, 0.15, 0.5)], gearCol)
        for b: Float in [-0.45, 0.45] {
            part([F.L(14.95, b, 0.0), F.L(15.85, b, 0.0), F.L(15.85, b, 0.9), F.L(14.95, b, 0.9)], SIMD3(0.005, 0.005, 0.006), bias: 0.05)
        }
        // fuselage: a glossy cylinder, tapered at nose and tail, in bands around it,
        // each shaded by its own normal, so the floodlights leave a bright highlight along the top
        let Cf = F.L(0, 0, cy)
        let vd = simd_normalize(Cf - camPos)
        var perp = simd_normalize(simd_cross(F.f, vd))
        if perp.y < 0 { perp = -perp }
        let n = 20
        var centres: [SIMD3<Float>] = [], radii: [Float] = []
        for i in 0..<n {
            let a = -19.5 + 38.5 * Float(i) / Float(n - 1)
            var r: Float = 2, hc = cy
            if a > 14 { r = 2 * sqrt(max(0, 1 - pow((a - 14) / 5, 2))); hc = cy - (a - 14) * 0.12 }
            else if a < -12 { let t = (-12 - a) / 7.5; r = 2 - 1.4 * t; hc = cy + 1.2 * t }
            centres.append(F.L(a, 0, hc)); radii.append(max(r, 0.25))
        }
        let ks: [Float] = [-1.0, -0.6, -0.2, 0.2, 0.5, 0.75, 0.9, 1.0]
        for j in 0..<(ks.count - 1) {
            let km = (ks[j] + ks[j + 1]) / 2
            let normal = simd_normalize(perp * km - vd * sqrt(max(0, 1 - km * km)))
            let col = shade(normal, Cf)
            for i in 0..<(n - 1) {
                part([centres[i] + perp * radii[i] * ks[j + 1], centres[i + 1] + perp * radii[i + 1] * ks[j + 1],
                      centres[i + 1] + perp * radii[i + 1] * ks[j], centres[i] + perp * radii[i] * ks[j]],
                     col)
            }
        }
        // the fin, lit from below by its logo lights: brighter at the root
        let fs = F.s * side
        part([F.L(-11.5, 0, cy + 1.6), F.L(-14.2, 0, cy + 5.8), F.L(-19.3, 0, cy + 5.9), F.L(-19.2, 0, cy + 1.8)],
             p.livery * 0.30 + shade(fs, F.L(-16, 0, cy + 4), paint: 0.3, gloss: 0.5))
        part([F.L(-14.2, 0, cy + 5.8), F.L(-16.8, 0, cy + 10), F.L(-19.4, 0, cy + 10), F.L(-19.3, 0, cy + 5.9)],
             p.livery * 0.16 + shade(fs, F.L(-17, 0, cy + 8), paint: 0.3, gloss: 0.5))
        // cabin windows on the side we see, and the cockpit
        for (i, w) in p.windows.enumerated() where w > 0 {
            let a = -13 + Float(i) * 0.52
            guard a < 12.5 else { break }
            part([F.L(a, side * 1.97, cy + 0.55), F.L(a + 0.22, side * 1.97, cy + 0.55),
                  F.L(a + 0.22, side * 1.97, cy + 0.95), F.L(a, side * 1.97, cy + 0.95)], Self.cabin * w, bias: 0.1, occludes: false)
        }
        part([F.L(16.2, side * 1.4, cy + 0.5), F.L(17.4, side * 1.0, cy + 0.4), F.L(17.3, side * 0.95, cy + 0.95),
              F.L(16.1, side * 1.3, cy + 1.05)], SIMD3(0.25, 0.32, 0.4), bias: 0.1, occludes: false)
    }

    /// Each floodlight mast mirrored in the glossy fuselage: where along it the reflection sits.
    private func glints(_ p: Plane) -> [Glint] {
        let F = frame(p)
        let cy = Self.cy, s = p.seed
        var out: [Glint] = []
        let vd = simd_normalize(F.L(0, 0, cy) - camPos)
        for (k, m) in masts.enumerated() {
            var best: Float = 9, ba: Float = 0
            for i in 0...48 {
                let a = -12 + Float(i) * 0.5
                let P0 = F.L(a, 0, cy)
                let sv = simd_dot(simd_normalize(m.p - P0), F.f) + simd_dot(simd_normalize(camPos - P0), F.f)
                if abs(sv) < best { best = abs(sv); ba = a }
            }
            guard best < 0.15 else { continue }
            let P0 = F.L(ba, 0, cy)
            var h = simd_normalize(simd_normalize(m.p - P0) + simd_normalize(camPos - P0))
            h = h - F.f * simd_dot(h, F.f)
            guard simd_length(h) > 0.01 else { continue }
            h = simd_normalize(h)
            guard simd_dot(h, vd) < -0.05 else { continue }
            out.append(Glint(p: P0 + h * 2.0, intensity: 0.55 * (1 - best / 0.15), color: m.color, seed: s + Float(k) * 0.07))
        }
        return out
    }

    private func aircraftLights(_ p: Plane, glints: [Glint], taxi: Bool) {
        let F = frame(p)
        let cy = Self.cy, s = p.seed
        for g in glints { light(g.p, g.intensity, g.color, size: 0.45, reflect: 0, seed: g.seed) }
        light(F.L(-6.5, -17.2, cy - 0.2), 0.7, Self.red, size: 0.65, seed: s)               // port
        light(F.L(-6.5, 17.2, cy - 0.2), 0.7, Self.green, size: 0.65, seed: s + 0.1)        // starboard
        light(F.L(-19.8, 0, cy + 1.6), 0.5, Self.white, size: 0.55, seed: s + 0.2)          // tail
        for b: Float in [-1, 1] { light(F.L(-17.8, b * 4.5, cy + 1.6), 0.3, Self.white, size: 0.5, seed: s + 0.3) }   // logo
        if p.beacon && (time + s).truncatingRemainder(dividingBy: 1) < 0.15 {                // beacons, once a second
            light(F.L(0, 0, cy + 2.2), 1.0, Self.red, size: 0.6, seed: s + 0.4)
            light(F.L(-2, 0, cy - 2.1), 0.8, Self.red, size: 0.6, seed: s + 0.5)
        }
        if taxi {                                                                              // taxi light on the nose gear
            light(F.L(17, 0, cy - 2.5), 2.6, SIMD3(1.0, 0.97, 0.9), size: 1.1, reflect: 0.5, streak: true, seed: s + 0.6)
            if let q = project(F.L(17, 0, cy - 2.0)) {
                glare(q.x, q.y, 0.085, 0.06, Self.white, 0.3 / (1 + q.z * 0.002))
            }
        }
    }

    private func vehicleLights(_ v: Vehicle) {
        // a rotating amber beacon: a sharp flash about once a second
        let ph = (time * 1.3 + v.phase).truncatingRemainder(dividingBy: 1)
        let flash = 0.2 + 0.8 * exp(-pow((ph - 0.5) / 0.12, 2))
        light(v.p + SIMD3(0, 2.6, 0), 1.1 * flash, Self.amber, size: 0.6, reflect: 0.5, seed: v.seed)
        let dir: Float = v.speed >= 0 ? 1 : -1
        let headlights = v.speed != 0 || v.seed < 0.5
        for d: Float in [-0.8, 0.8] {
            if headlights {
                light(v.p + SIMD3(dir * 1.5, 0.9, d), 0.8, SIMD3(1.0, 0.92, 0.75), size: 0.6, reflect: 0.5, seed: v.seed + 0.1)
            } else {
                light(v.p + SIMD3(-dir * 1.5, 0.9, d), 0.5, Self.red, size: 0.55, reflect: 0.5, seed: v.seed + 0.2)
            }
        }
    }

    private func flightLights(_ f: Flight) {
        let X = f.x, Y = f.y + 3, Z = runwayZ + 20, hx = f.dir, s = f.seed
        let off = f.landing && f.y <= 0 ? min(1, max(0, (80 - f.age) / 4)) : 1        // lights off after the roll-out
        let land: Float = (f.landing ? 3.0 : 2.2) * off
        for dz: Float in [-2.5, 2.5] {
            light(SIMD3(X + hx * 8, Y - 1.5, Z + dz), land, SIMD3(1.0, 0.97, 0.92), size: 1.1, reflect: 0.4, seed: s)
        }
        if let q = project(SIMD3(X, Y, Z)) {
            glare(q.x, q.y, 0.156, 0.104, Self.white, 0.35 * off)
        }
        light(SIMD3(X - hx * 14, Y + 1, Z), 0.5 * off, Self.white, size: 0.6, reflect: 0.1, seed: s + 0.1)
        light(SIMD3(X, Y, Z - 17), 0.6 * off, hx > 0 ? Self.green : Self.red, size: 0.6, reflect: 0.1, seed: s + 0.2)
        if (time + s).truncatingRemainder(dividingBy: 1) < 0.15 {
            light(SIMD3(X, Y + 2.5, Z), 0.7 * off, Self.red, size: 0.6, reflect: 0.1, seed: s + 0.3)
        }
        let st = (time + s * 3).truncatingRemainder(dividingBy: 1.2)
        if st < 0.05 || (st > 0.12 && st < 0.17) {
            light(SIMD3(X, Y, Z + 18), 1.6 * off, SIMD3(1, 1, 1), size: 0.7, reflect: 0.1, seed: s + 0.4)
            light(SIMD3(X, Y, Z - 18), 1.6 * off, SIMD3(1, 1, 1), size: 0.7, reflect: 0.1, seed: s + 0.5)
        }
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
