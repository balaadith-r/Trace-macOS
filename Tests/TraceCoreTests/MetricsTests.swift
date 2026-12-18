import Testing
@testable import TraceCore

@Suite struct FrameRateMeterTests {
    @Test func reportsZeroWithFewerThanTwoFrames() {
        var meter = FrameRateMeter()
        #expect(meter.framesPerSecond == 0)
        meter.tick(at: 1.0)
        #expect(meter.framesPerSecond == 0)
    }

    @Test func measuresSteadyThirtyFPS() {
        var meter = FrameRateMeter(window: 1.0)
        for i in 0..<90 { meter.tick(at: Double(i) / 30.0) }
        #expect(abs(meter.framesPerSecond - 30) < 0.01)
    }

    @Test func forgetsFramesOutsideTheWindow() {
        var meter = FrameRateMeter(window: 1.0)
        // 2 s at 60 fps, then 2 s at 10 fps: only the recent rate should count.
        var t = 0.0
        for _ in 0..<120 { meter.tick(at: t); t += 1.0 / 60 }
        for _ in 0..<20 { meter.tick(at: t); t += 1.0 / 10 }
        #expect(abs(meter.framesPerSecond - 10) < 0.5)
    }
}

@Suite struct RollingAverageTests {
    @Test func emptyAverageIsZero() {
        #expect(RollingAverage(capacity: 3).average == 0)
    }

    @Test func keepsOnlyTheLastNValues() {
        var avg = RollingAverage(capacity: 3)
        for v in [100.0, 1, 2, 3] { avg.add(v) }
        #expect(avg.count == 3)
        #expect(avg.average == 2)
    }
}

@Suite struct PresenceTrackerTests {
    @Test func emptyIsZero() {
        #expect(PresenceTracker().fraction == 0)
    }

    @Test func fractionOfFramesWithHand() {
        var p = PresenceTracker(window: 10)
        for i in 0..<10 { p.record(present: i < 7, at: Double(i)) }
        #expect(abs(p.fraction - 0.7) < 1e-9)
    }

    @Test func oldSamplesExpire() {
        var p = PresenceTracker(window: 2)
        for i in 0..<5 { p.record(present: false, at: Double(i)) }       // t = 0…4, no hand
        for i in 5..<10 { p.record(present: true, at: Double(i)) }       // t = 5…9, hand
        #expect(p.fraction == 1)                                          // window holds t = 7…9
    }
}
