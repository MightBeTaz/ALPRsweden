import AppKit
import SwiftUI
import PlateScoutCore

/// The main "quick view" of the current vehicle. Content scales with the pane,
/// down to phone widths.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// Height of the vehicle details at scale 1, measured from the last layout.
    @State private var naturalHeight: CGFloat = 0

    /// Smallest scale used to fit the height; below this the pane scrolls instead.
    private static let minFitScale: CGFloat = 0.62

    var body: some View {
        GeometryReader { geo in
            let showingReport = !model.isLookingUp && model.current != nil
            // Width-based scale: 1.0 at ~820 pt, 0.62 on phone widths, up to 1.5 on big screens.
            let widthScale = min(max(geo.size.width / 820, 0.62), 1.5)
            // Height-based scale: the largest that fits the whole details list without scrolling.
            let fitScale = naturalHeight > 0 ? geo.size.height / naturalHeight : widthScale
            let s = showingReport ? max(Self.minFitScale, min(widthScale, fitScale)) : widthScale
            let scaled = theme.scaled(s)
            ScrollView {
                VStack(alignment: .leading, spacing: scaled.spacing * 1.5) {
                    if model.isLookingUp, let plate = model.lookingUpPlate {
                        LoadingView(plate: plate)
                            .transition(.opacity)
                    } else if let report = model.current {
                        VehicleReportView(report: report, narrow: geo.size.width < 560)
                            .id(report.plate)
                            .transition(.opacity.combined(with: .offset(y: 14)))
                    } else {
                        EmptyStateView()
                            .frame(minHeight: max(0, geo.size.height - scaled.padding * 3))
                    }
                }
                .padding(.horizontal, scaled.padding * (geo.size.width < 560 ? 1 : 2))
                .padding(.vertical, scaled.padding * 1.5)
                .background {
                    // Report the content height normalised to scale 1.
                    GeometryReader { g in
                        Color.clear.preference(key: ContentHeightKey.self, value: g.size.height / s)
                    }
                }
                .frame(maxWidth: 1100 * s, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            .environment(\.theme, scaled)
            .onPreferenceChange(ContentHeightKey.self) { h in
                // Only react to real changes (6 %), so re-wrapped text can't make it oscillate.
                guard showingReport, h > 0 else { return }
                if naturalHeight == 0 || abs(h - naturalHeight) / naturalHeight > 0.06 { naturalHeight = h }
            }
        }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.4), value: model.current?.plate)
        .animation(.easeOut(duration: 0.22), value: model.isLookingUp)
    }
}

private struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        ViewThatFits(in: .horizontal) {
            // Wide: headline left, framed car right.
            HStack(alignment: .center, spacing: 48 * theme.scale) {
                headline
                Spacer(minLength: 0)
                CarViewfinder(live: model.camera.isRunning)
            }
            // Narrow: stacked, car first.
            VStack(alignment: .leading, spacing: 28 * theme.scale) {
                CarViewfinder(live: model.camera.isRunning)
                headline
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var headline: some View {
        VStack(alignment: .leading, spacing: 22 * theme.scale) {
            Text("Point a camera\nat a plate.")
                .font(theme.display(64, .bold))
                .tracking(theme.tightTracking(64))
                .lineSpacing(-8 * theme.scale)
                .foregroundStyle(theme.text)
                .minimumScaleFactor(0.5)
                .fixedSize(horizontal: false, vertical: true)

            HStack(alignment: .top, spacing: 16) {
                Text("[00]").foregroundStyle(theme.accent)
                Text("Vehicle details from biluppgifter.se appear here the moment a plate is recognised. You can also type one in the sidebar.")
                    .foregroundStyle(theme.textMuted)
                    .frame(maxWidth: 420 * theme.scale, alignment: .leading)
            }
            .font(theme.mono(12))

            if case .unavailable(let why) = model.engineStatus {
                Text(why).font(theme.mono(11)).foregroundStyle(theme.danger)
            }
        }
    }
}

/// The ASCII car inside a viewfinder: accent corner brackets, a sweeping scan
/// line, accent-tinted plate characters and an "awaiting plate" caption.
struct CarViewfinder: View {
    var live: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 12 * theme.scale) {
            ZStack {
                carText
                    .font(theme.mono(12))
                    .fixedSize()
                    .padding(.horizontal, 26 * theme.scale)
                    .padding(.vertical, 22 * theme.scale)
                    .overlay { CornerBrackets(color: theme.accent, length: 16 * theme.scale) }
                if live { ScanLine(color: theme.accent).padding(.vertical, 10 * theme.scale) }
            }
            .fixedSize()

            HStack(spacing: 8) {
                Text(live ? "[SCAN]" : "[IDLE]").foregroundStyle(live ? theme.accent : theme.textMuted)
                Text("AWAITING PLATE").foregroundStyle(theme.textMuted)
                if live { BlinkingCursor(color: theme.accent) }
            }
            .font(theme.mono(11, .medium))
            .padding(.leading, 4)
        }
    }

    /// Muted car with the plate characters tinted in the accent colour.
    private var carText: Text {
        let car = ASCII.car
        guard let r = car.range(of: "ABC 12D") else {
            return Text(car).foregroundColor(theme.textMuted.opacity(0.75))
        }
        return Text(car[..<r.lowerBound]).foregroundColor(theme.textMuted.opacity(0.75))
            + Text(car[r]).foregroundColor(theme.accent)
            + Text(car[r.upperBound...]).foregroundColor(theme.textMuted.opacity(0.75))
    }
}

