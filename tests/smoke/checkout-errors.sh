#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=../lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/../lib.sh"

name="rama inexistente → exit 4 sin crear nada; sin --remote sugiere --remote, con --remote dice que no está en origin"
dest="$HOME/.worktrees/acme/demo/feature-ghost"

rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/ghost 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (sin --remote) exit=$rc, esperado 4"
[ ! -e "$dest" ] || fail "$name: (sin --remote) se creó el destino"
[ -z "$(git -C "$TMP/repo" branch --list feature/ghost)" ] || fail "$name: (sin --remote) se creó la rama"
[ -z "$(git -C "$TMP/repo" config --get-regexp '^branch\.feature/ghost\.' || true)" ] || fail "$name: (sin --remote) se escribió config de la rama"
case "$err" in *"feature/ghost"*) ;; *) fail "$name: (sin --remote) el mensaje no menciona la rama: [$err]" ;; esac
case "$err" in *"--remote"*) ;; *) fail "$name: (sin --remote) el mensaje no sugiere --remote: [$err]" ;; esac

rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/ghost --remote 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (con --remote) exit=$rc, esperado 4"
[ ! -e "$dest" ] || fail "$name: (con --remote) se creó el destino"
[ -z "$(git -C "$TMP/repo" branch --list feature/ghost)" ] || fail "$name: (con --remote) se creó la rama"
[ -z "$(git -C "$TMP/repo" config --get-regexp '^branch\.feature/ghost\.' || true)" ] || fail "$name: (con --remote) se escribió config de la rama"
case "$err" in *"feature/ghost"*) ;; *) fail "$name: (con --remote) el mensaje no menciona la rama: [$err]" ;; esac
case "$err" in *"not found on origin"*) ;; *) fail "$name: (con --remote) el mensaje no dice 'not found on origin': [$err]" ;; esac
case "$err" in *"try --remote"*) fail "$name: (con --remote) el mensaje sugiere --remote: [$err]" ;; esac

pass "$name"

name="rama abierta en otro worktree o en el checkout principal → exit 4 con la ruta de ese worktree, sin crear nada"

# Caso 1: main en el checkout principal
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout main 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (main) exit=$rc, esperado 4"
case "$err" in *"$TMP/repo"*) ;; *) fail "$name: (main) el mensaje no menciona el repo principal: [$err]" ;; esac
[ ! -e "$HOME/.worktrees/acme/demo/main" ] || fail "$name: (main) se creó el destino"

# Caso 2: feature/busy en otro worktree fuera de la raíz
git -C "$TMP/repo" worktree add -q "$TMP/busy-wt" -b feature/busy
before_count="$(git -C "$TMP/repo" worktree list --porcelain | grep -c '^worktree ')"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/busy 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (busy) exit=$rc, esperado 4"
case "$err" in *"$TMP/busy-wt"*) ;; *) fail "$name: (busy) el mensaje no menciona la ruta del worktree: [$err]" ;; esac
[ ! -e "$HOME/.worktrees/acme/demo/feature-busy" ] || fail "$name: (busy) se creó el destino"
after_count="$(git -C "$TMP/repo" worktree list --porcelain | grep -c '^worktree ')"
[ "$before_count" = "$after_count" ] || fail "$name: (busy) cambió la cantidad de worktrees"

pass "$name"

name="destino existente → exit 4 con la ruta, sin crear ni modificar nada, también con --remote y origin inaccesible"

# Caso 1: rama local existente, destino preexistente
git -C "$TMP/repo" branch feature/taken
dest1="$HOME/.worktrees/acme/demo/feature-taken"
mkdir -p "$dest1" && touch "$dest1/marker"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/taken 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (local) exit=$rc, esperado 4"
case "$err" in *"$dest1"*) ;; *) fail "$name: (local) el mensaje no menciona la ruta: [$err]" ;; esac
[ "$(ls -A "$dest1")" = "marker" ] || fail "$name: (local) el destino cambió"

