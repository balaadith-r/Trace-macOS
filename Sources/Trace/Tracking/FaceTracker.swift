import CoreGraphics
import CoreVideo
import TraceCore
import Vision

/// Which way the user's head points, from Apple Vision's face detector.
/// Cheap enough to run a few times a second. Returns numbers only.
final class FaceTracker {
    private let request: VNDetectFaceRectanglesRequest = {
        let r = VNDetectFaceRectanglesRequest()
        r.revision = VNDetectFaceRectanglesRequestRevision3   // the one with continuous yaw and pitch
        return r
    }()
    private let sequenceHandler = VNSequenceRequestHandler()

    /// The largest (closest) face, or nil. Call on the video queue.
    func detectFace(in pixelBuffer: CVPixelBuffer) -> HeadPose? {
        guard (try? sequenceHandler.perform([request], on: pixelBuffer, orientation: .up)) != nil,
              let face = request.results?.max(by: { $0.boundingBox.width < $1.boundingBox.width }),
              let yaw = face.yaw, let pitch = face.pitch else { return nil }
        return HeadPose(yaw: yaw.doubleValue, pitch: pitch.doubleValue, size: face.boundingBox.width)
    }
}

enum Keyboard {
    /// Seconds since a physical key press. Only the time, never which key; needs no permission.
    static var secondsSinceKeyPress: Double {
        CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown)
    }
}
