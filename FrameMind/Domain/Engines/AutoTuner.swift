import CoreGraphics
import Foundation

struct AutoTuneInput: Sendable, Equatable {
    let snapshot: SceneSnapshot
    let style: PhotoStyle
    let hardware: CameraHardwareState
    let learned: ScenePreference?
    let timestamp: TimeInterval
    /// Bundled photographer prior for the selected style (EV table, zoom range).
    /// When `nil`, AutoTuner falls back to its generic rules.
    let stylePrior: StylePrior?

    init(
        snapshot: SceneSnapshot,
        style: PhotoStyle,
        hardware: CameraHardwareState,
        learned: ScenePreference?,
        timestamp: TimeInterval,
        stylePrior: StylePrior? = nil
    ) {
        self.snapshot = snapshot
        self.style = style
        self.hardware = hardware
        self.learned = learned
        self.timestamp = timestamp
        self.stylePrior = stylePrior
    }
}

struct AutoTuneOutput: Sendable, Equatable {
    /// Display zoom (1.0 = wide lens), quantized to 0.05×.
    let targetZoom: CGFloat?
    /// Exposure bias in EV, quantized to 0.1 EV.
    let exposureBias: Float?
    /// Only populated when the focus point moved enough to warrant a new metering lock.
    /// The point is in preview image space: top-left normalized and mirrored for the front camera.
    let focusTargetPreviewNormalized: CGPoint?
    let focusImageSize: CGSize?
    let shutterRisk: Bool
    let shutterWarning: String?
    let contextKey: String
}

/// Computes smooth, sticky camera targets from the scene snapshot, the chosen style,
/// the current hardware state and the learned scene preference.
///
/// Hysteresis model:
/// - A new context (style, intent or camera) commits immediately.
/// - Zoom/EV changes must differ by a meaningful dead-band AND stay stable for a while.
/// - Focus follows the primary face only after it has moved a noticeable distance, and
///   at most once per stability window.
struct AutoTuner: Sendable {
    private var contextKey = ""
    private var committedZoom: CGFloat?
    private var pendingZoom: CGFloat?
    private var pendingZoomSince: TimeInterval = 0
    private var committedEV: Float?
    private var pendingEV: Float?
    private var pendingEVSince: TimeInterval = 0
    private var committedFocus: CGPoint?
    private var lastFocusChange: TimeInterval?

    // MARK: Tuning constants
    private let zoomHysteresis: CGFloat = 0.08
    private let zoomStability: TimeInterval = 1.2
    private let zoomStep: CGFloat = 0.05
    private let evHysteresis: Float = 0.2
    private let evStability: TimeInterval = 0.8
    private let focusMovementThreshold: CGFloat = 0.07
    private let focusStability: TimeInterval = 0.9
    private static let frontCameraZoomCap: CGFloat = 1.55

    init() {}

    mutating func reset() {
        contextKey = ""
        committedZoom = nil
        pendingZoom = nil
        pendingZoomSince = 0
        committedEV = nil
        pendingEV = nil
        pendingEVSince = 0
        committedFocus = nil
        lastFocusChange = nil
    }

    mutating func evaluate(_ input: AutoTuneInput) -> AutoTuneOutput {
        let now = input.timestamp
        let key = "\(input.style.rawValue)|\(input.snapshot.intent.rawValue)|\(input.hardware.position.rawValue)"
        if key != contextKey {
            contextKey = key
            committedZoom = nil
            pendingZoom = nil
            committedEV = nil
            pendingEV = nil
            committedFocus = nil
            lastFocusChange = nil
        }

        let zoomCandidate = quantizeZoom(Self.desiredZoom(input))
        let zoomTarget = commitZoom(zoomCandidate, now: now)

        let evCandidate = quantizeEV(Self.desiredExposureBias(input))
        let evTarget = commitEV(evCandidate, now: now)

        let focusCandidate = Self.focusTarget(input)
        let focusTarget = commitFocus(focusCandidate, now: now)

        let risk = ShutterSafety.isAtRisk(input.hardware.shutterDuration)
        return AutoTuneOutput(
            targetZoom: zoomTarget,
            exposureBias: evTarget,
            focusTargetPreviewNormalized: focusTarget,
            focusImageSize: focusTarget == nil ? nil : input.snapshot.imageSize,
            shutterRisk: risk,
            shutterWarning: risk ? ShutterSafety.warning(for: input.hardware.shutterDuration) : nil,
            contextKey: key
        )
    }

