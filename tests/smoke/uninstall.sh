#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

INSTALL="$ROOT/install.sh"
VERIFY="$ROOT/verify.sh"
UNINSTALL="$ROOT/uninstall.sh"
KIT="$HOME/.local/share/th-worktools"

# Agentes falsos: un claude/agy real del dev no debe filtrarse al PATH de los tests.
FAKE="$TMP/fakebin"
mkdir -p "$FAKE"
for a in claude agy; do
  printf '#!/bin/sh\nexit 0\n' >"$FAKE/$a"
  chmod +x "$FAKE/$a"
done
BOTH="$FAKE:/usr/bin:/bin"
BINP="$FAKE:$HOME/.local/bin:/usr/bin:/bin"
NOAGENTS="/usr/bin:/bin"

reset_home() { rm -rf "$HOME"; mkdir -p "$HOME"; }
snap() { find "$HOME" -mindepth 1 | sort; }
run_install() {
  local p="$1"
  shift
  rc=0
  out="$(PATH="$p" "$INSTALL" "$@" 2>&1)" || rc=$?
}
run_verify() {
  local p="$1"
  shift
  rc=0
  out="$(PATH="$p" "$VERIFY" "$@" 2>&1)" || rc=$?
}
run_uninstall() {
  local p="$1"
  shift
  rc=0
  PATH="$p" "$UNINSTALL" "$@" >"$TMP/u.out" 2>"$TMP/u.err" || rc=$?
  [ ! -s "$TMP/u.out" ] || fail "${name:-uninstall}: stdout no vacío: [$(cat "$TMP/u.out")]"
  out="$(cat "$TMP/u.err")"
}
copy_kit() {
  local dest="$1"
  mkdir -p "$dest"
  cp "$ROOT/install.sh" "$ROOT/verify.sh" "$ROOT/uninstall.sh" "$ROOT/lib.sh" "$dest/"
  cp -R "$ROOT/skills" "$dest/skills"
}
assert_kit_gone() {
  local p
  for p in \
    "$HOME/.claude/skills/th-pr-review" \
    "$HOME/.claude/skills/th-repo-context" \
    "$HOME/.claude/skills/th-worktree" \
    "$HOME/.gemini/config/skills/th-pr-review" \
    "$HOME/.gemini/config/skills/th-repo-context" \
    "$HOME/.gemini/config/skills/th-worktree" \
    "$HOME/.local/bin/th-ctx" \
    "$HOME/.local/bin/th-review" \
    "$HOME/.local/bin/th-wt" \
    "$KIT"; do
    { [ ! -e "$p" ] && [ ! -L "$p" ]; } || fail "$name: sigue existiendo $p"
  done
}

name="--help y -h salen con 0, imprimen uso en stdout y stderr vacío; opción desconocida sale con 2 sin cambiar nada"
reset_home
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
before="$(snap)"
for flag in --help -h; do
  rc=0
  out="$(PATH="$BOTH" "$UNINSTALL" "$flag" 2>"$TMP/u.err")" || rc=$?
  [ "$rc" = 0 ] || fail "$name: $flag exit=$rc, esperado 0"
  case "$out" in *"Usage: uninstall.sh"*) ;; *) fail "$name: $flag sin uso en stdout: [$out]" ;; esac
  [ ! -s "$TMP/u.err" ] || fail "$name: $flag stderr no vacío: [$(cat "$TMP/u.err")]"
done
run_uninstall "$BOTH" --nope
[ "$rc" = 2 ] || fail "$name: --nope exit=$rc, esperado 2: [$out]"
case "$out" in *"unknown option: --nope"*"Usage: uninstall.sh"*) ;; *) fail "$name: --nope mensaje inesperado: [$out]" ;; esac
[ "$(snap)" = "$before" ] || fail "$name: cambió $HOME"
pass "$name"

