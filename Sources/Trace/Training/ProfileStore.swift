import Foundation
import TraceCore

/// Loads the training takes, learns from them, and keeps the result.
/// The learned file holds a handful of limits and scores. It stays on this Mac,
/// next to the recordings, never in the repo.
enum ProfileStore {
    /// Newest takes per gesture that count. Old habits fade out, and learning stays quick.
    private static let takesPerGesture = 10

    private static var file: URL {
        LandmarkRecorder.directory.deletingLastPathComponent().appendingPathComponent("personal-profile.json")
    }

    /// Nil if nothing was learned yet, or the detectors have changed since.
    static func load() -> LearnedProfile? {
        guard let data = try? Data(contentsOf: file),
              let profile = try? JSONDecoder().decode(LearnedProfile.self, from: data),
              profile.version == LearnedProfile.currentVersion else { return nil }
        return profile
    }

    static func save(_ profile: LearnedProfile) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(profile).write(to: file, options: .atomic)
    }

    static func delete() {
        try? FileManager.default.removeItem(at: file)
    }

    /// Takes a few seconds; call off the main thread. Nil without gesture takes.
    static func learn() -> LearnedProfile? {
        let files = TrainingGesture.allCases.flatMap { gesture in
            let folder = TrainingRecorder.directory(for: gesture)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
            return names.filter { $0.hasSuffix(".jsonl") }.sorted().suffix(takesPerGesture).map(folder.appendingPathComponent)
        }
        return GestureLearner(takes: files.compactMap { try? TrainingTakeData(contentsOf: $0) }).learn()
    }
}
