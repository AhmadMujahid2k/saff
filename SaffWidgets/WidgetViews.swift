import SaffCore
import SwiftUI
import WidgetKit

// Widget views. Also compiled into the app (Debug) for the screenshot gallery.

struct HomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SaffEntry

    var body: some View {
        switch family {
        case .systemSmall: SmallView(entry: entry)
        case .systemLarge: LargeView(entry: entry)
        default: MediumView(entry: entry)
        }
    }
}

// MARK: - Building blocks

struct PrayerHeader: View {
    let entry: SaffEntry

    var body: some View {
        let slot = entry.headline
        HStack(spacing: 6) {
            Image(systemName: slot.prayer.symbol)
                .foregroundStyle(SaffTheme.accent)
            Text(slot.name)
                .fontWeight(.bold)
            if entry.moment.current == nil {
                Text("next").foregroundStyle(SaffTheme.tertiaryText)
            }
        }
        .font(.system(size: 15, design: .rounded))
        .foregroundStyle(.white)
    }
}

struct BigCountdown: View {
    let entry: SaffEntry
    var size: CGFloat = 30

    var body: some View {
        let c = entry.primaryCountdown
        VStack(alignment: .leading, spacing: 0) {
            Text(c.label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(SaffTheme.secondaryText)
            Text(timerInterval: entry.date...max(entry.date, c.target), countsDown: true)
                .font(.saffNumber(size, weight: .bold))
                .foregroundStyle(c.color)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
    }
}

/// "Qaza in 1:05:00" shown under the main countdown while waiting for jamaat.
struct SecondaryCountdown: View {
    let entry: SaffEntry

    var body: some View {
        if let slot = entry.moment.current, entry.date < slot.jamaat {
            HStack(spacing: 4) {
                Text("Qaza in")
                Text(timerInterval: entry.date...slot.end, countsDown: true)
                    .monospacedDigit()
            }
            .font(.system(size: 11, weight: .medium, design: .rounded))
            .foregroundStyle(SaffTheme.secondaryText)
        } else if let slot = entry.moment.current {
            Text("Ends \(SaffFormat.timeWithPeriod(slot.end, settings: entry.settings))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(SaffTheme.secondaryText)
        } else {
            Text("Jamaat \(SaffFormat.timeWithPeriod(entry.moment.next.jamaat, settings: entry.settings))")
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(SaffTheme.secondaryText)
        }
    }
}

struct LogButton: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SaffEntry
    let status: PrayerStatus
    var compact = false

    var body: some View {
        let target = entry.moment.target
        let isOn = entry.status(target) == status
        button {
            VStack(spacing: compact ? 2 : 4) {
                Image(systemName: status.symbol)
                    .font(.system(size: compact ? 12 : 14, weight: .semibold))
                Text(status.title)
                    .font(.system(size: compact ? 10 : 11, weight: .semibold, design: .rounded))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .foregroundStyle(mono ? .white.opacity(isOn ? 1 : 0.6) : (isOn ? .black : SaffTheme.color(status)))
            .background(
                mono ? .white.opacity(isOn ? 0.32 : 0.07)
                    : (isOn ? SaffTheme.color(status) : SaffTheme.color(status).opacity(0.14)),
                in: .rect(cornerRadius: 12, style: .continuous)
            )
        }
        .buttonStyle(.plain)
    }

    /// Monochrome turns solid fills white, which would hide the label: use see-through ones.
    private var mono: Bool { renderingMode != .fullColor }

    /// The real logging button only exists in the widget. The app compiles these views
    /// just for the Debug screenshot gallery, where the buttons do nothing.
    @ViewBuilder private func button(@ViewBuilder label: () -> some View) -> some View {
        #if WIDGET_EXTENSION
        let target = entry.moment.target
        Button(intent: LogPrayerIntent(day: target.dayKey, prayer: target.prayer, status: status), label: label)
        #else
        Button(action: {}, label: label)
        #endif
    }
}

/// The next alarm with a button to skip it once, or undo that.
struct SkipAlarm: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SaffEntry
    /// Just the bell and time, for the medium widget.
    var compact = false
    /// Height of the large widget's Skip button.
    var height: CGFloat = 26

    var body: some View {
        if let alarm = entry.nextAlarm {
            let skipped = entry.alarmSkipped
            let mono = renderingMode != .fullColor
            let raised = SaffTheme.raised(monochrome: mono)
            let time = compact
                ? SaffFormat.time(alarm.date, settings: entry.settings)
                : SaffFormat.timeWithPeriod(alarm.date, settings: entry.settings)
            if compact {
                button(alarm) {
                    HStack(spacing: 3) {
                        Image(systemName: skipped ? "bell.slash.fill" : "bell.fill")
                        Text(time).strikethrough(skipped)
                    }
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(skipped ? SaffTheme.color(.late) : SaffTheme.secondaryText)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(raised, in: .capsule)
                }
                .accessibilityLabel(skipped ? "Undo skipping the \(alarm.name) alarm" : "Skip the \(alarm.name) alarm at \(time)")
            } else {
                HStack(spacing: 6) {
                    Image(systemName: skipped ? "bell.slash.fill" : "bell.fill")
                        .foregroundStyle(skipped ? SaffTheme.color(.late) : SaffTheme.accent)
                    Text(skipped ? "\(alarm.name) alarm \(time) skipped" : "\(alarm.name) alarm \(time)")
                        .foregroundStyle(SaffTheme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 4)
                    button(alarm) {
                        Text(skipped ? "Undo" : "Skip")
                            .foregroundStyle(skipped && !mono ? .black : .white)
                            .padding(.horizontal, 14)
                            .frame(height: height)
                            .background(skipped ? (mono ? .white.opacity(0.3) : SaffTheme.color(.late)) : raised, in: .capsule)
                    }
                }
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .padding(.leading, 6)
            }
        }
    }

    private func button(_ alarm: AlarmRing, @ViewBuilder label: () -> some View) -> some View {
        #if WIDGET_EXTENSION
        Button(intent: SkipAlarmIntent(alarm), label: label).buttonStyle(.plain)
        #else
        Button(action: {}, label: label).buttonStyle(.plain)
        #endif
    }
}

struct TodayDots: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SaffEntry

    var body: some View {
        HStack(spacing: 5) {
            ForEach(entry.moment.today.slots) { slot in
                VStack(spacing: 3) {
                    Circle()
                        .fill(SaffTheme.color(entry.status(slot), monochrome: renderingMode != .fullColor))
                        .frame(width: 9, height: 9)
                    Text(slot.prayer.initial)
                        .font(.system(size: 8, weight: .semibold, design: .rounded))
                        .foregroundStyle(entry.moment.current?.id == slot.id ? .white : SaffTheme.tertiaryText)
                }
            }
        }
    }
}

// MARK: - Small

struct SmallView: View {
    let entry: SaffEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            PrayerHeader(entry: entry)
            Spacer(minLength: 0)
            BigCountdown(entry: entry, size: 28)
            SecondaryCountdown(entry: entry)
            Spacer(minLength: 0)
            TodayDots(entry: entry)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Medium

struct MediumView: View {
    let entry: SaffEntry

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    PrayerHeader(entry: entry)
                    Spacer(minLength: 0)
                    SkipAlarm(entry: entry, compact: true)
                }
                .lineLimit(1)
                BigCountdown(entry: entry, size: 30)
                SecondaryCountdown(entry: entry)
                Spacer(minLength: 0)
                TimesRow(entry: entry, slot: entry.headline)
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Log \(entry.moment.target.name)")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(SaffTheme.tertiaryText)
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        LogButton(entry: entry, status: .jamaat)
                        LogButton(entry: entry, status: .alone)
                    }
                    GridRow {
                        LogButton(entry: entry, status: .late)
                        LogButton(entry: entry, status: .missed)
                    }
                }
            }
            .frame(width: 140)
        }
    }
}

