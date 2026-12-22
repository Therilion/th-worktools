#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP
unset NX_NO_CLOUD NX_DAEMON

# gh, pnpm, npm y with-token falsos para evitar llamadas reales.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/gh" <<'GH'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >> "$TMP/gh.calls"
sub="${1:-}"
case "$sub" in
  pr)
    [ -f "$TMP/gh.pr_view.err" ] && { cat "$TMP/gh.pr_view.err" >&2; exit 1; }
    cat "$TMP/gh.pr_view.json"
    ;;
  *)
    echo "unexpected gh subcommand: $*" >&2
    exit 99
    ;;
esac
GH
chmod +x "$TMP/bin/gh"

cat > "$TMP/bin/pnpm" <<'PM'
#!/usr/bin/env bash
set -euo pipefail
tool="${0##*/}"
printf '%s %s\n' "$tool" "$*" >> "$TMP/pm.calls"
printf '%s\n' "$PWD" >> "$TMP/pm.pwds"
case "${1:-}" in
  install|ci)
    phase=install
    if [ -f "$TMP/pm.install.nx" ]; then
      mkdir -p "$PWD/node_modules/.bin"
      : > "$PWD/node_modules/.bin/nx"
      chmod +x "$PWD/node_modules/.bin/nx"
    fi
    ;;
  test|exec|run)
    nx_sub=0
    graph_out=""
    if [ "${1:-}" = exec ]; then
      for arg in "$@"; do
        case "$arg" in
          --graph=*)
            nx_sub=graph
            graph_out="${arg#--graph=}"
            ;;
        esac
      done
      if [ "$nx_sub" = 0 ]; then
        case " $* " in
          *" nx show projects "*) nx_sub=projects ;;
        esac
      fi
    fi
    if [ "$nx_sub" = projects ]; then
      printf 'NX_NO_CLOUD=%s NX_DAEMON=%s\n' "${NX_NO_CLOUD:-}" "${NX_DAEMON:-}" >> "$TMP/pm.envs"
      [ ! -f "$TMP/pm.nx.projects.out" ] || cat "$TMP/pm.nx.projects.out"
      [ ! -f "$TMP/pm.nx.projects.err" ] || cat "$TMP/pm.nx.projects.err" >&2
      if [ -f "$TMP/pm.nx.projects.sleep" ]; then
        sleep "$(cat "$TMP/pm.nx.projects.sleep")"
      fi
      if [ -f "$TMP/pm.nx.projects.rc" ]; then
        exit "$(cat "$TMP/pm.nx.projects.rc")"
      fi
      exit 0
    elif [ "$nx_sub" = graph ]; then
      printf 'NX_NO_CLOUD=%s NX_DAEMON=%s\n' "${NX_NO_CLOUD:-}" "${NX_DAEMON:-}" >> "$TMP/pm.envs"
      if [ -f "$TMP/pm.nx.graph.json" ] && [ -n "$graph_out" ]; then
        mkdir -p "$(dirname "$graph_out")"
        cp "$TMP/pm.nx.graph.json" "$graph_out"
      fi
      if [ -f "$TMP/pm.nx.graph.rc" ]; then
        exit "$(cat "$TMP/pm.nx.graph.rc")"
      fi
      exit 0
    fi
    phase=test
    if [ -f "$TMP/pm.test.touch" ]; then
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$f" in */*) mkdir -p "$PWD/${f%/*}" ;; esac
        : > "$PWD/$f"
      done < "$TMP/pm.test.touch"
    fi
    ;;
  *) echo "unexpected $tool args: $*" >&2; exit 99 ;;
esac
printf 'NX_NO_CLOUD=%s NX_DAEMON=%s\n' "${NX_NO_CLOUD:-}" "${NX_DAEMON:-}" >> "$TMP/pm.envs"
[ ! -f "$TMP/pm.$phase.out" ] || cat "$TMP/pm.$phase.out"
[ ! -f "$TMP/pm.$phase.err" ] || cat "$TMP/pm.$phase.err" >&2
if [ -f "$TMP/pm.$phase.sleep" ]; then
  sleep "$(cat "$TMP/pm.$phase.sleep")"
fi
if [ -f "$TMP/pm.$phase.hang" ]; then
  sleep 31 &
  echo $! > "$TMP/pm.$phase.child_pid"
  wait
fi
if [ -f "$TMP/pm.$phase.hang_noterm" ]; then
  (trap '' TERM; exec sleep 32) &
  echo $! > "$TMP/pm.$phase.child_pid"
  wait
fi
if [ -f "$TMP/pm.$phase.after" ]; then
  cat "$TMP/pm.$phase.after"
fi
if [ -f "$TMP/pm.$phase.rc" ]; then
  exit "$(cat "$TMP/pm.$phase.rc")"
fi
PM
chmod +x "$TMP/bin/pnpm"
ln -sf pnpm "$TMP/bin/npm"

cat > "$TMP/bin/with-token" <<'WT'
#!/usr/bin/env bash
set -euo pipefail
printf 'with-token %s\n' "$*" >> "$TMP/prefix.calls"
exec "$@"
WT
chmod +x "$TMP/bin/with-token"

export PATH="$TMP/bin:$PATH"

run_review() {
  local dir="$1"
  shift
  rc=0
  out="$(cd "$dir" && "$REVIEW" "$@" 2>"$TMP/review.err")" || rc=$?
  err="$(cat "$TMP/review.err")"
}

# Crea un worktree de PR falso en ~/.worktrees/<owner>/<repo>/pr-reviews/pr-<n>/code con rama review/pr-<n>.
setup_pr_worktree() {
  local n="$1"
  local slug="${2:-acme/demo}"
  local repo_dir="$TMP/repo-$n" wt_code wt_root
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "git@github.com:${slug}.git"
  printf 'linea 1\n' > "$repo_dir/app.txt"
  git -C "$repo_dir" add app.txt
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  wt_root="$HOME/.worktrees/$slug/pr-reviews/pr-$n"
  wt_code="$wt_root/code"
  mkdir -p "$wt_root"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$wt_code" main
  PR_DIR="$wt_root"
  PR_CODE="$wt_code"
}

commit_fixtures() {
  git -C "$PR_CODE" add -A
  git -C "$PR_CODE" commit -q -m "fixture"
}

reset_fakes() {
  rm -f "$TMP/gh.calls" "$TMP/gh.pr_view.err" "$TMP/gh.pr_view.json" \
    "$TMP/pm.calls" "$TMP/pm.pwds" "$TMP/pm.envs" "$TMP/prefix.calls" \
    "$TMP/pm.install.out" "$TMP/pm.install.err" "$TMP/pm.install.rc" "$TMP/pm.install.nx" \
    "$TMP/pm.install.sleep" "$TMP/pm.install.hang" "$TMP/pm.install.after" "$TMP/pm.install.child_pid" \
    "$TMP/pm.test.out" "$TMP/pm.test.err" "$TMP/pm.test.rc" "$TMP/pm.test.touch" \
    "$TMP/pm.test.sleep" "$TMP/pm.test.hang" "$TMP/pm.test.after" "$TMP/pm.test.child_pid" "$TMP/pm.test.hang_noterm" \
    "$TMP/pm.nx.projects.out" "$TMP/pm.nx.projects.err" "$TMP/pm.nx.projects.rc" "$TMP/pm.nx.projects.sleep" \
    "$TMP/pm.nx.graph.json" "$TMP/pm.nx.graph.rc" \
    "$HOME/.config/th-worktools/review.conf"
}

# 1. fork rechazado
name="fork rechazado: isCrossRepository true sale con 4 sin instalar ni ejecutar nada (con y sin --yes)"
reset_fakes
setup_pr_worktree 1
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
printf '{"isCrossRepository":true}\n' > "$TMP/gh.pr_view.json"

for flag in "" "--yes"; do
  rm -f "$TMP/pm.calls" "$TMP/gh.calls"
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" test "$flag"
  else
    run_review "$PR_CODE" test
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: refusing to run code from a fork" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
  grep -q '^pr view 1 --repo acme/demo --json isCrossRepository$' "$TMP/gh.calls" || fail "$name ($flag): gh calls=[$(cat "$TMP/gh.calls")]"
  [ ! -e "$TMP/pm.calls" ] || fail "$name ($flag): ejecutó pm en fork"
done
pass "$name"

# 2. sin lockfile -> 4; sin script test -> 4
name="sin lockfile soportado o sin script test en package.json sale con 4"
reset_fakes
setup_pr_worktree 2
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
touch "$PR_CODE/yarn.lock"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (sin lockfile): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no supported lockfile (pnpm-lock.yaml or package-lock.json); to run tests here, add 'test acme/demo <command>' to $HOME/.config/th-worktools/review.conf" ] || fail "$name (sin lockfile): msg=[$err]"

printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
rm -f "$PR_CODE/package.json"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (sin package.json): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no test script in package.json (pass --script <name>)" ] || fail "$name (sin package.json): msg=[$err]"

printf '{"scripts":{"build":"tsc"}}\n' > "$PR_CODE/package.json"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (sin scripts.test): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no test script in package.json (pass --script <name>)" ] || fail "$name (sin scripts.test): msg=[$err]"

printf '{"scripts":{"test":""}}\n' > "$PR_CODE/package.json"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (scripts.test vacío): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no test script in package.json (pass --script <name>)" ] || fail "$name (scripts.test vacío): msg=[$err]"
pass "$name"

# 3. falta el gestor -> 3 (y falta gh -> 3)
name="falta gh o el gestor de paquetes en PATH sale con 3"
reset_fakes
setup_pr_worktree 3
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

mkdir -p "$TMP/nogh" "$TMP/nopm"
for tool in env bash git jq; do ln -sf "$(command -v "$tool")" "$TMP/nogh/$tool"; done
for tool in env bash git jq awk sed grep head tail tr cat rm mv mktemp; do ln -sf "$(command -v "$tool")" "$TMP/nopm/$tool"; done
ln -sf "$TMP/bin/gh" "$TMP/nopm/gh"

rc=0
err="$(cd "$PR_CODE" && PATH="$TMP/nogh" "$REVIEW" test 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name (sin gh): exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: gh" ] || fail "$name (sin gh): msg=[$err]"

rc=0
err="$(cd "$PR_CODE" && PATH="$TMP/nopm" "$REVIEW" test 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name (sin pnpm): exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: pnpm" ] || fail "$name (sin pnpm): msg=[$err]"
pass "$name"

# 4. dry-run
name="dry-run muestra comandos de instalación y test sin crear tests.log ni ejecutar pm (texto y --json)"
reset_fakes
setup_pr_worktree 4
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
expected_dry="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  install: pnpm install --frozen-lockfile" \
  "  test:    pnpm test" \
  "  log:     $PR_DIR/tests.log")"
[ "$err" = "$expected_dry" ] || fail "$name (texto): err=[$err] esperado=[$expected_dry]"
[ ! -e "$PR_DIR/tests.log" ] || fail "$name (texto): creó tests.log"
[ ! -e "$TMP/pm.calls" ] || fail "$name (texto): llamó a pm"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (--json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .dry_run == true
  and .install == "pnpm install --frozen-lockfile"
  and .test == "pnpm test"
  and .log == $log
  and .mutated == false
  and (keys | sort == ["dry_run","install","log","mutated","test"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
[ ! -e "$PR_DIR/tests.log" ] || fail "$name (--json): creó tests.log"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--json): llamó a pm"
pass "$name"

# 5. tests que pasan
name="tests que pasan: --yes --json devuelve exit 0, seconds entero, log, sin salida de tests en terminal y failures solo con marcas"
reset_fakes
setup_pr_worktree 5
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'INSTALL_OUT_LINE\n' > "$TMP/pm.install.out"
printf 'INSTALL_ERR_LINE\n' > "$TMP/pm.install.err"
{
  printf 'PASS src/a.test.ts\n'
  printf 'Error: handled expected warning\n'
  for i in $(seq 1 25); do printf 'ok line %d\n' "$i"; done
} > "$TMP/pm.test.out"
printf 'TEST_ERR_LINE\n' > "$TMP/pm.test.err"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0
  and (.seconds | type == "number" and . >= 0 and floor == .)
  and .log == $log
  and .mutated == false
  and .timed_out == false
  and .failures == ["Error: handled expected warning"]
  and (keys_unsorted == ["exit","seconds","log","mutated","timed_out","failures"])
' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *INSTALL_OUT_LINE*|*INSTALL_ERR_LINE*|*PASS*|*TEST_ERR_LINE*|*"ok line"*)
    fail "$name: filtró salida de install/tests a stderr: [$err]" ;;
esac
expected_calls="$(printf '%s\n' "pnpm install --frozen-lockfile" "pnpm test")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
expected_pwds="$(printf '%s\n%s' "$PR_CODE" "$PR_CODE")"
[ "$(cat "$TMP/pm.pwds")" = "$expected_pwds" ] || fail "$name: pm.pwds=[$(cat "$TMP/pm.pwds")]"

# Sin --json muestra resumen en stderr y sobrescribe tests.log
run_review "$PR_CODE" test --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
case "$err" in
  *"th-review: tests exited 0 in "*"s; log: $PR_DIR/tests.log"*"  Error: handled expected warning"*) ;;
  *) fail "$name (texto): stderr=[$err]" ;;
esac
pass "$name"

# 6. tests que fallan
name="tests que fallan: script sale con 0, .exit refleja código, failures trae marcas (tope 50) + últimas 20 líneas"
reset_fakes
setup_pr_worktree 6
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '1\n' > "$TMP/pm.test.rc"
{
  printf 'FAIL src/a.test.ts\n'
  printf '✗ should validate\n'
  printf '× broken case\n'
  printf '● Test suite failed\n'
  printf 'not ok 1 - bad\n'
  printf 'Error: boom\n'
  for i in $(seq 1 25); do printf 'other %d\n' "$i"; done
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (6 marcas): exit=$rc, esperado 0: [$err]"
expected_f6="$(
  {
    printf '%s\n' 'FAIL src/a.test.ts' '✗ should validate' '× broken case' '● Test suite failed' 'not ok 1 - bad' 'Error: boom'
    for i in $(seq 6 25); do printf 'other %d\n' "$i"; done
  } | jq -R . | jq -s .
)"
printf '%s' "$out" | jq -e --argjson exp "$expected_f6" '
  .exit == 1 and .failures == $exp
' >/dev/null || fail "$name (6 marcas): JSON=[$out]"

# Tope de 50 marcas + 20 líneas finales = 70 entradas
{
  for i in $(seq 1 60); do printf 'FAIL case %d\n' "$i"; done
  for i in $(seq 1 25); do printf 'tail %d\n' "$i"; done
} > "$TMP/pm.test.out"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (tope 50): exit=$rc, esperado 0: [$err]"
expected_cap="$(
  {
    for i in $(seq 1 50); do printf 'FAIL case %d\n' "$i"; done
    for i in $(seq 6 25); do printf 'tail %d\n' "$i"; done
  } | jq -R . | jq -s .
)"
printf '%s' "$out" | jq -e --argjson exp "$expected_cap" '
  .exit == 1 and (.failures | length == 70) and .failures == $exp
' >/dev/null || fail "$name (tope 50): JSON=[$out]"
pass "$name"

# 7. log completo
name="tests.log guarda la salida completa de instalación y de tests y sobrescribe ejecuciones previas"
reset_fakes
setup_pr_worktree 7
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'OLD_STALE_LOG_LINE\n' > "$PR_DIR/tests.log"
printf 'install step 1\n' > "$TMP/pm.install.out"
printf 'install warning\n' > "$TMP/pm.install.err"
printf 'test line 1\ntest line 2\n' > "$TMP/pm.test.out"
printf 'test stderr line\n' > "$TMP/pm.test.err"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
expected_log="$(printf '%s\n' "install step 1" "install warning" "test line 1" "test line 2" "test stderr line")"
[ "$(cat "$PR_DIR/tests.log")" = "$expected_log" ] || fail "$name: log=[$(cat "$PR_DIR/tests.log")]"
pass "$name"

# 8. instalación fallida
name="instalación fallida sale con 1, imprime últimas 20 líneas del log en stderr y no corre tests"
reset_fakes
setup_pr_worktree 8
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '2\n' > "$TMP/pm.install.rc"
for i in $(seq 1 25); do printf 'inst line %d\n' "$i"; done > "$TMP/pm.install.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
case "$err" in
  *"inst line 6"*"inst line 25"*"th-review: pnpm install failed (exit 2); see $PR_DIR/tests.log") ;;
  *) fail "$name: stderr inesperado: [$err]" ;;
esac
case "$err" in
  *"inst line 5"*) fail "$name: stderr incluyó líneas anteriores al tail -n 20: [$err]" ;;
esac
[ "$(cat "$TMP/pm.calls")" = "pnpm install --frozen-lockfile" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
pass "$name"

# 9. deps-prefix
name="deps-prefix en review.conf envuelve solo install según owner (sin distinguir mayúsculas) y soporta npm ci"
reset_fakes
setup_pr_worktree 9
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
mkdir -p "$HOME/.config/th-worktools"
printf '# comentario\n\ndeps-prefix ACME with-token\n' > "$HOME/.config/th-worktools/review.conf"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .dry_run == true
  and .install == "with-token pnpm install --frozen-lockfile"
  and .test == "pnpm test"
' >/dev/null || fail "$name (dry-run): JSON=[$out]"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes): exit=$rc, esperado 0: [$err]"
[ "$(cat "$TMP/prefix.calls")" = "with-token pnpm install --frozen-lockfile" ] || fail "$name (prefix.calls): [$(cat "$TMP/prefix.calls")]"
expected_calls9="$(printf '%s\n' "pnpm install --frozen-lockfile" "pnpm test")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls9" ] || fail "$name (pm.calls): [$(cat "$TMP/pm.calls")]"

# Otro owner en review.conf -> sin prefijo
rm -f "$TMP/prefix.calls" "$TMP/pm.calls"
printf 'deps-prefix other-org with-token\n' > "$HOME/.config/th-worktools/review.conf"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (otro owner): exit=$rc: [$err]"
[ ! -e "$TMP/prefix.calls" ] || fail "$name (otro owner): usó prefijo: [$(cat "$TMP/prefix.calls")]"

# package-lock.json -> npm ci con prefijo
rm -f "$PR_CODE/pnpm-lock.yaml" "$TMP/prefix.calls" "$TMP/pm.calls"
printf '{}\n' > "$PR_CODE/package-lock.json"
commit_fixtures
printf 'deps-prefix acme with-token\n' > "$HOME/.config/th-worktools/review.conf"
run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (npm dry-run): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.install == "with-token npm ci" and .test == "npm test"' >/dev/null || fail "$name (npm dry-run): JSON=[$out]"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (npm --yes): exit=$rc: [$err]"
[ "$(cat "$TMP/prefix.calls")" = "with-token npm ci" ] || fail "$name (npm prefix.calls): [$(cat "$TMP/prefix.calls")]"
expected_npm="$(printf '%s\n' "npm ci" "npm test")"
[ "$(cat "$TMP/pm.calls")" = "$expected_npm" ] || fail "$name (npm pm.calls): [$(cat "$TMP/pm.calls")]"
pass "$name"

# 10. review.conf inválido y prefijo fuera de PATH
name="review.conf inválido sale con 4 indicando archivo:línea y prefijo fuera de PATH sale con 3"
reset_fakes
setup_pr_worktree 10
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
conf="$HOME/.config/th-worktools/review.conf"
mkdir -p "$(dirname "$conf")"

# Acción desconocida
printf '# comentario\nlink .env\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (unknown action): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: $conf:2: unknown action 'link' (only 'deps-prefix' and 'test' are supported)" ] || fail "$name (unknown action): msg=[$err]"

# Cantidad incorrecta de campos (2 y 4)
printf 'deps-prefix acme\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (2 campos): exit=$rc: [$err]"
[ "$err" = "th-review: $conf:1: expected 'deps-prefix <owner> <command>'" ] || fail "$name (2 campos): msg=[$err]"

printf 'deps-prefix acme with-token extra\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (4 campos): exit=$rc: [$err]"
[ "$err" = "th-review: $conf:1: expected 'deps-prefix <owner> <command>'" ] || fail "$name (4 campos): msg=[$err]"

# Comando con '/'
printf 'deps-prefix acme ./with-token\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (con /): exit=$rc: [$err]"
[ "$err" = "th-review: $conf:1: deps-prefix must be a command name in PATH, without '/': ./with-token" ] || fail "$name (con /): msg=[$err]"

# Owner duplicado (incluso para otro owner y distinto case)
printf 'deps-prefix acme with-token\ndeps-prefix other one\ndeps-prefix OTHER two\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (duplicado): exit=$rc: [$err]"
[ "$err" = "th-review: $conf:3: duplicate deps-prefix for OTHER (line 2)" ] || fail "$name (duplicado): msg=[$err]"

# review.conf que no es archivo regular legible (directorio)
rm -f "$conf"
mkdir -p "$conf"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (directorio): exit=$rc: [$err]"
[ "$err" = "th-review: cannot read $conf" ] || fail "$name (directorio): msg=[$err]"
rmdir "$conf"

# Prefijo no existente en PATH -> 3
printf 'deps-prefix acme missing-wrapper\n' > "$conf"
run_review "$PR_CODE" test
[ "$rc" = 3 ] || fail "$name (sin prefijo en PATH): exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: deps-prefix missing-wrapper is not an executable in PATH (shell functions and aliases do not count)" ] || fail "$name (sin prefijo en PATH): msg=[$err]"
pass "$name"

# 11. no es un worktree de PR -> 4
name="test fuera de un worktree de PR sale con 4 sin llamar a gh"
reset_fakes
mkdir -p "$TMP/norepo"
run_review "$TMP/norepo" test
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: msg=[$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh fuera de worktree"
pass "$name"

# 12. --help, argumentos inválidos y error de gh pr view (criterio de interfaz CLI)
name="--help/-h en test sale con 0, flags inválidos con 2 y error de gh pr view con 4"
reset_fakes
for flag in --help -h; do
  run_review "$TMP/norepo" test "$flag"
  [ "$rc" = 0 ] || fail "$name ($flag): exit=$rc, esperado 0: [$err]"
  case "$out" in *Usage:*test*) ;; *) fail "$name ($flag): falta Usage/test: [$out]" ;; esac
  [ -z "$err" ] || fail "$name ($flag): stderr no vacío: [$err]"
done
run_review "$TMP/norepo" test --bogus
[ "$rc" = 2 ] || fail "$name (--bogus): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: unknown option: --bogus"*) ;; *) fail "$name (--bogus): err=[$err]" ;; esac

setup_pr_worktree 12
printf 'gh: HTTP 404: Not Found\n' > "$TMP/gh.pr_view.err"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (gh error): exit=$rc, esperado 4: [$err]"
case "$err" in *"HTTP 404: Not Found"*) ;; *) fail "$name (gh error): msg=[$err]" ;; esac

rm -f "$TMP/gh.pr_view.err"
printf '{"unexpected":1}\n' > "$TMP/gh.pr_view.json"
run_review "$PR_CODE" test
[ "$rc" = 4 ] || fail "$name (gh unexpected): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: unexpected output from gh pr view" ] || fail "$name (gh unexpected): msg=[$err]"
pass "$name"

# 13. línea larga (>1.2 MB) en failures va por stdin a jq (sin ARG_MAX)
name="línea de fallo de ~1.2 MB no rompe jq por Argument list too long"
reset_fakes
setup_pr_worktree 13
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '1\n' > "$TMP/pm.test.rc"
{ printf 'Error: '; head -c 1200000 /dev/zero | tr '\0' x; printf '\n'; } > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 1
  and (.failures[0] | startswith("Error: "))
  and ((.failures[0] | length) > 1200000)
' >/dev/null || fail "$name (--json): JSON inválido o inesperado"

run_review "$PR_CODE" test --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
pass "$name"

# 14. byte NUL en el log no hace que grep lo trate como binario
name="byte NUL en tests.log no impide extraer las marcas de fallo (grep -a)"
reset_fakes
setup_pr_worktree 14
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '1\n' > "$TMP/pm.test.rc"
printf 'x\0y\nFAIL src/a.test.ts\n' > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 1
  and (.failures | any(. == "FAIL src/a.test.ts"))
  and (.failures | all(contains("Binary file") | not))
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 15. failures (marcas y últimas 20 líneas) lee solo la salida de test, no la de install
name="failures extrae marcas y tail solo de la salida de test, mientras tests.log conserva install y test"
reset_fakes
setup_pr_worktree 15
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

# (a) install con Error:/FAIL, tests pasan sin marcas -> failures == []
printf 'Error: transient\nFAIL fetch\n' > "$TMP/pm.install.out"
printf 'all green\n' > "$TMP/pm.test.out"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .failures == []' >/dev/null || fail "$name (a): JSON=[$out]"

# (b) install con Error: transient, test imprime 3 líneas y sale con 1 -> failures = exactamente las 3 líneas de test
printf 'Error: transient\n' > "$TMP/pm.install.out"
printf '1\n' > "$TMP/pm.test.rc"
printf 't1\nt2\nt3\n' > "$TMP/pm.test.out"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (b): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 1 and .failures == ["t1","t2","t3"]' >/dev/null || fail "$name (b): JSON=[$out]"
grep -qxF 'Error: transient' "$PR_DIR/tests.log" || fail "$name (b): tests.log perdió salida de install: [$(cat "$PR_DIR/tests.log")]"
pass "$name"

# 16. tests.log no escribible (p. ej. un directorio) sale con 1 sin ejecutar pm
name="tests.log no escribible sale con 1 (cannot write) sin llamar a pm"
reset_fakes
setup_pr_worktree 16
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
mkdir -p "$PR_DIR/tests.log"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
[ "$err" = "th-review: cannot write $PR_DIR/tests.log" ] || fail "$name: msg=[$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm sin poder escribir tests.log"
pass "$name"

# 17. nx dry-run --json con --base main
name="nx dry-run --json muestra comando nx affected con env y sha de origin/main sin script test"
reset_fakes
setup_pr_worktree 17
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
base17="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"

run_review "$PR_CODE" test --base main --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: stderr no vacío: [$err]"
expected_nx_cmd="NX_NO_CLOUD=true NX_DAEMON=false pnpm exec nx affected -t typecheck,lint,test --base=$base17 --head=HEAD --output-style=static"
printf '%s' "$out" | jq -e --arg cmd "$expected_nx_cmd" '
  .dry_run == true
  and .install == "pnpm install --frozen-lockfile"
  and .test == $cmd
' >/dev/null || fail "$name: JSON=[$out]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm en dry-run"
pass "$name"

# 18. nx --yes (pnpm y npm) con NX_NO_CLOUD=true NX_DAEMON=false solo en test
name="nx --yes ejecuta nx affected con NX_NO_CLOUD/NX_DAEMON solo en test (pnpm y npm)"
reset_fakes
setup_pr_worktree 18
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
base18="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (pnpm): exit=$rc, esperado 0: [$err]"
expected_pnpm_nx="NX_NO_CLOUD=true NX_DAEMON=false pnpm exec nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --output-style=static"
case "$err" in *"th-review: running tests ($expected_pnpm_nx)"*) ;; *) fail "$name (pnpm progress): [$err]" ;; esac
expected_calls18="$(printf '%s\n' \
  "pnpm install --frozen-lockfile" \
  "pnpm exec nx show projects --affected --base=$base18 --head=HEAD --json" \
  "pnpm exec nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --graph=$PR_DIR/nx-graph.json" \
  "pnpm exec nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --output-style=static")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls18" ] || fail "$name (pnpm calls): [$(cat "$TMP/pm.calls")]"
expected_envs18="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD=true NX_DAEMON=false" "NX_NO_CLOUD=true NX_DAEMON=false" "NX_NO_CLOUD=true NX_DAEMON=false")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs18" ] || fail "$name (pnpm envs): [$(cat "$TMP/pm.envs")]"

# Variante npm (package-lock.json)
reset_fakes
rm -rf "$PR_CODE/pnpm-lock.yaml" "$PR_CODE/node_modules"
printf '{}\n' > "$PR_CODE/package-lock.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (npm): exit=$rc, esperado 0: [$err]"
expected_npm_nx="NX_NO_CLOUD=true NX_DAEMON=false npm exec --no -- nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --output-style=static"
case "$err" in *"th-review: running tests ($expected_npm_nx)"*) ;; *) fail "$name (npm progress): [$err]" ;; esac
expected_npm_calls18="$(printf '%s\n' \
  "npm ci" \
  "npm exec --no -- nx show projects --affected --base=$base18 --head=HEAD --json" \
  "npm exec --no -- nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --graph=$PR_DIR/nx-graph.json" \
  "npm exec --no -- nx affected -t typecheck,lint,test --base=$base18 --head=HEAD --output-style=static")"
[ "$(cat "$TMP/pm.calls")" = "$expected_npm_calls18" ] || fail "$name (npm calls): [$(cat "$TMP/pm.calls")]"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs18" ] || fail "$name (npm envs): [$(cat "$TMP/pm.envs")]"
pass "$name"

# 19. nx sin --base usa origin/HEAD; --base inexistente sale con 4 sin llamar a pm
name="nx sin --base usa el sha de origin/HEAD y --base inexistente sale con 4 sin llamar a pm"
reset_fakes
setup_pr_worktree 19
git -C "$TMP/repo-19" checkout -q -b develop main
printf 'dev\n' > "$TMP/repo-19/dev.txt"
git -C "$TMP/repo-19" add dev.txt
git -C "$TMP/repo-19" commit -q -m "dev"
git -C "$PR_CODE" update-ref refs/remotes/origin/develop "$(git -C "$TMP/repo-19" rev-parse develop)"
git -C "$PR_CODE" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/develop
dev_sha="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/develop)"

printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (origin/HEAD): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg cmd "NX_NO_CLOUD=true NX_DAEMON=false pnpm exec nx affected -t typecheck,lint,test --base=$dev_sha --head=HEAD --output-style=static" '
  .test == $cmd
' >/dev/null || fail "$name (origin/HEAD): JSON=[$out]"

run_review "$PR_CODE" test --base nope --yes
[ "$rc" = 4 ] || fail "$name (--base nope): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no local ref for base: origin/nope" ] || fail "$name (--base nope): msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--base nope): llamó a pm"

run_review "$PR_CODE" test --base
[ "$rc" = 2 ] || fail "$name (--base sin valor): exit=$rc, esperado 2: [$err]"
pass "$name"

# 20. --script <name>
name="--script elige <pm> run <name> sobre nx.json y test, rechaza script ausente (4) e inválidos (2)"
reset_fakes
setup_pr_worktree 20
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
printf '{"scripts":{"test":"vitest","test:cli":"vitest cli"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --script test:cli --json
[ "$rc" = 0 ] || fail "$name (dry-run con nx.json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and .test == "NX_NO_CLOUD=true NX_DAEMON=false pnpm run test:cli"' >/dev/null || fail "$name (dry-run con nx.json): JSON=[$out]"

run_review "$PR_CODE" test --script test:cli --yes --json
[ "$rc" = 0 ] || fail "$name (--yes con nx.json): exit=$rc, esperado 0: [$err]"
expected_calls20="$(printf '%s\n' "pnpm install --frozen-lockfile" "pnpm run test:cli")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls20" ] || fail "$name (calls): [$(cat "$TMP/pm.calls")]"
expected_envs20_nx="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD=true NX_DAEMON=false")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs20_nx" ] || fail "$name (envs con nx.json): [$(cat "$TMP/pm.envs")]"

# --script sin nx.json -> sin variables NX
rm -f "$PR_CODE/nx.json" "$TMP/pm.calls" "$TMP/pm.envs"
run_review "$PR_CODE" test --script test:cli --json
[ "$rc" = 0 ] || fail "$name (dry-run sin nx.json): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and .test == "pnpm run test:cli"' >/dev/null || fail "$name (dry-run sin nx.json): JSON=[$out]"

run_review "$PR_CODE" test --script test:cli --yes --json
[ "$rc" = 0 ] || fail "$name (--yes sin nx.json): exit=$rc: [$err]"
expected_envs20_plain="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD= NX_DAEMON=")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs20_plain" ] || fail "$name (envs sin nx.json): [$(cat "$TMP/pm.envs")]"
printf '{}\n' > "$PR_CODE/nx.json"

# --base inválido también falla con --script
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --base nope --script test:cli --yes
[ "$rc" = 4 ] || fail "$name (--base nope con --script): exit=$rc: [$err]"
[ "$err" = "th-review: no local ref for base: origin/nope" ] || fail "$name (--base nope con --script): msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--base nope con --script): llamó a pm"

# script ausente -> 4, sin llamar a pm
printf '{"scripts":{"test":"vitest"}}\n' > "$PR_CODE/package.json"
run_review "$PR_CODE" test --script test:cli --yes
[ "$rc" = 4 ] || fail "$name (script ausente): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no script 'test:cli' in package.json" ] || fail "$name (script ausente): msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (script ausente): llamó a pm"

# --script sin valor o empezando por '-' -> 2
run_review "$PR_CODE" test --script
[ "$rc" = 2 ] || fail "$name (--script sin valor): exit=$rc, esperado 2: [$err]"

run_review "$PR_CODE" test --script ""
[ "$rc" = 2 ] || fail "$name (--script vacío): exit=$rc, esperado 2: [$err]"

run_review "$PR_CODE" test --script -x
[ "$rc" = 2 ] || fail "$name (--script -x): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: invalid script name: -x"*) ;; *) fail "$name (--script -x): err=[$err]" ;; esac
pass "$name"

# 21. marca ✖ (U+2716) en nx aparece en .failures
name="marca ✖ (U+2716) de nx aparece en .failures"
reset_fakes
setup_pr_worktree 21
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf '1\n' > "$TMP/pm.test.rc"
{
  printf '✖  nx run app:test\n'
  for i in $(seq 1 25); do printf 'summary line %d\n' "$i"; done
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 1 and .failures[0] == "✖  nx run app:test"' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 22. nx.json sin node_modules/.bin/nx tras instalar sale con 4 sin correr tests
name="nx.json sin ejecutable node_modules/.bin/nx tras instalar sale con 4 sin correr tests"
reset_fakes
setup_pr_worktree 22
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'install ok line\n' > "$TMP/pm.install.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in
  *"th-review: nx is not installed in this repo (node_modules/.bin/nx)") ;;
  *) fail "$name: msg=[$err]" ;;
esac
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
[ "$(cat "$TMP/pm.calls")" = "pnpm install --frozen-lockfile" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
[ "$(cat "$PR_DIR/tests.log")" = "install ok line" ] || fail "$name: tests.log=[$(cat "$PR_DIR/tests.log")]"
# Con --projects (nx run-many) se exige igual
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --projects a --yes --json
[ "$rc" = 4 ] || fail "$name (--projects): exit=$rc, esperado 4: [$err]"
case "$err" in
  *"th-review: nx is not installed in this repo (node_modules/.bin/nx)") ;;
  *) fail "$name (--projects): msg=[$err]" ;;
esac
[ "$(cat "$TMP/pm.calls")" = "pnpm install --frozen-lockfile" ] || fail "$name (--projects): pm.calls=[$(cat "$TMP/pm.calls")]"
pass "$name"

# 23. failures sin códigos ANSI ni líneas vacías (vitest bajo nx fuerza el color); tests.log intacto
name="failures quita códigos ANSI y líneas vacías, y tests.log conserva la salida original"
reset_fakes
setup_pr_worktree 23
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '1\n' > "$TMP/pm.test.rc"
{
  printf '\033[31m   \033[31m×\033[31m should resolve a client\033[39m\033[32m 2\033[2mms\033[22m\033[39m\n'
  printf '\033[41m\033[1m FAIL \033[22m\033[49m src/a.spec.ts\n'
  printf '\n   \n'
  printf 'Failed tasks:\n'
  printf '\n'
  printf -- '- app:test\n'
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
expected_ansi='[
  "Failed tasks:",
  "- app:test",
  "   × should resolve a client 2ms",
  " FAIL  src/a.spec.ts",
  "   × should resolve a client 2ms",
  " FAIL  src/a.spec.ts",
  "Failed tasks:",
  "- app:test"
]'
printf '%s' "$out" | jq -e --argjson exp "$expected_ansi" '.exit == 1 and .failures == $exp' >/dev/null || fail "$name: JSON=[$out]"
grep -q "$(printf '\033')\[41m" "$PR_DIR/tests.log" || fail "$name: tests.log perdió los códigos ANSI"
pass "$name"

# 24. test sin cambios en code/: tests.log y mutated false (dry-run y --yes)
name="test sin cambios en code/: tests.log y mutated false (dry-run y --yes)"
reset_fakes
setup_pr_worktree 24
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .dry_run == true and .mutated == false and .log == $log
' >/dev/null || fail "$name (dry-run): JSON=[$out]"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0 and .mutated == false and .log == $log
' >/dev/null || fail "$name (--yes): JSON=[$out]"
[ -f "$PR_DIR/tests.log" ] || fail "$name (--yes): falta tests.log"
[ ! -e "$PR_DIR/tests.mutant.log" ] || fail "$name (--yes): creó tests.mutant.log"
pass "$name"

# 25. test con code/ cambiado: tests.mutant.log y mutated true en el dry-run
name="test con code/ cambiado: tests.mutant.log y mutated true en el dry-run"
reset_fakes
setup_pr_worktree 25
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'mutated line\n' >> "$PR_CODE/app.txt"

run_review "$PR_CODE" test
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
expected_dry25="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  install: pnpm install --frozen-lockfile" \
  "  test:    pnpm test" \
  "  log:     $PR_DIR/tests.mutant.log")"
[ "$err" = "$expected_dry25" ] || fail "$name (texto): err=[$err] esperado=[$expected_dry25]"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (--json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.mutant.log" '
  .dry_run == true and .mutated == true and .log == $log
' >/dev/null || fail "$name (--json): JSON=[$out]"
[ ! -e "$PR_DIR/tests.mutant.log" ] || fail "$name: creó tests.mutant.log en dry-run"
[ ! -e "$PR_DIR/tests.log" ] || fail "$name: creó tests.log en dry-run"
pass "$name"

# 26. test con .codegraph/ sin seguimiento: cuenta como limpio
name="test con .codegraph/ sin seguimiento: cuenta como limpio"
reset_fakes
setup_pr_worktree 26
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
mkdir -p "$PR_CODE/.codegraph"
printf 'index data\n' > "$PR_CODE/.codegraph/codegraph.db"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .dry_run == true and .mutated == false and .log == $log
' >/dev/null || fail "$name (dry-run): JSON=[$out]"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0 and .mutated == false and .log == $log
' >/dev/null || fail "$name (--yes): JSON=[$out]"
case "$err" in
  *"warning:"*|*"left new files"*) fail "$name: avisó por .codegraph/: [$err]" ;;
esac
pass "$name"

# 27. test que deja archivos nuevos en code/: avisa con sus nombres
name="test que deja archivos nuevos en code/: avisa con sus nombres"
reset_fakes
setup_pr_worktree 27
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'coverage/lcov.info\nextra.txt\n' > "$TMP/pm.test.touch"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0 and .mutated == false and .log == $log
' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *"th-review: warning: install or test left new files in code/: coverage/, extra.txt"*) ;;
  *) fail "$name: faltó aviso con nombres: [$err]" ;;
esac
pass "$name"

# 28. test que empieza con code/ cambiado: no avisa de archivos nuevos
name="test que empieza con code/ cambiado: no avisa de archivos nuevos"
reset_fakes
setup_pr_worktree 28
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'mutated line\n' >> "$PR_CODE/app.txt"
printf 'coverage/lcov.info\n' > "$TMP/pm.test.touch"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.mutant.log" '
  .exit == 0 and .mutated == true and .log == $log
' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *"warning:"*|*"left new files"*) fail "$name: avisó cuando empezó cambiado: [$err]" ;;
esac
pass "$name"

# 29. --timeout inválido sale con 2 sin instalar
name="--timeout inválido (abc, -1, vacío, >6 dígitos, sin valor) sale con 2 sin instalar y 999999 se acepta"
reset_fakes
setup_pr_worktree 29
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

for bad_val in abc -1 "" 9999999; do
  run_review "$PR_CODE" test --timeout "$bad_val" --yes
  [ "$rc" = 2 ] || fail "$name ($bad_val): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: --timeout requires a whole number of seconds (0 = no limit)"*) ;; *) fail "$name ($bad_val): err=[$err]" ;; esac
done

run_review "$PR_CODE" test --timeout
[ "$rc" = 2 ] || fail "$name (sin valor): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --timeout requires a whole number of seconds (0 = no limit)"*) ;; *) fail "$name (sin valor): err=[$err]" ;; esac

run_review "$PR_CODE" test --timeout 999999 --json
[ "$rc" = 0 ] || fail "$name (999999): exit=$rc, esperado 0: [$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm"
pass "$name"

# 30. plazo vence durante la instalación
name="plazo vence durante la instalación sale con 1, imprime aviso timed out y no corre tests"
reset_fakes
setup_pr_worktree 30
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'install partial line\n' > "$TMP/pm.install.out"
: > "$TMP/pm.install.hang"

run_review "$PR_CODE" test --timeout 1 --yes --json
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
case "$err" in
  *"install partial line"*"th-review: pnpm install timed out after 1s; see $PR_DIR/tests.log") ;;
  *) fail "$name: stderr inesperado: [$err]" ;;
esac
[ "$(cat "$TMP/pm.calls")" = "pnpm install --frozen-lockfile" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
[ -f "$TMP/pm.install.child_pid" ] || fail "$name: falta child_pid"
child_pid="$(cat "$TMP/pm.install.child_pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name: hijo sleep ($child_pid) sigue vivo"
fi
pass "$name"

# 31. plazo vence durante los tests (JSON y texto)
name="plazo vence durante los tests sale con 0, timed_out true, exit 124, failures del log y sin hijos vivos"
reset_fakes
setup_pr_worktree 31
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'FAIL src/hang.test.ts\nbefore hang line\n' > "$TMP/pm.test.out"
: > "$TMP/pm.test.hang"

run_review "$PR_CODE" test --timeout 2 --yes --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 124
  and .timed_out == true
  and .log == $log
  and .mutated == false
  and (.seconds | type == "number" and . >= 0 and floor == .)
  and .failures == ["FAIL src/hang.test.ts", "FAIL src/hang.test.ts", "before hang line"]
  and (keys_unsorted == ["exit","seconds","log","mutated","timed_out","failures"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
[ -f "$TMP/pm.test.child_pid" ] || fail "$name (--json): falta child_pid"
child_pid="$(cat "$TMP/pm.test.child_pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name (--json): hijo sleep ($child_pid) sigue vivo"
fi

rm -f "$TMP/pm.test.child_pid"
run_review "$PR_CODE" test --timeout 2 --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
case "$err" in
  *"th-review: tests timed out after 2s; log: $PR_DIR/tests.log"*"  FAIL src/hang.test.ts"*"  before hang line"*) ;;
  *) fail "$name (texto): stderr inesperado: [$err]" ;;
esac
[ -f "$TMP/pm.test.child_pid" ] || fail "$name (texto): falta child_pid"
child_pid="$(cat "$TMP/pm.test.child_pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name (texto): hijo sleep ($child_pid) sigue vivo"
fi
pass "$name"

# 32. --timeout 08 se acepta (no octal)
name="--timeout 08 se acepta (no octal)"
reset_fakes
setup_pr_worktree 32
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --timeout 08 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 33. --timeout 0 no corta un comando que dura más de 1 s
name="--timeout 0 no corta un comando que dura más de 1 s"
reset_fakes
setup_pr_worktree 33
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '2\n' > "$TMP/pm.test.sleep"
printf 'AFTER_SLEEP\n' > "$TMP/pm.test.after"

run_review "$PR_CODE" test --timeout 0 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .timed_out == false' >/dev/null || fail "$name: JSON=[$out]"
grep -qxF 'AFTER_SLEEP' "$PR_DIR/tests.log" || fail "$name: falta AFTER_SLEEP en tests.log: [$(cat "$PR_DIR/tests.log")]"
pass "$name"

# 34. SIGKILL a th-review con --timeout 0 no deja procesos hijos huérfanos
name="SIGKILL a th-review con --timeout 0 no deja procesos hijos huérfanos"
reset_fakes
setup_pr_worktree 34
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
: > "$TMP/pm.test.hang"

(cd "$PR_CODE" && exec "$REVIEW" test --timeout 0 --yes --json >/dev/null 2>"$TMP/review.err") &
rev_pid=$!

waited=0
while [ ! -s "$TMP/pm.test.child_pid" ] && [ "$waited" -lt 50 ]; do
  sleep 0.1
  waited=$((waited + 1))
done
[ -s "$TMP/pm.test.child_pid" ] || { kill -KILL "$rev_pid" 2>/dev/null || true; fail "$name: no creó child_pid"; }
child_pid="$(cat "$TMP/pm.test.child_pid")"

kill -KILL "$rev_pid" 2>/dev/null || true
wait "$rev_pid" 2>/dev/null || true

waited=0
while kill -0 "$child_pid" 2>/dev/null && [ "$waited" -lt 40 ]; do
  sleep 0.1
  waited=$((waited + 1))
done
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name: hijo sleep ($child_pid) sigue vivo tras SIGKILL"
fi
pass "$name"

# 35. un hijo que ignora SIGTERM muere con SIGKILL tras la gracia de 2 s
name="plazo vence con un hijo que ignora SIGTERM: lo mata con SIGKILL tras 2 s"
reset_fakes
setup_pr_worktree 35
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
: > "$TMP/pm.test.hang_noterm"

run_review "$PR_CODE" test --timeout 2 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 124 and .timed_out == true' >/dev/null || fail "$name: JSON=[$out]"
child_pid="$(cat "$TMP/pm.test.child_pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name: hijo que ignora SIGTERM ($child_pid) sigue vivo"
fi
pass "$name"

# 36. instalación y tests comparten un único plazo
name="instalación y tests comparten el plazo: la instalación de 4 s deja menos de 6 s a los tests"
reset_fakes
setup_pr_worktree 36
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '4\n' > "$TMP/pm.install.sleep"
: > "$TMP/pm.test.hang"

# Plazo único: <= 5 s de tests (2 s restantes, 1 s de redondeo de SECONDS y 2 s de gracia si el grupo aún parece vivo); reiniciado: >= 6 s.
run_review "$PR_CODE" test --timeout 6 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.timed_out == true and .seconds <= 5' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 37. SIGKILL a th-review con plazo no deja hijos ni el marcador temporal
name="SIGKILL a th-review con plazo no deja hijos vivos ni th-timeout.* en TMPDIR"
reset_fakes
setup_pr_worktree 37
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
: > "$TMP/pm.test.hang"
mkdir -p "$TMP/rwd-tmp"

(cd "$PR_CODE" && TMPDIR="$TMP/rwd-tmp" exec "$REVIEW" test --timeout 60 --yes --json >/dev/null 2>"$TMP/review.err") &
rev_pid=$!

waited=0
while [ ! -s "$TMP/pm.test.child_pid" ] && [ "$waited" -lt 50 ]; do
  sleep 0.1
  waited=$((waited + 1))
done
[ -s "$TMP/pm.test.child_pid" ] || { kill -KILL "$rev_pid" 2>/dev/null || true; fail "$name: no creó child_pid"; }
child_pid="$(cat "$TMP/pm.test.child_pid")"

kill -KILL "$rev_pid" 2>/dev/null || true
wait "$rev_pid" 2>/dev/null || true

waited=0
while kill -0 "$child_pid" 2>/dev/null && [ "$waited" -lt 40 ]; do
  sleep 0.1
  waited=$((waited + 1))
done
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name: hijo sleep ($child_pid) sigue vivo tras SIGKILL"
fi
left="$(find "$TMP/rwd-tmp" -name 'th-timeout.*' 2>/dev/null)"
[ -z "$left" ] || fail "$name: quedó el marcador: [$left]"
pass "$name"

# 38. bloque Failed tasks: de nx aparece al inicio de failures, seguido de tope 50 marcas y últimas 20 líneas
name="nx Failed tasks: encabeza failures antes de las 50 marcas y la cola de 20 líneas"
reset_fakes
setup_pr_worktree 38
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf '1\n' > "$TMP/pm.test.rc"
{
  for i in $(seq 1 60); do printf 'FAIL case %d\n' "$i"; done
  printf ' NX   Running targets typecheck, lint, test for 3 projects failed\n\n'
  printf '\033[1mFailed tasks:\033[22m\n\n'
  printf -- '- a:typecheck\n- b:lint\n- b:test\n\n'
  printf '  Run duration:      687ms\n'
  printf '  Cache:             0/3 hit (0%%)\n'
  printf -- '- not a failed task\n'
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
expected_nx_ft="$(
  {
    printf '%s\n' 'Failed tasks:' '- a:typecheck' '- b:lint' '- b:test'
    for i in $(seq 1 50); do printf 'FAIL case %d\n' "$i"; done
    for i in $(seq 49 60); do printf 'FAIL case %d\n' "$i"; done
    printf '%s\n' \
      ' NX   Running targets typecheck, lint, test for 3 projects failed' \
      'Failed tasks:' \
      '- a:typecheck' \
      '- b:lint' \
      '- b:test' \
      '  Run duration:      687ms' \
      '  Cache:             0/3 hit (0%)' \
      '- not a failed task'
  } | jq -R . | jq -s .
)"
printf '%s' "$out" | jq -e --argjson exp "$expected_nx_ft" '
  .exit == 1
  and (.failures | length == 74)
  and (.failures[0:4] == ["Failed tasks:","- a:typecheck","- b:lint","- b:test"])
  and .failures == $exp
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 39. eslint con (0 errors se excluye de las marcas de failures; con errores se conserva, y entran los errores de tsc y eslint
name="eslint con 0 errors se excluye de las marcas de failures; sus errores y los de tsc entran"
reset_fakes
setup_pr_worktree 39
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '%s\n' \
  '✖ 21 problems (0 errors, 21 warnings)' \
  '✖ 1 problem (0 errors, 1 warning)' \
  '✖ 3 problems (2 errors, 1 warning)' \
  'FAIL src/lint.spec.ts > reports (0 errors) for clean input' \
  "src/a.ts(3,5): error TS2322: Type 'string' is not assignable to type 'number'." \
  "  12:5  error  'x' is defined but never used  no-unused-vars" \
  "  20:98  warning  Unknown word: \"claude\"  @cspell/spellchecker" > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 0 and .failures == [
    "✖ 3 problems (2 errors, 1 warning)",
    "FAIL src/lint.spec.ts > reports (0 errors) for clean input",
    "src/a.ts(3,5): error TS2322: Type '"'"'string'"'"' is not assignable to type '"'"'number'"'"'.",
    "  12:5  error  '"'"'x'"'"' is defined but never used  no-unused-vars"
  ]
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 40. nx --yes --json reporta projects por proyecto afectado (in_diff, raíz más larga, configuración, estado)
name="nx --yes --json devuelve projects con in_diff, tasks ordenadas, estado y llamadas de grafo"
reset_fakes
setup_pr_worktree 40
printf 'lockfileVersion: 9.0\n' > "$TMP/repo-40/pnpm-lock.yaml"
printf '{}\n' > "$TMP/repo-40/nx.json"
git -C "$TMP/repo-40" add pnpm-lock.yaml nx.json
git -C "$TMP/repo-40" commit -q -m "nx base"
git -C "$TMP/repo-40" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main

mkdir -p "$PR_CODE/packages/a/sub" "$PR_CODE/packages/bb"
printf 'export const sub = 1;\n' > "$PR_CODE/packages/a/sub/z.ts"
printf 'export const bb = 1;\n' > "$PR_CODE/packages/bb/y.ts"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
base40="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"

printf 'WARN  Ignoring something\n["root","c","b","a","a-sub"]\n' > "$TMP/pm.nx.projects.out"
cat > "$TMP/pm.nx.graph.json" <<'JSON'
{
  "graph": {
    "nodes": {
      "root": { "data": { "root": "." } },
      "a": { "data": { "root": "packages/a" } },
      "a-sub": { "data": { "root": "packages/a/sub" } },
      "b": { "data": { "root": "packages/b" } },
      "bb": { "data": { "root": "packages/bb" } },
      "c": { "data": { "root": "apps/c" } },
      "lib": { "data": { "root": "packages/lib" } }
    }
  },
  "tasks": {
    "tasks": {
      "a:test": { "target": { "project": "a", "target": "test" } },
      "a:lint:ci": { "target": { "project": "a", "target": "lint" }, "configuration": "ci" },
      "a:typecheck": { "target": { "project": "a", "target": "typecheck" } },
      "b:test:ci": { "target": { "project": "b", "target": "test" }, "configuration": "ci" },
      "b:lint": { "target": { "project": "b", "target": "lint" } },
      "lib:build": { "target": { "project": "lib", "target": "build" } }
    }
  }
}
JSON
printf '1\n' > "$TMP/pm.test.rc"
{
  printf '> nx run lib:build\n\n'
  printf '> nx run a:typecheck  [local cache]\n\n'
  printf '> nx run a:lint:ci\n\n'
  printf '> nx run a:test\n\n'
  printf '> nx run b:test:ci\n\n'
  printf 'Failed tasks:\n\n'
  printf -- '- b:test:ci\n'
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
expected_projects40='[
  {
    "name": "a",
    "in_diff": false,
    "tasks": [
      {"target": "typecheck", "status": "success"},
      {"target": "lint", "status": "success"},
      {"target": "test", "status": "success"}
    ]
  },
  {
    "name": "a-sub",
    "in_diff": true,
    "tasks": []
  },
  {
    "name": "b",
    "in_diff": false,
    "tasks": [
      {"target": "lint", "status": "unknown"},
      {"target": "test", "status": "failed"}
    ]
  },
  {
    "name": "c",
    "in_diff": false,
    "tasks": []
  },
  {
    "name": "root",
    "in_diff": false,
    "tasks": []
  }
]'
printf '%s' "$out" | jq -e --argjson exp "$expected_projects40" '
  .exit == 1 and .projects == $exp
' >/dev/null || fail "$name: JSON=[$out]"
expected_calls40="$(printf '%s\n' \
  "pnpm install --frozen-lockfile" \
  "pnpm exec nx show projects --affected --base=$base40 --head=HEAD --json" \
  "pnpm exec nx affected -t typecheck,lint,test --base=$base40 --head=HEAD --graph=$PR_DIR/nx-graph.json" \
  "pnpm exec nx affected -t typecheck,lint,test --base=$base40 --head=HEAD --output-style=static")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls40" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
expected_envs40="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD=true NX_DAEMON=false" "NX_NO_CLOUD=true NX_DAEMON=false" "NX_NO_CLOUD=true NX_DAEMON=false")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs40" ] || fail "$name: pm.envs=[$(cat "$TMP/pm.envs")]"
grep -qxF 'WARN  Ignoring something' "$PR_DIR/nx-graph.log" || fail "$name: falta salida en nx-graph.log"
! grep -q 'WARN  Ignoring something' "$PR_DIR/tests.log" || fail "$name: nx-graph.log se mezcló en tests.log"

# Al tocar un archivo en la raíz (nx.json), root pasa a in_diff: true; packages/b-extra (sin nodo propio) no es de b
printf '{"affected":{}}\n' > "$PR_CODE/nx.json"
mkdir -p "$PR_CODE/packages/b-extra"
printf 'export const x = 1;\n' > "$PR_CODE/packages/b-extra/x.ts"
commit_fixtures
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (root diff): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  (.projects[] | select(.name == "root") | .in_diff) == true
  and (.projects[] | select(.name == "a-sub") | .in_diff) == true
  and (.projects[] | select(.name == "a") | .in_diff) == false
  and (.projects[] | select(.name == "b") | .in_diff) == false
' >/dev/null || fail "$name (root diff): JSON=[$out]"
pass "$name"

# 41. Timeout en la fase de test Nx deja en unknown las tareas con cabecera y sin fallo
name="nx --yes --json con timeout en test deja en unknown las tareas con cabecera y sin fallo"
reset_fakes
setup_pr_worktree 41
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
mkdir -p "$PR_CODE/packages/a"
printf 'export const a = 1;\n' > "$PR_CODE/packages/a/x.ts"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf '["a"]\n' > "$TMP/pm.nx.projects.out"
cat > "$TMP/pm.nx.graph.json" <<'JSON'
{
  "graph": { "nodes": { "a": { "data": { "root": "packages/a" } } } },
  "tasks": {
    "tasks": {
      "a:typecheck": { "target": { "project": "a", "target": "typecheck" } },
      "a:lint": { "target": { "project": "a", "target": "lint" } },
      "a:test": { "target": { "project": "a", "target": "test" } }
    }
  }
}
JSON
{
  printf '> nx run a:typecheck\n\n'
  printf '> nx run a:lint\n\n'
  printf '> nx run a:test\n\n'
  printf 'Failed tasks:\n\n'
  printf -- '- a:lint\n'
} > "$TMP/pm.test.out"
: > "$TMP/pm.test.hang"

run_review "$PR_CODE" test --timeout 2 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 124
  and .timed_out == true
  and .projects == [
    {
      "name": "a",
      "in_diff": true,
      "tasks": [
        {"target": "typecheck", "status": "unknown"},
        {"target": "lint", "status": "failed"},
        {"target": "test", "status": "unknown"}
      ]
    }
  ]
' >/dev/null || fail "$name: JSON=[$out]"
if [ -f "$TMP/pm.test.child_pid" ]; then
  child_pid="$(cat "$TMP/pm.test.child_pid")"
  if kill -0 "$child_pid" 2>/dev/null; then
    kill -KILL "$child_pid" 2>/dev/null || true
    fail "$name: hijo sleep ($child_pid) sigue vivo"
  fi
fi
pass "$name"

# 42. fallos o timeout en show projects / --graph / merge-base -> projects null
name="nx show projects o --graph con fallo, JSON roto o timeout devuelve projects null"
reset_fakes
setup_pr_worktree 42
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"

printf '1\n' > "$TMP/pm.nx.projects.rc"
printf '["a"]\n' > "$TMP/pm.nx.projects.out"
printf '1\n' > "$TMP/pm.test.rc"
printf 'FAIL src/a.test.ts\n' > "$TMP/pm.test.out"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (rc=1): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 1 and .projects == null and (.failures | any(. == "FAIL src/a.test.ts"))
' >/dev/null || fail "$name (rc=1): JSON=[$out]"

rm -f "$TMP/pm.nx.projects.rc" "$TMP/pm.test.rc"
printf '{"not":"an array"}\n' > "$TMP/pm.nx.projects.out"
printf 'all good\n' > "$TMP/pm.test.out"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (no array): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .projects == null' >/dev/null || fail "$name (no array): JSON=[$out]"

# graph con rc=1 -> projects null
printf '["a"]\n' > "$TMP/pm.nx.projects.out"
printf '1\n' > "$TMP/pm.nx.graph.rc"
printf '{"graph":{"nodes":{}},"tasks":{"tasks":{}}}\n' > "$TMP/pm.nx.graph.json"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (graph rc=1): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .projects == null' >/dev/null || fail "$name (graph rc=1): JSON=[$out]"

# graph que escribe JSON roto ({) -> projects null
rm -f "$TMP/pm.nx.graph.rc"
printf '{' > "$TMP/pm.nx.graph.json"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (graph inválido): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .projects == null' >/dev/null || fail "$name (graph inválido): JSON=[$out]"

# show projects que supera --timeout -> projects null, exit 124, timed_out true, sin --graph ni test
rm -f "$TMP/pm.calls"
printf '10\n' > "$TMP/pm.nx.projects.sleep"
printf '{"graph":{"nodes":{"a":{"data":{"root":"packages/a"}}}},"tasks":{"tasks":{}}}\n' > "$TMP/pm.nx.graph.json"
run_review "$PR_CODE" test --timeout 2 --yes --json
[ "$rc" = 0 ] || fail "$name (projects timeout): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 124 and .timed_out == true and .projects == null
' >/dev/null || fail "$name (projects timeout): JSON=[$out]"
if grep -qE -- '--graph=|--output-style=static' "$TMP/pm.calls"; then
  fail "$name (projects timeout): lanzó --graph o test tras agotar el plazo: [$(cat "$TMP/pm.calls")]"
fi

# merge-base inexistente -> projects null y aviso por stderr
rm -f "$TMP/pm.nx.projects.sleep"
git -C "$PR_CODE" checkout -q --orphan orphan-42
git -C "$PR_CODE" commit -q -m "orphan"
git -C "$PR_CODE" branch -M "review/pr-42"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (sin merge-base): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and .projects == null' >/dev/null || fail "$name (sin merge-base): JSON=[$out]"
case "$err" in
  *"no merge base"*) ;;
  *) fail "$name (sin merge-base): faltó aviso en stderr=[$err]" ;;
esac
pass "$name"

# 43. Sin nx.json, con --script, en dry-run Nx y en texto sin --json: sin projects ni llamadas extra
name="sin nx.json, con --script, en dry-run Nx y en texto sin --json no hay clave projects ni llamadas extra"
reset_fakes
setup_pr_worktree 43
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
printf '{"scripts":{"test":"vitest","custom":"vitest custom"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"

# (a) dry-run Nx
run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run Nx): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and (has("projects") | not)' >/dev/null || fail "$name (dry-run Nx): JSON=[$out]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (dry-run Nx): llamó a pm"

# (b) texto sin --json en Nx
run_review "$PR_CODE" test --yes
[ "$rc" = 0 ] || fail "$name (texto Nx): exit=$rc: [$err]"
[ -z "$out" ] || fail "$name (texto Nx): stdout no vacío: [$out]"
if grep -qE 'show projects|--graph=' "$TMP/pm.calls"; then
  fail "$name (texto Nx): hizo llamadas extra: [$(cat "$TMP/pm.calls")]"
fi

# (c) --script con nx.json
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --script custom --yes --json
[ "$rc" = 0 ] || fail "$name (--script): exit=$rc: [$err]"
printf '%s' "$out" | jq -e 'has("projects") | not' >/dev/null || fail "$name (--script): JSON=[$out]"
if grep -qE 'show projects|--graph=' "$TMP/pm.calls"; then
  fail "$name (--script): hizo llamadas extra: [$(cat "$TMP/pm.calls")]"
fi

# (d) sin nx.json
rm -f "$PR_CODE/nx.json" "$TMP/pm.calls"
commit_fixtures
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (sin nx.json): exit=$rc: [$err]"
printf '%s' "$out" | jq -e 'has("projects") | not' >/dev/null || fail "$name (sin nx.json): JSON=[$out]"
if grep -qE 'show projects|--graph=' "$TMP/pm.calls"; then
  fail "$name (sin nx.json): hizo llamadas extra: [$(cat "$TMP/pm.calls")]"
fi
pass "$name"

# 44. failures sin OSC 8 (BEL ni ESC\) ni CR en la cola de 20 líneas, conservando texto del enlace y tests.log intacto
name="failures quita OSC 8 (BEL y ESC\\) y CR en la cola de 20 líneas conservando texto visible y tests.log"
reset_fakes
setup_pr_worktree 44
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '1\n' > "$TMP/pm.test.rc"
esc44="$(printf '\033')"
bel44="$(printf '\007')"
{
  for i in $(seq 1 5); do printf 'head %d\n' "$i"; done
  printf 'see %s]8;;https://example.com/a%slink bel%s]8;;%s here\r\n' "$esc44" "$bel44" "$esc44" "$bel44"
  printf 'see %s]8;;https://example.com/b%s\\link st%s]8;;%s\\ here\r\n' "$esc44" "$esc44" "$esc44" "$esc44"
  printf '%s(Bplain %s[>4;2mmode\tkept\r\n' "$esc44" "$esc44"
  printf 'spin1\rspin2\r\n'
  for i in $(seq 1 16); do printf 'tail %d\r\n' "$i"; done
} > "$TMP/pm.test.out"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .exit == 1
  and (.failures | any(. == "see link bel here"))
  and (.failures | any(. == "see link st here"))
  and (.failures | any(. == "plain mode\tkept"))
  and (.failures | any(. == "spin1spin2"))
  and (.failures | all(contains("\u001b") | not))
  and (.failures | all(contains("\u0007") | not))
  and (.failures | all(contains("\r") | not))
' >/dev/null || fail "$name: JSON=[$out]"
grep -q "${esc44}(B" "$PR_DIR/tests.log" || fail "$name: tests.log perdió ESC(B"
grep -q "${esc44}\[>4;2m" "$PR_DIR/tests.log" || fail "$name: tests.log perdió ESC[>4;2m"
grep -q "${esc44}\]8;;https://example.com/a${bel44}" "$PR_DIR/tests.log" || fail "$name: tests.log perdió OSC 8 BEL"
grep -q "${esc44}\]8;;https://example.com/b${esc44}\\\\" "$PR_DIR/tests.log" || fail "$name: tests.log perdió OSC 8 ST"
grep -q $'\r' "$PR_DIR/tests.log" || fail "$name: tests.log perdió CR"
pass "$name"

# 45. --projects dry-run --json (con nx.json, con y sin origin/HEAD)
name="--projects dry-run --json genera nx run-many y funciona sin origin/HEAD ni --base"
reset_fakes
setup_pr_worktree 45
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --projects a,b --json
[ "$rc" = 0 ] || fail "$name (con origin/HEAD): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (con origin/HEAD): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '
  .dry_run == true
  and .install == "pnpm install --frozen-lockfile"
  and .test == "NX_NO_CLOUD=true NX_DAEMON=false pnpm exec nx run-many -t typecheck,lint,test --projects=a,b --output-style=static"
  and (has("projects") | not)
' >/dev/null || fail "$name (con origin/HEAD): JSON=[$out]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (con origin/HEAD): llamó a pm"

git -C "$PR_CODE" symbolic-ref -d refs/remotes/origin/HEAD
run_review "$PR_CODE" test --projects a,b --json
[ "$rc" = 0 ] || fail "$name (sin origin/HEAD): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (sin origin/HEAD): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '
  .dry_run == true
  and .test == "NX_NO_CLOUD=true NX_DAEMON=false pnpm exec nx run-many -t typecheck,lint,test --projects=a,b --output-style=static"
  and (has("projects") | not)
' >/dev/null || fail "$name (sin origin/HEAD): JSON=[$out]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (sin origin/HEAD): llamó a pm"
pass "$name"

# 46. --projects --yes --json en pnpm y npm
name="--projects --yes --json ejecuta solo install, show projects y run-many (sin grafo) con NX_* solo en las llamadas a nx y sin clave projects"
reset_fakes
setup_pr_worktree 46
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf 'WARN  Ignoring something\n["a","b","c"]\n' > "$TMP/pm.nx.projects.out"

run_review "$PR_CODE" test --projects a,b --yes --json
[ "$rc" = 0 ] || fail "$name (pnpm): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0
  and (.seconds | type == "number")
  and .log == $log
  and .mutated == false
  and .timed_out == false
  and .failures == []
  and (has("projects") | not)
  and (keys_unsorted == ["exit","seconds","log","mutated","timed_out","failures"])
' >/dev/null || fail "$name (pnpm): JSON=[$out]"
expected_calls46_pnpm="$(printf '%s\n' \
  "pnpm install --frozen-lockfile" \
  "pnpm exec nx show projects --json" \
  "pnpm exec nx run-many -t typecheck,lint,test --projects=a,b --output-style=static")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls46_pnpm" ] || fail "$name (pnpm calls): [$(cat "$TMP/pm.calls")]"
expected_envs46="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD=true NX_DAEMON=false" "NX_NO_CLOUD=true NX_DAEMON=false")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs46" ] || fail "$name (pnpm envs): [$(cat "$TMP/pm.envs")]"

reset_fakes
rm -rf "$PR_CODE/pnpm-lock.yaml" "$PR_CODE/node_modules"
printf '{}\n' > "$PR_CODE/package-lock.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf 'WARN  Ignoring something\n["a","b","c"]\n' > "$TMP/pm.nx.projects.out"

run_review "$PR_CODE" test --projects a,b --yes --json
[ "$rc" = 0 ] || fail "$name (npm): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
  .exit == 0
  and (.seconds | type == "number")
  and .log == $log
  and .mutated == false
  and .timed_out == false
  and .failures == []
  and (has("projects") | not)
  and (keys_unsorted == ["exit","seconds","log","mutated","timed_out","failures"])
' >/dev/null || fail "$name (npm): JSON=[$out]"
expected_calls46_npm="$(printf '%s\n' \
  "npm ci" \
  "npm exec --no -- nx show projects --json" \
  "npm exec --no -- nx run-many -t typecheck,lint,test --projects=a,b --output-style=static")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls46_npm" ] || fail "$name (npm calls): [$(cat "$TMP/pm.calls")]"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs46" ] || fail "$name (npm envs): [$(cat "$TMP/pm.envs")]"
pass "$name"

# 47. --projects errores 2 sin llamar a gh ni al pm
name="--projects sin nx.json, con --script o con valor inválido sale con 2 sin llamar a gh ni a pm"
reset_fakes
setup_pr_worktree 47
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest"}}\n' > "$PR_CODE/package.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

run_review "$PR_CODE" test --projects a,b
[ "$rc" = 2 ] || fail "$name (sin nx.json): exit=$rc, esperado 2: [$err]"
[ "$err" = "th-review: --projects requires an Nx workspace (nx.json)" ] || fail "$name (sin nx.json): err=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name (sin nx.json): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (sin nx.json): llamó a pm"

printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures

run_review "$PR_CODE" test --projects a,b --script test
[ "$rc" = 2 ] || fail "$name (--projects --script): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --projects and --script cannot be used together"*) ;; *) fail "$name (--projects --script): err=[$err]" ;; esac
[ ! -e "$TMP/gh.calls" ] || fail "$name (--projects --script): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--projects --script): llamó a pm"

run_review "$PR_CODE" test --script test --projects a,b
[ "$rc" = 2 ] || fail "$name (--script --projects): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --projects and --script cannot be used together"*) ;; *) fail "$name (--script --projects): err=[$err]" ;; esac
[ ! -e "$TMP/gh.calls" ] || fail "$name (--script --projects): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--script --projects): llamó a pm"

run_review "$PR_CODE" test --projects
[ "$rc" = 2 ] || fail "$name (--projects sin valor): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --projects requires a comma-separated list of Nx projects"*) ;; *) fail "$name (--projects sin valor): err=[$err]" ;; esac
[ ! -e "$TMP/gh.calls" ] || fail "$name (--projects sin valor): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--projects sin valor): llamó a pm"

run_review "$PR_CODE" test --projects ""
[ "$rc" = 2 ] || fail "$name (--projects vacío): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --projects requires a comma-separated list of Nx projects"*) ;; *) fail "$name (--projects vacío): err=[$err]" ;; esac
[ ! -e "$TMP/gh.calls" ] || fail "$name (--projects vacío): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--projects vacío): llamó a pm"

for v47 in ',' ',,'; do
  run_review "$PR_CODE" test --projects "$v47"
  [ "$rc" = 2 ] || fail "$name (--projects $v47): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: --projects requires a comma-separated list of Nx projects"*) ;; *) fail "$name (--projects $v47): err=[$err]" ;; esac
  [ ! -e "$TMP/gh.calls" ] || fail "$name (--projects $v47): llamó a gh"
  [ ! -e "$TMP/pm.calls" ] || fail "$name (--projects $v47): llamó a pm"
done

run_review "$PR_CODE" test --projects -x
[ "$rc" = 2 ] || fail "$name (--projects -x): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: invalid project list: -x"*) ;; *) fail "$name (--projects -x): err=[$err]" ;; esac
[ ! -e "$TMP/gh.calls" ] || fail "$name (--projects -x): llamó a gh"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--projects -x): llamó a pm"
pass "$name"

# 48. --projects con un nombre desconocido sale con 2 sin correr tests; sin lista legible avisa y corre
name="--projects con proyecto desconocido sale con 2 tras show projects; si no hay lista, avisa y corre run-many"
reset_fakes
setup_pr_worktree 48
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{}\n' > "$PR_CODE/nx.json"
commit_fixtures
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.nx"
printf '["a","b"]\n' > "$TMP/pm.nx.projects.out"

run_review "$PR_CODE" test --projects a,typo,,otro --yes --json
[ "$rc" = 2 ] || fail "$name (desconocido): exit=$rc, esperado 2: [$err]"
case "$err" in *"th-review: unknown Nx project(s): typo,otro") ;; *) fail "$name (desconocido): err=[$err]" ;; esac
[ -z "$out" ] || fail "$name (desconocido): stdout no vacío: [$out]"
expected_calls48="$(printf '%s\n' "pnpm install --frozen-lockfile" "pnpm exec nx show projects --json")"
[ "$(cat "$TMP/pm.calls")" = "$expected_calls48" ] || fail "$name (desconocido): pm.calls=[$(cat "$TMP/pm.calls")]"

for case48 in rc json; do
  rm -f "$TMP/pm.calls" "$TMP/pm.nx.projects.rc"
  if [ "$case48" = rc ]; then
    printf '1\n' > "$TMP/pm.nx.projects.rc"
  else
    printf 'not json\n' > "$TMP/pm.nx.projects.out"
  fi
  run_review "$PR_CODE" test --projects typo --yes --json
  [ "$rc" = 0 ] || fail "$name ($case48): exit=$rc, esperado 0: [$err]"
  case "$err" in *"th-review: warning: cannot list Nx projects; not checking --projects names"*) ;; *) fail "$name ($case48): err=[$err]" ;; esac
  grep -qxF "pnpm exec nx run-many -t typecheck,lint,test --projects=typo --output-style=static" "$TMP/pm.calls" || fail "$name ($case48): no corrió run-many: [$(cat "$TMP/pm.calls")]"
done
pass "$name"
