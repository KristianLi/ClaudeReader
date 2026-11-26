import Foundation
import Observation
import Translation

/// English → Simplified Chinese via Apple's on-device Translation framework.
///
/// Once the language pack is installed, sessions are created with
/// `TranslationSession(installedSource:target:)`, which needs no UI.
/// Downloading the pack is done once through `TranslationOnboardingView`.
@Observable
final class Translator {
    enum PackStatus: Equatable {
        case checking
        case installed
        case needsDownload
        case unsupported
    }

    nonisolated static let source = Locale.Language(identifier: "en")
    nonisolated static let target = Locale.Language(identifier: "zh-Hans")

    private(set) var packStatus: PackStatus = .checking

    @ObservationIgnored private let cache = TranslationCache()

    func refreshStatus() async {
        let status = await LanguageAvailability().status(from: Self.source, to: Self.target)
        switch status {
        case .installed: packStatus = .installed
        case .supported: packStatus = .needsDownload
        case .unsupported: packStatus = .unsupported
        @unknown default: packStatus = .unsupported
        }
    }

    /// Cached translation, if any, without touching the framework.
    func cachedTranslation(for text: String) -> String? {
        cache.value(for: text)
    }

    func translate(_ text: String) async throws -> String {
        if let cached = cache.value(for: text) { return cached }
        guard packStatus == .installed else { throw TranslatorError.packNotInstalled }
        do {
            let translated = try await Self.translateOffMain(text)
            cache.store(translated, for: text)
            return translated
        } catch {
            // The pack may have been removed; re-check so the UI can offer a download.
            await refreshStatus()
            throw error
        }
    }

    /// `TranslationSession` is not Sendable, so it is created and used entirely
    /// inside this nonisolated function instead of being stored on the main actor.
    /// Creating an `installedSource` session is cheap and shows no UI.
    @concurrent
    private nonisolated static func translateOffMain(_ text: String) async throws -> String {
        let session = TranslationSession(installedSource: source, target: target)
        let response = try await session.translate(text)
        return response.targetText
    }
}

enum TranslatorError: LocalizedError {
    case packNotInstalled

    var errorDescription: String? {
        switch self {
        case .packNotInstalled: L10n.string("translation.error.packNotInstalled")
        }
    }
}

/// Small persistent cache: sentence → translation, stored as JSON in Application Support.
final class TranslationCache {
    private static let maxEntries = 5000

    private var entries: [String: String] = [:]
    private var order: [String] = []
    private var saveTask: Task<Void, Never>?
    private let fileURL: URL?

    init() {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("ClaudeReader", isDirectory: true)
        if let directory {
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        fileURL = directory?.appendingPathComponent("translation-cache.json")
        load()
    }

    func value(for key: String) -> String? {
        entries[key]
    }

    func store(_ value: String, for key: String) {
        if entries[key] == nil { order.append(key) }
        entries[key] = value
        if order.count > Self.maxEntries {
            let overflow = order.count - Self.maxEntries
            for old in order.prefix(overflow) { entries[old] = nil }
            order.removeFirst(overflow)
        }
        scheduleSave()
    }

    private struct Stored: Codable {
        var keys: [String]
        var values: [String]
    }

    private func load() {
        guard let fileURL, let data = try? Data(contentsOf: fileURL),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.keys.count == stored.values.count else { return }
        order = stored.keys
        entries = Dictionary(zip(stored.keys, stored.values), uniquingKeysWith: { _, new in new })
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.save()
        }
    }

    private func save() {
        guard let fileURL else { return }
        let stored = Stored(keys: order, values: order.map { entries[$0] ?? "" })
        if let data = try? JSONEncoder().encode(stored) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
