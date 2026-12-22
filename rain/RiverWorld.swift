//
//  RiverWorld.swift
//  rain
//
//  "River" – the view from a high window across a river at night.
//  Embankment lamps and a bridge on the far shore, a skyline of lit windows,
//  lit boats drifting by. Every light is mirrored in the water as a broken,
//  shimmering streak; rain rings on the water are painted by the scene shader.
//

import Foundation
import simd

final class RiverWorld: SceneWorld {

    private struct Light {
        var x: Float, y: Float
        var color: SIMD3<Float>
        var intensity: Float
        var radius: Float
        var length: Float        // reflection length; 0 = no reflection
        var seed: Float
        var level: Float = 1
        var target: Float = 1
        var timer: Float = 0
        var toggles = false
    }

    private struct BoatLight {
        var dx: Float, dy: Float
        var color: SIMD3<Float>
        var intensity: Float
        var radius: Float
        var reflects: Bool
        var seed: Float
    }

    private struct Boat {
        var x: Float, y: Float
        var scale: Float
        var heading: Float
        var speed: Float
        var length: Float
        var lights: [BoatLight]
    }

    static let horizon: Float = 0.44
    private let R0: Float = 0.052
    private let warm: [SIMD3<Float>] = [SIMD3(1.0, 0.80, 0.50), SIMD3(1.0, 0.86, 0.62), SIMD3(1.0, 0.72, 0.42)]
    private let sodium = SIMD3<Float>(1.0, 0.55, 0.18)
    private let led = SIMD3<Float>(0.85, 0.90, 1.0)

    private var rng: RandomGenerator
    private let emitter = SceneEmitter()
    private var shore: [Light] = []
    private var windows: [Light] = []
    private var boats: [Boat] = []
    private var aspect: Float = 0
    private var elapsed: Double = 0                   // kept in Double: a Float clock stalls after days of running
    private var time: Float { Float(elapsed) }
    private var skylineSeed: Float = 0

    var keepClockCornerClear: Bool {
        get { emitter.keepClockCornerClear }
        set { emitter.keepClockCornerClear = newValue }
    }

    var sceneParams: SIMD4<Float> { SIMD4(Self.horizon, skylineSeed, 0, 0) }

    init(seed: UInt64) {
        rng = RandomGenerator(seed: seed)
    }

    // MARK: - Build

    private func build() {
        let hz = Self.horizon
        shore.removeAll(); windows.removeAll(); boats.removeAll()
        skylineSeed = rng.range(0, 100)

        var x = rng.range(0, 0.05)
        while x < aspect {
            let led = rng.chance(0.4)
            shore.append(Light(x: x, y: hz - 0.012, color: led ? self.led : sodium,
                               intensity: rng.range(0.35, 0.8), radius: R0 * rng.range(0.85, 1.0),
                               length: rng.range(0.12, 0.25), seed: rng.unit()))
            x += rng.range(0.12, 0.3)
        }

        // a bridge with an arc of lamps on one side
        let fromLeft = rng.chance(0.5)
        for i in 0..<8 {
            let t = Float(i) / 7
            let bx = fromLeft ? t * 0.55 * aspect : aspect - t * 0.55 * aspect
            let by = hz - 0.035 - 0.05 * sin(Float.pi * min(t / 0.8, 1)) * (1 - t * 0.3) + t * t * 0.02
            shore.append(Light(x: bx, y: by, color: sodium, intensity: 0.55, radius: R0 * 0.9,
                               length: 0.16, seed: rng.unit()))
        }

        for _ in 0..<14 {
            let on = rng.chance(0.75)
            windows.append(Light(x: rng.range(0, aspect), y: hz - rng.range(0.03, 0.2),
                                 color: [SIMD3<Float>(1, 0.75, 0.45), SIMD3(1, 0.85, 0.6), SIMD3(0.8, 0.88, 1)][Int(rng.unit() * 2.999)],
                                 intensity: rng.range(0.06, 0.22), radius: R0 * rng.range(0.5, 0.8),
                                 length: 0, seed: rng.unit(), level: on ? 1 : 0, target: on ? 1 : 0,
                                 timer: rng.range(15, 120), toggles: true))
        }

        boats.append(makeBoat(scale: 1.25, y: hz + 0.24, decks: 2, brightness: 1.6, onScreen: true))
        boats.append(makeBoat(scale: 0.45, y: hz + 0.035, decks: 1, brightness: 0.9, onScreen: true))
    }