# Caso 2: rama remota, destino preexistente con origin inaccesible
dest2="$HOME/.worktrees/acme/demo/feature-taken-remote"
mkdir -p "$dest2" && touch "$dest2/marker"
mv "$TMP/origin.git" "$TMP/origin.git.bak"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/taken-remote --remote 2>&1)" || rc=$?
mv "$TMP/origin.git.bak" "$TMP/origin.git"
[ "$rc" = 4 ] || fail "$name: (remote) exit=$rc, esperado 4"
case "$err" in *"$dest2"*) ;; *) fail "$name: (remote) el mensaje no menciona la ruta: [$err]" ;; esac
case "$err" in *"cannot read origin"*) fail "$name: (remote) consultó la red antes de validar el destino: [$err]" ;; esac
[ "$(ls -A "$dest2")" = "marker" ] || fail "$name: (remote) el destino cambió"
[ -z "$(git -C "$TMP/repo" branch --list feature/taken-remote)" ] || fail "$name: (remote) se creó la rama"

pass "$name"

name="--remote con origin inaccesible → exit 4 \"cannot read origin\", sin crear nada"
dest="$HOME/.worktrees/acme/demo/feature-offline"
mv "$TMP/origin.git" "$TMP/origin.git.bak"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/offline --remote 2>&1)" || rc=$?
mv "$TMP/origin.git.bak" "$TMP/origin.git"
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4"
case "$err" in *"cannot read origin"*) ;; *) fail "$name: el mensaje no menciona 'cannot read origin': [$err]" ;; esac
[ ! -e "$dest" ] || fail "$name: se creó el destino"
[ -z "$(git -C "$TMP/repo" branch --list feature/offline)" ] || fail "$name: se creó la rama"
[ -z "$(git -C "$TMP/repo" config --get-regexp '^branch\.feature/offline\.' || true)" ] || fail "$name: se escribió config de la rama"
pass "$name"

name="nombre de rama inválido → exit 2 sin tocar la red ni crear nada"
mv "$TMP/origin.git" "$TMP/origin.git.bak"
for b in "bad..name" "feature/x.lock"; do
  rc=0
  err="$(cd "$TMP/repo" && "$WT" checkout "$b" --remote 2>&1)" || rc=$?
  [ "$rc" = 2 ] || fail "$name: [$b]: exit=$rc, esperado 2"
  case "$err" in *"$b"*) ;; *) fail "$name: [$b]: el mensaje no menciona el nombre: [$err]" ;; esac
  [ ! -e "$HOME/.worktrees/acme/demo/${b//\//-}" ] || fail "$name: [$b]: se creó el destino"
  [ -z "$(git -C "$TMP/repo" branch --list "$b")" ] || fail "$name: [$b]: se creó la rama"
done
mv "$TMP/origin.git.bak" "$TMP/origin.git"
pass "$name"

name="si git worktree add falla con una rama de origin, no queda la rama local y el reintento crea el worktree con upstream"
root_dir="$HOME/.worktrees/acme/demo"
dest="$root_dir/feature-retry"

git clone -q "$REMOTE_URL" "$TMP/other-retry"
git -C "$TMP/other-retry" checkout -q -b feature/retry
git -C "$TMP/other-retry" commit -q --allow-empty -m retry
git -C "$TMP/other-retry" push -q origin feature/retry
git -C "$TMP/repo" fetch -q origin
git -C "$TMP/repo" show-ref --verify --quiet refs/remotes/origin/feature/retry || fail "$name: falta refs/remotes/origin/feature/retry en el fixture"
[ -z "$(git -C "$TMP/repo" branch --list feature/retry)" ] || fail "$name: el fixture ya tenía la rama local"

# Primer intento: la raíz no es escribible, así que git worktree add falla.
mkdir -p "$root_dir"
chmod a-w "$root_dir"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/retry 2>&1)" || rc=$?
chmod u+w "$root_dir"
[ "$rc" != 0 ] || fail "$name: (primer intento) esperaba fallo y salió con exit 0"
if git -C "$TMP/repo" show-ref --verify --quiet refs/heads/feature/retry; then
  fail "$name: (primer intento) quedó refs/heads/feature/retry: [$err]"
