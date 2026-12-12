# Testing

> Part of [AGENTS.md](../../AGENTS.md).

- **swift-testing** (`@Test`, `#expect`, `#require`), one suite per type under test, file named `<Type>Tests.swift`.
- `TerminalCoreTests` covers config decoding and defaults, the config store, snippet placeholders and rendering, the snippet catalog merge, fuzzy matching and palette ranking.
- `TerminalEngineTests` drives libghostty-vt without a window through `@testable import`: bytes in; cells, colours, wide characters, dirty rows, selection, key encoding, OSC 8 links, OSC 52 reads, OSC 133 prompt marks, the scrollbar and resize reflow out. It also covers command blocks (`BlockRecorderTests`: OSC 133 events in, blocks with commands, outcomes, output and rows out, plus span layout), `ShellLaunchBuilder`, `VTLinkDetector` and box-drawing classification. It never spawns a PTY or creates a view.
- **Tests never touch `~/.config/terminal-h` or `UserDefaults.standard`.** Use a temporary directory and `UserDefaults(suiteName: UUID().uuidString)`.
- `bundledSnippetsDecode` reads `Resources/snippets/default.json` directly, so a broken snippet file fails `make test`.
- A bug fixed in `TerminalCore` or the renderer gets a test that fails without the fix.
- UI behaviour has no automated tests yet. Verify it with `make run`, a screenshot, and a clear list of what the user still has to try by hand.
