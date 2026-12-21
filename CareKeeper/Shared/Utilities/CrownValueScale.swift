import Foundation

/// Maps Digital Crown detents ("ticks") to values on a piecewise-linear scale.
///
/// Each segment covers the values from the previous segment's upper bound (or the scale's
/// lower bound) up to its own upper bound, in fixed steps. Using finer steps near the start
/// and coarser steps further out lets a long range be crossed in a few turns of the crown
/// without losing precision where it matters.
///
/// Tick 0 is `lowerBound`; tick `maxTick` is `upperBound`.
struct CrownValueScale: Equatable {
    struct Segment: Equatable {
        /// Inclusive upper bound of this segment.
        let upperBound: Double
        /// Distance between two consecutive ticks inside this segment.
        let step: Double
    }

    let lowerBound: Double
    let segments: [Segment]

    private static let tolerance = 1e-6

    init(lowerBound: Double, segments: [Segment]) {
        precondition(!segments.isEmpty, "CrownValueScale needs at least one segment")
        self.lowerBound = lowerBound
        self.segments = segments
    }

    init(range: ClosedRange<Double>, step: Double) {
        self.init(lowerBound: range.lowerBound, segments: [Segment(upperBound: range.upperBound, step: step)])
    }

    var upperBound: Double {
        segments.last?.upperBound ?? lowerBound
    }

    /// Number of ticks in each segment, in order.
    var segmentTickCounts: [Int] {
        var start = lowerBound
        return segments.map { segment in
            defer { start = segment.upperBound }
            guard segment.step > 0 else { return 0 }
            return max(0, Int(((segment.upperBound - start) / segment.step).rounded()))
        }
    }

    /// Highest tick index; the crown travels over `0...maxTick`.
    var maxTick: Int {
        segmentTickCounts.reduce(0, +)
    }

    func clamp(_ value: Double) -> Double {
        min(max(value, lowerBound), upperBound)
    }

    /// The value at a tick. Ticks outside `0...maxTick` are clamped.
    func value(forTick tick: Int) -> Double {
        var remaining = min(max(tick, 0), maxTick)
        var start = lowerBound
        for (segment, count) in zip(segments, segmentTickCounts) {
            if remaining <= count {
                return start + Double(remaining) * segment.step
            }
            remaining -= count
            start = segment.upperBound
        }
        return upperBound
    }

    /// The fractional tick position of a value. Values outside the scale are clamped.
    func exactTick(forValue value: Double) -> Double {
        let clamped = clamp(value)
        var base = 0.0
        var start = lowerBound
        for (segment, count) in zip(segments, segmentTickCounts) {
            if clamped <= segment.upperBound + Self.tolerance {
                guard segment.step > 0 else { return base }
                return base + (clamped - start) / segment.step
            }
            base += Double(count)
            start = segment.upperBound
        }
        return Double(maxTick)
    }

    /// The tick closest to a value.
    func nearestTick(forValue value: Double) -> Int {
        Int(exactTick(forValue: value).rounded())
    }

    func canIncrement(_ current: Double) -> Bool {
        current < upperBound - Self.tolerance
    }

    func canDecrement(_ current: Double) -> Bool {
        current > lowerBound + Self.tolerance
    }

    /// The value of the next tick above `current`. A value between ticks moves to the
    /// tick just above it. Returns `current` unchanged at or past the upper bound.
    func incremented(_ current: Double) -> Double {
        guard canIncrement(current) else { return current }
        let next = Int((exactTick(forValue: current) + Self.tolerance).rounded(.down)) + 1
        return self.value(forTick: next)
    }

    /// The value of the next tick below `current`. A value between ticks moves to the
    /// tick just below it. Returns `current` unchanged at or past the lower bound.
    func decremented(_ current: Double) -> Double {
        guard canDecrement(current) else { return current }
        let previous = Int((exactTick(forValue: current) - Self.tolerance).rounded(.up)) - 1
        return self.value(forTick: previous)
    }
}

// MARK: - Built-in scales

extension CrownValueScale {
    /// Activity quantity: 0–100 in 0.5 steps (200 ticks).
    static let quantity = CrownValueScale(range: 0 ... 100, step: 0.5)

    /// Minutes before now for a custom activity time: 0–24 hours.
    /// 1-minute steps for the first hour, then 5-minute steps (336 ticks).
    static let minutesAgo = CrownValueScale(
        lowerBound: 0,
        segments: [
            Segment(upperBound: 60, step: 1),
            Segment(upperBound: 24 * 60, step: 5),
        ]
    )

    /// Minutes from now for a reminder. Starts at 1 minute.
    /// 1-minute steps to 1 hour, 5 minutes to 4 hours, 15 minutes to 1 day,
    /// 1 hour to 1 week, then 1 day to 365 days (677 ticks).
    ///
    /// 365 days is only where crown travel stops: `digitalCrownRotation` needs a finite
    /// range. It is not a product limit on how far ahead a reminder can be.
    static let reminderMinutesAhead = CrownValueScale(
        lowerBound: 1,
        segments: [
            Segment(upperBound: 60, step: 1),
            Segment(upperBound: 4 * 60, step: 5),
            Segment(upperBound: 24 * 60, step: 15),
            Segment(upperBound: 7 * 24 * 60, step: 60),
            Segment(upperBound: 365 * 24 * 60, step: 24 * 60),
        ]
    )
}

// MARK: - Duration text

/// Formats a number of minutes for display ("2h 5m") and for VoiceOver ("2 hours, 5 minutes").
enum DurationText {
    static func short(minutes: Double) -> String {
        format(minutes: minutes, style: .abbreviated)
    }

    static func spoken(minutes: Double) -> String {
        format(minutes: minutes, style: .full)
    }

    private static func format(minutes: Double, style: DateComponentsFormatter.UnitsStyle) -> String {
        let wholeMinutes = max(0, minutes.rounded())
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = style
        formatter.maximumUnitCount = 2
        formatter.zeroFormattingBehavior = .dropAll
        if let text = formatter.string(from: wholeMinutes * 60), !text.isEmpty {
            return text
        }
        return "\(Int(wholeMinutes)) min"
    }
}
