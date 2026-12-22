import Foundation
import TraceCore

/// One take, as requested from the training window.
struct TrainingTake: Sendable, Equatable {
    var id = UUID()
    var schedule: TrainingSchedule
    var hand: HandSide
    var posture: TrainingPosture
}

/// Sent to the training window with every frame of a take.
struct TrainingStatus: Sendable {
    var takeID: UUID
    var phase: TrainingSchedule.Phase
    /// Only when the take is complete.
    var result: TrainingResult?
    var file: URL?
    var error: String?
}

/// Writes labeled takes (JSON Lines: a header, then one line per frame) and
/// scores them live. **Numbers only, never images.** Files go to
/// ~/Library/Application Support/Trace/recordings/training/<gesture>/, outside
/// the repo. Used on the camera queue only.
final class TrainingRecorder {
    static let directory = LandmarkRecorder.directory.appendingPathComponent("training", isDirectory: true)

    static func directory(for gesture: TrainingGesture) -> URL {
        directory.appendingPathComponent(gesture.rawValue, isDirectory: true)
    }

    private var take: TrainingTake?
    private var scorer: TrainingScorer?
    private var handle: FileHandle?
    private var url: URL?
    private var startTime = 0.0
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    /// Call for every frame with the take the UI currently wants (nil = none).
    /// Returns nil when nothing is being recorded.
    func update(requested: TrainingTake?, config: CursorEngine.Config, hands: [HandObservation],
                face: HeadPose?, context: IntentContext, width: Int, height: Int, time: Double) -> TrainingStatus? {
        if requested?.id != take?.id {
            cancel()
            guard let requested else { return nil }
            if let message = begin(requested, config: config, at: time) {
                cancel()
                return TrainingStatus(takeID: requested.id, phase: .done, error: message)
            }
        }
        guard let take, let handle else { return nil }

        let frame = TrainingFrame(t: time - startTime, width: width, height: height, hands: hands,
                                  face: face, context: context)
        let phase = take.schedule.phase(at: frame.t)
        if phase == .done {
            // Only a complete take gets the final name, so a crash or quit can't leave a half one behind.
            do {
                try handle.close()
                guard let url else { return nil }
                let final = url.deletingPathExtension()
                try FileManager.default.moveItem(at: url, to: final)
                let status = TrainingStatus(takeID: take.id, phase: .done, result: scorer?.result, file: final)
                clear()
                return status
            } catch {
                cancel()
                return TrainingStatus(takeID: take.id, phase: .done, error: "Couldn't save: \(error.localizedDescription)")
            }
        }
        do {
            try write(frame, to: handle)
        } catch {
            cancel()
            return TrainingStatus(takeID: take.id, phase: .done, error: "Couldn't save: \(error.localizedDescription)")
        }
        scorer?.add(frame)
        return TrainingStatus(takeID: take.id, phase: phase)
    }

    /// Stops and deletes an unfinished take.
    func cancel() {
        try? handle?.close()
        if let url { try? FileManager.default.removeItem(at: url) }
        clear()
    }

    private func clear() {
        take = nil
        scorer = nil
        handle = nil
        url = nil
    }

    /// Returns an error message, or nil if recording started.
    private func begin(_ new: TrainingTake, config: CursorEngine.Config, at time: Double) -> String? {
        let folder = Self.directory(for: new.schedule.gesture)
        let date = ISO8601DateFormatter().string(from: Date())
        let name = "\(date.replacingOccurrences(of: ":", with: "-"))-\(new.posture.rawValue)-\(new.hand.rawValue).jsonl.partial"
        let file = folder.appendingPathComponent(name)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data().write(to: file, options: .withoutOverwriting)
            url = file
            let handle = try FileHandle(forWritingTo: file)
            self.handle = handle
            try write(TrainingHeader(schedule: new.schedule, hand: new.hand, posture: new.posture, date: date), to: handle)
        } catch {
            return "Couldn't save: \(error.localizedDescription)"
        }
        take = new
        scorer = TrainingScorer(schedule: new.schedule, hand: new.hand, config: config)
        startTime = time
        return nil
    }

    private func write(_ value: some Encodable, to handle: FileHandle) throws {
        var data = try encoder.encode(value)
        data.append(0x0A)
        try handle.write(contentsOf: data)
    }
}
