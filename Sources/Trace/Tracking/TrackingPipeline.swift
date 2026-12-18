import AVFoundation
import QuartzCore
import TraceCore

/// Camera → hand tracker → debug model. In M1 it runs only while the debug
/// window is open, so the camera (and its green light) is off otherwise.
final class TrackingPipeline: @unchecked Sendable {
    @MainActor let model = DebugModel()
    let camera = CameraController()
    private let tracker: HandTracker = VisionHandTracker()

    // Touched only on the camera's video queue.
    private var fpsMeter = FrameRateMeter(window: 1.0)
    private var trackerTime = RollingAverage(capacity: 30)
    private var presence = PresenceTracker(window: 5.0)

    // Main thread only.
    private var statsTimer: Timer?
    private var secondsSinceSummary = 0
    private(set) var isRunning = false

    @MainActor
    func start() {
        guard !isRunning else { return }
        isRunning = true
        model.status = "Starting camera…"

        camera.onFrame = { [weak self] buffer, time in
            self?.process(buffer, at: time)
        }
        camera.start { [weak self] result in
            Task { @MainActor in self?.cameraStarted(result) }
        }

        statsTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sampleStats() }
        }
    }

    @MainActor
    func stop() {
        guard isRunning else { return }
        isRunning = false
        camera.stop()
        statsTimer?.invalidate()
        statsTimer = nil
        model.reset()
        DebugLog.shared.log("camera stopped")
    }

    @MainActor
    private func cameraStarted(_ result: Result<Void, CameraError>) {
        switch result {
        case .success:
            model.status = ""
            model.cameraName = camera.deviceName
            model.formatDescription = camera.formatDescription
            DebugLog.shared.log("camera started: \(camera.deviceName), \(camera.formatDescription)")
        case .failure(let error):
            model.status = error.description
            DebugLog.shared.log("camera failed: \(error.description)")
        }
    }

    /// Video queue. The pixel buffer is only read by Vision, never stored or saved.
    private func process(_ buffer: CVPixelBuffer, at time: TimeInterval) {
        let start = CACurrentMediaTime()
        let hands = tracker.detectHands(in: buffer)
        let elapsedMs = (CACurrentMediaTime() - start) * 1000

        fpsMeter.tick(at: time)
        trackerTime.add(elapsedMs)
        presence.record(present: !hands.isEmpty, at: time)

        let snapshot = DebugSnapshot(
            hands: hands,
            imageSize: CGSize(width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer)),
            fps: fpsMeter.framesPerSecond,
            trackerMs: trackerTime.average,
            handPresence: presence.fraction,
            nearEdge: hands.contains { HandFraming.isNearEdge($0) }
        )
        Task { @MainActor [weak self] in self?.model.apply(snapshot) }
    }

    @MainActor
    private func sampleStats() {
        model.cpuPercent = ProcessStats.cpuPercent()
        model.memoryMB = ProcessStats.memoryMB()

        secondsSinceSummary += 1
        if secondsSinceSummary >= 5 {
            secondsSinceSummary = 0
            DebugLog.shared.log(model.summaryLine)
        }
    }
}
