//
//  TreeField.swift
//  rain
//
//  Trees close to the window on a rainy night, swaying in the breeze, with the
//  lamps of the park and the lights of a road beyond it out of focus behind them.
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

final class TreeField: SceneWorld {

    /// Room in the sprite buffer. build() thins the foliage if a scene would need more.
    static let maxSprites = 131_072
    /// Daylight scatters far more in the mist than street lights do, so the
    /// condensation is kept a little thinner than at night.
    static let fogStrength: Float = 0.9
    /// Blur applied to the whole scene, as a fraction of its height. The camera is focused
    /// on the glass, so nothing outside is sharp; leaves stay recognisable, not crisp.
    static let defocus: Float = 0.0030

    // Sprite kinds, matching spriteFragment in Shaders.metal
    static let clumpKind: Float = 0
    static let ovalLeafKind: Float = 1
    static let barkKind: Float = 2
    static let palmateLeafKind: Float = 3
    private static let lightKind: Float = 4         // seed 1: a lamp's disc, 0: its glow in the air
    /// Half-width of a palmate leaf's sprite over its length; its side lobes reach this far.
    static let palmateSpan: Float = 0.66
    /// Most limbs one tree may have. Trees grow level by level, so only twigs are lost to it.
    static let maxNodes = 2600
    /// Each section of wood ends this much thinner than it began: trunk below the
    /// first fork, trunk above it, and every limb after that.
    static let stemTaper: Float = 0.90, trunkTaper: Float = 0.78, limbTaper: Float = 0.70
    /// Share of a crown's foliage that is drawn behind its branches.
    private static let backShare: Float = 0.35
    /// Heavy rain shows this many times the drops in the lamplight.
    static let heavyRainDrops = 3
    /// Brightness of rain lit only by the sky, relative to the haze at the horizon.
    private static let downpourGain: Float = 8.0

    struct Node {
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
        var dir = SIMD2<Float>(0, -1)   // the same as a unit vector
        var start = SIMD2<Float>(0, 0)
        var end = SIMD2<Float>(0, 0)
        var glow = SIMD3<Float>(0, 0, 0)    // lamp and window light on the bark, where it stands at rest
        var glowSide: Float = 0             // which side of the limb that light falls on (-1…1), and how much of its colour it is
        var bow = SIMD2<Float>(0, 0)        // sideways bend over the length: a bow, and an S, as shares of the length
        var pieces = 1                      // drawn as this many straight strokes along the bend

        /// A point `t` of the way along the limb (0 its base, 1 its end), following its bend.
        func point(_ t: Float) -> SIMD2<Float> {
            let across = SIMD2(-dir.y, dir.x)
            let side = bow.x * sin(Float.pi * t) + bow.y * sin(2 * Float.pi * t)
            return start + dir * (length * t) + across * (length * side)
        }
    }

    struct Leaf {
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

    struct Tree {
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

        mutating func sortFoliage() {
            leaves.sort { $0.depth < $1.depth }
            backCount = leaves.firstIndex { $0.depth >= TreeField.backShare } ?? leaves.count
        }
    }

    /// A chink of sky between the leaves or a wet leaf catching the light: out of focus
    /// it becomes a soft disc, like the lights of the street scene.
    struct Glint {
        var tree: Int, node: Int
        var offset: SIMD2<Float>
        var radius: Float, power: Float
        var color: SIMD3<Float>
        var rate: Float, phase: Float, seed: Float
    }

    struct Lamp {
        var head: SIMD2<Float>, foot: SIMD2<Float>
        var color: SIMD3<Float>
        var power: Float
        var size: Float = 1         // of its out-of-focus disc, relative to `bokehRadius`
        var seed: Float = 0
    }

    /// A light far beyond the trees, seen through them as an out-of-focus disc, as the
    /// lights of the street scene are: a lamp along the road behind the park, or a window.
    struct FarLight {
        var p: SIMD2<Float>
        var radius: Float
        var color: SIMD3<Float>
        var power: Float
        var seed: Float
        var reflected = false       // a lamp standing on the wet road
        // windows: switched on and off now and then, a few flicker with a television
        var level: Float = 1, target: Float = 1, timer: Float = 0
        var screen = false
    }

