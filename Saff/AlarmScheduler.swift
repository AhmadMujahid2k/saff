import ActivityKit
import AlarmKit
import SaffCore
import SwiftUI

struct SaffAlarmMetadata: AlarmMetadata {
    var prayer: String
}

/// Schedules real alarms (ring even on silent) before each jamaat.
/// Fixed jamaat times → one repeating daily alarm.
/// Jamaat that follows the azan (Maghrib) → one weekly alarm per weekday, each at that day's
/// time, refreshed whenever the app is opened.
@Observable
final class AlarmScheduler {
    enum Access { case unknown, allowed, denied }

    /// One instance for the app's screens and the widget's Skip button, so syncs never overlap.
    static let shared = AlarmScheduler()
    private init() {}

    private(set) var access: Access = .unknown
    private(set) var lastError: String?
    private(set) var scheduledCount = 0
    /// The last sync couldn't remove an old alarm, so it may still ring.
    private(set) var cancelFailed = false

    private let manager = AlarmManager.shared

    /// Custom sound if one is bundled (Saff/Sounds/alarm.caf, ≤ 30 s, not in the repo), else the system alarm.
    private static let customSoundName = "alarm.caf"
    private static var alarmSound: AlertConfiguration.AlertSound {
        Bundle.main.url(forResource: customSoundName, withExtension: nil) != nil ? .named(customSoundName) : .default
    }

    @MainActor
    func requestAccess() async -> Bool {
        switch manager.authorizationState {
        case .authorized:
            access = .allowed
            return true
        case .denied:
            access = .denied
            return false
        case .notDetermined:
            let state = (try? await manager.requestAuthorization()) ?? .denied
            access = state == .authorized ? .allowed : .denied
            return state == .authorized
        @unknown default:
            return false
        }
    }

    private var isSyncing = false
    private var pending: SaffSettings?

    /// Replace all alarms with ones matching `settings`. Calls made while a sync
    /// is running are coalesced so alarms are never scheduled twice.
    @MainActor
    func sync(settings: SaffSettings) async {
        pending = settings
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        while let next = pending {
            pending = nil
            await replaceAll(settings: next)
        }
    }

