#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"

run_review() {
  local dir="$1"
  shift
  rc=0
  out="$(cd "$dir" && "$REVIEW" "$@" 2>"$TMP/review.err")" || rc=$?
  err="$(cat "$TMP/review.err")"
}

# Crea un worktree de PR falso en ~/.worktrees/acme/demo/pr-reviews/pr-<n>/code con rama review/pr-<n>.
# Deja $PR_DIR y $PR_CODE con las rutas creadas, con origin/main apuntando al commit inicial.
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

name="--help y -h en th-review y subcomando draft salen con 0 y muestran Usage"
mkdir -p "$TMP/norepo"
for flag in --help -h; do
  run_review "$TMP/norepo" "$flag"
  [ "$rc" = 0 ] || fail "$name: th-review $flag: exit=$rc, esperado 0: [$err]"
  case "$out" in *Usage:*) ;; *) fail "$name: th-review $flag: falta Usage: [$out]" ;; esac
  [ -z "$err" ] || fail "$name: th-review $flag: stderr no vacío: [$err]"

  run_review "$TMP/norepo" draft "$flag"
  [ "$rc" = 0 ] || fail "$name: th-review draft $flag: exit=$rc, esperado 0: [$err]"
  case "$out" in *Usage:*) ;; *) fail "$name: th-review draft $flag: falta Usage: [$out]" ;; esac
  [ -z "$err" ] || fail "$name: th-review draft $flag: stderr no vacío: [$err]"
done
pass "$name"

expect_usage_error() {
  run_review "$TMP/norepo" "$@"
  [ "$rc" = 2 ] || fail "$name: ($*): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: "*) ;; *) fail "$name: ($*): falta prefijo th-review: [$err]" ;; esac
  [ "$(wc -l < "$TMP/review.err" | tr -d ' ')" = 2 ] || fail "$name: ($*): stderr no tiene 2 líneas: [$err]"
  [ "${err#*$'\n'}" = "$usage_line" ] || fail "$name: ($*): línea de uso inesperada: [$err]"
  [ -z "$out" ] || fail "$name: ($*): stdout no vacío: [$out]"
}
name="un error de uso en draft muestra solo el mensaje y la línea de uso de draft"
usage_line="Usage: th-review draft [--base <branch>] [--json] (see th-review draft --help)"
expect_usage_error draft --bogus
expect_usage_error draft extra
expect_usage_error draft --base
expect_usage_error draft --base ""
expect_usage_error draft --base --json
pass "$name"

name="sin subcomando o con uno desconocido muestra el mensaje y la línea de uso genérica"
usage_line="Usage: th-review <start|draft|publish|test|mutate|restore> ... (see th-review --help)"
expect_usage_error
expect_usage_error bogus
expect_usage_error '[start|draft|publish|test|mutate|restore]'
pass "$name"

name="falta de git o jq en PATH sale con 3"
mkdir -p "$TMP/nogit" "$TMP/nojq"
for tool in env bash jq; do ln -sf "$(command -v "$tool")" "$TMP/nogit/$tool"; done
for tool in env bash git; do ln -sf "$(command -v "$tool")" "$TMP/nojq/$tool"; done
rc=0
err="$(cd "$TMP/norepo" && PATH="$TMP/nogit" "$REVIEW" draft 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name: sin git: exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: git" ] || fail "$name: sin git: mensaje=[$err]"
rc=0
err="$(cd "$TMP/norepo" && PATH="$TMP/nojq" "$REVIEW" draft 2>&1)" || rc=$?
[ "$rc" = 3 ] || fail "$name: sin jq: exit=$rc, esperado 3: [$err]"
[ "$err" = "th-review: missing dependency: jq" ] || fail "$name: sin jq: mensaje=[$err]"
pass "$name"

name="fuera de un worktree de PR (repo normal, worktree normal o rama/ruta con número distinto) sale con 4"
# 1) fuera de cualquier repo
run_review "$TMP/norepo" draft
[ "$rc" = 4 ] || fail "$name: norepo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: norepo: msg=[$err]"
[ -z "$out" ] || fail "$name: norepo: stdout no vacío: [$out]"

