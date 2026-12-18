import Foundation

/// Plain-text log at ~/Library/Logs/Trace/debug.log (outside the repo).
/// Text only: never images or camera data. Claude reads this after feel tests.
final class DebugLog: @unchecked Sendable {
    static let shared = DebugLog()

    let directory: URL
    private let fileURL: URL
    private let queue = DispatchQueue(label: "trace.log")
    private let maxBytes = 5 * 1_048_576
    private let formatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private init() {
        directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Trace", isDirectory: true)
        fileURL = directory.appendingPathComponent("debug.log")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    func log(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.async { [self] in
            if let size = try? FileManager.default.attributesOfItem(atPath: fileURL.path)[.size] as? Int,
               size > maxBytes {
                try? FileManager.default.removeItem(at: fileURL)   // simple cap; old lines aren't needed
            }
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: fileURL) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: fileURL)
            }
        }
    }
}
