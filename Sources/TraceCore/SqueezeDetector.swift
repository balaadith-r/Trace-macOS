import Foundation

/// Detects the cursor-mode toggle: a quick **open → tight fist → open**.
///
/// A fist that is *held* (resting your chin on it) never counts: the fist must
/// be released within `maxFistHold`, and the whole squeeze must finish within
/// `maxSqueezeDuration`.
public struct SqueezeDetector: Sendable {
    public struct Config: Sendable, Equatable {
        /// Hand counts as open when the average finger curl is above this.
        public var openThreshold = 0.95
        /// Hand counts as a tight fist when *every* finger's curl is below this.
        public var fistThreshold = 0.75
        /// The hand must be open this long before the squeeze starts.
        public var minOpenBefore = 0.15
        /// From leaving "open" to being open again.
        public var maxSqueezeDuration = 0.8
        /// Longer than this in a fist = resting, not squeezing.
        public var maxFistHold = 0.5
        /// Ignore new squeezes for this long after one is recognized.
        public var cooldown = 0.8

        public init() {}
    }

    public enum Phase: Sendable, Equatable {
        case waitingForOpen
        case open(since: Double)
        case closing(started: Double, fistAt: Double?)
        case cooldown(until: Double)

        public var label: String {
            switch self {
            case .waitingForOpen: return "waiting for open hand"
            case .open: return "open"
            case .closing(_, let fistAt): return fistAt == nil ? "closing…" : "fist, release now"
            case .cooldown: return "cooldown"
            }
        }
    }

    public var config: Config
    public private(set) var phase: Phase = .waitingForOpen

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        phase = .waitingForOpen
    }

    /// Returns true on the frame a squeeze completes.
    public mutating func update(_ features: HandPoseFeatures?, at t: Double) -> Bool {
        guard let features else {
            if case .cooldown = phase { return false }
            phase = .waitingForOpen
            return false
        }
        let isOpen = features.meanCurl > config.openThreshold
        let isFist = features.maxCurl < config.fistThreshold

        if case .cooldown(let until) = phase {
            guard t >= until else { return false }
            phase = .waitingForOpen
        }

        switch phase {
        case .waitingForOpen:
            if isOpen { phase = .open(since: t) }

        case .open(let since):
            if !isOpen {
                phase = (t - since >= config.minOpenBefore) ? .closing(started: t, fistAt: nil) : .waitingForOpen
            }

        case .closing(let started, var fistAt):
            if isFist && fistAt == nil { fistAt = t }
            if let f = fistAt, t - f > config.maxFistHold {
                phase = .waitingForOpen          // held fist = resting
            } else if isOpen {
                if fistAt != nil {
                    phase = .cooldown(until: t + config.cooldown)
                    return true
                }
                phase = .open(since: t)          // half-closed and back: not a squeeze
            } else if t - started > config.maxSqueezeDuration {
                phase = .waitingForOpen          // too slow
            } else {
                phase = .closing(started: started, fistAt: fistAt)
            }

        case .cooldown:
            break
        }
        return false
    }
}
