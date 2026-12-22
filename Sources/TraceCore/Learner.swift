import Foundation

/// The limits that differ from person to person. Learned from training takes.
public struct PersonalTuning: Codable, Sendable, Hashable {
    /// How much shorter the finger must look for a tap (share of its length).
    public var tapSize: Double
    public var tapSpeed: Double
    /// How clearly the finger must out-move the hand.
    public var tapOverHand: Double
    public var tapMaxDuration: Double
    /// Right click: how much the middle finger must move, compared with the index finger.
    public var middleShare: Double
    public var doubleClickInterval: Double
    /// How far the hand must close for a squeeze (share of how open it was).
    public var squeezeDepth: Double
    public var squeezeRecovery: Double
    public var squeezeMaxDuration: Double
    public var minPalmFacing: Double

    public init(from c: CursorEngine.Config = .init()) {
        tapSize = c.tap.peak
        tapSpeed = c.tap.minFingerSpeed
        tapOverHand = c.tap.fingerOverHand
        tapMaxDuration = c.tap.maxDuration
        middleShare = c.tap.middleShare
        doubleClickInterval = c.doubleClickInterval
        squeezeDepth = c.squeeze.dip
        squeezeRecovery = c.squeeze.recovery
        squeezeMaxDuration = c.squeeze.maxDuration
        minPalmFacing = c.minPalmFacing
    }

    public func applied(to base: CursorEngine.Config = .init()) -> CursorEngine.Config {
        var c = base
        // Smaller taps get a detector of their own, so the clear ones still work as before.
        if tapSize < base.tap.peak { c.smallTapPeak = tapSize } else { c.tap.peak = tapSize }
        c.tap.minFingerSpeed = tapSpeed
        c.tap.fingerOverHand = tapOverHand
        c.tap.maxDuration = tapMaxDuration
        c.tap.middleShare = middleShare
        c.doubleClickInterval = doubleClickInterval
        c.squeeze.dip = squeezeDepth
        c.squeeze.recovery = squeezeRecovery
        c.squeeze.maxDuration = squeezeMaxDuration
        c.minPalmFacing = minPalmFacing
        return c
    }

    /// The same limits, a bit easier (< 1) or harder (> 1) to reach.
    func strictness(_ factor: Double) -> PersonalTuning {
        var p = self
        p.tapSize *= factor
        p.tapSpeed *= factor
        p.squeezeDepth *= factor
        return p
    }
}

public struct TrainingTakeData: Sendable {
    public var header: TrainingHeader
    public var frames: [TrainingFrame]

    public init(header: TrainingHeader, frames: [TrainingFrame]) {
        self.header = header
        self.frames = frames
    }

    /// Reads a training file (JSON Lines).
    public init(contentsOf url: URL) throws {
        let lines = try Data(contentsOf: url).split(separator: 0x0A)
        let decoder = JSONDecoder()
        guard let first = lines.first else { throw CocoaError(.fileReadCorruptFile) }
        header = try decoder.decode(TrainingHeader.self, from: Data(first))
        frames = try lines.dropFirst().map { try decoder.decode(TrainingFrame.self, from: Data($0)) }
    }
}

/// How a tuning does on a set of takes.
public struct TrainingScore: Codable, Sendable, Equatable {
    public var hits = 0
    public var reps = 0
    /// Fired during a take where nothing should.
    public var falseInNothing = 0
    /// Fired off the beat during a gesture take. Sometimes a real extra gesture.
    public var falseInGestures = 0
    /// Extra squeezes in a squeeze take: nearly always real ones, just off the beat.
    public var offBeat = 0

    public init() {}

    public var falseAlarms: Int { falseInNothing + falseInGestures }

    /// Lower is better. A false click hurts more than a missed one.
    var cost: Double { Double(reps - hits) + 3 * Double(falseInNothing) + 1.5 * Double(falseInGestures)
        + 0.25 * Double(offBeat) }

