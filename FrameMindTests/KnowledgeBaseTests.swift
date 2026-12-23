import XCTest
@testable import FrameMind

final class KnowledgeBaseTests: XCTestCase {
    func testBundledKnowledgeBaseLoadsFromAppResources() {
        let knowledge = PhotographerKnowledgeBase.bundled
        XCTAssertTrue(knowledge.hasBundledData, "photographer_knowledge.json was not bundled into the app")
        XCTAssertFalse(knowledge.version.isEmpty)
        XCTAssertGreaterThanOrEqual(knowledge.sources.count, 8)
        XCTAssertGreaterThanOrEqual(knowledge.datasetEvidence.count, 4)
        XCTAssertEqual(knowledge.looks.count, 13)
        XCTAssertGreaterThanOrEqual(knowledge.poses.count, 9)
        XCTAssertGreaterThanOrEqual(knowledge.aestheticIdeas.count, 16)
    }

    func testEveryStyleHasPriorLookAndCompleteLightingTable() {
        let knowledge = PhotographerKnowledgeBase.bundled
        XCTAssertEqual(knowledge.stylePriors.count, PhotoStyle.allCases.count)

        for style in PhotoStyle.allCases {
            let prior = knowledge.stylePrior(for: style)
            XCTAssertNotNil(prior, "Missing style prior for \(style.rawValue)")
            XCTAssertNotNil(prior?.zoomRangeValue, "Invalid zoom range for \(style.rawValue)")
            XCTAssertNotNil(knowledge.lookForStyle(style), "Missing look for \(style.rawValue)")
            XCTAssertEqual(prior?.lightingEV.count, 6, "Expected 6 lighting conditions for \(style.rawValue)")
            XCTAssertFalse(prior?.poseIDs.isEmpty ?? true)
            XCTAssertFalse(prior?.sourceIDs.isEmpty ?? true)
        }
    }

    func testLookRecipesAreWithinSafeRanges() {
        let knowledge = PhotographerKnowledgeBase.bundled
        for look in knowledge.looks {
            let recipe = look.recipe
            XCTAssertEqual(look.swatch.count, 3, look.id)
            XCTAssertTrue((-0.6...0.6).contains(recipe.exposureEV), look.id)
            XCTAssertTrue((0...1).contains(recipe.bloom), look.id)
            XCTAssertTrue((0...1).contains(recipe.grain), look.id)
            XCTAssertTrue((0...1).contains(recipe.vignette), look.id)
            XCTAssertTrue((0...1).contains(recipe.fade), look.id)
            XCTAssertTrue((0.7...1.4).contains(recipe.contrast), look.id)
            XCTAssertTrue((0.5...1.4).contains(recipe.saturation), look.id)
            XCTAssertTrue((-0.5...0.5).contains(recipe.warmth), look.id)
            XCTAssertFalse(look.recipe.summary.isEmpty)
        }
    }

