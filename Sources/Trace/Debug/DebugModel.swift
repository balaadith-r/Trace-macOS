import CoreGraphics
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

    func apply(_ s: DebugSnapshot) {
        hands = s.hands
        imageSize = s.imageSize
        fps = s.fps
        trackerMs = s.trackerMs
        handPresence = s.handPresence
        nearEdge = s.nearEdge
    }

    func reset() {
        hands = []
        fps = 0
        trackerMs = 0
        handPresence = 0
        nearEdge = false
        status = ""
    }

    /// One line for the text log every few seconds.
    var summaryLine: String {
        let handText = hands.isEmpty ? "none"
            : hands.map { "\($0.chirality.rawValue)(\(Int($0.averageConfidence * 100))%)" }.joined(separator: ",")
        return String(
            format: "stats fps=%.1f tracker=%.1fms hands=%@ visible5s=%d%% edge=%@ cpu=%.1f%% mem=%.0fMB",
            fps, trackerMs, handText, Int(handPresence * 100), nearEdge ? "yes" : "no", cpuPercent, memoryMB
        )
    }
}
