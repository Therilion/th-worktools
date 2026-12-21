#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP

# gh falso configurable para evitar llamadas reales a GitHub.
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
  api)
    cat > "$TMP/gh.api.stdin"
    if [ -f "$TMP/gh.api.err" ]; then
      [ ! -f "$TMP/gh.api.err_out" ] || cat "$TMP/gh.api.err_out"
      cat "$TMP/gh.api.err" >&2
      exit 1
    fi
    cat "$TMP/gh.api.json"
    ;;
  *)
    echo "unexpected gh subcommand: $*" >&2
    exit 99
    ;;
esac
GH
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

run_review() {
  local dir="$1"
  shift
  rc=0
  out="$(cd "$dir" && "$REVIEW" "$@" 2>"$TMP/review.err")" || rc=$?
  err="$(cat "$TMP/review.err")"
}

# Crea un worktree de PR falso en ~/.worktrees/acme/demo/pr-reviews/pr-<n>/code con rama review/pr-<n>.
setup_pr_worktree() {
  local n="$1"
  local repo_dir="$TMP/repo-$n" wt_code wt_root
  git init -q -b main "$repo_dir"
  git -C "$repo_dir" remote add origin "$REMOTE_URL"
  printf 'linea 1\nlinea 2\nlinea 3\n' > "$repo_dir/app.txt"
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

name="--help y -h en publish salen con 0 y muestran Usage; flags o argumentos inesperados salen con 2"
mkdir -p "$TMP/norepo"
for flag in --help -h; do
  run_review "$TMP/norepo" publish "$flag"
  [ "$rc" = 0 ] || fail "$name: publish $flag: exit=$rc, esperado 0: [$err]"
  case "$out" in *Usage:*) ;; *) fail "$name: publish $flag: falta Usage: [$out]" ;; esac
  [ -z "$err" ] || fail "$name: publish $flag: stderr no vacío: [$err]"
done
expect_usage_error() {
  run_review "$TMP/norepo" "$@"
  [ "$rc" = 2 ] || fail "$name: ($*): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: "*) ;; *) fail "$name: ($*): falta prefijo th-review: [$err]" ;; esac
  [ "$(wc -l < "$TMP/review.err" | tr -d ' ')" = 2 ] || fail "$name: ($*): stderr no tiene 2 líneas: [$err]"
  [ "${err#*$'\n'}" = "$usage_line" ] || fail "$name: ($*): línea de uso inesperada: [$err]"
  [ -z "$out" ] || fail "$name: ($*): stdout no vacío: [$out]"
}
usage_line="Usage: th-review publish [--pending] [--yes] [--json] (see th-review publish --help)"
expect_usage_error publish --bogus
expect_usage_error publish extra
expect_usage_error publish --base main
pass "$name"

name="falta de gh en PATH en publish sale con 3"
mkdir -p "$TMP/nogh"
for tool in env bash git jq; do ln -sf "$(command -v "$tool")" "$TMP/nogh/$tool"; done
rc=0
err="$(cd "$TMP/norepo" && PATH="$TMP/nogh" "$REVIEW" publish 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name: exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: gh" ] || fail "$name: msg=[$err]"
pass "$name"

name="publish fuera de un worktree de PR sale con 4"
rm -f "$TMP/gh.calls"
run_review "$TMP/norepo" publish
[ "$rc" = 4 ] || fail "$name: norepo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: norepo: msg=[$err]"
[ -z "$out" ] || fail "$name: norepo: stdout no vacío: [$out]"

run_review "$TMP/repo" publish
[ "$rc" = 4 ] || fail "$name: repo main: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: repo main: msg=[$err]"

setup_pr_worktree 5
git -C "$PR_CODE" checkout -q -b review/pr-6
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: rama distinta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: rama distinta: msg=[$err]"

git -C "$PR_REPO" worktree add -q -b review/pr-7 "$TMP/wt-wrong-path" main
run_review "$TMP/wt-wrong-path" publish
[ "$rc" = 4 ] || fail "$name: ruta incorrecta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: ruta incorrecta: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh fuera de worktree"
pass "$name"

