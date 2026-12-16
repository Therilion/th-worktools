#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Fixture: repo con markdown en la raíz, docs/, una .wiki enlazada (symlink a un directorio fuera del repo y sin trackear),
# directorios podados (también las carpetas de agentes), un .env.md y varios casos de título y resumen en cases/.
R="$TMP/ctx"
WIKI="$HOME/wikisrc"
git init -q -b main "$R"
mkdir -p "$R/docs/build" "$R/cases" "$R/node_modules" "$R/dist" "$R/sub/dir" "$WIKI/sub" \
  "$R/.agents/skills/s" "$R/.cursor/rules" "$R/.opencode/skills/s"
touch "$R/sub/dir/.keep"
printf '# Demo\n\nProyecto de ejemplo.\n' > "$R/README.md"
printf '# Guía\n\nCómo empezar.\n' > "$R/docs/guide.md"
printf '# Referencia\n\nLa API.\n' > "$R/docs/ref.mdx"
printf '# Podado\n\nNo debe salir.\n' > "$R/node_modules/x.md"
printf '# Podado\n\nNo debe salir.\n' > "$R/docs/build/z.md"
printf '# Podado\n\nNo debe salir.\n' > "$R/dist/y.md"
for d in .agents/skills/s .cursor/rules .opencode/skills/s; do printf '# Skill\n\nNo debe salir.\n' > "$R/$d/SKILL.md"; done
printf '# Secreto\n\nNo debe salir.\n' > "$R/.env.md"
printf '# Wiki A\n\nPágina de la wiki.\n' > "$WIKI/a.md"
printf '# Wiki B\n\nPágina anidada.\n' > "$WIKI/sub/b.md"
ln -s "$WIKI" "$R/.wiki"
echo ".wiki" >> "$R/.git/info/exclude"

: > "$R/cases/empty.md"
printf 'Texto uno.\n| tabla |\nTexto dos.\n' > "$R/cases/endskip.md"
exact160="$(printf 'b%.0s' $(seq 160))"
printf '%s\n' "$exact160" > "$R/cases/exact.md"
printf -- '---\ntitle: "Mi guía"\n---\n\nCuerpo del front matter.\n' > "$R/cases/fm-double.md"
printf -- "---\ntitle: 'Mi guía'\n---\n\nCuerpo.\n" > "$R/cases/fm-single.md"
printf -- '---\ntitle: Del front matter\n---\n\n# Otro\n\nCuerpo.\n' > "$R/cases/fm-wins.md"
printf '# Encabezado\n\nTexto del párrafo.\n' > "$R/cases/heading.md"
long200="$(printf 'á%.0s' $(seq 200))"
printf '%s\n' "$long200" > "$R/cases/long.md"
printf 'uno\ndos' > "$R/cases/nonl.md"
# shellcheck disable=SC2016 # las comillas invertidas son del markdown, no una expansión
printf '# Solo\n\n```\ncódigo\n```\n' > "$R/cases/nopara.md"
printf 'Solo texto sin título.\n' > "$R/cases/notitle.md"
printf '> Cita línea uno\n> línea dos\n>\n> segundo bloque\n' > "$R/cases/quote.md"
# 7 + 1 + 34 = 42 bytes: 42/4 = 10.5 sube a 11
printf '# Size\n\nabcdefghijklmnopqrstuvwxyz0123456\n' > "$R/cases/size.md"
cat > "$R/cases/skip.md" <<'MD'
# Título

<!-- comentario
multilínea -->

![logo](x.png)

