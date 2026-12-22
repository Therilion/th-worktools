#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP
unset NX_NO_CLOUD NX_DAEMON

HAS_NODE_GLOB=0
if command -v node >/dev/null 2>&1 && node -e 'process.exit(typeof require("node:path").matchesGlob === "function" ? 0 : 1)' >/dev/null 2>&1; then
  HAS_NODE_GLOB=1
fi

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
printf 'NX_NO_CLOUD=%s NX_DAEMON=%s\n' "${NX_NO_CLOUD:-}" "${NX_DAEMON:-}" >> "$TMP/pm.envs"

case "${1:-}" in
  install|ci)
    phase=install
    if [ -f "$TMP/pm.install.stryker" ]; then
      mkdir -p "$PWD/node_modules/.bin"
      : > "$PWD/node_modules/.bin/stryker"
      chmod +x "$PWD/node_modules/.bin/stryker"
    fi
    ;;
  exec)
    phase=stryker
    shift
    if [ "${1:-}" = "--no" ]; then
      shift
    fi
    if [ "${1:-}" = "--" ]; then
      shift
    fi
    [ "${1:-}" = "stryker" ] || { echo "unexpected exec target: $*" >&2; exit 99; }
    printf '%s\n' "$@" > "$TMP/stryker.argv"
    wrapper="${3:-}"
    if [ -n "$wrapper" ] && [ -f "$wrapper" ]; then
      cp "$wrapper" "$TMP/stryker.wrapper.mjs"
      report_rel="$(sed -n 's/.*fileName: "\([^"]*\)".*/\1/p' "$wrapper" | head -n 1)"
    else
      report_rel=""
    fi
    run_n=1
    if [ -f "$TMP/stryker.count" ]; then
      run_n=$(( $(cat "$TMP/stryker.count") + 1 ))
    fi
    printf '%s\n' "$run_n" > "$TMP/stryker.count"
    printf '%s\n' "$@" > "$TMP/stryker.argv.$run_n"
    [ -n "$wrapper" ] && [ -f "$wrapper" ] && cp "$wrapper" "$TMP/stryker.wrapper.$run_n.mjs" || true
    if [ -f "$TMP/pm.stryker.make_tmp" ]; then
      tmp_rel=""
      if [ -n "$wrapper" ] && [ -f "$wrapper" ]; then
        tmp_rel="$(sed -n 's/.*tempDirName: "\([^"]*\)".*/\1/p' "$wrapper" | head -n 1)"
      fi
      tmp_rel="${tmp_rel:-.stryker-tmp}"
      mkdir -p "$PWD/$tmp_rel/sandbox"
      : > "$PWD/$tmp_rel/sandbox/tmp.js"
    fi
    if [ -f "$TMP/pm.stryker.hang_on" ] && [ "$(cat "$TMP/pm.stryker.hang_on")" = "$run_n" ]; then
      if [ -f "$TMP/pm.stryker.partial_json" ] && [ -n "$report_rel" ]; then
        case "$report_rel" in
          /*) out_json="$report_rel" ;;
          *) out_json="$PWD/$report_rel" ;;
        esac
        mkdir -p "$(dirname "$out_json")"
        cp "$TMP/pm.stryker.partial_json" "$out_json"
      fi
      sleep 31 &
      printf '%s\n' "$!" > "$TMP/stryker.child.pid"
      wait "$!"
    fi
    if [ -f "$TMP/pm.stryker.sleep" ]; then
      sleep "$(cat "$TMP/pm.stryker.sleep")"
    fi
    if [ -f "$TMP/pm.stryker.leave_file" ]; then
      newf="$(cat "$TMP/pm.stryker.leave_file")"
      mkdir -p "$PWD/$(dirname "$newf")"
      : > "$PWD/$newf"
    fi
    src_json="$TMP/pm.stryker.json"
    if [ -f "$TMP/pm.stryker.json.$run_n" ]; then
      src_json="$TMP/pm.stryker.json.$run_n"
    fi
    if [ -f "$src_json" ] && [ ! -f "$TMP/pm.stryker.skip_json" ] && [ -n "$report_rel" ]; then
      case "$report_rel" in
        /*) out_json="$report_rel" ;;
        *) out_json="$PWD/$report_rel" ;;
      esac
      mkdir -p "$(dirname "$out_json")"
      cp "$src_json" "$out_json"
    fi
    if [ -f "$TMP/pm.stryker.fail_on" ] && [ "$(cat "$TMP/pm.stryker.fail_on")" = "$run_n" ]; then
      fail_rc=2
      [ -f "$TMP/pm.stryker.fail_rc" ] && fail_rc="$(cat "$TMP/pm.stryker.fail_rc")"
      [ ! -f "$TMP/pm.stryker.out" ] || cat "$TMP/pm.stryker.out"
      [ ! -f "$TMP/pm.stryker.err" ] || cat "$TMP/pm.stryker.err" >&2
      exit "$fail_rc"
    fi
    ;;
  *)
    echo "unexpected $tool args: $*" >&2
    exit 99
    ;;
esac

[ ! -f "$TMP/pm.$phase.out" ] || cat "$TMP/pm.$phase.out"
[ ! -f "$TMP/pm.$phase.err" ] || cat "$TMP/pm.$phase.err" >&2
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

# Crea un worktree de PR falso con repo JS/TS y Stryker configurado en main.
setup_pr_worktree() {
  local n="$1"
  local slug="${2:-acme/demo}"
  local repo_dir="$TMP/repo-$n" wt_code wt_root
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "git@github.com:${slug}.git"
  printf 'node_modules/\n' > "$repo_dir/.gitignore"
  printf 'lockfileVersion: 9.0\n' > "$repo_dir/pnpm-lock.yaml"
  printf '{"name":"demo","devDependencies":{"@stryker-mutator/core":"^9.0.0"}}\n' > "$repo_dir/package.json"
  printf 'export default { testRunner: "vitest" };\n' > "$repo_dir/stryker.config.mjs"
  mkdir -p "$repo_dir/src"
  printf 'export function f1() { return 1; }\n' > "$repo_dir/src/a.ts"
  git -C "$repo_dir" add .
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  wt_root="$HOME/.worktrees/$slug/pr-reviews/pr-$n"
  wt_code="$wt_root/code"
  mkdir -p "$wt_root"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$wt_code" main
  PR_DIR="$wt_root"
  PR_CODE="$wt_code"
  REPO_DIR="$repo_dir"
}

commit_pr_change() {
  git -C "$PR_CODE" add -A
  git -C "$PR_CODE" commit -q -m "${1:-pr change}"
}

reset_fakes() {
  rm -f "$TMP/gh.calls" "$TMP/gh.pr_view.err" "$TMP/gh.pr_view.json" \
    "$TMP/pm.calls" "$TMP/pm.pwds" "$TMP/pm.envs" "$TMP/prefix.calls" \
    "$TMP/stryker.argv" "$TMP/stryker.argv."* "$TMP/stryker.wrapper.mjs" "$TMP/stryker.wrapper."* "$TMP/stryker.count" \
    "$TMP/pm.install.out" "$TMP/pm.install.err" "$TMP/pm.install.rc" "$TMP/pm.install.stryker" \
    "$TMP/pm.stryker.out" "$TMP/pm.stryker.err" "$TMP/pm.stryker.rc" "$TMP/pm.stryker.fail_on" "$TMP/pm.stryker.fail_rc" \
    "$TMP/pm.stryker.json" "$TMP/pm.stryker.json."* "$TMP/pm.stryker.skip_json" \
    "$TMP/pm.stryker.make_tmp" "$TMP/pm.stryker.sleep" "$TMP/pm.stryker.leave_file" \
    "$TMP/pm.stryker.hang_on" "$TMP/pm.stryker.partial_json" "$TMP/stryker.child.pid" \
    "$HOME/.config/th-worktools/review.conf"
}

# 1. mutate sin Stryker configurado (sin devDependency o sin archivo de config) sale con 4
name="mutate sin Stryker configurado (sin devDependency o sin archivo de config) sale con 4"
reset_fakes
setup_pr_worktree 1
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"

# (a) sin @stryker-mutator/core en devDependencies
printf '{"name":"demo","dependencies":{"@stryker-mutator/core":"^9.0.0"}}\n' > "$PR_CODE/package.json"
commit_pr_change "move stryker out of devDependencies"
run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name (sin devDep): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: stryker is not configured in this repo" ] || fail "$name (sin devDep): msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name (sin devDep): llamó a pm"

# (b) sin package.json
rm -f "$PR_CODE/package.json"
commit_pr_change "remove package.json"
run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name (sin package.json): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: stryker is not configured in this repo" ] || fail "$name (sin package.json): msg=[$err]"

# (c) con devDependency pero sin archivo de config (con rangos JS/TS)
printf '{"name":"demo","devDependencies":{"@stryker-mutator/core":"^9.0.0"}}\n' > "$PR_CODE/package.json"
rm -f "$PR_CODE/stryker.config.mjs"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "remove stryker config"
run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name (sin config): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: stryker is not configured in this repo" ] || fail "$name (sin config): msg=[$err]"

# (d) stryker.conf.json5 solo -> 4 (solo json, js, mjs, cjs)
printf '{"testRunner":"vitest"}\n' > "$PR_CODE/stryker.conf.json5"
commit_pr_change "add stryker.conf.json5"
run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name (json5): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: stryker is not configured in this repo" ] || fail "$name (json5): msg=[$err]"

# (e) reconoce .stryker.conf.json (con punto delante)
rm -f "$PR_CODE/stryker.conf.json5"
printf '{"testRunner":"vitest"}\n' > "$PR_CODE/.stryker.conf.json"
commit_pr_change "add .stryker.conf.json"
run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (.stryker.conf.json): exit=$rc, esperado 0: [$err]"
pass "$name"

# 2. mutate en un fork sale con 4 sin instalar
name="mutate en un fork sale con 4 sin instalar"
reset_fakes
setup_pr_worktree 2
printf '{"isCrossRepository":true}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change"

for flag in "" "--yes"; do
  rm -f "$TMP/pm.calls" "$TMP/gh.calls"
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" mutate "$flag"
  else
    run_review "$PR_CODE" mutate
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: refusing to run code from a fork" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
  grep -q '^pr view 2 --repo acme/demo --json isCrossRepository$' "$TMP/gh.calls" || fail "$name ($flag): gh.calls=[$(cat "$TMP/gh.calls")]"
  [ ! -e "$TMP/pm.calls" ] || fail "$name ($flag): llamó a pm en fork"
done
pass "$name"

# 3. mutate con code/ cambiado sale con 4 y sugiere restore
name="mutate con code/ cambiado sale con 4 y sugiere restore"
reset_fakes
setup_pr_worktree 3
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'dirty\n' > "$PR_CODE/src/a.ts"

run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name (modificado): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: code/ has uncommitted changes; run th-review restore to list them (--yes undoes them)" ] || fail "$name (modificado): msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name (modificado): llamó a gh con code/ sucio"
[ ! -e "$TMP/pm.calls" ] || fail "$name (modificado): llamó a pm con code/ sucio"

# .codegraph/ sin seguimiento no bloquea mutate
git -C "$PR_CODE" checkout -- src/a.ts
mkdir -p "$PR_CODE/.codegraph"
printf 'idx\n' > "$PR_CODE/.codegraph/index.db"
run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (.codegraph/): exit=$rc, esperado 0: [$err]"
pass "$name"

# 4. mutate sin archivos JS/TS en el diff: 0 y mutated vacío sin instalar ni llamar a Stryker
name="mutate sin archivos JS/TS en el diff: 0 y mutated vacío sin instalar ni llamar a Stryker"
reset_fakes
setup_pr_worktree 4
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf '# Docs\n' > "$PR_CODE/README.md"
commit_pr_change "only docs"

for flag in "" "--yes"; do
  rm -f "$TMP/pm.calls"
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" mutate "$flag" --json
  else
    run_review "$PR_CODE" mutate --json
  fi
  [ "$rc" = 0 ] || fail "$name ($flag --json): exit=$rc, esperado 0: [$err]"
  [ -z "$err" ] || fail "$name ($flag --json): stderr no vacío: [$err]"
  printf '%s' "$out" | jq -e '
    .score == null
    and .killed == 0
    and .survived == 0
    and .no_coverage == 0
    and .timeout == 0
    and .timed_out == false
    and .mutated == []
    and .survivors == []
    and .no_coverage_mutants == []
    and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
  ' >/dev/null || fail "$name ($flag --json): JSON=[$out]"
  [ ! -e "$TMP/pm.calls" ] || fail "$name ($flag --json): llamó a pm"
done

run_review "$PR_CODE" mutate --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
[ -n "$err" ] || fail "$name (texto): stderr vacío"
[ ! -e "$TMP/pm.calls" ] || fail "$name (texto): llamó a pm"
pass "$name"

# 5. mutate excluye tests (.test., .spec., __tests__, __mocks__), .d.ts y rutas con caracteres no soportados (, : glob)
name="mutate excluye tests (.test., .spec., __tests__, __mocks__), .d.ts y rutas con , : o glob"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 5
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
mkdir -p "$PR_CODE/src/__tests__" "$PR_CODE/src/__mocks__" "$PR_CODE/test" "$PR_CODE/src/[id]" "$PR_CODE/src/(auth)"
printf 'test 1\n' > "$PR_CODE/src/a.test.ts"
printf 'spec 1\n' > "$PR_CODE/src/b.spec.js"
printf 'helper\n' > "$PR_CODE/src/__tests__/helper.ts"
printf 'mock\n' > "$PR_CODE/src/__mocks__/api.mjs"
printf 'declare const x: number;\n' > "$PR_CODE/src/types.d.ts"
printf 'export const ok = 1;\n' > "$PR_CODE/test/helper.js"
printf 'export const core = 2;\n' > "$PR_CODE/src/core.ts"
printf 'weird\n' > "$PR_CODE/src/a,b.ts"
printf 'weird2\n' > "$PR_CODE/src/a:b.ts"
printf 'export const dyn = 1;\n' > "$PR_CODE/src/[id]/x.js"
printf 'export const grp = 1;\n' > "$PR_CODE/src/(auth)/y.js"
commit_pr_change "tests, d.ts, test/, special paths and source"

touch "$TMP/pm.install.stryker"
printf '{"files":{}}\n' > "$TMP/pm.stryker.json"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '(.mutated | sort) == ["src/core.ts", "test/helper.js"]' >/dev/null || fail "$name: JSON=[$out]"
mutate_val5="$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv")"
[ "$mutate_val5" = "src/core.ts:1-1,test/helper.js:1-1" ] || fail "$name: --mutate=[$mutate_val5]"
for skipped in 'src/a,b.ts' 'src/a:b.ts' 'src/[id]/x.js' 'src/(auth)/y.js'; do
  case "$err" in
    *"skipping path"*"$skipped"*) ;;
    *) fail "$name: faltó aviso 'skipping path' para $skipped en stderr=[$err]" ;;
  esac
done
pass "$name"
fi

# 6. mutate pasa los rangos de líneas cambiadas en un solo --mutate
name="mutate pasa los rangos de líneas cambiadas en un solo --mutate"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 6
# Añadimos archivos base para dos hunks separados, borrado puro de línea y archivo borrado
{
  for i in $(seq 1 15); do printf 'export const l%d = %d;\n' "$i" "$i"; done
} > "$REPO_DIR/src/multi.ts"
printf 'export const gone = 1;\n' > "$REPO_DIR/src/deleted.ts"
git -C "$REPO_DIR" add src/multi.ts src/deleted.ts
git -C "$REPO_DIR" commit -q -m "add multi and deleted"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main

{
  printf 'export const l1 = 1;\n'
  printf 'export const l2 = 200;\n'
  printf 'export const l3 = 300;\n'
  printf 'export const l4 = 4;\n'
  printf 'export const l5 = 5;\n'
  # omitimos l6 (borrado puro de línea)
  for i in $(seq 7 9); do printf 'export const l%d = %d;\n' "$i" "$i"; done
  printf 'export const l10 = 1000;\n'
  for i in $(seq 11 15); do printf 'export const l%d = %d;\n' "$i" "$i"; done
} > "$PR_CODE/src/multi.ts"
rm -f "$PR_CODE/src/deleted.ts"
printf 'export const b = 1;\n' > "$PR_CODE/src/b.jsx"
printf 'export const c = 1;\n' > "$PR_CODE/src/c.tsx"
printf 'export const d = 1;\n' > "$PR_CODE/src/d.mjs"
printf 'export const e = 1;\n' > "$PR_CODE/src/e.cjs"
commit_pr_change "multi hunks, deletion and extensions"

printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.stryker"
printf '{"files":{}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --base main --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -f "$TMP/stryker.argv" ] || fail "$name: no se invocó stryker"
mutate_flags_count="$(grep -cx -- '--mutate' "$TMP/stryker.argv" || true)"
[ "$mutate_flags_count" = 1 ] || fail "$name: esperaba un solo --mutate, got=$mutate_flags_count"
mutate_val="$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv")"
expected_mutate="src/b.jsx:1-1,src/c.tsx:1-1,src/d.mjs:1-1,src/e.cjs:1-1,src/multi.ts:2-3,src/multi.ts:9-9"
[ "$mutate_val" = "$expected_mutate" ] || fail "$name: --mutate=[$mutate_val] esperado=[$expected_mutate]"
case "$mutate_val" in
  *deleted.ts*) fail "$name: incluyó archivo borrado en --mutate: [$mutate_val]" ;;
esac
[ "$(sed -n '2p' "$TMP/pm.pwds")" = "$PR_CODE" ] || fail "$name: cwd de stryker=[$(sed -n '2p' "$TMP/pm.pwds")]"
pass "$name"
fi

# 7. mutate dry-run en texto y --json sin instalar
name="mutate dry-run en texto y --json sin instalar"
reset_fakes
setup_pr_worktree 7
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
mkdir -p "$HOME/.config/th-worktools"
printf 'deps-prefix acme with-token\n' > "$HOME/.config/th-worktools/review.conf"

run_review "$PR_CODE" mutate
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
expected_dry7="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  install: with-token pnpm install --frozen-lockfile" \
  "  mutate:  pnpm exec stryker run $PR_DIR/stryker.config.mjs --reporters json --mutate src/a.ts:1-1 --fileLogLevel off --cleanTempDir always --allowEmpty" \
  "  log:     $PR_DIR/mutation.log")"
[ "$err" = "$expected_dry7" ] || fail "$name (texto): err=[$err] esperado=[$expected_dry7]"
[ ! -e "$PR_DIR/mutation.log" ] || fail "$name (texto): creó mutation.log"
[ ! -e "$PR_DIR/stryker.config.mjs" ] || fail "$name (texto): creó stryker.config.mjs"
[ ! -e "$TMP/pm.calls" ] || fail "$name (texto): llamó a pm"

run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (--json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/mutation.log" --arg wr "$PR_DIR/stryker.config.mjs" '
  .dry_run == true
  and .install == "with-token pnpm install --frozen-lockfile"
  and .mutate == [("pnpm exec stryker run " + $wr + " --reporters json --mutate src/a.ts:1-1 --fileLogLevel off --cleanTempDir always --allowEmpty")]
  and .log == $log
  and .mutated == ["src/a.ts"]
  and (keys | sort == ["dry_run","install","log","mutate","mutated"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
[ ! -e "$PR_DIR/mutation.log" ] || fail "$name (--json): creó mutation.log"
[ ! -e "$TMP/pm.calls" ] || fail "$name (--json): llamó a pm"
pass "$name"

# 8. mutate escribe el envoltorio que importa la config del repo y sobrescribe fileName, incremental, inPlace, thresholds.break y tempDirName
name="mutate escribe el envoltorio que importa la config del repo y sobrescribe fileName, incremental, inPlace, thresholds.break y tempDirName"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 8
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
printf '{"files":{}}\n' > "$TMP/pm.stryker.json"
# El mutation.json previo debe borrarse antes de install_deps (si install falla, no queda el viejo)
printf '{"stale":true}\n' > "$PR_DIR/mutation.json"
printf '1\n' > "$TMP/pm.install.rc"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name (borra antes de install): exit=$rc, esperado 1: [$err]"
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (borra antes de install): no borró mutation.json antes de fallo de install"
rm -f "$TMP/pm.install.rc"

# Y si Stryker no escribe mutation.json tampoco queda el viejo
printf '{"stale":true}\n' > "$PR_DIR/mutation.json"
touch "$TMP/pm.stryker.skip_json"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name (borra previo): exit=$rc, esperado 1: [$err]"
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (borra previo): no borró mutation.json anterior"

rm -f "$TMP/pm.stryker.skip_json"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (.mjs): exit=$rc, esperado 0: [$err]"
[ -f "$TMP/stryker.wrapper.mjs" ] || fail "$name (.mjs): no escribió stryker.config.mjs"
grep -q "file://$PR_CODE/stryker.config.mjs" "$TMP/stryker.wrapper.mjs" || fail "$name (.mjs): no importa config del repo: [$(cat "$TMP/stryker.wrapper.mjs")]"
for pat in 'fileName: "\.\./mutation\.json"' 'incremental: false' 'inPlace: false' 'break: null' 'tempDirName: "\.stryker-tmp"'; do
  grep -qE "$pat" "$TMP/stryker.wrapper.mjs" || fail "$name (.mjs): falta $pat en wrapper: [$(cat "$TMP/stryker.wrapper.mjs")]"
done

# Variante .json -> readFileSync + JSON.parse
rm -f "$PR_CODE/stryker.config.mjs" "$TMP/stryker.wrapper.mjs"
printf '{"testRunner":"vitest"}\n' > "$PR_CODE/stryker.conf.json"
commit_pr_change "use stryker.conf.json"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (.json): exit=$rc, esperado 0: [$err]"
grep -q 'readFileSync' "$TMP/stryker.wrapper.mjs" || fail "$name (.json): falta readFileSync: [$(cat "$TMP/stryker.wrapper.mjs")]"
grep -q 'JSON.parse' "$TMP/stryker.wrapper.mjs" || fail "$name (.json): falta JSON.parse: [$(cat "$TMP/stryker.wrapper.mjs")]"
grep -q "$PR_CODE/stryker.conf.json" "$TMP/stryker.wrapper.mjs" || fail "$name (.json): falta ruta del repo: [$(cat "$TMP/stryker.wrapper.mjs")]"
pass "$name"
fi

# 9. mutate resume mutation.json: score calculado, contadores y como mucho 30 supervivientes
name="mutate resume mutation.json: score calculado, contadores y como mucho 30 supervivientes"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 9
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
printf 'INST_OK\n' > "$TMP/pm.install.out"
printf 'STRYKER_OK\n' > "$TMP/pm.stryker.out"

# 1 Killed, 1 Timeout, 35 Survived (cap 30, el 1ro con saltos de línea), 1 NoCoverage, más CompileError/RuntimeError/Ignored (no cuentan)
jq -n --arg abs "$PR_CODE/src/a.ts" '
  {
    files: {
      ($abs): {
        mutants: (
          [
            {mutatorName: "ArithmeticOperator", replacement: "-", location: {start: {line: 10}}, status: "Killed"},
            {mutatorName: "BooleanLiteral", replacement: "true", location: {start: {line: 11}}, status: "Timeout"},
            {mutatorName: "BlockStatement", replacement: "{}", location: {start: {line: 12}}, status: "NoCoverage"},
            {mutatorName: "EqualityOperator", replacement: "!==", location: {start: {line: 13}}, status: "CompileError"},
            {mutatorName: "MethodExpression", replacement: "x", location: {start: {line: 14}}, status: "RuntimeError"},
            {mutatorName: "StringLiteral", replacement: "\"\"", location: {start: {line: 15}}, status: "Ignored"}
          ] + [range(1; 36) | {
            mutatorName: "ConditionalExpression",
            replacement: (if . == 1 then "rep_1\n  line2\tline3" else ("rep_" + tostring) end),
            location: {start: {line: (20 + .)}},
            status: "Survived"
          }]
        )
      },
      "src/b.js": {
        mutants: []
      }
    }
  }
' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
# (1 + 1) / (1 + 1 + 35 + 1) * 100 = 200 / 38 = 5.26315... -> 5.26
printf '%s' "$out" | jq -e '
  .score == 5.26
  and .killed == 1
  and .survived == 35
  and .no_coverage == 1
  and .timeout == 1
  and .timed_out == false
  and .mutated == ["src/a.ts"]
  and (.survivors | length == 30)
  and .survivors[0] == {file: "src/a.ts", line: 21, mutator: "ConditionalExpression", replacement: "rep_1\n  line2\tline3"}
  and .survivors[29] == {file: "src/a.ts", line: 50, mutator: "ConditionalExpression", replacement: "rep_30"}
  and .no_coverage_mutants == [{file: "src/a.ts", line: 12, mutator: "BlockStatement", replacement: "{}"}]
  and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
case "$err" in *INST_OK*|*STRYKER_OK*) fail "$name (--json): filtró salida de log a stderr: [$err]" ;; esac

# Sin --json muestra score, contadores, log y supervivientes sangrados en stderr (una línea por superviviente)
rm -rf "$PR_CODE/node_modules"
run_review "$PR_CODE" mutate --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
case "$err" in
  *"th-review: mutation score 5.26% (killed 1, survived 35, no coverage 1, timeout 1); log: $PR_DIR/mutation.log"*) ;;
  *) fail "$name (texto): falta línea de resumen en stderr=[$err]" ;;
esac
grep -qxF '  src/a.ts:21 ConditionalExpression -> rep_1 line2 line3' <<<"$err" || fail "$name (texto): no colapsó espacios del superviviente en una línea: stderr=[$err]"
grep -qxF 'INST_OK' "$PR_DIR/mutation.log" || fail "$name: mutation.log sin salida de install"
grep -qxF 'STRYKER_OK' "$PR_DIR/mutation.log" || fail "$name: mutation.log sin salida de stryker"

# Superviviente sin replacement (o null) en modo texto sale 0 e imprime el superviviente
cat > "$TMP/pm.stryker.json" <<'JSON'
{
  "files": {
    "src/a.ts": {
      "mutants": [
        {"mutatorName": "BlockStatement", "location": {"start": {"line": 7}}, "status": "Survived"}
      ]
    }
  }
}
JSON
run_review "$PR_CODE" mutate --yes
[ "$rc" = 0 ] || fail "$name (sin replacement): exit=$rc, esperado 0: [$err]"
grep -qxF '  src/a.ts:7 BlockStatement -> ' <<<"$err" || fail "$name (sin replacement): stderr=[$err]"
pass "$name"
fi

# 10. mutate sin mutantes válidos: score null
name="mutate sin mutantes válidos: score null"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 10
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
cat > "$TMP/pm.stryker.json" <<'JSON'
{
  "files": {
    "src/a.ts": {
      "mutants": [
        {"mutatorName": "StringLiteral", "replacement": "\"\"", "location": {"start": {"line": 1}}, "status": "Ignored"},
        {"mutatorName": "BlockStatement", "replacement": "{}", "location": {"start": {"line": 1}}, "status": "CompileError"}
      ]
    }
  }
}
JSON

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .score == null
  and .killed == 0
  and .survived == 0
  and .no_coverage == 0
  and .timeout == 0
  and .timed_out == false
  and .mutated == ["src/a.ts"]
  and .survivors == []
  and .no_coverage_mutants == []
  and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
' >/dev/null || fail "$name (--json): JSON=[$out]"

run_review "$PR_CODE" mutate --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: mutation score n/a (killed 0, survived 0, no coverage 0, timeout 0); log: $PR_DIR/mutation.log"*) ;;
  *) fail "$name (texto): stderr=[$err]" ;;
esac
pass "$name"
fi

# 11. mutate borra .stryker-tmp, también tras SIGTERM
name="mutate borra .stryker-tmp, también tras SIGTERM"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 11
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
touch "$TMP/pm.stryker.make_tmp"
printf '{"files":{"src/a.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ ! -e "$PR_CODE/.stryker-tmp" ] || fail "$name: dejó .stryker-tmp"
[ -z "$(git -C "$PR_CODE" status --porcelain)" ] || fail "$name: dejó cambios en code/: [$(git -C "$PR_CODE" status --porcelain)]"

# También tras SIGTERM a mitad de Stryker
printf '1\n' > "$TMP/pm.stryker.sleep"
(cd "$PR_CODE" && exec "$REVIEW" mutate --yes --json >/dev/null 2>"$TMP/sigterm.err") &
pid=$!
sent_term=0
for _ in $(seq 1 30); do
  if [ -d "$PR_CODE/.stryker-tmp" ]; then
    kill -TERM "$pid" 2>/dev/null || true
    sent_term=1
    break
  fi
  sleep 0.1
done
wrc=0
wait "$pid" || wrc=$?
[ "$sent_term" = 1 ] || fail "$name (SIGTERM): no llegó a crearse .stryker-tmp"
[ "$wrc" = 143 ] || fail "$name (SIGTERM): exit=$wrc, esperado 143"
[ ! -e "$PR_CODE/.stryker-tmp" ] || fail "$name (SIGTERM): dejó .stryker-tmp tras SIGTERM"
[ -z "$(git -C "$PR_CODE" status --porcelain)" ] || fail "$name (SIGTERM): dejó cambios en code/"
pass "$name"
fi

# 12. mutate avisa si code/ queda con archivos nuevos
name="mutate avisa si code/ queda con archivos nuevos"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 12
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
printf 'reports/extra.txt\n' > "$TMP/pm.stryker.leave_file"
printf '{"files":{"src/a.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.score == null' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *"th-review: warning: install or stryker left new files in code/: reports/"*) ;;
  *) fail "$name: faltó aviso de archivos nuevos en stderr=[$err]" ;;
esac
pass "$name"
fi

# 13. mutate con Stryker fallido sale con 1 y el final de mutation.log
name="mutate con Stryker fallido sale con 1 y el final de mutation.log"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 13
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
printf '2\n' > "$TMP/pm.stryker.rc"
for i in $(seq 1 25); do printf 'stryker line %d\n' "$i"; done > "$TMP/pm.stryker.out"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
case "$err" in
  *"stryker line 6"*"stryker line 25"*"th-review: stryker failed (exit 2); see $PR_DIR/mutation.log"*) ;;
  *) fail "$name: stderr inesperado=[$err]" ;;
esac
case "$err" in
  *"stryker line 5"*) fail "$name: incluyó líneas anteriores al tail -n 20: [$err]" ;;
esac
pass "$name"
fi

# 14. mutate sin node_modules/.bin/stryker tras instalar sale con 4
name="mutate sin node_modules/.bin/stryker tras instalar sale con 4"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 14
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
printf 'install ok\n' > "$TMP/pm.install.out"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in
  *"th-review: stryker is not installed in this repo (node_modules/.bin/stryker)"*) ;;
  *) fail "$name: msg=[$err]" ;;
esac
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
[ "$(cat "$TMP/pm.calls")" = "pnpm install --frozen-lockfile" ] || fail "$name: pm.calls=[$(cat "$TMP/pm.calls")]"
pass "$name"
fi

# 15. mutate con nx.json pasa NX_NO_CLOUD y NX_DAEMON solo a Stryker
name="mutate con nx.json pasa NX_NO_CLOUD y NX_DAEMON solo a Stryker"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 15
printf '{}\n' > "$PR_CODE/nx.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "nx repo change"
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.stryker"
printf '{"files":{"src/a.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

# (a) pnpm con nx.json
run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (pnpm dry-run): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .dry_run == true
  and .install == "pnpm install --frozen-lockfile"
  and (.mutate | length == 1)
  and (.mutate[0] | startswith("NX_NO_CLOUD=true NX_DAEMON=false pnpm exec stryker run "))
' >/dev/null || fail "$name (pnpm dry-run): JSON=[$out]"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (pnpm --yes): exit=$rc, esperado 0: [$err]"
expected_envs15="$(printf '%s\n' "NX_NO_CLOUD= NX_DAEMON=" "NX_NO_CLOUD=true NX_DAEMON=false")"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs15" ] || fail "$name (pnpm envs): [$(cat "$TMP/pm.envs")]"

# (b) npm con nx.json
reset_fakes
rm -f "$PR_CODE/pnpm-lock.yaml"
rm -rf "$PR_CODE/node_modules"
printf '{}\n' > "$PR_CODE/package-lock.json"
commit_pr_change "switch to npm"
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.stryker"
printf '{"files":{"src/a.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (npm dry-run): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .dry_run == true
  and .install == "npm ci"
  and (.mutate | length == 1)
  and (.mutate[0] | startswith("NX_NO_CLOUD=true NX_DAEMON=false npm exec --no -- stryker run "))
' >/dev/null || fail "$name (npm dry-run): JSON=[$out]"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (npm --yes): exit=$rc, esperado 0: [$err]"
[ "$(cat "$TMP/pm.envs")" = "$expected_envs15" ] || fail "$name (npm envs): [$(cat "$TMP/pm.envs")]"
pass "$name"
fi

# Helper para crear un repo monorepo sin config en la raíz.
setup_mono_worktree() {
  local n="$1"
  local repo_dir="$TMP/repo-$n" wt_code wt_root
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "git@github.com:acme/demo.git"
  printf 'node_modules/\n' > "$repo_dir/.gitignore"
  printf 'lockfileVersion: 9.0\n' > "$repo_dir/pnpm-lock.yaml"
  printf '{"name":"mono","devDependencies":{"@stryker-mutator/core":"^10.0.0"}}\n' > "$repo_dir/package.json"
  mkdir -p "$repo_dir/packages/a/src/domain" "$repo_dir/packages/a/src/infrastructure"
  mkdir -p "$repo_dir/packages/b/src/application"
  mkdir -p "$repo_dir/tools"
  printf 'export default { testRunner: "vitest" };\n' > "$repo_dir/packages/a/stryker.config.mjs"
  printf 'export default { testRunner: "vitest" };\n' > "$repo_dir/packages/b/stryker.config.mjs"
  printf 'export const a = 1;\n' > "$repo_dir/packages/a/src/domain/calc.ts"
  printf 'export const r = 1;\n' > "$repo_dir/packages/a/src/infrastructure/repo.ts"
  printf 'export const b = 1;\n' > "$repo_dir/packages/b/src/application/use.ts"
  printf 'export const t = 1;\n' > "$repo_dir/tools/cli.ts"
  git -C "$repo_dir" add .
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  wt_root="$HOME/.worktrees/acme/demo/pr-reviews/pr-$n"
  wt_code="$wt_root/code"
  mkdir -p "$wt_root"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$wt_code" main
  PR_DIR="$wt_root"
  PR_CODE="$wt_code"
  REPO_DIR="$repo_dir"
}

# 16. mutate con config por proyecto: corre desde la raíz con la config del proyecto y solo sus rangos
name="mutate con config por proyecto: corre desde la raíz con la config del proyecto y solo sus rangos"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 16
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
commit_pr_change "change context a"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/domain/calc.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ "$(cat "$TMP/stryker.count")" = 1 ] || fail "$name: esperaba 1 ejecución, got=[$(cat "$TMP/stryker.count" 2>/dev/null || true)]"
[ "$(sed -n '2p' "$TMP/pm.pwds")" = "$PR_CODE" ] || fail "$name: cwd=[$(sed -n '2p' "$TMP/pm.pwds")]"
grep -q "file://$PR_CODE/packages/a/stryker.config.mjs" "$TMP/stryker.wrapper.1.mjs" || fail "$name: wrapper=[$(cat "$TMP/stryker.wrapper.1.mjs")]"
mutate_val16="$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv.1")"
[ "$mutate_val16" = "packages/a/src/domain/calc.ts:1-1" ] || fail "$name: --mutate=[$mutate_val16]"
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/domain/calc.ts"]' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"
fi

# 17. mutate con dos proyectos: una ejecución por config y resumen sumado
name="mutate con dos proyectos: una ejecución por config y resumen sumado"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 17
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
commit_pr_change "change b and a"
touch "$TMP/pm.install.stryker"
printf 'INST_LINE\n' > "$TMP/pm.install.out"
printf 'STRYKER_LINE\n' > "$TMP/pm.stryker.out"

# Run 1 (config a): 1 Killed, 1 Timeout, 20 Survived
jq -n '
  {
    files: {
      "packages/a/src/domain/calc.ts": {
        mutants: (
          [
            {mutatorName: "ArithmeticOperator", replacement: "-", location: {start: {line: 1}}, status: "Killed"},
            {mutatorName: "BooleanLiteral", replacement: "false", location: {start: {line: 2}}, status: "Timeout"}
          ] + [range(1; 21) | {
            mutatorName: "BlockStatement",
            replacement: ("a_" + tostring),
            location: {start: {line: (10 + .)}},
            status: "Survived"
          }]
        )
      }
    }
  }
' > "$TMP/pm.stryker.json.1"

# Run 2 (config b): 1 NoCoverage, 15 Survived (total 35 -> cap 30)
jq -n '
  {
    files: {
      "packages/b/src/application/use.ts": {
        mutants: (
          [
            {mutatorName: "StringLiteral", replacement: "\"\"", location: {start: {line: 3}}, status: "NoCoverage"}
          ] + [range(1; 16) | {
            mutatorName: "ConditionalExpression",
            replacement: ("b_" + tostring),
            location: {start: {line: (30 + .)}},
            status: "Survived"
          }]
        )
      }
    }
  }
' > "$TMP/pm.stryker.json.2"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ "$(cat "$TMP/stryker.count")" = 2 ] || fail "$name: esperaba 2 ejecuciones, got=[$(cat "$TMP/stryker.count" 2>/dev/null || true)]"
grep -q "file://$PR_CODE/packages/a/stryker.config.mjs" "$TMP/stryker.wrapper.1.mjs" || fail "$name: run 1 no usó config a"
grep -q "file://$PR_CODE/packages/b/stryker.config.mjs" "$TMP/stryker.wrapper.2.mjs" || fail "$name: run 2 no usó config b"
[ "$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv.1")" = "packages/a/src/domain/calc.ts:1-1" ] || fail "$name: argv1=[$(cat "$TMP/stryker.argv.1")]"
[ "$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv.2")" = "packages/b/src/application/use.ts:1-1" ] || fail "$name: argv2=[$(cat "$TMP/stryker.argv.2")]"

# (1+1) / (1+1+35+1) * 100 = 5.26
printf '%s' "$out" | jq -e '
  .score == 5.26
  and .killed == 1
  and .survived == 35
  and .no_coverage == 1
  and .timeout == 1
  and .mutated == ["packages/a/src/domain/calc.ts", "packages/b/src/application/use.ts"]
  and (.survivors | length == 30)
  and .survivors[0].file == "packages/a/src/domain/calc.ts"
  and .survivors[29].file == "packages/b/src/application/use.ts"
  and .survivors[29].replacement == "b_10"
' >/dev/null || fail "$name: JSON=[$out]"
grep -qxF 'INST_LINE' "$PR_DIR/mutation.log" || fail "$name: log sin install"
[ "$(grep -cxF 'STRYKER_LINE' "$PR_DIR/mutation.log")" = 2 ] || fail "$name: log sin ambas ejecuciones de stryker"

# Si la primera ejecución falla, sale con 1, no corre la segunda y no deja mutation.json
rm -f "$TMP/stryker.count"
printf '1\n' > "$TMP/pm.stryker.fail_on"
printf '3\n' > "$TMP/pm.stryker.fail_rc"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name (fallo en 1ra): exit=$rc, esperado 1: [$err]"
[ "$(cat "$TMP/stryker.count")" = 1 ] || fail "$name (fallo en 1ra): stryker.count=[$(cat "$TMP/stryker.count" 2>/dev/null || true)]"
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (fallo en 1ra): dejó mutation.json"
case "$err" in
  *"th-review: stryker failed (exit 3); see $PR_DIR/mutation.log"*) ;;
  *) fail "$name (fallo en 1ra): stderr=[$err]" ;;
esac
pass "$name"
fi

# 18. mutate salta con aviso un archivo sin config en ningún directorio superior
name="mutate salta con aviso un archivo sin config en ningún directorio superior"
reset_fakes
setup_mono_worktree 18
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const t = 2;\n' > "$PR_CODE/tools/cli.ts"
commit_pr_change "change context a and tools"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/domain/calc.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (dry-run): exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: warning: no stryker config for tools/cli.ts; skipped"*) ;;
  *) fail "$name (dry-run): faltó aviso en stderr=[$err]" ;;
esac
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/domain/calc.ts"] and (.mutate | length == 1)' >/dev/null || fail "$name (dry-run): JSON=[$out]"

if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (--yes): exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: warning: no stryker config for tools/cli.ts; skipped"*) ;;
  *) fail "$name (--yes): faltó aviso en stderr=[$err]" ;;
esac
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/domain/calc.ts"]' >/dev/null || fail "$name (--yes): JSON=[$out]"
pass "$name"
fi

# 19. mutate con rangos pero sin ninguna config sale con 4
name="mutate con rangos pero sin ninguna config sale con 4"
reset_fakes
setup_mono_worktree 19
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const t = 2;\n' > "$PR_CODE/tools/cli.ts"
commit_pr_change "change only tools"

run_review "$PR_CODE" mutate
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: stryker is not configured in this repo" ] || fail "$name: msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm"
pass "$name"

# 20. mutate con config en la raíz sigue funcionando
name="mutate con config en la raíz sigue funcionando"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 20
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
mkdir -p "$PR_CODE/packages/sub"
printf 'export const s = 2;\n' > "$PR_CODE/packages/sub/mod.ts"
commit_pr_change "change nested file under root config"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/sub/mod.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
grep -q "file://$PR_CODE/stryker.config.mjs" "$TMP/stryker.wrapper.1.mjs" || fail "$name: no usó config raíz"
printf '%s' "$out" | jq -e '.mutated == ["packages/sub/mod.ts"]' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"
fi

# 21. mutate --yes descarta con aviso los archivos fuera del mutate de la config
name="mutate --yes descarta con aviso los archivos fuera del mutate de la config"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 21
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
cat > "$PR_CODE/packages/a/stryker.config.mjs" <<'EOF'
export default {
  testRunner: "vitest",
  mutate: [
    "packages/a/src/{domain,application}/**/*.ts",
    "!packages/a/src/**/*.internal.ts",
  ],
};
EOF
cat > "$PR_CODE/packages/b/stryker.conf.json" <<'EOF'
{
  "testRunner": "vitest",
  "mutate": ["packages/b/src/application/**/*.ts"]
}
EOF
rm -f "$PR_CODE/packages/b/stryker.config.mjs"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const x = 1;\n' > "$PR_CODE/packages/a/src/domain/secret.internal.ts"
printf 'export const r = 2;\n' > "$PR_CODE/packages/a/src/infrastructure/repo.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "mutate filter test"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/domain/calc.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json.1"
printf '{"files":{"packages/b/src/application/use.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json.2"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: warning: outside the mutate patterns of packages/a/stryker.config.mjs: packages/a/src/domain/secret.internal.ts, packages/a/src/infrastructure/repo.ts"*) ;;
  *) fail "$name: faltó aviso outside the mutate patterns en stderr=[$err]" ;;
esac
mutate_val21_1="$(awk '/^--mutate$/{getline; print; exit}' "$TMP/stryker.argv.1")"
[ "$mutate_val21_1" = "packages/a/src/domain/calc.ts:1-1" ] || fail "$name: argv1=[$mutate_val21_1]"
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/domain/calc.ts", "packages/b/src/application/use.ts"]' >/dev/null || fail "$name: JSON=[$out]"

# Config sin array mutate (p. ej. string o ausente) no filtra
cat > "$PR_CODE/packages/a/stryker.config.mjs" <<'EOF'
export default { testRunner: "vitest", mutate: "not-an-array" };
EOF
commit_pr_change "non-array mutate"
reset_fakes
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
touch "$TMP/pm.install.stryker"
printf '{"files":{}}\n' > "$TMP/pm.stryker.json"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (no array): exit=$rc, esperado 0: [$err]"
case "$err" in
  *"outside the mutate patterns"*) fail "$name (no array): no debía avisar outside the mutate patterns: [$err]" ;;
