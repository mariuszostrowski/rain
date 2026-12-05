//
//  Shaders.metal
//  rain
//
//  Rain on a fogged window at night.
//  Glass space: x = 0…aspect, y = 0…1 (top → bottom). uv = 0…1, y down.
//

#include <metal_stdlib>
using namespace metal;

// Must match RainRenderer.swift
struct Uniforms {
    float4 a; // aspect, time, dt, fogInit
    float4 b; // drawableW, drawableH, waterW, waterH
    float4 c; // photoAspect, hasPhoto, photoExposure, refraction
    float4 d; // fogTau, wetTau, fogStrength, seed
    float4 e; // vanishX fraction, horizon, haze warmth, skyline seed
    float4 f; // parallax: street offset (uv), bokeh offset (glass units)
    float4 k; // parallax: glass offset (uv), glass zoom, street zoom
    float4 g; // neon clock region: x, y, width, height (glass units)
    float4 h; // neon clock brightness (flicker), clock enabled, heavy rain, drop squash (raked pane)
    float4 m; // scene: kind (0 Street, 1 River, 2 Tokyo, 3 Skyscrapers, 4 Landing, 5 Airport, 6 Traffic, 7 City Park), shape-layer weights: sharp, soft, haze
    float4 n; // trees: autumn, daylight, wind direction, the walk's height on screen
    float4 l0; // trees: first lamp, foot x, foot y, power | x of the light by the window
    float4 l1; // trees: second lamp | strength of the light by the window
    float4 lc; // trees: colour of the lamps | padding around the clock's digits
};
struct DropInstance  { float4 a; float4 b; }; // a: x, y, radius, stretch
struct BokehInstance { float4 a; float4 b; }; // a: x, y, radius, intensity | b: rgb, seed
struct ShapeInstance { float4 a; float4 b; float4 c; float4 d; }; // p0p1 | p2p3 | rgb, intensity | kind, width, pattern, reflection
struct SpriteInstance { float4 a; float4 b; float4 c; float4 d; }; // a: x0, y0, x1, y1 | b: r0, r1, softness, opacity | c: rgb, parallax | d: kind, seed, foot of a trunk

// Scene kinds that the shaders tell apart (see RainScene.shaderParams).
inline bool isTraffic(float kind) { return kind > 5.5 && kind < 6.5; }
inline bool isPark(float kind)    { return kind > 6.5; }

constant float kGroundNear = 0.06;   // trees: perspective of the ground, 1 / depth at the bottom edge

constant float2 kQuad[4] = { float2(-1.0, -1.0), float2(1.0, -1.0), float2(-1.0, 1.0), float2(1.0, 1.0) };

// ───────────────────────── noise ─────────────────────────

float hash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float3 hash32(float2 p) {
    float3 p3 = fract(float3(p.xyx) * float3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yxz + 33.33);
    return fract((p3.xxy + p3.yzz) * p3.zyx);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + float2(1.0, 0.0));
    float c = hash12(i + float2(0.0, 1.0));
    float d = hash12(i + float2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p, int octaves) {
    float v = 0.0, amp = 0.5;
    for (int i = 0; i < octaves; i++) {
        v += amp * vnoise(p);
        p = p * 2.03 + float2(17.1, 9.7);
        amp *= 0.5;
    }
    return v;
}

float3 aces(float3 x) {
    return saturate((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14));
}

float2 glassToClip(float2 g, float aspect) {
    return float2(g.x / aspect * 2.0 - 1.0, 1.0 - g.y * 2.0);
}

// ───────────────────────── fullscreen ─────────────────────────

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2(float((vid << 1) & 2), float(vid & 2));
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ───────────────────────── 1. scene ─────────────────────────

float3 proceduralStreet(float2 g, float aspect, float4 P) {
    float vanish = P.x;
    float horizon = P.y;
    float warmth = P.z;
    float sk = P.w;
    float y = g.y;
    float xn = g.x / aspect;
    float side = saturate(abs(xn - vanish) / max(vanish, 1.0 - vanish));

    // sky: blue-black with city haze at the horizon (sodium-warm or LED-cool)
    float3 hazeColor = mix(float3(0.020, 0.028, 0.050), float3(0.060, 0.030, 0.012), warmth);
    float haze = exp(-abs(y - horizon) * 7.0);
    float3 col = mix(float3(0.004, 0.006, 0.012), float3(0.010, 0.010, 0.016), y);
    col += hazeColor * haze;

    // out-of-focus building masses, taller away from the vanishing point
    float skyline = horizon - (0.06 + 0.42 * side * side) * (0.7 + 0.6 * fbm(float2(g.x * 1.7 + sk, 2.3), 3));
    float building = smoothstep(skyline - 0.05, skyline + 0.05, y) * (1.0 - smoothstep(horizon, horizon + 0.12, y));
    float3 facade = float3(0.010, 0.009, 0.010)
                  + hazeColor * 0.75 * pow(fbm(g * float2(2.5, 1.8) + 4.0 + sk, 3), 3.0);
    col = mix(col, facade, building * 0.9);

    // wet asphalt reflecting the haze in soft vertical streaks
    float road = smoothstep(horizon - 0.01, horizon + 0.10, y);
    float streak = fbm(float2(g.x * 4.0 + sk, y * 0.6 + 1.0), 3);
    float3 asphalt = float3(0.012, 0.011, 0.012)
                   + hazeColor * haze * 1.5
                   + hazeColor * 0.5 * streak * (1.0 - side * 0.5) * exp(-(y - horizon) * 2.0);
    return mix(col, asphalt, road);
}

// River: night sky, a far skyline of lit windows, dark water, the window ledge.
float3 riverBackground(float2 g, float t, float4 P) {
    float hz = P.x, sk = P.y;
    float y = g.y;
    float3 col = float3(0.004, 0.007, 0.016) * (1.2 - y);
    col += float3(0.04, 0.024, 0.012) * exp(-abs(y - hz) * 9.0);

    // skyline: blocks of different heights with softened edges
    float bx = g.x * 9.0;
    float h0 = fbm(float2(floor(bx) / 9.0 * 3.0 + 2.0 + sk, 5.0), 2);
    float h1 = fbm(float2(floor(bx + 1.0) / 9.0 * 3.0 + 2.0 + sk, 5.0), 2);
    float skyLine = hz - (0.05 + 0.20 * mix(h0, h1, smoothstep(0.88, 1.0, fract(bx))));
    float bld = smoothstep(skyLine - 0.004, skyLine + 0.004, y) * (1.0 - smoothstep(hz - 0.003, hz + 0.003, y));
    float win = smoothstep(0.6, 0.85, fbm(float2(g.x * 35.0, y * 45.0) + sk, 2)) * bld;
    col = col * (1.0 - bld * 0.75) + bld * float3(0.006, 0.006, 0.008) + win * float3(0.08, 0.055, 0.028);

    // water with slow horizontal ripples catching the city glow
    float water = smoothstep(hz - 0.002, hz + 0.004, y);
    float dy = max(y - hz, 0.0);
    float ripple = fbm(float2(g.x * 4.0, pow(dy, 0.6) * 120.0 + t * 0.35), 3);
    float3 wcol = float3(0.003, 0.007, 0.011) + float3(0.03, 0.018, 0.01) * exp(-dy * 8.0) * ripple;
    col = mix(col, wcol, water);

    // the window ledge along the bottom of the frame
    col *= 1.0 - smoothstep(0.925, 0.945, y) * 0.75;
    return col;
}

// Rain hitting the river: rings spreading on the water and tiny splashes.
// Worked out on the water plane, so perspective flattens the rings by itself.
float rainRings(float2 g, float aspect, float t, float hz, float heavy) {
    const float camH = 8.0, f = 0.9;
    float dy = max(g.y - hz, 0.006);
    float onWater = step(hz + 0.006, g.y) * (1.0 - step(0.925, g.y));
    float z = camH * f / dy;                         // metres to that point of the water
    float x = (g.x - aspect * 0.5) * z / f;
    float fade = 1.0 - smoothstep(40.0, 90.0, z);
    float total = 0.0;
    for (int layer = 0; layer < 2; layer++) {
        float fl = float(layer);
        float cell = 1.1 + fl * 0.45;
        float2 w = float2(x, z) / cell + float2(fl * 17.3, fl * 5.1);
        float2 id = floor(w);
        float2 fp = fract(w);
        float3 h = hash32(id + 7.0 * fl);
        float2 c = 0.25 + 0.5 * h.xy;
        float period = (0.7 + 1.0 * h.z) * mix(1.0, 0.45, heavy);   // heavy rain: twice as many drops
        float phase = hash12(id * 1.7 + 3.0 + fl);
        float age = fract(t / period + phase) * period;   // seconds since the drop landed
        float d = length((fp - c) * cell);                 // metres from the impact
        float r = age * 0.75;
        float life = saturate(1.0 - age / 0.7);
        float wd = max(fwidth(d) * 1.2, 0.015);
        float ring = (1.0 - smoothstep(0.0, wd, abs(d - r))) * life * life;
        float ring2 = (1.0 - smoothstep(0.0, wd, abs(d - r * 0.55))) * life * life * 0.5;
        float splash = (1.0 - smoothstep(0.0, max(fwidth(d) * 1.5, 0.03), d)) * saturate(1.0 - age / 0.08);
        total += ring + ring2 + splash * 1.5;
    }
    return total * fade * onWater;
}

