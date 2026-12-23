import Foundation
import SwiftUI

/// Non-interactive, full-screen viewfinder guides. Vision coordinates are converted
/// through `CoordinateMapper` so overlays line up with the aspect-filled, rotated and
/// (for the front camera) mirrored preview.
struct ViewfinderOverlayView: View {
    let snapshot: SceneSnapshot?
    let options: OverlayOptions
    let motion: MotionSnapshot
    let tapFocusPoint: CGPoint?
    let selectedPose: PosePreset?
    let gaze: GazeInsight?
    let sun: SunInsight?

    var body: some View {
        GeometryReader { proxy in
            let viewSize = proxy.size
            let imageSize = snapshot?.imageSize ?? CGSize(width: 3, height: 4)
            let mirrored = snapshot?.isMirrored ?? false

            ZStack {
                if options.showGrid {
                    RuleOfThirdsGrid()
                        .stroke(Color.white.opacity(0.30), lineWidth: 0.6)
                        .shadow(color: .black.opacity(0.35), radius: 1, x: 0, y: 1)
                }

                if options.showHorizon, motion.isAvailable {
                    HorizonLevelLine(rollDegrees: motion.rollDegrees)
                        .position(x: viewSize.width / 2, y: viewSize.height * 0.5)
                }

                if options.showCompositionGuide, let snapshot, snapshot.hasPeople || !snapshot.composition.leadingLines.isEmpty {
                    CompositionGuideCanvas(
                        info: snapshot.composition,
                        imageSize: imageSize,
                        viewSize: viewSize,
                        mirrored: mirrored
                    )
                }

                if options.showSunGuide, let sun {
                    SunShadowOverlay(
                        insight: sun,
                        imageSize: imageSize,
                        viewSize: viewSize,
                        mirrored: mirrored
                    )
                }

                if options.showPosePlanGuide, let selectedPose {
                    PosePlanCanvas(
                        pose: selectedPose,
                        primaryPose: snapshot?.primaryPose,
                        imageSize: imageSize,
                        viewSize: viewSize,
                        mirrored: mirrored
                    )
                }

                if options.showGazeGuide, let gaze {
                    GazeGuideOverlay(
                        insight: gaze,
                        imageSize: imageSize,
                        viewSize: viewSize,
                        mirrored: mirrored
                    )
                }

                if let snapshot {
                    if options.showPoseGuide, let pose = snapshot.primaryPose {
                        PoseGuideCanvas(
                            pose: pose,
                            imageSize: imageSize,
                            viewSize: viewSize,
                            mirrored: mirrored
                        )
                    }

                    if options.showReticle, let box = snapshot.primaryBox {
                        SubjectReticle(
                            box: box,
                            imageSize: imageSize,
                            viewSize: viewSize,
                            mirrored: mirrored
                        )
                    }
                }

                if let tapFocusPoint {
                    TapFocusReticle()
                        .position(tapFocusPoint)
                        .transition(.scale(scale: 1.25).combined(with: .opacity))
                }
            }
            .frame(width: viewSize.width, height: viewSize.height)
            .animation(.easeOut(duration: 0.2), value: tapFocusPoint)
        }
    }
}

// MARK: - Rule of thirds

struct RuleOfThirdsGrid: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        for index in 1...2 {
            let x = rect.minX + rect.width * CGFloat(index) / 3
            path.move(to: CGPoint(x: x, y: rect.minY))
            path.addLine(to: CGPoint(x: x, y: rect.maxY))

            let y = rect.minY + rect.height * CGFloat(index) / 3
            path.move(to: CGPoint(x: rect.minX, y: y))
            path.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        return path
    }
}

// MARK: - Horizon

struct HorizonLevelLine: View {
    let rollDegrees: Double

