#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

REVIEW="$ROOT/skills/th-pr-review/scripts/th-review"
export GIT_CEILING_DIRECTORIES="$TMP"
export TMP

# gh falso configurable para garantizar que start nunca llama a GitHub y poder probar publish tras rotar.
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

name="errores de uso, --help, fuera de worktree de PR y --base inexistente en start"
mkdir -p "$TMP/norepo"
for flag in --help -h; do
  run_review "$TMP/norepo" start "$flag"
  [ "$rc" = 0 ] || fail "$name: start $flag: exit=$rc, esperado 0: [$err]"
  case "$out" in *"Usage: th-review start"*) ;; *) fail "$name: start $flag: falta Usage de start: [$out]" ;; esac
  [ -z "$err" ] || fail "$name: start $flag: stderr no vacío: [$err]"
done

expect_usage_error() {
  run_review "$TMP/norepo" "$@"
  [ "$rc" = 2 ] || fail "$name: ($*): exit=$rc, esperado 2: [$err]"
  case "$err" in "th-review: "*) ;; *) fail "$name: ($*): falta prefijo th-review: [$err]" ;; esac
  [ "$(wc -l < "$TMP/review.err" | tr -d ' ')" = 2 ] || fail "$name: ($*): stderr no tiene 2 líneas: [$err]"
  [ "${err#*$'\n'}" = "$usage_line" ] || fail "$name: ($*): línea de uso inesperada: [$err]"
  [ -z "$out" ] || fail "$name: ($*): stdout no vacío: [$out]"
}
usage_line="Usage: th-review start [--base <branch>] [--json] (see th-review start --help)"
expect_usage_error start --bogus
expect_usage_error start --yes
expect_usage_error start extra
expect_usage_error start --base
expect_usage_error start --base ""
expect_usage_error start --base --json

run_review "$TMP/norepo" start
[ "$rc" = 4 ] || fail "$name: norepo: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: norepo: msg=[$err]"

run_review "$TMP/repo" start
[ "$rc" = 4 ] || fail "$name: repo main: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: repo main: msg=[$err]"

setup_pr_worktree 1
git -C "$PR_CODE" checkout -q -b review/pr-99
run_review "$PR_CODE" start
[ "$rc" = 4 ] || fail "$name: rama distinta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: rama distinta: msg=[$err]"

git -C "$PR_REPO" worktree add -q -b review/pr-2 "$TMP/wt-wrong" main
run_review "$TMP/wt-wrong" start
[ "$rc" = 4 ] || fail "$name: ruta incorrecta: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: not a PR worktree; open it with th-wt pr <n>" ] || fail "$name: ruta incorrecta: msg=[$err]"

setup_pr_worktree 2
run_review "$PR_CODE" start --base no-existe
[ "$rc" = 4 ] || fail "$name: --base inexistente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no local ref for base: origin/no-existe" ] || fail "$name: --base inexistente: msg=[$err]"

git -C "$PR_CODE" symbolic-ref -d refs/remotes/origin/HEAD
run_review "$PR_CODE" start
[ "$rc" = 4 ] || fail "$name: sin origin/HEAD: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no default branch for origin; pass --base" ] || fail "$name: sin origin/HEAD: msg=[$err]"
pass "$name"

name="sin state.json crea revisión 1 con shas null, {revision:1, rotated:false, previous:null}, offline y sin tocar report.md/comments.md"
setup_pr_worktree 3
git -C "$PR_CODE" remote set-url origin "https://127.0.0.1:1/acme/demo.git"
printf 'sin limpiar\n' > "$PR_CODE/sucio.txt"
printf '# Informe previo\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nPrevio.\n' > "$PR_DIR/comments.md"
cp "$PR_DIR/report.md" "$TMP/rep3.orig"
cp "$PR_DIR/comments.md" "$TMP/com3.orig"
rm -f "$TMP/gh.calls"

