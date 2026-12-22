# Trace — Gesture Set

> **Owner's design (2026-12-19).** Detection notes and risks are Claude's.
> Context: forearm on the armrest, hand near the chin, built-in camera above the screen, Apple Vision (2D hand points, no depth).
> Both hands, mirrored. Directions follow the screen. Every gesture also needs the user to be **looking at a screen** (gaze = intent).

## Modes

- **Free mode** (default): one-finger swipes, desktop switching and Mission Control work. The cursor isn't controlled.
- **Cursor mode**: the hand controls the cursor and clicks. Toggled by the squeeze.

## The Gesture Set

| # | Action | Gesture (owner) | Mode | Detection | Risk |
|---|--------|-----------------|------|-----------|------|
| 1 | **Toggle cursor mode** (engage / disengage) | **Squeeze**: curl all fingers fully into the palm, like a tight fist, then release. Same gesture both ways, like a switch | Both | Count it only as a quick **open → tight fist → open** event (within ~1 s; a relaxed, half-open hand counts as open, and small squeezes count: Trace watches fingertips *and* middle finger joints, compared with a moment ago), with the **palm toward the camera** and the **head toward the screen**, with fingertips touching the palm. Holding a fist doesn't count | **Medium**: resting your chin on a fist is very common in the leaning-back pose. The open-close-open motion, gaze, and a "hand not touching face" check handle it |
| 2 | **Left click** (two quick taps = **double click**) | **Index finger tap** in mid-air, like tapping a touchscreen: a quick flick forward and back | Cursor | **Measured (2026-12-19):** the finger points at the camera, so it looks 15–25 % *shorter* for 2–4 frames. Detected as an 11 %+ drop vs the last 2 frames, recovering within 0.45 s, **and** the finger must out-move the hand (tuned on labeled takes, 2026-12-21) | **Medium** (was High): every tap in the owner's recording is caught, with no known false positives. Live retest pending |
| 3 | **Right click** | Same tap, with **index + middle together** | Cursor | Same as left click, but both fingers move together | **High**, same depth issue. A left click also drags the middle finger along a little (30–60 % as far), so for a right click it must move at least 70 % as much as the index finger |
| 4 | **Drag** | **Pinch (thumb + index) and hold**, move, release to drop | Cursor | Thumb tip meets index tip and stays for > ~300 ms; the cursor follows the hand; separating drops | Low |
| 5 | **Scroll the thing you're looking at** | **One-finger directional swipe** (index up, swipe up/down/left/right) | **Free only** | Index up and others curled, then a quick movement above a speed threshold. The scroll goes to the window or element **under your gaze**, not the cursor | Medium: needs a speed threshold so slow pointing doesn't count, plus a cooldown so the return movement doesn't scroll back |
| 6 | **Switch desktop** (left / right) | **Show palm, then 4-finger swipe** in that direction | Free | Two steps: open palm (5 fingers) held ~0.3 s to arm it → thumb folds → 4 fingers swipe left/right within ~1 s. Sends Ctrl + ← / → | Low: the arming step makes accidents unlikely |
| 7 | **Mission Control** | **4- or 3-finger swipe up** (no palm-arming step) | Free | 3 or 4 fingers up (both accepted), quick upward movement. Sends Ctrl + ↑ | Low–medium: a stricter speed threshold since there's no arming step |

## Dropped (for now)

Zoom, browser back/forward, play/pause, volume, App Exposé / Show Desktop.

## How the Cursor Moves (in cursor mode)

- When cursor mode turns on, the cursor **jumps to where you're looking**, and the hand takes over from there.
- Hand shape: **relaxed open hand**. The cursor follows the **index fingertip as carried by the hand** (owner's choice, 2026-12-21): moving the hand or pivoting the wrist moves the cursor. The finger moving on its own doesn't, unless it's very slow.
- It moves **trackpad-style** (small finger movement → cursor movement, with acceleration).
- So a tap mostly doesn't move the cursor. For what's left:
  - keep a short history (~150 ms) of cursor positions;
  - when a tap or pinch is recognized, **roll the cursor back** to where it was just before the finger started moving, then click there;
  - freeze the cursor until the tap or pinch ends.

## Swipe Behavior

- **One-finger swipe = one page per flick** (not continuous). Works well for short-form content (Shorts, Reels, TikTok): one flick, next video.
- Implementation to test in M7: a page-sized scroll event aimed at the element under the gaze. Fall back to Page Up/Down or arrow keys where an app needs that.

## Gesture Conflicts Checked

| Pair | Why they don't clash |
|------|----------------------|
| One-finger swipe vs. index tap | The swipe only works in free mode, the tap only in cursor mode |
| Squeeze vs. pinch/drag | The squeeze needs **all** fingertips in the palm; a pinch only joins thumb and index |
| Squeeze vs. resting fist | The squeeze is a quick open-close-open; a resting fist is a still pose, often touching the face |
| 4-finger swipe vs. 3/4-finger swipe up | Different directions; the desktop swipe also needs the palm-arming step |
| Cursor following the index tip vs. index tap | Cursor rollback + freeze when a tap is recognized |
| One-finger vs. 3/4-finger swipes | Finger count |

## Accidental Input Rules (always applied)

- Ignore everything unless the user is **looking at a screen**.
- Ignore the hand when it **touches or overlaps the face**.
- Ignore while there was **keyboard or trackpad input** in the last few seconds.
- Ignore **low-confidence** detections and hands cut off at the **edge of the frame**.
- Swipes need a **minimum speed and distance**; **~0.5 s cooldown** after a swipe.
- **Safety:** cursor mode turns itself off after ~5 s of no hand movement (in case a squeeze was missed).

## Fallbacks (if testing shows a gesture is unreliable)

- **Tap clicks (#2, #3):** first try tuning; if it's still unreliable, try MediaPipe's hand model, which has rough depth; last resort is a pinch-tap (thumb meets index/middle quickly).
- **Squeeze (#1):** require it twice in quick succession, or a longer squeeze.

## Open Questions

- None right now. All gesture details were answered on 2026-12-19.
