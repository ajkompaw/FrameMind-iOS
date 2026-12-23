import AVFoundation
import CoreMedia
import CoreVideo
import Foundation
import QuartzCore

struct CapturedPhoto: Sendable {
    let data: Data
    let format: CaptureFormat
}

enum CameraError: LocalizedError, Sendable {
    case sessionUnavailable
    case noCameraAvailable
    case cannotAddInput
    case cannotAddOutput
    case photoCaptureFailed
    case photoDataUnavailable
    case proRAWUnavailable

    var errorDescription: String? {
        switch self {
        case .sessionUnavailable:
            return "The camera session is unavailable."
        case .noCameraAvailable:
            return "No camera is available on this device. FrameMind's live camera needs a physical iPhone."
        case .cannotAddInput:
            return "Couldn't connect to the camera."
        case .cannotAddOutput:
            return "Couldn't configure the camera outputs."
        case .photoCaptureFailed:
            return "The camera isn't ready to take a photo yet."
        case .photoDataUnavailable:
            return "The captured photo didn't contain any image data."
        case .proRAWUnavailable:
            return "ProRAW isn't available on this camera."
        }
    }
}

private struct FrameContext: Sendable {
    var isFrontCamera: Bool
    var supports3DPose: Bool
}

/// Carries an `AVCaptureDevice` across the hop from the session queue to the main
/// actor for `RotationCoordinator` binding. AVFoundation devices are thread-safe for
/// the read-only inspection done there.
private struct DeviceBox: @unchecked Sendable {
    let device: AVCaptureDevice
}

/// An `AVCapturePhotoOutput` delegate that resumes a continuation exactly once.
private final class PhotoCaptureDelegate: NSObject, AVCapturePhotoCaptureDelegate, @unchecked Sendable {
    private let format: CaptureFormat
    private let completion: @Sendable (Result<CapturedPhoto, any Error>) -> Void
    private let lock = NSLock()
    private var isFinished = false

    init(
        format: CaptureFormat,
        completion: @escaping @Sendable (Result<CapturedPhoto, any Error>) -> Void
    ) {
        self.format = format
        self.completion = completion
        super.init()
    }

    private func finish(_ result: Result<CapturedPhoto, any Error>) {
        lock.lock()
        if isFinished {
            lock.unlock()
            return
        }
        isFinished = true
        lock.unlock()
        completion(result)
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishProcessingPhoto photo: AVCapturePhoto,
        error: (any Error)?
    ) {
        if let error {
            finish(.failure(error))
            return
        }
        guard let data = photo.fileDataRepresentation() else {
            finish(.failure(CameraError.photoDataUnavailable))
            return
        }
        finish(.success(CapturedPhoto(data: data, format: format)))
    }

    func photoOutput(
        _ output: AVCapturePhotoOutput,
        didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
        error: (any Error)?
    ) {
        if let error {
            finish(.failure(error))
        } else {
            // If processing succeeded, `finish` was already called above and this is ignored.
            finish(.failure(CameraError.photoDataUnavailable))
        }
    }
}

/// Owns the `AVCaptureSession` and is the only object that touches capture hardware.
///
/// Threading contract:
/// - Every session/device operation (`beginConfiguration`, `startRunning`, zoom,
///   exposure, focus, white balance, photo capture) runs on `sessionQueue`.
/// - Video frames arrive on `videoOutputQueue`; late frames are discarded by
///   AVFoundation and frames are further throttled to ~7 FPS before entering an
///   `AsyncStream` that buffers only the newest item.
/// - Preview-layer rotation and mirroring happen on the main actor via `RotationObserver`.
/// - Hardware state is published through a newest-only `AsyncStream`.
final class CameraSessionManager: NSObject, @unchecked Sendable {
    let session = AVCaptureSession()
    let frames: AsyncStream<AnalysisFrame>
    let hardwareStates: AsyncStream<CameraHardwareState>
    let rotationObserver = RotationObserver()

    private let frameContinuation: AsyncStream<AnalysisFrame>.Continuation
    private let stateContinuation: AsyncStream<CameraHardwareState>.Continuation

