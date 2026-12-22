# Trace — Project Context

> Running record of the project's vision, decisions, and constraints.
> Update this as ideas firm up. Task tracking will live in `todo.txt` once development starts.

## Vision

A lightweight background app that turns webcam hand gestures, helped by eye tracking, into mouse actions.
It is a **secondary mouse for when you're leaning back in your chair** and don't want to sit up and reach for the trackpad.

**Tagline (saved for later):** "for those lazy few seconds where you want to just trace it"

## Status

- **Roadmap v2 (approved 2026-12-19):** reach "v0.1 usable" first (training ground → M2 tuning → input filter → scroll swipe → CPU wins → no debug window needed), then gaze and the rest. See the top of todo.txt.
- **Phase:** Development. **M0 + M1 done (2026-12-19):** the app builds without Xcode, and the debug window shows live hand tracking. **M2 (cursor basics) built, in tuning (2026-12-19):** squeeze, locked-finger cursor, tap clicks work; training ground v1 built (2026-12-21); open issues and the next-session plan are under M2 in [todo.txt](todo.txt).
- **Created:** 2026-12-17

## Dev Environment

- Owner's Mac: macOS 26.7, Swift 6.3, **Command Line Tools only (no Xcode)**. The SDK includes Vision, AVFoundation, SwiftUI, AppKit and Core ML.
- Build with **Swift Package Manager**, and wrap the build into `Trace.app` with a script (Info.plist, signing).
- Xcode is optional: install it only if Instruments or the Core ML performance report is needed.
- **Tests run without Xcode** using **Swift Testing** (`import Testing`). XCTest is *not* available with Command Line Tools. Testing.framework is in the CLT but not found by default; `swift test` needs:
  `-Xswiftc -F -Xswiftc $F -Xlinker -F -Xlinker $F -Xlinker -rpath -Xlinker $F -Xlinker -rpath -Xlinker $L`
  with `F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks` and `L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib`. Wrap this in `test.sh`. (Verified 2026-12-19.)

## Testing Strategy

1. **Automated tests** (`./test.sh`): the pure logic, with no camera needed. Gesture recognition, smoothing filter, cursor rollback, state machine, accidental input rules.
2. **Replay tests:** the debug window can record **landmark traces** (hand/face point coordinates over time, never images) to a file. Recorded gestures become test fixtures, so thresholds can be retuned without performing the gesture again. Hand-only traces may be committed; face traces stay local (`recordings/`). Training takes now include head direction (`face`, `attention`): **strip those fields before turning a take into a fixture.**
3. **Feel tests:** the owner, in the chair, with the debug window open. This can't be automated. The debug window writes a **text log** (recognized and rejected gestures, timings, CPU) that Claude can read afterwards.
4. **Performance:** live CPU/memory in the debug window, plus Activity Monitor.
5. No automated UI tests (those need Xcode). The menu bar UI is small enough to check by hand.

## Working Agreement

