#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"
REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"

# gh falso: devuelve $TMP/gh.json y anota cada llamada en $TMP/gh.calls.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/gh" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "$TMP/gh.calls"
cat "$TMP/gh.json"
EOF
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

# Crea un commit hijo de $1 directamente en origin (sin tocar las refs remotas del clon) y lo apunta con $2.
origin_commit() { git -C "$TMP/origin.git" update-ref "$2" "$(git -C "$TMP/origin.git" commit-tree -p "$1" -m "$3" "$1^{tree}")"; }

# Escribe en el gh falso el PR $1 (título $2, rama $3, base $4) con el oid real de refs/pull/$1/head de origin.
gh_pr() { jq -n --arg o "$(git -C "$TMP/origin.git" rev-parse "refs/pull/$1/head")" --argjson n "$1" --arg t "$2" --arg h "$3" --arg b "$4" '{number: $n, title: $t, headRefName: $h, baseRefName: $b, headRefOid: $o}' > "$TMP/gh.json"; }

# main versiona .gitignore (node_modules, dist, .nx) y un archivo rastreado para probar mutaciones.
printf 'node_modules/\ndist/\n.nx/\n' > "$TMP/repo/.gitignore"
echo "inicial" > "$TMP/repo/app.txt"
git -C "$TMP/repo" add .gitignore app.txt
git -C "$TMP/repo" commit -q -m "base con gitignore y app"
git -C "$TMP/repo" push -q origin main

name="pr <n> sobre un worktree abierto con commits nuevos, sin --yes, informa del cambio de head, sale con 0 y no toca la rama, el reflog ni code/"
origin_commit main refs/pull/7/head "PR 7 v1"
gh_pr 7 "PR siete" feat/siete main
(cd "$TMP/repo" && "$WT" pr 7 2>/dev/null) || fail "$name: apertura inicial falló"
dest="$HOME/.worktrees/acme/demo/pr-reviews/pr-7/code"
old7="$(git -C "$dest" rev-parse HEAD)"
origin_commit "$old7" refs/pull/7/head "PR 7 v2"
new7="$(git -C "$TMP/origin.git" rev-parse refs/pull/7/head)"
gh_pr 7 "PR siete" feat/siete main
reflog_before="$(git -C "$dest" reflog show --format='%H %gs' refs/heads/review/pr-7)"
out="$(cd "$TMP/repo" && "$WT" pr 7 2>"$TMP/u1.err")" || fail "$name: dry-run texto falló"
[ -z "$out" ] || fail "$name: escribió a stdout sin --json: [$out]"
err="$(cat "$TMP/u1.err")"
case "$err" in
  *"th-wt: dry-run: would update review/pr-7 from ${old7:0:7} to ${new7:0:7}; pass --yes to update"*) ;;
  *) fail "$name: stderr inesperado: [$err]" ;;
esac
case "$err" in *"(force push)"*) fail "$name: marcó force push sin serlo: [$err]" ;; esac
[ "$(git -C "$dest" rev-parse HEAD)" = "$old7" ] || fail "$name: cambió HEAD tras dry-run texto"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/review/pr-7)" = "$old7" ] || fail "$name: cambió la rama tras dry-run texto"
[ "$(git -C "$dest" reflog show --format='%H %gs' refs/heads/review/pr-7)" = "$reflog_before" ] || fail "$name: cambió el reflog tras dry-run texto"
out="$(cd "$TMP/repo" && "$WT" pr 7 --json 2>/dev/null)" || fail "$name: dry-run --json falló"
[ "$(jq -s length <<<"$out")" = 1 ] || fail "$name: stdout no es un objeto JSON: [$out]"
[ "$(jq -c --arg from "$old7" --arg to "$new7" '[.dry_run, .codegraph, .deps, .updated == {from: $from, to: $to, forced: false}]' <<<"$out")" = '[true,false,"skipped",true]' ] || fail "$name: json=[$out]"
[ "$(git -C "$dest" rev-parse HEAD)" = "$old7" ] || fail "$name: cambió HEAD tras dry-run json"
[ "$(git -C "$dest" reflog show --format='%H %gs' refs/heads/review/pr-7)" = "$reflog_before" ] || fail "$name: cambió el reflog tras dry-run json"
pass "$name"

