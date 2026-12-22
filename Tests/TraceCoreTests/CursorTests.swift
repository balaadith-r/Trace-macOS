import CoreGraphics
import Testing
@testable import TraceCore

@Suite struct CursorMapperTests {
    @Test func firstSampleDoesNotMove() {
        var m = CursorMapper()
        #expect(m.delta(tip: Vec2(x: 0.5, y: 0.5), scale: 0.1, at: 0) == .zero)
    }

    @Test func mirrorsBothAxes() {
        var m = CursorMapper()
        _ = m.delta(tip: Vec2(x: 0.5, y: 0.5), scale: 0.1, at: 0)
        // In the unmirrored image the user's rightward/upward move is -x / +y.
        let d = m.delta(tip: Vec2(x: 0.495, y: 0.505), scale: 0.1, at: 1.0 / 30)
        #expect(d.dx > 0)   // cursor right
        #expect(d.dy < 0)   // cursor up (screen y grows downward)
    }

    @Test func fasterMovementCoversMoreGround() {
        func pixels(for distance: Double) -> Double {
            var m = CursorMapper()
            _ = m.delta(tip: Vec2(x: 0.5, y: 0.5), scale: 0.1, at: 0)
            return m.delta(tip: Vec2(x: 0.5 - distance, y: 0.5), scale: 0.1, at: 1.0 / 30).dx
        }
        // Same time step, 10× the distance → more than 10× the pixels (acceleration).
        #expect(pixels(for: 0.01) > 10 * pixels(for: 0.001))
    }

    @Test func boostRange() {
        let m = CursorMapper()
        #expect(m.boost(for: 0) == m.config.restGain)   // calm at rest
        #expect(abs(m.boost(for: m.config.slowSpeed) - 1) < 1e-9)
        #expect(m.boost(for: 100) == m.config.maxBoost)
    }

    @Test func sensitivityScalesLinearly() {
        func pixels(_ sensitivity: Double) -> Double {
            var config = CursorMapper.Config()
            config.sensitivity = sensitivity
            var m = CursorMapper(config: config)
            _ = m.delta(tip: Vec2(x: 0.5, y: 0.5), scale: 0.1, at: 0)
            return m.delta(tip: Vec2(x: 0.49, y: 0.5), scale: 0.1, at: 0.1).dx
        }
        #expect(abs(pixels(2) - 2 * pixels(1)) < 1e-9)
    }
}

@Suite struct CursorHistoryTests {
    @Test func returnsLatestAtOrBefore() {
        var h = CursorHistory()
        h.record(CGPoint(x: 1, y: 1), at: 1)
        h.record(CGPoint(x: 2, y: 2), at: 2)
        h.record(CGPoint(x: 3, y: 3), at: 3)
        #expect(h.position(at: 2.5) == CGPoint(x: 2, y: 2))
        #expect(h.position(at: 0) == CGPoint(x: 1, y: 1))
        #expect(h.position(at: 10) == CGPoint(x: 3, y: 3))
    }

    @Test func dropsOldestBeyondCapacity() {
        var h = CursorHistory(capacity: 2)
        for i in 1...3 { h.record(CGPoint(x: i, y: i), at: Double(i)) }
        #expect(h.position(at: 1) == CGPoint(x: 2, y: 2))
    }
}

