#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Fixture ficticia: unos pocos documentos que caben de sobra en el presupuesto por defecto.
R="$TMP/ctx"
git init -q -b main "$R"
mkdir -p "$R/docs"
printf '# Demo\n\nProyecto de ejemplo.\n' >"$R/README.md"
printf '# Guía\n\nCómo usar el ejemplo.\n' >"$R/docs/guia.md"
git -C "$R" add -A
git -C "$R" commit -q -m init

# run <dir> <args...>: ejecuta th-ctx desde <dir>; deja el exit en $rc, stdout en $out y stderr en $err
run() {
  local d="$1"
  shift
  rc=0
  out="$(cd "$d" && "$CTX" "$@" 2>"$TMP/ctx-err")" || rc=$?
  err="$(cat "$TMP/ctx-err")"
}

name="sin --budget, --json da budget 4000, grouped false, groups [] y todos los docs"
run "$R" index --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.budget == 4000 and .grouped == false and .groups == [] and (.docs | map(.path) == ["README.md", "docs/guia.md"])' >/dev/null ||
  fail "$name: salida: [$out]"
pass "$name"

name="--budget <n> y --budget 0 salen como número en el campo budget del JSON"
for b in 0 25 4000 007; do
  run "$R" index --budget "$b" --json
  [ "$rc" = 0 ] || fail "$name: (--budget $b) exit=$rc: [$err]"
  want=$((10#$b))
  printf '%s' "$out" | jq -e --argjson w "$want" '.budget == $w' >/dev/null ||
    fail "$name: (--budget $b) salida: [$out]"
done
# el flag va antes o después de --json
run "$R" index --json --budget 0
printf '%s' "$out" | jq -e '.budget == 0' >/dev/null || fail "$name: (--json --budget 0) salida: [$out]"
pass "$name"

name="--budget no cambia las filas de texto: mismo stdout con 0, con un valor y sin flag"
want="$(printf 'README.md  ~7  Demo — Proyecto de ejemplo.\ndocs/guia.md  ~8  Guía — Cómo usar el ejemplo.')"
run "$R" index
[ "$out" = "$want" ] || fail "$name: sin flag: [$out]"
for b in 0 4000 100000; do
  run "$R" index --budget "$b"
  [ "$rc" = 0 ] || fail "$name: (--budget $b) exit=$rc: [$err]"
  [ "$out" = "$want" ] || fail "$name: (--budget $b) filas: [$out]"
  [ -z "$err" ] || fail "$name: (--budget $b) stderr no está vacío: [$err]"
done
pass "$name"

name="--budget vacío, no numérico, negativo, decimal o sin valor → exit 2 con el uso y stdout vacío"
for args in "index --budget abc" "index --budget -1" "index --budget 1.5" "index --budget 1e3" "index --budget 12a" \
  "index --budget" "index --budget --json" "index --json --budget" "index --budget -x"; do
  # shellcheck disable=SC2086
  run "$R" $args
  [ "$rc" = 2 ] || fail "$name: ($args) exit=$rc, esperado 2: [$err]"
  case "$err" in *"th-ctx: "*) ;; *) fail "$name: ($args) falta el mensaje th-ctx: [$err]" ;; esac
  case "$err" in *Usage*) ;; *) fail "$name: ($args) stderr sin uso: [$err]" ;; esac
  [ -z "$out" ] || fail "$name: ($args) stdout no está vacío: [$out]"
done
# el valor vacío no se puede pasar por word splitting
for j in "" "--json"; do
  if [ -n "$j" ]; then run "$R" index --budget "" "$j"; else run "$R" index --budget ""; fi
  [ "$rc" = 2 ] || fail "$name: (--budget \"\" $j) exit=$rc, esperado 2: [$err]"
  case "$err" in *Usage*) ;; *) fail "$name: (--budget \"\" $j) stderr sin uso: [$err]" ;; esac
  [ -z "$out" ] || fail "$name: (--budget \"\" $j) stdout no está vacío: [$out]"
done
run "$R" index --budget abc
case "$err" in "th-ctx: --budget requires a non-negative integer, got: abc"*) ;; *) fail "$name: mensaje: [$err]" ;; esac
pass "$name"