[![badge](a.svg)](http://x)

```sh
# no soy título
echo hi
```

| a | b |
|---|---|
| 1 | 2 |

Primer párrafo real.
Sigue aquí.

Segundo párrafo.
MD
git -C "$R" add -A
git -C "$R" commit -q -m init

EXPECTED_PATHS='.wiki/a.md
.wiki/sub/b.md
README.md
cases/empty.md
cases/endskip.md
cases/exact.md
cases/fm-double.md
cases/fm-single.md
cases/fm-wins.md
cases/heading.md
cases/long.md
cases/nonl.md
cases/nopara.md
cases/notitle.md
cases/quote.md
cases/size.md
cases/skip.md
docs/guide.md
docs/ref.mdx'

# campo $2 del documento $1 en el JSON de $J
field() { printf '%s' "$J" | jq -r --arg p "$1" --arg f "$2" '.docs[] | select(.path == $p) | .[$f]'; }

name="index --json desde un subdirectorio da root, path, budget, grouped y groups"
J="$(cd "$R/sub/dir" && "$CTX" index --json)" || fail "$name: th-ctx falló"
[ "$(printf '%s' "$J" | jq -c '[.root, .path, .budget, .grouped, .groups]')" = "[\"$R\",\".\",4000,false,[]]" ] \
  || fail "$name: cabecera inesperada: $(printf '%s' "$J" | jq -c 'del(.docs)')"
pass "$name"

name="docs son los .md/.mdx de la raíz, docs/ y la .wiki, por ruta, sin podados (tampoco .agents, .cursor ni .opencode) ni .env*"
got="$(printf '%s' "$J" | jq -r '.docs[].path')"
[ "$got" = "$EXPECTED_PATHS" ] || fail "$name: [$got]"
pass "$name"

name="desde un worktree, root es el worktree"
git -C "$R" worktree add -q "$TMP/ctx-wt" -b wt
out="$(cd "$TMP/ctx-wt" && "$CTX" index --json)" || fail "$name: th-ctx falló"
[ "$(printf '%s' "$out" | jq -r '.root')" = "$TMP/ctx-wt" ] || fail "$name: root: $(printf '%s' "$out" | jq -r '.root')"
printf '%s' "$out" | jq -e '[.docs[].path] | index("README.md") != null and index(".wiki/a.md") == null' >/dev/null \
  || fail "$name: docs inesperados"
pass "$name"

name="lines y tokens de un documento de tamaño conocido"
[ "$(field cases/size.md lines)" = 3 ] || fail "$name: lines=$(field cases/size.md lines)"
[ "$(field cases/size.md tokens)" = 11 ] || fail "$name: tokens=$(field cases/size.md tokens)"
[ "$(field cases/nonl.md lines)" = 2 ] || fail "$name: última línea sin salto: $(field cases/nonl.md lines)"
[ "$(field cases/empty.md lines)" = 0 ] || fail "$name: archivo vacío"
pass "$name"

name="title del front matter, sin las comillas que envuelven el valor"
[ "$(field cases/fm-double.md title)" = "Mi guía" ] || fail "$name: dobles: $(field cases/fm-double.md title)"
[ "$(field cases/fm-single.md title)" = "Mi guía" ] || fail "$name: simples: $(field cases/fm-single.md title)"
[ "$(field cases/fm-wins.md title)" = "Del front matter" ] || fail "$name: gana al encabezado: $(field cases/fm-wins.md title)"
pass "$name"

name="title del primer # si no hay front matter"
[ "$(field cases/heading.md title)" = "Encabezado" ] || fail "$name: $(field cases/heading.md title)"
[ "$(field cases/skip.md title)" = "Título" ] || fail "$name: un # dentro de un bloque de código no cuenta: $(field cases/skip.md title)"
pass "$name"

name="title del nombre sin extensión si no hay ninguno"
[ "$(field cases/notitle.md title)" = "notitle" ] || fail "$name: $(field cases/notitle.md title)"
[ "$(field docs/ref.mdx title)" = "Referencia" ] || fail "$name: mdx: $(field docs/ref.mdx title)"
[ "$(field cases/empty.md title)" = "empty" ] || fail "$name: vacío: $(field cases/empty.md title)"
pass "$name"

name="summary salta encabezados, código, comentarios, badges, imágenes y tablas"
[ "$(field cases/skip.md summary)" = "Primer párrafo real. Sigue aquí. · Segundo párrafo." ] || fail "$name: [$(field cases/skip.md summary)]"
[ "$(field cases/endskip.md summary)" = "Texto uno. · Texto dos." ] || fail "$name: una tabla corta el párrafo: [$(field cases/endskip.md summary)]"
pass "$name"

name="summary quita el > de las citas y une el párrafo en una línea"
[ "$(field cases/quote.md summary)" = "Cita línea uno línea dos · segundo bloque" ] || fail "$name: [$(field cases/quote.md summary)]"
[ "$(field cases/nonl.md summary)" = "uno dos" ] || fail "$name: [$(field cases/nonl.md summary)]"
pass "$name"

name="summary cortado a 160 caracteres con …, también con acentos"
want160="$(printf 'á%.0s' $(seq 160))…"
[ "$(field cases/long.md summary)" = "$want160" ] || fail "$name: [$(field cases/long.md summary)]"
[ "$(field cases/exact.md summary)" = "$exact160" ] || fail "$name: 160 exactos no se cortan"
pass "$name"

name="summary vacío sin párrafo, también en un archivo vacío"
[ -z "$(field cases/nopara.md summary)" ] || fail "$name: [$(field cases/nopara.md summary)]"
[ -z "$(field cases/empty.md summary)" ] || fail "$name: vacío: [$(field cases/empty.md summary)]"
pass "$name"

name="sin --json: una fila por documento, en el mismo orden"
rows="$(cd "$R/sub/dir" && "$CTX" index 2>/dev/null)" || fail "$name: th-ctx falló"
[ "$(printf '%s\n' "$rows" | cut -d' ' -f1)" = "$EXPECTED_PATHS" ] || fail "$name: rutas/orden: [$rows]"
printf '%s\n' "$rows" | grep -qxF 'README.md  ~7  Demo — Proyecto de ejemplo.' || fail "$name: fila de README: [$rows]"
printf '%s\n' "$rows" | grep -qxF 'cases/empty.md  ~0  empty' || fail "$name: sin resumen va solo el título: [$rows]"
pass "$name"

name="--path .wiki: solo los documentos de la .wiki, con path .wiki"
out="$(cd "$R/sub/dir" && "$CTX" index --path .wiki --json)" || fail "$name: th-ctx falló"
[ "$(printf '%s' "$out" | jq -r '.path')" = ".wiki" ] || fail "$name: path"
[ "$(printf '%s' "$out" | jq -r '.docs[].path')" = ".wiki/a.md
.wiki/sub/b.md" ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ "$(cd "$R" && "$CTX" index --path .wiki/ | cut -d' ' -f1)" = ".wiki/a.md
.wiki/sub/b.md" ] || fail "$name: filas con barra final"
pass "$name"

name="un bucle de symlinks versionado no se sigue: exit 0 y solo los documentos reales"
L="$TMP/loopy"
git init -q -b main "$L"
printf '# Bucle\n\nTexto.\n' > "$L/a.md"
ln -s . "$L/self"
git -C "$L" add a.md self
errf="$TMP/loop.err"
out="$(cd "$L" && "$CTX" index --json 2>"$errf")" || fail "$name: salió distinto de 0: $(cat "$errf")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["a.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ ! -s "$errf" ] || fail "$name: stderr no está vacío: $(cat "$errf")"
pass "$name"

name="un bucle de symlinks no versionado (al propio repo) no se sigue, avisa y sale con exit 0"
git -C "$L" rm -q --cached self
out="$(cd "$L" && "$CTX" index --json 2>"$errf")" || fail "$name: salió distinto de 0: $(cat "$errf")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["a.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
# shellcheck disable=SC2016 # $HOME va literal en el aviso
[ "$(cat "$errf")" = 'th-ctx: warning: not following self: its target must be inside $HOME and must not contain the repo' ] || fail "$name: stderr: [$(cat "$errf")]"
pass "$name"

# --- fixture de casos límite del extractor ---
E="$TMP/edge"
git init -q -b main "$E"
# shellcheck disable=SC2016 # las comillas invertidas son del markdown, no una expansión
printf '> ```sh\n> npm i\n> ```\n\n# Real Title\n\nReal paragraph.\n' > "$E/quote-fence.md"
# shellcheck disable=SC2016 # idem
printf '```js\ncode\n~~~\n# Not title\n```\n\n# Real\n\nPara.\n' > "$E/fence-tilde-in-backtick.md"
printf '~~~\n```\n# Not title\n~~~\n\n# Real\n\nPara.\n' > "$E/fence-backtick-in-tilde.md"
edge() { (cd "$E" && "$CTX" index --json) | jq -r --arg p "$1" --arg f "$2" '.docs[] | select(.path == $p) | .[$f]'; }

name="un bloque de código dentro de una cita abre y cierra"
[ "$(edge quote-fence.md title)" = "Real Title" ] || fail "$name: title=[$(edge quote-fence.md title)]"
[ "$(edge quote-fence.md summary)" = "Real paragraph." ] || fail "$name: summary=[$(edge quote-fence.md summary)]"
pass "$name"

name="un bloque de código solo lo cierra el mismo tipo de marcador"
[ "$(edge fence-tilde-in-backtick.md title)" = "Real" ] || fail "$name: ~~~ dentro de un bloque de comillas invertidas: title=[$(edge fence-tilde-in-backtick.md title)]"
[ "$(edge fence-tilde-in-backtick.md summary)" = "Para." ] || fail "$name: ~~~ dentro de un bloque de comillas invertidas: summary=[$(edge fence-tilde-in-backtick.md summary)]"
[ "$(edge fence-backtick-in-tilde.md title)" = "Real" ] || fail "$name: comillas invertidas dentro de un bloque ~~~: title=[$(edge fence-backtick-in-tilde.md title)]"
[ "$(edge fence-backtick-in-tilde.md summary)" = "Para." ] || fail "$name: comillas invertidas dentro de un bloque ~~~: summary=[$(edge fence-backtick-in-tilde.md summary)]"
pass "$name"

name="un .md ilegible se salta con un aviso por stderr y el resto del índice sale con exit 0"
if [ "$(id -u)" = 0 ]; then
  echo "skip - $name (root lee todo)"
else
  U="$TMP/unreadable"
  git init -q -b main "$U"
  printf '# Bueno\n\nSe lee.\n' > "$U/ok.md"
  printf '# Cerrado\n\nNo se lee.\n' > "$U/secret.md"
  chmod 000 "$U/secret.md"
  rc=0
  out="$(cd "$U" && "$CTX" index --json 2>"$TMP/unreadable.err")" || rc=$?
  [ "$rc" = 0 ] || fail "$name: exit=$rc: $(cat "$TMP/unreadable.err")"
  [ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["ok.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
  [ "$(cat "$TMP/unreadable.err")" = "th-ctx: warning: cannot read secret.md" ] || fail "$name: stderr: [$(cat "$TMP/unreadable.err")]"
  # si ninguno se puede leer, awk no debe quedarse leyendo stdin
  chmod 000 "$U/ok.md"
  out="$(cd "$U" && "$CTX" index --json 2>/dev/null </dev/zero | head -c 100000)" || fail "$name: todos ilegibles: falló"
  printf '%s' "$out" | jq -e '.docs == []' >/dev/null || fail "$name: todos ilegibles: docs: [$out]"
  chmod 644 "$U/ok.md" "$U/secret.md"
fi
pass "$name"

name="--path se normaliza: ./docs, docs/., docs/ y docs// dan path docs y rutas docs/…"
for p in ./docs docs/. docs/ docs// ./docs/./ docs/./; do
  out="$(cd "$R/sub/dir" && "$CTX" index --path "$p" --json)" || fail "$name: ($p) th-ctx falló"
  [ "$(printf '%s' "$out" | jq -r '.path')" = "docs" ] || fail "$name: ($p) path=$(printf '%s' "$out" | jq -r '.path')"
  [ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["docs/guide.md","docs/ref.mdx"]' ] || fail "$name: ($p) docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
done
[ "$(cd "$R" && "$CTX" index --path docs/. | cut -d' ' -f1)" = "docs/guide.md
docs/ref.mdx" ] || fail "$name: filas con docs/."
for p in ./ ./.; do
  [ "$(cd "$R" && "$CTX" index --path "$p" --json | jq -r '.path')" = "." ] || fail "$name: ($p) no da path ."
done
pass "$name"

name="el prune solo se aplica por debajo del directorio de --path: --path dist lista sus documentos"
out="$(cd "$R" && "$CTX" index --path dist --json)" || fail "$name: th-ctx falló"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["dist/y.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
# un directorio podado por debajo de --path sigue podado (docs/build/z.md no sale)
[ "$(cd "$R" && "$CTX" index --path docs --json | jq -c '[.docs[].path]')" = '["docs/guide.md","docs/ref.mdx"]' ] || fail "$name: docs/build no se podó"
pass "$name"

# --- symlinks: solo se siguen los no versionados y nunca los anidados ---
OUTSIDE="$TMP/outside"
WIKI2="$HOME/wiki2"
S="$TMP/sym"
mkdir -p "$OUTSIDE/sub" "$WIKI2/sub" "$S/docs" "$HOME/notes"
printf '# Fuera\n\nNo debe salir.\n' > "$OUTSIDE/secret.md"
printf '# Honda\n\nNo debe salir.\n' > "$OUTSIDE/sub/deep.md"
printf '# Wiki A\n\nPágina de la wiki.\n' > "$WIKI2/a.md"
printf '# Wiki B\n\nPágina anidada.\n' > "$WIKI2/sub/b.md"
ln -s "$OUTSIDE" "$WIKI2/escape"
ln -s "$OUTSIDE/secret.md" "$WIKI2/inner.md"
git init -q -b main "$S"
printf '# Inicio\n\nRaíz.\n' > "$S/README.md"
ln -s "$OUTSIDE" "$S/docs/home"
ln -s "$OUTSIDE/secret.md" "$S/docs/leak.md"
git -C "$S" add README.md docs/home docs/leak.md
git -C "$S" commit -q -m init
ln -s "$WIKI2" "$S/.wiki"
printf '# Referencia\n\nDentro de HOME.\n' > "$HOME/notes/ref-src.md"
ln -s "$HOME/notes/ref-src.md" "$S/ref.md"
ln -s "$TMP/no-existe" "$S/roto.md"
sym_paths() { (cd "$S" && "$CTX" index "$@" --json) | jq -c '[.docs[].path]'; }

name="un symlink versionado a un directorio de fuera no se sigue"
got="$(sym_paths)"
case "$got" in *home*|*deep*) fail "$name: se siguió docs/home: $got" ;; esac
pass "$name"

name="un symlink versionado a un .md de fuera no se lista"
case "$got" in *leak.md*) fail "$name: se listó docs/leak.md: $got" ;; esac
pass "$name"

name="un symlink dentro de la .wiki (anidado, no versionado en el repo) no se sigue"
case "$got" in *escape*|*inner.md*|*secret*) fail "$name: se siguió un enlace anidado: $got" ;; esac
[ "$(sym_paths --path .wiki)" = '[".wiki/a.md",".wiki/sub/b.md"]' ] || fail "$name: --path .wiki: $(sym_paths --path .wiki)"
[ "$(sym_paths --path .wiki/sub)" = '[".wiki/sub/b.md"]' ] || fail "$name: --path .wiki/sub: $(sym_paths --path .wiki/sub)"
pass "$name"

name="un symlink no versionado a un directorio o a un .md dentro de \$HOME se sigue y se lista con la ruta del enlace; uno roto se salta"
[ "$got" = '[".wiki/a.md",".wiki/sub/b.md","README.md","ref.md"]' ] || fail "$name: docs: $got"
[ "$(cd "$S" && "$CTX" index | grep -c '^ref.md  ~')" = 1 ] || fail "$name: fila de ref.md"
pass "$name"

# --- fixture de casos límite del extractor, segunda parte ---
cat > "$E/fence-long.md" <<'MD'
````md
```
# not
````

# Real

P
MD
cat > "$E/fence-trail.md" <<'MD'
```
code
``` no cierra
# not
```

# Real

P
MD
printf '# Esc\033[31mRojo\n\nTexto.\n' > "$E/esc.md"
printf '#\tTítulo con tab\n\nTexto.\n' > "$E/heading-tab.md"
printf '# Título #\n\nTexto.\n' > "$E/heading-close.md"
printf '# Otro ##  \n\nTexto.\n' > "$E/heading-close2.md"

name="un bloque de código cerrado solo por una fila de al menos la misma longitud y sin nada detrás"
[ "$(edge fence-long.md title)" = "Real" ] || fail "$name: 4 comillas: title=[$(edge fence-long.md title)]"
[ "$(edge fence-long.md summary)" = "P" ] || fail "$name: 4 comillas: summary=[$(edge fence-long.md summary)]"
[ "$(edge fence-trail.md title)" = "Real" ] || fail "$name: con texto detrás: title=[$(edge fence-trail.md title)]"
pass "$name"

name="los caracteres de control de title y summary salen como espacios, también en las filas de texto"
[ "$(edge esc.md title)" = "$(printf 'Esc [31mRojo')" ] || fail "$name: JSON: title=[$(edge esc.md title)]"
rows="$(cd "$E" && "$CTX" index)"
printf '%s\n' "$rows" | grep -qxF 'esc.md  ~6  Esc [31mRojo — Texto.' || fail "$name: fila de texto: [$rows]"
case "$rows" in *"$(printf '\033')"*) fail "$name: queda un ESC en las filas" ;; esac
pass "$name"

name="un encabezado # admite un tabulador tras la # y se quita la secuencia de cierre"
[ "$(edge heading-tab.md title)" = "Título con tab" ] || fail "$name: tab: [$(edge heading-tab.md title)]"
[ "$(edge heading-close.md title)" = "Título" ] || fail "$name: cierre: [$(edge heading-close.md title)]"
[ "$(edge heading-close2.md title)" = "Otro" ] || fail "$name: cierre ##: [$(edge heading-close2.md title)]"
pass "$name"

# --- destino de los symlinks no versionados: dentro de $HOME y sin contener el repo ---
# shellcheck disable=SC2016 # $HOME va literal en el aviso
warn_for() { printf 'th-ctx: warning: not following %s: its target must be inside $HOME and must not contain the repo\n' "$1"; }
ln -s "$HOME" "$S/home-link"
ln -s "$OUTSIDE" "$S/out-dir"
ln -s / "$S/root-link"
ln -s "$OUTSIDE/secret.md" "$S/out.md"
# un enlace a un archivo que no es markdown ni avisa ni se sigue: la regla de nombre va antes que la del destino
printf 'notas\n' > "$OUTSIDE/notes.txt"
ln -s "$OUTSIDE/notes.txt" "$S/hosts.txt"
errf="$TMP/target.err"
out="$(cd "$S" && "$CTX" index --json 2>"$errf")" || fail "target: th-ctx falló: $(cat "$errf")"
want='[".wiki/a.md",".wiki/sub/b.md","README.md","ref.md"]'

name="un symlink no versionado a \$HOME no se sigue y avisa"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = "$want" ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
grep -qxF "$(warn_for home-link)" "$errf" || fail "$name: falta el aviso: [$(cat "$errf")]"
pass "$name"

name="un symlink no versionado a un directorio fuera de \$HOME (o a /) no se sigue y avisa"
grep -qxF "$(warn_for out-dir)" "$errf" || fail "$name: out-dir: [$(cat "$errf")]"
grep -qxF "$(warn_for root-link)" "$errf" || fail "$name: root-link: [$(cat "$errf")]"
pass "$name"

name="un symlink no versionado a un archivo que no es .md no avisa ni se lista"
case "$(cat "$errf")" in *hosts.txt*) fail "$name: avisó por hosts.txt: [$(cat "$errf")]" ;; esac
pass "$name"

name="un symlink no versionado a un .md fuera de \$HOME no se lista y avisa"
grep -qxF "$(warn_for out.md)" "$errf" || fail "$name: [$(cat "$errf")]"
# solo esos cuatro avisos: ni la .wiki ni ref.md ni los enlaces anidados avisan
[ "$(wc -l < "$errf" | tr -d ' ')" = 4 ] || fail "$name: avisos de más: [$(cat "$errf")]"
pass "$name"

name="un symlink no versionado a una carpeta que contiene el repo no se sigue y avisa"
P="$HOME/projects"
mkdir -p "$P/otro"
printf '# Otro\n\nOtro proyecto.\n' > "$P/otro/x.md"
git init -q -b main "$P/r"
printf '# Erre\n\nEl repo.\n' > "$P/r/README.md"
ln -s "$P" "$P/r/todos"
out="$(cd "$P/r" && "$CTX" index --json 2>"$errf")" || fail "$name: th-ctx falló: $(cat "$errf")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["README.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ "$(cat "$errf")" = "$(warn_for todos)" ] || fail "$name: stderr: [$(cat "$errf")]"
pass "$name"

