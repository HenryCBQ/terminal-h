# Workflow

> How work enters this repository. Binding.
> Part of [AGENTS.md](../../AGENTS.md).

## Authorization

**Never commit, push, or open a pull request without explicit authorization in that same conversation.** Approving a plan is not authorization to commit it; an authorized commit does not authorize the next one, and authorization to commit is not authorization to push.

The sequence is: implement, run the verification below, present the real output, and wait. "Real output" means what the command printed, including failures.

Never run `sudo`. When a step needs the user's password (Xcode license, `xcode-select`), give the exact command and let the user run it.

## Commits

- [Conventional Commits](https://www.conventionalcommits.org/), scoped by module: `feat(ui):`, `fix(engine):`, `refactor(core):`, `build:`, `docs(agents):`.
- The body explains **why**, not what.

## Verification

The floor, for every change:

```bash
make verify        # swift format lint + architecture check + build + all tests
```

Also required:

| When the change touches                        | Run                                                                                     |
| ---------------------------------------------- | --------------------------------------------------------------------------------------- |
| anything the user sees or types into           | `make run` and look at it; take a screenshot. Say what you could not exercise yourself |
| the libghostty-vt pin or a build script        | `make engine` from a clean cache, then `make app`, and report the `.app` size          |
| startup, rendering, or memory-sensitive code   | `make bench` before and after, interleaved ([docs/motor-terminal.md](../../docs/motor-terminal.md) § Cómo medir) |

If a command cannot be run, say which one and what risk that leaves. Do not present unrun commands as passing.

## Leftovers

Every command cleans up after itself: build and test targets remove SwiftPM's empty `TemporaryDirectory.*` folders (`scripts/clean.sh temp`), scripts use `mktemp` with an `EXIT` trap, `make engine` deletes the engine source tree, `install.sh` deletes `build/`, `make dmg` replaces the previous DMG, and `get.sh` deletes its download and detaches the image. A new script or target that writes outside `.build/`, `build/` or `vendor/` must do the same. Only `.build/` (the incremental cache) is kept on purpose; `make clean` removes it.