fi
[ -z "$(git -C "$TMP/repo" config --get-regexp '^branch\.feature/retry\.' || true)" ] || fail "$name: (primer intento) quedó config de la rama"

# Reintento: ahora sí se puede escribir y debe quedar con upstream.
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/retry 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: (reintento) exit=$rc, esperado 0: [$err]"
[ -d "$dest" ] || fail "$name: (reintento) no se creó $dest"
[ "$(git -C "$TMP/repo" config --get branch.feature/retry.remote)" = "origin" ] || fail "$name: (reintento) branch.feature/retry.remote != origin"
[ "$(git -C "$TMP/repo" config --get branch.feature/retry.merge)" = "refs/heads/feature/retry" ] || fail "$name: (reintento) branch.feature/retry.merge != refs/heads/feature/retry"

pass "$name"

name="rama abierta en otro worktree con un git worktree list enorme → exit 4 con la ruta, no 141"
git -C "$TMP/repo" worktree add -q "$TMP/busy-big" -b feature/busy-big
# git falso: `worktree list --porcelain` imprime la salida real (con el worktree ocupado al principio)
# y luego cientos de miles de líneas de relleno, muy por encima del buffer del pipe.
shim="$TMP/bin-list-enorme"
mkdir -p "$shim"
cat >"$shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = worktree ] && [ "\${2:-}" = list ] && [ "\${3:-}" = --porcelain ]; then
  "$(command -v git)" "\$@" || exit \$?
  exec awk 'BEGIN { for (i = 0; i < 300000; i++) printf "\nworktree /x/%d\nHEAD 0000000000000000000000000000000000000000\ndetached\n", i }'
fi
exec "$(command -v git)" "\$@"
EOF2
chmod +x "$shim/git"
rc=0
err="$(cd "$TMP/repo" && PATH="$shim:$PATH" "$WT" checkout feature/busy-big 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in *"$TMP/busy-big"*) ;; *) fail "$name: el mensaje no menciona la ruta del worktree: [$err]" ;; esac
[ ! -e "$HOME/.worktrees/acme/demo/feature-busy-big" ] || fail "$name: se creó el destino"
pass "$name"

name="rama llamada HEAD → exit 2 sin tocar la red ni crear nada"
git -C "$TMP/repo" remote set-head origin main >/dev/null
git -C "$TMP/repo" show-ref --verify --quiet refs/remotes/origin/HEAD || fail "$name: falta refs/remotes/origin/HEAD en el fixture"
mv "$TMP/origin.git" "$TMP/origin.git.bak"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout HEAD --remote 2>&1)" || rc=$?
mv "$TMP/origin.git.bak" "$TMP/origin.git"
[ "$rc" = 2 ] || fail "$name: exit=$rc, esperado 2: [$err]"
case "$err" in *HEAD*) ;; *) fail "$name: el mensaje no menciona HEAD: [$err]" ;; esac
[ ! -e "$HOME/.worktrees/acme/demo/HEAD" ] || fail "$name: se creó el destino"
if git -C "$TMP/repo" show-ref --verify --quiet refs/heads/HEAD; then fail "$name: se creó la rama HEAD"; fi
pass "$name"

name="checkout con una rama cuyo nombre normalizado es pr-reviews → exit 2 aunque exista en local, sin tocar la red ni crear nada"
git -C "$TMP/repo" branch pr-reviews main
git -C "$TMP/repo" branch pr/reviews main
mv "$TMP/origin.git" "$TMP/origin.git.bak"
for b in pr-reviews pr/reviews; do
  rc=0
  err="$(cd "$TMP/repo" && "$WT" checkout "$b" --remote 2>&1)" || rc=$?
  [ "$rc" = 2 ] || { mv "$TMP/origin.git.bak" "$TMP/origin.git"; fail "$name: $b: exit=$rc, esperado 2: [$err]"; }
  case "$err" in *pr-reviews*) ;; *) mv "$TMP/origin.git.bak" "$TMP/origin.git"; fail "$name: $b: el mensaje no menciona pr-reviews: [$err]" ;; esac
done
mv "$TMP/origin.git.bak" "$TMP/origin.git"
[ ! -e "$HOME/.worktrees/acme/demo/pr-reviews" ] || fail "$name: se creó el destino"
pass "$name"

