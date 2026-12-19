import SwiftUI

struct DownloadRowView: View {
    let item: DownloadItem
    let onCancel: () -> Void
    let onRetry: () -> Void
    let onReveal: () -> Void
    let onOpen: () -> Void
    let onRemove: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            thumbnail

            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    statusBadge
                }

                if item.state == .downloading || item.state == .preparing || item.state == .processing {
                    Group {
                        if item.state == .downloading && item.progress > 0 {
                            ProgressView(value: item.progress)
                        } else {
                            ProgressView()
                                .progressViewStyle(.linear)
                        }
                    }
                    .controlSize(.small)
                    .tint(.accentColor)
                }

                metadataLine
            }

            actionButtons
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isHovering ? Color.primary.opacity(0.04) : Color(nsColor: .controlBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
        .onHover { hovering in
            isHovering = hovering
        }
        .contextMenu {
            if item.state == .completed {
                Button(item.quality.isAudioOnly ? "Open Audio" : "Open Video", action: onOpen)
                Button("Reveal in Finder", action: onReveal)
                Divider()
            }
            if item.state.isActive {
                Button("Cancel Download", action: onCancel)
            } else {
                Button("Download Again", action: onRetry)
                Divider()
                Button("Remove from List", role: .destructive, action: onRemove)
            }
        }
    }

    private var thumbnail: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.07))

            if let url = item.thumbnailURL {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    default:
                        Image(systemName: item.platform.symbolName)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Image(systemName: item.platform.symbolName)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 68, height: 40)
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch item.state {
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .accessibilityLabel("Completed")
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .accessibilityLabel("Failed")
        case .cancelled:
            Text("Cancelled")
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        case .downloading:
            Text("\(Int((item.progress * 100).rounded()))%")
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        case .queued, .preparing, .processing:
            EmptyView()
        }
    }

    private var metadataLine: some View {
        HStack(spacing: 6) {
            Text(formatSummary)
                .font(.caption2.weight(.medium))
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Color.primary.opacity(0.07), in: Capsule())

            switch item.state {
            case .downloading:
                Text(downloadingDetail)
                    .monospacedDigit()
                    .lineLimit(1)
            case .preparing, .queued, .processing:
                Text(item.state.statusText)
                    .lineLimit(1)
            case .completed:
                Text(item.outputFileURL?.lastPathComponent ?? item.totalSize ?? "Saved to \(item.outputDirectory.lastPathComponent)")
                    .lineLimit(1)
            case .cancelled:
                Text("Stopped before finishing")
                    .lineLimit(1)
            case .failed(let message):
                Text(message)
                    .foregroundStyle(.red)
                    .lineLimit(2)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    private var formatSummary: String {
        if item.quality.isAudioOnly {
            return item.audioFormat.shortLabel
        }
        return "\(item.quality.shortLabel) • \(item.container.shortLabel)"
    }

    private var downloadingDetail: String {
        var parts: [String] = []
        if let totalSize = item.totalSize { parts.append(totalSize) }
        if let speed = item.speed { parts.append(speed) }
        if let eta = item.eta { parts.append("ETA \(eta)") }
        return parts.isEmpty ? "Downloading…" : parts.joined(separator: " • ")
    }

    private var actionButtons: some View {
        HStack(spacing: 4) {
            if item.state.isActive {
                Button(action: onCancel) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Cancel Download")
                .accessibilityLabel("Cancel Download")
            } else if item.state == .completed {
                Button(action: onOpen) {
                    Image(systemName: "play.circle")
                        .font(.body)
                }
                .buttonStyle(.borderless)
                .help(item.quality.isAudioOnly ? "Open Audio" : "Open Video")
                .accessibilityLabel(item.quality.isAudioOnly ? "Open Audio" : "Open Video")

                Button(action: onReveal) {
                    Image(systemName: "folder")
                        .font(.body)
                }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")
                .accessibilityLabel("Reveal in Finder")
            } else {
                Button(action: onRetry) {
                    Image(systemName: "arrow.clockwise")
                        .font(.body)
                }
                .buttonStyle(.borderless)
                .help("Retry Download")
                .accessibilityLabel("Retry Download")

                Button(action: onRemove) {
                    Image(systemName: "trash")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Remove from List")
                .accessibilityLabel("Remove from List")
            }
        }
    }
}
