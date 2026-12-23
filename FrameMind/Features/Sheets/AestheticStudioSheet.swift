import Foundation
import SwiftUI

/// "Aesthetic Studio": auto looks (Core Image filters applied on capture), pose plans
/// with a ghost overlay, scene-aware aesthetic ideas, and a transparent list of the
/// real sources and dataset evidence behind the bundled knowledge base.
struct AestheticStudioSheet: View {
    let viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showSources = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                SheetHeader(
                    title: "Aesthetic Studio",
                    subtitle: "Looks, pose plans and photo ideas compiled from working photographers and open photo datasets. Bundled on-device, never fetched.",
                    onClose: { dismiss() }
                )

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
                HStack(alignment: .top, spacing: 10) {
                    ForEach(poseCards) { pose in
                        PoseIdeaCard(pose: pose, isActive: pose.id == viewModel.selectedPosePlanID) {
                            viewModel.selectPosePlan(pose.id)
                        }
                    }
                }
                .padding(.vertical, 2)
            }

            if let active = viewModel.selectedPosePlan {
                ActivePoseCard(
                    pose: active,
                    showGhost: Binding(
                        get: { viewModel.overlayOptions.showPosePlanGuide },
                        set: { viewModel.setOverlayOption(\.showPosePlanGuide, to: $0) }
                    ),
                    onClear: { viewModel.selectPosePlan(nil) }
                )
            }
        }
    }

    private var poseCards: [PosePreset] {
        var items = viewModel.poseIdeas
        if let active = viewModel.selectedPosePlan, !items.contains(where: { $0.id == active.id }) {
            items.insert(active, at: 0)
        }
        return items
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

                    Text("Knowledge base v\(viewModel.knowledge.version) · compiled \(viewModel.knowledge.compiled). Aggregates only: no dataset images ship with FrameMind.")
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
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(FMTheme.inkElevated)
                    PoseSkeletonThumbnail(pose: pose, tint: isActive ? FMTheme.rose : FMTheme.accent.opacity(0.92))
                        .padding(4)
                    if isActive {
                        Text("USING")
                            .font(FMTheme.rounded(8, .bold))
                            .tracking(0.7)
                            .foregroundStyle(FMTheme.ink)
                            .padding(.horizontal, 7)
                            .frame(height: 19)
                            .background(Capsule().fill(FMTheme.rose))
                            .padding(7)
                    }
                }
                .frame(width: 144, height: 112)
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
    @Binding var showGhost: Bool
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

            Text(pose.instruction)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)

            if let hint = pose.cameraHint, !hint.isEmpty {
                Label(hint, systemImage: "camera.aperture")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FMTheme.accent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Avoid: \(pose.avoid)")
                .font(.system(size: 11.5))
                .foregroundStyle(FMTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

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