name="state.json inválido o revisión ya publicada/pendiente sale con 4 sin llamar a gh ni modificar archivos"
setup_pr_worktree 10
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nOk.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup draft: [$err]"

rm -f "$TMP/gh.calls"
printf '{roto' > "$PR_DIR/state.json"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: JSON roto: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: JSON roto: msg=[$err]"
[ "$(cat "$PR_DIR/state.json")" = '{roto' ] || fail "$name: modificó state.json roto"

printf '{"pr":10,"repo":"acme/demo","base":"main","current":{"revision":1},"history":[]}\n' > "$PR_DIR/state.json"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: falta campo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: falta campo: msg=[$err]"

# Restaurar state.json válido y simular publicada y pendiente
rm -f "$PR_DIR/state.json"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: re-draft: [$err]"
jq '.current.event = "COMMENT" | .current.published = true | .current.review_url = "https://github.com/acme/demo/pull/10#pullrequestreview-1"' "$PR_DIR/state.json" > "$TMP/st10.json"
mv "$TMP/st10.json" "$PR_DIR/state.json"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: publicada: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/10#pullrequestreview-1; run th-review start for a new revision" ] || fail "$name: publicada: msg=[$err]"

jq '.current.event = null | .current.published = false | .current.review_url = "https://github.com/acme/demo/pull/10#pullrequestreview-2"' "$PR_DIR/state.json" > "$TMP/st10.json"
mv "$TMP/st10.json" "$PR_DIR/state.json"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: pendiente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/10#pullrequestreview-2; run th-review start for a new revision" ] || fail "$name: pendiente: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh"
pass "$name"

name="sin comments.draft.md sale con 4 con no draft; run th-review draft first"
setup_pr_worktree 11
rm -f "$TMP/gh.calls"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: sin borrador: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no draft; run th-review draft first" ] || fail "$name: sin borrador: msg=[$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"

# Borrador presente pero sin state.json tampoco permite publicar
cp "$PR_DIR/comments.md" "$PR_DIR/comments.draft.md"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: sin state.json: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no draft; run th-review draft first" ] || fail "$name: sin state.json: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh"
pass "$name"

name="comments.md editado con formato roto o línea fuera del diff (validado contra base_sha de state.json) sale con 4"
setup_pr_worktree 12
for i in $(seq 1 10); do printf 'l%d\n' "$i"; done > "$PR_REPO/file.txt"
git -C "$PR_REPO" add file.txt
git -C "$PR_REPO" commit -q -m "add file.txt"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{ printf 'l1-mod\n'; for i in $(seq 2 10); do printf 'l%d\n' "$i"; done; } > "$PR_CODE/file.txt"
git -C "$PR_CODE" add file.txt
git -C "$PR_CODE" commit -q -m "cambio linea 1"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### file.txt:1\n\nBien.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup draft: [$err]"

# 1) comments.md ausente
rm -f "$TMP/gh.calls"
mv "$PR_DIR/comments.md" "$TMP/comments12.bak"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: sin comments.md: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md not found" ] || fail "$name: sin comments.md: msg=[$err]"

# 2) formato roto al editar
printf -- '---\nevent: MERGE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: formato roto: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:2: invalid event 'MERGE' (expected COMMENT, APPROVE, or REQUEST_CHANGES)" ] || fail "$name: formato roto: msg=[$err]"

# 3) línea fuera del diff
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### file.txt:10\n\nFuera.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: fuera del diff: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: file.txt:10 is outside the diff; move it to the summary" ] || fail "$name: fuera del diff: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh tras error de comments.md"

# 4) aunque origin/main avance localmente, valida contra current.base_sha de state.json
mv "$TMP/comments12.bak" "$PR_DIR/comments.md"
git -C "$PR_CODE" update-ref refs/remotes/origin/main HEAD
jq -n --arg oid "$(git -C "$PR_CODE" rev-parse HEAD)" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: tras avanzar origin/main: exit=$rc, esperado 0: [$err]"
pass "$name"

name="avisos de longitud (>80 palabras inline y >350 en Summary) en publish salen con 0 por stderr y en warnings"
setup_pr_worktree 13
printf 'l1\nl2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nCorto.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup draft: [$err]"

w81="$(awk 'BEGIN { for (i = 1; i <= 81; i++) printf "%s", (i == 1 ? "p" : " p") }')"
w351="$(awk 'BEGIN { for (i = 1; i <= 351; i++) printf "%s", (i == 1 ? "s" : " s") }')"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\n%s\n\n## Summary\n\n%s\n' "$w81" "$w351" > "$PR_DIR/comments.md"
jq -n --arg oid "$(git -C "$PR_CODE" rev-parse HEAD)" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls"

run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: --json: exit=$rc, esperado 0: [$err]"
case "$err" in *"th-review: warning: app.txt:1 has 81 words (limit 80)"*) ;; *) fail "$name: falta aviso inline stderr: [$err]" ;; esac
case "$err" in *"th-review: warning: summary has 351 words (limit 350)"*) ;; *) fail "$name: falta aviso summary stderr: [$err]" ;; esac
printf '%s' "$out" | jq -e '.warnings == ["app.txt:1 has 81 words (limit 80)", "summary has 351 words (limit 350)"]' >/dev/null || fail "$name: warnings JSON=[$out]"

