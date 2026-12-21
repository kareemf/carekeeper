@testable import CareKeeper
import XCTest

/// The "Set Reminder" toggle on the activity edit screen: what a user's switch does.
final class ReminderToggleActionTests: XCTestCase {
    func testSwitchingOffAScheduledReminderAsksFirst() {
        XCTAssertEqual(
            ReminderToggleAction.forUserSwitch(to: false, hasScheduledReminder: true),
            .askBeforeRemoving
        )
    }

    func testSwitchingOffWithoutAScheduledReminderTurnsOff() {
        XCTAssertEqual(
            ReminderToggleAction.forUserSwitch(to: false, hasScheduledReminder: false),
            .turnOff
        )
    }

    func testSwitchingOnANewReminderUsesTheDefaultDate() {
        XCTAssertEqual(
            ReminderToggleAction.forUserSwitch(to: true, hasScheduledReminder: false),
            .turnOn(useDefaultDate: true)
        )
    }

    /// After "Remove" and before Save, the activity still has its reminder; switching back
    /// on keeps the date already shown.
    func testSwitchingBackOnBeforeSavingKeepsTheScheduledDate() {
        XCTAssertEqual(
            ReminderToggleAction.forUserSwitch(to: true, hasScheduledReminder: true),
            .turnOn(useDefaultDate: false)
        )
    }
}
