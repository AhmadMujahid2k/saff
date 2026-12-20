import Foundation

/// One ring of a prayer's alarm.
public struct AlarmRing: Codable, Hashable, Sendable {
    public let prayer: Prayer
    /// "Jumu'ah" on Fridays (when set up), otherwise the prayer's name.
    public let name: String
    public let date: Date

    /// Same prayer at the same minute. Changing the jamaat time makes it a different ring,
    /// so an old skip never silences a newly set alarm.
    public func matches(_ other: AlarmRing) -> Bool {
        prayer == other.prayer && abs(date.timeIntervalSince(other.date)) < 60
    }
}

public enum AlarmPlan {
    /// Every alarm ring for the prayers of `day` (prayers with the alarm off are left out).
    public static func rings(on day: Date, settings: SaffSettings) -> [AlarmRing] {
        ScheduleEngine.schedule(for: day, settings: settings).slots.compactMap { slot in
            let config = ScheduleEngine.config(slot.prayer, on: day, settings: settings).config
            guard config.alarmEnabled else { return nil }
            return AlarmRing(
                prayer: slot.prayer, name: slot.name,
                date: slot.jamaat.addingTimeInterval(TimeInterval(-config.alarmOffset * 60))
            )
        }
    }

    /// The next alarm due after `now`, or nil when every alarm is off.
    public static func next(after now: Date, settings: SaffSettings) -> AlarmRing? {
        let cal = ScheduleEngine.calendar(settings)
        return (0...7)
            .compactMap { cal.date(byAdding: .day, value: $0, to: now) }
            .flatMap { rings(on: $0, settings: settings) }
            .filter { $0.date > now }
            .min { $0.date < $1.date }
    }
}
