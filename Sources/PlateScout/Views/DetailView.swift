import AppKit
import SwiftUI
import PlateScoutCore

/// The main "quick view" of the current vehicle.
struct DetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing) {
                if model.isLookingUp, let plate = model.lookingUpPlate {
                    LoadingCard(plate: plate)
                } else if let report = model.current {
                    VehicleReportView(report: report)
                } else {
                    EmptyStateView()
                }
            }
            .padding(theme.padding * 1.5)
            .frame(maxWidth: 900, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(theme.background)
        .animation(.easeOut(duration: 0.2), value: model.current?.plate)
        .animation(.easeOut(duration: 0.2), value: model.isLookingUp)
    }
}

struct EmptyStateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(spacing: 18) {
            PlateBadge(plate: "ABC12D", size: .large)
                .opacity(0.18)
            Text("Point a camera at a licence plate")
                .font(theme.font(22, .semibold))
                .foregroundStyle(theme.text)
            Text("Vehicle details from biluppgifter.se appear here as soon as a plate is recognised. You can also type a plate in the sidebar.")
                .font(theme.font(14))
                .foregroundStyle(theme.textMuted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            if case .unavailable(let why) = model.engineStatus {
                Text(why).font(theme.font(12)).foregroundStyle(theme.danger).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 460)
    }
}

struct LoadingCard: View {
    let plate: String
    @Environment(\.theme) private var theme
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PlateBadge(plate: plate, size: .large)
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Looking up on biluppgifter.se…").font(theme.font(14)).foregroundStyle(theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct VehicleReportView: View {
    let report: VehicleReport
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    private let columns = [GridItem(.adaptive(minimum: 170), spacing: 12)]

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing) {
            header

            if report.isFound {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 12) {
                    if let y = report.vehicle?.modelYear { InfoTile(title: "Model year", value: String(y), symbol: "calendar") }
                    if let t = report.vehicle?.type { InfoTile(title: "Type", value: t, symbol: "car.side") }
                    if let c = report.vehicle?.color {
                        InfoTile(title: "Colour", value: c.capitalized, symbol: "paintpalette", swatch: SwedishColor.color(for: c))
                    }
                    if let f = report.vehicle?.fuel { InfoTile(title: "Fuel", value: f, symbol: SwedishColor.fuelSymbol(f)) }
                    if let o = report.owner {
                        if let type = o.ownerType { InfoTile(title: "Owner", value: type, symbol: "person.crop.circle") }
                        if let city = o.city { InfoTile(title: "Location", value: city, symbol: "mappin.and.ellipse") }
                        if let since = o.ownedSinceDate {
                            InfoTile(title: "Owned since", value: since.formatted(date: .abbreviated, time: .omitted),
                                     detail: ownedFor(since), symbol: "clock")
                        }
                        if o.protected == true { InfoTile(title: "Owner data", value: "Protected", symbol: "lock.shield") }
                    }
                    if model.preferences.prefs.includeListing {
                        InfoTile(title: "Market", value: report.isForSale ? "For sale" : "Not listed",
                                 symbol: "tag", highlight: report.isForSale)
                    }
                }

                if let ad = report.listing?.ads.first { ListingCard(ad: ad, title: "Listed for sale") }

                if let similar = report.similar, !similar.ads.isEmpty { SimilarMarketView(result: similar) }
            } else {
                notFound
            }

            actions

            if !report.messages.isEmpty && report.isFound {
                Text(report.messages.joined(separator: "\n"))
                    .font(theme.font(11))
                    .foregroundStyle(theme.textMuted)
            }

            Text("Data from biluppgifter.se · fetched \(report.fetchedAt.formatted(date: .omitted, time: .shortened)). Owner names are only shown on biluppgifter.se after BankID login.")
                .font(theme.font(11))
                .foregroundStyle(theme.textMuted)
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: theme.spacing * 1.25) {
            VStack(alignment: .leading, spacing: 12) {
                PlateBadge(plate: report.plate, size: .large)
                VStack(alignment: .leading, spacing: 4) {
                    Text(report.vehicle?.name ?? "Unknown vehicle")
                        .font(theme.font(30, .bold))
                        .foregroundStyle(theme.text)
                        .textSelection(.enabled)
                    Text(subtitle)
                        .font(theme.font(15))
                        .foregroundStyle(theme.textMuted)
                }
            }
            Spacer(minLength: 0)
            if let crop = model.currentCrop {
                VStack(alignment: .trailing, spacing: 6) {
                    Image(decorative: crop, scale: 1)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 220, maxHeight: 90)
                        .clipShape(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous).strokeBorder(theme.border))
                    Text("Camera capture").font(theme.font(11)).foregroundStyle(theme.textMuted)
                }
            }
        }
        .card()
    }

    private var subtitle: String {
        guard let v = report.vehicle else { return "No vehicle found for this plate" }
        return [v.modelYear.map(String.init), v.type, v.color, v.fuel].compactMap { $0 }.joined(separator: " · ")
    }

    private var notFound: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("No vehicle found", systemImage: "questionmark.circle")
                .font(theme.font(15, .semibold))
                .foregroundStyle(theme.text)
            Text(report.messages.first ?? "The plate may have been misread. Try again or type it in the sidebar.")
                .font(theme.font(13))
                .foregroundStyle(theme.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(raised: true)
    }

    private var actions: some View {
        HStack(spacing: 10) {
            if let url = report.pageURL {
                Button { NSWorkspace.shared.open(url) } label: { Label("Open on biluppgifter.se", systemImage: "arrow.up.right.square") }
                    .buttonStyle(AccentButtonStyle())
            }
            if let login = report.owner?.loginUrl.flatMap(URL.init(string:)) {
                Button { NSWorkspace.shared.open(login) } label: { Label("Owner details (BankID)", systemImage: "person.badge.key") }
                    .buttonStyle(QuietButtonStyle())
            }
            Button {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(report.plate, forType: .string)
            } label: { Label("Copy", systemImage: "doc.on.doc") }
                .buttonStyle(QuietButtonStyle())
            Button { model.rescan(report.plate) } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(QuietButtonStyle())
        }
    }

    private func ownedFor(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.year, .month], from: date, to: Date())
        if let y = comps.year, y > 0 { return "\(y) year\(y == 1 ? "" : "s")" }
        if let m = comps.month, m > 0 { return "\(m) month\(m == 1 ? "" : "s")" }
        return "Recently"
    }
}

