import SwiftUI

struct VideoPreviewCard: View {
    let metadata: VideoMetadata?
    let isLoading: Bool
    let errorMessage: String?
    let platform: VideoPlatform?

    var body: some View {
        Group {
            if isLoading {
                HStack(spacing: 12) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.07))
                        .frame(width: 88, height: 50)
                        .overlay {
                            ProgressView()
                                .controlSize(.small)
                        }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fetching video info…")
                            .font(.subheadline.weight(.medium))
                        if let platform {
                            Label(platform.rawValue, systemImage: platform.symbolName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()
                }
                .padding(10)
                .cardSurface()
            } else if let metadata {
                HStack(alignment: .center, spacing: 12) {
                    thumbnailView(url: metadata.thumbnailURL, platform: metadata.platform)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(metadata.title)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Label(metadata.platform.rawValue, systemImage: metadata.platform.symbolName)
                                .labelStyle(.titleAndIcon)

                            if let uploader = metadata.uploader, !uploader.isEmpty {
                                Text("•")
                                Text(uploader)
                                    .lineLimit(1)
                            }

                            if let duration = metadata.formattedDuration {
                                Text("•")
                                Text(duration)
                                    .monospacedDigit()
                            }

                            if let res = metadata.resolutionLabel {
                                Text(res)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.15), in: Capsule())
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 0)
                }
                .padding(10)
                .cardSurface()
            } else if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "info.circle")
                        .foregroundStyle(.secondary)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .cardSurface()
            }
        }
        .animation(.easeInOut(duration: 0.18), value: isLoading)
        .animation(.easeInOut(duration: 0.18), value: metadata)
    }

    @ViewBuilder
    private func thumbnailView(url: URL?, platform: VideoPlatform) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.08))

            if let url {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Image(systemName: platform.symbolName)
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: platform.symbolName)
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 88, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

extension View {
    func cardSurface() -> some View {
        self
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }
}
