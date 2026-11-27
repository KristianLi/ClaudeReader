import Foundation
import OSLog
import WebKit

private let log = Logger(subsystem: "dev.claudereader.ClaudeReader", category: "extension")

/// Stands in for the Eudic desktop app when Eudic's Safari extension sends native messages.
///
/// The extension (built for Safari) asks its app for the Eudic website session cookie and the
/// login state instead of reading them itself. Messages look like `{type, data}` and replies like
/// `{data: …}`. The reader answers from its own cookie store, which holds the `EudicWebSession`
/// cookie after you log in to Eudic inside the reader:
/// - `cookie` → `{data: "<EudicWebSession>"}` (the extension treats a non-empty cookie as logged in)
/// - `fetchUserLoginState` / `fetchUser` → `{data: <dict.eudic.net/Account/LoginInfo JSON>}`
/// - `login` → the login page URL as a string (the extension then opens it)
/// - anything else → `{data: null}` (features that need the desktop app stay unavailable)
nonisolated enum EudicNativeBridge {
    static let sessionCookieName = "EudicWebSession"
    static let loginURL = URL(string: "https://dict.eudic.net/account/login?returnurl=https%3A%2F%2Fdict.eudic.net%2F")!
    static let loginInfoURL = URL(string: "https://dict.eudic.net/Account/LoginInfo")!
    private static let eudicDomains = ["eudic.net", "frdic.com", "godic.net", "esdict.cn"]

    static func isEudicHost(_ host: String?) -> Bool {
        guard let host = host?.lowercased() else { return false }
        return eudicDomains.contains { host == $0 || host.hasSuffix("." + $0) }
    }

    @MainActor
    static func reply(to message: Any) async -> Any {
        let type = (message as? [String: Any])?["type"] as? String ?? ""
        log.debug("Eudic native message: \(type, privacy: .public)")
        switch type {
        case "cookie":
            return ["data": await sessionCookie() ?? ""]
        case "fetchUserLoginState", "fetchUser":
            if let info = await loginInfo() { return ["data": info] }
            return ["data": ["islogin": false]]
        case "login":
            return loginURL.absoluteString
        default:
            log.info("Unhandled Eudic native message: \(type, privacy: .public)")
            return ["data": NSNull()]
        }
    }

    /// The Eudic website session cookie from the reader's persistent cookie store.
    @MainActor
    static func sessionCookie() async -> String? {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        return cookies.first { cookie in
            cookie.name == sessionCookieName && isEudicHost(cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")))
                && !cookie.value.isEmpty && (cookie.expiresDate.map { $0 > Date() } ?? true)
        }?.value
    }

    /// Login state from Eudic's website, using the session cookie. Its JSON already has the
    /// shape the extension expects (`username, userid, islogin, isdictvip, istransvip, token, …`).
    @MainActor
    static func loginInfo() async -> [String: Any]? {
        guard let cookie = await sessionCookie() else { return nil }
        var request = URLRequest(url: loginInfoURL)
        request.setValue("\(sessionCookieName)=\(cookie)", forHTTPHeaderField: "Cookie")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 10
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  json["islogin"] as? Bool == true else { return nil }
            return json
        } catch {
            log.error("Eudic LoginInfo failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }
}

/// Notifies when the Eudic session cookie appears or disappears.
final class EudicCookieObserver: NSObject, WKHTTPCookieStoreObserver {
    var onChange: ((Bool) -> Void)?
    private var lastState: Bool?

    nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
        Task { @MainActor in
            let isLoggedIn = await EudicNativeBridge.sessionCookie() != nil
            guard isLoggedIn != lastState else { return }
            lastState = isLoggedIn
            onChange?(isLoggedIn)
        }
    }
}
