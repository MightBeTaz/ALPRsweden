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
            Text(ASCII.logo)
                .font(theme.mono(12, .semibold))
                .foregroundStyle(theme.accent)
                .tracking(1.5)

            LiveCameraCard()

            // Manual lookup
            HStack(spacing: 8) {
                Text(">").font(theme.mono(13, .bold)).foregroundStyle(theme.accent)
                TextField("look up plate…", text: $manualPlate)
                    .textFieldStyle(.plain)
                    .font(theme.mono(13, .medium))
                    .focused($manualFocused)
                    .onSubmit(submit)
                if !manualPlate.isEmpty {
                    Button(action: submit) {
                        Image(systemName: "return").font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.accent)
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 9)
            .background(theme.surface.opacity(0.86), in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous)
                .strokeBorder(manualFocused ? theme.accent.opacity(0.7) : theme.border))
            .animation(.easeOut(duration: 0.15), value: manualFocused)

            HStack(spacing: 6) {
                Text("── recent").font(theme.mono(11, .semibold)).foregroundStyle(theme.textMuted)
                Rectangle().fill(theme.border).frame(height: 1)
                Text("\(model.history.count)")
                    .font(theme.mono(11, .medium))
                    .foregroundStyle(theme.textMuted)
            }
            .padding(.top, 2)

            if model.history.isEmpty {
                VStack(spacing: 6) {
                    Text("_ no scans yet").font(theme.mono(12, .medium)).foregroundStyle(theme.text)
                    Text("Plates appear here as soon as they are recognised.")
                        .font(theme.font(11)).foregroundStyle(theme.textMuted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(model.history) { rec in
                            HistoryRow(record: rec,
                                       selected: rec.plate == model.current?.plate,
                                       police: model.policeStatus[rec.plate] ?? rec.police ?? false)
                                .onTapGesture { model.show(rec) }
                                .contextMenu {
                                    Button("Look up again") { model.rescan(rec.plate) }
                                    Divider()
                                    Button("Remove", role: .destructive) { model.deleteHistory([rec.id]) }
                                }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    .animation(.easeOut(duration: 0.2), value: model.history.first?.id)
                }
                .scrollIndicators(.never)
            }
        }
        .padding(theme.padding)
    }

    private func submit() {
        model.manualLookup(manualPlate)
        manualPlate = ""
    }
}

struct HistoryRow: View {
    let record: ScanRecord
    var selected: Bool
    var police: Bool
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            PlateBadge(plate: record.plate, size: .small)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(theme.font(12, .medium))
                    .foregroundStyle(theme.text)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    AgeLabel(date: record.date)
                    if police { Text("· POLIS").foregroundStyle(theme.danger).fontWeight(.bold) }
                    if record.report?.isForSale == true { Text("· for sale").foregroundStyle(theme.accent) }
                }
                .font(theme.mono(10))
                .foregroundStyle(theme.textMuted)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .background(selected ? theme.surfaceRaised : (hovering ? theme.surfaceRaised.opacity(0.5) : .clear),
                    in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
        .overlay(alignment: .leading) {
            if selected || police {
                Capsule().fill(police ? theme.danger : theme.accent).frame(width: 2).padding(.vertical, 8)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }

    private var title: String {
        if let v = record.report?.vehicle {
            return [v.name, v.modelYear.map(String.init)].compactMap { $0 }.joined(separator: " · ")
        }
        return record.report == nil ? "not looked up" : "no vehicle found"
    }
}
