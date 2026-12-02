import SwiftUI
import PlateScoutCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let theme = model.theme
        HStack(spacing: 0) {
            SidebarView()
                .frame(width: theme.compact ? 300 : 340)
            Rectangle().fill(theme.border).frame(width: 1)
            DetailView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(theme.background)
        .frame(minWidth: 900, minHeight: 600)
        .toolbar { toolbar }
        .themed(model)
        .onChange(of: model.preferences.prefs) { old, new in
            model.preferencesChanged(old: old, new: new)
        }
        .onAppear { model.startScanning() }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            StatusPill()
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Menu {
                ForEach(model.camera.devices) { device in
                    Button {
                        model.selectCamera(device.id)
                    } label: {
                        Label(device.name + (device.id == model.camera.activeDevice?.id ? "  ✓" : ""), systemImage: device.symbol)
                    }
                }
                if model.camera.devices.isEmpty { Text("No cameras found") }
                Divider()
                Button("Refresh") { model.camera.refreshDevices() }
            } label: {
                Label(model.camera.activeDevice?.name ?? "Camera", systemImage: model.camera.activeDevice?.symbol ?? "camera")
            }
            .help("Choose camera (built-in, USB or iPhone Continuity Camera)")

            Button {
                model.toggleScanning()
            } label: {
                Label(model.camera.isRunning ? "Pause" : "Scan",
                      systemImage: model.camera.isRunning ? "pause.fill" : "play.fill")
            }
            .help(model.camera.isRunning ? "Pause scanning (⌘R)" : "Start scanning (⌘R)")

            Menu {
                Button("Open Viewfinder") { openWindow(id: WindowID.viewfinder) }
                Toggle("Plate Overlay on Preview", isOn: Binding(
                    get: { model.preferences.prefs.showPreviewOverlay },
                    set: { model.preferences.prefs.showPreviewOverlay = $0 }))
                Divider()
                Button("Reload Engine") { model.reloadEngine() }
                Button("Clear Lookup Cache") { model.clearLookupCache() }
            } label: {
                Label("Diagnostics", systemImage: "scope")
            }
            .help("Diagnostics")

            SettingsLink {
                Label("Settings", systemImage: "slider.horizontal.3")
            }
        }
    }
}

/// Compact engine/camera status shown in the toolbar.
struct StatusPill: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(text).font(theme.font(12, .medium)).foregroundStyle(theme.text)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(theme.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(theme.border))
        .help(helpText)
    }

    private var color: Color {
        if case .unavailable = model.engineStatus { return theme.danger }
        if model.lastError != nil || model.camera.lastError != nil { return theme.warning }
        return model.camera.isRunning ? theme.success : theme.textMuted
    }

    private var text: String {
        let cam = model.camera.isRunning ? "Live" : "Paused"
        return "\(cam) · \(model.engineStatus.label)"
    }

    private var helpText: String {
        var parts = [model.engineStatus.label]
        if case .unavailable(let why) = model.engineStatus { parts.append(why) }
        if let e = model.camera.lastError { parts.append(e) }
        if let e = model.lastError { parts.append(e) }
        return parts.joined(separator: "\n")
    }
}
