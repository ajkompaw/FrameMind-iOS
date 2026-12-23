import Foundation
import SwiftUI

/// "Aesthetic Studio": auto looks (Core Image filters applied on capture), pose plans
/// with a ghost overlay, scene-aware aesthetic ideas, and a transparent list of the
/// real sources and dataset evidence behind the bundled knowledge base.
struct AestheticStudioSheet: View {
    let viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showSources = false
    @State private var showARStudio = false
    @State private var poseFilter: PoseLibraryFilter = .all

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                SheetHeader(
                    title: "Aesthetic Studio",
                    subtitle: "On-device scene, outfit, composition, sun and eye guidance. Poses are ranked by a bundled Core ML model trained on open COCO annotations, plus curated photographer priors.",
                    onClose: { dismiss() }
                )

                liveScanSection
                lookSection
                poseSection
                ideasSection
                sourcesSection
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 36)
        }
        .background(FMTheme.ink.ignoresSafeArea())
        .fullScreenCover(isPresented: $showARStudio) {
            ARPoseStudioView(viewModel: viewModel)
        }
    }

    // MARK: - Live AI scan

    private var liveScanSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioSectionLabel(
                title: "Live AI Scan",
                symbol: "sparkle.magnifyingglass",
                trailing: viewModel.solarObservation == nil ? "Sun from frame" : "Sun from location"
            )

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    ScanPill(
                        symbol: viewModel.snapshot?.surroundings.environment.symbol ?? "sparkle.magnifyingglass",
                        text: viewModel.snapshot?.surroundings.environment.displayName ?? "Scanning",
                        tint: FMTheme.accent
                    )
                    ScanPill(
                        symbol: viewModel.snapshot?.surroundings.outfit.symbol ?? "questionmark.circle",
                        text: viewModel.snapshot?.surroundings.outfit.displayName ?? "Outfit",
                        tint: FMTheme.sky
                    )
                    if viewModel.poseModelAvailable {
                        ScanPill(symbol: "cpu", text: "Core ML", tint: FMTheme.rose)
                    }
                }

                if let surroundings = viewModel.snapshot?.surroundings, !surroundings.topLabels.isEmpty {
                    Text("Vision labels: " + surroundings.topLabels.prefix(3).map(\.identifier).joined(separator: " · "))
                        .font(.system(size: 10.5))
                        .foregroundStyle(FMTheme.textTertiary)
                        .lineLimit(2)
                }

                if let composition = viewModel.snapshot?.composition {
                    scanRow(
                        symbol: "arrow.up.right",
                        title: "Composition",
                        value: composition.summary,
                        tint: FMTheme.sky
                    )
                }

                if let sun = viewModel.sunInsight {
                    scanRow(
                        symbol: "sun.max.fill",
                        title: sun.title,
                        value: "\(sun.instruction) \(sun.poseHint)",
                        tint: FMTheme.amber
                    )
                }

                if let gaze = viewModel.gazeInsight {
                    scanRow(
                        symbol: gaze.target.kind.symbol,
                        title: gaze.isOnTarget ? "Eyes locked" : gaze.target.title,
                        value: gaze.cue,
                        tint: FMTheme.accent
                    )
                }

                Button {
                    showARStudio = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "arkit")
                            .font(.system(size: 15, weight: .bold))
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Place \(viewModel.selectedPosePlan?.name ?? "pose") in AR")
                                .font(FMTheme.rounded(14, .bold))
                            Text("Point at the floor, drop the 3D ghost and frame the exact standing spot.")
                                .font(.system(size: 10.5))
                                .foregroundStyle(FMTheme.ink.opacity(0.72))
                                .lineLimit(2)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.up.right")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .foregroundStyle(FMTheme.ink)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(FMTheme.accent)
                    )
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Open AR pose placement studio")
            }
            .padding(14)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(FMTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(FMTheme.hairline, lineWidth: 0.7)
            )
        }
    }

    private func scanRow(symbol: String, title: String, value: String, tint: Color) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .background(Circle().fill(tint.opacity(0.13)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FMTheme.rounded(12.5, .bold))
                    .foregroundStyle(.white)
                Text(value)
                    .font(.system(size: 11))
                    .foregroundStyle(FMTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Looks

    private var lookSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioSectionLabel(
                title: "Auto Looks",
                symbol: "wand.and.stars",
                trailing: viewModel.autoGradeEnabled ? "Grade on capture" : "Grading off"
            )

            if let look = viewModel.selectedLook {
                ActiveLookCard(
                    look: look,
                    autoGradeEnabled: Binding(
                        get: { viewModel.autoGradeEnabled },
                        set: { viewModel.setAutoGradeEnabled($0) }
                    )
                )
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(viewModel.allLooks) { look in
                        LookSwatchCard(look: look, isSelected: look.id == viewModel.selectedLookID) {
                            viewModel.selectLook(look.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: - Poses

    private var poseSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioSectionLabel(
                title: "Pose Ideas",
                symbol: "figure.arms.open",
                trailing: viewModel.selectedPosePlan?.name ?? "Free pose"
            )

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 7) {
                    ForEach(PoseLibraryFilter.allCases) { filter in
                        Button {
                            poseFilter = filter
                            Haptics.selection()
                        } label: {
                            Text(filter.title)
                                .font(FMTheme.rounded(11.5, .semibold))
                                .foregroundStyle(poseFilter == filter ? FMTheme.ink : .white.opacity(0.82))
                                .padding(.horizontal, 12)
                                .frame(height: 30)
                                .background(
                                    Capsule().fill(poseFilter == filter ? FMTheme.rose : Color.white.opacity(0.07))
                                )
                                .overlay(
                                    Capsule().stroke(
                                        poseFilter == filter ? Color.clear : FMTheme.hairline,
                                        lineWidth: 0.7
                                    )
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(filter.title) poses\(poseFilter == filter ? ", selected" : "")")
                    }
                }
                .padding(.vertical, 1)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(poseCards) { pose in
                        PoseIdeaCard(
                            pose: pose,
                            isActive: pose.id == viewModel.selectedPosePlanID,
                            ranking: viewModel.poseRanking(for: pose.id)
                        ) {
                            viewModel.selectPosePlan(pose.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if let active = viewModel.selectedPosePlan {
                ActivePoseCard(
                    pose: active,
                    ranking: viewModel.poseRanking(for: active.id),
                    showGhost: Binding(
                        get: { viewModel.overlayOptions.showPosePlanGuide },
                        set: { viewModel.setOverlayOption(\.showPosePlanGuide, to: $0) }
                    ),
                    onOpenAR: { showARStudio = true },
                    onClear: { viewModel.selectPosePlan(nil) }
                )
            }
        }
    }

    private var poseCards: [PosePreset] {
        let allPoses = viewModel.knowledge.poses
        let rankedOrder = Dictionary(
            uniqueKeysWithValues: viewModel.poseRankings.enumerated().map { ($1.id, $0) }
        )
        var filtered = allPoses.filter { poseFilter.matches($0) }
        filtered.sort { lhs, rhs in
            let left = rankedOrder[lhs.id] ?? Int.max
            let right = rankedOrder[rhs.id] ?? Int.max
            if left != right { return left < right }
            return lhs.name < rhs.name
        }
        // Keep the active pose visible even if it belongs to another filter.
        if let active = viewModel.selectedPosePlan,
           !filtered.contains(where: { $0.id == active.id }),
           poseFilter.matches(active) {
            filtered.insert(active, at: 0)
        }
        return filtered
    }

    // MARK: - Aesthetic ideas

    private var ideasSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            StudioSectionLabel(title: "Aesthetic Ideas", symbol: "sparkles", trailing: "For this scene")
            ForEach(Array(viewModel.aestheticIdeas.prefix(5))) { idea in
                AestheticIdeaCard(idea: idea)
            }
        }
    }

    // MARK: - Provenance

    private var sourcesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup(isExpanded: $showSources) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(viewModel.knowledge.notes)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FMTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let model = viewModel.knowledge.trainedModel {
                        TrainedModelCard(info: model)
                    }

                    ForEach(viewModel.knowledge.datasetEvidence) { evidence in
                        EvidenceCard(
                            evidence: evidence,
                            sourceTitle: viewModel.knowledge.source(id: evidence.sourceID)?.title ?? evidence.sourceID
                        )
                    }

                    Text("SOURCES")
                        .font(FMTheme.rounded(9.5, .bold))
                        .tracking(0.9)
                        .foregroundStyle(FMTheme.textTertiary)
                        .padding(.top, 2)

                    ForEach(viewModel.knowledge.sources) { source in
                        SourceRow(source: source)
                    }

                    Text("Knowledge base v\(viewModel.knowledge.version) · compiled \(viewModel.knowledge.compiled). Aggregates only: no dataset images ship with FrameMind. The Core ML ranker runs locally through Core ML; location, if enabled, is only used for on-device solar math.")
                        .font(.system(size: 10.5))
                        .foregroundStyle(FMTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                }
                .padding(.top, 10)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "books.vertical.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FMTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sources & method")
                            .font(FMTheme.rounded(14.5, .bold))
                            .foregroundStyle(.white)
                        Text("\(viewModel.knowledge.sources.count) sources · \(viewModel.knowledge.datasetEvidence.count) dataset summaries · tap to inspect")
                            .font(.system(size: 11))
                            .foregroundStyle(FMTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(FMTheme.cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .stroke(FMTheme.hairline, lineWidth: 0.7)
                )
            }
            .tint(FMTheme.accent)
        }
    }
}

// MARK: - Section label

private struct StudioSectionLabel: View {
    let title: String
    let symbol: String
    let trailing: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(FMTheme.accent)
            Text(title.uppercased())
                .font(FMTheme.rounded(11, .bold))
                .tracking(0.9)
                .foregroundStyle(.white.opacity(0.86))
            Spacer(minLength: 6)
            Text(trailing)
                .font(FMTheme.rounded(11, .semibold))
                .foregroundStyle(FMTheme.accent.opacity(0.92))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Looks

private struct ActiveLookCard: View {
    let look: LookPreset
    @Binding var autoGradeEnabled: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 11) {
                LookSwatch(colors: look.swatch)
                    .frame(width: 52, height: 52)
                    .overlay(
                        Image(systemName: look.symbol)
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.45), radius: 3, y: 1)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("ACTIVE LOOK")
                        .font(FMTheme.rounded(8.5, .bold))
                        .tracking(0.9)
                        .foregroundStyle(FMTheme.textTertiary)
                    Text(look.name)
                        .font(FMTheme.rounded(17, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Text(look.vibe)
                        .font(.system(size: 12))
                        .foregroundStyle(FMTheme.textSecondary)
                        .lineLimit(2)
                }

                Spacer(minLength: 6)

                Toggle("", isOn: $autoGradeEnabled)
                    .labelsHidden()
                    .tint(FMTheme.accent)
                    .accessibilityLabel("Apply look on capture")
            }

            HStack(spacing: 6) {
                Text(look.recipe.summary)
                    .font(FMTheme.rounded(11, .semibold))
                    .foregroundStyle(FMTheme.accent)
                Text("· \(look.note)")
                    .font(.system(size: 11))
                    .foregroundStyle(FMTheme.textSecondary)
                    .lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)

            Text("The look is baked into saved HEIF/JPEG photos with Core Image. ProRAW stays ungraded; the live preview stays neutral for accurate Vision and metering.")
                .font(.system(size: 10.5))
                .foregroundStyle(FMTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(FMTheme.accent.opacity(0.24), lineWidth: 0.8)
        )
    }
}

private struct LookSwatchCard: View {
    let look: LookPreset
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                LookSwatch(colors: look.swatch)
                    .frame(width: 148, height: 74)
                    .overlay(alignment: .topTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundStyle(FMTheme.accent)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                                .padding(7)
                        }
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(Color.white.opacity(0.14), lineWidth: 0.7)
                    )

                Text(look.name)
                    .font(FMTheme.rounded(13.5, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(look.vibe)
                    .font(.system(size: 10.5))
                    .foregroundStyle(FMTheme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(height: 28, alignment: .topLeading)

                Text(look.recipe.summary)
                    .font(FMTheme.rounded(10, .bold))
                    .foregroundStyle(isSelected ? FMTheme.accent : FMTheme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .padding(10)
            .frame(width: 170, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(FMTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(isSelected ? FMTheme.accent.opacity(0.75) : FMTheme.hairline, lineWidth: isSelected ? 1.3 : 0.7)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(look.name) look\(isSelected ? ", active" : "")")
        .accessibilityHint(look.vibe)
    }
}

private struct LookSwatch: View {
    let colors: [String]

    var body: some View {
        let resolved = colors.map { Color(hex: $0) }
        return RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(
                LinearGradient(
                    colors: resolved.isEmpty ? [FMTheme.surface, FMTheme.surfaceRaised] : resolved,
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay(
                LinearGradient(
                    colors: [Color.white.opacity(0.20), Color.black.opacity(0.28)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            )
    }
}

// MARK: - Poses

private struct PoseIdeaCard: View {
    let pose: PosePreset
    let isActive: Bool
    let ranking: PoseRankingResult?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(FMTheme.inkElevated)
                    PoseSkeletonThumbnail(pose: pose, tint: isActive ? FMTheme.rose : FMTheme.accent.opacity(0.92))
                        .padding(4)
                }
                .frame(width: 144, height: 106)
                .overlay(alignment: .topLeading) {
                    if pose.isDynamic {
                        Text("DYNAMIC")
                            .font(FMTheme.rounded(7.5, .bold))
                            .tracking(0.6)
                            .foregroundStyle(FMTheme.ink)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(FMTheme.accent))
                            .padding(7)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isActive {
                        Text("USING")
                            .font(FMTheme.rounded(7.5, .bold))
                            .tracking(0.6)
                            .foregroundStyle(FMTheme.ink)
                            .padding(.horizontal, 6)
                            .frame(height: 17)
                            .background(Capsule().fill(FMTheme.rose))
                            .padding(7)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    Text(pose.poseAngleClass.shortLabel)
                        .font(FMTheme.rounded(7.5, .bold))
                        .tracking(0.5)
                        .foregroundStyle(.white.opacity(0.88))
                        .padding(.horizontal, 6)
                        .frame(height: 17)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .padding(7)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .stroke(isActive ? FMTheme.rose.opacity(0.75) : FMTheme.hairline, lineWidth: isActive ? 1.3 : 0.7)
                )

                Text(pose.name)
                    .font(FMTheme.rounded(13.5, .bold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(pose.vibe)
                    .font(.system(size: 10.5))
                    .foregroundStyle(FMTheme.textSecondary)
                    .lineLimit(1)

                Text(pose.instruction)
                    .font(.system(size: 10.5))
                    .foregroundStyle(FMTheme.textTertiary)
                    .lineLimit(3)
                    .multilineTextAlignment(.leading)
                    .frame(height: 42, alignment: .topLeading)

                HStack(spacing: 4) {
                    if let modelScore = ranking?.modelScore {
                        Image(systemName: "cpu")
                            .font(.system(size: 8, weight: .bold))
                        Text("AI \(Int((modelScore * 100).rounded()))%")
                            .font(FMTheme.rounded(8.5, .bold))
                    } else {
                        Text(pose.poseFamily.displayName)
                            .font(FMTheme.rounded(8.5, .bold))
                    }
                    Spacer(minLength: 0)
                    if pose.isDynamic {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 8, weight: .bold))
                    }
                }
                .foregroundStyle(FMTheme.accent.opacity(0.9))
                .frame(height: 14)
            }
            .padding(10)
            .frame(width: 166, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(FMTheme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(isActive ? FMTheme.rose.opacity(0.55) : FMTheme.hairline, lineWidth: 0.8)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(pose.name) pose\(isActive ? ", active" : "")")
        .accessibilityHint(pose.instruction)
    }
}

private struct ActivePoseCard: View {
    let pose: PosePreset
    let ranking: PoseRankingResult?
    @Binding var showGhost: Bool
    let onOpenAR: () -> Void
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 8) {
                Image(systemName: pose.symbol)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(FMTheme.rose)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(FMTheme.rose.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(pose.name)
                        .font(FMTheme.rounded(15, .bold))
                        .foregroundStyle(.white)
                    Text(pose.vibe)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FMTheme.textSecondary)
                }
                Spacer(minLength: 6)
                Button("Clear", action: onClear)
                    .font(FMTheme.rounded(11.5, .semibold))
                    .foregroundStyle(FMTheme.rose)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(Capsule().fill(FMTheme.rose.opacity(0.12)))
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear pose plan")
            }

            HStack(spacing: 6) {
                PoseMetaChip(text: pose.poseFamily.displayName, symbol: pose.poseFamily.symbol, tint: FMTheme.rose)
                PoseMetaChip(text: pose.poseAngleClass.displayName, symbol: pose.poseAngleClass.symbol, tint: FMTheme.amber)
                if pose.isDynamic {
                    PoseMetaChip(text: "Loop · \(pose.frameCount) keys", symbol: "arrow.triangle.2.circlepath", tint: FMTheme.sky)
                }
            }

            Text(pose.instruction)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            Label(pose.poseAngleClass.coaching, systemImage: pose.poseAngleClass.symbol)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(FMTheme.amber)
                .fixedSize(horizontal: false, vertical: true)

            if let hint = pose.cameraHint, !hint.isEmpty {
                Label(hint, systemImage: "camera.aperture")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FMTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let ranking, !ranking.reasons.isEmpty {
                HStack(spacing: 5) {
                    ForEach(Array(ranking.reasons.enumerated()), id: \.offset) { item in
                        Text(item.element)
                            .font(FMTheme.rounded(8.5, .bold))
                            .foregroundStyle(FMTheme.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 7)
                            .frame(height: 20)
                            .background(Capsule().fill(FMTheme.accent.opacity(0.11)))
                    }
                }
            }

            Text("Avoid: \(pose.avoid)")
                .font(.system(size: 11.5))
                .foregroundStyle(FMTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onOpenAR) {
                HStack(spacing: 7) {
                    Image(systemName: "arkit")
                        .font(.system(size: 14, weight: .bold))
                    Text("Place standing spot in AR")
                        .font(FMTheme.rounded(13, .bold))
                    Spacer(minLength: 0)
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                }
                .foregroundStyle(FMTheme.ink)
                .padding(.horizontal, 12)
                .frame(height: 40)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(FMTheme.accent)
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Place \(pose.name) standing spot in AR")

            Toggle(isOn: $showGhost) {
                Text("Show pose ghost in viewfinder")
                    .font(FMTheme.rounded(12.5, .semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .tint(FMTheme.accent)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(FMTheme.rose.opacity(0.28), lineWidth: 0.8)
        )
    }
}

private struct PoseMetaChip: View {
    let text: String
    let symbol: String
    let tint: Color

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 8, weight: .bold))
            Text(text)
                .font(FMTheme.rounded(9, .bold))
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 7)
        .frame(height: 21)
        .background(Capsule().fill(tint.opacity(0.12)))
    }
}

private struct ScanPill: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(FMTheme.rounded(10.5, .bold))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .frame(height: 25)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().stroke(tint.opacity(0.28), lineWidth: 0.6))
    }
}

private struct TrainedModelCard: View {
    let info: TrainedModelInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "cpu")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(FMTheme.accent)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(FMTheme.accent.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(info.id) v\(info.version)")
                        .font(FMTheme.rounded(13, .bold))
                        .foregroundStyle(.white)
                    Text("Bundled Core ML model · \(info.modelFile)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(FMTheme.textSecondary)
                }
                Spacer(minLength: 0)
            }

            Text(info.task)
                .font(.system(size: 11.5))
                .foregroundStyle(.white.opacity(0.86))
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 6) {
                modelMetric("Val AUC", String(format: "%.3f", info.valAUC))
                modelMetric("Val acc", String(format: "%.1f%%", info.valAccuracy * 100))
                modelMetric("Train", "\(info.trainSamples)")
            }

            Text("\(info.architecture) · \(info.input) → \(info.output)\nDataset: \(info.dataset) (\(info.license)). Trained \(String(info.trainedAt.prefix(10))).")
                .font(.system(size: 10.5))
                .foregroundStyle(FMTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(FMTheme.accent.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(FMTheme.accent.opacity(0.28), lineWidth: 0.7)
        )
    }

    private func modelMetric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(FMTheme.rounded(12, .bold))
                .monospacedDigit()
                .foregroundStyle(FMTheme.accent)
            Text(label)
                .font(.system(size: 8.5))
                .foregroundStyle(FMTheme.textTertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
    }
}

// MARK: - Ideas

private struct AestheticIdeaCard: View {
    let idea: AestheticIdea

    var body: some View {
        HStack(alignment: .top, spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                Image(systemName: idea.symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(idea.title)
                        .font(FMTheme.rounded(14.5, .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Spacer(minLength: 2)
                    Text(idea.category.uppercased())
                        .font(FMTheme.rounded(8.5, .bold))
                        .tracking(0.7)
                        .foregroundStyle(tint)
                        .padding(.horizontal, 7)
                        .frame(height: 20)
                        .background(Capsule().fill(tint.opacity(0.12)))
                }

                Text(idea.prompt)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)

                Text("\(idea.sourceIDs.count) source\(idea.sourceIDs.count == 1 ? "" : "s")")
                    .font(FMTheme.rounded(9.5, .semibold))
                    .foregroundStyle(FMTheme.textTertiary)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(FMTheme.cardFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
    }

    private var tint: Color {
        switch idea.category {
        case "light": return FMTheme.amber
        case "flash": return FMTheme.rose
        case "color": return FMTheme.sky
        case "composition": return FMTheme.accent
        case "motion": return FMTheme.sky
        case "texture": return FMTheme.amber
        case "story": return FMTheme.rose
        default: return FMTheme.accent
        }
    }
}

// MARK: - Evidence & sources

private struct EvidenceCard: View {
    let evidence: DatasetEvidence
    let sourceTitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(sourceTitle)
                .font(FMTheme.rounded(12.5, .bold))
                .foregroundStyle(.white.opacity(0.92))
                .fixedSize(horizontal: false, vertical: true)

            Text(evidence.summary)
                .font(.system(size: 11))
                .foregroundStyle(FMTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if !metricChips.isEmpty {
                HStack(spacing: 6) {
                    ForEach(metricChips.indices, id: \.self) { index in
                        let chip = metricChips[index]
                        VStack(alignment: .leading, spacing: 1) {
                            Text(chip.value)
                                .font(FMTheme.rounded(11.5, .bold))
                                .monospacedDigit()
                                .foregroundStyle(FMTheme.accent)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                            Text(chip.label)
                                .font(.system(size: 8.5))
                                .foregroundStyle(FMTheme.textTertiary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(0.045))
                        )
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.6)
        )
    }

    private var metricChips: [(label: String, value: String)] {
        // Prioritize a few human-friendly metrics rather than dumping the whole map.
        let preferred = ["photos", "images", "portraitOrientationShare", "medianFocalLengthMM", "goldenHourMedianWarmth", "minimalMeanLuma", "nightMeanLuma", "rawPhotos", "imagesSampled", "retouchedImages"]
        var chosen: [(String, Double)] = []
        for key in preferred {
            if let value = evidence.metrics[key], chosen.count < 3 {
                chosen.append((key, value))
            }
        }
        if chosen.isEmpty {
            chosen = evidence.metrics.sorted { $0.key < $1.key }.prefix(3).map { ($0.key, $0.value) }
        }
        return chosen.map { (label: Self.humanize($0.0), value: Self.format(key: $0.0, value: $0.1)) }
    }

    private static func humanize(_ key: String) -> String {
        var result = ""
        for character in key {
            if character.isUppercase {
                result.append(" ")
                result.append(character.lowercased())
            } else {
                result.append(character)
            }
        }
        return result.trimmingCharacters(in: .whitespaces)
    }

    private static func format(key: String, value: Double) -> String {
        if key.lowercased().contains("share"), value >= 0, value <= 1 {
            return "\(Int((value * 100).rounded()))%"
        }
        if value == value.rounded(), abs(value) < 1_000_000 {
            let number = NSNumber(value: Int(value))
            return NumberFormatter.localizedString(from: number, number: .decimal)
        }
        if abs(value) < 1 {
            return String(format: "%+.3f", value)
        }
        return String(format: "%.1f", value)
    }
}

private struct SourceRow: View {
    let source: KnowledgeSource

    var body: some View {
        Group {
            if let url = URL(string: source.url) {
                Link(destination: url) {
                    content(showLinkIcon: true)
                }
                .buttonStyle(.plain)
            } else {
                content(showLinkIcon: false)
            }
        }
    }

    private func content(showLinkIcon: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 7) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.title)
                        .font(FMTheme.rounded(12.5, .bold))
                        .foregroundStyle(.white.opacity(0.92))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("\(source.author) · \(source.year) · \(source.kind.replacingOccurrences(of: "_", with: " "))")
                        .font(.system(size: 10.5))
                        .foregroundStyle(FMTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                if showLinkIcon {
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(FMTheme.accent)
                        .padding(.top, 2)
                }
            }
            Text(source.usedFor)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.74))
                .fixedSize(horizontal: false, vertical: true)
            Text(source.license)
                .font(.system(size: 9.5))
                .foregroundStyle(FMTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
    }
}
