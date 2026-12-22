import Foundation

/// Detects the cursor-mode toggle: a quick **open → fist → open**.
///
/// There are two ways to squeeze, and people mix them (owner's takes, December 2026):
/// - from a **wide-open** hand, the fingertips fold in and the middle joints hardly move;
/// - from a **relaxed**, half-closed hand, the fingertips are already in, and the middle
///   joints of the ring and little finger fold in next to the palm.
///
/// So both are watched, and either one counts. Each is compared with **itself a moment
/// ago** instead of a fixed size, so small, lazy squeezes count too.
///
/// A fist that is held (resting your chin on it) never counts, and neither does
/// a slow change of pose.
public struct SqueezeDetector: Sendable {
    public struct Config: Sendable, Equatable {
        /// Middle joints: they must fold in by this share of where they were.
        public var dip = 0.4
        /// Fingertips: the same, as a multiple of `dip`. Higher, because a hard tap
        /// with one finger also moves the average.
        public var tipDipFactor = 1.5
        /// Back to this share of where they were = open again.
        public var recovery = 0.75
        /// From starting to close until open again (s).
        public var maxDuration = 1.0
        /// How far joints and fingertips must stick out to begin with (palm
        /// lengths). Lower = already a fist.
        public var minOpenJoints = 0.32
        public var minOpenTips = 0.55
        /// Closing this fast separates a squeeze from slowly changing pose (s).
        public var maxClosingTime = 0.4
        /// Ignore new squeezes for this long after one is recognized.
        public var cooldown = 0.8
        /// "A moment ago" (s).
        public var levelWindow = 0.6
        /// The hand must have been open this long before (s).
        public var minOpenBefore = 0.15

        public init() {}
    }

    public enum Phase: Sendable, Equatable {
        case waitingForOpen
        case open
        case closing(fistAt: Double?)
        case cooldown(until: Double)

        public var label: String {
            switch self {
            case .waitingForOpen: return "waiting for open hand"
            case .open: return "open"
            case .closing(let fistAt): return fistAt == nil ? "closing…" : "fist, release now"
            case .cooldown: return "cooldown"
            }
        }
    }

    public var config: Config
    public private(set) var phase: Phase = .waitingForOpen
    /// How far the hand has closed compared with a moment ago, on the scale of `dip`.
    public private(set) var closed = 0.0
    private var joints = Cue()
    private var tips = Cue()

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        phase = .waitingForOpen
        closed = 0
        joints = Cue()
        tips = Cue()
    }

    /// Returns true on the frame a squeeze completes.
    /// `palmFacing`: the open hand must show its palm to the camera, before and after.
    public mutating func update(_ features: HandPoseFeatures?, palmFacing: Bool = true, at t: Double) -> Bool {
        if case .cooldown(let until) = phase, t >= until { phase = .waitingForOpen }
        var coolingDown = false
        if case .cooldown = phase { coolingDown = true }

        guard let features else {
            joints = Cue()
            tips = Cue()
            closed = 0
            if !coolingDown { phase = .waitingForOpen }
            return false
        }

        let byJoints = joints.update(features.foldedJointSpread, dip: config.dip, minOpen: config.minOpenJoints,
                                     palmFacing: palmFacing, active: !coolingDown, config: config, at: t)
        let byTips = tips.update(features.meanCurl, dip: min(config.dip * config.tipDipFactor, 0.9), minOpen: config.minOpenTips,
                                 palmFacing: palmFacing, active: !coolingDown, config: config, at: t)
        closed = max(joints.closed, tips.closed / config.tipDipFactor)

        if byJoints || byTips {
            joints.stop()
            tips.stop()
            phase = .cooldown(until: t + config.cooldown)
            return true
        }
        if !coolingDown {
            switch (joints.state, tips.state) {
            case (.closing(_, _, let a), .closing(_, _, let b)): phase = .closing(fistAt: a ?? b)
            case (.closing(_, _, let a), _), (_, .closing(_, _, let a)): phase = .closing(fistAt: a)
            case (.open, _), (_, .open): phase = .open
            default: phase = .waitingForOpen
            }
        }
        return false
    }
}

extension SqueezeDetector {
    /// Follows one measurement (joints or fingertips) through open → fist → open.
    private struct Cue: Sendable {
        enum State: Sendable {
            case waiting
            case open
            case closing(started: Double, level: Double, fistAt: Double?)
        }

        var state = State.waiting
        var closed = 0.0
        private var history: [(time: Double, value: Double)] = []

        mutating func stop() {
            state = .waiting
            closed = 0
        }

        /// Returns true when the squeeze completes.
        mutating func update(_ value: Double?, dip: Double, minOpen: Double, palmFacing: Bool, active: Bool,
                             config: Config, at t: Double) -> Bool {
            guard let value else { return false }        // not seen in this frame: wait
            defer { remember(value, at: t, window: config.levelWindow) }
            guard active else { return false }

            guard case .closing(let started, let level, var fistAt) = state else {
                guard let level = openLevel(at: t, after: config.minOpenBefore), level >= minOpen, palmFacing else {
                    stop()
                    return false
                }
                closed = max(0, 1 - value / level)
                state = closed >= dip / 2 ? .closing(started: t, level: level, fistAt: closed >= dip ? t : nil) : .open
                return false
            }

            closed = max(0, 1 - value / level)
            if fistAt == nil, closed >= dip { fistAt = t }
            if t - started > config.maxDuration || (fistAt == nil && t - started > config.maxClosingTime) {
                stop()                                   // held fist, or just a new pose
                history.removeAll()
            } else if fistAt != nil, value >= level * config.recovery, palmFacing {
                return true
            } else if fistAt == nil, closed < dip / 2 {
                state = .open                            // half-closed and back
            } else {
                state = .closing(started: started, level: level, fistAt: fistAt)
            }
            return false
        }

        /// Where it usually was in the last moment (upper-middle value, so a few
        /// stray frames don't matter). Nil until the hand has been seen long enough.
        private func openLevel(at t: Double, after minimum: Double) -> Double? {
            guard let first = history.first, t - first.time >= minimum, history.count >= 4 else { return nil }
            let sorted = history.map(\.value).sorted()
            return sorted[Int(Double(sorted.count - 1) * 0.7)]
        }

        private mutating func remember(_ value: Double, at t: Double, window: Double) {
            history.append((t, value))
            if let keep = history.firstIndex(where: { $0.time >= t - window }), keep > 0 { history.removeFirst(keep) }
        }
    }
}