name="sin --yes simula, lista todos los enlaces (ruta fija al final), avisa de lo que queda y no cambia nada"
reset_home
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
before="$(snap)"
run_uninstall "$BOTH"
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ "$(snap)" = "$before" ] || fail "$name: cambió $HOME"
expected_lines="$(printf '%s\n' \
  "remove $HOME/.claude/skills/th-pr-review" \
  "remove $HOME/.claude/skills/th-repo-context" \
  "remove $HOME/.claude/skills/th-worktree" \
  "remove $HOME/.gemini/config/skills/th-pr-review" \
  "remove $HOME/.gemini/config/skills/th-repo-context" \
  "remove $HOME/.gemini/config/skills/th-worktree" \
  "remove $HOME/.local/bin/th-ctx" \
  "remove $HOME/.local/bin/th-review" \
  "remove $HOME/.local/bin/th-wt" \
  "remove $KIT")"
actual_lines="$(grep '^remove ' <<<"$out")"
[ "$actual_lines" = "$expected_lines" ] || fail "$name: líneas remove inesperadas: [$actual_lines]"
grep -qF "clone: $ROOT" <<<"$out" || fail "$name: falta la ruta del clon: [$out]"
grep -qF "config: $HOME/.config/th-worktools" <<<"$out" || fail "$name: falta config: [$out]"
grep -qF "worktrees: $HOME/.worktrees (config may set another root)" <<<"$out" || fail "$name: falta worktrees: [$out]"
grep -qF "suggested permissions (if added): $HOME/.claude/settings.json, $HOME/.gemini/antigravity-cli/settings.json" <<<"$out" || fail "$name: faltan permisos sugeridos: [$out]"
grep -qF "see the \"Desinstalar\" section in README.md (close worktrees with th-wt close before uninstalling)" <<<"$out" || fail "$name: falta referencia a Desinstalar con aviso de th-wt close: [$out]"
grep -qF "dry run, nothing changed; run with --yes to apply" <<<"$out" || fail "$name: falta aviso de dry-run: [$out]"
pass "$name"

name="con --yes quita enlaces de ambos agentes aunque no estén en PATH, quita bin y ruta fija, avisa y termina con done"
reset_home
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$NOAGENTS" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
assert_kit_gone
[ -d "$ROOT" ] || fail "$name: se borró el clon"
grep -qF "remove $KIT" <<<"$out" || fail "$name: falta línea remove de la ruta fija: [$out]"
grep -qF "clone: $ROOT" <<<"$out" || fail "$name: falta ruta del clon: [$out]"
grep -qF "config: $HOME/.config/th-worktools" <<<"$out" || fail "$name: falta config: [$out]"
grep -qF "worktrees: $HOME/.worktrees" <<<"$out" || fail "$name: falta worktrees: [$out]"
grep -qF "see the \"Desinstalar\" section in README.md" <<<"$out" || fail "$name: falta referencia a Desinstalar: [$out]"
grep -qF "th-wt close" <<<"$out" && fail "$name: con --yes no debe sugerir th-wt close antes de desinstalar: [$out]"
[ "$(printf '%s\n' "$out" | tail -n 1)" = "uninstall.sh: done" ] || fail "$name: última línea inesperada: [$out]"
pass "$name"

name="con un solo agente instalado (--agents claude), --yes quita sus enlaces, bin y ruta fija"
reset_home
run_install "$BOTH" --link-here --agents claude --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$NOAGENTS" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
for p in "$HOME/.claude/skills/th-worktree" "$HOME/.local/bin/th-wt" "$KIT"; do
  { [ ! -e "$p" ] && [ ! -L "$p" ]; } || fail "$name: sigue existiendo $p"
done
pass "$name"

name="el aviso respeta XDG_CONFIG_HOME y TH_WORKTREES_ROOT cuando están definidas"
reset_home
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
rc=0
out="$(XDG_CONFIG_HOME="$TMP/cfg" TH_WORKTREES_ROOT="$TMP/wt" PATH="$BOTH" "$UNINSTALL" 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
grep -qF "config: $TMP/cfg/th-worktools" <<<"$out" || fail "$name: no usó XDG_CONFIG_HOME: [$out]"
grep -qF "worktrees: $TMP/wt (config may set another root)" <<<"$out" || fail "$name: no usó TH_WORKTREES_ROOT: [$out]"
pass "$name"

name="no toca archivos, carpetas ni enlaces ajenos, ni el clon, la configuración ni los worktrees"
reset_home
mkdir -p "$HOME/.claude/skills/other-dir" "$HOME/.claude/skills/th-worktree" "$HOME/.gemini/config/skills" "$HOME/.local/bin" \
  "$HOME/.config/th-worktools" "$HOME/.worktrees/acme/demo" "$TMP/elsewhere"
