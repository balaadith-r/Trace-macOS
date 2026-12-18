import Foundation

/// Settings read on the camera queue and changed from the UI.
final class ControlSettings: @unchecked Sendable {
    private let lock = NSLock()
    private var _mouseControl = false
    private var _sensitivity: Double
    private var _recording = false

    private static let sensitivityKey = "cursorSensitivity"

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.sensitivityKey)
        _sensitivity = stored > 0 ? stored : 1.0
    }

    /// Off at every launch on purpose: Trace never grabs the mouse unasked.
    var mouseControl: Bool {
        get { lock.withLock { _mouseControl } }
        set { lock.withLock { _mouseControl = newValue } }
    }

    var sensitivity: Double {
        get { lock.withLock { _sensitivity } }
        set {
            lock.withLock { _sensitivity = newValue }
            UserDefaults.standard.set(newValue, forKey: Self.sensitivityKey)
        }
    }

    var recording: Bool {
        get { lock.withLock { _recording } }
        set { lock.withLock { _recording = newValue } }
    }
}
