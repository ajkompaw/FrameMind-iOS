import AVFoundation
import CoreGraphics
import Foundation
import Observation
import QuartzCore
import SwiftUI
import UIKit

/// The app's main-actor coordinator. It bridges the camera pipeline, the on-device
/// analysis actor, the tuning/coaching engines, and the local SwiftData learning store.
@MainActor
@Observable
final class CameraViewModel {
    // MARK: - Services

    @ObservationIgnored let manager: CameraSessionManager
    @ObservationIgnored let repository: PreferenceRepository
    @ObservationIgnored let motion: MotionLevelManager
    /// Bundled, cited photographer knowledge base (styles, EV tables, looks, poses, ideas).
    @ObservationIgnored let knowledge: PhotographerKnowledgeBase
    @ObservationIgnored private let pipeline: SceneAnalysisPipeline
    @ObservationIgnored private var autoTuner = AutoTuner()
    @ObservationIgnored private var coachEngine = CoachEngine()
    @ObservationIgnored private var observationTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var feedbackDismissTask: Task<Void, Never>?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?
    @ObservationIgnored private var tapFocusClearTask: Task<Void, Never>?

    /// Pose strategy trained from COCO 2017 annotations, bundled as a Core ML model.
    @ObservationIgnored private let poseModel: PoseContextModel
    /// Optional on-device location + compass reading for solar geometry.
    @ObservationIgnored private let solarProvider: SolarLocationProvider
    @ObservationIgnored private var cachedPoseModelScores: [String: Float] = [:]
    @ObservationIgnored private var lastPoseScoreSignature = ""
    @ObservationIgnored private var lastPoseScoreAt: TimeInterval = -.greatestFiniteMagnitude

    @ObservationIgnored private var didBootstrap = false
    @ObservationIgnored private var isSceneActive = true
    @ObservationIgnored private var isSessionActive = false
    @ObservationIgnored private var lastUserFocusAt: TimeInterval = -.greatestFiniteMagnitude
    @ObservationIgnored private var lastCenterResetAt: TimeInterval = -.greatestFiniteMagnitude
    @ObservationIgnored private var lastStyleIntent: SceneIntent?
    @ObservationIgnored private var isUserStyleSelection = false
    @ObservationIgnored private var isLookPinnedByUser = false
    @ObservationIgnored private var isPosePinnedByUser = false
    @ObservationIgnored private let maximumUserZoom: CGFloat = 8.0

    // MARK: - Observable UI state

    var cameraStatus: CameraStatus = .idle
    var hardware = CameraHardwareState.placeholder
    var snapshot: SceneSnapshot?

    var selectedStyle: PhotoStyle = .cinematicHalfBody
    var styleSuggestions: [StyleSuggestion] = []
    var autoTuneEnabled = true
    var locks = AutoTuneLocks()
    var overlayOptions = OverlayOptions()
    var captureFormat: CaptureFormat = .heif

    /// When enabled, the active look's Core Image recipe is baked into saved photos.
    var autoGradeEnabled = true
    /// Look selected in Aesthetic Studio (auto-synced to the style unless pinned by the user).
    var selectedLookID: String = ""
    /// Pose plan shown as a ghost overlay and used for plan-specific coaching.
    var selectedPosePlanID: String?
    /// Ranked poses for the current scene with reasons (ranked by the Core ML model + priors).
    var poseRankings: [PoseRankingResult] = []
    /// Live eye locations, blink state and the best look target.
    var gazeInsight: GazeInsight?
    /// Sun/key-light placement and pose-placement recommendation.
    var sunInsight: SunInsight?
    /// Latest optional on-device solar reading (nil until location is granted).
    var solarObservation: SolarObservation?

    var coachTip: CoachTip?
    var shutterRisk = false
    var shutterWarning: String?

    var isCapturing = false
    var isSwitchingCamera = false
    var lastThumbnail: UIImage?
    var feedback: PendingFeedback?
    var toast: ToastMessage?
    var flashOpacity: Double = 0
    var tapFocusPoint: CGPoint?

    // Manual-control drafts (kept in sync with hardware while the matching mode is auto).
    var manualExposureEnabled = false
    var manualFocusEnabled = false
    var manualWhiteBalanceEnabled = false
    var manualISO: Float = 100
    var manualShutterSeconds: Double = 1.0 / 60.0
    var manualFocusPosition: Float = 0.5
    var manualWBTemperature: Float = 5200