    private let sessionQueue = DispatchQueue(label: "com.framemind.camera.session", qos: .userInitiated)
    private let videoOutputQueue = DispatchQueue(label: "com.framemind.camera.video-output", qos: .userInteractive)

    private let photoOutput = AVCapturePhotoOutput()
    private let videoOutput = AVCaptureVideoDataOutput()

    // MARK: Session-queue confined state
    private var videoInput: AVCaptureDeviceInput?
    private var videoDevice: AVCaptureDevice?
    private var photoDelegates: [Int64: PhotoCaptureDelegate] = [:]
    /// Angle applied to the video data output so buffers match the on-screen preview
    /// (and therefore Vision observations align with the overlay geometry).
    private var videoRotationAngle: CGFloat = 90
    /// Angle applied to the photo output so saved images are upright.
    private var photoRotationAngle: CGFloat = 90
    private var isConfigured = false
    private var commandedDisplayZoom: CGFloat?
    private var commandedExposureBias: Float?

    private var manualExposure = false
    private var manualISOValue: Float?
    private var manualDurationValue: Double?

    private var manualFocus = false
    private var manualLensPositionValue: Float?

    private var manualWhiteBalance = false
    private var manualWBTemperatureValue: Float?

    // MARK: Video-output-queue confined state
    private var lastFrameEnqueueTime: CFTimeInterval = 0
    private let minimumFrameInterval: CFTimeInterval = 1.0 / 7.0

    // MARK: Cross-queue state guarded by `frameContextLock`
    private let frameContextLock = NSLock()
    private var frameContext = FrameContext(isFrontCamera: false, supports3DPose: false)

    private var rotationTask: Task<Void, Never>?

    // MARK: - Lifecycle

    override init() {
        let (frames, frameContinuation) = AsyncStream.makeStream(
            of: AnalysisFrame.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        let (hardwareStates, stateContinuation) = AsyncStream.makeStream(
            of: CameraHardwareState.self,
            bufferingPolicy: .bufferingNewest(1)
        )
        self.frames = frames
        self.frameContinuation = frameContinuation
        self.hardwareStates = hardwareStates
        self.stateContinuation = stateContinuation
        super.init()
        startRotationForwarding()
    }

    deinit {
        rotationTask?.cancel()
        frameContinuation.finish()
        stateContinuation.finish()
    }

    private func startRotationForwarding() {
        let rotations = rotationObserver.rotations
        rotationTask = Task.detached(priority: .userInitiated) { [weak self] in
            for await angles in rotations {
                guard !Task.isCancelled, let self else { break }
                self.enqueueRotation(angles)
            }
        }
    }

    private func enqueueRotation(_ angles: CameraRotationAngles) {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.videoRotationAngle = angles.preview
            self.photoRotationAngle = angles.capture
            self.applyRotationAnglesToOutputs()
        }
    }

    // MARK: - Authorization

