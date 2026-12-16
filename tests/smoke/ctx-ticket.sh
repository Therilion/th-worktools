#!/usr/bin/env bash
# shellcheck disable=SC2016 # los filtros de jq usan variables de jq ($w, $d, etc.), no de bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# run <dir> <args...>: ejecuta th-ctx desde <dir>; deja el exit en $rc, stdout en $out y stderr en $err
run() {
  local d="$1"
  shift
  rc=0
  out="$(cd "$d" && "$CTX" "$@" 2>"$TMP/ctx-err")" || rc=$?
  err="$(cat "$TMP/ctx-err")"
}

# put <repo> <ruta> <línea...>: escribe el archivo, una línea por argumento
put() {
  local f="$1/$2"
  shift 2
  mkdir -p "$(dirname "$f")"
  printf '%s\n' "$@" >"$f"
}

# commit <repo> [mensaje]
commit() {
  local d="$1" msg="${2:-c}"
  git -C "$d" add -A && git -C "$d" commit -q -m "$msg"
}

# new_repo <dir>: repo ficticio vacío
new_repo() { git init -q -b main "$1"; }

# publish <repo> [rama]: commitea y deja refs locales origin/main y origin/HEAD, sin red; cambia a <rama> (por defecto feat)
publish() {
  local d="$1" branch="${2:-feat}"
  commit "$d" init
  git -C "$d" update-ref refs/remotes/origin/main HEAD
  git -C "$d" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  git -C "$d" checkout -q -b "$branch"
}