esac
printf '%s' "$out" | jq -e '(.mutated | length) == 5' >/dev/null || fail "$name (no array): JSON=[$out]"
pass "$name"
fi

# 22. mutate --yes sin archivos dentro del mutate de la config: 0 sin llamar a Stryker
name="mutate --yes sin archivos dentro del mutate de la config: 0 sin llamar a Stryker"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 22
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
cat > "$PR_CODE/packages/a/stryker.config.mjs" <<'EOF'
export default {
  testRunner: "vitest",
  mutate: ["packages/a/src/{domain,application}/**/*.ts"],
};
EOF
printf 'export const r = 2;\n' > "$PR_CODE/packages/a/src/infrastructure/repo.ts"
commit_pr_change "only infrastructure changed"
touch "$TMP/pm.install.stryker"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: warning: outside the mutate patterns of packages/a/stryker.config.mjs: packages/a/src/infrastructure/repo.ts"*) ;;
  *) fail "$name (--json): faltó aviso en stderr=[$err]" ;;
esac
printf '%s' "$out" | jq -e '
  .score == null
  and .killed == 0
  and .survived == 0
  and .no_coverage == 0
  and .timeout == 0
  and .timed_out == false
  and .mutated == []
  and .survivors == []
  and .no_coverage_mutants == []
  and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
