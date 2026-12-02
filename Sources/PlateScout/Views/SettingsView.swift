import AppKit
import SwiftUI
import PlateScoutCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        TabView {
            AppearanceSettings().tabItem { Label("Appearance", systemImage: "paintbrush") }
            CameraSettings().tabItem { Label("Camera", systemImage: "video") }
            RecognitionSettings().tabItem { Label("Recognition", systemImage: "text.viewfinder") }
            LookupSettings().tabItem { Label("Lookup", systemImage: "network") }
        }
        .frame(width: 560)
        // Changes are applied by RootView's onChange(of: prefs).
    }
}

private struct AppearanceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var store = model.preferences
        Form {
            Section {
                Picker("Theme", selection: $store.prefs.themePreset) {
                    ForEach(ThemePreset.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Mode", selection: $store.prefs.appearance) {
                    ForEach(AppearanceMode.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                ColorPicker("Accent colour", selection: Binding(
                    get: { Color(nsColor: NSColor(hex: store.prefs.accentHex) ?? .systemOrange) },
                    set: { store.prefs.accentHex = NSColor($0).hexString }), supportsOpacity: false)
                TextField("Accent hex", text: $store.prefs.accentHex)
                Text("Also available as the colour wheel in the top bar.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Play intro animation at launch", isOn: $store.prefs.showIntro)
            }
            Section {
                Picker("Typeface", selection: $store.prefs.fontStyle) {
                    ForEach(FontStyle.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Corner radius") {
                    HStack {
                        Slider(value: $store.prefs.cornerRadius, in: 0...28, step: 1)
                        Text("\(Int(store.prefs.cornerRadius))").monospacedDigit().frame(width: 28)
                    }
                }
                Toggle("Compact layout", isOn: $store.prefs.compact)
            }
            Section("Preview") {
                ThemePreview()
                    .themed(model)
                Button("Reset appearance") { store.resetAppearance() }
            }
        }
        .formStyle(.grouped)
    }
}

private struct ThemePreview: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 12) {
            PlateBadge(plate: "ABC12D", size: .small)
            VStack(alignment: .leading, spacing: 2) {
                Text("Volvo XC60").font(theme.font(14, .semibold)).foregroundStyle(theme.text)
                Text("2021 · Personbil · Svart").font(theme.font(12)).foregroundStyle(theme.textMuted)
            }
            Spacer()
            Button("Open") {}.buttonStyle(AccentButtonStyle())
        }
        .card()
        .background(theme.background)
    }
}

private struct CameraSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var store = model.preferences
        Form {
            Section {
                Picker("Camera", selection: Binding(
                    get: { model.camera.activeDevice?.id ?? store.prefs.cameraID ?? "" },
                    set: { model.selectCamera($0) })) {
                    ForEach(model.camera.devices) { d in
                        Label("\(d.name) (\(d.kind.rawValue))", systemImage: d.symbol).tag(d.id)
                    }
                }
                Button("Refresh camera list") { model.camera.refreshDevices() }
                Toggle("Switch to iPhone automatically when Continuity Camera connects", isOn: $store.prefs.autoSwitchToContinuity)
                Text("Mount your iPhone (iOS 16+) near the Mac, locked, with the rear camera facing the road. Same Apple ID, Wi-Fi and Bluetooth on both. It appears here as “iPhone (Continuity)”.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Picker("Resolution", selection: $store.prefs.resolution) {
                    ForEach(CaptureResolution.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Mirror preview", isOn: $store.prefs.mirrorPreview)
                Toggle("Show plate boxes on preview", isOn: $store.prefs.showPreviewOverlay)
            }
        }
        .formStyle(.grouped)
    }
}

