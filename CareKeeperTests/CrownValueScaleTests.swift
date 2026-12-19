@testable import CareKeeper
import XCTest

final class CrownValueScaleTests: XCTestCase {
    // MARK: - Built-in scales

    func testBuiltInScaleTickCounts() {
        XCTAssertEqual(CrownValueScale.quantity.maxTick, 200)
        XCTAssertEqual(CrownValueScale.minutesAgo.maxTick, 336)
        XCTAssertEqual(CrownValueScale.reminderMinutesAhead.maxTick, 677)
    }

    func testBuiltInScaleBounds() {
        XCTAssertEqual(CrownValueScale.quantity.lowerBound, 0)
        XCTAssertEqual(CrownValueScale.quantity.upperBound, 100)
        XCTAssertEqual(CrownValueScale.minutesAgo.lowerBound, 0)
        XCTAssertEqual(CrownValueScale.minutesAgo.upperBound, 1440)
        XCTAssertEqual(CrownValueScale.reminderMinutesAhead.lowerBound, 1)
        XCTAssertEqual(CrownValueScale.reminderMinutesAhead.upperBound, 525_600)
    }

    func testReminderScaleGoesBeyondOneWeek() {
        let scale = CrownValueScale.reminderMinutesAhead
        let oneWeek = 7.0 * 24 * 60
        XCTAssertTrue(scale.canIncrement(oneWeek))
        XCTAssertEqual(scale.incremented(oneWeek), oneWeek + 24 * 60)
    }

    // MARK: - Round trips

    func testEveryTickRoundTrips() {
        for scale in [CrownValueScale.quantity, .minutesAgo, .reminderMinutesAhead] {
            for tick in 0 ... scale.maxTick {
                XCTAssertEqual(scale.nearestTick(forValue: scale.value(forTick: tick)), tick)
            }
        }
    }

    func testSegmentBoundaries() {
        let scale = CrownValueScale.minutesAgo
        XCTAssertEqual(scale.value(forTick: 59), 59)
        XCTAssertEqual(scale.value(forTick: 60), 60)
        XCTAssertEqual(scale.value(forTick: 61), 65)

        let reminder = CrownValueScale.reminderMinutesAhead
        XCTAssertEqual(reminder.value(forTick: 0), 1)
        XCTAssertEqual(reminder.value(forTick: 59), 60)
        XCTAssertEqual(reminder.value(forTick: 60), 65)
        XCTAssertEqual(reminder.nearestTick(forValue: 1440), 175)
        XCTAssertEqual(reminder.nearestTick(forValue: 10080), 319)
    }

    // MARK: - Clamping

    func testOutOfRangeTicksAndValuesClamp() {
        let scale = CrownValueScale.quantity
        XCTAssertEqual(scale.value(forTick: -5), 0)
        XCTAssertEqual(scale.value(forTick: 9999), 100)
        XCTAssertEqual(scale.nearestTick(forValue: -3), 0)
        XCTAssertEqual(scale.nearestTick(forValue: 150), 200)
        XCTAssertEqual(scale.clamp(150), 100)
        XCTAssertEqual(scale.clamp(-1), 0)
    }

    // MARK: - Stepping

    func testStepAcrossSegmentBoundary() {
        let scale = CrownValueScale.minutesAgo
        XCTAssertEqual(scale.incremented(60), 65)
        XCTAssertEqual(scale.decremented(60), 59)

        let reminder = CrownValueScale.reminderMinutesAhead
        XCTAssertEqual(reminder.incremented(240), 255)
        XCTAssertEqual(reminder.decremented(240), 235)
    }

    func testOffGridValuesStepToNeighbouringTicks() {
        let scale = CrownValueScale.minutesAgo
        XCTAssertEqual(scale.nearestTick(forValue: 123.7), 73)
        XCTAssertEqual(scale.incremented(123.7), 125)
        XCTAssertEqual(scale.decremented(123.7), 120)

        let reminder = CrownValueScale.reminderMinutesAhead
        XCTAssertEqual(reminder.incremented(37.4), 38)
        XCTAssertEqual(reminder.decremented(37.4), 37)

        let quantity = CrownValueScale.quantity
        XCTAssertEqual(quantity.incremented(4.3), 4.5)
        XCTAssertEqual(quantity.decremented(4.3), 4.0)
    }

    func testSteppingStopsAtBounds() {
        let quantity = CrownValueScale.quantity
        XCTAssertFalse(quantity.canDecrement(0))
        XCTAssertEqual(quantity.decremented(0), 0)
        XCTAssertFalse(quantity.canIncrement(100))
        XCTAssertEqual(quantity.incremented(100), 100)

        let reminder = CrownValueScale.reminderMinutesAhead
        XCTAssertEqual(reminder.decremented(1), 1)
    }

    func testValueAboveRangeNeverIncreasesAndStepsDownIntoRange() {
        let scale = CrownValueScale.minutesAgo
        XCTAssertFalse(scale.canIncrement(2000))
        XCTAssertEqual(scale.incremented(2000), 2000)
        XCTAssertEqual(scale.decremented(2000), 1435)
    }

    // MARK: - Duration text

    func testDurationTextIsNeverEmpty() {
        for minutes in [0.0, 1, 59, 60, 125, 1440, 10080, 525_600] {
            XCTAssertFalse(DurationText.short(minutes: minutes).isEmpty)
            XCTAssertFalse(DurationText.spoken(minutes: minutes).isEmpty)
        }
    }
}
