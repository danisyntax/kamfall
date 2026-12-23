import Foundation

/// An app, plain folder, web link or mail draft.
///
/// Pure: the file system is injected, so tests need no real apps. Paths
/// resolve only to existing plain folders (never a file, a package or a
/// program); names resolve to a well-known home folder ("downloads",
/// "desktop") or to `<name>.app` in the usual application folders,
/// case-insensitively. The client opens folders in Finder and apps with
/// NSWorkspace; nothing here launches anything.
public enum OpenTarget: Equatable, Sendable {
    case folder(path: String)
    case app(path: String)
    case link(url: URL, browser: URL?)

    public enum LinkError: String, Error {
        case scheme = "open_scheme_refused"
        case invalid = "open_invalid_url"
    }

    /// A refused scheme never falls through to an application lookup.
    public static func linkURL(_ name: String) throws -> URL? {
        let text = name.trimmingCharacters(in: .whitespaces)
        guard text.range(of: #"^[a-zA-Z][a-zA-Z0-9+.-]*:"#, options: .regularExpression) != nil else { return nil }
        let scheme = text.prefix { $0 != ":" }.lowercased()
        guard ["http", "https", "mailto"].contains(scheme) else { throw LinkError.scheme }
        guard text.count <= 200, !text.contains("\\"),
              let decoded = text.removingPercentEncoding,
              decoded.rangeOfCharacter(from: .controlCharacters) == nil,
              let url = URL(string: text, encodingInvalidCharacters: false),
              let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.user == nil, parts.password == nil else { throw LinkError.invalid }
        if scheme == "mailto" {
            guard parts.host == nil, parts.fragment == nil,
                  parts.percentEncodedPath.range(of: #"^[^@/:,;?&%]+@[\w.-]+$"#, options: .regularExpression) != nil,
                  (parts.queryItems ?? []).allSatisfy({ ["subject", "body"].contains($0.name.lowercased()) && $0.value != nil })
            else { throw LinkError.invalid }
        } else {
            guard let host = parts.percentEncodedHost, !host.isEmpty, !host.contains("%"),
                  parts.port.map({ (1...65535).contains($0) }) ?? true else { throw LinkError.invalid }
        }
        return url
    }

    /// Common spoken macOS app names -> actual `.app` bundle base name.
    /// Checked before folder names for unambiguous app requests like "Apple Music".
    public static let appAliases: [String: String] = [
        "apple music": "Music",
        "music app": "Music",
        "apple tv": "TV",
        "chrome": "Google Chrome",
        "vs code": "Visual Studio Code",
        "vscode": "Visual Studio Code",
        "system preferences": "System Settings",
        "settings": "System Settings",
        "files": "Finder",
        "browser": "Safari",
        "notepad": "TextEdit",
    ]

    /// Spoken folder names -> path under the home folder ("" = home itself),
    /// or an absolute path.
    public static let folders: [String: String] = [
        "home": "", "home folder": "", "desktop": "Desktop", "documents": "Documents", "downloads": "Downloads",
        "pictures": "Pictures", "music": "Music", "movies": "Movies", "public": "Public",
        "applications": "/Applications",
    ]

    public static func appDirectories(home: String) -> [String] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
         home + "/Applications"]
    }

    /// - Parameters:
    ///   - isFolder: true when `path` is an existing plain folder (not a package).
    ///   - list: the entry names of a directory.
    public static func resolve(_ name: String, home: String, isFolder: (String) -> Bool,
                               list: (String) -> [String]) -> OpenTarget? {
        let n = name.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !n.contains("\0") else { return nil }
        if n.hasPrefix("/") || n == "~" || n.hasPrefix("~/") {
            let raw = n.hasPrefix("~") ? home + n.dropFirst() : n
            let path = (raw as NSString).standardizingPath
            return isFolder(path) ? .folder(path: path) : nil
        }
        let low = n.lowercased()
        let baseLow = low.hasSuffix(".app") ? String(low.dropLast(4)) : low
        let dirs = appDirectories(home: home)
        if let alias = appAliases[baseLow] {
            let wantAlias = alias.lowercased() + ".app"
            for dir in dirs {
                if let hit = list(dir).first(where: { $0.lowercased() == wantAlias }) {
                    return .app(path: dir + "/" + hit)
                }
            }
        }
        if let sub = folders[low] {
            let path = sub.hasPrefix("/") ? sub : sub.isEmpty ? home : home + "/" + sub
            if isFolder(path) { return .folder(path: path) }
        }
        guard !n.contains("/") else { return nil }
        let want = low.hasSuffix(".app") ? low : low + ".app"
        for dir in dirs {
            if let hit = list(dir).first(where: { $0.lowercased() == want }) { return .app(path: dir + "/" + hit) }
        }
        // Versioned bundle names (e.g. "FL Studio" -> "FL Studio 20.app"):
        // match only when there is exactly one candidate across app dirs.
        if !low.hasSuffix(".app") {
            var prefixMatches: [String] = []
            let prefix = baseLow + " "
            for dir in dirs {
                for entry in list(dir) {
                    let el = entry.lowercased()
                    if el.hasSuffix(".app"), el.hasPrefix(prefix) {
                        prefixMatches.append(dir + "/" + entry)
                    }
                }
            }
            if prefixMatches.count == 1 { return .app(path: prefixMatches[0]) }
        }
        return nil
    }
}