    // MARK: - Init

    init(repository: PreferenceRepository, knowledge: PhotographerKnowledgeBase = .bundled) {
        self.repository = repository
        self.knowledge = knowledge
        self.manager = CameraSessionManager()
        self.motion = MotionLevelManager()
        self.pipeline = SceneAnalysisPipeline()
        self.poseModel = PoseContextModel.shared
        self.solarProvider = SolarLocationProvider()
        if let look = knowledge.lookForStyle(.cinematicHalfBody) ?? knowledge.looks.first {
            self.selectedLookID = look.id
        }
    }

    // MARK: - Knowledge lookups & aesthetic context

    var selectedLook: LookPreset? {
        knowledge.look(id: selectedLookID)
    }

    var selectedPosePlan: PosePreset? {
        guard let selectedPosePlanID else { return nil }
        return knowledge.pose(id: selectedPosePlanID)
    }

    var aestheticInput: AestheticInput {
        AestheticInput(
            intent: snapshot?.intent ?? .general,
            style: selectedStyle,
            lighting: snapshot?.lighting.condition ?? .balanced,
            hour: Calendar.current.component(.hour, from: Date())
        )
    }

    /// Ranked aesthetic ideas for the current scene, style, light and time of day.
    var aestheticIdeas: [AestheticIdea] {
        AestheticAdvisor.suggestions(for: aestheticInput, knowledge: knowledge, limit: 6)
    }

    /// Ranked pose plans for the current scene and style, with scan/model reasons.
    var poseIdeas: [PosePreset] {
        if !poseRankings.isEmpty {
            return poseRankings.map(\.pose)
        }
        return PoseAdvisor.suggestions(for: aestheticInput.intent, style: selectedStyle, knowledge: knowledge, limit: 4)
    }

    /// All bundled looks for the look picker.
    var allLooks: [LookPreset] {
        knowledge.looks
    }

    /// True when the bundled Core ML pose ranker loaded successfully.
    var poseModelAvailable: Bool {
        poseModel.isAvailable
    }

    /// Ranking result (score, model score, reasons) for one pose in the current scene.
    func poseRanking(for poseID: String) -> PoseRankingResult? {
        poseRankings.first { $0.id == poseID }
    }

    // MARK: - Derived readouts

    var styleHeadline: String {
        snapshot?.intent.suggestionLead ?? "Reading the scene…"
    }

    var zoomReadout: String {
        String(format: "%.1f×", Double(hardware.zoom))
    }

    var exposureReadout: String {
        let value = hardware.exposureBias
        if abs(value) < 0.05 { return "0.0 EV" }
        return String(format: "%+.1f EV", value)
    }

    var shutterReadout: String {
        ShutterSafety.formatted(hardware.shutterDuration)
    }

    var hardwareSummary: String {
        "\(zoomReadout) · \(exposureReadout) · \(shutterReadout)"
    }

    var availableCaptureFormats: [CaptureFormat] {
        hardware.supportsProRAW ? [.heif, .jpeg, .proRAW] : [.heif, .jpeg]
    }

    var isAiControllingZoom: Bool {
        autoTuneEnabled && !locks.zoom
    }

    var isAiControllingExposure: Bool {
        autoTuneEnabled && !locks.exposure && !manualExposureEnabled
    }

    // MARK: - Lifecycle

    func bootstrap() async {
        guard !didBootstrap else { return }
        didBootstrap = true
        configureSolarProvider()
        startObservationLoops()

        switch CameraSessionManager.authorizationStatus {
        case .authorized:
            await startCamera()
        case .notDetermined:
            cameraStatus = .idle
        case .denied:
            cameraStatus = .denied
        case .restricted:
            cameraStatus = .restricted
        @unknown default:
            cameraStatus = .denied
        }
    }

    private func configureSolarProvider() {
        solarProvider.onUpdate = { [weak self] observation in
            Task { @MainActor [weak self] in
                self?.handleSolarUpdate(observation)
            }
        }
    }

    /// Called after camera access is ready. Location is optional: if denied, the
    /// SunAdvisor keeps working from scene light analysis alone.
    private func startSolarTrackingIfNeeded() {
        solarProvider.requestAccessAndStart()
    }

