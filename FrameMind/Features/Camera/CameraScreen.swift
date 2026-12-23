import AVFoundation
import SwiftUI

/// Full-screen camera experience: live preview, AI guides, single coaching tip, style
/// pills, Auto-Tune controls, shutter and the two control sheets.
struct CameraScreen: View {
    let viewModel: CameraViewModel
    @Environment(\.scenePhase) private var scenePhase

    @State private var showAestheticSheet = false
    @State private var showProSheet = false
    @State private var showLearnedSheet = false
    @State private var pinchBaseZoom: CGFloat?

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if viewModel.cameraStatus.showsPreview {
                previewLayer

                ViewfinderOverlayView(
                    snapshot: viewModel.snapshot,
                    options: viewModel.overlayOptions,
                    motion: viewModel.motion.snapshot,
                    tapFocusPoint: viewModel.tapFocusPoint,
                    selectedPose: viewModel.selectedPosePlan,
                    gaze: viewModel.gazeInsight,
                    sun: viewModel.sunInsight
                )
                .ignoresSafeArea()
                .allowsHitTesting(false)

                scrims
                hud

                if viewModel.cameraStatus == .preparing {
                    PreparingView()
                }
            } else {
                PermissionGateView(viewModel: viewModel)
            }

            // Capture flash (brief white fade on a successful shot).
            Color.white
                .opacity(viewModel.flashOpacity)
                .ignoresSafeArea()
                .allowsHitTesting(false)
        }
        .background(Color.black.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .statusBarHidden(true)
        .task {
            await viewModel.bootstrap()
        }
        .onChange(of: scenePhase) { _, newPhase in
            viewModel.handleScenePhase(newPhase)
        }
        .sheet(isPresented: $showAestheticSheet) {
            AestheticStudioSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(FMTheme.ink)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showProSheet) {
            ProControlsSheet(viewModel: viewModel)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationCornerRadius(28)
                .presentationBackground(FMTheme.ink)
                .preferredColorScheme(.dark)
        }
        .sheet(isPresented: $showLearnedSheet) {
            LearnedStyleSheet(
                repository: viewModel.repository,
                onReset: { viewModel.learnedDataDidReset() }
            )
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
            .presentationCornerRadius(28)
            .presentationBackground(FMTheme.ink)
            .preferredColorScheme(.dark)
        }
    }

    // MARK: - Preview & gestures

    private var previewLayer: some View {
        CameraPreviewView(manager: viewModel.manager)
            .ignoresSafeArea()
            .contentShape(Rectangle())
            .gesture(
                SpatialTapGesture()
                    .onEnded { value in
                        viewModel.handleTapToFocus(at: value.location)
                    }
            )
            .simultaneousGesture(
                MagnifyGesture(minimumScaleDelta: 0.02)
                    .onChanged { value in
                        if pinchBaseZoom == nil {
                            pinchBaseZoom = viewModel.hardware.zoom
                            viewModel.beginZoomGesture()
                        }
                        if let base = pinchBaseZoom {
                            viewModel.handlePinch(magnification: value.magnification, baseZoom: base)
                        }
                    }
                    .onEnded { _ in
                        pinchBaseZoom = nil
                    }
            )
    }

    // MARK: - Legibility scrims

    private var scrims: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [Color.black.opacity(0.64), Color.black.opacity(0.0)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 190)

            Spacer(minLength: 0)

            LinearGradient(
                colors: [Color.black.opacity(0.0), Color.black.opacity(0.90)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 440)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    // MARK: - HUD

    private var hud: some View {
        GeometryReader { proxy in
            let landscapeCompact = proxy.size.height < 500
            Group {
                if landscapeCompact {
                    landscapeHUD
                } else {
                    portraitHUD
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .animation(.spring(response: 0.36, dampingFraction: 0.86), value: viewModel.feedback?.id)
            .animation(.easeInOut(duration: 0.24), value: viewModel.toast?.id)
        }
    }

    private var portraitHUD: some View {
        VStack(spacing: 0) {
            topBar

            alertStack

            Spacer(minLength: 0)

            CoachTipView(tip: viewModel.coachTip)
                .padding(.horizontal, 24)
                .padding(.bottom, 14)

            if !viewModel.styleSuggestions.isEmpty {
                styleSelector
                    .padding(.bottom, 12)
            }

            AutoTuneStripView(viewModel: viewModel, openPro: { showProSheet = true })
                .padding(.horizontal, 16)
                .padding(.bottom, 12)

            BottomControlsView(viewModel: viewModel)
                .padding(.horizontal, 26)
                .padding(.bottom, 8)
        }
    }

    private var landscapeHUD: some View {
        VStack(spacing: 6) {
            topBar

            alertStack

            Spacer(minLength: 4)

            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 8) {
                    CoachTipView(tip: viewModel.coachTip)

                    if !viewModel.styleSuggestions.isEmpty {
                        styleSelector
                    }

                    AutoTuneStripView(viewModel: viewModel, openPro: { showProSheet = true })
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                BottomControlsView(viewModel: viewModel, compact: true)
                    .frame(width: 228)
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 6)
        }
    }

    private var topBar: some View {
        TopBarView(
            viewModel: viewModel,
            openAesthetic: { showAestheticSheet = true },
            openPro: { showProSheet = true },
            openLearned: { showLearnedSheet = true }
        )
    }

    private var styleSelector: some View {
        StyleSelectorView(
            suggestions: viewModel.styleSuggestions,
            selectedStyle: viewModel.selectedStyle,
            headline: viewModel.styleHeadline,
            onSelect: { style in viewModel.selectStyle(style) }
        )
    }

    @ViewBuilder
    private var alertStack: some View {
        if let feedback = viewModel.feedback {
            PostShotFeedbackPill(
                feedback: feedback,
                style: feedback.style,
                onLike: { viewModel.respondToFeedback(liked: true) },
                onDislike: { viewModel.respondToFeedback(liked: false) },
                onDismiss: { viewModel.dismissFeedback() }
            )
            .transition(.move(edge: .top).combined(with: .opacity))
        } else if let toast = viewModel.toast {
            ToastPill(toast: toast)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

private struct PreparingView: View {
    var body: some View {
        ZStack {
            Color.black.opacity(0.62).ignoresSafeArea()

            VStack(spacing: 14) {
                ZStack {
                    Circle()
                        .fill(FMTheme.accent.opacity(0.14))
                        .frame(width: 64, height: 64)
                    ProgressView()
                        .controlSize(.large)
                        .tint(FMTheme.accent)
                }

                Text("Warming up the viewfinder")
                    .font(FMTheme.rounded(17, .bold))
                    .foregroundStyle(.white)

                Text("Configuring camera hardware…")
                    .font(.system(size: 13))
                    .foregroundStyle(FMTheme.textSecondary)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 26)
            .background(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .fill(Color.black.opacity(0.55))
            )
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .stroke(FMTheme.hairline, lineWidth: 0.8)
            )
        }
    }
}
