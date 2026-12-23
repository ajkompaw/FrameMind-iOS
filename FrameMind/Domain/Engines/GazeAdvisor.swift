import CoreGraphics
import Foundation

/// Chooses the best look target for the subject from the composition, the sun/shade
/// read, the environment and the active pose, then checks the detected eyes to say
/// whether the look is already on target or where to move it.
enum GazeAdvisor {
    static func insight(
        snapshot: SceneSnapshot,
        sun: SunInsight? = nil,
        posePlan: PosePreset? = nil
    ) -> GazeInsight? {
        guard snapshot.hasPeople else { return nil }

        let eyes = resolvedEyes(for: snapshot)
        let eyeCount = eyeCount(for: snapshot, fallback: eyes)
        let target = chooseTarget(snapshot: snapshot, sun: sun, posePlan: posePlan)

        let isBlinking = eyes?.isClosed ?? false
        let onTarget = isOnTarget(eyes: eyes, target: target, isBlinking: isBlinking)

        let cue: String
        if eyes == nil {
            cue = "Eyes not detected yet — bring the face into frame and aim toward \(target.title.lowercased())."
        } else if isBlinking {
            cue = "Eyes closed — open and hold your look toward \(target.title.lowercased())."
        } else if onTarget {
            cue = "Eyes locked on \(target.title.lowercased()) — hold it."
        } else {
            cue = target.instruction
        }

        return GazeInsight(
            target: target,
            eyes: eyes,
            eyeCount: eyeCount,
            isBlinking: isBlinking,
            isOnTarget: onTarget,
            cue: cue
        )
    }

    // MARK: - Eye resolution

    static func resolvedEyes(for snapshot: SceneSnapshot) -> FaceEyes? {
        if let eyes = snapshot.eyes { return eyes }
        // Fall back to body-pose eye joints when the face landmark pass misses.
        guard let pose = snapshot.primaryPose,
              let left = pose.joint(.leftEye, minimumConfidence: 0.2),
              let right = pose.joint(.rightEye, minimumConfidence: 0.2) else { return nil }
        return FaceEyes(
            leftCenter: left.location,
            rightCenter: right.location,
            leftPupil: nil,
            rightPupil: nil,
            openness: 0.7,
            gazeX: 0,
            gazeY: 0,
            isClosed: false
        )
    }

    static func eyeCount(for snapshot: SceneSnapshot, fallback: FaceEyes?) -> Int {
        if fallback != nil { return 2 }
        let poseEyes = [BodyJoint.leftEye, .rightEye].filter { snapshot.primaryPose?.joint($0, minimumConfidence: 0.2) != nil }.count
        return poseEyes
    }

    // MARK: - Target selection

