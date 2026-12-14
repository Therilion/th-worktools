#!/usr/bin/env bash
# shellcheck disable=SC2016 # los $w y $wd de los filtros son variables de jq, no de bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Fixture: repo con origin acme/demo (fuera de $HOME, como todo $TMP salvo $HOME) y una wiki declarada en ctx.conf bajo $HOME,
# con subcarpetas para exclude y symlinks dentro que no se deben seguir.
CONF="$HOME/.config/th-worktools/ctx.conf"
D="$TMP/demo"
WIKI="$HOME/wikis/demo"
mkdir -p "$(dirname "$CONF")" "$WIKI/guia/borrador" "$WIKI/guia/old" "$WIKI/old" "$HOME/otra"
git init -q -b main "$D"
git -C "$D" remote add origin git@github.com:acme/demo.git
mkdir -p "$D/docs" "$D/src"
printf '# Demo\n\nRaíz.\n' >"$D/README.md"
printf '# Guía\n\nDel repo.\n' >"$D/docs/guia.md"
printf 'uno\n' >"$D/src/auth.ts"
git -C "$D" add -A
git -C "$D" commit -q -m init
# refs locales de origin, sin red, para --changed
git -C "$D" update-ref refs/remotes/origin/main HEAD
git -C "$D" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
printf '# Alfa\n\nPágina de la wiki.\n' >"$WIKI/a.md"
printf '# Beta\n\nOtra página.\n' >"$WIKI/guia/b.md"
printf '# Borrador\n\nSin terminar.\n' >"$WIKI/guia/borrador/x.md"
printf '# Vieja\n\nAnidada.\n' >"$WIKI/guia/old/w.md"
printf '# Vieja\n\nArriba.\n' >"$WIKI/old/v.md"
printf '# Otra\n\nNo debe salir.\n' >"$HOME/otra/o.md"
ln -s "$HOME/otra" "$WIKI/enlace"
ln -s "$HOME/otra/o.md" "$WIKI/o.md"

WIKI_DOCS="[\"$WIKI/a.md\",\"$WIKI/guia/b.md\",\"$WIKI/guia/borrador/x.md\",\"$WIKI/guia/old/w.md\",\"$WIKI/old/v.md\"]"

# run <dir> <args...>: deja el exit en $rc, stdout en $out y stderr en $err
run() {
  local d="$1"
  shift
  rc=0
  out="$(cd "$d" && "$CTX" "$@" 2>"$TMP/ctx-err")" || rc=$?
  err="$(cat "$TMP/ctx-err")"
}

# check <filtro jq>: exit 0 y el filtro es verdadero sobre $out ($w es la wiki)
check() {
  [ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
  printf '%s' "$out" | jq -e --arg w "$WIKI" --argjson wd "$WIKI_DOCS" "$1" >/dev/null || fail "$name: salida: [$out]"
}

name="un directorio declarado se indexa con rutas absolutas (~/ expandido, sin / final) y sale en sources"
printf 'docs acme/demo ~/wikis/demo/\n' >"$CONF"
run "$D" index --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md"] + $wd and .sources == [{dir: $w, docs: 5}]'
[ -z "$err" ] || fail "$name: stderr: [$err]"
run "$D" index
[ "$rc" = 0 ] || fail "$name: (texto) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1 | jq -R . | jq -sc .)" = "$(jq -nc --argjson wd "$WIKI_DOCS" '["README.md", "docs/guia.md"] + $wd')" ] \
  || fail "$name: filas: [$out]"
grep -q "^$WIKI/a\.md  ~[0-9]*  Alfa — Página de la wiki\.$" <<<"$out" || fail "$name: fila de a.md: [$out]"
pass "$name"

name="otro repo (origin distinto) no ve los docs declarados para acme/demo"
O="$TMP/otro"
git init -q -b main "$O"
git -C "$O" remote add origin git@github.com:otra-org/demo.git
printf '# Otro\n\nTexto.\n' >"$O/README.md"
run "$O" index --json
check '(.docs | map(.path)) == ["README.md"] and .sources == []'
pass "$name"

name="sin origin las líneas docs se ignoran: exit 0 y sources []"
N="$TMP/sin-origin"
git init -q -b main "$N"
printf '# N\n\nTexto.\n' >"$N/README.md"
run "$N" index --json
check '(.docs | map(.path)) == ["README.md"] and .sources == []'
[ -z "$err" ] || fail "$name: stderr: [$err]"
pass "$name"

name="un worktree de PR (review/pr-1) también ve los docs declarados"
git -C "$D" worktree add -q -b review/pr-1 "$TMP/pr-1"
run "$TMP/pr-1" index --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md"] + $wd and .sources == [{dir: $w, docs: 5}]'
pass "$name"