# --- una sola regla de symlinks ---
name="un symlink dentro de un repo anidado (una .wiki real con su propio git) no se sigue"
mkdir -p "$HOME/secret"
printf '# Secreto\n\nNo debe salir.\n' > "$HOME/secret/s.md"
N="$TMP/main"
git init -q -b main "$N"
printf '# Principal\n\nRaíz.\n' > "$N/README.md"
echo ".wiki" >> "$N/.git/info/exclude"
mkdir -p "$N/.wiki"
git init -q -b main "$N/.wiki"
printf '# Wiki real\n\nPágina.\n' > "$N/.wiki/a.md"
ln -s "$HOME/secret" "$N/.wiki/evil"
git -C "$N/.wiki" add a.md evil
git -C "$N/.wiki" commit -q -m wiki
out="$(cd "$N" && "$CTX" index --json 2>"$TMP/nested.err")" || fail "$name: th-ctx falló: $(cat "$TMP/nested.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '[".wiki/a.md","README.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ ! -s "$TMP/nested.err" ] || fail "$name: stderr: [$(cat "$TMP/nested.err")]"
pass "$name"

name="un symlink no versionado que apunta dentro del repo se sigue: sus documentos salen bajo el enlace (y pueden salir dos veces)"
D="$HOME/projects/dup"
git init -q -b main "$D"
mkdir -p "$D/docs" "$D/versions/v3"
printf '# Inicio\n\nRaíz.\n' > "$D/README.md"
printf '# Guía\n\nTexto.\n' > "$D/docs/g.md"
printf '# Nota v3\n\nTexto.\n' > "$D/versions/v3/n.md"
ln -s ../versions/v3 "$D/docs/current"
out="$(cd "$D" && "$CTX" index --path docs --json 2>"$TMP/dup.err")" || fail "$name: th-ctx falló: $(cat "$TMP/dup.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["docs/current/n.md","docs/g.md"]' ] || fail "$name: --path docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
out="$(cd "$D" && "$CTX" index --json 2>>"$TMP/dup.err")" || fail "$name: th-ctx falló: $(cat "$TMP/dup.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["README.md","docs/current/n.md","docs/g.md","versions/v3/n.md"]' ] || fail "$name: raíz: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ ! -s "$TMP/dup.err" ] || fail "$name: stderr: [$(cat "$TMP/dup.err")]"
pass "$name"

