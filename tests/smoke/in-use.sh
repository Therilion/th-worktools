#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

# Fixture: origin/main trae un cambio a f que choca al replicarlo sobre la rama onto.
echo base >"$TMP/repo/f"
git -C "$TMP/repo" add f
git -C "$TMP/repo" commit -q -m base
git -C "$TMP/repo" checkout -q -b onto
echo onto >"$TMP/repo/f"
git -C "$TMP/repo" commit -q -am onto
git -C "$TMP/repo" checkout -q main
echo feat >"$TMP/repo/f"
git -C "$TMP/repo" commit -q -am feat
git -C "$TMP/repo" push -q origin main
git -C "$TMP/repo" remote set-head origin main >/dev/null

# Crea la rama $1 con su worktree bajo la raíz ($dest) y la abre también en otro worktree ($other).
en_dos_worktrees() {
  (cd "$TMP/repo" && "$WT" new "$1" 2>/dev/null) || fail "fixture: th-wt new $1 falló"
  dest="$HOME/.worktrees/acme/demo/$1"
  other="$TMP/otro-$1"
  git -C "$TMP/repo" worktree add -qf "$other" "$1"
}

# Deja un rebase con conflicto en el worktree $1 (más opciones de rebase después).
rebase_a_medias() {
  local wt="$1"
  shift
  ! git -C "$wt" rebase -q "$@" --onto onto HEAD~1 >/dev/null 2>&1 || fail "fixture: el rebase no se detuvo"
}

# close de la rama $1 conserva la rama con el motivo $2 (dry-run, --json y --yes); usa $name y $dest.
conserva() {
  local out
  out="$(cd "$TMP/repo" && "$WT" close "$1" 2>&1)" || fail "$name: dry-run falló: [$out]"
  case "$out" in *"worktree only (branch kept: $2)"*) ;; *) fail "$name: plan sin el motivo [$2]: [$out]" ;; esac
  out="$(cd "$TMP/repo" && "$WT" close "$1" --json 2>/dev/null)" || fail "$name: --json falló"
  [ "$(jq -c .delete <<<"$out")" = '{"worktree":true,"branch":false}' ] || fail "$name: json=[$out]"
  out="$(cd "$TMP/repo" && "$WT" close "$1" --yes 2>&1)" || fail "$name: --yes falló: [$out]"
  case "$out" in *"th-wt: branch $1 kept: $2"*) ;; *) fail "$name: stderr sin el motivo [$2]: [$out]" ;; esac
  [ ! -e "$dest" ] || fail "$name: sigue el worktree pedido"
  git -C "$TMP/repo" show-ref --verify --quiet "refs/heads/$1" || fail "$name: se borró la rama"
}

name="close conserva una rama en rebase en otro worktree, con motivo y ruta"
en_dos_worktrees rb-merge
rebase_a_medias "$other"
conserva rb-merge "it is being rebased in $other"
[ -d "$other" ] || fail "$name: se borró el otro worktree"
pass "$name"

name="close conserva una rama en rebase --apply en otro worktree"
en_dos_worktrees rb-apply
rebase_a_medias "$other" --apply
conserva rb-apply "it is being rebased in $other"
pass "$name"

name="close conserva una rama en bisect en otro worktree"
en_dos_worktrees bisect
git -C "$other" bisect start HEAD HEAD~2 >/dev/null 2>&1 || fail "$name: fixture: bisect falló"
conserva bisect "it is being bisected in $other"
pass "$name"

name="close conserva una rama en rebase en el checkout principal"
(cd "$TMP/repo" && "$WT" new rb-main 2>/dev/null) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/rb-main"
git -C "$TMP/repo" checkout -q --ignore-other-worktrees rb-main
rebase_a_medias "$TMP/repo"
conserva rb-main "it is being rebased in $TMP/repo"
git -C "$TMP/repo" rebase --abort
git -C "$TMP/repo" checkout -q main
pass "$name"

# close --yes de la rama $1 borra el worktree y la rama; usa $name y $dest.
borra() {
  local out
  out="$(cd "$TMP/repo" && "$WT" close "$1" --yes 2>&1)" || fail "$name: --yes falló: [$out]"
  [ ! -e "$dest" ] || fail "$name: sigue el worktree"
  ! git -C "$TMP/repo" show-ref --verify --quiet "refs/heads/$1" || fail "$name: sigue la rama: [$out]"
}

# Crea la rama $1 con su worktree ($dest) y otro worktree desacoplado en su commit ($other).
con_otro_desacoplado() {
  (cd "$TMP/repo" && "$WT" new "$1" 2>/dev/null) || fail "fixture: th-wt new $1 falló"
  dest="$HOME/.worktrees/acme/demo/$1"
  other="$TMP/otro-$1"
  git -C "$TMP/repo" worktree add -q --detach "$other" "$1"
}

name="close borra la rama si el rebase de otro worktree empezó desacoplado"
con_otro_desacoplado rb-suelto
rebase_a_medias "$other"
borra rb-suelto
pass "$name"

name="close borra la rama si el bisect de otro worktree empezó desacoplado"
con_otro_desacoplado bisect-suelto
git -C "$other" bisect start >/dev/null 2>&1 || fail "$name: fixture: bisect falló"
borra bisect-suelto
pass "$name"