    static func chooseTarget(
        snapshot: SceneSnapshot,
        sun: SunInsight?,
        posePlan: PosePreset?
    ) -> GazeTarget {
        let intent = snapshot.intent
        let family = posePlan?.poseFamily
        let motion = posePlan?.motion
        let composition = snapshot.composition

        // 1. Close-up or group: the lens is the strongest connection.
        if intent == .portraitCloseup || snapshot.subjectCount >= 3 {
            let sunNote: String
            if let sun, sun.placement == .sideLeft || sun.placement == .sideRight {
                sunNote = " Keep the side sun on the eye facing the light so you catch a highlight."
            } else {
                sunNote = ""
            }
            return GazeTarget(
                kind: .lens,
                point: CGPoint(x: 0.5, y: 0.56),
                title: "The lens",
                instruction: "Look straight into the lens, soften the eyes and tilt the chin down a touch.\(sunNote)",
                reason: intent == .portraitCloseup
                    ? "Close-up portraits read best with direct eye contact; the eyes are the subject."
                    : "With three or more people, a shared look into the lens keeps the group connected.",
                confidence: 0.92
            )
        }

        // 2. Leading lines: look along them when the pose can flow with the geometry.
        if let vanishing = composition.vanishingPoint,
           composition.hasLeadingLines,
           intent == .portraitFull || intent == .portraitHalf || intent == .general,
           family != .mirror,
           family != .closeup,
           motion != "spin" {
            let horizontal = vanishing.x < 0.38 ? "left" : (vanishing.x > 0.62 ? "right" : "down the path")
            let lineWord = composition.leadingLines.count == 1 ? "line" : "lines"
            return GazeTarget(
                kind: .leadingLine,
                point: clampPoint(vanishing),
                title: "Vanishing point \(horizontal)",
                instruction: "Keep your eyes on the \(horizontal) vanishing point and let your body follow the \(lineWord) — don't turn your head away from it.",
                reason: "\(composition.leadingLines.count) leading \(lineWord) converge there; looking along them pulls the viewer through the frame and makes the pose feel directed.",
                confidence: 0.86
            )
        }

        // 3. Dynamic / cosplay poses look along their action line.
        if let posePlan, posePlan.isDynamic, let actionTarget = actionTarget(for: posePlan) {
            return GazeTarget(
                kind: .action,
                point: actionTarget.point,
                title: actionTarget.title,
                instruction: "Look past your leading hand toward \(actionTarget.title.lowercased()) and commit — let the eyes lead the motion.",
                reason: "“\(posePlan.name)” is a dynamic \(posePlan.poseFamily.displayName.lowercased()) pose; looking along the extended line finishes the gesture instead of breaking it.",
                confidence: 0.8
            )
        }

        // 4. Sun / shade: chase the key light for catchlights and shape.
        if let sun {
            switch sun.placement {
            case .sideLeft, .sideRight:
                let side = sun.placement == .sideLeft ? "left" : "right"
                return GazeTarget(
                    kind: .light,
                    point: clampPoint(sun.overlayPoint),
                    title: "The sun on your \(side)",
                    instruction: "Turn only your eyes toward the light on your \(side) and keep your chin level — let the sun catch one eye.",
                    reason: "\(sun.title) gives sculpted side light; looking toward it adds a catchlight while the far cheek falls into soft shadow.",
                    confidence: 0.88
                )
            case .overhead:
                return GazeTarget(
                    kind: .upward,
                    point: CGPoint(x: 0.5, y: 0.88),
                    title: "Open sky above",
                    instruction: "Find open shade, then lift your eyes slightly above the lens toward the open sky — not straight up — and relax your jaw.",
                    reason: "High sun is harsh unless the face is in open shade; a slight upward look fills the eye sockets with soft sky light.",
                    confidence: 0.78
                )
            case .back:
                let sidePoint = CGPoint(
                    x: sun.overlayPoint.x < 0.45 ? 0.30 : (sun.overlayPoint.x > 0.55 ? 0.70 : 0.5),
                    y: clamp(sun.overlayPoint.y * 0.75 + 0.14, 0.55, 0.82)
                )
                return GazeTarget(
                    kind: .light,
                    point: sidePoint,
                    title: "The rim light",
                    instruction: "Turn your face 30–45° toward the rim light and look just past the lens — keep your chin slightly down so the edge glows.",
                    reason: "The sun is behind you; looking slightly toward it rims the cheek and hair while keeping one eye readable for the lens.",
                    confidence: 0.82
                )
            case .belowHorizon, .indoor:
                if composition.brightestSide != .center {
                    return GazeTarget(
                        kind: .light,
                        point: clampPoint(snapshot.composition.brightestPoint),
                        title: "The bright \(composition.brightestSide.displayName) side",
                        instruction: "Turn your eyes toward the bright \(composition.brightestSide.displayName) side and let your face follow halfway — keep your shoulders where they are.",
                        reason: sun.placement == .indoor
                            ? "Indoors the brightest window or lamp is the key light; looking toward it gives a natural catchlight."
                            : "With the sun down, the brightest practical light is the key; turning toward it shapes the face.",
                        confidence: 0.8
                    )
                }
            default:
                break
            }
        }

        // 5. Mirror selfies look into the reflected lens/phone.
        if family == .mirror {
            return GazeTarget(
                kind: .mirror,
                point: CGPoint(x: 0.5, y: 0.58),
                title: "The reflected lens",
                instruction: "Look at the camera lens in the mirror (or just above the phone) and tilt the phone slightly toward your face.",
                reason: "A mirror selfie feels intentional when the eyes land on the reflected lens instead of staring at the screen.",
                confidence: 0.82
            )
        }

        // 6. Open-space / looking room for static portraits.
        let openSide = composition.openSide
        if openSide != .center, family != .wideAngle {
            let x: Double = openSide == .left ? 0.20 : 0.80
            let side = openSide.displayName
            return GazeTarget(
                kind: .openSpace,
                point: CGPoint(x: x, y: 0.58),
                title: "Open space on the \(side)",
                instruction: "Turn only your eyes into the open space on the \(side) and keep your chin level — let the head follow a little.",
                reason: "You're placed off-center with open space on the \(side); looking into it gives the portrait looking room and balances the frame.",
                confidence: 0.76
            )
        }

        // 7. Default: lens connection.
        return GazeTarget(
            kind: .lens,
            point: CGPoint(x: 0.5, y: 0.56),
            title: "The lens",
            instruction: "Find the lens with your eyes and soften the gaze — a slight squint, not a stare.",
            reason: "No single leading line or side light dominates the frame, so direct eye contact gives the cleanest emotional connection.",
            confidence: 0.74
        )
    }