// Tokyo: a dark canyon of buildings, purple haze glowing above the street.
float3 tokyoBackground(float2 g, float4 P) {
    float vx = P.x, vy = P.y;
    float3 col = float3(0.006, 0.004, 0.010);
    float dvp = length(float2((g.x - vx) / 0.45, (g.y - vy + 0.25) / 0.45));
    col += exp(-dvp * 2.2) * float3(0.09, 0.03, 0.12);
    float road = smoothstep(vy - 0.005, vy + 0.03, g.y);
    return col * (1.0 - road * 0.3) + road * float3(0.004, 0.004, 0.007);
}

// Skyscrapers: a deep blue-black night sky, a narrow city glow low on the horizon
// and faint clouds catching it. Below the horizon there is only the dark gap between
// buildings (the facades themselves fill the view).
float3 towersBackground(float2 g, float t, float4 P) {
    float hz = P.y;
    float y = g.y;
    float up = saturate((hz - y) / hz);
    float3 col = float3(0.0015, 0.0025, 0.008) * (0.5 + 0.5 * up)
               + float3(0.010, 0.014, 0.030) * exp(-abs(y - hz) * 9.0)
               + float3(0.016, 0.009, 0.004) * exp(-abs(y - hz) * 30.0);
    float clouds = smoothstep(0.5, 0.8, fbm(float2(g.x * 1.6 + 3.0 + t * 0.004, y * 5.0 + 1.0), 4))
                 * exp(-max(hz - y, 0.0) * 6.0) * step(y, hz);
    col += clouds * float3(0.010, 0.011, 0.018);
    float below = smoothstep(hz - 0.002, hz + 0.02, y);
    return mix(col, float3(0.0015, 0.002, 0.004) + float3(0.005, 0.006, 0.010) * exp(-(y - hz) * 16.0), below);
}

// Landing: low cloud lit from below by the city and the airfield, a dark, wet field.
float3 landingBackground(float2 g, float t, float4 P) {
    float hz = P.x;
    float y = g.y;
    float clouds = fbm(float2(g.x * 1.2 + 3.0 + P.y + t * 0.003, y * 3.5 + 2.0 + P.y * 0.37), 5);
    float up = saturate((hz - y) / hz);
    float3 col = float3(0.004, 0.005, 0.009) * (0.5 + 0.5 * up)
               + float3(0.045, 0.032, 0.025) * exp(-max(hz - y, 0.0) * 4.0) * (0.5 + 0.8 * clouds) * step(y, hz);
    float field = smoothstep(hz - 0.003, hz + 0.01, y);
    float wet = 0.6 + 0.4 * fbm(float2(g.x * 6.0, y * 40.0), 3);
    float3 ground = float3(0.003, 0.004, 0.005) + float3(0.016, 0.013, 0.012) * exp(-(y - hz) * 7.0) * wet;
    return mix(col, ground, field);
}

// Airport: low cloud lit from below by the floodlit apron (sodium-warm, LED-cool or a mix),
// the wet concrete catching the glow. P = (horizon, seed, warmth, -).
float3 airportBackground(float2 g, float t, float4 P) {
    float hz = P.x, seed = P.y, warm = P.z;
    float y = g.y;
    float clouds = fbm(float2(g.x * 1.1 + seed + t * 0.003, y * 3.2 + seed * 0.3), 5);
    float3 glow = mix(float3(0.034, 0.034, 0.040), float3(0.060, 0.034, 0.018), warm);
    float up = saturate((hz - y) / hz);
    float3 sky = float3(0.003, 0.004, 0.008) * (0.4 + 0.6 * up)
               + glow * exp(-max(hz - y, 0.0) * 3.5) * (0.45 + 0.9 * clouds);
    float field = smoothstep(hz - 0.002, hz + 0.006, y);
    float wet = 0.55 + 0.45 * fbm(float2(g.x * 5.0 + 3.0, y * 30.0), 3);
    float3 ground = float3(0.004, 0.004, 0.005) + glow * 0.35 * exp(-(y - hz) * 6.0) * (0.7 + 0.3 * wet);
    return mix(sky, ground, field);
}

// Grass: a few rows of blades are tested per pixel, nearer rows drawn over farther
// ones. Rows are spaced evenly in log depth, so on screen they stay as far apart as the
// blades are tall. Waves of wind roll across and each blade bends from the root.
// `pixel` is the width of a pixel in glass units.
float3 grassBlades(float3 soil, float3 grass, float2 g, float pixel, constant Uniforms& U) {
    float aspect = U.a.x, t = U.a.y;
    float horizon = U.e.y, sk = U.e.w;
    float autumn = U.n.x, windDir = U.n.z;
    float gy = (g.y - horizon) / (1.0 - horizon);
    if (gy <= 0.0) return soil;
    const float rowStep = 1.07, spacing = 0.022;
    float z = 1.0 / (gy + kGroundNear);
    float nearest = floor(log(z) / log(rowStep));
    float3 col = soil;
    for (int j = 0; j < 4; j++) {
        float row = nearest - float(j);
        float zr = pow(rowStep, row);
        float scale = 1.0 / zr;                              // size on screen at this depth
        float fade = smoothstep(0.10, 0.24, scale);          // too small to see further off
        float xw = (g.x - aspect * 0.5) * zr;
        float shift = hash12(float2(row, sk));
        float cx = xw / spacing + shift;
        float first = floor(cx) - (fract(cx) < 0.5 ? 1.0 : 0.0);
        float aa = pixel * zr;
        for (int i = 0; i < 2; i++) {
            float cell = first + float(i);
            float3 h = hash32(float2(cell, row * 7.0 + sk));
            float height = 0.14 * scale * (0.55 + 0.9 * h.x);
            float v = (scale - kGroundNear - gy) / height;          // 0 at the root, 1 at the tip
            if (v <= 0.0 || v >= 1.0) continue;
            float bx = (cell + 0.15 + 0.7 * h.y - shift) * spacing;
            float gust = 0.5 + 0.5 * sin(t * 0.9 - windDir * bx * 1.1 + zr * 0.8 + sk);
            float bend = windDir * (0.10 + 0.60 * gust * gust)
                       + 0.10 * sin(t * 3.3 + h.z * 6.283) + (h.z - 0.5) * 0.5;
            float tall = height * zr * (1.0 - horizon);
            float w = 0.0035 * (1.0 - 0.85 * v);
            float e = abs(xw - bx - bend * v * v * tall);
            float cover = (1.0 - smoothstep(max(w, aa * 0.5) - aa * 0.5, max(w, aa * 0.5) + aa * 0.5, e))
                        * min(1.0, w / (aa * 0.5)) * fade;
            float3 blade = grass * (0.45 + 0.95 * v) * (0.75 + 0.5 * h.z);
            blade = mix(blade, float3(0.150, 0.120, 0.045) * (0.5 + 0.7 * v), autumn * 0.6 * h.y);
            col = mix(col, blade, cover);
        }
    }
    return col;
}

// Lamplight lying on the ground around the foot of a lamp, seen at a shallow angle.
float lampPool(float2 g, float4 lamp) {
    float2 d = (g - lamp.xy - float2(0.0, 0.02)) / float2(0.22, 0.055);
    return lamp.z / pow(1.0 + dot(d, d), 1.5);
}

