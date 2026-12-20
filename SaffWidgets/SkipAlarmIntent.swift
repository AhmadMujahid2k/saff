import AppIntents
import SaffCore
import WidgetKit

/// Skips one ring of the next alarm, or undoes that. Used by the widget's Skip button.
/// A `LiveActivityIntent` runs in the app's process, which owns the alarms, so (unlike
/// LogPrayerIntent) this one is compiled into both the app and the widget.
struct SkipAlarmIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Skip Next Alarm"
    static var description = IntentDescription("Skip the next jamaat alarm once.")
    static var isDiscoverable: Bool = false

    @Parameter(title: "Prayer") var prayer: String
    @Parameter(title: "Time") var date: Date

    init() {}

    init(_ ring: AlarmRing) {
        prayer = ring.prayer.rawValue
        date = ring.date
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        let store = SaffStore.shared
        // Ignore taps on a widget that still shows an alarm that has rung or changed.
        guard let next = AlarmPlan.next(after: Date(), settings: store.settings),
              next.prayer.rawValue == prayer, abs(next.date.timeIntervalSince(date)) < 60
        else {
            reloadHomeWidget()
            return .result()
        }
        let skipping = store.skippedAlarm?.matches(next) != true
        store.skippedAlarm = skipping ? next : nil
        // Show the tap first; re-scheduling the alarms takes a little longer.
        reloadHomeWidget()
        await AlarmScheduler.shared.sync(settings: store.settings)
        if skipping, AlarmScheduler.shared.cancelFailed {
            // The old alarm may still ring, so don't claim it's skipped.
            store.skippedAlarm = nil
            reloadHomeWidget()
        }
        #endif
        return .result()
    }

    private func reloadHomeWidget() { WidgetCenter.shared.reloadTimelines(ofKind: "SaffHome") }
}