# check [<args jq>...] <filtro jq>: exit 0 y el filtro es verdadero sobre $out
check() {
  [ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
  printf '%s' "$out" | jq -e "$@" >/dev/null || fail "$name: salida: [$out]"
}

name="la clave sale de la rama (feat/ABC-12-login): ticket en el objeto y booleano en cada documento"
R="$TMP/t1"
new_repo "$R"
put "$R" src/auth.ts uno
put "$R" docs/auth.md '# Auth' '' 'Valida en src/auth.ts.'
put "$R" docs/login.md '# Login' '' 'Diseño de ABC-12.'
publish "$R" feat/ABC-12-login
put "$R" src/auth.ts dos
commit "$R"
run "$R" index --changed --json
check '.ticket == "ABC-12" and (.docs | all(.ticket | type == "boolean")) and (.docs | map([.path, .ticket]) == [["docs/login.md", true], ["docs/auth.md", false]])'
pass "$name"

name="rama sin clave y HEAD separado: ticket null, ningún doc con ticket:true y texto como en v0.2"
R="$TMP/t2"
new_repo "$R"
put "$R" src/x.ts uno
put "$R" docs/a.md '# A' '' 'Ver src/x.ts.'
put "$R" docs/b.md '# B' '' 'Cita ABC-12.'
publish "$R" feat/login
put "$R" src/x.ts dos
put "$R" docs/a.md '# A' '' 'Cambiado y cita src/x.ts.'
commit "$R"
for caso in "rama" "HEAD separado"; do
  if [ "$caso" = "HEAD separado" ]; then
    git -C "$R" checkout -q --detach HEAD
  fi
  run "$R" index --changed --json
  check '.ticket == null and (.docs | all(.ticket == false)) and (.docs | map(.path) == ["docs/a.md"])'
  run "$R" index --changed
  [ "$rc" = 0 ] || fail "$name: ($caso, texto) exit=$rc: [$err]"
  [ -z "$err" ] || fail "$name: ($caso, texto) stderr: [$err]"
  [ "$(printf '%s\n' "$out" | sed -E 's/~[0-9]+/~N/')" = 'docs/a.md  ~N  * 1 ref   A — Cambiado y cita src/x.ts.' ] \
    || fail "$name: ($caso, texto) filas: [$out]"
done
pass "$name"

name="--ticket XYZ-7 explícito gana a la clave de la rama"
R="$TMP/t3"
new_repo "$R"
put "$R" docs/abc.md '# ABC' '' 'Cita ABC-12.'
put "$R" docs/xyz.md '# XYZ' '' 'Cita XYZ-7.'
publish "$R" feat/ABC-12-login
run "$R" index --changed --ticket XYZ-7 --json
check '.ticket == "XYZ-7" and (.docs | map([.path, .ticket]) == [["docs/xyz.md", true]])'
pass "$name"

name="commits de la .wiki y symlinks (raíz o subdirectorio git) marcan solo sus docs; sin clave o sin git no marcan"
R="$TMP/t4"
W4="$HOME/wiki4"
M4="$HOME/mono4"
N4="$HOME/nogit4"
new_repo "$R"
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-wiki
new_repo "$W4"
put "$W4" c.md '# C' '' 'Sin clave en texto.'
commit "$W4" 'init'
put "$W4" a.md '# A' '' 'Sin clave en texto.'
put "$W4" sub/b.md '# B' '' 'Sin clave en texto.'
commit "$W4" 'ABC-12: documenta a y b'
put "$W4" c.md '# C' '' 'Cambio sin clave.'
commit "$W4" 'chore: retoque en c'
ln -s "$W4" "$R/.wiki"
new_repo "$M4"
put "$M4" docs/e.md '# E' '' 'Sin clave en texto.'
commit "$M4" 'init'
put "$M4" e.md '# Fuera' '' 'Archivo fuera de docs.'
put "$M4" docs/d.md '# D' '' 'Sin clave en texto.'
commit "$M4" 'ABC-12: doc en subdirectorio'
ln -s "$M4/docs" "$R/subwiki"
mkdir -p "$N4"
put "$N4" n.md '# N' '' 'Sin clave.'
ln -s "$N4" "$R/nogit"
run "$R" index --changed --json
check '.ticket == "ABC-12" and (.docs | map([.path, .ticket]) == [[".wiki/a.md", true], [".wiki/sub/b.md", true], ["subwiki/d.md", true]])'
[ -z "$err" ] || fail "$name: stderr: [$err]"
pass "$name"

CONF="$HOME/.config/th-worktools/ctx.conf"
mkdir -p "$(dirname "$CONF")"

name="commits de un directorio docs declarado (raíz git) marcan sus documentos con ruta absoluta"
R="$TMP/t5"
D5="$HOME/docs5"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-docs
new_repo "$D5"
put "$D5" otros.md '# Otros' '' 'Sin clave.'
commit "$D5" 'init'
put "$D5" guia.md '# Guía' '' 'Sin clave en texto.'
commit "$D5" 'ABC-12: agrega guía'
printf 'docs acme/demo ~/docs5\n' >"$CONF"
run "$R" index --changed --json
check --arg d "$D5" '.ticket == "ABC-12" and (.docs | map([.path, .ticket]) == [[($d + "/guia.md"), true]])'
pass "$name"

name="dir declarado en subdirectorio git: solo cuentan sus archivos; uno fuera de git se salta en silencio"
R="$TMP/t6"
M6="$HOME/mono6"
N6="$HOME/nogit6"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-sub
new_repo "$M6"
put "$M6" sub/guia.md '# SubGuia' '' 'Sin clave.'
commit "$M6" 'init'
put "$M6" guia.md '# RootGuia' '' 'Fuera de sub.'
put "$M6" sub/dentro.md '# Dentro' '' 'Sin clave en texto.'
commit "$M6" 'ABC-12: toca fuera y dentro'
mkdir -p "$N6"
put "$N6" n.md '# NoGit' '' 'Sin clave.'
printf 'docs acme/demo ~/mono6/sub\ndocs acme/demo ~/nogit6\n' >"$CONF"
run "$R" index --changed --json
check --arg d "$M6/sub" '.ticket == "ABC-12" and (.docs | map([.path, .ticket]) == [[($d + "/dentro.md"), true]])'
[ -z "$err" ] || fail "$name: stderr: [$err]"
pass "$name"

name="con --path .wiki y con --path <dir declarado> (y subdirs) el historial de esa fuente sigue aplicando"
R="$TMP/t7"
W7="$HOME/wiki7"
D7="$HOME/docs7"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-path
new_repo "$W7"
put "$W7" a.md '# A' '' 'Sin clave.'
put "$W7" sub/b.md '# B' '' 'Sin clave.'
commit "$W7" 'ABC-12: wiki'
ln -s "$W7" "$R/.wiki"
new_repo "$D7"
put "$D7" x.md '# X' '' 'Sin clave.'
put "$D7" sub/y.md '# Y' '' 'Sin clave.'
commit "$D7" 'ABC-12: docs'
printf 'docs acme/demo ~/docs7\n' >"$CONF"
run "$R" index --changed --path .wiki --json
check '.docs | map([.path, .ticket]) == [[".wiki/a.md", true], [".wiki/sub/b.md", true]]'
run "$R" index --changed --path .wiki/sub --json
check '.docs | map([.path, .ticket]) == [[".wiki/sub/b.md", true]]'
run "$R" index --changed --path "$D7" --json
check --arg d "$D7" '.docs | map([.path, .ticket]) == [[($d + "/sub/y.md"), true], [($d + "/x.md"), true]]'
run "$R" index --changed --path "$D7/sub" --json
check --arg d "$D7" '.docs | map([.path, .ticket]) == [[($d + "/sub/y.md"), true]]'
pass "$name"

name="la clave solo en el contenido de un documento del repo y de uno declarado: ticket:true sin commits"
R="$TMP/t8"
D8="$HOME/docs8"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" docs/repo.md '# RepoDoc' '' 'Ver ABC-12.'
put "$R" docs/otro.md '# Otro' '' 'Nada.'
publish "$R" feat/ABC-12-content
mkdir -p "$D8"
put "$D8" ext.md '# ExtDoc' '' 'También cita ABC-12.'
put "$D8" nada.md '# Nada' '' 'Sin clave.'
printf 'docs acme/demo ~/docs8\n' >"$CONF"
run "$R" index --changed --json
check --arg d "$D8" '.docs | map([.path, .changed, .ticket, .matches]) == [[($d + "/ext.md"), false, true, []], ["docs/repo.md", false, true, []]]'
pass "$name"

name="un documento borrado por un commit con la clave no sale"
R="$TMP/t9"
W9="$HOME/wiki9"
new_repo "$R"
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-del
new_repo "$W9"
put "$W9" vivo.md '# Vivo' '' 'Sin clave.'
put "$W9" borrado.md '# Borrado' '' 'Sin clave.'
commit "$W9" 'init'
put "$W9" vivo.md '# Vivo' '' 'Actualizado.'
git -C "$W9" rm -q borrado.md
commit "$W9" 'ABC-12: borra borrado.md y actualiza vivo.md'
ln -s "$W9" "$R/.wiki"
printf '' >"$CONF"
run "$R" index --changed --json
check '.docs | map(.path) == [".wiki/vivo.md"]'
pass "$name"

name="sin coincidencias: exit 0, ticket con la clave y docs: []"
R="$TMP/t10"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'Texto sin clave.'
publish "$R" feat/ABC-12-none
run "$R" index --changed --json
check '.ticket == "ABC-12" and .docs == [] and .omitted == 0'
[ -z "$err" ] || fail "$name: (--json) stderr: [$err]"
run "$R" index --changed
[ "$rc" = 0 ] || fail "$name: (texto) exit=$rc: [$err]"
[ -z "$out" ] || fail "$name: (texto) stdout: [$out]"
[ "$err" = "th-ctx: no docs related to the changes against origin/main" ] || fail "$name: (texto) stderr: [$err]"
pass "$name"

name="orden: changed -> ticket -> matches -> ruta"
R="$TMP/t11"
new_repo "$R"
put "$R" src/uno.ts x
put "$R" src/dos.ts x
put "$R" docs/a.md '# A' '' 'uno.ts'
put "$R" docs/b.md '# B' '' 'uno.ts y dos.ts'
put "$R" docs/c.md '# C' '' 'ABC-12 en uno.ts'
put "$R" docs/d.md '# D' '' 'ABC-12'
put "$R" docs/e.md '# E' '' 'dos.ts'
put "$R" docs/x.md '# X' '' 'viejo'
put "$R" docs/y.md '# Y' '' 'viejo'
put "$R" docs/z.md '# Z' '' 'viejo'
publish "$R" feat/ABC-12-sort
put "$R" src/uno.ts y
put "$R" src/dos.ts y
put "$R" docs/x.md '# X' '' 'nuevo'
put "$R" docs/y.md '# Y' '' 'uno.ts y dos.ts'
put "$R" docs/z.md '# Z' '' 'ABC-12 en uno.ts'
commit "$R"
run "$R" index --changed --json
check '.docs | map(.path) == ["docs/z.md", "docs/y.md", "docs/x.md", "docs/c.md", "docs/d.md", "docs/b.md", "docs/a.md", "docs/e.md"]'
pass "$name"

name="texto con clave: marcas *T,  T, *  y    en la columna de dos caracteres"
run "$R" index --changed
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: stderr: [$err]"
want="$(printf '%s\n' \
  'docs/z.md  ~N  *T 1 ref   Z — ABC-12 en uno.ts' \
  'docs/y.md  ~N  *  2 refs  Y — uno.ts y dos.ts' \
  'docs/x.md  ~N  *  0 refs  X — nuevo' \
  'docs/c.md  ~N   T 1 ref   C — ABC-12 en uno.ts' \
  'docs/d.md  ~N   T 0 refs  D — ABC-12' \
  'docs/b.md  ~N     2 refs  B — uno.ts y dos.ts' \
  'docs/a.md  ~N     1 ref   A — uno.ts' \
  'docs/e.md  ~N     1 ref   E — dos.ts')"
[ "$(printf '%s\n' "$out" | sed -E 's/~[0-9]+/~N/')" = "$want" ] || fail "$name: filas: [$out]"
b=$((($(printf '%s\n' "$out" | head -n 2 | wc -c) + 3) / 4))
run "$R" index --changed --budget "$b"
[ "$rc" = 0 ] || fail "$name: (budget) exit=$rc: [$err]"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 2 ] || fail "$name: (budget) esperadas 2 filas: [$out]"
pass "$name"

