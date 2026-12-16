# th-worktools — agent instructions

Public kit of skills (`SKILL.md` standard) and scripts for Claude Code and Antigravity CLI. v0.1 shipped the `th-worktree` skill plus `install.sh`, `verify.sh` and CI, v0.2 shipped `th-repo-context`, and v0.3 shipped the `th-pr-review` skill. v0.3.1 is a patch with fixes from `docs/ideas.md`.

- Before changing anything, read `docs/plan-v0.1.md` (principles and conventions for every skill), `docs/plan-v0.2.md` (`th-repo-context`) `docs/plan-v0.3.md` (`th-pr-review`) and `docs/plan-v0.3.1.md` (patch). The decisions live there; don't reopen them without asking. Bare `§n` references below are to `plan-v0.1.md`.

## Stack

- Bash 3.2 compatible, portable between macOS (BSD) and Linux (GNU). Constraints in §6 of the plan.
- Required dependencies: `git`, `jq`. `gh` only for GitHub features. `codegraph` is optional: used if installed, skipped if not.
- CI: GitHub Actions with a `macos-latest` + `ubuntu-latest` matrix.

## Rules

- Before calling anything done: run `shellcheck` on the scripts, `tests/lint-skills.sh` and `tests/smoke.sh`.
- CI runs shellcheck 0.9.0, which flags things a newer local version may not (e.g. SC2015 on `A && B || C`; write `{ A && B; } || C`). Write for 0.9.0, and if the local version differs, don't treat a local pass as proof.
- Never add real work data (organizations, repos, paths, tickets). The repo is public; `examples/config/` holds only fictitious values.
- Nothing is written to the repos where the kit is used: everything lives in the kit, in `~/.config/th-worktools/` or in `~/.worktrees/`.
- Scripts: `set -euo pipefail`, no interactive prompts, dry-run by default and `--yes` to execute. Messages go to stderr; `--json` writes a single object to stdout. Exceptions: `--help` output and, without `--json`, the `list` and `th-ctx index` rows go to stdout. Exit codes per §5 of the plan.
- Network access is opt-in: subcommands stay offline (no `git fetch` or `ls-remote`, no `gh`) unless a flag like `--remote` asks for it. Exception: `new` and `pr` always read origin, since `new` creates the branch from `origin/<base>` and `pr` fetches the PR head and its base. Besides git's own fetch bookkeeping (`FETCH_HEAD`), the only refs written outside the kit are the `refs/remotes/origin/<branch>` that those fetches update; never touch `origin/HEAD`. Installing dependencies (`pnpm`/`npm`) in `new`, `checkout` and `pr` also uses the network, so `checkout` without `--remote` is not fully offline. Similarly, `th-review publish` also reads the PR with `gh` (including in dry-run) to check its head and state, and `th-review test` and `th-review mutate` also read the PR with `gh` (including in dry-run) to reject forks and with `--yes` install dependencies (network).
- Never print the contents of `.env*` files or sensitive config; only file names. Config is parsed line by line, never with `source`.
- Bash 3.2 trap: never put `case … esac` inside `$( … )` (3.2 mis-parses the `)` of the patterns); move it to a function.
- Script paths in `SKILL.md`: always the fixed form `"$HOME/.local/share/th-worktools/skills/<skill>/scripts/…"`, never bare relative paths and never `${…}` (Claude Code always asks permission for commands with braces). `tests/lint-skills.sh` enforces it.
- Language: script messages (stderr, `--help`) and commit messages in English; `SKILL.md`, README, docs and test names in Spanish.
- Skills don't share files with each other.
- Scope: only what the current version's DoD requires. New ideas go to `docs/ideas.md`, not to the code.

## Git conventions

- Don't commit or push on your own initiative; only when asked.
- Commit messages follow Conventional Commits (`feat`, `fix`, `refactor`, `docs`, `test`, `chore`), in English, with a subject of 72 characters max.
- Story branches are merged into `main` with a merge commit up to v0.1 story 5; from v0.1 story 6 (backlog #6) on, including every v0.2, v0.3 and v0.3.1 story, with squash (so keep the PR title in Conventional Commits format).
- v0.2: don't merge the release-please PR until story 3, whose squash commit carries `Release-As: 0.2.0` (§2 of `plan-v0.2.md`).
- v0.3: don't merge the release-please PR until story 6, whose squash commit carries `Release-As: 0.3.0` (§2 of `plan-v0.3.md`).
- v0.3.1: don't merge the release-please PR until story 8; no `Release-As` needed (§1 of `plan-v0.3.1.md`).
- Never add `Co-Authored-By` or any AI attribution, in commits or PRs.