name="un archivo con un carácter de control en el nombre (ESC, TAB) se salta y se avisa una vez con el número, sin nombres"
C="$TMP/ctl"
git init -q -b main "$C"
printf '# Normal\n\nTexto.\n' > "$C/a.md"
printf '# Esc\n\nTexto.\n' > "$C/$(printf 'e\033[31mred.md')"
printf '# Tab\n\nTexto.\n' > "$C/$(printf 't\tab.md')"
rc=0
out="$(cd "$C" && "$CTX" index --json 2>"$TMP/ctl.err")" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc: $(cat "$TMP/ctl.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["a.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ "$(cat "$TMP/ctl.err")" = "th-ctx: warning: skipped 2 file(s) with control characters in the name" ] || fail "$name: stderr: [$(cat "$TMP/ctl.err")]"
pass "$name"

printf '# A\302\233B\n\nTexto.\n' > "$E/c1.md"
printf '#\n# #\n\n# Título real\n\nTexto.\n' > "$E/heading-empty.md"

name="los controles C1 (U+009B) de title y summary también salen como espacios"
[ "$(edge c1.md title)" = "A B" ] || fail "$name: title=[$(edge c1.md title)]"
pass "$name"

a99="$(printf 'á%.0s' $(seq 99))"
a100="$(printf 'á%.0s' $(seq 100))"
x90="$(printf 'x%.0s' $(seq 90))"
y90="$(printf 'y%.0s' $(seq 90))"
y67="$(printf 'y%.0s' $(seq 67))"
s60="$(printf 's%.0s' $(seq 60))"
t60="$(printf 't%.0s' $(seq 60))"
printf '%s\n\nSegundo.\n' "$a99" > "$E/join-99.md"
printf '%s\n\nSegundo.\n' "$a100" > "$E/join-100.md"
printf 'Uno.\n\nDos.\n\nTres.\n\nCuatro.\n' > "$E/join-three.md"
printf '%s\n\n%s\n\nTercero.\n' "$s60" "$t60" > "$E/join-stop.md"
printf '# Demo\n\nVersion: 5.1.0\n\n## Instalar\n\nUsa el script.\n' > "$E/join-heading.md"
printf '%s\n\n%s\n' "$x90" "$y90" > "$E/join-cut.md"

