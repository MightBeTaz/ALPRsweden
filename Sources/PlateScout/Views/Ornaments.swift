import SwiftUI

// Small, lightweight UI pieces: ASCII art, the age label, a spinner, a scan line.
// All animations are cheap (opacity/offset only) and stop under Reduce Motion.

enum ASCII {
    static let car = #"""
            ________________
       ____/   |   ||   |   \____
      /  _     |   ||   |     _  \=
     '--(_)---------------------(_)-'
    """#

    static let logo = "▞▚ PLATESCOUT"

    static let police = "[!]  P O L I S  [!]"

    /// `── title ───────` style section rule.
    static func rule(_ title: String, width: Int = 26) -> String {
        let head = "── \(title) "
        return head + String(repeating: "─", count: max(2, width - head.count))
    }
}

// MARK: - Age label

/// Ticks every second for the first minute, then in 5-second steps
/// (minute steps after an hour). One TimelineView per row, no global timer.
struct AgeLabel: View {
    let date: Date

    var body: some View {
        TimelineView(AgeSchedule(start: date)) { ctx in
            Text(Self.format(ctx.date.timeIntervalSince(date), date: date))
                .monospacedDigit()
        }
    }

    static func format(_ age: TimeInterval, date: Date) -> String {
        let a = max(0, Int(age))
        if a < 60 { return "\(a)s ago" }
        if a < 3600 { return String(format: "%dm %02ds ago", a / 60, (a % 60) / 5 * 5) }
        if a < 86_400 { return String(format: "%dh %02dm ago", a / 3600, (a % 3600) / 60) }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}

struct AgeSchedule: TimelineSchedule {
    let start: Date

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnySequence<Date> {
        let start = self.start
        return AnySequence(sequence(first: startDate) { previous in
            let age = previous.timeIntervalSince(start)
            let step: TimeInterval = age < 60 ? 1 : (age < 3600 ? 5 : 60)
            // Align to start + k·step so every row flips on clean boundaries.
            return start.addingTimeInterval((floor(age / step) + 1) * step)
        })
    }
}

// MARK: - Spinner

/// Braille spinner, only alive while on screen.
struct AsciiSpinner: View {
    private static let frames = Array("⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏")
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 1 : 0.09)) { ctx in
            let i = Int(ctx.date.timeIntervalSinceReferenceDate / 0.09) % Self.frames.count
            Text(String(Self.frames[reduceMotion ? 0 : i]))
        }
    }
}

// MARK: - Scan line

/// A soft accent line sweeping top→bottom over its container.
struct ScanLine: View {
    var color: Color
    var duration: Double = 2.4
    @State private var down = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            LinearGradient(colors: [color.opacity(0), color.opacity(0.55), color.opacity(0)],
                           startPoint: .leading, endPoint: .trailing)
                .frame(height: 1.5)
                .shadow(color: color.opacity(0.6), radius: 4)
                .offset(y: down ? geo.size.height : 0)
                .opacity(reduceMotion ? 0 : 1)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: duration).repeatForever(autoreverses: true)) { down = true }
        }
    }
}

// MARK: - Pulse dot

struct PulseDot: View {
    var color: Color
    var active: Bool
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Circle().fill(color)
            .frame(width: 7, height: 7)
            .overlay(Circle().stroke(color.opacity(0.5), lineWidth: 1)
                .scaleEffect(pulse ? 2.4 : 1).opacity(pulse ? 0 : 0.8))
            .onAppear { start() }
            .onChange(of: active) { _, _ in start() }
    }

    private func start() {
        pulse = false
        guard active, !reduceMotion else { return }
        withAnimation(.easeOut(duration: 1.6).repeatForever(autoreverses: false)) { pulse = true }
    }
}

// MARK: - Editorial pieces

/// Rolls each letter up to an identical copy when `active` flips, staggered
/// 16 ms per letter (an editorial "glyph roll"). Cheap: one
/// offset animation per glyph.
struct RollText: View {
    let text: String
    var font: Font
    var tracking: CGFloat = 0
    var active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: tracking) {
            ForEach(Array(text.enumerated()), id: \.offset) { i, ch in
                let s = String(ch)
                Text(s).font(font).opacity(0)
                    .overlay(alignment: .top) {
                        GeometryReader { g in
                            VStack(spacing: 0) {
                                Text(s).font(font).frame(height: g.size.height)
                                Text(s).font(font).frame(height: g.size.height)
                            }
                            .offset(y: active && !reduceMotion ? -g.size.height : 0)
                            .animation(.timingCurve(0.65, 0, 0.25, 1, duration: 0.5).delay(Double(i) * 0.016),
                                       value: active)
                        }
                    }
                    .clipped()
            }
        }
        .accessibilityLabel(text)
    }
}

/// Text that resolves from ASCII noise, one letter after another.
struct ScrambleText: View {
    let text: String
    var font: Font
    var tracking: CGFloat = 0
    var start: Date
    var perLetter: Double = 0.055
    private static let noise = Array("▞▚█▓▒░#/\\<>*+")

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSince(start)
            let slice = Int(t * 30)
            let chars = text.enumerated().map { i, ch -> Character in
                if ch == " " || t >= Double(i) * perLetter + 0.25 { return ch }
                return Self.noise[(i * 7 + slice * 13) % Self.noise.count]
            }
            Text(String(chars)).font(font).tracking(tracking)
        }
    }
}

/// `SWE 14:32`, Stockholm time, updated once a minute.
struct LiveClock: View {
    @Environment(\.theme) private var theme
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        f.timeZone = TimeZone(identifier: "Europe/Stockholm")
        return f
    }()

    var body: some View {
        TimelineView(.everyMinute) { ctx in
            HStack(spacing: 6) {
                Text("SWE").foregroundStyle(theme.textMuted)
                Text(Self.formatter.string(from: ctx.date)).foregroundStyle(theme.text)
            }
            .font(theme.mono(11, .medium))
            .monospacedDigit()
        }
    }
}

/// `[01] VEHICLE ────────` section header.
struct SectionLabel: View {
    let index: Int
    let title: String
    var trailing: String? = nil
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 10) {
            Text(String(format: "[%02d]", index)).foregroundStyle(theme.accent)
            Text(title.uppercased()).foregroundStyle(theme.textMuted).tracking(1.2)
            Rectangle().fill(theme.border).frame(height: 1)
            if let trailing { Text(trailing.uppercased()).foregroundStyle(theme.textMuted) }
        }
        .font(theme.mono(11, .medium))
    }
}

/// The sidebar wordmark: stacked PLATE / SCOUT in heavy tight type that rolls
/// on hover, a live-status block and an ASCII signature line.
struct Wordmark: View {
    var live: Bool
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        let size: CGFloat = 34
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: -size * 0.18) {
                    RollText(text: "PLATE", font: .system(size: size, weight: .heavy),
                             tracking: -size * 0.05, active: hovering)
                        .foregroundStyle(theme.text)
                    RollText(text: "SCOUT", font: .system(size: size, weight: .heavy),
                             tracking: -size * 0.05, active: hovering)
                        .foregroundStyle(theme.accent)
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 3) {
                    Text("[SE]").foregroundStyle(theme.textMuted)
                    Text(live ? "● REC" : "○ IDLE").foregroundStyle(live ? theme.accent : theme.textMuted)
                }
                .font(theme.mono(10, .semibold))
                .padding(.top, 4)
            }
            Text("▞▚▞▚ ALPR/01 ── REAL-TIME PLATE INTEL")
                .font(theme.mono(9, .medium))
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
