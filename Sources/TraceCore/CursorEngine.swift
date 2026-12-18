import CoreGraphics

/// The M2 brain: picks the controlling hand, toggles cursor mode with the
/// squeeze, moves the cursor with the index fingertip, and turns taps into
/// clicks. Pure logic: the app feeds it frames and performs its actions.
public struct CursorEngine: Sendable {
    public struct Config: Sendable, Equatable {
        public var squeeze = SqueezeDetector.Config()
        public var tap = TapDetector.Config()
        public var mapper = CursorMapper.Config()
        /// 1€ filter on the fingertip.
        public var filterMinCutoff = 1.2
        public var filterBeta = 8.0
        /// Cursor mode turns itself off after this long without hand movement…
        public var autoOffWhenStill = 5.0
        /// …where "movement" means a fingertip speed above this (palm lengths/s).
        public var stillSpeed = 0.08
        /// …or after the hand has been gone this long.
        public var autoOffWhenHandGone = 2.0
        /// Taps are ignored right after cursor mode turns on (the squeeze moves the fingers).
        public var tapGraceAfterEngage = 0.6
        /// Click where the cursor was this long before the tap began.
        public var rollback = 0.05
        /// Second tap within this time and distance = double click.
        public var doubleClickInterval = 0.45
        public var doubleClickDistance = 12.0

        public init() {}
    }

    public enum MouseButton: String, Sendable, Equatable {
        case left, right
    }

    public enum Action: Sendable, Equatable {
        case cursorMode(on: Bool, reason: String)
        case moveTo(CGPoint)
        case click(MouseButton, at: CGPoint, count: Int)
    }

    /// What the debug window shows.
    public struct Diagnostics: Sendable, Equatable {
        public var cursorMode = false
        public var controllingSide: HandSide?
        public var curls: [Finger: Double] = [:]
        public var squeezePhase = ""
        public var indexDrop = 0.0
        public var middleDrop = 0.0
        public var frozen = false
        /// Human-readable lines for the log (recognized and rejected gestures).
        public var notes: [String] = []

        public init() {}
    }

    public var config: Config {
        didSet { applyConfig() }
    }
    public private(set) var cursorMode = false

    private var squeeze: SqueezeDetector
    private var tap: TapDetector
    private var mapper: CursorMapper
    private var filter: OneEuroFilter2D
    private var history = CursorHistory()
    private var engagedSide: HandSide?
    private var engagedAt = 0.0
    private var lastMovementAt = 0.0
    private var lastHandAt = 0.0
    private var lastFilteredTip: (point: Vec2, time: Double)?
    private var wasFrozen = false
    private var lastClick: (time: Double, point: CGPoint, count: Int)?
    /// Last time the squeeze was at its fist stage. A tap that overlaps it is
    /// the squeeze's finger curl, not a click. (In the pointing pose the squeeze
    /// never gets this far, because it needs an open hand to start.)
    private var squeezeFistAt = -Double.infinity

    public init(config: Config = Config()) {
        self.config = config
        squeeze = SqueezeDetector(config: config.squeeze)
        tap = TapDetector(config: config.tap)
        mapper = CursorMapper(config: config.mapper)
        filter = OneEuroFilter2D(minCutoff: config.filterMinCutoff, beta: config.filterBeta)
    }

    private mutating func applyConfig() {
        squeeze.config = config.squeeze
        tap.config = config.tap
        mapper.config = config.mapper
    }