name="un resumen de menos de 100 caracteres se une al párrafo siguiente con ' · '; con 100 no (cuenta caracteres, no bytes)"
[ "$(edge join-99.md summary)" = "$a99 · Segundo." ] || fail "$name: 99: [$(edge join-99.md summary)]"
[ "$(edge join-100.md summary)" = "$a100" ] || fail "$name: 100: [$(edge join-100.md summary)]"
pass "$name"

name="se unen como mucho 3 párrafos, y no se une otro en cuanto llega a 100"
[ "$(edge join-three.md summary)" = "Uno. · Dos. · Tres." ] || fail "$name: tres: [$(edge join-three.md summary)]"
[ "$(edge join-stop.md summary)" = "$s60 · $t60" ] || fail "$name: para: [$(edge join-stop.md summary)]"
pass "$name"

name="el párrafo siguiente se une aunque haya un encabezado en medio"
[ "$(edge join-heading.md summary)" = "Version: 5.1.0 · Usa el script." ] || fail "$name: [$(edge join-heading.md summary)]"
pass "$name"

name="el corte a 160 caracteres se aplica después de unir"
[ "$(edge join-cut.md summary)" = "$x90 · ${y67}…" ] || fail "$name: [$(edge join-cut.md summary)]"
pass "$name"

name="un encabezado # sin texto no impide un # Título posterior"
[ "$(edge heading-empty.md title)" = "Título real" ] || fail "$name: title=[$(edge heading-empty.md title)]"
pass "$name"