struct InfoTile: View {
    var title: String
    var value: String
    var detail: String? = nil
    var symbol: String
    var swatch: Color? = nil
    var highlight = false
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                Text(title).textCase(.uppercase)
            }
            .font(theme.font(11, .semibold))
            .foregroundStyle(theme.textMuted)

            HStack(spacing: 8) {
                if let swatch {
                    Circle().fill(swatch).frame(width: 14, height: 14)
                        .overlay(Circle().strokeBorder(theme.border))
                }
                Text(value)
                    .font(theme.font(17, .semibold))
                    .foregroundStyle(highlight ? theme.accent : theme.text)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            if let detail {
                Text(detail).font(theme.font(12)).foregroundStyle(theme.textMuted)
            }
        }
        .frame(maxWidth: .infinity, minHeight: theme.compact ? 64 : 78, alignment: .topLeading)
        .padding(theme.compact ? 12 : 16)
        .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.smallRadius + 2, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.smallRadius + 2, style: .continuous).strokeBorder(theme.border))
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
            .frame(width: 140, height: 94)
            .clipShape(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))

            VStack(alignment: .leading, spacing: 6) {
                Text(title.uppercased()).font(theme.font(11, .semibold)).foregroundStyle(theme.accent)
                Text(ad.title ?? "Ad").font(theme.font(15, .semibold)).foregroundStyle(theme.text).lineLimit(2)
                Text([ad.price, ad.mileage, ad.year.map(String.init)].compactMap { $0 }.joined(separator: " · "))
                    .font(theme.font(13)).foregroundStyle(theme.text)
                HStack(spacing: 8) {
                    if let g = ad.grade {
                        Text("Grade \(g, specifier: "%.1f")/10").font(theme.font(12, .medium))
                    }
                    if let level = ad.level {
                        Text(level).font(theme.font(12, .medium)).foregroundStyle(toneColor(ad.levelTone))
                    }
                    if let seller = ad.seller { Text("· \(seller)\(ad.city.map { ", \($0)" } ?? "")").font(theme.font(12)) }
                }
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if let url = ad.url.flatMap(URL.init(string:)) {
                Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.right") }
                    .buttonStyle(QuietButtonStyle())
            }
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
            HStack {
                Text("Similar for sale").font(theme.font(13, .semibold)).foregroundStyle(theme.text)
                Text("\(result.total)").font(theme.font(13)).foregroundStyle(theme.textMuted).monospacedDigit()
                Spacer()
                if let url = result.marketUrl.flatMap(URL.init(string:)) {
                    Link("See all", destination: url).font(theme.font(12, .medium))
                }
            }
            ForEach(Array(result.ads.prefix(3).enumerated()), id: \.offset) { _, ad in
                ListingCard(ad: ad, title: ad.level ?? "Ad")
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

/// A Swedish (EU-style) licence plate.
struct PlateBadge: View {
    enum Size { case small, large }
    let plate: String
    var size: Size = .large

    var body: some View {
        let h: CGFloat = size == .large ? 64 : 26
        HStack(spacing: 0) {
            // EU band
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