    private struct ActionGoal {
        let point: CGPoint
        let title: String
    }

    /// Picks a look direction from the pose's most extended wrist (or upward motion).
    private static func actionTarget(for pose: PosePreset) -> ActionGoal? {
        switch pose.motion ?? "" {
        case "jump", "cast":
            return ActionGoal(point: CGPoint(x: 0.5, y: 0.88), title: "Up and out")
        case "hairFlip", "sweep", "spin":
            return ActionGoal(point: CGPoint(x: 0.76, y: 0.68), title: "Across the frame")
        case "run", "land":
            return ActionGoal(point: CGPoint(x: 0.82, y: 0.56), title: "Ahead of you")
        case "dance":
            return ActionGoal(point: CGPoint(x: 0.26, y: 0.68), title: "Toward the raised hand")
        default:
            break
        }
        let poseKeypoints: [String: PosePoint] = pose.keyframes?.first ?? pose.keypoints
        let wrists = ["leftWrist", "rightWrist"].compactMap { poseKeypoints[$0] }
        guard let lead = wrists.min(by: { $0.y < $1.y }) else { return nil }
        let point = CGPoint(
            x: min(max(lead.x, 0.12), 0.88),
            y: min(max(1.0 - lead.y, 0.15), 0.9)
        )
        return ActionGoal(point: point, title: "Your leading hand")
    }

    // MARK: - Matching

    static func isOnTarget(eyes: FaceEyes?, target: GazeTarget, isBlinking: Bool) -> Bool {
        guard let eyes, !isBlinking else { return false }
        // The lens target marker is placed over the face; centered pupils against the
        // camera are what "looking at the lens" means.
        if target.kind == .lens {
            return abs(eyes.gazeX) < 0.24 && abs(eyes.gazeY) < 0.30
        }
        let mid = eyes.midpoint
        let dx = Double(target.point.x - mid.x)
        let dy = Double(target.point.y - mid.y)
        let distance = (dx * dx + dy * dy).squareRoot()
        guard distance > 0.015 else {
            return abs(eyes.gazeX) < 0.24 && abs(eyes.gazeY) < 0.30
        }
        let nx = dx / distance
        let ny = dy / distance
        let gaze = eyes.gazeVector
        // A centered pupil vector is "looking ahead"; compare only when gaze is defined.
        if gaze == .zero {
            // If the target is almost straight ahead of the face, centered eyes match.
            return abs(nx) < 0.35 && abs(ny) < 0.45
        }
        let dot = Double(gaze.x) * nx + Double(gaze.y) * ny
        return dot > 0.70
    }

    private static func clampPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(
            x: min(max(point.x, 0.06), 0.94),
            y: min(max(point.y, 0.10), 0.92)
        )
    }
}
