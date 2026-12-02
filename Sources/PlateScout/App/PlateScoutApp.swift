import AppKit
import SwiftUI
import WebKit

@main
struct PlateScoutApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    var body: some Scene {
        WindowGroup("PlateScout", id: "main") {
            RootView()
                .environment(model)
        }
        .defaultSize(width: 1200, height: 780)
        .windowStyle(.hiddenTitleBar)   // custom slim top bar (RootView.TopBar)
        .commands { ScannerCommands(model: model) }

        // Diagnostics: what OpenALPR actually sees.
        Window("Viewfinder", id: WindowID.viewfinder) {
            ViewfinderView()
                .environment(model)
                .themed(model)
        }
        .defaultSize(width: 1180, height: 760)

        // Shown only if Cloudflare asks for a one-time human check on biluppgifter.se.
        Window("biluppgifter.se verification", id: WindowID.verify) {
            VerificationWindow()
                .environment(model)
                .themed(model)
        }
        .defaultSize(width: 900, height: 700)

        Settings {
            SettingsView()
                .environment(model)
                .themed(model)
        }
    }
}

enum WindowID {
    static let viewfinder = "viewfinder"
    static let verify = "verify"
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched as a bare executable (swift run) instead of a .app bundle.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct ScannerCommands: Commands {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandMenu("Scanner") {
            Button(model.camera.isRunning ? "Stop Scanning" : "Start Scanning") { model.toggleScanning() }
                .keyboardShortcut("r", modifiers: [.command])
            Button(model.preferences.prefs.sidebarCollapsed ? "Show Sidebar" : "Hide Sidebar") {
                model.preferences.prefs.sidebarCollapsed.toggle()
            }
            .keyboardShortcut("s", modifiers: [.control, .command])

            Menu("Camera") {
                ForEach(model.camera.devices) { device in
                    Button {
                        model.selectCamera(device.id)
                    } label: {
                        if device.id == model.camera.activeDevice?.id {
                            Label(device.name, systemImage: "checkmark")
                        } else {
                            Text("\(device.name) — \(device.kind.rawValue)")
                        }
                    }
                }
                Divider()
                Button("Refresh Camera List") { model.camera.refreshDevices() }
            }

            Divider()

            Menu("Diagnostics") {
                Button("Open Viewfinder") { openWindow(id: WindowID.viewfinder) }
                    .keyboardShortcut("v", modifiers: [.command, .option])
                Toggle("Plate Overlay on Preview", isOn: Binding(
                    get: { model.preferences.prefs.showPreviewOverlay },
                    set: { model.preferences.prefs.showPreviewOverlay = $0 }))
                Divider()
                Button("Reload Recognition Engine") { model.reloadEngine() }
                Button("Clear Lookup Cache") { model.clearLookupCache() }
            }

            Divider()
            Button("Clear History…") { model.clearHistory() }
        }
    }
}

// MARK: - Theme plumbing

struct ThemedModifier: ViewModifier {
    let model: AppModel
    func body(content: Content) -> some View {
        let prefs = model.preferences.prefs
        let theme = Theme.make(from: prefs)
        content
            .environment(\.theme, theme)
            .tint(theme.accent)
            .fontDesign(theme.fontDesign)
            .preferredColorScheme(prefs.appearance == .system ? nil : (prefs.appearance == .dark ? .dark : .light))
    }
}

extension View {
    func themed(_ model: AppModel) -> some View { modifier(ThemedModifier(model: model)) }
}

/// Hosts the police checker's web view so the user can pass a Cloudflare check once.
struct VerificationWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: model.police.needsVerification ? "checkmark.shield" : "checkmark.seal.fill")
                    .foregroundStyle(model.police.needsVerification ? theme.warning : theme.success)
                Text(model.police.needsVerification
                     ? "Complete the check below once. PlateScout only reads public vehicle facts and the police flag."
                     : "Verified. You can close this window.")
                    .font(theme.font(12))
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(10)
            WebViewHost(webView: model.police.webView)
        }
        .frame(minWidth: 600, minHeight: 500)
        .onAppear {
            model.police.verificationWindowOpen = true
            if let plate = model.current?.plate { model.checkPolice(plate) }
            else if model.police.webView.url == nil {
                model.police.webView.load(URLRequest(url: URL(string: "https://biluppgifter.se/")!))
            }
        }
        .onDisappear { model.police.verificationWindowOpen = false }
    }
}

struct WebViewHost: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = true
        webView.autoresizingMask = [.width, .height]
        webView.frame = container.bounds
        container.addSubview(webView)
        return container
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
