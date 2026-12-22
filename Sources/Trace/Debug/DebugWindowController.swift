import AppKit
import SwiftUI

/// The debug window. Opening it starts the camera; closing it stops the camera.
@MainActor
final class DebugWindowController: NSObject, NSWindowDelegate {
    private let pipeline: TrackingPipeline
    private var window: NSWindow?

    init(pipeline: TrackingPipeline) {
        self.pipeline = pipeline
    }

    func show() {
        let window = self.window ?? makeWindow()
        self.window = window
        pipeline.start(for: .debug)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func makeWindow() -> NSWindow {
        let root = DebugView(model: pipeline.model, session: pipeline.camera.session)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 540),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Trace — Debug"
        window.contentView = NSHostingView(rootView: root)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("TraceDebugWindow")
        if !window.setFrameUsingName("TraceDebugWindow") { window.center() }
        window.delegate = self
        return window
    }

    func windowWillClose(_ notification: Notification) {
        pipeline.stop(for: .debug)
    }
}