[ ! -e "$TMP/stryker.count" ] || fail "$name (--json): llamó a Stryker"
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (--json): dejó mutation.json"

run_review "$PR_CODE" mutate --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
[ ! -e "$TMP/stryker.count" ] || fail "$name (texto): llamó a Stryker"
pass "$name"
fi

# 23. mutate --yes sin node sale con 3
name="mutate --yes sin node sale con 3"
reset_fakes
setup_mono_worktree 23
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
commit_pr_change "change a"

mkdir -p "$TMP/nonode"
for tool in env bash git jq awk sed grep head tail tr cat rm mv mktemp sort wc printf dirname mkdir chmod sleep; do
  p="$(command -v "$tool" 2>/dev/null || true)"
  [ -n "$p" ] && ln -sf "$p" "$TMP/nonode/$tool"
done
ln -sf "$TMP/bin/gh" "$TMP/nonode/gh"
ln -sf "$TMP/bin/pnpm" "$TMP/nonode/pnpm"

rc=0
err="$(cd "$PR_CODE" && PATH="$TMP/nonode" "$REVIEW" mutate --yes 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name: exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: node" ] || fail "$name: msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm sin node"

# Dry-run sin node sigue funcionando
rc=0
err="$(cd "$PR_CODE" && PATH="$TMP/nonode" "$REVIEW" mutate 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name (dry-run sin node): exit=$rc, esperado 0: [$err]"
pass "$name"

