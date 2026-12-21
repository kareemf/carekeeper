import Foundation

enum ReminderSource: String, Codable, Sendable {
    case phone
    case watch

    static var current: ReminderSource {
        #if os(watchOS)
            .watch
        #else
            .phone
        #endif
    }

    var symbolName: String {
        switch self {
        case .phone:
            "iphone"
        case .watch:
            "applewatch"
        }
    }
}
