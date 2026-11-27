import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @AppStorage("eudicLookupStyle") private var eudicLookupStyle = "dict"

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section(settings.t("settings.language")) {
                Picker(settings.t("settings.language.label"), selection: $settings.language) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.nativeName).tag(language)
                    }
                }
                .pickerStyle(.radioGroup)
                Text(settings.t("settings.language.note"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(settings.t("settings.translation")) {
                LabeledContent(settings.t("settings.translation.pack")) {
                    Text(statusText).foregroundStyle(statusColor)
                }
                if model.translator.packStatus == .needsDownload {
                    TranslationOnboardingView()
                }
                Button(settings.t("onboarding.recheck")) {
                    Task { await model.translator.refreshStatus() }
                }
            }

            if ExtensionHost.isEudicInstalled {
                Section(settings.t("settings.eudic")) {
                    Toggle(settings.t("settings.eudic.extension"), isOn: Binding(
                        get: { model.isEudicExtensionEnabled && model.extensions.status != .disabled },
                        set: { model.setEudicExtensionEnabled($0) }
                    ))
                    LabeledContent(settings.t("settings.eudic.status")) {
                        Text(extensionStatusText).foregroundStyle(.secondary)
                    }
                    Text(settings.t("settings.eudic.extension.note"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(settings.t("account.eudicLogin")) { model.openEudicLogin() }
                        if let options = model.extensions.optionsPageURL {
                            Button(settings.t("settings.eudic.options")) { model.extensions.openWindow(url: options) }
                        }
                    }
                    Picker(settings.t("settings.eudic.lookupStyle"), selection: $eudicLookupStyle) {
                        Text(settings.t("settings.eudic.lookupStyle.main")).tag("dict")
                        Text(settings.t("settings.eudic.lookupStyle.popup")).tag("lp-dict")
                    }
                }
            }

            Section(settings.t("settings.dictionary")) {
                Text(settings.t("settings.dictionary.hint"))
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                Button(settings.t("settings.dictionary.open")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Dictionary.app"))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var statusText: String {
        switch model.translator.packStatus {
        case .checking: settings.t("settings.translation.status.checking")
        case .installed: settings.t("settings.translation.status.installed")
        case .needsDownload: settings.t("settings.translation.status.needsDownload")
        case .unsupported: settings.t("settings.translation.status.unsupported")
        }
    }

    private var extensionStatusText: String {
        switch model.extensions.status {
        case .disabled: settings.t("settings.eudic.status.disabled")
        case .notInstalled: settings.t("settings.eudic.status.notInstalled")
        case .loading: settings.t("settings.eudic.status.loading")
        case .loaded: settings.t("settings.eudic.status.loaded")
        case .failed(let message): settings.t("settings.eudic.status.failed", message)
        }
    }

    private var statusColor: Color {
        switch model.translator.packStatus {
        case .installed: .green
        case .needsDownload: .orange
        case .unsupported: .red
        case .checking: .secondary
        }
    }
}