    var body: some View {
        let level = abs(rollDegrees) <= 2.0
        let color = level ? FMTheme.accent : Color.white.opacity(0.92)

        HStack(spacing: 6) {
            Capsule()
                .fill(color)
                .frame(width: 64, height: 1.6)
            Circle()
                .fill(color)
                .frame(width: 4.5, height: 4.5)
            Capsule()
                .fill(color)
                .frame(width: 64, height: 1.6)
        }
        .opacity(level ? 0.92 : 0.78)
        .rotationEffect(.degrees(-rollDegrees))
        .animation(.easeOut(duration: 0.12), value: level)
        .shadow(color: .black.opacity(0.5), radius: 2, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Subject reticle

struct SubjectReticle: View {
    let box: VisionRect
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        let converted = CoordinateMapper.viewRect(
            fromVisionRect: box,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: mirrored
        ).insetBy(dx: -7, dy: -7)

        let width = max(converted.width, 44)
        let height = max(converted.height, 44)

        ReticleCorners()
            .stroke(
                FMTheme.accent.opacity(0.94),
                style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round)
            )
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Color.white.opacity(0.10), lineWidth: 0.7)
            )
            .frame(width: width, height: height)
            .shadow(color: .black.opacity(0.4), radius: 3, x: 0, y: 1)
            .position(x: converted.midX, y: converted.midY)
            .accessibilityHidden(true)
    }
}

struct ReticleCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let maxCorner = min(18, min(rect.width, rect.height) * 0.26)
        let radius = min(12, min(rect.width, rect.height) * 0.18)
        var path = Path()

        // Top-left
        path.move(to: CGPoint(x: rect.minX, y: rect.minY + maxCorner))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.minX + maxCorner, y: rect.minY))

        // Top-right
        path.move(to: CGPoint(x: rect.maxX - maxCorner, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + maxCorner))

        // Bottom-right
        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - maxCorner))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - radius, y: rect.maxY),
            control: CGPoint(x: rect.maxX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - maxCorner, y: rect.maxY))

        // Bottom-left
        path.move(to: CGPoint(x: rect.minX + maxCorner, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX, y: rect.maxY)
        )
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - maxCorner))

        return path
    }
}

// MARK: - Pose plan ghost (bundled pose library)

/// Draws the suggested/selected pose plan as a dashed skeleton. It aligns to the
/// detected body when there is one, otherwise it sits in a comfortable centered guide
/// frame so the subject can step into the shape.
struct PosePlanCanvas: View {
    let pose: PosePreset
    let primaryPose: SubjectPose?
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if pose.isDynamic {
                    TimelineView(.animation(minimumInterval: 1.0 / 12.0)) { timeline in
                        ghostCanvas(phase: timeline.date.timeIntervalSinceReferenceDate * 0.55)
                    }
                } else {
                    ghostCanvas(phase: nil)
                }

