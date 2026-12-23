// swift-tools-version: 6.0
// Freefall macOS client. Builds with Command Line Tools only (no Xcode):
//   swift build && swift test
import Foundation
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

// With Command Line Tools only, swift-testing's Testing.framework lives outside
// the default search path. Add it only when xcode-select points at Command Line
// Tools and the framework is present (no-op under full Xcode).
let cltFrameworks = "/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
func selectedDeveloperDir() -> String? {
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
    task.arguments = ["-p"]
    let pipe = Pipe()
    task.standardOutput = pipe
    task.standardError = FileHandle.nullDevice
    do {
        try task.run()
    } catch {
        return nil
    }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    guard task.terminationStatus == 0, let path = String(data: data, encoding: .utf8) else { return nil }
    return URL(fileURLWithPath: path.trimmingCharacters(in: .whitespacesAndNewlines)).resolvingSymlinksInPath().path
}
let cltDeveloperDir = URL(fileURLWithPath: "/Library/Developer/CommandLineTools").resolvingSymlinksInPath().path
let hasCLTTesting = selectedDeveloperDir() == cltDeveloperDir
    && FileManager.default.fileExists(atPath: cltFrameworks + "/Testing.framework")
// The CLT copy of _Testing_Foundation ships without a module, so the
// Testing+Foundation cross-import overlay is turned off.
let testSwift: [SwiftSetting] = v5 + (hasCLTTesting
    ? [.unsafeFlags(["-F", cltFrameworks, "-Xfrontend", "-disable-cross-import-overlays"])] : [])
let testLink: [LinkerSetting] = hasCLTTesting ? [.unsafeFlags(["-F", cltFrameworks, "-Xlinker", "-rpath", "-Xlinker", cltFrameworks])] : []
// The Command Line Tools toolchain injects search paths under
// /Library/Developer/CommandLineTools/Developer/... that do not exist on a
// CLT-only Mac (Apple bug), producing ld search-path warnings on product
// links. With full Xcode the paths exist; only the CLT fallback silences the
// product-link linker notices. Target source warnings are never suppressed.
let cltLinkNoise: [LinkerSetting] = hasCLTTesting ? [.unsafeFlags(["-Xlinker", "-w"])] : []

let coreTarget: Target = .target(
    name: "FreefallCore",
    swiftSettings: v5,
    linkerSettings: cltLinkNoise
)
let clientTarget: Target = .target(
    name: "FreefallClient",
    dependencies: ["FreefallCore"],
    swiftSettings: v5,
    linkerSettings: [
        .linkedFramework("ScreenCaptureKit"),
        .linkedFramework("AVFoundation"),
        .linkedFramework("Speech"),
        .linkedFramework("ApplicationServices"),
        .linkedFramework("AppKit"),
        .linkedFramework("Carbon"),
        .linkedFramework("CoreAudio"),
        .linkedFramework("AudioToolbox"),
        .linkedFramework("ServiceManagement"),
    ] + cltLinkNoise
)
let appTarget: Target = .executableTarget(
    name: "FreefallApp",
    dependencies: ["FreefallCore", "FreefallClient"],
    swiftSettings: v5,
    linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("Security")] + cltLinkNoise
)
let clientCliTarget: Target = .executableTarget(
    name: "freefall-client",
    dependencies: ["FreefallCore", "FreefallClient"],
    swiftSettings: v5,
    linkerSettings: cltLinkNoise
)
let fixtureTarget: Target = .executableTarget(
    name: "FixtureApp",
    swiftSettings: v5,
    linkerSettings: cltLinkNoise
)
let appTests: Target = .testTarget(
    name: "FreefallAppTests",
    dependencies: ["FreefallApp"],
    swiftSettings: testSwift,
    linkerSettings: testLink + cltLinkNoise
)
let coreTests: Target = .testTarget(
    name: "FreefallCoreTests",
    dependencies: ["FreefallCore"],
    swiftSettings: testSwift,
    linkerSettings: testLink + cltLinkNoise
)
let clientTests: Target = .testTarget(
    name: "FreefallClientTests",
    dependencies: ["FreefallCore", "FreefallClient"],
    swiftSettings: testSwift,
    linkerSettings: testLink + cltLinkNoise
)

let package = Package(
    name: "Freefall",
    platforms: [.macOS(.v14)],
    products: [
        // Core/Client are internal SwiftPM targets (linked into the apps and
        // tests). Not exporting static-library products avoids libtool's
        // CLT-only -L path warning; the targets are still separate modules.
        .executable(name: "FreefallApp", targets: ["FreefallApp"]),
        .executable(name: "freefall-client", targets: ["freefall-client"]),
        .executable(name: "FixtureApp", targets: ["FixtureApp"]),
    ],
    targets: [coreTarget, clientTarget, appTarget, clientCliTarget, fixtureTarget, appTests, coreTests, clientTests]
)
