# Code

> Modules, imports, naming and style. Binding.
> Part of [AGENTS.md](../../AGENTS.md).

## Modules and the direction of dependencies

```
TerminalH ──▶ TerminalUI ──▶ TerminalEngine ──▶ TerminalPty (C)
    │              │              └──────────▶ TerminalCore
    └──────────────┴──────────────────────────────▲
```

| Module           | May import                                                          | Must not import                       |
| ---------------- | ------------------------------------------------------------------- | ------------------------------------- |
| `TerminalCore`   | Foundation                                                          | AppKit, SwiftUI, the engine, any other module |
| `TerminalPty`    | libc (C target: `forkpty`, `TIOCSWINSZ`)                            | everything else                       |
| `TerminalEngine` | Foundation, AppKit, CoreText, GhosttyVt, TerminalPty, TerminalCore  | TerminalUI, SwiftUI                   |
| `TerminalUI`     | Foundation, AppKit, TerminalCore, TerminalEngine                    | GhosttyVt, TerminalPty                |
| `TerminalH`      | Foundation, AppKit, TerminalCore, TerminalEngine, TerminalUI        | GhosttyVt, TerminalPty                |

`GhosttyVt` is imported with `internal import` (`make arch` rejects a plain or public import) so its C types never leak out of `TerminalEngine`. The engine's public API is `TerminalEngine`, `TerminalSurface`, `TerminalSurfaceDelegate` and `TerminalAction`; `VTSurfaceView` and everything under it are internal.

`make arch` (`scripts/check-architecture.sh`) enforces the table.

## Where new code goes

- **Logic that can be expressed without a window** — parsing, ranking, formatting, config, snippet rendering — goes in `TerminalCore` and gets a test. If you find yourself testing it through a view, it is in the wrong module.
- **Anything that calls libghostty-vt (`ghostty/vt.h`)**, the PTY or the CoreText renderer goes in `TerminalEngine`, by concern: `Terminal/` (state, frames), `Shell/` (launch, PTY), `Input/` (keys, mouse, selection), `Rendering/` (font, drawing, box characters), `Surface/` (the view, mouse and keyboard handling, links).
- **Views and window controllers** go in `TerminalUI`, one feature per folder (`Workspace/`, `Palette/`…).
- **Wiring** — what object owns what, which closure calls which — goes in `TerminalH/AppDelegate.swift`.
- **A new user-facing action** is a new `AppCommand` case with its Spanish `title` and `shortcut`. The menu and the palette pick it up from there; do not add a menu item that bypasses `AppCommand`.

## Style

- `swift format` with the repository's `.swift-format` (4 spaces, 120 columns). `make format` fixes it; `make lint` checks it.
- `public` only what another module needs. Default to `internal`, `private` inside types.
- No magic numbers in UI code: named constants in a nested `Layout` or `Copy` enum.
- No force unwraps outside C interop where the C contract guarantees non-null (`strdup`), and no `try!` outside constant regexes.
- libghostty-vt callbacks fire on the io queue while the terminal is locked: never call back into `VTTerminal` from one, and hop with `DispatchQueue.main.async` before touching AppKit.
- Prefer platform APIs to a new dependency ([conventions/supply-chain.md](../conventions/supply-chain.md)).
