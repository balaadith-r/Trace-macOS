import Foundation

/// A point in normalized image space (0...1 on both axes).
///
/// Convention (same as Apple Vision): origin at the **bottom-left** of the
/// **unmirrored** camera image. Mirroring for display happens only at draw time.
public struct NormalizedPoint: Sendable, Codable, Equatable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public func distance(to other: NormalizedPoint) -> Double {
        let dx = x - other.x
        let dy = y - other.y
        return (dx * dx + dy * dy).squareRoot()
    }
}

/// The 21 hand keypoints every hand tracker reports.
public enum HandJoint: String, CaseIterable, Sendable, Codable, CodingKeyRepresentable {
    case wrist
    case thumbCMC, thumbMP, thumbIP, thumbTip
    case indexMCP, indexPIP, indexDIP, indexTip
    case middleMCP, middlePIP, middleDIP, middleTip
    case ringMCP, ringPIP, ringDIP, ringTip
    case littleMCP, littlePIP, littleDIP, littleTip
}

public enum HandSide: String, Sendable, Codable, CodingKeyRepresentable {
    case left, right, unknown
}

public struct JointPoint: Sendable, Codable, Equatable {
    public var location: NormalizedPoint
    /// 0...1, as reported by the tracker.
    public var confidence: Double

    public init(location: NormalizedPoint, confidence: Double) {
        self.location = location
        self.confidence = confidence
    }
}

/// One detected hand in one frame. Tracker-independent: Apple Vision today,
/// possibly a Core ML MediaPipe model later (see CLAUDE.md, "swappable interface").
public struct HandObservation: Sendable, Codable, Equatable {
    public var chirality: HandSide
    public var joints: [HandJoint: JointPoint]

    public init(chirality: HandSide, joints: [HandJoint: JointPoint]) {
        self.chirality = chirality
        self.joints = joints
    }

    /// Default threshold below which a joint is treated as not seen.
    public static let defaultMinConfidence = 0.3

    /// The joint's location, or nil if it is missing or below `minConfidence`.
    public func point(_ joint: HandJoint, minConfidence: Double = defaultMinConfidence) -> NormalizedPoint? {
        guard let j = joints[joint], j.confidence >= minConfidence else { return nil }
        return j.location
    }

    /// Mean confidence over the joints the tracker reported (0 if none).
    public var averageConfidence: Double {
        guard !joints.isEmpty else { return 0 }
        return joints.values.reduce(0) { $0 + $1.confidence } / Double(joints.count)
    }
}