name="pr <n> --yes con commits nuevos actualiza code/ sin upstream, conserva ignorados y report.md, y deja close y restore en 0"
mkdir -p "$dest/node_modules/pkg" "$dest/dist" "$dest/.nx/cache"
echo "nm" > "$dest/node_modules/pkg/index.js"
echo "build" > "$dest/dist/out.js"
echo "nx" > "$dest/.nx/cache/data"
echo "notas" > "$HOME/.worktrees/acme/demo/pr-reviews/pr-7/report.md"
out="$(cd "$TMP/repo" && "$WT" pr 7 --yes 2>"$TMP/u2.err")" || fail "$name: pr --yes falló: [$(cat "$TMP/u2.err")]"
[ -z "$out" ] || fail "$name: escribió a stdout sin --json: [$out]"
grep -qxF "  updated:   ${old7:0:7} -> ${new7:0:7}" "$TMP/u2.err" || fail "$name: resumen sin línea updated: [$(cat "$TMP/u2.err")]"
[ "$(git -C "$dest" rev-parse HEAD)" = "$new7" ] || fail "$name: code/ no quedó en el head nuevo"
[ "$(git -C "$dest" symbolic-ref --short HEAD)" = review/pr-7 ] || fail "$name: rama incorrecta"
[ -z "$(git -C "$TMP/repo" config --get-regexp '^branch\.review/pr-7\.' || true)" ] || fail "$name: la rama tiene upstream"
reflog_after="$(git -C "$dest" reflog show --format='%H %gs' refs/heads/review/pr-7)"
[ "$(printf '%s\n' "$reflog_after" | wc -l | tr -d ' ')" = 1 ] || fail "$name: el reflog tiene más de una entrada: [$reflog_after]"
case "$reflog_after" in "$new7 branch: Created"*) ;; *) fail "$name: reflog inesperado: [$reflog_after]" ;; esac
[ "$(cat "$dest/node_modules/pkg/index.js")" = nm ] || fail "$name: se perdió node_modules"
[ "$(cat "$dest/dist/out.js")" = build ] || fail "$name: se perdió dist"
[ "$(cat "$dest/.nx/cache/data")" = nx ] || fail "$name: se perdió .nx"
[ "$(cat "$HOME/.worktrees/acme/demo/pr-reviews/pr-7/report.md")" = notas ] || fail "$name: report.md cambió"
close_out="$(cd "$TMP/repo" && "$WT" close review/pr-7 --json 2>/dev/null)" || fail "$name: close --json falló"
[ "$(jq -r .after_pr <<<"$close_out")" = 0 ] || fail "$name: after_pr=[$(jq -r .after_pr <<<"$close_out")]"
(cd "$dest" && "$REVIEW" restore --json >/dev/null 2>&1) || fail "$name: th-review restore --json falló"
pass "$name"

name="pr <n> --yes tras un force push deja code/ en el head nuevo, conserva los ignorados y devuelve updated.forced == true"
origin_commit main refs/pull/8/head "PR 8 v1"
gh_pr 8 "PR ocho" feat/ocho main
(cd "$TMP/repo" && "$WT" pr 8 2>/dev/null) || fail "$name: apertura inicial falló"
dest8="$HOME/.worktrees/acme/demo/pr-reviews/pr-8/code"
old8="$(git -C "$dest8" rev-parse HEAD)"
mkdir -p "$dest8/node_modules" "$dest8/dist" "$dest8/.nx"
echo "nm8" > "$dest8/node_modules/keep"
echo "dist8" > "$dest8/dist/keep"
echo "nx8" > "$dest8/.nx/keep"
origin_commit main refs/pull/8/head "PR 8 force push"
new8="$(git -C "$TMP/origin.git" rev-parse refs/pull/8/head)"
gh_pr 8 "PR ocho" feat/ocho main
out="$(cd "$TMP/repo" && "$WT" pr 8 --yes --json 2>/dev/null)" || fail "$name: pr --yes --json falló"
[ "$(jq -c --arg from "$old8" --arg to "$new8" '[.dry_run, .updated == {from: $from, to: $to, forced: true}]' <<<"$out")" = '[false,true]' ] || fail "$name: json=[$out]"
[ "$(git -C "$dest8" rev-parse HEAD)" = "$new8" ] || fail "$name: code/ no quedó en el head nuevo"
[ "$(cat "$dest8/node_modules/keep")" = nm8 ] || fail "$name: se perdió node_modules"
[ "$(cat "$dest8/dist/keep")" = dist8 ] || fail "$name: se perdió dist"
[ "$(cat "$dest8/.nx/keep")" = nx8 ] || fail "$name: se perdió .nx"
pass "$name"

