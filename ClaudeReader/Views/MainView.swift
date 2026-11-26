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
        .onChange(of: model.web.pageTitle) { _, title in
            model.updateTitle(title, for: model.web.currentURL)
        }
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
            if let error = model.linkError ?? model.web.lastError {
                Banner(systemImage: "exclamationmark.triangle", tint: .orange, text: error)
            }
            ZStack {
                WebDocView(model: model.web)
                if model.web.currentURL == nil {
                    EmptyStateView()
                }
            }
        }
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

struct SidebarView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    var body: some View {
        List {
            Section(settings.t("sidebar.section.session")) {
                if model.openedDocs.isEmpty {
                    Text(settings.t("sidebar.empty"))
                        .foregroundStyle(.secondary)
                        .font(.callout)
                }
                ForEach(model.openedDocs) { doc in
                    Button {
                        model.open(doc)
                    } label: {
                        Label {
                            Text(doc.title).lineLimit(2)
                        } icon: {
                            Image(systemName: "doc.text")
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 2)
                    .listRowBackground(isCurrent(doc) ? Color.accentColor.opacity(0.15) : Color.clear)
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func isCurrent(_ doc: OpenedDoc) -> Bool {
        guard let current = model.web.currentURL else { return false }
        return ReaderModel.sameDoc(doc.url, current)
    }
}