# 2) repo principal en main
run_review "$TMP/repo" draft
[ "$rc" = 4 ] || fail "$name: repo main: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: repo main: msg=[$err]"

# 3) worktree normal en rama feat/x
wt_norm="$TMP/wt-normal"
git -C "$TMP/repo" worktree add -q -b feat/x "$wt_norm" main
run_review "$wt_norm" draft
[ "$rc" = 4 ] || fail "$name: worktree normal: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: worktree normal: msg=[$err]"

# 4) ruta pr-reviews/pr-5/code pero en rama distinta (review/pr-6)
setup_pr_worktree 5
git -C "$PR_CODE" checkout -q -b review/pr-6
run_review "$PR_CODE" draft
[ "$rc" = 4 ] || fail "$name: rama distinta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: rama distinta: msg=[$err]"

# 5) rama review/pr-7 pero en ruta normal (no pr-reviews/pr-7/code)
wt_wrong_path="$TMP/wt-wrong-path"
git -C "$PR_REPO" worktree add -q -b review/pr-7 "$wt_wrong_path" main
run_review "$wt_wrong_path" draft
[ "$rc" = 4 ] || fail "$name: ruta incorrecta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: ruta incorrecta: msg=[$err]"
pass "$name"

name="sin comments.md sale con 4"
setup_pr_worktree 10
run_review "$PR_CODE" draft
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md not found" ] || fail "$name: msg=[$err]"
[ -z "$out" ] || fail "$name: stdout no vacío: [$out]"
pass "$name"

name="formato válido con CRLF, comentario con suggestion, rango dentro de un hunk y ##/### dentro de bloques de código y suggestion genera comments.draft.md, state.json y JSON válido con exit 0"
setup_pr_worktree 11
mkdir -p "$PR_CODE/src"
for i in $(seq 1 20); do
  printf 'const line_%d = %d;\n' "$i" "$i"
done > "$PR_CODE/src/auth.ts"
git -C "$PR_CODE" add src/auth.ts
git -C "$PR_CODE" commit -q -m "add auth"
head_sha="$(git -C "$PR_CODE" rev-parse HEAD)"
base_sha="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"

# Escribir comments.md con CRLF
awk 'BEGIN { ORS="\r\n" } { print }' > "$PR_DIR/comments.md" <<'EOF'
---
event: REQUEST_CHANGES   # bloqueo hasta corregir
---

## Inline

### src/auth.ts:3

Token vencido debe fallar.

```suggestion
if (token.expiresAt <= now) return false;
## encabezado dentro de suggestion
### otro:999
```

### src/auth.ts:8-12

Rango con ejemplo de código.

```ts
## encabezado en bloque de código
### src/auth.ts:999
const ok = true;
```

## Summary

Revisar la validación de expiración antes de mergear.
EOF

run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: stderr inesperado: [$err]"
printf '%s' "$out" | jq -e \
  --arg draft "$PR_DIR/comments.draft.md" \
  '.event == "REQUEST_CHANGES" and .comments == 2 and .draft == $draft and .revision == 1 and .warnings == [] and (keys | sort == ["comments","draft","event","revision","warnings"])' \
  >/dev/null || fail "$name: JSON inesperado: [$out]"
