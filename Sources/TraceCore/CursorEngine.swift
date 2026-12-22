import CoreGraphics

/// The M2 brain: picks the controlling hand, toggles cursor mode with the
/// squeeze, moves the cursor with the hand (finger locked in place), and turns
/// taps into clicks. Pure logic: the app feeds it frames and performs its actions.
public struct CursorEngine: Sendable {
    public struct Config: Sendable, Equatable {
        public var squeeze = SqueezeDetector.Config()
        public var tap = TapDetector.Config()
        /// Personal small taps: a drop this small also clicks, but only while the
        /// cursor rests, where it can't be a side effect of moving. Nil = off.
        /// They run beside the normal detector, so they can only add clicks.
        public var smallTapPeak: Double?
        /// The finger still wobbles right after a normal tap; that's no small tap (s).
        public var smallTapPause = 0.2
        public var motion = HandMotion.Config()
        public var steady = SteadyPointer.Config()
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
        /// Below this the palm isn't toward the camera (see `palmFacing(side:)`), so
        /// the hand isn't talking to Trace. The owner's gestures measure 0.45–0.7.
        public var minPalmFacing = 0.2
        /// Ignore odd frames: the palm must be turned away for this long to count.
        public var palmPatience = 0.25
        /// Turned away for this long = cursor mode off.
        public var autoOffWhenPalmAway = 2.0
        /// Looking away for this long (on top of `AttentionJudge`'s patience) = off.
        public var autoOffWhenLookingAway = 2.0
        /// Hands that just typed aren't gesturing.
        public var typingPause = 1.5
        /// Taps are ignored right after cursor mode turns on (the squeeze moves the fingers).
        public var tapGraceAfterEngage = 0.6
        /// Click where the cursor was this long before the tap began.
        public var rollback = 0.05
        /// Second tap within this time and distance = double click.
        public var doubleClickInterval = 0.45
        public var doubleClickDistance = 12.0

        /// The normal tap limits, scaled down to the small size.
        var smallTap: TapDetector.Config {
            var c = tap
            guard let peak = smallTapPeak else { return c }
            let scale = min(1, peak / tap.peak)
            c.peak = peak
            c.onset *= scale
            c.release *= scale
            return c
        }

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
        /// How far the hand is closed compared with a moment ago (0–1).
        public var squeezeClosed = 0.0
        public var indexDrop = 0.0
        public var middleDrop = 0.0
        public var frozen = false
        /// Hand vs. finger-only speed (palm lengths/s), and whether the finger moves with the hand.
        public var carrySpeed = 0.0
        public var fingerSpeed = 0.0
        public var fingerLocked = true
        /// True while movement is judged real (false = resting, jitter is ignored).
        public var moving = false
        /// Palm toward the camera (+), edge-on (0) or back of the hand (-).
        public var palmFacing: Double?
        /// Why gestures are being ignored right now, if they are.
        public var ignoring: String?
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
    private var smallTap: TapDetector
    private var lastNormalTapAt = -Double.infinity
    private var motion: HandMotion
    private var steady: SteadyPointer
    private var mapper: CursorMapper
    private var filter: OneEuroFilter2D
    private var history = CursorHistory()
    private var engagedSide: HandSide?
    private var engagedAt = 0.0
    private var lastMovementAt = 0.0
    private var lastHandAt = 0.0
    private var lastPalmAt = 0.0
    private var lastAttentiveAt = 0.0
    private var sideMemory = SideMemory()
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
        smallTap = TapDetector(config: config.smallTap)
        motion = HandMotion(config: config.motion)
        steady = SteadyPointer(config: config.steady)
        mapper = CursorMapper(config: config.mapper)
        filter = OneEuroFilter2D(minCutoff: config.filterMinCutoff, beta: config.filterBeta)
    }

    private mutating func applyConfig() {
        squeeze.config = config.squeeze
        tap.config = config.tap
        smallTap.config = config.smallTap
        motion.config = config.motion
        steady.config = config.steady
        mapper.config = config.mapper
    }

