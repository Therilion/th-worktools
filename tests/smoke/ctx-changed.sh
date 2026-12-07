#!/usr/bin/env bash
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

# commit <repo>
commit() { git -C "$1" add -A && git -C "$1" commit -q -m c; }

# new_repo <dir>: repo ficticio vacío
new_repo() { git init -q -b main "$1"; }

# publish <repo>: commitea y deja refs locales origin/main y origin/HEAD, sin remoto ni red; la rama de trabajo es feat
publish() {
  commit "$1"
  git -C "$1" update-ref refs/remotes/origin/main HEAD
  git -C "$1" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main
  git -C "$1" checkout -q -b feat
}

# check <filtro jq>: exit 0 y el filtro es verdadero sobre $out
check() {
  [ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
  printf '%s' "$out" | jq -e "$1" >/dev/null || fail "$name: salida: [$out]"
}

name="una ruta completa citada entra con matches y base origin/main"
R="$TMP/c1"
new_repo "$R"
put "$R" src/auth.ts uno
put "$R" docs/auth.md '# Auth' '' 'Valida en src/auth.ts.'
put "$R" docs/otro.md '# Otro' '' 'Nada que ver.'
publish "$R"
put "$R" src/auth.ts dos
commit "$R"
run "$R" index --changed --json
check '.base == "origin/main" and (.docs | map([.path, .changed, .matches]) == [["docs/auth.md", false, ["src/auth.ts"]]])'
pass "$name"

name="el nombre solo basta si es único en el repo"
R="$TMP/c2"
new_repo "$R"
put "$R" src/lib/sesion.ts uno
put "$R" docs/sesiones.md '# Sesiones' '' 'La lógica está en sesion.ts.'
publish "$R"
put "$R" src/lib/sesion.ts dos
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/sesiones.md", ["src/lib/sesion.ts"]]]'
pass "$name"

name="un nombre repetido (index.ts) no basta: solo cuenta la ruta"
R="$TMP/c3"
new_repo "$R"
put "$R" src/a/index.ts uno
put "$R" src/b/index.ts uno
put "$R" docs/generico.md '# Genérico' '' 'Cada carpeta tiene su index.ts.'
put "$R" docs/ruta.md '# Ruta' '' 'Ver src/a/index.ts.'
publish "$R"
put "$R" src/a/index.ts dos
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/ruta.md", ["src/a/index.ts"]]]'
pass "$name"

name="un documento añadido o modificado sale con changed:true sin citar nada; uno borrado no sale"
R="$TMP/c4"
new_repo "$R"
put "$R" docs/mod.md '# Mod' '' 'Texto.'
put "$R" docs/borrado.md '# Borrado' '' 'Texto.'
put "$R" docs/quieto.md '# Quieto' '' 'Texto.'
publish "$R"
put "$R" docs/mod.md '# Mod' '' 'Texto nuevo.'
put "$R" docs/nuevo.md '# Nuevo' '' 'Texto.'
git -C "$R" rm -q docs/borrado.md
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .changed, .matches]) == [["docs/mod.md", true, []], ["docs/nuevo.md", true, []]]'
pass "$name"

name="un documento no cuenta como su propia ref"
R="$TMP/c5"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'Texto.'
put "$R" docs/b.md '# B' '' 'Texto.'
publish "$R"
put "$R" docs/a.md '# A' '' 'Soy docs/a.md (a.md) y enlazo docs/b.md.'
put "$R" docs/b.md '# B' '' 'Soy b.md.'
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/a.md", ["docs/b.md"]], ["docs/b.md", []]]'
pass "$name"

name="un archivo sin seguimiento cuenta; un symlink a directorio o un clon anidado sin seguimiento no"
R="$TMP/c6"
new_repo "$R"
put "$R" docs/nuevo.md '# Nuevo' '' 'Habla de src/pago.ts.'
put "$R" docs/enlaces.md '# Enlaces' '' 'La .wiki enlazada y el directorio clon/ no son cambios.'
publish "$R"
put "$R" src/pago.ts uno
mkdir -p "$HOME/wiki6"
put "$HOME/wiki6" pagos.md '# Pagos' '' 'Ver pago.ts.'
ln -s "$HOME/wiki6" "$R/.wiki"
new_repo "$R/clon"
put "$R/clon" x.txt x
run "$R" index --changed --json
check '.docs | map([.path, .changed, .matches]) == [[".wiki/pagos.md", false, ["src/pago.ts"]], ["docs/nuevo.md", false, ["src/pago.ts"]]]'
pass "$name"

