#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP

# gh y pnpm falsos para evitar llamadas reales e instalaciones.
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
printf 'pnpm %s\n' "$*" >> "$TMP/pm.calls"
case "${1:-}" in
  install) phase=install ;;
  test) phase=test ;;
  *) echo "unexpected pnpm args: $*" >&2; exit 99 ;;
esac
[ ! -f "$TMP/pm.$phase.out" ] || cat "$TMP/pm.$phase.out"
[ ! -f "$TMP/pm.$phase.err" ] || cat "$TMP/pm.$phase.err" >&2
if [ -f "$TMP/pm.$phase.rc" ]; then
  exit "$(cat "$TMP/pm.$phase.rc")"
fi
PM
chmod +x "$TMP/bin/pnpm"
export PATH="$TMP/bin:$PATH"

run_review() {
  local dir="$1"
  shift
  rc=0
  out="$(cd "$dir" && "$REVIEW" "$@" 2>"$TMP/review.err")" || rc=$?
  err="$(cat "$TMP/review.err")"
}

# Crea un worktree de PR falso en ~/.worktrees/acme/demo/pr-reviews/pr-<n>/code con rama review/pr-<n>.
# git worktree add -b crea el reflog con "branch: Created from ...".
setup_pr_worktree() {
  local n="$1"
  local repo_dir="$TMP/repo-$n" wt_code wt_root
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "$REMOTE_URL"
  printf 'linea 1\nlinea 2\n' > "$repo_dir/app.txt"
  git -C "$repo_dir" add app.txt
  git -C "$repo_dir" commit -q -m "base"
  git -C "$repo_dir" update-ref refs/remotes/origin/main HEAD
  git -C "$repo_dir" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

  wt_root="$HOME/.worktrees/acme/demo/pr-reviews/pr-$n"
  wt_code="$wt_root/code"
  mkdir -p "$wt_root"
  git -C "$repo_dir" worktree add -q --no-track -b "review/pr-$n" "$wt_code" main
  PR_REPO="$repo_dir"
  PR_DIR="$wt_root"
  PR_CODE="$wt_code"
}

reset_fakes() {
  rm -f "$TMP/gh.calls" "$TMP/gh.pr_view.err" "$TMP/gh.pr_view.json" \
    "$TMP/pm.calls" "$TMP/pm.install.out" "$TMP/pm.install.err" "$TMP/pm.install.rc" \
    "$TMP/pm.test.out" "$TMP/pm.test.err" "$TMP/pm.test.rc"
}

# 1. restore con code/ limpio: 0 y lista vacía
name="restore con code/ limpio: 0 y lista vacía"
setup_pr_worktree 1
for flag in --help -h; do
  run_review "$PR_CODE" restore "$flag"
  [ "$rc" = 0 ] || fail "$name ($flag): exit=$rc, esperado 0: [$err]"
  case "$out" in *Usage:*) ;; *) fail "$name ($flag): falta Usage: [$out]" ;; esac
  [ -z "$err" ] || fail "$name ($flag): stderr no vacío: [$err]"
done

run_review "$PR_CODE" restore --bogus
[ "$rc" = 2 ] || fail "$name (--bogus): exit=$rc, esperado 2: [$err]"
[ -z "$out" ] || fail "$name (--bogus): stdout no vacío: [$out]"

run_review "$PR_CODE" restore
[ "$rc" = 0 ] || fail "$name (dry-run texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (dry-run texto): stdout no vacío: [$out]"

run_review "$PR_CODE" restore --json
[ "$rc" = 0 ] || fail "$name (dry-run json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (dry-run json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '. == {"dry_run": true, "to_restore": []}' >/dev/null || fail "$name (dry-run json): JSON=[$out]"

run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (--yes --json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (--yes --json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '. == {"dry_run": false, "restored": []}' >/dev/null || fail "$name (--yes --json): JSON=[$out]"
pass "$name"

# 2. restore sin --yes lista los archivos y no toca nada
name="restore sin --yes lista los archivos y no toca nada"
setup_pr_worktree 2
printf 'staged\n' > "$PR_CODE/staged.txt"
git -C "$PR_CODE" add staged.txt
printf 'modificado\n' > "$PR_CODE/app.txt"
printf 'nuevo\n' > "$PR_CODE/new.txt"

run_review "$PR_CODE" restore
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
for f in app.txt new.txt staged.txt; do
  case "$err" in *"$f"*) ;; *) fail "$name (texto): falta $f en stderr: [$err]" ;; esac
