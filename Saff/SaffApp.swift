import SwiftUI
import SaffCore
import WidgetKit

@main
struct SaffApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        #if DEBUG
        DemoMode.seedIfNeeded()
        #endif
        let model = AppModel()
        #if DEBUG
        if DemoMode.isOn { model.alarms.showDemoCount(settings: model.settings) }
        #endif
        _model = State(initialValue: model)
    }

    /// Demo screenshots shouldn't touch real alarms or show the permission prompt.
    private var alarmsEnabled: Bool {
        #if DEBUG
        return !DemoMode.isOn
        #else
        return true
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(SaffTheme.accent)
                .task {
                    guard alarmsEnabled else { return }
                    await model.alarms.sync(settings: model.settings)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                model.reload()
                // Opening Saff also brings the Health Buddy widgets up to date.
                Task {
                    if (try? await HealthBuddy.refresh(minAge: 60)) != nil { HealthBuddy.reloadWidgets() }
                }
                // Keep Maghrib's day-by-day alarms topped up.
                guard alarmsEnabled else { return }
                Task { await model.alarms.sync(settings: model.settings) }
            }
        }
    }
}

struct RootView: View {
    enum Screen: String { case today, stats, food, settings }

    @State private var selection: Screen = .today
    /// The Food tab needs Health Buddy, so it only shows once its link is set.
    @AppStorage(HealthBuddy.linkKey, store: UserDefaults(suiteName: SaffStore.appGroup)) private var healthLink = ""

    var body: some View {
        #if DEBUG
        if DemoMode.screen == "widgets" {
            WidgetGallery()
        } else {
            tabs.onAppear { selection = DemoMode.screen.flatMap(Screen.init(rawValue:)) ?? .today }
        }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
        TabView(selection: $selection) {
            Tab("Today", systemImage: "clock.fill", value: .today) { TodayView() }
            Tab("Stats", systemImage: "chart.bar.fill", value: .stats) { StatsView() }
            if !healthLink.isEmpty {
                Tab("Food", systemImage: "fork.knife", value: .food) { FoodView() }
            }
            Tab("Settings", systemImage: "gearshape.fill", value: .settings) { SettingsView() }
        }
    }
}

@Observable
final class AppModel {
    private let store = SaffStore.shared
    let alarms = AlarmScheduler()

    var settings: SaffSettings
    var logs: [String: [String: String]]

    init() {
        settings = store.settings
        logs = store.logs
    }

    /// Re-read shared storage (the widget may have logged something).
    func reload() {
        settings = store.settings
        logs = store.logs
    }

    /// What the user actually logged (nil = nothing saved).
    func loggedStatus(_ slot: PrayerSlot) -> PrayerStatus? {
        logs[slot.dayKey]?[slot.prayer.rawValue].flatMap(PrayerStatus.init(rawValue:))
    }

    /// The logged status, or Missed once the prayer's time has ended unlogged.
    func status(_ slot: PrayerSlot, now: Date = Date()) -> PrayerStatus? {
        AutoMissed.status(logged: loggedStatus(slot), slot: slot, now: now, startKey: AutoMissed.startKey(logs))
    }

    /// Logs with auto-missed filled in, for the heatmap and stats.
    func effectiveLogs(now: Date = Date()) -> PrayerLogs {
        AutoMissed.fill(logs, now: now, settings: settings)
    }

    func toggle(_ status: PrayerStatus, slot: PrayerSlot) {
        store.toggle(status, day: slot.dayKey, prayer: slot.prayer)
        logs = store.logs
        reloadPrayerWidgets()
    }

    func set(_ status: PrayerStatus?, day: String, prayer: Prayer) {
        store.set(status, day: day, prayer: prayer)
        logs = store.logs
        reloadPrayerWidgets()
    }

    /// Only Saff's prayer widgets; Health Buddy's would refetch from the network for nothing.
    private func reloadPrayerWidgets() {
        for kind in ["SaffHome", "SaffLock"] { WidgetCenter.shared.reloadTimelines(ofKind: kind) }
    }

    func update(_ change: (inout SaffSettings) -> Void) {
        change(&settings)
        store.settings = settings
        reloadPrayerWidgets()
        let s = settings
        Task { await alarms.sync(settings: s) }
    }
}