private struct RecognitionSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var store = model.preferences
        Form {
            Section {
                Picker("Engine", selection: $store.prefs.engine) {
                    ForEach(EngineChoice.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Status") {
                    Text(statusText).foregroundStyle(isError ? .red : .secondary).multilineTextAlignment(.trailing)
                }
                TextField("OpenALPR prefix (optional)", text: $store.prefs.openALPRPrefix,
                          prompt: Text("~/.platescout/openalpr"))
                HStack {
                    TextField("Country", text: $store.prefs.country).frame(width: 120)
                    TextField("Region", text: $store.prefs.region).frame(width: 120)
                    Spacer()
                    Button("Reload engine") { model.reloadEngine() }
                }
            }
            Section("Range & image") {
                Picker("Digital zoom", selection: $store.prefs.zoom) {
                    Text("1× (whole frame)").tag(1.0); Text("1.5×").tag(1.5); Text("2×").tag(2.0); Text("3×").tag(3.0)
                }
                Picker("Detection sensitivity", selection: $store.prefs.sensitivity) {
                    ForEach(DetectionSensitivity.allCases) { Text($0.label).tag($0) }
                }
                Picker("Contrast enhancement", selection: $store.prefs.enhancement) {
                    ForEach(ImageEnhancement.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Expose and focus on the scan area", isOn: $store.prefs.meterOnScanArea)
                Text("Zoom crops around the scan area (or the centre) and enlarges it so distant plates clear the detector's minimum size. Higher sensitivity finds smaller or fainter plates at the cost of more false boxes. Enhancement pulls down bright skies/reflections and lifts shadows before reading. Metering only works on cameras that support it (see the viewfinder).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Performance") {
                stepper("Max frames analysed / s", value: $store.prefs.maxFPS, range: 1...30, step: 1, format: "%.0f")
                Picker("Analysis width", selection: $store.prefs.maxProcessingWidth) {
                    Text("Full (recommended)").tag(0); Text("1920 px").tag(1920); Text("1280 px").tag(1280); Text("960 px").tag(960)
                }
            }
            Section("Accuracy") {
                stepper("Minimum confidence", value: $store.prefs.minConfidence, range: 40...99, step: 1, format: "%.0f %%")
                Stepper("Confirm after \(store.prefs.requiredHits) matching frame\(store.prefs.requiredHits == 1 ? "" : "s")",
                        value: $store.prefs.requiredHits, in: 1...6)
                stepper("Ignore same plate for", value: $store.prefs.cooldownSeconds, range: 5...600, step: 5, format: "%.0f s")
                Toggle("Accept personalised (vanity) plates", isOn: $store.prefs.allowPersonalPlates)
            }
            Section("Region of interest") {
                Toggle("Only look inside a region", isOn: $store.prefs.useROI)
                if store.prefs.useROI {
                    slider("Left", $store.prefs.roi.x)
                    slider("Top", $store.prefs.roi.y)
                    slider("Width", $store.prefs.roi.width)
                    slider("Height", $store.prefs.roi.height)
                    Text("The region is drawn as a dashed box in the preview and viewfinder.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var statusText: String {
        switch model.engineStatus {
        case .loading: return "Loading…"
        case .ready(let name): return "Running \(name)"
        case .unavailable(let why): return why
        }
    }

    private var isError: Bool { if case .unavailable = model.engineStatus { return true }; return false }

    private func stepper(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, format: String) -> some View {
        Stepper(value: value, in: range, step: step) {
            HStack { Text(title); Spacer(); Text(String(format: format, value.wrappedValue)).monospacedDigit().foregroundStyle(.secondary) }
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: 0...1)
                Text("\(Int(value.wrappedValue * 100))%").monospacedDigit().frame(width: 40)
            }
        }
    }
}

private struct LookupSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var store = model.preferences
        Form {
            Section {
                TextField("MCP endpoint", text: $store.prefs.endpoint)
                Toggle("Look up automatically when a plate is confirmed", isOn: $store.prefs.autoLookup)
                Toggle("Play a sound on new plate", isOn: $store.prefs.playSound)
            }
            Section("Police alert") {
                Toggle("Alert when a vehicle may belong to the police", isOn: $store.prefs.policeAlerts)
                Stepper("Keep the red border for \(Int(store.prefs.policeAlertSeconds)) s",
                        value: $store.prefs.policeAlertSeconds, in: 5...120, step: 5)
                Toggle("Alert sound", isOn: $store.prefs.policeSound)
                Text("Uses biluppgifter.se's own “may belong to the police” flag, read from the public vehicle page together with road status, theft reports and specs (no login, no owner data). Works for marked and unmarked cars that biluppgifter.se flags.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Cache & history") {
                Stepper("Cache results for \(Int(store.prefs.cacheMinutes)) min", value: $store.prefs.cacheMinutes, in: 0...240, step: 5)
                Stepper("Keep \(store.prefs.historyLimit) history items", value: $store.prefs.historyLimit, in: 20...2000, step: 20)
                HStack {
                    Button("Clear cache") { model.clearLookupCache() }
                    Button("Clear history", role: .destructive) { model.clearHistory() }
                }
            }
            Section {
                Text("PlateScout never fetches or shows owner details. Respect GDPR and only look up vehicles for legitimate purposes.")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Reset all settings", role: .destructive) { store.resetAll() }
            }
        }
        .formStyle(.grouped)
    }
}