run_review "$PR_CODE" start --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: stderr inesperado: [$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh"
printf '%s' "$out" | jq -e '
  .revision == 1
  and .rotated == false
  and has("same_diff") and .same_diff == null
  and .previous == null
  and (keys | sort == ["previous","revision","rotated","same_diff"])
' >/dev/null || fail "$name: JSON=[$out]"
jq -e '
  .pr == 3
  and .repo == "acme/demo"
  and .base == "main"
  and .history == []
  and .current.revision == 1
  and has("current")
  and (.current | has("head_sha") and .head_sha == null and has("base_sha") and .base_sha == null)
  and (.current.date | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
  and (.current | has("event") and .event == null)
  and .current.published == false
  and (.current | has("review_url") and .review_url == null)
' "$PR_DIR/state.json" >/dev/null || fail "$name: state.json=[$(cat "$PR_DIR/state.json")]"
cmp -s "$TMP/rep3.orig" "$PR_DIR/report.md" || fail "$name: tocó report.md"
cmp -s "$TMP/com3.orig" "$PR_DIR/comments.md" || fail "$name: tocó comments.md"
rm -f "$PR_CODE/sucio.txt"
pass "$name"

name="repetir start sin draft sale igual y deja state.json byte a byte igual"
cp "$PR_DIR/state.json" "$TMP/st3.orig"
run_review "$PR_CODE" start --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: stderr inesperado: [$err]"
printf '%s' "$out" | jq -e '.revision == 1 and .rotated == false and .previous == null' >/dev/null || fail "$name: JSON=[$out]"
cmp -s "$TMP/st3.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json"
pass "$name"

name="misma revisión sin publicar y mismo código (tras draft) no rota y no cambia ningún archivo"
setup_pr_worktree 4
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf '# Informe 1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nOk.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
cp "$PR_DIR/state.json" "$TMP/st4.orig"
cp "$PR_DIR/report.md" "$TMP/rep4.orig"
cp "$PR_DIR/comments.md" "$TMP/com4.orig"
cp "$PR_DIR/comments.draft.md" "$TMP/draft4.orig"

for i in 1 2; do
  run_review "$PR_CODE" start --base main --json
  [ "$rc" = 0 ] || fail "$name: run $i: exit=$rc: [$err]"
  [ -z "$err" ] || fail "$name: run $i: stderr=[$err]"
  printf '%s' "$out" | jq -e '.revision == 1 and .rotated == false and .previous == null' >/dev/null || fail "$name: run $i: JSON=[$out]"
  cmp -s "$TMP/st4.orig" "$PR_DIR/state.json" || fail "$name: run $i: modificó state.json"
  cmp -s "$TMP/rep4.orig" "$PR_DIR/report.md" || fail "$name: run $i: modificó report.md"
  cmp -s "$TMP/com4.orig" "$PR_DIR/comments.md" || fail "$name: run $i: modificó comments.md"
  cmp -s "$TMP/draft4.orig" "$PR_DIR/comments.draft.md" || fail "$name: run $i: modificó comments.draft.md"
done
pass "$name"

name="rota tras publicar (published true): archiva .v1, borra borrador, abre revisión 2 con shas null, history[0] completo y previous con rutas absolutas"
setup_pr_worktree 5
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
head5="$(git -C "$PR_CODE" rev-parse HEAD)"
base5="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"
printf '# Informe rev 1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: REQUEST_CHANGES\n---\n\n## Inline\n\n### app.txt:1\n\nFalta algo.\n\n## Summary\n\nResumen 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

url5="https://github.com/acme/demo/pull/5#pullrequestreview-501"
jq -n --arg oid "$head5" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n --arg u "$url5" '{html_url: $u}' > "$TMP/gh.api.json"
rm -f "$TMP/gh.pr_view.err" "$TMP/gh.api.err" "$TMP/gh.calls"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: publish: [$err]"

jq -c '.current' "$PR_DIR/state.json" > "$TMP/cur5.json"
cp "$PR_DIR/report.md" "$TMP/rep5.orig"
cp "$PR_DIR/comments.md" "$TMP/com5.orig"
rm -f "$TMP/gh.calls"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc, esperado 0: [$err]"
[ -z "$err" ] || fail "$name: start: stderr=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: start llamó a gh"

cmp -s "$TMP/rep5.orig" "$PR_DIR/report.v1.md" || fail "$name: report.v1.md distinto"
cmp -s "$TMP/com5.orig" "$PR_DIR/comments.v1.md" || fail "$name: comments.v1.md distinto"
[ ! -e "$PR_DIR/report.md" ] || fail "$name: report.md sigue existiendo"
[ ! -e "$PR_DIR/comments.md" ] || fail "$name: comments.md sigue existiendo"
[ ! -e "$PR_DIR/comments.draft.md" ] || fail "$name: comments.draft.md sigue existiendo"

jq -e --slurpfile cur1 "$TMP/cur5.json" '
  .current.revision == 2
  and (.current | has("head_sha") and .head_sha == null and has("base_sha") and .base_sha == null)
  and (.current.date | test("^[0-9]{4}-[0-9]{2}-[0-9]{2}$"))
  and (.current | has("event") and .event == null)
  and .current.published == false
  and (.current | has("review_url") and .review_url == null)
  and (.history | length == 1)
  and (.history[0] == $cur1[0])
' "$PR_DIR/state.json" >/dev/null || fail "$name: state.json=[$(cat "$PR_DIR/state.json")]"

printf '%s' "$out" | jq -e \
  --arg head "$head5" \
  --arg base_sha "$base5" \
  --arg url "$url5" \
  --arg rep "$PR_DIR/report.v1.md" \
  --arg com "$PR_DIR/comments.v1.md" \
  '
  .revision == 2
  and .rotated == true
  and .previous.revision == 1
  and .previous.head_sha == $head
  and .previous.base_sha == $base_sha
  and .previous.published == true
  and .previous.review_url == $url
  and .previous.report == $rep
  and .previous.comments == $com
  and (.previous | keys | sort == ["base_sha","comments","head_sha","published","report","review_url","revision"])
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="rota con revisión pendiente (published false + review_url)"
setup_pr_worktree 6
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
head6="$(git -C "$PR_CODE" rev-parse HEAD)"
printf '# Informe pend\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nPendiente.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
url6="https://github.com/acme/demo/pull/6#pullrequestreview-601"
jq -n --arg oid "$head6" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n --arg u "$url6" '{html_url: $u}' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --pending --yes
[ "$rc" = 0 ] || fail "$name: publish --pending: [$err]"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: [$err]"
printf '%s' "$out" | jq -e --arg url "$url6" '
  .revision == 2
  and .rotated == true
  and .previous.revision == 1
  and .previous.published == false
  and .previous.review_url == $url
' >/dev/null || fail "$name: JSON=[$out]"
{ [ -f "$PR_DIR/report.v1.md" ] && [ -f "$PR_DIR/comments.v1.md" ]; } || fail "$name: faltan archivos .v1"
[ ! -e "$PR_DIR/comments.draft.md" ] || fail "$name: no borró comments.draft.md"
pass "$name"

name="rota con head nuevo tras draft sin publicar"
setup_pr_worktree 7
printf 'v1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "v1"
head7_1="$(git -C "$PR_CODE" rev-parse HEAD)"
printf '# Informe v1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nv1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

printf 'v2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v2"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: [$err]"
printf '%s' "$out" | jq -e --arg head "$head7_1" '
  .revision == 2
  and .rotated == true
  and .same_diff == false
  and .previous.revision == 1
  and .previous.head_sha == $head
  and .previous.published == false
  and .previous.review_url == null
' >/dev/null || fail "$name: JSON=[$out]"
{ [ -f "$PR_DIR/report.v1.md" ] && [ -f "$PR_DIR/comments.v1.md" ]; } || fail "$name: faltan .v1"
[ ! -e "$PR_DIR/comments.draft.md" ] || fail "$name: no borró comments.draft.md"
pass "$name"

name="rota con base nueva (origin/<base> movido) tras draft sin publicar"
setup_pr_worktree 8
printf 'pr\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "pr"
base8_old="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"
printf '# Informe base1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nbase1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

printf 'otro\n' > "$PR_REPO/otro.txt"
git -C "$PR_REPO" add otro.txt
git -C "$PR_REPO" commit -q -m "avance base"
git -C "$PR_CODE" update-ref refs/remotes/origin/main "$(git -C "$PR_REPO" rev-parse HEAD)"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: [$err]"
printf '%s' "$out" | jq -e --arg b "$base8_old" '
  .revision == 2
  and .rotated == true
  and .same_diff == true
  and .previous.revision == 1
  and .previous.base_sha == $b
' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="rota sin report.md deja previous.report null y comments con ruta absoluta"
setup_pr_worktree 9
printf 'pr\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "pr"
head9="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nSolo comments.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
jq -n --arg oid "$head9" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/9#pullrequestreview-901"}' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: publish: [$err]"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: [$err]"
printf '%s' "$out" | jq -e --arg com "$PR_DIR/comments.v1.md" '
  .revision == 2
  and .rotated == true
  and (.previous | has("report") and .report == null)
  and .previous.comments == $com
' >/dev/null || fail "$name: JSON=[$out]"
[ ! -e "$PR_DIR/report.v1.md" ] || fail "$name: creó report.v1.md"
[ -f "$PR_DIR/comments.v1.md" ] || fail "$name: falta comments.v1.md"
pass "$name"

name="previous sin rotar: tras una rotación, start otra vez da rotated false y previous sigue siendo la revisión 1"
cp "$PR_DIR/state.json" "$TMP/st9.orig"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: stderr=[$err]"
printf '%s' "$out" | jq -e --arg com "$PR_DIR/comments.v1.md" '
  .revision == 2
  and .rotated == false
  and .previous.revision == 1
  and .previous.report == null
  and .previous.comments == $com
  and .previous.published == true
' >/dev/null || fail "$name: JSON=[$out]"
cmp -s "$TMP/st9.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json"
pass "$name"

name="colisión .v<K> (report.v1.md o comments.v1.md ya existe) sale con 4 y no cambia nada"
setup_pr_worktree 10
printf 'pr\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "pr"
head10="$(git -C "$PR_CODE" rev-parse HEAD)"
printf '# Informe\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
jq -n --arg oid "$head10" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/10#pullrequestreview-1"}' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: publish: [$err]"

cp "$PR_DIR/state.json" "$TMP/st10.orig"
cp "$PR_DIR/report.md" "$TMP/rep10.orig"
cp "$PR_DIR/comments.md" "$TMP/com10.orig"
cp "$PR_DIR/comments.draft.md" "$TMP/draft10.orig"

printf 'ocupado report\n' > "$PR_DIR/report.v1.md"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: report.v1.md: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: report.v1.md already exists; move it away and run th-review start again" ] || fail "$name: report.v1.md: msg=[$err]"
cmp -s "$TMP/st10.orig" "$PR_DIR/state.json" || fail "$name: report.v1.md: modificó state.json"
cmp -s "$TMP/rep10.orig" "$PR_DIR/report.md" || fail "$name: report.v1.md: modificó report.md"
cmp -s "$TMP/com10.orig" "$PR_DIR/comments.md" || fail "$name: report.v1.md: modificó comments.md"
cmp -s "$TMP/draft10.orig" "$PR_DIR/comments.draft.md" || fail "$name: report.v1.md: modificó comments.draft.md"
[ ! -e "$PR_DIR/comments.v1.md" ] || fail "$name: report.v1.md: creó comments.v1.md"
[ "$(cat "$PR_DIR/report.v1.md")" = "ocupado report" ] || fail "$name: report.v1.md: sobrescribió report.v1.md"

rm -f "$PR_DIR/report.v1.md"
printf 'ocupado comments\n' > "$PR_DIR/comments.v1.md"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: comments.v1.md: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: comments.v1.md already exists; move it away and run th-review start again" ] || fail "$name: comments.v1.md: msg=[$err]"
cmp -s "$TMP/st10.orig" "$PR_DIR/state.json" || fail "$name: comments.v1.md: modificó state.json"
cmp -s "$TMP/rep10.orig" "$PR_DIR/report.md" || fail "$name: comments.v1.md: modificó report.md"
cmp -s "$TMP/com10.orig" "$PR_DIR/comments.md" || fail "$name: comments.v1.md: modificó comments.md"
cmp -s "$TMP/draft10.orig" "$PR_DIR/comments.draft.md" || fail "$name: comments.v1.md: modificó comments.draft.md"
[ ! -e "$PR_DIR/report.v1.md" ] || fail "$name: comments.v1.md: movió report.md antes de comprobar comments.v1.md"
[ "$(cat "$PR_DIR/comments.v1.md")" = "ocupado comments" ] || fail "$name: comments.v1.md: sobrescribió comments.v1.md"
pass "$name"

name="state.json inválido (JSON roto o campo ausente) sale con 4 y no cambia nada"
setup_pr_worktree 11
printf '{roto' > "$PR_DIR/state.json"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: JSON roto: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: JSON roto: msg=[$err]"
[ "$(cat "$PR_DIR/state.json")" = '{roto' ] || fail "$name: JSON roto: modificó state.json"

# Campo head_sha ausente
printf '{"pr":11,"repo":"acme/demo","base":"main","current":{"revision":1,"base_sha":null,"date":"2026-12-15","event":null,"published":false,"review_url":null},"history":[]}\n' > "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st11.missing"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: campo ausente: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: campo ausente: msg=[$err]"
cmp -s "$TMP/st11.missing" "$PR_DIR/state.json" || fail "$name: campo ausente: modificó state.json"

# Tipo inválido en base_sha
printf '{"pr":11,"repo":"acme/demo","base":"main","current":{"revision":1,"head_sha":null,"base_sha":123,"date":"2026-12-15","event":null,"published":false,"review_url":null},"history":[]}\n' > "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st11.bad"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: tipo inválido: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: tipo inválido: msg=[$err]"
cmp -s "$TMP/st11.bad" "$PR_DIR/state.json" || fail "$name: tipo inválido: modificó state.json"

# history con entrada no objeto
printf '{"pr":11,"repo":"acme/demo","base":"main","current":{"revision":1,"head_sha":null,"base_sha":null,"date":"2026-12-15","event":null,"published":false,"review_url":null},"history":["bad"]}\n' > "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st11.bad"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: history inválido: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: history inválido: msg=[$err]"
cmp -s "$TMP/st11.bad" "$PR_DIR/state.json" || fail "$name: history inválido: modificó state.json"

# current.revision no entero (1.5)
printf '{"pr":11,"repo":"acme/demo","base":"main","current":{"revision":1.5,"head_sha":null,"base_sha":null,"date":"2026-12-15","event":null,"published":false,"review_url":null},"history":[]}\n' > "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st11.bad"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: revision 1.5: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: revision 1.5: msg=[$err]"
cmp -s "$TMP/st11.bad" "$PR_DIR/state.json" || fail "$name: revision 1.5: modificó state.json"

# head_sha string con base_sha null
printf '{"pr":11,"repo":"acme/demo","base":"main","current":{"revision":1,"head_sha":"abc123","base_sha":null,"date":"2026-12-15","event":null,"published":false,"review_url":null},"history":[]}\n' > "$PR_DIR/state.json"
cp "$PR_DIR/state.json" "$TMP/st11.bad"
run_review "$PR_CODE" start --base main
[ "$rc" = 4 ] || fail "$name: head_sha sin base_sha: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: state.json is not valid; fix or remove it" ] || fail "$name: head_sha sin base_sha: msg=[$err]"
cmp -s "$TMP/st11.bad" "$PR_DIR/state.json" || fail "$name: head_sha sin base_sha: modificó state.json"
pass "$name"

name="draft y publish tras rotar actualizan revisión 2 sin tocar history"
setup_pr_worktree 12
printf 'rev1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "rev1"
head12_1="$(git -C "$PR_CODE" rev-parse HEAD)"
printf '# Inf 1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: REQUEST_CHANGES\n---\n\n## Inline\n\n### app.txt:1\n\nRev 1.\n\n## Summary\n\nSum 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft 1: [$err]"
jq -n --arg oid "$head12_1" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n '{html_url: "https://github.com/acme/demo/pull/12#pullrequestreview-1"}' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: publish 1: [$err]"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: [$err]"
jq -c '.history' "$PR_DIR/state.json" > "$TMP/hist12.orig"
cp "$PR_DIR/report.v1.md" "$TMP/rep12.v1"
cp "$PR_DIR/comments.v1.md" "$TMP/com12.v1"

printf 'rev2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "rev2"
head12_2="$(git -C "$PR_CODE" rev-parse HEAD)"
base12="$(git -C "$PR_CODE" rev-parse refs/remotes/origin/main)"
printf '# Inf 2\n' > "$PR_DIR/report.md"
printf -- '---\nevent: APPROVE\n---\n\n## Inline\n\n### app.txt:1\n\nCorregido.\n\n## Summary\n\nLGTM.\n' > "$PR_DIR/comments.md"

run_review "$PR_CODE" draft --base main --json
[ "$rc" = 0 ] || fail "$name: draft 2: [$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .event == "APPROVE"' >/dev/null || fail "$name: draft 2 JSON=[$out]"
jq -e --slurpfile h "$TMP/hist12.orig" --arg head "$head12_2" --arg base "$base12" '
  .current.revision == 2
  and .current.head_sha == $head
  and .current.base_sha == $base
  and .current.published == false
  and .current.review_url == null
  and .history == $h[0]
' "$PR_DIR/state.json" >/dev/null || fail "$name: state tras draft 2=[$(cat "$PR_DIR/state.json")]"

url12_2="https://github.com/acme/demo/pull/12#pullrequestreview-2"
jq -n --arg oid "$head12_2" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n --arg u "$url12_2" '{html_url: $u}' > "$TMP/gh.api.json"
rm -f "$TMP/gh.calls" "$TMP/gh.api.stdin"
run_review "$PR_CODE" publish --yes --json
[ "$rc" = 0 ] || fail "$name: publish 2: [$err]"
jq -e --arg cid "$head12_2" '.commit_id == $cid and .event == "APPROVE" and .body == "LGTM."' "$TMP/gh.api.stdin" >/dev/null || fail "$name: payload=[$(cat "$TMP/gh.api.stdin")]"
jq -e --slurpfile h "$TMP/hist12.orig" --arg url "$url12_2" '
  .current.revision == 2
  and .current.event == "APPROVE"
  and .current.published == true
  and .current.review_url == $url
  and .history == $h[0]
' "$PR_DIR/state.json" >/dev/null || fail "$name: state tras publish 2=[$(cat "$PR_DIR/state.json")]"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start 3: [$err]"
printf '%s' "$out" | jq -e \
  --arg rep2 "$PR_DIR/report.v2.md" \
  --arg com2 "$PR_DIR/comments.v2.md" \
  --arg url2 "$url12_2" \
  '
  .revision == 3
  and .rotated == true
  and .previous.revision == 2
  and .previous.report == $rep2
  and .previous.comments == $com2
  and .previous.published == true
  and .previous.review_url == $url2
' >/dev/null || fail "$name: start 3 JSON=[$out]"
jq -e --slurpfile h "$TMP/hist12.orig" --arg url "$url12_2" '
  .current.revision == 3
  and (.history | length == 2)
  and .history[0] == $h[0][0]
  and .history[1].revision == 2
  and .history[1].published == true
  and .history[1].review_url == $url
' "$PR_DIR/state.json" >/dev/null || fail "$name: state tras start 3=[$(cat "$PR_DIR/state.json")]"
{ [ -f "$PR_DIR/report.v2.md" ] && [ -f "$PR_DIR/comments.v2.md" ]; } || fail "$name: faltan .v2"
cmp -s "$TMP/rep12.v1" "$PR_DIR/report.v1.md" || fail "$name: report.v1.md alterado"
cmp -s "$TMP/com12.v1" "$PR_DIR/comments.v1.md" || fail "$name: comments.v1.md alterado"
{ [ ! -e "$PR_DIR/report.md" ] && [ ! -e "$PR_DIR/comments.md" ] && [ ! -e "$PR_DIR/comments.draft.md" ]; } || fail "$name: dejó archivos activos tras rotar a rev 3"
pass "$name"

name="publish con revisión abierta por start sin draft sale con 4 no draft sin llamar a gh api"
setup_pr_worktree 13
run_review "$PR_CODE" start --base main
[ "$rc" = 0 ] || fail "$name: start: [$err]"
rm -f "$TMP/gh.calls"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: sin borrador: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no draft; run th-review draft first" ] || fail "$name: sin borrador: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: sin borrador llamó a gh"

# Incluso si existiera comments.draft.md con head_sha null
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.draft.md"
run_review "$PR_CODE" publish --yes
[ "$rc" = 4 ] || fail "$name: head_sha null con archivo draft: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: no draft; run th-review draft first" ] || fail "$name: head_sha null: msg=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: head_sha null llamó a gh"
pass "$name"

