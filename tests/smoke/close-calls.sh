#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

git -C "$TMP/repo" remote set-head origin main >/dev/null

# git falso: registra los argumentos de cada llamada y delega en el git real.
REAL_GIT="$(command -v git)"
shim="$TMP/shim"
mkdir -p "$shim"
cat >"$shim/git" <<EOF2
#!/usr/bin/env bash
printf '%s\n' "\$*" >>"\$GIT_LOG"
exec "$REAL_GIT" "\$@"
EOF2
chmod +x "$shim/git"

common="$(git -C "$TMP/repo" rev-parse --git-common-dir)"
case "$common" in /*) ;; *) common="$TMP/repo/$common" ;; esac
printf '%s\n' '.env' 'build/' >>"$common/info/exclude"

(cd "$TMP/repo" && "$WT" new feature/calls) >/dev/null 2>&1 || fail "fixture: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-calls"
echo 'SECRET=x' >"$dest/.env"
mkdir -p "$dest/build"
echo ok >"$dest/build/out"

name="close en dry-run ejecuta git status una sola vez y con --ignored, y git worktree list --porcelain una sola vez"
for args in "" "--json"; do
  rm -f "$TMP/git.log"
  # shellcheck disable=SC2086
  out="$(cd "$TMP/repo" && GIT_LOG="$TMP/git.log" PATH="$shim:$PATH" "$WT" close feature/calls $args 2>&1)" || fail "$name: ($args) falló: [$out]"
  st_calls="$(grep -c ' status ' "$TMP/git.log" || true)"
  [ "$st_calls" = 1 ] || fail "$name: ($args) git status corrió $st_calls veces, esperado 1: [$(grep ' status ' "$TMP/git.log" || true)]"
  grep -q ' status .*--ignored' "$TMP/git.log" || fail "$name: ($args) falta --ignored en git status: [$(grep ' status ' "$TMP/git.log" || true)]"
  wt_calls="$(grep -c '^worktree list --porcelain$' "$TMP/git.log" || true)"
  [ "$wt_calls" = 1 ] || fail "$name: ($args) git worktree list --porcelain corrió $wt_calls veces, esperado 1"
done
pass "$name"

name="list no pasa --ignored a git status y lee git worktree list --porcelain una sola vez"
for args in "" "--json"; do
  rm -f "$TMP/git.log"
  # shellcheck disable=SC2086
  out="$(cd "$TMP/repo" && GIT_LOG="$TMP/git.log" PATH="$shim:$PATH" "$WT" list $args 2>&1)" || fail "$name: ($args) falló: [$out]"
  st_calls="$(grep -c ' status ' "$TMP/git.log" || true)"
  [ "$st_calls" = 1 ] || fail "$name: ($args) git status corrió $st_calls veces, esperado 1: [$(grep ' status ' "$TMP/git.log" || true)]"
  ! grep -q -- '--ignored' "$TMP/git.log" || fail "$name: ($args) list pasó --ignored a git status: [$(grep ' status ' "$TMP/git.log" || true)]"
  wt_calls="$(grep -c '^worktree list --porcelain$' "$TMP/git.log" || true)"
  [ "$wt_calls" = 1 ] || fail "$name: ($args) git worktree list --porcelain corrió $wt_calls veces, esperado 1"
done
pass "$name"

name="close --yes lee git worktree list --porcelain dos veces y no borra la rama si otro worktree la abre antes de cerrar"
(cd "$TMP/repo" && "$WT" new feature/yes-calls) >/dev/null 2>&1 || fail "$name: fixture yes-calls falló"
rm -f "$TMP/git.log"
out="$(cd "$TMP/repo" && GIT_LOG="$TMP/git.log" PATH="$shim:$PATH" "$WT" close feature/yes-calls --yes 2>&1)" || fail "$name: close --yes falló: [$out]"
wt_calls="$(grep -c '^worktree list --porcelain$' "$TMP/git.log" || true)"
[ "$wt_calls" = 2 ] || fail "$name: git worktree list --porcelain corrió $wt_calls veces, esperado 2"
st_calls="$(grep -c ' status ' "$TMP/git.log" || true)"
[ "$st_calls" = 1 ] || fail "$name: git status corrió $st_calls veces, esperado 1"
! git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/yes-calls || fail "$name: no borró la rama"

# Si otro worktree abre la rama entre resolve_repo y la relectura de --yes, la rama se conserva.
(cd "$TMP/repo" && "$WT" new feature/race) >/dev/null 2>&1 || fail "$name: fixture race falló"
race_dest="$HOME/.worktrees/acme/demo/feature-race"
race_shim="$TMP/race-shim"
mkdir -p "$race_shim"
cat >"$race_shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = worktree ] && [ "\${2:-}" = list ] && [ "\${3:-}" = --porcelain ]; then
  echo x >>"$TMP/race-wt-calls"
  if [ "\$(wc -l <"$TMP/race-wt-calls" | tr -d ' ')" = 2 ] && [ ! -e "$TMP/race-added" ]; then
    : >"$TMP/race-added"
    "$REAL_GIT" -C "$TMP/repo" worktree add -qf "$TMP/race-other" feature/race >/dev/null 2>&1
  fi
fi
exec "$REAL_GIT" "\$@"
EOF2
chmod +x "$race_shim/git"
rm -f "$TMP/race-wt-calls" "$TMP/race-added"
out="$(cd "$TMP/repo" && PATH="$race_shim:$PATH" "$WT" close feature/race --yes --json 2>"$TMP/race.err")" || fail "$name: close --yes (race) falló: [$(cat "$TMP/race.err")]"
[ ! -e "$race_dest" ] || fail "$name: no borró el worktree"
[ "$(printf '%s' "$out" | jq -c '.delete')" = '{"worktree":true,"branch":false}' ] || fail "$name: json=[$out]"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/race || fail "$name: borró la rama abierta en otro worktree"
grep -qF "checked out in another worktree" "$TMP/race.err" || fail "$name: falta el aviso: [$(cat "$TMP/race.err")]"
pass "$name"

name="close --yes sale con 4 y no borra nada si el worktree cambió de rama antes de releer porcelain"
git -C "$TMP/repo" branch -q other-branch
(cd "$TMP/repo" && "$WT" new feature/switched) >/dev/null 2>&1 || fail "$name: fixture switched falló"
sw_dest="$HOME/.worktrees/acme/demo/feature-switched"
sw_shim="$TMP/sw-shim"
mkdir -p "$sw_shim"
cat >"$sw_shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = worktree ] && [ "\${2:-}" = list ]; then
  echo x >>"$TMP/sw-wt-calls"
  if [ "\$(wc -l <"$TMP/sw-wt-calls" | tr -d ' ')" = 2 ] && [ ! -e "$TMP/sw-done" ]; then
    : >"$TMP/sw-done"
    "$REAL_GIT" -C "$sw_dest" switch -q other-branch
  fi
fi
exec "$REAL_GIT" "\$@"
EOF2
chmod +x "$sw_shim/git"
rm -f "$TMP/sw-wt-calls" "$TMP/sw-done"
rc=0
out="$(cd "$TMP/repo" && PATH="$sw_shim:$PATH" "$WT" close feature/switched --yes 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$out]"
expected_msg="th-wt: $sw_dest is no longer on branch feature/switched (it changed while closing); nothing deleted"
case "$out" in *"$expected_msg"*) ;; *) fail "$name: mensaje=[$out], esperado [$expected_msg]" ;; esac
[ -d "$sw_dest" ] || fail "$name: se borró el directorio del worktree"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/switched || fail "$name: se borró la rama feature/switched"
git -C "$TMP/repo" show-ref --verify --quiet refs/heads/other-branch || fail "$name: se borró la rama other-branch"
pass "$name"

name="close <ruta> --yes de un HEAD desacoplado lee git worktree list --porcelain una sola vez (no hay rama que proteger)"
(cd "$TMP/repo" && "$WT" new feature/det-calls) >/dev/null 2>&1 || fail "$name: fixture det-calls falló"
det_dest="$HOME/.worktrees/acme/demo/feature-det-calls"
git -C "$det_dest" switch -q --detach
rm -f "$TMP/git.log"
out="$(cd "$TMP/repo" && GIT_LOG="$TMP/git.log" PATH="$shim:$PATH" "$WT" close "$det_dest" --yes 2>&1)" || fail "$name: close --yes falló: [$out]"
wt_calls="$(grep -c '^worktree list --porcelain$' "$TMP/git.log" || true)"
[ "$wt_calls" = 1 ] || fail "$name: git worktree list --porcelain corrió $wt_calls veces, esperado 1"
[ ! -e "$det_dest" ] || fail "$name: no borró el worktree"
pass "$name"