echo keep >"$HOME/.claude/skills/other-file"
echo keep >"$HOME/.claude/skills/other-dir/marker"
echo keep >"$HOME/.claude/skills/th-worktree/marker"
ln -s "$TMP/elsewhere" "$HOME/.claude/skills/other-link"
echo keep >"$HOME/.gemini/config/skills/agy-file"
ln -s "$TMP/elsewhere" "$HOME/.local/bin/other-bin"
ln -s "$TMP/elsewhere" "$HOME/.local/bin/th-wt"
echo keep >"$HOME/.config/th-worktools/config"
echo keep >"$HOME/.worktrees/acme/demo/marker"
run_install "$BOTH" --link-here --yes
[ "$rc" = 4 ] || fail "$name: install exit=$rc, esperado 4: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ "$(cat "$HOME/.claude/skills/other-file")" = "keep" ] || fail "$name: se tocó other-file"
[ "$(cat "$HOME/.claude/skills/other-dir/marker")" = "keep" ] || fail "$name: se tocó other-dir"
{ [ -d "$HOME/.claude/skills/th-worktree" ] && [ ! -L "$HOME/.claude/skills/th-worktree" ]; } || fail "$name: se tocó el directorio th-worktree"
[ "$(cat "$HOME/.claude/skills/th-worktree/marker")" = "keep" ] || fail "$name: se tocó th-worktree/marker"
[ "$(readlink "$HOME/.claude/skills/other-link")" = "$TMP/elsewhere" ] || fail "$name: se tocó other-link"
[ "$(cat "$HOME/.gemini/config/skills/agy-file")" = "keep" ] || fail "$name: se tocó agy-file"
[ "$(readlink "$HOME/.local/bin/other-bin")" = "$TMP/elsewhere" ] || fail "$name: se tocó other-bin"
[ "$(readlink "$HOME/.local/bin/th-wt")" = "$TMP/elsewhere" ] || fail "$name: se tocó th-wt"
[ "$(cat "$HOME/.config/th-worktools/config")" = "keep" ] || fail "$name: se tocó config"
[ "$(cat "$HOME/.worktrees/acme/demo/marker")" = "keep" ] || fail "$name: se tocó worktrees"
[ -d "$ROOT" ] || fail "$name: se borró el clon"
grep -qF "other-" <<<"$out" && fail "$name: listó una ruta ajena: [$out]"
grep -qF "remove $HOME/.claude/skills/th-worktree" <<<"$out" && fail "$name: listó el directorio ajeno th-worktree: [$out]"
grep -qF "remove $HOME/.local/bin/th-wt" <<<"$out" && fail "$name: listó el enlace ajeno th-wt: [$out]"
pass "$name"

name="repetible: sin nada instalado dice nothing to remove, exit 0, sin aviso ni sugerir --yes"
reset_home
run_uninstall "$BOTH"
[ "$rc" = 0 ] || fail "$name: (vacío) exit=$rc, esperado 0: [$out]"
[ "$out" = "uninstall.sh: nothing to remove" ] || fail "$name: (vacío) salida inesperada: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: (vacío --yes) exit=$rc, esperado 0: [$out]"
[ "$out" = "uninstall.sh: nothing to remove" ] || fail "$name: (vacío --yes) salida inesperada: [$out]"
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: uninstall falló: [$out]"
run_uninstall "$BOTH"
[ "$rc" = 0 ] || fail "$name: (tras desinstalar) exit=$rc, esperado 0: [$out]"
[ "$out" = "uninstall.sh: nothing to remove" ] || fail "$name: (tras desinstalar) salida inesperada: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: (tras desinstalar --yes) exit=$rc, esperado 0: [$out]"
[ "$out" = "uninstall.sh: nothing to remove" ] || fail "$name: (tras desinstalar --yes) salida inesperada: [$out]"
for d in "$HOME/.claude/skills" "$HOME/.gemini/config/skills" "$HOME/.local/bin"; do
  [ -d "$d" ] || fail "$name: se borró la carpeta vacía $d"