name="draft y publish ante revisión publicada o pendiente sugieren th-review start"
setup_pr_worktree 14
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
head14="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nOk.\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
url14="https://github.com/acme/demo/pull/14#pullrequestreview-1"
jq -n --arg oid "$head14" '{headRefOid: $oid, state: "OPEN"}' > "$TMP/gh.pr_view.json"
jq -n --arg u "$url14" '{html_url: $u}' > "$TMP/gh.api.json"
run_review "$PR_CODE" publish --yes
[ "$rc" = 0 ] || fail "$name: publish: [$err]"

run_review "$PR_CODE" draft --base main
[ "$rc" = 4 ] || fail "$name: draft tras publish: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: $url14; run th-review start for a new revision" ] || fail "$name: draft msg=[$err]"

run_review "$PR_CODE" publish
[ "$rc" = 4 ] || fail "$name: publish tras publish: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: review already published: $url14; run th-review start for a new revision" ] || fail "$name: publish msg=[$err]"
pass "$name"

name="sin --base, start y draft usan la base guardada en state.json (develop) y no rota aunque origin/HEAD apunte a main"
setup_pr_worktree 16
git -C "$PR_REPO" commit -q --allow-empty -m "develop"
git -C "$PR_REPO" update-ref refs/remotes/origin/develop HEAD
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf '# Informe 1\n' > "$PR_DIR/report.md"
printf -- '---\nevent: COMMENT\n---\n\n## Inline\n\n### app.txt:1\n\nOk.\n\n## Summary\n\nResumen.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base develop
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
cp "$PR_DIR/state.json" "$TMP/st16.orig"
run_review "$PR_CODE" start --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.revision == 1 and .rotated == false' >/dev/null || fail "$name: JSON=[$out]"
cmp -s "$TMP/st16.orig" "$PR_DIR/state.json" || fail "$name: modificó state.json"
{ [ -f "$PR_DIR/report.md" ] && [ -f "$PR_DIR/comments.draft.md" ]; } || fail "$name: movió report.md o borró el borrador"
# draft sin --base tampoco cambia la base guardada
run_review "$PR_CODE" draft --json
[ "$rc" = 0 ] || fail "$name: draft sin --base: [$err]"
jq -e --slurpfile o "$TMP/st16.orig" '.base == "develop" and .current.base_sha == $o[0].current.base_sha' "$PR_DIR/state.json" >/dev/null || fail "$name: draft sin --base cambió la base: $(cat "$PR_DIR/state.json")"
run_review "$PR_CODE" start --json
[ "$rc" = 0 ] || fail "$name: start tras draft: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.revision == 1 and .rotated == false' >/dev/null || fail "$name: rotó tras draft sin --base: [$out]"
pass "$name"

