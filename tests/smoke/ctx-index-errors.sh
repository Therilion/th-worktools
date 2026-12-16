#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Que git no suba más allá de $TMP buscando un repo: el directorio "no repo" debe serlo de verdad.
export GIT_CEILING_DIRECTORIES="$TMP"

# Fixture: markdown en la raíz y en docs/, .wiki enlazada a un directorio de fuera y un archivo sin trackear.
FIX="$TMP/ctx"
OUT="$HOME/ctx-outside"
NOREPO="$TMP/norepo"
git init -q -b main "$FIX"
mkdir -p "$FIX/docs" "$OUT/wiki" "$NOREPO" "$TMP/elsewhere/sub"
printf '# Demo\n\nProyecto de ejemplo.\n' >"$FIX/README.md"
printf '# Guía\n\nCómo usar el ejemplo.\n' >"$FIX/docs/guia.md"
printf '# Nota\n\nPágina de la wiki.\n' >"$OUT/wiki/a.md"
ln -s "$OUT/wiki" "$FIX/.wiki"
ln -s "$TMP/elsewhere" "$FIX/outlink"
# un clon de wiki permitido ($HOME) que contiene a su vez un symlink: --path puede cruzar un solo symlink
mkdir -p "$HOME/wikiclone"
printf '# Clon\n\nPágina.\n' >"$HOME/wikiclone/c.md"
ln -s "$TMP/elsewhere" "$HOME/wikiclone/root"
ln -s "$HOME/wikiclone" "$FIX/.wikic"
ln -s "$TMP/no-existe" "$FIX/roto"
ln -s "$OUT/wiki" "$FIX/docs/home"
git -C "$FIX" add README.md docs docs/home
git -C "$FIX" commit -q -m init
printf 'borrador\n' >"$FIX/scratch.txt"

# run <dir> <args...>: deja el exit en $rc, stdout en $out y stderr en $err
run() {
  local dir="$1"
  shift
  rc=0
  out="$(cd "$dir" && "$CTX" "$@" 2>"$TMP/ctx-err")" || rc=$?
  err="$(cat "$TMP/ctx-err")"
}

name="fuera de un repo git → exit 4, mensaje th-ctx: por stderr y stdout vacío"
for args in "index" "index --json"; do
  # shellcheck disable=SC2086
  run "$NOREPO" $args
  [ "$rc" = 4 ] || fail "$name: ($args) exit=$rc, esperado 4: [$err]"
  case "$err" in "th-ctx: "*) ;; *) fail "$name: ($args) falta el mensaje th-ctx: [$err]" ;; esac
  [ -z "$out" ] || fail "$name: ($args) stdout no está vacío: [$out]"
done
pass "$name"

# Casos de --path inválido, compartidos con la comprobación de solo lectura.
BAD_PATHS="nope|docs/../..|..|docs/..|/nonexistent-abs|$FIX/docs"

name="--path inexistente, con .. o absoluto → exit 4 y mensaje th-ctx: por stderr, con y sin --json"
old_ifs="$IFS"
IFS='|'
for p in $BAD_PATHS; do
  IFS="$old_ifs"
  for j in "" "--json"; do
    if [ -n "$j" ]; then run "$FIX" index --path "$p" "$j"; else run "$FIX" index --path "$p"; fi
    [ "$rc" = 4 ] || fail "$name: (--path $p $j) exit=$rc, esperado 4: [$err]"
    case "$err" in "th-ctx: "*) ;; *) fail "$name: (--path $p $j) falta el mensaje th-ctx: [$err]" ;; esac
    [ -z "$out" ] || fail "$name: (--path $p $j) stdout no está vacío: [$out]"
  done
  IFS='|'
done
IFS="$old_ifs"
run "$FIX" index --path /nonexistent-abs
[ "$err" = "th-ctx: --path must be relative to the repo root or inside a declared docs dir: /nonexistent-abs" ] || fail "$name: mensaje del absoluto: [$err]"
pass "$name"

name="flag desconocido, subcomando desconocido, sin subcomando o argumento sobrante → exit 2 con el uso por stderr"
for args in "index --bogus" "bogus" "" "index extra" "index --json --bogus"; do
  # shellcheck disable=SC2086
  run "$FIX" $args
  [ "$rc" = 2 ] || fail "$name: ($args) exit=$rc, esperado 2: [$err]"
  case "$err" in *"th-ctx: "*) ;; *) fail "$name: ($args) falta el mensaje th-ctx: [$err]" ;; esac
  case "$err" in *Usage*) ;; *) fail "$name: ($args) stderr sin uso: [$err]" ;; esac
  [ "$(wc -l <"$TMP/ctx-err")" -eq 2 ] || fail "$name: ($args) stderr no tiene 2 líneas: [$err]"
  [ -z "$out" ] || fail "$name: ($args) stdout no está vacío: [$out]"
