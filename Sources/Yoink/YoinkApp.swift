import AppKit
import SwiftUI

@main
struct YoinkApp: App {
    @StateObject private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("Yoink!") {
            ContentView(viewModel: viewModel)
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified)
        .defaultSize(width: 610, height: 560)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Paste Video Link") {
                    viewModel.pasteFromClipboard()
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])

                Button("Choose Download Folder…") {
                    viewModel.chooseOutputDirectory()
                }
                .keyboardShortcut("o", modifiers: .command)
            }

            CommandGroup(after: .newItem) {
                Divider()
                Button("Start Download") {
                    viewModel.startDownload()
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!viewModel.canDownload)

                Button("Clear Finished Downloads") {
                    viewModel.clearFinishedDownloads()
                }
                .disabled(!viewModel.hasCompletedOrFinishedDownloads)
            }

            CommandGroup(after: .help) {
                Button("Open Downloads Folder") {
                    viewModel.revealOutputDirectory()
                }
            }
        }

        Settings {
            SettingsView(viewModel: viewModel)
        }
    }
}