/// Four L-shaped corners, like a camera viewfinder.
struct CornerBrackets: View {
    var color: Color
    var length: CGFloat
    var body: some View {
        Canvas { ctx, size in
            var p = Path()
            let l = length, w = size.width, h = size.height
            p.move(to: CGPoint(x: 0, y: l)); p.addLine(to: .zero); p.addLine(to: CGPoint(x: l, y: 0))
            p.move(to: CGPoint(x: w - l, y: 0)); p.addLine(to: CGPoint(x: w, y: 0)); p.addLine(to: CGPoint(x: w, y: l))
            p.move(to: CGPoint(x: w, y: h - l)); p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: w - l, y: h))
            p.move(to: CGPoint(x: l, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.addLine(to: CGPoint(x: 0, y: h - l))
            ctx.stroke(p, with: .color(color), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

/// A block cursor that blinks once a second.
struct BlinkingCursor: View {
    var color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
            let on = reduceMotion || Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0
            Text("█").foregroundStyle(color).opacity(on ? 1 : 0)
        }
    }
}

struct LoadingView: View {
    let plate: String
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 18 * theme.scale) {
            PlateBadge(plate: plate, size: .large)
            Text(SwedishPlate.formatted(plate))
                .font(theme.display(72, .bold))
                .tracking(theme.tightTracking(72))
                .foregroundStyle(theme.text.opacity(0.18))
                .minimumScaleFactor(0.5)
            HStack(spacing: 8) {
                AsciiSpinner().foregroundStyle(theme.accent)
                Text("QUERYING BILUPPGIFTER.SE").foregroundStyle(theme.textMuted)
            }
            .font(theme.mono(12, .medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct VehicleReportView: View {
    let report: VehicleReport
    var narrow = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    private var police: Bool { model.policeStatus[report.plate] == true }
    private var facts: VehiclePageFacts? { model.pageFacts[report.plate] }
    private var checking: Bool { model.police.checking == report.plate }
    private var pending: String { checking ? "Checking…" : "Unknown" }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing * 2) {
            header

            if report.isFound {
                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel(index: 1, title: "Vehicle").padding(.bottom, 6)
                    if let y = report.vehicle?.modelYear { SpecRow(label: "Model year", value: String(y)) }
                    if let t = report.vehicle?.type { SpecRow(label: "Type", value: SwedishTerms.vehicleType(t)) }
                    if let c = report.vehicle?.color {
                        SpecRow(label: "Colour", value: SwedishTerms.colour(c), swatch: SwedishColor.color(for: c))
                    }
                    if let f = report.vehicle?.fuel { SpecRow(label: "Fuel", value: SwedishTerms.fuel(f)) }
                }

                VStack(alignment: .leading, spacing: 0) {
                    SectionLabel(index: 2, title: "Status").padding(.bottom, 6)
                    SpecRow(label: "Road use", value: roadUseText,
                            highlight: facts?.registeredForRoadUse == false ? theme.warning : nil)
                    SpecRow(label: "Stolen", value: stolenText,
                            highlight: facts?.reportedStolen == true ? theme.danger : nil)
                    SpecRow(label: "Police", value: policeText, highlight: police ? theme.danger : nil)
                }
            } else {
                notFound
            }

            Text("// DATA: BILUPPGIFTER.SE · \(report.fetchedAt.formatted(date: .omitted, time: .shortened))")
                .font(theme.mono(10))
                .foregroundStyle(theme.textMuted)
        }
    }

    private var roadUseText: String {
        guard let status = facts?.status else { return pending }
        return SwedishTerms.status(status)
    }

    private var stolenText: String {
        guard let facts else { return pending }
        return facts.reportedStolen ? "Reported stolen" : "No report on biluppgifter.se"
    }

    private var policeText: String {
        switch model.policeStatus[report.plate] {
        case .some(true): return "May belong to the police"
        case .some(false): return "No"
        case .none: return pending
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14 * theme.scale) {
            HStack(alignment: .center, spacing: 10) {
                PlateBadge(plate: report.plate, size: .large)
                if facts?.reportedStolen == true {
                    Text("STOLEN")
                        .font(theme.mono(13, .heavy))
                        .tracking(3)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(theme.danger, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
                if police {
                    Text("POLICE")
                        .font(theme.mono(13, .heavy))
                        .tracking(3)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(theme.danger, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        .transition(.scale.combined(with: .opacity))
                }
                Spacer(minLength: 0)
                if !narrow { cropView }
            }

            Text(report.vehicle?.name ?? "Unknown vehicle")
                .font(theme.display(68, .bold))
                .tracking(theme.tightTracking(68))
                .lineSpacing(-10 * theme.scale)
                .foregroundStyle(theme.text)
                .lineLimit(3)
                .minimumScaleFactor(0.45)
                .textSelection(.enabled)

            Text(subtitle.uppercased())
                .font(theme.mono(12, .medium))
                .foregroundStyle(theme.textMuted)
                .tracking(0.6)

            if narrow { cropView }

            Rectangle().fill(police ? theme.danger : theme.accent).frame(width: 56 * theme.scale, height: 3)
        }
        .animation(.spring(duration: 0.3), value: police)
    }

    @ViewBuilder private var cropView: some View {
        if let crop = model.currentCrop {
            Image(decorative: crop, scale: 1)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: 220 * theme.scale, maxHeight: 80 * theme.scale)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(theme.border))
        }
    }

    private var subtitle: String {
        guard let v = report.vehicle else { return "no vehicle found for this plate" }
        return [v.modelYear.map(String.init), v.type.map(SwedishTerms.vehicleType),
                v.color.map(SwedishTerms.colour), v.fuel.map(SwedishTerms.fuel)]
            .compactMap { $0 }.joined(separator: " — ")
    }

    private var notFound: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(index: 1, title: "No vehicle found")
            Text("biluppgifter.se has no vehicle with this registration number. The plate may have been misread. Try again or type it in the sidebar.")
                .font(theme.font(14))
                .foregroundStyle(theme.textMuted)
        }
    }
}

/// One editorial spec row: mono label on the left, bold value on the right,
/// hairline underneath. Values are highlighted (accent/red) when they matter.
struct SpecRow: View {
    var label: String
    var value: String
    var swatch: Color? = nil
    var highlight: Color? = nil
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label.uppercased())
                .font(theme.mono(11, .medium))
                .foregroundStyle(highlight ?? theme.textMuted)
                .tracking(0.8)
            Spacer(minLength: 8)
            if let swatch {
                Circle().fill(swatch).frame(width: 12 * theme.scale, height: 12 * theme.scale)
                    .overlay(Circle().strokeBorder(theme.border))
                    .alignmentGuide(.firstTextBaseline) { d in d[.bottom] - 1 }
            }
            Text(value)
                .font(theme.font(22, .semibold))
                .tracking(-0.02 * 22 * theme.scale)
                .foregroundStyle(highlight ?? theme.text)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.vertical, 12 * theme.scale)
        .padding(.horizontal, hovering ? 8 : 0)
        .background(hovering ? theme.surfaceRaised.opacity(0.6) : .clear)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.border).frame(height: 1) }
        .onHover { hovering = $0 }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.3), value: hovering)
    }
}