done
pass "$name"

name="error de uso en index → exit 2 y stderr solo con el mensaje y la línea de uso de index"
expect_usage_lines() { # <línea 1> <línea 2> <args...>
  local want="$1"$'\n'"$2"
  shift 2
  run "$FIX" "$@"
  [ "$rc" = 2 ] || fail "$name: $*: exit=$rc, esperado 2"
  [ "$err" = "$want" ] || fail "$name: $*: stderr: [$err]"
  [ -z "$out" ] || fail "$name: $*: stdout no está vacío: [$out]"
}
expect_usage_lines "th-ctx: unknown option: --bogus" "Usage: th-ctx index [--path <dir>] [--budget <tokens>] [--changed [--base <branch>] [--ticket <key>]] [--json] (see th-ctx index --help)" index --bogus
pass "$name"

name="th-ctx sin subcomando o con subcomando desconocido → exit 2 y stderr solo con el mensaje y la línea de uso genérica"
generic="Usage: th-ctx <index> ... (see th-ctx --help)"
expect_usage_lines "th-ctx: missing subcommand" "$generic"
expect_usage_lines "th-ctx: unknown subcommand: bogus" "$generic" bogus
expect_usage_lines "th-ctx: unknown subcommand: [index]" "$generic" '[index]'
pass "$name"

name="--path seguido de otro flag → exit 2 con el uso por stderr y stdout vacío"
for args in "index --path --json" "index --path --x" "index --json --path --json"; do
  # shellcheck disable=SC2086
  run "$FIX" $args
  [ "$rc" = 2 ] || fail "$name: ($args) exit=$rc, esperado 2: [$err]"
  case "$err" in *"th-ctx: "*) ;; *) fail "$name: ($args) falta el mensaje th-ctx: [$err]" ;; esac
  case "$err" in *Usage*) ;; *) fail "$name: ($args) stderr sin uso: [$err]" ;; esac
  [ "$(wc -l <"$TMP/ctx-err")" -eq 2 ] || fail "$name: ($args) stderr no tiene 2 líneas: [$err]"
  [ -z "$out" ] || fail "$name: ($args) stdout no está vacío: [$out]"
done
pass "$name"

name="--path a través de un symlink versionado → exit 4 con el mensaje; la .wiki sin versionar sigue valiendo"
for p in docs/home docs/home/; do
  run "$FIX" index --path "$p"
  [ "$rc" = 4 ] || fail "$name: (--path $p) exit=$rc, esperado 4: [$err]"
  [ -z "$out" ] || fail "$name: (--path $p) stdout no está vacío: [$out]"
done
run "$FIX" index --path docs/home
[ "$err" = "th-ctx: --path goes through a symlink tracked by git: docs/home" ] || fail "$name: mensaje: [$err]"
run "$FIX" index --path .wiki
[ "$rc" = 0 ] || fail "$name: --path .wiki exit=$rc: [$err]"
pass "$name"

name="--path a través de un symlink no versionado cuyo destino queda fuera de \$HOME → exit 4 con el mensaje"
for p in outlink outlink/sub; do
  run "$FIX" index --path "$p"
  [ "$rc" = 4 ] || fail "$name: (--path $p) exit=$rc, esperado 4: [$err]"
  [ -z "$out" ] || fail "$name: (--path $p) stdout no está vacío: [$out]"
done
run "$FIX" index --path outlink
[ "$err" = "th-ctx: --path goes through a symlink whose target is not allowed: outlink" ] || fail "$name: mensaje: [$err]"
pass "$name"

name="--path que cruza un segundo symlink → exit 4; con uno solo permitido sigue valiendo"
run "$FIX" index --path .wikic/root/sub
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ -z "$out" ] || fail "$name: stdout no está vacío: [$out]"
[ "$err" = "th-ctx: --path goes through a nested symlink: .wikic/root/sub" ] || fail "$name: mensaje: [$err]"
run "$FIX" index --path .wikic
[ "$rc" = 0 ] || fail "$name: --path .wikic exit=$rc: [$err]"
[ "$out" = "$(printf '.wikic/c.md  ~4  Clon — Página.')" ] || fail "$name: filas de .wikic: [$out]"
pass "$name"