    private func handleSolarUpdate(_ observation: SolarObservation?) {
        solarObservation = observation
        guard let snapshot else { return }
        refreshSceneIntelligence(for: snapshot, forcePoseSwitch: false)
        self.snapshot?.gaze = gazeInsight
        evaluateCoach(for: snapshot, at: CACurrentMediaTime())
    }

    func enableCameraTapped() async {
        guard cameraStatus == .idle else { return }
        cameraStatus = .requestingPermission
        let granted = await CameraSessionManager.requestCameraAccess()
        if granted {
            await startCamera()
        } else {
            cameraStatus = .denied
        }
    }

    func retryCamera() async {
        await startCamera()
    }

    private func startCamera() async {
        cameraStatus = .preparing
        do {
            try await manager.configure()
            cameraStatus = .running
            if isSceneActive {
                isSessionActive = true
                await manager.start()
                motion.start()
                startSolarTrackingIfNeeded()
            }
        } catch {
            cameraStatus = .failed(Self.errorMessage(for: error))
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        switch phase {
        case .active:
            isSceneActive = true
            let auth = CameraSessionManager.authorizationStatus
            if (cameraStatus == .denied || cameraStatus == .restricted), auth == .authorized {
                Task { [weak self] in
                    guard let self else { return }
                    await self.startCamera()
                }
                return
            }
            guard cameraStatus == .running, !isSessionActive else { return }
            isSessionActive = true
            solarProvider.start()
            Task { [weak self] in
                guard let self else { return }
                await self.manager.start()
                self.motion.start()
            }
        case .inactive, .background:
            isSceneActive = false
            solarProvider.stop()
            guard isSessionActive else {
                motion.stop()
                return
            }
            isSessionActive = false
            motion.stop()
            Task { [weak self] in
                guard let self else { return }
                await self.manager.stop()
            }
        @unknown default:
            break
        }
    }

    func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    // MARK: - Observation loops

    private func startObservationLoops() {
        guard observationTasks.isEmpty else { return }

        // Frames: the manager yields at most ~7 FPS and buffers one frame; the pipeline
        // actor does the Vision work away from the main actor.
        let frameTask = Task { [weak self] in
            guard let self else { return }
            for await frame in self.manager.frames {
                if Task.isCancelled { break }
                guard let snapshot = await self.pipeline.process(frame) else { continue }
                if Task.isCancelled { break }
                self.handle(snapshot: snapshot)
            }
        }

        let stateTask = Task { [weak self] in
            guard let self else { return }
            for await state in self.manager.hardwareStates {
                if Task.isCancelled { break }
                self.handle(hardwareState: state)
            }
        }

        observationTasks = [frameTask, stateTask]
    }

    // MARK: - Hardware state

    private func handle(hardwareState state: CameraHardwareState) {
        hardware = state
        manualExposureEnabled = state.manualExposureEnabled
        manualFocusEnabled = state.manualFocusEnabled
        manualWhiteBalanceEnabled = state.manualWhiteBalanceEnabled

        if !state.manualExposureEnabled {
            manualISO = state.iso
            manualShutterSeconds = state.shutterDuration
        }
        if !state.manualFocusEnabled {
            manualFocusPosition = state.lensPosition
        }
        if captureFormat == .proRAW && !state.supportsProRAW {
            captureFormat = .heif
        }

        let risk = ShutterSafety.isAtRisk(state.shutterDuration)
        let warning = risk ? ShutterSafety.warning(for: state.shutterDuration) : nil
        if risk != shutterRisk { shutterRisk = risk }
        if warning != shutterWarning { shutterWarning = warning }

        if let snapshot {
            evaluateCoach(for: snapshot, at: CACurrentMediaTime())
        }
    }

    // MARK: - Scene snapshots

    private func handle(snapshot: SceneSnapshot) {
        self.snapshot = snapshot
        refreshStyleSuggestions(for: snapshot.intent, allowAutoSelect: true)
        refreshSceneIntelligence(for: snapshot, forcePoseSwitch: false)
        self.snapshot?.gaze = gazeInsight
        let now = CACurrentMediaTime()
        applyAutoTune(with: snapshot, now: now)
        evaluateCoach(for: snapshot, at: now)
    }

    /// Re-runs pose ranking, sun/shade guidance and gaze targeting for one snapshot.
    /// `forcePoseSwitch` is used when the user picks a new style, so the best pose
    /// for that style can replace the current suggestion even if it was close.
    private func refreshSceneIntelligence(for snapshot: SceneSnapshot, forcePoseSwitch: Bool) {
        let modelScores = poseModelScores(for: snapshot)
        let provisionalSun = SunAdvisor.insight(snapshot: snapshot, solar: solarObservation, pose: selectedPosePlan)
        let rankings = PoseRanker.rankedPoses(
            snapshot: snapshot,
            style: selectedStyle,
            sun: provisionalSun,
            knowledge: knowledge,
            modelScores: modelScores,
            limit: 6
        )
        poseRankings = rankings

        if !isPosePinnedByUser, let top = rankings.first {
            let current = selectedPosePlanID.flatMap { id in rankings.first(where: { $0.id == id }) }
            let shouldSwitch: Bool
            if forcePoseSwitch || current == nil {
                shouldSwitch = current?.id != top.id
            } else if let current {
                shouldSwitch = top.score > current.score + 0.45
            } else {
                shouldSwitch = true
            }
            if shouldSwitch, selectedPosePlanID != top.id {
                selectedPosePlanID = top.id
            }
        } else if rankings.isEmpty, !isPosePinnedByUser {
            selectedPosePlanID = PoseAdvisor.topSuggestion(for: snapshot.intent, style: selectedStyle, knowledge: knowledge)?.id
        }

        let finalSun = SunAdvisor.insight(snapshot: snapshot, solar: solarObservation, pose: selectedPosePlan)
        sunInsight = finalSun
        gazeInsight = GazeAdvisor.insight(snapshot: snapshot, sun: finalSun, posePlan: selectedPosePlan)
    }

    /// Scores every bundled pose with the Core ML model, cached for two seconds or
    /// until the scene context bucket changes. The 63-float vector matches Python.
    private func poseModelScores(for snapshot: SceneSnapshot) -> [String: Float] {
        guard poseModel.isAvailable else { return [:] }
        let box = snapshot.primaryPose?.boundingBox ?? snapshot.primaryFace?.boundingBox
        let coverage = Int(((box?.height ?? 0.55) * 12).rounded())
        let center = Int(((box?.midX ?? 0.5) * 12).rounded())
        let signature = [
            snapshot.surroundings.environment.rawValue,
            snapshot.surroundings.outfit.rawValue,
            snapshot.intent.rawValue,
            "\(coverage)",
            "\(center)",
            "\(min(snapshot.subjectCount, 4))"
        ].joined(separator: "|")
        let now = CACurrentMediaTime()
        if signature == lastPoseScoreSignature, now - lastPoseScoreAt < 2.0 {
            return cachedPoseModelScores
        }

        let context = PoseFeatureBuilder.contextVector(for: snapshot)
        var scores: [String: Float] = [:]
        for pose in knowledge.poses {
            if let score = poseModel.score(pose: pose, context: context) {
                scores[pose.id] = score
            }
        }
        cachedPoseModelScores = scores
        lastPoseScoreSignature = signature
        lastPoseScoreAt = now
        return scores
    }

    /// Refreshes sun, gaze and coaching after a pose plan is picked manually.
    private func refreshGuidanceAfterPoseChange() {
        guard let snapshot else { return }
        let sun = SunAdvisor.insight(snapshot: snapshot, solar: solarObservation, pose: selectedPosePlan)
        sunInsight = sun
        gazeInsight = GazeAdvisor.insight(snapshot: snapshot, sun: sun, posePlan: selectedPosePlan)
        self.snapshot?.gaze = gazeInsight
    }

    private func refreshStyleSuggestions(for intent: SceneIntent, allowAutoSelect: Bool) {
        let suggestions = StyleRecommender.suggestions(
            for: intent,
            profile: repository.profile,
            limit: 3,
            knowledge: knowledge
        )
        styleSuggestions = suggestions

        guard allowAutoSelect else { return }

        let intentChanged = lastStyleIntent != intent
        if intentChanged {
            lastStyleIntent = intent
            isUserStyleSelection = false
            // A new scene gets a fresh pose suggestion; a pinned pose is respected
            // until the scene itself changes.
            isPosePinnedByUser = false
        }
        if !isUserStyleSelection, let top = suggestions.first, top.style != selectedStyle {
            selectedStyle = top.style
            applyDefaultLookForSelectedStyle()
        }
    }

    /// User picked a style pill. Remember it as a weak learning signal and keep it
    /// selected until the scene intent changes.
    func selectStyle(_ style: PhotoStyle) {
        guard style != selectedStyle else { return }
        selectedStyle = style
        isUserStyleSelection = true
        // Picking a style resets the look to that style's curated recipe, unless the
        // user picks a look again afterwards.
        isLookPinnedByUser = false
        applyDefaultLookForSelectedStyle()
        if let snapshot {
            refreshSceneIntelligence(for: snapshot, forcePoseSwitch: true)
            self.snapshot?.gaze = gazeInsight
        }
        autoTuner.reset()
        Haptics.selection()

        guard let snapshot else { return }
        repository.recordStylePick(
            scene: snapshot.intent,
            style: style,
            zoom: Double(hardware.zoom),
            exposureBias: Double(hardware.exposureBias)
        )
        refreshStyleSuggestions(for: snapshot.intent, allowAutoSelect: false)
        let now = CACurrentMediaTime()
        applyAutoTune(with: snapshot, now: now)
        evaluateCoach(for: snapshot, at: now)
    }

    // MARK: - Looks, poses & aesthetic context (Aesthetic Studio)

    private func applyDefaultLookForSelectedStyle() {
        guard !isLookPinnedByUser, let look = knowledge.lookForStyle(selectedStyle) else { return }
        if selectedLookID != look.id {
            selectedLookID = look.id
        }
    }

    /// Pins a look from Aesthetic Studio. The look stays active across scene changes
    /// until the user picks another style or another look.
    func selectLook(_ lookID: String) {
        guard let look = knowledge.look(id: lookID) else { return }
        selectedLookID = look.id
        isLookPinnedByUser = true
        Haptics.selection()
    }

    func setAutoGradeEnabled(_ enabled: Bool) {
        guard enabled != autoGradeEnabled else { return }
        autoGradeEnabled = enabled
        Haptics.selection()
    }

    /// Selects (or clears, when tapping the active one) a pose plan. Selecting a pose
    /// turns on the ghost overlay so the subject can match the shape.
    func selectPosePlan(_ poseID: String?) {
        if let poseID {
            guard knowledge.pose(id: poseID) != nil else { return }
            if selectedPosePlanID == poseID {
                selectedPosePlanID = nil
                isPosePinnedByUser = true
                Haptics.selection()
            } else {
                selectedPosePlanID = poseID
                isPosePinnedByUser = true
                overlayOptions.showPosePlanGuide = true
                Haptics.selection()
            }
        } else {
            selectedPosePlanID = nil
            isPosePinnedByUser = true
            Haptics.selection()
        }

        refreshGuidanceAfterPoseChange()
        if let snapshot {
            evaluateCoach(for: snapshot, at: CACurrentMediaTime())
        }
    }

    // MARK: - AI Auto-Tune

    func setAutoTuneEnabled(_ enabled: Bool) {
        guard enabled != autoTuneEnabled else { return }
        autoTuneEnabled = enabled
        autoTuner.reset()
        Haptics.selection()
        if enabled, let snapshot {
            applyAutoTune(with: snapshot, now: CACurrentMediaTime())
        }
    }

    func toggleLock(_ parameter: LockedParameter) {
        locks.toggle(parameter)
        autoTuner.reset()
        Haptics.selection()
        if let snapshot {
            applyAutoTune(with: snapshot, now: CACurrentMediaTime())
        }
    }

    private func applyAutoTune(with snapshot: SceneSnapshot, now: TimeInterval) {
        guard autoTuneEnabled else { return }

        let input = AutoTuneInput(
            snapshot: snapshot,
            style: selectedStyle,
            hardware: hardware,
            learned: repository.profile.preference(for: snapshot.intent),
            timestamp: now,
            stylePrior: knowledge.stylePrior(for: selectedStyle)
        )
        let output = autoTuner.evaluate(input)

        if !locks.zoom, let targetZoom = output.targetZoom, abs(targetZoom - hardware.zoom) >= 0.03 {
            manager.setDisplayZoom(targetZoom, rate: 2.2)
        }

        if !locks.exposure, !manualExposureEnabled,
           let targetEV = output.exposureBias, abs(targetEV - hardware.exposureBias) >= 0.05 {
            manager.setExposureBias(targetEV)
        }

        if !locks.focus, !manualFocusEnabled, now >= lastUserFocusAt + 3.0,
           let focusPoint = output.focusTargetPreviewNormalized {
            manager.focusAndMeter(atPreviewNormalizedImagePoint: focusPoint, imageSize: snapshot.imageSize)
        }

        // If the subject leaves, gently return metering to the center once in a while.
        if !snapshot.hasPeople, !locks.focus, !locks.exposure, !manualFocusEnabled, !manualExposureEnabled,
           now >= lastUserFocusAt + 3.0, now - lastCenterResetAt >= 4.0 {
            manager.resetFocusAndExposurePoint()
            lastCenterResetAt = now
        }
    }

    // MARK: - Coaching

    private func evaluateCoach(for snapshot: SceneSnapshot, at now: TimeInterval) {
        let input = CoachInput(
            snapshot: snapshot,
            motion: motion.snapshot,
            shutterDuration: hardware.shutterDuration,
            timestamp: now,
            posePlan: selectedPosePlan,
            gaze: gazeInsight,
            sun: sunInsight
        )
        let tip = coachEngine.evaluate(input)
        if tip != coachTip {
            coachTip = tip
        }
    }

    // MARK: - View-finder gestures

    func toggleGrid() {
        overlayOptions.showGrid.toggle()
        Haptics.selection()
    }

    func setOverlayOption(_ keyPath: WritableKeyPath<OverlayOptions, Bool>, to value: Bool) {
        guard overlayOptions[keyPath: keyPath] != value else { return }
        overlayOptions[keyPath: keyPath] = value
        Haptics.selection()
    }

    /// Tap-to-focus / tap-to-meter. `point` is in full-screen preview coordinates.
    func handleTapToFocus(at point: CGPoint) {
        guard cameraStatus == .running, !isCapturing else { return }
        manager.focusAndMeter(atViewPoint: point)
        lastUserFocusAt = CACurrentMediaTime()
        tapFocusPoint = point
        Haptics.selection()

        tapFocusClearTask?.cancel()
        tapFocusClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled else { return }
            self?.tapFocusPoint = nil
        }
    }

