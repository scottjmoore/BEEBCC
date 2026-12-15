# Versioned git hooks

Source of truth for this repository's local git hooks. Git does not clone
`.git/hooks/` or config, so each clone activates the hooks with one command.

## Activate (fresh clone)

```sh
git config core.hooksPath tools/githooks
```

## Hooks

- `pre-commit` — refuses to commit non-open-source material: copyrighted
  manuals, ROM dumps, and disk images (`references/`, `*.pdf`, `*.rom`,
  `*.ssd`, `*.dsd`, `*.uef`). `.gitignore` is the first line of defence; this
  hook catches force-added files. Policy: AGENTS.md hard rule 5, PLAN.md §11.4.

## Test

```sh
touch HOOKTEST.pdf && git add -f HOOKTEST.pdf
git commit -m "test"   # must be refused with exit 1
git restore --staged HOOKTEST.pdf && rm HOOKTEST.pdf
```