name="--path por un symlink no versionado que apunta dentro del repo vale (exit 0)"
IN="$HOME/inrepo"
git init -q -b main "$IN"
mkdir -p "$IN/docs"
printf '# G\n\nTexto.\n' >"$IN/docs/g.md"
ln -s docs "$IN/docs-now"
run "$IN" index --path docs-now
[ "$rc" = 0 ] || fail "$name: exit=$rc: [$err]"
[ "$out" = "docs-now/g.md  ~3  G — Texto." ] || fail "$name: filas: [$out]"
pass "$name"

name="--path por un symlink roto → exit 4 y el mensaje dice que el destino no se puede resolver"
run "$FIX" index --path roto
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-ctx: --path goes through a symlink whose target cannot be resolved: roto" ] || fail "$name: mensaje: [$err]"
pass "$name"

name="--help y index --help → exit 0 y el uso por stdout, que empieza por 'Usage: th-ctx'"
for args in "--help" "index --help"; do
  # shellcheck disable=SC2086
  run "$FIX" $args
  [ "$rc" = 0 ] || fail "$name: ($args) exit=$rc, esperado 0: [$err]"
  case "$out" in "Usage: th-ctx"*) ;; *) fail "$name: ($args) el uso no empieza por 'Usage: th-ctx': [$out]" ;; esac
  [ -z "$err" ] || fail "$name: ($args) stderr no está vacío: [$err]"
done
pass "$name"

name="repo sin markdown → --json da docs: [] y exit 0; sin --json no imprime nada"
EMPTY="$TMP/ctx-empty"
git init -q -b main "$EMPTY"
printf 'solo texto\n' >"$EMPTY/notas.txt"
git -C "$EMPTY" add notas.txt
git -C "$EMPTY" commit -q -m init
run "$EMPTY" index --json
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$err]"
printf '%s' "$out" | jq -e '.docs == []' >/dev/null || fail "$name: docs no es []: [$out]"
run "$EMPTY" index
[ "$rc" = 0 ] || fail "$name: sin --json exit=$rc, esperado 0: [$err]"
[ -z "$out" ] || fail "$name: sin --json stdout no está vacío: [$out]"
pass "$name"

# --- solo lectura ---
if stat -c '%n' "$TMP" >/dev/null 2>&1; then STAT=(stat -c '%n %Y %s'); else STAT=(stat -f '%N %m %z'); fi
# snap: árbol completo (siguiendo symlinks) con mtime y tamaño, más los symlinks y su destino
snap() {
  local d
  for d in "$FIX" "$OUT" "$NOREPO"; do
    find -L "$d" -exec "${STAT[@]}" {} +
    find "$d" -type l -exec sh -c 'for f; do echo "L $f -> $(readlink "$f")"; done' _ {} +
  done | sort
}
# status se mide antes del árbol y después del árbol: así su refresco del índice no cuenta como cambio
status() { git -C "$FIX" status --porcelain --untracked-files=all; }

name="solo lectura: ningún uso (index, --json, --path, todos los errores) cambia el árbol ni git status"
st_before="$(status)"
tree_before="$(snap)"
case "$st_before" in *scratch.txt*) ;; *) fail "$name: fixture: falta el archivo sin trackear: [$st_before]" ;; esac
for args in "index" "index --json" "index --path .wiki" "index --path .wiki --json" "index --path docs/" "index --path docs --json" "--help" "index --help"; do
  # shellcheck disable=SC2086
  run "$FIX" $args
  [ "$rc" = 0 ] || fail "$name: ($args) exit=$rc, esperado 0: [$err]"
done
run "$NOREPO" index
run "$NOREPO" index --json
old_ifs="$IFS"
IFS='|'
for p in $BAD_PATHS; do
  IFS="$old_ifs"
  run "$FIX" index --path "$p"
  run "$FIX" index --path "$p" --json
  IFS='|'
done
IFS="$old_ifs"
for args in "index --bogus" "bogus" "" "index extra"; do
  # shellcheck disable=SC2086
  run "$FIX" $args
done
tree_after="$(snap)"
st_after="$(status)"
[ "$tree_before" = "$tree_after" ] || fail "$name: cambió el árbol: $(diff <(printf '%s\n' "$tree_before") <(printf '%s\n' "$tree_after"))"
[ "$st_before" = "$st_after" ] || fail "$name: cambió git status: antes [$st_before] después [$st_after]"
pass "$name"
