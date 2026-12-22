import Foundation

/// Where the user's head points. Angles in radians, 0 = straight at the camera.
/// Numbers only; the face itself is never stored.
public struct HeadPose: Sendable, Codable, Equatable {
    public var yaw: Double
    public var pitch: Double
    /// Face width as a share of the image width.
    public var size: Double

    public init(yaw: Double, pitch: Double, size: Double) {
        self.yaw = yaw
        self.pitch = pitch
        self.size = size
    }
}

/// Is the user looking at the screen? Based on head direction for now; real gaze
/// (eyes) comes with M3.
public struct AttentionJudge: Sendable {
    public struct Config: Sendable, Equatable {
        /// Head turned sideways by more than this = looking elsewhere (~32°).
        public var maxYaw = 0.55
        /// Head tilted up or down by more than this (~32°), e.g. at a phone or book.
        public var maxPitch = 0.55
        /// Glances away, and frames where the face isn't found (a hand in front of
        /// it), are ignored for this long.
        public var patience = 1.0

        public init() {}
    }

    public enum State: String, Sendable, Codable, Equatable {
        case looking
        case lookingAway = "looking away"
        case noFace = "no face in view"
    }

    public var config: Config
    public private(set) var state: State = .noFace
    private var lastLookedAt = -Double.infinity

    public init(config: Config = Config()) {
        self.config = config
    }

    /// `face` is nil when none was found in this check.
    public mutating func update(_ face: HeadPose?, at t: Double) -> State {
        let looking = face.map { abs($0.yaw) <= config.maxYaw && abs($0.pitch) <= config.maxPitch } ?? false
        if looking {
            lastLookedAt = t
            state = .looking
        } else if t - lastLookedAt > config.patience {
            state = face == nil ? .noFace : .lookingAway
        }
        return state
    }
}

/// What's going on around the hand: is a gesture likely to be meant for Trace?
public struct IntentContext: Sendable, Equatable {
    public var attention: AttentionJudge.State
    /// Seconds since a key was last pressed on the keyboard.
    public var sinceTyping: Double

    public init(attention: AttentionJudge.State = .looking, sinceTyping: Double = .infinity) {
        self.attention = attention
        self.sinceTyping = sinceTyping
    }
}

/// Keeps a hand's left/right label steady. The tracker sometimes swaps it for a few
/// frames, which would also flip which side of the hand seems to face the camera.
struct SideMemory: Sendable {
    /// A new label must hold for this many frames in a row.
    private let framesToSwitch = 8
    private var side: HandSide?
    private var center = Vec2.zero
    private var time = 0.0
    private var disagreeing = 0

    mutating func steadySide(_ reported: HandSide, center new: Vec2, scale: Double, at t: Double) -> HandSide {
        defer { center = new; time = t }
        guard let known = side, t - time < 0.3, (new - center).length < scale else {
            side = reported
            disagreeing = 0
            return reported
        }
        guard reported != known, reported != .unknown else {
            disagreeing = 0
            return known
        }
        disagreeing += 1
        guard disagreeing >= framesToSwitch else { return known }
        side = reported
        disagreeing = 0
        return reported
    }
}