name="pr <n> con el head sin cambios sale con 0, dice que ya está al día y no toca la rama ni el reflog"
origin_commit main refs/pull/9/head "PR 9 v1"
gh_pr 9 "PR nueve" feat/nueve main
(cd "$TMP/repo" && "$WT" pr 9 2>/dev/null) || fail "$name: apertura inicial falló"
dest9="$HOME/.worktrees/acme/demo/pr-reviews/pr-9/code"
head9="$(git -C "$dest9" rev-parse HEAD)"
reflog9="$(git -C "$dest9" reflog show --format='%H %gs' refs/heads/review/pr-9)"
out="$(cd "$TMP/repo" && "$WT" pr 9 2>"$TMP/u4.err")" || fail "$name: pr 9 falló"
[ -z "$out" ] || fail "$name: escribió a stdout sin --json: [$out]"
grep -q "th-wt: review/pr-9 is already at the PR head ${head9:0:7}" "$TMP/u4.err" || fail "$name: stderr inesperado: [$(cat "$TMP/u4.err")]"
out="$(cd "$TMP/repo" && "$WT" pr 9 --json 2>/dev/null)" || fail "$name: pr 9 --json falló"
[ "$(jq -c --arg sha "$head9" '.updated == {from: $sha, to: $sha, forced: false}' <<<"$out")" = true ] || fail "$name: json=[$out]"
[ "$(git -C "$TMP/repo" rev-parse refs/heads/review/pr-9)" = "$head9" ] || fail "$name: cambió la rama"
[ "$(git -C "$dest9" reflog show --format='%H %gs' refs/heads/review/pr-9)" = "$reflog9" ] || fail "$name: cambió el reflog"
pass "$name"

name="pr <n> con una mutación sin restaurar en un archivo versionado sale con 4 sin llamar a gh, sugiere th-review restore y no toca nada"
origin_commit main refs/pull/10/head "PR 10 v1"
gh_pr 10 "PR diez" feat/diez main
(cd "$TMP/repo" && "$WT" pr 10 2>/dev/null) || fail "$name: apertura inicial falló"
dest10="$HOME/.worktrees/acme/demo/pr-reviews/pr-10/code"
head10="$(git -C "$dest10" rev-parse HEAD)"
echo "mutado" > "$dest10/app.txt"
for flag in "" "--yes"; do
  rm -f "$TMP/gh.calls"
  rc=0
  if [ -z "$flag" ]; then
    err="$(cd "$TMP/repo" && "$WT" pr 10 2>&1)" || rc=$?
  else
    err="$(cd "$TMP/repo" && "$WT" pr 10 "$flag" 2>&1)" || rc=$?
  fi
  [ "$rc" = 4 ] || fail "$name ($flag): exit=$rc, esperado 4: [$err]"
  [ ! -e "$TMP/gh.calls" ] || fail "$name ($flag): llamó a gh"
  case "$err" in *"th-review restore"*) ;; *) fail "$name ($flag): no sugiere th-review restore: [$err]" ;; esac
  [ "$(cat "$dest10/app.txt")" = mutado ] || fail "$name ($flag): tocó app.txt"
  [ "$(git -C "$dest10" rev-parse HEAD)" = "$head10" ] || fail "$name ($flag): cambió HEAD"
done
pass "$name"

