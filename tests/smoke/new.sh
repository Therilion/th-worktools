#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

name="new crea el worktree en ~/.worktrees/acme/demo/feature-login con la rama feature/login"
(cd "$TMP/repo" && "$WT" new feature/login) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-login"
[ -d "$dest" ] || fail "$name: no existe $dest"
[ "$(git -C "$dest" branch --show-current)" = "feature/login" ] || fail "$name: rama incorrecta"
pass "$name"

name="new parte de la rama por defecto de origin, no del HEAD local"
git clone -q "$REMOTE_URL" "$TMP/other"
git -C "$TMP/other" commit -q --allow-empty -m "avance en origin"
git -C "$TMP/other" push -q origin main
git -C "$TMP/repo" checkout -q -b local-only
git -C "$TMP/repo" commit -q --allow-empty -m "solo local"
(cd "$TMP/repo" && "$WT" new feature/base) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-base"
[ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse main)" ] || fail "$name: no parte de origin/main"
git -C "$TMP/repo" checkout -q main
pass "$name"

name="new deja el checkout principal igual (rama y status)"
echo wip > "$TMP/repo/wip.txt"
before="$(git -C "$TMP/repo" rev-parse HEAD)|$(git -C "$TMP/repo" branch --show-current)|$(git -C "$TMP/repo" status --porcelain)"
(cd "$TMP/repo" && "$WT" new feature/untouched) || fail "$name: th-wt new falló"
after="$(git -C "$TMP/repo" rev-parse HEAD)|$(git -C "$TMP/repo" branch --show-current)|$(git -C "$TMP/repo" status --porcelain)"
[ "$before" = "$after" ] || fail "$name: antes=[$before] después=[$after]"
rm "$TMP/repo/wip.txt"
pass "$name"

name="new sin --json → la ruta por stderr con el formato de pr, stdout vacío"
rc=0
(cd "$TMP/repo" && "$WT" new feature/term >"$TMP/new.out" 2>"$TMP/new.err") || rc=$?
[ "$rc" = 0 ] || fail "$name: exit=$rc, esperado 0"
[ ! -s "$TMP/new.out" ] || fail "$name: stdout no está vacío: [$(cat "$TMP/new.out")]"
grep -qxF "  path:      $HOME/.worktrees/acme/demo/feature-term" "$TMP/new.err" || fail "$name: stderr=[$(cat "$TMP/new.err")]"
pass "$name"

name="new --json devuelve solo path, branch, repo, linked, deps y codegraph"
out="$(cd "$TMP/repo" && "$WT" new feature/json --json)" || fail "$name: th-wt new falló"
expected="{\"branch\":\"feature/json\",\"codegraph\":false,\"deps\":\"skipped\",\"linked\":[],\"path\":\"$HOME/.worktrees/acme/demo/feature-json\",\"repo\":\"acme/demo\"}"
[ "$(printf '%s' "$out" | jq -S -c .)" = "$expected" ] || fail "$name: salida=[$out]"
pass "$name"

name="new --base release/1.2 parte de origin/release/1.2"
git -C "$TMP/other" checkout -q -b release/1.2
git -C "$TMP/other" commit -q --allow-empty -m "release 1.2"
git -C "$TMP/other" push -q origin release/1.2
(cd "$TMP/repo" && "$WT" new fix/x --base release/1.2) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/fix-x"
[ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse release/1.2)" ] || fail "$name: no parte de origin/release/1.2"
pass "$name"

name="new con remote https://github.com/acme/demo.git usa acme/demo"
HTTPS_URL="https://github.com/acme/demo.git"
git config --global --add "url.$TMP/origin.git.insteadOf" "$HTTPS_URL"
git clone -q "$TMP/origin.git" "$TMP/repo-https"
git -C "$TMP/repo-https" remote set-url origin "$HTTPS_URL"
(cd "$TMP/repo-https" && "$WT" new feature/https) || fail "$name: th-wt new falló"
[ -d "$HOME/.worktrees/acme/demo/feature-https" ] || fail "$name: no existe el worktree en acme/demo"
pass "$name"

name="new ejecutado desde dentro de un worktree usa el repo principal"
inside="$HOME/.worktrees/acme/demo/feature-login"
(cd "$inside" && "$WT" new feature/nested) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/feature-nested"
[ -d "$dest" ] || fail "$name: no existe $dest"
[ "$(git -C "$dest" branch --show-current)" = "feature/nested" ] || fail "$name: rama incorrecta"
pass "$name"

name="new crea la rama sin upstream (no sigue a origin/<base>)"
(cd "$TMP/repo" && "$WT" new feature/notrack) || fail "$name: th-wt new falló"
[ -z "$(git -C "$TMP/repo" config --get "branch.feature/notrack.merge" || true)" ] || fail "$name: la rama tiene upstream"
pass "$name"

