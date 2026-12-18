import Foundation
import TraceCore

/// Records hand point coordinates over time (JSON Lines) for replay tests.
/// **Numbers only, never images.** Files go to
/// ~/Library/Application Support/Trace/recordings, outside the repo.
/// Used on the camera queue only.
final class LandmarkRecorder {
    static let directory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Trace/recordings", isDirectory: true)

    private struct Frame: Encodable {
        var t: Double
        var width: Int
        var height: Int
        var hands: [HandObservation]
    }

    private var handle: FileHandle?
    private var startTime: Double?
    private(set) var fileURL: URL?
    private(set) var frameCount = 0
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    var isRecording: Bool { handle != nil }

    func start() {
        guard handle == nil else { return }
        try? FileManager.default.createDirectory(at: Self.directory, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let url = Self.directory.appendingPathComponent("hands-\(stamp).jsonl")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        handle = try? FileHandle(forWritingTo: url)
        fileURL = url
        frameCount = 0
        startTime = nil
    }

    func stop() {
        try? handle?.close()
        handle = nil
    }

    func record(hands: [HandObservation], width: Int, height: Int, time: Double) {
        guard let handle else { return }
        let start = startTime ?? time
        startTime = start
        let frame = Frame(t: time - start, width: width, height: height, hands: hands)
        guard var data = try? encoder.encode(frame) else { return }
        data.append(0x0A)
        handle.write(data)
        frameCount += 1
    }
}