    static func + (a: TrainingScore, b: TrainingScore) -> TrainingScore {
        var s = a
        s.hits += b.hits
        s.reps += b.reps
        s.falseInNothing += b.falseInNothing
        s.falseInGestures += b.falseInGestures
        s.offBeat += b.offBeat
        return s
    }
}

/// What was learned, saved on this Mac.
public struct LearnedProfile: Codable, Sendable, Equatable {
    /// Raise when the detectors change, so old profiles are learned again.
    public static let currentVersion = 2

    public var version = LearnedProfile.currentVersion
    public var tuning: PersonalTuning
    public var takes: Int
    /// All takes, with the standard limits and with the learned ones.
    public var before: TrainingScore
    public var after: TrainingScore
    /// Same, but every repetition judged by limits learned **without** it: the honest estimate.
    public var unseenBefore: TrainingScore
    public var unseenAfter: TrainingScore
    /// False when learning didn't help on unseen repetitions, so the standard limits stay.
    public var improved: Bool
    /// "Nothing" gestures that have no take yet. Until all are there, learning is cautious.
    public var missingNothing: [TrainingGesture]
}

/// Fits `PersonalTuning` to the training takes, which are the ground truth.
///
/// Every candidate is replayed through the real `CursorEngine`. It is also judged
/// slightly looser and slightly stricter, so the result sits in the middle of what
/// works instead of on the edge. Ties go to the standard limits.
public final class GestureLearner: @unchecked Sendable {
    private struct Key: Hashable {
        var take: Int
        var tuning: PersonalTuning
    }

    /// Everyday movement that shows how far the limits can safely be loosened.
    public static let everyday: [TrainingGesture] = [.rest, .face, .typing, .talking]

    private let takes: [TrainingTakeData]
    private let standard = PersonalTuning()
    private let steps: [(WritableKeyPath<PersonalTuning, Double>, [Double])]
    private let lock = NSLock()
    private var cache: [Key: [TrainingScore]] = [:]

    public init(takes: [TrainingTakeData]) {
        self.takes = takes
        // Without everyday takes nothing shows what loose limits would set off, so don't go as far.
        let cautious = !Self.missing(in: takes).isEmpty
        func from(_ floor: Double, _ values: [Double]) -> [Double] { values.filter { !cautious || $0 >= floor } }
        steps = [
            (\.tapSize, from(0.06, [0.04, 0.05, 0.06, 0.07, 0.08, 0.09, 0.11, 0.13, 0.16])),
            (\.tapSpeed, from(1.0, [0.3, 0.45, 0.6, 0.8, 1.0, 1.3, 1.6])),
            (\.tapOverHand, [1.1, 1.4, 1.8]),
            (\.tapMaxDuration, [0.35, 0.45, 0.6]),
            (\.middleShare, [0.5, 0.6, 0.7, 0.8, 0.9]),
            (\.doubleClickInterval, [0.35, 0.45, 0.6, 0.75]),
            (\.squeezeDepth, from(0.3, [0.2, 0.25, 0.3, 0.35, 0.4, 0.45, 0.5])),
            (\.squeezeRecovery, [0.65, 0.7, 0.75, 0.8, 0.85]),
            (\.squeezeMaxDuration, [0.8, 1.0, 1.3, 1.6]),
            (\.minPalmFacing, [0.1, 0.2, 0.3]),
        ]
    }

    private static func missing(in takes: [TrainingTakeData]) -> [TrainingGesture] {
        everyday.filter { g in !takes.contains { $0.header.gesture == g } }
    }

    /// Which repetitions to look at: all, or everything but / only one third.
    /// Hiding a third while learning, then testing on it, shows whether what was
    /// learned holds for repetitions it has never seen.
    private enum Part {
        case all, except(Int), only(Int)

        func includes(_ fold: Int) -> Bool {
            switch self {
            case .all: return true
            case .except(let f): return fold != f
            case .only(let f): return fold == f
            }
        }
    }

    private static let folds = 3
    /// "Nothing" takes have no repetitions; they are cut into pieces this long (s).
    private static let pieceLength = 3.0