done

run_review "$PR_CODE" restore --json
[ "$rc" = 0 ] || fail "$name (json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '.dry_run == true and (.to_restore | sort) == ["app.txt","new.txt","staged.txt"] and (has("restored") | not)' >/dev/null || fail "$name (json): JSON=[$out]"

[ "$(cat "$PR_CODE/app.txt")" = "modificado" ] || fail "$name: modificó app.txt en dry-run"
[ -f "$PR_CODE/new.txt" ] || fail "$name: borró new.txt en dry-run"
[ -f "$PR_CODE/staged.txt" ] || fail "$name: borró staged.txt en dry-run"
[ -n "$(git -C "$PR_CODE" diff --cached --name-only)" ] || fail "$name: tocó el índice en dry-run"
pass "$name"

# 3. restore --yes deshace un archivo modificado
name="restore --yes deshace un archivo modificado"
setup_pr_worktree 3
printf 'mutado\n' > "$PR_CODE/app.txt"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (json): exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name (json): stderr no vacío: [$err]"
printf '%s' "$out" | jq -e '. == {"dry_run": false, "restored": ["app.txt"]}' >/dev/null || fail "$name (json): JSON=[$out]"
expected_app="$(printf 'linea 1\nlinea 2\n')"
[ "$(cat "$PR_CODE/app.txt")" = "$expected_app" ] || fail "$name: app.txt no restaurado"
[ -z "$(git -C "$PR_CODE" status --porcelain)" ] || fail "$name: worktree no quedó limpio"

printf 'otra mutacion\n' > "$PR_CODE/app.txt"
run_review "$PR_CODE" restore --yes
[ "$rc" = 0 ] || fail "$name (texto): exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name (texto): stdout no vacío: [$out]"
case "$err" in "th-review: restored 1 "*) ;; *) fail "$name (texto): stderr=[$err]" ;; esac
[ "$(cat "$PR_CODE/app.txt")" = "$expected_app" ] || fail "$name (texto): app.txt no restaurado"
pass "$name"

# 4. restore --yes deshace un cambio en stage
name="restore --yes deshace un cambio en stage"
setup_pr_worktree 4
printf 'mutado en stage\n' > "$PR_CODE/app.txt"
printf 'archivo nuevo en stage\n' > "$PR_CODE/staged-new.txt"
git -C "$PR_CODE" add app.txt staged-new.txt
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '(.restored | sort) == ["app.txt","staged-new.txt"]' >/dev/null || fail "$name: JSON=[$out]"
[ "$(cat "$PR_CODE/app.txt")" = "$expected_app" ] || fail "$name: app.txt no restaurado"
[ ! -e "$PR_CODE/staged-new.txt" ] || fail "$name: staged-new.txt sigue existiendo"
[ -z "$(git -C "$PR_CODE" status --porcelain)" ] || fail "$name: quedó algo pendiente"
pass "$name"

# 5. restore --yes borra un archivo nuevo
name="restore --yes borra un archivo nuevo"
setup_pr_worktree 5
printf 'nuevo\n' > "$PR_CODE/extra.txt"
mkdir -p "$PR_CODE/newdir"
printf 'sub\n' > "$PR_CODE/newdir/sub.txt"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '(.restored | sort) == ["extra.txt","newdir/"]' >/dev/null || fail "$name: JSON=[$out]"
[ ! -e "$PR_CODE/extra.txt" ] || fail "$name: extra.txt no borrado"
[ ! -e "$PR_CODE/newdir" ] || fail "$name: newdir no borrado"
pass "$name"

# 6. restore --yes deja node_modules (ignorado) intacto
name="restore --yes deja node_modules (ignorado) intacto"
setup_pr_worktree 6
printf 'node_modules/\n' > "$PR_REPO/.gitignore"
git -C "$PR_REPO" add .gitignore
git -C "$PR_REPO" commit -q -m "ignore node_modules"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
wt6="$HOME/.worktrees/acme/demo/pr-reviews/pr-60"
mkdir -p "$wt6"
git -C "$PR_REPO" worktree add -q --no-track -b "review/pr-60" "$wt6/code" main
PR_CODE="$wt6/code"