# expect <exit> <mensaje> <args...>: error con ese exit, la primera línea de stderr exacta y stdout vacío
expect() {
  local want="$1" msg="$2"
  shift 2
  run "$R" "$@"
  [ "$rc" = "$want" ] || fail "$name: ($*) exit=$rc, esperado $want: [$err]"
  [ "$(printf '%s\n' "$err" | head -n 1)" = "$msg" ] || fail "$name: ($*) stderr: [$err]"
  [ -z "$out" ] || fail "$name: ($*) stdout: [$out]"
}

name="--ticket sin --changed -> exit 2 y uso por stderr"
expect 2 "th-ctx: --ticket requires --changed" index --ticket ABC-12
case "$err" in *Usage*) ;; *) fail "$name: stderr sin uso: [$err]" ;; esac
pass "$name"

name="clave inválida (abc-12, ABC12, A-1, vacía, --json o sin valor) -> exit 2"
for k in abc-12 ABC12 A-1; do
  expect 2 "th-ctx: --ticket requires a key like ABC-123, got: $k" index --changed --ticket "$k"
done
expect 2 "th-ctx: --ticket requires a key" index --changed --ticket ""
expect 2 "th-ctx: --ticket requires a key" index --changed --ticket
expect 2 "th-ctx: --ticket requires a key, got option: --json" index --changed --ticket --json
case "$err" in *Usage*) ;; *) fail "$name: stderr sin uso: [$err]" ;; esac
pass "$name"

