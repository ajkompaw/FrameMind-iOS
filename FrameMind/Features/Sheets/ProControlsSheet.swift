import SwiftUI

/// Pro camera controls presented as a dark sheet: AI Auto-Tune toggle, per-parameter
/// locks, manual exposure / focus / white balance, EV + zoom sliders, guide toggles and
/// capture format.
struct ProControlsSheet: View {
    let viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                SheetHeader(
                    title: "Camera Control",
                    subtitle: "Tune the AI, lock a parameter, or take manual control of the camera.",
                    onClose: { dismiss() }
                )

                autoTuneCard
                manualCard
                exposureZoomCard
                guidesCard
                captureCard
                hardwareFooter
            }
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 34)
        }
        .background(FMTheme.ink.ignoresSafeArea())
    }

    // MARK: - Auto-Tune

    private var autoTuneCard: some View {
        SheetCard(title: "AI Auto-Tune", symbol: "sparkles") {
            toggleRow(
                title: "Adaptive tuning",
                subtitle: "Style, zoom, exposure and focus update as the scene changes.",
                isOn: Binding(
                    get: { viewModel.autoTuneEnabled },
                    set: { viewModel.setAutoTuneEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                ForEach(LockedParameter.allCases) { parameter in
                    LockChip(
                        title: parameter.title,
                        symbol: parameter.symbol,
                        isLocked: viewModel.locks.isLocked(parameter)
                    ) {
                        viewModel.toggleLock(parameter)
                    }
                }
            }

            Text(
                viewModel.locks.anyLocked
                    ? "Locked parameters stay under your control. Tap a lock to hand it back to AI."
                    : "Tap a lock to freeze that parameter and control it yourself."
            )
            .font(.system(size: 11.5))
            .foregroundStyle(FMTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Manual overrides

    private var manualCard: some View {
        SheetCard(title: "Manual Overrides", symbol: "slider.horizontal.3") {
            VStack(alignment: .leading, spacing: 10) {
                toggleRow(
                    title: "Manual exposure",
                    subtitle: "Lock shutter speed and ISO.",
                    isOn: Binding(
                        get: { viewModel.manualExposureEnabled },
                        set: { viewModel.setManualExposureEnabled($0) }
                    )
                )

                if viewModel.manualExposureEnabled {
                    controlRow(title: "ISO", valueText: "\(Int(viewModel.manualISO.rounded()))") {
                        Slider(
                            value: Binding(
                                get: { Double(viewModel.manualISO) },
                                set: { viewModel.updateManualISO(Float($0)) }
                            ),
                            in: isoRange,
                            step: 10
                        )
                        .tint(FMTheme.accent)
                    }

                    controlRow(
                        title: "Shutter",
                        valueText: ShutterSafety.formatted(viewModel.manualShutterSeconds)
                    ) {
                        Slider(
                            value: Binding(
                                get: { log2(max(viewModel.manualShutterSeconds, 0.0001)) },
                                set: { viewModel.updateManualShutter(pow(2, $0)) }
                            ),
                            in: shutterLogRange
                        )
                        .tint(FMTheme.accent)
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 10) {
                toggleRow(
                    title: "Manual focus",
                    subtitle: "Slide from near to far.",
                    isOn: Binding(
                        get: { viewModel.manualFocusEnabled },
                        set: { viewModel.setManualFocusEnabled($0) }
                    )
                )

                if viewModel.manualFocusEnabled {
                    controlRow(
                        title: "Focus",
                        valueText: String(format: "%.2f", viewModel.manualFocusPosition)
                    ) {
                        HStack(spacing: 8) {
                            Text("Near")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(FMTheme.textTertiary)
                            Slider(
                                value: Binding(
                                    get: { Double(viewModel.manualFocusPosition) },
                                    set: { viewModel.updateManualFocus(Float($0)) }
                                ),
                                in: 0...1
                            )
                            .tint(FMTheme.accent)
                            Text("Far")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(FMTheme.textTertiary)
                        }
                    }
                }
            }

            Divider().overlay(Color.white.opacity(0.08))

            VStack(alignment: .leading, spacing: 10) {
                toggleRow(
                    title: "Manual white balance",
                    subtitle: "Choose a kelvin temperature instead of auto AWB.",
                    isOn: Binding(
                        get: { viewModel.manualWhiteBalanceEnabled },
                        set: { viewModel.setManualWhiteBalanceEnabled($0) }
                    )
                )

                if viewModel.manualWhiteBalanceEnabled {
                    controlRow(
                        title: "Temperature",
                        valueText: "\(Int(viewModel.manualWBTemperature.rounded())) K"
                    ) {
                        Slider(
                            value: Binding(
                                get: { Double(viewModel.manualWBTemperature) },
                                set: { viewModel.updateManualWhiteBalance(Float($0)) }
                            ),
                            in: 3200...8000,
                            step: 100
                        )
                        .tint(FMTheme.accent)
                    }
                }
            }

            if viewModel.manualExposureEnabled || viewModel.manualFocusEnabled || viewModel.manualWhiteBalanceEnabled {
                Button {
                    viewModel.resetManualControls()
                } label: {
                    Label("Return all controls to auto", systemImage: "arrow.uturn.backward")
                        .font(FMTheme.rounded(13, .semibold))
                        .foregroundStyle(FMTheme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: 38)
                        .background(Capsule().fill(FMTheme.accent.opacity(0.10)))
                        .overlay(Capsule().stroke(FMTheme.accent.opacity(0.32), lineWidth: 0.8))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // MARK: - Exposure & zoom

    private var exposureZoomCard: some View {
        SheetCard(title: "Exposure & Zoom", symbol: "camera.aperture") {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Exposure bias")
                        .font(FMTheme.rounded(13.5, .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text(viewModel.exposureReadout)
                        .font(FMTheme.rounded(13, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(viewModel.isAiControllingExposure ? FMTheme.accent : Color.white)
                }

                Slider(
                    value: Binding(
                        get: { clamp(Double(viewModel.hardware.exposureBias), to: exposureRange) },
                        set: { viewModel.setExposureBias(Float($0)) }
                    ),
                    in: exposureRange,
                    step: 0.1
                )
                .tint(FMTheme.accent)
                .disabled(viewModel.isAiControllingExposure || viewModel.manualExposureEnabled)
                .opacity(viewModel.isAiControllingExposure || viewModel.manualExposureEnabled ? 0.55 : 1)

                Text(exposureCaption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FMTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Zoom")
                        .font(FMTheme.rounded(13.5, .semibold))
                        .foregroundStyle(.white.opacity(0.9))
                    Spacer()
                    Text(viewModel.zoomReadout)
                        .font(FMTheme.rounded(13, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(viewModel.isAiControllingZoom ? FMTheme.accent : Color.white)
                }

                Slider(
                    value: Binding(
                        get: { clamp(Double(viewModel.hardware.zoom), to: zoomRange) },
                        set: { viewModel.setManualZoom(CGFloat($0)) }
                    ),
                    in: zoomRange,
                    step: 0.05
                )
                .tint(FMTheme.accent)
                .disabled(viewModel.isAiControllingZoom)
                .opacity(viewModel.isAiControllingZoom ? 0.55 : 1)

                Text(zoomCaption)
                    .font(.system(size: 11.5))
                    .foregroundStyle(FMTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Guides

    private var guidesCard: some View {
        SheetCard(title: "Guides & Overlays", symbol: "viewfinder") {
            toggleRow(
                title: "Rule-of-thirds grid",
                subtitle: "Place subjects on a third line.",
                isOn: overlayBinding(\.showGrid)
            )
            toggleRow(
                title: "Horizon level",
                subtitle: "Live line from the motion sensor.",
                isOn: overlayBinding(\.showHorizon)
            )
            toggleRow(
                title: "Pose plan ghost",
                subtitle: "Dashed skeleton of the suggested or chosen pose.",
                isOn: overlayBinding(\.showPosePlanGuide)
            )
            toggleRow(
                title: "Live pose skeleton",
                subtitle: "Tracked joints and a subtle silhouette on the primary subject.",
                isOn: overlayBinding(\.showPoseGuide)
            )
            toggleRow(
                title: "Subject reticle",
                subtitle: "Lock brackets around the primary face or body.",
                isOn: overlayBinding(\.showReticle)
            )
            toggleRow(
                title: "Composition scan",
                subtitle: "Leading lines, vanishing point, symmetry, open side and natural frames.",
                isOn: overlayBinding(\.showCompositionGuide)
            )
            toggleRow(
                title: "Eye & gaze guide",
                subtitle: "Detected eyes, current look and the best look target for the pose.",
                isOn: overlayBinding(\.showGazeGuide)
            )
            toggleRow(
                title: "Sun & shadow guide",
                subtitle: "Sun/key-light marker and recommended shadow direction.",
                isOn: overlayBinding(\.showSunGuide)
            )
        }
    }

    // MARK: - Capture format

    private var captureCard: some View {
        SheetCard(title: "Capture & Looks", symbol: "camera.fill") {
            toggleRow(
                title: "Apply look on capture",
                subtitle: lookSubtitle,
                isOn: Binding(
                    get: { viewModel.autoGradeEnabled },
                    set: { viewModel.setAutoGradeEnabled($0) }
                )
            )

            HStack(spacing: 8) {
                ForEach(viewModel.availableCaptureFormats) { format in
                    captureFormatButton(for: format)
                }
            }

            Text(
                viewModel.hardware.supportsProRAW
                    ? "HEIF is small and efficient. JPEG is universal. ProRAW saves a DNG for editing."
                    : "ProRAW isn't available on this camera. HEIF is small and efficient; JPEG is universal."
            )
            .font(.system(size: 11.5))
            .foregroundStyle(FMTheme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func captureFormatButton(for format: CaptureFormat) -> some View {
        let isSelected = viewModel.captureFormat == format
        return Button {
            viewModel.setCaptureFormat(format)
        } label: {
            Text(format.displayName)
                .font(FMTheme.rounded(13, .semibold))
                .foregroundStyle(isSelected ? FMTheme.ink : Color.white.opacity(0.9))
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(
                    Capsule().fill(isSelected ? FMTheme.accent : Color.white.opacity(0.07))
                )
                .overlay(
                    Capsule().stroke(Color.white.opacity(isSelected ? 0 : 0.10), lineWidth: 0.6)
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var hardwareFooter: some View {
        HStack(spacing: 8) {
            Image(systemName: "camera.aperture")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FMTheme.accent)
            Text("\(viewModel.hardware.cameraName) · \(viewModel.shutterReadout) · ISO \(Int(viewModel.hardware.iso.rounded()))")
                .font(FMTheme.rounded(11.5, .medium))
                .monospacedDigit()
                .foregroundStyle(FMTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - Captions

    private var exposureCaption: String {
        if viewModel.manualExposureEnabled {
            return "Manual shutter + ISO are active, so EV bias isn't applied."
        }
        if viewModel.isAiControllingExposure {
            return "AI Auto-Tune is setting exposure bias. Lock Exposure above to override."
        }
        if viewModel.autoTuneEnabled && viewModel.locks.exposure {
            return "Exposure is locked for manual control. Drag to set EV."
        }
        return "AI Auto-Tune is off. Drag to set exposure bias."
    }

    private var zoomCaption: String {
        if viewModel.isAiControllingZoom {
            return "AI Auto-Tune is setting zoom. Lock Zoom above, or pinch the viewfinder, to override."
        }
        if viewModel.autoTuneEnabled && viewModel.locks.zoom {
            return "Zoom is locked for manual control. Drag here or pinch the viewfinder."
        }
        return "AI Auto-Tune is off. Drag here or pinch the viewfinder to zoom."
    }

    private var lookSubtitle: String {
        guard let look = viewModel.selectedLook else {
            return "Pick a look in Aesthetic Studio. Saved HEIF/JPEG photos are graded; ProRAW stays raw."
        }
        return "\(look.name) · \(look.recipe.summary). Baked into saved HEIF/JPEG photos; ProRAW stays raw."
    }

    // MARK: - Ranges

    private var isoRange: ClosedRange<Double> {
        let low = Double(viewModel.hardware.minISO)
        let high = max(Double(viewModel.hardware.maxISO), low + 1)
        return low...high
    }

    private var shutterLogRange: ClosedRange<Double> {
        let low = log2(max(viewModel.hardware.minShutterDuration, 0.0001))
        let high = max(log2(max(viewModel.hardware.maxShutterDuration, 0.0002)), low + 0.1)
        return low...high
    }

    private var exposureRange: ClosedRange<Double> {
        let low = Double(max(viewModel.hardware.minExposureBias, -2))
        let high = Double(min(viewModel.hardware.maxExposureBias, 2))
        return low...max(high, low + 0.1)
    }

    private var zoomRange: ClosedRange<Double> {
        let low = Double(viewModel.hardware.minZoom)
        let high = max(min(Double(viewModel.hardware.maxZoom), 8.0), low + 0.1)
        return low...high
    }

    // MARK: - Building blocks

    private func overlayBinding(_ keyPath: WritableKeyPath<OverlayOptions, Bool>) -> Binding<Bool> {
        Binding(
            get: { viewModel.overlayOptions[keyPath: keyPath] },
            set: { viewModel.setOverlayOption(keyPath, to: $0) }
        )
    }

    private func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }

    private func toggleRow(title: String, subtitle: String? = nil, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FMTheme.rounded(14, .semibold))
                    .foregroundStyle(.white)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(FMTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .tint(FMTheme.accent)
        }
    }

    @ViewBuilder
    private func controlRow<Control: View>(
        title: String,
        valueText: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(FMTheme.rounded(12.5, .medium))
                    .foregroundStyle(.white.opacity(0.84))
                Spacer()
                Text(valueText)
                    .font(FMTheme.rounded(12, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(FMTheme.accent)
            }
            control()
        }
    }
}

private struct LockChip: View {
    let title: String
    let symbol: String
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: isLocked ? "lock.fill" : "lock.open")
                    .font(.system(size: 10, weight: .bold))
                Text(title)
                    .font(FMTheme.rounded(12.5, .semibold))
            }
            .foregroundStyle(isLocked ? FMTheme.ink : Color.white.opacity(0.82))
            .frame(maxWidth: .infinity)
            .frame(height: 36)
            .background(Capsule().fill(isLocked ? FMTheme.accent : Color.white.opacity(0.07)))
            .overlay(
                Capsule().stroke(isLocked ? Color.clear : Color.white.opacity(0.12), lineWidth: 0.7)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) lock")
        .accessibilityValue(isLocked ? "Locked" : "Unlocked")
    }
}
