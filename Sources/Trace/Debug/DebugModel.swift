import CoreGraphics
import Foundation
import Observation
import TraceCore

/// One processed frame's worth of results, sent from the video queue to the UI.
struct DebugSnapshot: Sendable {
    var hands: [HandObservation]
    var imageSize: CGSize
    var fps: Double
    var trackerMs: Double
    var handPresence: Double
    var nearEdge: Bool
    var cursor: CursorEngine.Diagnostics
    /// The limits in use, learned or standard.
    var config: CursorEngine.Config
    var face: HeadPose?
    var attention: AttentionJudge.State
    var accessibilityGranted: Bool
    var recordingFrames: Int?
    var recordingFile: String?
    var training: TrainingStatus?
}

@MainActor
@Observable
final class DebugModel {
    var hands: [HandObservation] = []
    var imageSize: CGSize = .zero
    var fps = 0.0
    var trackerMs = 0.0
    var handPresence = 0.0
    var nearEdge = false

    var cpuPercent = 0.0
    var memoryMB = 0.0

    var cameraName = "—"
    var formatDescription = "—"
    /// Non-empty while starting or when something is wrong; shown over the video.
    var status = ""
    /// The preview behaves like a mirror; tracking data itself stays unmirrored.
    var mirrored = true

    // M2: cursor control
    var cursor = CursorEngine.Diagnostics()
    var accessibilityGranted = AccessibilityPermission.isGranted
    var recentGestures: [String] = []
    var face: HeadPose?
    var attention = AttentionJudge.State.noFace
    private(set) var onlyWhenLooking: Bool
    var config = CursorEngine.Config()
    var recordingFrames: Int?
    var recordingFile: String?
    private(set) var mouseControl = false
    private(set) var sensitivity: Double
    private(set) var recording = false

    @ObservationIgnored private let settings: ControlSettings
    @ObservationIgnored private let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init(settings: ControlSettings) {
        self.settings = settings
        sensitivity = settings.sensitivity
        onlyWhenLooking = settings.onlyWhenLooking
    }

    func apply(_ s: DebugSnapshot) {
        hands = s.hands
        imageSize = s.imageSize
        fps = s.fps
        trackerMs = s.trackerMs
        handPresence = s.handPresence
        nearEdge = s.nearEdge
        cursor = s.cursor
        if config != s.config { config = s.config }
        face = s.face
        attention = s.attention
        accessibilityGranted = s.accessibilityGranted
        recordingFrames = s.recordingFrames
        recordingFile = s.recordingFile
        if !s.cursor.notes.isEmpty {
            let stamp = timeFormatter.string(from: Date())
            recentGestures.insert(contentsOf: s.cursor.notes.reversed().map { "\(stamp)  \($0)" }, at: 0)
            recentGestures = Array(recentGestures.prefix(10))
        }
    }

    func setMouseControl(_ on: Bool) {
        mouseControl = on
        settings.mouseControl = on
        if on && !AccessibilityPermission.isGranted { AccessibilityPermission.request() }
        DebugLog.shared.log("mouse control \(on ? "ON" : "OFF (dry run)")")
    }

    func setSensitivity(_ value: Double) {
        sensitivity = value
        settings.sensitivity = value
    }

    func setOnlyWhenLooking(_ on: Bool) {
        onlyWhenLooking = on
        settings.onlyWhenLooking = on
    }

    func setRecording(_ on: Bool) {
        recording = on
        settings.recording = on
    }

    func reset() {
        hands = []
        fps = 0
        trackerMs = 0
        handPresence = 0
        nearEdge = false
        status = ""
        cursor = CursorEngine.Diagnostics()
        recording = false
        recordingFrames = nil
    }

    /// One line for the text log every few seconds.
    var summaryLine: String {
        let handText = hands.isEmpty ? "none"
            : hands.map { "\($0.chirality.rawValue)(\(Int($0.averageConfidence * 100))%)" }.joined(separator: ",")
        let headText = face.map { String(format: "%.0f/%.0f°", $0.yaw * 180 / .pi, $0.pitch * 180 / .pi) } ?? "-"
        let palmText = cursor.palmFacing.map { String(format: "%.2f", $0) } ?? "-"
        return String(
            format: "stats fps=%.1f tracker=%.1fms hands=%@ visible5s=%d%% edge=%@ mode=%@ control=%@ cpu=%.1f%% mem=%.0fMB head=%@ %@ palm=%@",
            fps, trackerMs, handText, Int(handPresence * 100), nearEdge ? "yes" : "no",
            cursor.cursorMode ? "cursor" : "free", mouseControl ? (accessibilityGranted ? "live" : "no-permission") : "dry",
            cpuPercent, memoryMB, headText, attention.rawValue, palmText
        )
    }
}