@Suite struct CursorEngineTests {
    private let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)

    /// Drives the engine like the app does: the cursor follows every moveTo.
    private struct Driver {
        var engine = CursorEngine()
        var clock = Clock()
        var cursor = CGPoint(x: 960, y: 540)
        var actions: [CursorEngine.Action] = []
        let screen: CGRect

        mutating func frame(_ hands: [HandObservation]) {
            let out = engine.update(hands: hands, aspectRatio: 1, cursor: cursor, screenBounds: screen, at: clock.next())
            for a in out.actions {
                if case .moveTo(let p) = a { cursor = p }
                actions.append(a)
            }
        }

        mutating func hold(_ hand: HandObservation?, seconds: Double) {
            for _ in 0..<Int((seconds * 30).rounded()) { frame(hand.map { [$0] } ?? []) }
        }

        mutating func squeeze() {
            hold(SyntheticHand.make(extension: 1), seconds: 0.4)
            hold(SyntheticHand.make(extension: 0), seconds: 0.2)
            hold(SyntheticHand.make(extension: 1), seconds: 0.1)
        }

        var clicks: [(CursorEngine.MouseButton, CGPoint, Int)] {
            actions.compactMap { if case .click(let b, let p, let c) = $0 { return (b, p, c) } else { return nil } }
        }
    }

    @Test func squeezeTurnsCursorModeOnAndOff() {
        var d = Driver(screen: screen)
        d.squeeze()
        #expect(d.engine.cursorMode)
        d.hold(SyntheticHand.make(), seconds: 1.0)
        d.squeeze()
        #expect(!d.engine.cursorMode)
    }

    @Test func noCursorControlBeforeEngaging() {
        var d = Driver(screen: screen)
        for i in 0..<30 { d.frame([SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.003, y: 0.5))]) }
        #expect(d.actions.isEmpty)
    }

    @Test func handMovementMovesCursorRight() {
        var d = Driver(screen: screen)
        d.squeeze()
        let start = d.cursor
        // User's hand moves to their right = leftward in the unmirrored image.
        for i in 0..<20 { d.frame([SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.002, y: 0.5))]) }
        #expect(d.cursor.x > start.x + 20)
    }

    @Test func indexTapClicksAtPositionBeforeTheTap() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)       // past the grace period, steady
        let before = d.cursor
        d.hold(SyntheticHand.make(indexShift: Vec2(x: 0.01, y: -0.03)), seconds: 0.1)
        d.hold(SyntheticHand.make(), seconds: 0.3)
        #expect(d.clicks.count == 1)
        #expect(d.clicks.first?.0 == .left)
        let clicked = d.clicks.first?.1 ?? .zero
        #expect(hypot(clicked.x - before.x, clicked.y - before.y) < 1)   // didn't drift with the finger
    }

    @Test func twoFingerTapIsRightClick() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        d.hold(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.03), middleShift: Vec2(x: 0, y: -0.03)), seconds: 0.1)
        d.hold(SyntheticHand.make(), seconds: 0.3)
        #expect(d.clicks.first?.0 == .right)
    }

    @Test func rightClickDoesNotStick() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        for middle in [-0.027, -0.012, -0.012] {
            d.hold(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.027), middleShift: Vec2(x: 0, y: middle)), seconds: 0.1)
            d.hold(SyntheticHand.make(), seconds: 0.8)
        }
        #expect(d.clicks.map(\.0) == [.right, .left, .left])
    }

    @Test func twoQuickTapsAreADoubleClick() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        for _ in 0..<2 {
            d.hold(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.03)), seconds: 0.1)
            d.hold(SyntheticHand.make(), seconds: 0.15)
        }
        #expect(d.clicks.map(\.2) == [1, 2])
    }

    @Test func tapsRightAfterEngagingAreIgnored() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(indexShift: Vec2(x: 0, y: -0.03)), seconds: 0.1)
        d.hold(SyntheticHand.make(), seconds: 0.1)
        #expect(d.clicks.isEmpty)
    }

    @Test func squeezingToExitDoesNotClick() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        // Exit squeeze from an open hand: the curling fingers look like a two-finger tap.
        for ext in [0.7, 0.3, 0.0, 0.0, 0.0, 0.4, 1.0] {
            d.frame([SyntheticHand.make(extension: ext)])
        }
        d.hold(SyntheticHand.make(), seconds: 0.2)
        #expect(!d.engine.cursorMode)
        #expect(d.clicks.isEmpty)
    }

    @Test func handClosingIsNotARightClick() {
        // Closes and reopens too slowly to count as a squeeze.
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        for ext in [0.8, 0.47, 0.3, 0.3, 0.3, 0.3, 0.3, 0.47, 0.53, 0.53, 0.53] {
            d.frame([SyntheticHand.make(extension: ext)])
        }
        #expect(d.clicks.isEmpty)
    }

    @Test func fingerLookingShorterWhileTheHandMovesIsNotAClick() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 1.0)
        // Fast sideways sweep with a small dip in the finger's apparent length.
        for i in 0..<30 {
            let dip = (12...15).contains(i) ? -0.012 : 0
            d.frame([SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.008, y: 0.5), indexShift: Vec2(x: 0, y: dip))])
        }
        #expect(d.clicks.isEmpty)
    }

    @Test func turnsOffWhenHandIsStill() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(SyntheticHand.make(), seconds: 6)
        #expect(!d.engine.cursorMode)
    }

    @Test func turnsOffWhenHandIsGone() {
        var d = Driver(screen: screen)
        d.squeeze()
        d.hold(nil, seconds: 2.5)
        #expect(!d.engine.cursorMode)
    }

    @Test func cursorStaysOnScreen() {
        var d = Driver(screen: screen)
        d.cursor = CGPoint(x: 1915, y: 540)
        d.squeeze()
        for i in 0..<30 { d.frame([SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.01, y: 0.5))]) }
        #expect(d.cursor.x <= 1919)
    }

    @Test func staysWithTheHandThatEngaged() {
        var d = Driver(screen: screen)
        d.squeeze()   // right hand
        let left = SyntheticHand.make(center: CGPoint(x: 0.2, y: 0.5), side: .left, confidence: 0.99)
        let start = d.cursor
        for i in 0..<15 {
            let right = SyntheticHand.make(center: CGPoint(x: 0.5 - Double(i) * 0.002, y: 0.5), confidence: 0.6)
            d.frame([left, right])   // the left hand is more confident but still
        }
        #expect(d.cursor.x > start.x)
    }
}
