import AppKit
import SwiftUI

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
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands { ScannerCommands(model: model) }

        // Diagnostics: what OpenALPR actually sees.
        Window("Viewfinder", id: WindowID.viewfinder) {
            ViewfinderView()
                .environment(model)
                .themed(model)
        }
        .defaultSize(width: 1180, height: 760)

        Settings {
            SettingsView()
                .environment(model)
                .themed(model)
        }
    }
}

enum WindowID {
    static let viewfinder = "viewfinder"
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
