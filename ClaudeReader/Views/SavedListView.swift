import AppKit
import SwiftUI

/// "Saved in this doc": words and sentences pinned to the open doc, newest first.
struct SavedListView: View {
    let docID: UUID

    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @AppStorage("panel.savedExpanded") private var expanded = true

    var body: some View {
        let entries = model.library.savedEntries(for: docID)
        DisclosureGroup(isExpanded: $expanded) {
            if entries.isEmpty {
                Text(settings.t("saved.empty"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .padding(.top, 4)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(entries) { entry in
                        SavedRow(entry: entry)
                    }
                }
                .padding(.top, 6)
            }
        } label: {
            Text(settings.t("saved.title", entries.count))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
        }
    }
}

private struct SavedRow: View {
    let entry: SavedEntry

    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @State private var isExpanded = false
    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: entry.word == nil ? "text.quote" : "character.book.closed")
                    .foregroundStyle(.secondary)
                    .font(.caption)
                Text(entry.headline)
                    .font(entry.word == nil ? .callout.weight(.medium) : .body.weight(.semibold))
                    .lineLimit(isExpanded ? nil : 2)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
                if isHovering { actions }
            }
            if let translation = entry.translation {
                Text(translation)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(isExpanded ? nil : 2)
                    .textSelection(.enabled)
            }
            if isExpanded {
                if entry.word != nil {
                    Text(entry.sentence)
                        .font(.callout)
                        .textSelection(.enabled)
                }
                if let definition = entry.definition {
                    Text(definition)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text(entry.createdAt, format: .dateTime.year().month().day().hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(isHovering ? 0.6 : 0.3), in: .rect(cornerRadius: 8))
        .contentShape(.rect)
        .onTapGesture { withAnimation(.snappy(duration: 0.2)) { isExpanded.toggle() } }
        .onHover { isHovering = $0 }
        .contextMenu {
            Button(settings.t("saved.find")) { model.reveal(entry) }
            Button(settings.t("panel.copy")) { copy() }
            Divider()
            Button(settings.t("saved.delete"), role: .destructive) { model.library.deleteEntry(entry.id) }
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            Button { model.reveal(entry) } label: { Image(systemName: "scope") }
                .help(settings.t("saved.find"))
            Button { copy() } label: { Image(systemName: "doc.on.doc") }
                .help(settings.t("panel.copy"))
            Button { model.library.deleteEntry(entry.id) } label: { Image(systemName: "trash") }
                .help(settings.t("saved.delete"))
        }
        .buttonStyle(.borderless)
        .font(.caption)
    }

    private func copy() {
        var lines = [entry.headline]
        if entry.word != nil { lines.append(entry.sentence) }
        if let translation = entry.translation { lines.append(translation) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