name="un nombre con un C1 (U+009B) no pone esos bytes en las filas de texto, tampoco con LC_ALL=C"
K="$TMP/c1name"
git init -q -b main "$K"
printf '# T\n\nx\n' > "$K/$(printf 'a\302\233b.md')"
rows="$(cd "$K" && LC_ALL=C "$CTX" index 2>/dev/null)" || fail "$name: th-ctx falló"
[ "$rows" = 'a b.md  ~2  T — x' ] || fail "$name: filas: [$rows]"
printf '%s' "$rows" | LC_ALL=C grep -q "$(printf '\302\233')" && fail "$name: salieron los bytes de U+009B"
pass "$name"

name="con GIT_DIR y GIT_WORK_TREE exportados (un hook de git), un symlink de un repo anidado sigue sin seguirse"
out="$(cd "$N" && GIT_DIR="$N/.git" GIT_WORK_TREE="$N" "$CTX" index --json 2>"$TMP/hook.err")" || fail "$name: th-ctx falló: $(cat "$TMP/hook.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '[".wiki/a.md","README.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
pass "$name"

name="un symlink no versionado roto, o a un directorio que no se puede resolver, se salta sin avisar"
Q="$TMP/unres"
git init -q -b main "$Q"
printf '# Q\n\nTexto.\n' > "$Q/README.md"
ln -s "$TMP/no-existe" "$Q/x.md"
ln -s "$TMP/no-existe" "$Q/dir-roto"
if [ "$(id -u)" != 0 ]; then
  mkdir -p "$HOME/locked"
  chmod 000 "$HOME/locked"
  ln -s "$HOME/locked" "$Q/cerrado"