struct TimesRow: View {
    let entry: SaffEntry
    let slot: PrayerSlot

    var body: some View {
        HStack(spacing: 10) {
            item("Start", slot.start, .white)
            item("Jamaat", slot.jamaat, SaffTheme.accent)
            item("End", slot.end, SaffTheme.secondaryText)
        }
    }

    private func item(_ label: String, _ date: Date, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 9, weight: .semibold, design: .rounded))
                .foregroundStyle(SaffTheme.tertiaryText)
            Text(SaffFormat.time(date, settings: entry.settings))
                .font(.saffNumber(13))
                .foregroundStyle(color)
        }
    }
}

// MARK: - Large

struct LargeView: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let entry: SaffEntry

    var body: some View {
        content(compact: entry.compact)
    }

    private func content(compact: Bool) -> some View {
        let s = entry.settings
        let mono = renderingMode != .fullColor
        return VStack(alignment: .leading, spacing: compact ? 5 : 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(SaffFormat.gregorian(entry.date, settings: s, style: "EEE d MMM"))
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text(entry.hijri)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(SaffTheme.accent)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }

            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    PrayerHeader(entry: entry)
                    BigCountdown(entry: entry, size: compact ? 24 : 30)
                }
                Spacer(minLength: 8)
                SecondaryCountdown(entry: entry)
                    .padding(.bottom, 6)
            }

            HStack(spacing: 6) {
                ForEach(PrayerStatus.allCases) { LogButton(entry: entry, status: $0, compact: true) }
            }
            .frame(height: compact ? 32 : 40)

            VStack(spacing: compact ? 1 : 3) {
                ForEach(entry.moment.today.slots) { slot in
                    let isCurrent = entry.moment.current?.id == slot.id
                    HStack {
                        Circle().fill(SaffTheme.color(entry.status(slot), monochrome: mono)).frame(width: 7, height: 7)
                        Text(slot.name)
                            .font(.system(size: 12, weight: isCurrent ? .bold : .medium, design: .rounded))
                            .foregroundStyle(.white)
                        Spacer()
                        Text(SaffFormat.time(slot.start, settings: s)).frame(width: 38, alignment: .trailing)
                        Text(SaffFormat.time(slot.jamaat, settings: s)).foregroundStyle(SaffTheme.accent).frame(width: 38, alignment: .trailing)
                        Text(SaffFormat.time(slot.end, settings: s)).foregroundStyle(SaffTheme.secondaryText).frame(width: 38, alignment: .trailing)
                    }
                    .font(.saffNumber(12, weight: .medium))
                    .padding(.horizontal, 6)
                    .padding(.vertical, compact ? 1 : 2)
                    .background(isCurrent ? SaffTheme.raised(monochrome: mono) : .clear, in: .rect(cornerRadius: 6))
                }
            }

            SkipAlarm(entry: entry, height: compact ? 22 : 26)

            Spacer(minLength: 0)

            HStack(alignment: .bottom) {
                let keys = StatsEngine.dayKeys(last: entry.days, now: entry.date, settings: s)
                // Columns stretch to fill the width beside the percentage, for any number of days.
                HeatmapView(dayKeys: keys, logs: entry.logs, cell: compact ? 6 : 9, spacing: entry.days > 21 ? 2 : 3, showLabels: false, fillWidth: true, monochrome: mono)
                    .frame(maxWidth: .infinity)
                    .padding(.trailing, 12)
                let stats = StatsEngine.compute(dayKeys: keys, logs: entry.logs)
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(stats.prayedPercent)%")
                        .font(.saffNumber(compact ? 18 : 22, weight: .bold))
                        .foregroundStyle(SaffTheme.color(.jamaat))
                    Text("prayed · \(entry.days)d")
                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                        .foregroundStyle(SaffTheme.tertiaryText)
                }
            }
        }
    }
}

