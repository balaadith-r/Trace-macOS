import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

@Suite struct LearnerTests {
    /// A pointing hand whose index finger dips by `drop` (share of its length) at the given times.
    private func take(_ gesture: TrainingGesture, drop: Double, at times: [Double], duration: Double) -> TrainingTakeData {
        let reps = gesture.isPrompted ? times.count : 0
        let schedule = TrainingSchedule(gesture: gesture, reps: reps, leadIn: 1, holdDuration: duration - 1)
        var clock = Clock(), frames: [TrainingFrame] = []
        while clock.t < duration {
            let t = clock.next()
            let tapping = times.contains { t >= $0 + 0.2 && t < $0 + 0.3 }
            let hand = SyntheticHand.make(indexShift: tapping ? Vec2(x: 0, y: -0.09 * drop) : .zero)
            frames.append(TrainingFrame(t: t, width: 100, height: 100, hands: [hand]))
        }
        return TrainingTakeData(header: TrainingHeader(schedule: schedule, hand: .right, posture: .leaning, date: "\(gesture)"), frames: frames)
    }

    private var smallTaps: TrainingTakeData {
        take(.leftTap, drop: 0.09, at: (0..<6).map { 1 + 1.5 * Double($0) }, duration: 10)
    }

    @Test func learnsTapsThatAreSmallerThanStandard() throws {
        let p = try #require(GestureLearner(takes: [smallTaps]).learn())
        #expect(p.before.hits == 0)
        #expect(p.after.hits == 6)
        #expect(p.unseenAfter.hits == 6)
        #expect(p.improved)
        #expect(p.tuning.tapSize < 0.09)
    }

    /// The same small movement also happens a lot while "resting": then it can't mean a click.
    @Test func wontLearnSomethingThatAlsoHappensByAccident() throws {
        let resting = take(.rest, drop: 0.09, at: (0..<12).map { 1.5 + Double($0) * 1.2 }, duration: 17)
        let p = try #require(GestureLearner(takes: [smallTaps, resting]).learn())
        #expect(p.after.falseInNothing == 0)
        #expect(!p.improved)
        #expect(p.tuning == PersonalTuning())
    }

    @Test func goodTapsKeepTheStandardLimits() throws {
        let p = try #require(GestureLearner(takes: [take(.leftTap, drop: 0.3, at: [1, 2.5, 4, 5.5], duration: 7)]).learn())
        #expect(p.before.hits == 4)
        #expect(p.tuning == PersonalTuning())
    }

    @Test func nothingToLearnWithoutGestures() {
        #expect(GestureLearner(takes: [take(.rest, drop: 0, at: [], duration: 3)]).learn() == nil)
    }

    @Test func standardTuningChangesNothing() {
        #expect(PersonalTuning().applied() == CursorEngine.Config())
    }

    @Test func profileSurvivesSaving() throws {
        let p = try #require(GestureLearner(takes: [smallTaps]).learn())
        #expect(try JSONDecoder().decode(LearnedProfile.self, from: JSONEncoder().encode(p)) == p)
    }
}
