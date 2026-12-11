import SwiftUI

/// Three-pane layout: doc list (collapsible) · original page · translation sidebar (resizable).
struct MainView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    @AppStorage("layout.sidebarVisible") private var sidebarVisible = true
    @AppStorage("layout.inspectorVisible") private var inspectorVisible = true
    @AppStorage("layout.inspectorWidth") private var inspectorWidth = 360.0

    @State private var linkText = ""
    @State private var confirmLogout = false
    @State private var showContents = false
    @FocusState private var linkFieldFocused: Bool

    var body: some View {
        NavigationSplitView(columnVisibility: columnVisibility) {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 180, ideal: 240, max: 400)
        } detail: {
            DocumentArea()
                .inspector(isPresented: $inspectorVisible) {
                    TranslationPanel()
                        .inspectorColumnWidth(min: 260, ideal: inspectorWidth, max: 720)
                        .onGeometryChange(for: Double.self) { $0.size.width } action: { width in
                            if width > 0 { inspectorWidth = width }
                        }
                }
        }
        .navigationTitle(model.web.pageTitle.isEmpty ? "ClaudeReader" : model.web.pageTitle)
        .toolbar { toolbarContent }
        .onChange(of: model.web.pageTitle) { _, _ in model.updatePageTitleIfNeeded() }
        .onChange(of: model.web.isLoading) { _, _ in model.updatePageTitleIfNeeded() }
        .onChange(of: model.focusLinkFieldToken) { _, _ in
            linkFieldFocused = true
        }
        .confirmationDialog(settings.t("account.logout.confirm.title"), isPresented: $confirmLogout) {
            Button(settings.t("account.logout"), role: .destructive) {
                Task { await model.web.logOut() }
            }
        } message: {
            Text(settings.t("account.logout.confirm.message"))
        }
    }

    private var columnVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(
            get: { sidebarVisible ? .all : .detailOnly },
            set: { sidebarVisible = $0 != .detailOnly }
        )
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.web.goBack() } label: {
                Label(settings.t("command.back"), systemImage: "chevron.backward")
            }
            .disabled(!model.web.canGoBack)
            Button { model.web.goForward() } label: {
                Label(settings.t("command.forward"), systemImage: "chevron.forward")
            }
            .disabled(!model.web.canGoForward)
        }

        ToolbarItem(placement: .principal) {
            HStack(spacing: 6) {
                TextField(settings.t("link.placeholder"), text: $linkText)
                    .textFieldStyle(.roundedBorder)
                    .focused($linkFieldFocused)
                    .onSubmit(openLink)
                    .frame(minWidth: 260, idealWidth: 460, maxWidth: 560)
                Button(settings.t("link.open"), action: openLink)
                    .disabled(linkText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button { model.web.reload() } label: {
                Label(settings.t("command.reload"), systemImage: "arrow.clockwise")
            }
            if model.currentDoc?.isLocalFile == true {
                Button { showContents.toggle() } label: {
                    Label(settings.t("markdown.contents"), systemImage: "list.bullet.indent")
                }
                .help(settings.t("markdown.contents"))
                .popover(isPresented: $showContents, arrowEdge: .bottom) {
                    ContentsPopover { showContents = false }
                }
            }
            Menu {
                Button(settings.t("account.login")) { model.web.openLogin() }
                Button(settings.t("account.logout"), role: .destructive) { confirmLogout = true }
                Divider()
                Text(settings.t("account.googleHint.short"))
            } label: {
                Label(settings.t("account.menu"), systemImage: "person.crop.circle")
            }
            Button { inspectorVisible.toggle() } label: {
                Label(settings.t("panel.toggle"), systemImage: "sidebar.right")
            }
            .help(settings.t("panel.toggle"))
        }
    }

    private func openLink() {
        if model.open(link: linkText) {
            linkFieldFocused = false
        }
    }
}

/// The page itself, plus banners (sign-in hint, errors) and the empty state.
struct DocumentArea: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 0) {
            if model.web.isOnLoginPage {
                Banner(systemImage: "envelope", tint: .blue, text: settings.t("account.googleHint"))
            }
            ImportBanner()
            if model.isCurrentFileMissing, let doc = model.currentDoc {
                HStack {
                    Banner(systemImage: "questionmark.folder", tint: .orange, text: settings.t("markdown.error.fileMissing"))
                    Button(settings.t("markdown.locate.menu")) { model.relocateFile(for: doc) }
                        .padding(.trailing, 12)
                }
                .background(Color.orange.opacity(0.12))
            }
            if let error = model.linkError ?? model.web.lastError {
                Banner(systemImage: "exclamationmark.triangle", tint: .orange, text: error)
            }
            ZStack {
                WebDocView(model: model.web)
                if model.web.currentURL == nil || model.web.currentURL?.scheme == "about" {
                    EmptyStateView()
                }
            }
        }
    }
}

/// Progress and result of "Import from claude.ai".
struct ImportBanner: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        switch model.importStatus {
        case .idle:
            EmptyView()
        case .collecting:
            row(systemImage: "arrow.down.circle", tint: .blue, text: settings.t("import.collecting")) {
                ProgressView().controlSize(.small)
            }
        case .needsLogin:
            row(systemImage: "person.crop.circle.badge.exclamationmark", tint: .orange, text: settings.t("import.needsLogin")) {
                EmptyView()
            }
        case .done(let added, let total):
            row(systemImage: "checkmark.circle", tint: .green, text: settings.t("import.done", added, total)) {
                closeButton
            }
        case .found(let total, let new):
            row(systemImage: "tray.and.arrow.down", tint: .blue, text: settings.t("import.found", total, new)) {
                Button(settings.t("import.importAll")) { model.importFoundArtifacts() }
                closeButton
            }
        case .failed:
            row(systemImage: "exclamationmark.triangle", tint: .orange, text: settings.t("import.failed")) {
                Button(settings.t("import.retry")) { model.startImport() }
                closeButton
            }
        }
    }

    private var closeButton: some View {
        Button { model.dismissImportBanner() } label: { Image(systemName: "xmark") }
            .buttonStyle(.borderless)
            .help(settings.t("common.close"))
    }

    private func row<Actions: View>(
        systemImage: String, tint: Color, text: String, @ViewBuilder actions: () -> Actions
    ) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            actions()
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct Banner: View {
    let systemImage: String
    let tint: Color
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: systemImage).foregroundStyle(tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(tint.opacity(0.12))
        .overlay(alignment: .bottom) { Divider() }
    }
}

struct EmptyStateView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
            Text(settings.t("empty.title")).font(.title2)
            Text(settings.t("empty.message"))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 420)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
    }
}
