# Decisions

> Deliberate choices that look wrong, or look improvable, from the code alone. Read this before "fixing" one of them.
> Part of [AGENTS.md](../AGENTS.md).

An entry belongs here only if an agent reading the code could reasonably undo it. When a decision is reversed, rewrite the entry — do not keep both.

## Swift and AppKit, not Rust, Electron or SwiftUI

- **Decision:** native Swift with AppKit, packaged with SwiftPM.
- **Why:** the goals are startup time, memory and native macOS behaviour (IME, tabs, menus, accessibility). AppKit gives all of them with no runtime to ship. SwiftUI adds layout cost and is weak at text input and custom first-responder handling, which a terminal lives on.
- **Consequence:** do not add SwiftUI views or a web view for the main UI.

## One engine: libghostty-vt with our own renderer

- **Decision:** the terminal is libghostty-vt (stable C ABI) for parsing and state, with our own PTY (`TerminalPty`), CoreText renderer, input, selection gestures, links and scroll indicator in `TerminalEngine`. GhosttyKit (Ghostty's embedding API and Metal renderer) was removed.
- **Why:** GhosttyKit is closed: it exposes no cells or OSC 133 marks, which Warp-style blocks, the input editor and click-to-move need, and it needs the Metal Toolchain to build. Measured on this Mac (median of 4 runs, same window) before the removal: the vt engine starts the shell in 114 ms vs 159 ms, idles at 80 MB vs 91 MB, and drains `cat` of 25 MB in 0.21 s vs 0.16 s. The app went from 19 MB to 3 MB. Full analysis in [docs/motor-terminal.md](../docs/motor-terminal.md).
- **Consequence:** throughput on huge outputs is slightly lower than Ghostty's, and there are no ligatures (cells are drawn glyph by glyph). Do not bring GhosttyKit back for one feature; port the feature.

## libghostty-vt hides its internals

- **Decision:** `scripts/build-ghostty-vt.sh` prelinks `libghostty-vt.a` with `ld -r -exported_symbols_list` so only `_ghostty_*` symbols stay global.
- **Why:** it embeds Ghostty's C++ SIMD helpers and highway dispatch; exported, they collided with GhosttyKit's copy and crashed it, and they could collide with any other library that embeds the same code. It also shrinks the library from 12.8 MB to 3.1 MB.
- **Consequence:** keep the prelink step.

## The vt renderer draws box characters itself

- **Decision:** `VTBoxDrawing` draws U+2500–U+259F (lines, double lines, rounded corners, blocks, shades) as geometry instead of font glyphs.
- **Why:** font glyphs do not fill a cell whose height includes line spacing, so boxes from htop, vim and Claude Code render dashed. Ghostty does the same.
- **Consequence:** new box-like ranges (Powerline, braille) belong there, with a test in `BoxDrawingTests`.

## Command blocks are drawn over the grid

- **Decision:** a block is decoration over the terminal grid: a divider, a tint, a bar in the left padding and a badge in free cells of the prompt row. Rows are never inserted or resized, and positions are libghostty-vt tracked grid refs taken when each OSC 133 event arrives.
- **Why:** the grid stays uniform, so mouse mapping, selection, reflow and scrollback keep working unchanged and drawing costs nothing extra. Tracked refs follow scrolling, pruning and resize without bookkeeping. The command text is read from the cells marked as input, because zsh's integration does not send it and the prompt's right side must not leak in.
- **Consequence:** blocks need shell integration and do nothing on the alternate screen. A repeated prompt start without a command keeps the earliest prompt row, so a two-line prompt redrawn at line-init stays one block. Do not render blocks as separate views or add padding rows; a Warp-style card layout would be its own decision.

## Ghostty is built in the user cache

- **Decision:** `scripts/build-ghostty-vt.sh` clones and builds in `~/.cache/terminal-h/ghostty-vt-src` (override with `TERMINAL_H_BUILD_DIR`), copies the library and the shell integration into `vendor/`, then deletes the source tree (over 1 GB) unless `TERMINAL_H_KEEP_ENGINE_SOURCE=1`.
- **Why:** this repository lives on an HFS+ volume mounted with `noowners`; Zig's package manager hashes file permissions and fails there.
- **Consequence:** do not move the build into the repo. `vendor/` is git-ignored and rebuilt per machine.

## Swift 5 language mode

- **Decision:** every target sets `.swiftLanguageMode(.v5)` on a Swift 6 toolchain.
- **Why:** libghostty-vt callbacks and PTY reads run on an io queue and hop to the main queue by hand; strict concurrency would demand annotations on every AppKit type for no runtime gain.
- **Consequence:** keep main-thread work explicit (`DispatchQueue.main.async`). Moving to Swift 6 mode is its own change, module by module, starting with `TerminalCore`.

## Free signing: a local self-signed certificate, ad hoc as fallback

- **Decision:** the app is built from source on each Mac, or downloaded prebuilt from GitHub Releases (see § Prebuilt releases). `scripts/make-signing-cert.sh` creates a self-signed code-signing identity, "terminal-h firma local", in the login keychain; `install.sh` runs it before every build (it does nothing when the identity exists; `TERMINAL_H_SKIP_CERT=1` skips it) and `make cert` runs it alone. `build-app.sh` signs with that identity when present and ad hoc (`codesign --sign -`) otherwise. No Developer ID, no notarization.
- **Why a certificate at all:** an ad-hoc designated requirement is the binary's hash, so every rebuild looks like a new app to TCC and macOS asks for folder and accessibility permissions again. With a certificate the requirement is `certificate leaf = H"…"`, stable across rebuilds.
- **Why:** personal use on two personally owned Macs; the user declined the paid Apple Developer program. A locally built app is not quarantined, so Gatekeeper does not block it.
- **Consequence:** do not add notarization or Sparkle.

## Option types accents by default

- **Decision:** `optionAsMeta` defaults to `false`.
- **Why:** with it on, ⌥E and ⌥N stop being dead keys and Spanish accents and ñ cannot be typed on a U.S. layout.
- **Consequence:** shell bindings that want Alt (`⌥←` word jumps in zsh) need either this flag or explicit keybindings. Do not flip the default.

## The palette inserts with bracketed paste, then presses Return

- **Decision:** `insert` writes the text through `ghostty_paste_encode` (bracketed when the shell asked for it) and `submit` writes a carriage return (0x0D).
- **Why:** pasting a multi-line snippet must not execute line by line; zsh shows it for review. A bare CR is exactly what the Return key sends without keyboard-protocol modes.
- **Consequence:** do not "simplify" run into inserting `text + "\n"`.

## Shell integration and terminfo are Ghostty's

- **Decision:** the app ships Ghostty's shell integration scripts (copied from the pinned `VT_TAG`) in `Contents/Resources/shell-integration` and its `xterm-ghostty` terminfo, compiled with `tic -x` from `Resources/terminfo/xterm-ghostty.terminfo`. `ShellLaunchBuilder` injects them like Ghostty does: `ZDOTDIR` for zsh, `XDG_DATA_DIRS` for fish, `--posix` + `ENV` for bash (but not `/bin/bash` 3.2, which the scripts do not support).
- **Why:** OSC 133 prompt marks (click-to-move, command blocks, the input editor), OSC 7 working directory and titles for zsh, bash and fish without maintaining our own scripts. libghostty-vt implements exactly what `xterm-ghostty` declares.
- **Consequence:** `scripts/build-app.sh` fails without `vendor/shell-integration`. Without the compiled terminfo the shell falls back to `TERM=xterm-256color`.

## Scrollback has a byte cap as well as a line count

- **Decision:** `VTTerminal` sets `GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_LINES` from `scrollback` **and** `GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES` to `VTTerminal.scrollbackByteLimit` (128 MB; 0 when `scrollback` is 0).
- **Why:** libghostty-vt applies whichever limit is hit first, and the byte limit defaults to 10,000 bytes (one ~400 KB page). With only the line count set, a terminal kept ~1,000 lines at 80 columns and ~330 at 160. The cap stops a runaway program from eating memory in a wide window.
- **Consequence:** do not drop either call. Peak memory after a large `cat` is now ~50 MB higher than before; that is the history the user asked for.

## PTY writes never block

- **Decision:** the PTY master is `O_NONBLOCK`. `PseudoTerminal.write` writes what the kernel takes and queues the rest behind a `DispatchSourceWrite`; the descriptor is closed only after both the read and write sources are cancelled. `close()` sends `SIGHUP` and reaps the child on a utility queue, escalating to `SIGKILL` after `hangupGrace`.
- **Why:** a blocking write on the main thread froze the app when pasting into a program in raw mode that was not reading, and replies written from libghostty-vt callbacks (under the terminal lock, on the io queue) could deadlock reading and writing. Closing without `waitpid` left a zombie per closed pane.
- **Consequence:** never write to the descriptor directly; go through `write`. Never add a blocking `waitpid` on the main thread.

## Frames follow the display, and synchronized output holds them

- **Decision:** output only marks a refresh as pending; a paused-when-idle `CADisplayLink` on the surface reads the frame once per screen refresh. While a program holds rendering with mode 2026 (`GHOSTTY_TERMINAL_OPT_RENDER_HOLD`), refreshes are skipped for up to `renderHoldTimeout` (1 s).
- **Why:** one main-queue refresh per PTY chunk redrew more often than the screen and contended for the terminal lock under heavy output. Claude Code and other TUIs wrap frames in mode 2026; drawing in the middle showed half-written screens. The timeout protects against a program that never releases the hold, as Ghostty does.
- **Consequence:** call `scheduleRefresh()`, never `refresh()` directly. A surface outside a window has no display link and refreshes immediately.

## ⌘-click opens only web and mail links

- **Decision:** `VTLinkPolicy` opens `http`, `https` and `mailto` outside the app, hands `file://` links to the viewer (see below), and rejects every other scheme. Holding ⌘ over a link shows its destination as a tooltip.
- **Why:** an OSC 8 link shows one text and can point anywhere, including `file:///…/Something.app` or a custom URL scheme that launches an app.
- **Consequence:** widen the list only for a scheme that cannot run code.

## The sidebar is AppKit and built on first use

- **Decision:** the window content is the workspace view controller until ⌘B; the first toggle wraps it in an `NSSplitViewController` with a sidebar item. Sidebar views live in `TerminalPanels` and receive plain values (`SidebarContext`).
- **Why:** nothing should cost startup time until it is used, and panels must not depend on the engine. AppKit gives the native sidebar material and collapse animation without SwiftUI.
- **Consequence:** do not create the split view eagerly. A panel that needs terminal data gets it through `TerminalUI`.

## ⌘-click on a file path opens a viewer, not Finder

- **Decision:** `VTLinkPolicy.file` (for `file://` links and plain paths found by `VTPathDetector`) asks the delegate to open the file; for text, tables and workbooks `TerminalUI` opens it in a new tab holding a `FileViewerPane`, or focuses the tab where it is already open (paths compared after resolving symlinks); a folder opens a new terminal tab. Paths resolve against the terminal's working directory and must exist.
- **Why:** reading a file the terminal just mentioned (an error at `src/app.swift:42`, a CSV a script wrote) is the common case; Finder was a detour. Opening a viewer runs nothing.
- **Consequence:** the viewer never executes a file. `.app` bundles and other packages are folders, so they open a terminal tab; executables are revealed in Finder.

## Tabs are drawn by the app, not by macOS

- **Decision:** native window tabs are disabled (`tabbingMode = .disallowed`). A window holds `WorkspaceTab`s, each with its own `PaneContainer`, drawn by `TabBarView` in the title bar area (`titleVisibility = .hidden`, full-size content).
- **Why:** native tabs cannot show the program's icon, a running or failed dot, or sit next to a sidebar button, and they look like Terminal.app. The target look is Warp-like: one dark chrome strip with pill tabs.
- **Consequence:** ⌘T, ⌘1–9, ⇧⌘]/[ and drag reordering are ours to maintain. Menu items for tabs go through `AppCommand`.

## The input editor is a text view that types into the shell

- **Decision:** while the shell is at its prompt (OSC 133) and `inputEditor` and `shellIntegration` are on, a native `NSTextView` under the terminal takes the keyboard, and the surface hides its cursor and sends clicks and keys to it. Return calls `TerminalSurface.execute`: ⌃E ⌃U to clear the shell's line, then the command typed as plain bytes and CR in one write. Only a multi-line command goes as a bracketed paste, with CR 50 ms later. The shell's own prompt, history and expansion stay in charge. It hides 0.15 s after a command starts, so fast commands do not flicker it; during that delay it is dimmed and read-only, and keys already go to the program (a `sudo` password typed at once must never land in the editor). The hide resizes the grid, so a full-screen program gets one SIGWINCH right after it starts: accepted, because every such program redraws on resize and the alternatives cost more (hiding at once flickers on every quick command; reserving the editor's rows wastes them under vim or Claude Code).
- **Why typed, not pasted:** paste-then-CR lost the CR and a character under zsh's `bracketed-paste-magic` (oh-my-zsh), leaving half-sent commands in the shell's line, which then showed as a second place to type.
- **Why:** a Mac text field gives selection, ⌘Z, multi-line editing and mouse placement for free, without replacing the user's shell or its config. Sending through the shell keeps aliases, functions and `HISTFILE` working.
- **Consequence:** the editor never runs a command itself. Without OSC 133 (another shell, `ssh` to a host without integration) the terminal behaves as before. Keys with ⌘ or ⌃ that the editor does not handle still reach the menu or the terminal.

## Unknown commands are not painted red

- **Decision:** the editor makes a command bold and green when it is found on the search path or is a builtin, and leaves it plain otherwise.
- **Why:** aliases and functions live in the shell and cannot be known without asking it; red on every alias would be a false alarm.
- **Consequence:** the search path is read once, off the main thread, from `PATH`, `/etc/paths`, `/etc/paths.d` and the usual Homebrew folders.

## Choosing a theme edits one key of config.json

- **Decision:** picking a theme in the palette or the menu replaces or inserts only the `"theme"` string in `config.json`, textually, and leaves the rest of the file byte for byte.
- **Why:** the config is the user's file; re-encoding it would reorder keys and drop their formatting. A theme picker that does not persist would surprise.
- **Consequence:** no other setting is written by the app. If the edit would produce invalid JSON, nothing is written.

## The shell prompt lives above the input editor

- **Decision:** with the input editor on, zsh starts through `Resources/shell/zsh` (`ZDOTDIR`), which sources Ghostty's integration and then `terminal-h.zsh`. That script prepends `_th_precmd` to `_ghostty_precmd`, so it runs after every theme hook: it renders the user's `PS1` with `print -P` into `TERMINAL_H_PROMPT_FILE` and sets `PS1` to a one-character marker. The pane reads the file on each prompt and draws it above the editor; `PromptText` parses its SGR colours.
- **Why:** the user found the full Starship prompt repeated in the output confusing ("parecen dos terminales"); the context belongs where the next command is typed, as in Warp. Rendering the user's own prompt keeps every theme working without reimplementing git, Node or cloud detection.
- **Why a file, not an OSC:** libghostty-vt does not hand unknown OSC sequences to the embedder; the file is written in `precmd`, before the OSC 133 mark that makes the app read it.
- **bash and fish:** bash (Homebrew, 4.4+) loads `Resources/shell/bash/terminal-h.bash` through `ENV`; it sources Ghostty's script and wraps `__ghostty_precmd` so the prompt is rendered with `${PS1@P}`. fish loads `Resources/shell/fish/vendor_conf.d/00-terminal-h.fish` through `XDG_DATA_DIRS`; the `00-` prefix makes its `fish_prompt` handler run before Ghostty's 133;A mark. Every hook copies `TERMINAL_H_PROMPT_FILE` into a shell variable and removes it from the environment, so programs started from the shell never see it.
- **Limits:** macOS `/bin/bash` 3.2 has no integration and keeps its prompt in the grid. Turning `inputEditor` off needs a new tab.

## Default font size 14, zoom of the chrome

- `fontSize` defaults to 14; the command editor uses `fontSize + 1`. ⌘+/⌘- scale every chrome element through `AppTheme.scale`; the sidebar follows at 60 % (`AppTheme.sidebarScale`) and is rebuilt 0.35 s after the last zoom step, because it grew out of proportion and rebuilding it on every step made zoom stutter.
- With a file viewer active, ⌘+/⌘-/⌘0 zoom the document instead (`FileViewerController.zoom`); a viewer with nothing to zoom hands them back to the app. Text zoom (code, Markdown, tables) multiplies the app font and is remembered. Pinch follows the same path. The user found viewers stuck at a fixed size.
- The terminal cell is 1.12 times the font height (`VTFont.lineSpacing`), and box drawing fills the cell, so frames stay joined. The user found the interface uncomfortable and the text cramped; do not go back to the bare font height to gain rows.

## Folder sizes in the explorer

- **Decision:** the explorer shows each file's logical size and each visible folder's allocated size, measured recursively by `FolderSizeCache` with `fts` (`FileTreeWalk`, `st_blocks`, one volume) on a user-initiated concurrent queue, four folders at a time, only for displayed rows. Measuring a folder also records the size of each immediate subfolder. A folder over 400 000 items stops early and shows "> size". Sizes are keyed by the symlink-resolved path and are stale-while-revalidate: a change marks the folder and its ancestors stale, the last size stays on screen, and a walk in progress is never restarted. A stale folder rests 3 s, or 20 times what it took to measure (up to 120 s), before it is measured again. Sizes survive navigation and hiding the panel; measuring pauses while it is hidden.
- **Why:** what felt slow was not the walk but throwing sizes away when navigating and restarting walks on every change, so a busy folder never finished. `getattrlistbulk` was measured at only 15–20 % faster than `fts` and was not worth it. Unreadable folders are remembered, or they would be measured forever.

## Per-process network usage comes from nettop

- **Decision:** the Procesos panel reads per-process traffic by running `/usr/bin/nettop -P -L 1 -n -x -J bytes_in,bytes_out` (`ProcessTrafficSampler`) off the main thread, only while the section is visible, at most every 5 s, and turns cumulative byte counters into rates from deltas keyed by PID. The baseline is dropped when the section is hidden, so a rate never spans the time it was not visible. The System and Procesos samplers are shared by every window (`SharedSampler`): they run while at least one such panel is actually visible (window occlusion and app hide count), and are recreated, first reading dropped, when the last one goes away.
- **Why:** macOS has no public per-process network API; `nettop` ships with the system and reads the same private NetworkStatistics source as Activity Monitor, without entitlements.
- **Cost:** measured on the user's Mac: about 8 ms wall time and 15 ms of CPU (user + system) per run, averaged over 10 runs, roughly 0.3 % of one core at a 5 s interval. A 3 s watchdog kills a hung `nettop`.
- **Consequence:** the first rates appear one interval after opening the section. If a macOS update changes the CSV, the parser drops lines it does not understand and the column stays empty.

## The process list has a fixed order

- **Decision:** the Procesos panel sorts by name by default: app groups and app rows first, then loose processes, each alphabetical (case- and accent-insensitive), children alphabetical. Sorting by network, CPU, memory or PID is a header click and keeps apps first; the choice is stored in `UserDefaults` (`terminal-h.processes.sort`).
- **Why:** sorting by CPU made rows jump on every 2 s refresh; the user asked for a static order and colours (`UsageLevel`) to show load instead.

## Markdown tables are TextKit text tables

- **Decision:** a GFM table becomes an `NSTextTable` with one `NSTextTableBlock` paragraph per cell (fixed layout, percentage widths from `MarkdownTableLayout`, 1 pt borders on the right and bottom edges plus the outer left and top). A table whose estimated natural width is under 360 pt gets that absolute width instead of 100 %. Cells never hyphenate.
- **Why:** the earlier monospaced grid wrapped long cells character by character and turned the `|---|` row into stacked rules. TextKit 1 lays out text tables natively in `NSTextView`, without WebKit. `NSTextBlock`'s `maximumWidth` is ignored by the fixed layout, hence the absolute width for small tables. A non-zero `hyphenationFactor` in a cell made TextKit place another cell's text in the wrong column after a resize.
- **Consequence:** column widths are estimated from character counts, not measured, so a long single word in a narrow column can still break mid-word. Extra cells beyond the header are dropped and missing ones are drawn empty, as on GitHub.

## OSC 52 clipboard: write yes, read no

- **Decision:** programs may set the clipboard with OSC 52; requests to read it are ignored.
- **Why:** any output (a `cat` of a hostile file, a remote host over `ssh`) could otherwise read whatever the user copied, passwords included.
- **Consequence:** the read path in `VTTerminal` stays testable but `TerminalSession` does not wire it. Do not wire it without a per-request confirmation.

## Git status comes from the git CLI

- **Decision:** the explorer runs `git status --porcelain=v1 -z` (`GitStatusProbe`) off the main thread, through `BoundedCommand` (the one subprocess runner with a timeout), with `core.fsmonitor=false`, with every `filter.*` driver defined by the repository itself emptied (`filterOverrides`), `GIT_OPTIONAL_LOCKS=0`, a 3 s timeout, debounced 1 s after file-system events, and only for the visible folder. `/usr/bin/git` is used only when the Command Line Tools or Xcode are installed, so the stub never pops the install dialog.
- **Why:** parsing the index ourselves means libgit2 or a reimplementation; the CLI is already on the machine and fast. fsmonitor and local filters are off so a repository's config cannot launch a program from the explorer; filters from the user's global config (LFS) still run.
- **Consequence:** no git, no badges; nothing else breaks. A read that fails or times out (`Reading.unavailable`) keeps the last badges instead of clearing them; only `notARepository` clears them.

## Saving an XLSX patches the edited sheets only

- **Decision:** `XLSXEditor` copies every ZIP entry byte for byte except the sheets whose cells changed. Inside those it keeps unchanged cells' XML (styles, formulas) verbatim and writes edited cells as numbers or inline strings with the cell's original style. It drops `calcChain.xml` and sets `fullCalcOnLoad`, so Excel recalculates.
- **Why:** a full OOXML writer would lose whatever we do not model (charts, formats, macros). Patching keeps the file as close to the original as possible.
- **Consequence:** shared strings are not rewritten and no new styles are created. Workbooks above 64 MB open read-only. Structural edits (adding or removing rows and columns, pasting past the sheet's edge) are disabled for XLSX (`TableViewer.allowsStructuralEdits`), because a positional patch cannot express them without corrupting references.

## Fuzzy matching scores the best alignment, whole words first

- **Decision:** `FuzzyMatcher` finds the best alignment with a two-row dynamic program (after a cheap in-order check), and a run of consecutive letters carries the word-start bonus of its first letter, as fzf does. History search keeps each command's case- and accent-folded form, computed once.
- **Why:** the greedy left-to-right match scored `com` in `docker compose` on docker's `c`; the plain DP then let "Pestaña anterior" beat "Nueva pestaña" for `pesta`. 20 000 history entries score in about 0.5 s in a debug build.

## Background work in the terminal stays off the display path

- **Decision:** a surface with no window (a background tab) refreshes at most 4 times a second and does a full refresh when shown again; command blocks are re-resolved only when the block version or the scrollbar changes, with a 0.5 s backstop for trimmed scrollback; glyphs that need font fallback are cached (`VTGlyphCache`, 4 096 entries, cleared on font change); repeated titles are dropped in the engine and the window chrome refreshes once per runloop turn; the git branch in the status bar is read on a utility queue.
- **Why:** a build streaming in a hidden tab, or a TUI animating its title, used to cost main-thread work per output burst.

## Pastes that could run commands ask first

- **Decision:** a paste from the user (⌘V, the context menu, dropped text) is checked with `ghostty_paste_is_safe` when the program has not turned bracketed paste on; an unsafe one asks "¿Pegar varias líneas?". Snippets and the input editor never ask. Dropped paths are single-quoted, or `$'…'` when they contain control characters.
- **Why:** without bracketed paste (`/bin/bash` 3.2, an `ssh` host, a raw-mode program) each line of a multi-line clipboard runs as it arrives.

## Viewer files: one decoder, explicit encoding changes, atomic saves

- **Decision:** text and CSV share `TextFileCodec` (TerminalCore): UTF-16 by BOM, UTF-8, then Windows-1252, then Latin-1. Saving keeps the file's encoding; if the text no longer fits it, the viewer asks («Guardar en UTF-8» / «Cancelar») instead of switching. Saves write a temporary file next to the real one (through symlinks), copy its permissions and `replaceItemAt`. Change detection compares inode, size, modification date and, under 1 MB, a content hash. Loads, reloads and the Markdown render run off the main thread behind a generation check.
- **Why:** Spanish Excel exports are Windows-1252; a silent switch to UTF-8 double-encoded accents; an in-place write cut files on a full disk; HFS+ dates have one-second resolution.

## The viewer never runs a file

- **Decision:** `LaunchSafety` reveals in Finder, instead of opening, bundles, files with the execute bit, Mach-O headers, `#!` scripts, launcher extensions (`.command`, `.pkg`, `.workflow`…) and Finder aliases. It judges the target of a symlink, not its name. The execute bit alone does not block an image or a PDF: exFAT and similar volumes set it on every file.
- **Why:** opening an extension-less executable with its default app runs it in Terminal.

## Only text and workbooks have a viewer

- **Decision:** `FileRoute`, called from `WorkspaceWindowController.openFile` (the one path every way of opening a file takes), keeps text, code, JSON, Markdown, CSV and XLSX in the app and sends the rest to the user's default app, without a tab. Archives and disk images are revealed in Finder. A type with no app, or whose default app is terminal-h itself (opening it would loop), shows the message screen. SVG opens as code. The explorer's space bar shows Quick Look (`FilePreview`); on a folder of the tree it still expands and collapses.
- **Why:** the user asked for it, to lean on macOS. Removing the image and PDF viewers barely changes the binary (13 KB net, with Quick Look added) and nothing at startup; the gain is that a large PDF or image no longer lives in the app's memory, and a malformed one cannot take the terminals down.
- **Consequence:** do not add a viewer for a type macOS already opens. Respect the default app rather than forcing Preview. Routing reads 8 KB on the main thread, so it never reads a pipe, a file not yet downloaded from iCloud or one on a network volume; those are routed by extension. `QLPreviewPanel.dataSource` is not weak: `FilePreview` must clear it when it goes away.

## Untrusted files have budgets

- **Decision:** a ZIP/XLSX gets a 512 MB decompression budget for everything it inflates, streamed in 64 KB chunks and checked against the declared sizes; a sheet stops at 4 million cells; images in Markdown are downsampled from their header to 1 520 px.
- **Why:** a few hundred KB of crafted file could otherwise ask for gigabytes, and a crash takes every terminal tab with it.

## Sidebar sections catch up when they become visible again

- **Decision:** a sidebar section is active only while its window is visible (not minimized, not occluded, app not hidden) and keeps observing the window across those states, so it resumes on deminiaturize, unhide and occlusion changes. The explorer replays FSEvents since its last event and relists loaded folders on resume. The Apps section watches the application folders and Homebrew's `Cellar` and `Caskroom` with FSEvents while active, rescans one second after a change, and rescans on show when the last scan is older than five seconds; the old list stays on screen meanwhile.
- **Why:** the user saw a `brew uninstall` and a finished download not show up: the Apps list was scanned once per launch, and a minimized window left the sidebar inactive for good.

## Prebuilt releases: built on the publishing Mac, curl installer

- **Decision:** `make release` (`scripts/release.sh`) runs on the Mac that holds the "terminal-h firma local" identity. It refuses without `gh`, without that identity, on a dirty or unpushed `main`, or when the tag exists (a tag on HEAD without a release is resumed); then it runs `make verify` and `make dmg`, checks the app's `Authority`, tags `v<VERSION>`, pushes the tag, publishes `terminal-h-<version>.dmg` with `gh release create` and deletes `build/`. `get.sh` (`curl … | sh`) resolves the latest tag through the `releases/latest` redirect, downloads the DMG with `curl`, mounts it read-only, checks `codesign --verify --deep --strict`, installs like `install.sh` and writes `th`.
- **Why:** the user wants to install on any Mac without Xcode and still pays nothing. Files fetched by `curl` carry no quarantine attribute, so Gatekeeper never prompts; a browser-downloaded DMG needs "Open Anyway" once, because only notarization (paid) avoids that. Signing every release with one certificate lets macOS keep permissions across versions. A GitHub Actions build was tried and dropped: it rebuilt the engine on every run (over ten minutes with the queue), and the runner's older Xcode (26.6) diverged from the local toolchain. Keeping the private key only in the local keychain also means no signing secret lives on GitHub.
- **Consequence:** releases come from one Mac. Losing that identity means a new one, and every installed copy asks for permissions once more; a `.p12` backup from Keychain Access avoids it. Do not add a CI release workflow back without revisiting this.

## The code editor wraps lines and has its own multi-cursor model

- **Decision:** `CodeEditor` wraps long lines by default (`ViewerWrapsLines` in `UserDefaults`, toggled with ⌥Z and pushed to every open editor). Multiple cursors live in `CodeTextView.cursors` and their edits are computed by `MultiCursor` in `TerminalCore` (pure, tested): the view applies them with one `shouldChangeText(inRanges:replacementStrings:)`, so one keystroke is one undo step and incremental highlighting sees one edited range. The native selection holds only the primary cursor; the others are drawn by the view. Marked text (dead keys) is not shown while several cursors are active; the composed character is inserted at every cursor.
- **Why:** the user found sideways scrolling uncomfortable and asked for VS Code style multi-cursor. `NSTextView` drops zero-length ranges when it has several selections, so it cannot hold several carets by itself.
- **Consequence:** ⌘D and ⇧⌘K, ⌘L and ⇧⌘L belong to the editor while it has focus and is editable; elsewhere ⌘D still splits the pane.

## Bare names in the output are links when they exist

- **Decision:** `VTPathDetector` returns any word-like token as a candidate, and `resolve` keeps it only if it exists under the terminal's directory, so `Makefile` or a folder name printed by `ls` opens with ⌘click; ⌃click and right-click offer «Abrir» and «Copiar ruta». `ShellLaunchBuilder` sets `CLICOLOR=1` and a dark-friendly `LSCOLORS` unless the user's environment already defines them.
- **Why:** the user found `ls` output hard to read (no way to tell folders from files) and wanted to open what it lists.

## The explorer searches by name with an index built on demand

- **Decision:** typing in the explorer's search field (⇧⌘O) builds `FileSearchIndex` once for the current root (`fts` without `stat`, at most 100 000 entries, skipping `.git`, `node_modules`, `.build` and similar, and hidden entries unless they are shown) and ranks it with `FileSearchModel` (fuzzy, accent-folded, name matches weighted double, 200 results). The index is dropped when the root, the hidden-files choice or anything under the root changes, and rebuilt on the next keystroke.
- **Why:** the user could not search the file tree; walking on demand costs nothing while the field is empty.

## Tabs shrink, then scroll

- **Decision:** `TabBarView` lays tabs out with `TabStripLayout` (`TerminalCore`, tested): tabs share the bar between 64 and 220 points; past that they stay at 64 inside a clipped strip that scrolls with the wheel or trackpad, the selected tab is always scrolled into view, and a ⌄ button lists every tab in a menu.
- **Why:** with about ten tabs the old minimum of 96 points pushed tabs under the sidebar button and out of the window, where they could not be clicked.

## The files panel follows the active pane, not only its folder

- **Decision:** `SidebarContext` carries the active pane's identity (`paneID`) and, for a file viewer, its `documentPath`. `FilesPanelController` re-roots when the pane changes, even if the folder string is the same, and skips the reload when it already shows that folder; within the same pane it keeps a manual navigation until the shell reports a new folder. A file inside the shown folder does not re-root the tree; it selects the file if its row is visible. New terminal panes start in a checked, standardized folder (home if the requested one is gone), so the sidebar has a folder before the shell's first OSC 7.
- **Why:** the panel only compared folder strings, so after going up or opening a place from the sidebar, a new tab or a tab switch in the same folder left the sidebar somewhere else; opening a file from the tree also threw the expanded tree away by re-rooting at the file's folder.

## One shell-quoting model, scalar by scalar

- **Decision:** `ShellQuoting` escapes by Unicode scalar and `ShellQuoteTracker` is the only state machine that says whether a position is unquoted, inside `'…'`, `"…"` or `$'…'`. Snippet placeholders, completion and path insertion all use them. A placeholder name must start with a letter, digit or `_` (letters, digits, `_`, space and `-` after that), so `${{ … }}` in a GitHub Actions expression or `{{.Field}}` in a Go template is literal text, not a hole.
- **Why:** three hand-written copies disagreed (combining marks, `!`, `$'…'`), and a value could close a quote and run as a second command.

## An invalid config.json keeps the previous configuration

- **Decision:** when `config.json` fails to decode on reload, the running configuration stays and an alert names the error; at launch the defaults are used, with the same alert. Nothing is written back.
- **Why:** falling back to defaults silently on a typo reset the font and theme mid-session and looked like data loss.

## ⌘K sends form feed only to programs in raw mode

- **Decision:** `clearScreen` clears our screen and scrollback, and sends `^L` to the PTY only when the terminal is not in canonical mode (`PseudoTerminal.readsWholeLines` is false), which is when a line editor or a full-screen program is reading keys.
- **Why:** in canonical mode `^L` is ordinary input: it ended up in the line a program such as `cat` or `read` was reading.

## Working directories reported by the shell are taken as they come

- **Decision:** `kitty-shell-cwd://host/path` is used verbatim after the host; only `file://` URLs are percent-decoded.
- **Why:** the kitty form is defined as unencoded, so decoding it broke folders with `%` in the name.

## Tables above 32 MB open truncated and read-only

- **Decision:** a CSV or TSV over `FileLoadPlan.truncatedTableLength` (32 MB) loads its first 32 MB read-only, with a notice that says how much is shown; sorting and filtering run off the main thread and are cancelled when a newer one starts.
- **Why:** the whole file was parsed into memory on the main thread; a 1 GB export froze the app.

## The explorer creates, renames and trashes; it never deletes

- **Decision:** the explorer's context menu offers «Nuevo archivo…», «Nueva carpeta…», «Renombrar…» and «Mover a la papelera» (also ⌘⌫). Removal always goes through `FileManager.trashItem`; nothing overwrites an existing name. Double click or ↵ on a folder runs `cd` when the shell is at its prompt, and otherwise only moves the explorer there.
- **Why:** the tree could not do the basic file chores, and a busy shell made folders unreachable (it just beeped). The Trash keeps every removal reversible.

## Editor comfort lives in `LineEditing`

- **Decision:** indent and outdent, auto-indent, bracket and quote pairing, comment toggling, moving and duplicating lines are pure functions in `TerminalCore/Editing/LineEditing.swift` (tested), applied by `CodeTextView` through the multi-cursor path so each is one undo step. The indent unit is detected per file (`IndentStyle.detect`), tabs or the most common space width.
- **Why:** the editor inserted a literal tab and had none of the line commands; keeping the logic out of the view makes it testable without AppKit.

## Task boxes in the Markdown preview edit the source

- **Decision:** the renderer tags each ☐/☑ with `.markdownTask`; a click on one maps its position among the rendered boxes to the same position in `MarkdownTasks.marks(in:)` (`TerminalCore`, tested: bullets only, outside fenced code) and replaces that one character in the editor, as one undo step. If the two counts differ, or the file is read-only or a render is in flight, it beeps and changes nothing.
- **Why:** the boxes looked clickable and were not. Matching by position needs no source map from the renderer, and refusing on a count mismatch keeps a click from ever editing the wrong line.

## Overlays follow the zoom; the palette is built on first use

- **Decision:** the suggestion list, the find bar and the command palette size their fonts and rows with `AppTheme.zoomed` (the zoom factor alone, without the chrome's base scale, so they look as before at the default size). `CommandPalette` is created the first time it is opened.
- **Why:** at a large font size the lists stayed tiny next to the command editor; building the palette at launch cost time for something most sessions open late or never.

## A snippet with no terminal in the tab goes to the nearest terminal tab

- **Decision:** when the active tab has only viewers, the palette's snippet is delivered to the nearest tab that has a terminal, which becomes the selected tab; it beeps only when the window has none.
- **Why:** it used to beep and discard a snippet the user had just filled in.

## New tabs start in the home folder

- **Decision:** ⌘T opens the tab in `~`, and the files sidebar follows it there. Splits keep the folder of the pane they split, a new window keeps the active folder, and `th carpeta` or ⌘click on a folder still open a tab in that folder.
- **Why:** the user asked for it: inheriting the folder of whichever tab was active made a new tab start somewhere arbitrary.

## An unedited file tab is reused

- **Decision:** a file opens as a preview (`FileViewerPane.isPreview`, italic title). Opening another file replaces it in place; editing it or double-clicking its tab keeps it. ⌘click, ⌘↵ and «Abrir en otra pestaña» in the explorer, ⌘click in the terminal and several files opened at once always use a new tab.
- **Why:** the user asked for it: browsing files piled up tabs.
- **Consequence:** never replace a viewer with unsaved changes, and pass `inNewTab` through any new way to open a file.

## The git branch is watched, not only read after a command

- **Decision:** `GitBranchMonitor` keeps one kqueue source per git directory of the open panes, and also refreshes after each command and when the window becomes key. A change updates the status bar and replaces the branch name inside the prompt text shown above the editor.
- **Why:** the shell renders its prompt only before each command, so a branch switched from another terminal or an editor stayed stale.

## Markdown fills the window

- **Decision:** the preview has no maximum text width; its side margin is 4 % of the width, between 28 and 72 points, and every measure in `MarkdownStyle` scales with the text size.
- **Why:** the user found the 820-point column cramped. Do not restore a reading column.

## Shared AppKit helpers live in their own module

- **Decision:** `InterfaceKit` sits between `TerminalCore` and every module that draws, and holds only small AppKit helpers. Source files are capped at 500 lines by `make arch`.
- **Why:** panels, viewers, engine and UI cannot import each other, so each had grown its own copy of the colour conversion, symbol tinting, closure menu items, key codes, pasteboard writes and debounces. The cap keeps the large controllers from growing back.

## Selected text has its own colour and blinks when copied

- **Decision:** `ThemePalette.textSelection` paints selected text; `selection` stays for rows in lists, the palette and tables. Selected text is drawn in the theme foreground, whatever its own colour. A copy with ⌘C runs `CopyBlink`: two flashes of the accent colour, 90 ms per phase, in the terminal, the input editor, code and Markdown; tables flash the row in `textSelection`.
- **Why:** the shared `selection` colour was too close to the background (1.3 to 1.7 contrast) and the user could not see what was selected, nor whether ⌘C had copied it. A stronger background makes grey and dim text unreadable, hence the single foreground. `ThemeCatalogTests` keeps the contrasts from drifting.