// MARK: - Lock screen

struct LockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SaffEntry

    var body: some View {
        let c = entry.primaryCountdown
        let slot = entry.headline
        switch family {
        case .accessoryCircular:
            if let current = entry.moment.current {
                ProgressView(timerInterval: current.start...current.end, countsDown: true) {
                    Text(current.prayer.initial)
                } currentValueLabel: {
                    Text(current.prayer.initial).font(.system(size: 18, weight: .bold, design: .rounded))
                }
                .progressViewStyle(.circular)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Text(slot.prayer.initial).font(.system(size: 16, weight: .bold, design: .rounded))
                        Text(SaffFormat.time(slot.start, settings: entry.settings)).font(.saffNumber(11))
                    }
                }
            }
        case .accessoryInline:
            Text("\(slot.name) · Jamaat \(SaffFormat.timeWithPeriod(slot.jamaat, settings: entry.settings))")
        default:
            VStack(alignment: .leading, spacing: 0) {
                Label(slot.name, systemImage: slot.prayer.symbol)
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                HStack(spacing: 4) {
                    Text(c.label)
                    Text(timerInterval: entry.date...max(entry.date, c.target), countsDown: true)
                        .monospacedDigit()
                }
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                Text("Jamaat \(SaffFormat.time(slot.jamaat, settings: entry.settings)) · Ends \(SaffFormat.time(slot.end, settings: entry.settings))")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