name="un archivo borrado cuenta (en un commit o sin commitear)"
R="$TMP/c7"
new_repo "$R"
put "$R" src/viejo.ts uno
put "$R" src/suelto.ts uno
put "$R" docs/a.md '# A' '' 'Usa viejo.ts.'
put "$R" docs/b.md '# B' '' 'Usa src/suelto.ts.'
publish "$R"
git -C "$R" rm -q src/viejo.ts
commit "$R"
rm "$R/src/suelto.ts"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/a.md", ["src/viejo.ts"]], ["docs/b.md", ["src/suelto.ts"]]]'
pass "$name"

name="el nombre viejo de un renombrado cuenta"
R="$TMP/c8"
new_repo "$R"
put "$R" src/antes.ts uno dos tres cuatro cinco
put "$R" docs/a.md '# A' '' 'Usa antes.ts.'
publish "$R"
git -C "$R" mv src/antes.ts src/despues.ts
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/a.md", ["src/antes.ts"]]]' # preparado, sin commitear
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/a.md", ["src/antes.ts"]]]'
pass "$name"

name="orden: primero changed, después más matches y por último la ruta"
R="$TMP/c9"
new_repo "$R"
put "$R" src/uno.ts x
put "$R" src/dos.ts x
put "$R" docs/a.md '# A' '' 'uno.ts'
put "$R" docs/b.md '# B' '' 'uno.ts y dos.ts'
put "$R" docs/c.md '# C' '' 'dos.ts'
put "$R" docs/y.md '# Y' '' 'viejo'
put "$R" docs/z.md '# Z' '' 'viejo'
publish "$R"
put "$R" src/uno.ts y
put "$R" src/dos.ts y
put "$R" docs/y.md '# Y' '' 'nuevo'
put "$R" docs/z.md '# Z' '' 'ahora cita uno.ts'
commit "$R"
run "$R" index --changed --json
check '.docs | map(.path) == ["docs/z.md", "docs/y.md", "docs/b.md", "docs/a.md", "docs/c.md"]'
pass "$name"

name="sin --json cada fila lleva '*' si cambió y '<n> ref(s)' después de los tokens"
run "$R" index --changed
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ -z "$err" ] || fail "$name: stderr: [$err]"
want="$(printf '%s\n' \
  'docs/z.md  ~N  * 1 ref   Z — ahora cita uno.ts' \
  'docs/y.md  ~N  * 0 refs  Y — nuevo' \
  'docs/b.md  ~N    2 refs  B — uno.ts y dos.ts' \
  'docs/a.md  ~N    1 ref   A — uno.ts' \
  'docs/c.md  ~N    1 ref   C — dos.ts')"
[ "$(printf '%s\n' "$out" | sed -E 's/~[0-9]+/~N/')" = "$want" ] || fail "$name: filas: [$out]"
pass "$name"

name="--path limita los documentos, no los archivos cambiados"
R="$TMP/c11"
new_repo "$R"
put "$R" src/fuera.ts x
put "$R" docs/dentro.md '# Dentro' '' 'fuera.ts'
put "$R" otros/no.md '# No' '' 'fuera.ts'
publish "$R"
put "$R" src/fuera.ts y
commit "$R"
run "$R" index --changed --path docs --json
check '.path == "docs" and (.docs | map([.path, .matches]) == [["docs/dentro.md", ["src/fuera.ts"]]])'
pass "$name"