name="sin --changed el JSON no trae ticket (ni objeto ni documentos)"
run "$R" index --json
check '(has("ticket") | not) and (.docs | length > 0) and (.docs | all(has("ticket") | not))'
pass "$name"

name="dir declarado en subdirectorio git cubierto por .wiki: sources con docs 0 y .wiki/d.md con ticket:true"
R="$TMP/t16"
M16="$HOME/mono16"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-covered
new_repo "$M16"
put "$M16" sub/base.md '# Base' '' 'Sin clave.'
commit "$M16" 'init'
put "$M16" sub/d.md '# D' '' 'Sin clave en texto.'
commit "$M16" 'ABC-12: toca sub/d.md'
ln -s "$M16/sub" "$R/.wiki"
printf 'docs acme/demo ~/mono16/sub\n' >"$CONF"
run "$R" index --changed --json
check --arg d "$M16/sub" '.sources == [{dir: $d, docs: 0}] and (.docs | map([.path, .ticket]) == [[".wiki/d.md", true]])'
pass "$name"

name="merge commits en docs declarado: la clave en el merge marca g.md y los commits de la rama siguen contando"
R="$TMP/t17"
D17="$HOME/docs17"
new_repo "$R"
git -C "$R" remote add origin git@github.com:acme/demo.git
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-merge
new_repo "$D17"
put "$D17" base.md '# Base' '' 'Sin clave.'
commit "$D17" 'init'
git -C "$D17" checkout -q -b pr-guide
put "$D17" g.md '# G' '' 'Sin clave.'
commit "$D17" 'add guide'
git -C "$D17" checkout -q main
git -C "$D17" merge -q --no-ff pr-guide -m 'Merge pull request #3 from acme/ABC-12-guide'
git -C "$D17" checkout -q -b pr-other
put "$D17" h.md '# H' '' 'Sin clave.'
commit "$D17" 'ABC-12: add h'
git -C "$D17" checkout -q main
git -C "$D17" merge -q --no-ff pr-other -m 'Merge pull request #4 from acme/other'
printf 'docs acme/demo ~/docs17\n' >"$CONF"
run "$R" index --changed --json
check --arg d "$D17" '.docs | map([.path, .ticket]) == [[($d + "/g.md"), true], [($d + "/h.md"), true]]'
pass "$name"

