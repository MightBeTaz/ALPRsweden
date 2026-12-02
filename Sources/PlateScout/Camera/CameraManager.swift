import AVFoundation
import CoreMedia
import Observation

/// A camera the user can pick.
struct CameraDevice: Identifiable, Hashable {
    enum Kind: String { case builtIn = "Built-in", continuity = "iPhone (Continuity)", external = "External", deskView = "Desk View" }
    var id: String          // AVCaptureDevice.uniqueID
    var name: String
    var kind: Kind
    var symbol: String {
        switch kind {
        case .builtIn: return "laptopcomputer"
        case .continuity: return "iphone"
        case .external: return "web.camera"
        case .deskView: return "rectangle.on.rectangle"
        }
    }
}

/// Owns the AVCaptureSession, discovers cameras (built-in, USB/external and
/// iPhone Continuity Camera), reacts to devices being plugged in or out, and
/// hands BGRA frames to `onFrame` on a background queue.
@Observable
final class CameraManager: NSObject {
    private(set) var devices: [CameraDevice] = []
    private(set) var activeDevice: CameraDevice?
    private(set) var isRunning = false
    private(set) var authorization: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    private(set) var lastError: String?
    private(set) var frameSize: CGSize = .zero
    /// Frames delivered by the camera per second (before throttling).
    private(set) var cameraFPS: Double = 0

    let session = AVCaptureSession()
    /// Called on the frame queue for every captured frame.
    @ObservationIgnored var onFrame: ((CVPixelBuffer, CMTime) -> Void)?
    /// Called on the main queue when the active camera changes (so the UI can persist it).
    @ObservationIgnored var onActiveDeviceChange: ((CameraDevice?) -> Void)?

    private let sessionQueue = DispatchQueue(label: "PlateScout.camera.session")
    private let frameQueue = DispatchQueue(label: "PlateScout.camera.frames", qos: .userInitiated)
    private let videoOutput = AVCaptureVideoDataOutput()
    @ObservationIgnored private var currentInput: AVCaptureDeviceInput?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var fpsCounter = 0
    @ObservationIgnored private var fpsWindowStart = CACurrentMediaTime()
    @ObservationIgnored var resolution: CaptureResolution = .uhd4K
    /// Where to meter exposure/focus (normalized, top-left origin); nil = camera default.
    @ObservationIgnored private var pointOfInterest: CGPoint?
    /// What the active camera supports (shown in the viewfinder).
    private(set) var supportsExposurePoint = false
    private(set) var supportsFocusPoint = false
    @ObservationIgnored var autoSwitchToContinuity = true

    private static var deviceTypes: [AVCaptureDevice.DeviceType] {
        [.builtInWideAngleCamera, .continuityCamera, .external, .deskViewCamera]
    }

