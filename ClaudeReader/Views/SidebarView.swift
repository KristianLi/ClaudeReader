import AppKit
import SwiftUI

/// Left column: the doc library. Drag to reorder; right-click to rename,
/// copy the link, open in the browser, or delete.
struct SidebarView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    @State private var renaming: DocItem?
    @State private var renameText = ""
    @State private var deleting: DocItem?
    @State private var showAddLinks = false
    @State private var showImport = false

    var body: some View {
        List {
            Section(settings.t("sidebar.section.library")) {
                if model.library.docs.isEmpty {
                    Text(settings.t("sidebar.empty"))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                ForEach(model.library.docs) { doc in
                    row(for: doc)
                        .contentShape(.rect)
                        // Open on click rather than via List selection, which SwiftUI
                        // can also change on its own when rows update.
                        .onTapGesture { if doc.id != model.currentDoc?.id { model.open(doc) } }
                        .listRowBackground(
                            doc.id == model.currentDoc?.id
                                ? RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.18)).padding(.horizontal, 6)
                                : nil
                        )
                        .contextMenu { contextMenu(for: doc) }
                }
                .onMove { source, destination in
                    model.library.moveDocs(from: source, to: destination)
                }
            }
        }
        .listStyle(.sidebar)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(MarkdownSchemeHandler.isMarkdownFile)
            guard !files.isEmpty else { return false }
            model.addMarkdownFiles(files)
            return true
        }
        .safeAreaInset(edge: .bottom) { footer }
        .alert(settings.t("sidebar.rename.title"), isPresented: renameBinding, presenting: renaming) { doc in
            TextField(doc.pageTitle.isEmpty ? doc.url.absoluteString : doc.pageTitle, text: $renameText)
            Button(settings.t("common.save")) { model.library.rename(doc.id, to: renameText) }
            Button(settings.t("common.cancel"), role: .cancel) {}
        } message: { _ in
            Text(settings.t("sidebar.rename.message"))
        }
        .confirmationDialog(
            settings.t("sidebar.delete.title"), isPresented: deleteBinding, presenting: deleting
        ) { doc in
            Button(settings.t("sidebar.delete.confirm"), role: .destructive) { model.deleteDoc(doc) }
        } message: { doc in
            Text(deleteMessage(for: doc))
        }
        .sheet(isPresented: $showAddLinks) { AddLinksSheet() }
        .sheet(isPresented: $showImport) { ImportSheet() }
    }

    // MARK: Rows

    private func row(for doc: DocItem) -> some View {
        let savedCount = model.library.savedCount(for: doc.id)
        return Label {
            HStack(spacing: 4) {
                Text(doc.displayName)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if savedCount > 0 {
                    Text("\(savedCount)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help(settings.t("sidebar.savedCount.help"))
                }
            }
        } icon: {
            Image(systemName: doc.isLocalFile ? "doc.richtext" : "doc.text")
        }
        .padding(.vertical, 2)
        .help(doc.filePath ?? doc.url.absoluteString)
    }

    @ViewBuilder
    private func contextMenu(for doc: DocItem) -> some View {
        Button(settings.t("sidebar.rename")) {
            renameText = doc.customName ?? doc.displayName
            renaming = doc
        }
        if doc.isLocalFile {
            Button(settings.t("sidebar.showInFinder")) { model.showInFinder(doc) }
            Button(settings.t("markdown.folder.menu")) { model.grantFolderAccess(for: doc) }
            Button(settings.t("markdown.locate.menu")) { model.relocateFile(for: doc) }
        } else {
            Button(settings.t("sidebar.copyLink")) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(doc.url.absoluteString, forType: .string)
            }
            Button(settings.t("sidebar.openInBrowser")) { NSWorkspace.shared.open(doc.url) }
        }
        Divider()
        Button(settings.t("sidebar.delete"), role: .destructive) { deleting = doc }
    }

    private var footer: some View {
        HStack {
            Menu {
                Button(settings.t("sidebar.addLinks")) { showAddLinks = true }
                Button(settings.t("markdown.open.menu")) { model.chooseMarkdownFiles() }
                Button(settings.t("sidebar.import")) { showImport = true }
            } label: {
                Label(settings.t("sidebar.add"), systemImage: "plus")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(settings.t("sidebar.add"))
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    // MARK: Bindings

    private var renameBinding: Binding<Bool> {
        Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })
    }

    private var deleteBinding: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private func deleteMessage(for doc: DocItem) -> String {
        let count = model.library.savedCount(for: doc.id)
        if count > 0 {
            return settings.t("sidebar.delete.messageWithSaved", doc.displayName, count)
        }
        return settings.t("sidebar.delete.message", doc.displayName)
    }
}
