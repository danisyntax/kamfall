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
    case file(path: String)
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
        "itunes": "Music",
        "apple tv": "TV",
        "chrome": "Google Chrome",
        "vs code": "Visual Studio Code",
        "vscode": "Visual Studio Code",
        "system preferences": "System Settings",
        "settings": "System Settings",
        "files": "Finder",
        "browser": "Safari",
        "notepad": "TextEdit",
        "flstudio": "FL Studio",
        "fl": "FL Studio",
        "full studio": "FL Studio",
        "quicktime": "QuickTime Player",
    ]

    /// Explicit folder aliases (checked before apps when the user says "... folder").
    public static let explicitFolders: [String: String] = [
        "home folder": "", "desktop folder": "Desktop", "documents folder": "Documents",
        "downloads folder": "Downloads", "pictures folder": "Pictures", "music folder": "Music",
        "movies folder": "Movies", "public folder": "Public", "applications folder": "/Applications",
    ]

    /// Spoken folder names -> path under the home folder ("" = home itself),
    /// or an absolute path.
    public static let folders: [String: String] = [
        "home": "", "home folder": "", "desktop": "Desktop", "documents": "Documents", "downloads": "Downloads",
        "pictures": "Pictures", "music": "Music", "movies": "Movies", "public": "Public",
        "applications": "/Applications",
    ]

    /// Names where an installed app takes priority over a home folder of the
    /// same name (e.g. `open "Music"` means Apple Music, not `~/Music`).
    public static let appBeforeFolder: Set<String> = ["music"]

    public static func appDirectories(home: String) -> [String] {
        ["/Applications", "/Applications/Utilities", "/System/Applications", "/System/Applications/Utilities",
         home + "/Applications"]
    }

    /// Document and media files `open "path"` may open. Executables and
    /// bundles (.app, .pkg, .dmg, .command, .sh, .scpt, ...) are never listed.
    public static let documentExtensions: Set<String> = [
        "flp", "als", "logicx", "pdf", "txt", "md", "rtf", "docx", "xlsx", "pptx",
        "pages", "numbers", "key", "csv", "png", "jpg", "jpeg", "heic", "gif",
        "mp3", "wav", "aiff", "m4a", "flac", "mp4", "mov", "mkv",
    ]

    /// Resolve an explicit file path (`/...` or `~/...`) to `.file` only when
    /// it is an existing regular file under the home folder, not hidden, not
    /// a package/bundle, and its extension is on the document allowlist.
    /// Symlinks are resolved first, so a link inside home cannot open
    /// something outside it. Pure; the file system is injected.
    public static func resolveFile(_ raw: String, home: String,
                                   realPath: (String) -> String?,
                                   isFile: (String) -> Bool) -> OpenTarget? {
        let n = raw.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty, !n.contains("\0"), n.hasPrefix("/") || n == "~" || n.hasPrefix("~/") else { return nil }
        let expanded = n.hasPrefix("~") ? home + n.dropFirst() : n
        let standard = (expanded as NSString).standardizingPath
        guard let real = realPath(standard), let homeReal = realPath(home) else { return nil }
        let prefix = homeReal.hasSuffix("/") ? homeReal : homeReal + "/"
        guard real.hasPrefix(prefix) else { return nil }
        let rel = String(real.dropFirst(prefix.count))
        guard !rel.isEmpty else { return nil }
        let parts = rel.split(separator: "/").map(String.init)
        guard !parts.contains(where: { $0.hasPrefix(".") }) else { return nil }
        let ext = (real as NSString).pathExtension.lowercased()
        guard documentExtensions.contains(ext) else { return nil }
        guard isFile(real) else { return nil }
        return .file(path: real)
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
        if let sub = explicitFolders[low] {
            let path = sub.hasPrefix("/") ? sub : sub.isEmpty ? home : home + "/" + sub
            if isFolder(path) { return .folder(path: path) }
        }
        if let alias = appAliases[baseLow] {
            if let hit = findApp(named: alias.lowercased(), in: dirs, list: list) { return .app(path: hit) }
        }
        if appBeforeFolder.contains(baseLow), let hit = findApp(named: baseLow, in: dirs, list: list) {
            return .app(path: hit)
        }
        if let sub = folders[low] {
            let path = sub.hasPrefix("/") ? sub : sub.isEmpty ? home : home + "/" + sub
            if isFolder(path) { return .folder(path: path) }
        }
        guard !n.contains("/") else { return nil }
        if let hit = findApp(named: baseLow, in: dirs, list: list) {
            return .app(path: hit)
        }
        return nil
    }

    /// Match an app bundle by exact name, unambiguous versioned prefix
    /// ("FL Studio" -> "FL Studio 20.app"), or unambiguous normalized
    /// alphanumeric name ("flstudio" -> "FL Studio 20.app").
    public static func findApp(named rawName: String, in dirs: [String], list: (String) -> [String]) -> String? {
        let baseLow = rawName.lowercased()
        let want = baseLow + ".app"
        for dir in dirs {
            if let hit = list(dir).first(where: { $0.lowercased() == want }) {
                return dir + "/" + hit
            }
        }
        // Unambiguous versioned bundle prefix ("FL Studio" -> "FL Studio 20.app").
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
        if prefixMatches.count == 1 { return prefixMatches[0] }
        if prefixMatches.count > 1 { return nil }
        // Normalized alphanumeric match ("flstudio" -> "FL Studio 20.app", "googlechrome" -> "Google Chrome.app").
        let norm = normalizeAppName(baseLow)
        guard norm.count >= 4 else { return nil }
        var normMatches: [String] = []
        for dir in dirs {
            for entry in list(dir) {
                let el = entry.lowercased()
                guard el.hasSuffix(".app") else { continue }
                let stem = String(el.dropLast(4))
                let en = normalizeAppName(stem)
                if en == norm {
                    normMatches.append(dir + "/" + entry)
                }
            }
        }
        if normMatches.count == 1 { return normMatches[0] }
        if normMatches.count > 1 { return nil }
        // Strip trailing version tokens ("FL Studio 20" -> "flstudio") only when unambiguous.
        var baseMatches: [String] = []
        for dir in dirs {
            for entry in list(dir) {
                let el = entry.lowercased()
                guard el.hasSuffix(".app") else { continue }
                let stem = String(el.dropLast(4)).replacingOccurrences(
                    of: #"\s+\d+(\.\d+)*$"#, with: "", options: .regularExpression)
                if normalizeAppName(stem) == norm {
                    baseMatches.append(dir + "/" + entry)
                }
            }
        }
        return baseMatches.count == 1 ? baseMatches[0] : nil
    }

    static func normalizeAppName(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }
}