// Trees: a dark overcast sky, distant woods and wet grass. The trees themselves are sprites.
float3 proceduralPark(float2 g, constant Uniforms& U) {
    float aspect = U.a.x, t = U.a.y;
    float horizon = U.e.y, tint = U.e.z, sk = U.e.w;
    float autumn = U.n.x, light = U.n.y;
    float y = g.y;
    float pixel = fwidth(g.x);                       // before any branch
    float3 glow = mix(float3(0.300, 0.320, 0.345), float3(0.360, 0.320, 0.270), tint);
    float onGround = smoothstep(horizon - 0.006, horizon + 0.006, y);
    float3 col = float3(0.0);

    if (onGround < 1.0) {
        // sky: heavy cloud overhead, brightest just above the horizon
        float3 zenith = mix(float3(0.085, 0.095, 0.115), float3(0.105, 0.098, 0.092), tint);
        col = mix(zenith, glow, pow(saturate(y / horizon), 2.2));
        // rain clouds: big dark bellies drifting slowly, ragged at the edges
        float cloud = fbm(float2(g.x * 0.7 + t * 0.010 + sk, y * 1.6 - sk), 5);
        float rag = fbm(float2(g.x * 2.6 + t * 0.022 - sk, y * 5.0 + sk), 4);
        col *= 0.48 + 0.75 * smoothstep(0.25, 0.80, cloud * 0.75 + rag * 0.25);
        // at night the town's glow on the clouds outshines the trees: they stand dark against it
        col *= 1.6;

        // two ranks of distant woods, fading into the haze, their tops stirring in the wind
        float3 leaf = mix(float3(0.060, 0.125, 0.050), float3(0.300, 0.170, 0.055), autumn);
        float sx = g.x + 0.004 * sin(t * 0.8 + g.x * 6.0);
        float ridge1 = horizon - 0.035 - 0.085 * fbm(float2(sx * 2.6 + sk, 1.7), 4);
        float3 woods1 = mix(leaf, glow * 0.9, 0.62) * (0.8 + 0.4 * fbm(g * float2(9.0, 6.0) + sk, 3));
        col = mix(col, woods1, smoothstep(ridge1 - 0.012, ridge1 + 0.012, y));
        float ridge2 = horizon - 0.008 - 0.050 * fbm(float2(sx * 4.3 + sk + 20.0, 5.1), 4);
        float3 woods2 = mix(leaf, glow * 0.9, 0.36) * (0.75 + 0.5 * fbm(g * float2(13.0, 8.0) + sk + 9.0, 3));
        col = mix(col, woods2, smoothstep(ridge2 - 0.010, ridge2 + 0.010, y));
    }

    if (onGround > 0.0) {
        // ground: wet grass receding into the haze, duller in autumn.
        // Fallen leaves are drawn as sprites, pooled under the trees they came from.
        float gy = saturate((y - horizon) / (1.0 - horizon));
        float2 gp = float2(g.x - aspect * 0.5, 1.0) / (gy + kGroundNear);
        float3 grass = mix(float3(0.045, 0.085, 0.026), float3(0.070, 0.072, 0.028), autumn);
        grass *= 0.55 + 0.9 * fbm(gp * float2(2.4, 1.1) + sk + 5.0, 4);
        grass *= mix(1.0, 0.6, gy);
        grass = grassBlades(grass * 0.55, grass * 1.25, g, pixel, U);
        // lamplight and window light are given relative to the daylight they add to
        float dim = max(light, 0.05);
        grass *= 1.0 + U.lc.rgb * (lampPool(g, U.l0) + lampPool(g, U.l1)) * 3.0 / dim;
        // light from the window we are looking through falls on the grass just outside
        float2 wd = (g - float2(U.l0.w, 1.15)) / float2(0.75, 0.42);
        grass *= 1.0 + float3(1.0, 0.78, 0.50) * U.l1.w * 0.8 / (dim * pow(1.0 + dot(wd, wd), 2.0));
        float3 ground = mix(grass, glow * 0.55, 0.55 * exp(-gy * 7.0));

        // the wet path the lamps stand along, seen at a shallow angle: dark, with the
        // glow of the sky on it and each lamp mirrored as a broken, shimmering streak
        float walk = U.n.w;
        float wy = walk + 0.010 * sin(g.x * 0.9 + sk * 0.7) + 0.004 * sin(g.x * 2.7 + sk);
        float halfW = 0.0065 + 0.0025 * (0.5 + 0.5 * sin(g.x * 2.1 + sk));
        float onWalk = 1.0 - smoothstep(halfW * 0.75, halfW * 1.25, abs(y - wy));
        if (onWalk > 0.0) {
            float ripple = 0.55 + 0.9 * vnoise(float2(g.x * 160.0, y * 900.0 + t * 1.5));
            float3 wet = float3(0.030, 0.030, 0.033) + glow * (0.28 + 0.2 * fbm(float2(g.x * 24.0, y * 160.0), 2));
            float3 shine = float3(0.0);
            for (int i = 0; i < 2; i++) {
                float4 L = i == 0 ? U.l0 : U.l1;
                float dx = (g.x - L.x) / 0.020;
                shine += L.z * exp(-dx * dx) * (0.7 + 0.6 * exp(-dx * dx * 6.0));
            }
            wet += U.lc.rgb * shine * ripple * 0.9 / dim;
            ground = mix(ground, wet, onWalk);
        }
        col = mix(col, ground, onGround);
    }
    return col * light;
}

// Traffic: a three-lane street seen from the driver's seat, and the same street behind us
// in the rear-view mirror. Camera constants and mirror geometry must match TrafficWorld.swift.
constant float kTrafficCamH = 1.15;
constant float kTrafficFocal = 0.92;
constant float kMirrorFocal = 0.30;

float4 trafficMirror(float aspect) {          // centre xy, half size xy (glass units)
    // up in the top-right corner, wide enough that the neon clock sits in its right half
    float hw = min(aspect * 0.16, 0.27);
    return float4(aspect - 0.035 - hw, 0.115, hw, 0.085);
}

