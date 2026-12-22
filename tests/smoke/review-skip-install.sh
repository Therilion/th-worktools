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
cat "$TMP/gh.pr_view.json"
GH
chmod +x "$TMP/bin/gh"

cat > "$TMP/bin/pnpm" <<'PM'
#!/usr/bin/env bash
set -euo pipefail
tool="${0##*/}"
printf '%s %s\n' "$tool" "$*" >> "$TMP/pm.calls"
case "${1:-}" in
  install|ci)
    phase=install
    if [ ! -f "$TMP/pm.install.no_nm" ]; then
      mkdir -p "$PWD/node_modules/.bin"
      if [ ! -f "$TMP/pm.install.no_nx" ]; then
        : > "$PWD/node_modules/.bin/nx"
        chmod +x "$PWD/node_modules/.bin/nx"
      fi
      if [ ! -f "$TMP/pm.install.no_stryker" ]; then
        : > "$PWD/node_modules/.bin/stryker"
        chmod +x "$PWD/node_modules/.bin/stryker"
      fi
    fi
    if [ -f "$TMP/pm.install.leave" ]; then
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        case "$f" in */*) mkdir -p "$PWD/${f%/*}" ;; esac
        : > "$PWD/$f"
      done < "$TMP/pm.install.leave"
    fi
    ;;
  exec)
    shift
    [ "${1:-}" = "--no" ] && shift
    [ "${1:-}" = "--" ] && shift
    case "${1:-}" in
      stryker)
        phase=stryker
        wrapper="${3:-}"
        report_rel=""
        if [ -n "$wrapper" ] && [ -f "$wrapper" ]; then
          report_rel="$(sed -n 's/.*fileName: "\([^"]*\)".*/\1/p' "$wrapper" | head -n 1)"
        fi
        if [ -f "$TMP/pm.stryker.json" ] && [ -n "$report_rel" ]; then
          case "$report_rel" in
            /*) out_json="$report_rel" ;;
            *) out_json="$PWD/$report_rel" ;;
          esac
          mkdir -p "$(dirname "$out_json")"
          cp "$TMP/pm.stryker.json" "$out_json"
        fi
        ;;
      nx)
        graph_out=""
        for arg in "$@"; do
          case "$arg" in --graph=*) graph_out="${arg#--graph=}" ;; esac
        done
        if [ -n "$graph_out" ]; then
          if [ -f "$TMP/pm.nx.graph.json" ]; then
            mkdir -p "$(dirname "$graph_out")"
            cp "$TMP/pm.nx.graph.json" "$graph_out"
          fi
          exit 0
        fi
        case " $* " in
          *" show projects "*)
            [ ! -f "$TMP/pm.nx.projects.out" ] || cat "$TMP/pm.nx.projects.out"
            exit 0
            ;;
        esac
        phase=test
        ;;
      *)
        echo "unexpected exec target: $*" >&2
        exit 99
        ;;
    esac
    ;;
  test|run)
    phase=test
    ;;
  *)
    echo "unexpected $tool args: $*" >&2
    exit 99
    ;;
esac
[ ! -f "$TMP/pm.$phase.out" ] || cat "$TMP/pm.$phase.out"
[ ! -f "$TMP/pm.$phase.err" ] || cat "$TMP/pm.$phase.err" >&2
if [ -f "$TMP/pm.$phase.sleep" ]; then
  sleep "$(cat "$TMP/pm.$phase.sleep")"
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

install_count() {
  if [ ! -f "$TMP/pm.calls" ]; then
    echo 0
    return 0
  fi
  grep -cE '^(pnpm|npm) (install|ci)( |$)' "$TMP/pm.calls" || true
}

reset_fakes() {
  rm -f "$TMP/gh.calls" "$TMP/pm.calls" "$TMP/prefix.calls" \
    "$TMP/pm.install.no_nm" "$TMP/pm.install.no_nx" "$TMP/pm.install.no_stryker" \
    "$TMP/pm.install.leave" "$TMP/pm.install.out" "$TMP/pm.install.err" \
    "$TMP/pm.install.rc" "$TMP/pm.install.sleep" \
    "$TMP/pm.test.out" "$TMP/pm.test.err" "$TMP/pm.test.rc" "$TMP/pm.test.sleep" \
    "$TMP/pm.stryker.json" "$TMP/pm.stryker.out" "$TMP/pm.stryker.err" "$TMP/pm.stryker.rc" \
    "$TMP/pm.nx.projects.out" "$TMP/pm.nx.graph.json" \
    "$HOME/.config/th-worktools/review.conf"
  printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
}

setup_pr_worktree() {
  local n="$1"
  local slug="${2:-acme/demo}"
  local repo_dir="$TMP/repo-$n" wt_root wt_code
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "git@github.com:${slug}.git"
  printf 'node_modules/\n' > "$repo_dir/.gitignore"
  printf 'lockfileVersion: 9.0\n' > "$repo_dir/pnpm-lock.yaml"
  printf 'registry=https://registry.npmjs.org/\n' > "$repo_dir/.npmrc"
  printf 'packages:\n  - "packages/*"\n' > "$repo_dir/pnpm-workspace.yaml"
  printf '{"name":"demo","scripts":{"test":"vitest"},"devDependencies":{"@stryker-mutator/core":"^9.0.0"}}\n' > "$repo_dir/package.json"
  mkdir -p "$repo_dir/packages/a" "$repo_dir/src"
  printf '{"name":"@demo/a"}\n' > "$repo_dir/packages/a/package.json"
  printf 'export default { testRunner: "vitest" };\n' > "$repo_dir/stryker.config.mjs"
  printf 'export function f() { return 1; }\n' > "$repo_dir/src/a.ts"
  git -C "$repo_dir" add .
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  git -C "$repo_dir" checkout -q -b "pr-$n-head" main
  printf 'export function f() { return 2; }\n' > "$repo_dir/src/a.ts"
  git -C "$repo_dir" add src/a.ts
  git -C "$repo_dir" commit -q -m "pr change"
  git -C "$repo_dir" checkout -q main

  wt_root="$HOME/.worktrees/$slug/pr-reviews/pr-$n"
  wt_code="$wt_root/code"
  mkdir -p "$wt_root"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$wt_code" "pr-$n-head"
  PR_DIR="$wt_root"
  PR_CODE="$wt_code"
}

# 1. la segunda corrida de test no instala: avisa por stderr, el log solo trae la salida de los tests y el JSON es equivalente al de la primera
name="la segunda corrida de test no instala: avisa por stderr, log sin install y JSON equivalente"
reset_fakes
setup_pr_worktree 1
printf 'INSTALL_OUTPUT_LINE\n' > "$TMP/pm.install.out"
printf 'FAIL src/a.test.ts\nTEST_OUTPUT_LINE\n' > "$TMP/pm.test.out"
printf '1\n' > "$TMP/pm.test.rc"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (1a): exit=$rc, esperado 0: [$err]"
json1="$out"
[ "$(install_count)" = 1 ] || fail "$name (1a): instalaciones=$(install_count), esperado 1"
grep -qxF 'INSTALL_OUTPUT_LINE' "$PR_DIR/tests.log" || fail "$name (1a): falta salida de install en log"

rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (2a): exit=$rc, esperado 0: [$err]"
json2="$out"
[ "$(install_count)" = 0 ] || fail "$name (2a): volvió a instalar; pm.calls=[$(cat "$TMP/pm.calls")]"
case "$err" in
  *"th-review: skipping install (dependencies unchanged)"*) ;;
  *) fail "$name (2a): falta aviso de salto en stderr=[$err]" ;;
esac
! grep -qxF 'INSTALL_OUTPUT_LINE' "$PR_DIR/tests.log" || fail "$name (2a): log conservó salida de install"
grep -qxF 'TEST_OUTPUT_LINE' "$PR_DIR/tests.log" || fail "$name (2a): falta salida de tests en log"
eq1="$(printf '%s' "$json1" | jq -c 'del(.seconds)')"
eq2="$(printf '%s' "$json2" | jq -c 'del(.seconds)')"
[ "$eq1" = "$eq2" ] || fail "$name (2a): JSON distinto: [$eq1] vs [$eq2]"
pass "$name"

# 2. una instalación de test vale para mutate y al revés
name="una instalación de test vale para mutate y al revés"
if [ "$HAS_NODE_GLOB" = 0 ]; then
  pass "$name (saltado: node sin path.matchesGlob)"
else
reset_fakes
setup_pr_worktree 2
printf '{"files":{}}\n' > "$TMP/pm.stryker.json"
# test -> mutate
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (test->mutate, test): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (test->mutate, test): instalaciones=$(install_count)"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (test->mutate, mutate): exit=$rc: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (test->mutate, mutate): volvió a instalar; pm.calls=[$(cat "$TMP/pm.calls")]"
case "$err" in
  *"th-review: skipping install (dependencies unchanged)"*) ;;
  *) fail "$name (test->mutate, mutate): falta aviso en stderr=[$err]" ;;
esac
# mutate -> test
rm -rf "$PR_CODE/node_modules" "$TMP/pm.calls"
run_review "$PR_CODE" mutate --yes --json
[ "$rc" = 0 ] || fail "$name (mutate->test, mutate): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (mutate->test, mutate): instalaciones=$(install_count)"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (mutate->test, test): exit=$rc: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (mutate->test, test): volvió a instalar; pm.calls=[$(cat "$TMP/pm.calls")]"
pass "$name"
fi

# 3. mutar, probar, restore y probar hace una sola instalación; si la primera corrida ya tenía la mutación, la siguiente reinstala
name="mutar, probar, restore y probar hace una sola instalación; si se instaló con la mutación, tras restore reinstala"
reset_fakes
setup_pr_worktree 3
# (a) primera corrida limpia -> mutar -> probar -> restore -> probar
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a, inicial): exit=$rc: [$err]"
printf 'export function f() { return 99; }\n' > "$PR_CODE/src/a.ts"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a, mutado): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.mutated == true' >/dev/null || fail "$name (a, mutado): esperaba mutated=true: [$out]"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (a, restore): exit=$rc: [$err]"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a, tras restore): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (a): instalaciones=$(install_count), esperado 1"

# (b) primera corrida ya con la mutación -> restore -> probar: la instalación pudo generar código ignorado desde la mutación
rm -rf "$PR_CODE/node_modules" "$TMP/pm.calls"
printf 'export function f() { return 42; }\n' > "$PR_CODE/src/a.ts"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (b, mutado 1a): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.mutated == true' >/dev/null || fail "$name (b, mutado 1a): esperaba mutated=true: [$out]"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (b, restore): exit=$rc: [$err]"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (b, tras restore): exit=$rc: [$err]"
[ "$(install_count)" = 2 ] || fail "$name (b): instalaciones=$(install_count), esperado 2"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (b, limpio): exit=$rc: [$err]"
[ "$(install_count)" = 2 ] || fail "$name (b, limpio): no saltó tras instalar limpio"
pass "$name"

# 4. reinstala si el PR cambió de commit
name="reinstala si el PR cambió de commit"
reset_fakes
setup_pr_worktree 4
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (1a): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (1a): instalaciones=$(install_count)"

printf '// new commit\n' >> "$PR_CODE/src/a.ts"
git -C "$PR_CODE" add src/a.ts
git -C "$PR_CODE" commit -q -m "pr update"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (2a): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (2a): no reinstaló tras cambiar de commit"
# y la siguiente en el nuevo commit vuelve a saltar
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (3a): exit=$rc: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (3a): no saltó en el nuevo commit"
pass "$name"

# 5. reinstala con un cambio local en el lockfile (pnpm o npm), en el package.json de la raíz o de un paquete, en .npmrc o en pnpm-workspace.yaml, con un package.json nuevo y con uno borrado sin stage; y tras deshacer ese cambio con restore, vuelve a instalar una vez y luego salta
name="reinstala con cambios locales en archivos de dependencias y tras restore instala una vez y luego salta"
reset_fakes
setup_pr_worktree 5
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (inicial): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (inicial): instalaciones=$(install_count)"

for case_name in lockfile npm_lock pkg_root pkg_sub npmrc workspace pkg_new pkg_del; do
  case "$case_name" in
    lockfile) printf 'lockfileVersion: 9.1\n' > "$PR_CODE/pnpm-lock.yaml" ;;
    npm_lock) printf '{"lockfileVersion":3}\n' > "$PR_CODE/package-lock.json" ;;
    pkg_root) printf '\n' >> "$PR_CODE/package.json" ;;
    pkg_sub) printf '{"name":"@demo/a","version":"1.0.0"}\n' > "$PR_CODE/packages/a/package.json" ;;
    npmrc) printf 'registry=https://example.invalid/\n' > "$PR_CODE/.npmrc" ;;
    workspace) printf 'packages:\n  - "apps/*"\n' > "$PR_CODE/pnpm-workspace.yaml" ;;
    pkg_new) mkdir -p "$PR_CODE/packages/b"; printf '{"name":"@demo/b"}\n' > "$PR_CODE/packages/b/package.json" ;;
    pkg_del) rm -f "$PR_CODE/packages/a/package.json" ;;
  esac
  rm -f "$TMP/pm.calls"
  run_review "$PR_CODE" test --yes --json
  [ "$rc" = 0 ] || fail "$name ($case_name, sucio): exit=$rc: [$err]"
  [ "$(install_count)" = 1 ] || fail "$name ($case_name, sucio): no reinstaló"

  run_review "$PR_CODE" restore --yes --json
  [ "$rc" = 0 ] || fail "$name ($case_name, restore): exit=$rc: [$err]"

  rm -f "$TMP/pm.calls"
  run_review "$PR_CODE" test --yes --json
  [ "$rc" = 0 ] || fail "$name ($case_name, tras restore 1): exit=$rc: [$err]"
  [ "$(install_count)" = 1 ] || fail "$name ($case_name, tras restore 1): no volvió a instalar una vez"

  rm -f "$TMP/pm.calls"
  run_review "$PR_CODE" test --yes --json
  [ "$rc" = 0 ] || fail "$name ($case_name, tras restore 2): exit=$rc: [$err]"
  [ "$(install_count)" = 0 ] || fail "$name ($case_name, tras restore 2): no saltó tras instalar limpio"
done
pass "$name"

# 6. reinstala sin node_modules, y un gestor que no crea node_modules instala siempre sin error ni crear la carpeta
name="reinstala sin node_modules y un gestor que no crea node_modules instala siempre sin crearla"
reset_fakes
setup_pr_worktree 6
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (1a): exit=$rc: [$err]"
rm -rf "$PR_CODE/node_modules" "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (sin node_modules): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (sin node_modules): no reinstaló"

rm -rf "$PR_CODE/node_modules" "$TMP/pm.calls"
touch "$TMP/pm.install.no_nm"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (gestor sin nm 1): exit=$rc: [$err]"
[ ! -e "$PR_CODE/node_modules" ] || fail "$name (gestor sin nm 1): creó node_modules"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (gestor sin nm 2): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (gestor sin nm 2): no volvió a instalar"
[ ! -e "$PR_CODE/node_modules" ] || fail "$name (gestor sin nm 2): creó node_modules"
pass "$name"

# 7. reinstala tras una instalación fallida y tras una cortada por --timeout, ambas con una marca previa válida
name="reinstala tras una instalación fallida y tras una cortada por --timeout con marca previa válida"
reset_fakes
setup_pr_worktree 7
# (a) instalación fallida con marca previa válida
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a, inicial): exit=$rc: [$err]"
printf 'registry=https://example.invalid/\n' > "$PR_CODE/.npmrc"
printf '1\n' > "$TMP/pm.install.rc"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 1 ] || fail "$name (a, fallida): exit=$rc, esperado 1: [$err]"
rm -f "$TMP/pm.install.rc" "$TMP/pm.calls"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (a, restore): exit=$rc: [$err]"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (a, tras fallo): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (a, tras fallo): no reinstaló tras borrar la marca previa"

# (b) instalación cortada por --timeout con marca previa válida
printf 'registry=https://example.invalid/\n' > "$PR_CODE/.npmrc"
printf '5\n' > "$TMP/pm.install.sleep"
run_review "$PR_CODE" test --yes --timeout 1 --json
[ "$rc" = 1 ] || fail "$name (b, timeout): exit=$rc, esperado 1: [$err]"
case "$err" in
  *"timed out after 1s"*) ;;
  *) fail "$name (b, timeout): falta aviso de timeout en stderr=[$err]" ;;
esac
rm -f "$TMP/pm.install.sleep" "$TMP/pm.calls"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (b, restore): exit=$rc: [$err]"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (b, tras timeout): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (b, tras timeout): no reinstaló tras timeout"
pass "$name"

# 8. reinstala si la instalación dejó en code/ un archivo que git no ignora, también tras restore
name="reinstala si la instalación dejó en code/ un archivo que git no ignora, también tras restore"
reset_fakes
setup_pr_worktree 8
printf 'generated.txt\n' > "$TMP/pm.install.leave"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (1a): exit=$rc: [$err]"
[ -f "$PR_CODE/generated.txt" ] || fail "$name (1a): no creó generated.txt"

rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (2a, antes de restore): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (2a, antes de restore): no reinstaló"

rm -f "$TMP/pm.install.leave"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (restore): exit=$rc: [$err]"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (3a, tras restore): exit=$rc: [$err]"
[ "$(install_count)" = 1 ] || fail "$name (3a, tras restore): no reinstaló tras restore"

# y si dejó .codegraph/, sí escribe la marca y la siguiente salta
rm -rf "$PR_CODE/node_modules" "$TMP/pm.calls"
printf '.codegraph/index.db\n' > "$TMP/pm.install.leave"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (.codegraph 1a): exit=$rc: [$err]"
rm -f "$TMP/pm.install.leave" "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (.codegraph 2a): exit=$rc: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (.codegraph 2a): reinstaló por .codegraph/"
pass "$name"

# 9. el dry-run de test y de mutate dice que se salta la instalación (texto y JSON con install null), y no crea ni cambia archivos
name="el dry-run de test y de mutate dice que se salta la instalación y no crea ni cambia archivos"
reset_fakes
setup_pr_worktree 9
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (inicial): exit=$rc: [$err]"
rm -f "$PR_DIR/tests.log" "$PR_DIR/mutation.log" "$PR_DIR/stryker.config.mjs" "$TMP/pm.calls"
before_snap="$(find "$PR_DIR" -maxdepth 4 | LC_ALL=C sort)"

run_review "$PR_CODE" test
[ "$rc" = 0 ] || fail "$name (test texto): exit=$rc: [$err]"
expected_t9="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  install: skipped (dependencies unchanged)" \
  "  test:    pnpm test" \
  "  log:     $PR_DIR/tests.log")"
[ "$err" = "$expected_t9" ] || fail "$name (test texto): err=[$err] esperado=[$expected_t9]"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (test json): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and .install == null and .test == "pnpm test" and (keys | sort == ["dry_run","install","log","mutated","test"])' >/dev/null || fail "$name (test json): JSON=[$out]"

run_review "$PR_CODE" mutate
[ "$rc" = 0 ] || fail "$name (mutate texto): exit=$rc: [$err]"
expected_m9="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  install: skipped (dependencies unchanged)" \
  "  mutate:  pnpm exec stryker run $PR_DIR/stryker.config.mjs --reporters json --mutate src/a.ts:1-1 --fileLogLevel off --cleanTempDir always --allowEmpty" \
  "  log:     $PR_DIR/mutation.log")"
[ "$err" = "$expected_m9" ] || fail "$name (mutate texto): err=[$err] esperado=[$expected_m9]"

run_review "$PR_CODE" mutate --json
[ "$rc" = 0 ] || fail "$name (mutate json): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and .install == null and (keys | sort == ["dry_run","install","log","mutate","mutated"])' >/dev/null || fail "$name (mutate json): JSON=[$out]"

after_snap="$(find "$PR_DIR" -maxdepth 4 | LC_ALL=C sort)"
[ "$before_snap" = "$after_snap" ] || fail "$name: dry-run creó o cambió archivos"
[ ! -e "$TMP/pm.calls" ] || fail "$name: dry-run llamó a pm"
pass "$name"

# 10. al saltar no se exige el deps-prefix, pero sí el gestor (código 3)
name="al saltar no se exige el deps-prefix, pero sí el gestor (código 3)"
reset_fakes
setup_pr_worktree 10
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (inicial): exit=$rc: [$err]"

mkdir -p "$HOME/.config/th-worktools"
printf 'deps-prefix acme missing-prefix\n' > "$HOME/.config/th-worktools/review.conf"

rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (test sin prefix): exit=$rc, esperado 0: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (test sin prefix): reinstaló"

if [ "$HAS_NODE_GLOB" = 1 ]; then
  printf '{"files":{}}\n' > "$TMP/pm.stryker.json"
  rm -f "$TMP/pm.calls"
  run_review "$PR_CODE" mutate --yes --json
  [ "$rc" = 0 ] || fail "$name (mutate sin prefix): exit=$rc, esperado 0: [$err]"
  [ "$(install_count)" = 0 ] || fail "$name (mutate sin prefix): reinstaló"
fi

# Sin pnpm en PATH (usando un dir con gh, git, jq y demás herramientas del sistema)
no_pm_bin="$TMP/no-pm-bin"
mkdir -p "$no_pm_bin"
ln -sf "$TMP/bin/gh" "$no_pm_bin/gh"
for tool in git jq node bash env cat tr wc sed awk head tail mktemp rm mv cp mkdir chmod printf; do
  tpath="$(command -v "$tool" 2>/dev/null || true)"
  [ -z "$tpath" ] || ln -sf "$tpath" "$no_pm_bin/$tool"
done
rc=0
out="$(cd "$PR_CODE" && env PATH="$no_pm_bin" "$REVIEW" test --yes --json 2>"$TMP/review.err")" || rc=$?
err="$(cat "$TMP/review.err")"
[ "$rc" = 3 ] || fail "$name (test sin gestor): exit=$rc, esperado 3: [$err]"
rc=0
out="$(cd "$PR_CODE" && env PATH="$no_pm_bin" "$REVIEW" mutate --yes --json 2>"$TMP/review.err")" || rc=$?
err="$(cat "$TMP/review.err")"
[ "$rc" = 3 ] || fail "$name (mutate sin gestor): exit=$rc, esperado 3: [$err]"
pass "$name"

# 11. al saltar, test en Nx (affected y --projects) funciona igual y sigue saliendo con 4 si falta node_modules/.bin/nx; mutate sigue saliendo con 4 si falta node_modules/.bin/stryker
name="al saltar, Nx (affected y --projects) funciona igual y faltantes de nx/stryker salen con 4"
reset_fakes
setup_pr_worktree 11
printf '{}\n' > "$PR_CODE/nx.json"
git -C "$PR_CODE" add nx.json
git -C "$PR_CODE" commit -q -m "add nx.json"
printf '["app"]\n' > "$TMP/pm.nx.projects.out"
cat > "$TMP/pm.nx.graph.json" <<'JSON'
{
  "graph": { "nodes": { "app": { "data": { "root": "src" } } } },
  "tasks": { "tasks": { "app:test": { "target": { "project": "app", "target": "test" } } } }
}
JSON
printf '> nx run app:test\n' > "$TMP/pm.test.out"

# affected: 1a instala, 2a salta y devuelve projects igual
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (nx affected 1a): exit=$rc: [$err]"
nx_json1="$out"
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (nx affected 2a): exit=$rc: [$err]"
nx_json2="$out"
[ "$(install_count)" = 0 ] || fail "$name (nx affected 2a): reinstaló"
nx_eq1="$(printf '%s' "$nx_json1" | jq -c 'del(.seconds)')"
nx_eq2="$(printf '%s' "$nx_json2" | jq -c 'del(.seconds)')"
[ "$nx_eq1" = "$nx_eq2" ] || fail "$name (nx affected): JSON distinto: [$nx_eq1] vs [$nx_eq2]"
printf '%s' "$nx_json2" | jq -e '.projects == [{name:"app",in_diff:true,tasks:[{target:"test",status:"success"}]}]' >/dev/null || fail "$name (nx affected): projects=[$nx_json2]"

# --projects al saltar
rm -f "$TMP/pm.calls"
run_review "$PR_CODE" test --projects app --yes --json
[ "$rc" = 0 ] || fail "$name (nx --projects): exit=$rc: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (nx --projects): reinstaló"

# al saltar sin node_modules/.bin/nx -> exit 4
rm -f "$PR_CODE/node_modules/.bin/nx" "$TMP/pm.calls"
run_review "$PR_CODE" test --yes --json
[ "$rc" = 4 ] || fail "$name (sin nx): exit=$rc, esperado 4: [$err]"
[ "$(install_count)" = 0 ] || fail "$name (sin nx): reinstaló"
case "$err" in
  *"node_modules/.bin/nx"*) ;;
  *) fail "$name (sin nx): msg=[$err]" ;;
esac

# al saltar sin node_modules/.bin/stryker -> exit 4
if [ "$HAS_NODE_GLOB" = 1 ]; then
  rm -f "$PR_CODE/node_modules/.bin/stryker" "$TMP/pm.calls"
  run_review "$PR_CODE" mutate --yes --json
  [ "$rc" = 4 ] || fail "$name (sin stryker): exit=$rc, esperado 4: [$err]"
  [ "$(install_count)" = 0 ] || fail "$name (sin stryker): reinstaló"
  case "$err" in
    *"node_modules/.bin/stryker"*) ;;
    *) fail "$name (sin stryker): msg=[$err]" ;;
  esac
fi
pass "$name"
