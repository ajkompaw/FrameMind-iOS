import CoreGraphics
import Foundation

/// Turns scene, lighting and motion signals into at most one actionable coaching tip.
///
/// Anti-flicker rules:
/// - A tip must remain the top candidate for `firstTipStability` (new) or
///   `switchingStability` (replacement) before it is shown.
/// - A visible tip is held for at least `minimumDisplay` and the engine waits at
///   `cooldown` after any change.
/// - A short-lived spike in the analysis can never replace the current tip.
struct CoachEngine: Sendable {
    private var currentTip: CoachTip?
    private var currentSince: TimeInterval = 0
    private var lastChange: TimeInterval?
    private var pendingTip: CoachTip?
    private var pendingSince: TimeInterval?

    private let cooldown: TimeInterval = 1.6
    private let minimumDisplay: TimeInterval = 1.8
    private let switchingStability: TimeInterval = 1.0
    private let firstTipStability: TimeInterval = 0.45
    private let clearingStability: TimeInterval = 1.3

    init() {}

    mutating func reset() {
        currentTip = nil
        currentSince = 0
        lastChange = nil
        pendingTip = nil
        pendingSince = nil
    }

    mutating func evaluate(_ input: CoachInput) -> CoachTip? {
        let now = input.timestamp
        let candidate = Self.candidateTip(for: input)

        if let current = currentTip, candidate?.id == current.id {
            pendingTip = nil
            pendingSince = nil
            return current
        }
        if currentTip == nil && candidate == nil {
            pendingTip = nil
            pendingSince = nil
            return nil
        }

        if pendingSince == nil || pendingTip?.id != candidate?.id {
            pendingTip = candidate
            pendingSince = now
        }

        guard let pendingStart = pendingSince else { return currentTip }

        let stabilityNeeded: TimeInterval
        if candidate == nil {
            stabilityNeeded = clearingStability
        } else if currentTip == nil {
            stabilityNeeded = firstTipStability
        } else {
            stabilityNeeded = switchingStability
        }

        let cooledDown = lastChange.map { now - $0 >= cooldown } ?? true
        let displayedLongEnough = currentTip == nil || now - currentSince >= minimumDisplay

        if cooledDown, displayedLongEnough, now - pendingStart >= stabilityNeeded {
            currentTip = candidate
            currentSince = now
            lastChange = now
            pendingTip = nil
            pendingSince = nil
        }

        return currentTip
    }

    // MARK: - Candidate selection

    /// Priority order: lighting/safety → sun/shade placement → phone angle → framing
    /// → eyes/gaze → pose (active plan or tracked landmarks).
    static func candidateTip(for input: CoachInput) -> CoachTip? {
        let snapshot = input.snapshot
        let hasPeople = snapshot.hasPeople

        // 1. Lighting & shutter safety
        if snapshot.lighting.isBacklit && hasPeople {
            return CoachTip(
                id: "light.backlit",
                category: .lighting,
                text: "Subject is backlit — turn them 45° toward the light or tap +EV.",
                symbol: "sun.max.fill"
            )
        }

        let shutterMatters = hasPeople || snapshot.lighting.isLowLight || snapshot.intent == .lowLight
        if input.shutterRisk && shutterMatters {
            return CoachTip(
                id: "light.shutter",
                category: .lighting,
                text: "Slow shutter \(ShutterSafety.formatted(input.shutterDuration)) — brace your phone or add light.",
                symbol: "exclamationmark.triangle.fill"
            )
        }

        // 1b. Sun / shade placement: more specific than generic low-light/harsh tips.
        if hasPeople, let sun = input.sun, let sunTip = sunPlacementTip(sun, snapshot: snapshot) {
            return sunTip
        }

        if snapshot.lighting.isLowLight {
            return CoachTip(
                id: "light.low",
                category: .lighting,
                text: "Low light — move your subject toward a window or lamp.",
                symbol: "moon.stars.fill"
            )
        }

        if snapshot.lighting.condition == .harsh || snapshot.lighting.shadowCrush > 0.20 {
            return CoachTip(
                id: "light.harsh",
                category: .lighting,
                text: "Step into open shade to soften harsh shadows.",
                symbol: "cloud.sun.fill"
            )
        }

        if snapshot.lighting.condition == .overexposed {
            return CoachTip(
                id: "light.over",
                category: .lighting,
                text: "Highlights are clipping — angle away from the light or lower EV.",
                symbol: "sun.max.fill"
            )
        }

        if snapshot.lighting.condition == .underexposed {
            return CoachTip(
                id: "light.under",
                category: .lighting,
                text: "A little dark — move toward a window or brighter light.",
                symbol: "lightbulb.fill"
            )
        }

        // 2. Phone angle & horizon
        if input.motion.isAvailable {
            let roll = input.motion.rollDegrees
            if abs(roll) >= 3.2 {
                let direction = roll > 0 ? "left" : "right"
                return CoachTip(
                    id: "angle.horizon.\(direction)",
                    category: .angle,
                    text: "Level the horizon — tilt your phone slightly \(direction).",
                    symbol: "gyroscope"
                )
            }

            if hasPeople {
                let tilt = input.motion.cameraTiltDegrees
                if tilt > 22 {
                    return CoachTip(
                        id: "angle.lower",
                        category: .angle,
                        text: "Lower the phone slightly for a more flattering angle.",
                        symbol: "gyroscope"
                    )
                }
                if tilt < -20 {
                    return CoachTip(
                        id: "angle.raise",
                        category: .angle,
                        text: "Raise the phone to eye level for a more flattering angle.",
                        symbol: "gyroscope"
                    )
                }
            }
        }

        // 3. Framing
        if let framing = framingTip(for: snapshot) {
            return framing
        }

        // 3b. Eyes: blinking or looking away from the best target.
        if let gaze = input.gaze {
            if gaze.isBlinking {
                return CoachTip(
                    id: "gaze.blink",
                    category: .gaze,
                    text: "Eyes closed — open and hold your look on \(gaze.target.title.lowercased()).",
                    symbol: "eye.fill"
                )
            }
            if gaze.eyes != nil, !gaze.isOnTarget {
                return CoachTip(
                    id: "gaze.\(gaze.target.kind.rawValue)",
                    category: .gaze,
                    text: gaze.target.instruction,
                    symbol: gaze.target.kind.symbol
                )
            }
        }

        // 4. Pose: a selected pose plan supplies the cue; otherwise use tracked landmarks.
        if let pose = poseTip(for: snapshot, posePlan: input.posePlan) {
            return pose
        }

        return nil
    }

