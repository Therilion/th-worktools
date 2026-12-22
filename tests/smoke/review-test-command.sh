#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
CONF="$HOME/.config/th-worktools/review.conf"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP
unset NX_NO_CLOUD NX_DAEMON

# gh falso; pnpm y npm falsos solo para comprobar que no se usan sin lockfile.
mkdir -p "$TMP/bin" "${CONF%/*}"
cat > "$TMP/bin/gh" <<'GH'
#!/usr/bin/env bash
cat "$TMP/gh.pr_view.json"
GH
cat > "$TMP/bin/pnpm" <<'PM'
#!/usr/bin/env bash
printf '%s %s\n' "${0##*/}" "$*" >> "$TMP/pm.calls"
PM
chmod +x "$TMP/bin/gh" "$TMP/bin/pnpm"
ln -s pnpm "$TMP/bin/npm"
export PATH="$TMP/bin:$PATH"

run_review() {
  rc=0
  out="$(cd "$PR_CODE" && "$REVIEW" "$@" 2>"$TMP/review.err")" || rc=$?
  err="$(cat "$TMP/review.err")"
}

# Worktree de PR falso de Acme/demo, en Bash y sin lockfile. Los scripts ya están en main: restore exige HEAD en el commit inicial.
# shellcheck disable=SC2016 # las variables son de los scripts que genera
setup_pr_worktree() {
  local n="$1" repo_dir="$TMP/repo-$1"
  rm -f "$TMP/pm.calls" "$CONF"
  printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "git@github.com:Acme/demo.git"
  mkdir -p "$repo_dir/tests"
  printf '#!/usr/bin/env bash\necho $(($1 + $2))\n' > "$repo_dir/sum.sh"
  printf '#!/usr/bin/env bash\necho "lint: $1"\n' > "$repo_dir/tests/lint.sh"
  cat > "$repo_dir/tests/sum.sh" <<'T'
#!/usr/bin/env bash
got="$(./sum.sh 2 3)"
[ "$got" = 5 ] || { echo "FAIL: 2 + 3 = $got"; exit 1; }
echo "ok - sum"
T
  chmod +x "$repo_dir/sum.sh" "$repo_dir"/tests/*.sh
  git -C "$repo_dir" add .
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  PR_DIR="$HOME/.worktrees/Acme/demo/pr-reviews/pr-$n"
  PR_CODE="$PR_DIR/code"
  mkdir -p "$PR_DIR"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$PR_CODE" main
}

CMD="tests/lint.sh 'a  b # c' && tests/sum.sh"

# 1. dry-run
name="sin lockfile, el dry-run muestra el comando de review.conf tal cual y sin instalación (texto y --json)"
setup_pr_worktree 1
printf '# comentario\ntest acme/otro false\n  test  aCME/Demo   %s  \r\n' "$CMD" > "$CONF"
run_review test --base main
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc: [$err]"
expected="$(printf '%s\n' \
  "th-review: dry-run (pass --yes to run the PR's code)" \
  "  test:    $CMD" \
  "  log:     $PR_DIR/tests.log")"
[ "$err" = "$expected" ] || fail "$name (texto): err=[$err] esperado=[$expected]"
run_review test --json
[ "$rc" = 0 ] || fail "$name (--json): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg cmd "$CMD" --arg log "$PR_DIR/tests.log" \
  '. == {dry_run: true, install: null, test: $cmd, log: $log, mutated: false}' >/dev/null || fail "$name (--json): JSON=[$out]"
[ ! -e "$PR_DIR/tests.log" ] || fail "$name: creó tests.log"
pass "$name"

# 2. ciclo real: verde, mutar, restaurar, verde
name="ciclo real sin gestor: verde, mutación detectada en tests.mutant.log, restore y verde, con el log de cada corrida"
setup_pr_worktree 2
printf 'test acme/demo %s\n' "$CMD" > "$CONF"
printf 'FAIL: corrida vieja\n' > "$PR_DIR/tests.log"
printf 'FAIL: corrida vieja\n' > "$PR_DIR/tests.mutant.log"
green_log="$(printf 'lint: a  b # c\nok - sum')"
for step in "verde" "tras restore"; do
  run_review test --yes --json
  [ "$rc" = 0 ] || fail "$name ($step): exit=$rc: [$err]"
  printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '
    .exit == 0 and .mutated == false and .timed_out == false and .failures == [] and .log == $log
    and (.seconds | type == "number")
    and keys_unsorted == ["exit","seconds","log","mutated","timed_out","failures"]
  ' >/dev/null || fail "$name ($step): JSON=[$out]"
  [ "$(cat "$PR_DIR/tests.log")" = "$green_log" ] || fail "$name ($step): log=[$(cat "$PR_DIR/tests.log")]"
  [ "$step" = verde ] || continue

  # shellcheck disable=SC2016 # las variables son del script mutado
  printf '#!/usr/bin/env bash\necho $(($1 - $2))\n' > "$PR_CODE/sum.sh"
  run_review test --yes --json
  [ "$rc" = 0 ] || fail "$name (mutado): exit=$rc: [$err]"
  printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.mutant.log" '
    .exit == 1 and .mutated == true and .timed_out == false and .log == $log
    and .failures == ["FAIL: 2 + 3 = -1", "lint: a  b # c", "FAIL: 2 + 3 = -1"]
  ' >/dev/null || fail "$name (mutado): JSON=[$out]"
  [ "$(cat "$PR_DIR/tests.log")" = "$green_log" ] || fail "$name (mutado): tocó tests.log"
  run_review restore --yes --json
  [ "$rc" = 0 ] || fail "$name (restore): exit=$rc: [$err]"
done
[ ! -e "$TMP/pm.calls" ] || fail "$name: llamó al gestor: [$(cat "$TMP/pm.calls")]"
pass "$name"

# 3. resumen en texto, archivos nuevos y log no escribible
name="el comando configurado en rojo resume en texto, avisa de archivos nuevos y un log no escribible sale con 1 sin ejecutarlo"
setup_pr_worktree 3
printf 'test acme/demo touch nuevo.txt; echo adios; exit 7\n' > "$CONF"
mkdir "$PR_DIR/tests.log"
run_review test --yes
[ "$rc" = 1 ] || fail "$name (log): exit=$rc: [$err]"
[ "$err" = "th-review: cannot write $PR_DIR/tests.log" ] || fail "$name (log): msg=[$err]"
[ ! -e "$PR_CODE/nuevo.txt" ] || fail "$name (log): ejecutó el comando"
rmdir "$PR_DIR/tests.log"
run_review test --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
case "$err" in
  *"left new files in code/: nuevo.txt"*"th-review: tests exited 7 in "*"  adios") ;;
  *) fail "$name: err=[$err]" ;;
esac
pass "$name"

# un comando que empieza por '-' no se toma como opción de bash
name="un comando que empieza por - se ejecuta como comando y sale con 127"
printf 'test acme/demo --all\n' > "$CONF"
run_review test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.exit == 127 and (.failures | any(contains("--all: command not found")))' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 4. corte por tiempo
name="el comando configurado que agota --timeout devuelve timed_out true y exit 124"
setup_pr_worktree 4
printf 'test acme/demo echo antes && sleep 30\n' > "$CONF"
run_review test --timeout 2 --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.exit == 124 and .timed_out == true and .failures == ["antes"]' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 5. fork
name="PR de un fork: el comando configurado no se ejecuta"
setup_pr_worktree 5
printf '{"isCrossRepository":true}\n' > "$TMP/gh.pr_view.json"
printf 'test acme/demo touch ejecutado\n' > "$CONF"
run_review test --yes
[ "$rc" = 4 ] || fail "$name: exit=$rc: [$err]"
[ "$err" = "th-review: refusing to run code from a fork" ] || fail "$name: msg=[$err]"
[ ! -e "$PR_CODE/ejecutado" ] || fail "$name: ejecutó el comando"
pass "$name"

# 6. con lockfile gana lo detectado
name="con lockfile se ignora el comando configurado, también con --script y si falta el script test"
for lock in pnpm-lock.yaml:pnpm package-lock.json:npm; do
  pm="${lock#*:}"
  setup_pr_worktree "6${#pm}"
  printf '{}\n' > "$PR_CODE/${lock%:*}"
  printf '{"scripts":{"test":"x","lint":"x"}}\n' > "$PR_CODE/package.json"
  printf 'test acme/demo touch ejecutado\n' > "$CONF"
  run_review test --json
  [ "$rc" = 0 ] || fail "$name ($pm): exit=$rc: [$err]"
  printf '%s' "$out" | jq -e --arg pm "$pm" '(.install | startswith($pm + " ")) and .test == $pm + " test"' >/dev/null || fail "$name ($pm): JSON=[$out]"
  run_review test --script lint --yes --json
  [ "$rc" = 0 ] || fail "$name ($pm --script): exit=$rc: [$err]"
  grep -qxF "$pm run lint" "$TMP/pm.calls" || fail "$name ($pm --script): pm.calls=[$(cat "$TMP/pm.calls")]"
  printf '{}\n' > "$PR_CODE/package.json"
  run_review test --yes
  [ "$rc" = 4 ] || fail "$name ($pm sin script): exit=$rc: [$err]"
  [ "$err" = "th-review: no test script in package.json (pass --script <name>)" ] || fail "$name ($pm sin script): msg=[$err]"
  [ ! -e "$PR_CODE/ejecutado" ] || fail "$name ($pm): ejecutó el comando configurado"
done
pass "$name"

# 7. deps-prefix ausente del PATH
name="sin instalación no se exige el deps-prefix de la organización"
setup_pr_worktree 7
printf 'deps-prefix acme no-existe\ntest acme/demo tests/sum.sh\n' > "$CONF"
run_review test --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.exit == 0' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

# 8. Nx sin lockfile soportado
name="nx.json sin lockfile soportado: el comando entero recibe las variables de Nx y no hay projects"
setup_pr_worktree 8
printf '{}\n' > "$PR_CODE/nx.json"
touch "$PR_CODE/yarn.lock"
# shellcheck disable=SC2016 # las variables las expande el comando configurado
nx_cmd='true && echo "nx=$NX_NO_CLOUD,$NX_DAEMON"'
printf 'test acme/demo %s\n' "$nx_cmd" > "$CONF"
run_review test --json
[ "$rc" = 0 ] || fail "$name (dry-run): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg cmd "NX_NO_CLOUD=true NX_DAEMON=false $nx_cmd" '.install == null and .test == $cmd' >/dev/null || fail "$name (dry-run): JSON=[$out]"
run_review test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.exit == 0 and (has("projects") | not)' >/dev/null || fail "$name (--yes): JSON=[$out]"
[ "$(cat "$PR_DIR/tests.mutant.log")" = "nx=true,false" ] || fail "$name (--yes): log=[$(cat "$PR_DIR/tests.mutant.log")]"
pass "$name"

# 9. --script, --projects y --base
name="--script y --projects con el comando configurado salen con 2; --base se valida"
setup_pr_worktree 9
printf '{}\n' > "$PR_CODE/nx.json"
printf 'test acme/demo touch ejecutado\n' > "$CONF"
for opt in --script --projects; do
  run_review test "$opt" a --yes
  [ "$rc" = 2 ] || fail "$name ($opt): exit=$rc: [$err]"
  [ "$err" = "th-review: --script and --projects cannot be used with the test command in review.conf" ] || fail "$name ($opt): msg=[$err]"
done
run_review test --base nope --yes
[ "$rc" = 4 ] || fail "$name (--base): exit=$rc: [$err]"
[ "$err" = "th-review: no local ref for base: origin/nope" ] || fail "$name (--base): msg=[$err]"
[ ! -e "$PR_CODE/ejecutado" ] || fail "$name: ejecutó el comando"
pass "$name"

# 10. errores de configuración, en test y en mutate
name="una línea test inválida sale con 4 con archivo, línea y motivo, sin ejecutar nada (test y mutate)"
setup_pr_worktree 10
usage_msg="expected 'test <owner>/<repo> <command>'"
while IFS='|' read -r line msg; do
  printf 'test acme/demo touch ejecutado\n%s\n' "$line" > "$CONF"
  for sub in test mutate; do
    run_review "$sub" --yes
    [ "$rc" = 4 ] || fail "$name ($sub: $line): exit=$rc: [$err]"
    [ "$err" = "th-review: $CONF:2: $msg" ] || fail "$name ($sub: $line): msg=[$err]"
  done
done <<LINES
test|$usage_msg
test acme/otro|$usage_msg
test acme/otro # pendiente|$usage_msg
test otro make test|invalid repo 'otro' (expected <owner>/<repo>, without '.git')
test acme/ make test|invalid repo 'acme/' (expected <owner>/<repo>, without '.git')
test acme/otro.git make test|invalid repo 'acme/otro.git' (expected <owner>/<repo>, without '.git')
test acme/otro.GIT make test|invalid repo 'acme/otro.GIT' (expected <owner>/<repo>, without '.git')
test git@github.com:acme/otro make test|invalid repo 'git@github.com:acme/otro' (expected <owner>/<repo>, without '.git')
test ACME/demo make test|duplicate test for ACME/demo (line 1)
tests acme/otro make test|unknown action 'tests' (only 'deps-prefix' and 'test' are supported)
LINES
[ ! -e "$PR_CODE/ejecutado" ] || fail "$name: ejecutó el comando"
pass "$name"

# 11. sin comando para el repo
name="sin lockfile ni comando para el repo, test sale con 4 y dice qué línea añadir"
setup_pr_worktree 11
printf 'test acme/otro touch ejecutado\n' > "$CONF"
run_review test --yes
[ "$rc" = 4 ] || fail "$name: exit=$rc: [$err]"
[ "$err" = "th-review: no supported lockfile (pnpm-lock.yaml or package-lock.json); to run tests here, add 'test Acme/demo <command>' to $CONF" ] || fail "$name: msg=[$err]"
[ ! -e "$PR_CODE/ejecutado" ] || fail "$name: ejecutó el comando de otro repo"
pass "$name"

# 12. mutate sin lockfile: el SKILL.md pasa a la mutación manual al leer este mensaje
name="mutate sin lockfile sale con 4 y 'no supported lockfile', con y sin línea test, sin ejecutar el comando"
setup_pr_worktree 12
for line in "" "test acme/demo touch ejecutado"; do
  printf '%s\n' "$line" > "$CONF"
  run_review mutate --yes
  [ "$rc" = 4 ] || fail "$name ($line): exit=$rc: [$err]"
  [ "$err" = "th-review: no supported lockfile (pnpm-lock.yaml or package-lock.json)" ] || fail "$name ($line): msg=[$err]"
done
[ ! -e "$PR_CODE/ejecutado" ] || fail "$name: ejecutó el comando"
pass "$name"
