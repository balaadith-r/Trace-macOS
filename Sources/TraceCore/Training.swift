import CoreGraphics
import Foundation

/// What can be recorded in the training ground.
public enum TrainingGesture: String, CaseIterable, Codable, Sendable {
    // Prompted: one repetition per cue.
    case leftTap, rightTap, doubleTap, squeeze
    // "Nothing": natural movement that must never click or switch modes.
    case moveCursor, rest, face, typing, talking, lookingAway, palmToYou

    public var isPrompted: Bool {
        switch self {
        case .leftTap, .rightTap, .doubleTap, .squeeze: return true
        case .moveCursor, .rest, .face, .typing, .talking, .lookingAway, .palmToYou: return false
        }
    }

    public var title: String {
        switch self {
        case .leftTap: return "Left click"
        case .rightTap: return "Right click"
        case .doubleTap: return "Double click"
        case .squeeze: return "Squeeze"
        case .moveCursor: return "Move the cursor"
        case .rest: return "Resting"
        case .face: return "Touching your face"
        case .typing: return "Typing"
        case .talking: return "Talking with your hands"
        case .lookingAway: return "Looking away"
        case .palmToYou: return "Palm toward you"
        }
    }

    public var instruction: String {
        switch self {
        case .leftTap: return "Point like you're moving the cursor. On each beep, tap once with your index finger."
        case .rightTap: return "Point like you're moving the cursor. On each beep, tap once with index and middle together."
        case .doubleTap: return "Point like you're moving the cursor. On each beep, tap twice quickly with your index finger."
        case .squeeze: return "Keep your hand open. On each beep, close it into a tight fist and open it again."
        case .moveCursor: return "Point and move around as if you're using the cursor: fast, slow, small aiming moves. Don't tap."
        case .rest: return "Relax the way you normally sit, with your hand near your chin. Small shifts are fine."
        case .face: return "Scratch your nose, rub your eyes, rest your chin on your fist, fix your hair."
        case .typing: return "Click into another app and type or use the trackpad normally."
        case .talking: return "Talk and gesture with your hands as if you're explaining something."
        case .lookingAway: return "Look away from the screen, like at your phone or someone next to you. Squeeze and move your hand a few times."
        case .palmToYou: return "Keep looking at the screen, but turn your palm toward yourself. Squeeze and move your hand a few times."
        }
    }

    /// Seconds between cues.
    public var interval: Double {
        switch self {
        case .doubleTap: return 2.0
        case .squeeze: return 2.5
        default: return 1.5
        }
    }
}

public enum TrainingPosture: String, CaseIterable, Codable, Sendable {
    case leaning, upright
}

/// Timing of one take: a lead-in to get comfortable, then cues (or one long hold).
public struct TrainingSchedule: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        case leadIn(secondsLeft: Int)
        case rep(Int)                    // 1-based
        case hold(secondsLeft: Int)
        case done
    }

    public var gesture: TrainingGesture
    public var reps: Int
    public var leadIn: Double
    public var holdDuration: Double

    public init(gesture: TrainingGesture, reps: Int = 10, leadIn: Double = 5, holdDuration: Double = 30) {
        self.gesture = gesture
        self.reps = reps
        self.leadIn = leadIn
        self.holdDuration = holdDuration
    }

    public var duration: Double {
        leadIn + (gesture.isPrompted ? Double(reps) * gesture.interval : holdDuration)
    }

    public func cueTime(rep: Int) -> Double { leadIn + Double(rep - 1) * gesture.interval }

    public func phase(at t: Double) -> Phase {
        if t < leadIn { return .leadIn(secondsLeft: Int((leadIn - t).rounded(.up))) }
        if t >= duration { return .done }
        if gesture.isPrompted { return .rep(min(Int((t - leadIn) / gesture.interval) + 1, reps)) }
        return .hold(secondsLeft: Int((duration - t).rounded(.up)))
    }
}

/// First line of a training file; every following line is a `TrainingFrame`.
public struct TrainingHeader: Codable, Sendable, Equatable {
    public var version = 1
    public var gesture: TrainingGesture
    public var hand: HandSide
    public var posture: TrainingPosture
    public var reps: Int
    public var leadIn: Double
    public var holdDuration: Double
    public var date: String

    public init(schedule: TrainingSchedule, hand: HandSide, posture: TrainingPosture, date: String) {
        gesture = schedule.gesture
        reps = schedule.reps
        leadIn = schedule.leadIn
        holdDuration = schedule.holdDuration
        self.hand = hand
        self.posture = posture
        self.date = date
    }

    public var schedule: TrainingSchedule {
        TrainingSchedule(gesture: gesture, reps: reps, leadIn: leadIn, holdDuration: holdDuration)
    }
}

/// One camera frame's hand points (numbers only, never images).
public struct TrainingFrame: Codable, Sendable {
    public var t: Double
    public var width: Int
    public var height: Int
    public var hands: [HandObservation]
    /// Head direction, attention and typing at this moment. Missing in older takes.
    public var face: HeadPose?
    public var attention: AttentionJudge.State?
    public var sinceTyping: Double?