fi
out="$(cd "$Q" && "$CTX" index --json 2>"$TMP/unres.err")" || fail "$name: th-ctx falló: $(cat "$TMP/unres.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '["README.md"]' ] || fail "$name: docs: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ ! -s "$TMP/unres.err" ] || fail "$name: avisó: [$(cat "$TMP/unres.err")]"
[ "$(id -u)" = 0 ] || chmod 755 "$HOME/locked"
pass "$name"

# --- subcarpetas de agentes y description en front matter ---
AG="$TMP/agentdirs"
git init -q -b main "$AG"
mkdir -p "$AG/.claude/skills/x" "$AG/.claude/commands" "$AG/.claude/agents" "$AG/.claude/worktrees/wt" \
  "$AG/.gemini/skills/x" "$AG/.gemini/commands" "$AG/.gemini/agents" \
  "$AG/.agent/skills/x" "$AG/.agent/workflows" "$AG/pkg/.claude/skills/x" "$AG/pkg/.agent/workflows"
printf '# Demo\n\nRaíz.\n' > "$AG/README.md"
for d in .claude/skills/x .claude/commands .claude/agents .claude/worktrees/wt \
         .gemini/skills/x .gemini/commands .gemini/agents \
         .agent/skills/x .agent/workflows; do
  printf '# Oculto\n\nNo debe indexarse.\n' > "$AG/$d/doc.md"
done
mv "$AG/.claude/skills/x/doc.md" "$AG/.claude/skills/x/SKILL.md"
mv "$AG/.gemini/skills/x/doc.md" "$AG/.gemini/skills/x/SKILL.md"
mv "$AG/.agent/skills/x/doc.md" "$AG/.agent/skills/x/SKILL.md"
mv "$AG/.agent/workflows/doc.md" "$AG/.agent/workflows/w.md"
printf '# Oculto\n\nNo debe indexarse.\n' > "$AG/pkg/.claude/skills/x/SKILL.md"
printf '# Oculto\n\nNo debe indexarse.\n' > "$AG/pkg/.agent/workflows/w.md"
git -C "$AG" add -A
git -C "$AG" commit -q -m init

name="las skills, comandos, agentes y worktrees de .claude, .gemini y .agent no se indexan"
got="$(cd "$AG" && "$CTX" index --json | jq -c '[.docs[].path]')"
[ "$got" = '["README.md"]' ] || fail "$name: docs: $got"
pass "$name"

