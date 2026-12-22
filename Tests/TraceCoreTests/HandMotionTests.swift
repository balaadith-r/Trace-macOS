import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

@Suite struct HandMotionTests {
    /// Feeds the hands at 30 fps and returns how far the pointer ended up from its start,
    /// in palm lengths, plus the last output.
    private func run(_ hands: [HandPoseFeatures]) -> (travel: Vec2, last: HandMotion.Output) {
        var motion = HandMotion()
        var clock = Clock()
        var first: Vec2?
        var last = HandMotion.Output(pointer: .zero)
        for hand in hands {
            last = motion.update(hand, at: clock.next())
            if first == nil { first = last.pointer }
        }
        return ((last.pointer - first!) / hands[0].scale, last)
    }

    /// Turns the whole hand around the wrist.
    private func pivoted(_ f: HandPoseFeatures, by angle: Double) -> HandPoseFeatures {
        func turn(_ p: Vec2) -> Vec2 {
            let d = p - f.wrist
            return f.wrist + Vec2(x: cos(angle) * d.x - sin(angle) * d.y, y: sin(angle) * d.x + cos(angle) * d.y)
        }
        return HandPoseFeatures(scale: f.scale, wrist: f.wrist, palmCenter: turn(f.palmCenter),
                                tips: f.tips.mapValues(turn), knuckles: f.knuckles.mapValues(turn))
    }

    @Test func wholeHandMovementCountsFully() {
        // 1 palm length (0.1) sideways in one second.
        let r = run((0...30).map { SyntheticHand.features(SyntheticHand.make(center: CGPoint(x: 0.5 + Double($0) * 0.1 / 30, y: 0.5))) })
        #expect(abs(r.travel.x - 1) < 0.01)
        #expect(abs(r.travel.y) < 0.01)
        #expect(r.last.locked)
    }

    @Test func pivotingTheWristCountsFully() {
        let hand = SyntheticHand.features(SyntheticHand.make())
        let end = pivoted(hand, by: 0.4)
        let r = run((0...20).map { pivoted(hand, by: 0.4 * Double($0) / 20) })
        let expected = (end.tips[.index]! - hand.tips[.index]!) / hand.scale
        #expect((r.travel - expected).length < 0.01)
    }

    @Test func fastFingerMovementIsIgnored() {
        // Half a palm length down in 0.1 s, then back: a tap.
        let depths = [0, 0, 0, 0.17, 0.33, 0.5, 0.33, 0.17, 0, 0, 0, 0, 0, 0]
        let r = run(depths.map { SyntheticHand.features(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.1 * $0))) })
        #expect(r.travel.length < 0.03)
    }

    @Test func fingerUnlocksDuringATap() {
        let r = run([0, 0, 0, 0.2, 0.4].map { SyntheticHand.features(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.1 * $0))) })
        #expect(!r.last.locked)
        #expect(r.last.fingerSpeed > r.last.carrySpeed)
    }

    @Test func verySlowFingerMovementStillMovesTheCursor() {
        // 0.1 palm lengths per second for 2 s.
        let r = run((0...60).map { SyntheticHand.features(SyntheticHand.make(indexShift: Vec2(x: 0.01 * Double($0) / 30, y: 0))) })
        #expect(r.travel.x > 0.15)
    }

    @Test func startsOverAfterAGap() {
        var motion = HandMotion()
        _ = motion.update(SyntheticHand.features(SyntheticHand.make()), at: 0)
        let moved = SyntheticHand.features(SyntheticHand.make(center: CGPoint(x: 0.7, y: 0.5)))
        let out = motion.update(moved, at: 0.5)
        #expect(out.pointer == moved.tips[.index])
        #expect(out.carrySpeed == 0)
    }
}