float sdRoundBox(float2 p, float2 b, float r) {
    float2 q = abs(p) - b + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The mirror with its stalk up to the headliner (signed distance, < 0 inside).
float mirrorHousing(float2 g, float aspect) {
    float4 M = trafficMirror(aspect);
    float box = sdRoundBox(g - M.xy, M.zw, 0.04);
    float stalk = sdRoundBox(g - float2(M.x, (M.y - 0.05) * 0.5), float2(0.02, (M.y + 0.05) * 0.5), 0.005);
    return min(box, stalk);
}

float mirrorGlass(float2 g, float aspect) {
    float4 M = trafficMirror(aspect);
    return sdRoundBox(g - M.xy, M.zw - 0.012, 0.03);
}

// The street from a camera at (vx, hz) with focal length f. dir = +1 looking ahead, −1 looking back
// (the lane markings then run the other way). pix: one pixel in glass units.
float3 trafficStreet(float2 g, float vx, float hz, float f, float warm, float sk, float odo, float dir, float pix) {
    float2 q = (g - float2(vx, hz)) * (kTrafficFocal / f);   // in the main camera's units
    float y = q.y;
    float side = saturate(abs(q.x) / 0.9);
    float3 hazeColor = mix(float3(0.020, 0.028, 0.050), float3(0.060, 0.030, 0.012), warm);
    float haze = exp(-abs(y) * 7.0);
    float3 col = mix(float3(0.004, 0.006, 0.012), float3(0.010, 0.010, 0.016), saturate(y + 0.5)) + hazeColor * haze;

    float skyline = -(0.05 + 0.38 * side * side) * (0.7 + 0.6 * fbm(float2(q.x * 1.7 + sk, 2.3), 3));
    float building = smoothstep(skyline - 0.05, skyline + 0.05, y) * (1.0 - smoothstep(0.0, 0.10, y));
    float3 facade = float3(0.010, 0.009, 0.010)
                  + hazeColor * 0.75 * pow(fbm(float2(q.x * 2.5, y * 1.8) + 4.0 + sk, 3), 3.0);
    col = mix(col, facade, building * 0.9);

    float road = smoothstep(-0.01, 0.08, y);
    float streak = fbm(float2(q.x * 4.0 + sk, y * 0.6 + 1.0), 3);
    float3 asphalt = float3(0.012, 0.011, 0.012) + hazeColor * haze * 1.6
                   + hazeColor * 0.6 * streak * (1.0 - side * 0.4) * exp(-y * 2.0);
    col = mix(col, asphalt, road);

    // lane markings: dashed between the three lanes, solid along the edges, softly out of focus
    if (y > 0.003) {
        float gd = kTrafficCamH * kTrafficFocal / y;            // ground distance (m)
        float wx = q.x * gd / kTrafficFocal;                    // across the road (m)
        float soft = pix * kTrafficFocal / f + 0.004;           // blur, in main-camera glass units
        float wpx = soft * gd / kTrafficFocal;
        float sz = soft * gd * gd / (kTrafficCamH * kTrafficFocal);
        float z = odo + dir * gd;
        float mc = fract((z - 1.5) / 9.0 + 0.5) * 9.0 - 4.5;   // 3 m dash, 6 m gap
        float dash = 1.0 - smoothstep(1.5 - sz, 1.5 + sz, abs(mc));
        dash = mix(dash, 0.333, saturate(sz * 0.5));
        float lanesL = saturate((0.09 + wpx - abs(wx + 1.75)) / (2.0 * wpx))
                     + saturate((0.09 + wpx - abs(wx - 1.75)) / (2.0 * wpx));
        float edges = saturate((0.10 + wpx - abs(wx + 5.35)) / (2.0 * wpx))
                    + saturate((0.10 + wpx - abs(wx - 5.35)) / (2.0 * wpx));
        float lit = 0.10 + 0.10 * exp(-gd / 14.0) + 0.30 * exp(-gd / 50.0);
        float marks = (lanesL * dash + edges) * lit * (1.0 - smoothstep(140.0, 200.0, gd)) * smoothstep(0.003, 0.01, y);
        col += marks * (float3(0.9, 0.88, 0.82) * 0.6 + hazeColor * 4.0);
    }
    return col;
}

float3 photoSample(texture2d<float> photo, sampler s, float2 uv, float viewAspect, float photoAspect) {
    float2 p = uv - 0.5;
    if (viewAspect > photoAspect) p.y *= photoAspect / viewAspect;
    else                          p.x *= viewAspect / photoAspect;
    return photo.sample(s, p + 0.5).rgb;
}

// Neon tube sign: white-hot core, coloured glow and a wide haze.
// R = lit tubes, G = switched-off tubes (the unused AM/PM): dark glass that
// still catches a trace of light.
float3 neonClock(float2 gs, constant Uniforms& U,
                 texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, texture2d<float> c3,
                 sampler s) {
    if (U.h.y < 0.5) return float3(0.0);
    float2 cuv = (gs - U.g.xy) / U.g.zw;
    if (any(cuv < 0.0) || any(cuv > 1.0)) return float3(0.0);
    float2 core = c0.sample(s, cuv).rg;
    float2 glow1 = c1.sample(s, cuv).rg;
    float glow2 = c2.sample(s, cuv).r;
    float haze = c3.sample(s, cuv).r;
    const float3 tube = float3(0.15, 0.78, 1.0);     // cyan
    const float3 hot = float3(1.0, 0.95, 0.92);
    float3 lit = core.x * (tube * 1.9 + hot * 1.1 * core.x)
               + glow1.x * tube * 2.2
               + glow2 * tube * 1.6
               + haze * tube * 1.2;
    float3 off = core.y * (tube * 0.06 + 0.018) + glow1.y * tube * 0.02;
    return lit * U.h.x + off;
}

fragment float4 sceneFragment(FSOut in [[stage_in]],
                              constant Uniforms& U [[buffer(0)]],
                              texture2d<float> photo [[texture(0)]],
                              texture2d<float> clock0 [[texture(1)]],
                              texture2d<float> clock1 [[texture(2)]],
                              texture2d<float> clock2 [[texture(3)]],
                              texture2d<float> clock3 [[texture(4)]],
                              texture2d<float> shapesSharp [[texture(5)]],
                              texture2d<float> shapesSoft [[texture(6)]],
                              texture2d<float> shapesHaze [[texture(7)]],
                              sampler s [[sampler(0)]]) {
    float aspect = U.a.x;
    float t = U.a.y;
    float kind = U.m.x;
    float2 uvS = (in.uv - 0.5) / U.k.w + 0.5 + U.f.xy;   // parallax: far street
    float2 g = float2(uvS.x * aspect, uvS.y);
    // Traffic: the rear-view mirror shows the street behind us. It hangs inside the car,
    // so it stays put on screen; the composite picks this patch up as the mirror's glass.
    float2 gScreen = float2(in.uv.x * aspect, in.uv.y);
    bool inMirror = isTraffic(kind) && mirrorHousing(gScreen, aspect) < 0.006;
    float3 col;
    if (inMirror) {
        float4 M = trafficMirror(aspect);
        col = trafficStreet(gScreen, M.x, M.y + 0.006, kMirrorFocal, U.e.z, U.d.w * 100.0 + 37.0, U.e.w, -1.0, 2.0 / U.b.y);
    } else if (kind < 0.5) {
        col = U.c.y > 0.5 ? photoSample(photo, s, uvS, aspect, U.c.x) * U.c.z : proceduralStreet(g, aspect, U.e);
    } else if (kind < 1.5) {
        col = riverBackground(g, t, U.e);
    } else if (kind < 2.5) {
        col = tokyoBackground(g, U.e);
    } else if (kind < 3.5) {
        col = towersBackground(g, t, U.e);
    } else if (kind < 4.5) {
        col = landingBackground(g, t, U.e);
    } else if (kind < 5.5) {
        col = airportBackground(g, t, U.e);
    } else if (kind < 6.5) {
        col = trafficStreet(g, aspect * U.e.x, U.e.y, kTrafficFocal, U.e.z, U.d.w * 100.0, U.e.w, 1.0, 2.0 / U.b.y);
    } else {
        col = proceduralPark(g, U);
    }

    // neon tubes, panels and reflection streaks, out of focus at three radii
    if (inMirror) {
        // the cars behind us, dark against the street in the mirror (a little softer than the street ahead)
        col *= 1.0 - 0.85 * saturate(mix(shapesSharp.sample(s, in.uv).a, shapesSoft.sample(s, in.uv).a, 0.4));
    } else if (kind > 0.5 && !isPark(kind)) {
        float4 softA = shapesSoft.sample(s, in.uv);
        float3 soft = softA.rgb;
        float3 layer = shapesSharp.sample(s, in.uv).rgb * U.m.y + soft * U.m.z
                     + shapesHaze.sample(s, in.uv).rgb * U.m.w;
        if (kind < 1.5) {
            float hz = U.e.x;
            float water = smoothstep(hz, hz + 0.01, g.y);
            // the rain-stirred surface breaks the reflections up
            layer *= mix(1.0, 0.65 + 0.7 * vnoise(float2(g.x * 180.0, g.y * 900.0 + t * 2.0)), water);
            col += rainRings(g, aspect, t, hz, U.h.z) * (soft * 2.4 + 0.004);
        }
        if (kind > 2.5 && kind < 3.5) {
            // building silhouettes (alpha of the facade layer) hide the sky and the city behind them
            float cover = saturate(shapesSharp.sample(s, in.uv).a);
            col = mix(col, float3(0.002, 0.003, 0.005), cover);
        }
        if (kind > 4.5) {
            // the airframes / car bodies (alpha of the opaque shapes) hide what is behind them
            col *= 1.0 - saturate(isTraffic(kind) ? softA.a : shapesSharp.sample(s, in.uv).a);
        }
        col += layer;
    }
    // the sign hangs just behind the glass: it drifts with the bokeh layer.
    // (Among trees the clock is a reflection in the pane instead: paneReflection.)
    float2 gs = float2(in.uv.x * aspect, in.uv.y) - U.f.zw;
    if (isTraffic(kind)) {
        // Traffic: the clock is a display in the rear-view mirror (right half), no parallax
        if (inMirror) col += neonClock(gScreen, U, clock0, clock1, clock2, clock3, s) * 0.8;
    } else if (!isPark(kind)) {
        col += neonClock(gs, U, clock0, clock1, clock2, clock3, s);
    }
    return float4(col, 1.0);
}

// ───────────────────────── trees ─────────────────────────

// Distance to a rounded polygonal aperture (1.0 = edge).
float apertureDist(float2 p, float blades, float rot, float roundness) {
    float r = length(p);
    float seg = 2.0 * M_PI_F / blades;
    float a = atan2(p.y, p.x) + rot + 64.0 * M_PI_F;
    float local = fmod(a, seg) - 0.5 * seg;
    float poly = r * cos(0.5 * seg) / cos(local);
    return mix(poly, r, roundness);
}


struct SpriteVOut {
    float4 position [[position]];
    float2 local;                 // along the axis from end 0, and across it
    float length [[flat]];
    float2 radii [[flat]];
    float softness [[flat]];
    float4 color [[flat]];        // rgb, opacity
    float kind [[flat]];          // 0 clump, 1 oval leaf, 2 bark, 3 palmate leaf, 4 light
    float seed [[flat]];          // leaves: a phase, 0…2π
    float foot [[flat]];          // 1 where a trunk meets the ground
    float light [[flat]];         // bark: side and share of lamplight; lights: turn of the aperture
};

// Branches, leaves and clumps of foliage, drawn back to front.
vertex SpriteVOut spriteVertex(uint vid [[vertex_id]],
                               uint iid [[instance_id]],
                               const device SpriteInstance* inst [[buffer(0)]],
                               constant Uniforms& U [[buffer(1)]]) {
    SpriteInstance sp = inst[iid];
    float aspect = U.a.x;
    float2 d = sp.a.zw - sp.a.xy;
    float len = length(d);
    float2 ax = len > 1e-6 ? d / len : float2(1.0, 0.0);
    float2 ay = float2(-ax.y, ax.x);
    float ext = max(sp.b.x, sp.b.y) + sp.b.z;
    float2 c = kQuad[vid];
    float side = sp.d.z > 0.5 ? ext * 2.1 : ext;          // room for the roots to spread
    float2 local = float2(c.x > 0.0 ? len + ext : -ext, c.y * side);
    float2 g = sp.a.xy + ax * local.x + ay * local.y;
    // parallax: far trees move with the backdrop, near ones up to three times as far
    g -= U.f.xy * float2(aspect, 1.0) * (1.0 + 2.0 * sp.c.w);
    float2 centre = float2(aspect * 0.5, 0.5);
    g = (g - centre) * U.k.w + centre;                    // the backdrop's zoom
    SpriteVOut o;
    o.position = float4(glassToClip(g, aspect), 0.0, 1.0);
    o.local = local;
    o.length = len;
    o.radii = sp.b.xy;
    o.softness = sp.b.z;
    o.color = float4(sp.c.rgb, sp.b.w);
    o.kind = sp.d.x;
    o.seed = sp.d.y;
    o.foot = sp.d.z;
    o.light = sp.d.w;
    return o;
}

fragment float4 spriteFragment(SpriteVOut in [[stage_in]]) {
    float len = max(in.length, 1e-6);
    float t = saturate(in.local.x / len);
    float r = mix(in.radii.x, in.radii.y, t);
    float kind = in.kind;
    float seed = in.seed;
    float fold = seed > M_PI_F ? 1.0 : -1.0;        // which half of a leaf catches the light
    float3 col = in.color.rgb;
    float d;

    if (kind > 3.5) {
        // light, added to whatever is behind it: a lamp or a window out of focus, a disc shaped
        // by the aperture as in bokehFragment, or a glow in the wet air
        float2 q = (in.local - float2(t * in.length, 0.0)) / r;
        float rr = length(q);
        if (seed > 0.5) {
            float rot = in.light * 6.2831;
            float dd = apertureDist(q, 7.0, rot, 0.65);
            float edge = max(in.softness / r, 0.02);
            float body = 1.0 - smoothstep(1.0 - edge, 1.0 + edge, dd);
            float rim = smoothstep(0.55, 0.97, dd) * 0.55;               // brighter outline
            float rings = 1.0 + 0.035 * sin(dd * 38.0 + in.light * 20.0);
            float dust = 0.93 + 0.07 * vnoise(q * 9.0 + in.light * 50.0);
            return float4(col * body * (0.72 + rim) * rings * dust, 0.0);
        }
        float halo = exp(-rr * rr * 3.5) * (1.0 - smoothstep(0.85, 1.0, rr));
        return float4(col * halo, 0.0);
    }
    if (kind > 2.5) {
        // a maple or sweetgum leaf: five pointed lobes fanning out from the top of the stalk
        const float2 axes[5] = { float2(1.0, 0.0), float2(0.5817, 0.8134), float2(0.5817, -0.8134),
                                 float2(-0.3702, 0.9290), float2(-0.3702, -0.9290) };
        const float reach[5] = { 0.90, 0.80, 0.80, 0.52, 0.52 };
        float2 q = float2(in.local.x - 0.10 * len, in.local.y);
        d = length(q) - 0.20 * len;                 // the webbing between the lobes
        float vein = 1.0;
        for (int i = 0; i < 5; i++) {
            float L = reach[i] * len;
            float s = dot(q, axes[i]) / L;
            float e = abs(q.x * axes[i].y - q.y * axes[i].x);
            float sc = saturate(s);
            float width = L * 0.27 * pow(max(sin(M_PI_F * pow(sc, 0.55)), 0.0), 0.9);
            d = min(d, max(e - width, max(-s, s - 1.0) * L));
            if (s > 0.0 && s < 1.0) vein = min(vein, e / (0.035 * len));
        }
        col *= 1.0 - 0.20 * exp(-vein * vein);
        col *= 1.0 + 0.16 * fold * clamp(q.y / (0.2 * len), -1.0, 1.0);
        col *= mix(0.94, 1.08, t);
    } else if (kind > 0.5 && kind < 1.5) {
        // an oval leaf: rounded at the stalk, widest before the middle, drawn out to a point
        float across = in.local.y / r;
        float width = r * pow(max(sin(M_PI_F * pow(t, 0.72)), 0.0), 0.8);
        d = max(abs(in.local.y) - width, max(-in.local.x, in.local.x - in.length));
        col *= 1.0 + 0.20 * fold * clamp(across * 2.0, -1.0, 1.0);
        col *= 1.0 - 0.22 * exp(-across * across * 30.0);       // midrib
        col *= mix(0.92, 1.10, t);                              // paler towards the tip
    } else {
        d = length(in.local - float2(t * in.length, 0.0)) - r;
        if (kind > 1.5) {
            if (in.foot > 0.5 && in.local.x < in.length) {
                // the foot of a trunk: it widens gently into its roots, more on one side than
                // the other and never quite evenly, and meets the ground along a shallow,
                // uneven curve, as a round column does when seen from a little above
                float up = max(in.local.x, 0.0);
                float side = in.local.y > 0.0 ? 1.0 : -1.0;
                float rise = 1.0 - smoothstep(0.0, in.length, up);
                float flare = (0.40 + 0.40 * vnoise(float2(seed * 53.0 + side * 3.7, 1.3))) * exp(-up / (1.8 * r));
                float knots = 0.07 * sin(up / r * 2.3 + seed * 40.0 + side * 1.7);
                r *= 1.0 + (flare + knots) * rise;
                float yy = clamp(in.local.y / r, -1.0, 1.0);
                float sill = -0.28 * r * sqrt(1.0 - yy * yy)
                           + 0.16 * r * (vnoise(float2(yy * 2.5 + seed * 17.0, 4.0)) - 0.5);
                d = max(abs(in.local.y) - r, sill - in.local.x);
            }
            if (d >= in.softness) return float4(0.0);   // outside the limb: skip the bark
            // bark: a rounded limb lit from the sky, furrowed along its length, with patches of moss.
            // Lamplight is part of the colour: it lands on the side facing the lamp, as a wet sheen
            float across = clamp(in.local.y / r, -1.0, 1.0);
            float round = sqrt(1.0 - across * across);
            float share = abs(in.light);
            float facing = smoothstep(-0.3, 0.95, across * sign(in.light));
            // the wet sheen is broken up by the furrows and runs of water down the bark
            facing *= 0.35 + 0.9 * vnoise(float2(in.local.x * 90.0 + seed * 61.0, across * 1.5));
            col = col * (1.0 - share) * (0.50 + 0.60 * round) * (1.0 + 0.30 * across)
                + col * share * (0.10 + 1.9 * facing * facing);
            float2 q = float2(in.local.x * 70.0, in.local.y * 320.0) + seed * 91.0;
            col *= 0.55 + 0.9 * fbm(q, 3);
            float moss = smoothstep(0.52, 0.72, fbm(float2(in.local.x * 14.0, in.local.y * 40.0) + seed * 37.0, 3));
            col = mix(col, float3(dot(col, float3(0.6))) * float3(0.55, 0.80, 0.35), moss * 0.40);
        }
    }

    float a = in.color.a * (1.0 - smoothstep(-in.softness, in.softness, d));   // defocused edge
    return float4(col * a, a);
}

// ───────────────────────── bokeh ─────────────────────────

struct BokehVOut {
    float4 position [[position]];
    float2 local;
    float3 color;
    float intensity;
    float2 catDir;
    float seed;
    float2 g;        // glass position
    float clip;      // Traffic: 1 street light (hidden behind the mirror), 2 mirror light (only in its glass)
    float aspect;
};

vertex BokehVOut bokehVertex(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             const device BokehInstance* inst [[buffer(0)]],
                             constant Uniforms& U [[buffer(1)]]) {
    BokehInstance b = inst[iid];
    float aspect = U.a.x;
    float2 corner = kQuad[vid] * 1.15;
    bool traffic = isTraffic(U.m.x);
    bool inMirror = traffic && b.b.w >= 10.0;               // the mirror hangs in the car: no parallax
    float2 g = b.a.xy + (inMirror ? float2(0.0) : U.f.zw) + corner * b.a.z;   // parallax: lights
    BokehVOut o;
    o.position = float4(glassToClip(g, aspect), 0.0, 1.0);
    o.local = corner;
    o.color = b.b.rgb;
    o.intensity = b.a.w;
    o.seed = b.b.w;
    o.catDir = (b.a.xy - float2(aspect * 0.5, 0.5)) / float2(aspect * 0.5, 0.5);
    o.g = g;
    o.clip = traffic ? (inMirror ? 2.0 : 1.0) : 0.0;
    o.aspect = aspect;
    return o;
}

fragment float4 bokehFragment(BokehVOut in [[stage_in]]) {
    if (in.clip > 0.5) {
        if (in.clip < 1.5 ? mirrorHousing(in.g, in.aspect) < 0.0 : mirrorGlass(in.g, in.aspect) > 0.0) discard_fragment();
    }
    float2 p = in.local;
    float cat = length(in.catDir);
    float2 cdir = cat > 1e-3 ? in.catDir / cat : float2(0.0);
    float catAmt = smoothstep(0.35, 1.3, cat) * 0.55;     // mechanical vignetting → cat's-eye
    float rot = in.seed * 6.2831;
    const float3 chroma = float3(1.012, 1.0, 0.986);      // lateral chromatic fringe

    float3 col = float3(0.0);
    for (int c = 0; c < 3; c++) {
        float2 q = p * chroma[c];
        float d1 = apertureDist(q, 7.0, rot, 0.65);
        float d2 = length(q + cdir * catAmt);
        float d = max(d1, d2);
        float body = 1.0 - smoothstep(0.965, 1.035, d);
        float rim = smoothstep(0.55, 0.97, d) * 0.55;               // brighter outline (spherical aberration)
        float rings = 1.0 + 0.035 * sin(d * 38.0 + in.seed * 20.0); // "onion rings" of aspheric optics
        float dust = 0.93 + 0.07 * vnoise(q * 9.0 + in.seed * 50.0);
        col[c] = body * (0.72 + rim) * rings * dust;
    }
    return float4(col * in.color * in.intensity, 1.0);
}

// ───────────────────────── neon shapes & streaks ─────────────────────────

struct ShapeVOut {
    float4 position [[position]];
    float2 g;
    float2 uv;
    float2 p0;
    float2 p1;
    float4 color;
    float4 info;
};

vertex ShapeVOut shapeVertex(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             const device ShapeInstance* inst [[buffer(0)]],
                             constant Uniforms& U [[buffer(1)]]) {
    ShapeInstance sh = inst[iid];
    float aspect = U.a.x;
    // drifts with the bokeh layer (Traffic's mirror shapes hang in the car: they don't)
    float2 off = (isTraffic(U.m.x) && sh.d.w > 1.5) ? float2(0.0) : U.f.zw;
    float2 pos, uv;
    if (sh.d.x > 0.5 && sh.d.x < 1.5) {        // tube: a capsule around p0→p1
        float2 p0 = sh.a.xy, p1 = sh.a.zw;
        float2 dir = p1 - p0;
        float len = length(dir);
        dir = len > 1e-6 ? dir / len : float2(1.0, 0.0);
        float2 nrm = float2(-dir.y, dir.x);
        float h = sh.d.y;                      // = 2 × half width: room for the soft edge
        float2 corner = kQuad[vid];
        float2 base = corner.x < 0.0 ? p0 - dir * h : p1 + dir * h;
        pos = base + nrm * corner.y * h;
        uv = corner;
    } else {                                   // panel / streak: corners p0 p1 p2 p3, strip order 0 1 3 2
        float2 P[4] = { sh.a.xy, sh.a.zw, sh.b.zw, sh.b.xy };
        pos = P[vid];
        uv = float2((vid == 1 || vid == 3) ? 1.0 : 0.0, vid >= 2 ? 1.0 : 0.0);
    }
    ShapeVOut o;
    o.g = pos + off;
    o.position = float4(glassToClip(o.g, aspect), 0.0, 1.0);
    o.uv = uv;
    o.p0 = sh.a.xy + off;
    o.p1 = sh.a.zw + off;
    o.color = sh.c;
    o.info = sh.d;
    return o;
}

float3 crownColor(float i) {   // must match TowersWorld.crownColors
    if (i < 1.5) return float3(1.0, 0.85, 0.55);
    if (i < 2.5) return float3(0.6, 0.8, 1.0);
    if (i < 3.5) return float3(1.0, 1.0, 1.0);
    if (i < 4.5) return float3(0.3, 0.6, 1.0);
    return float3(1.0, 0.3, 0.5);
}

// A skyscraper facade: a grid of windows, some lit (warm homes, cool offices,
// whole lit office floors), switching on and off over minutes; a lit crown on top.
// color = (seed, share of lit windows, share of lit office floors, brightness),
// info  = (3 + haze/2, columns, floors, crown colour index or 0).
float4 facadeColor(ShapeVOut in, float t) {
    float haze = (in.info.x - 3.0) * 2.0;
    float cols = in.info.y, floors = in.info.z, crown = in.info.w;
    float seed = in.color.x, pLit = in.color.y, office = in.color.z, bright = in.color.w;
    float2 c = float2(in.uv.x * cols, (1.0 - in.uv.y) * floors);
    float2 i = floor(c), fr = fract(c);
    float win = smoothstep(0.12, 0.2, fr.x) * (1.0 - smoothstep(0.8, 0.88, fr.x))
              * smoothstep(0.18, 0.28, fr.y) * (1.0 - smoothstep(0.75, 0.85, fr.y));
    bool litFloor = hash12(float2(i.y * 1.7 + seed, seed * 3.1)) < office;
    float period = 60.0 + 180.0 * hash12(i + seed * 0.37);              // each window has its own evening
    float epoch = floor((t + period * hash12(i * 1.9 + seed)) / period);
    float hw = hash12(float2(i.x * 3.1 + seed * 7.0 + epoch * 13.7, i.y * 1.3 + seed));
    float lit = litFloor ? step(hw, 0.92) : step(hw, pLit);
    float tint = hash12(float2(i.x + seed * 2.0, i.y * 2.3));
    float3 col = (litFloor || tint < 0.35) ? float3(0.78, 0.90, 1.0)
               : (tint > 0.93 ? float3(0.70, 1.0, 0.82) : float3(1.0, 0.70, 0.38));
    float level = 0.55 + 0.45 * hash12(float2(i.x * 0.7 + 3.0, i.y * 0.9 + seed * 5.0));
    float3 e = win * lit * level * col * bright * 1.35;
    if (crown > 0.5 && c.y > floors - 3.2) e += crownColor(crown) * bright * 0.9;
    // near-black glass catching a trace of the city glow, and a little blue distance haze
    e += float3(0.004, 0.005, 0.009) * (1.0 - in.uv.y) * 0.25 * (1.0 - haze)
       + float3(0.006, 0.008, 0.016) * haze * 0.35;
    return float4(e, 1.0);
}

fragment float4 shapeFragment(ShapeVOut in [[stage_in]], constant Uniforms& U [[buffer(0)]]) {
    float kind = in.info.x;
    float pattern = in.info.z;
    float t = U.a.y;
    if (kind > 2.5 && kind < 3.5) return facadeColor(in, t);
    if (kind > 4.5) {                          // solid: an airframe, a car body, opaque
        if (isTraffic(U.m.x)) {                     // Traffic: the mirror's cars stay in the mirror, the rest outside it
            if (in.info.w > 1.5 ? mirrorGlass(in.g, U.a.x) > 0.004 : mirrorHousing(in.g, U.a.x) < 0.0) discard_fragment();
        }
        return float4(in.color.rgb * in.color.a, 1.0);
    }
    // in the Airport scene everything else glows on top of the airframes without hiding the scene
    float coverage = U.m.x > 4.5 ? 0.0 : 1.0;
    if (kind > 3.5) {                          // soft glare: landing lights in the rain
        float2 d = (in.uv - 0.5) * 2.0;
        return float4(in.color.rgb * in.color.a * exp(-dot(d, d) * 3.0), coverage);
    }
    float m = 1.0;
    if (kind > 0.5 && kind < 1.5) {
        float2 pa = in.g - in.p0, ba = in.p1 - in.p0;
        float hh = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-10), 0.0, 1.0);
        float d = length(pa - ba * hh);
        float hw = in.info.y * 0.5;
        m = 1.0 - smoothstep(hw * 0.5, hw * 1.9, d);
    } else if (kind > 1.5) {                   // water streak: fades away, shimmers
        m = exp(-in.uv.y * 1.8) * smoothstep(0.5, 0.8, vnoise(float2(in.g.x * 40.0, in.g.y * 320.0 + t * 1.5)));
    } else if (pattern > 0.0) {                // lettering
        m = 0.45 + 0.55 * smoothstep(0.35, 0.6, vnoise(float2(in.g.x * 500.0, in.g.y * pattern)));
    } else if (pattern < -0.5) {               // LED screen: two complementary colour fields + scanlines
        float split = smoothstep(0.3, 0.7, vnoise(float2(in.g.x * 8.0, in.g.y * 10.0 + t * 0.2)));
        m = (pattern > -1.5 ? split : 1.0 - split) * (0.7 + 0.3 * sin(in.g.y * 1400.0));
    }
    if (in.info.w > 0.5) {                     // reflection in the wet road
        m *= 0.4 + 0.6 * smoothstep(0.4, 0.7, vnoise(float2(in.g.x * 60.0, in.g.y * 6.0)));
    }
    if (U.h.y > 0.5) {                         // keep the neon clock's corner calm
        float aspect = U.a.x;
        float corner = smoothstep(aspect - 0.75, aspect - 0.45, in.g.x) * (1.0 - smoothstep(0.26, 0.42, in.g.y));
        m *= 1.0 - 0.75 * corner;
    }
    return float4(in.color.rgb * in.color.a * m, coverage);
}