name="clon --single-branch: --base de otra rama existente en origin funciona"
git clone -q --single-branch -b main "$TMP/origin.git" "$TMP/r-sb"
git -C "$TMP/r-sb" remote set-url origin "$REMOTE_URL"
(cd "$TMP/r-sb" && "$WT" new fix/sb --base release/1.2) || fail "$name: th-wt new falló"
dest="$HOME/.worktrees/acme/demo/fix-sb"
[ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse release/1.2)" ] || fail "$name: no parte de origin/release/1.2"
pass "$name"

name="new no trae tags de origin al repo del usuario"
git -C "$TMP/origin.git" tag v-from-origin main
[ -z "$(git -C "$TMP/repo" tag -l)" ] || fail "$name: el repo ya tenía tags antes de la prueba"
(cd "$TMP/repo" && "$WT" new feature/no-tags) || fail "$name: th-wt new falló"
[ -z "$(git -C "$TMP/repo" tag -l)" ] || fail "$name: new escribió tags: [$(git -C "$TMP/repo" tag -l)]"
pass "$name"

name="new --base funciona aunque exista una rama local llamada origin/<base>"
git clone -q "$REMOTE_URL" "$TMP/other-amb"
git -C "$TMP/other-amb" checkout -q -b release/amb
git -C "$TMP/other-amb" commit -q --allow-empty -m "amb base commit"
git -C "$TMP/other-amb" push -q origin release/amb
git -C "$TMP/repo" branch origin/release/amb main
err=0
out="$(cd "$TMP/repo" && "$WT" new fix/amb --base release/amb 2>&1)" || err=$?
[ "$err" = 0 ] || fail "$name: exit=$err, esperado 0: [$out]"
dest="$HOME/.worktrees/acme/demo/fix-amb"
[ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse refs/heads/release/amb)" ] || fail "$name: no parte del commit de origin"
pass "$name"

name="new consulta origin una sola vez antes del fetch de la base"
real_git="$(command -v git)"
shim="$TMP/bin-new-calls"
log="$TMP/new-calls.log"
mkdir -p "$shim"
cat >"$shim/git" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$*" >> "$log"
exec "$real_git" "\$@"
EOF
chmod +x "$shim/git"
: > "$log"
(cd "$TMP/repo" && PATH="$shim:$PATH" "$WT" new feature/once) || fail "$name: th-wt new falló"
ls_count="$(grep -c '^ls-remote ' "$log" || true)"
fetch_count="$(grep -c '^fetch ' "$log" || true)"
[ "$ls_count" = 1 ] || fail "$name: esperaba 1 ls-remote, hubo $ls_count: [$(cat "$log")]"
[ "$fetch_count" = 1 ] || fail "$name: esperaba 1 fetch, hubo $fetch_count: [$(cat "$log")]"
first_ls="$(grep -n '^ls-remote ' "$log" | head -n1 | cut -d: -f1)"
first_fetch="$(grep -n '^fetch ' "$log" | head -n1 | cut -d: -f1)"
[ "$first_ls" -lt "$first_fetch" ] || fail "$name: ls-remote no ocurrió antes que fetch"
[ -d "$HOME/.worktrees/acme/demo/feature-once" ] || fail "$name: no se creó el worktree"
pass "$name"

name="new ignora refs/heads/<rama>/HEAD al buscar la rama por defecto y no lo confunde con refs/heads/<rama>"
git -C "$TMP/other" checkout -q -b foo/HEAD
git -C "$TMP/other" commit -q --allow-empty -m "foo HEAD branch"
git -C "$TMP/other" push -q origin foo/HEAD
(cd "$TMP/repo" && "$WT" new foo) || fail "$name: th-wt new foo falló"
dest="$HOME/.worktrees/acme/demo/foo"
[ "$(git -C "$dest" rev-parse HEAD)" = "$(git -C "$TMP/origin.git" rev-parse main)" ] || fail "$name: foo no partió de origin/main"
rc=0
err="$(cd "$TMP/repo" && "$WT" new foo/HEAD 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: foo/HEAD: exit=$rc, esperado 4: [$err]"
case "$err" in *"branch already exists: foo/HEAD"*) ;; *) fail "$name: foo/HEAD: mensaje inesperado: [$err]" ;; esac
git -C "$TMP/origin.git" symbolic-ref HEAD refs/heads/nonexistent
rc=0
err="$(cd "$TMP/repo" && "$WT" new foo-nodef 2>&1)" || rc=$?
git -C "$TMP/origin.git" symbolic-ref HEAD refs/heads/main
[ "$rc" = 4 ] || fail "$name: sin HEAD válido: exit=$rc, esperado 4: [$err]"
case "$err" in *"cannot determine origin's default branch"*) ;; *) fail "$name: sin HEAD válido: mensaje inesperado: [$err]" ;; esac
pass "$name"