cmp -s "$PR_DIR/comments.md" "$PR_DIR/comments.draft.md" || fail "$name: comments.draft.md no coincide con comments.md"
[ -f "$PR_DIR/state.json" ] || fail "$name: no se creó state.json"
jq -e \
  --arg repo "acme/demo" \
  --arg head "$head_sha" \
  --arg base_sha "$base_sha" \
  '.pr == 11 and .repo == $repo and .base == "main" and .history == [] and
   .current.revision == 1 and .current.head_sha == $head and .current.base_sha == $base_sha and
   (.current.date | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")) and
   .current.event == null and .current.published == false and .current.review_url == null' \
  "$PR_DIR/state.json" >/dev/null || fail "$name: state.json inesperado: [$(cat "$PR_DIR/state.json")]"
pass "$name"

name="front-matter ausente, sin cierre o con otra clave sale con 4 indicando th-review: comments.md:<línea>"
setup_pr_worktree 12
printf '## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: ausente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:1: missing front-matter" ] || fail "$name: ausente: msg=[$err]"

printf -- '---\nevent: APPROVE\n\n## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: sin cierre: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:4: unterminated front-matter" ] || fail "$name: sin cierre: msg=[$err]"

printf -- '---\nevent: APPROVE\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: sin cierre EOF: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:2: unterminated front-matter" ] || fail "$name: sin cierre EOF: msg=[$err]"

printf -- '---\nevent: COMMENT\nrepo: acme/demo\n---\n\n## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: otra clave: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:3: unknown front-matter key 'repo' (only 'event' is allowed)" ] || fail "$name: otra clave: msg=[$err]"

printf -- '---\n---\n\n## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: sin event: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:2: missing 'event' in front-matter" ] || fail "$name: sin event: msg=[$err]"

{ [ ! -e "$PR_DIR/state.json" ] && [ ! -e "$PR_DIR/comments.draft.md" ]; } || fail "$name: escribió archivos en error"
pass "$name"

name="event inválido (ni COMMENT, APPROVE ni REQUEST_CHANGES) sale con 4 indicando línea; comentarios tras # en event se toleran"
printf -- '---\nevent: MERGE\n---\n\n## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: event inválido: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:2: invalid event 'MERGE' (expected COMMENT, APPROVE, or REQUEST_CHANGES)" ] || fail "$name: msg=[$err]"

printf -- '---\nevent: COMMENT   # comentario al margen\n---\n\n## Summary\n\nTexto.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: event COMMENT con #: exit=$rc, esperado 0: [$err]"
[ "$(printf '%s' "$out" | jq -r '.event')" = "COMMENT" ] || fail "$name: event=[$out]"
pass "$name"

name="### fuera de ## Inline o sección ## desconocida sale con 4 indicando línea"
setup_pr_worktree 13
printf -- '---\nevent: COMMENT\n---\n\n### app.txt:1\n\nComentario huérfano.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: ### antes de ## Inline: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:5: comment header '###' outside '## Inline'" ] || fail "$name: msg=[$err]"

printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nResumen.\n\n### app.txt:1\n\nComentario en Summary.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: ### dentro de ## Summary: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:9: comment header '###' outside '## Inline'" ] || fail "$name: msg=[$err]"

printf -- '---\nevent: COMMENT\n---\n\n## Notas\n\nAlgo.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: ## desconocido: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:5: unknown section '## Notas' (only '## Inline' and '## Summary' are allowed)" ] || fail "$name: msg=[$err]"
pass "$name"

name="comentario sin cuerpo (vacío o seguido directo por ###/##) sale con 4 indicando línea"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n### app.txt:2\n\nSegundo.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: seguido por ###: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:7: comment has no body" ] || fail "$name: seguido por ###: msg=[$err]"

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\n   \n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: seguido por ##: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:7: comment has no body" ] || fail "$name: seguido por ##: msg=[$err]"

printf -- '---\nevent: APPROVE\n---\n\n## Inline\n\n### app.txt:1\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: al final del archivo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:7: comment has no body" ] || fail "$name: al final: msg=[$err]"
pass "$name"

name="falta ## Summary o Summary vacío con COMMENT o REQUEST_CHANGES sale con 4; con APPROVE sin ## Summary sale con 0"
setup_pr_worktree 14
for ev in COMMENT REQUEST_CHANGES; do
  printf -- '---\nevent: %s\n---\n\n## Inline\n' "$ev" > "$PR_DIR/comments.md"
  run_review "$PR_CODE" draft --base main
  [ "$rc" = 4 ] || fail "$name: $ev sin Summary: exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: comments.md:5: '## Summary' is required for $ev" ] || fail "$name: $ev sin Summary: msg=[$err]"

  printf -- '---\nevent: %s\n---\n\n## Summary\n\n   \n' "$ev" > "$PR_DIR/comments.md"
  run_review "$PR_CODE" draft --base main
  [ "$rc" = 4 ] || fail "$name: $ev Summary vacío: exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-review: comments.md:5: '## Summary' is required for $ev" ] || fail "$name: $ev Summary vacío: msg=[$err]"
