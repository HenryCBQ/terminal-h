# Operating standard

> How an agent is expected to work in this repository.
> Part of [AGENTS.md](../../AGENTS.md).

## Working model

- Read [context.md](../context.md) before any change that touches behaviour, and [decisions.md](../decisions.md) before changing something that looks wrong.
- **Repository truth over memory.** Read `vendor/GhosttyVt.xcframework/macos-arm64/Headers/ghostty/vt/` before calling a libghostty-vt function: structs differ in whether they carry a `size` field, and callbacks have exact signatures.
- **Measure, do not assume, performance.** Startup, memory and size are the product. A change that could move them gets numbers before and after ([docs/motor-terminal.md](../../docs/motor-terminal.md) § Cómo medir).
- Keep the change scoped to what was asked and to the module it belongs to.
- Update documentation in the same change ([rules/documentation.md](../rules/documentation.md)).

## Hand-over

State what changed, what was run and its real output, which documents were updated, and what remains unverified — especially anything the user has to try by hand (typing, IME, mouse).