run_review "$PR_CODE" publish
[ "$rc" = 0 ] || fail "$name: texto: exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name: sin --json escribió stdout: [$out]"
case "$err" in *"th-review: warning: app.txt:1 has 81 words (limit 80)"*) ;; *) fail "$name: texto sin aviso inline: [$err]" ;; esac
case "$err" in *"th-review: warning: summary has 351 words (limit 350)"*) ;; *) fail "$name: texto sin aviso summary: [$err]" ;; esac
pass "$name"

name="sin cambios respecto al borrador devuelve changes vacío, confirm false y dry-run no llama a gh api"
setup_pr_worktree 14
printf 'l1\nl2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nHallazgo.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup draft: [$err]"

jq -n --arg oid "$(git -C "$PR_CODE" rev-parse HEAD)" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls" "$TMP/gh.api.stdin"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: --json: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: --json escribió stderr inesperado: [$err]"
printf '%s' "$out" | jq -e '
  .event == "COMMENT"
  and .pending == false
  and .comments == 1
  and .changes == []
  and .head_changed == false
  and .confirm == false
  and .warnings == []
  and (keys | sort == ["changes","comments","confirm","event","head_changed","pending","warnings"])
' >/dev/null || fail "$name: JSON inesperado: [$out]"
grep -q '^pr view 14 ' "$TMP/gh.calls" || fail "$name: no llamó a gh pr view: [$(cat "$TMP/gh.calls")]"
! grep -q '^api ' "$TMP/gh.calls" || fail "$name: dry-run llamó a gh api: [$(cat "$TMP/gh.calls")]"
[ ! -e "$TMP/gh.api.stdin" ] || fail "$name: dry-run escribió stdin de gh api"

# Dry-run sin --json muestra plan por stderr y tampoco llama a gh api
rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish
[ "$rc" = 0 ] || fail "$name: texto: exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name: texto escribió stdout: [$out]"
case "$err" in *"th-review:"*"COMMENT"*"confirm:"*"false"*) ;; *) fail "$name: stderr inesperado: [$err]" ;; esac
! grep -q '^api ' "$TMP/gh.calls" || fail "$name: dry-run texto llamó a gh api: [$(cat "$TMP/gh.calls")]"
pass "$name"

name="changes incluye texto anterior y nuevo (added, removed, edited, event, summary) y cambiar solo event/summary o <=30% deja confirm en false"
setup_pr_worktree 15
mkdir -p "$PR_CODE/src"
for i in $(seq 1 12); do printf 'v1-%d\n' "$i"; done > "$PR_CODE/src/auth.ts"
git -C "$PR_CODE" add src/auth.ts
git -C "$PR_CODE" commit -q -m "add auth"

