# th-worktools — agent instructions

Public kit of skills (`SKILL.md` standard) and scripts for Claude Code and Antigravity CLI: `th-worktree`, `th-repo-context` and `th-pr-review`.

- Before changing anything, read `docs/constitucion.md` (principles, conventions and how versions work) and the plan of the version in progress that it names. `docs/<skill>.md` is the reference of current behavior; older plans (`docs/plan-v*.md`) record why each skill works as it does. Don't reopen decisions without asking. Bare `§n` references below are to `constitucion.md`.

## Stack

- Bash 3.2 compatible, portable between macOS (BSD) and Linux (GNU). Constraints in §5.
- Required dependencies: `git`, `jq`. `gh` only for GitHub features. `codegraph` is optional: used if installed, skipped if not.

## Rules

- Before calling a change done, run `shellcheck` on the scripts, `tests/lint-skills.sh` and `tests/smoke.sh` when it touches a script, anything under `skills/` or `tests/`, or CI. Skip them for changes only to `README.md`, `docs/`, `AGENTS.md` or `examples/config/`: no test reads those files.
- CI runs the shellcheck preinstalled on `ubuntu-latest` (0.11.0 as of 2026-12; not pinned, so it changes with the runner image). It may flag things your local version does not (e.g. SC2015 on `A && B || C`, write `{ A && B; } || C`; SC2258 on bare commas in a `for` list, quote them). If the local version differs, don't treat a local pass as proof.
- Never add real work data (organizations, repos, paths, tickets). The repo is public; `examples/config/` holds only fictitious values.
- Nothing is written to the repos where the kit is used: everything lives in the kit, in `~/.config/th-worktools/` or in `~/.worktrees/`.
- Scripts: `set -euo pipefail`, no interactive prompts, dry-run by default and `--yes` to execute. Messages go to stderr; `--json` writes a single object to stdout. Exceptions: `--help` output and, without `--json`, the `list` and `th-ctx index` rows go to stdout. Exit codes per §4.
- Network access is opt-in: subcommands stay offline unless a flag like `--remote` asks for it. The commands that always use the network (e.g. `th-wt new`/`pr`, dependency installs, `th-review` reading the PR with `gh`) are listed in `docs/<skill>.md`; keep that list in sync. The only refs written outside the kit are the `refs/remotes/origin/<branch>` that fetches update; never touch `origin/HEAD`.
- Never print the contents of `.env*` files or sensitive config; only file names. Config is parsed line by line, never with `source`.
- Bash 3.2 trap: never put `case … esac` inside `$( … )` (3.2 mis-parses the `)` of the patterns); move it to a function.
- Script paths in `SKILL.md` and `references/*.md`: always the fixed form `"$HOME/.local/share/th-worktools/skills/<skill>/scripts/…"`, never bare relative paths and never `${…}` (Claude Code always asks permission for commands with braces). `tests/lint-skills.sh` enforces it.
- Language: script messages (stderr, `--help`) and commit messages in English; `SKILL.md`, README, docs and test names in Spanish.
- Skills don't share files with each other.
- Scope: only what the current version's DoD requires. New ideas go to `docs/ideas.md`, not to the code.

## Git conventions

- Don't commit or push on your own initiative; only when asked.
- Commit messages follow Conventional Commits (`feat`, `fix`, `refactor`, `docs`, `test`, `chore`), in English, with a subject of 72 characters max.
- Story branches merge into `main` with squash, so the PR title follows Conventional Commits.
- Don't merge the release-please PR until the last story of the version in progress; §1 of its plan says whether it needs `Release-As` (§10).
- Never add `Co-Authored-By` or any AI attribution, in commits or PRs.