done
pass "$name"

name="ida y vuelta: instalar, verificar, desinstalar, verify sale con 4, reinstalar y verificar en verde"
reset_home
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install 1 falló: [$out]"
run_verify "$BINP"
[ "$rc" = 0 ] || fail "$name: verify 1 falló: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: uninstall falló: [$out]"
run_verify "$BINP"
[ "$rc" = 4 ] || fail "$name: verify 2 exit=$rc, esperado 4: [$out]"
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install 2 falló: [$out]"
run_verify "$BINP"
[ "$rc" = 0 ] || fail "$name: verify 3 falló: [$out]"
pass "$name"

name="instalación rota y clon borrado: desde otro clon quita los enlaces que quedan, avisa que el clon ya no está y sale con 0"
reset_home
copy_kit "$TMP/clone-old"
copy_kit "$TMP/clone-new"
rc=0
out="$(PATH="$BOTH" "$TMP/clone-old/install.sh" --link-here --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
rm -rf "$TMP/clone-old"
rm "$HOME/.gemini/config/skills/th-worktree" "$HOME/.local/bin/th-review"
rc=0
out="$(PATH="$NOAGENTS" "$TMP/clone-new/uninstall.sh" --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
for p in "$HOME/.claude/skills/th-worktree" "$HOME/.local/bin/th-wt" "$KIT"; do
  { [ ! -e "$p" ] && [ ! -L "$p" ]; } || fail "$name: sigue existiendo $p"
done
grep -qF "clone: $TMP/clone-old (no longer there)" <<<"$out" || fail "$name: falta aviso de clon ausente: [$out]"
pass "$name"

name="clon movido: desinstalar desde la ruta nueva y reinstalar deja verify en verde"
reset_home
copy_kit "$TMP/clone-a"
rc=0
out="$(PATH="$BOTH" "$TMP/clone-a/install.sh" --link-here --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
mv "$TMP/clone-a" "$TMP/clone-b"
rc=0
out="$(PATH="$BOTH" "$TMP/clone-b/uninstall.sh" --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: uninstall exit=$rc, esperado 0: [$out]"
{ [ ! -e "$KIT" ] && [ ! -L "$KIT" ]; } || fail "$name: la ruta fija no se quitó"
[ -d "$TMP/clone-b" ] || fail "$name: se borró el clon movido"
grep -qF "clone: $TMP/clone-a (no longer there)" <<<"$out" || fail "$name: falta aviso de clon ausente: [$out]"
rc=0
out="$(PATH="$BOTH" "$TMP/clone-b/install.sh" --link-here --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: reinstall exit=$rc, esperado 0: [$out]"
rc=0
out="$(PATH="$BINP" "$TMP/clone-b/verify.sh" 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: verify exit=$rc, esperado 0: [$out]"
pass "$name"

name="ruta fija como carpeta real: quita los enlaces, conserva la carpeta y no casa con /skills/th-"
reset_home
copy_kit "$KIT"
rc=0
out="$(PATH="$BOTH" "$KIT/install.sh" --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
ln -s "/skills/th-not-kit" "$HOME/.claude/skills/th-not-kit"
rc=0
out="$(PATH="$BOTH" "$KIT/uninstall.sh" --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ -d "$KIT" ] && [ ! -L "$KIT" ] || fail "$name: no se conservó la carpeta real"
{ [ ! -e "$HOME/.claude/skills/th-worktree" ] && [ ! -L "$HOME/.claude/skills/th-worktree" ]; } || fail "$name: no se quitó th-worktree"
{ [ ! -e "$HOME/.local/bin/th-wt" ] && [ ! -L "$HOME/.local/bin/th-wt" ]; } || fail "$name: no se quitó th-wt"
[ "$(readlink "$HOME/.claude/skills/th-not-kit")" = "/skills/th-not-kit" ] || fail "$name: se quitó un enlace /skills/th- con ruta fija real"
grep -qF "clone: $KIT" <<<"$out" || fail "$name: falta ruta del clon real: [$out]"
pass "$name"