                PosePlanTag(pose: pose)
                    .position(
                        x: min(max(targetRect.midX, 112), max(proxy.size.width - 112, 112)),
                        y: max(targetRect.minY - 18, 102)
                    )
            }
        }
        .accessibilityHidden(true)
    }

    private func ghostCanvas(phase: Double?) -> some View {
        Canvas { context, _ in
            let rect = targetRect
            let points = PoseSkeleton.points(for: pose, in: rect, phase: phase)
            // Soft glow underneath so the ghost reads over both bright and dark scenes.
            PoseSkeleton.draw(
                points: points,
                in: &context,
                color: FMTheme.rose.opacity(0.22),
                lineWidth: 5.0,
                dashed: true,
                dotRadius: 4.2,
                dotFill: FMTheme.rose.opacity(0.22)
            )
            PoseSkeleton.draw(
                points: points,
                in: &context,
                color: FMTheme.rose.opacity(0.86),
                lineWidth: 2.0,
                dashed: true,
                dotRadius: 2.9,
                dotFill: FMTheme.rose.opacity(0.95)
            )
        }
    }

    private var targetRect: CGRect {
        guard viewSize.width > 0, viewSize.height > 0 else { return .zero }

        if let primaryPose {
            let detected = CoordinateMapper.viewRect(
                fromVisionRect: primaryPose.boundingBox,
                imageSize: imageSize,
                viewSize: viewSize,
                mirrored: mirrored
            )
            guard detected.width > 4, detected.height > 4 else { return defaultRect }
            return detected.insetBy(
                dx: -max(detected.width * 0.08, 12),
                dy: -max(detected.height * 0.06, 12)
            )
        }

        return defaultRect
    }

    private var defaultRect: CGRect {
        let width = min(viewSize.width * 0.56, viewSize.height * 0.40)
        let height = min(viewSize.height * 0.70, width * 1.45)
        let x = (viewSize.width - width) / 2
        let y = (viewSize.height - height) * 0.54
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

// MARK: - Pose guide (live skeleton + ghost silhouette)

struct PoseGuideCanvas: View {
    let pose: SubjectPose
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        Canvas { context, _ in
            var points: [BodyJoint: CGPoint] = [:]
            for (joint, value) in pose.joints where value.confidence >= 0.28 {
                points[joint] = CoordinateMapper.viewPoint(
                    fromVisionPoint: value.location,
                    imageSize: imageSize,
                    viewSize: viewSize,
                    mirrored: mirrored
                )
            }
            guard points.count >= 2 else { return }

            let bodyRect = CoordinateMapper.viewRect(
                fromVisionRect: pose.boundingBox,
                imageSize: imageSize,
                viewSize: viewSize,
                mirrored: mirrored
            )
            drawSilhouette(in: &context, rect: bodyRect)

            for (start, end) in PoseSkeleton.bones {
                guard let a = points[start], let b = points[end] else { continue }
                var bone = Path()
                bone.move(to: a)
                bone.addLine(to: b)
                context.stroke(
                    bone,
                    with: .color(FMTheme.accent.opacity(0.82)),
                    style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round)
                )
            }

            for (_, point) in points {
                let dot = CGRect(x: point.x - 3.2, y: point.y - 3.2, width: 6.4, height: 6.4)
                context.fill(Path(ellipseIn: dot), with: .color(FMTheme.accent))
                context.stroke(Path(ellipseIn: dot), with: .color(.black.opacity(0.45)), lineWidth: 0.8)
            }
        }
        .accessibilityHidden(true)
    }

    /// A subtle dashed mannequin inside the pose bounding box. It gives the eye a
    /// target silhouette while the bright skeleton follows the actual body.
    private func drawSilhouette(in context: inout GraphicsContext, rect: CGRect) {
        let width = rect.width
        let height = rect.height
        guard width > 24, height > 48 else { return }

        let headSize = min(width * 0.25, height * 0.13)
        let shoulderY = rect.minY + headSize * 1.35
        let hipY = rect.minY + height * 0.52
        let footY = rect.maxY

        let head = Path(
            ellipseIn: CGRect(
                x: rect.midX - headSize / 2,
                y: rect.minY,
                width: headSize,
                height: headSize * 1.15
            )
        )

        var torso = Path()
        let leftShoulder = CGPoint(x: rect.minX + width * 0.18, y: shoulderY)
        let rightShoulder = CGPoint(x: rect.maxX - width * 0.18, y: shoulderY)
        let crest = CGPoint(x: rect.midX, y: shoulderY - headSize * 0.12)
        torso.move(to: leftShoulder)
        torso.addQuadCurve(
            to: crest,
            control: CGPoint(x: rect.minX + width * 0.34, y: shoulderY - headSize * 0.28)
        )
        torso.addQuadCurve(
            to: rightShoulder,
            control: CGPoint(x: rect.maxX - width * 0.34, y: shoulderY - headSize * 0.28)
        )
        torso.addLine(to: CGPoint(x: rect.minX + width * 0.31, y: hipY))
        torso.addLine(to: CGPoint(x: rect.midX, y: hipY + height * 0.045))
        torso.addLine(to: CGPoint(x: rect.maxX - width * 0.31, y: hipY))
        torso.closeSubpath()

        var legs = Path()
        legs.move(to: CGPoint(x: rect.minX + width * 0.34, y: hipY + height * 0.03))
        legs.addLine(to: CGPoint(x: rect.minX + width * 0.37, y: footY))
        legs.move(to: CGPoint(x: rect.maxX - width * 0.34, y: hipY + height * 0.03))
        legs.addLine(to: CGPoint(x: rect.maxX - width * 0.37, y: footY))

        var arms = Path()
        arms.move(to: CGPoint(x: rect.minX + width * 0.19, y: shoulderY + 2))
        arms.addLine(to: CGPoint(x: rect.minX + width * 0.10, y: rect.minY + height * 0.42))
        arms.addLine(to: CGPoint(x: rect.minX + width * 0.15, y: rect.minY + height * 0.58))
        arms.move(to: CGPoint(x: rect.maxX - width * 0.19, y: shoulderY + 2))
        arms.addLine(to: CGPoint(x: rect.maxX - width * 0.10, y: rect.minY + height * 0.42))
        arms.addLine(to: CGPoint(x: rect.maxX - width * 0.15, y: rect.minY + height * 0.58))

        let style = StrokeStyle(lineWidth: 1.1, lineCap: .round, lineJoin: .round, dash: [4, 5])
        let ghost = Color.white.opacity(0.27)
        context.stroke(head, with: .color(ghost), style: style)
        context.stroke(torso, with: .color(ghost), style: style)
        context.stroke(legs, with: .color(ghost), style: style)
        context.stroke(arms, with: .color(ghost), style: style)
    }
}

