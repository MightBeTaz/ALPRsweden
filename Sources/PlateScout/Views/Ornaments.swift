import SwiftUI

// Small, lightweight UI pieces: ASCII art, the age label, a spinner, a scan line.
// All animations are cheap (opacity/offset only) and stop under Reduce Motion.

enum ASCII {
    static let logo = "▞▚ PLATESCOUT"

    static let police = "[!]  P O L I C E  [!]"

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

// MARK: - Abstract field

/// An abstract ASCII "wave field": overlapping sine waves rendered as a
/// character-density grid. The densest cells are drawn on a second, aligned
/// layer in the accent colour. One string per layer per frame (~640 glyphs at
/// 15 fps), so it is very cheap. Slows down when idle, static under Reduce Motion.
struct AsciiField: View {
    var cols = 40
    var rows = 15
    var active = true
    var accent: Color
    var base: Color
    var font: Font
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let ramp = Array(" .:-=+*#")

    var body: some View {
        TimelineView(.periodic(from: .now, by: reduceMotion ? 3600 : 1.0 / 15)) { ctx in
            let t = reduceMotion ? 0 : ctx.date.timeIntervalSinceReferenceDate * (active ? 1 : 0.25)
            let (lo, hi) = Self.frame(cols: cols, rows: rows, t: t)
            ZStack(alignment: .topLeading) {
                Text(lo).foregroundStyle(base)
                Text(hi).foregroundStyle(accent)
            }
            .font(font)
            .fixedSize()
        }
        .accessibilityHidden(true)
    }

    /// Builds the two aligned layers: low/mid densities, and the top band.
    static func frame(cols: Int, rows: Int, t: Double) -> (String, String) {
        let cx = Double(cols) / 2, cy = Double(rows) / 2
        var lo = "", hi = ""
        lo.reserveCapacity((cols + 1) * rows); hi.reserveCapacity((cols + 1) * rows)
        for y in 0..<rows {
            for x in 0..<cols {
                // Monospace cells are ~2x taller than wide; halve x for round ripples.
                let fx = Double(x) * 0.5, fy = Double(y)
                let dx = fx - cx * 0.5, dy = fy - cy
                var v = sin(fx * 0.55 + t * 0.9)
                v += sin(fy * 0.45 - t * 0.7)
                v += sin((fx + fy) * 0.32 + t * 0.5)
                v += sin((dx * dx + dy * dy).squareRoot() * 0.9 - t * 1.6)
                let n = (v + 4) / 8  // 0...1
                let i = min(ramp.count - 1, max(0, Int(n * Double(ramp.count))))
                let ch = ramp[i]
                if i >= ramp.count - 2 { lo.append(" "); hi.append(ch) }
                else { lo.append(ch); hi.append(" ") }
            }
            if y < rows - 1 { lo.append("\n"); hi.append("\n") }
        }
        return (lo, hi)
    }
}

