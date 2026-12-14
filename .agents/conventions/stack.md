# Stack

> Versions stated as fact. Update in the same change that moves one.
> Part of [AGENTS.md](../../AGENTS.md).

| Piece             | Version / value                                     | Where it is set                          |
| ----------------- | --------------------------------------------------- | ---------------------------------------- |
| macOS (minimum)   | 14.0                                                | `Package.swift`, `Resources/Info.plist`  |
| Architecture      | arm64 only                                          | `scripts/build-app.sh`                   |
| Swift toolchain   | 6.4 (Xcode 27.2), tools-version 6.0                 | `Package.swift`                          |
| Language mode     | Swift 5                                             | `Package.swift` ([decisions.md](../decisions.md)) |
| Tests             | swift-testing (`import Testing`)                    | `Tests/`                                 |
| Formatter         | `swift format` bundled with the toolchain           | `.swift-format`                          |
| libghostty-vt     | vt-1.1.0 (stable 1.x C ABI)                         | `scripts/build-ghostty-vt.sh` (`VT_TAG`, `VT_COMMIT`) |
| Zig               | whatever Homebrew provides (0.17.1 tested), required only to build libghostty-vt | installed, not pinned, by `install.sh` |
| terminfo          | `xterm-ghostty` from Ghostty v1.4.0, compiled with `tic -x` | `Resources/terminfo/`, `scripts/build-app.sh` |
| App version       | `VERSION` file                                      | `scripts/build-app.sh`                   |

## Runtime dependencies

None besides the system frameworks and libghostty-vt (`libghostty-vt.a`), linked statically together with `libc++`. The release `.app` is self-contained: 5.1 MB, of which the binary is 3.8 MB (measured with `make app` on 13 December 2026).

## What libghostty-vt brings

- `vendor/GhosttyVt.xcframework` — arm64 static library (3.1 MB) and the `ghostty/vt/*.h` headers under the `GhosttyVt` module. Parsing and terminal state only; PTY, rendering and input are ours.
- `vendor/shell-integration/` — Ghostty's `bash`, `zsh` and `fish` integration scripts from the same tag, copied into the bundle.
- The script prelinks the library with `ld -r` and exports only `_ghostty_*` symbols ([decisions.md](../decisions.md) § libghostty-vt hides its internals).
- `scripts/gen-vt-keymap.py` regenerates `Sources/TerminalEngine/Input/VTKeymap.swift` (macOS key codes → `GhosttyKey`) from the pinned source.
