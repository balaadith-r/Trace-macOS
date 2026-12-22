import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

/// The owner's labeled training-ground takes (right hand, leaning back, 2026-12-21),
/// scored with the shipping thresholds. Hand point coordinates only, no images.
@Suite struct TakeTests {
    private func score(_ name: String, _ tuning: PersonalTuning = .init()) throws -> TrainingResult {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/take-\(name).jsonl")
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        let decoder = JSONDecoder()
        let header = try decoder.decode(TrainingHeader.self, from: Data(lines[0].utf8))
        var scorer = TrainingScorer(schedule: header.schedule, hand: header.hand, config: tuning.applied())
        for line in lines.dropFirst() { scorer.add(try decoder.decode(TrainingFrame.self, from: Data(line.utf8))) }
        let r = scorer.result
        print("take \(name): \(r.hits)/\(r.reps) missed \(r.missedReps) false \(r.falseAlarms)")
        return r
    }

    @Test(arguments: ["leftTap-15-56-16", "leftTap-15-56-38"])
    func catchesTaps(_ name: String) throws {
        let r = try score(name)
        #expect(r.hits >= 9)
        #expect(r.falseAlarms.isEmpty)
    }

    /// Holding still and only tapping: tracking jitter used to walk the cursor 450 px in 15 s.
    @Test func cursorRestsWhileTheHandIsStill() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/take-leftTap-15-56-38.jsonl")
        var engine = CursorEngine()
        var cursor = CGPoint(x: 5000, y: 5000), travel = 0.0
        for line in try String(contentsOf: url, encoding: .utf8).split(separator: "\n").dropFirst() {
            let frame = try JSONDecoder().decode(TrainingFrame.self, from: Data(line.utf8))
            if !engine.cursorMode { engine.engage(side: .right, at: frame.t) }
            let out = engine.update(hands: frame.hands, aspectRatio: Double(frame.width) / Double(frame.height), cursor: cursor,
                                    screenBounds: CGRect(x: 0, y: 0, width: 10_000, height: 10_000), at: frame.t)
            for case .moveTo(let p) in out.actions {
                if frame.t > 5 { travel += hypot(p.x - cursor.x, p.y - cursor.y) }
                cursor = p
            }
        }
        print("still hand travel: \(Int(travel)) px")
        #expect(travel < 60)
    }

    /// The relaxed hand opens less and less during this take. One extra squeeze
    /// was real, just off the beat. Closing the hand must never right-click.
    @Test func catchesRelaxedSqueezes() throws {
        let r = try score("squeeze-15-57-10")
        #expect(r.hits >= 9)
        #expect(!r.falseAlarms.contains { $0.contains("click") })
    }

    /// Small squeezes from a nearly closed hand: 0 of 10 with the fingertip method.
    @Test func catchesSmallSqueezes() throws {
        let r = try score("squeeze-15-57-44")
        #expect(r.hits == 10)
        #expect(r.falseAlarms.isEmpty)
    }

    /// The last taps in this take are tiny. The learned limits (2026-12-21) catch them,
    /// without clicking while the hand only moves.
    @Test func personalLimitsCatchTinyTaps() throws {
        var personal = PersonalTuning()
        personal.tapSize = 0.06
        #expect(try score("leftTap-16-28-22").hits <= 7)
        #expect(try score("leftTap-16-28-22", personal).hits >= 9)
        #expect(try score("moveCursor-15-58-20", personal).falseAlarms.isEmpty)
    }

    @Test func movingTheCursorNeverClicks() throws {
        #expect(try score("moveCursor-15-58-20").falseAlarms.isEmpty)
    }
}
