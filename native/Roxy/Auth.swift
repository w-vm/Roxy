import Foundation
import AuthenticationServices
import CryptoKit
import UIKit
import Observation

struct Profile: Codable {
    var uid: String
    var email: String
    var name: String
    var photo: String
    var nick: String? = nil
    var avatar: String? = nil   // base64 JPEG chosen by the user
    var display: String {
        if let n = nick, !n.isEmpty { return n }
        return name.isEmpty ? email : name
    }
    var initial: String { String(display.first ?? "R").uppercased() }
}

final class PresentationAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return scene?.keyWindow ?? ASPresentationAnchor()
    }
}

/// Google sign-in (OAuth + PKCE) -> Firebase Auth REST -> Firestore REST (same project as the web app).
@Observable final class Auth {
    var profile: Profile?
    var busy = false
    var error: String?
    var lastSync: Date?

    @ObservationIgnored private var refresh: String?
    @ObservationIgnored private var session: ASWebAuthenticationSession?
    @ObservationIgnored private let anchor = PresentationAnchor()
    @ObservationIgnored private var pending: Task<Void, Never>?

    private let apiKey = "AIzaSyBvwXcbesuNHQgQPXIKZSdb0hC7JErSSlA"
    private let clientId = "862538261786-bn35qtgnl4766798lcvi4co9ih6fjh8t.apps.googleusercontent.com"
    private let scheme = "com.googleusercontent.apps.862538261786-bn35qtgnl4766798lcvi4co9ih6fjh8t"
    private let project = "roxy-20166"

    init() {
        let d = UserDefaults.standard
        if let b = d.data(forKey: "profile") { profile = try? JSONDecoder().decode(Profile.self, from: b) }
        refresh = d.string(forKey: "refreshTok")
        let t = d.double(forKey: "lastSync")
        if t > 0 { lastSync = Date(timeIntervalSince1970: t) }
    }

    // MARK: sign in / out