{
  printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n'
  for i in $(seq 1 7); do
    printf '### src/auth.ts:%d\n\nOrig %d.\n\n' "$i" "$i"
  done
  printf '### src/auth.ts:8-9\n\nOrig rango.\n\n'
  printf '### src/auth.ts:10\n\nOrig 10.\n\n'
  printf '### src/auth.ts:11\n\nOrig 11.\n\n'
  printf '## Summary\n\nResumen inicial.\n'
} > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup draft: [$err]"

jq -n --arg oid "$(git -C "$PR_CODE" rev-parse HEAD)" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls"

# 1) Cambiar solo event y summary no activa confirm
{
  printf -- '---\nevent: APPROVE\n---\n\n## Inline\n\n'
  for i in $(seq 1 7); do
    printf '### src/auth.ts:%d\n\nOrig %d.\n\n' "$i" "$i"
  done
  printf '### src/auth.ts:8-9\n\nOrig rango.\n\n'
  printf '### src/auth.ts:10\n\nOrig 10.\n\n'
  printf '### src/auth.ts:11\n\nOrig 11.\n\n'
  printf '## Summary\n\nResumen distinto.\n'
} > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: solo event/summary: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '
  .confirm == false
  and .changes == [
    {kind: "event", key: null, before: "COMMENT", after: "APPROVE"},
    {kind: "summary", key: null, before: "Resumen inicial.", after: "Resumen distinto."}
  ]
' >/dev/null || fail "$name: solo event/summary JSON=[$out]"

# 2) 1 removed + 1 edited (rango) + 1 added sobre 10 comentarios (=30%, no >30%) + event + summary -> confirm false
{
  printf -- '---\nevent: REQUEST_CHANGES\n---\n\n## Inline\n\n'
  for i in $(seq 2 7); do
    printf '### src/auth.ts:%d\n\nOrig %d.\n\n' "$i" "$i"
  done
  printf '### src/auth.ts:8-9\n\nEditado rango.\n\n'
  printf '### src/auth.ts:10\n\nOrig 10.\n\n'
  printf '### src/auth.ts:11\n\nOrig 11.\n\n'
  printf '### src/auth.ts:12\n\nNuevo 12.\n\n'
  printf '## Summary\n\nResumen final.\n'
} > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: <=30%: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '
  .confirm == false
  and (.changes | any(. == {kind: "edited", key: "src/auth.ts:8-9", before: "Orig rango.", after: "Editado rango."}))
  and (.changes | any(. == {kind: "added", key: "src/auth.ts:12", before: null, after: "Nuevo 12."}))
  and (.changes | any(. == {kind: "removed", key: "src/auth.ts:1", before: "Orig 1.", after: null}))
  and (.changes | any(. == {kind: "event", key: null, before: "COMMENT", after: "REQUEST_CHANGES"}))
  and (.changes | any(. == {kind: "summary", key: null, before: "Resumen inicial.", after: "Resumen final."}))
  and (.changes | length == 5)
' >/dev/null || fail "$name: <=30% JSON=[$out]"
pass "$name"

name="más de 30% de comentarios cambiados activa confirm true"
# Caso 1: 4 de 10 comentarios cambiados en PR 15 (2 edited, 1 removed, 1 added -> 40% > 30%)
{
  printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n'
  for i in $(seq 2 6); do
    printf '### src/auth.ts:%d\n\nOrig %d.\n\n' "$i" "$i"
  done
  printf '### src/auth.ts:7\n\nEditado 7.\n\n'
  printf '### src/auth.ts:8-9\n\nEditado rango.\n\n'
  printf '### src/auth.ts:10\n\nOrig 10.\n\n'
  printf '### src/auth.ts:11\n\nOrig 11.\n\n'
  printf '### src/auth.ts:12\n\nNuevo 12.\n\n'
  printf '## Summary\n\nResumen inicial.\n'
} > "$PR_DIR/comments.md"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: 4/10: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.head_changed == false and .confirm == true' >/dev/null || fail "$name: 4/10 JSON=[$out]"