# Fixture ficticia que no cabe en un presupuesto bajo: dos docs en la raíz y subdirectorios con 4 y 1 docs.
G="$TMP/ctx-grp"
git init -q -b main "$G"
mkdir -p "$G/docs/api" "$G/guias" "$G/vacio"
printf '# Demo\n\nProyecto de ejemplo.\n' >"$G/README.md"
printf '# Leeme\n\nNotas para quien llega por primera vez.\n' >"$G/LEEME.md"
printf '# Alfa\n\nPrimer documento de la carpeta docs.\n' >"$G/docs/a.md"
printf '# Beta\n\nSegundo documento de la carpeta docs.\n' >"$G/docs/b.md"
printf '# Equis\n\nReferencia de la interfaz, parte uno.\n' >"$G/docs/api/x.md"
printf '# Ye\n\nReferencia de la interfaz, parte dos.\n' >"$G/docs/api/y.md"
printf '# Uno\n\nUna guía suelta.\n' >"$G/guias/uno.md"
printf 'sin markdown\n' >"$G/vacio/nota.txt"
git -C "$G" add -A
git -C "$G" commit -q -m init

# suma de tokens de los docs bajo un prefijo, leída del índice completo (--budget 0)
sum_tokens() { (cd "$G" && "$CTX" index --budget 0 --json) | jq --arg p "$1" '[.docs[] | select(.path | startswith($p)) | .tokens] | add'; }

name="no cabe: los docs directos siguen como filas y cada subdirectorio es una fila de grupo"
run "$G" index --budget 60 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
dt="$(sum_tokens docs/)"
gt="$(sum_tokens guias/)"
printf '%s' "$out" | jq -e --argjson dt "$dt" --argjson gt "$gt" '
  .budget == 60 and .grouped == true
  and (.docs | map(.path) == ["LEEME.md", "README.md"])
  and .groups == [{path: "docs/", docs: 4, tokens: $dt}, {path: "guias/", docs: 1, tokens: $gt}]' >/dev/null ||
  fail "$name: salida: [$out]"
pass "$name"

name="sin --json agrupado: docs primero y grupos después, fila <dir>/  <n> docs  ~<tokens> y 1 doc en singular"
run "$G" index --budget 60
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
dt="$(sum_tokens docs/)"
gt="$(sum_tokens guias/)"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 4 ] || fail "$name: se esperaban 4 filas: [$out]"
printf '%s\n' "$out" | sed -n 1p | grep -q '^LEEME\.md  ~[0-9]*  Leeme — ' || fail "$name: fila 1: [$out]"
printf '%s\n' "$out" | sed -n 2p | grep -q '^README\.md  ~[0-9]*  Demo — ' || fail "$name: fila 2: [$out]"
[ "$(printf '%s\n' "$out" | sed -n 3p)" = "docs/  4 docs  ~$dt" ] || fail "$name: fila 3: [$out]"
[ "$(printf '%s\n' "$out" | sed -n 4p)" = "guias/  1 doc  ~$gt" ] || fail "$name: fila 4: [$out]"
pass "$name"

name="el costo se mide sobre el texto: cabe si costo <= budget, y --json y texto agrupan igual"
(cd "$G" && "$CTX" index --budget 0 >"$TMP/full.txt")
cost=$((($(wc -c <"$TMP/full.txt") + 3) / 4))
for fmt in text json; do
  for b in "$cost" $((cost - 1)); do
    if [ "$fmt" = json ]; then run "$G" index --budget "$b" --json; got="$(printf '%s' "$out" | jq -r '.grouped')"
    else run "$G" index --budget "$b"; got=false; [ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 4 ] && got=true; fi
    want=false; [ "$b" -lt "$cost" ] && want=true
    [ "$rc" = 0 ] || fail "$name: ($fmt, --budget $b) exit=$rc: [$err]"
    [ "$got" = "$want" ] || fail "$name: ($fmt, --budget $b) agrupado=$got, esperado $want (costo $cost)"
    [ -z "$err" ] || fail "$name: ($fmt, --budget $b) stderr no está vacío: [$err]"
  done
done
pass "$name"

