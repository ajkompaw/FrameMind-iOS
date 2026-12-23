import SwiftUI

/// Onboarding / permission screen shown until the capture session is ready.
struct PermissionGateView: View {
    let viewModel: CameraViewModel

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                FMTheme.ink.ignoresSafeArea()

                RadialGradient(
                    colors: [FMTheme.accent.opacity(0.16), Color.clear],
                    center: .topTrailing,
                    startRadius: 12,
                    endRadius: 460
                )
                .ignoresSafeArea()

                RadialGradient(
                    colors: [FMTheme.sky.opacity(0.07), Color.clear],
                    center: .bottomLeading,
                    startRadius: 12,
                    endRadius: 380
                )
                .ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(spacing: 0) {
                        Spacer(minLength: 24)

                        AppLogoBadge(size: 84)

                        Text("FrameMind")
                            .font(FMTheme.rounded(38, .heavy))
                            .foregroundStyle(.white)
                            .padding(.top, 18)

                        Text("Your pocket photography coach.")
                            .font(FMTheme.rounded(17, .medium))
                            .foregroundStyle(.white.opacity(0.74))
                            .padding(.top, 4)

                        Text("ON-DEVICE AI  ·  REAL-TIME COACHING  ·  PRIVATE BY DESIGN")
                            .font(FMTheme.rounded(9.5, .bold))
                            .tracking(1.15)
                            .foregroundStyle(FMTheme.accent.opacity(0.9))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                            .padding(.top, 10)

                        VStack(spacing: 10) {
                            FeatureRow(
                                symbol: "viewfinder",
                                title: "Reads the scene",
                                detail: "Apple Vision finds faces, body pose, framing and light — all on this iPhone."
                            )
                            FeatureRow(
                                symbol: "camera.aperture",
                                title: "Tunes the camera",
                                detail: "Suggests a style, then smoothly adjusts zoom, exposure bias and focus point."
                            )
                            FeatureRow(
                                symbol: "hand.thumbsup.fill",
                                title: "Learns your look",
                                detail: "A local SwiftData profile remembers liked looks. No account, no cloud, no tracking."
                            )
                        }
                        .padding(.horizontal, 22)
                        .padding(.top, 26)

                        Spacer(minLength: 20)

                        gateControls
                            .padding(.bottom, 6)

                        Spacer(minLength: 10)

                        HStack(spacing: 6) {
                            Image(systemName: "lock.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text("Camera, motion and photo data never leave your device.")
                                .font(.system(size: 11, weight: .medium))
                        }
                        .foregroundStyle(FMTheme.textTertiary)
                        .padding(.horizontal, 24)
                        .multilineTextAlignment(.center)
                        .padding(.bottom, 10)
                    }
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: proxy.size.height)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var gateControls: some View {
        switch viewModel.cameraStatus {
        case .idle, .requestingPermission:
            VStack(spacing: 12) {
                Button {
                    Task { await viewModel.enableCameraTapped() }
                } label: {
                    HStack(spacing: 8) {
                        if viewModel.cameraStatus == .requestingPermission {
                            ProgressView()
                                .controlSize(.small)
                                .tint(FMTheme.ink)
                        } else {
                            Image(systemName: "camera.fill")
                        }
                        Text(viewModel.cameraStatus == .requestingPermission ? "Requesting access…" : "Enable Camera")
                    }
                }
                .buttonStyle(AccentPillButtonStyle(isEnabled: viewModel.cameraStatus != .requestingPermission))
                .disabled(viewModel.cameraStatus == .requestingPermission)
                .padding(.horizontal, 28)

                Text("Camera access is only used for the live viewfinder and on-device analysis. Photos are saved only when you tap the shutter.")
                    .font(.system(size: 12))
                    .foregroundStyle(FMTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)
            }

        case .denied, .restricted:
            VStack(spacing: 12) {
                Text(viewModel.cameraStatus == .denied ? "Camera access is off" : "Camera is restricted")
                    .font(FMTheme.rounded(18, .bold))
                    .foregroundStyle(.white)

                Text(
                    viewModel.cameraStatus == .denied
                        ? "Open Settings → FrameMind and allow Camera to start shooting."
                        : "Camera access is restricted by device policy, so the live viewfinder can't start."
                )
                .font(.system(size: 13))
                .foregroundStyle(FMTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)

                if viewModel.cameraStatus == .denied {
                    Button("Open Settings") {
                        viewModel.openSystemSettings()
                    }
                    .buttonStyle(AccentPillButtonStyle())
                    .padding(.horizontal, 28)
                    .padding(.top, 4)
                }
            }

        case .failed(let message):
            VStack(spacing: 12) {
                Text("Camera couldn't start")
                    .font(FMTheme.rounded(18, .bold))
                    .foregroundStyle(.white)

                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(FMTheme.textSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 34)

                Button("Try Again") {
                    Task { await viewModel.retryCamera() }
                }
                .buttonStyle(AccentPillButtonStyle())
                .padding(.horizontal, 28)
                .padding(.top, 4)
            }

        case .preparing, .running:
            EmptyView()
        }
    }
}

private struct FeatureRow: View {
    let symbol: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(FMTheme.accent.opacity(0.12))
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FMTheme.accent)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(FMTheme.rounded(14.5, .semibold))
                    .foregroundStyle(.white)
                Text(detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(FMTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.white.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(FMTheme.hairline, lineWidth: 0.7)
        )
    }
}