done

printf -- '---\nevent: APPROVE\n---\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: APPROVE sin Summary: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.event == "APPROVE" and .comments == 0' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="comentario en línea de contexto dentro del hunk sale con 0; a más de 3 líneas, en archivo solo borrado o no tocado sale con 4"
setup_pr_worktree 15
mkdir -p "$PR_REPO/src"
for i in $(seq 1 20); do printf 'l%d\n' "$i"; done > "$PR_REPO/src/file.ts"
printf 'd1\nd2\n' > "$PR_REPO/src/del.ts"
git -C "$PR_REPO" add src/file.ts src/del.ts
git -C "$PR_REPO" commit -q -m "add files"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{
  for i in $(seq 1 9); do printf 'l%d\n' "$i"; done
  printf 'l10-mod\n'
  for i in $(seq 11 20); do printf 'l%d\n' "$i"; done
} > "$PR_CODE/src/file.ts"
git -C "$PR_CODE" rm -q src/del.ts
git -C "$PR_CODE" add src/file.ts
git -C "$PR_CODE" commit -q -m "change l10 and remove del.ts"

# Línea 6 (a 4 líneas del cambio en 10) fuera del hunk -U3 (7..13)
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/file.ts:6\n\nFuera.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: línea 6: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/file.ts:6 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Línea 14 (a 4 líneas después del cambio en 10) fuera del hunk -U3
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/file.ts:14\n\nFuera.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: línea 14: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/file.ts:14 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Archivo no tocado en el diff
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nOtro archivo.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: otro archivo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: app.txt:1 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Archivo eliminado por completo (sin lado nuevo)
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/del.ts:1\n\nBorrado.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: archivo borrado: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/del.ts:1 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Líneas de contexto dentro del hunk -U3 (7 y 13) salen con 0
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/file.ts:7\n\nContexto antes.\n\n### src/file.ts:13\n\nContexto después.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: contexto válido: exit=$rc, esperado 0: [$err]"
pass "$name"

name="rango que abarca dos cambios cercanos (<=6 líneas) sale con 0; rango fuera del hunk o que cruza hunks lejanos sale con 4"
setup_pr_worktree 16
mkdir -p "$PR_REPO/src"
for i in $(seq 1 22); do printf 'a%d\n' "$i"; done > "$PR_REPO/src/multi.ts"
git -C "$PR_REPO" add src/multi.ts
git -C "$PR_REPO" commit -q -m "add multi"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{
  printf 'a1\na2-x\na3\na4\na5\na6\na7-x\n'
  for i in $(seq 8 17); do printf 'a%d\n' "$i"; done
  printf 'a18-x\n'
  for i in $(seq 19 22); do printf 'a%d\n' "$i"; done
} > "$PR_CODE/src/multi.ts"
git -C "$PR_CODE" add src/multi.ts
git -C "$PR_CODE" commit -q -m "near changes and distant hunk"

# Rango que sale del hunk 1 (1..10) llegando hasta la línea 11
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/multi.ts:1-11\n\nSale.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: rango fuera: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/multi.ts:1-11 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Rango que cruza hunk 1 (1..10) y hunk 2 (15..21)
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/multi.ts:7-18\n\nCruza.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: rango cruza hunks: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/multi.ts:7-18 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"

# Rango que abarca dos cambios cercanos (2 y 7, separados por 4 líneas) dentro de un mismo hunk con -U3
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/multi.ts:2-7\n\nVálido.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: rango cercano válido: exit=$rc, esperado 0: [$err]"
pass "$name"