    // MARK: - Sun / shade placement rules

    private static func sunPlacementTip(_ sun: SunInsight, snapshot: SceneSnapshot) -> CoachTip? {
        guard !snapshot.lighting.isBacklit else { return nil }
        switch sun.placement {
        case .overhead:
            return CoachTip(
                id: "sun.overhead",
                category: .lighting,
                text: "High sun — move into open shade or under an arch, then lift the face to the sky.",
                symbol: "sun.max.fill"
            )
        case .sideLeft:
            return CoachTip(
                id: "sun.side.left",
                category: .lighting,
                text: "Side sun on camera left — turn the subject 45° into it for a sculpted key and catchlight.",
                symbol: "sun.max.fill"
            )
        case .sideRight:
            return CoachTip(
                id: "sun.side.right",
                category: .lighting,
                text: "Side sun on camera right — turn the subject 45° into it for a sculpted key and catchlight.",
                symbol: "sun.max.fill"
            )
        case .belowHorizon:
            return CoachTip(
                id: "sun.below",
                category: .lighting,
                text: "Sun is down — place the subject 1–2 steps from the brightest window or lamp.",
                symbol: "lightbulb.fill"
            )
        case .indoor:
            let side = snapshot.composition.brightestSide
            if side != .center {
                return CoachTip(
                    id: "sun.indoor.\(side.rawValue)",
                    category: .lighting,
                    text: "Indoors — turn the subject 45° toward the bright \(side.displayName) window or lamp.",
                    symbol: "lightbulb.fill"
                )
            }
            return nil
        case .front, .back, .unknown:
            return nil
        }
    }

    // MARK: - Framing rules

