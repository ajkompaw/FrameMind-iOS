import CoreVideo
import Foundation

/// One video frame handed from the capture queue to the analysis pipeline.
/// `CVPixelBuffer` is a Core Foundation type with thread-safe retain/release semantics,
/// so wrapping it as `@unchecked Sendable` is safe here.
struct AnalysisFrame: @unchecked Sendable {
    let pixelBuffer: CVPixelBuffer
    let timestamp: TimeInterval
    let isFrontCamera: Bool
    let supports3DPose: Bool
}

/// Serializes Vision work off the main actor. The camera-side `AsyncStream` keeps only
/// the newest frame, and this actor adds a second throttle (`~7 FPS`) plus an
/// in-flight guard so a slow frame can never build a backlog.
actor SceneAnalysisPipeline {
    private let analyzer: SceneAnalyzer
    private let minimumInterval: TimeInterval
    private var isAnalyzing = false
    private var lastAcceptedTimestamp: TimeInterval = -.greatestFiniteMagnitude
    private var frameCount = 0

    init(
        analyzer: SceneAnalyzer = SceneAnalyzer(),
        minimumInterval: TimeInterval = 1.0 / 7.0
    ) {
        self.analyzer = analyzer
        self.minimumInterval = minimumInterval
    }

    func process(_ frame: AnalysisFrame) async -> SceneSnapshot? {
        guard !isAnalyzing else { return nil }
        guard frame.timestamp - lastAcceptedTimestamp >= minimumInterval else { return nil }

        isAnalyzing = true
        lastAcceptedTimestamp = frame.timestamp
        defer { isAnalyzing = false }

        // 3D body pose is comparatively expensive; use it only on every 4th analyzed
        // frame and only on depth-capable hardware.
        let include3D = frame.supports3DPose && (frameCount % 4 == 0)
        frameCount &+= 1

        return await analyzer.analyze(
            frame: frame,
            include3DPose: include3D
        )
    }
}
