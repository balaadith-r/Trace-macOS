import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

@Suite struct AttentionJudgeTests {
    private let ahead = HeadPose(yaw: 0.1, pitch: 0.1, size: 0.2)

    @Test func facingTheScreenCounts() {
        var a = AttentionJudge()
        #expect(a.state == .noFace)
        #expect(a.update(ahead, at: 0) == .looking)
    }

    @Test func glancesAndHiddenFacesAreForgiven() {
        var a = AttentionJudge()
        _ = a.update(ahead, at: 0)
        #expect(a.update(nil, at: 0.8) == .looking)
        #expect(a.update(HeadPose(yaw: 0.9, pitch: 0, size: 0.2), at: 0.9) == .looking)
    }

    @Test func turningAwayStopsCounting() {
        var a = AttentionJudge()
        _ = a.update(ahead, at: 0)
        #expect(a.update(HeadPose(yaw: -0.9, pitch: 0, size: 0.2), at: 1.2) == .lookingAway)
        #expect(a.update(HeadPose(yaw: 0, pitch: 0.8, size: 0.2), at: 1.4) == .lookingAway)
        #expect(a.update(nil, at: 1.6) == .noFace)
        #expect(a.update(ahead, at: 1.8) == .looking)
    }
}

@Suite struct IntentRuleTests {
    private struct Driver {
        var engine = CursorEngine()
        var clock = Clock()
        var cursor = CGPoint(x: 960, y: 540)
        var context = IntentContext()
        var notes: [String] = []
        var clicks = 0

        mutating func hold(_ hand: HandObservation, seconds: Double) {
            for _ in 0..<Int((seconds * 30).rounded()) { frame(hand) }
        }

        mutating func frame(_ hand: HandObservation) {
            let out = engine.update(hands: [hand], aspectRatio: 1, cursor: cursor,
                                    screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080),
                                    context: context, at: clock.next())
            for action in out.actions {
                if case .moveTo(let p) = action { cursor = p }
                if case .click = action { clicks += 1 }
            }
            notes += out.diagnostics.notes
        }

        mutating func squeeze(side: HandSide = .right, palmToCamera: Bool = true) {
            for (ext, seconds) in [(1.0, 0.4), (0.0, 0.2), (1.0, 0.1)] {
                hold(SyntheticHand.make(extension: ext, side: side, palmToCamera: palmToCamera), seconds: seconds)
            }
        }
    }

    @Test(arguments: [HandSide.left, .right])
    func palmDirectionIsMeasuredForBothHands(_ side: HandSide) {
        let palm = SyntheticHand.features(SyntheticHand.make(side: side))
        let back = SyntheticHand.features(SyntheticHand.make(side: side, palmToCamera: false))
        #expect(palm.palmFacing(side: side) > 0.4)
        #expect(back.palmFacing(side: side) < -0.4)
    }

    @Test(arguments: [HandSide.left, .right])
    func squeezeWithPalmTowardTheUserIsIgnored(_ side: HandSide) {
        var d = Driver()
        d.squeeze(side: side, palmToCamera: false)
        #expect(!d.engine.cursorMode)
        d.squeeze(side: side)
        #expect(d.engine.cursorMode)
    }

    @Test func squeezeWhileLookingAwayIsIgnored() {
        var d = Driver()
        d.context.attention = .lookingAway
        d.squeeze()
        #expect(!d.engine.cursorMode)
        #expect(d.notes.contains { $0.hasPrefix("squeeze ignored") })
    }

    @Test func squeezeRightAfterTypingIsIgnored() {
        var d = Driver()
        d.context.sinceTyping = 0.5
        d.squeeze()
        #expect(!d.engine.cursorMode)
    }

    @Test func lookingAwayHoldsTheCursorThenTurnsOff() {
        var d = Driver()
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 0.8)
        d.context.attention = .lookingAway
        let before = d.cursor
        for i in 0..<30 { d.frame(SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.005, y: 0.5))) }
        #expect(d.cursor == before)
        #expect(d.engine.cursorMode)
        d.hold(SyntheticHand.make(), seconds: 1.5)
        #expect(!d.engine.cursorMode)
        #expect(d.clicks == 0)
    }

    @Test func turningThePalmAwayTurnsOff() {
        var d = Driver()
        d.squeeze()
        d.hold(SyntheticHand.make(palmToCamera: false), seconds: 2.5)
        #expect(!d.engine.cursorMode)
    }

    @Test func aBriefWrongSideLabelIsIgnored() {
        // The tracker calls the right hand "left" for 4 frames, mid-cursor-mode.
        var d = Driver()
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 0.8)
        var mislabeled = SyntheticHand.make()
        mislabeled.chirality = .left
        d.hold(mislabeled, seconds: 0.13)
        var steady = SideMemory()
        _ = steady.steadySide(.right, center: .zero, scale: 1, at: 0)
        #expect(steady.steadySide(.left, center: .zero, scale: 1, at: 0.03) == .right)
        #expect(d.engine.cursorMode)
    }
}

@Suite struct SteadyPointerTests {
    /// Repeatable noise, like the tracker's on a still hand (~0.01 palm lengths).
    private struct Noise {
        var state: UInt64 = 42
        mutating func next(_ size: Double) -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return (Double(state >> 40) / Double(1 << 24) * 2 - 1) * size
        }
    }

    @Test func jitterOnAStillHandDoesNotMove() {
        var s = SteadyPointer(), noise = Noise(), clock = Clock()
        var outputs: [Vec2] = []
        for _ in 0..<300 { outputs.append(s.update(Vec2(x: noise.next(0.008), y: noise.next(0.008)), scale: 1, at: clock.next())) }
        #expect(outputs.allSatisfy { $0 == outputs[0] })
    }

    @Test(arguments: [0.1, 0.5, 2.0])
    func realMovementArrivesInFull(_ speed: Double) {
        // Palm lengths per second, for 1 s, then a stop. Slow aiming included.
        var s = SteadyPointer(), clock = Clock()
        var out = Vec2.zero
        for i in 0...60 { out = s.update(Vec2(x: speed * min(Double(i), 30) / 30, y: 0), scale: 1, at: clock.next()) }
        #expect(abs(out.x - speed) < 0.02 + speed * 0.1)
    }
}

@Suite struct TrackingGlitchTests {
    @Test func oneJumpedFrameDoesNotMoveThePointer() {
        var m = HandMotion(), clock = Clock()
        var out = HandMotion.Output(pointer: .zero)
        let still = SyntheticHand.features(SyntheticHand.make())
        for _ in 0..<5 { out = m.update(still, at: clock.next()) }
        let before = out.pointer
        out = m.update(SyntheticHand.features(SyntheticHand.make(center: CGPoint(x: 0.53, y: 0.5))), at: clock.next())
        #expect(!out.trusted)
        #expect(out.pointer == before)
        out = m.update(still, at: clock.next())
        #expect((out.pointer - before).length < 0.002)
    }

    @Test func distortedPalmIsSkipped() {
        var m = HandMotion(), clock = Clock()
        let still = SyntheticHand.features(SyntheticHand.make())
        _ = m.update(still, at: clock.next())
        var bent = still
        bent.knuckles[.little] = bent.knuckles[.little]! + Vec2(x: 0.03, y: 0.02)
        #expect(!m.update(bent, at: clock.next()).trusted)
    }
}
