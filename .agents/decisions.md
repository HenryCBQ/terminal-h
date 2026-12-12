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

## Free, ad-hoc signing only

- **Decision:** the app is built from source on each Mac and signed ad-hoc (`codesign --sign -`). No Developer ID, no notarization.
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
