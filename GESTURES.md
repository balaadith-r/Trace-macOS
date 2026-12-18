# Trace — Interactions & Gesture Draft

> Draft for the owner to review and redesign. The suggested gestures are starting points, not decisions.
> Context: forearm on the armrest, hand near the chin, built-in camera, Apple Vision (2D hand points, no depth).

## Design Principles

1. **Distinct from the front in 2D.** Apple Vision sees the hand flat, so gestures should differ in which fingers are up or touching, not in depth.
2. **Never use a resting pose as a trigger.** Chin on fist, a relaxed curled hand, fingers touching the face, and scratching should all mean "do nothing".
3. **Small movements only.** Wrist and finger motion; the forearm stays on the armrest.
4. **Hold to change state.** Switching modes needs a short hold (~0.3–0.5 s). One-shot actions can be instant.
5. **Mirrored.** The same shape works on either hand. Directions follow the screen.
6. **A steady point for moving the cursor.** Track the palm or knuckles, not a fingertip, so pinching to click doesn't nudge the cursor.
7. **Gaze is required for intent.** Gestures only count while the user is looking at a screen.

## Mode Control

| Interaction | Suggested gesture | Notes |
|-------------|-------------------|-------|
| **Engage cursor mode** | **Point**: index finger up, others curled, held ~0.4 s | Cursor jumps to the gaze point, then the hand takes over. Pointing is rare as a resting pose. |
| **Disengage cursor mode** | Relax or drop the hand, or **open palm** held ~0.4 s, or automatically after ~3 s of no movement | Several exits make it hard to get stuck in cursor mode. |
| Pause Trace entirely | Menu bar or hotkey (no gesture in v1) | A gesture for this risks firing by accident. |

## Cursor Mode (only while engaged)

| Interaction | Priority | Precision | Suggested gesture | Notes |
|-------------|----------|-----------|-------------------|-------|
| **Move cursor** | Must | High | Move the hand while pointing. Small, trackpad-like movement with acceleration | Gaze handles the long jump; the hand only fine-tunes. |
| **Left click** | Must | High | Quick **thumb–index pinch** and release (< ~300 ms) | The cursor freezes the moment the pinch starts. |
| **Right click** | Must | High | Quick **thumb–middle pinch** | Clearly different from thumb–index in 2D, once calibrated. |
| **Scroll (vertical)** | Must | Low | **Two fingers up** (index + middle), then tilt or move up/down. Joystick style: the further from the start point, the faster it scrolls | Joystick style suits the small range near the chin. |
| **Drag** | Must | High | **Pinch and hold** (> ~400 ms), move, release to drop | Same pinch as click, held longer. |
| Double click | Should | High | Two quick pinches | Timing rule only, no new shape. |
| Scroll (horizontal) | Should | Low | Two fingers up, move sideways | Same gesture as vertical scroll, other axis. |
| Precision / slow cursor | Could | Very high | Automatic: slow hand movement gets less acceleration | Probably needs no gesture; acceleration handles it. |
| Zoom | Could | Low | Leave for later, or **pinch + rotate**, sent as ⌘ + scroll | Low priority for leaning back. |

## Quick Gestures (always on, no engage needed, gaze required)

All use an **open palm (all five fingers)**, so they can't be confused with pointing, two fingers or pinches.

| Interaction | Priority | Suggested gesture | Notes |
|-------------|----------|-------------------|-------|
| **Switch desktop / full-screen app** | Should | Open palm, quick **swipe left/right** | Speed threshold: a slow drift doesn't count. |
| **Mission Control** | Should | Open palm, quick **swipe up** | |
| App Exposé / Show Desktop | Could | Open palm, quick **swipe down** | |
| Browser back / forward | Should | **Two-finger swipe** left/right, outside cursor mode | Two-finger *movement* means scroll only inside cursor mode, so they don't collide. Needs care. |
| Play / pause media | Could | Open palm held still facing the camera, ~0.6 s ("stop" sign) | Must not trigger at the start of a swipe: still vs. moving. |
| Volume up / down | Could | Pinch + rotate like a dial, or thumb up/down held | v2 candidate. |

## Accidental Input Rules (always applied)

- Ignore everything unless the user is **looking at a screen**.
- Ignore the hand when it **touches or overlaps the face** (chin rest, scratching).
- Ignore while **keyboard or trackpad input** happened in the last few seconds.
- Ignore **low-confidence** detections and hands cut off at the **edge of the frame**.
- State changes need a **hold time**; swipes need a **minimum speed** and **distance**.
- **Cooldown** after a quick gesture (~0.5 s) so the return movement doesn't fire the opposite swipe.

## Suggested v1 Scope

**Must:** engage/disengage, move, left click, right click, scroll, drag.
**Should:** double click, horizontal scroll, desktop swipes, Mission Control, back/forward.
**Later:** media, volume, zoom, App Exposé.

## Questions for the Owner

- Do these gesture shapes feel natural in the leaning-back pose? Try each one with your forearm on the armrest.
- Which matters more for open-palm swipe left/right: **desktops** or **browser back/forward**?
- Are media controls (play/pause, volume) more important than they look here? That depends on how often you're watching videos when leaning back.