name="salida sin --json: stdout vacío y línea de stderr exacta en creada, sin cambios y rotada"
setup_pr_worktree 15
# Creada
run_review "$PR_CODE" start --base main
[ "$rc" = 0 ] || fail "$name: creada: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: creada stdout=[$out]"
[ "$err" = "th-review: revision 1 (created state.json)" ] || fail "$name: creada stderr=[$err]"

# Sin cambios (sin draft)
run_review "$PR_CODE" start --base main
[ "$rc" = 0 ] || fail "$name: sin cambios 1: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: sin cambios 1 stdout=[$out]"
[ "$err" = "th-review: revision 1 (unchanged)" ] || fail "$name: sin cambios 1 stderr=[$err]"

# Tras draft y nuevo commit -> rotada
printf 'cambio\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" add app.txt
git -C "$PR_CODE" commit -q -m "cambio"
printf -- '---\nevent: APPROVE\n---\n\n## Summary\n\nOk.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
printf 'cambio 2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "cambio 2"

run_review "$PR_CODE" start --base main
[ "$rc" = 0 ] || fail "$name: rotada: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: rotada stdout=[$out]"
[ "$err" = "th-review: opened revision 2; revision 1 moved to history" ] || fail "$name: rotada stderr=[$err]"

# Sin cambios en revisión 2
run_review "$PR_CODE" start --base main
[ "$rc" = 0 ] || fail "$name: sin cambios 2: exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: sin cambios 2 stdout=[$out]"
[ "$err" = "th-review: revision 2 (unchanged)" ] || fail "$name: sin cambios 2 stderr=[$err]"
pass "$name"

