# Decisions

> Deliberate choices that look wrong, or look improvable, from the code alone. Read this before "fixing" one of them.
> Part of [AGENTS.md](../AGENTS.md).

An entry belongs here only if an agent reading the code could reasonably undo it. When a decision is reversed, rewrite the entry — do not keep both.

## Swift and AppKit, not Rust, Electron or SwiftUI

- **Decision:** native Swift with AppKit, packaged with SwiftPM.
- **Why:** the goals are startup time, memory and native macOS behaviour (IME, tabs, menus, accessibility). AppKit gives all of them with no runtime to ship. SwiftUI adds layout cost and is weak at text input and custom first-responder handling, which a terminal lives on.
- **Consequence:** do not add SwiftUI views or a web view for the main UI. A future side panel may revisit this as its own decision.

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

- **Decision:** `scripts/build-ghostty-vt.sh` clones and builds in `~/.cache/terminal-h/ghostty-vt-src` (override with `TERMINAL_H_BUILD_DIR`), then copies the library and the shell integration into `vendor/`.
- **Why:** this repository lives on an HFS+ volume mounted with `noowners`; Zig's package manager hashes file permissions and fails there.
- **Consequence:** do not move the build into the repo. `vendor/` is git-ignored and rebuilt per machine.

## Swift 5 language mode

- **Decision:** every target sets `.swiftLanguageMode(.v5)` on a Swift 6 toolchain.
- **Why:** libghostty-vt callbacks and PTY reads run on an io queue and hop to the main queue by hand; strict concurrency would demand annotations on every AppKit type for no runtime gain.
- **Consequence:** keep main-thread work explicit (`DispatchQueue.main.async`). Moving to Swift 6 mode is its own change, module by module, starting with `TerminalCore`.

## Free signing: a local self-signed certificate, ad hoc as fallback

- **Decision:** the app is built from source on each Mac. `make cert` (`scripts/make-signing-cert.sh`) creates a self-signed code-signing identity, "terminal-h firma local", in the login keychain; `build-app.sh` signs with it when present and ad hoc (`codesign --sign -`) otherwise. No Developer ID, no notarization.
- **Why a certificate at all:** an ad-hoc designated requirement is the binary's hash, so every rebuild looks like a new app to TCC and macOS asks for folder and accessibility permissions again. With a certificate the requirement is `certificate leaf = H"…"`, stable across rebuilds.
- **Why:** personal use on two personally owned Macs; the user declined the paid Apple Developer program. A locally built app is not quarantined, so Gatekeeper does not block it.
- **Consequence:** do not add notarization, Sparkle or a distribution pipeline. Distribution is `git clone && ./install.sh`.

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
- **Why:** OSC 133 prompt marks (click-to-move, future command blocks), OSC 7 working directory and titles for zsh, bash and fish without maintaining our own scripts. libghostty-vt implements exactly what `xterm-ghostty` declares.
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

- **Decision:** `VTLinkPolicy` opens `http`, `https` and `mailto`, reveals `file://` in Finder, and rejects every other scheme. Holding ⌘ over a link shows its destination as a tooltip.
- **Why:** an OSC 8 link shows one text and can point anywhere, including `file:///…/Something.app` or a custom URL scheme that launches an app.
- **Consequence:** widen the list only for a scheme that cannot run code.

## The sidebar is AppKit and built on first use

- **Decision:** the window content is the workspace view controller until ⌘B; the first toggle wraps it in an `NSSplitViewController` with a sidebar item. Sidebar views live in `TerminalPanels` and receive plain values (`SidebarContext`).
- **Why:** nothing should cost startup time until it is used, and panels must not depend on the engine. AppKit gives the native sidebar material and collapse animation without SwiftUI.
- **Consequence:** do not create the split view eagerly. A panel that needs terminal data gets it through `TerminalUI`.

## ⌘-click on a file path opens a viewer, not Finder