name="close conserva una rama con git am a medias en otro worktree por still checked out"
en_dos_worktrees am
git -C "$TMP/repo" format-patch -1 onto --stdout >"$TMP/onto.patch"
! git -C "$other" am -q "$TMP/onto.patch" >/dev/null 2>&1 || fail "$name: fixture: git am no se detuvo"
conserva am "still checked out in another worktree"
pass "$name"

name="close borra la rama si el bisect recién empezado está en el propio worktree que se cierra"
(cd "$TMP/repo" && "$WT" new bisect-propio 2>/dev/null) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/bisect-propio"
git -C "$dest" bisect start >/dev/null 2>&1 || fail "$name: fixture: bisect falló"
borra bisect-propio
pass "$name"

name="close conserva una rama de PR en rebase en otro worktree"
dest="$HOME/.worktrees/acme/demo/pr-reviews/pr-7/code"
other="$TMP/otro-pr"
git -C "$TMP/repo" worktree add -q -b review/pr-7 "$dest" origin/main
git -C "$TMP/repo" worktree add -qf "$other" review/pr-7
rebase_a_medias "$other"
conserva review/pr-7 "it is being rebased in $other"
pass "$name"

name="close da la ruta absoluta aunque el gitdir del otro worktree sea relativo"
en_dos_worktrees relativo
rebase_a_medias "$other"
# lo que escribe git >= 2.48 con worktree.useRelativePaths, a mano para no depender de la versión
echo "../../../../${other##*/}/.git" >"$TMP/repo/.git/worktrees/${other##*/}/gitdir"
conserva relativo "it is being rebased in $other"
pass "$name"

# con git >= 2.48 los worktrees que se crean desde aquí tienen el gitdir relativo
git -C "$TMP/repo" config worktree.useRelativePaths true

name="close borra la rama si el bisect está en el propio worktree borrado con gitdir relativo"
(cd "$TMP/repo" && "$WT" new rel-propio 2>/dev/null) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/rel-propio"
git -C "$dest" bisect start >/dev/null 2>&1 || fail "$name: fixture: bisect falló"
rm -rf "$dest"
borra rel-propio
pass "$name"

name="close da la ruta real de otro worktree en rebase borrado con gitdir relativo"
en_dos_worktrees rel-borrado
rebase_a_medias "$other"
rm -rf "$other"
conserva rel-borrado "it is being rebased in $other"
pass "$name"

git -C "$TMP/repo" config --unset worktree.useRelativePaths

name="close ignora sin error de bash una entrada de worktrees sin gitdir"
en_dos_worktrees sin-gitdir
rebase_a_medias "$other"
rm "$TMP/repo/.git/worktrees/${other##*/}/gitdir"
out="$(cd "$TMP/repo" && "$WT" close sin-gitdir --yes 2>&1)" || fail "$name: --yes falló: [$out]"
case "$out" in */gitdir*) fail "$name: error de bash en stderr: [$out]" ;; esac
! git -C "$TMP/repo" show-ref --verify --quiet refs/heads/sin-gitdir || fail "$name: sigue la rama: [$out]"
pass "$name"

# Crea la rama $1 desde main, abierta solo en otro worktree ($other).
solo_en_otro() {
  other="$TMP/otro-$1"
  git -C "$TMP/repo" worktree add -q -b "$1" "$other" main
}

# checkout de la rama $1 sale con 4 y el motivo $2, sin crear nada; usa $name.
rechaza() {
  local out rc=0 before
  before="$(git -C "$TMP/repo" worktree list --porcelain)"
  out="$(cd "$TMP/repo" && "$WT" checkout "$1" 2>&1)" || rc=$?
  [ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
  case "$out" in *"th-wt: branch $1 $2"*) ;; *) fail "$name: stderr sin el motivo [$2]: [$out]" ;; esac
  [ ! -e "$HOME/.worktrees/acme/demo/$1" ] || fail "$name: se creó el directorio"
  [ "$(git -C "$TMP/repo" worktree list --porcelain)" = "$before" ] || fail "$name: cambiaron los worktrees"
}

name="checkout sale con 4 si la rama está en rebase en otro worktree"
solo_en_otro co-rb-merge
rebase_a_medias "$other"
rechaza co-rb-merge "is being rebased in $other"
pass "$name"

name="checkout sale con 4 si la rama está en rebase --apply en otro worktree"
solo_en_otro co-rb-apply
rebase_a_medias "$other" --apply
rechaza co-rb-apply "is being rebased in $other"
pass "$name"

name="checkout sale con 4 si la rama está en bisect en otro worktree"
solo_en_otro co-bisect
git -C "$other" bisect start HEAD HEAD~2 >/dev/null 2>&1 || fail "$name: fixture: bisect falló"
rechaza co-bisect "is being bisected in $other"
pass "$name"

name="checkout abre la rama si el rebase de otro worktree empezó desacoplado"
git -C "$TMP/repo" branch co-suelto main
other="$TMP/otro-co-suelto"
git -C "$TMP/repo" worktree add -q --detach "$other" co-suelto
rebase_a_medias "$other"
out="$(cd "$TMP/repo" && "$WT" checkout co-suelto 2>&1)" || fail "$name: checkout falló: [$out]"
[ -d "$HOME/.worktrees/acme/demo/co-suelto" ] || fail "$name: no se creó el worktree"
pass "$name"