# Caso 2: borrador con 0 comentarios y 1 comentario añadido (1/max(0,1) = 1 > 0.3)
setup_pr_worktree 16
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: APPROVE\n---\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 16: [$err]"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nNuevo.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
jq -n --arg oid "$(git -C "$PR_CODE" rev-parse HEAD)" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: 0->1: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.head_changed == false and .confirm == true' >/dev/null || fail "$name: 0->1 JSON=[$out]"
pass "$name"

name="head_changed (headRefOid distinto de HEAD) activa confirm true"
setup_pr_worktree 17
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBien.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 17: [$err]"
jq -n '{headRefOid: "0123456789abcdef0123456789abcdef01234567", state: "OPEN"}' > "$TMP/gh.pr_view.json"
run_review "$PR_CODE" publish --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.changes == [] and .head_changed == true and .confirm == true' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="PR no OPEN (MERGED o CLOSED) activa confirm true"
head17="$(git -C "$PR_CODE" rev-parse HEAD)"
for st in MERGED CLOSED; do
  jq -n --arg oid "$head17" --arg st "$st" '{headRefOid: $oid, state: $st}' > "$TMP/gh.pr_view.json"
  run_review "$PR_CODE" publish --json
  [ "$rc" = 0 ] || fail "$name: $st: exit=$rc: [$err]"
  printf '%s' "$out" | jq -e '.changes == [] and .head_changed == false and .confirm == true' >/dev/null || fail "$name: $st JSON=[$out]"
done
pass "$name"

name="publish --yes envía un solo payload válido a gh api (commit_id, event, body y comments con line/side y start_line/start_side), actualiza state.json, imprime URL en stderr y un segundo intento sale con 4"
setup_pr_worktree 18
mkdir -p "$PR_CODE/src"
for i in $(seq 1 8); do printf 'const x%d = %d;\n' "$i" "$i"; done > "$PR_CODE/src/auth.ts"
git -C "$PR_CODE" add src/auth.ts
git -C "$PR_CODE" commit -q -m "add auth"
head18="$(git -C "$PR_CODE" rev-parse HEAD)"

cat > "$PR_DIR/comments.md" <<'EOF'
---
event: REQUEST_CHANGES
---

## Inline

### src/auth.ts:2

Uno.

### src/auth.ts:4-6

Rango.

## Summary

Resumen final.
EOF
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 18: [$err]"

jq -n --arg oid "$head18" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/18#pullrequestreview-101"}' > "$TMP/gh.api.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls" "$TMP/gh.api.stdin"

run_review "$PR_CODE" publish --yes --json
[ "$rc" = 0 ] || fail "$name: --yes --json: exit=$rc: [$err]"
case "$err" in *"https://github.com/acme/demo/pull/18#pullrequestreview-101"*) ;; *) fail "$name: falta URL en stderr: [$err]" ;; esac
printf '%s' "$out" | jq -e '
  .event == "REQUEST_CHANGES"
  and .pending == false
  and .comments == 2
  and .review_url == "https://github.com/acme/demo/pull/18#pullrequestreview-101"
  and (keys | sort == ["changes","comments","confirm","event","head_changed","pending","review_url","warnings"])
' >/dev/null || fail "$name: JSON=[$out]"

grep -q '^pr view 18 --repo acme/demo ' "$TMP/gh.calls" || fail "$name: pr view args=[$(cat "$TMP/gh.calls")]"
[ "$(grep -c '^api ' "$TMP/gh.calls")" = 1 ] || fail "$name: gh api llamadas=$(grep -c '^api ' "$TMP/gh.calls"): [$(cat "$TMP/gh.calls")]"
grep -q '^api -X POST repos/acme/demo/pulls/18/reviews --input -$' "$TMP/gh.calls" || fail "$name: gh api args=[$(cat "$TMP/gh.calls")]"

