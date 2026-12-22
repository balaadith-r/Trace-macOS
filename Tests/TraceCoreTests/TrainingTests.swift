import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

@Suite struct TrainingTests {
    private func score(_ schedule: TrainingSchedule, hands: (Double) -> HandObservation?) -> TrainingResult {
        var scorer = TrainingScorer(schedule: schedule, hand: .right)
        var clock = Clock()
        while clock.t < schedule.duration {
            let t = clock.next()
            scorer.add(TrainingFrame(t: t, width: 100, height: 100, hands: hands(t).map { [$0] } ?? []))
        }
        return scorer.result
    }

    /// A tap 0.3 s after each cue in `reps`.
    private func tapping(_ schedule: TrainingSchedule, reps: Set<Int>, middle: Bool = false) -> (Double) -> HandObservation? {
        { t in
            let down = reps.contains { rep in
                let start = schedule.cueTime(rep: rep) + 0.3
                return t >= start && t < start + 0.1
            }
            let shift = Vec2(x: 0, y: down ? -0.03 : 0)
            return SyntheticHand.make(indexShift: shift, middleShift: middle ? shift : .zero)
        }
    }

    @Test func phasesFollowTheSchedule() {
        let s = TrainingSchedule(gesture: .leftTap, reps: 3, leadIn: 5)
        #expect(s.phase(at: 0) == .leadIn(secondsLeft: 5))
        #expect(s.phase(at: 4.5) == .leadIn(secondsLeft: 1))
        #expect(s.phase(at: 5) == .rep(1))
        #expect(s.phase(at: 6.6) == .rep(2))
        #expect(s.phase(at: 9.4) == .rep(3))
        #expect(s.phase(at: 9.5) == .done)
        let hold = TrainingSchedule(gesture: .rest, leadIn: 5, holdDuration: 30)
        #expect(hold.phase(at: 6) == .hold(secondsLeft: 29))
        #expect(hold.phase(at: 35) == .done)
    }

    @Test func countsHitsAndMisses() {
        let s = TrainingSchedule(gesture: .leftTap, reps: 5, leadIn: 2)
        let r = score(s, hands: tapping(s, reps: [1, 2, 4, 5]))
        #expect(r.hits == 4)
        #expect(r.missedReps == [3])
        #expect(r.falseAlarms.isEmpty)
        #expect(r.handVisible == 1)
    }

    @Test func wrongGestureIsAMissAndAFalseAlarm() {
        let s = TrainingSchedule(gesture: .leftTap, reps: 2, leadIn: 2)
        let r = score(s, hands: tapping(s, reps: [1], middle: true))
        #expect(r.hits == 0)
        #expect(r.missedReps == [1, 2])
        #expect(r.falseAlarms.count == 1)
    }

    @Test func clicksDuringNothingAreFalseAlarms() {
        let s = TrainingSchedule(gesture: .rest, leadIn: 2, holdDuration: 6)
        #expect(score(s, hands: { _ in SyntheticHand.make() }).falseAlarms.isEmpty)
        let r = score(s, hands: { SyntheticHand.make(indexShift: Vec2(x: 0, y: (4...4.1).contains($0) ? -0.03 : 0)) })
        #expect(r.falseAlarms.count == 1)
    }

    @Test func scoresSqueezes() {
        let s = TrainingSchedule(gesture: .squeeze, reps: 3, leadIn: 2)
        let r = score(s, hands: { t in
            let closed = (1...3).contains { rep in
                let start = s.cueTime(rep: rep) + 0.4
                return t >= start && t < start + 0.25
            }
            return SyntheticHand.make(extension: closed ? 0 : 1)
        })
        #expect(r.hits == 3)
        #expect(r.falseAlarms.isEmpty)
    }

    @Test func noHandMeansNothingVisible() {
        let s = TrainingSchedule(gesture: .leftTap, reps: 2, leadIn: 1)
        let r = score(s, hands: { _ in nil })
        #expect(r.handVisible == 0)
        #expect(r.hits == 0)
    }

    @Test func headerSurvivesARoundTrip() throws {
        let h = TrainingHeader(schedule: .init(gesture: .doubleTap, reps: 7), hand: .left, posture: .upright, date: "2026-12-21")
        let back = try JSONDecoder().decode(TrainingHeader.self, from: JSONEncoder().encode(h))
        #expect(back == h)
        #expect(back.schedule.reps == 7)
    }
}