// ───────────────────────── 3. water height field ─────────────────────────

struct DropVOut {
    float4 position [[position]];
    float2 local;
    float r;
    float stretch;
};

vertex DropVOut dropVertex(uint vid [[vertex_id]],
                           uint iid [[instance_id]],
                           const device DropInstance* inst [[buffer(0)]],
                           constant Uniforms& U [[buffer(1)]]) {
    DropInstance d = inst[iid];
    float aspect = U.a.x;
    float r = max(d.a.z, 1e-5);
    float st = d.a.w;
    float2 c = kQuad[vid];
    const float ext = 1.65;
    float2 local = float2(c.x * ext * 1.1,
                          c.y < 0.0 ? c.y * ext * st * 1.15 : c.y * ext * (1.0 + (st - 1.0) * 0.3));
    float2 g = d.a.xy + local * r * float2(1.0, U.h.w);   // squashed on a raked windscreen (Traffic)
    DropVOut o;
    o.position = float4(glassToClip(g, aspect), 0.0, 1.0);
    o.local = local;
    o.r = r;
    o.stretch = st;
    return o;
}

// Metaball kernel: surface of a lone drop sits exactly at value 1.0.
fragment float4 dropFragment(DropVOut in [[stage_in]]) {
    float2 p = in.local;
    float st = in.stretch;
    float py = p.y < 0.0 ? p.y / st : p.y / (1.0 + (st - 1.0) * 0.3); // tail above, round front below
    float taper = 1.0 + max(-py, 0.0) * (st - 1.0) * 0.6;
    float px = p.x * taper;
    float d2 = (px * px + py * py) / (1.6 * 1.6);
    if (d2 >= 1.0) discard_fragment();
    float k = 1.0 - d2;
    float b = k * k * k / 0.2267;
    return float4(b, b * in.r, 0.0, 0.0);
}

