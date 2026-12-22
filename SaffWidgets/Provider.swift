import AppIntents
import SaffCore
import SwiftUI
import WidgetKit

/// Options in "Edit Widget" (long-press the home screen widget).
struct SaffWidgetConfig: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Saff"
    static var description = IntentDescription("Choose how many days the large widget's history shows.")

    @Parameter(title: "Days shown", description: "Days in the large widget's heatmap and jamaat %.", default: 21, inclusiveRange: (1, 30))
    var days: Int

    init() {}
}

struct SaffEntry: TimelineEntry {
    let date: Date
    let settings: SaffSettings
    let moment: PrayerMoment
    let logs: [String: [String: String]]
    /// Days in the large widget's heatmap and jamaat %.
    var days: Int = 21
    /// The next alarm (nil when all are off), and whether the user chose to skip it.
    var nextAlarm: AlarmRing?
    var alarmSkipped = false
    /// Tighter large layout for shorter widgets, like the Mac desktop's (an iPhone Pro Max's is 382 pt tall).
    var compact = false

    /// `logs` already has auto-missed filled in for this entry's time.
    func status(_ slot: PrayerSlot) -> PrayerStatus? {
        logs[slot.dayKey]?[slot.prayer.rawValue].flatMap(PrayerStatus.init(rawValue:))
    }

    var hijri: String { SaffFormat.hijri(date, settings: settings) }

    /// What to count down to right now, e.g. ("Jamaat in", 4:00 PM).
    var primaryCountdown: (label: String, target: Date, color: Color) {
        if let slot = moment.current {
            if date < slot.jamaat { return ("Jamaat in", slot.jamaat, SaffTheme.accent) }
            return ("Qaza in", slot.end, SaffTheme.color(.late))
        }
        return ("\(moment.next.name) in", moment.next.start, SaffTheme.accent)
    }

    /// The slot the header describes: the running prayer, or the next one in the gap after sunrise.
    var headline: PrayerSlot { moment.current ?? moment.next }

    static func make(at date: Date, days: Int = 21, size: CGSize = .zero) -> SaffEntry {
        let store = SaffStore.shared
        let settings = store.settings
        let alarm = AlarmPlan.next(after: date, settings: settings)
        return SaffEntry(
            date: date,
            settings: settings,
            moment: ScheduleEngine.moment(at: date, settings: settings),
            logs: AutoMissed.fill(store.logs, now: date, settings: settings),
            days: min(30, max(1, days)),
            nextAlarm: alarm,
            alarmSkipped: alarm.map { store.skippedAlarm?.matches($0) == true } ?? false,
            compact: size.height > 0 && size.height < 375
        )
    }

    /// Hours each timeline covers. iOS renders every entry before showing the widget, so after a
    /// tap a full day (~18 large widgets) took seconds; 6 hours is ~4–6 entries.
    static let timelineHours: Double = 6

    /// Entries for now and every moment the widget's content changes over the next few hours.
    static func timeline(days: Int = 21, size: CGSize = .zero) -> Timeline<SaffEntry> {
        let now = Date()
        let settings = SaffStore.shared.settings
        let dates = [now] + ScheduleEngine.events(from: now, hours: timelineHours, settings: settings)
        // Ask again when the window ends (not .atEnd, which would reload at once if no event falls in it).
        return Timeline(entries: dates.map { make(at: $0, days: days, size: size) }, policy: .after(now.addingTimeInterval(timelineHours * 3600)))
    }
}

struct SaffProvider: TimelineProvider {
    func placeholder(in context: Context) -> SaffEntry { .make(at: Date()) }

    func getSnapshot(in context: Context, completion: @escaping (SaffEntry) -> Void) {
        completion(.make(at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SaffEntry>) -> Void) {
        completion(SaffEntry.timeline())
    }
}

/// Home screen widget provider: same timeline, plus the "Edit Widget" options.
struct SaffConfigurableProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SaffEntry { .make(at: Date()) }

    func snapshot(for configuration: SaffWidgetConfig, in context: Context) async -> SaffEntry {
        .make(at: Date(), days: configuration.days, size: context.displaySize)
    }

    func timeline(for configuration: SaffWidgetConfig, in context: Context) async -> Timeline<SaffEntry> {
        SaffEntry.timeline(days: configuration.days, size: context.displaySize)
    }
}