// MARK: - Composition overlay (leading lines, VP, symmetry, open side, natural frame)

struct CompositionGuideCanvas: View {
    let info: CompositionInfo
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Canvas { context, _ in
                    drawLeadingLines(in: &context)
                    drawSymmetry(in: &context)
                    drawNaturalFrame(in: &context)
                    drawVanishingPoint(in: &context)
                    drawOpenSide(in: &context)
                }

                if let vanishing = info.vanishingPoint {
                    let point = viewPoint(vanishing)
                    OverlayTag(text: "Leading lines", symbol: "arrow.up.right", tint: FMTheme.sky)
                        .position(
                            x: clamped(point.x, 78, proxy.size.width - 78),
                            y: clamped(point.y - 26, 104, proxy.size.height - 180)
                        )
                }

                if info.hasNaturalFrame {
                    OverlayTag(text: "Natural frame", symbol: "rectangle.dashed", tint: FMTheme.amber)
                        .position(x: proxy.size.width / 2, y: 128)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawLeadingLines(in context: inout GraphicsContext) {
        for line in info.leadingLines {
            let start = viewPoint(line.start)
            let end = viewPoint(line.end)
            var path = Path()
            path.move(to: start)
            path.addLine(to: end)
            context.stroke(
                path,
                with: .color(FMTheme.sky.opacity(0.20)),
                style: StrokeStyle(lineWidth: 6, lineCap: .round)
            )
            context.stroke(
                path,
                with: .color(FMTheme.sky.opacity(0.48 + 0.38 * line.strength)),
                style: StrokeStyle(lineWidth: 1.2 + 1.2 * line.strength, lineCap: .round)
            )
            for endpoint in [start, end] {
                let dot = CGRect(x: endpoint.x - 2.4, y: endpoint.y - 2.4, width: 4.8, height: 4.8)
                context.fill(Path(ellipseIn: dot), with: .color(FMTheme.sky.opacity(0.9)))
            }
        }
    }

    private func drawSymmetry(in context: inout GraphicsContext) {
        guard let axis = info.symmetryAxisX else { return }
        let top = viewPoint(CGPoint(x: CGFloat(axis), y: 0.985))
        let bottom = viewPoint(CGPoint(x: CGFloat(axis), y: 0.015))
        var path = Path()
        path.move(to: top)
        path.addLine(to: bottom)
        context.stroke(
            path,
            with: .color(FMTheme.rose.opacity(0.34)),
            style: StrokeStyle(lineWidth: 1, dash: [3, 6])
        )
    }

    private func drawNaturalFrame(in context: inout GraphicsContext) {
        guard info.hasNaturalFrame else { return }
        let rect = CGRect(origin: .zero, size: viewSize).insetBy(dx: 16, dy: 16)
        context.stroke(
            ReticleCorners().path(in: rect),
            with: .color(FMTheme.amber.opacity(0.42)),
            style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round)
        )
    }