    /// - Parameters:
    ///   - hands: this frame's hands (unmirrored camera image).
    ///   - aspectRatio: image width / height.
    ///   - cursor: the current mouse position (global, top-left origin).
    ///   - screenBounds: the area the cursor may move in.
    ///   - context: whether the user is looking at the screen, typing, etc.
    public mutating func update(hands: [HandObservation], aspectRatio: Double, cursor: CGPoint,
                                screenBounds: CGRect, context: IntentContext = IntentContext(),
                                at t: Double) -> (actions: [Action], diagnostics: Diagnostics) {
        var actions: [Action] = []
        var diag = Diagnostics()

        let hand = selectHand(hands)
        let features = hand.flatMap { HandPoseFeatures(hand: $0, aspectRatio: aspectRatio) }
        if let features {
            for finger in Finger.allCases { diag.curls[finger] = features.curl(finger) }
            lastHandAt = t
        }
        diag.controllingSide = hand?.chirality

        // 1. Is this hand talking to Trace at all?
        var palmFacing = true
        if let hand, let features {
            let side = sideMemory.steadySide(hand.chirality, center: features.palmCenter, scale: features.scale, at: t)
            let facing = features.palmFacing(side: side)
            diag.palmFacing = facing
            palmFacing = facing >= config.minPalmFacing
            if palmFacing { lastPalmAt = t }
        }
        if context.attention == .looking { lastAttentiveAt = t }
        let ignoring: String? = context.attention != .looking ? context.attention.rawValue
            : context.sinceTyping < config.typingPause ? "typing"
            : features != nil && t - lastPalmAt > config.palmPatience ? "palm not facing the camera" : nil
        diag.ignoring = ignoring

        // 2. Squeeze toggles cursor mode.
        var squeezed = squeeze.update(features, palmFacing: palmFacing, at: t)
        if squeezed { squeezeFistAt = t }
        if squeezed, let ignoring {
            diag.notes.append("squeeze ignored: \(ignoring)")
            squeezed = false
        }
        if case .closing(let fistAt) = squeeze.phase, fistAt != nil { squeezeFistAt = t }
        if squeezed {
            if cursorMode {
                setMode(false, reason: "squeeze", at: t, actions: &actions, notes: &diag.notes)
            } else {
                engagedSide = hand?.chirality
                setMode(true, reason: "squeeze", at: t, actions: &actions, notes: &diag.notes)
            }
        }
        diag.squeezePhase = squeeze.phase.label
        diag.squeezeClosed = squeeze.closed

        guard cursorMode else {
            diag.cursorMode = false
            return (actions, diag)
        }

        // 3. Safety: turn off when the hand is gone or still for too long.
        guard let features else {
            if t - lastHandAt > config.autoOffWhenHandGone {
                setMode(false, reason: "hand gone", at: t, actions: &actions, notes: &diag.notes)
            }
            diag.cursorMode = cursorMode
            return (actions, diag)
        }

        if t - lastPalmAt > config.autoOffWhenPalmAway {
            setMode(false, reason: "palm turned away", at: t, actions: &actions, notes: &diag.notes)
            return (actions, diag)
        }
        if t - lastAttentiveAt > config.autoOffWhenLookingAway {
            setMode(false, reason: context.attention.rawValue, at: t, actions: &actions, notes: &diag.notes)
            return (actions, diag)
        }
        if ignoring != nil {
            // Hold everything, and start fresh once the hand means it again.
            tap.reset()
            smallTap.reset()
            motion.reset()
            filter.reset()
            steady.reset()
            mapper.reset()
            lastFilteredTip = nil
            history.record(cursor, at: t)
            diag.cursorMode = true
            return (actions, diag)
        }

        // 4. Split the movement: what the hand carries vs. the finger on its own.
        let moved = motion.update(features, at: t)
        diag.carrySpeed = moved.carrySpeed
        diag.fingerSpeed = moved.fingerSpeed
        diag.fingerLocked = moved.locked
        if !moved.locked { lastMovementAt = t }      // a tapping finger is activity too

        // 5. Taps (ignored briefly after engaging, and when part of a squeeze).
        var tapOut = TapDetector.Output()
        if t - engagedAt >= config.tapGraceAfterEngage {
            tapOut = tap.update(features, fingerSpeed: moved.fingerSpeed, handSpeed: moved.carrySpeed, at: t)
            if tapOut.tap != nil { lastNormalTapAt = t }
            if config.smallTapPeak != nil {
                let small = smallTap.update(features, fingerSpeed: moved.fingerSpeed, handSpeed: moved.carrySpeed, at: t).tap
                if let small, small.indexPeak < config.tap.peak, !steady.moving, !tapOut.inProgress,
                   small.onsetTime > lastNormalTapAt + config.smallTapPause {
                    tapOut.tap = small
                    tapOut.rejection = nil
                }
            }
        }
        if let tapEvent = tapOut.tap, squeezeFistAt >= tapEvent.onsetTime {
            tapOut.rejection = (.partOfSqueeze, tapEvent.indexPeak, tapEvent.duration)
            tapOut.tap = nil
        }
        diag.indexDrop = tapOut.indexDrop
        diag.middleDrop = tapOut.middleDrop
        // Hold still only while the finger is really tapping. If the hand is carrying
        // it, this is movement that merely looks like a tap.
        let frozen = tapOut.inProgress && !moved.locked
        diag.frozen = frozen

        // 6. Movement: only what the hand carries, plus very slow finger movement.
        var position = cursor
        if frozen {
            wasFrozen = true
        } else {
            if wasFrozen {
                // Start fresh: the filter would otherwise still be catching up
                // with the tapping finger and drag the cursor after the click.
                filter.reset()
                steady.reset()
                mapper.reset()
                lastFilteredTip = nil
                wasFrozen = false
            }
            let tip = filter.filter(moved.pointer, at: t)
            let speed = trackStillness(tip: tip, scale: features.scale, at: t)
            let judged = steady.update(tip, scale: features.scale, at: t)
            diag.moving = steady.moving
            let d = mapper.delta(tip: judged, scale: features.scale, handSpeed: speed, at: t)
            if d.dx != 0 || d.dy != 0 {
                position = clamp(CGPoint(x: cursor.x + d.dx, y: cursor.y + d.dy), to: screenBounds)
                actions.append(.moveTo(position))
            }
        }
        history.record(position, at: t)

        // 7. Clicks, snapped back to before the finger moved.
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

        // 8. Auto-off when still.
        if t - lastMovementAt > config.autoOffWhenStill {
            setMode(false, reason: "no movement for \(Int(config.autoOffWhenStill)) s", at: t,
                    actions: &actions, notes: &diag.notes)
        }

        diag.cursorMode = cursorMode
        return (actions, diag)
    }

    /// Turns cursor mode on without a squeeze (training ground).
    public mutating func engage(side: HandSide?, at t: Double) {
        guard !cursorMode else { return }
        var actions: [Action] = [], notes: [String] = []
        setMode(true, reason: "training", at: t, actions: &actions, notes: &notes)
        engagedSide = side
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
        smallTap.reset()
        motion.reset()
        mapper.reset()
        steady.reset()
        filter.reset()
        history.reset()
        lastFilteredTip = nil
        wasFrozen = false
        if on {
            engagedAt = t
            lastMovementAt = t
            lastHandAt = t
            lastPalmAt = t
            lastAttentiveAt = t
        } else {
            engagedSide = nil
        }
    }

    /// Notes when the hand last moved (for the auto-off) and returns its speed.
    private mutating func trackStillness(tip: Vec2, scale: Double, at t: Double) -> Double {
        var speed = 0.0
        if let last = lastFilteredTip, t > last.time {
            speed = (tip - last.point).length / scale / (t - last.time)
            if speed > config.stillSpeed { lastMovementAt = t }
        }
        lastFilteredTip = (tip, t)
        return speed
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
