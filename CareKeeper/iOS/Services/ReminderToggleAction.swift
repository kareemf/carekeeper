import Foundation

/// What a user's switch of the "Set Reminder" toggle on the activity edit screen does.
///
/// Only a user's switch goes through this. Code that sets the toggle (confirming "Remove",
/// loading the activity) sets it directly, so the confirmation cannot intercept its own
/// result and turn the toggle back on.
enum ReminderToggleAction: Equatable {
    /// Turn the toggle on; `useDefaultDate` resets the date picker for a new reminder.
    case turnOn(useDefaultDate: Bool)
    case turnOff
    /// Leave the toggle on and ask before removing the scheduled reminder.
    case askBeforeRemoving

    static func forUserSwitch(to isOn: Bool, hasScheduledReminder: Bool) -> ReminderToggleAction {
        if isOn {
            return .turnOn(useDefaultDate: !hasScheduledReminder)
        }
        return hasScheduledReminder ? .askBeforeRemoving : .turnOff
    }
}
