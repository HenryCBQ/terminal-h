# Testing

> Part of [AGENTS.md](../../AGENTS.md).

- **swift-testing** (`@Test`, `#expect`, `#require`), one suite per type under test, file named `<Type>Tests.swift`.
- `TerminalCoreTests` covers config decoding and defaults, the config store, snippet placeholders and rendering, the snippet catalog merge, fuzzy matching, palette ranking and the close warning text.
- `SystemProbeTests` covers process names, liveness and the foreground process of a descriptor.
- `TerminalEngineTests` drives libghostty-vt without a window through `@testable import`: bytes in; cells, colours, wide characters, dirty rows, selection, key encoding, OSC 8 links, OSC 52 reads, OSC 133 prompt marks, the scrollbar, scrollback retention, config reapplication, synchronized output (mode 2026) and resize reflow out. It also covers command blocks (`BlockRecorderTests`: OSC 133 events in, blocks with commands, outcomes, output and rows out, plus span layout and row invalidation), `ShellLaunchBuilder`, `VTLinkDetector`, `VTLinkPolicy`, `VTCursorMotion`, paste encoding and box-drawing classification. It never creates a view.
- `PseudoTerminalTests` is the one suite that spawns processes: short `/bin/sh -c` children, never the user's shell or config, each closed by the test. It covers reaping on close, non-blocking writes and the foreground process. Keep every child bounded (`sleep 30` at most, closed by the test).
- **Tests never touch `~/.config/terminal-h` or `UserDefaults.standard`.** Use a temporary directory and `UserDefaults(suiteName: UUID().uuidString)`.
- `bundledSnippetsDecode` reads `Resources/snippets/default.json` directly, so a broken snippet file fails `make test`.
- A bug fixed in `TerminalCore` or the renderer gets a test that fails without the fix.
- UI behaviour has no automated tests yet. Verify it with `make run`, a screenshot, and a clear list of what the user still has to try by hand.
