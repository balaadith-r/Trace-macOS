import CoreGraphics
import Foundation
import Testing
@testable import TraceCore

/// Replays real recordings (hand point coordinates only, no images) through the
/// detectors. Recorded with the debug window's "Record hand points".
enum Recording {
    struct Frame: Decodable {
        var t: Double
        var width: Int
        var height: Int
        var hands: [HandObservation]
        var aspectRatio: Double { Double(width) / Double(height) }
        var mainHand: HandObservation? { hands.max(by: { $0.averageConfidence < $1.averageConfidence }) }
    }

    static func load(_ name: String) throws -> [Frame] {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/\(name)")
        let decoder = JSONDecoder()
        return try String(contentsOf: url, encoding: .utf8)
            .split(separator: "\n")
            .map { try decoder.decode(Frame.self, from: Data($0.utf8)) }
    }
}

@Suite struct ReplayTests {
    /// Owner's right hand, pointing pose, leaning back, 2026-12-19.
    /// 0.8 s: squeeze into cursor mode. Taps at ~2.9 s and ~5.1 s, then a run of
    /// about 10 taps between 7.5 s and 11.9 s (visible as 15–25 % finger-length drops).
    let fixture = "right-hand-taps.jsonl"

    private func taps(in frames: [Recording.Frame]) -> (taps: [TapDetector.Tap], rejections: [TapDetector.Rejection]) {
        var detector = TapDetector()
        var taps: [TapDetector.Tap] = []
        var rejections: [TapDetector.Rejection] = []
        for frame in frames {
            let features = frame.mainHand.flatMap { HandPoseFeatures(hand: $0, aspectRatio: frame.aspectRatio) }
            let out = detector.update(features, at: frame.t)
            if let tap = out.tap { taps.append(tap) }
            if let r = out.rejection { rejections.append(r.reason) }
        }
        return (taps, rejections)
    }

    @Test func detectsTheOwnersTaps() throws {
        let frames = try Recording.load(fixture)
        let result = taps(in: frames)
        let times = result.taps.map { String(format: "%.2f", $0.onsetTime) }.joined(separator: " ")
        print("replay taps (\(result.taps.count)): \(times)")
        print("replay rejections: \(result.rejections.map(\.rawValue))")
        let run = result.taps.filter { (7.3...12.2).contains($0.onsetTime) }
        #expect(run.count >= 9, "taps in the 7.5–11.9 s run: \(run.count)")
        let afterSqueeze = result.taps.filter { $0.onsetTime > 1.5 }
        #expect(afterSqueeze.allSatisfy { $0.kind == .index }, "pointing pose: no right clicks expected")
        // Between the taps at ~5.1 s and ~7.5 s the hand is steady: nothing should fire.
        #expect(result.taps.filter { (5.8...7.2).contains($0.onsetTime) }.isEmpty)
    }

    @Test func engineTurnsTheRecordingIntoClicks() throws {
        let frames = try Recording.load(fixture)
        var engine = CursorEngine()
        var cursor = CGPoint(x: 960, y: 540)
        var left = 0, right = 0, modeChanges: [Bool] = []
        for frame in frames {
            let out = engine.update(hands: frame.hands, aspectRatio: frame.aspectRatio, cursor: cursor,
                                    screenBounds: CGRect(x: 0, y: 0, width: 1920, height: 1080), at: frame.t)
            for action in out.actions {
                switch action {
                case .moveTo(let p): cursor = p
                case .click(.left, _, _): left += 1
                case .click(.right, _, _): right += 1
                case .cursorMode(let on, _): modeChanges.append(on)
                }
            }
        }
        print("replay engine: \(left) left, \(right) right, mode changes \(modeChanges)")
        #expect(modeChanges.first == true, "the squeeze at 0.8 s turns cursor mode on")
        #expect(left >= 10)
        #expect(right == 0)
    }

    /// Cursor travel (pixels) per time span, with cursor mode forced on by the recording's own squeeze.
    private func travel(_ name: String, spans: [ClosedRange<Double>]) throws -> [Double] {
        var engine = CursorEngine()
        engine.config.autoOffWhenStill = 1000
        var cursor = CGPoint(x: 50_000, y: 50_000)
        var totals = [Double](repeating: 0, count: spans.count)
        for frame in try Recording.load(name) {
            let out = engine.update(hands: frame.hands, aspectRatio: frame.aspectRatio, cursor: cursor,
                                    screenBounds: CGRect(x: 0, y: 0, width: 100_000, height: 100_000), at: frame.t)
            for case .moveTo(let p) in out.actions {
                for (i, span) in spans.enumerated() where span.contains(frame.t) {
                    totals[i] += hypot(p.x - cursor.x, p.y - cursor.y)
                }
                cursor = p
            }
        }
        return totals
    }

    @Test func cursorFollowsTheHandNotTheTappingFinger() throws {
        let tapping = try travel(fixture, spans: [7.3...12.2])[0]
        let second = try travel("right-hand-move-tap-fist.jsonl", spans: [3.0...6.0, 20.0...25.0])
        print("replay travel px: tapping \(Int(tapping)), moving \(Int(second[0])), tapping (2nd) \(Int(second[1]))")
        // Following the raw fingertip gave 1207 / 9196 / 2826 px on the same spans (2026-12-21).
        #expect(tapping < 200)
        #expect(second[1] < 700)
        #expect(second[0] > 7500, "real movement must not get lost")
    }
}
