import CoreGraphics
import Testing
@testable import TraceCore

@Suite struct HandPoseFeaturesTests {
    @Test func openHandHasHighCurlFistHasLow() {
        let open = SyntheticHand.features(SyntheticHand.make(extension: 1))
        let fist = SyntheticHand.features(SyntheticHand.make(extension: 0))
        #expect(open.meanCurl > 1.0)
        #expect(fist.maxCurl < 0.1)
    }

    @Test func curlDoesNotDependOnDistanceFromCamera() {
        let near = SyntheticHand.features(SyntheticHand.make(size: 0.2))
        let far = SyntheticHand.features(SyntheticHand.make(size: 0.05))
        #expect(abs(near.meanCurl - far.meanCurl) < 1e-9)
    }

    @Test func offsetIgnoresWholeHandMovement() {
        let a = SyntheticHand.features(SyntheticHand.make(center: CGPoint(x: 0.3, y: 0.4)))
        let b = SyntheticHand.features(SyntheticHand.make(center: CGPoint(x: 0.7, y: 0.6)))
        #expect((a.offset(.index) - b.offset(.index)).length < 1e-9)
    }

    @Test func missingFingertipGivesNoFeatures() {
        var hand = SyntheticHand.make()
        hand.joints[.ringTip] = nil
        #expect(HandPoseFeatures(hand: hand, aspectRatio: 1) == nil)
    }
}

@Suite struct OneEuroFilterTests {
    @Test func constantInputStaysConstant() {
        var f = OneEuroFilter(minCutoff: 1, beta: 0)
        var clock = Clock()
        for _ in 0..<30 { #expect(abs(f.filter(5, at: clock.next()) - 5) < 1e-9) }
    }

    @Test func smoothsJitter() {
        var f = OneEuroFilter(minCutoff: 1, beta: 0)
        var clock = Clock()
        var outputs: [Double] = []
        for i in 0..<60 { outputs.append(f.filter(i.isMultiple(of: 2) ? 1 : -1, at: clock.next())) }
        let tail = outputs.suffix(20)
        #expect(tail.allSatisfy { abs($0) < 0.5 })   // raw input swings ±1
    }

    @Test func ignoresOutOfOrderTimestamps() {
        var f = OneEuroFilter()
        _ = f.filter(1, at: 1.0)
        #expect(f.filter(100, at: 0.5) == 1)
    }
}

@Suite struct SqueezeDetectorTests {
    private func run(_ steps: [(extension: Double, seconds: Double)]) -> Int {
        var d = SqueezeDetector()
        var clock = Clock()
        var count = 0
        for step in steps {
            let f = SyntheticHand.features(SyntheticHand.make(extension: step.extension))
            for _ in 0..<Int((step.seconds * 30).rounded()) where d.update(f, at: clock.next()) { count += 1 }
        }
        return count
    }

    @Test func quickSqueezeToggles() {
        #expect(run([(1, 0.4), (0, 0.2), (1, 0.4)]) == 1)
    }

    @Test func relaxedHandCountsAsOpen() {
        #expect(run([(0.6, 0.4), (0, 0.2), (0.6, 0.4)]) == 1)
    }

    @Test func heldFistDoesNotToggle() {
        #expect(run([(1, 0.4), (0, 1.0), (1, 0.4)]) == 0)
    }

    @Test func halfCloseDoesNotToggle() {
        #expect(run([(1, 0.4), (0.6, 0.2), (1, 0.4)]) == 0)
    }

    @Test func slowlyClosingAndOpeningDoesNotToggle() {
        let closing = (0...10).map { (1 - Double($0) / 10, 0.12) }
        #expect(run([(1, 0.4)] + closing + closing.reversed() + [(1, 0.4)]) == 0)
    }

    /// The owner's small squeezes: fingers already half closed, only the joints fold in.
    @Test func smallSqueezeFromAHalfClosedHandCounts() {
        #expect(run([(0.45, 0.4), (0, 0.15), (0.45, 0.4)]) == 1)
    }

    @Test func mustBeOpenFirst() {
        #expect(run([(0, 0.3), (1, 0.4)]) == 0)
    }

    @Test func cooldownBlocksImmediateRepeat() {
        #expect(run([(1, 0.3), (0, 0.15), (1, 0.2), (0, 0.15), (1, 0.4)]) == 1)
    }

    @Test func twoSqueezesWithPauseBothCount() {
        #expect(run([(1, 0.3), (0, 0.15), (1, 1.2), (0, 0.15), (1, 0.4)]) == 2)
    }

