import Foundation
import Testing
@testable import FreefallCore

/// `open "name"`: the line instant commands send for "open Safari" and
/// "open the Downloads folder" (src/freefall/instant.py).
@Suite struct OpenCommandTests {
    @Test func parses() throws {
        #expect(CommandParser.parse("open \"Safari\"")?.command == .open(target: "Safari"))
        #expect(CommandParser.parse("open \"~/Projects\"")?.command == .open(target: "~/Projects"))
        #expect(CommandParser.parse("open \"\"")?.command == nil)
        #expect(CommandParser.parse("Open the app and click Send") == nil)  // prose
        let c = Command.open(target: "Safari")
        #expect(c.verb == "open" && c.isMutating && c.point == nil)
        var held = HeldState()
        #expect(try EventPlanner.plan(c, mapping: nil, held: &held).isEmpty)  // no input events
    }

    let home = "/Homes/me"
    let folders: Set<String> = ["/Homes/me", "/Homes/me/Downloads", "/Homes/me/Desktop", "/Homes/me/Projects", "/Applications"]
    let apps: [String: [String]] = [
        "/Applications": ["Safari.app", "Visual Studio Code.app", "Notes.txt"],
        "/System/Applications": ["System Settings.app", "Notes.app"],
        "/System/Applications/Utilities": ["Terminal.app"],
    ]

    func resolve(_ name: String) -> OpenTarget? {
        OpenTarget.resolve(name, home: home, isFolder: { folders.contains($0) }, list: { apps[$0] ?? [] })
    }

    @Test func resolvesFoldersAndApps() {
        #expect(resolve("downloads") == .folder(path: "/Homes/me/Downloads"))
        #expect(resolve("Desktop") == .folder(path: "/Homes/me/Desktop"))
        #expect(resolve("home") == .folder(path: "/Homes/me"))
        #expect(resolve("applications") == .folder(path: "/Applications"))
        #expect(resolve("~/Projects") == .folder(path: "/Homes/me/Projects"))
        #expect(resolve("~") == .folder(path: "/Homes/me"))
        #expect(resolve("safari") == .app(path: "/Applications/Safari.app"))
        #expect(resolve("visual studio code") == .app(path: "/Applications/Visual Studio Code.app"))
        #expect(resolve("System Settings") == .app(path: "/System/Applications/System Settings.app"))
        #expect(resolve("terminal.app") == .app(path: "/System/Applications/Utilities/Terminal.app"))
        #expect(resolve("Notes") == .app(path: "/System/Applications/Notes.app"))  // never Notes.txt
    }

    @Test func refusesFilesMissingThingsAndTraversal() {
        #expect(resolve("Nonexistent") == nil)
        #expect(resolve("") == nil)
        #expect(resolve("~/Projects/../../../etc") == nil)  // standardized, not a known folder
        #expect(resolve("/etc/passwd") == nil)  // only plain folders, never files
        #expect(resolve("~/Downloads/../Desktop") == .folder(path: "/Homes/me/Desktop"))
        #expect(resolve("Utilities/Terminal") == nil)  // app names have no slash
        #expect(resolve("~someone") == nil)
    }

    @Test func resolvesAppleMusicAndVersionedAppNames() {
        let localFolders: Set<String> = ["/Homes/me", "/Homes/me/Downloads", "/Homes/me/Music", "/Applications"]
        let localApps: [String: [String]] = [
            "/Applications": ["FL Studio 20.app", "Visual Studio Code.app", "Google Chrome.app"],
            "/System/Applications": ["Music.app", "System Settings.app"],
        ]
        func find(_ name: String) -> OpenTarget? {
            OpenTarget.resolve(name, home: home, isFolder: { localFolders.contains($0) }, list: { localApps[$0] ?? [] })
        }
        #expect(find("Apple Music") == .app(path: "/System/Applications/Music.app"))
        #expect(find("Music") == .app(path: "/System/Applications/Music.app"))  // app wins over ~/Music
        #expect(find("music.app") == .app(path: "/System/Applications/Music.app"))
        #expect(find("music folder") == .folder(path: "/Homes/me/Music"))  // explicit folder still opens ~/Music
        #expect(find("FL Studio") == .app(path: "/Applications/FL Studio 20.app"))
        #expect(find("flstudio") == .app(path: "/Applications/FL Studio 20.app"))
        #expect(find("full studio") == .app(path: "/Applications/FL Studio 20.app"))
        #expect(find("vs code") == .app(path: "/Applications/Visual Studio Code.app"))
        #expect(find("chrome") == .app(path: "/Applications/Google Chrome.app"))
        #expect(find("settings") == .app(path: "/System/Applications/System Settings.app"))
        #expect(find("downloads") == .folder(path: "/Homes/me/Downloads"))
        // Ambiguous prefix stays nil rather than guessing the wrong version.
        let both: [String: [String]] = ["/Applications": ["FL Studio 20.app", "FL Studio 21.app"]]
        #expect(OpenTarget.resolve("FL Studio", home: home, isFolder: { _ in false }, list: { both[$0] ?? [] }) == nil)
    }

    @Test func resolvesOnlyAllowedDocumentFilesUnderHome() {
        let real: [String: String] = [
            "/Homes/me": "/Homes/me",
            "/Homes/me/Documents/Dead Fresh.flp": "/Homes/me/Documents/Dead Fresh.flp",
            "/Homes/me/Documents/link.flp": "/Homes/me/Documents/Dead Fresh.flp",
            "/Homes/me/Documents/outside.flp": "/etc/profile.flp",
            "/Homes/me/.hidden.flp": "/Homes/me/.hidden.flp",
            "/Homes/me/Documents/evil.sh": "/Homes/me/Documents/evil.sh",
            "/Homes/me/Documents/Bundle.app": "/Homes/me/Documents/Bundle.app",
        ]
        let files: Set<String> = ["/Homes/me/Documents/Dead Fresh.flp", "/Homes/me/Documents/link.flp",
                                  "/Homes/me/Documents/outside.flp", "/Homes/me/.hidden.flp", "/Homes/me/Documents/evil.sh"]
        func resolveFile(_ raw: String) -> OpenTarget? {
            OpenTarget.resolveFile(raw, home: "/Homes/me", realPath: { real[$0] }, isFile: { files.contains($0) })
        }
        #expect(resolveFile("/Homes/me/Documents/Dead Fresh.flp") == .file(path: "/Homes/me/Documents/Dead Fresh.flp"))
        #expect(resolveFile("~/Documents/link.flp") == .file(path: "/Homes/me/Documents/Dead Fresh.flp"))
        #expect(resolveFile("/Homes/me/Documents/outside.flp") == nil)  // symlink escapes home
        #expect(resolveFile("/Homes/me/.hidden.flp") == nil)  // hidden
        #expect(resolveFile("/Homes/me/Documents/evil.sh") == nil)  // executable not allowlisted
        #expect(resolveFile("/Homes/me/Documents/Bundle.app") == nil)  // bundle / not a file
        #expect(resolveFile("/etc/passwd") == nil)  // outside home
        #expect(resolveFile("Dead Fresh.flp") == nil)  // only explicit paths
        #expect(resolveFile("~/Documents/../Documents/Dead Fresh.flp") == .file(path: "/Homes/me/Documents/Dead Fresh.flp"))
    }
}
