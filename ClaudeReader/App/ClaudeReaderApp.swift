import SwiftUI

@main
struct ClaudeReaderApp: App {
    @State private var model = ReaderModel.shared
    @State private var settings = AppSettings.shared

    var body: some Scene {
        Window("ClaudeReader", id: "main") {
            MainView()
                .environment(model)
                .environment(settings)
                .environment(\.locale, settings.language.locale)
                .frame(minWidth: 820, minHeight: 520)
        }
        .defaultSize(width: 1400, height: 900)
        .commands {
            ReaderCommands(model: model, settings: settings)
        }

        Settings {
            SettingsView()
                .environment(model)
                .environment(settings)
                .environment(\.locale, settings.language.locale)
        }
    }
}

struct ReaderCommands: Commands {
    let model: ReaderModel
    let settings: AppSettings

    var body: some Commands {
        CommandGroup(after: .newItem) {
            Button(settings.t("command.openLink")) { model.focusLinkFieldToken += 1 }
                .keyboardShortcut("l", modifiers: .command)
            Button(settings.t("markdown.open.menu")) { model.chooseMarkdownFiles() }
                .keyboardShortcut("o", modifiers: .command)
            Button(settings.t("sidebar.import")) { model.startImport() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button(settings.t("sidebar.newFolder")) { model.newFolderToken += 1 }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
        CommandMenu(settings.t("menu.document")) {
            Button(settings.t("command.reload")) { model.web.reload() }
                .keyboardShortcut("r", modifiers: .command)
            Button(settings.t("command.back")) { model.web.goBack() }
                .keyboardShortcut("[", modifiers: .command)
            Button(settings.t("command.forward")) { model.web.goForward() }
                .keyboardShortcut("]", modifiers: .command)
            Divider()
            Button(settings.t("account.login")) { model.web.openLogin() }
        }
    }
}