    /// A car on the road beyond the park: a headlight and a tail light, passing behind the trunks.
    struct Car {
        var x: Float
        var speed: Float            // signed: across the view
        var length: Float           // between its front and rear lights
        var head: SIMD3<Float>
        var power: Float
        var seed: Float
    }

    /// Rain is only seen where it falls through lamplight.
    struct Streak {
        var lamp: Int
        var dx: Float               // sideways from the lamp
        var phase: Float, speed: Float
        var length: Float, radius: Float, gain: Float
        var front: Bool             // nearer than the trees by the window
    }

    /// A bank of mist lying between the distant row and the nearer trees.
    struct Mist {
        var x: Float, y: Float
        var halfWidth: Float, radius: Float
        var opacity: Float, drift: Float
    }

    struct FallingLeaf {
        var p: SIMD2<Float>
        var speed: Float, length: Float
        var rate: Float, phase: Float
        var color: SIMD3<Float>
        var palmate: Bool
    }

    struct Species {
        var spread: Float           // angle of side limbs
        var lengthRatio: Float
        var lean: Float
        var density: Float          // share of foliage still on the tree
        var palmate: Bool           // five-pointed leaves instead of oval ones
        var slender: Float          // oval leaves: half-width over length
        var leafA: SIMD3<Float>, leafB: SIMD3<Float>
        var bark: SIMD3<Float>
        // Habit: how the tree is built
        var stem: Int               // trunk sections below the first fork: how tall the bole is
        var leader: Float           // 0 a spreading crown of equal limbs … 1 one strong central stem
        var droop: Float            // how far the outer limbs sag under their own weight
    }

    /// How a tree is placed and how much of it is worth drawing.
    struct Style {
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

        var trunkRadius: Float { size * 0.037 * girth }
    }

    static let summerLeaves: [SIMD3<Float>] = [
        SIMD3(0.050, 0.120, 0.030), SIMD3(0.075, 0.165, 0.035), SIMD3(0.130, 0.215, 0.040),
        SIMD3(0.040, 0.110, 0.055), SIMD3(0.095, 0.180, 0.030)
    ]
    static let autumnLeaves: [SIMD3<Float>] = [
        SIMD3(0.560, 0.330, 0.035), SIMD3(0.520, 0.180, 0.025), SIMD3(0.380, 0.055, 0.030),
        SIMD3(0.250, 0.100, 0.035), SIMD3(0.420, 0.300, 0.045), SIMD3(0.160, 0.190, 0.040),
        SIMD3(0.230, 0.030, 0.045)
    ]
    // Overcast glow at the horizon, cool or warm; same values as the backdrop in Shaders.metal
    private static let skyCool = SIMD3<Float>(0.300, 0.320, 0.345)
    private static let skyWarm = SIMD3<Float>(0.360, 0.320, 0.270)
    private static let windowGlow = SIMD3<Float>(1.0, 0.78, 0.50)   // as in Shaders.metal
    // as the street scene's windows
    static let windowColors: [SIMD3<Float>] = [
        SIMD3(1.0, 0.72, 0.42), SIMD3(1.0, 0.84, 0.60), SIMD3(0.95, 0.62, 0.30), SIMD3(0.78, 0.86, 1.0)
    ]
    static let barks: [SIMD3<Float>] = [
        SIMD3(0.040, 0.032, 0.026), SIMD3(0.055, 0.049, 0.044), SIMD3(0.030, 0.027, 0.025)
    ]