name="no cabe ni agrupado: sale agrupado igual, exit 0 y el aviso exacto en stderr (con y sin --json)"
warn="th-ctx: warning: index exceeds the budget even grouped; narrow it with --path"
run "$G" index --budget 1 --json
[ "$rc" = 0 ] || fail "$name: (--json) exit=$rc: [$err]"
[ "$err" = "$warn" ] || fail "$name: (--json) stderr: [$err]"
printf '%s' "$out" | jq -e '.grouped == true and (.groups | length) == 2' >/dev/null || fail "$name: (--json) salida: [$out]"
run "$G" index --budget 1
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ "$err" = "$warn" ] || fail "$name: stderr: [$err]"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 4 ] || fail "$name: se esperaban 4 filas: [$out]"
pass "$name"

name="agrupado que cabe no avisa: stderr vacío"
run "$G" index --budget 60
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: stderr no está vacío: [$err]"
run "$G" index --budget 60 --json
[ -z "$err" ] || fail "$name: (--json) stderr no está vacío: [$err]"
pass "$name"

name="con --budget 0 nunca se agrupa aunque el índice sea grande"
B="$TMP/ctx-big"
git init -q -b main "$B"
for d in a b c d; do
  mkdir -p "$B/$d"
  for i in 1 2 3 4 5 6 7 8 9 10; do
    printf '# Doc %s%s\n\nTexto largo de relleno para que el índice pese bastante en tokens, sin datos reales.\n' "$d" "$i" >"$B/$d/doc$i.md"
  done
done
run "$B" index --budget 0 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: stderr no está vacío: [$err]"
printf '%s' "$out" | jq -e '.budget == 0 and .grouped == false and .groups == [] and (.docs | length) == 40' >/dev/null ||
  fail "$name: salida: [$out]"
# control: el mismo índice sí se agrupa con un presupuesto bajo
run "$B" index --budget 200 --json
printf '%s' "$out" | jq -e '.grouped == true and (.groups | length) == 4' >/dev/null || fail "$name: control con --budget 200: [$out]"
pass "$name"

name="con --path <dir> agrupa por el primer nivel bajo ese dir y la ruta del grupo es desde la raíz"
run "$G" index --path docs --budget 60 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
at="$(sum_tokens docs/api/)"
printf '%s' "$out" | jq -e --argjson at "$at" '
  .path == "docs" and .grouped == true
  and (.docs | map(.path) == ["docs/a.md", "docs/b.md"])
  and .groups == [{path: "docs/api/", docs: 2, tokens: $at}]' >/dev/null ||
  fail "$name: salida: [$out]"
run "$G" index --path docs --budget 60
[ "$(printf '%s\n' "$out" | sed -n 3p)" = "docs/api/  2 docs  ~$at" ] || fail "$name: fila de grupo en texto: [$out]"
pass "$name"

name="un subdirectorio sin .md no genera grupo ni fila"
run "$G" index --budget 60 --json
printf '%s' "$out" | jq -e '(.groups | map(.path) | index("vacio/")) == null' >/dev/null || fail "$name: json: [$out]"
run "$G" index --budget 60
case "$out" in *vacio*) fail "$name: texto: [$out]" ;; esac
pass "$name"

name="pasar a --path la ruta de un grupo tal como sale (con / final) indexa ese directorio"
run "$G" index --budget 60 --json
[ "$rc" = 0 ] || fail "$name: índice inicial: exit=$rc: [$err]"
grp="$(printf '%s' "$out" | jq -r '.groups[0].path')"
case "$grp" in */) ;; *) fail "$name: se esperaba / final en grupo JSON: [$grp]" ;; esac
run "$G" index --budget 60
tgrp="$(printf '%s\n' "$out" | sed -n '3p' | cut -d' ' -f1)"
[ "$tgrp" = "$grp" ] || fail "$name: grupo en texto [$tgrp] != JSON [$grp]"
run "$G" index --path "$grp" --json
[ "$rc" = 0 ] || fail "$name: (--path $grp --json) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $grp --json) stderr: [$err]"
printf '%s' "$out" | jq -e '.path == "docs" and .grouped == false and .groups == [] and (.docs | map(.path) == ["docs/a.md", "docs/api/x.md", "docs/api/y.md", "docs/b.md"])' >/dev/null ||
  fail "$name: salida: [$out]"
