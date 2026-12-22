import Foundation
import TraceCore

/// Settings read on the camera queue and changed from the UI.
final class ControlSettings: @unchecked Sendable {
    private let lock = NSLock()
    private var _mouseControl = false
    private var _sensitivity: Double
    private var _recording = false
    private var _onlyWhenLooking: Bool
    private var _trainingTake: TrainingTake?
    private var _tuning: PersonalTuning?

    private static let sensitivityKey = "cursorSensitivity"
    private static let lookingKey = "onlyWhenLooking"

    init() {
        let stored = UserDefaults.standard.double(forKey: Self.sensitivityKey)
        _sensitivity = stored > 0 ? stored : 1.0
        _onlyWhenLooking = UserDefaults.standard.object(forKey: Self.lookingKey) as? Bool ?? true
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

    /// Ignore gestures unless the head points at the screen.
    var onlyWhenLooking: Bool {
        get { lock.withLock { _onlyWhenLooking } }
        set {
            lock.withLock { _onlyWhenLooking = newValue }
            UserDefaults.standard.set(newValue, forKey: Self.lookingKey)
        }
    }

    var recording: Bool {
        get { lock.withLock { _recording } }
        set { lock.withLock { _recording = newValue } }
    }

    /// Limits learned from the training takes. Nil = the standard ones.
    var tuning: PersonalTuning? {
        get { lock.withLock { _tuning } }
        set { lock.withLock { _tuning = newValue } }
    }

    /// The training take being recorded, if any. The mouse isn't touched meanwhile.
    var trainingTake: TrainingTake? {
        get { lock.withLock { _trainingTake } }
        set { lock.withLock { _trainingTake = newValue } }
    }
}