name="clave duplicada en ### (<ruta>:<línea> o <ruta>:<inicio>-<fin>) sale con 4 indicando la línea del segundo"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/multi.ts:2\n\nPrimero.\n\n### src/multi.ts:2\n\nSegundo.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: línea duplicada: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:11: duplicate comment for src/multi.ts:2; merge them" ] || fail "$name: línea duplicada: msg=[$err]"

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/multi.ts:2-7\n\nPrimero.\n\n### src/multi.ts:2-7\n\nSegundo.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: rango duplicado: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:11: duplicate comment for src/multi.ts:2-7; merge them" ] || fail "$name: rango duplicado: msg=[$err]"
pass "$name"

name="comentario >80 palabras y Summary >350 palabras salen con 0, avisan por stderr e incluyen warnings en --json"
setup_pr_worktree 17
printf 'nuevo\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
w80="$(awk 'BEGIN { for (i = 1; i <= 80; i++) printf "%s", (i == 1 ? "p" : " p") }')"
w81="$w80 extra"
w350="$(awk 'BEGIN { for (i = 1; i <= 350; i++) printf "%s", (i == 1 ? "s" : " s") }')"
w351="$w350 extra"

# En el límite exacto (80 y 350): sin avisos
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\n%s\n\n## Summary\n\n%s\n' "$w80" "$w350" > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: límite exacto: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: límite exacto avisó en stderr: [$err]"
printf '%s' "$out" | jq -e '.warnings == []' >/dev/null || fail "$name: límite exacto warnings=[$out]"

# Por encima del límite (81, rango 81 y 351): avisa con --json y sin --json
printf 'l1\nl2\nl3\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "add lines for range"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\n%s\n\n### app.txt:2-3\n\n%s\n\n## Summary\n\n%s\n' "$w81" "$w81" "$w351" > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: exceso --json: exit=$rc: [$err]"
case "$err" in *"th-review: warning: app.txt:1 has 81 words (limit 80)"*) ;; *) fail "$name: falta aviso inline: [$err]" ;; esac
case "$err" in *"th-review: warning: app.txt:2-3 has 81 words (limit 80)"*) ;; *) fail "$name: falta aviso rango: [$err]" ;; esac
case "$err" in *"th-review: warning: summary has 351 words (limit 350)"*) ;; *) fail "$name: falta aviso summary: [$err]" ;; esac
printf '%s' "$out" | jq -e '.warnings == ["app.txt:1 has 81 words (limit 80)", "app.txt:2-3 has 81 words (limit 80)", "summary has 351 words (limit 350)"]' >/dev/null || fail "$name: warnings JSON=[$out]"

run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: exceso texto: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: sin --json escribió a stdout: [$out]"
case "$err" in *"th-review: warning: app.txt:1 has 81 words (limit 80)"*"th-review: warning: app.txt:2-3 has 81 words (limit 80)"*"th-review: warning: summary has 351 words (limit 350)"*"th-review: draft saved (2 comments, COMMENT, revision 1)"*) ;; *) fail "$name: stderr sin --json=[$err]" ;; esac
pass "$name"

name="re-ejecutar draft actualiza state.json (con base distinta/misma) y reemplaza comments.draft.md manteniendo revision 1"
setup_pr_worktree 18
printf 'v1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "v1"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBorrador 1.\n\n## Summary\n\nResumen 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: primera ejecución: [$err]"

# Avanzar release en origin (mismo árbol que main inicial) y añadir commit en el PR
git -C "$PR_CODE" update-ref refs/remotes/origin/release refs/remotes/origin/main
release_sha="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/release)"
printf 'v2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "v2"
head2="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: REQUEST_CHANGES\n---\n\n## Inline\n\n### app.txt:1\n\nBorrador 2.\n\n## Summary\n\nResumen 2.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base release --json
[ "$rc" = 0 ] || fail "$name: segunda ejecución: [$err]"
printf '%s' "$out" | jq -e '.event == "REQUEST_CHANGES" and .revision == 1' >/dev/null || fail "$name: JSON=[$out]"
cmp -s "$PR_DIR/comments.md" "$PR_DIR/comments.draft.md" || fail "$name: comments.draft.md no se reemplazó"
jq -e \
  --arg head "$head2" \
  --arg bsha "$release_sha" \
  '.base == "release" and .current.revision == 1 and .current.head_sha == $head and .current.base_sha == $bsha and .current.published == false and .current.review_url == null and .history == []' \
  "$PR_DIR/state.json" >/dev/null || fail "$name: state.json=[$(cat "$PR_DIR/state.json")]"