run "$G" index --path "$tgrp"
[ "$rc" = 0 ] || fail "$name: (--path $tgrp) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $tgrp) stderr: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf 'docs/a.md\ndocs/api/x.md\ndocs/api/y.md\ndocs/b.md')" ] ||
  fail "$name: filas: [$out]"
pass "$name"

name="si el grupo tampoco cabe, agrupa por sus subdirectorios con rutas desde la raíz que se vuelven a pasar a --path"
run "$G" index --budget 60 --json
grp1="$(printf '%s' "$out" | jq -r '.groups[0].path')"
run "$G" index --path "$grp1" --budget 60 --json
[ "$rc" = 0 ] || fail "$name: (--path $grp1) exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.grouped == true and (.docs | map(.path) == ["docs/a.md", "docs/b.md"])' >/dev/null ||
  fail "$name: nivel 2: [$out]"
grp2="$(printf '%s' "$out" | jq -r '.groups[0].path')"
case "$grp2" in "$grp1"*/) ;; *) fail "$name: ruta desde la raíz esperada bajo $grp1: [$grp2]" ;; esac
run "$G" index --path "$grp1" --budget 60
tgrp2="$(printf '%s\n' "$out" | sed -n '3p' | cut -d' ' -f1)"
[ "$tgrp2" = "$grp2" ] || fail "$name: texto [$tgrp2] != JSON [$grp2]"
run "$G" index --path "$grp2" --budget 60 --json
[ "$rc" = 0 ] || fail "$name: (--path $grp2 --json) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $grp2 --json) stderr: [$err]"
printf '%s' "$out" | jq -e '.path == "docs/api" and .grouped == false and .groups == [] and (.docs | map(.path) == ["docs/api/x.md", "docs/api/y.md"])' >/dev/null ||
  fail "$name: nivel 3: [$out]"
run "$G" index --path "$tgrp2" --budget 60
[ "$rc" = 0 ] || fail "$name: (--path $tgrp2) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf 'docs/api/x.md\ndocs/api/y.md')" ] ||
  fail "$name: filas nivel 3: [$out]"
pass "$name"

# Fixture ficticia con una .wiki enlazada (symlink no versionado dentro de $HOME) y subcarpeta.
W="$TMP/ctx-wiki"
WIKI_SRC="$HOME/wikibudget"
git init -q -b main "$W"
mkdir -p "$WIKI_SRC/sub"
printf '# Demo\n\nProyecto de ejemplo.\n' >"$W/README.md"
printf '# Wiki A\n\nPágina de entrada de la wiki.\n' >"$WIKI_SRC/a.md"
printf '# Wiki B\n\nPrimera página de subcarpeta.\n' >"$WIKI_SRC/sub/b.md"
printf '# Wiki C\n\nSegunda página de subcarpeta.\n' >"$WIKI_SRC/sub/c.md"
ln -s "$WIKI_SRC" "$W/.wiki"
echo ".wiki" >>"$W/.git/info/exclude"
git -C "$W" add README.md
git -C "$W" commit -q -m init

name="un grupo .wiki/ (symlink no versionado) sale agrupado y al pasar .wiki/ a --path indexa la wiki"
run "$W" index --budget 32 --json
[ "$rc" = 0 ] || fail "$name: índice inicial: exit=$rc: [$err]"
wgrp="$(printf '%s' "$out" | jq -r '.groups[0].path')"
case "$wgrp" in .wiki/) ;; *) fail "$name: se esperaba grupo .wiki/: [$wgrp]" ;; esac
printf '%s' "$out" | jq -e '.grouped == true and (.docs | map(.path) == ["README.md"]) and .groups[0].docs == 3' >/dev/null ||
  fail "$name: salida agrupada: [$out]"
