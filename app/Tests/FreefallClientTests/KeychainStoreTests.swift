import Foundation
import FreefallCore
import Testing
@testable import FreefallClient

/// Keychain persistence for provider keys (the test suite sets
/// FREEFALL_KEYCHAIN_SERVICE to a throwaway service).
@Suite(.serialized) struct KamfallKeychainTests {
    @Test func keyRoundTripsThroughKeychainAndIsListedWithoutValue() {
        let account = "KAMFALL_TEST_KEY_\(UUID().uuidString)"
        defer { KeychainStore.delete(account: account) }
        #expect(!KeychainStore.has(account: account))
        #expect(KeychainStore.save("oc_sk_test_value_123456", account: account))
        #expect(KeychainStore.has(account: account))
        #expect(KeychainStore.read(account: account) == "oc_sk_test_value_123456")
        #expect(KeychainStore.accounts().contains(account))
        #expect(KeychainStore.keys(for: [account])[account] == "oc_sk_test_value_123456")
        #expect(KeychainStore.save("oc_sk_replaced_654321", account: account))
        #expect(KeychainStore.read(account: account) == "oc_sk_replaced_654321")
        #expect(KeychainStore.delete(account: account))
        #expect(!KeychainStore.has(account: account))
    }

    @Test func openCodeProviderHasItsOwnKeyAccountAndSpec() {
        let p = BrainLaunch.provider(named: "OpenCode Go")
        #expect(p.vendor == "opencode-go" && p.keyAccount == "OPENCODE_API_KEY")
        #expect(BrainLaunch.spec(provider: "OpenCode Go", model: "deepseek-v4.1-flash")
                == "opencode-go:deepseek-v4.1-flash")
        #expect(BrainLaunch.provider(named: "OpenCode Zen").keyAccount == "OPENCODE_API_KEY")
        #expect(BrainLaunch.provider(named: "OpenCode Server").vendor == "opencode-compatible")
        #expect(BrainLaunch.provider(named: "OpenCode Server").keyOptional)
        #expect(Disclosure.recipient(spec: "opencode-go:deepseek-v4.1-flash") == "OpenCode")
    }
}
