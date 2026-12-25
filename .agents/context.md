# Context

> Vocabulary, invariants and the module map. Read before any change that touches behaviour.
> Part of [AGENTS.md](../AGENTS.md).

## Who it is for

One person, a Spanish speaker, on two personally owned Macs (Apple Silicon). The goals, in order: **fast, light, comfortable**. Every feature is weighed against startup time, memory and binary size. Beyond the terminal it has file browsing with git status, file viewers (CSV and XLSX editable), an installed-apps inventory, system and process monitors, and a Warp-like workspace (tab bar, input editor, command blocks); next is phase G (profiles, notifications, session restore). The current state is in [docs/README.md](../docs/README.md) § Hoja de ruta.

## Vocabulary

| Term        | Meaning                                                                                                                          |
| ----------- | -------------------------------------------------------------------------------------------------------------------------------- |
| surface     | One terminal: a PTY, a shell and its renderer. `TerminalSurface` protocol; implemented by `VTSurfaceView`                        |
| engine      | `TerminalEngine`: the facade that creates surfaces and pushes config reloads to them                                             |
| session     | `TerminalSession`: one terminal without a view (shell, PTY, libghostty-vt, I/O queue, blocks, foreground process). `VTSurfaceView` draws one |
| pane        | Anything placed in the pane tree, conforming to `WorkspacePane` (title, working directory, running process, shell activity, focus, terminate, theme). `TerminalPane` wraps a surface, its input editor and its find bar; `FileViewerPane` wraps a viewer |
| activity    | `ShellActivity`: whether the shell is at its prompt, what runs, how the last command ended. Derived from OSC 133 blocks; drives the tab icon and dot, the status bar and the input editor |
| input editor | `CommandInputView`: a native text view under the terminal, shown only while the shell is at its prompt with shell integration on. It is the only input while shown: the surface hides its cursor (`inputEditorActive`) and redirects keys and clicks to it. Submits through `TerminalSurface.execute`. Shows the user's own prompt, rendered by the hooks in `Resources/shell/{zsh,bash,fish}` into a per-session temp file, above the text; the grid keeps only `❯ ` (zsh, fish, bash ≥ 4.4) |
| viewer      | `FileViewerController` in `TerminalViewers`: code, JSON, Markdown (links to other files open them), CSV and XLSX (both editable). Every other type leaves the app through `FileRoute`. Opened by ⌘click on a path, `th file`, ⌘O or the explorer. An unedited one is a preview: the next file takes its tab unless opened with ⌘click |
| sidebar     | The collapsible left column of a workspace (⌘B), built on first use: files, system, processes, apps. Views live in `TerminalPanels`; nothing is sampled while it is hidden |
| workspace   | `WorkspaceWindowController`: one window with its own tabs (`WorkspaceTab`, drawn by `TabBarView`), each a tree of panes split with `PaneContainer`. Native macOS window tabs are disabled |
| theme       | A `ThemePalette` from `ThemePalette.all`, applied app-wide by `AppTheme.apply` and pushed to the engine |
| command     | `AppCommand`: an app-level action (new tab, split, font size…). Single source of truth for the menu, the palette and shortcuts   |
| snippet     | A shell command template in the palette, with `{{name}}` or `{{name:default}}` placeholders (a name starts with a letter, digit or `_`, so `${{ x }}` and `{{.x}}` stay literal); values are shell-quoted for where the placeholder sits, `{{name*}}` inserts raw. Bundled in `Resources/snippets/`, extended by the user in `~/.config/terminal-h/snippets.json` |
| block       | One command and its output, delimited by OSC 133 marks. `VTBlockRecorder` keeps them as tracked grid refs; `VTSurfaceView+Blocks` draws, selects and copies them. Human doc: [docs/bloques.md](../docs/bloques.md) |
| danger      | A snippet flag. A dangerous snippet is typed into the terminal but **never executed** from the palette                           |

## Invariants

- **The palette never executes a dangerous snippet.** ⌘↵ on a `danger` snippet types it; the user presses Return.
- **Inserting text uses bracketed paste.** `TerminalSurface.insert` never runs anything; only `submit()` presses Return.
- **The user's files are never overwritten.** `config.json` and `snippets.json` are created once if missing and never rewritten, with one exception: choosing a theme in the palette or the menu rewrites only the `"theme"` key of `config.json` by a textual edit (`ConfigText.setting`). A file opened in a viewer is written only on ⌘S. A `ghostty.conf` or `ghostty.generated.conf` left by an older build is ignored and never deleted.
- **Option types accents by default** (`optionAsMeta = false`). The user writes Spanish on a U.S. layout with dead keys.
- **No network access, telemetry or update checks.** Besides the shell, the app only runs local read-only tools for the sidebar (`git status`, `nettop`, `brew list`). The Markdown viewer never loads remote images.
- **Killing a process always asks first.** The process list's terminate and force-quit actions confirm.
- **Nothing waits on the shell.** PTY writes are non-blocking and queued; neither the main thread nor the io queue ever blocks on a program that does not read.
- **Closing never silently kills work.** Closing a pane, a window or the app asks first when a program other than the idle shell holds the terminal (`CloseWarning`).
- **⌘-click hands only `http`, `https` and `mailto` URLs to the system.** `file://` links and plain paths go through `FileRoute`: text and workbooks open in a viewer tab, other documents in their default app (a folder in a new terminal tab); anything else beeps (`VTLinkPolicy`).
- **Opening a file never runs it.** Executables, installers, bundles and Finder aliases are revealed in Finder, never opened; archives and disk images too, because opening them unpacks or mounts them.

## Module map

```
TerminalCore    Foundation only. Config, snippets, fuzzy search, palette ranking, commands, theme values, command outcome and duration text, multi-cursor edits,
                syntax highlighting, formats (JSON, Markdown links, text codec, line starts, file stamps), CSV and table model,
                shell history, completion and quoting, prompt text, the app bundle of a process.
TerminalPty     C. forkpty + window size. Swift cannot fork safely.
SystemProbe     Darwin + IOKit. Processes, ports (TCP/UDP), traffic (nettop), CPU, GPU, memory, disks, network, battery, Mac info,
                apps, Homebrew, file listing, folder sizes and the file search index (fts), git status, bounded commands.
DataFormats     Foundation + Compression. ZIP and XLSX: read with budgets, patch-on-save.
TerminalEngine  AppKit + CoreText + libghostty-vt + TerminalPty + SystemProbe. TerminalSession (no AppKit), shell launch, parser state, our renderer, input, links, paste safety, command blocks.
TerminalPanels  AppKit. Sidebar views, fed plain values; never sees the engine.
TerminalViewers AppKit. File viewers behind FileViewerController, and FileRoute (viewer, default app or Finder); never sees the engine.
TerminalUI      AppKit. Windows, panes (WorkspacePane), splits, the sidebar, close confirmation, the palette. Talks to the engine through TerminalSurface.
TerminalH       Executable. Composition root: wires modules, builds the menu from AppCommand.
```

User files live in `~/.config/terminal-h/` (`ConfigLocation.userDefault`). App resources (snippets, `shell-integration/`, the prompt hooks in `shell/`, the compiled `terminfo/`, the icon and `THIRD_PARTY_NOTICES.md`) live in the bundle's `Contents/Resources`; `TERMINAL_H_RESOURCES` overrides that path and `TERMINAL_H_CONFIG_DIR` overrides the config folder, for development and benchmarks.