    @MainActor
    private func replaceAll(settings: SaffSettings) async {
        guard await requestAccess() else { return }
        lastError = nil
        cancelFailed = false
        if let existing = try? manager.alarms {
            for alarm in existing where alarm.id != test?.id {
                // One that was never dismissed is still alerting: stop it, or it could sound again later.
                if alarm.state == .alerting { try? manager.stop(id: alarm.id) }
                do { try manager.cancel(id: alarm.id) } catch { cancelFailed = true }
            }
        } else {
            cancelFailed = true
        }
        var count = 0
        var failures: [String] = []
        let cal = ScheduleEngine.calendar(settings)
        let now = Date()
        // One ring the user skipped from the widget. iOS can't skip a single ring of a repeating alarm,
        // so that weekday gets a one-off alarm next week, and goes back to repeating at the next sync.
        let skipped = SaffStore.shared.skippedAlarm.flatMap { $0.date > now ? $0 : nil }

        // Each prayer is scheduled independently, so one failure doesn't drop the rest.
        // With Jumu'ah set up, Dhuhr rings Saturday–Thursday and Jumu'ah on Friday.
        let everyDay: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        for prayer in Prayer.allCases {
            var parts: [(name: String, config: PrayerConfig, days: [Locale.Weekday])] = []
            if prayer == .dhuhr, let jumuah = settings.jumuah {
                parts.append((prayer.name, settings.config(prayer), everyDay.filter { $0 != .friday }))
                parts.append(("Jumu'ah", jumuah, [.friday]))
            } else {
                parts.append((prayer.name, settings.config(prayer), everyDay))
            }

            var scheduledAny = false
            for part in parts where part.config.alarmEnabled {
                let config = part.config
                let title = alarmTitle(part.name, offset: config.alarmOffset)
                do {
                    switch config.jamaat {
                    case let .fixed(hour, minute):
                        // A big offset can push the ring time before midnight, onto the previous weekday.
                        let raw = hour * 60 + minute - config.alarmOffset
                        let total = (raw % 1440 + 1440) % 1440
                        var days = raw < 0 ? part.days.map(Self.previousWeekday) : part.days
                        if let skipped, skipped.prayer == prayer {
                            let c = cal.dateComponents([.weekday, .hour, .minute], from: skipped.date)
                            let weekday = everyDay[c.weekday! - 1]
                            if c.hour! * 60 + c.minute! == total, days.contains(weekday),
                               let nextWeek = cal.date(byAdding: .day, value: 7, to: skipped.date) {
                                days.removeAll { $0 == weekday }
                                try await add(prayer: prayer, title: title, schedule: .fixed(nextWeek))
                            }
                        }
                        if !days.isEmpty {
                            let rule = Alarm.Schedule.relative(.init(
                                time: .init(hour: total / 60, minute: total % 60),
                                repeats: .weekly(days)
                            ))
                            try await add(prayer: prayer, title: title, schedule: rule)
                        }

                    case .afterAzan:
                        // Weekly alarms tied to a clock time, like the fixed prayers, not one-off dates.
                        func ringTime(daysAhead: Int) -> Date? {
                            guard let day = cal.date(byAdding: .day, value: daysAhead, to: now),
                                  part.days.contains(everyDay[cal.component(.weekday, from: day) - 1])
                            else { return nil }
                            return ScheduleEngine.schedule(for: day, settings: settings).slot(prayer).jamaat
                                .addingTimeInterval(TimeInterval(-config.alarmOffset * 60))
                        }
                        for daysAhead in 0..<7 {
                            guard var ring = ringTime(daysAhead: daysAhead) else { continue }
                            if let skipped, skipped.prayer == prayer, abs(skipped.date.timeIntervalSince(ring)) < 60 {
                                if let nextWeek = ringTime(daysAhead: daysAhead + 7) {
                                    try await add(prayer: prayer, title: title, schedule: .fixed(nextWeek))
                                }
                                continue
                            }
                            // Already rung today: this weekday rings next in a week, at that day's time.
                            if ring <= now, let nextWeek = ringTime(daysAhead: daysAhead + 7) { ring = nextWeek }
                            let c = cal.dateComponents([.weekday, .hour, .minute], from: ring)
                            try await add(prayer: prayer, title: title, schedule: .relative(.init(
                                time: .init(hour: c.hour!, minute: c.minute!),
                                repeats: .weekly([everyDay[c.weekday! - 1]])
                            )))
                        }
                    }
                    scheduledAny = true
                } catch {
                    failures.append("\(part.name): \(error.localizedDescription)")
                }
            }
            // Several alarms for Maghrib (one per weekday) or Dhuhr + Jumu'ah, but still one prayer's alarm to the user.
            if scheduledAny { count += 1 }
        }
        scheduledCount = count
        lastError = failures.isEmpty ? nil : failures.joined(separator: "\n")
    }

    #if DEBUG
    /// Demo screenshots: show the count the real sync would, without scheduling anything.
    func showDemoCount(settings: SaffSettings) {
        access = .allowed
        scheduledCount = Prayer.allCases.filter {
            settings.config($0).alarmEnabled || ($0 == .dhuhr && settings.jumuah?.alarmEnabled == true)
        }.count
    }
    #endif

    /// The pending test alarm, if any (kept across re-syncs).
    private(set) var test: (id: UUID, fireDate: Date)?

    /// One-off alarm 10 seconds from now, to hear the sound.
    @MainActor
    func scheduleTest() async {
        guard await requestAccess() else { return }
        cancelTest()
        let id = UUID()
        let fire = Date().addingTimeInterval(10)
        do {
            try await add(prayer: .fajr, title: "Saff test alarm", schedule: .fixed(fire), id: id)
            test = (id, fire)
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    @MainActor
    func cancelTest() {
        guard let t = test else { return }
        try? manager.cancel(id: t.id)
        test = nil
    }

    private func alarmTitle(_ name: String, offset: Int) -> LocalizedStringResource {
        offset == 0 ? "\(name) jamaat now" : "\(name) jamaat in \(offset) min"
    }

    private static func previousWeekday(_ day: Locale.Weekday) -> Locale.Weekday {
        let all: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        return all[(all.firstIndex(of: day)! + 6) % 7]
    }

    @MainActor
    private func add(prayer: Prayer, title: LocalizedStringResource, schedule: Alarm.Schedule, id: UUID = UUID()) async throws {
        let alert = AlarmPresentation.Alert(
            title: title,
            stopButton: AlarmButton(text: "Done", textColor: .black, systemImageName: "checkmark")
        )
        let attributes = AlarmAttributes<SaffAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: SaffAlarmMetadata(prayer: prayer.rawValue),
            tintColor: SaffTheme.accent
        )
        _ = try await manager.schedule(
            id: id,
            configuration: .alarm(
                schedule: schedule,
                attributes: attributes,
                sound: Self.alarmSound
            )
        )
    }
}
