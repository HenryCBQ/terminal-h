import Testing

@testable import TerminalCore

struct AppBundleTests {
    @Test func findsTheOutermostBundleOfAHelper() throws {
        let helper =
            "/Applications/Claude.app/Contents/Frameworks/Claude Helper (Renderer).app/Contents/MacOS/Claude Helper (Renderer)"
        let bundle = try #require(AppBundle.containing(executable: helper))
        #expect(bundle.path == "/Applications/Claude.app")
        #expect(bundle.name == "Claude")
        #expect(!bundle.isMainExecutable(helper))
    }

    @Test func recognisesTheMainExecutable() throws {
        let main = "/Applications/Música.app/Contents/MacOS/Music"
        let bundle = try #require(AppBundle.containing(executable: main))
        #expect(bundle.name == "Música")
        #expect(bundle.isMainExecutable(main))
        #expect(!bundle.isMainExecutable("/Applications/Música.app/Contents/MacOS/Tools/agent"))
        #expect(!bundle.isMainExecutable("/Applications/Música.app/Contents/MacOS/"))
    }

    @Test func handlesBundlesOutsideApplicationsAndUppercaseSuffixes() {
        let finder = AppBundle.containing(executable: "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder")
        #expect(finder?.path == "/System/Library/CoreServices/Finder.app")
        #expect(AppBundle.containing(executable: "/Users/me/Apps/Tool.APP/Contents/MacOS/tool")?.name == "Tool")
    }

    @Test func ignoresPathsWithoutABundle() {
        #expect(AppBundle.containing(executable: "/bin/zsh") == nil)
        #expect(AppBundle.containing(executable: "/opt/homebrew/bin/node") == nil)
        #expect(AppBundle.containing(executable: "/Applications/Odd.app") == nil)
        #expect(AppBundle.containing(executable: "/Users/me/.app/bin/tool") == nil)
        #expect(AppBundle.containing(executable: "relative/X.app/Contents/MacOS/X") == nil)
        #expect(AppBundle.containing(executable: "") == nil)
    }
}

struct AppBundleCacheTests {
    @Test func answersLikeTheParserAndRemembersMisses() {
        let cache = AppBundleCache()
        let main = "/Applications/Notes.app/Contents/MacOS/Notes"
        #expect(cache.bundle(containing: main) == AppBundle.containing(executable: main))
        #expect(cache.bundle(containing: "/bin/zsh") == nil)
        #expect(cache.bundle(containing: main)?.name == "Notes")
        #expect(cache.count == 2)
    }

    @Test func forgetsPathsNotSeenSinceTheLastRound() {
        let cache = AppBundleCache()
        _ = cache.bundle(containing: "/bin/zsh")
        _ = cache.bundle(containing: "/bin/ls")
        cache.forgetUnused()
        #expect(cache.count == 2)
        _ = cache.bundle(containing: "/bin/ls")
        cache.forgetUnused()
        #expect(cache.count == 1)
    }
}
