import Foundation

/// 2D vector in **aspect-corrected image units**: x is multiplied by the
/// image's width/height ratio so distances are the same in both directions.
public struct Vec2: Sendable, Equatable, Codable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Vec2(x: 0, y: 0)
    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x + b.x, y: a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(x: a.x - b.x, y: a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(x: a.x * k, y: a.y * k) }
    public static func / (a: Vec2, k: Double) -> Vec2 { Vec2(x: a.x / k, y: a.y / k) }
    public var length: Double { (x * x + y * y).squareRoot() }
}

public enum Finger: String, CaseIterable, Sendable, Codable {
    case index, middle, ring, little

    public var mcp: HandJoint {
        switch self {
        case .index: return .indexMCP
        case .middle: return .middleMCP
        case .ring: return .ringMCP
        case .little: return .littleMCP
        }
    }

    /// The middle joint (PIP).
    public var middle: HandJoint {
        switch self {
        case .index: return .indexPIP
        case .middle: return .middlePIP
        case .ring: return .ringPIP
        case .little: return .littlePIP
        }
    }

    public var tip: HandJoint {
        switch self {
        case .index: return .indexTip
        case .middle: return .middleTip
        case .ring: return .ringTip
        case .little: return .littleTip
        }
    }
}

/// Size-independent measurements of one hand, used by the gesture detectors.
/// Distances are divided by `scale` (wrist → middle knuckle, roughly the palm
/// length), so they don't change with distance from the camera.
public struct HandPoseFeatures: Sendable, Equatable {
    public var scale: Double
    public var wrist: Vec2
    public var palmCenter: Vec2
    public var tips: [Finger: Vec2]
    public var knuckles: [Finger: Vec2]
    /// Middle joints. Some may be missing.
    public var middles: [Finger: Vec2]

    public init(scale: Double, wrist: Vec2, palmCenter: Vec2, tips: [Finger: Vec2], knuckles: [Finger: Vec2],
                middles: [Finger: Vec2] = [:]) {
        self.middles = middles
        self.scale = scale
        self.wrist = wrist
        self.palmCenter = palmCenter
        self.tips = tips
        self.knuckles = knuckles
    }

    /// Low threshold on purpose: curled fingers in a fist are partly hidden and
    /// Vision reports them with low confidence, but their positions are still usable.
    public static let defaultMinConfidence = 0.1

    /// Nil if the wrist, a knuckle or a fingertip is missing.
    public init?(hand: HandObservation, aspectRatio: Double, minConfidence: Double = defaultMinConfidence) {
        func v(_ joint: HandJoint) -> Vec2? {
            hand.point(joint, minConfidence: minConfidence).map { Vec2(x: $0.x * aspectRatio, y: $0.y) }
        }
        guard let wrist = v(.wrist), let middleKnuckle = v(.middleMCP) else { return nil }
        var tips: [Finger: Vec2] = [:]
        var knuckles: [Finger: Vec2] = [:]
        for finger in Finger.allCases {
            guard let tip = v(finger.tip), let knuckle = v(finger.mcp) else { return nil }
            tips[finger] = tip
            knuckles[finger] = knuckle
        }
        let scale = (middleKnuckle - wrist).length
        guard scale > 1e-4 else { return nil }

        let palmPoints = [wrist] + Finger.allCases.compactMap { knuckles[$0] }
        let palmCenter = palmPoints.reduce(Vec2.zero, +) / Double(palmPoints.count)
        self.init(scale: scale, wrist: wrist, palmCenter: palmCenter, tips: tips, knuckles: knuckles,
                  middles: Dictionary(uniqueKeysWithValues: Finger.allCases.compactMap { f in v(f.middle).map { (f, $0) } }))
    }

    /// Which side of the hand the camera sees: about +0.6 with the palm toward the
    /// camera, 0 edge-on, about -0.6 with the back of the hand toward it.
    /// Works because index → little runs the other way round when the hand is turned.
    public func palmFacing(side: HandSide) -> Double {
        guard let index = knuckles[.index], let little = knuckles[.little] else { return 0 }
        let a = index - wrist, b = little - wrist
        let turn = (a.x * b.y - a.y * b.x) / (scale * scale)
        switch side {
        case .right: return turn
        case .left: return -turn
        case .unknown: return abs(turn)      // can't tell: don't block
        }
    }

    /// Fingertip distance from the palm center, in palm lengths.
    /// About 1.3+ when extended, under ~0.75 when curled into a fist.
    public func curl(_ finger: Finger) -> Double {
        guard let tip = tips[finger] else { return 0 }
        return (tip - palmCenter).length / scale
    }

    /// How far the ring and little finger's middle joints stick out from the palm
    /// center, in palm lengths: the clearest sign of open hand vs. fist.
    public var foldedJointSpread: Double? {
        guard let ring = middles[.ring], let little = middles[.little] else { return nil }
        return ((ring - palmCenter).length + (little - palmCenter).length) / 2 / scale
    }

    public var meanCurl: Double {
        Finger.allCases.map(curl).reduce(0, +) / Double(Finger.allCases.count)
    }

    public var maxCurl: Double {
        Finger.allCases.map(curl).max() ?? 0
    }

    /// Fingertip position relative to its own knuckle, in palm lengths.
    /// Hand-relative, so moving the whole hand doesn't change it; a finger tap does.
    public func offset(_ finger: Finger) -> Vec2 {
        guard let tip = tips[finger], let knuckle = knuckles[finger] else { return .zero }
        return (tip - knuckle) / scale
    }
}
