# AGENTS.md

> **This file is a router, not a manual.** It carries the rules that apply to every task and points at the file that carries the rest. Everything it points at lives in [`.agents/`](.agents/README.md) and is plain Markdown, reachable by any tool.
>
> **Keep it current.** When a delivery changes a rule, a command or a constraint, update the file that holds it **in the same change**.

## Five rules that apply to every task

1. **[Never commit, push or open a PR without explicit authorization](.agents/rules/workflow.md) in that same conversation.** Implement, verify, present the real output, and wait.
2. **[Documentation is part of the delivery](.agents/rules/documentation.md).** A change that makes a document false — under `.agents/`, in `docs/` or in `README.md` — is not finished until that document changes.
3. **[No comments in code](.agents/rules/comments.md).** Intent is carried by naming, structure, types and tests. `make arch` fails on a `//` or `/*` line in Swift or C sources.
4. **[Code is English; the product is Spanish](.agents/rules/language.md).** Identifiers, logs and agent docs in English. Menu titles, palette copy, snippets and `docs/` in Spanish.
5. **[Respect the module boundaries](.agents/rules/code.md).** `TerminalCore` is Foundation-only; only `TerminalEngine` imports `GhosttyVt` and `TerminalPty`; `TerminalSession` and `SystemProbe` never import AppKit; panels never see the engine. `make arch` enforces them.

## Project snapshot

terminal-h is a personal macOS terminal for one user on two Macs: fast, light, comfortable, with a command palette of Spanish snippets. It is installed for free: prebuilt from GitHub Releases with `curl … get.sh | sh` (a DMG built and signed on the publishing Mac by `make release`, always with the same self-signed certificate), or from source with `./install.sh` (which creates a local self-signed certificate on first run; ad hoc if that fails). There is no paid Apple Developer account and there will not be one, so nothing is notarized.

- Stack: Swift 6 toolchain in Swift 5 language mode, AppKit, SwiftPM (no Xcode project), swift-testing, swift-format. Terminal emulation comes from libghostty-vt (Ghostty's parser and state library, MIT), built from a pinned tag with Zig; the renderer is ours, on CoreText.
- Architecture: SwiftPM modules — `TerminalCore`, `TerminalPty` (C), `SystemProbe` and `DataFormats` at the bottom, `InterfaceKit` (shared AppKit helpers) above `TerminalCore`, then `TerminalEngine`, `TerminalPanels` and `TerminalViewers`, then `TerminalUI`, then `TerminalH` (composition root). See [docs/arquitectura.md](docs/arquitectura.md); the phase plan is [docs/plan-por-fases.md](docs/plan-por-fases.md).

## Start here

[`.agents/context.md`](.agents/context.md) — the vocabulary (surface, pane, workspace, command, snippet, block) and the invariants. **Read it before any change that touches behaviour.**

## Routes

| If the task touches                                              | Read                                                                                                      |
| ---------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| any Swift file                                                   | [rules/code.md](.agents/rules/code.md) — modules, imports, naming, style                                  |
| the engine, `ghostty/vt/`, `vendor/`, the libghostty-vt pin        | + [conventions/stack.md](.agents/conventions/stack.md) and [decisions.md](.agents/decisions.md)           |
| a dependency, `Package.swift`, a build script                    | + [conventions/supply-chain.md](.agents/conventions/supply-chain.md)                                      |
| tests                                                            | + [conventions/testing.md](.agents/conventions/testing.md)                                                |
| behaviour that looks wrong or improvable, before "fixing" it     | [decisions.md](.agents/decisions.md)                                                                      |
| identifiers, UI strings, snippets, documents                     | [rules/language.md](.agents/rules/language.md) and [rules/comments.md](.agents/rules/comments.md)         |
| a rule, a command, a shortcut, a config key, a number a doc says | [rules/documentation.md](.agents/rules/documentation.md)                                                  |
| committing, branching, verification                              | [rules/workflow.md](.agents/rules/workflow.md)                                                            |
| anything, before declaring it complete                           | [conventions/audit-checklists.md](.agents/conventions/audit-checklists.md)                                |
| how this repository expects an agent to operate                  | [conventions/operating-standard.md](.agents/conventions/operating-standard.md)                            |

Human-facing documentation (Spanish) is indexed in [`docs/README.md`](docs/README.md).

## Commands

```bash
make engine     # build libghostty-vt and its shell integration into vendor/ (Xcode + Zig; ~1 min, once per pin)
make build      # debug build of every module
make test       # swift-testing suites
make lint       # swift format lint --strict
make format     # swift format in place
make arch       # module boundaries + no comments
make verify     # lint + arch + build + test — the floor for every change
make run        # debug .app in build/ and open it
make bench      # release .app: startup, idle and peak memory, 25 MB cat (median of 3)
make icon       # regenerate Resources/AppIcon.icns from scripts/make-icon.swift
make app        # release .app in build/
make dmg        # release .app packaged as build/terminal-h-<version>.dmg
make cert       # only the signing identity step of install.sh (idempotent)
make install    # ./install.sh: create the signing identity if missing, build, copy to /Applications, add `th`
make release    # verify, build and sign the DMG locally, tag v<VERSION>, push the tag and publish it with gh (needs authorization: it pushes)
make clean      # remove .build/, build/, the engine build cache and temp leftovers (keeps vendor/)
```

## Gotchas

- **`vendor/` is not in git.** A fresh clone needs `make engine` before anything builds. The pinned tag and commit live in `scripts/build-ghostty-vt.sh` (`VT_TAG`, `VT_COMMIT`).
- **libghostty-vt is built outside the repo**, in `~/.cache/terminal-h/ghostty-vt-src`: the repo lives on an HFS+ volume with `noowners`, which breaks Zig's package hash checks ([decisions.md](.agents/decisions.md) § Ghostty is built in the user cache).
- **libghostty-vt is only parser and state.** The PTY, the renderer, input, selection gestures, links and the scroll indicator are ours, in `TerminalEngine`. Bumping `VT_TAG` is a dependency upgrade ([conventions/supply-chain.md](.agents/conventions/supply-chain.md)).
- **Never run `make run` against the user's config blindly.** The app reads and writes `~/.config/terminal-h/`; set `TERMINAL_H_CONFIG_DIR` to a temporary folder to launch it with another config. Tests use temporary directories; keep it that way.
- **The app cannot be driven by keystrokes from an agent** on this machine (terminals are click-only for computer use). Verify behaviour with tests, logs and screenshots, and say what remains for the user to try.

## Conventions this repository follows

- **[AGENTS.md](https://agents.md) is the cross-vendor standard.** `CLAUDE.md` is a one-line import (`@AGENTS.md`) and must never carry a rule of its own.
- **[`.agents/`](.agents/README.md) holds the detail**, one subject per file.