name="same_diff true tras mergear la base que avanza en otro archivo del mismo directorio"
setup_pr_worktree 17
mkdir -p "$PR_CODE/src" "$PR_REPO/src"
printf 'pr 17\n' > "$PR_CODE/src/a.txt"
git -C "$PR_CODE" add src/a.txt
git -C "$PR_CODE" commit -q -m "pr 17"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

printf 'base 17\n' > "$PR_REPO/src/b.txt"
git -C "$PR_REPO" add src/b.txt
git -C "$PR_REPO" commit -q -m "base otro"
git -C "$PR_CODE" update-ref refs/remotes/origin/main "$(git -C "$PR_REPO" rev-parse HEAD)"
git -C "$PR_CODE" merge -q --no-edit refs/remotes/origin/main

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: start: stderr=[$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == true and .same_diff == true' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="same_diff true tras rebase sobre la base que avanza en otro archivo"
setup_pr_worktree 18
printf 'pr 18\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "pr 18"
head18_old="$(git -C "$PR_CODE" rev-parse HEAD)"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

printf 'base 18\n' > "$PR_REPO/otro.txt"
git -C "$PR_REPO" add otro.txt
git -C "$PR_REPO" commit -q -m "base otro"
git -C "$PR_CODE" update-ref refs/remotes/origin/main "$(git -C "$PR_REPO" rev-parse HEAD)"
git -C "$PR_CODE" rebase -q refs/remotes/origin/main
! git -C "$PR_CODE" merge-base --is-ancestor "$head18_old" HEAD || fail "$name: head viejo sigue siendo ancestro"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: start: stderr=[$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == true and .same_diff == true' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="same_diff false cuando la base cambia otra zona de un archivo que el PR también toca y se mergea"
setup_pr_worktree 19
printf 'linea 1 pr\nlinea 2\nlinea 3\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "pr 19"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"

printf 'linea 1\nlinea 2\nlinea 3 base\n' > "$PR_REPO/app.txt"
git -C "$PR_REPO" commit -q -am "base app"
git -C "$PR_CODE" update-ref refs/remotes/origin/main "$(git -C "$PR_REPO" rev-parse HEAD)"
git -C "$PR_CODE" merge -q --no-edit refs/remotes/origin/main

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: start: stderr=[$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == true and .same_diff == false' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="same_diff null cuando falta un commit anterior en local, exit 0, stderr vacío y sin llamar a gh"
setup_pr_worktree 20
printf 'v1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v1"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
printf 'v2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v2"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start rotar: [$err]"

jq '.history[0].head_sha = "deadbeefdeadbeefdeadbeefdeadbeefdeadbeef"' "$PR_DIR/state.json" > "$TMP/st20.tmp"
mv -f "$TMP/st20.tmp" "$PR_DIR/state.json"
rm -f "$TMP/gh.calls"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: start: stderr=[$err]"
[ ! -e "$TMP/gh.calls" ] || fail "$name: llamó a gh"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == false and has("same_diff") and .same_diff == null' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="repetir start sin rotar da el mismo same_diff (true y false)"
setup_pr_worktree 21
printf 'v1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v1"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft 1: [$err]"
printf 'base 21\n' > "$PR_REPO/otro.txt"
git -C "$PR_REPO" add otro.txt
git -C "$PR_REPO" commit -q -m "base otro"
git -C "$PR_CODE" update-ref refs/remotes/origin/main "$(git -C "$PR_REPO" rev-parse HEAD)"

run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start 2: [$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == true and .same_diff == true' >/dev/null || fail "$name: start 2 JSON=[$out]"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start 2 repeat: [$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .rotated == false and .same_diff == true' >/dev/null || fail "$name: start 2 repeat JSON=[$out]"

printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 2.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft 2: [$err]"
printf 'v2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v2"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start 3: [$err]"
printf '%s' "$out" | jq -e '.revision == 3 and .rotated == true and .same_diff == false' >/dev/null || fail "$name: start 3 JSON=[$out]"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start 3 repeat: [$err]"
printf '%s' "$out" | jq -e '.revision == 3 and .rotated == false and .same_diff == false' >/dev/null || fail "$name: start 3 repeat JSON=[$out]"
pass "$name"

name="same_diff false cuando el PR mueve un submódulo con ignore = all en .gitmodules"
setup_pr_worktree 22
printf '[submodule "sub"]\n\tpath = sub\n\turl = ./sub\n\tignore = all\n' > "$PR_CODE/.gitmodules"
git -C "$PR_CODE" add .gitmodules
git -C "$PR_CODE" update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,sub
git -C "$PR_CODE" commit -q -m "sub 1"
mkdir -p "$PR_CODE/sub"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
git -C "$PR_CODE" update-index --cacheinfo 160000,2222222222222222222222222222222222222222,sub
git -C "$PR_CODE" commit -q -m "sub 2"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.revision == 2 and .same_diff == false' >/dev/null || fail "$name: JSON=[$out]"
pass "$name"

name="same_diff null sin fetch en un clon parcial cuando falta un commit anterior"
setup_pr_worktree 23
printf 'v1\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v1"
printf -- '---\nevent: COMMENT\n---\n\n## Summary\n\nRev 1.\n' > "$PR_DIR/comments.md"
run_review "$PR_CODE" draft --base main
[ "$rc" = 0 ] || fail "$name: draft: [$err]"
printf 'v2\n' > "$PR_CODE/app.txt"
git -C "$PR_CODE" commit -q -am "v2"
run_review "$PR_CODE" start --base main --json
[ "$rc" = 0 ] || fail "$name: start rotar: [$err]"
missing=deadbeefdeadbeefdeadbeefdeadbeefdeadbeef
jq --arg sha "$missing" '.history[0].head_sha = $sha' "$PR_DIR/state.json" > "$TMP/st23.tmp"
mv -f "$TMP/st23.tmp" "$PR_DIR/state.json"
git -C "$PR_CODE" remote set-url origin "https://127.0.0.1:1/acme/demo.git"
git -C "$PR_CODE" config core.repositoryformatversion 1
git -C "$PR_CODE" config extensions.partialClone origin
git -C "$PR_CODE" config remote.origin.promisor true
# git < 2.45 ignora GIT_NO_LAZY_FETCH: ahí no hay nada que comprobar
GIT_NO_LAZY_FETCH=1 GIT_TRACE="$TMP/trace23.probe" git -C "$PR_CODE" cat-file -e "$missing" 2>/dev/null || true
if grep -q ' fetch ' "$TMP/trace23.probe"; then
  echo "skip - $name (git sin GIT_NO_LAZY_FETCH)"
else
  export GIT_TRACE="$TMP/trace23"
  run_review "$PR_CODE" start --base main --json
  unset GIT_TRACE
  [ "$rc" = 0 ] || fail "$name: start: exit=$rc: [$err]"
  [ -z "$err" ] || fail "$name: start: stderr=[$err]"
  ! grep -q ' fetch ' "$TMP/trace23" || fail "$name: hizo fetch: $(cat "$TMP/trace23")"
  printf '%s' "$out" | jq -e 'has("same_diff") and .same_diff == null' >/dev/null || fail "$name: JSON=[$out]"
  pass "$name"
fi

name="origin no soportado con credenciales → exit 4 y mensaje sin el secreto"
setup_pr_worktree 24
git -C "$PR_CODE" remote set-url origin "https://x-access-token:SECRETO123@example.invalid/acme/demo/"
run_review "$PR_CODE" start
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-review: unsupported origin URL: https://***@example.invalid/acme/demo/" ] || fail "$name: stderr=[$err]"
case "$err" in *SECRETO123*) fail "$name: filtró el secreto: [$err]" ;; esac
pass "$name"
