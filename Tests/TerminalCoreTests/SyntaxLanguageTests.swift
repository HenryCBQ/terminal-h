import Testing

@testable import TerminalCore

struct SyntaxLanguageTests {
    @Test func detectsByExtensionIgnoringCase() {
        #expect(SyntaxLanguage.detect(fileName: "main.swift", firstLine: nil) == .swift)
        #expect(SyntaxLanguage.detect(fileName: "App.TSX", firstLine: nil) == .typescript)
        #expect(SyntaxLanguage.detect(fileName: "index.mjs", firstLine: nil) == .javascript)
        #expect(SyntaxLanguage.detect(fileName: "/tmp/a/b/lib.rs", firstLine: nil) == .rust)
        #expect(SyntaxLanguage.detect(fileName: "Info.plist", firstLine: nil) == .xml)
        #expect(SyntaxLanguage.detect(fileName: "config.yml", firstLine: nil) == .yaml)
        #expect(SyntaxLanguage.detect(fileName: "fix.patch", firstLine: nil) == .diff)
        #expect(SyntaxLanguage.detect(fileName: "header.hpp", firstLine: nil) == .cpp)
    }

    @Test func detectsSpecialNames() {
        #expect(SyntaxLanguage.detect(fileName: "Dockerfile", firstLine: nil) == .dockerfile)
        #expect(SyntaxLanguage.detect(fileName: "GNUmakefile", firstLine: nil) == .makefile)
        #expect(SyntaxLanguage.detect(fileName: ".zshrc", firstLine: nil) == .shell)
        #expect(SyntaxLanguage.detect(fileName: ".bash_profile", firstLine: nil) == .shell)
        #expect(SyntaxLanguage.detect(fileName: ".env", firstLine: nil) == .dotenv)
        #expect(SyntaxLanguage.detect(fileName: ".env.production", firstLine: nil) == .dotenv)
        #expect(SyntaxLanguage.detect(fileName: ".gitignore", firstLine: nil) == .ini)
        #expect(SyntaxLanguage.detect(fileName: ".editorconfig", firstLine: nil) == .ini)
    }

    @Test func detectsShebangs() {
        #expect(SyntaxLanguage.detect(fileName: "deploy", firstLine: "#!/bin/bash") == .shell)
        #expect(SyntaxLanguage.detect(fileName: "tool", firstLine: "#!/usr/bin/env python3") == .python)
        #expect(SyntaxLanguage.detect(fileName: "run", firstLine: "#!/usr/bin/env node") == .javascript)
        #expect(SyntaxLanguage.detect(fileName: "x", firstLine: "#!/bin/zsh -f") == .shell)
        #expect(SyntaxLanguage.detect(fileName: "x", firstLine: "#!/usr/bin/env -S ruby -w") == .ruby)
    }

    @Test func unknownIsPlain() {
        #expect(SyntaxLanguage.detect(fileName: "notes", firstLine: "hola") == .plain)
        #expect(SyntaxLanguage.detect(fileName: "archive.xyz", firstLine: nil) == .plain)
    }

    @Test func displayNamesAreSpanishWhereNeeded() {
        #expect(SyntaxLanguage.plain.displayName == "Texto")
        #expect(SyntaxLanguage.dotenv.displayName == "Variables de entorno")
        #expect(SyntaxLanguage.javascript.displayName == "JavaScript")
        #expect(Set(SyntaxLanguage.allCases.map(\.displayName)).count == SyntaxLanguage.allCases.count)
    }
}