- **Decision:** `VTLinkPolicy.file` (for `file://` links and plain paths found by `VTPathDetector`) asks the delegate to open the file; `TerminalUI` opens it in a `FileViewerPane` next to the terminal, or a new tab for a folder. Paths resolve against the terminal's working directory and must exist.
- **Why:** reading a file the terminal just mentioned (an error at `src/app.swift:42`, a CSV a script wrote) is the common case; Finder was a detour. Opening a viewer runs nothing.
- **Consequence:** the viewer never executes a file. `.app` bundles and other packages still go to Finder.

## Tabs are drawn by the app, not by macOS

- **Decision:** native window tabs are disabled (`tabbingMode = .disallowed`). A window holds `WorkspaceTab`s, each with its own `PaneContainer`, drawn by `TabBarView` in the title bar area (`titleVisibility = .hidden`, full-size content).
- **Why:** native tabs cannot show the program's icon, a running or failed dot, or sit next to a sidebar button, and they look like Terminal.app. The target look is Warp-like: one dark chrome strip with pill tabs.
- **Consequence:** ⌘T, ⌘1–9, ⇧⌘]/[ and drag reordering are ours to maintain. Menu items for tabs go through `AppCommand`.

## The input editor is a text view that types into the shell

- **Decision:** while the shell is at its prompt (OSC 133) and `inputEditor` and `shellIntegration` are on, a native `NSTextView` under the terminal takes the keyboard, and the surface hides its cursor and sends clicks and keys to it. Return calls `TerminalSurface.execute`: ⌃E ⌃U to clear the shell's line, then the command typed as plain bytes and CR in one write. Only a multi-line command goes as a bracketed paste, with CR 50 ms later. The shell's own prompt, history and expansion stay in charge. It hides 0.15 s after a command starts, so fast commands do not flicker it.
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

## Folder sizes in the explorer

- **Decision:** the explorer shows each file's logical size and each visible folder's allocated size, measured recursively by `FolderSizeCache` on a utility-QoS serial queue, one folder at a time, only for rows that are displayed. A folder over 150 000 items stops early and shows "> size". Sizes are dropped when the root changes and invalidated per folder by the FSEvents watcher.
- **Why:** the user asked to see folder weights; measuring only visible rows and in the background keeps the sidebar instant (a dozen project folders, several GB, took about 12 s at near-zero foreground cost).

## Per-process network usage comes from nettop

- **Decision:** the Procesos panel reads per-process traffic by running `/usr/bin/nettop -P -L 1 -n -x -J bytes_in,bytes_out` (`ProcessTrafficSampler`) off the main thread, only while the section is visible, at most every 5 s, and turns cumulative byte counters into rates from deltas keyed by PID. The baseline is dropped when the section is hidden, so a rate never spans the time it was not visible.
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

- **Decision:** the explorer runs `git status --porcelain=v1 -z` (`GitStatusProbe`) off the main thread, with `core.fsmonitor=false`, `GIT_OPTIONAL_LOCKS=0`, a 3 s timeout, debounced 1 s after file-system events, and only for the visible folder. `/usr/bin/git` is used only when the Command Line Tools or Xcode are installed, so the stub never pops the install dialog.
- **Why:** parsing the index ourselves means libgit2 or a reimplementation; the CLI is already on the machine and fast. fsmonitor is off so a repository's config cannot launch a hook program from the explorer.
- **Consequence:** no git, no badges; nothing else breaks.

## Saving an XLSX patches the edited sheets only

- **Decision:** `XLSXEditor` copies every ZIP entry byte for byte except the sheets whose cells changed. Inside those it keeps unchanged cells' XML (styles, formulas) verbatim and writes edited cells as numbers or inline strings with the cell's original style. It drops `calcChain.xml` and sets `fullCalcOnLoad`, so Excel recalculates.
- **Why:** a full OOXML writer would lose whatever we do not model (charts, formats, macros). Patching keeps the file as close to the original as possible.
- **Consequence:** shared strings are not rewritten and no new styles are created. Workbooks above 64 MB open read-only.
