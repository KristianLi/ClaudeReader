import AppKit
import SwiftUI

/// Right sidebar: original sentence, Chinese translation, and (for a single word) its definition.
struct TranslationPanel: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                packNotice
                if let lookup = model.lookup {
                    saveBar
                    content(for: lookup)
                } else {
                    placeholder
                }
                if let doc = model.currentDoc {
                    Divider()
                    SavedListView(docID: doc.id)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(.background)
    }

    @ViewBuilder
    private var packNotice: some View {
        switch model.translator.packStatus {
        case .needsDownload:
            TranslationOnboardingView()
        case .unsupported:
            Banner(systemImage: "xmark.octagon", tint: .red, text: settings.t("translation.unsupported"))
                .clipShape(.rect(cornerRadius: 8))
        case .checking, .installed:
            EmptyView()
        }
    }

    /// Save / Saved toggle for the current lookup, bound to the open doc.
    private var saveBar: some View {
        HStack {
            Spacer()
            Button {
                model.toggleSaveCurrentLookup()
            } label: {
                if model.isCurrentLookupSaved {
                    Label(settings.t("saved.button.saved"), systemImage: "bookmark.fill")
                } else {
                    Label(settings.t("saved.button.save"), systemImage: "bookmark")
                }
            }
            .buttonStyle(.bordered)
            .tint(model.isCurrentLookupSaved ? .accentColor : nil)
            .disabled(!model.canSaveCurrentLookup)
            .keyboardShortcut("s", modifiers: .command)
            .help(model.currentDoc == nil ? settings.t("saved.button.noDoc") : settings.t("saved.button.help"))
        }
    }

    private var placeholder: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(settings.t("panel.placeholder.title"), systemImage: "text.cursor")
                .font(.headline)
            Text(settings.t("panel.placeholder.message"))
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func content(for lookup: Lookup) -> some View {
        if let word = lookup.word {
            PanelSection(title: settings.t("panel.word"), copyText: word) {
                HStack(alignment: .firstTextBaseline) {
                    Text(word)
                        .font(.title2.weight(.semibold))
                        .textSelection(.enabled)
                    Spacer()
                    if ExtensionHost.isEudicInstalled {
                        Button(settings.t("eudic.open")) { model.openInEudic(word) }
                            .controlSize(.small)
                            .help(settings.t("eudic.open.help"))
                    }
                }
            }
        }

        PanelSection(title: settings.t("panel.original"), copyText: lookup.sentence) {
            Text(lookup.sentence)
                .font(.body)
                .textSelection(.enabled)
        }

        PanelSection(title: settings.t("panel.translation"), copyText: translationText(lookup)) {
            translationView(lookup)
        }

        if lookup.word != nil {
            PanelSection(title: settings.t("panel.definition"), copyText: lookup.definition) {
                if let definition = lookup.definition {
                    Text(definition)
                        .font(.callout)
                        .textSelection(.enabled)
                } else {
                    Text(settings.t("panel.definition.none"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private func translationView(_ lookup: Lookup) -> some View {
        switch lookup.translation {
        case .loading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(settings.t("translation.loading")).foregroundStyle(.secondary)
            }
        case .done(let text):
            Text(text)
                .font(.body)
                .textSelection(.enabled)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text(message).foregroundStyle(.red)
                Button(settings.t("translation.retry")) { model.retryTranslation() }
            }
        case .notNeeded:
            Text(settings.t("translation.notNeeded")).foregroundStyle(.secondary)
        case .needsPack:
            Text(settings.t("translation.error.packNotInstalled")).foregroundStyle(.secondary)
        }
    }

    private func translationText(_ lookup: Lookup) -> String? {
        if case .done(let text) = lookup.translation { return text }
        return nil
    }
}

/// A titled block with an optional copy button.
struct PanelSection<Content: View>: View {
    let title: String
    let copyText: String?
    @ViewBuilder let content: Content

    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title.uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let copyText, !copyText.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(copyText, forType: .string)
                    } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help(settings.t("panel.copy"))
                }
            }
            content
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
