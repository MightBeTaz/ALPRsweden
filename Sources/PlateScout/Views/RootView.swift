import AppKit
import SwiftUI
import PlateScoutCore

struct RootView: View {
    @Environment(AppModel.self) private var model
    /// Live width while dragging (committed to preferences on release).
    @State private var dragWidth: Double?
    /// Sidebar drawer state in the compact (phone-width) layout.
    @State private var drawerOpen = false
    @State private var introDone = false

    /// Below this width the layout switches to phone mode.
    static let compactWidth: CGFloat = 700

    var body: some View {
        let prefs = model.preferences.prefs
        GeometryReader { geo in
            let compact = geo.size.width < Self.compactWidth
            VStack(spacing: 0) {
                TopBar(compact: compact, sidebarVisible: compact ? drawerOpen : !prefs.sidebarCollapsed) {
                    if compact { drawerOpen.toggle() } else { model.preferences.prefs.sidebarCollapsed.toggle() }
                }
                ZStack(alignment: .leading) {
                    if compact {
                        DetailView()
                        if drawerOpen {
                            Color.black.opacity(0.55)
                                .onTapGesture { drawerOpen = false }
                                .transition(.opacity)
                            SidebarView()
                                .frame(width: min(340, geo.size.width * 0.88))
                                .background(Backdrop())
                                .overlay(alignment: .trailing) { Rectangle().fill(model.theme.border).frame(width: 1) }
                                .transition(.move(edge: .leading))
                        }
                    } else {
                        let maxSidebar = max(240, geo.size.width * 0.45)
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
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.35), value: prefs.sidebarCollapsed)
            .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.35), value: drawerOpen)
            .onChange(of: compact) { _, isCompact in if !isCompact { drawerOpen = false } }
        }
        .background(Backdrop())
        .overlay { PoliceAlertOverlay() }
        .overlay(alignment: .bottom) { VerificationPrompt() }
        .overlay {
            if prefs.showIntro && !introDone {
                IntroOverlay { introDone = true }
                    .transition(.opacity)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .frame(minWidth: 360, minHeight: 560)
        .background(WindowConfigurator())
        .themed(model)
        .onChange(of: model.preferences.prefs) { old, new in
            model.preferencesChanged(old: old, new: new)
        }
        .onAppear { model.startScanning() }
    }
}

// MARK: - Top bar

/// Slim 32 pt bar replacing the system toolbar, drawn in the app's own style.
/// The empty area drags the window; double-click zooms, like a title bar.
struct TopBar: View {
    var compact: Bool
    var sidebarVisible: Bool
    var toggleSidebar: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        HStack(spacing: 4) {
            Color.clear.frame(width: 70)  // traffic lights

            BarButton(symbol: "sidebar.left", active: sidebarVisible, help: "Sidebar (⌃⌘S)", action: toggleSidebar)
            StatusPill(compact: compact)

            Spacer(minLength: 8)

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
                BarLabel(symbol: model.camera.activeDevice?.symbol ?? "camera",
                         text: compact ? nil : model.camera.activeDevice?.name)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Camera")

            Menu {
                ForEach([1.0, 1.5, 2.0, 3.0], id: \.self) { z in
                    Button {
                        model.preferences.prefs.zoom = z
                    } label: {
                        Text(String(format: "%.1f×", z) + (model.preferences.prefs.zoom == z ? "  ✓" : ""))
                    }
                }
                Divider()
                Text("Zoom crops around the scan area and enlarges it, so distant plates are big enough to detect.")
            } label: {
                BarLabel(symbol: "plus.magnifyingglass",
                         text: model.preferences.prefs.zoom > 1.01 ? String(format: "%.1f×", model.preferences.prefs.zoom) : nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Digital zoom for distant plates")

            BarButton(symbol: model.camera.isRunning ? "pause.fill" : "play.fill",
                      active: model.camera.isRunning, help: "Scan / pause (⌘R)") { model.toggleScanning() }

            AccentWheelButton()

            Menu {
                Button("Open Viewfinder") { openWindow(id: WindowID.viewfinder) }
                Toggle("Plate Overlay on Preview", isOn: Binding(
                    get: { model.preferences.prefs.showPreviewOverlay },
                    set: { model.preferences.prefs.showPreviewOverlay = $0 }))
                Divider()
                Button("Reload Engine") { model.reloadEngine() }
                Button("Clear Lookup Cache") { model.clearLookupCache() }
            } label: {
                BarLabel(symbol: "scope", text: nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Diagnostics")

            SettingsLink { BarLabel(symbol: "slider.horizontal.3", text: nil) }
                .buttonStyle(.plain)
                .help("Settings")
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(WindowDragArea())
        .background(theme.background.opacity(0.92))
        .overlay(alignment: .bottom) { Rectangle().fill(theme.border).frame(height: 1) }
    }
}

private struct BarLabel: View {
    var symbol: String
    var text: String?
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
            if let text { Text(text.uppercased()).font(theme.mono(10, .medium)).lineLimit(1) }
        }
        .foregroundStyle(theme.text)
        .padding(.horizontal, 7)
        .frame(height: 24)
        .contentShape(Rectangle())
    }
}

private struct BarButton: View {
    var symbol: String
    var active = false
    var help: String
    var action: () -> Void
    @Environment(\.theme) private var theme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(active ? theme.accent : theme.text)
                .frame(width: 26, height: 24)
                .background(hovering ? theme.surfaceRaised : .clear, in: RoundedRectangle(cornerRadius: 4))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// A colour-wheel swatch in the top bar. Opens the system colour panel in
/// wheel mode; the picked colour becomes the app's accent instantly.
private struct AccentWheelButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        Button {
            AccentPanel.shared.open(current: model.preferences.prefs.accentHex) { hex in
                model.preferences.prefs.accentHex = hex
            }
        } label: {
            ZStack {
                Circle()
                    .strokeBorder(AngularGradient(colors: [.red, .yellow, .green, .cyan, .blue, .purple, .red],
                                                  center: .center), lineWidth: 2.5)
                Circle().fill(theme.accent).padding(4.5)
            }
            .frame(width: 18, height: 18)
            .frame(width: 26, height: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Accent colour")
    }
}

/// Bridges NSColorPanel (wheel mode) to a closure.
final class AccentPanel: NSObject {
    static let shared = AccentPanel()
    private var onChange: ((String) -> Void)?

    func open(current hex: String, onChange: @escaping (String) -> Void) {
        self.onChange = onChange
        let panel = NSColorPanel.shared
        panel.mode = .wheel
        panel.showsAlpha = false
        panel.isContinuous = true
        if let c = NSColor(hex: hex) { panel.color = c }
        panel.setTarget(self)
        panel.setAction(#selector(changed(_:)))
        panel.title = "Accent colour"
        panel.orderFront(nil)
    }

    @objc private func changed(_ sender: NSColorPanel) {
        onChange?(sender.color.hexString)
    }
}

/// Lets the custom top bar move the window (and zoom on double-click).
private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// Hides the system title bar and toolbar so the custom top bar is the only chrome.
private struct WindowConfigurator: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let w = window else { return }
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.styleMask.insert(.fullSizeContentView)
            w.toolbar = nil
            w.isMovableByWindowBackground = false
            w.backgroundColor = .black
        }
    }
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

// MARK: - Sidebar resize

/// Thin draggable divider between sidebar and detail.
private struct ResizeHandle: View {
    let width: Double
    @Binding var dragWidth: Double?
    let commit: (Double) -> Void
    @Environment(\.theme) private var theme
    @State private var hovering = false
    @State private var startWidth: Double?

    var body: some View {
        Rectangle()
            .fill(hovering || dragWidth != nil ? theme.accent.opacity(0.8) : theme.border)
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
}

// MARK: - Status

/// Compact engine/camera status in the top bar.
struct StatusPill: View {
    var compact = false
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 7) {
            PulseDot(color: color, active: model.camera.isRunning)
            Text(text).font(theme.mono(10, .semibold)).foregroundStyle(theme.text).lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(height: 22)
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
        return compact ? cam : "\(cam) · \(model.engineStatus.label.uppercased())"
    }

    private var helpText: String {
        var parts = [model.engineStatus.label]
        if case .unavailable(let why) = model.engineStatus { parts.append(why) }
        if let e = model.camera.lastError { parts.append(e) }
        if let e = model.lastError { parts.append(e) }
        return parts.joined(separator: "\n")
    }
}

// MARK: - Police alert

/// Red pulsing border + banner while a police vehicle alert is active.
/// The border is a rounded rectangle concentric with the window's own corners,
/// so its inner edge is rounded too.
struct PoliceAlertOverlay: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        if let alert = model.policeAlert {
            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: Theme.windowCornerRadius, style: .continuous)
                    .strokeBorder(theme.danger, lineWidth: 6)
                    .shadow(color: theme.danger.opacity(0.6), radius: 8)
                    .opacity(pulse ? 1 : 0.45)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)