// ───────────────────────── 4. condensation memory ─────────────────────────

fragment float4 fogFragment(FSOut in [[stage_in]],
                            constant Uniforms& U [[buffer(0)]],
                            texture2d<float> prevFog [[texture(0)]],
                            texture2d<float> water [[texture(1)]],
                            sampler s [[sampler(0)]]) {
    float2 uv = in.uv;
    float aspect = U.a.x;
    float2 g = float2(uv.x * aspect, uv.y);
    float dt = U.a.z;

    // condensation is uneven: patches, and heavier towards the bottom of the pane
    float maxFog = mix(0.55, 1.0, smoothstep(0.25, 0.75, fbm(g * 1.3 + 7.3, 4)));
    maxFog *= mix(0.85, 1.0, uv.y);

    float2 prev = prevFog.sample(s, uv).rg;
    float fog = prev.r;
    float wet = prev.g;
    if (U.a.w > 0.5) {
        fog = maxFog * (0.85 + 0.15 * vnoise(g * 20.0));
        wet = 0.0;
    }

    float w = water.sample(s, uv).r;

    // re-fogging: exponential approach, slower where the glass is still wet
    float rate = mix(0.6, 1.4, fbm(g * 2.7 + 3.1, 3)) * (1.0 - wet * 0.85);
    fog += (maxFog - fog) * (1.0 - exp(-dt * rate / U.d.x));

    // water (and the halo around it) wipes condensation away
    fog *= 1.0 - smoothstep(0.3, 0.95, w);
    wet = max(wet * exp(-dt / U.d.y), smoothstep(0.5, 1.0, w));

    return float4(saturate(fog), saturate(wet), 0.0, 1.0);
}

// ───────────────────────── 5. composite ─────────────────────────