mkdir -p "$PR_CODE/node_modules/pkg"
printf 'module.exports = 1;\n' > "$PR_CODE/node_modules/pkg/index.js"
printf 'mutado\n' > "$PR_CODE/app.txt"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.restored == ["app.txt"]' >/dev/null || fail "$name: JSON=[$out]"
[ "$(cat "$PR_CODE/app.txt")" = "$expected_app" ] || fail "$name: app.txt no restaurado"
[ -f "$PR_CODE/node_modules/pkg/index.js" ] || fail "$name: node_modules fue borrado"
pass "$name"

# 7. restore --yes deja .codegraph/ sin seguimiento intacto
name="restore --yes deja .codegraph/ sin seguimiento intacto"
setup_pr_worktree 7
mkdir -p "$PR_CODE/.codegraph"
printf 'idx\n' > "$PR_CODE/.codegraph/index.db"

# Solo .codegraph/ sin seguimiento -> limpio
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (solo .codegraph): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.restored == []' >/dev/null || fail "$name (solo .codegraph): JSON=[$out]"
[ -f "$PR_CODE/.codegraph/index.db" ] || fail "$name (solo .codegraph): borró .codegraph/"

# Con cambios reales + .codegraph/ sin seguimiento -> restaura lo demás y conserva .codegraph/
printf 'mutado\n' > "$PR_CODE/app.txt"
printf 'basura\n' > "$PR_CODE/temp.txt"
run_review "$PR_CODE" restore --yes --json
[ "$rc" = 0 ] || fail "$name (con cambios): exit=$rc: [$err]"
printf '%s' "$out" | jq -e '(.restored | sort) == ["app.txt","temp.txt"]' >/dev/null || fail "$name (con cambios): JSON=[$out]"
[ "$(cat "$PR_CODE/app.txt")" = "$expected_app" ] || fail "$name: app.txt no restaurado"
[ ! -e "$PR_CODE/temp.txt" ] || fail "$name: temp.txt no borrado"
[ -f "$PR_CODE/.codegraph/index.db" ] || fail "$name: borró .codegraph/ al limpiar"
pass "$name"

# 8. restore desde un subdirectorio restaura todo el worktree
name="restore desde un subdirectorio restaura todo el worktree"
setup_pr_worktree 8
mkdir -p "$PR_REPO/src" "$PR_REPO/other"
printf 'a\n' > "$PR_REPO/src/a.txt"
printf 'b\n' > "$PR_REPO/other/b.txt"
git -C "$PR_REPO" add src/a.txt other/b.txt
git -C "$PR_REPO" commit -q -m "subdirs"
wt8="$HOME/.worktrees/acme/demo/pr-reviews/pr-80"
mkdir -p "$wt8"
git -C "$PR_REPO" worktree add -q --no-track -b "review/pr-80" "$wt8/code" main
PR_CODE="$wt8/code"

printf 'mut-a\n' > "$PR_CODE/src/a.txt"
printf 'mut-b\n' > "$PR_CODE/other/b.txt"
printf 'untracked-root\n' > "$PR_CODE/top.txt"
printf 'untracked-other\n' > "$PR_CODE/other/untracked.txt"

run_review "$PR_CODE/src" restore --yes --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '(.restored | sort) == ["other/b.txt","other/untracked.txt","src/a.txt","top.txt"]' >/dev/null || fail "$name: JSON=[$out]"
[ "$(cat "$PR_CODE/src/a.txt")" = "a" ] || fail "$name: src/a.txt no restaurado"
[ "$(cat "$PR_CODE/other/b.txt")" = "b" ] || fail "$name: other/b.txt no restaurado"
[ ! -e "$PR_CODE/top.txt" ] || fail "$name: top.txt no borrado"
[ ! -e "$PR_CODE/other/untracked.txt" ] || fail "$name: other/untracked.txt no borrado"
pass "$name"