jq -e --arg cid "$head18" '
  .commit_id == $cid
  and .event == "REQUEST_CHANGES"
  and .body == "Resumen final."
  and (.comments == [
    {path: "src/auth.ts", body: "Uno.", line: 2, side: "RIGHT"},
    {path: "src/auth.ts", body: "Rango.", line: 6, side: "RIGHT", start_line: 4, start_side: "RIGHT"}
  ])
' "$TMP/gh.api.stdin" >/dev/null || fail "$name: payload=[$(cat "$TMP/gh.api.stdin")]"

jq -e '
  .current.event == "REQUEST_CHANGES"
  and .current.published == true
  and .current.review_url == "https://github.com/acme/demo/pull/18#pullrequestreview-101"
' "$PR_DIR/state.json" >/dev/null || fail "$name: state.json=[$(cat "$PR_DIR/state.json")]"

# Segundo intento sale con 4 sin llamar a gh
rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: segundo intento: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/18#pullrequestreview-101; run th-review start for a new revision" ] || fail "$name: segundo intento: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: segundo intento llamó a gh"

# APPROVE sin ## Summary omite body del payload y sin --json imprime URL en stderr
setup_pr_worktree 19
printf 'ok\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "ok"
head19="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: APPROVE\n---\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 19: [$err]"
jq -n --arg oid "$head19" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/19#pullrequestreview-102"}' > "$TMP/gh.api.json"
rm -f "$TMP/gh.calls" "$TMP/gh.api.stdin"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: APPROVE --yes: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: APPROVE sin --json escribió stdout: [$out]"
case "$err" in *"https://github.com/acme/demo/pull/19#pullrequestreview-102"*) ;; *) fail "$name: APPROVE falta URL en stderr: [$err]" ;; esac
jq -e --arg cid "$head19" '
  .commit_id == $cid
  and .event == "APPROVE"
  and (has("body") | not)
  and .comments == []
' "$TMP/gh.api.stdin" >/dev/null || fail "$name: APPROVE payload=[$(cat "$TMP/gh.api.stdin")]"
pass "$name"

name="publish --pending --yes envía payload sin event, guarda event null y published false con review_url en state.json y bloquea un segundo intento con 4"
setup_pr_worktree 20
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
head20="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: REQUEST_CHANGES\n---\n\n## Inline\n\n### app.txt:1\n\nRevisar.\n\n## Summary\n\nPendiente.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 20: [$err]"

jq -n --arg oid "$head20" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/20#pullrequestreview-202"}' > "$TMP/gh.api.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls" "$TMP/gh.api.stdin"

# Dry-run --pending --json ya refleja event: null y no llama a gh api
run_review "$PR_CODE" publish --pending --json
[ "$rc" = 0 ] || fail "$name: dry-run: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.event == null and .pending == true' >/dev/null || fail "$name: dry-run JSON=[$out]"
! grep -q '^api ' "$TMP/gh.calls" || fail "$name: dry-run llamó a gh api"

rm -f "$TMP/gh.calls" "$TMP/gh.api.stdin"
run_review "$PR_CODE" publish --pending --yes --json
[ "$rc" = 0 ] || fail "$name: --pending --yes: exit=$rc: [$err]"
case "$err" in *"https://github.com/acme/demo/pull/20#pullrequestreview-202"*) ;; *) fail "$name: falta URL en stderr: [$err]" ;; esac
printf '%s' "$out" | jq -e '
  .event == null
  and .pending == true
  and .review_url == "https://github.com/acme/demo/pull/20#pullrequestreview-202"
' >/dev/null || fail "$name: JSON=[$out]"

jq -e --arg cid "$head20" '
  .commit_id == $cid
  and (has("event") | not)
  and .body == "Pendiente."
  and (.comments == [{path: "app.txt", body: "Revisar.", line: 1, side: "RIGHT"}])
' "$TMP/gh.api.stdin" >/dev/null || fail "$name: payload=[$(cat "$TMP/gh.api.stdin")]"

jq -e '
  .current.event == null
  and .current.published == false
  and .current.review_url == "https://github.com/acme/demo/pull/20#pullrequestreview-202"