run "$W" index --budget 32
twgrp="$(printf '%s\n' "$out" | sed -n '2p' | cut -d' ' -f1)"
[ "$twgrp" = "$wgrp" ] || fail "$name: texto [$twgrp] != JSON [$wgrp]"
run "$W" index --path "$wgrp" --json
[ "$rc" = 0 ] || fail "$name: (--path $wgrp --json) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $wgrp --json) stderr: [$err]"
printf '%s' "$out" | jq -e '.path == ".wiki" and .grouped == false and .groups == [] and (.docs | map(.path) == [".wiki/a.md", ".wiki/sub/b.md", ".wiki/sub/c.md"])' >/dev/null ||
  fail "$name: wiki indexada: [$out]"
run "$W" index --path "$twgrp"
[ "$rc" = 0 ] || fail "$name: (--path $twgrp) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf '.wiki/a.md\n.wiki/sub/b.md\n.wiki/sub/c.md')" ] ||
  fail "$name: filas de wiki: [$out]"
pass "$name"

name="si .wiki/ tampoco cabe, agrupa en .wiki/<sub>/ y al pasar esa ruta a --path indexa la subcarpeta"
run "$W" index --budget 32 --json
wgrp1="$(printf '%s' "$out" | jq -r '.groups[0].path')"
run "$W" index --path "$wgrp1" --budget 32 --json
[ "$rc" = 0 ] || fail "$name: (--path $wgrp1) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $wgrp1) stderr: [$err]"
printf '%s' "$out" | jq -e '.grouped == true and (.docs | map(.path) == [".wiki/a.md"]) and (.groups | length == 1) and .groups[0].docs == 2' >/dev/null ||
  fail "$name: nivel 2 wiki: [$out]"
wgrp2="$(printf '%s' "$out" | jq -r '.groups[0].path')"
case "$wgrp2" in "$wgrp1"*/) ;; *) fail "$name: ruta esperada bajo $wgrp1: [$wgrp2]" ;; esac
run "$W" index --path "$wgrp1" --budget 32
twgrp2="$(printf '%s\n' "$out" | sed -n '2p' | cut -d' ' -f1)"
[ "$twgrp2" = "$wgrp2" ] || fail "$name: texto [$twgrp2] != JSON [$wgrp2]"
run "$W" index --path "$wgrp2" --budget 32 --json
[ "$rc" = 0 ] || fail "$name: (--path $wgrp2 --json) exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: (--path $wgrp2 --json) stderr: [$err]"
printf '%s' "$out" | jq -e '.path == ".wiki/sub" and .grouped == false and .groups == [] and (.docs | map(.path) == [".wiki/sub/b.md", ".wiki/sub/c.md"])' >/dev/null ||
  fail "$name: subcarpeta wiki: [$out]"
run "$W" index --path "$twgrp2" --budget 32
[ "$rc" = 0 ] || fail "$name: (--path $twgrp2) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf '.wiki/sub/b.md\n.wiki/sub/c.md')" ] ||
  fail "$name: filas subcarpeta wiki: [$out]"
pass "$name"

# Fixture ficticia sin subdirectorios, y otra con nombres de directorio que ordenan distinto con "-" y "/".
F="$TMP/ctx-flat"
git init -q -b main "$F"
for n in uno dos tres; do printf '# Nota %s\n\nTexto de relleno de la nota, sin datos reales.\n' "$n" >"$F/$n.md"; done
git -C "$F" add -A
git -C "$F" commit -q -m init

O="$TMP/ctx-order"
git init -q -b main "$O"
mkdir -p "$O/docs" "$O/docs-v2" "$O/api" "$O/api.v2"
for d in docs docs-v2 api api.v2; do printf '# %s\n\nTexto de relleno del directorio, sin datos reales.\n' "$d" >"$O/$d/a.md"; done
git -C "$O" add -A
git -C "$O" commit -q -m init

name="sin subdirectorios que no cabe: sale sin agrupar, con todos los docs, exit 0 y un aviso propio (texto y --json)"
warn="th-ctx: warning: index exceeds the budget and has no subdirectories to group"
run "$F" index --budget 1 --json
[ "$rc" = 0 ] || fail "$name: (--json) exit=$rc: [$err]"
[ "$err" = "$warn" ] || fail "$name: (--json) stderr: [$err]"
printf '%s' "$out" | jq -e '.budget == 1 and .grouped == false and .groups == [] and (.docs | map(.path) == ["dos.md", "tres.md", "uno.md"])' >/dev/null ||
  fail "$name: (--json) salida: [$out]"