    func testAllKnowledgeReferencesResolve() {
        let knowledge = PhotographerKnowledgeBase.bundled
        let sourceIDs = Set(knowledge.sources.map(\.id))
        let styleIDs = Set(PhotoStyle.allCases.map(\.rawValue))
        let intentIDs = Set(SceneIntent.allCases.map(\.rawValue))
        let lightingIDs = Set(LightingCondition.allCases.map(\.rawValue))

        for evidence in knowledge.datasetEvidence {
            XCTAssertTrue(sourceIDs.contains(evidence.sourceID), evidence.id)
            XCTAssertFalse(evidence.metrics.isEmpty, evidence.id)
        }

        for prior in knowledge.stylePriors {
            XCTAssertTrue(styleIDs.contains(prior.style), prior.style)
            XCTAssertTrue(Set(prior.sourceIDs).isSubset(of: sourceIDs), prior.style)
            XCTAssertNotNil(knowledge.look(id: prior.lookID), "\(prior.style) references missing look \(prior.lookID)")
            for poseID in prior.poseIDs {
                XCTAssertNotNil(knowledge.pose(id: poseID), "\(prior.style) references missing pose \(poseID)")
            }
            for key in prior.lightingEV.keys {
                XCTAssertTrue(lightingIDs.contains(key), "Unknown lighting key \(key)")
            }
        }

        for look in knowledge.looks {
            XCTAssertTrue(styleIDs.contains(look.style), look.id)
            XCTAssertTrue(Set(look.sourceIDs).isSubset(of: sourceIDs), look.id)
        }

        for pose in knowledge.poses {
            XCTAssertTrue(Set(pose.sourceIDs).isSubset(of: sourceIDs), pose.id)
            XCTAssertFalse(pose.coachingCue.isEmpty, pose.id)
            XCTAssertFalse(pose.keypoints.isEmpty, pose.id)
            for (joint, point) in pose.keypoints {
                XCTAssertNotNil(BodyJoint(rawValue: joint), "Unknown joint \(joint) in \(pose.id)")
                XCTAssertTrue((0...1).contains(point.x), "\(pose.id).\(joint).x out of range")
                XCTAssertTrue((0...1).contains(point.y), "\(pose.id).\(joint).y out of range")
            }
        }

        for idea in knowledge.aestheticIdeas {
            XCTAssertTrue(Set(idea.sourceIDs).isSubset(of: sourceIDs), idea.id)
            XCTAssertTrue(idea.bestFor == ["ANY"] || Set(idea.bestFor).isSubset(of: intentIDs), idea.id)
            XCTAssertTrue(Set(idea.styles).isSubset(of: styleIDs), idea.id)
            XCTAssertFalse(idea.prompt.isEmpty, idea.id)
        }
    }

    func testIntentWeightsCoverAllStylesAndMatchFallbackOrder() {
        let knowledge = PhotographerKnowledgeBase.bundled
        let allStyles = Set(PhotoStyle.allCases)

        for intent in SceneIntent.allCases {
            let weights = knowledge.intentStyleWeights[intent.rawValue] ?? [:]
            XCTAssertEqual(weights.count, PhotoStyle.allCases.count, intent.rawValue)

            let expectedOrder = PhotoStyle.allCases.sorted { lhs, rhs in
                let leftScore = weights[lhs.rawValue] ?? 0
                let rightScore = weights[rhs.rawValue] ?? 0
                if abs(leftScore - rightScore) > 0.0001 { return leftScore > rightScore }
                let leftIndex = intent.baseStyleIDs.firstIndex(of: lhs) ?? Int.max
                let rightIndex = intent.baseStyleIDs.firstIndex(of: rhs) ?? Int.max
                return leftIndex < rightIndex
            }
            XCTAssertEqual(intent.baseStyleIDs, expectedOrder, "Fallback order drift for \(intent.rawValue)")
            XCTAssertEqual(Set(intent.baseStyleIDs), allStyles, intent.rawValue)
        }
    }

    func testUnsplashEvidenceContainsRealAggregateValues() throws {
        let knowledge = PhotographerKnowledgeBase.bundled

        let exif = try XCTUnwrap(knowledge.datasetEvidence.first { $0.id == "unsplash_exif_25k" })
        XCTAssertEqual(exif.metrics["photos"] ?? 0, 25_000, accuracy: 0.001)
        XCTAssertEqual(exif.metrics["medianFocalLengthMM"] ?? 0, 43, accuracy: 0.001)
        XCTAssertEqual(exif.metrics["portraitOrientationShare"] ?? 0, 0.4348, accuracy: 0.0001)
        XCTAssertEqual(exif.metrics["goldenHourThemeCount"] ?? 0, 929, accuracy: 0.001)

        let tone = try XCTUnwrap(knowledge.datasetEvidence.first { $0.id == "unsplash_tone_slices" })
        XCTAssertEqual(tone.metrics["imagesSampled"] ?? 0, 456, accuracy: 0.001)
        XCTAssertGreaterThan(tone.metrics["minimalMeanLuma"] ?? 0, tone.metrics["nightMeanLuma"] ?? 1)
        XCTAssertGreaterThan(tone.metrics["goldenHourMedianWarmth"] ?? 0, tone.metrics["nightMedianWarmth"] ?? 1)
    }
}
