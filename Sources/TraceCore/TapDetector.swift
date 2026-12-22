import Foundation

/// Detects mid-air finger taps: a quick flick of the index finger toward the
/// screen (left click), or index + middle together (right click).
///
/// The camera sees the hand flat, so a flick toward the screen shows up as the
/// finger suddenly looking **shorter** (it points at the camera), then springing
/// back. Measured on the owner's recording (2026-12-19): taps shorten the index
/// finger by 15–25 % within 2–4 frames and recover within ~150 ms.
///
/// The drop is measured against the finger's longest length in the last 2 frames,
/// so slow pose changes and whole-hand movement never start a tap.
public struct TapDetector: Sendable {
    public struct Config: Sendable, Equatable {
        /// Relative length drop where a possible tap starts (the cursor freezes).
        public var onset = 0.08
        /// Relative drop needed for a real tap (owner's taps: 11–90 %). Together with
        /// `minFingerSpeed`, which jitter and hand movement don't reach.
        public var peak = 0.11
        /// Back within this relative drop = the finger has recovered…
        public var release = 0.06
        /// …or it has regained this share of the dip. After a hard tap the
        /// finger often settles a little shorter than before.
        public var recoveredShare = 0.6
        /// …or it has come at least this much of the way back and stopped moving:
        /// the finger simply rests somewhere new.
        public var settledShare = 0.4
        /// Only this soon: a finger that comes back later was relaxing, not tapping (s).
        public var settledWithin = 0.3
        /// "Stopped moving": its length changed less than this over the last 3 frames.
        public var steadyRange = 0.03
        public var minDuration = 0.03
        public var maxDuration = 0.45
        /// How far back the "resting length" reference looks (the last 2 frames
        /// at 30 fps). Short on purpose: a real tap drops ≥ 8 % between frames;
        /// a slow drift (~3 % per frame) never does.
        public var referenceWindow = 0.075
        /// The finger must be at least this long (palm lengths) to tap:
        /// a curled finger can't tap, and its tiny length is too noisy.
        public var minExtendedLength = 0.35
        /// Middle-finger drop ≥ this × `peak` (and extended) = two-finger tap.
        public var twoFingerFactor = 0.8
        /// …and it must move about as much as the index finger. An extended middle
        /// finger gets dragged along by a left tap (a third to 60 % as far), most of
        /// all right after a right click, when it's still out.
        public var middleShare = 0.7
        /// The wrist may move at most this far (palm lengths) during a tap.
        public var maxWristTravel = 0.35
        /// The finger itself must reach this speed relative to the hand (palm
        /// lengths/s)…
        public var minFingerSpeed = 1.0
        /// …and beat the hand's own speed by this factor. Fast hand movement also
        /// makes the finger look shorter, but then the hand is what's moving.
        public var fingerOverHand = 1.4
        /// Ring and little curling in by more than this (palm lengths) means the
        /// whole hand is closing: a squeeze, not a tap.
        public var maxOtherFingersCurl = 0.25

        public init() {}
    }

    public enum Kind: String, Sendable, Equatable {
        case index, indexAndMiddle
    }

    public struct Tap: Sendable, Equatable {
        public var kind: Kind
        /// When the finger was last at full length: the cursor position to click at.
        public var onsetTime: Double
        public var duration: Double
        public var indexPeak: Double
        public var middlePeak: Double
    }

    public enum Rejection: String, Sendable, Equatable {
        case tooSlow = "too slow"
        case tooSmall = "too small"
        case glitch = "too short (glitch)"
        case handMoved = "hand moved"
        case movingCursor = "moving the cursor"
        case handClosing = "hand closing"
        /// Set by CursorEngine: the squeeze reached its fist stage during the tap.
        case partOfSqueeze = "part of a squeeze"
    }

    public struct Output: Sendable, Equatable {
        public var tap: Tap?
        public var rejection: (reason: Rejection, peak: Double, duration: Double)?
        /// True while a possible tap is in progress (the cursor should freeze).
        public var inProgress = false
        public var onsetTime: Double?
        /// Current relative length drops (0 = at resting length), for the debug window.
        public var indexDrop = 0.0
        public var middleDrop = 0.0

        public static func == (a: Output, b: Output) -> Bool {
            a.tap == b.tap && a.rejection?.reason == b.rejection?.reason && a.inProgress == b.inProgress
        }
    }

    private struct Sample: Sendable {
        var time: Double
        var index: Double
        var middle: Double
        var others: Double
    }

    private struct Candidate: Sendable {
        var startTime: Double
        var onsetTime: Double
        var indexReference: Double
        var middleReference: Double
        var indexPeak = 0.0
        var middlePeak = 0.0
        var wristStart: Vec2
        var maxWristTravel = 0.0
        var peakFingerSpeed = 0.0
        var peakHandSpeed = 0.0
        /// Average curl of ring and little when the candidate started, and its lowest since.
        var othersStart: Double
        var othersLowest: Double
        /// The last few index lengths.
        var recent: [Double] = []
    }

