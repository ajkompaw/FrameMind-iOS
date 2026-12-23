import Foundation
import Vision

/// Turns Apple Vision's `ClassifyImageRequest` labels into the small, stable buckets
/// the ranker and UI understand: environment kind and outfit family. Pure and
/// deterministic so it can be unit tested without a camera.
enum SurroundingsClassifier {
    // Order matters: matches the Python caption bucketing priority and the one-hot
    // environment order used by the Core ML model.
    private static let environmentKeywords: [(EnvironmentKind, [String])] = [
        (.stage, ["stage", "concert", "wedding", "party", "festival", "costume", "cosplay", "performance", "theater", "theatre", "dance", "dancing", "parade", "catwalk", "runway"]),
        (.cafe, ["cafe", "café", "coffee", "restaurant", "bakery", "kitchen", "dining", "pizza", "wine", "pub", "bistro", "food", "meal", "cake", "breakfast", "lunch", "dinner", "menu", "espresso", "donut", "sandwich", "bar"]),
        (.beach, ["beach", "ocean", "seashore", "shore", "surf", "surfboard", "coast", "lake", "river", "harbor", "pier", "island", "bay", "waterfall", "pool", "wave", "seaside"]),
        (.night, ["night", "midnight", "neon", "dusk", "starry", "moonlight", "candlelight"]),
        (.urban, ["street", "city", "downtown", "urban", "alley", "building", "skyscraper", "bridge", "crosswalk", "sidewalk", "traffic", "subway", "storefront", "market", "rooftop", "parking", "skyline", "road"]),
        (.nature, ["forest", "mountain", "park", "tree", "garden", "field", "flower", "grass", "meadow", "valley", "woods", "woodland", "countryside", "desert", "snow", "glacier", "cliff", "hill", "plant", "outdoor", "sky"]),
        (.indoor, ["room", "bedroom", "living room", "office", "library", "museum", "hotel", "bathroom", "apartment", "house", "couch", "sofa", "bed", "indoor", "inside", "hallway"]),
        (.plain, ["studio", "white background", "plain", "backdrop", "wall", "minimal", "solid color"])
    ]

    private static let outfitKeywords: [(OutfitClass, [String])] = [
        (.cosplay, ["cosplay", "costume", "wig", "armor", "armour", "fantasy", "superhero", "kimono", "theatrical costume", "mask", "stage costume"]),
        (.formal, ["suit", "tuxedo", "gown", "wedding dress", "bridal", "necktie", "tie", "blazer", "formal", "dress shirt", "evening dress", "cocktail dress", "ball gown", "business suit"]),
        (.street, ["streetwear", "hoodie", "hoody", "sneaker", "sneakers", "cap", "street fashion", "denim jacket", "baggy", "jersey", "skate", "graphic tee", "cargo"]),
        (.athletic, ["athletic", "sportswear", "sport", "gym", "leggings", "running", "activewear", "jersey", "tracksuit", "yoga", "basketball", "soccer", "tennis"]),
        (.outerwear, ["coat", "overcoat", "parka", "puffer", "trench coat", "scarf", "winter", "raincoat", "jacket", "windbreaker"]),
        (.casual, ["t-shirt", "tshirt", "tee", "shirt", "blouse", "sweater", "skirt", "casual", "jeans", "shorts", "cardigan", "polo", "sundress", "dress"])
    ]

    static func classify(labels: [SceneLabel]) -> SurroundingsInfo {
        let cleaned = labels
            .filter { $0.confidence.isFinite && $0.confidence > 0 }
            .map { SceneLabel(identifier: $0.identifier.lowercased(), confidence: $0.confidence) }
            .sorted { $0.confidence > $1.confidence }
        let top = Array(cleaned.prefix(16))
        guard !top.isEmpty else { return .empty }

        var bestEnvironment = EnvironmentKind.unknown
        var bestScore = 0.0
        for (kind, keywords) in environmentKeywords {
            var score = 0.0
            for label in top where keywords.contains(where: { label.identifier.contains($0) }) {
                score = max(score, Double(label.confidence))
            }
            if score > bestScore + 0.0001 {
                bestScore = score
                bestEnvironment = kind
            }
        }
        if bestEnvironment == .unknown, !top.isEmpty {
            // Vision often returns generic labels like "person" or "outdoors".
            // Keep unknown rather than guessing a wrong bucket.
            bestScore = 0
        }

        var outfitGuesses: [OutfitGuess] = []
        for (kind, keywords) in outfitKeywords {
            var matched: [String] = []
            var confidence = 0.0
            for label in top where keywords.contains(where: { label.identifier.contains($0) }) {
                if !matched.contains(label.identifier) {
                    matched.append(label.identifier)
                    confidence += Double(label.confidence)
                }
            }
            guard !matched.isEmpty else { continue }
            outfitGuesses.append(
                OutfitGuess(
                    kind: kind,
                    confidence: min(1.0, confidence),
                    evidence: matched
                )
            )
        }
        outfitGuesses.sort { lhs, rhs in
            if abs(lhs.confidence - rhs.confidence) > 0.0001 { return lhs.confidence > rhs.confidence }
            return lhs.kind.rawValue < rhs.kind.rawValue
        }

        return SurroundingsInfo(
            environment: bestEnvironment,
            environmentConfidence: bestEnvironment == .unknown ? 0 : bestScore,
            labels: top,
            outfits: Array(outfitGuesses.prefix(3))
        )
    }

    /// Converts Vision's raw observations into our value type. Kept here so the
    /// analyzer stays focused on request orchestration.
    static func classify(observations: [ClassificationObservation]) -> SurroundingsInfo {
        let labels = observations.prefix(16).map {
            SceneLabel(identifier: $0.identifier, confidence: Float($0.confidence))
        }
        return classify(labels: Array(labels))
    }
}