' "$PR_DIR/state.json" >/dev/null || fail "$name: state.json=[$(cat "$PR_DIR/state.json")]"

rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: segundo intento: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/20#pullrequestreview-202; run th-review start for a new revision" ] || fail "$name: segundo intento: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: segundo intento llamó a gh"
pass "$name"

name="error de gh pr view o rechazo de gh api (422) sale con 4 con el mensaje de GitHub y deja state.json intacto"
setup_pr_worktree 21
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
head21="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nLGTM.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 21: [$err]"
cp "$PR_DIR/state.json" "$TMP/st21.orig"

# 1) Fallo de gh pr view
printf 'gh: HTTP 404: Could not resolve to a PullRequest\n' > "$TMP/gh.pr_view.err"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: pr view error: exit=$rc, esperado 4: [$err]"
case "$err" in *"Could not resolve to a PullRequest"*) ;; *) fail "$name: pr view msg=[$err]" ;; esac
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json tras error de pr view"
rm -f "$TMP/gh.pr_view.err"

# 2) Rechazo 422 de gh api (stderr con estado, stdout con JSON de GitHub)
jq -n --arg oid "$head21" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
printf 'gh: Unprocessable Entity (HTTP 422)\n' > "$TMP/gh.api.err"
printf '{"message":"Unprocessable Entity","errors":["Can not approve your own pull request"]}\n' > "$TMP/gh.api.err_out"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: 422: exit=$rc, esperado 4: [$err]"
case "$err" in *"422"*"Can not approve your own pull request"*) ;; *) fail "$name: 422 msg=[$err]" ;; esac
[ -z "$out" ] || fail "$name: 422 escribió stdout: [$out]"
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json tras 422"

# 2b) Rechazo 422 con objetos {message} en errors
printf '{"message":"Validation Failed","errors":[{"message":"Line could not be resolved"}]}\n' > "$TMP/gh.api.err_out"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: 422 objeto: exit=$rc, esperado 4: [$err]"
case "$err" in *"422"*"Validation Failed"*"Line could not be resolved"*) ;; *) fail "$name: 422 objeto msg=[$err]" ;; esac
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json tras 422 objeto"
rm -f "$TMP/gh.api.err" "$TMP/gh.api.err_out"
pass "$name"

name="422 por review pendiente previa sale con 4, pide enviarla o borrarla en GitHub y deja state.json intacto"
jq -n --arg oid "$head21" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
printf 'gh: Unprocessable Entity (HTTP 422)\n' > "$TMP/gh.api.err"
printf '{"message":"Unprocessable Entity","errors":["User can only have one pending review per pull request"]}\n' > "$TMP/gh.api.err_out"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in *"you already have a pending review on this PR"*) ;; *) fail "$name: falta guía pending: [$err]" ;; esac
case "$err" in *"submit or delete it on GitHub"*) ;; *) fail "$name: falta submit/delete: [$err]" ;; esac
case "$err" in *"one pending review per pull request"*) ;; *) fail "$name: falta texto GitHub: [$err]" ;; esac
[ -z "$out" ] || fail "$name: escribió stdout: [$out]"
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json"
rm -f "$TMP/gh.api.err" "$TMP/gh.api.err_out"
pass "$name"

name="422 por aprobar o pedir cambios en un PR propio sale con 4 y pide event: COMMENT"
jq -n --arg oid "$head21" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
printf 'gh: Unprocessable Entity (HTTP 422)\n' > "$TMP/gh.api.err"
for gh_txt in \
  "Review Can not approve your own pull request" \
  "Review Can not request changes on your own pull request"; do
  jq -n --arg t "$gh_txt" '{message: "Unprocessable Entity", errors: [$t]}' > "$TMP/gh.api.err_out"
  run_review "$PR_CODE" publish --yes
  [ "$rc" = 4 ] || fail "$name ($gh_txt): exit=$rc, esperado 4: [$err]"
  case "$err" in *"you cannot approve or request changes on your own PR"*"event: COMMENT"*) ;; *) fail "$name ($gh_txt): falta guía: [$err]" ;; esac
  case "$err" in *"$gh_txt"*) ;; *) fail "$name ($gh_txt): falta texto GitHub: [$err]" ;; esac
  [ -z "$out" ] || fail "$name ($gh_txt): escribió stdout: [$out]"
  cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name ($gh_txt): modificó state.json"
