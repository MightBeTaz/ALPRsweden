import AppKit
import SwiftUI
import PlateScoutCore

/// The main "quick view" of the current vehicle. Content scales with the pane.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        GeometryReader { geo in
            // 1.0 at ~820 pt wide, shrinking to 0.8 in small windows, growing to 1.5 on big screens.
            let s = min(max(geo.size.width / 820, 0.8), 1.5)
            let scaled = theme.scaled(s)
            ScrollView {
                VStack(alignment: .leading, spacing: scaled.spacing) {
                    if model.isLookingUp, let plate = model.lookingUpPlate {
                        LoadingCard(plate: plate)
                            .transition(.opacity)
                    } else if let report = model.current {
                        VehicleReportView(report: report)
                            .id(report.plate)
                            .transition(.opacity.combined(with: .offset(y: 10)))
                    } else {
                        EmptyStateView()
                            .frame(minHeight: max(0, geo.size.height - scaled.padding * 3))
                    }
                }
                .padding(scaled.padding * 1.5)
                .frame(maxWidth: 980 * s, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .environment(\.theme, scaled)
        }
        .animation(.easeOut(duration: 0.22), value: model.current?.plate)
        .animation(.easeOut(duration: 0.22), value: model.isLookingUp)
    }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 18 * theme.scale) {
            ZStack {
                Text(ASCII.car)
                    .font(theme.mono(13))
                    .foregroundStyle(theme.textMuted.opacity(0.7))
                    .fixedSize()
                    .padding(.vertical, 6)
                if model.camera.isRunning { ScanLine(color: theme.accent) }
            }
            .fixedSize()

            Text("point a camera at a plate_")
                .font(theme.mono(16, .semibold))
                .foregroundStyle(theme.text)
            Text("Vehicle details from biluppgifter.se appear here the moment a plate is recognised. You can also type one in the sidebar.")
                .font(theme.font(13))
                .foregroundStyle(theme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420 * theme.scale)
            if case .unavailable(let why) = model.engineStatus {
                Text(why).font(theme.font(12)).foregroundStyle(theme.danger).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LoadingCard: View {
    let plate: String
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 16 * theme.scale) {
            PlateBadge(plate: plate, size: .large)
            HStack(spacing: 8) {
                AsciiSpinner().foregroundStyle(theme.accent)
                Text("querying biluppgifter.se").foregroundStyle(theme.textMuted)
            }
            .font(theme.mono(13))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct VehicleReportView: View {
    let report: VehicleReport
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    private var police: Bool { model.policeStatus[report.plate] == true }
    private var checkingPolice: Bool { model.police.checking == report.plate }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing) {
            header

            if report.isFound {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160 * theme.scale), spacing: 12 * theme.scale)],
                          alignment: .leading, spacing: 12 * theme.scale) {
                    if let y = report.vehicle?.modelYear { InfoTile(title: "model year", value: String(y), symbol: "calendar") }
                    if let t = report.vehicle?.type { InfoTile(title: "type", value: t, symbol: "car.side") }
                    if let c = report.vehicle?.color {
                        InfoTile(title: "colour", value: c.capitalized, symbol: "paintpalette", swatch: SwedishColor.color(for: c))
                    }
                    if let f = report.vehicle?.fuel { InfoTile(title: "fuel", value: f, symbol: SwedishColor.fuelSymbol(f)) }
                    if model.preferences.prefs.includeListing {
                        InfoTile(title: "market", value: report.isForSale ? "For sale" : "Not listed",
                                 symbol: "tag", highlight: report.isForSale)
                    }
                    if model.preferences.prefs.policeAlerts {
                        InfoTile(title: "police", value: policeText, symbol: "light.beacon.max",
                                 highlight: police, highlightColor: theme.danger)
                    }
                }

                if let ad = report.listing?.ads.first { ListingCard(ad: ad, title: "listed for sale") }
                if let similar = report.similar, !similar.ads.isEmpty { SimilarMarketView(result: similar) }
            } else {
                notFound
            }

            Text("// data: biluppgifter.se · \(report.fetchedAt.formatted(date: .omitted, time: .shortened))")
                .font(theme.mono(10))
                .foregroundStyle(theme.textMuted)
        }
    }

    private var policeText: String {
        switch model.policeStatus[report.plate] {
        case .some(true): return "Kan tillhöra Polisen"
        case .some(false): return "No"
        case .none: return checkingPolice ? "Checking…" : "Unknown"
        }
    }

    private var header: some View {
        let info = VStack(alignment: .leading, spacing: 12 * theme.scale) {
            HStack(spacing: 10) {
                PlateBadge(plate: report.plate, size: .large)
                if police {
                    Text("POLIS")
                        .font(theme.mono(13, .heavy))
                        .tracking(2)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(theme.danger, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(report.vehicle?.name ?? "Unknown vehicle")
                    .font(theme.font(28, .bold))
                    .foregroundStyle(theme.text)
                    .textSelection(.enabled)
                Text(subtitle)
                    .font(theme.mono(13))
                    .foregroundStyle(theme.textMuted)
            }
        }
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: theme.spacing * 1.25) {
                info
                Spacer(minLength: 0)
                cropView
            }
            VStack(alignment: .leading, spacing: theme.spacing) {
                info
                cropView
            }
        }
        .animation(.spring(duration: 0.3), value: police)
        .card()
        .overlay(alignment: .topTrailing) {
            if police {
                RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
                    .strokeBorder(theme.danger.opacity(0.8), lineWidth: 1.5)
                    .allowsHitTesting(false)
            }
        }
    }

    @ViewBuilder private var cropView: some View {
        if let crop = model.currentCrop {
            VStack(alignment: .trailing, spacing: 6) {
                Image(decorative: crop, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 220 * theme.scale, maxHeight: 90 * theme.scale)
                    .clipShape(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous).strokeBorder(theme.border))
                Text("camera capture").font(theme.mono(10)).foregroundStyle(theme.textMuted)
            }
        }
    }

    private var subtitle: String {
        guard let v = report.vehicle else { return "no vehicle found for this plate" }
        return [v.modelYear.map(String.init), v.type, v.color, v.fuel].compactMap { $0 }.joined(separator: " · ")
    }

    private var notFound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("? no vehicle found")
                .font(theme.mono(14, .semibold))
                .foregroundStyle(theme.text)
            Text(report.messages.first ?? "The plate may have been misread. Try again or type it in the sidebar.")
                .font(theme.font(13))
                .foregroundStyle(theme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(raised: true)
    }
}

