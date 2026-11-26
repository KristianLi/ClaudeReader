import SwiftUI
import Translation

/// One-time download of the English → Simplified Chinese language pack.
///
/// The only part of the app that shows system translation UI: SwiftUI's
/// `.translationTask` hands us a session whose `prepareTranslation()` presents
/// the download sheet. After that, `Translator` works without any UI.
struct TranslationOnboardingView: View {
    @Environment(ReaderModel.self) private var model
    @Environment(AppSettings.self) private var settings

    @State private var configuration: TranslationSession.Configuration?
    @State private var isPreparing = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(settings.t("onboarding.title"), systemImage: "arrow.down.circle")
                .font(.headline)
            Text(settings.t("onboarding.message"))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button(settings.t("onboarding.download"), action: startDownload)
                    .buttonStyle(.borderedProminent)
                    .disabled(isPreparing)
                if isPreparing { ProgressView().controlSize(.small) }
                Spacer()
                Button(settings.t("onboarding.recheck")) {
                    Task { await model.translator.refreshStatus() }
                }
                .buttonStyle(.borderless)
            }
            if let errorMessage {
                Text(errorMessage).font(.caption).foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.08), in: .rect(cornerRadius: 10))
        .translationTask(configuration) { session in
            await prepare(session)
        }
    }

    private func startDownload() {
        errorMessage = nil
        if configuration == nil {
            configuration = TranslationSession.Configuration(source: Translator.source, target: Translator.target)
        } else {
            configuration?.invalidate()
        }
    }

    private func prepare(_ session: TranslationSession) async {
        isPreparing = true
        defer { isPreparing = false }
        // The SwiftUI-provided session is only used here, inside its own
        // `.translationTask` action, as Apple's API intends; it is never shared.
        nonisolated(unsafe) let session = session
        do {
            try await session.prepareTranslation()
        } catch {
            errorMessage = error.localizedDescription
        }
        await model.translator.refreshStatus()
        if model.translator.packStatus == .installed, model.lookup != nil {
            model.retryTranslation()
        }
    }
}