    // The scene: laid out and grown in TreeGrowth.swift, moved and drawn here
    let detail: Float
    let settings: RainSettings
    var rng: RandomGenerator
    var trees: [Tree] = []
    var falling: [FallingLeaf] = []
    var glints: [Glint] = []
    var lamps: [Lamp] = []
    var streaks: [Streak] = []
    var downpour: [Streak] = []     // heavy rain: drops all across the view, lit by the sky; dx is their x
    var mist: [Mist] = []
    var windows: [FarLight] = []        // houses beyond the road
    var roadLamps: [FarLight] = []      // a row of street lamps along the road behind the park
    var cars: [Car] = []
    var nextCar: Float = 0
    var carInterval: ClosedRange<Float> = 4...14
    var lampLayer = 0                   // lamps are drawn before this tree
    private var out: UnsafeMutablePointer<GPUSprite>?   // where write() is emitting to
    private var outCount = 0
    private var outCapacity = 0
    var aspect: Float = 0
    var time: Float = 0

    // Randomised per session in build()
    var horizon: Float = 0.65
    var tint: Float = 0
    var backdropSeed: Float = 0
    var daylight: Float = 1
    var softness: Float = 0.004
    var nearLightX: Float = 0
    var bokehRadius: Float = 0.025      // a distant light out of focus, as a fraction of the height
    var road: Float = 0.65              // where the road beyond the park meets the trunks of the far row
    var walk: Float = 0.75              // the wet path the lamps stand along
    var windDir: Float = 1
    var windPhase = SIMD3<Float>(0, 0, 0)

    var autumn: Bool { settings.season == .autumn }

    /// unused, horizon, warm tint, backdrop seed — for the procedural park.
    var sceneParams: SIMD4<Float> { SIMD4(0, horizon, tint, backdropSeed) }
    /// Two lamps for the backdrop (foot x, foot y, power) and their colour. The spare
    /// fourth components carry the light by the window: where it is, and how strong.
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
    /// autumn, daylight, wind direction, the wet path — passed to the shaders as `U.n`.
    var treeParams: SIMD4<Float> { SIMD4(autumn ? 1 : 0, daylight, windDir, walk) }
    /// The clock is not in that corner among trees: it is a reflection low in the pane.
    var keepClockCornerClear = false
    /// A downpour in the lamplight (see emitRain).
    var heavyRain = false

    init(seed: UInt64, settings: RainSettings, detail: Float) {
        self.rng = RandomGenerator(seed: seed)
        self.detail = detail
        self.settings = settings
    }

    func update(dt: Float, aspect newAspect: Float) {
        if abs(newAspect - aspect) > 0.01 {
            aspect = newAspect
            build()
        }
        time += dt
        for t in trees.indices { sway(&trees[t], dt: dt) }
        updateFalling(dt: dt)
        updateLights(dt: dt)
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
            let intensity = g.power * flicker * flicker * 2.2
            guard intensity > 0.004 else { continue }
            let c = node.end + g.offset
            p[n] = GPUBokeh(a: SIMD4(c.x, c.y, g.radius, intensity),
                            b: SIMD4(g.color.x, g.color.y, g.color.z, g.seed))
            n += 1
        }
        return n
    }

    func writeShapes(into p: UnsafeMutablePointer<GPUShape>, capacity: Int) -> Int { 0 }

    /// Everything in view, back to front.
    func write(into p: UnsafeMutablePointer<GPUSprite>, capacity: Int) -> Int {
        out = p
        outCapacity = capacity
        outCount = 0
        emitAll()
        out = nil
        return outCount
    }

    // MARK: - Wind

    /// The breeze at a point: long lulls and gusts that roll across the scene in the
    /// direction of the wind, with turbulence riding on top so that neighbouring
    /// limbs are never pushed quite alike. 0 is still air, 1 a fresh breeze; a hard gust
    /// reaches twice that and more.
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
    func lamplight(at p: SIMD2<Float>) -> SIMD3<Float> {
        var sum = SIMD3<Float>(0, 0, 0)
        for lamp in lamps {
            let d = (p - lamp.head) / 0.19
            let f = 1 / (1 + simd_dot(d, d))
            sum += lamp.color * (lamp.power * f * f)
        }
        return sum
    }

