# Code

> Modules, imports, naming and style. Binding.
> Part of [AGENTS.md](../../AGENTS.md).

## Modules and the direction of dependencies

```
TerminalH ──▶ TerminalUI ──▶ TerminalEngine ──▶ TerminalPty (C)
    │              │    │ │       ├──────────▶ SystemProbe
    │              │    │ │       └──────────▶ TerminalCore
    │              │    │ └──▶ TerminalPanels ──▶ SystemProbe, TerminalCore
    │              │    └────▶ TerminalViewers ─▶ DataFormats, TerminalCore
    └──────────────┴──────────────────────────────┘
```

`TerminalEngine`, `TerminalPanels`, `TerminalViewers` and `TerminalUI` also import `InterfaceKit`, which only knows `TerminalCore`.

| Module           | May import                                                          | Must not import                       |
| ---------------- | ------------------------------------------------------------------- | ------------------------------------- |
| `TerminalCore`   | Foundation                                                          | AppKit, SwiftUI, the engine, any other module |
| `TerminalPty`    | libc (C target: `forkpty`, `TIOCSWINSZ`)                            | everything else                       |
| `SystemProbe`    | Darwin, Foundation, IOKit                                           | AppKit, SwiftUI, every other module   |
| `DataFormats`    | Foundation, Compression                                             | AppKit, SwiftUI, every other module   |
| `InterfaceKit`   | AppKit, TerminalCore                                                | every other module, SwiftUI, WebKit   |
| `TerminalEngine` | Foundation, Darwin, os, AppKit, CoreGraphics, CoreText, GhosttyVt, TerminalPty, SystemProbe, InterfaceKit, TerminalCore | TerminalUI, TerminalPanels, TerminalViewers, SwiftUI |
| `TerminalEngine/Session/` | as `TerminalEngine`, minus AppKit, CoreText and InterfaceKit | AppKit, CoreText, InterfaceKit                    |
| `TerminalPanels` | Foundation, AppKit, CoreGraphics, CoreServices (FSEvents), QuickLookUI, InterfaceKit, TerminalCore, SystemProbe | GhosttyVt, TerminalPty, TerminalEngine, TerminalViewers, TerminalUI, SwiftUI, WebKit |
| `TerminalViewers` | Foundation, AppKit, InterfaceKit, TerminalCore, DataFormats              | GhosttyVt, TerminalPty, SystemProbe, TerminalEngine, TerminalPanels, TerminalUI, SwiftUI, WebKit |
| `TerminalUI`     | Foundation, AppKit, InterfaceKit, TerminalCore, TerminalEngine, TerminalPanels, TerminalViewers, SystemProbe | GhosttyVt, TerminalPty, SwiftUI, WebKit |
| `TerminalH`      | Foundation, AppKit, TerminalCore, TerminalEngine, TerminalUI        | GhosttyVt, TerminalPty                |

`GhosttyVt` is imported with `internal import` (`make arch` rejects a plain or public import) so its C types never leak out of `TerminalEngine`. The engine's public API is `TerminalEngine`, `TerminalSurface`, `TerminalSurfaceDelegate`, `TerminalAction`, `ShellActivity` and `FindState`; `VTSurfaceView` and everything under it are internal.

`make arch` (`scripts/check-architecture.sh`) enforces the table.

## Where new code goes

- **Logic that can be expressed without a window** — parsing, ranking, formatting, config, snippet rendering, syntax highlighting, CSV, JSON, history, completion — goes in `TerminalCore` and gets a test. If you find yourself testing it through a view, it is in the wrong module.
- **Reading the system** (processes, CPU, memory, disks, network, battery, installed apps) without a window goes in `SystemProbe`, with a test.
- **Binary file formats** that need more than Foundation (ZIP, XLSX) go in `DataFormats`, with a test.
- **Anything that calls libghostty-vt (`ghostty/vt.h`)**, the PTY or the CoreText renderer goes in `TerminalEngine`, by concern: `Session/` (one terminal without a view: shell, PTY, I/O queue, paste and focus encoding), `Terminal/` (state, frames), `Shell/` (launch, PTY), `Input/` (keys, mouse, selection), `Rendering/` (font, drawing, box characters), `Surface/` (the view, mouse and keyboard handling, links). A behaviour that does not need a view belongs to `TerminalSession`, not `VTSurfaceView`.
- **A helper two modules need** goes in `InterfaceKit` if it touches AppKit (colours, symbols, menus with closures, key codes, tables, alerts, pointer tracking, the text selection and its copy blink) or in `TerminalCore` if it does not (`Debouncer`, `CancellationFlag`). Look there before writing one; it holds helpers, never app behaviour, copy or theme.
- **Sidebar panels** go in `TerminalPanels`, fed plain values (`SidebarContext`) by `TerminalUI`; they never see the engine.
- **File viewers** go in `TerminalViewers`, behind `FileViewerController`; `TerminalUI` wraps it in `FileViewerPane`. Only text, tables and workbooks get one; everything else is routed out by `FileRoute`.
- **A new kind of pane** is an `NSView` conforming to `WorkspacePane` in `TerminalUI`; splits, focus, close, theming and the status bar then work unchanged.
- **Views and window controllers** go in `TerminalUI`, one feature per folder (`Workspace/`, `Chrome/` for the tab bar, status bar and find bar, `Input/` for the command editor, `Palette/`…).
- **Wiring** — what object owns what, which closure calls which — goes in `TerminalH/AppDelegate.swift`.
- **A new user-facing action** is a new `AppCommand` case with its Spanish `title` and `shortcut`. The menu and the palette pick it up from there; do not add a menu item that bypasses `AppCommand`.

## Style

- `swift format` with the repository's `.swift-format` (4 spaces, 120 columns). `make format` fixes it; `make lint` checks it.
- `public` only what another module needs. Default to `internal`, `private` inside types.
- A source file stays under 500 lines (`make arch` rejects more). Split by responsibility: first an object with its own state and a narrow API (`FileSearchSession`, `CommandSuggestions`, `VTFrameScheduler`, `SidebarHost`), and only then an extension file (`Type+Concern.swift`) for code that needs the type's own state.
- No magic numbers in UI code: named constants in a nested `Layout` or `Copy` enum.
- No force unwraps outside C interop where the C contract guarantees non-null (`strdup`), and no `try!` outside constant regexes.
- libghostty-vt callbacks fire on the io queue while the terminal is locked: never call back into `VTTerminal` from one, and hop with `DispatchQueue.main.async` before touching AppKit.
- Prefer platform APIs to a new dependency ([conventions/supply-chain.md](../conventions/supply-chain.md)).

## Shell scripts

Scripts run under macOS's `/bin/bash` 3.2 (and `get.sh` under `/bin/sh`), sometimes with `LC_ALL=C`. Write `${NAME}` whenever a variable is followed by a non-ASCII character (`${VERSION}…`, `«${NAME}»`): bash 3.2 in the C locale reads those bytes as part of the name and `set -u` aborts.
