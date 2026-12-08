#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

git -C "$TMP/repo" remote set-head origin main >/dev/null

# git falso: `worktree list` va al git real hasta la llamada LIST_FALLA - 1 y falla desde la LIST_FALLA; el resto va siempre al real.
shim="$TMP/bin-list-roto"
mkdir -p "$shim"
cat >"$shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = worktree ] && [ "\${2:-}" = list ]; then
  echo x >>"$TMP/list-llamadas"
  if [ "\$(wc -l <"$TMP/list-llamadas")" -ge "\$LIST_FALLA" ]; then
    echo "fatal: worktree list roto" >&2
    exit 128
  fi
fi
exec "$(command -v git)" "\$@"
EOF2
chmod +x "$shim/git"

# Ejecuta th-wt (args desde $2) fallando desde la llamada $1 y comprueba exit 1 y el mensaje; usa $name.
wt_con_list_roto() {
  local n="$1" rc=0 err
  shift
  rm -f "$TMP/list-llamadas"
  (cd "$TMP/repo" && LIST_FALLA="$n" PATH="$shim:$PATH" "$WT" "$@" >/dev/null 2>"$TMP/list-err") || rc=$?
  err="$(cat "$TMP/list-err")"
  [ "$rc" = 1 ] || fail "$name: exit=$rc, esperado 1: [$err]"
  case "$err" in *"th-wt: git worktree list failed"*) ;; *) fail "$name: falta el mensaje th-wt: [$err]" ;; esac
}

(cd "$TMP/repo" && "$WT" new feature/x 2>/dev/null) || fail "fixture: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-x"

# Comprueba que siguen el worktree y la rama de feature/x.
sigue_feature_x() {
  [ -d "$dest" ] || fail "$name: se borró el worktree"
  git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/x || fail "$name: se borró la rama"
}

name="close --yes con git worktree list fallando → exit 1 con mensaje, sin borrar worktree ni rama"
wt_con_list_roto 1 close feature/x --yes
sigue_feature_x
pass "$name"

name="close --yes con git worktree list fallando solo al contar la rama en otros worktrees → exit 1, sin borrar worktree ni rama"
# llamadas: 1 check_root_overlap, 2 list_rows, 3 conteo
wt_con_list_roto 3 close feature/x --yes
sigue_feature_x
pass "$name"

name="close <ruta> --yes con git worktree list fallando → exit 1 con mensaje, sin borrar worktree ni rama"
# llamadas: 1 check_root_overlap, 2 worktree_at_path
wt_con_list_roto 2 close "$dest" --yes
sigue_feature_x
pass "$name"

git -C "$TMP/repo" branch -q feature/local

# Comprueba que checkout no creó el worktree de feature/local.
sin_worktree_local() {
  [ ! -e "$HOME/.worktrees/acme/demo/feature-local" ] || fail "$name: se creó el worktree"
}

name="checkout con git worktree list fallando → exit 1 con mensaje, sin crear nada"
wt_con_list_roto 1 checkout feature/local
sin_worktree_local
pass "$name"

name="checkout con git worktree list fallando solo al buscar la rama en otro worktree → exit 1 con mensaje, sin crear nada"
# llamadas: 1 check_root_overlap, 2 porcelain de checkout_worktree
wt_con_list_roto 2 checkout feature/local
sin_worktree_local
pass "$name"

# Comprueba que new no creó ni la rama ni el worktree de feature/nueva.
sin_feature_nueva() {
  [ ! -e "$HOME/.worktrees/acme/demo/feature-nueva" ] || fail "$name: se creó el worktree"
  ! git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/nueva || fail "$name: se creó la rama"
}

name="new con git worktree list fallando → exit 1 con mensaje, sin crear nada"
wt_con_list_roto 1 new feature/nueva
sin_feature_nueva
pass "$name"

name="new con .conf de repo y git worktree list fallando solo al buscar el checkout principal → exit 1 con mensaje, sin crear nada"
mkdir -p "$HOME/.config/th-worktools/repos/acme"
echo "keep release" >"$HOME/.config/th-worktools/repos/acme/demo.conf"
# llamadas: 1 check_root_overlap, 2 read_repo_conf
wt_con_list_roto 2 new feature/nueva
sin_feature_nueva
pass "$name"
