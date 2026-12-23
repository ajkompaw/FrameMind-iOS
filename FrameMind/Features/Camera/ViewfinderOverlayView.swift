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

                if options.showPosePlanGuide, let selectedPose {
                    PosePlanCanvas(
                        pose: selectedPose,
                        primaryPose: snapshot?.primaryPose,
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
        Canvas { context, _ in
            let rect = targetRect
            let points = PoseSkeleton.points(for: pose, in: rect)
            PoseSkeleton.draw(
                points: points,
                in: &context,
                color: FMTheme.rose.opacity(0.82),
                lineWidth: 2.0,
                dashed: true,
                dotRadius: 2.9,
                dotFill: FMTheme.rose.opacity(0.95)
            )
        }
        .accessibilityHidden(true)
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