name="lo que no cabe en --budget se recorta desde el final, con omitted y el aviso"
R="$TMP/c9"
run "$R" index --changed
full="$out"
# costo de §6 de las dos primeras filas: bytes de la salida de texto / 4, hacia arriba
b=$((($(printf '%s\n' "$full" | head -n 2 | wc -c) + 3) / 4))
warn="th-ctx: warning: 3 more docs omitted; narrow it with --path"
run "$R" index --changed --budget "$b" --json
check '.omitted == 3 and .grouped == false and .groups == [] and (.docs | map(.path) == ["docs/z.md", "docs/y.md"])'
[ "$err" = "$warn" ] || fail "$name: (--json) stderr: [$err]"
run "$R" index --changed --budget "$b"
[ "$out" = "$(printf '%s\n' "$full" | head -n 2)" ] || fail "$name: filas: [$out]"
[ "$err" = "$warn" ] || fail "$name: stderr: [$err]"
pass "$name"

name="--budget 0 no recorta; con un presupuesto mínimo tampoco se agrupa"
run "$R" index --changed --budget 0 --json
check '.omitted == 0 and (.docs | length) == 5'
[ -z "$err" ] || fail "$name: stderr: [$err]"
run "$R" index --changed --budget 1 --json
check '.omitted == 5 and .docs == [] and .grouped == false and .groups == []'
[ "$err" = "th-ctx: warning: 5 more docs omitted; narrow it with --path" ] || fail "$name: stderr: [$err]"
pass "$name"

name="sin cambios o sin coincidencias: docs [] con exit 0 y el aviso solo sin --json"
msg="th-ctx: no docs related to the changes against origin/main"
R="$TMP/c14"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'Texto.'
publish "$R"
for caso in "sin cambios" "sin coincidencias"; do
  if [ "$caso" = "sin coincidencias" ]; then
    put "$R" src/nadie.ts x
    commit "$R"
  fi
  run "$R" index --changed --json
  check '.docs == [] and .omitted == 0'
  [ -z "$err" ] || fail "$name: ($caso, --json) stderr: [$err]"
  run "$R" index --changed
  [ "$rc" = 0 ] || fail "$name: ($caso) exit=$rc: [$err]"
  [ -z "$out" ] || fail "$name: ($caso) stdout: [$out]"
  [ "$err" = "$msg" ] || fail "$name: ($caso) stderr: [$err]"
done
pass "$name"

name="--base dev compara contra origin/dev"
R="$TMP/c15"
new_repo "$R"
put "$R" src/a.ts x
put "$R" src/b.ts x
put "$R" docs/a.md '# A' '' 'a.ts'
put "$R" docs/b.md '# B' '' 'b.ts'
publish "$R"
put "$R" src/a.ts y
commit "$R"
git -C "$R" update-ref refs/remotes/origin/dev HEAD
put "$R" src/b.ts y
commit "$R"
run "$R" index --changed --base dev --json
check '.base == "origin/dev" and (.docs | map(.path) == ["docs/b.md"])'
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

name="sin origin/HEAD, o con origin/HEAD apuntando a una ref que no existe: exit 4 pidiendo --base"
msg="th-ctx: no default branch for origin; pass --base"
git -C "$R" symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/borrada
expect 4 "$msg" index --changed
git -C "$R" symbolic-ref --delete refs/remotes/origin/HEAD
expect 4 "$msg" index --changed --json
pass "$name"

name="--base sin ref local (rama inexistente, local sin traer o expresión): exit 4"
git -C "$R" branch solo-local
for b in nada solo-local 'dev~1'; do
  expect 4 "th-ctx: no local ref for base: origin/$b" index --changed --base "$b"
done
pass "$name"

name="sin merge-base entre la base y HEAD: exit 4 con el motivo"
git -C "$R" update-ref refs/remotes/origin/ajena "$(git -C "$R" commit-tree -m ajena "$(git -C "$R" mktree </dev/null)")"
expect 4 "th-ctx: no merge base between origin/ajena and HEAD (unrelated histories or shallow clone?)" index --changed --base ajena --json
pass "$name"

