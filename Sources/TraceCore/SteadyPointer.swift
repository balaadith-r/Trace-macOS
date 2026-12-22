import Foundation

/// Decides whether pointer movement is real or just tracking noise.
///
/// Noise wanders back and forth and ends up where it started; a real move goes
/// somewhere. Measured on the owner's takes (2026-12-21), only 11–26 % of a still
/// hand's apparent travel is net movement, against 77–92 % for a real move. So the
/// pointer rests completely still until movement is consistent, then follows it
/// 1:1, including the bit that was needed to be sure.
public struct SteadyPointer: Sendable {
    public struct Config: Sendable, Equatable {
        /// Quick check for normal moves: this far (palm lengths) and this straight
        /// (net ÷ travelled) within the window (s).
        public var window = 0.2
        public var startDistance = 0.027
        public var startStraightness = 0.6
        /// Patient check for slow, careful aiming.
        public var slowWindow = 0.6
        public var slowDistance = 0.04
        public var slowStraightness = 0.55
        /// Back to rest when the quick window covers less than this…
        public var stopDistance = 0.004
        /// …or is this wobbly and still short.
        public var stopStraightness = 0.2
        /// The movement that proved it's real is added over about this long (s).
        public var catchUp = 0.15

        public init() {}
    }

    public var config: Config
    public private(set) var moving = false
    private var history: [(time: Double, point: Vec2)] = []
    private var output: Vec2?
    private var backlog = Vec2.zero

    public init(config: Config = Config()) {
        self.config = config
    }

    public mutating func reset() {
        moving = false
        history.removeAll()
        output = nil
        backlog = .zero
    }

    /// - Parameter scale: palm length, in the same units as `point`.
    public mutating func update(_ point: Vec2, scale: Double, at t: Double) -> Vec2 {
        guard let last = history.last, var out = output, t > last.time, scale > 0 else {
            reset()
            history = [(t, point)]
            output = point
            return point
        }
        history.append((t, point))
        if let keep = history.firstIndex(where: { $0.time >= t - config.slowWindow }), keep > 0 {
            history.removeFirst(keep)
        }

        let quick = progress(over: config.window, at: t, scale: scale)
        if moving {
            if quick.net < config.stopDistance
                || (quick.net < config.startDistance && quick.straightness < config.stopStraightness) {
                moving = false
                backlog = .zero
                history = [(t, point)]      // what's been followed must not count again
            }
        } else {
            let slow = progress(over: config.slowWindow, at: t, scale: scale)
            if quick.net >= config.startDistance && quick.straightness >= config.startStraightness {
                moving = true
                backlog = quick.vector
            } else if slow.net >= config.slowDistance && slow.straightness >= config.slowStraightness {
                moving = true
                backlog = slow.vector
            }
            if moving { backlog = backlog - (point - last.point) }   // this frame's step is added below
        }

        if moving {
            let share = 1 - exp(-(t - last.time) / config.catchUp)
            out = out + (point - last.point) + backlog * share
            backlog = backlog * (1 - share)
        }
        output = out
        return out
    }

    private func progress(over window: Double, at t: Double, scale: Double)
        -> (vector: Vec2, net: Double, straightness: Double) {
        let part = history.filter { $0.time >= t - window - 1e-6 }
        guard let first = part.first, let last = part.last, part.count > 1 else { return (.zero, 0, 0) }
        let vector = last.point - first.point
        let travelled = zip(part, part.dropFirst()).reduce(0) { $0 + ($1.1.point - $1.0.point).length }
        return (vector, vector.length / scale, travelled > 0 ? vector.length / travelled : 0)
    }
}