# 23b. mutate --yes con node sin path.matchesGlob sale con 3 sin instalar
name="mutate --yes con node sin path.matchesGlob sale con 3"
mkdir -p "$TMP/oldnode"
for tool in env bash git jq awk sed grep head tail tr cat rm mv mktemp sort wc printf dirname mkdir chmod sleep; do
  p="$(command -v "$tool" 2>/dev/null || true)"
  [ -n "$p" ] && ln -sf "$p" "$TMP/oldnode/$tool"
done
ln -sf "$TMP/bin/gh" "$TMP/oldnode/gh"
ln -sf "$TMP/bin/pnpm" "$TMP/oldnode/pnpm"
cat > "$TMP/oldnode/node" <<'OLDNODE'
#!/usr/bin/env bash
exit 1
OLDNODE
chmod +x "$TMP/oldnode/node"

rm -f "$TMP/pm.calls"
rc=0
err="$(cd "$PR_CODE" && PATH="$TMP/oldnode" "$REVIEW" mutate --yes 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name: exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: node >= 22.5 is required (path.matchesGlob)" ] || fail "$name: msg=[$err]"
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm con node antiguo"
pass "$name"

# 24. mutate dry-run lista un comando por config sin importar la config
name="mutate dry-run lista un comando por config sin importar la config"
reset_fakes
setup_mono_worktree 24
printf 'throw new Error("must not import config during dry-run");\n' > "$REPO_DIR/packages/a/stryker.config.mjs"
git -C "$REPO_DIR" add packages/a/stryker.config.mjs
git -C "$REPO_DIR" commit -q -m "broken js config on base"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const r = 2;\n' > "$PR_CODE/packages/a/src/infrastructure/repo.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "two configs and broken js in dry-run"

