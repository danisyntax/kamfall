import Foundation

/// Pure rules for verified text entry, shared by the Executor and its tests.
///
/// A field that already holds exactly the intended text is not typed into
/// again: retries and replayed planner lines used to append a second copy
/// ("helloworld" or "show me the report" twice). Legitimate repeated input
/// still works because typing into a new field (different focused element or
/// a different current value) and appending to existing text have a value
/// that differs from the intended text.
public enum TypingGuard {
    /// Normalize AX text the same way the Executor compares values: CRLF to
    /// LF, and non-breaking spaces to plain spaces.
    public static func normalize(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    /// True when the confirmed target field already holds exactly the
    /// intended text, so typing it again would only create a duplicate.
    public static func alreadyPresent(existing: String?, intended: String) -> Bool {
        guard let existing, !intended.isEmpty else { return false }
        return normalize(existing) == normalize(intended)
    }

    /// True when the focused element is a text field we may type into.
    /// Unknown roles (nil/empty) fall back to the OS keyboard path, matching
    /// the Executor's fail-soft AX behavior; secure fields are never typed
    /// into without confirmation (the Executor checks that separately).
    public static func focusIsText(role: String?) -> Bool {
        guard let role, !role.isEmpty else { return true }
        let textRoles: Set<String> = [
            "AXTextField", "AXTextArea", "AXSearchField", "AXComboBox",
            "AXSecureTextField", "AXWebArea",
        ]
        if textRoles.contains(role) { return true }
        // Editable content in Chromium/Electron reports AXGroup with a value
        // and AXTextArea-like behavior; treat document/group as fallback.
        return ["AXGroup", "AXStaticText"].contains(role)
    }

    /// True when a typing result is confirmed: the field value changed in a
    /// way that reflects inserting `intended` into `before` (or already
    /// equaled it, in which case the Executor skipped the duplicate).
    public static func confirmed(before: String?, after: String?, intended: String) -> Bool {
        guard let after, !intended.isEmpty else { return false }
        if alreadyPresent(existing: before, intended: intended), alreadyPresent(existing: after, intended: intended) {
            return true
        }
        let nBefore = normalize(before ?? "")
        let nAfter = normalize(after)
        let nIntended = normalize(intended)
        guard nAfter != nBefore, nAfter.contains(nIntended) else { return false }
        // The inserted text must occur more often than before when the
        // intended text was already part of a larger value.
        return occurrences(of: nIntended, in: nAfter) > occurrences(of: nIntended, in: nBefore)
    }

    static func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var start = haystack.startIndex
        while let r = haystack.range(of: needle, range: start..<haystack.endIndex) {
            count += 1
            start = r.upperBound
        }
        return count
    }
}
