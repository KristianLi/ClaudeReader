import AppKit
import SwiftUI

/// Left column: the doc library. Folders come first (collapsible), then docs not in a folder.
/// Drag a doc onto a folder row to file it, onto another doc to place it next to that doc
/// (in that doc's folder or the main list), or between rows to reorder. Right-click for
/// rename, move to folder, copy link, open in browser, or delete.
struct SidebarView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    @State private var renaming: DocItem?
    @State private var renameText = ""
    @State private var deleting: DocItem?
    @State private var showAddLinks = false

    /// New-folder prompt; `newFolderForDoc` is moved into the folder once it is created.
    @State private var showNewFolder = false
    @State private var newFolderName = ""
    @State private var newFolderForDoc: UUID?
    @State private var renamingFolder: DocFolder?
    @State private var folderNameText = ""
    @State private var deletingFolder: DocFolder?

    var body: some View {
        List {
            Section(settings.t("sidebar.section.library")) {
                if model.library.docs.isEmpty && model.library.folders.isEmpty {
                    Text(settings.t("sidebar.empty"))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                ForEach(model.library.folders) { folder in
                    folderGroup(folder)
                }
                .onMove { source, destination in
                    model.library.moveFolders(from: source, to: destination)
                }

                ForEach(model.library.unfiledDocs) { doc in
                    docRow(doc)
                }
                .onMove { source, destination in
                    model.library.moveDocs(from: source, to: destination, inFolder: nil)
                }
            }
        }
        .listStyle(.sidebar)
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter { $0.isFileURL && MarkdownSchemeHandler.isMarkdownFile($0) }
            guard !files.isEmpty else { return false }
            model.addMarkdownFiles(files)
            return true
        }
        .safeAreaInset(edge: .bottom) { footer }
        .onChange(of: model.currentDoc?.id, initial: true) { _, _ in revealCurrentDoc() }
        .onChange(of: model.newFolderToken) { _, _ in promptNewFolder() }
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
        .alert(settings.t("folder.new.title"), isPresented: $showNewFolder) {
            TextField(settings.t("folder.name.placeholder"), text: $newFolderName)
            Button(settings.t("folder.create")) { createFolder() }
            Button(settings.t("common.cancel"), role: .cancel) { newFolderForDoc = nil }
        } message: {
            Text(settings.t("folder.new.message"))
        }
        .alert(settings.t("folder.rename.title"), isPresented: renameFolderBinding, presenting: renamingFolder) { folder in
            TextField(settings.t("folder.name.placeholder"), text: $folderNameText)
            Button(settings.t("common.save")) { model.library.renameFolder(folder.id, to: folderNameText) }
            Button(settings.t("common.cancel"), role: .cancel) {}
        }
        .confirmationDialog(
            settings.t("folder.delete.title"), isPresented: deleteFolderBinding, presenting: deletingFolder
        ) { folder in
            Button(settings.t("folder.delete.confirm"), role: .destructive) { model.library.deleteFolder(folder.id) }
        } message: { folder in
            Text(settings.t("folder.delete.message", folder.name, model.library.docs(inFolder: folder.id).count))
        }
        .sheet(isPresented: $showAddLinks) { AddLinksSheet() }
    }

    // MARK: Folders

    private func folderGroup(_ folder: DocFolder) -> some View {
        let docs = model.library.docs(inFolder: folder.id)
        return DisclosureGroup(isExpanded: expandedBinding(folder)) {
            if docs.isEmpty {
                Text(settings.t("folder.empty"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            ForEach(docs) { doc in
                docRow(doc)
            }
            .onMove { source, destination in
                model.library.moveDocs(from: source, to: destination, inFolder: folder.id)
            }
        } label: {
            Label {
                HStack(spacing: 4) {
                    Text(folder.name).lineLimit(1)
                    Spacer(minLength: 0)
                    Text("\(docs.count)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help(settings.t("folder.count.help"))
                }
            } icon: {
                Image(systemName: "folder")
            }
            .contentShape(.rect)
            // Dropping a doc on the folder row files it there, even when the folder is collapsed.
            .dropDestination(for: String.self) { ids, _ in
                let docIDs = ids.compactMap(UUID.init(uuidString:))
                guard !docIDs.isEmpty else { return false }
                model.library.move(docIDs: docIDs, toFolder: folder.id)
                return true
            }
            .contextMenu {
                Button(settings.t("folder.rename")) {
                    folderNameText = folder.name
                    renamingFolder = folder
                }
                Divider()
                Button(settings.t("folder.delete"), role: .destructive) { deletingFolder = folder }
            }
        }
    }

    private func expandedBinding(_ folder: DocFolder) -> Binding<Bool> {
        Binding(
            get: { model.library.folder(id: folder.id)?.isExpanded ?? true },
            set: { model.library.setExpanded($0, folder: folder.id) }
        )
    }

    /// A doc dropped onto another doc joins that doc's folder (or the main list), just above it.
    private func dropDocs(_ strings: [String], onto target: DocItem) -> Bool {
        let ids = strings.compactMap(UUID.init(uuidString:)).filter { $0 != target.id }
        guard !ids.isEmpty else { return false }
        let scope = model.library.docs(inFolder: target.folderID).filter { !ids.contains($0.id) }
        model.library.move(docIDs: ids, toFolder: target.folderID, at: scope.firstIndex { $0.id == target.id })
        return true
    }

    /// Opens the folder holding the current doc, so the highlighted row is visible.
    private func revealCurrentDoc() {
        guard let folderID = model.currentDoc?.folderID else { return }
        model.library.setExpanded(true, folder: folderID)
    }

    private func createFolder() {
        let folder = model.library.createFolder(name: newFolderName)
        if let docID = newFolderForDoc {
            model.library.move(docIDs: [docID], toFolder: folder.id)
        }
        newFolderForDoc = nil
    }

    private func promptNewFolder(for doc: DocItem? = nil) {
        newFolderName = ""
        newFolderForDoc = doc?.id
        showNewFolder = true
    }

    // MARK: Rows

    private func docRow(_ doc: DocItem) -> some View {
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
            .itemProvider { NSItemProvider(object: doc.id.uuidString as NSString) }
            .dropDestination(for: String.self) { ids, _ -> Bool in dropDocs(ids, onto: doc) }
    }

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
        Menu(settings.t("folder.moveTo")) {
            ForEach(model.library.folders) { folder in
                Button(folder.name) { model.library.move(docIDs: [doc.id], toFolder: folder.id) }
                    .disabled(doc.folderID == folder.id)
            }
            if !model.library.folders.isEmpty { Divider() }
            Button(settings.t("folder.moveTo.new")) { promptNewFolder(for: doc) }
        }
        if doc.folderID != nil {
            Button(settings.t("folder.removeFrom")) { model.library.move(docIDs: [doc.id], toFolder: nil) }
        }
        Divider()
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
                Button(settings.t("sidebar.newFolder")) { promptNewFolder() }
                Divider()
                Button(settings.t("sidebar.addLinks")) { showAddLinks = true }
                Button(settings.t("markdown.open.menu")) { model.chooseMarkdownFiles() }
                Button(settings.t("sidebar.import")) { model.startImport() }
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

    private var renameFolderBinding: Binding<Bool> {
        Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })
    }

    private var deleteFolderBinding: Binding<Bool> {
        Binding(get: { deletingFolder != nil }, set: { if !$0 { deletingFolder = nil } })
    }

    private func deleteMessage(for doc: DocItem) -> String {
        let count = model.library.savedCount(for: doc.id)
        if count > 0 {
            return settings.t("sidebar.delete.messageWithSaved", doc.displayName, count)
        }
        return settings.t("sidebar.delete.message", doc.displayName)
    }
}