pass "$name"

name="state.json inválido (JSON roto o falta campo requerido) sale con 4 sin sobrescribir nada"
cp "$PR_DIR/comments.draft.md" "$TMP/draft18.orig"
printf '{roto' > "$PR_DIR/state.json"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nCambio.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base release
[ "$rc" = 4 ] || fail "$name: JSON roto: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: JSON roto: msg=[$err]"
[ "$(cat "$PR_DIR/state.json")" = '{roto' ] || fail "$name: sobrescribió state.json roto"
cmp -s "$TMP/draft18.orig" "$PR_DIR/comments.draft.md" || fail "$name: sobrescribió comments.draft.md"

printf '{"pr":18,"repo":"acme/demo","base":"release","current":{"revision":1},"history":[]}\n' > "$PR_DIR/state.json"
run_review "$PR_CODE" draft --base release
[ "$rc" = 4 ] || fail "$name: falta campo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: falta campo: msg=[$err]"
cmp -s "$TMP/draft18.orig" "$PR_DIR/comments.draft.md" || fail "$name: sobrescribió comments.draft.md con campo faltante"
pass "$name"

name="revisión ya publicada (published: true) o pendiente en GitHub (published: false con review_url) sale con 4 sin modificar state.json ni comments.draft.md"
setup_pr_worktree 19
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nInicial.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft inicial: [$err]"

# 1) Ya publicada (published: true)
jq '.current.event = "APPROVE" | .current.published = true | .current.review_url = "https://github.com/acme/demo/pull/19#pullrequestreview-1"' "$PR_DIR/state.json" > "$TMP/st19.json"
mv "$TMP/st19.json" "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st19.pub"
cp "$PR_DIR/comments.draft.md" "$TMP/draft19.orig"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nEditado.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: publicada: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/19#pullrequestreview-1; run th-review start for a new revision" ] || fail "$name: publicada: msg=[$err]"
cmp -s "$TMP/st19.pub" "$PR_DIR/state.json" || fail "$name: modificó state.json publicada"
cmp -s "$TMP/draft19.orig" "$PR_DIR/comments.draft.md" || fail "$name: modificó comments.draft.md publicada"

# 2) Pendiente en GitHub (published: false con review_url no nulo)
jq '.current.event = null | .current.published = false | .current.review_url = "https://github.com/acme/demo/pull/19#pullrequestreview-2"' "$PR_DIR/state.json" > "$TMP/st19.json"
mv "$TMP/st19.json" "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st19.pend"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: pendiente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: https://github.com/acme/demo/pull/19#pullrequestreview-2; run th-review start for a new revision" ] || fail "$name: pendiente: msg=[$err]"
cmp -s "$TMP/st19.pend" "$PR_DIR/state.json" || fail "$name: modificó state.json pendiente"
cmp -s "$TMP/draft19.orig" "$PR_DIR/comments.draft.md" || fail "$name: modificó comments.draft.md pendiente"
pass "$name"

name="--base explícito usa origin/<base>, base inexistente sale con 4 y sin --base usa la base de state.json o refs/remotes/origin/HEAD; sin network"
setup_pr_worktree 20
# gh falso que falla si es llamado, y remote URL inalcanzable para asegurar cero red
mkdir -p "$TMP/bin20"
cat > "$TMP/bin20/gh" <<'GH'
#!/usr/bin/env bash
echo "gh should not be called" >&2
exit 99
GH
chmod +x "$TMP/bin20/gh"
git -C "$PR_CODE" remote set-url origin "https://127.0.0.1:1/acme/demo.git"
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nBien.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"

# 1) sin --base usa refs/remotes/origin/HEAD (main) y funciona offline desde un subdirectorio
mkdir -p "$PR_CODE/sub"
rc=0
out="$(cd "$PR_CODE/sub" && PATH="$TMP/bin20:$PATH" "$REVIEW" draft --json 2>"$TMP/review.err")" || rc=$?
err="$(cat "$TMP/review.err")"
[ "$rc" = 0 ] || fail "$name: sin --base: exit=$rc: [$err]"
[ "$(jq -r '.base' "$PR_DIR/state.json")" = "main" ] || fail "$name: base=[$(cat "$PR_DIR/state.json")]"