name="una .wiki no versionada enlazada al mismo directorio: cada doc una vez con la ruta .wiki y sources con docs 0"
ln -s "$WIKI" "$D/.wiki"
echo ".wiki" >>"$D/.git/info/exclude"
run "$D" index --json
check '(.docs | map(.path)) == [".wiki/a.md", ".wiki/guia/b.md", ".wiki/guia/borrador/x.md", ".wiki/guia/old/w.md", ".wiki/old/v.md", "README.md", "docs/guia.md"]
  and .sources == [{dir: $w, docs: 0}]'
rm "$D/.wiki"
pass "$name"

name="exclude por nombre y por ruta relativa al directorio declarado podan dentro de él; sus symlinks no se siguen"
printf 'exclude old\nexclude guia/borrador\ndocs acme/demo ~/wikis/demo\n' >"$CONF"
run "$D" index --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md", ($w + "/a.md"), ($w + "/guia/b.md")] and .sources == [{dir: $w, docs: 2}]'
[ -z "$err" ] || fail "$name: stderr: [$err]"
pass "$name"

name="--changed: un doc de la wiki declarada que cita un archivo cambiado sale con matches y changed false"
printf 'docs acme/demo ~/wikis/demo\n' >"$CONF"
printf '# Auth\n\nValida en src/auth.ts.\n' >"$WIKI/auth.md"
git -C "$D" checkout -q -b feat
printf 'dos\n' >"$D/src/auth.ts"
git -C "$D" commit -q -am cambio
run "$D" index --changed --json
check '.docs | map([.path, .changed, .matches]) == [[($w + "/auth.md"), false, ["src/auth.ts"]]]'
rm "$WIKI/auth.md"
pass "$name"

name="--path relativo indexa solo el repo: sources []"
run "$D" index --path docs --json
check '(.docs | map(.path)) == ["docs/guia.md"] and .sources == []'
run "$D" index --path . --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md"] and .sources == []'
pass "$name"

name="presupuesto: una fila de grupo por directorio declarado; --path absoluto agrupa y baja dentro de él; fuera de un dir declarado → 4"
# suma de tokens de los docs bajo un prefijo, leída del índice completo (--budget 0)
sum_tokens() { (cd "$D" && "$CTX" index --budget 0 --json) | jq --arg p "$1" '[.docs[] | select(.path | startswith($p)) | .tokens] | add'; }
wt="$(sum_tokens "$WIKI/")"
dt="$(sum_tokens docs/)"
run "$D" index --budget 1 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg w "$WIKI" --argjson wt "$wt" --argjson dt "$dt" '
  .grouped == true and (.docs | map(.path)) == ["README.md"]
  and .groups == [{path: ($w + "/"), docs: 5, tokens: $wt}, {path: "docs/", docs: 1, tokens: $dt}]
  and .sources == [{dir: $w, docs: 5}]' >/dev/null || fail "$name: json: [$out]"
run "$D" index --budget 1
[ "$(printf '%s\n' "$out" | sed -n 2p)" = "$WIKI/  5 docs  ~$wt" ] || fail "$name: fila de grupo: [$out]"
gt="$(sum_tokens "$WIKI/guia/")"
ot="$(sum_tokens "$WIKI/old/")"
run "$D" index --path "$WIKI" --budget 1 --json
[ "$rc" = 0 ] || fail "$name: (--path abs) exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg w "$WIKI" --argjson gt "$gt" --argjson ot "$ot" '
  .path == $w and .grouped == true and (.docs | map(.path)) == [$w + "/a.md"]
  and .groups == [{path: ($w + "/guia/"), docs: 3, tokens: $gt}, {path: ($w + "/old/"), docs: 1, tokens: $ot}]
  and .sources == [{dir: $w, docs: 5}]' >/dev/null || fail "$name: (--path abs) json: [$out]"
grp="$(printf '%s' "$out" | jq -r '.groups[0].path')"
run "$D" index --path "$grp" --budget 0 --json
check '.path == ($w + "/guia") and (.docs | map(.path)) == [$w + "/guia/b.md", $w + "/guia/borrador/x.md", $w + "/guia/old/w.md"]
  and .sources == [{dir: $w, docs: 3}]'
for p in "$HOME/otra" "$D/docs"; do
  run "$D" index --path "$p" --json
  [ "$rc" = 4 ] || fail "$name: (--path $p) exit=$rc, esperado 4: [$err]"
  [ "$err" = "th-ctx: --path must be relative to the repo root or inside a declared docs dir: $p" ] || fail "$name: (--path $p) stderr: [$err]"
  [ -z "$out" ] || fail "$name: (--path $p) stdout: [$out]"