name="nombre con comillas (say \"hi\".md) en un commit de la wiki con la clave -> ticket:true"
R="$TMP/t18"
W18="$HOME/wiki18"
new_repo "$R"
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/ABC-12-quote
new_repo "$W18"
put "$W18" 'say "hi".md' '# Hi' '' 'Sin clave en texto.'
put "$W18" $'ctrl\tbad.md' '# Bad' '' 'Con tab en nombre.'
commit "$W18" 'ABC-12: nombre con comillas'
ln -s "$W18" "$R/.wiki"
printf '' >"$CONF"
run "$R" index --changed --json
check '.docs | map([.path, .ticket]) == [[".wiki/say \"hi\".md", true]]'
pass "$name"

name="commit del repo con la clave que toca AGENTS.md y README.md: ticket:true en JSON y marca T en texto"
R="$TMP/t19"
new_repo "$R"
put "$R" README.md '# Repo' '' 'Sin clave en texto.'
commit "$R" 'ABC-12: agrega README'
put "$R" src/x.ts uno
publish "$R" feat/ABC-12-repo
put "$R" AGENTS.md '# Agents' '' 'Sin clave en texto.'
commit "$R" 'ABC-12: agrega AGENTS'
run "$R" index --changed --json
check '.docs | map([.path, .ticket]) == [["AGENTS.md", true], ["README.md", true]]'
run "$R" index --changed
[ "$rc" = 0 ] || fail "$name: (texto) exit=$rc: [$err]"
want="$(printf '%s\n' \
  'AGENTS.md  ~N  *T 0 refs  Agents — Sin clave en texto.' \
  'README.md  ~N   T 0 refs  Repo — Sin clave en texto.')"