# 2) --base inexistente sale con 4 con el mensaje de th-ctx
run_review "$PR_CODE" draft --base no-existe
[ "$rc" = 4 ] || fail "$name: base inexistente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no local ref for base: origin/no-existe" ] || fail "$name: base inexistente: msg=[$err]"

# 3) --base explícito existente usa origin/<base>
git -C "$PR_CODE" update-ref refs/remotes/origin/develop refs/remotes/origin/main
run_review "$PR_CODE" draft --base develop --json
[ "$rc" = 0 ] || fail "$name: base develop: exit=$rc: [$err]"
[ "$(jq -r '.base' "$PR_DIR/state.json")" = "develop" ] || fail "$name: base develop state=[$(cat "$PR_DIR/state.json")]"

# 4) sin origin/HEAD y sin --base: usa la base guardada en state.json (develop)
git -C "$PR_CODE" symbolic-ref -d refs/remotes/origin/HEAD
run_review "$PR_CODE" draft --json
[ "$rc" = 0 ] || fail "$name: base guardada: exit=$rc: [$err]"
[ "$(jq -r '.base' "$PR_DIR/state.json")" = "develop" ] || fail "$name: base guardada state=[$(cat "$PR_DIR/state.json")]"

# 5) sin state.json, sin origin/HEAD y sin --base sale con 4
rm "$PR_DIR/state.json"
run_review "$PR_CODE" draft
[ "$rc" = 4 ] || fail "$name: sin origin/HEAD: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no default branch for origin; pass --base" ] || fail "$name: sin origin/HEAD: msg=[$err]"
pass "$name"

name="ruta con espacio (docs/mi archivo.md): comentario dentro del hunk sale con 0 y fuera del hunk sale con 4"
setup_pr_worktree 21
mkdir -p "$PR_REPO/docs"
for i in $(seq 1 10); do printf 'l%d\n' "$i"; done > "$PR_REPO/docs/mi archivo.md"
git -C "$PR_REPO" add "docs/mi archivo.md"
git -C "$PR_REPO" commit -q -m "add doc with space"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{
  for i in $(seq 1 5); do printf 'l%d\n' "$i"; done
  printf 'l6-mod\n'
  for i in $(seq 7 10); do printf 'l%d\n' "$i"; done
} > "$PR_CODE/docs/mi archivo.md"
git -C "$PR_CODE" add "docs/mi archivo.md"
git -C "$PR_CODE" commit -q -m "modify doc with space"

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### docs/mi archivo.md:6\n\nDentro.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: dentro del hunk: exit=$rc, esperado 0: [$err]"

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### docs/mi archivo.md:2\n\nFuera.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: fuera del hunk: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: docs/mi archivo.md:2 is outside the diff; move it to the summary" ] || fail "$name: fuera del hunk: msg=[$err]"
pass "$name"

name="bloque de código sin cerrar sale con 4 indicando th-review: comments.md:<línea>: unterminated code block"
setup_pr_worktree 22
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
cat > "$PR_DIR/comments.md" <<'EOF'
---
event: APPROVE
---

## Inline

### app.txt:1

Sugerencia.