name="los markdown directos de .claude, .gemini y .agent se indexan"
mkdir -p "$AG/.agent/rules"
printf '# Claude\n\nInstrucciones.\n' > "$AG/.claude/CLAUDE.md"
printf '# Styleguide\n\nEstilo.\n' > "$AG/.gemini/styleguide.md"
printf '# Regla\n\nNorma.\n' > "$AG/.agent/rules/r.md"
git -C "$AG" add -A
git -C "$AG" commit -q -m docs
got="$(cd "$AG" && "$CTX" index --json | jq -c '[.docs[].path]')"
[ "$got" = '[".agent/rules/r.md",".claude/CLAUDE.md",".gemini/styleguide.md","README.md"]' ] || fail "$name: docs: $got"
pass "$name"

name="--path .claude/skills lista sus documentos"
got="$(cd "$AG" && "$CTX" index --path .claude/skills --json | jq -c '[.docs[].path]')"
[ "$got" = '[".claude/skills/x/SKILL.md"]' ] || fail "$name: docs: $got"
pass "$name"

name="--path .claude poda sus skills y lista CLAUDE.md"
got="$(cd "$AG" && "$CTX" index --path .claude --json | jq -c '[.docs[].path]')"
[ "$got" = '[".claude/CLAUDE.md"]' ] || fail "$name: docs: $got"
pass "$name"

FM="$TMP/desc"
git init -q -b main "$FM"
printf -- '---\ntitle: "Con dobles"\ndescription: "Resumen con comillas dobles"\n---\n\nPrimer párrafo.\n' > "$FM/desc-double.md"
printf -- "---\ndescription: 'Resumen con comillas simples'\n---\n\nPrimer párrafo.\n" > "$FM/desc-single.md"
printf -- '---\ndescription: Resumen sin comillas\n---\n\nPrimer párrafo.\n' > "$FM/desc-bare.md"
printf -- '---\ndescription: "> 100 req/s"\n---\n\nPrimer párrafo.\n' > "$FM/desc-gt.md"
printf -- '---\ndescription: Con línea en blanco\n  \ntitle: Blanco\n---\n\nPrimer párrafo.\n' > "$FM/desc-blankline.md"
printf -- '---\ndescription: Con tags\ntags:\n  - a\n---\n\nPrimer párrafo.\n' > "$FM/desc-tags.md"
desc_summary() { (cd "$FM" && "$CTX" index --json) | jq -r --arg p "$1" '.docs[] | select(.path == $p) | .summary'; }

name="description del front matter es el resumen, sin comillas"
[ "$(desc_summary desc-double.md)" = "Resumen con comillas dobles" ] || fail "$name: dobles: [$(desc_summary desc-double.md)]"
[ "$(desc_summary desc-single.md)" = "Resumen con comillas simples" ] || fail "$name: simples: [$(desc_summary desc-single.md)]"
[ "$(desc_summary desc-bare.md)" = "Resumen sin comillas" ] || fail "$name: sin comillas: [$(desc_summary desc-bare.md)]"
[ "$(desc_summary desc-gt.md)" = "> 100 req/s" ] || fail "$name: entre comillas con >: [$(desc_summary desc-gt.md)]"
[ "$(desc_summary desc-blankline.md)" = "Con línea en blanco" ] || fail "$name: línea en blanco con espacios: [$(desc_summary desc-blankline.md)]"
[ "$(desc_summary desc-tags.md)" = "Con tags" ] || fail "$name: otra clave con lista sangrada: [$(desc_summary desc-tags.md)]"
pass "$name"

name="description de más de 160 caracteres se corta con …"
d180="$(printf 'á%.0s' $(seq 180))"
want_d160="$(printf 'á%.0s' $(seq 160))…"
printf -- '---\ndescription: "%s"\n---\n\nPárrafo.\n' "$d180" > "$FM/desc-long.md"
[ "$(desc_summary desc-long.md)" = "$want_d160" ] || fail "$name: [$(desc_summary desc-long.md)]"
pass "$name"

name="description vacía, bloque escalar o multilínea usa el primer párrafo"
printf -- '---\ntitle: Vacía\ndescription:\n---\n\nPrimer párrafo tras vacía.\n' > "$FM/desc-empty.md"
printf -- '---\ntitle: Bloque\ndescription: >-\n  Texto del bloque escalar.\n---\n\nPrimer párrafo tras bloque.\n' > "$FM/desc-block.md"
printf -- '---\ntitle: Multilínea\ndescription: Una descripción larga\n  que sigue en otra línea.\n---\n\nPrimer párrafo tras multilínea.\n' > "$FM/desc-wrap.md"
printf -- '---\ntitle: Literal\ndescription: |\n  Texto literal.\n---\n\nPrimer párrafo tras literal.\n' > "$FM/desc-pipe.md"
[ "$(desc_summary desc-empty.md)" = "Primer párrafo tras vacía." ] || fail "$name: vacía: [$(desc_summary desc-empty.md)]"
[ "$(desc_summary desc-block.md)" = "Primer párrafo tras bloque." ] || fail "$name: bloque: [$(desc_summary desc-block.md)]"
[ "$(desc_summary desc-wrap.md)" = "Primer párrafo tras multilínea." ] || fail "$name: multilínea: [$(desc_summary desc-wrap.md)]"
[ "$(desc_summary desc-pipe.md)" = "Primer párrafo tras literal." ] || fail "$name: literal: [$(desc_summary desc-pipe.md)]"
pass "$name"
