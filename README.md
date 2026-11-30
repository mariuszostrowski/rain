# Rain

*A rainy night, seen through a fogged-up window.*

Rain is a native macOS screen saver. Drops run down a misted window pane while the night behind it, a street, a river or a neon-soaked corner of Tokyo, is a blur of headlights, lamps and neon. It runs in real time in Metal. Nothing is pre-rendered and no video is looped, so it never shows the same thing twice.

https://github.com/user-attachments/assets/1ae42c4f-cede-4613-9cfa-1e23ab27f5ca

https://github.com/user-attachments/assets/eb79b99e-a0ff-4397-a4ec-4d112a5f673c

## Four scenes to choose from

Pick a scene in **Options…**. The glass, the drops and the condensation are the same in all of them. Only the world behind the pane changes.

**Street.** A city street at night. Cars come and go, and their headlights and taillights are mirrored in the wet asphalt. A traffic light cycles and cars brake for the red. Apartment windows turn on and off through the night, and a neon sign stutters now and then. Each run builds a new street with its own layout, horizon, lighting mood (warm sodium, cool LED, neon district or a mix) and amount of traffic. You can also put your own photos behind the glass (see below).

**River.** The view from a high window across a river.
- The far shore has embankment lamps, a bridge with an arc of lights and a skyline of lit windows.
- Lit boats glide slowly across the frame, with red and green navigation lights.
- Every light is mirrored in the water as a broken, shimmering streak.
- Rain hits the river: rings spread and fade on the surface, with tiny splashes that light up wherever they catch a reflection.
- In front of the lights you can see the rain itself falling, as fine streaks between the window and the water.

**Tokyo.** A narrow street packed with neon, seen from a first-floor window. The camera is turned towards one side of the street, left or right at random.
- The signs come in every shape: framed boards, rings, arrows, waves, lettered banners, LED screens, vertical blade signs with columns of glyphs, lit shop fronts and a neon gate over the street with chasing bulbs.
- Each sign has its own temperament. It may be steady, blinking, slowly pulsing, flickering in bursts or dead.
- The wet road mirrors it all, while taxis and cars pass through and the traffic lights change.

**Trees.** Away from the city: a stand of trees on a dark, wet evening, swaying as gusts roll through.
- Every tree is grown as a branching skeleton, and each limb is a spring that the gusts push against. Trunks lean a little, boughs rock, twigs whip about and settle again in the lulls.
- The trees by the window carry single leaves, oval on some and five-pointed like maple or sweetgum on others, that stream downwind in a gust and flash their paler undersides.
- Lamps along a walk further back light the leaves around them, the mist and the rain falling through their glow. A few windows of distant houses show beyond the trees.
- Choose the **season**. In summer the trees are green and full. In autumn they turn gold, orange and red, some have already thinned out, leaves drift down, and what has fallen lies pooled around each trunk.
- Four sliders set the **daylight** left in the sky, the brightness of the **lamps**, the **light from your own window** falling on what is close, and **how many trees** there are.
- A neon sign would be out of place here, so the clock is one standing on a table in the room, seen as a soft, steady reflection low in the pane: amber in autumn, light green in summer.

## What you'll see

**Water that behaves like water.** Rain lands on the glass as tiny beads that grow and merge. Once a drop gets heavy enough it breaks loose and slides down in fits and starts, catching on the glass, drifting sideways and swallowing every drop in its path. Each drop is a tiny lens that shows an upside-down view of the night behind it.

**Trails that heal.** A sliding drop wipes a clear path through the condensation and sheds a line of droplets behind it. The droplets slowly dry out and the path fogs over again at its own pace, until you can't tell a drop ever passed.

**Condensation with character.** The mist is never even. It forms in patches, gets thicker near the bottom of the pane and is dotted with microscopic beads. Light from outside glows softly through it.

**Real lens bokeh.** Everything behind the glass is out of focus, the way it would be through a real lens focused on the window. The discs are polygonal, with brighter rims and faint onion rings, have slight colour fringing and turn into cat's-eyes towards the edges of the frame.

**A camera held by a calm hand.** The view drifts slowly and never repeats. The world outside, its lights and the glass are three depth planes, and each moves at its own speed. The far background barely moves, the bokeh and neon move a little more and the pane with its drops moves the most. The parallax gives the scene real depth.

**An optional neon clock.** A cyan neon sign hangs just behind the glass in the top-right corner of the city scenes. It shows the time in your system's format, 12- or 24-hour, with your language's digits. Because it sits behind the pane, it fogs over, refracts upside-down in passing drops and drifts with the parallax like the rest of the scene. Every so often it stutters through a burst of quick dropouts, like a real tube with a tired transformer. On a 12-hour clock, AM and PM are stacked beside the digits. The current one is lit and the other is a switched-off tube that is barely visible. The clock is off by default. (Among the trees it takes another form, described above.)