    private func drawVanishingPoint(in context: inout GraphicsContext) {
        guard let vanishing = info.vanishingPoint else { return }
        let point = viewPoint(vanishing)
        let ring = CGRect(x: point.x - 13, y: point.y - 13, width: 26, height: 26)
        context.stroke(
            Path(ellipseIn: ring),
            with: .color(FMTheme.sky.opacity(0.95)),
            style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])
        )
        let dot = CGRect(x: point.x - 2.6, y: point.y - 2.6, width: 5.2, height: 5.2)
        context.fill(Path(ellipseIn: dot), with: .color(FMTheme.sky))

        var ticks = Path()
        let offsets: [(CGFloat, CGFloat)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
        for (dx, dy) in offsets {
            ticks.move(to: CGPoint(x: point.x + dx * 10, y: point.y + dy * 10))
            ticks.addLine(to: CGPoint(x: point.x + dx * 19, y: point.y + dy * 19))
        }
        context.stroke(
            ticks,
            with: .color(FMTheme.sky.opacity(0.9)),
            style: StrokeStyle(lineWidth: 1.4, lineCap: .round)
        )
    }

    private func drawOpenSide(in context: inout GraphicsContext) {
        guard info.openSide != .center else { return }
        let direction: CGFloat = info.openSide == .left ? -1 : 1
        let base = viewPoint(CGPoint(x: info.openSide == .left ? 0.06 : 0.94, y: 0.5))
        for index in 0..<3 {
            let cx = base.x - direction * CGFloat(index) * 11
            var chevron = Path()
            chevron.move(to: CGPoint(x: cx - direction * 7, y: base.y - 10))
            chevron.addLine(to: CGPoint(x: cx, y: base.y))
            chevron.addLine(to: CGPoint(x: cx - direction * 7, y: base.y + 10))
            context.stroke(
                chevron,
                with: .color(FMTheme.accent.opacity(0.62 - Double(index) * 0.15)),
                style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round)
            )
        }
    }

    private func viewPoint(_ point: CGPoint) -> CGPoint {
        CoordinateMapper.viewPoint(
            fromVisionPoint: point,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: mirrored
        )
    }

    private func clamped(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), max(low, high))
    }
}

// MARK: - Sun & shadow overlay