    override init() {
        super.init()
        refreshDevices()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: AVCaptureDevice.wasConnectedNotification, object: nil, queue: .main) { [weak self] note in
            self?.deviceConnected(note.object as? AVCaptureDevice)
        })
        observers.append(nc.addObserver(forName: AVCaptureDevice.wasDisconnectedNotification, object: nil, queue: .main) { [weak self] note in
            self?.deviceDisconnected(note.object as? AVCaptureDevice)
        })
        observers.append(nc.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: .main) { [weak self] note in
            let err = note.userInfo?[AVCaptureSessionErrorKey] as? NSError
            self?.lastError = err?.localizedDescription ?? "Camera session error"
        })
    }

    deinit { observers.forEach { NotificationCenter.default.removeObserver($0) } }

    // MARK: Permissions

    func requestAccess() async -> Bool {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        if status == .notDetermined {
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            await MainActor.run { authorization = granted ? .authorized : .denied }
            return granted
        }
        await MainActor.run { authorization = status }
        return status == .authorized
    }

    // MARK: Devices

    func refreshDevices() {
        let discovery = AVCaptureDevice.DiscoverySession(deviceTypes: Self.deviceTypes, mediaType: .video, position: .unspecified)
        devices = discovery.devices.map(Self.describe)
    }

    static func describe(_ d: AVCaptureDevice) -> CameraDevice {
        let kind: CameraDevice.Kind
        switch d.deviceType {
        case .continuityCamera: kind = .continuity
        case .deskViewCamera: kind = .deskView
        case .builtInWideAngleCamera: kind = .builtIn
        default: kind = .external
        }
        return CameraDevice(id: d.uniqueID, name: d.localizedName, kind: kind)
    }

    /// Picks the camera to use when nothing explicit is chosen: the system's
    /// preferred camera (which becomes the iPhone when Continuity Camera
    /// connects), else the first one found.
    func defaultDeviceID() -> String? {
        AVCaptureDevice.systemPreferredCamera?.uniqueID ?? devices.first?.id
    }

    private func deviceConnected(_ device: AVCaptureDevice?) {
        refreshDevices()
        guard let device, device.hasMediaType(.video) else { return }
        // An iPhone just became available: switch to it if the user wants that.
        if autoSwitchToContinuity, device.deviceType == .continuityCamera, isRunning {
            select(deviceID: device.uniqueID)
        }
    }

    private func deviceDisconnected(_ device: AVCaptureDevice?) {
        refreshDevices()
        guard let device, device.uniqueID == activeDevice?.id else { return }
        // Active camera went away (iPhone walked off, USB unplugged): fall back.
        if let fallback = defaultDeviceID(), fallback != device.uniqueID {
            select(deviceID: fallback)
        } else {
            stop()
            lastError = "\(device.localizedName) disconnected"
        }
    }

    // MARK: Session control

    func start(deviceID: String?) {
        let id = deviceID.flatMap { id in devices.contains { $0.id == id } ? id : nil } ?? defaultDeviceID()
        guard let id else { lastError = "No camera found. Connect a camera or bring your iPhone close for Continuity Camera."; return }
        select(deviceID: id)
    }

    func select(deviceID: String) {
        guard let device = AVCaptureDevice(uniqueID: deviceID) else {
            lastError = "Camera not available"; return
        }
        lastError = nil
        let preset = sessionPreset(for: device)
        sessionQueue.async { [weak self] in
            guard let self else { return }
            do {
                try self.configure(device: device, preset: preset)
                if !self.session.isRunning { self.session.startRunning() }
                self.applyPointOfInterest(to: device)
                let dims = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
                DispatchQueue.main.async {
                    self.activeDevice = Self.describe(device)
                    self.isRunning = self.session.isRunning
                    self.frameSize = CGSize(width: Int(dims.width), height: Int(dims.height))
                    // Tell macOS which camera the user prefers (helps systemPreferredCamera).
                    AVCaptureDevice.userPreferredCamera = device
                    self.onActiveDeviceChange?(self.activeDevice)
                }
            } catch {
                DispatchQueue.main.async { self.lastError = error.localizedDescription; self.isRunning = false }
            }
        }
    }

    /// Meter exposure and focus on `point` (normalized, top-left origin), or reset with nil.
    func setPointOfInterest(_ point: CGPoint?) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.pointOfInterest = point
            if let device = self.currentInput?.device { self.applyPointOfInterest(to: device) }
        }
    }

    /// Runs on the session queue.
    private func applyPointOfInterest(to device: AVCaptureDevice) {
        let p = pointOfInterest ?? CGPoint(x: 0.5, y: 0.5)
        let exposure = device.isExposurePointOfInterestSupported
        let focus = device.isFocusPointOfInterestSupported
        do {
            try device.lockForConfiguration()
            if exposure {
                device.exposurePointOfInterest = p
                if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            }
            if focus {
                device.focusPointOfInterest = p
                if device.isFocusModeSupported(.continuousAutoFocus) { device.focusMode = .continuousAutoFocus }
            }
            device.unlockForConfiguration()
        } catch {
            // Not fatal: the camera keeps its own metering.
        }
        DispatchQueue.main.async {
            self.supportsExposurePoint = exposure
            self.supportsFocusPoint = focus
        }
    }

    func stop() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning { self.session.stopRunning() }
            DispatchQueue.main.async { self.isRunning = false; self.cameraFPS = 0 }
        }
    }

    private func sessionPreset(for device: AVCaptureDevice) -> AVCaptureSession.Preset {
        let wanted: [AVCaptureSession.Preset]
        switch resolution {
        case .uhd4K: wanted = [.hd4K3840x2160, .hd1920x1080, .hd1280x720, .high]
        case .hd1080: wanted = [.hd1920x1080, .hd1280x720, .high]
        case .hd720: wanted = [.hd1280x720, .high]
        }
        return wanted.first(where: { device.supportsSessionPreset($0) }) ?? .high
    }

    private func configure(device: AVCaptureDevice, preset: AVCaptureSession.Preset) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }

        if let currentInput { session.removeInput(currentInput) }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw CameraError.cannotAddInput(device.localizedName) }
        session.addInput(input)
        currentInput = input

        if session.canSetSessionPreset(preset) { session.sessionPreset = preset }

        if !session.outputs.contains(videoOutput) {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: frameQueue)
            guard session.canAddOutput(videoOutput) else { throw CameraError.cannotAddOutput }
            session.addOutput(videoOutput)
        }
    }

    enum CameraError: LocalizedError {
        case cannotAddInput(String), cannotAddOutput
        var errorDescription: String? {
            switch self {
            case .cannotAddInput(let n): return "Could not use \(n). It may be in use by another app."
            case .cannotAddOutput: return "Could not attach video output."
            }
        }
    }
}

extension CameraManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        fpsCounter += 1
        let now = CACurrentMediaTime()
        if now - fpsWindowStart >= 1 {
            let fps = Double(fpsCounter) / (now - fpsWindowStart)
            fpsCounter = 0; fpsWindowStart = now
            DispatchQueue.main.async { self.cameraFPS = fps }
        }

        onFrame?(pixelBuffer, CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
    }
}
