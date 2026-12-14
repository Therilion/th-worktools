#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Fixture: repo con carpetas que un ctx.conf excluye por nombre (en cualquier nivel) o por ruta desde la raíz,
# una carpeta de análisis enlazada (symlink no versionado dentro de $HOME) y una .wiki enlazada con una subcarpeta.
X="$TMP/cfg"
CONF="$HOME/.config/th-worktools/ctx.conf"
git init -q -b main "$X"
mkdir -p "$X/notas" "$X/docs/notas" "$X/.github/skills/s" "$X/skills/k" "$HOME/analisis" "$HOME/wikic/old" "$(dirname "$CONF")"
printf '# Demo\n\nTexto.\n' > "$X/README.md"
printf '# Nota\n\nTexto.\n' > "$X/notas/a.md"
printf '# Nota\n\nTexto.\n' > "$X/docs/notas/b.md"
printf '# Plantilla\n\nTexto.\n' > "$X/.github/PULL_REQUEST_TEMPLATE.md"
printf '# Skill\n\nTexto.\n' > "$X/.github/skills/s/SKILL.md"
printf '# Skill\n\nTexto.\n' > "$X/skills/k/SKILL.md"
printf '# Ticket\n\nTexto.\n' > "$HOME/analisis/t.md"
printf '# Wiki\n\nTexto.\n' > "$HOME/wikic/a.md"
printf '# Vieja\n\nTexto.\n' > "$HOME/wikic/old/v.md"
ln -s "$HOME/analisis" "$X/.analisis"
ln -s "$HOME/wikic" "$X/.wiki"
printf '.analisis\n.wiki\n' >> "$X/.git/info/exclude"
git -C "$X" add -A
git -C "$X" commit -q -m init

paths() { (cd "$X" && "$CTX" index "$@" --json) | jq -c '[.docs[].path]'; }

name="sin ctx.conf no se excluye nada más que la lista fija"
want='[".analisis/t.md",".github/PULL_REQUEST_TEMPLATE.md",".github/skills/s/SKILL.md",".wiki/a.md",".wiki/old/v.md","README.md","docs/notas/b.md","notas/a.md","skills/k/SKILL.md"]'
[ "$(paths)" = "$want" ] || fail "$name: $(paths)"
pass "$name"

name="exclude por nombre poda en cualquier nivel (también un symlink no versionado, sin aviso) y por ruta solo esa ruta, también dentro de un enlace"
# comentarios, líneas vacías, sangría, CRLF y una última línea sin salto
printf '# carpetas que no son documentación\n\nexclude notas\r\n  exclude .analisis\nexclude .github/skills\nexclude .wiki/old' > "$CONF"
before="$(cksum < "$CONF")"
out="$(cd "$X" && "$CTX" index --json 2>"$TMP/cfg.err")" || fail "$name: th-ctx falló: $(cat "$TMP/cfg.err")"
[ "$(printf '%s' "$out" | jq -c '[.docs[].path]')" = '[".github/PULL_REQUEST_TEMPLATE.md",".wiki/a.md","README.md","skills/k/SKILL.md"]' ] \
  || fail "$name: $(printf '%s' "$out" | jq -c '[.docs[].path]')"
[ ! -s "$TMP/cfg.err" ] || fail "$name: stderr: [$(cat "$TMP/cfg.err")]"
[ "$(cksum < "$CONF")" = "$before" ] || fail "$name: ctx.conf cambió"
pass "$name"

name="--path a un directorio excluido lo indexa: el directorio de partida no se poda"
[ "$(paths --path notas)" = '["notas/a.md"]' ] || fail "$name: notas: $(paths --path notas)"
[ "$(paths --path .github/skills)" = '[".github/skills/s/SKILL.md"]' ] || fail "$name: .github/skills: $(paths --path .github/skills)"
[ "$(paths --path .github)" = '[".github/PULL_REQUEST_TEMPLATE.md"]' ] || fail "$name: .github: $(paths --path .github)"
pass "$name"

name="con XDG_CONFIG_HOME se lee el ctx.conf de ahí, no el de ~/.config"
mkdir -p "$TMP/xdg/th-worktools"
printf 'exclude skills\n' > "$TMP/xdg/th-worktools/ctx.conf"
got="$(XDG_CONFIG_HOME="$TMP/xdg" paths)"
[ "$got" = '[".analisis/t.md",".github/PULL_REQUEST_TEMPLATE.md",".wiki/a.md",".wiki/old/v.md","README.md","docs/notas/b.md","notas/a.md"]' ] \
  || fail "$name: $got"
pass "$name"

name="una línea inválida del ctx.conf sale con 4 y dice archivo y línea"
check_bad() {
  local rc=0 err
  printf '# ok\n%s\n' "$1" > "$CONF"
  err="$(cd "$X" && "$CTX" index --json 2>&1 >/dev/null)" || rc=$?
  [ "$rc" = 4 ] || fail "$name: [$1] exit=$rc"
  case "$err" in "th-ctx: $CONF:2: $2"*) ;; *) fail "$name: [$1] stderr: [$err]" ;; esac
}
check_bad 'include notas' "unknown action 'include' (only 'exclude' and 'docs' are supported)"
check_bad 'exclude' "expected 'exclude <dir>'"
check_bad 'exclude a b' "expected 'exclude <dir>'"
check_bad 'exclude /abs' "exclude must be a directory name or a path relative to the repo root"
check_bad 'exclude ../x' "exclude must be a directory name or a path relative to the repo root"
check_bad 'exclude a/' "exclude must be a directory name or a path relative to the repo root"
check_bad 'exclude .' "exclude must be a directory name or a path relative to the repo root"
check_bad 'exclude no*tas' "globs are not supported"
for l in 'docs' 'docs acme/demo' 'docs acme/demo ~/w extra' 'docs acme ~/w'; do
  check_bad "$l" "expected 'docs <owner>/<repo> <dir>'"
done
# la ruta se valida en todas las líneas docs, también las de otro repo (este fixture no tiene origin)
for l in 'docs acme/demo docs/wiki' 'docs acme/demo ~otro/x' 'docs otra-org/x docs/wiki'; do
  check_bad "$l" "docs dir must be absolute or start with '~/'"
done
# segmentos '.', '..' o vacíos, también en una línea de otro repo
for l in 'docs acme/demo ~/w/b/../a' 'docs acme/demo ~/w/./a' 'docs acme/demo ~/w//a' 'docs acme/demo /x//' 'docs otra-org/x ~/w/../a'; do
  check_bad "$l" "docs dir must not contain '.', '..' or empty segments"
done
pass "$name"

name="un ctx.conf que no es un archivo legible sale con 4"
rm "$CONF"
mkdir "$CONF"
rc=0
err="$(cd "$X" && "$CTX" index --json 2>&1 >/dev/null)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc"
[ "$err" = "th-ctx: cannot read $CONF" ] || fail "$name: stderr: [$err]"
pass "$name"
