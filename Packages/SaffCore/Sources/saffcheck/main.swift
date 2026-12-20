import Foundation
import SaffCore

// Prints today's schedule and the current moment, to sanity-check the core logic.
let settings = SaffSettings.default
let now = Date()
let today = ScheduleEngine.schedule(for: now, settings: settings)

print("Lahore — \(SaffFormat.gregorian(now, settings: settings)) · \(SaffFormat.hijri(now, settings: settings))")
print("Sunrise \(SaffFormat.timeWithPeriod(today.sunrise, settings: settings))")
for slot in today.slots {
    let t = { SaffFormat.timeWithPeriod($0, settings: settings) }
    print("\(slot.prayer.name.padding(toLength: 8, withPad: " ", startingAt: 0)) start \(t(slot.start))  jamaat \(t(slot.jamaat))  end \(t(slot.end))")
}

let m = ScheduleEngine.moment(at: now, settings: settings)
print("Current: \(m.current?.prayer.name ?? "none") · Next: \(m.next.prayer.name) · Log target: \(m.target.prayer.name) (\(m.target.dayKey))")
print("Next widget refreshes: \(ScheduleEngine.events(from: now, settings: settings).prefix(5).map { SaffFormat.timeWithPeriod($0, settings: settings) })")

// Store round-trip in a throwaway suite.
let store = SaffStore(defaults: UserDefaults(suiteName: "saffcheck.\(UUID())")!)
store.toggle(.jamaat, day: m.target.dayKey, prayer: m.target.prayer)
precondition(store.status(day: m.target.dayKey, prayer: m.target.prayer) == .jamaat)
store.toggle(.jamaat, day: m.target.dayKey, prayer: m.target.prayer)
precondition(store.status(day: m.target.dayKey, prayer: m.target.prayer) == nil)
store.set(.late, day: m.target.dayKey, prayer: .fajr)
let stats = StatsEngine.compute(dayKeys: StatsEngine.dayKeys(last: 7, now: now, settings: settings), logs: store.logs)
print("Stats check: logged \(stats.logged), late \(stats.percent(.late))%")

// Auto-missed: ended + unlogged = missed, from the first logged day; running/future prayers stay empty.
let cal = ScheduleEngine.calendar(settings)
let d0 = cal.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 12))!
let k0 = ScheduleEngine.dayKey(d0, settings: settings)
let k1 = ScheduleEngine.dayKey(cal.date(byAdding: .day, value: 1, to: d0)!, settings: settings)
let k2 = ScheduleEngine.dayKey(cal.date(byAdding: .day, value: 2, to: d0)!, settings: settings)
let day2 = ScheduleEngine.schedule(for: cal.date(byAdding: .day, value: 2, to: d0)!, settings: settings)
let duringAsr = day2.slot(.asr).start.addingTimeInterval(60)
let filled = AutoMissed.fill([k0: ["isha": "jamaat"]], now: duringAsr, settings: settings)
precondition(filled[k0] == ["fajr": "missed", "dhuhr": "missed", "asr": "missed", "maghrib": "missed", "isha": "jamaat"])
precondition(filled[k1]?.count == 5 && filled[k1]?.values.allSatisfy { $0 == "missed" } == true)
precondition(filled[k2] == ["fajr": "missed", "dhuhr": "missed"], "Asr is running, so only Fajr and Dhuhr: \(filled[k2] ?? [:])")
// Just after midnight yesterday's Isha is still running, so it must not be missed yet.
let afterMidnight = cal.date(from: DateComponents(year: 2026, month: 11, day: 13, hour: 0, minute: 30))!
precondition(AutoMissed.fill([k0: ["fajr": "jamaat"]], now: afterMidnight, settings: settings)[k2]?["isha"] == nil)
precondition(AutoMissed.status(logged: nil, slot: day2.slot(.dhuhr), now: duringAsr, startKey: k0) == .missed)
precondition(AutoMissed.status(logged: .late, slot: day2.slot(.dhuhr), now: duringAsr, startKey: k0) == .late)
precondition(AutoMissed.status(logged: nil, slot: day2.slot(.dhuhr), now: duringAsr, startKey: nil) == nil)
precondition(AutoMissed.fill([:], now: duringAsr, settings: settings).isEmpty)
let mixed = StatsEngine.compute(dayKeys: [k0], logs: ["\(k0)": ["fajr": "jamaat", "dhuhr": "alone", "asr": "late", "maghrib": "missed"]])
precondition(mixed.prayedPercent == 75, "prayed % should exclude only missed")
print("Auto-missed check: OK")

// Jumu'ah: Friday's Dhuhr uses its own time; other days keep Dhuhr's.
var jsettings = settings
jsettings.jumuah = SaffSettings.defaultJumuah
let friday = cal.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!
let thursday = cal.date(from: DateComponents(year: 2026, month: 11, day: 19, hour: 12))!
let fri = ScheduleEngine.schedule(for: friday, settings: jsettings).slot(.dhuhr)
let thu = ScheduleEngine.schedule(for: thursday, settings: jsettings).slot(.dhuhr)
precondition(fri.isJumuah && fri.name == "Jumu'ah" && cal.component(.hour, from: fri.jamaat) == 13 && cal.component(.minute, from: fri.jamaat) == 30)
precondition(!thu.isJumuah && thu.name == "Dhuhr" && cal.component(.minute, from: thu.jamaat) == 30)
precondition(!ScheduleEngine.schedule(for: friday, settings: settings).slot(.dhuhr).isJumuah)
print("Jumu'ah check: OK")

// Next alarm and skipping one ring.
func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
    cal.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour, minute: minute))!
}
let thuRing = AlarmPlan.next(after: at(19, 13, 0), settings: jsettings)!
precondition(thuRing.name == "Dhuhr" && thuRing.date == at(19, 13, 20))
precondition(AlarmPlan.next(after: thuRing.date, settings: jsettings)?.prayer == .asr, "moves on once it rings")
let friRing = AlarmPlan.next(after: at(20, 12, 0), settings: jsettings)!
precondition(friRing.name == "Jumu'ah" && friRing.date == at(20, 13, 0))
precondition(AlarmPlan.next(after: at(19, 23, 0), settings: jsettings)?.date == at(20, 5, 25), "late evening: tomorrow's Fajr")
precondition(!thuRing.matches(friRing), "a skip covers one day only")
var moved = jsettings
moved.setConfig(PrayerConfig(jamaat: .fixed(hour: 13, minute: 15)), for: .dhuhr)
precondition(!thuRing.matches(AlarmPlan.next(after: at(19, 13, 0), settings: moved)!), "a new jamaat time drops the old skip")
var silent = settings
for p in Prayer.allCases { var c = silent.config(p); c.alarmEnabled = false; silent.setConfig(c, for: p) }
precondition(AlarmPlan.next(after: now, settings: silent) == nil)
precondition(ScheduleEngine.events(from: at(19, 13, 0), hours: 6, settings: jsettings).contains(thuRing.date))
store.skippedAlarm = thuRing
precondition(store.skippedAlarm?.matches(thuRing) == true)
store.skippedAlarm = nil
precondition(store.skippedAlarm == nil)
print("Skip alarm check: OK")
print("OK")
