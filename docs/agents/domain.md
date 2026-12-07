# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

Single-context. This repo keeps its knowledge in the OKF bundle (`.okf/`), so the paths the skills name map to it:

| When a skill says           | Use                                                      |
| --------------------------- | -------------------------------------------------------- |
| `GLOSSARY.md`               | `.okf/ubiquitous-language.md`                            |
| An ADR in `docs/adr/`       | A `type: Decision` concept in `.okf/architecture/`       |

Don't create a root `GLOSSARY.md`, `GLOSSARY-MAP.md` or `docs/adr/`. Write terms and decisions in the bundle's own format (the `okf` skill covers it), not in the skills' `GLOSSARY-FORMAT.md` / `ADR-FORMAT.md`.

## Before exploring, read these

- `.okf/ubiquitous-language.md`
- `.okf/index.md`, then the concepts that touch the area you're about to work in

## Use the glossary's vocabulary

When your output names a domain concept (in an issue title, a refactor proposal, a hypothesis, a test name), use the term as defined in the glossary. Don't drift to synonyms.

If the concept you need isn't in the glossary yet, that's a signal: either you're inventing language the project doesn't use (reconsider) or there's a real gap (note it for `/domain-modeling`).

## Flag decision conflicts

If your output contradicts a recorded decision, surface it explicitly rather than silently overriding:

> _Contradicts `.okf/architecture/gambits-decisions.md` (<the decision>), but worth reopening because…_
