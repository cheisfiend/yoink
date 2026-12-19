import SwiftUI

struct SettingsView: View {
    @ObservedObject var viewModel: AppViewModel

    private let browsers = ["safari", "chrome", "firefox", "brave", "edge", "arc"]

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            toolsTab
                .tabItem {
                    Label("Tools", systemImage: "wrench.and.screwdriver")
                }
        }
        .frame(width: 480, height: 420)
    }

    private var generalTab: some View {
        Form {
            Section("Defaults") {
                LabeledContent("Save Location") {
                    HStack(spacing: 8) {
                        Text(viewModel.abbreviatedOutputPath)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button("Choose…") {
                            viewModel.chooseOutputDirectory()
                        }
                    }
                }

                Picker("Quality", selection: $viewModel.selectedQuality) {
                    ForEach(VideoQuality.allCases) { quality in
                        Text(quality.label).tag(quality)
                    }
                }

                Picker("Video Format", selection: $viewModel.selectedContainer) {
                    ForEach(VideoContainer.allCases) { container in
                        Text(container.label).tag(container)
                    }
                }

                Picker("Audio Format", selection: $viewModel.selectedAudioFormat) {
                    ForEach(AudioFormat.allCases) { format in
                        Text(format.label).tag(format)
                    }
                }
            }

            Section("Behavior") {
                Toggle("Fetch video preview automatically", isOn: $viewModel.autoFetchPreview)
                Toggle("Embed metadata (title & artist)", isOn: $viewModel.embedMetadata)
                Toggle("Embed thumbnail cover art", isOn: $viewModel.embedThumbnail)
                Toggle("Download English subtitles when available", isOn: $viewModel.downloadSubtitles)
            }

            Section("Private or Age-Restricted Videos") {
                Toggle("Use cookies from browser", isOn: $viewModel.useBrowserCookies)
                if viewModel.useBrowserCookies {
                    Picker("Browser", selection: $viewModel.browserName) {
                        ForEach(browsers, id: \.self) { browser in
                            Text(browser.capitalized).tag(browser)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var toolsTab: some View {
        Form {
            Section("Download Engine") {
                toolRow(
                    name: "yt-dlp",
                    path: viewModel.tools.ytDlp?.path,
                    version: viewModel.ytDlpVersion,
                    formula: "yt-dlp",
                    canUpdate: viewModel.tools.hasYtDlp
                )

                toolRow(
                    name: "ffmpeg",
                    path: viewModel.tools.ffmpeg?.path,
                    version: viewModel.ffmpegVersion,
                    formula: "ffmpeg",
                    canUpdate: false
                )

                LabeledContent("JavaScript Runtime") {
                    if let js = viewModel.tools.jsRuntime {
                        Label(js.lastPathComponent, systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    } else {
                        Text("Not found (optional)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let message = viewModel.dependencyStatusMessage {
                Section("Status") {
                    HStack {
                        if viewModel.isInstallingDependency {
                            ProgressView()
                                .controlSize(.small)
                        }
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section {
                HStack {
                    Button("Rescan System Paths") {
                        viewModel.refreshTools()
                    }
                    Spacer()
                    if !viewModel.customYtDlpPath.isEmpty || !viewModel.customFFmpegPath.isEmpty {
                        Button("Reset Custom Paths") {
                            viewModel.customYtDlpPath = ""
                            viewModel.customFFmpegPath = ""
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    @ViewBuilder
    private func toolRow(
        name: String,
        path: String?,
        version: String?,
        formula: String,
        canUpdate: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(name)
                    .font(.body.weight(.medium))

                if let version {
                    Text(version)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if path != nil {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityLabel("\(name) installed")
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .accessibilityLabel("\(name) missing")
                }
            }

            HStack(spacing: 8) {
                Text(path ?? "Not found")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                if path == nil && viewModel.tools.hasBrew {
                    Button("Install") {
                        viewModel.installWithHomebrew(formula: formula)
                    }
                    .controlSize(.small)
                    .disabled(viewModel.isInstallingDependency)
                }

                if canUpdate {
                    Button("Update") {
                        viewModel.updateYtDlp()
                    }
                    .controlSize(.small)
                    .disabled(viewModel.isInstallingDependency)
                }

                Button("Locate…") {
                    viewModel.locateCustomBinary(for: name)
                }
                .controlSize(.small)
            }
        }
    }
}
