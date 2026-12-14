# Supply chain

> What may enter the build, and how.
> Part of [AGENTS.md](../../AGENTS.md).

- **No Swift package dependencies today.** Adding one needs a reason the platform cannot cover, written in [decisions.md](../decisions.md), and a pinned exact version.
- **libghostty-vt is pinned to a tag and its commit** (`VT_TAG`, `VT_COMMIT`), cloned with `--depth 1` from `github.com/ghostty-org/ghostty`. The build stops if the tag no longer points at `VT_COMMIT`, so a re-pointed upstream tag is never built unnoticed. Never track a branch.
- **Bumping `VT_TAG`** (and `VT_COMMIT` with it) is a dependency upgrade: read the release notes for `include/ghostty/vt/` changes (libghostty-vt promises a stable C ABI within 1.x), rebuild with `make engine`, run `make verify` and `make app`, check typing (accents, IME), the palette, splits and copy/paste, and update [stack.md](stack.md) and `THIRD_PARTY_NOTICES.md`. `vendor/shell-integration` is copied from the same tag; `Resources/terminfo/xterm-ghostty.terminfo` is a checked-in copy, refreshed only if Ghostty changes its terminfo. Regenerate the keymap with `python3 scripts/gen-vt-keymap.py ~/.cache/terminal-h/ghostty-vt-src Sources/TerminalEngine/Input/VTKeymap.swift` and run `make verify` (`TerminalEngineTests` exercises the API we use).
- **No downloaded binaries.** Everything is built from source on the user's Mac; this is also what keeps the app out of quarantine.
- **Homebrew is only a build-time convenience** (Zig). The app never calls `brew` at runtime except through commands the user runs in the shell.
