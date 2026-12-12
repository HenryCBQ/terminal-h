# Context

> Vocabulary, invariants and the module map. Read before any change that touches behaviour.
> Part of [AGENTS.md](../AGENTS.md).

## Who it is for

One person, a Spanish speaker, on two personally owned Macs (Apple Silicon). The goals, in order: **fast, light, comfortable**. Every feature is weighed against startup time, memory and binary size. Planned features beyond the terminal itself: file browsing, CSV/XLSX viewing and editing, an installed-apps inventory, system and process monitors, and a Warp-like workspace (tab bar, input editor, command blocks). The current state is in [docs/README.md](../docs/README.md) § Hoja de ruta.

## Vocabulary

| Term        | Meaning                                                                                                                          |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------- |
| surface     | One terminal: a PTY, a shell and its renderer. `TerminalSurface` protocol; implemented by `VTSurfaceView`                        |
| engine      | `TerminalEngine`: the facade that creates surfaces and pushes config reloads to them                                             |
| pane        | `TerminalPane`: a surface placed in the UI. Owns the title and working directory shown to the user                              |
| workspace   | `WorkspaceWindowController`: one window, a tree of panes split with `PaneContainer`. Native macOS window tabs group workspaces    |
| command     | `AppCommand`: an app-level action (new tab, split, font size…). Single source of truth for the menu, the palette and shortcuts   |
| snippet     | A shell command template in the palette, with `{{name}}` or `{{name:default}}` placeholders. Bundled in `Resources/snippets/`, extended by the user in `~/.config/terminal-h/snippets.json` |
| block       | One command and its output, delimited by OSC 133 marks. `VTBlockRecorder` keeps them as tracked grid refs; `VTSurfaceView+Blocks` draws, selects and copies them. Human doc: [docs/bloques.md](../docs/bloques.md) |
| danger      | A snippet flag. A dangerous snippet is typed into the terminal but **never executed** from the palette                           |

## Invariants

- **The palette never executes a dangerous snippet.** ⌘↵ on a `danger` snippet types it; the user presses Return.
- **Inserting text uses bracketed paste.** `TerminalSurface.insert` never runs anything; only `submit()` presses Return.
- **The user's files are never overwritten.** `config.json` and `snippets.json` are created once if missing and never rewritten. A `ghostty.conf` or `ghostty.generated.conf` left by an older build is ignored and never deleted.
- **Option types accents by default** (`optionAsMeta = false`). The user writes Spanish on a U.S. layout with dead keys.
- **No network access, telemetry or update checks.** The app talks to nothing but the local shell.

## Module map

```
TerminalCore    Foundation only. Config, snippets, fuzzy search, palette ranking, commands, theme values, command outcome and duration text.
TerminalPty     C. forkpty + window size. Swift cannot fork safely.
TerminalEngine  AppKit + CoreText + libghostty-vt + TerminalPty. Shell launch, parser state, our renderer, input, links, command blocks.
TerminalUI      AppKit. Windows, panes, splits, the palette. Talks to the engine through TerminalSurface.
TerminalH       Executable. Composition root: wires modules, builds the menu from AppCommand.
```

User files live in `~/.config/terminal-h/` (`ConfigLocation.userDefault`). App resources (snippets, `shell-integration/` and the compiled `terminfo/`) live in the bundle's `Contents/Resources`; `TERMINAL_H_RESOURCES` overrides that path and `TERMINAL_H_CONFIG_DIR` overrides the config folder, for development and benchmarks.
