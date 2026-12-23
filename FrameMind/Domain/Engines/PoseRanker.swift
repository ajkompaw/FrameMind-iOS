import CoreGraphics
import Foundation

struct PoseRankingResult: Sendable, Equatable, Identifiable {
    let pose: PosePreset
    let score: Double
    let modelScore: Float?
    let reasons: [String]

    var id: String { pose.id }
}

/// Ranks the bundled pose library for the live scene. It blends:
///   * the curated photographer/style priors (`PoseAdvisor.score`),
///   * the trained Core ML `PoseContextRanker` score (when available),
///   * detected outfit family (casual, formal, street, cosplay, ...),
///   * scanned environment, composition geometry (leading lines, symmetry, frame)
///     and the sun/shade read.
///
/// Everything is pure and deterministic so it can be unit tested.
enum PoseRanker {
    static func rankedPoses(
        snapshot: SceneSnapshot,
        style: PhotoStyle,
        sun: SunInsight? = nil,
        knowledge: PhotographerKnowledgeBase = .bundled,
        modelScores: [String: Float] = [:],
        limit: Int = 6
    ) -> [PoseRankingResult] {
        suggestions(
            poses: knowledge.poses,
            intent: snapshot.intent,
            style: style,
            environment: snapshot.surroundings.environment,
            outfit: snapshot.surroundings.outfit,
            composition: snapshot.composition,
            sun: sun,
            knowledge: knowledge,
            modelScores: modelScores,
            limit: limit
        )
    }

    static func suggestions(
        poses: [PosePreset],
        intent: SceneIntent,
        style: PhotoStyle,
        environment: EnvironmentKind,
        outfit: OutfitClass,
        composition: CompositionInfo,
        sun: SunInsight?,
        knowledge: PhotographerKnowledgeBase,
        modelScores: [String: Float] = [:],
        limit: Int = 6
    ) -> [PoseRankingResult] {
        guard !poses.isEmpty, limit > 0 else { return [] }
        let intentKey = intent.rawValue
        let styleKey = style.rawValue
        let curated = Set(knowledge.stylePrior(for: style)?.poseIDs ?? [])

        let scored = poses.enumerated().map { index, pose -> (result: PoseRankingResult, index: Int) in
            let legacy = PoseAdvisor.score(pose, intentKey: intentKey, styleKey: styleKey, curated: curated)
            var score = legacy * 0.55
            var reasons: [String] = []

            if pose.bestFor.contains(intentKey) {
                reasons.append("Fits \(intent.displayName.lowercased())")
            }
            if pose.styles.contains(styleKey) {
                reasons.append("Styled for \(style.displayName)")
            }

            // 1. Trained Core ML compatibility score (0...1 sigmoid).
            let modelScore = modelScores[pose.id]
            if let modelScore {
                score += Double(modelScore) * 4.2
                reasons.append(String(format: "Scene-pose model %.2f", modelScore))
            }

            // 2. Outfit compatibility.
            let poseOutfits = pose.outfits ?? []
            if outfit != .unknown {
                if poseOutfits.contains(outfit.rawValue) {
                    score += 2.2
                    reasons.append("\(outfit.displayName) outfit match")
                } else if poseOutfits.isEmpty {
                    score += 0.1
                } else {
                    // Respect a confident outfit read: a detected cosplay or formal
                    // look should not be pushed toward an unrelated pose.
                    if outfit == .cosplay || outfit == .formal {
                        score -= 1.1
                    }
                }
                if outfit == .formal, pose.poseFamily == .formal { score += 0.9 }
                if outfit == .street, pose.poseFamily == .street { score += 0.6 }
                if outfit == .cosplay, pose.poseFamily == .cosplay { score += 1.1 }
                if outfit == .athletic, pose.isDynamic { score += 0.7 }
            }

            // 3. Environment compatibility.
            let poseEnvironments = pose.environments ?? []
            if environment != .unknown {
                if poseEnvironments.contains(environment.rawValue) {
                    score += 1.15
                    reasons.append("Fits \(environment.displayName.lowercased())")
                }
                if environment == .stage, pose.poseFamily == .cosplay || pose.isDynamic {
                    score += 0.7
                }
                if environment == .cafe,
                   pose.poseFamily == .seated || pose.poseFamily == .candid || pose.id == "mirrorSelfie" {
                    score += 0.55
                }
                if environment == .night, poseEnvironments.contains("night") {
                    score += 0.35
                }
            }

            // 4. Composition geometry.
            if composition.hasLeadingLines {
                if pose.isDynamic || pose.poseFamily == .street || pose.poseFamily == .lean {
                    score += 0.55
                }
                if pose.poseAngleClass == .lowAngle || pose.poseAngleClass == .wideAngle {
                    score += 0.25
                }
            }
            if composition.symmetryScore >= 0.72,
               pose.poseFamily == .formal || pose.poseFamily == .standing || pose.poseFamily == .angle {
                score += 0.35
            }
            if composition.hasNaturalFrame,
               pose.poseFamily == .lean || pose.poseFamily == .seated || pose.poseFamily == .crouch {
                score += 0.3
            }

            // 5. Sun / shade read.
            if let sun {
                switch sun.placement {
                case .overhead:
                    if pose.poseFamily == .seated || pose.poseFamily == .crouch || pose.poseFamily == .angle {
                        score += 0.65
                    }
                case .sideLeft, .sideRight:
                    if pose.poseFamily == .formal || pose.poseFamily == .lean || pose.poseFamily == .standing {
                        score += 0.35
                    }
                case .back:
                    if pose.isDynamic || pose.poseFamily == .motion {
                        score += 0.45
                    }
                case .indoor, .belowHorizon:
                    if pose.poseFamily == .seated || pose.poseFamily == .lean || pose.id == "mirrorSelfie" {
                        score += 0.4
                    }
                default:
                    break
                }
            }

            // 6. Scene-intent guardrails for the expanded library.
            if intent == .portraitCloseup {
                if pose.poseFamily == .closeup { score += 0.7 }
                if pose.isDynamic || pose.poseFamily == .wideAngle || pose.poseFamily == .crouch {
                    score -= 0.9
                }
            }
            if intent == .groupShot, pose.isDynamic {
                score += 0.3
            }
            if pose.isDynamic {
                reasons.append(pose.motion.map { "Dynamic · \($0)" } ?? "Dynamic")
            }
            if pose.poseAngleClass != .eyeLevel {
                reasons.append(pose.poseAngleClass.displayName)
            }

            return (
                PoseRankingResult(
                    pose: pose,
                    score: score,
                    modelScore: modelScore,
                    reasons: Array(reasons.prefix(3))
                ),
                index
            )
        }

        return scored
            .sorted { lhs, rhs in
                if abs(lhs.result.score - rhs.result.score) > 0.0001 {
                    return lhs.result.score > rhs.result.score
                }
                return lhs.index < rhs.index
            }
            .prefix(limit)
            .map { $0.result }
    }
}
