# Trace

*For those lazy few seconds where you want to just trace it.*

Trace is a lightweight macOS menu bar app that lets you control your Mac with hand gestures through the built-in webcam, helped by eye tracking. It's meant for when you're leaning back in your chair and don't want to reach for the trackpad.

> **Status:** early development (M1: live hand tracking in a debug window). Not usable as a mouse yet.

## Privacy

- Camera frames are processed live on your Mac and are **never saved or sent anywhere**.
- No network access, no accounts, no analytics.
- The camera runs only while Trace needs it. The green camera light tells you when it's on.

## Requirements

- Apple Silicon Mac (M1 or newer)
- macOS 14 Sonoma or later

## Building from source (no Xcode needed)

Apple's Command Line Tools are enough (`xcode-select --install`).

```bash
./scripts/create-signing-cert.sh   # once: free self-signed certificate so macOS remembers permissions
./build.sh                         # builds and signs build/Trace.app
./test.sh                          # runs the unit tests
open build/Trace.app
```

On first launch macOS asks for camera access.

## Installing a downloaded build

Trace isn't signed with a paid Apple Developer account, so macOS will warn that it's from an unidentified developer. Open it once, then go to **System Settings → Privacy & Security** and click **Open Anyway**.