struct InfoTile: View {
    var title: String
    var value: String
    var symbol: String
    var swatch: Color? = nil
    var highlight = false
    var highlightColor: Color? = nil
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.smallRadius + 2, style: .continuous)
        let hl = highlightColor ?? theme.accent
        VStack(alignment: .leading, spacing: 8 * theme.scale) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 10 * theme.scale, weight: .semibold))
                Text(title)
            }
            .font(theme.mono(10, .medium))
            .foregroundStyle(highlight ? hl : theme.textMuted)

            HStack(spacing: 8) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 12 * theme.scale, height: 12 * theme.scale)
                        .overlay(Circle().strokeBorder(theme.border))
                }
                Text(value)
                    .font(theme.font(16, .semibold))
                    .foregroundStyle(highlight ? hl : theme.text)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, minHeight: (theme.compact ? 58 : 70) * theme.scale, alignment: .topLeading)
        .padding((theme.compact ? 12 : 14) * theme.scale)
        .background((highlight ? hl.opacity(0.08) : theme.surface.opacity(0.86)), in: shape)
        .overlay(shape.strokeBorder(highlight ? hl.opacity(0.5) : (hovering ? theme.textMuted.opacity(0.4) : theme.border)))
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct ListingCard: View {
    let ad: MarketAd
    var title: String
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            AsyncImage(url: ad.thumbnail.flatMap(URL.init(string:))) { phase in
                if let img = phase.image { img.resizable().aspectRatio(contentMode: .fill) }
                else { theme.surfaceRaised.overlay(Image(systemName: "car").foregroundStyle(theme.textMuted)) }
            }
            .frame(width: 130 * theme.scale, height: 86 * theme.scale)
            .clipShape(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text("── \(title)").font(theme.mono(10, .semibold)).foregroundStyle(theme.accent)
                Text(ad.title ?? "Ad").font(theme.font(14, .semibold)).foregroundStyle(theme.text).lineLimit(2)
                Text([ad.price, ad.mileage, ad.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .font(theme.mono(12)).foregroundStyle(theme.text)
                HStack(spacing: 8) {
                    if let g = ad.grade { Text("grade \(g, specifier: "%.1f")/10") }
                    if let level = ad.level { Text(level).foregroundStyle(toneColor(ad.levelTone)) }
                    if let seller = ad.seller { Text("· \(seller)\(ad.city.map { ", \($0)" } ?? "")") }
                }
                .font(theme.font(11))
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func toneColor(_ tone: String?) -> Color {
        switch tone {
        case "ok": return theme.success
        case "warn": return theme.danger
        default: return theme.textMuted
        }
    }
}

struct SimilarMarketView: View {
    let result: MarketResult
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("── similar for sale").font(theme.mono(11, .semibold)).foregroundStyle(theme.textMuted)
                Rectangle().fill(theme.border).frame(height: 1)
                Text("\(result.total)").font(theme.mono(11)).foregroundStyle(theme.textMuted)
            }
            ForEach(Array(result.ads.prefix(3).enumerated()), id: \.offset) { _, ad in
                ListingCard(ad: ad, title: ad.level ?? "ad")
            }
        }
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