name="pr <n> con un commit propio en code/ después del PR o sin entrada de creación en el reflog sale con 4 sin llamar a gh y no toca nada"
origin_commit main refs/pull/11/head "PR 11 v1"
gh_pr 11 "PR once" feat/once main
(cd "$TMP/repo" && "$WT" pr 11 2>/dev/null) || fail "$name: apertura PR 11 falló"
dest11="$HOME/.worktrees/acme/demo/pr-reviews/pr-11/code"
git -C "$dest11" commit -q --allow-empty -m "commit propio"
head11="$(git -C "$dest11" rev-parse HEAD)"
for flag in "" "--yes"; do
  rm -f "$TMP/gh.calls"
  rc=0
  if [ -z "$flag" ]; then
    err="$(cd "$TMP/repo" && "$WT" pr 11 2>&1)" || rc=$?
  else
    err="$(cd "$TMP/repo" && "$WT" pr 11 "$flag" 2>&1)" || rc=$?
  fi
  [ "$rc" = 4 ] || fail "$name (commit propio $flag): exit=$rc, esperado 4: [$err]"
  [ ! -e "$TMP/gh.calls" ] || fail "$name (commit propio $flag): llamó a gh"
  [ "$(git -C "$dest11" rev-parse HEAD)" = "$head11" ] || fail "$name (commit propio $flag): cambió HEAD"
done
origin_commit main refs/pull/12/head "PR 12 v1"
gh_pr 12 "PR doce" feat/doce main
(cd "$TMP/repo" && "$WT" pr 12 2>/dev/null) || fail "$name: apertura PR 12 falló"
dest12="$HOME/.worktrees/acme/demo/pr-reviews/pr-12/code"
head12="$(git -C "$dest12" rev-parse HEAD)"
rm "$TMP/repo/.git/logs/refs/heads/review/pr-12"
for flag in "" "--yes"; do
  rm -f "$TMP/gh.calls"
  rc=0
  if [ -z "$flag" ]; then
    err="$(cd "$TMP/repo" && "$WT" pr 12 2>&1)" || rc=$?
  else
    err="$(cd "$TMP/repo" && "$WT" pr 12 "$flag" 2>&1)" || rc=$?
  fi
  [ "$rc" = 4 ] || fail "$name (sin reflog $flag): exit=$rc, esperado 4: [$err]"
  [ ! -e "$TMP/gh.calls" ] || fail "$name (sin reflog $flag): llamó a gh"
  [ "$(git -C "$dest12" rev-parse HEAD)" = "$head12" ] || fail "$name (sin reflog $flag): cambió HEAD"
done
pass "$name"

name="pr <n> no ejecuta un post-checkout versionado por el PR con un core.hooksPath relativo (husky), ni al crear ni al actualizar con --yes"
git clone -q "$TMP/origin.git" "$TMP/hookpr"
mkdir -p "$TMP/hookpr/.husky/_"
printf '#!/bin/sh\necho ran >> "%s"\n' "$TMP/hook.ran" > "$TMP/hookpr/.husky/_/post-checkout"
chmod +x "$TMP/hookpr/.husky/_/post-checkout"
git -C "$TMP/hookpr" add -f .husky/_/post-checkout
git -C "$TMP/hookpr" commit -q -m "PR 13 v1 con hook"
git -C "$TMP/hookpr" push -q origin HEAD:refs/pull/13/head
git -C "$TMP/repo" config core.hooksPath .husky/_
gh_pr 13 "PR trece" feat/trece main
(cd "$TMP/repo" && "$WT" pr 13 2>/dev/null) || fail "$name: apertura falló"
dest13="$HOME/.worktrees/acme/demo/pr-reviews/pr-13/code"
[ ! -e "$TMP/hook.ran" ] || fail "$name: el hook corrió al crear"
origin_commit "$(git -C "$dest13" rev-parse HEAD)" refs/pull/13/head "PR 13 v2"
gh_pr 13 "PR trece" feat/trece main
(cd "$TMP/repo" && "$WT" pr 13 --yes 2>/dev/null) || fail "$name: pr --yes falló"
[ "$(git -C "$dest13" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse refs/pull/13/head)" ] || fail "$name: no se actualizó"
[ ! -e "$TMP/hook.ran" ] || fail "$name: el hook corrió al actualizar"
# control: sin el -c del kit, git sí lo ejecuta
git -C "$dest13" checkout -q --detach HEAD
[ -e "$TMP/hook.ran" ] || fail "$name: el control no ejecutó el hook; el test no prueba nada"
git -C "$TMP/repo" config --unset core.hooksPath
pass "$name"
