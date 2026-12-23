import ARKit
import Foundation
import QuartzCore
import RealityKit
import simd
import SwiftUI
import UIKit

/// AR "place the pose" studio: the user aims at the real floor, taps Place, and a 3D
/// ghost mannequin of the selected pose (animated for dynamic poses) drops onto that
/// exact standing spot. The camera feed is shown additively through ARKit, so the
/// subject can step into the footprint and match the AR skeleton.
struct ARPoseStudioView: View {
    let viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var placeTrigger = 0
    @State private var resetTrigger = 0
    @State private var isPlaced = false
    @State private var placementHint: String?

    private var activePose: PosePreset? {
        viewModel.selectedPosePlan ?? viewModel.poseIdeas.first ?? viewModel.knowledge.poses.first
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if ARWorldTrackingConfiguration.isSupported {
                PoseARViewRepresentable(
                    pose: activePose,
                    placeTrigger: placeTrigger,
                    resetTrigger: resetTrigger,
                    onPlacement: { placed in
                        isPlaced = placed
                        placementHint = placed ? nil : "Keep scanning the floor, then tap Place again."
                    },
                    onReset: {
                        isPlaced = false
                        placementHint = nil
                    }
                )
                .ignoresSafeArea()
            } else {
                unsupportedDeviceView
            }

            chrome
        }
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .onAppear {
            if viewModel.selectedPosePlan == nil, let first = viewModel.poseIdeas.first {
                viewModel.selectPosePlan(first.id)
            }
        }
    }

    // MARK: - Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            topBar

            Spacer(minLength: 0)

            if ARWorldTrackingConfiguration.isSupported, !isPlaced {
                placementReticle
                    .padding(.bottom, 14)
            }

            Spacer(minLength: 0)

            bottomPanel
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 14)
    }

    private var topBar: some View {
        HStack(spacing: 10) {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(Color.black.opacity(0.5)))
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close AR studio")

            VStack(alignment: .leading, spacing: 1) {
                Text("AR POSE PLACEMENT")
                    .font(FMTheme.rounded(9, .bold))
                    .tracking(1.0)
                    .foregroundStyle(FMTheme.accent)
                Text(activePose?.name ?? "Choose a pose")
                    .font(FMTheme.rounded(16, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let pose = activePose {
                HStack(spacing: 4) {
                    Image(systemName: pose.poseAngleClass.symbol)
                        .font(.system(size: 9, weight: .bold))
                    Text(pose.isDynamic ? "LOOP" : pose.poseAngleClass.shortLabel)
                        .font(FMTheme.rounded(9, .bold))
                        .tracking(0.5)
                }
                .foregroundStyle(FMTheme.ink)
                .padding(.horizontal, 9)
                .frame(height: 26)
                .background(Capsule().fill(FMTheme.accent))
            }
        }
    }

    private var placementReticle: some View {
        VStack(spacing: 8) {
            ZStack {
                Circle()
                    .stroke(FMTheme.accent.opacity(0.9), style: StrokeStyle(lineWidth: 1.6, dash: [5, 4]))
                    .frame(width: 66, height: 66)
                Circle()
                    .fill(FMTheme.accent.opacity(0.18))
                    .frame(width: 14, height: 14)
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FMTheme.accent)
            }
            .shadow(color: .black.opacity(0.45), radius: 4, y: 1)

            Text(placementHint ?? "Aim at the floor, then tap Place")
                .font(FMTheme.rounded(11.5, .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(Color.black.opacity(0.58)))
                .background(.ultraThinMaterial, in: Capsule())
        }
    }

    private var bottomPanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(quickPoses) { pose in
                        Button {
                            viewModel.selectPosePlan(pose.id)
                            Haptics.selection()
                        } label: {
                            HStack(spacing: 4) {
                                if pose.isDynamic {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                        .font(.system(size: 8.5, weight: .bold))
                                }
                                Text(pose.name)
                                    .font(FMTheme.rounded(10.5, .semibold))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(pose.id == activePose?.id ? FMTheme.ink : .white.opacity(0.86))
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(
                                Capsule().fill(
                                    pose.id == activePose?.id ? FMTheme.rose : Color.white.opacity(0.08)
                                )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let pose = activePose {
                Text(pose.instruction)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Label(pose.poseAngleClass.coaching, systemImage: "camera.aperture")
                    .font(.system(size: 11))
                    .foregroundStyle(FMTheme.amber)
                    .lineLimit(2)

                if let sun = viewModel.sunInsight {
                    Label(sun.poseHint, systemImage: "sun.max.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(FMTheme.sky)
                        .lineLimit(2)
                }
            }

            HStack(spacing: 9) {
                Button {
                    placementHint = nil
                    placeTrigger += 1
                    Haptics.selection()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: isPlaced ? "arrow.triangle.2.circlepath" : "mappin.and.ellipse")
                            .font(.system(size: 13, weight: .bold))
                        Text(isPlaced ? "Move spot" : "Place here")
                            .font(FMTheme.rounded(14, .bold))
                    }
                    .foregroundStyle(FMTheme.ink)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .fill(FMTheme.accent)
                    )
                }
                .buttonStyle(.plain)
                .disabled(!ARWorldTrackingConfiguration.isSupported)

                Button {
                    resetTrigger += 1
                    isPlaced = false
                    placementHint = nil
                    Haptics.selection()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 48, height: 46)
                        .background(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .fill(Color.white.opacity(0.10))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                .stroke(FMTheme.hairline, lineWidth: 0.8)
                        )
                }
                .buttonStyle(.plain)
                .disabled(!ARWorldTrackingConfiguration.isSupported)
                .accessibilityLabel("Reset AR placement")
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.58))
        )
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.8)
        )
    }

    private var quickPoses: [PosePreset] {
        var items = viewModel.poseIdeas
        if let active = activePose, !items.contains(where: { $0.id == active.id }) {
            items.insert(active, at: 0)
        }
        let dynamic = viewModel.knowledge.poses.filter(\.isDynamic)
        for pose in dynamic where !items.contains(where: { $0.id == pose.id }) {
            items.append(pose)
        }
        return Array(items.prefix(10))
    }

    private var unsupportedDeviceView: some View {
        VStack(spacing: 14) {
            Image(systemName: "arkit")
                .font(.system(size: 42, weight: .semibold))
                .foregroundStyle(FMTheme.accent)
            Text("AR placement needs an ARKit-capable iPhone")
                .font(FMTheme.rounded(19, .bold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Text("FrameMind can still draw the animated pose ghost, composition lines, gaze target and sun marker in the live camera viewfinder on this device.")
                .font(.system(size: 13))
                .foregroundStyle(FMTheme.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let pose = activePose {
                PoseSkeletonThumbnail(pose: pose, tint: FMTheme.rose)
                    .frame(width: 160, height: 170)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(FMTheme.cardFill)
                    )
                Text(pose.name)
                    .font(FMTheme.rounded(15, .bold))
                    .foregroundStyle(.white)
            }
        }
        .padding(28)
    }
}

// MARK: - RealityKit AR view

struct PoseARViewRepresentable: UIViewRepresentable {
    let pose: PosePreset?
    let placeTrigger: Int
    let resetTrigger: Int
    let onPlacement: (Bool) -> Void
    let onReset: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPlacement: onPlacement, onReset: onReset)
    }

    func makeUIView(context: Context) -> ARView {
        let arView = ARView(frame: .zero, cameraMode: .ar, automaticallyConfigureSession: false)
        let configuration = ARWorldTrackingConfiguration()
        configuration.planeDetection = [.horizontal]
        configuration.environmentTexturing = .automatic
        arView.session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        context.coordinator.attach(to: arView)
        return arView
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.onPlacement = onPlacement
        context.coordinator.onReset = onReset
        context.coordinator.update(
            pose: pose,
            placeTrigger: placeTrigger,
            resetTrigger: resetTrigger
        )
    }

    static func dismantleUIView(_ uiView: ARView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    final class Coordinator: NSObject, @unchecked Sendable {
        weak var arView: ARView?
        var onPlacement: (Bool) -> Void
        var onReset: () -> Void

        private var anchor: AnchorEntity?
        private var mannequin: Entity?
        private var jointEntities: [String: ModelEntity] = [:]
        private var boneEntities: [(BodyJoint, BodyJoint, ModelEntity)] = []
        private var currentPose: PosePreset?
        private var lastPlaceTrigger = 0
        private var lastResetTrigger = 0
        private var loopStart = CACurrentMediaTime()
        private var timer: Timer?

        private let jointMaterial: UnlitMaterial
        private let boneMaterial: UnlitMaterial
        private let discMaterial: UnlitMaterial
        private let sphereMesh: MeshResource
        private let cylinderMesh: MeshResource

        private let mannequinHeight: Float = 1.72
        private let mannequinWidthScale: Float = 0.66

        init(onPlacement: @escaping (Bool) -> Void, onReset: @escaping () -> Void) {
            self.onPlacement = onPlacement
            self.onReset = onReset
            self.jointMaterial = UnlitMaterial(color: UIColor(red: 1.0, green: 0.62, blue: 0.72, alpha: 1))
            self.boneMaterial = UnlitMaterial(color: UIColor(red: 0.85, green: 1.0, blue: 0.34, alpha: 1))
            self.discMaterial = UnlitMaterial(color: UIColor(red: 1.0, green: 0.72, blue: 0.36, alpha: 0.85))
            self.sphereMesh = MeshResource.generateSphere(radius: 1.0)
            self.cylinderMesh = MeshResource.generateCylinder(height: 1.0, radius: 1.0)
            super.init()
        }

        func attach(to arView: ARView) {
            self.arView = arView
            let timer = Timer(
                timeInterval: 1.0 / 15.0,
                target: self,
                selector: #selector(handleTick),
                userInfo: nil,
                repeats: true
            )
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        }

        func teardown() {
            timer?.invalidate()
            timer = nil
            arView?.session.pause()
            arView = nil
        }

        func update(pose: PosePreset?, placeTrigger: Int, resetTrigger: Int) {
            if resetTrigger != lastResetTrigger {
                lastResetTrigger = resetTrigger
                clearPlacement()
                notifyReset()
            }

            if let pose {
                if currentPose?.id != pose.id {
                    currentPose = pose
                    if anchor != nil {
                        rebuildMannequin(at: anchor)
                    }
                }
            }

            if placeTrigger != lastPlaceTrigger {
                lastPlaceTrigger = placeTrigger
                placeAtScreenCenter()
            }
        }

        @objc private func handleTick() {
            guard let pose = currentPose, pose.isDynamic, mannequin != nil else { return }
            let phase = (CACurrentMediaTime() - loopStart) * 0.55
            applyPose(pose, phase: phase)
        }

        private func notifyPlacement(_ placed: Bool) {
            DispatchQueue.main.async { [weak self] in
                self?.onPlacement(placed)
            }
        }

        private func notifyReset() {
            DispatchQueue.main.async { [weak self] in
                self?.onReset()
            }
        }

        private func placeAtScreenCenter() {
            guard let arView, let pose = currentPose else {
                notifyPlacement(false)
                return
            }
            let center = CGPoint(x: arView.bounds.midX, y: arView.bounds.midY)
            let results = arView.raycast(from: center, allowing: .estimatedPlane, alignment: .horizontal)
            guard let hit = results.first else {
                notifyPlacement(false)
                return
            }
            let transform = hit.worldTransform
            let position = SIMD3<Float>(transform.columns.3.x, transform.columns.3.y, transform.columns.3.z)

            clearPlacement()
            let newAnchor = AnchorEntity(world: position)
            arView.scene.addAnchor(newAnchor)
            anchor = newAnchor
            currentPose = pose
            loopStart = CACurrentMediaTime()
            rebuildMannequin(at: newAnchor)
            notifyPlacement(true)
        }

        private func clearPlacement() {
            if let anchor {
                arView?.scene.removeAnchor(anchor)
            }
            anchor = nil
            mannequin = nil
            jointEntities = [:]
            boneEntities = []
        }

        private func rebuildMannequin(at anchor: AnchorEntity?) {
            guard let anchor, let pose = currentPose else { return }
            if let old = mannequin {
                old.removeFromParent()
            }
            jointEntities = [:]
            boneEntities = []

            let root = Entity()
            root.name = "PoseGhost_\(pose.id)"

            // Floor footprint ring shows the exact standing spot.
            let disc = ModelEntity(mesh: cylinderMesh, materials: [discMaterial])
            disc.scale = SIMD3<Float>(0.34, 0.006, 0.34)
            disc.position = SIMD3<Float>(0, 0.005, 0)
            root.addChild(disc)

            let keys = Set(pose.keypoints.keys)
            for key in keys {
                let joint = ModelEntity(mesh: sphereMesh, materials: [jointMaterial])
                let radius: Float = key == "nose" ? 0.055 : 0.032
                joint.scale = SIMD3<Float>(repeating: radius)
                joint.position = SIMD3<Float>(0, 0, 0)
                root.addChild(joint)
                jointEntities[key] = joint
            }

            for (start, end) in PoseSkeleton.bones {
                let startKey = start.rawValue
                let endKey = end.rawValue
                guard keys.contains(startKey), keys.contains(endKey) else { continue }
                let bone = ModelEntity(mesh: cylinderMesh, materials: [boneMaterial])
                root.addChild(bone)
                boneEntities.append((start, end, bone))
            }

            anchor.addChild(root)
            mannequin = root
            applyPose(pose, phase: 0)
        }

        private func applyPose(_ pose: PosePreset, phase: Double?) {
            let keypoints = PoseSkeleton.keypoints(for: pose, phase: phase)
            // The standing footprint is where the base pose's feet touch the floor;
            // jump/land keyframes then rise naturally above it.
            let base = pose.keypoints
            let baseMaxY = base.values.map(\.y).max() ?? 1.0
            let baseMinY = base.values.map(\.y).min() ?? 0.0
            let span = Float(max(baseMaxY - baseMinY, 0.35))
            var world: [String: SIMD3<Float>] = [:]
            for (key, point) in keypoints {
                let x = Float(point.x - 0.5) * mannequinHeight * mannequinWidthScale
                let y = 0.02 + Float(baseMaxY - point.y) / span * mannequinHeight
                world[key] = SIMD3<Float>(x, max(y, 0.02), 0)
            }
            for (key, entity) in jointEntities {
                if let position = world[key] {
                    entity.position = position
                }
            }
            let up = SIMD3<Float>(0, 1, 0)
            for (start, end, bone) in boneEntities {
                guard let a = world[start.rawValue], let b = world[end.rawValue] else {
                    bone.isEnabled = false
                    continue
                }
                let delta = b - a
                let length = simd_length(delta)
                guard length > 0.001 else {
                    bone.isEnabled = false
                    continue
                }
                bone.isEnabled = true
                let direction = delta / length
                bone.transform = Transform(
                    scale: SIMD3<Float>(0.011, length, 0.011),
                    rotation: simd_quatf(from: up, to: direction),
                    translation: (a + b) * 0.5
                )
            }
        }
    }
}
