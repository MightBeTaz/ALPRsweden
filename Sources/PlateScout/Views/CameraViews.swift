import AVFoundation
import AppKit
import SwiftUI
import PlateScoutCore

/// Hosts an AVCaptureVideoPreviewLayer (hardware-accelerated live preview).
struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession
    var mirrored: Bool
    var zoom = ZoomTransform()

    func makeNSView(context: Context) -> PreviewNSView { PreviewNSView(session: session) }

    func updateNSView(_ view: PreviewNSView, context: Context) {
        view.setMirrored(mirrored)
        view.setZoom(zoom)
    }

    final class PreviewNSView: NSView {
        let previewLayer: AVCaptureVideoPreviewLayer

        init(session: AVCaptureSession) {
            previewLayer = AVCaptureVideoPreviewLayer(session: session)
            super.init(frame: .zero)
            wantsLayer = true
            layer = CALayer()
            layer?.backgroundColor = NSColor.black.cgColor
            previewLayer.videoGravity = .resizeAspectFill
            layer?.addSublayer(previewLayer)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        private var zoom = ZoomTransform()

        override func layout() {
            super.layout()
            applyGeometry()
        }

        /// Shows the same region the recogniser analyses: scale by `zoom` about its centre.
        func setZoom(_ z: ZoomTransform) {
            guard z != zoom else { return }
            zoom = z
            applyGeometry()
        }

        private func applyGeometry() {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.transform = CATransform3DIdentity
            previewLayer.frame = bounds
            // Layer coordinates have a bottom-left origin; the zoom centre is top-left based.
            let anchor = CGPoint(x: zoom.center.x, y: 1 - zoom.center.y)
            previewLayer.anchorPoint = anchor
            previewLayer.position = CGPoint(x: bounds.width * anchor.x, y: bounds.height * anchor.y)
            previewLayer.transform = CATransform3DMakeScale(zoom.zoom, zoom.zoom, 1)
            CATransaction.commit()
        }

        func setMirrored(_ mirrored: Bool) {
            guard let c = previewLayer.connection, c.isVideoMirroringSupported else { return }
            c.automaticallyAdjustsVideoMirroring = false
            c.isVideoMirrored = mirrored
        }
    }
}

/// Draws plate polygons (and the region of interest) over an image or preview.
/// Uses top-left normalized coordinates, matching `PlateReading.polygon`.
struct PlateOverlay: View {
    var readings: [PlateReading]
    var imageSize: CGSize
    /// `true` for aspect-fill (live preview), `false` for aspect-fit (viewfinder).
    var fill: Bool
    var mirrored = false
    var roi: NormalizedRect?
    var showLabels = true
    var accent: Color
    /// Zoom applied to the image underneath (preview or analysed crop).
    var zoom = ZoomTransform()

    var body: some View {
        Canvas { ctx, size in
            guard imageSize.width > 0, imageSize.height > 0 else { return }
            let scale = fill ? max(size.width / imageSize.width, size.height / imageSize.height)
                             : min(size.width / imageSize.width, size.height / imageSize.height)
            let dw = imageSize.width * scale, dh = imageSize.height * scale
            let ox = (size.width - dw) / 2, oy = (size.height - dh) / 2
            func map(_ x: Double, _ y: Double) -> CGPoint {
                let (zx, zy) = zoom.apply(x, y)
                return CGPoint(x: ox + (mirrored ? 1 - zx : zx) * dw, y: oy + zy * dh)
            }

            if let roi {
                let a = map(roi.x, roi.y), b = map(roi.x + roi.width, roi.y + roi.height)
                let rect = CGRect(x: min(a.x, b.x), y: a.y, width: abs(b.x - a.x), height: b.y - a.y)
                ctx.stroke(Path(roundedRect: rect, cornerRadius: 6), with: .color(.white.opacity(0.7)),
                           style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }

            for r in readings where r.polygon.count >= 3 {
                var path = Path()
                path.addLines(r.polygon.map { map($0.x, $0.y) })
                path.closeSubpath()
                let valid = r.plate != nil
                let color = valid ? accent : Color.orange
                ctx.fill(path, with: .color(color.opacity(0.12)))
                ctx.stroke(path, with: .color(color), lineWidth: 2)

                if showLabels {
                    let top = r.polygon.map { map($0.x, $0.y) }.min { $0.y < $1.y } ?? .zero
                    let minX = r.polygon.map { map($0.x, $0.y).x }.min() ?? 0
                    let label = Text("\(r.plate ?? r.rawText)  \(Int(r.confidence))%")
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .foregroundColor(.white)
                    let resolved = ctx.resolve(label)
                    let ts = resolved.measure(in: CGSize(width: 400, height: 40))
                    let box = CGRect(x: minX, y: max(0, top.y - ts.height - 8), width: ts.width + 10, height: ts.height + 4)
                    ctx.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(color.opacity(0.9)))
                    ctx.draw(resolved, at: CGPoint(x: box.minX + 5, y: box.minY + 2), anchor: .topLeading)
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Live camera card in the sidebar.
struct LiveCameraCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let prefs = model.preferences.prefs
        ZStack(alignment: .bottomLeading) {
            if model.camera.isRunning {
                CameraPreviewView(session: model.camera.session, mirrored: prefs.mirrorPreview, zoom: model.zoomTransform)
                if prefs.showPreviewOverlay {
                    PlateOverlay(readings: model.liveReadings, imageSize: model.camera.frameSize, fill: true,
                                 mirrored: prefs.mirrorPreview, roi: prefs.useROI ? prefs.roi : nil,
                                 showLabels: false, accent: theme.accent, zoom: model.zoomTransform)
                }
            } else {
                placeholder
            }

            HStack(spacing: 6) {
                if let d = model.camera.activeDevice {
                    Image(systemName: d.symbol)
                    Text(d.name).lineLimit(1)
                }
                Spacer()
                if model.camera.isRunning {
                    Text("\(Int(model.diagnostics.processedFPS.rounded())) fps")
                        .monospacedDigit()
                }
            }
            .font(theme.mono(10, .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10).padding(.vertical, 6)
            .background(.black.opacity(0.45))
        }
        .aspectRatio(16 / 10, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: theme.radius, style: .continuous).strokeBorder(theme.border))
        .contextMenu {
            Button("Open Viewfinder") { openWindow(id: WindowID.viewfinder) }
            Button(model.camera.isRunning ? "Pause" : "Start") { model.toggleScanning() }
        }
        .onTapGesture(count: 2) { openWindow(id: WindowID.viewfinder) }
        .help("Double-click to open the viewfinder")
    }

    private var placeholder: some View {
        ZStack {
            theme.surfaceRaised
            VStack(spacing: 10) {
                Image(systemName: model.camera.authorization == .denied ? "video.slash" : "video")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(theme.textMuted)
                Text(placeholderText)
                    .font(theme.font(12))
                    .foregroundStyle(theme.textMuted)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                Button(model.camera.authorization == .denied ? "Open Privacy Settings" : "Start camera") {
                    if model.camera.authorization == .denied {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera")!)
                    } else {
                        model.startScanning()
                    }
                }
                .buttonStyle(QuietButtonStyle())
            }
        }
    }

    private var placeholderText: String {
        if model.camera.authorization == .denied { return "Camera access is turned off for PlateScout." }
        if let e = model.camera.lastError { return e }
        return "Camera paused"
    }
}