    static var authorizationStatus: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .video)
    }

    static func requestCameraAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .video) { granted in
                continuation.resume(returning: granted)
            }
        }
    }

    // MARK: - Preview layer

    /// Called from `CameraPreviewView.makeUIView` on the main actor.
    @MainActor
    func attachPreviewLayer(_ layer: AVCaptureVideoPreviewLayer) {
        rotationObserver.setPreviewLayer(layer)
    }

    /// Callable from the session queue; hops to the main actor to bind the new device
    /// to `RotationCoordinator`.
    private func notifyRotationDeviceChanged(_ device: AVCaptureDevice) {
        let observer = rotationObserver
        let box = DeviceBox(device: device)
        Task { @MainActor in
            observer.setDevice(box.device)
        }
    }

    // MARK: - Session configuration

    func configure() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CameraError.sessionUnavailable)
                    return
                }
                do {
                    try self.configureOnQueue()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func configureOnQueue() throws {
        guard let device = Self.preferredDevice(for: .back) ?? Self.preferredDevice(for: .front) else {
            throw CameraError.noCameraAvailable
        }

        session.beginConfiguration()
        var committed = false
        do {
            if session.canSetSessionPreset(.photo) {
                session.sessionPreset = .photo
            }

            // Rebuild the video input (also makes retry after a partial failure safe).
            for input in session.inputs where input is AVCaptureDeviceInput {
                session.removeInput(input)
            }
            let input = try AVCaptureDeviceInput(device: device)
            guard session.canAddInput(input) else { throw CameraError.cannotAddInput }
            session.addInput(input)
            videoInput = input
            videoDevice = device

            // Photo output (configured for Apple ProRAW before the session starts).
            if !session.outputs.contains(where: { ($0 as? AVCapturePhotoOutput) === photoOutput }) {
                guard session.canAddOutput(photoOutput) else { throw CameraError.cannotAddOutput }
                session.addOutput(photoOutput)
                // Must be configured before the session starts. Allows settings to
                // request .quality and ProRAW while still letting manual exposure ask
                // for .speed on a per-capture basis.
                photoOutput.maxPhotoQualityPrioritization = .quality
                if photoOutput.isAppleProRAWSupported {
                    photoOutput.isAppleProRAWEnabled = true
                }
            }

            // Video data output for on-device analysis.
            if !session.outputs.contains(where: { ($0 as? AVCaptureVideoDataOutput) === videoOutput }) {
                videoOutput.alwaysDiscardsLateVideoFrames = true
                videoOutput.videoSettings = [
                    kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
                ]
                videoOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
                guard session.canAddOutput(videoOutput) else { throw CameraError.cannotAddOutput }
                session.addOutput(videoOutput)
            }

            session.commitConfiguration()
            committed = true
        } catch {
            if !committed {
                session.commitConfiguration()
            }
            throw error
        }

        isConfigured = true
        commandedDisplayZoom = nil
        commandedExposureBias = nil
        resetManualStateOnQueue()
        applyOutputConnectionSettings()
        updateFrameContext(for: device)
        notifyRotationDeviceChanged(device)
        publishState()
    }

    private static func preferredDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        let deviceTypes: [AVCaptureDevice.DeviceType] = position == .back
            ? [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            : [.builtInTrueDepthCamera, .builtInWideAngleCamera]

        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: position
        )

        // Prefer virtual multi-camera hardware for smooth hardware-backed zoom ramps.
        for deviceType in deviceTypes {
            if let device = discovery.devices.first(where: { $0.deviceType == deviceType }) {
                return device
            }
        }
        return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position)
    }

    private func applyOutputConnectionSettings() {
        let outputs: [AVCaptureOutput] = [photoOutput, videoOutput]
        for output in outputs {
            guard let connection = output.connection(with: .video) else { continue }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                // Outputs stay unmirrored. Vision analyzes unmirrored buffers while
                // overlays mirror X for the front camera's mirrored preview.
                connection.isVideoMirrored = false
            }
        }
        applyRotationAnglesToOutputs()
    }

    private func applyRotationAnglesToOutputs() {
        // Video data: follow the preview angle so Vision's upright buffers share the
        // preview's orientation. Front-camera mirroring is handled later by mapping X.
        if let videoConnection = videoOutput.connection(with: .video),
           videoConnection.isVideoRotationAngleSupported(videoRotationAngle) {
            videoConnection.videoRotationAngle = videoRotationAngle
        }

        // Photos: follow the capture angle so saved images are upright.
        if let photoConnection = photoOutput.connection(with: .video),
           photoConnection.isVideoRotationAngleSupported(photoRotationAngle) {
            photoConnection.videoRotationAngle = photoRotationAngle
        }
    }

    private func updateFrameContext(for device: AVCaptureDevice) {
        let hasDepthFormats = !device.activeFormat.supportedDepthDataFormats.isEmpty
        let hasLiDAR = AVCaptureDevice.default(.builtInLiDARDepthCamera, for: .video, position: .back) != nil
        let hasTrueDepth = AVCaptureDevice.default(.builtInTrueDepthCamera, for: .video, position: .front) != nil

        let context = FrameContext(
            isFrontCamera: device.position == .front,
            supports3DPose: hasDepthFormats || hasLiDAR || hasTrueDepth
        )
        frameContextLock.lock()
        frameContext = context
        frameContextLock.unlock()
    }

    // MARK: - Running

    func start() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                if self.isConfigured && !self.session.isRunning {
                    self.session.startRunning()
                    // Rebind rotation once the session is running. Preview layers only
                    // expose a connection after the session has an active input, and
                    // this guarantees the initial preview/capture angles are applied
                    // even if the layer attached before startRunning().
                    if let device = self.videoDevice {
                        self.notifyRotationDeviceChanged(device)
                    }
                }
                continuation.resume()
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume()
                    return
                }
                if self.session.isRunning {
                    self.session.stopRunning()
                }
                continuation.resume()
            }
        }
    }

    func switchCamera() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            sessionQueue.async { [weak self] in
                self?.switchCameraOnQueue()
                continuation.resume()
            }
        }
    }

    private func switchCameraOnQueue() {
        guard isConfigured else { return }

        let targetPosition: AVCaptureDevice.Position = (videoDevice?.position == .front) ? .back : .front
        guard let newDevice = Self.preferredDevice(for: targetPosition)
            ?? Self.preferredDevice(for: targetPosition == .front ? .back : .front) else {
            return
        }
        guard let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

        let oldInput = videoInput
        session.beginConfiguration()
        if let oldInput {
            session.removeInput(oldInput)
        }
        guard session.canAddInput(newInput) else {
            if let oldInput {
                session.addInput(oldInput)
            }
            session.commitConfiguration()
            return
        }
        session.addInput(newInput)
        session.commitConfiguration()

        videoInput = newInput
        videoDevice = newDevice
        commandedDisplayZoom = nil
        commandedExposureBias = nil
        resetManualStateOnQueue()
        applyOutputConnectionSettings()
        updateFrameContext(for: newDevice)
        notifyRotationDeviceChanged(newDevice)
        publishState()
    }

    // MARK: - Zoom

    /// Sets display zoom (1.0 = wide lens). Pass a rate for a smooth hardware ramp, or
    /// `nil` for direct tracking (slider / pinch).
    func setDisplayZoom(_ displayZoom: CGFloat, rate: Float? = nil) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            let multiplier = max(device.displayVideoZoomFactorMultiplier, 0.01)
            let requestedFactor = displayZoom / multiplier
            let clampedFactor = min(
                max(requestedFactor, device.minAvailableVideoZoomFactor),
                device.maxAvailableVideoZoomFactor
            )
            let clampedDisplayZoom = clampedFactor * multiplier

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                if abs(device.videoZoomFactor - clampedFactor) > 0.001 {
                    if let rate, rate > 0 {
                        device.ramp(toVideoZoomFactor: clampedFactor, withRate: rate)
                    } else {
                        device.videoZoomFactor = clampedFactor
                    }
                }
                self.commandedDisplayZoom = clampedDisplayZoom
            } catch {
                // Keep the last known target if the device refuses configuration.
            }
            self.publishState()
        }
    }

    // MARK: - Exposure bias

    func setExposureBias(_ bias: Float) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            let clamped = min(max(bias, device.minExposureTargetBias), device.maxExposureTargetBias)
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                device.setExposureTargetBias(clamped, completionHandler: nil)
                self.commandedExposureBias = clamped
            } catch {
                // Leave the previous bias in place.
            }
            self.publishState()
        }
    }

    // MARK: - Focus & metering point

    /// User tap-to-focus. `point` is in the full-screen preview's / preview layer's
    /// coordinate space. Must be called on the main actor.
    @MainActor
    func focusAndMeter(atViewPoint point: CGPoint) {
        guard let devicePoint = rotationObserver.captureDevicePoint(forLayerPoint: point) else { return }
        focusAndMeter(atDevicePoint: devicePoint)
    }

    /// AI-selected focus/metering point. `point` is a top-left, mirrored normalized
    /// image point (matching what the user sees on screen). Must be called on main.
    @MainActor
    func focusAndMeter(atPreviewNormalizedImagePoint point: CGPoint, imageSize: CGSize) {
        guard let devicePoint = rotationObserver.captureDevicePoint(
            forNormalizedPreviewPoint: point,
            imageSize: imageSize
        ) else { return }
        focusAndMeter(atDevicePoint: devicePoint)
    }

    func resetFocusAndExposurePoint() {
        focusAndMeter(atDevicePoint: CGPoint(x: 0.5, y: 0.5))
    }

    private func focusAndMeter(atDevicePoint devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            self?.focusAndMeterOnQueue(at: devicePoint)
        }
    }

    private func focusAndMeterOnQueue(at devicePoint: CGPoint) {
        guard let device = videoDevice else { return }
        let point = CGPoint(
            x: min(max(devicePoint.x, 0), 1),
            y: min(max(devicePoint.y, 0), 1)
        )

        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }

            if !manualFocus,
               device.isFocusPointOfInterestSupported,
               device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .continuousAutoFocus
            }

            if !manualExposure,
               device.isExposurePointOfInterestSupported,
               device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
        } catch {
            // Hardware refused the point; keep the previous focus/exposure point.
        }
        publishState()
    }

    // MARK: - Manual exposure (ISO + shutter)

    func setManualExposure(enabled: Bool, iso: Float? = nil, duration: Double? = nil) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }
            let format = device.activeFormat

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if enabled {
                    guard device.isExposureModeSupported(.custom) else {
                        self.clearManualExposureState()
                        self.commandedExposureBias = nil
                        self.publishState()
                        return
                    }

                    let minISO = format.minISO
                    let maxISO = max(format.maxISO, minISO)
                    let targetISO = min(max(iso ?? self.manualISOValue ?? device.iso, minISO), maxISO)

                    let minDuration = Self.seconds(format.minExposureDuration, fallback: 1.0 / 8000.0)
                    let maxDuration = max(
                        Self.seconds(format.maxExposureDuration, fallback: 1.0),
                        minDuration
                    )
                    let requested = duration ?? self.manualDurationValue
                        ?? Self.seconds(device.exposureDuration, fallback: 1.0 / 60.0)
                    let targetDuration = min(max(requested, minDuration), maxDuration)

                    self.manualISOValue = targetISO
                    self.manualDurationValue = targetDuration
                    self.manualExposure = true

                    let time = CMTime(seconds: targetDuration, preferredTimescale: 1_000_000)
                    device.setExposureModeCustom(duration: time, iso: targetISO, completionHandler: nil)
                } else {
                    self.clearManualExposureState()
                    if device.isExposureModeSupported(.continuousAutoExposure) {
                        device.exposureMode = .continuousAutoExposure
                    }
                }
            } catch {
                // Leave the prior mode; state will reflect whatever the device kept.
            }
            self.publishState()
        }
    }

    // MARK: - Manual focus

    func setManualFocus(enabled: Bool, lensPosition: Float? = nil) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if enabled {
                    guard device.isFocusModeSupported(.locked) else {
                        self.clearManualFocusState()
                        self.publishState()
                        return
                    }
                    let position = min(max(lensPosition ?? device.lensPosition, 0.0), 1.0)
                    self.manualLensPositionValue = position
                    self.manualFocus = true
                    device.focusMode = .locked
                    device.setFocusModeLocked(lensPosition: position, completionHandler: nil)
                } else {
                    self.clearManualFocusState()
                    if device.isFocusModeSupported(.continuousAutoFocus) {
                        device.focusMode = .continuousAutoFocus
                    }
                }
            } catch {
                // Keep the previous focus mode.
            }
            self.publishState()
        }
    }

    // MARK: - Manual white balance

    func setManualWhiteBalance(enabled: Bool, temperature: Float = 5200, tint: Float = 0) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if enabled {
                    guard device.isWhiteBalanceModeSupported(.locked) else {
                        self.clearManualWhiteBalanceState()
                        self.publishState()
                        return
                    }

                    let clampedTemperature = min(max(temperature, 2500), 9000)
                    let clampedTint = min(max(tint, -150), 150)
                    let requested = device.deviceWhiteBalanceGains(
                        for: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                            temperature: clampedTemperature,
                            tint: clampedTint
                        )
                    )
                    let maxGain = max(device.maxWhiteBalanceGain, 1.0)
                    let gains = AVCaptureDevice.WhiteBalanceGains(
                        redGain: min(max(requested.redGain, 1.0), maxGain),
                        greenGain: min(max(requested.greenGain, 1.0), maxGain),
                        blueGain: min(max(requested.blueGain, 1.0), maxGain)
                    )

                    self.manualWBTemperatureValue = clampedTemperature
                    self.manualWhiteBalance = true
                    device.whiteBalanceMode = .locked
                    device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
                } else {
                    self.clearManualWhiteBalanceState()
                    if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                        device.whiteBalanceMode = .continuousAutoWhiteBalance
                    }
                }
            } catch {
                // Keep the previous white balance mode.
            }
            self.publishState()
        }
    }

    /// Returns exposure, focus and white balance to their continuous auto modes.
    func resetManualControls() {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.videoDevice else { return }

            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }

                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                }
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                }
                self.clearManualExposureState()
                self.clearManualFocusState()
                self.clearManualWhiteBalanceState()
            } catch {
                // State below still reflects what actually changed.
            }
            self.publishState()
        }
    }

    private func resetManualStateOnQueue() {
        manualExposure = false
        manualFocus = false
        manualWhiteBalance = false
        clearManualExposureState()
        clearManualFocusState()
        clearManualWhiteBalanceState()
    }

    private func clearManualExposureState() {
        manualExposure = false
        manualISOValue = nil
        manualDurationValue = nil
    }

    private func clearManualFocusState() {
        manualFocus = false
        manualLensPositionValue = nil
    }

    private func clearManualWhiteBalanceState() {
        manualWhiteBalance = false
        manualWBTemperatureValue = nil
    }

    // MARK: - Photo capture

    func capturePhoto(format: CaptureFormat) async throws -> CapturedPhoto {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<CapturedPhoto, any Error>) in
            sessionQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(throwing: CameraError.sessionUnavailable)
                    return
                }
                guard self.isConfigured, self.session.isRunning else {
                    continuation.resume(throwing: CameraError.photoCaptureFailed)
                    return
                }

                let settings: AVCapturePhotoSettings
                do {
                    settings = try self.makePhotoSettings(format: format)
                } catch {
                    continuation.resume(throwing: error)
                    return
                }

                let settingsID = settings.uniqueID
                let delegate = PhotoCaptureDelegate(format: format) { [weak self] result in
                    if let self {
                        self.sessionQueue.async { [weak self] in
                            self?.photoDelegates.removeValue(forKey: settingsID)
                        }
                    }
                    continuation.resume(with: result)
                }
                self.photoDelegates[settingsID] = delegate
                self.photoOutput.capturePhoto(with: settings, delegate: delegate)
            }
        }
    }

    private func makePhotoSettings(format: CaptureFormat) throws -> AVCapturePhotoSettings {
        let settings: AVCapturePhotoSettings

        switch format {
        case .heif:
            if photoOutput.availablePhotoCodecTypes.contains(.hevc) {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            } else {
                settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
            }
        case .jpeg:
            settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.jpeg])
        case .proRAW:
            guard photoOutput.isAppleProRAWSupported else {
                throw CameraError.proRAWUnavailable
            }
            let rawTypes = photoOutput.availableRawPhotoPixelFormatTypes
            let rawType = rawTypes.first(where: { AVCapturePhotoOutput.isAppleProRAWPixelFormat($0.uint32Value) })
                ?? rawTypes.first
            guard let rawType else {
                throw CameraError.proRAWUnavailable
            }
            settings = AVCapturePhotoSettings(rawPixelFormatType: rawType.uint32Value)
        }

        // With manual exposure we ask for speed so the system honors the custom
        // duration/ISO instead of temporarily overriding them for fusion.
        if format == .proRAW {
            settings.photoQualityPrioritization = .quality
        } else if manualExposure {
            settings.photoQualityPrioritization = .speed
        } else {
            settings.photoQualityPrioritization = .quality
        }
        return settings
    }

    // MARK: - State publishing

    private func publishState() {
        guard let device = videoDevice else { return }
        stateContinuation.yield(makeHardwareState(device: device))
    }

    private func makeHardwareState(device: AVCaptureDevice) -> CameraHardwareState {
        let format = device.activeFormat
        let multiplier = max(device.displayVideoZoomFactorMultiplier, 0.01)
        let minDisplayZoom = device.minAvailableVideoZoomFactor * multiplier
        let maxDisplayZoom = max(device.maxAvailableVideoZoomFactor, device.minAvailableVideoZoomFactor) * multiplier
        let actualDisplayZoom = device.videoZoomFactor * multiplier

        let fallbackDuration = 1.0 / 60.0
        let minShutter = max(Self.seconds(format.minExposureDuration, fallback: 1.0 / 8000.0), 0.0001)
        let maxShutter = max(Self.seconds(format.maxExposureDuration, fallback: 1.0), minShutter)

        var state = CameraHardwareState()
        state.position = device.position == .front ? .front : .back
        state.cameraName = Self.displayName(for: device)
        state.minZoom = minDisplayZoom
        state.maxZoom = maxDisplayZoom
        state.zoom = min(max(commandedDisplayZoom ?? actualDisplayZoom, minDisplayZoom), maxDisplayZoom)
        state.minExposureBias = device.minExposureTargetBias
        state.maxExposureBias = device.maxExposureTargetBias
        state.exposureBias = commandedExposureBias ?? device.exposureTargetBias
        state.minISO = format.minISO
        state.maxISO = format.maxISO
        state.iso = manualExposure ? (manualISOValue ?? device.iso) : device.iso
        state.minShutterDuration = minShutter
        state.maxShutterDuration = maxShutter
        state.shutterDuration = manualExposure
            ? (manualDurationValue ?? Self.seconds(device.exposureDuration, fallback: fallbackDuration))
            : Self.seconds(device.exposureDuration, fallback: fallbackDuration)
        state.lensPosition = manualFocus ? (manualLensPositionValue ?? device.lensPosition) : device.lensPosition
        state.whiteBalanceTemperature = manualWhiteBalance ? (manualWBTemperatureValue ?? 5200) : 5200
        state.manualExposureEnabled = manualExposure
        state.manualFocusEnabled = manualFocus
        state.manualWhiteBalanceEnabled = manualWhiteBalance
        state.supportsProRAW = photoOutput.isAppleProRAWSupported
        state.displayZoomMultiplier = multiplier
        return state
    }

    private static func seconds(_ time: CMTime, fallback: Double) -> Double {
        let value = time.seconds
        return value.isFinite && value > 0 ? value : fallback
    }

    private static func displayName(for device: AVCaptureDevice) -> String {
        if device.deviceType == .builtInTripleCamera { return "Triple Camera" }
        if device.deviceType == .builtInDualWideCamera { return "Dual Wide Camera" }
        if device.deviceType == .builtInDualCamera { return "Dual Camera" }
        if device.deviceType == .builtInTrueDepthCamera { return "TrueDepth Camera" }
        if device.deviceType == .builtInWideAngleCamera {
            return device.position == .front ? "Front Camera" : "Wide Camera"
        }
        return device.localizedName
    }
}

// MARK: - Video frame delivery

extension CameraSessionManager: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard (output as? AVCaptureVideoDataOutput) === videoOutput else { return }
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        // Runs on the serial videoOutputQueue. Throttle to ~7 FPS; the analysis
        // stream additionally keeps only the newest frame, so a busy analyzer never
        // builds a backlog and the preview stays at full frame rate.
        let now = CACurrentMediaTime()
        guard now - lastFrameEnqueueTime >= minimumFrameInterval else { return }
        lastFrameEnqueueTime = now

        frameContextLock.lock()
        let context = frameContext
        frameContextLock.unlock()

        frameContinuation.yield(
            AnalysisFrame(
                pixelBuffer: pixelBuffer,
                timestamp: now,
                isFrontCamera: context.isFrontCamera,
                supports3DPose: context.supports3DPose
            )
        )
    }
}
