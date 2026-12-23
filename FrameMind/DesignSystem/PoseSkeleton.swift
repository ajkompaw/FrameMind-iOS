import SwiftUI

/// Shared skeleton topology and drawing helpers used by the live pose overlay, the
/// planned-pose ghost, and the pose cards in Aesthetic Studio.
enum PoseSkeleton {
    static let bones: [(BodyJoint, BodyJoint)] = [
        (.nose, .neck),
        (.neck, .leftShoulder),
        (.neck, .rightShoulder),
        (.leftShoulder, .leftElbow),
        (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow),
        (.rightElbow, .rightWrist),
        (.neck, .leftHip),
        (.neck, .rightHip),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee),
        (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee),
        (.rightKnee, .rightAnkle),
        (.leftHip, .root),
        (.rightHip, .root)
    ]

    /// Maps a pose plan's normalized keypoints into a rectangle. Keypoints are
    /// top-left normalized, so they map directly to view coordinates. For dynamic
    /// poses, `phase` (in cycles, wrapped automatically) blends between authored
    /// keyframes so the ghost skeleton animates.
    static func points(for pose: PosePreset, in rect: CGRect, phase: Double? = nil) -> [BodyJoint: CGPoint] {
        let resolvedKeypoints = keypoints(for: pose, phase: phase)
        var result: [BodyJoint: CGPoint] = [:]
        for (key, value) in resolvedKeypoints {
            guard let joint = BodyJoint(rawValue: key) else { continue }
            result[joint] = CGPoint(
                x: rect.minX + CGFloat(value.x) * rect.width,
                y: rect.minY + CGFloat(value.y) * rect.height
            )
        }
        return result
    }

    /// Returns the base keypoints or a smooth interpolation between consecutive
    /// keyframes. `phase` is in cycles (0...1 is one full loop).
    static func keypoints(for pose: PosePreset, phase: Double?) -> [String: PosePoint] {
        guard let frames = pose.keyframes, frames.count >= 2, let phase, phase.isFinite else {
            return pose.keypoints
        }
        let wrapped = phase - phase.rounded(.down)
        let position = wrapped * Double(frames.count)
        let lowerIndex = Int(position) % frames.count
        let upperIndex = (lowerIndex + 1) % frames.count
        let fraction = position - position.rounded(.down)
        // Smoothstep avoids snapping at each keyframe.
        let t = fraction * fraction * (3 - 2 * fraction)
        let a = frames[lowerIndex]
        let b = frames[upperIndex]

        var result: [String: PosePoint] = [:]
        let keys = Set(a.keys).union(b.keys)
        for key in keys {
            let first = a[key] ?? pose.keypoints[key]
            let second = b[key] ?? pose.keypoints[key]
            switch (first, second) {
            case let (p0?, p1?):
                result[key] = PosePoint(
                    x: p0.x + (p1.x - p0.x) * t,
                    y: p0.y + (p1.y - p0.y) * t
                )
            case let (p0?, nil):
                result[key] = p0
            case let (nil, p1?):
                result[key] = p1
            case (nil, nil):
                break
            }
        }
        return result
    }

    static func draw(
        points: [BodyJoint: CGPoint],
        in context: inout GraphicsContext,
        color: Color,
        lineWidth: CGFloat = 2.2,
        dashed: Bool = false,
        dotRadius: CGFloat = 3.2,
        dotFill: Color? = nil,
        shadow: Bool = false
    ) {
        guard points.count >= 2 else { return }

        let style = StrokeStyle(
            lineWidth: lineWidth,
            lineCap: .round,
            lineJoin: .round,
            dash: dashed ? [5, 5] : []
        )

        for (start, end) in bones {
            guard let a = points[start], let b = points[end] else { continue }
            var bone = Path()
            bone.move(to: a)
            bone.addLine(to: b)
            context.stroke(bone, with: .color(color), style: style)
        }

        for (_, point) in points {
            let dot = CGRect(
                x: point.x - dotRadius,
                y: point.y - dotRadius,
                width: dotRadius * 2,
                height: dotRadius * 2
            )
            let path = Path(ellipseIn: dot)
            if shadow {
                context.fill(
                    Path(ellipseIn: dot.offsetBy(dx: 0, dy: 1)),
                    with: .color(.black.opacity(0.25))
                )
            }
            context.fill(path, with: .color(dotFill ?? color))
            context.stroke(path, with: .color(.black.opacity(0.35)), lineWidth: 0.8)
        }
    }
}

/// Small silhouette used on pose cards in Aesthetic Studio.
struct PoseSkeletonThumbnail: View {
    let pose: PosePreset
    var tint: Color = FMTheme.accent

    var body: some View {
        Canvas { context, size in
            let inset = min(size.width, size.height) * 0.12
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset * 0.65)
            let points = PoseSkeleton.points(for: pose, in: rect)
            PoseSkeleton.draw(
                points: points,
                in: &context,
                color: tint,
                lineWidth: 1.8,
                dashed: false,
                dotRadius: 2.1
            )
        }
        .accessibilityHidden(true)
    }
}
