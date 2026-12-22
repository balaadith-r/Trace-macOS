import AppKit
import Observation
import TraceCore

/// State of the training window.
@MainActor
@Observable
final class TrainingModel {
    var gesture: TrainingGesture = .leftTap { didSet { clearLast() } }
    var hand: HandSide = .right
    var posture: TrainingPosture = .leaning
    var reps = 10

    private(set) var running: TrainingTake?
    private(set) var phase: TrainingSchedule.Phase?
    private(set) var lastResult: TrainingResult?
    private(set) var lastFile: URL?
    private(set) var error: String?
    /// What was learned from all takes so far.
    private(set) var profile: LearnedProfile?
    private(set) var learning = false
    /// Off = standard limits, whatever was learned.
    private(set) var useLearned: Bool
    /// Saved takes per gesture.
    private(set) var counts: [TrainingGesture: Int] = [:]

    @ObservationIgnored private let settings: ControlSettings
    @ObservationIgnored private var learnAgain = false
    private static let useLearnedKey = "useLearnedLimits"

    init(settings: ControlSettings) {
        self.settings = settings
        useLearned = UserDefaults.standard.object(forKey: Self.useLearnedKey) as? Bool ?? true
        refreshCounts()
        profile = ProfileStore.load()
        applyProfile()
        // First run with learning, or the detectors changed: learn from the existing takes.
        if profile == nil { learn() }
    }

    func setUseLearned(_ on: Bool) {
        useLearned = on
        UserDefaults.standard.set(on, forKey: Self.useLearnedKey)
        applyProfile()
    }

    /// Learns from every saved take, in the background. Runs by itself after each take.
    func learn() {
        guard counts.contains(where: { $0.key.isPrompted && $0.value > 0 }) else {
            // The last gesture take was deleted: forget what it taught.
            ProfileStore.delete()
            profile = nil
            applyProfile()
            return
        }
        guard !learning else { learnAgain = true; return }
        learning = true
        Task {
            let new = await Task.detached(priority: .utility) { ProfileStore.learn() }.value
            learning = false
            if learnAgain {              // takes changed meanwhile: this result is outdated
                learnAgain = false
                learn()
                return
            }
            guard let new else { return }
            profile = new
            applyProfile()
            do { try ProfileStore.save(new) } catch { DebugLog.shared.log("couldn't save what was learned: \(error.localizedDescription)") }
            DebugLog.shared.log("learned from \(new.takes) takes: \(new.improved ? "using personal limits" : "standard limits stay"), "
                + "caught \(new.before.hits)→\(new.after.hits) of \(new.after.reps), false \(new.before.falseAlarms)→\(new.after.falseAlarms), "
                + "unseen \(new.unseenBefore.hits)→\(new.unseenAfter.hits), false \(new.unseenBefore.falseAlarms)→\(new.unseenAfter.falseAlarms); \(new.tuning)")
        }
    }

    private func applyProfile() {
        settings.tuning = useLearned ? profile?.tuning : nil
    }

    func start() {
        guard running == nil else { return }
        clearLast()
        let take = TrainingTake(schedule: TrainingSchedule(gesture: gesture, reps: reps), hand: hand, posture: posture)
        running = take
        phase = nil
        settings.trainingTake = take
        DebugLog.shared.log("training: started \(gesture.rawValue), \(posture.rawValue), \(hand.rawValue) hand")
    }

    /// Stops early; the unfinished file is deleted.
    func cancel() {
        guard running != nil else { return }
        finish()
        DebugLog.shared.log("training: cancelled")
    }

    /// Deletes the take that was just recorded (it went wrong).
    func discardLast() {
        guard let file = lastFile else { return }
        try? FileManager.default.removeItem(at: file)
        DebugLog.shared.log("training: discarded \(file.lastPathComponent)")
        clearLast()
        refreshCounts()
        learn()
    }

    func showRecordings() {
        try? FileManager.default.createDirectory(at: TrainingRecorder.directory, withIntermediateDirectories: true)
        NSWorkspace.shared.open(TrainingRecorder.directory)
    }

    func apply(_ status: TrainingStatus) {
        guard let running, status.takeID == running.id else { return }
        if status.phase != phase {
            phase = status.phase
            playSound(for: status.phase)
        }
        guard status.phase == .done else { return }
        finish()
        error = status.error
        lastResult = status.result
        lastFile = status.file
        refreshCounts()
        if status.file != nil { learn() }
        if let r = status.result {
            DebugLog.shared.log(String(format: "training: %@ %@ %@ hits=%d/%d missed=%@ false=%@ visible=%.0f%%",
                                       running.schedule.gesture.rawValue, running.posture.rawValue, running.hand.rawValue,
                                       r.hits, r.reps, "\(r.missedReps)", "\(r.falseAlarms)", r.handVisible * 100))
        } else if let error {
            DebugLog.shared.log("training failed: \(error)")
        }
    }

    private func finish() {
        running = nil
        phase = nil
        settings.trainingTake = nil
    }

    private func clearLast() {
        lastResult = nil
        lastFile = nil
        error = nil
    }

    private func refreshCounts() {
        for gesture in TrainingGesture.allCases {
            let files = try? FileManager.default.contentsOfDirectory(atPath: TrainingRecorder.directory(for: gesture).path)
            counts[gesture] = files?.filter { $0.hasSuffix(".jsonl") }.count ?? 0
        }
    }

    private func playSound(for phase: TrainingSchedule.Phase) {
        let name: String
        switch phase {
        case .leadIn(let left):
            guard left <= 3 else { return }
            name = "Tink"
        case .rep: name = "Pop"
        case .hold(let left):
            guard left == Int(running?.schedule.holdDuration ?? 0) else { return }
            name = "Pop"
        case .done: name = "Glass"
        }
        // A fresh copy each time, so quick repeats aren't dropped.
        (NSSound(named: name)?.copy() as? NSSound)?.play()
    }
}