name="--base sin --changed, sin valor o con una opción como valor: exit 2 con el uso"
expect 2 "th-ctx: --base requires --changed" index --base dev
expect 2 "th-ctx: --base requires a branch name" index --changed --base
expect 2 "th-ctx: --base requires a branch name" index --changed --base ""
expect 2 "th-ctx: --base requires a branch name, got option: --json" index --changed --base --json
case "$err" in *Usage*) ;; *) fail "$name: stderr sin uso: [$err]" ;; esac
pass "$name"

name="--changed no escribe nada: árbol, índice de git y git status quedan iguales"
R="$TMP/c20"
new_repo "$R"
put "$R" src/a.ts x
put "$R" docs/a.md '# A' '' 'a.ts'
publish "$R"
put "$R" src/a.ts y
put "$R" src/nuevo.ts x
touch -t 200001010000 "$R/docs/a.md" # índice desactualizado: un git diff sin --no-optional-locks lo reescribiría
snapshot() {
  (cd "$R" && find . -type f -exec cksum {} + | LC_ALL=C sort && git --no-optional-locks status --porcelain)
}
before="$(snapshot)"
run "$R" index --changed --json
check '.docs | map([.path, .changed]) == [["docs/a.md", false]]' # tocado sin cambiar el contenido no cuenta
run "$R" index --changed
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ "$(snapshot)" = "$before" ] || fail "$name: el repo cambió"
pass "$name"

name="lo que está sin seguimiento bajo .codegraph/ no cuenta como cambiado"
R="$TMP/a1"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'Ver .codegraph/.gitignore y el .gitignore.'
publish "$R"
put "$R" .codegraph/.gitignore '*' '!.gitignore'
run "$R" index --changed --json
check '.docs == []'
pass "$name"

name="el bump de un submódulo (sin preparar, preparado o commiteado) no cuenta como cambiado"
R="$TMP/a2"
new_repo "$R"
new_repo "$R/api"
git -C "$R/api" commit -q --allow-empty -m uno
put "$R" docs/a.md '# A' '' 'Usa the api client.'
git -C "$R" -c advice.addEmbeddedRepo=false add api 2>/dev/null
publish "$R"
git -C "$R/api" commit -q --allow-empty -m dos
run "$R" index --changed --json
check '.docs == []'
git -C "$R" add api
run "$R" index --changed --json
check '.docs == []'
git -C "$R" commit -q -m bump
run "$R" index --changed --json
check '.docs == []'
pass "$name"

name="un symlink sin seguimiento, roto o a un archivo, no cuenta como cambiado"
R="$TMP/a3"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'La .wiki y enlace.ts.'
put "$R" src/real.ts x
publish "$R"
ln -s "$HOME/no-existe" "$R/.wiki"
ln -s src/real.ts "$R/enlace.ts"
run "$R" index --changed --json
check '.docs == []'
pass "$name"

name="origin/HEAD que apunta fuera de refs/remotes/origin/ sale con 4 pidiendo --base"
R="$TMP/a4"
new_repo "$R"
put "$R" docs/a.md '# A' '' 'Texto.'
publish "$R"
git -C "$R" update-ref refs/remotes/otro/main HEAD
for destino in refs/heads/main refs/remotes/otro/main; do
  git -C "$R" symbolic-ref refs/remotes/origin/HEAD "$destino"
  expect 4 "th-ctx: no default branch for origin; pass --base" index --changed
done
pass "$name"

name="matches reemplaza los caracteres de control C1 por espacios, como title y summary"
R="$TMP/a5"
new_repo "$R"
c1="$(printf 'a\302\233b.ts')"
put "$R" "src/$c1" x
put "$R" docs/a.md '# A' '' "Ver src/$c1."
publish "$R"
put "$R" "src/$c1" y
run "$R" index --changed --json
check '.docs | map(.matches) == [["src/a b.ts"]]'
pass "$name"

name="los commits que origin/main recibió después de crear la rama no cuentan"
R="$TMP/b6"
new_repo "$R"
put "$R" src/solo-main.ts x
put "$R" src/mio.ts x
put "$R" docs/main.md '# Main' '' 'solo-main.ts'
put "$R" docs/mio.md '# Mio' '' 'mio.ts'
publish "$R"
put "$R" src/mio.ts y
commit "$R"
git -C "$R" checkout -q main
put "$R" src/solo-main.ts y
commit "$R"
git -C "$R" update-ref refs/remotes/origin/main HEAD
git -C "$R" checkout -q feat
run "$R" index --changed --json
check '.docs | map(.path) == ["docs/mio.md"]'
pass "$name"