run_review "$PR_CODE" mutate
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ "$(grep -c '^  mutate:  ' <<<"$err")" = 2 ] || fail "$name (texto): esperaba 2 líneas mutate:, stderr=[$err]"

run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e --arg wr "$PR_DIR/stryker.config.mjs" '
  .dry_run == true
  and (.mutate | length == 2)
  and (.mutate[0] | contains($wr) and contains("packages/a/src/domain/calc.ts:1-1,packages/a/src/infrastructure/repo.ts:1-1"))
  and (.mutate[1] | contains($wr) and contains("packages/b/src/application/use.ts:1-1"))
  and .mutated == ["packages/a/src/domain/calc.ts", "packages/a/src/infrastructure/repo.ts", "packages/b/src/application/use.ts"]
' >/dev/null || fail "$name (--json): JSON=[$out]"
pass "$name"

# 25. mutate: mutation.json final junta los .files y .testFiles de todas las ejecuciones
name="mutate: mutation.json final junta los .files y .testFiles de todas las ejecuciones"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 25
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "two configs for merged mutation.json"
touch "$TMP/pm.install.stryker"
printf '{"schemaVersion":"1","files":{"packages/a/src/domain/calc.ts":{"language":"ts","mutants":[]}},"testFiles":{"packages/a/src/domain/calc.spec.ts":{"tests":[]}}}\n' > "$TMP/pm.stryker.json.1"
printf '{"schemaVersion":"1","files":{"packages/b/src/application/use.ts":{"language":"ts","mutants":[]}},"testFiles":{"packages/b/src/application/use.spec.ts":{"tests":[]}}}\n' > "$TMP/pm.stryker.json.2"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -f "$PR_DIR/mutation.json" ] || fail "$name: falta $PR_DIR/mutation.json"
jq -e '
  (.files | keys | sort) == [
    "packages/a/src/domain/calc.ts",
    "packages/b/src/application/use.ts"
  ]
  and (.testFiles | keys | sort) == [
    "packages/a/src/domain/calc.spec.ts",
    "packages/b/src/application/use.spec.ts"
  ]