    /// - Parameters:
    ///   - hands: this frame's hands (unmirrored camera image).
    ///   - aspectRatio: image width / height.
    ///   - cursor: the current mouse position (global, top-left origin).
    ///   - screenBounds: the area the cursor may move in.
    public mutating func update(hands: [HandObservation], aspectRatio: Double, cursor: CGPoint,
                                screenBounds: CGRect, at t: Double) -> (actions: [Action], diagnostics: Diagnostics) {
        var actions: [Action] = []
        var diag = Diagnostics()

        let hand = selectHand(hands)
        let features = hand.flatMap { HandPoseFeatures(hand: $0, aspectRatio: aspectRatio) }
        if let features {
            for finger in Finger.allCases { diag.curls[finger] = features.curl(finger) }
            lastHandAt = t
        }
        diag.controllingSide = hand?.chirality

        // 1. Squeeze toggles cursor mode.
        let squeezed = squeeze.update(features, at: t)
        if squeezed { squeezeFistAt = t }
        if case .closing(_, let fistAt) = squeeze.phase, fistAt != nil { squeezeFistAt = t }
        if squeezed {
            if cursorMode {
                setMode(false, reason: "squeeze", at: t, actions: &actions, notes: &diag.notes)
            } else {
                engagedSide = hand?.chirality
                setMode(true, reason: "squeeze", at: t, actions: &actions, notes: &diag.notes)
            }
        }
        diag.squeezePhase = squeeze.phase.label

        guard cursorMode else {
            diag.cursorMode = false
            return (actions, diag)
        }

        // 2. Safety: turn off when the hand is gone or still for too long.
        guard let features else {
            if t - lastHandAt > config.autoOffWhenHandGone {
                setMode(false, reason: "hand gone", at: t, actions: &actions, notes: &diag.notes)
            }
            diag.cursorMode = cursorMode
            return (actions, diag)
        }

        // 3. Taps (ignored briefly after engaging, and when part of a squeeze).
        var tapOut = TapDetector.Output()
        if t - engagedAt >= config.tapGraceAfterEngage {
            tapOut = tap.update(features, at: t)
        }
        if let tapEvent = tapOut.tap, squeezeFistAt >= tapEvent.onsetTime {
            tapOut.rejection = (.partOfSqueeze, tapEvent.indexPeak, tapEvent.duration)
            tapOut.tap = nil
        }
        diag.indexDrop = tapOut.indexDrop
        diag.middleDrop = tapOut.middleDrop
        diag.frozen = tapOut.inProgress

        // 4. Movement (frozen while a tap may be happening).
        var position = cursor
        let rawTip = features.tips[.index] ?? features.palmCenter
        if tapOut.inProgress {
            wasFrozen = true
        } else {
            if wasFrozen {
                // Start fresh: the filter would otherwise still be catching up
                // with the tapping finger and drag the cursor after the click.
                filter.reset()
                mapper.reset()
                lastFilteredTip = nil
                wasFrozen = false
            }
            let tip = filter.filter(rawTip, at: t)
            trackStillness(tip: tip, scale: features.scale, at: t)
            let d = mapper.delta(tip: tip, scale: features.scale, at: t)
            if d.dx != 0 || d.dy != 0 {
                position = clamp(CGPoint(x: cursor.x + d.dx, y: cursor.y + d.dy), to: screenBounds)
                actions.append(.moveTo(position))
            }
        }
        history.record(position, at: t)

        // 5. Clicks, snapped back to before the finger moved.
        if let r = tapOut.rejection {
            diag.notes.append(String(format: "tap rejected: %@ (drop %.0f%%, %.0f ms)", r.reason.rawValue, r.peak * 100, r.duration * 1000))
        }
        if let tapEvent = tapOut.tap {
            let target = history.position(at: tapEvent.onsetTime - config.rollback) ?? position
            if target != position { actions.append(.moveTo(target)) }
            let button: MouseButton = tapEvent.kind == .index ? .left : .right
            let count = clickCount(button: button, at: target, time: t)
            actions.append(.click(button, at: target, count: count))
            diag.notes.append(String(format: "%@ click ×%d (index -%.0f%%, middle -%.0f%%, %.0f ms)",
                                     button.rawValue, count, tapEvent.indexPeak * 100, tapEvent.middlePeak * 100,
                                     tapEvent.duration * 1000))
        }

        // 6. Auto-off when still.
        if t - lastMovementAt > config.autoOffWhenStill {
            setMode(false, reason: "no movement for \(Int(config.autoOffWhenStill)) s", at: t,
                    actions: &actions, notes: &diag.notes)
        }

        diag.cursorMode = cursorMode
        return (actions, diag)
    }

    /// While engaged, stick with the hand that engaged; otherwise the most confident hand.
    private func selectHand(_ hands: [HandObservation]) -> HandObservation? {
        if cursorMode, let side = engagedSide, side != .unknown,
           let same = hands.filter({ $0.chirality == side }).max(by: { $0.averageConfidence < $1.averageConfidence }) {
            return same
        }
        return hands.max(by: { $0.averageConfidence < $1.averageConfidence })
    }

    private mutating func setMode(_ on: Bool, reason: String, at t: Double,
                                  actions: inout [Action], notes: inout [String]) {
        cursorMode = on
        actions.append(.cursorMode(on: on, reason: reason))
        notes.append("cursor mode \(on ? "ON" : "OFF") (\(reason))")
        tap.reset()
        mapper.reset()
        filter.reset()
        history.reset()
        lastFilteredTip = nil
        wasFrozen = false
        if on {
            engagedAt = t
            lastMovementAt = t
            lastHandAt = t
        } else {
            engagedSide = nil
        }
    }

    private mutating func trackStillness(tip: Vec2, scale: Double, at t: Double) {
        if let last = lastFilteredTip, t > last.time {
            let speed = (tip - last.point).length / scale / (t - last.time)
            if speed > config.stillSpeed { lastMovementAt = t }
        }
        lastFilteredTip = (tip, t)
    }

    private mutating func clickCount(button: MouseButton, at point: CGPoint, time: Double) -> Int {
        var count = 1
        if button == .left, let last = lastClick,
           time - last.time <= config.doubleClickInterval,
           hypot(point.x - last.point.x, point.y - last.point.y) <= config.doubleClickDistance {
            count = min(last.count + 1, 3)
        }
        lastClick = button == .left ? (time, point, count) : nil
        return count
    }

    private func clamp(_ p: CGPoint, to bounds: CGRect) -> CGPoint {
        guard !bounds.isEmpty else { return p }
        return CGPoint(x: min(max(p.x, bounds.minX), bounds.maxX - 1),
                       y: min(max(p.y, bounds.minY), bounds.maxY - 1))
    }
}
