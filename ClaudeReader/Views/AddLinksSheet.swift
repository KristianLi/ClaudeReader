import SwiftUI

/// Paste any text containing Claude Doc links; every link found is added.
struct AddLinksSheet: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""

    private var ids: [String] { LinkParser.artifactIDs(in: text) }

    private var newURLs: [URL] {
        ids.map(LinkParser.canonicalURL(forArtifactID:)).filter { !model.library.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(settings.t("addLinks.title")).font(.title3.weight(.semibold))
            Text(settings.t("addLinks.message"))
                .font(.callout)
                .foregroundStyle(.secondary)
            TextEditor(text: $text)
                .font(.body.monospaced())
                .frame(minHeight: 180)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(.quaternary))
            HStack {
                Text(summary)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(settings.t("common.cancel"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(settings.t("addLinks.add")) {
                    model.library.addDocs(newURLs.map { (url: $0, title: "") })
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(newURLs.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    private var summary: String {
        let total = ids.count
        let new = newURLs.count
        return settings.t("addLinks.summary", new, total - new)
    }
}