/// Maps the Swedish colour names returned by biluppgifter.se to swatches.
enum SwedishColor {
    static func color(for name: String) -> Color? {
        switch name.lowercased() {
        case "vit": return .white
        case "svart": return .black
        case "grå": return Color(white: 0.55)
        case "silver": return Color(white: 0.78)
        case "blå": return Color(red: 0.15, green: 0.35, blue: 0.8)
        case "röd": return Color(red: 0.8, green: 0.12, blue: 0.12)
        case "grön": return Color(red: 0.15, green: 0.55, blue: 0.25)
        case "gul": return Color(red: 0.98, green: 0.82, blue: 0.1)
        case "brun": return Color(red: 0.45, green: 0.28, blue: 0.15)
        case "beige": return Color(red: 0.89, green: 0.82, blue: 0.68)
        case "orange": return .orange
        case "lila": return .purple
        case "rosa": return .pink
        case "turkos": return Color(red: 0.1, green: 0.7, blue: 0.7)
        case "guld": return Color(red: 0.83, green: 0.68, blue: 0.21)
        default: return nil
        }
    }

    static func fuelSymbol(_ fuel: String) -> String {
        let f = fuel.lowercased()
        if f == "el" { return "bolt.car" }
        if f.contains("hybrid") { return "leaf" }
        return "fuelpump"
    }
}

/// A Swedish (EU-style) licence plate. Large plates follow the theme scale.
struct PlateBadge: View {
    enum Size { case small, large }
    let plate: String
    var size: Size = .large
    @Environment(\.theme) private var theme

    var body: some View {
        let h: CGFloat = size == .large ? 58 * theme.scale : 24
        HStack(spacing: 0) {
            VStack(spacing: size == .large ? 4 : 1) {
                EUStars().frame(width: h * 0.32, height: h * 0.32)
                Text("S").font(.system(size: h * 0.26, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: h * 0.42, height: h)
            .background(Color(red: 0.0, green: 0.2, blue: 0.6))

            Text(SwedishPlate.formatted(plate))
                .font(.system(size: h * 0.62, weight: .bold, design: .default))
                .tracking(h * 0.03)
                .monospacedDigit()
                .foregroundStyle(.black)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(.horizontal, h * 0.22)
                .frame(height: h)
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: h * 0.1, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: h * 0.1, style: .continuous).strokeBorder(.black, lineWidth: max(1, h * 0.035)))
        .fixedSize()
        .accessibilityLabel("Plate \(plate)")
    }
}

private struct EUStars: View {
    var body: some View {
        Canvas { ctx, size in
            let r = min(size.width, size.height) / 2 * 0.8
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let dot = max(1, r * 0.22)
            for i in 0..<12 {
                let a = Double(i) / 12 * 2 * .pi
                let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - dot / 2, y: p.y - dot / 2, width: dot, height: dot)),
                         with: .color(Color(red: 1, green: 0.8, blue: 0)))
            }
        }
    }
}