    /// Called once when a pinch begins. Pinching takes zoom away from AI Auto-Tune by
    /// locking the zoom parameter so the two never fight.
    func beginZoomGesture() {
        guard cameraStatus == .running else { return }
        if autoTuneEnabled && !locks.zoom {
            locks.zoom = true
            autoTuner.reset()
            showToast("Zoom locked — unlock it in Camera Controls.", style: .info)
        }
    }

    func handlePinch(magnification: CGFloat, baseZoom: CGFloat) {
        guard cameraStatus == .running else { return }
        let upper = min(hardware.maxZoom, maximumUserZoom)
        let target = min(max(baseZoom * magnification, hardware.minZoom), upper)
        manager.setDisplayZoom(target, rate: nil)
    }

    // MARK: - Manual overrides (Pro sheet)

    func setCaptureFormat(_ format: CaptureFormat) {
        guard format != .proRAW || hardware.supportsProRAW else { return }
        guard format != captureFormat else { return }
        captureFormat = format
        Haptics.selection()
    }

    func setExposureBias(_ value: Float) {
        guard !isAiControllingExposure, !manualExposureEnabled else { return }
        manager.setExposureBias(value)
    }

    func setManualZoom(_ zoom: CGFloat) {
        guard !isAiControllingZoom else { return }
        let upper = min(hardware.maxZoom, maximumUserZoom)
        manager.setDisplayZoom(min(max(zoom, hardware.minZoom), upper), rate: nil)
    }

