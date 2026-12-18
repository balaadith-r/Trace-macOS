import CoreGraphics
import Testing
@testable import TraceCore

@Suite struct VideoGeometryTests {
    @Test func pillarboxesWideContainer() {
        // 4:3 video in a 16:9-ish container → bars left and right.
        let r = VideoGeometry.aspectFitRect(content: CGSize(width: 640, height: 480),
                                            in: CGSize(width: 1000, height: 480))
        #expect(r == CGRect(x: 180, y: 0, width: 640, height: 480))
    }

    @Test func letterboxesTallContainer() {
        let r = VideoGeometry.aspectFitRect(content: CGSize(width: 1920, height: 1080),
                                            in: CGSize(width: 960, height: 1000))
        #expect(r == CGRect(x: 0, y: 230, width: 960, height: 540))
    }

    @Test func zeroSizesGiveZeroRect() {
        #expect(VideoGeometry.aspectFitRect(content: .zero, in: CGSize(width: 10, height: 10)) == .zero)
    }

    @Test func flipsYAxisToTopLeftOrigin() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 50)
        let p = VideoGeometry.viewPoint(for: NormalizedPoint(x: 0, y: 1), in: rect, mirrored: false)
        #expect(p == CGPoint(x: 10, y: 20))   // top-left
        let q = VideoGeometry.viewPoint(for: NormalizedPoint(x: 1, y: 0), in: rect, mirrored: false)
        #expect(q == CGPoint(x: 110, y: 70))  // bottom-right
    }

    @Test func mirroringFlipsXOnly() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        let p = VideoGeometry.viewPoint(for: NormalizedPoint(x: 0.25, y: 0.75), in: rect, mirrored: true)
        #expect(p == CGPoint(x: 75, y: 25))
    }
}

@Suite struct HandFramingTests {
    private func hand(_ points: [HandJoint: (Double, Double)], confidence: Double = 0.9) -> HandObservation {
        HandObservation(chirality: .right, joints: points.mapValues {
            JointPoint(location: NormalizedPoint(x: $0.0, y: $0.1), confidence: confidence)
        })
    }

    @Test func centeredHandIsNotNearEdge() {
        let h = hand([.wrist: (0.5, 0.4), .indexTip: (0.55, 0.6)])
        #expect(!HandFraming.isNearEdge(h))
    }

    @Test func handAtBottomEdgeIsFlagged() {
        let h = hand([.wrist: (0.5, 0.01), .indexTip: (0.5, 0.3)])
        #expect(HandFraming.isNearEdge(h))
    }

    @Test func lowConfidenceJointsAreIgnored() {
        var h = hand([.indexTip: (0.5, 0.5)])
        h.joints[.wrist] = JointPoint(location: NormalizedPoint(x: 0.5, y: 0.0), confidence: 0.1)
        #expect(!HandFraming.isNearEdge(h))
    }

    @Test func boundingBoxSpansConfidentJoints() {
        let h = hand([.wrist: (0.2, 0.1), .indexTip: (0.4, 0.5), .littleTip: (0.3, 0.3)])
        let box = HandFraming.boundingBox(of: h)
        #expect(box != nil)
        #expect(abs(box!.minX - 0.2) < 1e-9 && abs(box!.maxX - 0.4) < 1e-9)
        #expect(abs(box!.minY - 0.1) < 1e-9 && abs(box!.maxY - 0.5) < 1e-9)
    }

    @Test func noConfidentJointsMeansNoBox() {
        #expect(HandFraming.boundingBox(of: hand([.wrist: (0.5, 0.5)], confidence: 0.1)) == nil)
    }
}

@Suite struct HandModelTests {
    @Test func skeletonHasTwentyThreeBonesUsingEveryJoint() {
        // 5 fingers × 4 bones + 3 knuckle links.
        #expect(HandSkeleton.bones.count == 23)
        let used = Set(HandSkeleton.bones.flatMap { [$0.from, $0.to] })
        #expect(used == Set(HandJoint.allCases))
    }

    @Test func pointRespectsConfidenceThreshold() {
        let h = HandObservation(chirality: .left, joints: [
            .wrist: JointPoint(location: NormalizedPoint(x: 0.1, y: 0.2), confidence: 0.2),
        ])
        #expect(h.point(.wrist) == nil)
        #expect(h.point(.wrist, minConfidence: 0.1) == NormalizedPoint(x: 0.1, y: 0.2))
        #expect(h.point(.indexTip) == nil)
    }

    @Test func averageConfidence() {
        let h = HandObservation(chirality: .left, joints: [
            .wrist: JointPoint(location: NormalizedPoint(x: 0, y: 0), confidence: 0.4),
            .indexTip: JointPoint(location: NormalizedPoint(x: 0, y: 0), confidence: 0.8),
        ])
        #expect(abs(h.averageConfidence - 0.6) < 1e-9)
        #expect(HandObservation(chirality: .unknown, joints: [:]).averageConfidence == 0)
    }
}