[ "$(printf '%s\n' "$out" | sed -E 's/~[0-9]+/~N/')" = "$want" ] || fail "$name: filas: [$out]"
pass "$name"

name="commit del repo con la clave que solo toca código: ningún documento con ticket:true y el código no sale"
R="$TMP/t20"
new_repo "$R"
put "$R" src/x.ts uno
put "$R" docs/a.md '# A' '' 'Ver src/x.ts.'
put "$R" docs/b.md '# B' '' 'Texto.'
publish "$R" feat/ABC-12-code
put "$R" src/x.ts dos
commit "$R" 'ABC-12: toca solo código'
run "$R" index --changed --json
check '.docs | map([.path, .ticket]) == [["docs/a.md", false]]'
pass "$name"

name="con --path docs solo se marcan los documentos del repo bajo docs"
R="$TMP/t21"
new_repo "$R"
put "$R" src/x.ts uno
publish "$R" feat/ABC-12-subdir
put "$R" README.md '# Repo' '' 'Sin clave en texto.'
put "$R" docs/a.md '# A' '' 'Sin clave en texto.'
commit "$R" 'ABC-12: toca README y docs/a.md'
run "$R" index --changed --path docs --json
check '.docs | map([.path, .ticket]) == [["docs/a.md", true]]'
pass "$name"

name="merge de main en la rama: los docs que trajo main no salen con ticket:true"
R="$TMP/t22"
new_repo "$R"
put "$R" docs/other.md '# Other' '' 'Sin clave en texto.'
publish "$R" feat/ABC-12-x
git -C "$R" checkout -q main
put "$R" docs/other.md '# Other' '' 'Editado en main.'
commit "$R" 'docs: edita other'
git -C "$R" checkout -q feat/ABC-12-x
git -C "$R" merge -q --no-ff --no-edit main
run "$R" index --changed --json
check '.ticket == "ABC-12" and (.docs | map([.path, .ticket]) == [["docs/other.md", false]])'
pass "$name"

name="clave ABC-1: no casa ABC-12 ni XABC-1 en historial ni en contenido; sí casa 'ABC-1:' y 'ABC-1' al final de línea"
R="$TMP/t23"
new_repo "$R"
put "$R" README.md '# Repo' '' 'Texto.'
publish "$R" feat/limites
put "$R" docs/h-colon.md '# H1' '' 'Texto.'
commit "$R" 'ABC-1: dos puntos'
put "$R" docs/h-eol.md '# H2' '' 'Texto.'
commit "$R" $'chore: varias lineas\n\nCierra ABC-1\nOtra linea'
put "$R" docs/h-12.md '# H3' '' 'Texto.'
commit "$R" 'ABC-12: otra clave'
put "$R" docs/h-x.md '# H4' '' 'Texto.'
commit "$R" 'XABC-1: otro proyecto'
put "$R" docs/c-colon.md '# C1' '' 'ABC-1: texto.'
put "$R" docs/c-eol.md '# C2' '' 'Ver ABC-1' 'y más.'
put "$R" docs/c-12.md '# C3' '' 'Ver ABC-12.'
put "$R" docs/c-x.md '# C4' '' 'Ver XABC-1 y xABC-1.'
commit "$R" 'docs: contenido'
run "$R" index --changed --ticket ABC-1 --json
check '.docs | map([.path, .ticket]) == [["docs/c-colon.md", true], ["docs/c-eol.md", true], ["docs/h-colon.md", true], ["docs/h-eol.md", true], ["docs/c-12.md", false], ["docs/c-x.md", false], ["docs/h-12.md", false], ["docs/h-x.md", false]]'
pass "$name"
