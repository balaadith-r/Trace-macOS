import CoreGraphics
@testable import TraceCore

/// Builds fake hands with known geometry for tests (aspect ratio 1).
enum SyntheticHand {
    /// - extension: 0 = tight fist (tips at the palm center), 1 = fingers straight.
    /// - indexShift / middleShift: extra fingertip displacement (normalized units), e.g. a tap.
    static func make(center: CGPoint = CGPoint(x: 0.5, y: 0.5), size: Double = 0.1,
                     extension ext: Double = 1.0,
                     indexShift: Vec2 = .zero, middleShift: Vec2 = .zero,
                     side: HandSide = .right, confidence: Double = 0.9) -> HandObservation {
        let cx = Double(center.x), cy = Double(center.y)
        let wrist = Vec2(x: cx, y: cy - 0.6 * size)
        let knuckleX: [Finger: Double] = [.index: -0.3, .middle: -0.1, .ring: 0.1, .little: 0.3]
        var knuckles: [Finger: Vec2] = [:]
        for (f, dx) in knuckleX { knuckles[f] = Vec2(x: cx + dx * size, y: cy + 0.4 * size) }
        let palm = ([wrist] + Finger.allCases.map { knuckles[$0]! }).reduce(.zero, +) / 5

        var joints: [HandJoint: JointPoint] = [:]
        func put(_ j: HandJoint, _ v: Vec2) {
            joints[j] = JointPoint(location: NormalizedPoint(x: v.x, y: v.y), confidence: confidence)
        }
        put(.wrist, wrist)
        let pips: [Finger: (HandJoint, HandJoint)] = [
            .index: (.indexPIP, .indexDIP), .middle: (.middlePIP, .middleDIP),
            .ring: (.ringPIP, .ringDIP), .little: (.littlePIP, .littleDIP),
        ]
        for f in Finger.allCases {
            let k = knuckles[f]!
            let straight = k + Vec2(x: 0, y: 0.9 * size)
            var tip = palm + (straight - palm) * ext
            if f == .index { tip = tip + indexShift }
            if f == .middle { tip = tip + middleShift }
            put(f.mcp, k)
            put(pips[f]!.0, k + (tip - k) * 0.4)
            put(pips[f]!.1, k + (tip - k) * 0.7)
            put(f.tip, tip)
        }
        put(.thumbCMC, wrist + Vec2(x: -0.3 * size, y: 0.2 * size))
        put(.thumbMP, wrist + Vec2(x: -0.5 * size, y: 0.4 * size))
        put(.thumbIP, wrist + Vec2(x: -0.6 * size, y: 0.6 * size))
        put(.thumbTip, wrist + Vec2(x: -0.65 * size, y: 0.8 * size))
        return HandObservation(chirality: side, joints: joints)
    }

    static func features(_ hand: HandObservation) -> HandPoseFeatures {
        HandPoseFeatures(hand: hand, aspectRatio: 1)!
    }
}

/// Feeds frames at 30 fps.
struct Clock {
    var t = 0.0
    mutating func next() -> Double { t += 1.0 / 30; return t }
}