    func setManualExposureEnabled(_ enabled: Bool) {
        manualExposureEnabled = enabled
        Haptics.selection()
        if enabled {
            let iso = min(max(hardware.iso, hardware.minISO), max(hardware.maxISO, hardware.minISO))
            let minShutter = max(hardware.minShutterDuration, 0.0001)
            let maxShutter = max(hardware.maxShutterDuration, minShutter)
            let duration = min(max(hardware.shutterDuration, minShutter), maxShutter)
            manualISO = iso
            manualShutterSeconds = duration
            autoTuner.reset()
            manager.setManualExposure(enabled: true, iso: iso, duration: duration)
        } else {
            manager.setManualExposure(enabled: false)
        }
    }

    func updateManualISO(_ value: Float) {
        let clamped = min(max(value, hardware.minISO), max(hardware.maxISO, hardware.minISO))
        manualISO = clamped
        guard manualExposureEnabled else { return }
        manager.setManualExposure(enabled: true, iso: clamped, duration: manualShutterSeconds)
    }

    func updateManualShutter(_ seconds: Double) {
        let minShutter = max(hardware.minShutterDuration, 0.0001)
        let maxShutter = max(hardware.maxShutterDuration, minShutter)
        let clamped = min(max(seconds, minShutter), maxShutter)
        manualShutterSeconds = clamped
        guard manualExposureEnabled else { return }
        manager.setManualExposure(enabled: true, iso: manualISO, duration: clamped)
    }

