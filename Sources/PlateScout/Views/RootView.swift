import AppKit
import SwiftUI
import PlateScoutCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    /// Live width while dragging (committed to preferences on release).
    @State private var dragWidth: Double?

    var body: some View {
        let prefs = model.preferences.prefs
        GeometryReader { geo in
            // Never let the sidebar take more than ~half of a narrow window.
            let maxSidebar = max(220, geo.size.width * 0.5)
            let width = min(max(dragWidth ?? prefs.sidebarWidth, 240), min(520, maxSidebar))

            HStack(spacing: 0) {
                if !prefs.sidebarCollapsed {
                    SidebarView()
                        .frame(width: width)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    ResizeHandle(width: width, dragWidth: $dragWidth) { final in
                        model.preferences.prefs.sidebarWidth = final
                    }
                }
                DetailView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Backdrop())
        .overlay { PoliceAlertOverlay() }
        .overlay(alignment: .bottom) { VerificationPrompt() }
        .frame(minWidth: 520, minHeight: 380)
        .animation(.snappy(duration: 0.25), value: prefs.sidebarCollapsed)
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
            Button {
                model.preferences.prefs.sidebarCollapsed.toggle()
            } label: {
                Label("Toggle Sidebar", systemImage: "sidebar.left")
            }
            .help("Show/hide sidebar (⌃⌘S)")
        }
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

/// Thin draggable divider between sidebar and detail.
private struct ResizeHandle: View {
    let width: Double
    @Binding var dragWidth: Double?
    let commit: (Double) -> Void
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(hovering || dragWidth != nil ? theme.accent.opacity(0.6) : theme.border)
            .frame(width: 1)
            .padding(.horizontal, 3)
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { value in
                        if startWidth == nil { startWidth = width }
                        dragWidth = (startWidth ?? width) + value.translation.width
                    }
                    .onEnded { _ in
                        if let w = dragWidth { commit(min(max(w, 240), 520)) }
                        dragWidth = nil
                        startWidth = nil
                    }
            )
            .onTapGesture(count: 2) { commit(320) }
            .help("Drag to resize, double-click to reset")
    }

    @State private var startWidth: Double?
}

/// Compact engine/camera status shown in the toolbar.
struct StatusPill: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 8) {
            PulseDot(color: color, active: model.camera.isRunning)
            Text(text).font(theme.mono(11, .medium)).foregroundStyle(theme.text)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(theme.surfaceRaised.opacity(0.8), in: Capsule())
        .overlay(Capsule().strokeBorder(theme.border))
        .help(helpText)
    }

    private var color: Color {
        if model.policeAlert != nil { return theme.danger }
        if case .unavailable = model.engineStatus { return theme.danger }
        if model.lastError != nil || model.camera.lastError != nil { return theme.warning }
        return model.camera.isRunning ? theme.accent : theme.textMuted
    }

    private var text: String {
        let cam = model.camera.isRunning ? "LIVE" : "PAUSED"
        return "\(cam) · \(model.engineStatus.label.lowercased())"
    }

    private var helpText: String {
        var parts = [model.engineStatus.label]
        if case .unavailable(let why) = model.engineStatus { parts.append(why) }
        if let e = model.camera.lastError { parts.append(e) }
        if let e = model.lastError { parts.append(e) }
        return parts.joined(separator: "\n")
    }
}

/// Red pulsing border + banner while a police vehicle alert is active.
struct PoliceAlertOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        if let alert = model.policeAlert {
            ZStack(alignment: .top) {
                Rectangle()
                    .strokeBorder(theme.danger, lineWidth: 5)
                    .shadow(color: theme.danger.opacity(0.7), radius: 8)
                    .opacity(pulse ? 1 : 0.45)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                HStack(spacing: 12) {
                    Text(ASCII.police).font(theme.mono(13, .bold))
                    Text(SwedishPlate.formatted(alert.plate)).font(theme.mono(13, .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 4))
                    Text("Kan tillhöra Polisen").font(theme.font(12)).opacity(0.85)
                    Button { model.dismissPoliceAlert() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .background(theme.danger, in: Capsule())
                .shadow(color: theme.danger.opacity(0.5), radius: 10)
                .padding(.top, 10)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
            .onAppear {
                guard !reduceMotion else { pulse = true; return }
                withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true }
            }
            .onDisappear { pulse = false }
        }
    }
}

/// Shown when Cloudflare asks biluppgifter.se visitors for a one-time human check.
struct VerificationPrompt: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if model.police.needsVerification && !model.police.verificationWindowOpen {
            HStack(spacing: 10) {
                Image(systemName: "checkmark.shield")
                Text("Police check needs a one-time verification on biluppgifter.se")
                    .font(theme.font(12))
                Button("Verify…") { openWindow(id: WindowID.verify) }
                    .buttonStyle(AccentButtonStyle())
            }
            .foregroundStyle(theme.text)
            .padding(10)
            .background(theme.surfaceRaised, in: Capsule())
            .overlay(Capsule().strokeBorder(theme.border))
            .padding(.bottom, 14)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}