# 9. restore con HEAD movido sale con 4 sin tocar nada (con y sin --yes)
name="restore con HEAD movido sale con 4 sin tocar nada (con y sin --yes)"
setup_pr_worktree 9
printf 'commit nuevo\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "commit local"
moved_sha="$(git -C "$PR_CODE" rev-parse HEAD)"
printf 'sin commitear\n' > "$PR_CODE/app.txt"
printf 'untracked\n' > "$PR_CODE/new.txt"

for flag in "" "--yes"; do
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" restore "$flag"
  else
    run_review "$PR_CODE" restore
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: HEAD moved after the PR; restore code/ by hand" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
  [ "$(git -C "$PR_CODE" rev-parse HEAD)" = "$moved_sha" ] || fail "$name ($flag): movió HEAD"
  [ "$(cat "$PR_CODE/app.txt")" = "sin commitear" ] || fail "$name ($flag): tocó app.txt"
  [ -f "$PR_CODE/new.txt" ] || fail "$name ($flag): borró new.txt"
done
pass "$name"

# 10. restore sin reflog sale con 4 sin tocar nada
name="restore sin reflog sale con 4 sin tocar nada"
setup_pr_worktree 10
git -C "$PR_CODE" reflog expire --expire=now --all
printf 'sin commitear\n' > "$PR_CODE/app.txt"
printf 'untracked\n' > "$PR_CODE/new.txt"

for flag in "" "--yes"; do
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" restore "$flag"
  else
    run_review "$PR_CODE" restore
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: HEAD moved after the PR; restore code/ by hand" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
  [ "$(cat "$PR_CODE/app.txt")" = "sin commitear" ] || fail "$name ($flag): tocó app.txt"
  [ -f "$PR_CODE/new.txt" ] || fail "$name ($flag): borró new.txt"
done
pass "$name"

# 11. restore fuera de un worktree de PR sale con 4
name="restore fuera de un worktree de PR sale con 4"
mkdir -p "$TMP/norepo"
run_review "$TMP/norepo" restore
[ "$rc" = 4 ] || fail "$name (norepo): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name (norepo): msg=[$err]"
[ -z "$out" ] || fail "$name (norepo): stdout no vacío: [$out]"

run_review "$TMP/repo" restore
[ "$rc" = 4 ] || fail "$name (repo main): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name (repo main): msg=[$err]"

setup_pr_worktree 11
git -C "$PR_CODE" checkout -q -b review/pr-110
run_review "$PR_CODE" restore
[ "$rc" = 4 ] || fail "$name (rama distinta): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name (rama distinta): msg=[$err]"

git -C "$PR_REPO" worktree add -q -b review/pr-111 "$TMP/wt-wrong-path" main
run_review "$TMP/wt-wrong-path" restore
[ "$rc" = 4 ] || fail "$name (ruta incorrecta): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name (ruta incorrecta): msg=[$err]"
pass "$name"

# 12. draft con code/ cambiado sale con 4 y sugiere restore
name="draft con code/ cambiado sale con 4 y sugiere restore"
setup_pr_worktree 12
printf 'cambio pr\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "cambio pr"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBien.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"

printf 'mutacion\n' > "$PR_CODE/app.txt"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name (modificado): exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: code/ has uncommitted changes; run th-review restore to list them (--yes undoes them)" ] || fail "$name (modificado): msg=[$err]"
[ -z "$out" ] || fail "$name (modificado): stdout no vacío: [$out]"
[ ! -e "$PR_DIR/state.json" ] || fail "$name: creó state.json"
[ ! -e "$PR_DIR/comments.draft.md" ] || fail "$name: creó comments.draft.md"

# Solo .codegraph/ no bloquea draft
git -C "$PR_CODE" checkout -q -- app.txt
mkdir -p "$PR_CODE/.codegraph"
printf 'idx\n' > "$PR_CODE/.codegraph/index.db"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name (.codegraph): exit=$rc, esperado 0: [$err]"
pass "$name"

# 13. publish con code/ cambiado sale con 4 sin llamar a gh
name="publish con code/ cambiado sale con 4 sin llamar a gh"
reset_fakes
setup_pr_worktree 13
printf 'cambio pr\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "cambio pr"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBien.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name (setup draft): exit=$rc: [$err]"