name="checkout --remote con rama inexistente en origin → exit 4 \"branch not found on origin\" sin imprimir el stderr de git fetch"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/no-such-remote --remote 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in *"th-wt: branch not found on origin: feature/no-such-remote"*) ;; *) fail "$name: mensaje inesperado: [$err]" ;; esac
case "$err" in *"fatal:"*) fail "$name: filtró stderr de git fetch: [$err]" ;; esac
pass "$name"

name="checkout --remote con origin inaccesible → exit 4 \"cannot read origin\" sin imprimir el stderr de git fetch"
shim="$TMP/bin-fetch-lsfail"
mkdir -p "$shim"
cat >"$shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = fetch ]; then echo "FETCH_STDERR_MARKER" >&2; exit 128; fi
if [ "\${1:-}" = ls-remote ]; then echo "fatal: simulated ls-remote failure" >&2; exit 128; fi
exec "$(command -v git)" "\$@"
EOF2
chmod +x "$shim/git"
rc=0
err="$(cd "$TMP/repo" && PATH="$shim:$PATH" "$WT" checkout feature/offline-quiet --remote 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in *"th-wt: cannot read origin"*) ;; *) fail "$name: mensaje inesperado: [$err]" ;; esac
case "$err" in *"FETCH_STDERR_MARKER"*) fail "$name: imprimió el stderr de git fetch: [$err]" ;; esac
pass "$name"

name="checkout --remote cuando la rama existe en origin pero falla el fetch → exit 4 \"fetch of origin/<branch> failed\" e imprime el stderr de git fetch"
git clone -q "$REMOTE_URL" "$TMP/other-fetch-fail"
git -C "$TMP/other-fetch-fail" checkout -q -b feature/fetch-fail
git -C "$TMP/other-fetch-fail" commit -q --allow-empty -m "fetch fail commit"
git -C "$TMP/other-fetch-fail" push -q origin feature/fetch-fail
shim="$TMP/bin-fetch-fail"
mkdir -p "$shim"
cat >"$shim/git" <<EOF2
#!/usr/bin/env bash
if [ "\${1:-}" = fetch ]; then echo "fatal: simulated fetch failure" >&2; exit 128; fi
exec "$(command -v git)" "\$@"
EOF2
chmod +x "$shim/git"
rc=0
err="$(cd "$TMP/repo" && PATH="$shim:$PATH" "$WT" checkout feature/fetch-fail --remote 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
case "$err" in *"th-wt: fetch of origin/feature/fetch-fail failed"*) ;; *) fail "$name: mensaje inesperado: [$err]" ;; esac
case "$err" in *"fatal: simulated fetch failure"*) ;; *) fail "$name: no imprimió el stderr de git fetch: [$err]" ;; esac
pass "$name"

name="checkout con symlink roto en la ruta destino → exit 4 \"destination already exists\", sin red ni tocar el symlink"
git -C "$TMP/repo" branch feature/dangling-local
dest1="$HOME/.worktrees/acme/demo/feature-dangling-local"
mkdir -p "$(dirname "$dest1")"
ln -s "$TMP/no-existe-co-local" "$dest1"
target1="$(readlink "$dest1")"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/dangling-local 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: (a) exit=$rc, esperado 4: [$err]"
case "$err" in *"destination already exists: $dest1"*) ;; *) fail "$name: (a) mensaje inesperado: [$err]" ;; esac
[ -L "$dest1" ] || fail "$name: (a) el symlink desapareció o dejó de ser symlink"
[ "$(readlink "$dest1")" = "$target1" ] || fail "$name: (a) cambió el destino del symlink"