// Falling rain between the window and the river: thin streaks, only visible
// where there is light behind them.
float rainCurtain(float2 g, float t, float heavy) {
    // Each streak is a drop smeared by the exposure: ~2–3 % of the screen height,
    // falling at roughly half a screen per second. The far layer is slower,
    // shorter and fainter, which gives the curtain some depth.
    // Heavy rain: far more streaks, a little faster.
    // Every column gets its own independent rhythm, speed and phase, and every
    // single drop its own offset, length and chance to be missing — so streaks
    // never line up into horizontal rows.
    const float speeds[2]  = { 0.55, 0.36 };     // screen heights per second
    const float lengths[2] = { 0.028, 0.017 };   // screen heights
    const float columns[2] = { 300.0, 460.0 };   // streak columns across the screen height
    const float gains[2]   = { 1.0, 0.55 };
    float threshold = mix(0.72, 0.12, heavy);    // share of columns that carry rain: ~28 % light, ~88 % heavy
    float total = 0.0;
    for (int L = 0; L < 2; L++) {
        float fl = float(L);
        float2 p = float2(g.x + g.y * mix(0.05, 0.08, heavy), g.y);
        float column = floor(p.x * columns[L]);
        float lx = fract(p.x * columns[L]) - 0.5;
        float3 ch = hash32(float2(column, 11.0 + fl * 3.0));       // presence, rhythm, speed
        float phase = hash12(float2(column * 1.37 + 5.3, 7.1 + fl));
        float rep = (2.5 + 2.0 * ch.y) * mix(1.0, 1.6, heavy);    // drops per screen height
        float speed = speeds[L] * (0.8 + 0.4 * ch.z) * mix(1.0, 1.15, heavy);
        float w = (p.y - t * speed) * rep + phase * 17.0;
        float k = floor(w);                                        // which drop of this column
        float3 dh = hash32(float2(column * 0.731 + k * 1.913, 3.7 + fl));
        float start = dh.x * 0.55;                                 // drop's own place in its cycle
        float len = lengths[L] * rep * (0.7 + 0.6 * dh.y);         // and its own length
        float v = fract(w) - start;
        float streak = smoothstep(0.0, len * 0.3, v) * (1.0 - smoothstep(len * 0.55, len, v));
        float present = step(mix(0.3, 0.12, heavy), dh.z);         // some drops are simply missing
        float line = 1.0 - smoothstep(0.08, 0.35, abs(lx));
        total += streak * present * line * step(threshold, ch.x) * (0.4 + 0.6 * ch.x) * gains[L];
    }
    return total;
}

struct Bead { float2 n; float mask; };

// Tiny droplets: condensation beads on the fog, or residue left in fresh trails.
Bead microDrop(float2 g, float scale, float seed, float aspect, float wetMode,
               texture2d<float> fogT, sampler s) {
    float2 p = g * scale;
    float2 id = floor(p);
    float2 f = fract(p) - 0.5;
    float3 h = hash32(id + seed);
    float rad = mix(0.12, 0.34, h.z * h.z);
    float2 c = (h.xy - 0.5) * (1.0 - 2.0 * rad);
    float2 cg = (id + 0.5 + c) / scale;
    float2 fw = fogT.sample(s, float2(cg.x / aspect, cg.y), level(0.0)).rg;
    float presence = wetMode > 0.5 ? fw.g * (1.0 - fw.r) : smoothstep(0.25, 0.8, fw.r);
    float exists = step(hash12(id * 1.37 + seed + 3.3), presence * 0.8);
    float2 d = (f - c) / rad;
    float l = length(d);
    float aa = fwidth(l) + 1e-4;
    Bead b;
    b.mask = (1.0 - smoothstep(1.0 - aa, 1.0 + aa, l)) * exists;
    b.n = d * 0.85;
    return b;
}

float3 shadeBead(float3 base, Bead b, float2 uv, float2 toUV, float strength,
                 texture2d<float> scene, sampler s) {
    if (b.mask <= 0.0) return base;
    float nz = sqrt(saturate(1.0 - dot(b.n, b.n)));
    float edge = 1.0 - nz;
    float3 col = scene.sample(s, uv - b.n * toUV * 0.02, level(0.0)).rgb;
    col *= 1.0 - smoothstep(0.25, 0.85, edge) * 0.85;
    return mix(base, col * 1.05, b.mask * strength);
}

// The clock's tubes out of focus: `blur` 0 keeps the core, 1 leaves only the glow.
float3 softClock(float2 q, float3 tube, constant Uniforms& U,
                 texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, sampler s, float blur) {
    float2 cuv = (q - U.g.xy) / U.g.zw;
    if (any(cuv < 0.0) || any(cuv > 1.0)) return float3(0.0);
    float core = c0.sample(s, cuv).r;
    float glow1 = c1.sample(s, cuv).r;
    float glow2 = c2.sample(s, cuv).r;
    return tube * mix(core * 0.9 + glow1 * 1.5 + glow2 * 0.5, glow1 * 0.5 + glow2 * 1.6, blur);
}

// Among trees a neon sign would be out of place. There the clock stands on a table in
// the room behind us and is mirrored faintly in the pane: soft, steady, amber in autumn
// and light green in summer, doubled by the second pane, and mirrored again in the
// polish of the table top. It shows best against the dark and where the glass is clear.
float3 paneReflection(float2 uv, float aspect, float fog, float3 behind, constant Uniforms& U,
                      texture2d<float> c0, texture2d<float> c1, texture2d<float> c2, sampler s) {
    if (!isPark(U.m.x) || U.h.y < 0.5) return float3(0.0);
    const float padding = U.lc.w;
    const float table = 0.875;                        // where the table top meets the clock
    float2 gs = float2(uv.x * aspect, uv.y);
    // NeonClock lays the digits out in the top-right corner; bring them down to the table
    float drop = table - 0.012 - (U.g.y + U.g.w - padding);
    if (gs.y < U.g.y + drop) return float3(0.0);      // above the clock there is nothing
    float3 tube = mix(float3(0.42, 1.0, 0.40), float3(1.0, 0.50, 0.14), U.n.x);
    float middle = U.g.x + U.g.z * 0.5;
    float reach = (gs.x - middle) / (U.g.z * 0.5 - padding + 0.10);

    float3 sum = softClock(gs - float2(0.0, drop), tube, U, c0, c1, c2, s, 0.40);
    sum += softClock(gs - float2(0.0065, drop + 0.0040), tube, U, c0, c1, c2, s, 0.40) * 0.25;   // second pane

    // the table: a faint line of light along its edge, the clock's glow lying on it,
    // and the digits upside down in the polish, fading with depth
    float below = gs.y - table;
    float near = exp(-reach * reach * 1.2);
    sum += tube * 0.030 * near * exp(-below * below / (0.0030 * 0.0030));
    if (below > 0.0) {
        float fade = exp(-below / 0.060);
        sum += tube * 0.060 * near * fade;
        float2 mirrored = float2(gs.x, table - below * 1.25);
        sum += softClock(mirrored - float2(0.0, drop), tube, U, c0, c1, c2, s, 1.0) * 0.55 * fade;
    }

    float dark = 1.0 - smoothstep(0.02, 0.30, dot(behind, float3(0.2126, 0.7152, 0.0722)));
    return sum * 0.30 * mix(0.55, 1.0, dark) * mix(1.0, 0.55, fog);
}


// Traffic: inside our car, in front of the windscreen — the top of the dashboard, the
// steering wheel's rim (out of focus, the lens is on the glass) and the rear-view mirror.
// The rear window, seen in the mirror: it is wet too. Drops scattered over the glass and a few
// rivulets running down it, all well out of focus (the lens is on the windscreen, the rear
// window is ~3 m away through the mirror). Returns a refraction offset (glass units) in xy,
// how much water is there in z (for extra blur) and a darkening in w (the drops' rims).
float4 rearWindowWater(float2 g, float t) {
    float2 off = float2(0.0);
    float water = 0.0, dark = 0.0;
    // drops, two sizes
    for (int L = 0; L < 2; L++) {
        float scale = L == 0 ? 55.0 : 95.0;
        float2 q = g * scale + float(L) * 17.3;
        float2 id = floor(q);
        float2 f = fract(q) - 0.5;
        float3 h = hash32(id + 3.1 + float(L) * 9.7);
        if (h.x > 0.6) continue;
        float r = mix(0.16, 0.36, h.z);
        float2 d = (f - (h.xy - 0.5) * (1.0 - 2.0 * r) * 0.9) / r;
        float l = length(d);
        float m = 1.0 - smoothstep(0.55, 1.05, l);
        off += d * m * (0.0035 / scale * 55.0);
        water += m;
        dark += smoothstep(0.45, 0.95, l) * m;
    }
    // rivulets: a drop sliding down, wobbling, leaving a wet trail above it
    float cx = g.x * 38.0;
    float col = floor(cx);
    float3 hc = hash32(float2(col, 7.3));
    if (hc.x < 0.3) {
        float span = 0.26;
        float speed = 0.025 + 0.05 * hc.y;
        float head = -0.04 + fract(t * speed / span + hc.z) * span;
        float wob = fract(cx) - 0.5 + 0.12 * sin(g.y * 70.0 + hc.z * 40.0);
        float above = head - g.y;
        float trail = step(0.0, above) * exp(-above * 9.0) * (1.0 - smoothstep(0.06, 0.16, abs(wob)));
        float by = (g.y - head) / 0.007;
        float bead = exp(-by * by) * (1.0 - smoothstep(0.12, 0.3, abs(wob)));
        off += float2(sign(wob) * trail * 0.0025, 0.0) + float2(wob, g.y - head) * bead * 0.02;
        water += trail * 0.6 + bead;
        dark += bead * smoothstep(0.1, 0.3, abs(wob)) * 0.5;
    }
    return float4(off, saturate(water), saturate(dark));
}