name="un archivo de la raíz es patrón solo si su nombre es único; si cambió un documento, sigue con changed:true"
R="$TMP/c1a"
new_repo "$R"
put "$R" README.md '# Raíz' '' 'Texto.'
put "$R" sub/README.md '# Sub' '' 'Texto.'
put "$R" Makefile x
put "$R" docs/a.md '# A' '' 'Lee README.md y usa el Makefile.'
publish "$R"
put "$R" README.md '# Raíz' '' 'Nuevo.'
put "$R" Makefile y
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .changed, .matches]) == [["README.md", true, []], ["docs/a.md", false, ["Makefile"]]]'
pass "$name"

name="una coincidencia dentro de otra ruta no cuenta (monorepo); al inicio o tras otro carácter sí"
R="$TMP/c1b"
new_repo "$R"
put "$R" package.json x
put "$R" src/index.ts x
put "$R" packages/x/src/index.ts x
put "$R" docs/web.md '# Web' '' 'Ver packages/web/package.json y mypackage.json.'
put "$R" docs/anidada.md '# Anidada' '' 'Ver packages/x/src/index.ts.'
put "$R" docs/inicio.md '# Inicio' '' 'src/index.ts arranca todo.'
put "$R" docs/raiz.md '# Raíz' '' "Primero packages/web/package.json; luego edita \`package.json\`."
publish "$R"
put "$R" package.json y
put "$R" src/index.ts y
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/inicio.md", ["src/index.ts"]], ["docs/raiz.md", ["package.json"]]]'
pass "$name"

name="un nombre con metacaracteres de regex sigue coincidiendo, también pasado el primer bloque de 50 patrones"
R="$TMP/c2re"
new_repo "$R"
put "$R" 'src/a+b[1].ts' x
put "$R" 'src/(x)^$.{2}?*|\d.ts' x
put "$R" docs/meta.md '# Meta' '' 'Ver a+b[1].ts y src/(x)^$.{2}?*|\d.ts.'
put "$R" docs/ultimo.md '# Ultimo' '' 'Ver gen/f9.ts.'
i=0
while [ "$i" -lt 60 ]; do i=$((i + 1)); put "$R" "gen/f$i.ts" x; done
publish "$R"
put "$R" 'src/a+b[1].ts' y
put "$R" 'src/(x)^$.{2}?*|\d.ts' y
i=0
while [ "$i" -lt 60 ]; do i=$((i + 1)); put "$R" "gen/f$i.ts" y; done
commit "$R"
run "$R" index --changed --json
check '.docs | map([.path, .matches]) == [["docs/meta.md", ["src/(x)^$.{2}?*|\\d.ts", "src/a+b[1].ts"]], ["docs/ultimo.md", ["gen/f9.ts"]]]'
pass "$name"

name="una ruta citada con prefijo relativo (./, ../ o / inicial) cuenta; dentro de otra ruta o de una URL no"
R="$TMP/c1rel"
new_repo "$R"
put "$R" src/auth.ts x
put "$R" docs/barra.md '# Barra' '' '/src/auth.ts'
put "$R" docs/enlace.md '# Enlace' '' 'Ver [auth](../src/auth.ts).'
put "$R" docs/punto.md '# Punto' '' 'Ver ./src/auth.ts'
put "$R" docs/sub/doble.md '# Doble' '' '../../src/auth.ts'
put "$R" docs/no.md '# No' '' 'a/./src/auth.ts a/../src/auth.ts x//src/auth.ts .../src/auth.ts' 'https://example.com/blob/main/src/auth.ts'
publish "$R"
put "$R" src/auth.ts y
commit "$R"
run "$R" index --changed --json
check '.docs | map(.path) == ["docs/barra.md", "docs/enlace.md", "docs/punto.md", "docs/sub/doble.md"]'
pass "$name"