struct SunShadowOverlay: View {
    let insight: SunInsight
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        GeometryReader { proxy in
            let sunPoint = viewPoint(insight.overlayPoint)
            let subjectPoint = viewPoint(CGPoint(x: 0.5, y: 0.55))
            ZStack {
                Canvas { context, _ in
                    // Soft ray from the key light toward the subject.
                    var ray = Path()
                    ray.move(to: sunPoint)
                    ray.addLine(to: subjectPoint)
                    context.stroke(
                        ray,
                        with: .color(FMTheme.amber.opacity(0.24)),
                        style: StrokeStyle(lineWidth: 1.2, dash: [2, 6], lineCap: .round)
                    )

                    drawSun(at: sunPoint, in: &context)
                    drawShadow(from: subjectPoint, in: &context, viewWidth: proxy.size.width, viewHeight: proxy.size.height)
                }

                OverlayTag(text: insight.title, symbol: "sun.max.fill", tint: FMTheme.amber)
                    .position(
                        x: clamped(
                            sunPoint.x + (sunPoint.x < proxy.size.width / 2 ? 78 : -78),
                            88,
                            proxy.size.width - 88
                        ),
                        y: clamped(sunPoint.y, 106, proxy.size.height - 184)
                    )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func drawSun(at point: CGPoint, in context: inout GraphicsContext) {
        let core = CGRect(x: point.x - 7, y: point.y - 7, width: 14, height: 14)
        context.fill(Path(ellipseIn: core), with: .color(FMTheme.amber.opacity(0.96)))
        let halo = CGRect(x: point.x - 12, y: point.y - 12, width: 24, height: 24)
        context.stroke(Path(ellipseIn: halo), with: .color(FMTheme.amber.opacity(0.45)), lineWidth: 1.2)
        var rays = Path()
        for index in 0..<8 {
            let angle = Double(index) * Double.pi / 4.0
            let dx = CGFloat(cos(angle))
            let dy = CGFloat(sin(angle))
            rays.move(to: CGPoint(x: point.x + dx * 13, y: point.y + dy * 13))
            rays.addLine(to: CGPoint(x: point.x + dx * 19, y: point.y + dy * 19))
        }
        context.stroke(rays, with: .color(FMTheme.amber.opacity(0.85)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func drawShadow(
        from origin: CGPoint,
        in context: inout GraphicsContext,
        viewWidth: CGFloat,
        viewHeight: CGFloat
    ) {
        guard insight.shadowSide != .center else { return }
        let direction: CGFloat = insight.shadowSide == .left ? -1 : 1
        let end = CGPoint(
            x: origin.x + direction * viewWidth * 0.24,
            y: origin.y + viewHeight * 0.09
        )
        var shadow = Path()
        shadow.move(to: origin)
        shadow.addLine(to: end)
        context.stroke(
            shadow,
            with: .color(FMTheme.sky.opacity(0.42)),
            style: StrokeStyle(lineWidth: 1.4, dash: [5, 5], lineCap: .round)
        )

        let angle = atan2(Double(end.y - origin.y), Double(end.x - origin.x))
        var head = Path()
        for spread in [2.55, -2.55] {
            head.move(to: end)
            head.addLine(to: CGPoint(
                x: end.x + CGFloat(cos(angle + spread)) * 9,
                y: end.y + CGFloat(sin(angle + spread)) * 9
            ))
        }
        context.stroke(head, with: .color(FMTheme.sky.opacity(0.55)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
    }

    private func viewPoint(_ point: CGPoint) -> CGPoint {
        CoordinateMapper.viewPoint(
            fromVisionPoint: point,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: mirrored
        )
    }

    private func clamped(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), max(low, high))
    }
}

// MARK: - Eye & gaze overlay

struct GazeGuideOverlay: View {
    let insight: GazeInsight
    let imageSize: CGSize
    let viewSize: CGSize
    let mirrored: Bool

    var body: some View {
        GeometryReader { proxy in
            let targetPoint = viewPoint(insight.target.point)
            let tint = insight.isOnTarget ? FMTheme.accent : FMTheme.amber

            ZStack {
                Canvas { context, _ in
                    if let eyes = insight.eyes {
                        let left = viewPoint(eyes.leftCenter)
                        let right = viewPoint(eyes.rightCenter)
                        let pupils: [(CGPoint, CGPoint?)] = [
                            (left, eyes.leftPupil),
                            (right, eyes.rightPupil)
                        ]
                        for (center, pupil) in pupils {
                            let ring = CGRect(x: center.x - 11, y: center.y - 7, width: 22, height: 14)
                            context.stroke(
                                Path(ellipseIn: ring),
                                with: .color(tint.opacity(0.92)),
                                lineWidth: 1.3
                            )
                            if let pupil {
                                let p = viewPoint(pupil)
                                let dot = CGRect(x: p.x - 2.4, y: p.y - 2.4, width: 4.8, height: 4.8)
                                context.fill(Path(ellipseIn: dot), with: .color(tint))
                            }
                        }

                        let eyeMid = viewPoint(eyes.midpoint)
                        if !insight.isOnTarget {
                            var line = Path()
                            line.move(to: eyeMid)
                            line.addLine(to: targetPoint)
                            context.stroke(
                                line,
                                with: .color(tint.opacity(0.55)),
                                style: StrokeStyle(lineWidth: 1.2, dash: [4, 5], lineCap: .round)
                            )
                        }
                    }

                    // Target reticle.
                    let r: CGFloat = 14
                    let ring = CGRect(x: targetPoint.x - r, y: targetPoint.y - r, width: r * 2, height: r * 2)
                    context.stroke(Path(ellipseIn: ring), with: .color(tint.opacity(0.95)), lineWidth: 1.6)
                    let core = CGRect(x: targetPoint.x - 2.6, y: targetPoint.y - 2.6, width: 5.2, height: 5.2)
                    context.fill(Path(ellipseIn: core), with: .color(tint))

                    var ticks = Path()
                    let tickOffsets: [(CGFloat, CGFloat)] = [(1, 0), (-1, 0), (0, 1), (0, -1)]
                    for (dx, dy) in tickOffsets {
                        ticks.move(to: CGPoint(x: targetPoint.x + dx * 18, y: targetPoint.y + dy * 18))
                        ticks.addLine(to: CGPoint(x: targetPoint.x + dx * 24, y: targetPoint.y + dy * 24))
                    }
                    context.stroke(ticks, with: .color(tint.opacity(0.9)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))
                }

                OverlayTag(
                    text: insight.isOnTarget ? "Eyes locked" : insight.target.title,
                    symbol: insight.target.kind.symbol,
                    tint: tint
                )
                .position(
                    x: clamped(targetPoint.x, 96, proxy.size.width - 96),
                    y: clamped(targetPoint.y - 30, 108, proxy.size.height - 184)
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func viewPoint(_ point: CGPoint) -> CGPoint {
        CoordinateMapper.viewPoint(
            fromVisionPoint: point,
            imageSize: imageSize,
            viewSize: viewSize,
            mirrored: mirrored
        )
    }

    private func clamped(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
        min(max(value, low), max(low, high))
    }
}

// MARK: - Shared overlay tag

struct OverlayTag: View {
    let text: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 8.5, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(FMTheme.rounded(9.5, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 21)
        .background(Capsule().fill(Color.black.opacity(0.56)))
        .overlay(Capsule().stroke(tint.opacity(0.42), lineWidth: 0.6))
        .fixedSize()
    }
}

struct PosePlanTag: View {
    let pose: PosePreset

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: pose.symbol)
                .font(.system(size: 9, weight: .bold))
            Text(pose.name)
                .font(FMTheme.rounded(10, .bold))
                .lineLimit(1)
            Text(pose.isDynamic ? "LOOP · \(pose.poseAngleClass.shortLabel)" : pose.poseAngleClass.shortLabel)
                .font(FMTheme.rounded(8, .bold))
                .tracking(0.45)
                .foregroundStyle(FMTheme.rose)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 9)
        .frame(height: 23)
        .background(Capsule().fill(Color.black.opacity(0.58)))
        .overlay(Capsule().stroke(FMTheme.rose.opacity(0.45), lineWidth: 0.7))
        .fixedSize()
        .shadow(color: .black.opacity(0.4), radius: 3, y: 1)
    }
}

// MARK: - Tap-to-focus indicator

struct TapFocusReticle: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(FMTheme.amber, lineWidth: 1.6)
                .frame(width: 64, height: 64)
            Image(systemName: "sun.max.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(FMTheme.amber)
        }
        .shadow(color: .black.opacity(0.45), radius: 3, x: 0, y: 1)
        .accessibilityHidden(true)
    }
}
