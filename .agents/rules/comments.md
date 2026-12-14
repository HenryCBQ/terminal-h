# No comments in code

> Zero comments. The explanation lives in the docs. Binding.
> Part of [AGENTS.md](../../AGENTS.md).

**Code carries no comments.** Not in `.swift`, not in tests, not in shell scripts.

**A comment is documentation that nothing verifies.** It is not compiled, not tested and not reviewed against the code beside it, so it goes stale in silence. Knowledge belongs in `.agents/` (rules, decisions) or `docs/` (people).

| You were about to write               | Write instead                                |
| ------------------------------------- | -------------------------------------------- |
| what a block does                     | a named function or constant that says it    |
| what a value means                    | a type, an enum case, or a named constant    |
| what must not be broken               | a test that fails when it breaks             |
| why the obvious approach was rejected | an entry in [decisions.md](../decisions.md)  |
| a section marker in a long file       | smaller files or extensions in their own file |

**The only exceptions are configuration** — `Package.swift` header, `Makefile`, `.swift-format`, `.editorconfig`, and the header line of `Resources/terminfo/xterm-ghostty.terminfo` (a data file). Even there: one line, naming the decision.

**Third-party attribution** does not go in a comment either: it lives in [`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md), which ships inside the app bundle.

`make arch` fails on any line starting with `//` or `/*` in `.swift`, `.c` and `.h` files under `Sources/` or `Tests/`.