```suggestion
cambio
## Summary

Resumen.
EOF
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:11: unterminated code block" ] || fail "$name: msg=[$err]"
pass "$name"

name="línea añadida que empieza por ++ b/ no se confunde con cabecera de archivo; comentario posterior en el mismo archivo sale con 0"
setup_pr_worktree 23
mkdir -p "$PR_REPO/src"
for i in $(seq 1 20); do printf 'l%d\n' "$i"; done > "$PR_REPO/src/doc.md"
git -C "$PR_REPO" add src/doc.md
git -C "$PR_REPO" commit -q -m "add doc"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{
  printf 'l1\n++ b/otro.txt\n'
  for i in $(seq 3 14); do printf 'l%d\n' "$i"; done
  printf 'l15-mod\n'
  for i in $(seq 16 20); do printf 'l%d\n' "$i"; done
} > "$PR_CODE/src/doc.md"
git -C "$PR_CODE" add src/doc.md
git -C "$PR_CODE" commit -q -m "add ++ b/ line and later change"

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/doc.md:15\n\nTras línea con ++ b/.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
pass "$name"

name="configuración diff.interHunkContext no une hunks al validar; comentario en la separación entre dos hunks sale con 4"
setup_pr_worktree 24
mkdir -p "$PR_REPO/src"
for i in $(seq 1 22); do printf 'g%d\n' "$i"; done > "$PR_REPO/src/gap.ts"
git -C "$PR_REPO" add src/gap.ts
git -C "$PR_REPO" commit -q -m "add gap"
git -C "$PR_REPO" update-ref refs/remotes/origin/main HEAD
git -C "$PR_CODE" reset -q --hard refs/remotes/origin/main
{
  printf 'g1\ng2-mod\n'
  for i in $(seq 3 15); do printf 'g%d\n' "$i"; done
  printf 'g16-mod\n'
  for i in $(seq 17 22); do printf 'g%d\n' "$i"; done
} > "$PR_CODE/src/gap.ts"
git -C "$PR_CODE" add src/gap.ts
git -C "$PR_CODE" commit -q -m "two hunks with 7-line gap"
git -C "$PR_CODE" config diff.interHunkContext 10

printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### src/gap.ts:9\n\nEn la separación.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: src/gap.ts:9 is outside the diff; move it to the summary" ] || fail "$name: msg=[$err]"
pass "$name"

name="apertura de bloque con backticks en info string no abre bloque y permite ### posterior; tildes sí abren bloque"
setup_pr_worktree 25
printf 'l1\nl2\nl3\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
cat > "$PR_DIR/comments.md" <<'EOF'
---
event: COMMENT
---

## Inline

### app.txt:1

```suggestion``` solo sirve para reemplazos cortos.

### app.txt:2

~~~markdown~~~
## Ignorado dentro de tilde
### app.txt:999
~~~

Segundo comentario válido.

## Summary

Ok.
EOF
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.comments == 2' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="cierre de bloque de código solo acepta hasta 3 espacios iniciales (no 4 ni tab)"
setup_pr_worktree 26
printf 'l1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
cat > "$PR_DIR/comments.md" <<'EOF'
---
event: COMMENT
---

## Inline

### app.txt:1

````markdown
Ejemplo con cierre sangrado:
    ````
## Ejemplo
	````
   ````   

## Summary

Ok.
EOF
run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.comments == 1' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="si falla al escribir comments.draft.md (p. ej. es un directorio) sale con 1 sin crear ni modificar state.json ni dejar temporales"
setup_pr_worktree 27
printf 'l1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "change app"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
mkdir "$PR_DIR/comments.draft.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 1 ] || fail "$name: sin state previo: exit=$rc, esperado 1: [$err]"
[ ! -e "$PR_DIR/state.json" ] || fail "$name: creó state.json tras fallo de comments.draft.md"
for f in "$PR_DIR"/comments.draft.md.*; do
  [ ! -e "$f" ] || fail "$name: dejó archivo temporal $f"
done

# También si ya existe state.json previo, no lo modifica
rmdir "$PR_DIR/comments.draft.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: setup state previo: [$err]"
cp "$PR_DIR/state.json" "$TMP/st27.orig"
rm -f "$PR_DIR/comments.draft.md"
mkdir "$PR_DIR/comments.draft.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nCambiado.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 1 ] || fail "$name: con state previo: exit=$rc, esperado 1: [$err]"
cmp -s "$TMP/st27.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json tras fallo de comments.draft.md"
pass "$name"

name="comments.md vacío sale con 4 indicando th-review: comments.md:1: missing front-matter"
setup_pr_worktree 28
: > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.md:1: missing front-matter" ] || fail "$name: msg=[$err]"
pass "$name"
