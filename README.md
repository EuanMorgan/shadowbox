# Shadowbox

An eyes-closed boxing game for iPhone and AirPods. The opponent is a voice in the dark: breath, canvas scuffs, a weight shift, then the whoosh of a glove. You slip, duck, guard, and counter by touch alone. The screen stays black so it does not light up a train.

A round is one minute. A bout is three rounds with a short corner. The gauntlet is three bouts — about ten minutes if you stay on your feet. It is meant to be learned, not mashed.

## How to read a punch

Every real shot has two sounds.

1. **Tell.** A shoe scuff and a weight shift (orthodox left jab is in the left ear; the Ghost's lead jab is in the right). A feint is an inhale and a shuffle with no follow-through.
2. **Whoosh.** The exhale and the glove moving toward your ear. That is the slip.

Slip **toward** a straight (jab or cross). Slip **away** from a hook, or duck it. Slipping into a hook, or ducking an uppercut, is how you get hit. Ducking twice in a row invites a heavier uppercut.

A feint never whooshes. If you slip or duck the inhale, you are off balance and a short hook comes from the other side. A centre-tap probe jab checks the feint and can stab out a slow cross or hook. It will not stop a jab or a swarming flurry.

A clean slip opens a short counter window, gives a little wind back, and your next tap cracks. A cold punch, thrown with no slip, is slower and lighter. Holding a high guard absorbs shots as a dull thud and spends guard. The Swarmer walks you down and will break a shell that just covers up.

## Controls

The bout screen is black. There is no timer on it.

| Touch | Action |
| --- | --- |
| Swipe left / right | Slip left / right |
| Swipe down | Duck |
| Press and hold | Guard. Release to drop it |
| Tap the left or right half | Punch that hand |
| Tap the centre | Probe jab |
| Two fingers | Leave the bout |

After the decision or a knockout, a dim dot means one tap returns to the fighter list.

AirPods head tracking is off until you turn it on. Look straight during the spoken introduction so that pose is neutral. Right ear toward the shoulder slips right. Chin down ducks. It is the wrong tool on a moving train.

Speech is only the introduction, the corner, and the result. Nothing talks over a live exchange. The ten-second warning is a wooden clapper, not a voice.

## Fighters

- **The Jabber** — orthodox technician. Left jab, right cross, sometimes a lead hook off the jab. Stays at range. This is the stereo and rhythm lesson.
- **The Swarmer** — pressure. Steps in and throws tight body and head shots in bunches. Shelling up drains the guard until it breaks.
- **The Ghost** — southpaw counter. Right lead jab, left cross, and real feints. Wait for the whoosh.
- **Gauntlet** — Jabber, then Swarmer, then Ghost. Health resets between bouts. A knockout against you ends the night.

## Architecture

`Packages/ShadowboxCore` is a pure Swift package. It does not import UIKit, SwiftUI, AVFoundation, CoreHaptics, or CoreMotion, so `swift test` runs on Linux and on a Mac. The combat clock is 60 Hz. `tick(dt:)` subdivides display time; tests step exact frames. A seeded RNG makes a bout reproducible.

The engine emits value types only: `SpatialAudioCue` (position, travel, intensity, cadence, pitch, kind) and `HapticCue` (pattern, intensity), plus announcements for the moments when speech is allowed.

`App/ShadowboxApp` is the iOS 17 SwiftUI shell, generated with XcodeGen and no third-party dependencies.

- `SpatialAudioEngine` builds an `AVAudioEngine` graph through an `AVAudioEnvironmentNode` with `.HRTFHQ` on every source. `PCMSynth` writes the PCM in Swift: a breathing loop whose rate follows hurt and fatigue, shoe scuffs, feint inhales, a swept-bandpass glove whoosh that moves from the glove to the ear, a dull blocked thud, a layered counter crack, an airy slip, a stagger, a heartbeat, a metal bell, and a two-tick wooden clapper.
- `HapticsEngine` plays custom `CHHapticEngine` patterns and does nothing on hardware without haptics (the simulator).
- `RingTouchView` is the black pad.
- `HeadMotionController` reads `CMHeadphoneMotionManager` only when the switch is on.

Game space is +X right, +Y up, +Z toward the opponent. The audio engine flips Z into AVFoundation's listener space (forward is -Z) and puts the ears at the origin.

## Run the tests

From the repo root, with Swift 5.9 or later:

```bash
cd Packages/ShadowboxCore
swift test
```

That is the deterministic combat suite: slip windows, early and late slips, slipping into a hook, duck versus jab and uppercut, duck spam, probe interrupts, orthodox versus southpaw stereo, feint punishment and feint checks, guard break under a Swarmer flurry, stamina, the counter window, knockouts, decisions, the ten-second clapper, fighter patterns, and same-seed replays.

## Run it on your iPhone

You need a Mac with Xcode 15 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). No asset download.

```bash
cd App/ShadowboxApp
xcodegen generate
open Shadowbox.xcodeproj
```

1. Select the Shadowbox target, Signing & Capabilities, and choose your Team.
2. Plug in an iPhone on iOS 17 or later. Trust the computer. Run.
3. Pair AirPods and set them as the output. The mix is binaural; speakers will not place the punches.
4. Pick a fighter. Close your eyes when you hear the bell.
5. Head tracking is optional. The first time you enable it, iOS asks for motion access. Allow it, then look straight while the introduction plays.

The generated `Shadowbox.xcodeproj` is gitignored. Regenerate it with XcodeGen rather than committing it.

## What this environment verified

`swift test` in `Packages/ShadowboxCore` was run on Linux. That covers the combat rules, the cue stream, and deterministic replays.

These need your iPhone and AirPods. They do not compile or ear-test on Linux:

- `AVAudioEngine` HRTF and the procedural buffers in the actual output route
- `CHHapticEngine` patterns on a phone with the Taptic Engine
- `CMHeadphoneMotionManager` roll and pitch, including whether a given pair of AirPods sends motion