    /// Light spilling out of the window we are looking through. It reaches what is close
    /// (`nearness` 0 far … 1 at the glass) and low in the view, and little else.
    func windowLight(at p: SIMD2<Float>, nearness: Float) -> SIMD3<Float> {
        let d = (p - SIMD2(nearLightX, 1.15)) / 0.80
        let f = 1 / (1 + simd_dot(d, d))
        return Self.windowGlow * (settings.windowLight * f * f * nearness * nearness.squareRoot())
    }

    /// A surface of the given colour with the lamplight and the light from the window
    /// added. Leaves pass light as well as reflect it, so they glow in their own colour
    /// whichever side the light is on.
    func lit(_ color: SIMD3<Float>, at p: SIMD2<Float>, gain: Float, nearness: Float) -> SIMD3<Float> {
        let peak = max(max(color.x, color.y), max(color.z, 1e-4))
        let light = lamplight(at: p) * gain + windowLight(at: p, nearness: nearness) * 0.08
        // strongly lit, a leaf's colour pales a little towards that of the light
        let hue = color / peak
        return color + (hue * 0.8 + SIMD3(repeating: 0.2 * (hue.x + hue.y + hue.z) / 3)) * light
    }

    // MARK: - Helpers

    // The overcast glow at the horizon of the backdrop, and the haze that things fade into
    var skyGlow: SIMD3<Float> { mix(Self.skyCool, Self.skyWarm, tint) }
    var hazeColor: SIMD3<Float> { skyGlow * 0.80 * daylight }

