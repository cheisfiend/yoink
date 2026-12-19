import SwiftUI

struct DependencyBannerView: View {
    @ObservedObject var viewModel: AppViewModel

    var body: some View {
        if !viewModel.tools.hasYtDlp {
            bannerCard(
                icon: "exclamationmark.triangle.fill",
                tint: .orange,
                title: "yt-dlp is needed to download videos",
                subtitle: viewModel.isInstallingDependency
                    ? (viewModel.dependencyLog.isEmpty ? "Installing via Homebrew…" : viewModel.dependencyLog)
                    : (viewModel.dependencyStatusMessage ?? "Install yt-dlp once with Homebrew, or locate an existing binary."),
                formula: "yt-dlp",
                binaryName: "yt-dlp"
            )
        } else if !viewModel.tools.hasFFmpeg {
            bannerCard(
                icon: "info.circle.fill",
                tint: .blue,
                title: "ffmpeg not found (optional)",
                subtitle: viewModel.isInstallingDependency
                    ? (viewModel.dependencyLog.isEmpty ? "Installing ffmpeg via Homebrew…" : viewModel.dependencyLog)
                    : "Install ffmpeg to merge highest-quality 4K/HD video and audio into MP4.",
                formula: "ffmpeg",
                binaryName: "ffmpeg"
            )
        }
    }

    @ViewBuilder
    private func bannerCard(
        icon: String,
        tint: Color,
        title: String,
        subtitle: String,
        formula: String,
        binaryName: String
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            if viewModel.isInstallingDependency {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Installing \(formula)")
            } else {
                HStack(spacing: 6) {
                    if viewModel.tools.hasBrew {
                        Button("Install") {
                            viewModel.installWithHomebrew(formula: formula)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    } else {
                        Button("Copy Command") {
                            viewModel.copyCommand("brew install \(formula)")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                    Button("Locate…") {
                        viewModel.locateCustomBinary(for: binaryName)
                    }
                    .controlSize(.small)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(tint.opacity(0.22), lineWidth: 1)
        )
    }
}
