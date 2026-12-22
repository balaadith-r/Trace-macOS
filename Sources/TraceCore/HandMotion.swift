import Foundation

/// Splits fingertip movement into two parts:
/// - **carried**: the hand moves or pivots at the wrist and the finger goes along,
///   locked in place. This moves the cursor.
/// - **finger-only**: the finger moves relative to the hand (a tap, a flick).
///   This is ignored, unless it's very slow, which allows fine adjustments.
///
/// The output is a virtual pointer that starts at the fingertip and only
/// follows the movement that counts, so clicking no longer looks like moving.
public struct HandMotion: Sendable {
    public struct Config: Sendable, Equatable {
        /// Finger-only speeds in palm lengths per second. At or under `slowFinger`
        /// it counts fully, fading to nothing at `fastFinger`.
        public var slowFinger = 0.15
        public var fastFinger = 0.4
        /// The finger counts as unlocked, and the cursor holds still, when it moves
        /// faster than this *and* faster than the hand carries it.
        public var unlockSpeed = 0.9
        /// After a fast finger movement, the measured speed decays with this time
        /// constant (s), so a tap's slow return doesn't nudge the cursor.
        public var speedMemory = 0.12
        /// Smoothing for the speed estimates (Hz). Speeds only, adds no cursor lag.
        public var speedCutoff = 4.0
        /// A longer gap between trusted frames starts over.
        public var maxGap = 0.14
        /// A palm is solid: wrist and knuckles move together. If they shift against
        /// each other by more than this (palm lengths) in one step, the tracker
        /// slipped, and the frame is skipped.
        public var maxDistortion = 0.05
        /// A hand can't change speed by more than this (palm lengths/s) between two
        /// frames. A bigger jump only counts if the next frame confirms it.
        public var maxSpeedJump = 2.5

        public init() {}
    }

    public struct Output: Sendable, Equatable {
        /// The virtual pointer (aspect-corrected image units).
        public var pointer: Vec2
        /// Smoothed speeds, palm lengths per second.
        public var carrySpeed = 0.0
        public var fingerSpeed = 0.0
        /// False while the finger is moving on its own.
        public var locked = true
        /// False if this frame looked like a tracking error and was skipped.
        public var trusted = true
    }

    public var config: Config
    private var pointer: Vec2?
    private var previous: (palm: [Vec2], center: Vec2, tip: Vec2, time: Double)?
    private var carryVelocity = Vec2.zero
    private var fingerVelocity = Vec2.zero
    private var fingerSpeedHeld = 0.0
    private var unconfirmedJump = false
    private var lastOutput: Output?

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        pointer = nil
        previous = nil
        carryVelocity = .zero
        fingerVelocity = .zero
        fingerSpeedHeld = 0
        unconfirmedJump = false
        lastOutput = nil
    }

    public mutating func update(_ features: HandPoseFeatures, at t: Double) -> Output {
        let palm = [features.wrist] + Finger.allCases.map { features.knuckles[$0] ?? features.palmCenter }
        let tip = features.tips[.index] ?? features.palmCenter
        guard let last = previous, let current = pointer, t > last.time, t - last.time <= config.maxGap else {
            reset()
            pointer = tip
            previous = (palm, features.palmCenter, tip, t)
            let out = Output(pointer: tip)
            lastOutput = out
            return out
        }
        let dt = t - last.time

        // Where the fingertip would be now if it were rigidly attached to the palm.
        let turn = Self.rotation(from: last.palm, around: last.center, to: palm, around: features.palmCenter)
        let arm = last.tip - last.center
        let turned = Vec2(x: turn.cos * arm.x - turn.sin * arm.y, y: turn.sin * arm.x + turn.cos * arm.y)
        let carried = (features.palmCenter + turned) - last.tip
        let fingerOnly = (tip - last.tip) - carried

        // Is this frame believable? If not, wait: the next trusted frame is compared
        // with the last trusted one, so real movement isn't lost.
        let distortion = Self.distortion(from: last.palm, around: last.center, to: palm,
                                         around: features.palmCenter, turn: turn) / features.scale
        let jump = (carried / features.scale / dt - carryVelocity).length > config.maxSpeedJump
        if distortion > config.maxDistortion || (jump && !unconfirmedJump) {
            unconfirmedJump = jump
            var held = lastOutput ?? Output(pointer: current)
            held.trusted = false
            return held
        }
        unconfirmedJump = false
        previous = (palm, features.palmCenter, tip, t)

        // Velocities are smoothed as vectors, so tracking jitter cancels out.
        let a = 1 / (1 + 1 / (2 * Double.pi * config.speedCutoff * dt))
        carryVelocity = carryVelocity + (carried / features.scale / dt - carryVelocity) * a
        fingerVelocity = fingerVelocity + (fingerOnly / features.scale / dt - fingerVelocity) * a
        fingerSpeedHeld = max(fingerVelocity.length, fingerSpeedHeld * exp(-dt / config.speedMemory))

        let carrySpeed = carryVelocity.length
        let locked = !(fingerSpeedHeld > config.unlockSpeed && fingerSpeedHeld > carrySpeed)
        var next = current
        if locked { next = next + carried + fingerOnly * fingerWeight(fingerSpeedHeld) }
        pointer = next
        let out = Output(pointer: next, carrySpeed: carrySpeed, fingerSpeed: fingerSpeedHeld, locked: locked)
        lastOutput = out
        return out
    }

    /// 1 for slow finger movement, fading smoothly to 0 for fast.
    public func fingerWeight(_ speed: Double) -> Double {
        let span = config.fastFinger - config.slowFinger
        guard span > 0 else { return speed <= config.slowFinger ? 1 : 0 }
        let x = min(max((speed - config.slowFinger) / span, 0), 1)
        return 1 - x * x * (3 - 2 * x)
    }

    /// How far the points are from having moved as one solid piece (RMS).
    private static func distortion(from a: [Vec2], around ca: Vec2, to b: [Vec2], around cb: Vec2,
                                   turn: (cos: Double, sin: Double)) -> Double {
        let sum = zip(a, b).reduce(0.0) { total, pair in
            let u = pair.0 - ca
            let expected = cb + Vec2(x: turn.cos * u.x - turn.sin * u.y, y: turn.sin * u.x + turn.cos * u.y)
            let miss = (pair.1 - expected).length
            return total + miss * miss
        }
        return (sum / Double(a.count)).squareRoot()
    }

    /// Best-fit rotation (least squares) between two sets of matching points.
    private static func rotation(from a: [Vec2], around ca: Vec2,
                                 to b: [Vec2], around cb: Vec2) -> (cos: Double, sin: Double) {
        var dot = 0.0, cross = 0.0
        for (p, q) in zip(a, b) {
            let u = p - ca, v = q - cb
            dot += u.x * v.x + u.y * v.y
            cross += u.x * v.y - u.y * v.x
        }
        let n = (dot * dot + cross * cross).squareRoot()
        return n > 0 ? (dot / n, cross / n) : (1, 0)
    }
}
