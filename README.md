# Rain

*A rainy night, seen through a fogged-up window.*

Rain is a native macOS screen saver. Drops run down a misted window pane while the street behind it is a blur of headlights, sodium lamps and neon. It runs in real time in Metal. Nothing is pre-rendered and no video is looped, so it never shows the same thing twice.

https://github.com/user-attachments/assets/1ae42c4f-cede-4613-9cfa-1e23ab27f5ca

https://github.com/user-attachments/assets/eb79b99e-a0ff-4397-a4ec-4d112a5f673c

## What you'll see

**Water that behaves like water.** Rain lands on the glass as tiny beads that grow and merge. Once a drop gets heavy enough it breaks loose and slides down in fits and starts, catching on the glass, drifting sideways and swallowing every drop in its path. Each drop is a tiny lens that shows an upside-down view of the street behind it.

**Trails that heal.** A sliding drop wipes a clear path through the condensation and sheds a line of droplets behind it. The droplets slowly dry out and the path fogs over again at its own pace, until you can't tell a drop ever passed.

**Condensation with character.** The mist is never even. It forms in patches, gets thicker near the bottom of the pane and is dotted with microscopic beads. Light from the street glows softly through it.

**A city that's alive.** The street behind the glass is fully out of focus, the way it would be through a real lens focused on the window:
- cars come and go, and their headlights and taillights are mirrored in the wet asphalt
- a traffic light cycles, and cars brake for the red
- apartment windows turn on and off through the night
- a neon sign stutters now and then

The bokeh is modelled on real optics. The discs are polygonal, with brighter rims and faint onion rings, have slight colour fringing and turn into cat's-eyes towards the edges of the frame.

**A camera held by a calm hand.** The view drifts slowly and never repeats. The street, its lights and the glass are three depth planes, and each moves at its own speed. The far street barely moves, the bokeh moves a little more and the pane with its drops moves the most. The parallax gives the scene real depth.

**An optional neon clock.** A cyan neon sign hangs just behind the glass in the top-right corner. It shows the time in your system's format, 12- or 24-hour, with your language's digits. Because it sits behind the pane, it fogs over, refracts upside-down in passing drops and drifts with the parallax like the rest of the street. Every so often it stutters through a burst of quick dropouts, like a real tube with a tired transformer. On a 12-hour clock, AM and PM are stacked beside the digits. The current one is lit and the other is a switched-off tube that is barely visible. The clock is off by default. Among trees a neon sign would be out of place, so there the clock is one that stands on a table in the room behind you, seen as its reflection low in the pane: amber in autumn and light green in summer, soft, steady and faint, mirrored in the table top and with the second image that double glazing gives.

**A different night every time.** Each run builds a new street with its own layout, horizon, lighting mood (warm sodium, cool LED, neon district or a mix) and amount of traffic.

## Trees in the breeze

A second scene swaps the night street for a rainy day outdoors: a stand of trees behind the same fogged-up glass, swaying as gusts roll through.

- every tree is grown as a branching skeleton, and each limb is a spring that the gusts push against: trunks lean a little, boughs rock, twigs whip about and settle again in the lulls
- the trees by the window carry single leaves, oval on some and five-pointed like maple or sweetgum on others, that stream downwind in a gust and flash their paler undersides
- in **summer** the crowns are full and green
- in **autumn** they turn gold, orange and red, some trees have already thinned out, leaves drift down, and what has fallen lies pooled around each trunk

Like the street, the trees are out of focus (the camera looks at the glass) and each run grows a new stand under a different sky.

To switch, open **System Settings → Screen Saver**, select Rain and click **Options…**. Pick the scene and, for the trees, the season; changes show at once. Four sliders shape the trees scene:

- **Daylight**: how much light is left in the sky
- **Lamps**: how bright the lamps among the trees are
- **Window light**: light from your own window falling on what is close (off by default)
- **Trees**: how many trees there are

## Requirements

- macOS 26 or later
- A Mac with Metal (any Apple Silicon Mac is perfect)

## Building & installing

1. Open `rain.xcodeproj` in Xcode and build (⌘B).
2. **Product → Show Build Folder in Finder**, then double-click `Rain.saver`.
3. Choose **Rain** in **System Settings → Screen Saver**.
4. Optionally, click **Options…** and turn on **Show clock**. The options are translated into every language macOS supports.

When reinstalling a new build, first remove the old one (right-click it in System Settings → Delete), quit System Settings, and quit the `legacyScreenSaver` process if it's still running. macOS aggressively caches screen savers.

## Your own street

By default, the street is generated procedurally. (Photos apply to the street scene only.) To use your own photo, drop one or more images named `background*.jpg`, `.heic` or `.png` into the `rain/` folder (for example `background-tokyo.jpg`, `background-2.heic`) and rebuild. Rain picks one at random each time it starts, and procedural bokeh lights are layered on top. Dark, slightly blurred night shots work best.

## How it works

Every frame goes through five GPU passes:

| Pass | What it does |
| --- | --- |
| Scene | The street (photo or procedural), a few hundred instanced bokeh discs and the neon clock, in HDR. In the trees scene: a procedural backdrop plus tens of thousands of soft sprites for branches and leaves, put slightly out of focus as a whole |
| Blur | A heavy Gaussian blur of the scene, which is what you see through the fog |
| Water | Every drop is drawn into one combined height map, so touching drops merge smoothly |
| Condensation | A persistent fog and wetness map: water wipes it away, then it slowly re-forms |
| Composite | Refraction through each drop, fogged glass, micro-beads, filmic tone mapping, vignette and grain |

Each layer is sampled with its own parallax offset, so a single camera drift moves the street, the lights and the glass by different amounts.

The neon clock is rasterised with Core Text only when the displayed time changes. It is then blurred once into four glow layers, from the white-hot tube core to a wide haze, and the scene shader just adds them up.

Drop physics (sticking, sliding, merging, shedding, evaporation), the street's traffic, the trees' sway and the neon flicker run on the CPU.

| File | Contents |
| --- | --- |
| `RainView.swift` | Screen saver entry point and lifecycle |
| `RainRenderer.swift` | Metal pipeline |
| `DropSimulation.swift` | Water on glass |
| `BokehField.swift` | The street behind it |
| `TreeField.swift` | The trees behind it: wind, motion and drawing |
| `TreeGrowth.swift` | How that scene is laid out and its trees are grown |
| `NeonClock.swift` | The neon clock sign and its flicker |
| `RainOptions.swift` | Settings, the Options sheet and its translations |
| `Settings.swift` | Scene, season and the trees' lighting and density |
| `Shaders.metal` | Everything you actually see |

## Known issues

- **Generic thumbnail.** Since macOS 26, System Settings no longer shows custom thumbnails for third-party screen savers (FB21094920). Rain ships `thumbnail.png` and `thumbnail@2x.png` anyway, in case Apple fixes it.
- **Taking a screenshot.** Any key press dismisses the screen saver. Run `sleep 10; screencapture ~/Desktop/rain.png` in Terminal and start the preview. Terminal needs the Screen Recording permission for this.