float3 trafficInterior(float3 col, float2 uv, float aspect, float t,
                       texture2d<float> scene, texture2d<float> blurT, sampler s) {
    float2 g = float2(uv.x * aspect, uv.y);
    // how much light the street throws into the car (a few taps of the blurred scene, uniform:
    // every pixel reads the same three texels, so this is cheap)
    float3 street = blurT.sample(s, float2(0.3, 0.45)).rgb + blurT.sample(s, float2(0.5, 0.5)).rgb
                  + blurT.sample(s, float2(0.7, 0.45)).rgb;
    float spill = dot(street, float3(0.111));

    // the A-pillar on the left: a dark, out-of-focus strut running from the top-left corner
    // down towards the dashboard; beyond it a sliver of the side window
    float pillarX = (0.02 + 0.10 * g.y) * aspect / 1.78;            // its inner edge at this height
    float pillar = (1.0 - smoothstep(pillarX - 0.012, pillarX + 0.012, g.x))
                 * smoothstep(pillarX - 0.075, pillarX - 0.05, g.x);
    float side = 1.0 - smoothstep(pillarX - 0.075, pillarX - 0.05, g.x);
    col *= 1.0 - side * 0.55;                                         // tinted side glass
    col = mix(col, float3(0.016, 0.016, 0.018) + spill * 0.05, pillar * 0.93);

    // the top of the dashboard, low and dark
    float xn = uv.x * 2.0 - 1.0;
    float dashTop = 0.905 - 0.015 * (1.0 - xn * xn);
    float dash = smoothstep(dashTop - 0.012, dashTop + 0.025, g.y);
    col = mix(col, float3(0.012, 0.012, 0.014) + spill * 0.02 * (1.0 - smoothstep(0.0, 0.08, g.y - dashTop)), dash * 0.94);

    float2 wc = float2(0.25 * aspect, 1.16), wr = float2(0.30 * aspect, 0.39);
    float2 e = (g - wc) / wr;
    float el = length(e);
    const float th = 0.115 / 0.39, b = 0.045;
    float ring = (1.0 - smoothstep(1.0 - b, 1.0 + b, el)) * smoothstep(1.0 - th - b, 1.0 - th + b, el);
    float shine = smoothstep(0.90, 0.97, el) * (1.0 - smoothstep(0.97, 1.02, el)) * saturate(-e.y);
    col = mix(col, float3(0.015, 0.014, 0.015), ring * 0.95)
        + shine * ring * min(spill * 6.0, 1.0) * 0.08 * float3(0.9, 0.85, 0.8);
    float2 ig = (g - float2(wc.x, 0.95)) / float2(0.16, 0.045);
    col += exp(-dot(ig, ig)) * 0.035 * float3(0.6, 0.85, 1.0);     // instruments glowing behind the wheel

    float housing = 1.0 - smoothstep(-0.012, 0.012, mirrorHousing(g, aspect));
    col = mix(col, float3(0.012, 0.012, 0.013), housing * 0.96);
    float glassM = 1.0 - smoothstep(-0.005, 0.003, mirrorGlass(g, aspect));
    float2 px = 1.0 / float2(float(scene.get_width()), float(scene.get_height()));
    float3 refl = float3(0.0);
    if (glassM > 0.0) {
        float4 w = rearWindowWater(g, t);
        float2 ruv = uv + w.xy / float2(aspect, 1.0);
        float rad = 0.8 + 2.2 * w.z;                         // water blurs the view behind it
        for (int i = 0; i < 6; i++) {
            float a = float(i) * 1.0472 + 0.4;
            refl += scene.sample(s, ruv + px * rad * float2(cos(a), sin(a))).rgb;
        }
        refl = refl / 6.0 * (1.0 - 0.55 * w.w);
        // a light film of condensation on the rear window: a faint milky lift
        refl = refl * 0.92 + dot(refl, float3(0.333)) * 0.08 + 0.004;
    }
    return mix(col, refl * 0.6, glassM);
}

// The pane's own static noise, baked once per drawable size instead of every pixel of every
// frame: r = smudges on the glass (5-octave fbm), gb = the wet film's ripple. Pane uv space.
fragment float4 paneFragment(FSOut in [[stage_in]], constant Uniforms& U [[buffer(0)]]) {
    float2 g = float2(in.uv.x * U.a.x, in.uv.y);
    return float4(fbm(g * 4.0 + 11.0, 5), vnoise(g * 55.0), vnoise(g * 55.0 + 5.2), 1.0);
}

fragment float4 compositeFragment(FSOut in [[stage_in]],
                                  constant Uniforms& U [[buffer(0)]],
                                  texture2d<float> scene [[texture(0)]],
                                  texture2d<float> blurT [[texture(1)]],
                                  texture2d<float> water [[texture(2)]],
                                  texture2d<float> fogT  [[texture(3)]],
                                  texture2d<float> paneT [[texture(4)]],
                                  texture2d<float> clock0 [[texture(5)]],
                                  texture2d<float> clock1 [[texture(6)]],
                                  texture2d<float> clock2 [[texture(7)]],
                                  sampler s [[sampler(0)]]) {
    float2 uv = in.uv;                                   // screen: the scene behind the glass
    float2 uvG = (uv - 0.5) / U.k.z + 0.5 + U.k.xy;      // parallax: the pane, nearest layer
    float aspect = U.a.x;
    float t = U.a.y;
    float2 g = float2(uvG.x * aspect, uvG.y);
    float2 toUV = float2(1.0 / aspect, 1.0);
    float2 wt = 1.0 / U.b.zw;

    // ── water surface from the metaball field
    float2 w0 = water.sample(s, uvG).rg;
    float hL = water.sample(s, uvG - float2(wt.x, 0.0)).r;
    float hR = water.sample(s, uvG + float2(wt.x, 0.0)).r;
    float hU = water.sample(s, uvG - float2(0.0, wt.y)).r;
    float hD = water.sample(s, uvG + float2(0.0, wt.y)).r;
    float2 grad = float2((hR - hL) / (2.0 * wt.x * aspect), (hD - hU) / (2.0 * wt.y));
    float h = w0.r;
    float rLocal = w0.g / max(w0.r, 1e-4);
    float aa = max(fwidth(h), 1e-3) * 0.8;
    float dropMask = smoothstep(1.0 - aa, 1.0 + aa, h);
    float3 n = normalize(float3(-grad * rLocal * 0.5, 1.0));

    // ── glass: clear / wet film / condensation
    float2 fw = fogT.sample(s, uvG).rg;
    float wet = fw.g;
    float4 pane = paneT.sample(s, uvG);                  // static noise of the pane (see paneFragment)
    float smudge = pane.r;
    float fog = saturate(fw.r * U.d.z * (0.78 + 0.35 * smudge));

    float2 film = (pane.gb - 0.5) * 0.005 * wet * toUV;
    float3 clearCol = scene.sample(s, uv + film).rgb * (1.0 - 0.15 * wet);

    float3 blurCol = blurT.sample(s, uv).rgb;
    float lum = dot(blurCol, float3(0.2126, 0.7152, 0.0722));
    // rain falling outside, between the window and the lights (every scene)
    // Streaks are lit by what is behind them; bright neon is compressed so the
    // light rain stays light in front of Tokyo's signs too.
    float3 rainLight = blurCol / (1.0 + lum * 1.5);
    // (the trees have rain of their own, falling through the lamplight: TreeField)
    if (!isPark(U.m.x)) {
        clearCol += rainCurtain(float2(uv.x * aspect, uv.y), t, U.h.z) * rainLight * mix(1.1, 2.6, U.h.z);
    }
    float3 fogCol = blurCol * 0.8 + lum * 0.12 + float3(0.008, 0.010, 0.013); // milky scatter
    float3 glass = mix(clearCol, fogCol, fog);

    Bead b1 = microDrop(g,  90.0,  0.0, aspect, 0.0, fogT, s);
    Bead b2 = microDrop(g, 160.0, 13.7, aspect, 0.0, fogT, s);
    Bead b3 = microDrop(g, 210.0, 41.3, aspect, 1.0, fogT, s);
    glass = shadeBead(glass, b1, uv, toUV, 0.9, scene, s);
    glass = shadeBead(glass, b2, uv, toUV, 0.7, scene, s);
    glass = shadeBead(glass, b3, uv, toUV, 0.8, scene, s);

    // ── drops: each is a tiny inverted lens showing the sharp street
    float2 refr = uv - n.xy * toUV * (U.c.w + rLocal * 2.0);
    float3 dropCol = scene.sample(s, refr).rgb * 1.08;
    float edge = 1.0 - n.z;
    dropCol *= 1.0 - smoothstep(0.18, 0.7, edge) * 0.88;            // dark rim (total internal reflection)
    float3 L = normalize(float3(-0.35, -0.75, 0.55));
    float spec = pow(saturate(dot(n, L)), 140.0);
    dropCol += spec * (0.03 + lum * 0.8);
    float lower = saturate(n.y * 1.5) * smoothstep(0.12, 0.45, edge) * (1.0 - smoothstep(0.5, 0.8, edge));
    dropCol += lower * blurCol * 0.7;                                // back-light gathered at the lower edge

    float3 col = mix(glass, dropCol, dropMask);
    if (isTraffic(U.m.x)) col = trafficInterior(col, uv, aspect, t, scene, blurT, s);
    col += paneReflection(uv, aspect, fog, col, U, clock0, clock1, clock2, s);

    // ── camera
    col = aces(col * 1.1);
    float2 vc = (uv - 0.5) * float2(aspect, 1.0) / max(aspect, 1.0);
    col *= 1.0 - smoothstep(0.25, 0.85, length(vc)) * 0.45;
    float grain = hash12(in.position.xy + fract(t * 7.13) * 1000.0) - 0.5;
    col = max(col + grain * 0.004, 0.0);
    return float4(col, 1.0);
}