' "$PR_DIR/mutation.json" >/dev/null || fail "$name: mutation.json=[$(cat "$PR_DIR/mutation.json")]"
pass "$name"
fi

# 26. mutate --yes con config que imprime por stdout (console.log) sigue mutando bien
name="mutate --yes con config que imprime por stdout (console.log) sigue mutando bien"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 26
cat > "$REPO_DIR/packages/a/stryker.config.mjs" <<'EOF'
console.log("debug noise from stryker config");
export default {
  testRunner: "vitest",
  mutate: ["packages/a/src/domain/**/*.ts"],
};
EOF
git -C "$REPO_DIR" add packages/a/stryker.config.mjs
git -C "$REPO_DIR" commit -q -m "noisy stryker config"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
commit_pr_change "change calc under noisy config"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/domain/calc.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/domain/calc.ts"]' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"
fi

# 27. mutate --yes aplica patrones de mutate en orden (positivo posterior re-incluye)
name="mutate --yes aplica patrones de mutate en orden (positivo posterior re-incluye)"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 27
mkdir -p "$REPO_DIR/packages/a/src/legacy"
printf 'export const keep = 1;\n' > "$REPO_DIR/packages/a/src/legacy/keep.ts"
printf 'export const drop = 1;\n' > "$REPO_DIR/packages/a/src/legacy/drop.ts"
cat > "$REPO_DIR/packages/a/stryker.config.mjs" <<'EOF'
export default {
  testRunner: "vitest",
  mutate: [
    "packages/a/src/**/*.ts",
    "!packages/a/src/legacy/**",
    "packages/a/src/legacy/keep.ts",
  ],
};
EOF
git -C "$REPO_DIR" add packages/a
git -C "$REPO_DIR" commit -q -m "ordered mutate patterns"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const keep = 2;\n' > "$PR_CODE/packages/a/src/legacy/keep.ts"
printf 'export const drop = 2;\n' > "$PR_CODE/packages/a/src/legacy/drop.ts"
commit_pr_change "change legacy keep and drop"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/legacy/keep.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
case "$err" in
  *"th-review: warning: outside the mutate patterns of packages/a/stryker.config.mjs: packages/a/src/legacy/drop.ts"*) ;;
  *) fail "$name: faltó aviso para drop.ts en stderr=[$err]" ;;