done
pass "$name"

name="un directorio declarado que no existe avisa, sigue con exit 0 y no sale en sources"
printf 'docs acme/demo ~/no-existe\n' >"$CONF"
run "$D" index --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md"] and .sources == []'
[ "$err" = "th-ctx: warning: docs dir not found: ~/no-existe" ] || fail "$name: stderr: [$err]"
pass "$name"

name="una línea docs del repo actual con un destino no permitido sale con 4 y dice archivo y línea"
# bad_target <repo> <dir> <motivo>
bad_target() {
  printf '# ok\ndocs acme/demo %s\n' "$2" >"$CONF"
  run "$1" index --json
  [ "$rc" = 4 ] || fail "$name: [$2] exit=$rc: [$err]"
  [ "$err" = "th-ctx: $CONF:2: $3: $2" ] || fail "$name: [$2] stderr: [$err]"
}
mkdir -p "$TMP/fuera"
H="$HOME/p/demo"
git init -q -b main "$H"
git -C "$H" remote add origin git@github.com:acme/demo.git
# shellcheck disable=SC2016 # $HOME va literal en el mensaje
bad_target "$D" "$TMP/fuera" 'docs dir must be inside $HOME'
# shellcheck disable=SC2016 # idem
bad_target "$D" "$HOME" 'docs dir must be inside $HOME'
bad_target "$H" "$H" "docs dir must not contain the repo"
bad_target "$H" "$HOME/p" "docs dir must not contain the repo"
pass "$name"

name="un dir declarado dentro del repo (la .wiki clonada en el checkout principal) sale una vez con la ruta .wiki y sources con docs 0; --path absoluto a ella da rutas absolutas"
git init -q -b main "$H/.wiki"
printf '# Wiki\n\nClon anidado.\n' >"$H/.wiki/a.md"
git -C "$H/.wiki" add a.md
git -C "$H/.wiki" commit -q -m wiki
echo ".wiki" >>"$H/.git/info/exclude"
printf '# H\n\nRaíz.\n' >"$H/README.md"
printf 'docs acme/demo ~/p/demo/.wiki\n' >"$CONF"
run "$H" index --json
check '(.docs | map(.path)) == [".wiki/a.md", "README.md"]'
printf '%s' "$out" | jq -e --arg hw "$H/.wiki" '.sources == [{dir: $hw, docs: 0}]' >/dev/null || fail "$name: sources: [$out]"
[ -z "$err" ] || fail "$name: stderr: [$err]"
run "$H" index --path "$H/.wiki" --json
check '.docs | length == 1'
printf '%s' "$out" | jq -e --arg hw "$H/.wiki" '.path == $hw and (.docs | map(.path)) == [$hw + "/a.md"] and .sources == [{dir: $hw, docs: 1}]' >/dev/null \
  || fail "$name: --path absoluto: [$out]"
pass "$name"

# --- dirs declarados hermanos y solapados ---
W="$HOME/w"
mkdir -p "$W/a/sub" "$W/b"
printf '# Uno\n\nTexto.\n' >"$W/a/1.md"
printf '# Dos\n\nTexto.\n' >"$W/a/sub/2.md"
printf '# Tres\n\nTexto.\n' >"$W/b/3.md"
printf '# Cuatro\n\nTexto.\n' >"$W/b/4.md"

name="dos dirs declarados hermanos con --budget 1: un grupo por dir con sus docs y tokens, y sources con los dos"
printf 'docs acme/demo ~/w/a\ndocs acme/demo ~/w/b\n' >"$CONF"
ta="$(sum_tokens "$W/a/")"
tb="$(sum_tokens "$W/b/")"
dt="$(sum_tokens docs/)"
run "$D" index --budget 1 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg W "$W" --argjson ta "$ta" --argjson tb "$tb" --argjson dt "$dt" '
  .groups == [{path: ($W + "/a/"), docs: 2, tokens: $ta}, {path: ($W + "/b/"), docs: 2, tokens: $tb}, {path: "docs/", docs: 1, tokens: $dt}]
  and .sources == [{dir: ($W + "/a"), docs: 2}, {dir: ($W + "/b"), docs: 2}]' >/dev/null || fail "$name: [$out]"
pass "$name"

name="un dir declarado dentro de otro (listado antes): cada doc una vez, sources sub 0 y a con sus docs, y un solo grupo"
printf 'docs acme/demo ~/w/a/sub\ndocs acme/demo ~/w/a\n' >"$CONF"
run "$D" index --budget 0 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg W "$W" '
  (.docs | map(.path)) == ["README.md", "docs/guia.md", ($W + "/a/1.md"), ($W + "/a/sub/2.md")]
  and .sources == [{dir: ($W + "/a/sub"), docs: 0}, {dir: ($W + "/a"), docs: 2}]' >/dev/null || fail "$name: [$out]"
