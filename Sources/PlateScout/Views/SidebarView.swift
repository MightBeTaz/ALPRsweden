import AppKit
import SwiftUI
import PlateScoutCore

struct SidebarView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var manualPlate = ""
    @FocusState private var manualFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing) {
            LiveCameraCard()

            // Manual lookup
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.textMuted)
                TextField("Look up plate, e.g. ABC 12D", text: $manualPlate)
                    .textFieldStyle(.plain)
                    .font(theme.font(13, .medium))
                    .focused($manualFocused)
                    .onSubmit {
                        model.manualLookup(manualPlate)
                        manualPlate = ""
                    }
                if !manualPlate.isEmpty {
                    Button { model.manualLookup(manualPlate); manualPlate = "" } label: {
                        Image(systemName: "arrow.right.circle.fill").font(.system(size: 16))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous)
                .strokeBorder(manualFocused ? theme.accent : theme.border))

            HStack {
                Text("Recent")
                    .font(theme.font(12, .semibold))
                    .foregroundStyle(theme.textMuted)
                    .textCase(.uppercase)
                Spacer()
                Text("\(model.history.count)")
                    .font(theme.font(12, .medium))
                    .foregroundStyle(theme.textMuted)
                    .monospacedDigit()
            }
            .padding(.top, 4)

            if model.history.isEmpty {
                VStack(spacing: 6) {
                    Text("No scans yet").font(theme.font(13, .medium)).foregroundStyle(theme.text)
                    Text("Plates appear here as soon as they are recognised.")
                        .font(theme.font(12)).foregroundStyle(theme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(model.history) { rec in
                            HistoryRow(record: rec, selected: rec.plate == model.current?.plate)
                                .onTapGesture { model.show(rec) }
                                .contextMenu {
                                    Button("Look up again") { model.rescan(rec.plate) }
                                    Button("Copy plate") { copy(rec.plate) }
                                    if let url = rec.report?.pageURL { Link("Open on biluppgifter.se", destination: url) }
                                    Divider()
                                    Button("Remove", role: .destructive) { model.deleteHistory([rec.id]) }
                                }
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .padding(theme.padding)
        .background(theme.background)
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }
}

struct HistoryRow: View {
    let record: ScanRecord
    var selected: Bool
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 12) {
            PlateBadge(plate: record.plate, size: .small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(13, .medium))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(record.date, style: .relative)
                    if record.source == .manual { Text("· manual") }
                    if record.report?.isForSale == true {
                        Text("· for sale").foregroundStyle(theme.accent)
                    }
                }
                .font(theme.font(11))
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(selected ? theme.surfaceRaised : .clear,
                    in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
        .contentShape(Rectangle())
    }

    private var title: String {
        if let v = record.report?.vehicle {
            return [v.name, v.modelYear.map(String.init)].compactMap { $0 }.joined(separator: " · ")
        }
        return record.report == nil ? "Not looked up" : "No vehicle found"
    }
}