    func direction(_ angle: Float) -> SIMD2<Float> { SIMD2(sin(angle), -cos(angle)) }
    func mix(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> { a + (b - a) * t }

    // MARK: - Motion

    /// Moves the skeleton. Every limb is a damped spring: the wind bends it, hardest when
    /// it strikes side-on, and the wood swings back past its rest position when the gust
    /// drops. Thick limbs answer slowly and little, twigs quickly and a lot, and each
    /// carries the motion of the limb it grows from.
    func sway(_ tree: inout Tree, dt: Float) {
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
                    origin = p.point(n.attach)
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
                n.dir = SIMD2(sin(n.angle), -cos(n.angle))
                n.end = origin + n.dir * n.length
                nodes[i] = n
            }
        }
    }

    func newFallingLeaf(anywhere: Bool) -> FallingLeaf {
        let c = Self.autumnLeaves[Int(rng.unit() * 4) % 4]      // the bright ones: brown would not show
        // later ones drop in from above the view
        return FallingLeaf(p: SIMD2(rng.range(-0.1, aspect + 0.1),
                                    anywhere ? rng.range(-0.1, 1.0) : rng.range(-0.15, -0.04)),
                           speed: rng.range(0.07, 0.15), length: rng.range(0.016, 0.034),
                           rate: rng.range(1.5, 3.5), phase: rng.range(0, 6.283),
                           color: c * rng.range(0.6, 1.1) * daylight,
                           palmate: rng.chance(0.5))
    }

    /// Windows going on and off, and the traffic on the road beyond the park.
    private func updateLights(dt: Float) {
        for i in windows.indices {
            var w = windows[i]
            w.timer -= dt
            if w.timer <= 0 {
                w.target = w.target > 0.5 ? 0 : 1
                w.timer = rng.range(30, 200)
            }
            w.level += (w.target - w.level) * min(1, dt * 3)
            windows[i] = w
        }

        nextCar -= dt
        if nextCar <= 0 {
            cars.append(newCar())
            nextCar = rng.range(carInterval.lowerBound, carInterval.upperBound)
        }
        for i in cars.indices { cars[i].x += cars[i].speed * dt }
        cars.removeAll { $0.x < -0.3 || $0.x > aspect + 0.3 }
    }

    func newCar(anywhere: Bool = false) -> Car {
        let right = rng.chance(0.5)
        let warm = SIMD3<Float>(1.0, 0.88, 0.70), led = SIMD3<Float>(0.86, 0.92, 1.0)
        let x = anywhere ? rng.range(0, aspect) : (right ? -0.25 : aspect + 0.25)
        return Car(x: x, speed: (right ? 1 : -1) * rng.range(0.05, 0.09),
                   length: rng.range(0.020, 0.030), head: rng.chance(0.5) ? warm : led,
                   power: rng.range(0.8, 1.2), seed: rng.unit())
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
              outCount < outCapacity, let out else { return }
        out[outCount] = sprite
        outCount += 1
    }

    private func emitLeaves(_ tree: Tree, _ range: Range<Int>) {
        let downwind = windDir * 1.75   // where a leaf points when the wind has hold of it
        for leaf in tree.leaves[range] {
            let n = tree.nodes[leaf.node]
            let w = min(n.wind, 1.6)
            let f = time * leaf.rate + leaf.phase
            // leaves flash their paler undersides as they turn in the wind
            let color = leaf.color * (1 + 0.25 * min(w, 1) * sin(f * 1.7 + leaf.phase))
            if leaf.length > 0 {
                // a leaf streams downwind in a gust and trembles on its stalk
                var a = n.angle + leaf.turn
                a += sin(downwind - a) * min(0.55, 0.45 * w)
                a += (0.05 + 0.34 * w) * sin(f) + 0.12 * w * sin(f * 2.3 + 1.0)
                let stalk = n.point(leaf.along / n.length)
                push(GPUSprite(stalk, stalk + direction(a) * leaf.length, r0: leaf.radius, r1: leaf.radius,
                               soft: tree.softness, opacity: 0.96, color: color, parallax: tree.parallax,
                               kind: tree.leafKind, seed: leaf.phase))
            } else {
                let across = SIMD2(-n.dir.y, n.dir.x)
                var centre = n.point(leaf.along / n.length) + across * leaf.across
                centre += SIMD2(sin(f), cos(f * 1.31)) * leaf.radius * 0.4 * min(w, 1.2)
                let axis = n.dir * leaf.axis.x + across * leaf.axis.y
                push(GPUSprite(centre - axis, centre + axis, r0: leaf.radius, r1: leaf.radius * 0.8,
                               soft: max(tree.softness, 0.006), opacity: 0.94, color: color,
                               parallax: tree.parallax, kind: Self.clumpKind))
            }
        }
    }

    private func emitWood(_ tree: Tree) {
        let thin = tree.softness * 0.5   // wood thinner than the blur fades instead of shrinking
        for (i, n) in tree.nodes.enumerated() {
            let opacity = min(1, n.r0 / thin)
            guard opacity > 0.1 else { continue }
            let color = tree.bark + n.glow
            guard n.pieces > 1 else {
                push(GPUSprite(n.start, n.end, r0: max(n.r0, thin), r1: max(n.r1, thin), soft: tree.softness,
                               opacity: opacity, color: color, parallax: tree.parallax,
                               kind: Self.barkKind, seed: tree.seed, foot: i == 0 && tree.rooted, extra: n.glowSide))
                continue
            }
            // along the bend, piece by piece; the rounded ends overlap at the joints
            var a = n.start
            for k in 1...n.pieces {
                let t = Float(k) / Float(n.pieces)
                let b = k == n.pieces ? n.end : n.point(t)
                let t0 = Float(k - 1) / Float(n.pieces)
                push(GPUSprite(a, b, r0: max(n.r0 + (n.r1 - n.r0) * t0, thin), r1: max(n.r0 + (n.r1 - n.r0) * t, thin),
                               soft: tree.softness, opacity: opacity, color: color, parallax: tree.parallax,
                               kind: Self.barkKind, seed: tree.seed + Float(k) * 0.13, extra: n.glowSide))
                a = b
            }
        }
    }

    /// A light, added to what is behind it: a disc with a soft rim, or a glow that fades outwards.
    private func pushLight(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, radius: Float, rim: Float = 0,
                           color: SIMD3<Float>, parallax: Float, disc: Bool = false, aperture: Float = 0) {
        push(GPUSprite(p0, p1, r0: radius, r1: radius, soft: rim, color: color, parallax: parallax,
                       kind: Self.lightKind, seed: disc ? 1 : 0, extra: aperture))
    }

    /// An out-of-focus light: a disc shaped by the lens's aperture, as in the street scene,
    /// with a faint glow around it in the wet air.
    private func pushBokeh(_ p: SIMD2<Float>, radius: Float, color: SIMD3<Float>, seed: Float, parallax: Float = 0) {
        pushLight(p, p, radius: radius * 2.6, color: color * 0.035, parallax: parallax)
        pushLight(p, p, radius: radius, rim: radius * 0.05, color: color, parallax: parallax, disc: true, aperture: seed)
    }

    /// What lies beyond the park, drawn before any tree so that the trunks and the crowns
    /// pass in front of it: lit windows of houses, a row of street lamps along a road, mirrored
    /// in its wet surface, and now and then a car going by.
    private func emitBeyond() {
        for w in windows where w.level > 0.01 {
            var level = w.level
            if w.screen { level *= 0.65 + 0.35 * sin(time * 3.1 + w.seed * 40) * sin(time * 1.3 + w.seed * 17) }
            pushBokeh(w.p, radius: w.radius, color: w.color * (w.power * level), seed: w.seed)
        }
        for l in roadLamps where l.power > 0 {
            pushBokeh(l.p, radius: l.radius, color: l.color * l.power, seed: l.seed)
            if l.reflected {
                // drawn out into a streak by the wet asphalt
                let mirror = SIMD2(l.p.x, road + (road - l.p.y) * 0.5)
                pushLight(mirror, mirror + SIMD2(0, 0.05), radius: l.radius * 0.55,
                          color: l.color * (l.power * 0.16), parallax: 0)
            }
        }
        let tail = SIMD3<Float>(1.0, 0.05, 0.03)
        for c in cars {
            let dir: Float = c.speed > 0 ? 1 : -1
            let y = road - bokehRadius * 0.15
            // seen from the side: the headlights' glare runs ahead along the road
            let front = SIMD2(c.x + dir * c.length * 0.5, y), rear = SIMD2(c.x - dir * c.length * 0.5, y)
            pushLight(front, front + SIMD2(dir * 0.10, 0), radius: bokehRadius * 1.3, color: c.head * (c.power * 0.05), parallax: 0)
            pushBokeh(front, radius: bokehRadius * 0.85, color: c.head * (c.power * 0.55), seed: c.seed)
            pushBokeh(rear, radius: bokehRadius * 0.8, color: tail * (c.power * 0.45), seed: c.seed + 0.37)
        }
    }

    /// A lamp: its post, the out-of-focus disc of the lamp itself, and the glow it
    /// makes in the wet air. Foliage drawn afterwards passes in front of it.
    private func emitLamps() {
        let far: Float = 0.1
        for lamp in lamps {
            push(GPUSprite(lamp.foot, lamp.head, r0: 0.0045, r1: 0.0035, soft: softness,
                           color: SIMD3(0.006, 0.006, 0.007), parallax: far, kind: Self.clumpKind))
            guard lamp.power > 0 else { continue }
            let c = lamp.color * lamp.power
            pushLight(lamp.head, lamp.head, radius: 0.30, color: c * 0.040, parallax: far)
            pushLight(lamp.head, lamp.head, radius: 0.10, color: c * 0.10, parallax: far)
            let r = bokehRadius * lamp.size
            pushLight(lamp.head, lamp.head, radius: r, rim: r * 0.05, color: c * 1.15, parallax: far,
                      disc: true, aperture: lamp.seed)
        }
    }

    /// Soft banks of mist, the colour of the horizon, moving slowly with the wind.
    private func emitMist() {
        let color = hazeColor
        let margin: Float = 0.85        // wider than the widest bank, so they wrap out of sight
        let span = aspect + 2 * margin
        for m in mist {
            var x = m.x + windDir * m.drift * time + margin
            x = x - span * (x / span).rounded(.down) - margin
            push(GPUSprite(SIMD2(x - m.halfWidth, m.y), SIMD2(x + m.halfWidth, m.y), r0: m.radius, r1: m.radius,
                           soft: m.radius * 0.95, opacity: m.opacity, color: color, parallax: 0.2,
                           kind: Self.clumpKind))
        }
    }

    /// Rain falling through the light of the lamps, slanted by the wind. Each streak is
    /// as bright as the light it is passing through, and invisible outside it.
    private func emitRain(front: Bool) {
        let top: Float = -0.24, span: Float = 0.58
        let slant = windDir * 0.14
        // A downpour: three times the drops, falling faster and drawn out longer, and
        // enough of them catching the light to show further out from the lamp.
        let every = heavyRain ? 1 : Self.heavyRainDrops
        let speed: Float = heavyRain ? 1.3 : 1
        let stretch: Float = heavyRain ? 1.5 : 1
        let reach: Float = heavyRain ? 0.15 : 0.10
        let gain: Float = heavyRain ? 0.75 : 0.50
        for (i, s) in streaks.enumerated() where s.front == front && i % every == 0 {
            let lamp = lamps[s.lamp]
            let fall = s.phase + time * s.speed * speed / span
            let along = fall - fall.rounded(.down)
            let dy = top + along * span
            let p = lamp.head + SIMD2(s.dx + slant * dy, dy)
            let d = (p - lamp.head) / reach
            let f = min(1, along * 6) / pow(1 + simd_dot(d, d), 1.5)    // no popping in at the top
            guard f > 0.02 else { continue }
            pushLight(p, p + SIMD2(slant, 1) * (s.length * stretch), radius: s.radius,
                      color: lamp.color * (lamp.power * f * s.gain * gain), parallax: front ? 1 : 0.1)
        }

        // and in a downpour the rain shows everywhere, faintly, against what light the sky has left
        guard heavyRain else { return }
        let sky = hazeColor * Self.downpourGain
        for s in downpour where s.front == front {
            let fall = s.phase + time * s.speed * speed / 1.3
            let y = -0.15 + (fall - fall.rounded(.down)) * 1.3
            let p = SIMD2(s.dx + slant * y, y)
            pushLight(p, p + SIMD2(slant, 1) * (s.length * stretch), radius: s.radius,
                      color: sky * s.gain, parallax: front ? 1 : 0.3)
        }
    }

    private func emitFalling() {
        for f in falling {
            let s = time * f.rate + f.phase
            let half = SIMD2(cos(s * 1.7), sin(s * 1.7)) * f.length * 0.5
            let width = f.length * (f.palmate ? Self.palmateSpan : 0.3)
            push(GPUSprite(f.p - half, f.p + half, r0: width, r1: width, soft: softness, opacity: 0.92,
                           color: lit(f.color, at: f.p, gain: 0.35, nearness: 1), parallax: 1,
                           kind: f.palmate ? Self.palmateLeafKind : Self.ovalLeafKind, seed: f.phase))
        }
    }

    private func emitAll() {
        emitBeyond()
        for (t, tree) in trees.enumerated() {
            if t == lampLayer {
                emitMist()
                emitLamps()
                emitRain(front: false)
            }
            for sprite in tree.litter { push(sprite) }
            emitLeaves(tree, 0..<tree.backCount)
            emitWood(tree)
            for sprite in tree.apron { push(sprite) }
            emitLeaves(tree, tree.backCount..<tree.leaves.count)
        }
        emitRain(front: true)
        emitFalling()
    }
}

extension GPUSprite {
    /// A capsule from `p0` to `p1`; for leaves, from the stalk to the tip.
    init(_ p0: SIMD2<Float>, _ p1: SIMD2<Float>, r0: Float, r1: Float, soft: Float, opacity: Float = 1,
         color: SIMD3<Float>, parallax: Float, kind: Float, seed: Float = 0, foot: Bool = false, extra: Float = 0) {
        self.init(a: SIMD4(p0.x, p0.y, p1.x, p1.y),
                  b: SIMD4(r0, r1, soft, opacity),
                  c: SIMD4(color.x, color.y, color.z, parallax),
                  d: SIMD4(kind, seed, foot ? 1 : 0, extra))
    }
}
