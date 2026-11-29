import Foundation

/// Descriptions that are not Arabic are translated to Arabic automatically (cached per title).
enum Translator {
    static func isArabic(_ s: String) -> Bool {
        var ar = 0, letters = 0
        for u in s.unicodeScalars where CharacterSet.letters.contains(u) {
            letters += 1
            if (0x0600...0x06FF).contains(u.value) || (0x0750...0x077F).contains(u.value) { ar += 1 }
        }
        return letters > 0 && Double(ar) / Double(letters) > 0.4
    }

    /// Strips markdown links, bold marks, bare URLs and the "---" footer MangaDex descriptions often carry.
    static func clean(_ raw: String) -> String {
        var s = raw
        if let r = s.range(of: "\n---") { s = String(s[..<r.lowerBound]) }
        s = s.replacingOccurrences(of: "\\[([^\\]]*)\\]\\([^)]*\\)", with: "$1", options: .regularExpression)
        s = s.replacingOccurrences(of: "https?://\\S+", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "[*_#>`]+", with: "", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cached(_ id: String) -> String? {
        (UserDefaults.standard.dictionary(forKey: "trcache") as? [String: String])?[id]
    }
    static func save(_ id: String, _ text: String) {
        var d = (UserDefaults.standard.dictionary(forKey: "trcache") as? [String: String]) ?? [:]
        d[id] = text
        UserDefaults.standard.set(d, forKey: "trcache")
    }

    static func toArabic(_ text: String) async -> String? {
        var out = ""
        var buf = ""
        func flush() async -> Bool {
            if buf.isEmpty { return true }
            guard let t = await one(buf) else { return false }
            out += t; buf = ""; return true
        }
        for line in text.components(separatedBy: "\n") {
            if buf.count + line.count > 1500 { guard await flush() else { return nil } }
            buf += (buf.isEmpty ? "" : "\n") + line
        }
        guard await flush() else { return nil }
        return out
    }

    private static func one(_ s: String) async -> String? {
        for client in ["gtx", "dict-chrome-ex", "gtx"] {
            if let t = await attempt(s, client) { return t }
            try? await Task.sleep(nanoseconds: 700_000_000)
        }
        return nil
    }

    private static func attempt(_ s: String, _ client: String) async -> String? {
        guard let url = URL(string: "https://translate.googleapis.com/translate_a/single?client=\(client)&sl=auto&tl=ar&dt=t"),
              let q = s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return nil }
        var r = URLRequest(url: url)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = "q=\(q)".data(using: .utf8)
        do {
            let (d, _) = try await URLSession.shared.data(for: r)
            guard let j = try JSONSerialization.jsonObject(with: d) as? [Any],
                  let segs = j.first as? [Any] else { return nil }
            let t = segs.compactMap { ($0 as? [Any])?.first as? String }.joined()
            return t.isEmpty ? nil : t
        } catch { return nil }
    }
}