    func setManualFocusEnabled(_ enabled: Bool) {
        manualFocusEnabled = enabled
        Haptics.selection()
        if enabled {
            let position = min(max(hardware.lensPosition, 0), 1)
            manualFocusPosition = position
            manager.setManualFocus(enabled: true, lensPosition: position)
        } else {
            manager.setManualFocus(enabled: false)
        }
    }

    func updateManualFocus(_ position: Float) {
        let clamped = min(max(position, 0), 1)
        manualFocusPosition = clamped
        guard manualFocusEnabled else { return }
        manager.setManualFocus(enabled: true, lensPosition: clamped)
    }

    func setManualWhiteBalanceEnabled(_ enabled: Bool) {
        manualWhiteBalanceEnabled = enabled
        Haptics.selection()
        if enabled {
            let temperature = min(max(manualWBTemperature, 3200), 8000)
            manualWBTemperature = temperature
            manager.setManualWhiteBalance(enabled: true, temperature: temperature, tint: 0)
        } else {
            manager.setManualWhiteBalance(enabled: false)
        }
    }

    func updateManualWhiteBalance(_ temperature: Float) {
        let clamped = min(max(temperature, 3200), 8000)
        manualWBTemperature = clamped
        guard manualWhiteBalanceEnabled else { return }
        manager.setManualWhiteBalance(enabled: true, temperature: clamped, tint: 0)
    }