esac
printf '%s' "$out" | jq -e '.mutated == ["packages/a/src/legacy/keep.ts"]' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"
fi

# 28. mutate --yes con dos configs donde la segunda está rota sale con 1 y sin mutation.json
name="mutate --yes con dos configs donde la segunda está rota sale con 1 y sin mutation.json"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 28
printf 'throw new Error("broken second config");\n' > "$REPO_DIR/packages/b/stryker.config.mjs"
git -C "$REPO_DIR" add packages/b/stryker.config.mjs
git -C "$REPO_DIR" commit -q -m "broken config b on base"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "change both projects"
touch "$TMP/pm.install.stryker"
printf '{"files":{"packages/a/src/domain/calc.ts":{"mutants":[]}}}\n' > "$TMP/pm.stryker.json.1"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name (.mjs rota): exit=$rc, esperado 1: [$err]"
case "$err" in
  *"broken second config"*"th-review: failed to read stryker config: packages/b/stryker.config.mjs; see $PR_DIR/mutation.log"*) ;;
  *) fail "$name (.mjs rota): stderr=[$err]" ;;
esac
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (.mjs rota): dejó mutation.json parcial"

# Variante JSON inválido en segunda config
rm -f "$TMP/stryker.count"
rm -f "$REPO_DIR/packages/b/stryker.config.mjs"
printf '{invalid json\n' > "$REPO_DIR/packages/b/stryker.conf.json"
git -C "$REPO_DIR" add -A
git -C "$REPO_DIR" commit -q -m "broken json config b"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "change both projects (json)"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 1 ] || fail "$name (.json inválido): exit=$rc, esperado 1: [$err]"
case "$err" in
  *"th-review: failed to read stryker config: packages/b/stryker.conf.json"*) ;;
  *) fail "$name (.json inválido): stderr=[$err]" ;;
esac
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (.json inválido): dejó mutation.json parcial"
pass "$name"
fi

# 29. mutate con --timeout inválido sale con 2
name="mutate con --timeout inválido sale con 2"
reset_fakes
setup_pr_worktree 29
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"

run_review "$PR_CODE" mutate --timeout
[ "$rc" = 2 ] || fail "$name (sin valor): exit=$rc, esperado 2: [$err]"
case "$err" in "th-review: --timeout requires a whole number of seconds (0 = no limit)"*) ;; *) fail "$name (sin valor): err=[$err]" ;; esac

for bad_t in abc -1 "" 1.5 9999999; do
  run_review "$PR_CODE" mutate --timeout "$bad_t"
  [ "$rc" = 2 ] || fail "$name ($bad_t): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: --timeout requires a whole number of seconds (0 = no limit)"*) ;; *) fail "$name ($bad_t): err=[$err]" ;; esac
done
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó a pm"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh"

