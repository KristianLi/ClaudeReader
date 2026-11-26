import SwiftUI
import WebKit

/// Experimental import: lists the artifacts on claude.ai and lets the user pick.
struct ImportSheet: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings
    @Environment(\.dismiss) private var dismiss

    @State private var importer = ArtifactImporter()
    @State private var selected = Set<String>()
    @State private var showAllTypes = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(settings.t("import.title")).font(.title3.weight(.semibold))
                Text(settings.t("import.experimental"))
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.orange.opacity(0.2), in: .capsule)
            }
            content
            HStack {
                if case .done = importer.state {
                    Toggle(settings.t("import.showAllTypes"), isOn: $showAllTypes)
                    Button(settings.t("import.selectAll")) {
                        selected = Set(visible.filter { !isInLibrary($0) }.map(\.id))
                    }
                }
                Spacer()
                Button(settings.t("common.cancel"), role: .cancel) {
                    importer.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(settings.t("import.add", selected.count)) {
                    addSelected()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560, height: 520)
        .onAppear { importer.start() }
    }

    @ViewBuilder
    private var content: some View {
        switch importer.state {
        case .idle, .loading:
            ZStack {
                // The page must be in a window to load and lazy-render its list.
                ImporterWebView(webView: importer.webView)
                    .opacity(0.15)
                    .allowsHitTesting(false)
                VStack(spacing: 8) {
                    ProgressView()
                    if case .loading(let found) = importer.state, found > 0 {
                        Text(settings.t("import.progress", found))
                    } else {
                        Text(settings.t("import.loading"))
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(.rect(cornerRadius: 8))
        case .needsLogin:
            message(systemImage: "person.crop.circle.badge.exclamationmark", text: settings.t("import.error.login"))
        case .failed(let text):
            message(systemImage: "exclamationmark.triangle", text: text)
        case .done:
            List(visible) { candidate in
                Toggle(isOn: binding(for: candidate)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(candidate.title).lineLimit(2)
                        if isInLibrary(candidate) {
                            Text(settings.t("import.alreadyAdded"))
                                .font(.caption).foregroundStyle(.secondary)
                        } else if !candidate.isDoc {
                            Text(settings.t("import.notDoc"))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isInLibrary(candidate))
            }
            .listStyle(.bordered)
        }
    }

    private func message(systemImage: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage).font(.largeTitle).foregroundStyle(.secondary)
            Text(text).multilineTextAlignment(.center).frame(maxWidth: 400)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var candidates: [ImportCandidate] {
        if case .done(let items) = importer.state { return items }
        return []
    }

    private var visible: [ImportCandidate] {
        showAllTypes ? candidates : candidates.filter(\.isDoc)
    }

    private func isInLibrary(_ candidate: ImportCandidate) -> Bool {
        model.library.contains(candidate.url)
    }

    private func binding(for candidate: ImportCandidate) -> Binding<Bool> {
        Binding(
            get: { selected.contains(candidate.id) || isInLibrary(candidate) },
            set: { isOn in
                if isOn { selected.insert(candidate.id) } else { selected.remove(candidate.id) }
            }
        )
    }

    private func addSelected() {
        let items = candidates.filter { selected.contains($0.id) }.map { (url: $0.url, title: $0.title) }
        model.library.addDocs(items)
    }
}

private struct ImporterWebView: NSViewRepresentable {
    let webView: WKWebView
    func makeNSView(context: Context) -> WKWebView { webView }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}