run "$D" index --budget 1 --json
printf '%s' "$out" | jq -e --arg W "$W" '[.groups[].path | select(startswith($W))] == [$W + "/a/"] and (.groups[0].docs == 2)' >/dev/null \
  || fail "$name: (--budget 1) [$out]"
pass "$name"

name="una .wiki no versionada enlazada a un ancestro de un dir declarado: solo rutas .wiki y sources con docs 0"
ln -s "$W" "$D/.wiki"
printf 'docs acme/demo ~/w/a\n' >"$CONF"
run "$D" index --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg W "$W" '
  (.docs | map(.path)) == [".wiki/a/1.md", ".wiki/a/sub/2.md", ".wiki/b/3.md", ".wiki/b/4.md", "README.md", "docs/guia.md"]
  and .sources == [{dir: ($W + "/a"), docs: 0}]' >/dev/null || fail "$name: [$out]"
rm "$D/.wiki"
pass "$name"

name="dir declarado dentro de otro pero symlink a una carpeta de fuera: cada doc una vez, un grupo por dir y --path a él lista su doc"
S="$HOME/s"
mkdir -p "$S/a" "$S/ext"
printf '# Uno\n\nTexto.\n' >"$S/a/1.md"
printf '# Ext\n\nTexto.\n' >"$S/ext/e.md"
ln -s "$S/ext" "$S/a/sub"
printf 'docs acme/demo ~/s/a\ndocs acme/demo ~/s/a/sub\n' >"$CONF"
run "$D" index --budget 0 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e --arg S "$S" '
  (.docs | map(.path)) == ["README.md", "docs/guia.md", ($S + "/a/1.md"), ($S + "/a/sub/e.md")]
  and .sources == [{dir: ($S + "/a"), docs: 1}, {dir: ($S + "/a/sub"), docs: 1}]' >/dev/null || fail "$name: [$out]"
run "$D" index --budget 1 --json
printf '%s' "$out" | jq -e --arg S "$S" '[.groups[] | select(.path | startswith($S)) | [.path, .docs]] == [[($S + "/a/"), 1], [($S + "/a/sub/"), 1]]' >/dev/null \
  || fail "$name: (--budget 1) [$out]"
run "$D" index --path "$S/a/sub" --json
printf '%s' "$out" | jq -e --arg S "$S" '(.docs | map(.path)) == [$S + "/a/sub/e.md"]' >/dev/null || fail "$name: (--path) [$err] [$out]"
pass "$name"

name="con HOME acabado en / ni path ni sources[].dir (ni las rutas de los docs) llevan //"
printf 'docs acme/demo ~/wikis/demo\n' >"$CONF"
rc=0
out="$(cd "$D" && HOME="$HOME/" "$CTX" index --json 2>"$TMP/ctx-err")" || rc=$?
err="$(cat "$TMP/ctx-err")"
check '(.sources | length) == 1 and ([.path, .sources[].dir, .docs[].path] | any(contains("//")) | not)'
pass "$name"

name="--path absoluto: por un symlink que sale del dir declarado o con .. → 4 fuera de los dirs; a un archivo o a algo inexistente → 4 no es un directorio"
# expect4 <--path> <mensaje sin la ruta>
expect4() {
  run "$D" index --path "$1" --json
  [ "$rc" = 4 ] || fail "$name: (--path $1) exit=$rc: [$err]"
  [ "$err" = "th-ctx: $2: $1" ] || fail "$name: (--path $1) stderr: [$err]"
  [ -z "$out" ] || fail "$name: (--path $1) stdout: [$out]"
}
expect4 "$WIKI/enlace" "--path must be relative to the repo root or inside a declared docs dir"
expect4 "$WIKI/guia/../../otra" "--path must be relative to the repo root or inside a declared docs dir"
expect4 "$WIKI/a.md" "--path is not a directory"
expect4 "$WIKI/nope" "--path is not a directory"
pass "$name"

name="dos líneas docs al mismo dir canónico (la segunda por un alias symlink): docs una vez con la ruta de la primera y sources solo con ella"
ln -s "$WIKI" "$HOME/alias"
printf 'docs acme/demo ~/wikis/demo\ndocs acme/demo ~/alias\n' >"$CONF"
run "$D" index --json
check '(.docs | map(.path)) == ["README.md", "docs/guia.md"] + $wd and .sources == [{dir: $w, docs: 5}]'
pass "$name"
