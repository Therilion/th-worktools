#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# La rama por defecto local sale de refs/remotes/origin/HEAD; no se consulta la red.
git -C "$TMP/repo" remote set-head origin main >/dev/null

name="list --json da locked true al worktree bloqueado (con git worktree lock --reason) y false a los demás"
(cd "$TMP/repo" && "$WT" new feature/locked) || fail "$name: th-wt new locked falló"
(cd "$TMP/repo" && "$WT" new feature/regular) || fail "$name: th-wt new regular falló"
dest_locked="$HOME/.worktrees/acme/demo/feature-locked"
dest_regular="$HOME/.worktrees/acme/demo/feature-regular"
git -C "$TMP/repo" worktree lock --reason "en uso" "$dest_locked"
out="$(cd "$TMP/repo" && "$WT" list --json 2>/dev/null)" || fail "$name: th-wt list --json falló"
entry_locked="$(printf '%s' "$out" | jq -S -c '.worktrees[] | select(.branch == "feature/locked")')"
expected_locked="{\"branch\":\"feature/locked\",\"dirty\":false,\"locked\":true,\"merged\":true,\"missing\":false,\"path\":\"$dest_locked\"}"
[ "$entry_locked" = "$expected_locked" ] || fail "$name: locked=[$entry_locked]"
entry_regular="$(printf '%s' "$out" | jq -S -c '.worktrees[] | select(.branch == "feature/regular")')"
expected_regular="{\"branch\":\"feature/regular\",\"dirty\":false,\"locked\":false,\"merged\":true,\"missing\":false,\"path\":\"$dest_regular\"}"
[ "$entry_regular" = "$expected_regular" ] || fail "$name: regular=[$entry_regular]"
pass "$name"

name="list marca locked en la fila de texto del worktree bloqueado"
out="$(cd "$TMP/repo" && "$WT" list 2>&1)" || fail "$name: th-wt list falló: [$out]"
line_locked="$(printf '%s\n' "$out" | grep -F "feature/locked")" || fail "$name: no aparece feature/locked: [$out]"
case "$line_locked" in *"clean, locked"*) ;; *) fail "$name: la fila bloqueada no dice 'clean, locked': [$line_locked]" ;; esac
line_regular="$(printf '%s\n' "$out" | grep -F "feature/regular")" || fail "$name: no aparece feature/regular: [$out]"
case "$line_regular" in *locked*) fail "$name: la fila sin bloquear dice locked: [$line_regular]" ;; esac
pass "$name"

name="close sin --yes de un worktree bloqueado muestra delete: nothing (blocked: worktree is locked)"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/locked 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
grep -qE '^  delete: +nothing \(blocked: worktree is locked\)$' <<<"$out" || fail "$name: plan inesperado: [$out]"
[ -d "$dest_locked" ] || fail "$name: se borró el directorio en dry-run"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/locked || fail "$name: se borró la rama en dry-run"
pass "$name"

name="close --json de un worktree bloqueado da locked true y delete.worktree false"
out="$(cd "$TMP/repo" && "$WT" close feature/locked --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.locked, .delete.worktree, .delete.branch]')" = "[true,false,false]" ] || fail "$name: plan=[$out]"
pass "$name"

name="close --yes de un worktree bloqueado sale con 4, sugiere git worktree unlock y conserva worktree y rama"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/locked --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
case "$out" in *"worktree is locked"*"git worktree unlock $dest_locked"*) ;; *) fail "$name: mensaje inesperado: [$out]" ;; esac
case "$out" in *"--force"*) fail "$name: sugiere --force aunque está bloqueado: [$out]" ;; esac
[ -d "$dest_locked" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/locked || fail "$name: se borró la rama"
pass "$name"

name="close --yes --force de un worktree bloqueado también sale con 4 sin borrar nada"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/locked --yes --force 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
case "$out" in *"worktree is locked"*"git worktree unlock $dest_locked"*) ;; *) fail "$name: mensaje inesperado: [$out]" ;; esac
[ -d "$dest_locked" ] || fail "$name: se borró el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/locked || fail "$name: se borró la rama"
pass "$name"

name="close de un worktree sin bloquear da locked false y se cierra como antes"
out="$(cd "$TMP/repo" && "$WT" close feature/regular --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.locked, .delete.worktree, .delete.branch]')" = "[false,true,true]" ] || fail "$name: plan=[$out]"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/regular --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest_regular" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/regular && fail "$name: sigue la rama"
pass "$name"

name="list --json da locked true a un worktree bloqueado sin --reason"
(cd "$TMP/repo" && "$WT" new feature/plain-lock) || fail "$name: th-wt new falló"
git -C "$TMP/repo" worktree lock "$HOME/.worktrees/acme/demo/feature-plain-lock"
out="$(cd "$TMP/repo" && "$WT" list --json 2>/dev/null)" || fail "$name: th-wt list --json falló"
[ "$(printf '%s' "$out" | jq -c '.worktrees[] | select(.branch == "feature/plain-lock") | .locked')" = true ] || fail "$name: [$out]"
pass "$name"