    // MARK: - Desired values

    static func desiredZoom(_ input: AutoTuneInput) -> CGFloat {
        let style = input.style
        let range = input.stylePrior?.zoomRangeValue ?? style.zoomRange
        let snapshot = input.snapshot
        var base = (range.lowerBound + range.upperBound) / 2

        switch snapshot.intent {
        case .portraitCloseup:
            if let faceHeight = snapshot.primaryFace?.boundingBox.height {
                let correction = Self.clamp((0.24 - Double(faceHeight)) / 0.24, -1, 1)
                base += CGFloat(correction) * 0.35
            }
        case .portraitHalf:
            if let poseHeight = snapshot.primaryPose?.boundingBox.height {
                let correction = Self.clamp((0.60 - Double(poseHeight)) / 0.60, -1, 1)
                base += CGFloat(correction) * 0.25
            } else if let faceHeight = snapshot.primaryFace?.boundingBox.height {
                let correction = Self.clamp((0.16 - Double(faceHeight)) / 0.16, -1, 1)
                base += CGFloat(correction) * 0.20
            }
        case .portraitFull:
            base = range.lowerBound + (range.upperBound - range.lowerBound) * 0.25
            if let pose = snapshot.primaryPose, pose.hasVisibleAnkles, pose.boundingBox.height > 0.90 {
                base = range.lowerBound
            }
        case .groupShot:
            base = range.lowerBound
        case .lowLight:
            base = range.lowerBound + (range.upperBound - range.lowerBound) * 0.1
        case .backlit, .general:
            break
        }

        if let learnedZoom = input.learned?.preferredZoom {
            base = base * 0.78 + CGFloat(learnedZoom) * 0.22
        }

        base = min(max(base, range.lowerBound), range.upperBound)

        if input.hardware.position == .front {
            base = min(base, min(Self.frontCameraZoomCap, input.hardware.maxZoom))
        }

        return min(max(base, input.hardware.minZoom), input.hardware.maxZoom)
    }

    static func desiredExposureBias(_ input: AutoTuneInput) -> Float {
        let lighting = input.snapshot.lighting
        let snapshot = input.snapshot
        let hardware = input.hardware
        var base: Float

        // Photographer knowledge base first: a per-style EV table keyed by the
        // detected lighting condition (compiled from guides, trend reports and
        // Unsplash/FiveK tone evidence). Fall back to generic lighting rules when
        // no prior is supplied (for example in isolated unit tests).
        if let priorEV = input.stylePrior?.lightingEV[Self.lightingKey(for: snapshot)] {
            base = Float(priorEV)
        } else if lighting.condition == .overexposed {
            base = -0.4
        } else if lighting.isBacklit {
            let subject = Float(lighting.subjectLuma ?? lighting.meanLuma)
            base = subject < 0.32 ? 0.8 : 0.55
        } else if lighting.isLowLight || snapshot.intent == .lowLight {
            base = lighting.meanLuma < 0.14 ? 0.9 : 0.55
        } else if lighting.condition == .underexposed {
            base = 0.4
        } else if lighting.condition == .harsh {
            base = 0.15
        } else {
            base = input.style.defaultExposureBias
        }

        if let learnedEV = input.learned?.preferredExposureBias {
            base = base * 0.72 + Float(learnedEV) * 0.28
        }

        let lower = max(hardware.minExposureBias, -1.5)
        let upper = min(hardware.maxExposureBias, 1.5)
        if lower > upper { return min(max(base, hardware.minExposureBias), hardware.maxExposureBias) }
        return min(max(base, lower), upper)
    }