name="enlace directo al clon se quita (también con el clon movido); enlaces a verify.sh del clon y a /tmp se conservan"
reset_home
copy_kit "$TMP/clone-dir"
mkdir -p "$HOME/.local/share" "$HOME/.claude/skills" "$HOME/.local/bin"
ln -s "$TMP/clone-dir/" "$KIT"
ln -s "$TMP/clone-dir/skills/th-worktree" "$HOME/.claude/skills/th-worktree"
ln -s "$TMP/clone-dir/verify.sh" "$HOME/.local/bin/verify-link"
ln -s "/tmp" "$HOME/.claude/skills/tmp-link"
mv "$TMP/clone-dir" "$TMP/clone-dir-moved"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
{ [ ! -e "$HOME/.claude/skills/th-worktree" ] && [ ! -L "$HOME/.claude/skills/th-worktree" ]; } || fail "$name: no se quitó el enlace directo al clon"
{ [ ! -e "$KIT" ] && [ ! -L "$KIT" ]; } || fail "$name: no se quitó la ruta fija"
[ "$(readlink "$HOME/.local/bin/verify-link")" = "$TMP/clone-dir/verify.sh" ] || fail "$name: se tocó verify-link"
[ "$(readlink "$HOME/.claude/skills/tmp-link")" = "/tmp" ] || fail "$name: se tocó tmp-link"
pass "$name"

name="enlace a un skill retirado (th-legacy) se quita; sin ruta fija se omite la línea clone"
reset_home
mkdir -p "$HOME/.claude/skills" "$HOME/.local/bin"
ln -s "$KIT/skills/th-legacy" "$HOME/.claude/skills/th-legacy"
ln -s "$KIT/skills/th-legacy/scripts/th-leg" "$HOME/.local/bin/th-leg"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
{ [ ! -e "$HOME/.claude/skills/th-legacy" ] && [ ! -L "$HOME/.claude/skills/th-legacy" ]; } || fail "$name: no se quitó th-legacy"
{ [ ! -e "$HOME/.local/bin/th-leg" ] && [ ! -L "$HOME/.local/bin/th-leg" ]; } || fail "$name: no se quitó th-leg"
grep -qF "clone:" <<<"$out" && fail "$name: imprimió clone sin existir la ruta fija: [$out]"
pass "$name"

name="carpetas de skills compartidas (symlinks a la misma carpeta): --yes sale con 0, termina en done y no queda ningún enlace del kit"
reset_home
mkdir -p "$HOME/.claude" "$HOME/.gemini/config" "$TMP/shared-skills"
ln -s "$TMP/shared-skills" "$HOME/.claude/skills"
ln -s "$TMP/shared-skills" "$HOME/.gemini/config/skills"
run_install "$BOTH" --link-here --yes
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ "$(printf '%s\n' "$out" | tail -n 1)" = "uninstall.sh: done" ] || fail "$name: última línea inesperada: [$out]"
for p in \
  "$TMP/shared-skills/th-pr-review" \
  "$TMP/shared-skills/th-repo-context" \
  "$TMP/shared-skills/th-worktree" \
  "$HOME/.local/bin/th-ctx" \
  "$HOME/.local/bin/th-review" \
  "$HOME/.local/bin/th-wt" \
  "$KIT"; do
  { [ ! -e "$p" ] && [ ! -L "$p" ]; } || fail "$name: sigue existiendo $p"
done
pass "$name"

name="HOME a través de un symlink al instalar y ruta física al desinstalar: no queda ningún enlace del kit"
reset_home
ln -sfn "$HOME" "$TMP/home-link"
rc=0
out="$(HOME="$TMP/home-link" PATH="$BOTH" "$INSTALL" --link-here --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ "$(printf '%s\n' "$out" | tail -n 1)" = "uninstall.sh: done" ] || fail "$name: última línea inesperada: [$out]"
assert_kit_gone
pass "$name"

name="HOME con barra final al instalar y sin ella al desinstalar: no queda ningún enlace del kit"
reset_home
rc=0
out="$(HOME="$HOME/" PATH="$BOTH" "$INSTALL" --link-here --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: install falló: [$out]"
run_uninstall "$BOTH" --yes
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ "$(printf '%s\n' "$out" | tail -n 1)" = "uninstall.sh: done" ] || fail "$name: última línea inesperada: [$out]"
assert_kit_gone
pass "$name"