    public init(t: Double, width: Int, height: Int, hands: [HandObservation], face: HeadPose? = nil,
                context: IntentContext? = nil) {
        self.face = face
        attention = context?.attention
        sinceTyping = context.flatMap { $0.sinceTyping.isFinite ? $0.sinceTyping : nil }
        self.t = t
        self.width = width
        self.height = height
        self.hands = hands
    }
}

public struct TrainingResult: Sendable, Equatable {
    public var reps: Int
    /// Reps where exactly the right thing happened at least once.
    public var hits: Int
    /// 1-based reps that were missed.
    public var missedReps: [Int]
    /// Anything that fired but shouldn't have, e.g. "right click at 7.2 s".
    public var falseAlarms: [String]
    /// When they fired (seconds into the take).
    public var falseAlarmTimes: [Double] = []
    /// Share of frames with a hand in view.
    public var handVisible: Double
}

/// Runs a take through the real cursor engine and counts hits and false alarms.
/// Used live (instant feedback) and later to compare thresholds on saved takes.
public struct TrainingScorer: Sendable {
    /// People follow a steady beat slightly early, so a rep's window opens this
    /// much before its cue.
    private static let anticipation = 0.1

    private enum Event: Sendable {
        case click(CursorEngine.MouseButton, count: Int)
        case squeeze
    }

    private let schedule: TrainingSchedule
    private let hand: HandSide
    private var engine: CursorEngine
    private var cursor = CGPoint(x: 50_000, y: 50_000)
    private var events: [(time: Double, event: Event)] = []
    private var frames = 0
    private var framesWithHand = 0

    public init(schedule: TrainingSchedule, hand: HandSide, config: CursorEngine.Config = .init()) {
        self.schedule = schedule
        self.hand = hand
        var config = config
        config.autoOffWhenStill = .infinity
        config.autoOffWhenHandGone = .infinity
        config.autoOffWhenPalmAway = .infinity
        config.autoOffWhenLookingAway = .infinity
        engine = CursorEngine(config: config)
    }

    public mutating func add(_ frame: TrainingFrame) {
        // Clicks need cursor mode, so it's always on, except when training the
        // squeeze itself, which has to switch it.
        if schedule.gesture != .squeeze, !engine.cursorMode { engine.engage(side: hand, at: frame.t) }

        let out = engine.update(hands: frame.hands, aspectRatio: Double(frame.width) / Double(max(frame.height, 1)),
                                cursor: cursor, screenBounds: CGRect(x: 0, y: 0, width: 100_000, height: 100_000),
                                context: IntentContext(attention: frame.attention ?? .looking,
                                                       sinceTyping: frame.sinceTyping ?? .infinity),
                                at: frame.t)
        let started = frame.t >= schedule.leadIn - Self.anticipation
        for action in out.actions {
            switch action {
            case .moveTo(let point): cursor = point
            case .click(let button, _, let count): if started { events.append((frame.t, .click(button, count: count))) }
            case .cursorMode: if started { events.append((frame.t, .squeeze)) }
            }
        }
        if started {
            frames += 1
            if !frame.hands.isEmpty { framesWithHand += 1 }
        }
    }

    public var result: TrainingResult {
        var hits = 0
        var missed: [Int] = []
        var alarms: [(Double, String)] = []

        func alarm(_ e: (time: Double, event: Event)) {
            let name: String
            switch e.event {
            case .click(let button, _): name = "\(button.rawValue) click"
            case .squeeze: name = "squeeze"
            }
            alarms.append((e.time, String(format: "%@ at %.1f s", name, e.time)))
        }

        if schedule.gesture.isPrompted {
            for rep in 1...max(schedule.reps, 1) {
                let from = schedule.cueTime(rep: rep) - Self.anticipation
                let to = from + schedule.gesture.interval
                var clicks = 0, hit = false
                for e in events where e.time >= from && e.time < to {
                    switch (schedule.gesture, e.event) {
                    case (.leftTap, .click(.left, _)) where !hit: hit = true
                    case (.rightTap, .click(.right, _)) where !hit: hit = true
                    case (.squeeze, .squeeze) where !hit: hit = true
                    case (.doubleTap, .click(.left, let count)) where clicks < 2:
                        clicks += 1
                        if count >= 2 { hit = true }
                    default: alarm(e)
                    }
                }
                if hit { hits += 1 } else { missed.append(rep) }
            }
        } else {
            events.forEach(alarm)
        }
        return TrainingResult(reps: schedule.gesture.isPrompted ? schedule.reps : 0, hits: hits, missedReps: missed,
                              falseAlarms: alarms.map(\.1), falseAlarmTimes: alarms.map(\.0),
                              handVisible: frames > 0 ? Double(framesWithHand) / Double(frames) : 0)
    }
}
