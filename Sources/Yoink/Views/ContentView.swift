import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var viewModel: AppViewModel
    @FocusState private var isURLFieldFocused: Bool
    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DependencyBannerView(viewModel: viewModel)

            urlInputSection

            if viewModel.isFetchingPreview || viewModel.previewMetadata != nil || viewModel.previewError != nil {
                VideoPreviewCard(
                    metadata: viewModel.previewMetadata,
                    isLoading: viewModel.isFetchingPreview,
                    errorMessage: viewModel.previewError,
                    platform: viewModel.detectedPlatform
                )
            }

            controlsRow

            saveLocationRow

            Divider()
                .padding(.top, 2)

            downloadsSection
        }
        .padding(18)
        .frame(minWidth: 530, idealWidth: 610, minHeight: 460, idealHeight: 560)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .padding(8)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.url, .plainText], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.hasCompletedOrFinishedDownloads {
                    Button {
                        viewModel.clearFinishedDownloads()
                    } label: {
                        Label("Clear Finished", systemImage: "clear")
                    }
                    .help("Clear finished downloads")
                }

                Button {
                    viewModel.revealOutputDirectory()
                } label: {
                    Label("Open Downloads Folder", systemImage: "folder")
                }
                .help("Open save folder in Finder")

                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Open Settings")
            }
        }
        .onAppear {
            isURLFieldFocused = true
        }
        .alert(
            "Unable to Download",
            isPresented: Binding(
                get: { viewModel.alertMessage != nil },
                set: { if !$0 { viewModel.alertMessage = nil } }
            ),
            actions: { Button("OK", role: .cancel) {} },
            message: { Text(viewModel.alertMessage ?? "") }
        )
    }

    // MARK: - Sections

    private var urlInputSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                HStack(spacing: 8) {
                    Image(systemName: viewModel.detectedPlatform?.symbolName ?? "link")
                        .foregroundStyle(viewModel.detectedPlatform != nil ? Color.accentColor : .secondary)
                        .frame(width: 16)
                        .accessibilityHidden(true)

                    TextField("Paste a YouTube, TikTok, Instagram, or video link…", text: $viewModel.urlInput)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .focused($isURLFieldFocused)
                        .onSubmit {
                            if viewModel.canDownload {
                                viewModel.startDownload()
                            }
                        }
                        .accessibilityLabel("Video URL")

                    if !viewModel.urlInput.isEmpty {
                        Button {
                            viewModel.clearURL()
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.borderless)
                        .help("Clear link")
                        .accessibilityLabel("Clear link")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            isURLFieldFocused ? Color.accentColor : Color.primary.opacity(0.14),
                            lineWidth: isURLFieldFocused ? 1.5 : 1
                        )
                )

                Button {
                    viewModel.pasteFromClipboard()
                } label: {
                    Label("Paste", systemImage: "doc.on.clipboard")
                }
                .controlSize(.large)
                .help("Paste link from clipboard")
            }

            if !viewModel.urlInput.isEmpty && viewModel.normalizedURL == nil {
                Text("Enter a valid video link starting with https:// or a supported site domain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)
            }
        }
    }

    private var controlsRow: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Text("Quality")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                Picker("Quality", selection: $viewModel.selectedQuality) {
                    ForEach(VideoQuality.allCases) { quality in
                        Text(quality.label).tag(quality)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 130)
                .accessibilityLabel("Video Quality")
            }

            HStack(spacing: 6) {
                Text("Format")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if viewModel.selectedQuality.isAudioOnly {
                    Picker("Format", selection: $viewModel.selectedAudioFormat) {
                        ForEach(AudioFormat.allCases) { format in
                            Text(format.label).tag(format)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 165)
                    .accessibilityLabel("Audio Format")
                } else {
                    Picker("Format", selection: $viewModel.selectedContainer) {
                        ForEach(VideoContainer.allCases) { format in
                            Text(format.label).tag(format)
                        }
                    }
                    .labelsHidden()
                    .frame(minWidth: 145)
                    .accessibilityLabel("Video Format")
                }
            }

            Spacer(minLength: 8)

            Button {
                viewModel.startDownload()
            } label: {
                Label("Download", systemImage: "arrow.down.circle.fill")
                    .font(.body.weight(.semibold))
                    .padding(.horizontal, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.return, modifiers: .command)
            .disabled(!viewModel.canDownload)
            .help(viewModel.canDownload ? (viewModel.selectedQuality.isAudioOnly ? "Download audio (⌘↩)" : "Download video (⌘↩)") : "Paste a valid video link first")
        }
    }

    private var saveLocationRow: some View {
        HStack(spacing: 8) {
            Image(systemName: "folder.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)

            Text("Save to:")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(viewModel.abbreviatedOutputPath)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(viewModel.outputDirectory.path)

            Spacer()

            Button("Choose…") {
                viewModel.chooseOutputDirectory()
            }
            .controlSize(.small)
            .keyboardShortcut("o", modifiers: .command)
            .help("Choose download folder (⌘O)")
        }
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private var downloadsSection: some View {
        if viewModel.downloads.isEmpty {
            VStack {
                Spacer(minLength: 16)
                ContentUnavailableView {
                    Label("No Downloads Yet", systemImage: "arrow.down.circle")
                } description: {
                    Text("Paste or drop a link from YouTube, TikTok, Instagram, X, Reddit, Vimeo, and more to download in high quality.")
                } actions: {
                    Button {
                        viewModel.pasteFromClipboard()
                    } label: {
                        Label("Paste Link from Clipboard", systemImage: "doc.on.clipboard")
                    }
                    .controlSize(.regular)
                }
                Spacer(minLength: 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Downloads")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Text("\(viewModel.downloads.count)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                        .foregroundStyle(.secondary)

                    Spacer()
                }

                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(viewModel.downloads) { item in
                            DownloadRowView(
                                item: item,
                                onCancel: { viewModel.cancelDownload(item) },
                                onRetry: { viewModel.retryDownload(item) },
                                onReveal: { viewModel.revealInFinder(item) },
                                onOpen: { viewModel.openFile(item) },
                                onRemove: { viewModel.removeDownload(item) }
                            )
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
        }
    }

    // MARK: - Drag & Drop

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                    let string: String?
                    if let url = item as? URL {
                        string = url.absoluteString
                    } else if let data = item as? Data, let url = URL(dataRepresentation: data, relativeTo: nil) {
                        string = url.absoluteString
                    } else if let text = item as? String {
                        string = text
                    } else {
                        string = nil
                    }
                    if let string {
                        Task { @MainActor in
                            viewModel.handleDroppedString(string)
                        }
                    }
                }
                return true
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                provider.loadObject(ofClass: NSString.self) { object, _ in
                    if let nsString = object as? NSString {
                        Task { @MainActor in
                            viewModel.handleDroppedString(nsString as String)
                        }
                    }
                }
                return true
            }
        }
        return false
    }
}