run "$F" index --budget 1
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ "$err" = "$warn" ] || fail "$name: stderr: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf 'dos.md\ntres.md\nuno.md')" ] || fail "$name: filas: [$out]"
pass "$name"

name="el aviso de 'even grouped' sale solo cuando sí hubo grupos"
run "$G" index --budget 1
[ "$err" = "th-ctx: warning: index exceeds the budget even grouped; narrow it with --path" ] || fail "$name: con grupos: [$err]"
case "$err" in *"no subdirectories"*) fail "$name: aviso equivocado con grupos: [$err]" ;; esac
pass "$name"

name="los grupos salen ordenados por su ruta final con / (docs-v2/ antes que docs/, api.v2/ antes que api/ en LC_ALL=C)"
run "$O" index --budget 1 --json
[ "$rc" = 0 ] || fail "$name: exit=$rc"
printf '%s' "$out" | jq -e '.groups | map(.path) == ["api.v2/", "api/", "docs-v2/", "docs/"]' >/dev/null || fail "$name: json: [$out]"
run "$O" index --budget 1
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "$(printf 'api.v2/\napi/\ndocs-v2/\ndocs/')" ] || fail "$name: texto: [$out]"
pass "$name"

name="el JSON sale con las claves en el orden del contrato: root, path, budget, grouped, docs, groups, sources"
for b in 0 1 60; do
  run "$G" index --budget "$b" --json
  [ "$(printf '%s' "$out" | jq -c 'keys_unsorted')" = '["root","path","budget","grouped","docs","groups","sources"]' ] ||
    fail "$name: (--budget $b) claves: [$(printf '%s' "$out" | jq -c 'keys_unsorted')]"
done
pass "$name"

# Fixture ficticia con un directorio cuyo nombre empieza por "-".
D="$TMP/ctx-dash"
git init -q -b main "$D"
mkdir -p "$D/-drafts"
printf '# Raíz\n\nDocumento de la raíz, sin datos reales.\n' >"$D/README.md"
printf '# Borrador\n\nDocumento dentro de un directorio que empieza por guion.\n' >"$D/-drafts/x.md"
git -C "$D" add -A
git -C "$D" commit -q -m init

name="la ruta de un grupo que empieza por - (-drafts/) se pasa tal cual a --path e indexa ese directorio"
run "$D" index --budget 20 --json
[ "$rc" = 0 ] || fail "$name: índice inicial: exit=$rc: [$err]"
dgrp="$(printf '%s' "$out" | jq -r '.groups[0].path')"
[ "$dgrp" = "-drafts/" ] || fail "$name: se esperaba el grupo -drafts/: [$out]"
run "$D" index --budget 20
tdgrp="$(printf '%s\n' "$out" | sed -n '2p' | cut -d' ' -f1)"
[ "$tdgrp" = "$dgrp" ] || fail "$name: texto [$tdgrp] != JSON [$dgrp]"
run "$D" index --path "$dgrp" --json
[ "$rc" = 0 ] || fail "$name: (--path $dgrp --json) exit=$rc: [$err]"
printf '%s' "$out" | jq -e '.path == "-drafts" and .grouped == false and (.docs | map(.path) == ["-drafts/x.md"])' >/dev/null ||
  fail "$name: salida: [$out]"
run "$D" index --path "$tdgrp"
[ "$rc" = 0 ] || fail "$name: (--path $tdgrp) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | cut -d' ' -f1)" = "-drafts/x.md" ] || fail "$name: filas: [$out]"
pass "$name"

name="--path seguido de una opción (--json, --budget) sigue saliendo con 2 y el uso"
for a in "--json" "--budget"; do
  run "$D" index --path "$a"
  [ "$rc" = 2 ] || fail "$name: (--path $a) exit=$rc, esperado 2: [$err]"
  case "$err" in *"th-ctx: --path requires a directory, got option: $a"*Usage*) ;; *) fail "$name: (--path $a) stderr: [$err]" ;; esac
  [ -z "$out" ] || fail "$name: (--path $a) stdout no está vacío: [$out]"
done
pass "$name"