printf 'mutacion\n' > "$PR_CODE/app.txt"
for flag in "" "--yes"; do
  rm -f "$TMP/gh.calls"
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" publish "$flag"
  else
    run_review "$PR_CODE" publish
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: code/ has uncommitted changes; run th-review restore to list them (--yes undoes them)" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
  [ ! -e "$TMP/gh.calls" ] || fail "$name ($flag): llamó a gh"
done
pass "$name"

# 14. test --yes con code/ cambiado escribe tests.mutant.log y mutated true, sin tocar tests.log
name="test --yes con code/ cambiado escribe tests.mutant.log y mutated true, sin tocar tests.log"
reset_fakes
setup_pr_worktree 14
printf 'lockfileVersion: 9.0\n' > "$PR_CODE/pnpm-lock.yaml"
printf '{"scripts":{"test":"vitest run"}}\n' > "$PR_CODE/package.json"
git -C "$PR_CODE" add pnpm-lock.yaml package.json
git -C "$PR_CODE" commit -q -m "add pkg"
printf '{"isCrossRepository":false}\n' > "$TMP/gh.pr_view.json"
printf 'clean test line\n' > "$TMP/pm.test.out"

run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run limpio): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '.dry_run == true and .mutated == false and .log == $log' >/dev/null || fail "$name (dry-run limpio): JSON=[$out]"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes limpio): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.log" '.exit == 0 and .mutated == false and .log == $log' >/dev/null || fail "$name (--yes limpio): JSON=[$out]"
[ -f "$PR_DIR/tests.log" ] || fail "$name: no creó tests.log"
cp "$PR_DIR/tests.log" "$TMP/tests14.orig"

# Ahora con code/ mutado
printf 'mutado\n' > "$PR_CODE/app.txt"
printf 'mutant test line\n' > "$TMP/pm.test.out"
run_review "$PR_CODE" test --json
[ "$rc" = 0 ] || fail "$name (dry-run mutado): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.mutant.log" '.dry_run == true and .mutated == true and .log == $log' >/dev/null || fail "$name (dry-run mutado): JSON=[$out]"
[ ! -e "$PR_DIR/tests.mutant.log" ] || fail "$name (dry-run mutado): creó tests.mutant.log en dry-run"

run_review "$PR_CODE" test --yes --json
[ "$rc" = 0 ] || fail "$name (--yes mutado): exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg log "$PR_DIR/tests.mutant.log" '.exit == 0 and .mutated == true and .log == $log' >/dev/null || fail "$name (--yes mutado): JSON=[$out]"
[ -f "$PR_DIR/tests.mutant.log" ] || fail "$name: no creó tests.mutant.log"
grep -q 'mutant test line' "$PR_DIR/tests.mutant.log" || fail "$name: tests.mutant.log sin salida de tests"
cmp -s "$TMP/tests14.orig" "$PR_DIR/tests.log" || fail "$name: modificó tests.log"
pass "$name"

# 15. restore --yes con repo git anidado sin seguimiento sale con 1 si queda sucio
name="restore --yes con repo git anidado sin seguimiento sale con 1 si queda sucio"
setup_pr_worktree 15
git init -q -b main "$PR_CODE/nested-repo"
printf 'anidado\n' > "$PR_CODE/nested-repo/file.txt"
printf 'basura\n' > "$PR_CODE/extra.txt"

for flag in "" "--json"; do
  if [ -n "$flag" ]; then
    run_review "$PR_CODE" restore --yes "$flag"
  else
    run_review "$PR_CODE" restore --yes
  fi
  [ "$rc" = 1 ] || fail "$name ($flag): exit=$rc, esperado 1: [$err]"
  [ "$err" = "th-review: code/ still has changes after restore: nested-repo/; remove them by hand" ] || fail "$name ($flag): msg=[$err]"
  [ -z "$out" ] || fail "$name ($flag): stdout no vacío: [$out]"
done
[ ! -e "$PR_CODE/extra.txt" ] || fail "$name: no limpió extra.txt"
[ -d "$PR_CODE/nested-repo/.git" ] || fail "$name: borró nested-repo"
pass "$name"
