import CoreML
import Foundation

/// Loads the bundled, trained `PoseContextRanker.mlmodel` and scores how well a pose
/// fits the current surroundings. The model is a 63 -> 96 -> 48 -> 1 MLP trained on
/// COCO 2017 person keypoints + captions (`Training/train_pose_ranker.py`).
///
/// If the model is missing (for example in a preview or a stripped test bundle) the
/// ranker simply returns `nil` and `PoseRanker` falls back to curated priors.
final class PoseContextModel: @unchecked Sendable {
    static let shared = PoseContextModel()
    static let modelName = "PoseContextRanker"
    static let modelVersion = "1.0.0"

    private let model: MLModel?

    var isAvailable: Bool { model != nil }

    init(bundle: Bundle = .main) {
        let url = bundle.url(forResource: Self.modelName, withExtension: "mlmodelc")
            ?? bundle.url(forResource: Self.modelName, withExtension: "mlmodel")
        guard let url else {
            self.model = nil
            return
        }
        let configuration = MLModelConfiguration()
        configuration.computeUnits = .all
        self.model = try? MLModel(contentsOf: url, configuration: configuration)
    }

    /// Returns the sigmoid compatibility score in 0...1, or nil when unavailable.
    func score(features: [Float]) -> Float? {
        guard let model, features.count == PoseFeatureBuilder.featureDimension else { return nil }
        do {
            let array = try MLMultiArray(
                shape: [NSNumber(value: features.count)],
                dataType: .float32
            )
            let pointer = array.dataPointer.assumingMemoryBound(to: Float.self)
            features.withUnsafeBufferPointer { buffer in
                guard let base = buffer.baseAddress else { return }
                pointer.update(from: base, count: features.count)
            }
            let provider = try MLDictionaryFeatureProvider(dictionary: ["features": array])
            let output = try model.prediction(from: provider)
            guard let scores = output.featureValue(for: "score")?.multiArrayValue else { return nil }
            return scores.dataPointer.assumingMemoryBound(to: Float.self).pointee
        } catch {
            return nil
        }
    }

    func score(pose: PosePreset, context: [Float]) -> Float? {
        score(features: PoseFeatureBuilder.features(for: pose, context: context))
    }
}
