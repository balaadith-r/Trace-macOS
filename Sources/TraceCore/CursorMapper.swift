import CoreGraphics

/// Turns fingertip movement into cursor movement, trackpad-style: small hand
/// movements nudge the cursor, faster movements cover more ground.
public struct CursorMapper: Sendable {
    public struct Config: Sendable, Equatable {
        /// User-facing multiplier (Settings / debug slider).
        public var sensitivity = 1.0
        /// Pixels per palm length of fingertip travel, at slow speed.
        public var baseGain = 900.0
        /// Extra multiplier reached at fast speed.
        public var maxBoost = 4.0
        /// Speeds (palm lengths per second) where acceleration starts and maxes out.
        public var slowSpeed = 0.15
        public var fastSpeed = 1.5
        /// Gain at a standstill, rising to 1 at `slowSpeed`: calms hand tremor and
        /// makes fine aiming more precise.
        public var restGain = 0.4

        public init() {}
    }

    public var config: Config
    private var lastTip: Vec2?
    private var lastTime: Double?

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        lastTip = nil
        lastTime = nil
    }

    /// Screen-pixel movement for the fingertip's new position.
    /// The camera faces the user, so left and right are swapped in the image
    /// (x is flipped). Up is still up in the image, but screen y grows
    /// downward, so y is flipped too.
    /// - Parameter handSpeed: the hand's real speed (palm lengths/s), for the
    ///   acceleration. Nil = work it out from `tip`.
    public mutating func delta(tip: Vec2, scale: Double, handSpeed: Double? = nil, at time: Double) -> CGVector {
        defer {
            lastTip = tip
            lastTime = time
        }
        guard let previous = lastTip, let previousTime = lastTime, time > previousTime, scale > 0 else {
            return .zero
        }
        let move = (tip - previous) / scale          // palm lengths
        let speed = handSpeed ?? move.length / (time - previousTime)
        let gain = config.baseGain * config.sensitivity * boost(for: speed)
        return CGVector(dx: -move.x * gain, dy: -move.y * gain)
    }

    /// `restGain` at a standstill, 1 at `slowSpeed`, rising smoothly to `maxBoost` at fast speeds.
    public func boost(for speed: Double) -> Double {
        if speed < config.slowSpeed, config.slowSpeed > 0 {
            return config.restGain + (1 - config.restGain) * max(speed, 0) / config.slowSpeed
        }
        let span = config.fastSpeed - config.slowSpeed
        guard span > 0 else { return 1 }
        let t = min(max((speed - config.slowSpeed) / span, 0), 1)
        let smooth = t * t * (3 - 2 * t)
        return 1 + (config.maxBoost - 1) * smooth
    }
}

/// Recent cursor positions, so a click can snap back to where the cursor was
/// just before the finger started tapping.
public struct CursorHistory: Sendable {
    public let capacity: Int
    private var entries: [(time: Double, point: CGPoint)] = []

    public init(capacity: Int = 45) {
        self.capacity = capacity
    }

    public mutating func record(_ point: CGPoint, at time: Double) {
        entries.append((time, point))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    /// The latest recorded position at or before `time` (the oldest one if all are later).
    public func position(at time: Double) -> CGPoint? {
        entries.last(where: { $0.time <= time })?.point ?? entries.first?.point
    }

    public mutating func reset() {
        entries.removeAll()
    }
}
