#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# La rama por defecto local sale de refs/remotes/origin/HEAD; no se consulta la red.
git -C "$TMP/repo" remote set-head origin main >/dev/null

# Rama local llamada origin/main apuntando a un commit anterior (c0), mientras refs/remotes/origin/main avanza (c1).
git -C "$TMP/repo" branch origin/main HEAD
git -C "$TMP/repo" commit -q --allow-empty -m "avance en main"
git -C "$TMP/repo" push -q origin main

name="list ignora una rama local origin/main: merged igual que sin ella y muestra origin/main"
(cd "$TMP/repo" && "$WT" new feature/contained) || fail "$name: th-wt new falló"
out="$(cd "$TMP/repo" && "$WT" list --json 2>/dev/null)" || fail "$name: th-wt list --json falló"
[ "$(printf '%s' "$out" | jq -c '.worktrees[] | select(.branch == "feature/contained") | .merged')" = true ] || fail "$name: merged debería ser true: [$out]"
out="$(cd "$TMP/repo" && "$WT" list 2>&1)" || fail "$name: th-wt list falló: [$out]"
line="$(printf '%s\n' "$out" | grep -F "feature/contained")" || fail "$name: no aparece feature/contained: [$out]"
case "$line" in *"contained in origin/main"*) ;; *) fail "$name: la línea no dice 'contained in origin/main': [$line]" ;; esac
case "$line" in *"refs/remotes/"*) fail "$name: la línea expone refs/remotes/: [$line]" ;; esac
pass "$name"

name="close ignora una rama local origin/main: merged true y borra la rama contenida"
out="$(cd "$TMP/repo" && "$WT" close feature/contained --json 2>/dev/null)" || fail "$name: th-wt close --json falló"
[ "$(printf '%s' "$out" | jq -c '[.merged, .delete.worktree, .delete.branch]')" = "[true,true,true]" ] || fail "$name: plan=[$out]"
dest="$HOME/.worktrees/acme/demo/feature-contained"
rc=0
out="$(cd "$TMP/repo" && "$WT" close feature/contained --yes 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0: [$out]"
[ ! -e "$dest" ] || fail "$name: sigue el directorio"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/contained && fail "$name: sigue la rama contenida"
pass "$name"
