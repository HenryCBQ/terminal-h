# Audit checklists

> Run the one that matches before declaring a change complete.
> Part of [AGENTS.md](../../AGENTS.md).

## Every change

- [ ] `make verify` passes; its real output is in the hand-over
- [ ] No new `public` that only one module uses
- [ ] No comments added; any "why" went to [decisions.md](../decisions.md)
- [ ] UI copy is Spanish with accents; identifiers are English
- [ ] Documents touched per [rules/documentation.md](../rules/documentation.md)

## A user-facing feature

- [ ] Reachable from an `AppCommand` (menu and palette), with a shortcut if frequent
- [ ] `make run`, exercised, screenshot taken
- [ ] Works in a split and in a second tab
- [ ] Keyboard focus returns to the terminal afterwards
- [ ] Listed in `README.md` if it has a shortcut

## Engine or input change

- [ ] Typing `á é í ó ú ñ ü ¿ ¡` with ⌥ dead keys still works (needs the user)
- [ ] Japanese/Chinese IME composition still shows preedit (needs the user, or say it was not tested)
- [ ] Copy, paste, select-all, click-to-move on the prompt, drag a file in
- [ ] `vim`/`htop` (alternate screen) render and receive keys, with no block decorations over them
- [ ] Command blocks still appear with a real zsh: divider, red tint on a failing command, duration on a slow one
- [ ] Idle memory and startup measured if the change could affect them