**A different night every time.** Each run builds its scene anew: a different street, a different arrangement of boats and lights on the river, a different side of a Tokyo street, a different stand of trees under a different sky.

**Made for several displays.** Every display gets its own live screen saver. All displays started together share one randomly built scene, so a multi-monitor setup shows the same street, river, Tokyo night or trees everywhere. The rain on each pane is its own, because identical drops side by side would look fake.

## Requirements

- macOS 26 or later
- A Mac with Metal (any Apple Silicon Mac is perfect)

## Building & installing

1. Open `rain.xcodeproj` in Xcode and build (⌘B).
2. **Product → Show Build Folder in Finder**, then double-click `Rain.saver`.
3. Choose **Rain** in **System Settings → Screen Saver**.
4. Optionally, click **Options…** to pick a **Scene** (Street, River, Tokyo or Trees) and turn on **Show clock**. With Trees chosen, the season and its sliders appear in the same sheet. The options are translated into every language macOS supports.

When reinstalling a new build, first remove the old one (right-click it in System Settings → Delete), quit System Settings, and quit the `legacyScreenSaver` process if it's still running. macOS aggressively caches screen savers.

To try changes without reinstalling, run `tools/preview.sh`. It builds the saver and runs it in an ordinary window, with keys to switch scenes and to step through the Trees settings.

## Your own street

By default, the Street scene is generated procedurally. To use your own photo, drop one or more images named `background*.jpg`, `.heic` or `.png` into the `rain/` folder (for example `background-tokyo.jpg`, `background-2.heic`) and rebuild. Rain picks one at random each time it starts, the same one on every display, and procedural bokeh lights are layered on top. Dark, slightly blurred night shots work best. River, Tokyo and Trees are always procedural.

## How it works

Every frame goes through these GPU passes:

| Pass | What it does |
| --- | --- |
| Shapes | River and Tokyo only: neon tubes, glowing panels and water streaks are drawn into their own layer, then blurred at three radii (sharp, soft and a wide haze) |
| Scene | The world behind the glass (street, river, Tokyo or trees, photo or procedural), the blurred shape layers, a few hundred instanced bokeh discs and the neon clock, in HDR. Rain rings on the river are worked out on the water plane, so perspective flattens them on its own. The trees are tens of thousands of soft-edged sprites for limbs and leaves over a procedural backdrop, and that scene is then put slightly out of focus as a whole |
| Blur | A heavy Gaussian blur of the scene, which is what you see through the fog |
| Water | Every drop is drawn into one combined height map, so touching drops merge smoothly |
| Condensation | A persistent fog and wetness map: water wipes it away, then it slowly re-forms |
| Composite | Refraction through each drop, fogged glass, micro-beads, falling rain in front of the river lights, the clock's reflection among the trees, filmic tone mapping, vignette and grain |

Each layer is sampled with its own parallax offset, so a single camera drift moves the background, the lights and the glass by different amounts.

The neon clock is rasterised with Core Text only when the displayed time changes. It is then blurred once into four glow layers, from the white-hot tube core to a wide haze, and the scene shader just adds them up.

Drop physics (sticking, sliding, merging, shedding, evaporation), traffic, boats, sign behaviour, the trees' sway and the neon flicker run on the CPU. Each scene is a small "world" that hands the renderer its lights and shapes every frame.

| File | Contents |
| --- | --- |
| `RainView.swift` | Screen saver entry point, lifecycle, multi-display handling |
| `RainRenderer.swift` | Metal pipeline |
| `DropSimulation.swift` | Water on glass |
| `SceneWorld.swift` | What every scene provides; shared light and shape emitter |
| `BokehField.swift` | Street |
| `RiverWorld.swift` | River |
| `TokyoWorld.swift` | Tokyo |
| `TreeField.swift` | Trees: wind, motion and drawing |
| `TreeGrowth.swift` | Trees: how the scene is laid out and its trees are grown |
| `Settings.swift` | The Trees scene's season, lighting and density |
| `NeonClock.swift` | The neon clock sign and its flicker |
| `RainOptions.swift` | Settings, the Options sheet and its translations |
| `Shaders.metal` | Everything you actually see |

## Known issues

- **Generic thumbnail.** Since macOS 26, System Settings no longer shows custom thumbnails for third-party screen savers (FB21094920). Rain ships `thumbnail.png` and `thumbnail@2x.png` anyway, in case Apple fixes it.
- **Taking a screenshot.** Any key press dismisses the screen saver. Run `sleep 10; screencapture ~/Desktop/rain.png` in Terminal and start the preview. Terminal needs the Screen Recording permission for this.