- The owner does not write code. Claude does all design, implementation and maintenance.
- So choose the stack on technical merit, not on what the owner already knows.
- **Git:** public repo https://github.com/balaadith-r/Trace-macOS (remote `origin`, branch `main`).
  **The owner commits and pushes; Claude does neither.** When a milestone is ready, Claude provides a commit message for the owner to use, **ending with the `Co-Authored-By: Claude …` line** (owner's choice: keep the co-author credit).

## Keep Out of Git (the repo is public)

> **HARD RULE (owner, 2026-12-19): nothing involving images ever goes to git.** No camera frames, screenshots, photos, videos or debug captures, under any name. `.gitignore` blocks every image and video extension. The **only** exception is app icon sources we create ourselves, in `Assets/`. The app itself never writes camera frames to disk at all. Landmark traces (numbers only) are allowed; face traces stay local.

**Planning docs are public:** CLAUDE.md, GESTURES.md and todo.txt are committed. Keep them free of personal info: no email, real name, location or anything private about the owner beyond the project.

Rule: whenever a new kind of file appears that shouldn't be public, add it to `.gitignore` **and** to this list in the same change. Before any commit, check `git status` for anything that looks private.

| What | Why | .gitignore pattern |
|------|-----|--------------------|
| Build output, app bundles, release zips/DMGs | Generated; releases go on GitHub Releases, not in the repo | `.build/`, `build/`, `*.app`, `*.zip`, `*.dmg` |
| SwiftPM/Xcode user state | Machine-specific | `.swiftpm/`, `xcuserdata/`, `DerivedData/`, `*.xcodeproj/` |
| Signing certificates and keychains | **Secret**: anyone holding them could sign apps as "Trace" | `*.p12`, `*.cer`, `*.certSigningRequest`, `*.keychain-db` |
| macOS junk | Noise | `.DS_Store` |
| Claude Code local settings | Personal | `.claude/settings.local.json` |
| **All images and video** (camera frames, screenshots, photos, recordings) | **Hard rule / privacy promise**: could show the owner's face, hands or room | every image/video extension, `recordings/`, `frames/`, `captures/`, `screenshots/`, `snapshots/`. Exception: `Assets/` icon sources |
| Learned personal limits (`personal-profile.json`) | Personal measurements of how someone moves. Lives in `~/Library/Application Support/Trace/` | `personal-profile*.json` |
| Calibration data (future) | Personal body and gaze measurements | add when calibration storage exists (normally in `~/Library`, not the repo) |

## Primary Use Case

- The user sits at the desk, leaning back, **forearm resting on the chair armrest, hand near the chin**.
- The hand stays at rest most of the time and moves only to make a gesture.
- Distance from screen: close, up to about one arm's length (~50–75 cm). Not across the room.
- It complements the trackpad and mouse. It does not replace them.
- Runs in the background (menu bar app).

## Target User & Hardware

- Audience: the owner plus friends. Public download, **unsigned** (the Gatekeeper warning is acceptable; Boring Notch is distributed the same way).
- Owner's machine: **MacBook Air M5**, built-in webcam.

## Core Concept

- Input: live webcam feed
- Processing: hand landmarks plus face/eye landmarks, then gesture classification and gaze estimation
- Output: OS-level mouse events (move, click, scroll, drag)

## Ideas Backlog

- **Gaze for rough position, hand for fine control** (the "MAGIC pointing" pattern). Gaze moves the cursor to the right area; small hand movements refine it and click.
- **One-time calibration in several body postures** (upright, leaning back, slouched) to cover most sitting positions. Calibration can also measure distance and check that the hand is in frame.
- **Rules and cases to filter accidental input** (e.g. ignore the resting pose, face scratching, typing).
- Lightweight = **low CPU, GPU and battery use while running** on the user's machine.
- Zero cost to build and maintain.

## Training Ground (owner's idea, 2026-12-19; v1 built 2026-12-21)

A guided recorder for **labeled** gesture data, so thresholds come from measurements instead of guesses.
- **Pick a gesture** (left tap, right tap, double tap, squeeze, drag, each swipe…) **or "nothing"**: resting, chin on fist, scratching the face, moving the cursor, typing, talking with hands. The "nothing" samples catch false clicks, which hurt more than misses.
- **Prompted reps:** a countdown, then a cue (sound + on-screen flash) for each rep, e.g. 10 reps with ~1.5 s between them. The cue times label each rep, so no clicking is needed. Repeat per posture (upright / leaning back) and per hand.
- **Saved** as labeled JSON Lines (numbers only, never images) in `~/Library/Application Support/Trace/recordings/training/<gesture>/`.
- **Analysis (Claude):** search the thresholds that catch the most real gestures with zero false positives on "nothing". Report hit rate and false-alarm rate per gesture, then lock the result in as replay tests.
- **Learning (built 2026-12-21, `Learner.swift`):** a plain search over ~10 limits, no neural network: few takes needed, seconds to run, easy to inspect. Personal small taps run in a second detector beside the normal one, so learning adds clicks without breaking the ones that worked. Raise `LearnedProfile.currentVersion` whenever a detector changes; profiles are then learned again.
- **Later:** the same flow becomes the in-app calibration (M6), tuning thresholds per user automatically. Possibly a small on-device classifier if rules plateau (Create ML ships with macOS).

## Gesture → Action Map

The **owner's gesture set** (2026-12-19) lives in [GESTURES.md](GESTURES.md), with detection notes, conflicts, accidental input rules and fallbacks. Summary:
- Squeeze (open → tight fist → open) toggles cursor mode
- Cursor mode: index tap = left click, index + middle tap = right click, pinch and hold = drag
- Free mode: one-finger swipe scrolls whatever you're looking at; palm then 4-finger swipe left/right switches desktop; 3/4-finger swipe up opens Mission Control
- Biggest technical risk: **tap clicks are mostly depth motion**, which Apple Vision (2D) doesn't see directly. Test first in M2.

## Decisions

| Date | Decision | Why |
|------|----------|-----|
| 2026-12-17 | Ship unsigned (no $99 Apple Developer account) | Zero cost; the audience is the owner and friends |
| 2026-12-19 | Self-signed certificate "Trace Self-Signed" in the login keychain, **no backup** | If lost, make a new one; users re-grant permissions once, which the owner accepts |
| 2026-12-17 | Leaning direction: native **Swift + Apple Vision** (pending the Windows question) | Lowest runtime cost on Mac: built-in models running on the Neural Engine, tiny binary, no bundled ML runtime |
| 2026-12-17 | **Both hands supported**, mirrored | Hand-relative gestures work the same either way; swipe directions stay in screen space |
| 2026-12-17 | **Two input modes**: cursor mode is switched on and off with a gesture; quick gestures (swipes etc.) are always on, with no switch | A cursor needs a clutch to avoid drift; one-shot gestures should be instant |
| 2026-12-19 | **Gesture set designed by the owner** (see GESTURES.md). Dropped: zoom, browser back/forward, media, volume | Keep v1 small |
| 2026-12-19 | **Scrolling targets the gaze**, not the cursor: a one-finger swipe in free mode scrolls the element being looked at | Fits the "gaze = where" principle; no cursor mode needed to scroll |
| 2026-12-21 | **Locked-finger cursor** (owner's idea): only hand movement, including wrist pivot, moves the cursor. Finger-only movement is ignored unless very slow | A tap no longer looks like moving. In replays, cursor travel while tapping fell 79 % and 91 % of real movement was kept |
| 2026-12-21 | **Judge before acting** (owner: "i need intelligent rulesets"). Trace assumes tracker jitter isn't the user moving, and acts only on gestures meant for it: head toward the screen, palm toward the camera, not typing | Raw tracking isn't intent. Prefer rules about what a person could plausibly do or mean over loosening or tightening thresholds |
| 2026-12-21 | **Trace learns from the training ground by itself** (owner: "that is the ground truth"). After every take it refits a few personal limits on all takes, tests them on repetitions it hasn't seen, and uses them only if they do better there. Stays cautious until resting/face/typing/talking takes exist | Everyone's gestures differ, and the owner's own squeezes and taps vary from day to day. If a real gesture is missed, first ask whether the *signal* is wrong, then adjust limits |
| 2026-12-21 | Head direction (Apple face detection) pulled forward from M3 as the first "looking at the screen" check | Cheap (~6 checks/s, only with a hand in view); real eye gaze still comes in M3 |
| 2026-12-17 | On-screen indicator: undecided, revisit later | — |
| 2026-12-17 | **macOS only.** Swift + Apple Vision confirmed | Windows testing would be slow and hardware varies; prove the concept on Mac first |
| 2026-12-17 | **Gesture set deferred.** Owner designs the signs after we list the mouse interactions to cover | Gestures should be designed deliberately, not guessed |
| 2026-12-17 | Controlling hand when both are visible: **a setting** (for now) | Simple; revisit if two-handed gestures come up |
| 2026-12-17 | **Gaze is for intent and target**: decides whether a hand movement is a command, and where it applies | Main defense against accidental input; precise gaze pointing is a bonus, not a requirement |
| 2026-12-17 | **Activation**: setting for automatic start (after keyboard/trackpad inactivity), plus a manual on/off (menu bar toggle and hotkey) | User control; automatic mode keeps the camera off most of the day |
| 2026-12-17 | **Gaze "where" scope**: monitor, window and screen region; button-level precision comes from gaze plus hand refinement | Webcam gaze can't hit small targets alone |
| 2026-12-17 | **Battery**: user-configurable; default is to pause in Low Power Mode | Saves battery by default |
| 2026-12-17 | **UI**: menu bar app plus a small settings window and a calibration flow. No Dock icon or main window | Minimal |
| 2026-12-17 | **External monitors supported**, handled through per-screen calibration | Owner uses an external monitor |
| 2026-12-17 | **Privacy promise**: camera frames are never saved or sent anywhere. Stated in the app and the README | Trust; the camera light will be visible |
| 2026-12-17 | **Calibration budget: 1–2 minutes** for the full multi-posture flow | Owner's preference |
| 2026-12-17 | **All Apple Vision for v1**; move individual parts to MediaPipe only if needed | Lowest effort and resource use; the swappable design keeps the option open |
| 2026-12-17 | **Apple Silicon only (M1 and newer), macOS 14 Sonoma or later** (to confirm against friends' Macs) | Every M-series chip has a Neural Engine; macOS 14 brings modern SwiftUI and Observation; Apple is phasing out Intel |
| 2026-12-17 | **Camera source**: a simple picker in Settings listing whatever cameras macOS reports (default: built-in). Changing camera asks for recalibration. No phone-specific work | Picking a camera is a few lines of code; the owner doesn't use clamshell mode, so nothing more is needed |
| 2026-12-17 | Trackers sit behind a **swappable interface** | Start with Apple Vision; replace any part with a Core ML-converted model (e.g. MediaPipe) if accuracy falls short |

## App Interface (minimal)

- **Menu bar icon**: its look shows the state (Off / Idle / Watching / Active).
- **Menu bar dropdown**: on/off toggle, current state, Calibrate…, Settings…, Quit.
- **Settings window**:
  - General: automatic start + inactivity delay, manual hotkey, launch at login
  - Hands: controlling hand (left/right/auto), sensitivity, acceleration
  - Power: behavior on battery / Low Power Mode (default: pause)
  - Gestures: added once the gesture set is designed
- **Calibration flow**: shown on first launch and on demand. It covers several postures (upright, leaning back, slouched), checks that the hand is in frame, and runs gaze calibration on each screen.
- **First-run onboarding**: Camera and Accessibility permission prompts, plus a note about the unsigned app.

## Performance Plan (lightweight while running)

**Tiered states.** Each state only does as much work as it needs:

| State | When | Camera | Work done |
|-------|------|--------|-----------|
| Off | Using keyboard/trackpad, screen locked, display asleep, lid closed | Off | None |
| Idle | No keyboard/trackpad input for N seconds | Low resolution, ~3–5 fps | Face detection only: is someone there and looking at the screen? |
| Watching | Looking at the screen and a hand is visible | ~15 fps | Hand pose and gaze, checking for gestures |
| Active | Cursor mode engaged | 30+ fps | Full hand tracking, smoothing, mouse events |

**Other levers:**
- Process small frames (~640×480 or less) and crop around the hand found in the previous frame.
- Vision runs on the Neural Engine, which takes load off the CPU and GPU.
- Native Swift with no web view, which keeps memory low.
- Possibly pause on battery or in Low Power Mode (setting).

**Vision vs. MediaPipe on the Neural Engine:** the model run itself is likely similar for both (a few ms per frame). Most of the cost is camera capture, frame conversion and how often we process frames, and the tiered states control that.
- MediaPipe's extra cost: Core ML conversion can push unsupported operations onto the CPU/GPU, the models add a few MB to the bundle and some memory, and we would have to rebuild the detect → crop → track pipeline ourselves.
- MediaPipe's gains: rough depth for hand points, and detailed iris points (Face Mesh, 478 points), which help gaze.
- **Prototype task:** benchmark both on the same recorded video (ms per frame, CPU %, Energy Impact, memory) and check that the converted model stays on the Neural Engine using Xcode's Core ML performance report.

**Targets (to be measured with Instruments in the prototype):** Off ≈ 0%, Idle under ~2% CPU, Active under ~10% CPU, memory under ~80 MB.

## Stack Direction

**Recommended: native macOS app in Swift**
- **Apple Vision framework**: built-in hand pose (21 points) and face landmarks (including pupils). It runs on the Neural Engine, so CPU and battery use stay low, and there are no model files to ship.
- **AVFoundation** for the camera, **CGEvent** to send mouse events, a **SwiftUI menu bar app** for the UI.
- **Core ML** for a custom gaze-estimation model if Vision's pupil points turn out too coarse.
- Downside: macOS only.

**Alternative if Windows/Linux support is needed: Rust core + ONNX Runtime + MediaPipe models**
- Works across platforms, but ships its own ML runtime (bigger download, more CPU) and the system integration code has to be written for each OS.

Rejected: Electron (too heavy); Tauri with a web UI (it was only suggested because of web skills); Python (hard to distribute).

## Known Risks

- **Accidental input ("Midas touch")**: the hand rests near the face all the time. We need a deliberate engage gesture plus rejection rules.
- **Small hand motion range**: a hand near the chin can only move a few cm. Use **relative, trackpad-like mapping with acceleration**, not absolute position mapping.
- **Webcam gaze is imprecise**: error is about 2–5° of visual angle, roughly 100–250 px at this distance. Head movement drifts the calibration, and reclined postures make it worse.
- **Hand near the chin can block the face or eyes**, which hurts eye tracking. It may also sit at the bottom edge of the camera frame when the user leans back.
- **Jitter vs. lag** in smoothing (e.g. a One Euro filter).
- **Pinch to click shifts the cursor**: freeze the cursor when a pinch starts.
- **The camera stays on** while running: the green camera light is always lit, and the camera itself draws power. Mitigate with a low-fps idle mode and pause rules.
- **Unsigned app and permissions**: an ad-hoc signed app loses Camera and Accessibility permissions after every update. Fix for free by signing with a **self-signed certificate**, which keeps the app's identity stable.
- **Gatekeeper on recent macOS**: right-click → Open no longer bypasses the warning; users go to System Settings → Privacy & Security → "Open Anyway". Alternatively, distribute through our own Homebrew tap.

## Open Questions

- What macOS versions and chips do friends have? Confirm the macOS 14 minimum.
- Performance gets tuned on an M5; we need an M1 tester as the low-end baseline.
- Gesture details still open: see the Open Questions at the end of GESTURES.md.

## Glossary

- **Landmarks:** keypoints on the hand (fingertips, knuckles, wrist) returned by a hand-tracking model.
- **Clutch / engage gesture:** a deliberate gesture that switches tracking from "ignoring" to "controlling the cursor".
- **MAGIC pointing:** HCI technique where gaze jumps the cursor close to the target and a manual device does the precise part.