    func resetManualControls() {
        manualExposureEnabled = false
        manualFocusEnabled = false
        manualWhiteBalanceEnabled = false
        manager.resetManualControls()
        autoTuner.reset()
        Haptics.selection()
    }

    // MARK: - Camera switching

    func switchCamera() {
        guard cameraStatus == .running, !isSwitchingCamera, !isCapturing else { return }
        isSwitchingCamera = true
        Haptics.selection()

        Task { [weak self] in
            guard let self else { return }
            await self.manager.switchCamera()

            self.autoTuner.reset()
            self.coachEngine.reset()
            self.snapshot = nil
            self.coachTip = nil
            self.styleSuggestions = []
            self.lastStyleIntent = nil
            self.isUserStyleSelection = false
            self.isPosePinnedByUser = false
            self.selectedPosePlanID = nil
            self.poseRankings = []
            self.gazeInsight = nil
            self.sunInsight = nil
            self.cachedPoseModelScores = [:]
            self.lastPoseScoreSignature = ""
            self.tapFocusPoint = nil
            self.manualExposureEnabled = false
            self.manualFocusEnabled = false
            self.manualWhiteBalanceEnabled = false
            self.shutterRisk = false
            self.shutterWarning = nil
            self.isSwitchingCamera = false
        }
    }

    // MARK: - Capture & feedback loop

