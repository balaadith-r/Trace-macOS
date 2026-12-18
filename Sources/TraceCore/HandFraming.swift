import CoreGraphics

/// Is the hand fully in the camera's view?
public enum HandFraming {
    /// Bounding box of the hand's confident joints, in normalized coordinates
    /// (bottom-left origin). Nil if no joint is confident enough.
    public static func boundingBox(
        of hand: HandObservation,
        minConfidence: Double = HandObservation.defaultMinConfidence
    ) -> CGRect? {
        let points = HandJoint.allCases.compactMap { hand.point($0, minConfidence: minConfidence) }
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    /// True when any confident joint is within `margin` of an image edge,
    /// meaning the hand is probably partly cut off. When leaning back, the hand
    /// tends to sit at the bottom edge, so this is the key M1 warning.
    public static func isNearEdge(
        _ hand: HandObservation,
        margin: Double = 0.04,
        minConfidence: Double = HandObservation.defaultMinConfidence
    ) -> Bool {
        HandJoint.allCases.contains { joint in
            guard let p = hand.point(joint, minConfidence: minConfidence) else { return false }
            return p.x < margin || p.x > 1 - margin || p.y < margin || p.y > 1 - margin
        }
    }
}