    @Test func losingTheHandResets() {
        var d = SqueezeDetector()
        var clock = Clock()
        let open = SyntheticHand.features(SyntheticHand.make(extension: 1))
        for _ in 0..<10 { _ = d.update(open, at: clock.next()) }
        _ = d.update(nil, at: clock.next())
        #expect(d.phase == .waitingForOpen)
    }
}

@Suite struct TapDetectorTests {
    /// Steady open hand, then `shift` applied for `frames` frames, then steady again.
    private func run(index: Vec2, middle: Vec2 = .zero, frames: Int,
                     moveHand: Bool = false) -> (taps: [TapDetector.Tap], rejections: [TapDetector.Rejection]) {
        var d = TapDetector()
        var clock = Clock()
        var taps: [TapDetector.Tap] = []
        var rejections: [TapDetector.Rejection] = []
        func feed(_ hand: HandObservation) {
            let out = d.update(SyntheticHand.features(hand), at: clock.next())
            if let t = out.tap { taps.append(t) }
            if let r = out.rejection { rejections.append(r.reason) }
        }
        for _ in 0..<15 { feed(SyntheticHand.make()) }
        for i in 0..<frames {
            let center = moveHand ? CGPoint(x: 0.5 + Double(i) * 0.02, y: 0.5) : CGPoint(x: 0.5, y: 0.5)
            feed(SyntheticHand.make(center: center, indexShift: index, middleShift: middle))
        }
        for _ in 0..<15 { feed(SyntheticHand.make()) }
        return (taps, rejections)
    }

    @Test func quickIndexFlickIsLeftTap() {
        let r = run(index: Vec2(x: 0, y: -0.03), frames: 3)    // 0.3 palm lengths, 100 ms
        #expect(r.taps.count == 1)
        #expect(r.taps.first?.kind == .index)
    }

    @Test func indexAndMiddleTogetherIsTwoFingerTap() {
        let r = run(index: Vec2(x: 0, y: -0.03), middle: Vec2(x: 0, y: -0.03), frames: 3)
        #expect(r.taps.first?.kind == .indexAndMiddle)
    }

    /// The middle finger is still out after a right click, and a left tap drags it along.
    @Test func middleFingerDraggedAlongIsStillALeftTap() {
        let r = run(index: Vec2(x: 0, y: -0.027), middle: Vec2(x: 0, y: -0.012), frames: 3)   // 30 % and 13 %
        #expect(r.taps.first?.kind == .index)
    }

    @Test func slowBendIsNotATap() {
        let r = run(index: Vec2(x: 0, y: -0.03), frames: 30)   // held 1 s
        #expect(r.taps.isEmpty)
        #expect(r.rejections.contains(.tooSlow))
    }

    @Test func smallTwitchIsNotATap() {
        let r = run(index: Vec2(x: 0, y: -0.009), frames: 3)   // 10 % shorter: past onset, below peak
        #expect(r.taps.isEmpty)
        #expect(r.rejections.contains(.tooSmall))
    }

    @Test func middleFingerAloneIsNotATap() {
        let r = run(index: .zero, middle: Vec2(x: 0, y: -0.03), frames: 3)
        #expect(r.taps.isEmpty)
    }

    @Test func gradualBendNeverStartsATap() {
        // The finger slowly shortens by 40 % over 1.5 s: the reference follows it.
        var d = TapDetector()
        var clock = Clock()
        var events = 0
        for i in 0..<45 {
            let out = d.update(SyntheticHand.features(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.036 * Double(i) / 45))),
                               at: clock.next())
            if out.inProgress || out.tap != nil || out.rejection != nil { events += 1 }
        }
        #expect(events == 0)
    }

    @Test func curledFingerCannotTap() {
        // Index curled (short): a further drop isn't a tap.
        var d = TapDetector()
        var clock = Clock()
        var taps = 0
        let curled = Vec2(x: 0, y: -0.07)   // 0.9 → 0.2 palm lengths
        for _ in 0..<15 { _ = d.update(SyntheticHand.features(SyntheticHand.make(indexShift: curled)), at: clock.next()) }
        for _ in 0..<3 {
            if d.update(SyntheticHand.features(SyntheticHand.make(indexShift: curled + Vec2(x: 0, y: -0.01))), at: clock.next()).tap != nil { taps += 1 }
        }
        for _ in 0..<10 { if d.update(SyntheticHand.features(SyntheticHand.make(indexShift: curled)), at: clock.next()).tap != nil { taps += 1 } }
        #expect(taps == 0)
    }


    @Test func movingWholeHandIsNotATap() {
        // Fingers keep their shape while the hand slides: relative offsets don't change.
        let r = run(index: .zero, frames: 10, moveHand: true)
        #expect(r.taps.isEmpty)
        #expect(r.rejections.isEmpty)
    }

    @Test func tapWhileHandMovesTooMuchIsRejected() {
        let r = run(index: Vec2(x: 0, y: -0.03), frames: 4, moveHand: true)
        #expect(r.taps.isEmpty)
        #expect(r.rejections.contains(.handMoved))
    }
}