    func capturePhoto() {
        guard cameraStatus == .running, !isCapturing, !isSwitchingCamera else { return }
        isCapturing = true
        Haptics.shutter()

        let styleAtCapture = selectedStyle
        let formatAtCapture = captureFormat
        let snapshotAtCapture = snapshot
        let hardwareAtCapture = hardware
        let lookAtCapture: LookPreset? = (autoGradeEnabled && captureFormat != .proRAW) ? selectedLook : nil

        Task { [weak self] in
            guard let self else { return }
            do {
                let captured = try await self.manager.capturePhoto(format: formatAtCapture)
                self.triggerFlash()

                // Bake the active bundled look into HEIF/JPEG captures. ProRAW stays
                // untouched so the DNG remains a pure sensor negative.
                let savedData: Data
                let savedFormat: CaptureFormat
                let appliedLookName: String?
                if let lookAtCapture {
                    // Grading is full-resolution Core Image work; keep it off the main
                    // actor so the shutter/completion UI stays responsive.
                    let recipe = lookAtCapture.recipe
                    let sourceData = captured.data
                    let sourceFormat = captured.format
                    let graded = await Task.detached(priority: .userInitiated) {
                        PhotoGrader.apply(recipe: recipe, to: sourceData, format: sourceFormat)
                    }.value
                    if let graded {
                        savedData = graded
                        savedFormat = captured.format
                        appliedLookName = lookAtCapture.name
                    } else {
                        savedData = captured.data
                        savedFormat = captured.format
                        appliedLookName = nil
                    }
                } else {
                    savedData = captured.data
                    savedFormat = captured.format
                    appliedLookName = nil
                }

                try await PhotoLibrarySaver.save(data: savedData, format: savedFormat)

                if let thumbnail = Self.makeThumbnail(from: savedData) {
                    self.lastThumbnail = thumbnail
                }

                if let snapshotAtCapture {
                    let eventID = self.repository.recordCapture(
                        scene: snapshotAtCapture.intent,
                        style: styleAtCapture,
                        zoom: Double(hardwareAtCapture.zoom),
                        exposureBias: Double(hardwareAtCapture.exposureBias),
                        iso: Double(hardwareAtCapture.iso),
                        shutterSeconds: hardwareAtCapture.shutterDuration,
                        compositionScore: snapshotAtCapture.compositionScore,
                        lighting: snapshotAtCapture.lighting
                    )
                    self.showFeedback(for: eventID, style: styleAtCapture, lookName: appliedLookName)
                    self.refreshStyleSuggestions(for: snapshotAtCapture.intent, allowAutoSelect: false)
                    self.refreshGuidanceAfterPoseChange()
                } else {
                    self.showToast("Saved to the FrameMind album.", style: .success)
                }
                Haptics.success()
            } catch {
                self.showToast(Self.errorMessage(for: error), style: .error)
                Haptics.error()
            }
            self.isCapturing = false
        }
    }

    func respondToFeedback(liked: Bool) {
        guard let current = feedback else { return }
        feedbackDismissTask?.cancel()
        feedback = nil
        repository.setFeedback(for: current.id, liked: liked)
        if let intent = snapshot?.intent {
            refreshStyleSuggestions(for: intent, allowAutoSelect: false)
        }
        if liked {
            Haptics.success()
            showToast("Noted — I'll favor looks like this.", style: .success)
        } else {
            Haptics.selection()
            showToast("Got it — I'll ease off this style.", style: .info)
        }
    }

    func dismissFeedback() {
        feedbackDismissTask?.cancel()
        feedback = nil
    }

    /// Called when the Learned Style sheet clears local data.
    func learnedDataDidReset() {
        autoTuner.reset()
        if let intent = snapshot?.intent {
            refreshStyleSuggestions(for: intent, allowAutoSelect: false)
        }
    }

    private func showFeedback(for eventID: UUID, style: PhotoStyle, lookName: String?) {
        feedbackDismissTask?.cancel()
        feedback = PendingFeedback(eventID: eventID, style: style, lookName: lookName)
        feedbackDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_500_000_000)
            guard !Task.isCancelled else { return }
            if self?.feedback?.id == eventID {
                self?.feedback = nil
            }
        }
    }

    private func showToast(_ text: String, style: ToastStyle) {
        toastDismissTask?.cancel()
        let message = ToastMessage(text: text, style: style)
        toast = message
        toastDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            if self?.toast?.id == message.id {
                self?.toast = nil
            }
        }
    }

    private func triggerFlash() {
        flashOpacity = 0.82
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 45_000_000)
            guard let self else { return }
            withAnimation(.easeOut(duration: 0.32)) {
                self.flashOpacity = 0
            }
        }
    }

    // MARK: - Helpers

    private static func makeThumbnail(from data: Data, maxPixel: CGFloat = 180) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let scale = min(maxPixel / size.width, maxPixel / size.height, 1.0)
        let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    private static func errorMessage(for error: any Error) -> String {
        if let localized = error as? any LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
}