    private func makeBoat(scale: Float, y: Float, decks: Int, brightness: Float, onScreen: Bool) -> Boat {
        let heading: Float = rng.chance(0.5) ? 1 : -1
        let length = 0.42 * scale
        var lights: [BoatLight] = []
        for deck in 0..<decks {
            let n = Int(11 * scale) - deck * 2
            for i in 0..<max(n, 1) where rng.chance(0.85) {
                let t = (Float(i) + 0.5) / Float(max(n, 1))
                lights.append(BoatLight(dx: -length / 2 + t * length * (1 - Float(deck) * 0.12) + Float(deck) * length * 0.05,
                                        dy: -Float(deck) * 0.028 * scale,
                                        color: warm[Int(rng.unit() * 2.999)],
                                        intensity: brightness * rng.range(0.5, 0.85),
                                        radius: R0 * 0.62 * pow(scale, 0.3), reflects: true, seed: rng.unit()))
            }
        }
        // navigation lights: red port / green starboard at the bow, white stern and masthead
        lights.append(BoatLight(dx: heading * length / 2, dy: -0.01,
                                color: heading > 0 ? SIMD3(0.1, 1, 0.4) : SIMD3(1, 0.05, 0.03),   // the side turned to us
                                intensity: brightness * 0.8, radius: R0 * 0.7, reflects: true, seed: rng.unit()))
        lights.append(BoatLight(dx: -heading * length / 2, dy: -0.01, color: SIMD3(1, 0.95, 0.9),
                                intensity: brightness * 0.5, radius: R0 * 0.7, reflects: false, seed: rng.unit()))
        lights.append(BoatLight(dx: heading * length * 0.2, dy: -0.07 * scale, color: SIMD3(1, 0.95, 0.9),
                                intensity: brightness * 0.6, radius: R0 * 0.6, reflects: false, seed: rng.unit()))

        let small = scale < 1
        let speed = small ? rng.range(0.018, 0.028) : rng.range(0.010, 0.016)
        let x = onScreen ? rng.range(0.15, 0.85) * aspect : (heading > 0 ? -length : aspect + length)
        return Boat(x: x, y: y, scale: scale, heading: heading, speed: speed, length: length, lights: lights)
    }

    // MARK: - Frame

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            emitter.aspect = newAspect
            build()
        }
        elapsed += Double(dt)

        for i in windows.indices {
            windows[i].timer -= dt
            if windows[i].timer <= 0 {
                windows[i].target = windows[i].target > 0.5 ? 0 : 1
                windows[i].timer = rng.range(20, 150)
            }
            windows[i].level += (windows[i].target - windows[i].level) * min(1, dt * 4)
        }

        for i in boats.indices {
            boats[i].x += boats[i].heading * boats[i].speed * dt
            let b = boats[i]
            if b.x < -b.length * 0.8 || b.x > aspect + b.length * 0.8 {
                let big = b.scale >= 1
                boats[i] = makeBoat(scale: b.scale, y: b.y, decks: big ? 2 : 1, brightness: big ? 1.6 : 0.9, onScreen: false)
            }
        }

        emitter.begin()
        for l in shore {
            emitter.light(l.x, l.y, l.radius, l.intensity, l.color, l.seed)
            reflect(l.x, l.y, l.intensity, l.color, l.length, l.radius, l.seed)
        }
        for w in windows {
            emitter.light(w.x, w.y, w.radius, w.intensity * w.level, w.color, w.seed)
        }
        for b in boats {
            for l in b.lights {
                let x = b.x + l.dx, y = b.y + l.dy
                emitter.light(x, y, l.radius, l.intensity, l.color, l.seed)
                if l.reflects { reflect(x, y, l.intensity * 0.6, l.color, 0.10 * b.scale, R0 * 0.6, l.seed) }
            }
        }
    }

    /// A light's mirror image on the water: a couple of soft discs that wobble with
    /// the surface, and a long broken streak (shimmer animated in the shader).
    private func reflect(_ x: Float, _ y: Float, _ intensity: Float, _ color: SIMD3<Float>,
                         _ length: Float, _ r: Float, _ seed: Float) {
        guard length > 0 else { return }
        let y0 = Self.horizon + (Self.horizon - y) * 0.6 + 0.004
        let wobble = 0.004 * sin(time * 1.7 + seed * 20) + 0.002 * sin(time * 3.1 + seed * 7)
        emitter.light(x + wobble, y0, r * 0.85, intensity * 0.22, color, seed + 0.3)
        emitter.light(x - wobble * 1.4, y0 + length * 0.35, r * 0.85, intensity * 0.08, color, seed + 0.6)
        let w = r * 0.45
        emitter.shape(.panel([SIMD2(x - w, y0), SIMD2(x + w, y0),
                              SIMD2(x + w, y0 + length * 1.8), SIMD2(x - w, y0 + length * 1.8)],
                             color: color, intensity: intensity * 0.9, kind: 2))
    }

    func writeLights(into p: UnsafeMutablePointer<GPUBokeh>, capacity: Int) -> Int {
        emitter.writeLights(into: p, capacity: capacity)
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int {
        emitter.writeShapes(into: p, capacity: capacity)
    }
}