    /// Maps a snapshot onto the knowledge base's `lightingEV` keys.
    static func lightingKey(for snapshot: SceneSnapshot) -> String {
        let lighting = snapshot.lighting
        if lighting.condition == .overexposed { return LightingCondition.overexposed.rawValue }
        if lighting.isBacklit { return LightingCondition.backlit.rawValue }
        if lighting.isLowLight || snapshot.intent == .lowLight { return LightingCondition.lowLight.rawValue }
        if lighting.condition == .harsh { return LightingCondition.harsh.rawValue }
        if lighting.condition == .underexposed { return LightingCondition.underexposed.rawValue }
        return LightingCondition.balanced.rawValue
    }

    static func focusTarget(_ input: AutoTuneInput) -> CGPoint? {
        let snapshot = input.snapshot
        guard snapshot.hasPeople else { return nil }

        let visionPoint: CGPoint
        if let face = snapshot.primaryFace {
            visionPoint = CGPoint(x: face.boundingBox.midX, y: face.boundingBox.midY)
        } else if let pose = snapshot.primaryPose {
            let box = pose.boundingBox
            // Upper part of the body box: face / upper chest.
            visionPoint = CGPoint(x: box.midX, y: box.maxY - box.height * 0.15)
        } else {
            return nil
        }
        return CoordinateMapper.previewNormalizedPoint(fromVisionPoint: visionPoint, mirrored: snapshot.isMirrored)
    }

    // MARK: - Hysteresis state machines

    private mutating func commitZoom(_ candidate: CGFloat, now: TimeInterval) -> CGFloat? {
        if let committed = committedZoom, abs(candidate - committed) < zoomHysteresis - 0.0001 {
            pendingZoom = nil
            return committed
        }
        if let pending = pendingZoom {
            if abs(candidate - pending) > 0.001 {
                pendingZoom = candidate
                pendingZoomSince = now
            }
        } else {
            pendingZoom = candidate
            pendingZoomSince = now
        }
        if committedZoom == nil {
            committedZoom = candidate
            pendingZoom = nil
            return committedZoom
        }
        if let pending = pendingZoom,
           now - pendingZoomSince >= zoomStability,
           abs(pending - (committedZoom ?? 0)) >= zoomHysteresis - 0.0001 {
            committedZoom = pending
            pendingZoom = nil
        }
        return committedZoom
    }

    private mutating func commitEV(_ candidate: Float, now: TimeInterval) -> Float? {
        if let committed = committedEV, abs(candidate - committed) < evHysteresis - 0.0001 {
            pendingEV = nil
            return committed
        }
        if let pending = pendingEV {
            if abs(candidate - pending) > 0.001 {
                pendingEV = candidate
                pendingEVSince = now
            }
        } else {
            pendingEV = candidate
            pendingEVSince = now
        }
        if committedEV == nil {
            committedEV = candidate
            pendingEV = nil
            return committedEV
        }
        if let pending = pendingEV,
           now - pendingEVSince >= evStability,
           abs(pending - (committedEV ?? 0)) >= evHysteresis - 0.0001 {
            committedEV = pending
            pendingEV = nil
        }
        return committedEV
    }

    private mutating func commitFocus(_ candidate: CGPoint?, now: TimeInterval) -> CGPoint? {
        guard let candidate else { return nil }

        if let committed = committedFocus {
            let dx = candidate.x - committed.x
            let dy = candidate.y - committed.y
            let delta = (dx * dx + dy * dy).squareRoot()
            guard delta >= focusMovementThreshold else { return nil }
            if let last = lastFocusChange, now - last < focusStability {
                return nil
            }
        }

        committedFocus = candidate
        lastFocusChange = now
        return candidate
    }

    // MARK: - Quantization

    private func quantizeZoom(_ value: CGFloat) -> CGFloat {
        (value / zoomStep).rounded() * zoomStep
    }

    private func quantizeEV(_ value: Float) -> Float {
        (value * 10).rounded() / 10
    }

    private static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        min(max(value, lower), upper)
    }
}