                HStack(spacing: 12) {
                    Text(ASCII.police).font(theme.mono(12, .heavy))
                    Text(SwedishPlate.formatted(alert.plate)).font(theme.mono(12, .bold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.black.opacity(0.25), in: RoundedRectangle(cornerRadius: 3))
                    Text("MAY BELONG TO THE POLICE").font(theme.mono(10, .semibold)).opacity(0.9)
                    Button { model.dismissPoliceAlert() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(theme.danger, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                .padding(.top, 40)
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
            .background(theme.surfaceRaised, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(theme.border))
            .padding(.bottom, 14)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Intro

/// ~1.6 s launch sequence: the wordmark resolves out of ASCII noise while an
/// accent rule draws across, then everything fades. Click to skip.
struct IntroOverlay: View {
    var done: () -> Void
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()
    @State private var lineProgress: CGFloat = 0
    @State private var fading = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 10) {
                Text("[SE] ▞▚ ALPR/01").font(theme.mono(11, .medium)).foregroundStyle(theme.textMuted)
                ScrambleText(text: "PLATESCOUT", font: .system(size: 64, weight: .heavy),
                             tracking: -64 * 0.05, start: start)
                    .foregroundStyle(.white)
                GeometryReader { g in
                    Rectangle().fill(theme.accent).frame(width: g.size.width * lineProgress, height: 3)
                }
                .frame(height: 3)
                Text("REAL-TIME PLATE INTELLIGENCE").font(theme.mono(11, .medium)).foregroundStyle(theme.textMuted)
            }
            .fixedSize(horizontal: true, vertical: false)
            .scaleEffect(fading ? 0.98 : 1)
        }
        .opacity(fading ? 0 : 1)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .onAppear {
            start = Date()
            if reduceMotion { lineProgress = 1; schedule(after: 0.6); return }
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 1.0).delay(0.2)) { lineProgress = 1 }
            schedule(after: 1.3)
        }
    }

    private func schedule(after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { finish() }
    }

    private func finish() {
        guard !fading else { return }
        withAnimation(.easeOut(duration: 0.35)) { fading = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { done() }
    }
}
