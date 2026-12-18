import Foundation

/// The 1€ filter (Casiez et al., 2012): smooths jitter when the hand is still,
/// and follows quickly when it moves. `minCutoff` lower = smoother at rest;
/// `beta` higher = less lag during fast movement.
public struct OneEuroFilter: Sendable {
    public var minCutoff: Double
    public var beta: Double
    public var derivativeCutoff: Double

    private var previous: Double?
    private var previousDerivative = 0.0
    private var previousTime: Double?

    public init(minCutoff: Double = 1.0, beta: Double = 0.0, derivativeCutoff: Double = 1.0) {
        self.minCutoff = minCutoff
        self.beta = beta
        self.derivativeCutoff = derivativeCutoff
    }

    private static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * Double.pi * cutoff)
        return 1 / (1 + tau / dt)
    }

    public mutating func filter(_ value: Double, at time: Double) -> Double {
        guard let prev = previous, let prevTime = previousTime else {
            previous = value
            previousTime = time
            return value
        }
        guard time > prevTime else { return prev }

        let dt = time - prevTime
        let derivative = (value - prev) / dt
        let aD = Self.alpha(cutoff: derivativeCutoff, dt: dt)
        let smoothedDerivative = aD * derivative + (1 - aD) * previousDerivative

        let cutoff = minCutoff + beta * abs(smoothedDerivative)
        let a = Self.alpha(cutoff: cutoff, dt: dt)
        let result = a * value + (1 - a) * prev

        previous = result
        previousDerivative = smoothedDerivative
        previousTime = time
        return result
    }

    public mutating func reset() {
        previous = nil
        previousTime = nil
        previousDerivative = 0
    }
}

public struct OneEuroFilter2D: Sendable {
    private var fx: OneEuroFilter
    private var fy: OneEuroFilter

    public init(minCutoff: Double = 1.0, beta: Double = 0.0, derivativeCutoff: Double = 1.0) {
        fx = OneEuroFilter(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff)
        fy = OneEuroFilter(minCutoff: minCutoff, beta: beta, derivativeCutoff: derivativeCutoff)
    }

    public mutating func filter(_ v: Vec2, at time: Double) -> Vec2 {
        Vec2(x: fx.filter(v.x, at: time), y: fy.filter(v.y, at: time))
    }

    public mutating func reset() {
        fx.reset()
        fy.reset()
    }
}