    private static func framingTip(for snapshot: SceneSnapshot) -> CoachTip? {
        guard snapshot.hasPeople else { return nil }

        let primaryBox = snapshot.primaryBox

        // Full-body intent but the feet are out of frame.
        if snapshot.subjectCount == 1, snapshot.intent == .portraitFull,
           let pose = snapshot.primaryPose, !pose.hasVisibleAnkles {
            return CoachTip(
                id: "framing.fullbody.stepback",
                category: .framing,
                text: "Step back slightly for a full-body shot.",
                symbol: "figure.stand"
            )
        }

        // Group edge clipping.
        if snapshot.subjectCount > 1 {
            let boxes = snapshot.poses.map(\.boundingBox) + snapshot.faces.map(\.boundingBox)
            let isTouchingEdge = boxes.contains { $0.minX < 0.012 || $0.maxX > 0.988 }
            if isTouchingEdge {
                return CoachTip(
                    id: "framing.group.room",
                    category: .framing,
                    text: "Give a little more room at the edge of the frame.",
                    symbol: "person.3.fill"
                )
            }
        }

        if let box = primaryBox {
            let headroom = 1 - box.maxY
            let tightThreshold: CGFloat = snapshot.intent == .portraitCloseup ? 0.012 : 0.035
            if headroom < tightThreshold {
                return CoachTip(
                    id: "framing.headroom.tight",
                    category: .framing,
                    text: "Give a bit more headroom so the frame can breathe.",
                    symbol: "viewfinder"
                )
            }
            if headroom > 0.36, box.height < 0.58, snapshot.intent != .portraitFull {
                return CoachTip(
                    id: "framing.headroom.loose",
                    category: .framing,
                    text: "Tilt down slightly — there's a lot of empty space above.",
                    symbol: "viewfinder"
                )
            }
        }

        if snapshot.intent == .portraitFull, let pose = snapshot.primaryPose,
           pose.hasVisibleAnkles, pose.boundingBox.height < 0.52 {
            return CoachTip(
                id: "framing.fullbody.toosmall",
                category: .framing,
                text: "Move a little closer or zoom in slightly to fill the frame.",
                symbol: "viewfinder"
            )
        }

        if snapshot.intent == .portraitHalf, let pose = snapshot.primaryPose,
           pose.boundingBox.height < 0.30 {
            return CoachTip(
                id: "framing.half.toosmall",
                category: .framing,
                text: "Step closer or try a 2× framing for a tighter portrait.",
                symbol: "viewfinder"
            )
        }

        if snapshot.intent == .portraitCloseup, let face = snapshot.primaryFace,
           face.boundingBox.height < 0.14 {
            return CoachTip(
                id: "framing.closeup.toosmall",
                category: .framing,
                text: "Step closer for a tighter, more intimate portrait.",
                symbol: "viewfinder"
            )
        }

        // Rule-of-thirds nudge for a single, dead-center subject.
        if snapshot.subjectCount == 1, let box = primaryBox {
            let allowsThirds: Bool
            switch snapshot.intent {
            case .portraitHalf, .backlit:
                allowsThirds = true
            case .portraitFull:
                allowsThirds = box.height < 0.82
            case .portraitCloseup, .groupShot, .lowLight, .general:
                allowsThirds = false
            }
            if allowsThirds, abs(box.midX - 0.5) < 0.055 {
                let side = thirdsSide(for: snapshot)
                return CoachTip(
                    id: "framing.thirds.\(side)",
                    category: .framing,
                    text: "Move subject to the \(side) grid line for better balance.",
                    symbol: "grid"
                )
            }
        }

        return nil
    }

    private static func thirdsSide(for snapshot: SceneSnapshot) -> String {
        if let face = snapshot.primaryFace, abs(face.yawDegrees) > 6 {
            // Leave looking room: a face turned toward frame-right sits on the left third.
            return face.yawDegrees > 0 ? "left" : "right"
        }
        return "right"
    }

    // MARK: - Pose rules

    private static func poseTip(for snapshot: SceneSnapshot, posePlan: PosePreset?) -> CoachTip? {
        guard snapshot.subjectCount == 1, let pose = snapshot.primaryPose else { return nil }

        // A pose plan chosen/suggested from the bundled photographer pose library
        // carries a concise, human-written cue (triangle, over-the-shoulder, etc.).
        if let posePlan {
            return CoachTip(
                id: "pose.plan.\(posePlan.id)",
                category: .pose,
                text: posePlan.coachingCue,
                symbol: posePlan.symbol
            )
        }

        let aspect = Double(snapshot.imageSize.width / max(snapshot.imageSize.height, 1))

        if let leftShoulder = pose.joint(.leftShoulder), let rightShoulder = pose.joint(.rightShoulder) {
            let dx = Double(rightShoulder.location.x - leftShoulder.location.x) * aspect
            let dy = Double(rightShoulder.location.y - leftShoulder.location.y)
            let shoulderTilt = tiltFromHorizontal(dx: dx, dy: dy)

            let faceIsFrontal: Bool
            if let face = snapshot.primaryFace {
                faceIsFrontal = abs(face.yawDegrees) < 8 && abs(face.rollDegrees) < 5
            } else {
                faceIsFrontal = true
            }

            if shoulderTilt < 4.0 && faceIsFrontal {
                return CoachTip(
                    id: "pose.shoulders",
                    category: .pose,
                    text: "Have them angle shoulders slightly away and chin gently down.",
                    symbol: "figure.arms.open"
                )
            }
        }

        if pose.hasVisibleHips, let leftHip = pose.joint(.leftHip), let rightHip = pose.joint(.rightHip) {
            let dx = Double(rightHip.location.x - leftHip.location.x) * aspect
            let dy = Double(rightHip.location.y - leftHip.location.y)
            let hipTilt = tiltFromHorizontal(dx: dx, dy: dy)
            if hipTilt < 2.2 {
                return CoachTip(
                    id: "pose.weight",
                    category: .pose,
                    text: "Shift their weight onto one leg for a more relaxed silhouette.",
                    symbol: "figure.arms.open"
                )
            }
        }

        return nil
    }

    /// Absolute angle in degrees away from a horizontal line, folded into 0...90.
    private static func tiltFromHorizontal(dx: Double, dy: Double) -> Double {
        guard abs(dx) > 0.0001 || abs(dy) > 0.0001 else { return 0 }
        var angle = abs(atan2(dy, dx) * 180.0 / .pi)
        if angle > 90 { angle = 180 - angle }
        return angle
    }
}