done
rm -f "$TMP/gh.api.err" "$TMP/gh.api.err_out"
pass "$name"

name="422 desconocido con el head del PR movido añade los heads viejo y nuevo al mensaje de GitHub"
new_head21="fedcba9876543210fedcba9876543210fedcba98"
jq -n --arg oid "$new_head21" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
printf 'gh: Unprocessable Entity (HTTP 422)\n' > "$TMP/gh.api.err"
printf '{"message":"Validation Failed","errors":[{"message":"Line could not be resolved"}]}\n' > "$TMP/gh.api.err_out"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name (movido): exit=$rc, esperado 4: [$err]"
case "$err" in *"Line could not be resolved"*"PR head moved since the draft: $head21 -> $new_head21"*) ;; *) fail "$name (movido): msg=[$err]" ;; esac
[ -z "$out" ] || fail "$name (movido): escribió stdout: [$out]"
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name (movido): modificó state.json"

jq -n --arg oid "$head21" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name (sin mover): exit=$rc, esperado 4: [$err]"
case "$err" in *"Line could not be resolved"*) ;; *) fail "$name (sin mover): falta texto GitHub: [$err]" ;; esac
case "$err" in *"PR head moved"*) fail "$name (sin mover): incluyó PR head moved: [$err]" ;; *) ;; esac
[ -z "$out" ] || fail "$name (sin mover): escribió stdout: [$out]"
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name (sin mover): modificó state.json"
rm -f "$TMP/gh.api.err" "$TMP/gh.api.err_out"
pass "$name"

name="si gh api responde éxito pero falla leer html_url o escribir state.json sale con 1 avisando que la review se publicó"
# 1) Respuesta de gh api sin html_url
printf '{}\n' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 1 ] || fail "$name: sin html_url: exit=$rc, esperado 1: [$err]"
[ "$err" = "th-review: review was posted (unknown url) but state.json was not updated; check GitHub before retrying" ] || fail "$name: sin html_url msg=[$err]"
cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json sin html_url"

# 2) Fallo al escribir state.json (directorio sin permiso de escritura)
if [ "$(id -u)" != 0 ]; then
  url21="https://github.com/acme/demo/pull/21#pullrequestreview-303"
  jq -n --arg u "$url21" '{html_url: $u}' > "$TMP/gh.api.json"
  chmod 555 "$PR_DIR"
  run_review "$PR_CODE" publish --yes
  chmod 755 "$PR_DIR"
  [ "$rc" = 1 ] || fail "$name: fallo escritura state.json: exit=$rc, esperado 1: [$err]"
  case "$err" in *"th-review: review was posted ($url21) but state.json was not updated; check GitHub before retrying"*) ;; *) fail "$name: fallo escritura state.json msg=[$err]" ;; esac
  cmp -s "$TMP/st21.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json tras fallo de escritura"
fi
pass "$name"

name="comments.draft.md corrompido a mano en publish sale con 4 indicando comments.draft.md:<línea>"
setup_pr_worktree 22
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 22: [$err]"
printf -- '---\nevent: MERGE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.draft.md"
rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.draft.md:2: invalid event 'MERGE' (expected COMMENT, APPROVE, or REQUEST_CHANGES)" ] || fail "$name: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh tras borrador corrupto"
pass "$name"

name="HEAD de code/ distinto del head_sha del borrador sale con 4 sin llamar a gh"
setup_pr_worktree 23
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBien.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup 23: [$err]"
printf 'otro cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "otro cambio"
cp "$PR_DIR/state.json" "$TMP/st23.orig"
rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: HEAD moved since the draft; run th-review draft again" ] || fail "$name: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh con HEAD movido"
cmp -s "$TMP/st23.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json"
pass "$name"