    /// Nil without any gesture takes.
    public func learn() -> LearnedProfile? {
        guard takes.contains(where: { $0.header.gesture.isPrompted }) else { return nil }
        let learned = fit(.all)
        var unseenBefore = TrainingScore(), unseenAfter = TrainingScore()
        for fold in 0..<Self.folds {
            unseenBefore = unseenBefore + total(standard, .only(fold))
            unseenAfter = unseenAfter + total(fit(.except(fold)), .only(fold))
        }
        let before = total(standard, .all), after = total(learned, .all)
        let improved = learned != standard && after.cost < before.cost && unseenAfter.cost < unseenBefore.cost
        return LearnedProfile(tuning: improved ? learned : standard, takes: takes.count, before: before,
                              after: improved ? after : before, unseenBefore: unseenBefore, unseenAfter: unseenAfter,
                              improved: improved, missingNothing: Self.missing(in: takes))
    }

    /// Improves one limit at a time until nothing helps anymore.
    private func fit(_ part: Part) -> PersonalTuning {
        var best = standard
        prepare([best])
        var bestCost = cost(best, part)
        for _ in 0..<4 {
            let start = best
            for (path, values) in steps {
                let candidates = values.filter { $0 != best[keyPath: path] }.map { v in
                    var p = best
                    p[keyPath: path] = v
                    return p
                }
                prepare(candidates)
                for p in candidates {
                    let c = cost(p, part)
                    if c < bestCost - 1e-9 { best = p; bestCost = c }
                }
            }
            if best == start { break }
        }
        return best
    }

    private func cost(_ p: PersonalTuning, _ part: Part) -> Double {
        let away = steps.map { abs(log(p[keyPath: $0.0] / standard[keyPath: $0.0])) }.reduce(0, +)
        return total(p, part).cost
            + 0.25 * total(p.strictness(0.9), part).cost
            + 0.25 * total(p.strictness(1.1), part).cost
            + 0.1 * away
    }

    private func total(_ p: PersonalTuning, _ part: Part) -> TrainingScore {
        takes.indices.flatMap { scores(Key(take: $0, tuning: p)).enumerated().filter { part.includes($0.offset) }.map(\.element) }
            .reduce(TrainingScore(), +)
    }

    /// Replays everything these candidates need, using several cores.
    private func prepare(_ candidates: [PersonalTuning]) {
        let keys = candidates.flatMap { p in [p, p.strictness(0.9), p.strictness(1.1)] }
            .flatMap { p in takes.indices.map { Key(take: $0, tuning: p) } }
            .filter { key in lock.withLock { cache[key] == nil } }
        DispatchQueue.concurrentPerform(iterations: keys.count) { _ = scores(keys[$0]) }
    }

    /// One score per fold.
    private func scores(_ key: Key) -> [TrainingScore] {
        if let known = lock.withLock({ cache[key] }) { return known }
        let take = takes[key.take], schedule = take.header.schedule
        var scorer = TrainingScorer(schedule: schedule, hand: take.header.hand, config: key.tuning.applied())
        for frame in take.frames { scorer.add(frame) }
        let r = scorer.result
        let prompted = schedule.gesture.isPrompted
        func fold(_ piece: Int) -> Int { (piece + key.take) % Self.folds }

        var s = [TrainingScore](repeating: TrainingScore(), count: Self.folds)
        if prompted {
            for rep in 1...max(schedule.reps, 1) {
                s[fold(rep)].reps += 1
                if !r.missedReps.contains(rep) { s[fold(rep)].hits += 1 }
            }
        }
        for (t, name) in zip(r.falseAlarmTimes, r.falseAlarms) {
            let piece = max(0, Int((t - schedule.leadIn) / (prompted ? schedule.gesture.interval : Self.pieceLength)) + 1)
            if schedule.gesture == .squeeze, name.hasPrefix("squeeze") { s[fold(piece)].offBeat += 1 }
            else if prompted { s[fold(piece)].falseInGestures += 1 } else { s[fold(piece)].falseInNothing += 1 }
        }
        lock.withLock { cache[key] = s }
        return s
    }
}