dest2="$HOME/.worktrees/acme/demo/feature-dangling-remote"
ln -s "$TMP/no-existe-co-remote" "$dest2"
target2="$(readlink "$dest2")"
mv "$TMP/origin.git" "$TMP/origin.git.bak"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/dangling-remote --remote 2>&1)" || rc=$?
mv "$TMP/origin.git.bak" "$TMP/origin.git"
[ "$rc" = 4 ] || fail "$name: (b) exit=$rc, esperado 4: [$err]"
case "$err" in *"destination already exists: $dest2"*) ;; *) fail "$name: (b) mensaje inesperado: [$err]" ;; esac
case "$err" in *"cannot read origin"*) fail "$name: (b) consultó origin antes de validar el destino: [$err]" ;; esac
[ -z "$(git -C "$TMP/repo" branch --list feature/dangling-remote)" ] || fail "$name: (b) se creó la rama"
[ -L "$dest2" ] || fail "$name: (b) el symlink desapareció o dejó de ser symlink"
[ "$(readlink "$dest2")" = "$target2" ] || fail "$name: (b) cambió el destino del symlink"
pass "$name"

name="checkout con el directorio del worktree borrado → exit 4 con el mensaje exacto y tras git worktree remove funciona"
git -C "$TMP/repo" worktree add -q "$TMP/gone-wt" -b feature/gone
rm -rf "$TMP/gone-wt"
dest="$HOME/.worktrees/acme/demo/feature-gone"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/gone 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-wt: worktree directory of feature/gone not found: $TMP/gone-wt (it may have been moved or be on a drive that is not mounted; if it is really gone: git worktree remove $(printf %q "$TMP/gone-wt"))" ] || fail "$name: stderr=[$err]"
[ ! -e "$dest" ] || fail "$name: se creó el destino"
git -C "$TMP/repo" worktree remove "$TMP/gone-wt" || fail "$name: git worktree remove falló"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/gone 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: (reintento) exit=$rc, esperado 0: [$err]"
[ -d "$dest" ] || fail "$name: (reintento) no se creó $dest"
pass "$name"

name="checkout con el directorio del worktree borrado y bloqueado, con un espacio en la ruta → exit 4 y los comandos del mensaje, tal cual, lo arreglan"
gone="$TMP/gone locked"
git -C "$TMP/repo" worktree add -q "$gone" -b feature/gone-locked
git -C "$TMP/repo" worktree lock --reason "on external drive" "$gone"
rm -rf "$gone"
dest="$HOME/.worktrees/acme/demo/feature-gone-locked"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/gone-locked 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
cleanup="git worktree unlock $(printf %q "$gone") && git worktree remove $(printf %q "$gone")"
[ "$err" = "th-wt: worktree directory of feature/gone-locked not found: $gone (it may have been moved or be on a drive that is not mounted; if it is really gone: $cleanup)" ] || fail "$name: stderr=[$err]"
[ ! -e "$dest" ] || fail "$name: se creó el destino"
(cd "$TMP/repo" && eval "$cleanup") || fail "$name: falló [$cleanup]"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/gone-locked 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "$name: (reintento) exit=$rc, esperado 0: [$err]"
[ -d "$dest" ] || fail "$name: (reintento) no se creó $dest"
pass "$name"

name="checkout con la rama en dos worktrees (el primero borrado y el segundo vivo) → exit 4 con la ruta que existe y sin sugerir limpiar"
git -C "$TMP/repo" worktree add -q "$TMP/two-gone" -b feature/two-wt
git -C "$TMP/repo" worktree add -q -f "$TMP/two-live" feature/two-wt
rm -rf "$TMP/two-gone"
order="$(git -C "$TMP/repo" worktree list --porcelain | awk -v t="branch refs/heads/feature/two-wt" '/^worktree /{p=substr($0,10)} $0==t{print p}')"
[ "$order" = "$(printf '%s\n%s' "$TMP/two-gone" "$TMP/two-live")" ] || fail "$name: orden inesperado en git worktree list: [$order]"
dest="$HOME/.worktrees/acme/demo/feature-two-wt"
rc=0
err="$(cd "$TMP/repo" && "$WT" checkout feature/two-wt 2>&1)" || rc=$?
[ "$rc" = 4 ] || fail "$name: exit=$rc, esperado 4: [$err]"
[ "$err" = "th-wt: branch feature/two-wt is already checked out in $TMP/two-live" ] || fail "$name: stderr=[$err]"
[ ! -e "$dest" ] || fail "$name: se creó el destino"
pass "$name"
