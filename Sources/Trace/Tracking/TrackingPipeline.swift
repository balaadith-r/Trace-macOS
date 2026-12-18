import AVFoundation
import QuartzCore
import TraceCore

/// Camera → hand tracker → cursor engine → mouse, plus the debug model.
/// Runs only while the debug window is open (M2), so the camera is off otherwise.
final class TrackingPipeline: @unchecked Sendable {
    @MainActor let model: DebugModel
    let camera = CameraController()
    let settings = ControlSettings()
    private let tracker: HandTracker = VisionHandTracker()

    // Touched only on the camera's video queue.
    private var engine = CursorEngine()
    private let recorder = LandmarkRecorder()
    private var fpsMeter = FrameRateMeter(window: 1.0)
    private var trackerTime = RollingAverage(capacity: 30)
    private var presence = PresenceTracker(window: 5.0)
    private var screenBounds = CGRect.null
    private var screenBoundsCheckedAt = -Double.infinity
    private var accessibilityGranted = false
    private var accessibilityCheckedAt = -Double.infinity

    // Main thread only.
    private var statsTimer: Timer?
    private var secondsSinceSummary = 0
    private(set) var isRunning = false

    @MainActor
    init() {
        model = DebugModel(settings: settings)
    }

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
        settings.recording = false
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
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)

        fpsMeter.tick(at: time)
        trackerTime.add(elapsedMs)
        presence.record(present: !hands.isEmpty, at: time)

        // Landmark recording (numbers only).
        if settings.recording != recorder.isRecording {
            if settings.recording {
                recorder.start()
                DebugLog.shared.log("recording started: \(recorder.fileURL?.lastPathComponent ?? "?")")
            } else {
                recorder.stop()
                DebugLog.shared.log("recording stopped: \(recorder.frameCount) frames")
            }
        }
        recorder.record(hands: hands, width: width, height: height, time: time)

        // Cursor engine.
        refreshSystemState(at: time)
        if engine.config.mapper.sensitivity != settings.sensitivity {
            engine.config.mapper.sensitivity = settings.sensitivity
        }
        let result = engine.update(hands: hands, aspectRatio: Double(width) / Double(max(height, 1)),
                                   cursor: MouseOutput.location, screenBounds: screenBounds, at: time)
        let live = settings.mouseControl && accessibilityGranted
        if live { perform(result.actions) }
        for note in result.diagnostics.notes {
            DebugLog.shared.log("gesture: \(note)\(live ? "" : " [dry run]")")
        }

        let snapshot = DebugSnapshot(
            hands: hands,
            imageSize: CGSize(width: width, height: height),
            fps: fpsMeter.framesPerSecond,
            trackerMs: trackerTime.average,
            handPresence: presence.fraction,
            nearEdge: hands.contains { HandFraming.isNearEdge($0) },
            cursor: result.diagnostics,
            accessibilityGranted: accessibilityGranted,
            recordingFrames: recorder.isRecording ? recorder.frameCount : nil,
            recordingFile: recorder.fileURL?.lastPathComponent
        )
        Task { @MainActor [weak self] in self?.model.apply(snapshot) }
    }

    private func perform(_ actions: [CursorEngine.Action]) {
        for action in actions {
            switch action {
            case .moveTo(let point):
                MouseOutput.move(to: point)
            case .click(let button, let point, let count):
                MouseOutput.click(button, at: point, count: count)
            case .cursorMode:
                break
            }
        }
    }

    /// Cheap checks, but no need to run them 30 times a second.
    private func refreshSystemState(at time: Double) {
        if time - screenBoundsCheckedAt > 2 {
            screenBounds = MouseOutput.screenBounds()
            screenBoundsCheckedAt = time
        }
        if time - accessibilityCheckedAt > 1 {
            accessibilityGranted = AccessibilityPermission.isGranted
            accessibilityCheckedAt = time
        }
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
