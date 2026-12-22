import AVFoundation
import QuartzCore
import TraceCore

/// Camera → hand tracker → cursor engine → mouse, plus the debug model.
/// Runs only while the debug or training window is open, so the camera is off otherwise.
final class TrackingPipeline: @unchecked Sendable {
    /// Who needs the camera.
    enum User { case debug, training }

    @MainActor let model: DebugModel
    @MainActor let training: TrainingModel
    let camera = CameraController()
    let settings = ControlSettings()
    private let tracker: HandTracker = VisionHandTracker()
    private let faceTracker = FaceTracker()

    // Touched only on the camera's video queue.
    private var engine = CursorEngine()
    private var appliedTuning: PersonalTuning?
    private var attention = AttentionJudge()
    private var face: HeadPose?
    private var faceCheckedAt = -Double.infinity
    private let recorder = LandmarkRecorder()
    private let trainer = TrainingRecorder()
    private var wasTraining = false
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
    private var users: Set<User> = []
    private(set) var isRunning = false

    @MainActor
    init() {
        model = DebugModel(settings: settings)
        training = TrainingModel(settings: settings)
    }

    @MainActor
    func start(for user: User) {
        users.insert(user)
        start()
    }

    /// The camera stops when nobody needs it anymore.
    @MainActor
    func stop(for user: User) {
        users.remove(user)
        if users.isEmpty { stop() }
    }

    @MainActor
    private func start() {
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
        users.removeAll()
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
        let tuning = settings.tuning
        if engine.config.mapper.sensitivity != settings.sensitivity || tuning != appliedTuning {
            var config = (tuning ?? PersonalTuning()).applied()
            config.mapper.sensitivity = settings.sensitivity
            engine.config = config
            appliedTuning = tuning
        }

        // Training ground: record and score the take. The mouse stays untouched.
        let context = judgeContext(buffer, handVisible: !hands.isEmpty, at: time)
        let take = settings.trainingTake
        let training = trainer.update(requested: take, config: engine.config, hands: hands,
                                      face: face, context: context, width: width, height: height, time: time)
        if (take != nil) != wasTraining {
            wasTraining = take != nil
            engine = CursorEngine(config: engine.config)    // start and end in free mode
        }

        let result = engine.update(hands: hands, aspectRatio: Double(width) / Double(max(height, 1)),
                                   cursor: MouseOutput.location, screenBounds: screenBounds, context: context, at: time)
        let live = settings.mouseControl && accessibilityGranted && take == nil
        if live { perform(result.actions) }
        for note in result.diagnostics.notes where take == nil {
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
            config: engine.config,
            face: face,
            attention: attention.state,
            accessibilityGranted: accessibilityGranted,
            recordingFrames: recorder.isRecording ? recorder.frameCount : nil,
            recordingFile: recorder.fileURL?.lastPathComponent,
            training: training
        )
        Task { @MainActor [weak self] in
            self?.model.apply(snapshot)
            if let status = snapshot.training { self?.training.apply(status) }
        }
    }

    /// Is the user looking at the screen, or typing? The face is only checked while a
    /// hand is in view, about 6 times a second.
    private func judgeContext(_ buffer: CVPixelBuffer, handVisible: Bool, at time: Double) -> IntentContext {
        if handVisible || engine.cursorMode || wasTraining, time - faceCheckedAt > 0.16 {
            faceCheckedAt = time
            face = faceTracker.detectFace(in: buffer)
            _ = attention.update(face, at: time)
        }
        return IntentContext(attention: settings.onlyWhenLooking ? attention.state : .looking,
                             sinceTyping: Keyboard.secondsSinceKeyPress)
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