    public var config: Config
    private var history: [Sample] = []
    private var candidate: Candidate?

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        history.removeAll()
        candidate = nil
    }

    /// - Parameters:
    ///   - fingerSpeed: how fast the index finger moves relative to the hand (see `HandMotion`).
    ///   - handSpeed: how fast the hand carries it.
    public mutating func update(_ features: HandPoseFeatures?, fingerSpeed: Double = .infinity,
                                handSpeed: Double = 0, at t: Double) -> Output {
        guard let features else {
            reset()
            return Output()
        }
        let index = features.offset(.index).length
        let middle = features.offset(.middle).length
        let others = (features.curl(.ring) + features.curl(.little)) / 2
        defer { remember(Sample(time: t, index: index, middle: middle, others: others)) }

        var out = Output()

        guard var c = candidate else {
            // Reference = longest length in the recent past (before this frame).
            guard let ref = reference(at: t) else { return out }
            out.indexDrop = Self.drop(from: ref.index.length, to: index)
            out.middleDrop = Self.drop(from: ref.middle, to: middle)
            if ref.index.length >= config.minExtendedLength && out.indexDrop >= config.onset {
                candidate = Candidate(startTime: t, onsetTime: ref.index.time,
                                      indexReference: ref.index.length, middleReference: ref.middle,
                                      indexPeak: out.indexDrop,
                                      middlePeak: ref.middle >= config.minExtendedLength ? out.middleDrop : 0,
                                      wristStart: features.wrist,
                                      peakFingerSpeed: fingerSpeed, peakHandSpeed: handSpeed,
                                      othersStart: max(ref.others, others), othersLowest: others)
                out.inProgress = true
                out.onsetTime = ref.index.time
            }
            return out
        }

        out.indexDrop = Self.drop(from: c.indexReference, to: index)
        out.middleDrop = Self.drop(from: c.middleReference, to: middle)
        c.indexPeak = max(c.indexPeak, out.indexDrop)
        if c.middleReference >= config.minExtendedLength { c.middlePeak = max(c.middlePeak, out.middleDrop) }
        c.maxWristTravel = max(c.maxWristTravel, (features.wrist - c.wristStart).length / features.scale)
        c.peakFingerSpeed = max(c.peakFingerSpeed, fingerSpeed)
        c.peakHandSpeed = max(c.peakHandSpeed, handSpeed)
        c.othersLowest = min(c.othersLowest, others)
        let duration = t - c.onsetTime

        if t - c.startTime > config.maxDuration {
            out.rejection = (.tooSlow, c.indexPeak, duration)
            candidate = nil
            history.removeAll()      // the finger rests somewhere new: start a fresh reference
            return out
        }

        c.recent = c.recent.suffix(2) + [index]
        let steady = c.recent.count == 3
            && (c.recent.max()! - c.recent.min()!) / c.indexReference < config.steadyRange
        if steady, c.indexPeak < config.peak || c.peakFingerSpeed < config.minFingerSpeed {
            // Only drifted to a new pose. Let go, so it can't hide a real tap that follows.
            out.rejection = (.tooSmall, c.indexPeak, duration)
            candidate = nil
            history.removeAll()
            return out
        }

        let recovered = out.indexDrop <= max(config.release, c.indexPeak * (1 - config.recoveredShare))
            || (steady && duration <= config.settledWithin && out.indexDrop <= c.indexPeak * (1 - config.settledShare))
        guard recovered else {
            candidate = c
            out.inProgress = true
            out.onsetTime = c.onsetTime
            return out
        }

        candidate = nil
        if c.indexPeak < config.peak {
            out.rejection = (.tooSmall, c.indexPeak, duration)
        } else if duration < config.minDuration {
            out.rejection = (.glitch, c.indexPeak, duration)
        } else if c.maxWristTravel > config.maxWristTravel {
            out.rejection = (.handMoved, c.indexPeak, duration)
        } else if c.othersStart - c.othersLowest > config.maxOtherFingersCurl {
            out.rejection = (.handClosing, c.indexPeak, duration)
        } else if c.peakFingerSpeed < config.minFingerSpeed
                    || c.peakFingerSpeed < c.peakHandSpeed * config.fingerOverHand {
            out.rejection = (.movingCursor, c.indexPeak, duration)
        } else {
            let twoFinger = c.middlePeak >= config.twoFingerFactor * config.peak
                && c.middlePeak >= config.middleShare * c.indexPeak
            out.tap = Tap(kind: twoFinger ? .indexAndMiddle : .index, onsetTime: c.onsetTime,
                          duration: duration, indexPeak: c.indexPeak, middlePeak: c.middlePeak)
        }
        return out
    }

    /// Longest index length (with its time) and longest middle length in the reference window.
    private func reference(at t: Double) -> (index: (length: Double, time: Double), middle: Double, others: Double)? {
        let window = history.filter { $0.time >= t - config.referenceWindow }
        guard let longest = window.max(by: { $0.index < $1.index }) else { return nil }
        let middle = window.map(\.middle).max() ?? 0
        return ((longest.index, longest.time), middle, window.map(\.others).max() ?? 0)
    }

    private mutating func remember(_ sample: Sample) {
        history.append(sample)
        let cutoff = sample.time - config.referenceWindow - 0.05
        if let firstKept = history.firstIndex(where: { $0.time >= cutoff }), firstKept > 0 {
            history.removeFirst(firstKept)
        }
    }

    private static func drop(from reference: Double, to length: Double) -> Double {
        guard reference > 0 else { return 0 }
        return max(0, (reference - length) / reference)
    }
}
