import CoreVideo
import TraceCore

/// Swappable hand tracker (CLAUDE.md: "trackers sit behind a swappable interface").
/// v1 uses Apple Vision; a Core ML MediaPipe model could implement this later.
protocol HandTracker: AnyObject {
    /// Detects hands in an unmirrored camera frame. Called on the video queue.
    func detectHands(in pixelBuffer: CVPixelBuffer) -> [HandObservation]
}
