import Foundation

/// Frames per second over a sliding time window.
public struct FrameRateMeter: Sendable {
    public let window: TimeInterval
    private var timestamps: [TimeInterval] = []

    public init(window: TimeInterval = 1.0) {
        self.window = window
    }

    public mutating func tick(at time: TimeInterval) {
        timestamps.append(time)
        let cutoff = time - window
        if let firstKept = timestamps.firstIndex(where: { $0 >= cutoff }), firstKept > 0 {
            timestamps.removeFirst(firstKept)
        }
    }

    public var framesPerSecond: Double {
        guard timestamps.count >= 2, let first = timestamps.first, let last = timestamps.last else { return 0 }
        let span = last - first
        return span > 0 ? Double(timestamps.count - 1) / span : 0
    }
}

/// Mean of the most recent `capacity` values.
public struct RollingAverage: Sendable {
    public let capacity: Int
    private var values: [Double] = []
    private var sum = 0.0

    public init(capacity: Int) {
        precondition(capacity > 0, "capacity must be positive")
        self.capacity = capacity
    }

    public mutating func add(_ value: Double) {
        values.append(value)
        sum += value
        if values.count > capacity {
            sum -= values.removeFirst()
        }
    }

    public var average: Double {
        values.isEmpty ? 0 : sum / Double(values.count)
    }

    public var count: Int { values.count }
}

/// What fraction of recent frames contained a hand.
/// Used for the M1 check: "is the hand actually in frame when leaning back?"
public struct PresenceTracker: Sendable {
    public let window: TimeInterval
    private var samples: [(time: TimeInterval, present: Bool)] = []

    public init(window: TimeInterval = 5.0) {
        self.window = window
    }

    public mutating func record(present: Bool, at time: TimeInterval) {
        samples.append((time, present))
        let cutoff = time - window
        if let firstKept = samples.firstIndex(where: { $0.time >= cutoff }), firstKept > 0 {
            samples.removeFirst(firstKept)
        }
    }

    /// 0...1; 0 when there are no samples.
    public var fraction: Double {
        guard !samples.isEmpty else { return 0 }
        return Double(samples.filter(\.present).count) / Double(samples.count)
    }
}
