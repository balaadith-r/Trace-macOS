import AppKit

// Menu bar app: no Dock icon, no main window (LSUIElement in Info.plist).
// Top-level code runs on the main thread; app.run() never returns, so the
// delegate stays alive for the app's lifetime.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
