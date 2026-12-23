import Testing
@testable import FreefallCore

@Suite("TypingGuard")
struct TypingGuardTests {
    @Test func exactExistingTextIsNotTypedAgain() {
        #expect(TypingGuard.alreadyPresent(existing: "cats", intended: "cats"))
        #expect(TypingGuard.alreadyPresent(existing: "cats\r\n", intended: "cats\n"))
        #expect(!TypingGuard.alreadyPresent(existing: "catscats", intended: "cats"))
        #expect(!TypingGuard.alreadyPresent(existing: "", intended: "cats"))
        #expect(!TypingGuard.alreadyPresent(existing: nil, intended: "cats"))
    }

    @Test func legitimateRepeatsAndNewFieldsAreAllowed() {
        // Appending the same text to a field that does not already equal it.
        #expect(!TypingGuard.alreadyPresent(existing: "cats", intended: "more cats"))
        // Typing identical text into another field starts from a different
        // value (or an empty field), so it is not suppressed.
        #expect(TypingGuard.alreadyPresent(existing: "hello", intended: "hello"))
        #expect(!TypingGuard.alreadyPresent(existing: "other", intended: "hello"))
        #expect(!TypingGuard.alreadyPresent(existing: "", intended: "hello"))
    }

    @Test func confirmationDetectsInsertAndRejectsNoOp() {
        #expect(TypingGuard.confirmed(before: "", after: "cats", intended: "cats"))
        #expect(TypingGuard.confirmed(before: "cat", after: "catcats", intended: "cats"))
        // An already-exact field is skipped before typing, never confirmed as a new insert.
        #expect(TypingGuard.alreadyPresent(existing: "cats", intended: "cats"))
        #expect(!TypingGuard.confirmed(before: "", after: "", intended: "cats"))
    }

    @Test func focusRoleCheckIsFailSoft() {
        #expect(TypingGuard.focusIsText(role: "AXTextField"))
        #expect(TypingGuard.focusIsText(role: "AXTextArea"))
        #expect(TypingGuard.focusIsText(role: nil))
        #expect(!TypingGuard.focusIsText(role: "AXButton"))
    }
}
