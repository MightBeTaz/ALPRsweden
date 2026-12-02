import AppKit
import UniformTypeIdentifiers
import SwiftUI
import PlateScoutCore

/// Diagnostics window: shows the exact frame handed to the recognition engine
/// with detections, candidates, timings, raw output and a log. Use it to find
/// out *why* a plate is not read (too small, blurry, outside ROI, wrong
/// format, engine not loaded, ...).
struct ViewfinderView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    enum Filter: String, CaseIterable, Identifiable {
        case normal = "Normal", grayscale = "Grayscale", contrast = "High contrast"
        var id: String { rawValue }
    }

    enum Tab: String, CaseIterable, Identifiable {
        case detections = "Detections", raw = "Raw output", log = "Log", engine = "Engine"
        var id: String { rawValue }
    }

    @State private var filter: Filter = .normal
    @State private var showOverlay = true
    @State private var showROI = true
    @State private var tab: Tab = .detections

    var body: some View {
        @Bindable var store = model.preferences
        let d = model.diagnostics

        HSplitView {
            // Frame
            VStack(spacing: 0) {
                ZStack {
                    Color.black
                    if let image = d.image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .interpolation(.none)
                            .aspectRatio(contentMode: .fit)
                            .grayscale(filter == .normal ? 0 : 1)
                            .contrast(filter == .contrast ? 2.2 : 1)
                        if showOverlay {
                            PlateOverlay(readings: d.analysis?.readings ?? [],
                                         imageSize: CGSize(width: image.width, height: image.height),
                                         fill: false,
                                         roi: (showROI && store.prefs.useROI) ? store.prefs.roi : nil,
                                         accent: theme.accent,
                                         zoom: model.zoomTransform)
                        }
                    } else {
                        VStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(model.camera.isRunning ? "Waiting for frames…" : "Camera is paused")
                                .foregroundStyle(.white.opacity(0.7))
                            if !model.camera.isRunning {
                                Button("Start camera") { model.startScanning() }
                            }
                        }
                    }
                }
                controls(store: store)
            }
            .frame(minWidth: 360)

            // Inspector
            VStack(alignment: .leading, spacing: 12) {
                stats(d)
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                switch tab {
                case .detections: detections(d)
                case .raw: rawOutput(d)
                case .log: logView(d)
                case .engine: engineInfo(d)
                }
            }
            .padding(16)
            .frame(minWidth: 280, idealWidth: 380, maxWidth: 520)
            .background(theme.background)
        }
        .onAppear { model.diagnosticsOpen = true }
        .onDisappear { model.diagnosticsOpen = false; model.diagnostics.frozen = false }
    }

    // MARK: Pieces

    private func controls(store: PreferencesStore) -> some View {
        @Bindable var store = store
        return HStack(spacing: 14) {
            Button {
                model.diagnostics.frozen.toggle()
            } label: {
                Label(model.diagnostics.frozen ? "Resume" : "Freeze", systemImage: model.diagnostics.frozen ? "play.fill" : "pause.fill")
            }
            Picker("Filter", selection: $filter) {
                ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
            }
            .frame(width: 200)
            Toggle("Detections", isOn: $showOverlay)
            Toggle("ROI", isOn: $store.prefs.useROI)
            Spacer()
            if let image = model.diagnostics.image {
                Button("Save frame…") { save(image) }
            }
        }
        .toggleStyle(.checkbox)
        .padding(10)
        .background(theme.surface)
    }

    private func stats(_ d: DiagnosticsState) -> some View {
        let columns = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            stat("Engine", d.engineName.isEmpty ? model.engineStatus.label : d.engineName)
            stat("Camera fps", String(format: "%.0f", model.camera.cameraFPS))
            stat("Processed fps", String(format: "%.1f", d.processedFPS))
            stat("Frame time", String(format: "%.0f ms", d.lastMs))
            stat("Engine time", String(format: "%.0f ms", d.analysis?.processingTimeMs ?? 0))
            stat("Analysed at", "\(Int(d.processedSize.width))×\(Int(d.processedSize.height))")
            stat("Zoom", String(format: "%.1f×", model.preferences.prefs.zoom))
            stat("Enhance", model.preferences.prefs.enhancement.label)
            stat("Metering", model.camera.supportsExposurePoint ? "Scan area" : "Camera auto")
        }
        .card()
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased()).font(theme.font(10, .semibold)).foregroundStyle(theme.textMuted)
            Text(value).font(.system(size: 14, weight: .semibold, design: .monospaced)).foregroundStyle(theme.text)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    @ViewBuilder
    private func detections(_ d: DiagnosticsState) -> some View {
        let readings = d.analysis?.readings ?? []
        if readings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("No plates in the last frame").font(theme.font(13, .semibold)).foregroundStyle(theme.text)
                Text(hints).font(theme.font(12)).foregroundStyle(theme.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(raised: true)
            Spacer()
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(readings) { r in readingCard(r, image: d.image) }
                }
            }
        }
    }

    private var hints: String {
        let p = model.preferences.prefs
        return """
        • Plate text should be at least ~25 px tall in the analysed frame (\(p.maxProcessingWidth) px wide). Move closer or raise “Analysis width”.
        • Avoid glare and motion blur; Continuity Camera on an iPhone usually gives the sharpest image.
        • If ROI is on, the plate must be inside the dashed box.
        • Orange boxes are plates whose text did not match a Swedish format.
        """
    }

    private func readingCard(_ r: PlateReading, image: CGImage?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                if let plate = r.plate {
                    PlateBadge(plate: plate, size: .small)
                } else {
                    Text(r.rawText).font(.system(size: 15, weight: .bold, design: .monospaced)).foregroundStyle(theme.warning)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.plate == nil ? "Not a Swedish format" : "Valid Swedish plate")
                        .font(theme.font(12, .semibold))
                        .foregroundStyle(r.plate == nil ? theme.warning : theme.success)
                    Text("raw “\(r.rawText)” · score \(Int(r.confidence))")
                        .font(theme.font(11)).foregroundStyle(theme.textMuted)
                }
                Spacer()
                if let plate = r.plate {
                    Button("Look up") { model.lookup(plate, source: .manual, confidence: r.confidence, crop: crop(r, image)) }
                        .buttonStyle(QuietButtonStyle())
                }
            }

            if let c = crop(r, image) {
                Image(decorative: c, scale: 1)
                    .resizable().interpolation(.none).aspectRatio(contentMode: .fit)
                    .frame(maxHeight: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            // Candidate table
            VStack(spacing: 0) {
                ForEach(Array(r.candidates.prefix(10).enumerated()), id: \.offset) { i, c in
                    HStack {
                        Text(c.text).font(.system(size: 12, weight: i == 0 ? .bold : .regular, design: .monospaced))
                        Spacer()
                        if SwedishPlate.isValid(SwedishPlate.clean(c.text)) {
                            Image(systemName: "checkmark.seal.fill").foregroundStyle(theme.success).help("Valid Swedish format")
                        } else if SwedishPlate.correct(c.text) != nil {
                            Image(systemName: "wand.and.stars").foregroundStyle(theme.textMuted).help("Valid after OCR correction")
                        }
                        if c.matchesTemplate {
                            Image(systemName: "square.grid.3x1.below.line.grid.1x2").foregroundStyle(theme.textMuted).help("Matches OpenALPR region pattern")
                        }
                        Text(String(format: "%.1f", c.confidence)).font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(theme.textMuted).frame(width: 48, alignment: .trailing)
                    }
                    .padding(.vertical, 4).padding(.horizontal, 8)
                    .background(i % 2 == 0 ? theme.surfaceRaised.opacity(0.6) : .clear)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .card()
    }

    private func crop(_ r: PlateReading, _ image: CGImage?) -> CGImage? {
        guard let image, !r.polygon.isEmpty else { return nil }
        return image.cropped(normalized: r.boundingBox)
    }

    private func rawOutput(_ d: DiagnosticsState) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(d.engineName == "OpenALPR" ? "OpenALPR JSON (last frame)" : "Recognised text (last frame)")
                    .font(theme.font(12, .semibold)).foregroundStyle(theme.textMuted)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(prettyJSON(d.analysis?.rawJSON) ?? "", forType: .string)
                }
            }
            ScrollView([.vertical, .horizontal]) {
                Text(prettyJSON(d.analysis?.rawJSON) ?? "—")
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.smallRadius))
            .overlay(RoundedRectangle(cornerRadius: theme.smallRadius).strokeBorder(theme.border))
        }
    }

    private func logView(_ d: DiagnosticsState) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(d.log.enumerated()), id: \.offset) { i, line in
                        Text(line).font(.system(size: 11, design: .monospaced)).textSelection(.enabled).id(i)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            }
            .background(theme.surface, in: RoundedRectangle(cornerRadius: theme.smallRadius))
            .onChange(of: d.log.count) { _, n in proxy.scrollTo(n - 1, anchor: .bottom) }
        }
    }

    private func engineInfo(_ d: DiagnosticsState) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(d.engineDetails.sorted(by: { $0.key < $1.key }), id: \.key) { k, v in
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.uppercased()).font(theme.font(10, .semibold)).foregroundStyle(theme.textMuted)
                    Text(v).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                }
            }
            if case .unavailable(let why) = model.engineStatus {
                Text(why).font(theme.font(12)).foregroundStyle(theme.danger)
            }
            HStack {
                Button("Reload engine") { model.reloadEngine() }
                SettingsLink { Text("Recognition settings…") }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func prettyJSON(_ raw: String?) -> String? {
        guard let raw else { return nil }
        guard let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data),
              let pretty = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else { return raw }
        return String(decoding: pretty, as: UTF8.self)
    }

    private func save(_ image: CGImage) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "platescout-frame.png"
        if panel.runModal() == .OK, let url = panel.url, let data = AppModel.png(image) {
            try? data.write(to: url)
        }
    }
}