    @MainActor func signIn(_ store: Store) async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let verifier = Self.random(64)
            let challenge = Self.b64url(Data(SHA256.hash(data: Data(verifier.utf8))))
            var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            c.queryItems = [
                URLQueryItem(name: "client_id", value: clientId),
                URLQueryItem(name: "redirect_uri", value: "\(scheme):/oauth2redirect"),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "openid email profile"),
                URLQueryItem(name: "code_challenge", value: challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
            ]
            let cb: URL = try await withCheckedThrowingContinuation { cont in
                let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: scheme) { url, err in
                    if let url { cont.resume(returning: url) } else { cont.resume(throwing: err ?? URLError(.cancelled)) }
                }
                s.presentationContextProvider = anchor
                session = s
                s.start()
            }
            guard let code = URLComponents(url: cb, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "code" })?.value else { throw URLError(.badServerResponse) }

            let tok = try await post("https://oauth2.googleapis.com/token", form: [
                "code": code, "client_id": clientId, "code_verifier": verifier,
                "redirect_uri": "\(scheme):/oauth2redirect", "grant_type": "authorization_code",
            ])
            guard let idt = tok["id_token"] as? String else { throw URLError(.userAuthenticationRequired) }

            let fb = try await postJSON(
                "https://identitytoolkit.googleapis.com/v1/accounts:signInWithIdp?key=\(apiKey)",
                ["postBody": "id_token=\(idt)&providerId=google.com", "requestUri": "http://localhost",
                 "returnSecureToken": true, "returnIdpCredential": true])
            guard let uid = fb["localId"] as? String, let r = fb["refreshToken"] as? String else {
                throw URLError(.userAuthenticationRequired)
            }
            let p = Profile(uid: uid, email: fb["email"] as? String ?? "",
                            name: fb["displayName"] as? String ?? "", photo: fb["photoUrl"] as? String ?? "")
            profile = p; refresh = r
            let d = UserDefaults.standard
            d.set(try? JSONEncoder().encode(p), forKey: "profile")
            d.set(r, forKey: "refreshTok")
            await sync(store, pull: true)
        } catch {
            if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin { return }
            self.error = "Google sign-in failed. \(error.localizedDescription)"
        }
    }

    @MainActor func updateProfile(nick: String, avatar: String?, store: Store) {
        guard var p = profile else { return }
        p.nick = nick.trimmingCharacters(in: .whitespacesAndNewlines)
        p.avatar = avatar
        profile = p
        UserDefaults.standard.set(try? JSONEncoder().encode(p), forKey: "profile")
        scheduleSync(store)
    }

    @MainActor func signOut() {
        profile = nil; refresh = nil; lastSync = nil
        let d = UserDefaults.standard
        d.removeObject(forKey: "profile"); d.removeObject(forKey: "refreshTok"); d.removeObject(forKey: "lastSync")
    }

    // MARK: sync

    @MainActor func restore(_ store: Store) async {
        if profile != nil { await sync(store, pull: true) }
    }

    @MainActor func scheduleSync(_ store: Store) {
        guard profile != nil else { return }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            if !Task.isCancelled { await sync(store, pull: false) }
        }
    }

    @MainActor func sync(_ store: Store, pull: Bool) async {
        guard let p = profile else { return }
        do {
            let t = try await idToken()
            let doc = "https://firestore.googleapis.com/v1/projects/\(project)/databases/(default)/documents/users/\(p.uid)"
            if pull, let remote = try await pullData(doc, t) {
                store.merge(remote)
                if var q = profile, (q.nick ?? "").isEmpty, let n = remote.nick, !n.isEmpty {
                    q.nick = n; q.avatar = q.avatar ?? remote.avatar
                    profile = q
                    UserDefaults.standard.set(try? JSONEncoder().encode(q), forKey: "profile")
                }
            }
            var snap = store.snapshot()
            snap.nick = profile?.nick; snap.avatar = profile?.avatar
            try await pushData(doc, t, snap)
            let now = Date()
            lastSync = now
            UserDefaults.standard.set(now.timeIntervalSince1970, forKey: "lastSync")
        } catch {
            self.error = "Sync failed. \(error.localizedDescription)"
        }
    }

    private func idToken() async throws -> String {
        guard let r = refresh else { throw URLError(.userAuthenticationRequired) }
        let j = try await post("https://securetoken.googleapis.com/v1/token?key=\(apiKey)",
                               form: ["grant_type": "refresh_token", "refresh_token": r])
        guard let t = j["id_token"] as? String else { throw URLError(.userAuthenticationRequired) }
        return t
    }

    private func pullData(_ doc: String, _ token: String) async throws -> SyncData? {
        var r = URLRequest(url: URL(string: doc)!)
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (d, resp) = try await URLSession.shared.data(for: r)
        if (resp as? HTTPURLResponse)?.statusCode == 404 { return nil }
        guard let j = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let f = j["fields"] as? [String: Any],
              let n = (f["native"] as? [String: Any])?["stringValue"] as? String else { return nil }
        return try? JSONDecoder().decode(SyncData.self, from: Data(n.utf8))
    }

    private func pushData(_ doc: String, _ token: String, _ s: SyncData) async throws {
        let json = String(data: try JSONEncoder().encode(s), encoding: .utf8) ?? "{}"
        var r = URLRequest(url: URL(string: doc + "?updateMask.fieldPaths=native")!)
        r.httpMethod = "PATCH"
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: ["fields": ["native": ["stringValue": json]]])
        let (_, resp) = try await URLSession.shared.data(for: r)
        if let h = resp as? HTTPURLResponse, h.statusCode >= 300 { throw URLError(.badServerResponse) }
    }

    // MARK: helpers

    private func post(_ url: String, form: [String: String]) async throws -> [String: Any] {
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = form.map { k, v in
            "\(k)=\(v.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")"
        }.joined(separator: "&").data(using: .utf8)
        return try await run(r)
    }
    private func postJSON(_ url: String, _ body: [String: Any]) async throws -> [String: Any] {
        var r = URLRequest(url: URL(string: url)!)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return try await run(r)
    }
    private func run(_ r: URLRequest) async throws -> [String: Any] {
        let (d, resp) = try await URLSession.shared.data(for: r)
        let j = (try? JSONSerialization.jsonObject(with: d) as? [String: Any]) ?? [:]
        if let h = resp as? HTTPURLResponse, h.statusCode >= 300 {
            let msg = ((j["error"] as? [String: Any])?["message"] as? String) ?? (j["error_description"] as? String) ?? "HTTP \(h.statusCode)"
            throw NSError(domain: "Auth", code: h.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return j
    }
    private static func random(_ n: Int) -> String {
        let chars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        return String((0..<n).map { _ in chars.randomElement()! })
    }
    private static func b64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
