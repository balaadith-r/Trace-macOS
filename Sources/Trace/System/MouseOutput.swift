import AppKit
import ApplicationServices
import TraceCore

/// Sends real mouse events. Needs the Accessibility permission; without it
/// macOS silently drops the events.
enum MouseOutput {
    /// Current cursor position, global coordinates with a top-left origin.
    static var location: CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    /// The union of all active displays, in the same coordinates.
    static func screenBounds() -> CGRect {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return .null }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return .null }
        return displays.map(CGDisplayBounds).reduce(CGRect.null) { $0.union($1) }
    }

    static func move(to point: CGPoint) {
        CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?
            .post(tap: .cghidEventTap)
    }

    /// `count` 2 = second click of a double click (macOS reads it from the click state).
    static func click(_ button: CursorEngine.MouseButton, at point: CGPoint, count: Int) {
        let (down, up, cgButton): (CGEventType, CGEventType, CGMouseButton) = button == .left
            ? (.leftMouseDown, .leftMouseUp, .left)
            : (.rightMouseDown, .rightMouseUp, .right)
        for type in [down, up] {
            let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: cgButton)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(count))
            event?.post(tap: .cghidEventTap)
        }
    }
}

enum AccessibilityPermission {
    static var isGranted: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own prompt pointing to System Settings (only the first time).
    static func request() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }
}
