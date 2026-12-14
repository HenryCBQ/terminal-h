# .agents

> Where the rules, conventions and context actually live. [`AGENTS.md`](../AGENTS.md) at the root is the router that points here.

## Why the folder exists

A single instruction file is read on every task, most of it irrelevant, and it grows until nobody edits it with confidence. The split is **progressive disclosure**: a short root `AGENTS.md` that routes, and one file per subject, opened only when the task touches it.

## What goes where

| Path           | What belongs in it                                                                                   |
| -------------- | ---------------------------------------------------------------------------------------------------- |
| `context.md`   | Vocabulary, invariants, module map. Read before any change that touches behaviour                    |
| `decisions.md` | Deliberate choices an agent could mistake for defects, each with its reason                          |
| `rules/`       | **Binding.** Break one and the delivery is wrong, whatever it achieved                               |
| `conventions/` | How the codebase is operated: stack, supply chain, testing, checklists, operating standard           |

## What does not go here

Anything a human reads for its own sake stays in `README.md` and `docs/`, in Spanish. Route to it from here; never copy it.

## Adding to it

A new rule or convention is a new file plus **a line in the router**, in the same delivery. A file nobody routes to is a file nobody reads.
