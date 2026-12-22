import AppKit
import SwiftUI

/// The training ground window. Like the debug window, it keeps the camera on while open.
@MainActor
final class TrainingWindowController: NSObject, NSWindowDelegate {
    private let pipeline: TrackingPipeline
    private var window: NSWindow?

    init(pipeline: TrackingPipeline) {
        self.pipeline = pipeline
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        pipeline.start(for: .training)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        let root = TrainingView(training: pipeline.training, debug: pipeline.model, session: pipeline.camera.session)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Trace — Training Ground"
        // Sized by the window, not by SwiftUI, which would make it taller than the screen.
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        window.contentView = host
        window.contentMinSize = NSSize(width: 760, height: 560)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("TraceTrainingWindow")
        if !window.setFrameUsingName("TraceTrainingWindow") { window.center() }
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        pipeline.training.cancel()
        pipeline.stop(for: .training)
    }
}