run_review "$PR_CODE" mutate --timeout 08 --json
[ "$rc" = 0 ] || fail "$name (08): exit=$rc, esperado 0: [$err]"
run_review "$PR_CODE" mutate --timeout 999999 --json
[ "$rc" = 0 ] || fail "$name (999999): exit=$rc, esperado 0: [$err]"
pass "$name"

# 30. mutate con Stryker que se cuelga y --timeout 3 sale con 0, timed_out: true y sin hijos vivos
name="mutate con Stryker que se cuelga y --timeout 3 sale con 0, timed_out: true y sin hijos vivos"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 30
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"
touch "$TMP/pm.stryker.make_tmp"
printf '1\n' > "$TMP/pm.stryker.hang_on"
printf '{partial\n' > "$TMP/pm.stryker.partial_json"

run_review "$PR_CODE" mutate --yes --json --timeout 3
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .score == null
  and .killed == 0
  and .survived == 0
  and .no_coverage == 0
  and .timeout == 0
  and .timed_out == true
  and .mutated == []
  and .survivors == []
  and .no_coverage_mutants == []
  and (has("exit") | not)
  and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
' >/dev/null || fail "$name (--json): JSON=[$out]"
case "$err" in
  *"th-review: stryker timed out after 3s; log: $PR_DIR/mutation.log"*) ;;
  *) fail "$name (--json): faltó aviso de timeout en stderr=[$err]" ;;
esac
[ ! -e "$PR_DIR/mutation.json" ] || fail "$name (--json): dejó mutation.json parcial"
[ ! -e "$PR_CODE/.stryker-tmp" ] || fail "$name (--json): dejó .stryker-tmp"
[ -f "$TMP/stryker.child.pid" ] || fail "$name (--json): no lanzó hijo"
child_pid="$(cat "$TMP/stryker.child.pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name (--json): quedó proceso hijo vivo ($child_pid)"
fi
pass "$name"
fi

# 31. mutate con dos configs: primera termina y segunda se cuelga -> resumen parcial con timed_out: true
name="mutate con dos configs: primera termina y segunda se cuelga -> resumen parcial con timed_out: true"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_mono_worktree 31
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export const a = 2;\n' > "$PR_CODE/packages/a/src/domain/calc.ts"
printf 'export const b = 2;\n' > "$PR_CODE/packages/b/src/application/use.ts"
commit_pr_change "change both packages"
touch "$TMP/pm.install.stryker"
jq -n '{
  files: {
    "packages/a/src/domain/calc.ts": {
      mutants: [
        {mutatorName: "ArithmeticOperator", replacement: "-", location: {start: {line: 1}}, status: "Killed"},
        {mutatorName: "BlockStatement", replacement: "{}", location: {start: {line: 1}}, status: "Survived"}
      ]
    }
  }
}' > "$TMP/pm.stryker.json.1"
printf '2\n' > "$TMP/pm.stryker.hang_on"
printf '{partial\n' > "$TMP/pm.stryker.partial_json"

run_review "$PR_CODE" mutate --yes --json --timeout 3
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ "$(cat "$TMP/stryker.count")" = 2 ] || fail "$name: stryker.count=[$(cat "$TMP/stryker.count" 2>/dev/null || true)]"
printf '%s' "$out" | jq -e '
  .score == 50
  and .killed == 1
  and .survived == 1
  and .no_coverage == 0
  and .timeout == 0
  and .timed_out == true
  and .mutated == ["packages/a/src/domain/calc.ts"]
  and (.survivors | length == 1)
  and .survivors[0].file == "packages/a/src/domain/calc.ts"
  and .no_coverage_mutants == []
  and (has("exit") | not)
  and (keys_unsorted == ["score","killed","survived","no_coverage","timeout","timed_out","mutated","survivors","no_coverage_mutants"])
' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *"th-review: stryker timed out after 3s; log: $PR_DIR/mutation.log"*) ;;
  *) fail "$name: faltó aviso de timeout en stderr=[$err]" ;;
esac
[ -f "$PR_DIR/mutation.json" ] || fail "$name: falta mutation.json parcial"
jq -e '(.files | keys) == ["packages/a/src/domain/calc.ts"]' "$PR_DIR/mutation.json" >/dev/null || fail "$name: mutation.json=[$(cat "$PR_DIR/mutation.json")]"
[ -f "$TMP/stryker.child.pid" ] || fail "$name: no lanzó hijo en run 2"
child_pid="$(cat "$TMP/stryker.child.pid")"
if kill -0 "$child_pid" 2>/dev/null; then
  kill -KILL "$child_pid" 2>/dev/null || true
  fail "$name: quedó proceso hijo vivo ($child_pid)"
fi
pass "$name"
fi

# 32. mutate con una stryker.config.mjs que tarda en importarse respeta --timeout 3 sin llamar a Stryker
name="mutate con una stryker.config.mjs lenta respeta --timeout 3 sin llamar a Stryker"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
rm -f "$TMP/cfg.pid" "$TMP/cfg.env"
setup_pr_worktree 32
printf '{}\n' > "$REPO_DIR/nx.json"
cat > "$REPO_DIR/stryker.config.mjs" <<'CFG'
import { writeFileSync } from "node:fs";
writeFileSync(process.env.TMP + "/cfg.env", `${process.env.NX_NO_CLOUD} ${process.env.NX_DAEMON}\n`);
writeFileSync(process.env.TMP + "/cfg.pid", String(process.pid));
await new Promise((r) => setTimeout(r, 30000));
export default { testRunner: "vitest" };
CFG
git -C "$REPO_DIR" add stryker.config.mjs nx.json
git -C "$REPO_DIR" commit -q -m "slow stryker config"
git -C "$REPO_DIR" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"

t0="$SECONDS"
run_review "$PR_CODE" mutate --yes --json --timeout 3
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ $((SECONDS - t0)) -lt 15 ] || fail "$name: tardó $((SECONDS - t0))s"
printf '%s' "$out" | jq -e '.timed_out == true and .mutated == [] and (has("exit") | not)' >/dev/null || fail "$name: JSON=[$out]"
case "$err" in
  *"th-review: stryker timed out after 3s; log: $PR_DIR/mutation.log"*) ;;
  *) fail "$name: faltó aviso de timeout en stderr=[$err]" ;;
esac
! grep -q ' exec ' "$TMP/pm.calls" || fail "$name: llamó a Stryker: [$(cat "$TMP/pm.calls")]"
[ -f "$TMP/cfg.pid" ] || fail "$name: no lanzó node"
[ "$(cat "$TMP/cfg.env")" = "true false" ] || fail "$name: el filtro no recibió NX_NO_CLOUD/NX_DAEMON: [$(cat "$TMP/cfg.env")]"
if kill -0 "$(cat "$TMP/cfg.pid")" 2>/dev/null; then
  kill -KILL "$(cat "$TMP/cfg.pid")" 2>/dev/null || true
  fail "$name: quedó node vivo"
fi
pass "$name"
fi

# 33. mutate limita no_coverage_mutants a 30 entradas con la misma forma que survivors
name="mutate limita no_coverage_mutants a 30 entradas con la misma forma que survivors"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 33
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'export function f1() { return 2; }\n' > "$PR_CODE/src/a.ts"
commit_pr_change "change a.ts"
touch "$TMP/pm.install.stryker"

jq -n --arg abs "$PR_CODE/src/a.ts" '
  {
    files: {
      ($abs): {
        mutants: (
          [{mutatorName: "BooleanLiteral", replacement: "false", location: {start: {line: 1}}, status: "Killed"}]
          + [range(1; 36) | {
            mutatorName: "ArithmeticOperator",
            replacement: ("nc_" + tostring),
            location: {start: {line: (10 + .)}},
            status: "NoCoverage"
          }]
        )
      }
    }
  }
' > "$TMP/pm.stryker.json"

run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '
  .no_coverage == 35
  and (.no_coverage_mutants | length == 30)
  and .no_coverage_mutants[0] == {file: "src/a.ts", line: 11, mutator: "ArithmeticOperator", replacement: "nc_1"}
  and .no_coverage_mutants[29] == {file: "src/a.ts", line: 40, mutator: "ArithmeticOperator", replacement: "nc_30"}
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"
fi
