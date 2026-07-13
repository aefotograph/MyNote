import Foundation
import AppKit
import AuthenticationServices
import CryptoKit
import Observation
import Security

// MARK: - Google Calendar Service (the REAL one)
// Signs in with Google's official OAuth flow, keeps the key in your Keychain,
// and fetches your actual upcoming events. Nothing stored anywhere else.

@Observable
@MainActor
final class CalendarSyncService: NSObject {

    // ⚠️ ONE-TIME SETUP: paste your Google OAuth client ID here.
    // Get it at console.cloud.google.com → Credentials → OAuth client ID (type: iOS).
    static let clientID = "PASTE_YOUR_CLIENT_ID.apps.googleusercontent.com"

    private(set) var isAuthenticated = false
    private(set) var syncedEvents: [CalendarEvent] = []
    private(set) var isBusy = false
    var statusMessage = ""

    @ObservationIgnored nonisolated(unsafe) private var anchorWindow: NSWindow?
    @ObservationIgnored private var webSession: ASWebAuthenticationSession?

    override init() {
        super.init()
        // Signed in last time? The Keychain remembers.
        if Self.keychainRead() != nil {
            isAuthenticated = true
        }
    }

    /// True once the developer pasted a real client ID.
    var isConfigured: Bool {
        !Self.clientID.hasPrefix("PASTE_")
    }

    // "123-abc.apps.googleusercontent.com" → "com.googleusercontent.apps.123-abc"
    private var redirectScheme: String {
        let bare = Self.clientID.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        return "com.googleusercontent.apps.\(bare)"
    }
    private var redirectURI: String { redirectScheme + ":/oauth2redirect" }

    // MARK: Sign in

    func startOAuthFlow(presentationAnchor: NSWindow) {
        guard isConfigured else {
            statusMessage = "Google isn't wired up yet — a client ID needs to be added in GoogleCalendar.swift."
            return
        }
        anchorWindow = presentationAnchor
        statusMessage = "Opening Google sign-in…"

        // PKCE: a one-time secret so only WE can finish the sign-in
        let verifier = Self.randomURLSafe(64)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            .init(name: "client_id", value: Self.clientID),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "https://www.googleapis.com/auth/calendar.readonly"),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
        ]

        let session = ASWebAuthenticationSession(
            url: comps.url!,
            callbackURLScheme: redirectScheme
        ) { [weak self] url, error in
            Task { @MainActor in
                guard let self else { return }
                guard let url,
                      let code = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                          .queryItems?.first(where: { $0.name == "code" })?.value else {
                    self.statusMessage = error.map { "Sign-in didn't finish: \($0.localizedDescription)" }
                        ?? "Sign-in was cancelled."
                    return
                }
                await self.exchangeCode(code, verifier: verifier)
            }
        }
        session.presentationContextProvider = self
        session.start()
        webSession = session
    }

    private func exchangeCode(_ code: String, verifier: String) async {
        isBusy = true
        defer { isBusy = false }
        do {
            let token = try await Self.tokenRequest(body: [
                "client_id": Self.clientID,
                "code": code,
                "code_verifier": verifier,
                "grant_type": "authorization_code",
                "redirect_uri": redirectURI,
            ])
            if let refresh = token.refresh_token {
                Self.keychainWrite(refresh)
            }
            isAuthenticated = true
            statusMessage = "Connected to Google Calendar!"
            await fetchEvents(accessToken: token.access_token)
        } catch {
            statusMessage = "Google sign-in failed: \(error.localizedDescription)"
        }
    }

    // MARK: Events

    func refreshEvents() async {
        guard let refresh = Self.keychainRead() else { return }
        isBusy = true
        defer { isBusy = false }
        do {
            let token = try await Self.tokenRequest(body: [
                "client_id": Self.clientID,
                "refresh_token": refresh,
                "grant_type": "refresh_token",
            ])
            await fetchEvents(accessToken: token.access_token)
        } catch {
            statusMessage = "Couldn't refresh events: \(error.localizedDescription)"
        }
    }

    private func fetchEvents(accessToken: String) async {
        var comps = URLComponents(string: "https://www.googleapis.com/calendar/v3/calendars/primary/events")!
        comps.queryItems = [
            .init(name: "timeMin", value: ISO8601DateFormatter().string(from: Date())),
            .init(name: "maxResults", value: "30"),
            .init(name: "singleEvents", value: "true"),
            .init(name: "orderBy", value: "startTime"),
        ]
        var request = URLRequest(url: comps.url!)
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let list = try JSONDecoder().decode(GoogleEventList.self, from: data)

            let iso = ISO8601DateFormatter()
            let isoFractional = ISO8601DateFormatter()
            isoFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let dayOnly = DateFormatter()
            dayOnly.dateFormat = "yyyy-MM-dd"

            func parse(_ s: String?) -> Date? {
                guard let s else { return nil }
                return iso.date(from: s) ?? isoFractional.date(from: s) ?? dayOnly.date(from: s)
            }

            syncedEvents = list.items.compactMap { item in
                guard let start = parse(item.start.dateTime ?? item.start.date) else { return nil }
                return CalendarEvent(
                    title: item.summary ?? "(No title)",
                    startDate: start,
                    endDate: parse(item.end.dateTime ?? item.end.date) ?? start
                )
            }
            statusMessage = "Loaded \(syncedEvents.count) upcoming events."
        } catch {
            statusMessage = "Couldn't load events: \(error.localizedDescription)"
        }
    }

    func signOut() {
        Self.keychainWrite(nil)
        isAuthenticated = false
        syncedEvents = []
        statusMessage = "Signed out of Google."
    }

    // MARK: Plumbing

    nonisolated private static func tokenRequest(body: [String: String]) async throws -> GoogleToken {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? $0.value)" }
            .joined(separator: "&")
            .data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw NSError(domain: "GoogleOAuth", code: 1, userInfo: [
                NSLocalizedDescriptionKey: String(data: data, encoding: .utf8) ?? "Token request failed"
            ])
        }
        return try JSONDecoder().decode(GoogleToken.self, from: data)
    }

    nonisolated private static let keychainBase: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.anush.MyNote",
        kSecAttrAccount as String: "GoogleRefreshToken"
    ]

    nonisolated private static func keychainRead() -> String? {
        var query = keychainBase
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    nonisolated private static func keychainWrite(_ value: String?) {
        SecItemDelete(keychainBase as CFDictionary)
        guard let value else { return }
        var add = keychainBase
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }

    nonisolated private static func randomURLSafe(_ count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return base64URL(Data(bytes))
    }

    nonisolated private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

extension CalendarSyncService: ASWebAuthenticationPresentationContextProviding {
    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        // This callback always arrives on the main thread — we just tell Swift so.
        MainActor.assumeIsolated {
            anchorWindow ?? NSApplication.shared.windows.first ?? ASPresentationAnchor()
        }
    }
}

// What Google's servers send back
nonisolated private struct GoogleToken: Codable {
    let access_token: String
    let refresh_token: String?
}

nonisolated private struct GoogleEventList: Codable {
    struct Item: Codable {
        struct When: Codable {
            let dateTime: String?
            let date: String?
        }
        let summary: String?
        let start: When
        let end: When
    }
    let items: [Item]
}
