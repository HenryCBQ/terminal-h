# Documentation is part of the delivery

> A change that makes a document false is not finished until that document changes, in the same change. Binding.
> Part of [AGENTS.md](../../AGENTS.md).

Both sets of documents weigh the same:

- **Agent-facing** (English) — [`AGENTS.md`](../../AGENTS.md) and everything under `.agents/`
- **Team-facing** (Spanish) — [`docs/`](../../docs/README.md) and [`README.md`](../../README.md)

**A wrong document is worse than no document, because it is trusted.**

## What to update when

| If the change touches                              | Update, in the same change                                                       |
| -------------------------------------------------- | -------------------------------------------------------------------------------- |
| a shortcut or an `AppCommand`                      | `README.md` § Atajos                                                             |
| a key in `config.json` or a default                | `docs/configuracion.md`                                                          |
| a `make` target or a script                        | `AGENTS.md` § Commands and `docs/setup/desarrollo.md`                           |
| installation steps or requirements                 | `README.md` and `docs/setup/instalacion.md`                                      |
| a module, a boundary, a new type in the vocabulary | `docs/arquitectura.md` and [context.md](../context.md)                           |
| a dependency or the libghostty-vt pin              | [conventions/stack.md](../conventions/stack.md) and `THIRD_PARTY_NOTICES.md`     |
| a deliberate trade-off an agent could undo         | [decisions.md](../decisions.md)                                                  |
| a number stated as current fact                    | **replace it.** Never leave the old one beside the new one                       |

## Delete what stopped being true

A statement the code no longer honours is removed, not softened. History lives in git.

## Before handing the work over

1. `grep` for what you touched across `AGENTS.md`, `.agents/`, `docs/` and `README.md`.
2. Re-read every hit and ask whether it is still true.
3. Say which documents you updated, and which you checked and left alone.
4. If a document is now false and you cannot fix it here, **say so explicitly**.
